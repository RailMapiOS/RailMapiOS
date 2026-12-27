//
//  RefundFlowFeature.swift
//  RailMapiOS
//
//  TCA reducer for the refund-claim flow:
//  - Presents the operator's claim form in a WKWebView.
//  - Surfaces a top sheet of "info chips" (PNR, train#, date, departure,
//    arrival, delay) — each chip taps to copy its value to the clipboard
//    so the user pastes into the form fields below in one tap.
//  - Falls back to Safari when the form does not work in the app.
//  - Asks on closing whether the claim was sent, so that the user does not
//    claim twice.
//  - The chip carousel is a paged TabView; in V1 the user swipes manually.
//    A future JS bridge can auto-advance when a specific input is focused.
//

import ComposableArchitecture
import Foundation

@Reducer
struct RefundFlowFeature {
    @ObservableState
    struct State: Equatable {
        /// Operator's refund form URL (loaded into the WebView).
        let claimURL: URL

        /// Human-readable operator name (shown in the toolbar).
        let operatorName: String

        /// `true` when the operator's form requires sign-in first. Surfaced
        /// as a banner on top of the WebView before navigation completes.
        let requiresLogin: Bool

        /// PNR / booking reference. Nil until the user types it, here or on
        /// the journey detail.
        var bookingReference: String?

        /// Train number (`headsign`).
        let trainNumber: String

        /// Departure date — full date+time of the journey.
        let journeyDate: Date

        /// Departure station label (the full name as published by GTFS).
        let departureLabel: String

        /// Arrival station label.
        let arrivalLabel: String

        /// Measured arrival delay in minutes. May be 0 if user opens the
        /// flow before realtime data is available.
        let delayMinutes: Int

        /// Whether to ask, on closing, if the claim was sent. Not for a claim
        /// already marked as sent, nor when the operator pays by itself.
        let asksIfSent: Bool

        /// Currently visible chip in the paged carousel. Two-way binding
        /// from the View.
        var selectedChipIndex: Int = 0

        /// Last chip the user copied — used to flash a brief "Copied" hint.
        var lastCopiedChipID: ChipID?

        var isEditingBookingReference = false
        var bookingReferenceDraft = ""

        /// What went wrong with the operator's page, if anything.
        var pageProblem: PageProblem?

        /// Goes up to load the page again.
        var loadCount = 0

        /// The user has seen the form, here or in Safari: they may have sent it.
        var hasOpenedForm = false
        var isAskingIfSent = false
    }

    enum PageProblem: Equatable, Sendable {
        /// Nothing to show: no network, or the site does not answer.
        case notLoaded
        /// The site answered with an error page. It stays visible, because some
        /// sites send a page that works with an error code.
        case refused
    }

    /// Stable IDs for each chip — also used as ForEach IDs in the View.
    enum ChipID: String, CaseIterable, Equatable, Sendable {
        case bookingReference
        case trainNumber
        case journeyDate
        case departure
        case arrival
        case delayMinutes
    }

    enum Action: BindableAction {
        case binding(BindingAction<State>)
        case chipTapped(ChipID, value: String)
        case chipCopiedHintExpired(ChipID)
        case bookingReferenceTapped
        case bookingReferenceSaved
        case pageLoaded
        case pageFailed(PageProblem)
        case retryTapped
        case openInSafariTapped
        case dismissTapped
        case sentAnswered(Bool)
        case delegate(Delegate)

        @CasePathable
        enum Delegate {
            case bookingReferenceSaved(String?)
            case claimSent
        }
    }

    @Dependency(\.continuousClock) var clock
    @Dependency(\.dismiss) var dismiss
    @Dependency(\.openURL) var openURL

    private enum CancelID: Hashable { case copiedHint }

    var body: some ReducerOf<Self> {
        BindingReducer()

        Reduce { state, action in
            switch action {
            case .chipTapped(let id, let value):
                // Side effect: copy to the system clipboard. Pure-Swift here
                // (no UIKit import) — UIPasteboard is wrapped in the View
                // so the reducer stays platform-agnostic and testable.
                state.lastCopiedChipID = id
                return .run { send in
                    try? await clock.sleep(for: .seconds(2))
                    await send(.chipCopiedHintExpired(id))
                }
                .cancellable(id: CancelID.copiedHint, cancelInFlight: true)

            case .chipCopiedHintExpired(let id):
                if state.lastCopiedChipID == id {
                    state.lastCopiedChipID = nil
                }
                return .none

            // MARK: Booking reference

            case .bookingReferenceTapped:
                state.bookingReferenceDraft = state.bookingReference ?? ""
                state.isEditingBookingReference = true
                return .none

            case .bookingReferenceSaved:
                state.isEditingBookingReference = false
                state.bookingReference = BookingReference.normalized(state.bookingReferenceDraft)
                return .send(.delegate(.bookingReferenceSaved(state.bookingReference)))

            // MARK: Page

            case .pageLoaded:
                state.hasOpenedForm = true
                if state.pageProblem == .notLoaded { state.pageProblem = nil }
                return .none

            case .pageFailed(let problem):
                state.pageProblem = problem
                return .none

            case .retryTapped:
                state.pageProblem = nil
                state.loadCount += 1
                return .none

            case .openInSafariTapped:
                state.hasOpenedForm = true
                let url = state.claimURL
                return .run { _ in await openURL(url) }

            // MARK: Closing

            case .dismissTapped where state.asksIfSent && state.hasOpenedForm:
                state.isAskingIfSent = true
                return .none

            case .sentAnswered(let isSent):
                state.isAskingIfSent = false
                return .run { send in
                    if isSent { await send(.delegate(.claimSent)) }
                    await dismiss()
                }

            case .dismissTapped:
                // `@Dependency(\.dismiss)` dismisses any presented child reducer
                // — sets the parent's `@Presents` slot back to nil, which in
                // turn closes the `.fullScreenCover` bound to it.
                return .run { _ in await dismiss() }

            case .binding, .delegate:
                return .none
            }
        }
    }
}
