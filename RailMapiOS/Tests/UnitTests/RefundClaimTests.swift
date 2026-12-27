//
//  RefundClaimTests.swift
//  RailMapiOSTests
//
//  The claim itself, once a delay gives a right to it: the booking reference,
//  what the user has sent and received, the list, and the form.
//

import ComposableArchitecture
import Foundation
import SwiftData
import Testing
// The app sources are compiled into this test target (see Project.swift),
// so the code under test is already in this module — no import needed.

@Suite("Refund claim")
@MainActor
struct RefundClaimTests {
    private let container: ModelContainer
    private let context: ModelContext

    /// Scheduled 10:00 → 12:00.
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let end = start.addingTimeInterval(2 * 3600)
    private static let dayAfter = end.addingTimeInterval(86_400)

    init() throws {
        container = try ModelContainer(
            for: Journey.self, Stop.self, StopInfos.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        context = ModelContext(container)
    }

    // MARK: - Booking reference

    @Test("A reference is kept in capitals and without spaces", arguments: [
        (" abc 123\n", "ABC123"), ("QWERTY", "QWERTY"), ("", nil), ("  ", nil)
    ] as [(String, String?)])
    func normalizesReference(typed: String, kept: String?) {
        #expect(BookingReference.normalized(typed) == kept)
    }

    @Test("The reference typed on the detail is saved, and given to the form")
    func savesReferenceFromDetail() async throws {
        let journey = makeJourney(delayMinutes: 45)
        let saved = LockIsolated<[String?]>([])
        let store = detailStore(journey) {
            $0.dataControllerClient.saveBookingReference = { _, reference in saved.withValue { $0.append(reference) } }
        }

        await store.send(.bookingReferenceTapped)
        await store.send(.binding(.set(\.bookingReferenceDraft, "abc 123")))
        await store.send(.bookingReferenceSaved)
        await store.finish()

        #expect(saved.value == ["ABC123"])
        #expect(!store.state.isEditingBookingReference)
        #expect(store.state.refundFlowState?.bookingReference == "ABC123")
    }

    @Test("The reference typed in the form is saved on the journey")
    func savesReferenceFromForm() async throws {
        let journey = makeJourney(delayMinutes: 45)
        let store = detailStore(journey) { $0.dataControllerClient.saveBookingReference = { _, _ in } }

        await store.send(.refundBannerTapped)
        await store.send(.refundFlow(.presented(.bookingReferenceTapped)))
        await store.send(.refundFlow(.presented(.binding(.set(\.bookingReferenceDraft, "xyz789")))))
        await store.send(.refundFlow(.presented(.bookingReferenceSaved)))
        await store.finish()

        #expect(journey.bookingReference == "XYZ789")
        #expect(store.state.refundFlow?.bookingReference == "XYZ789")
    }

    // MARK: - Follow-up

    @Test("Claim sent, then refund received")
    func followsClaim() async throws {
        let journey = makeJourney(delayMinutes: 45)
        let saved = LockIsolated<[[Date?]]>([])
        let store = detailStore(journey) {
            $0.dataControllerClient.saveRefundClaim = { _, requested, received in saved.withValue { $0.append([requested, received]) } }
        }
        #expect(journey.refundClaimStatus == .toRequest)

        await store.send(.refundRequestedChanged(true))
        #expect(journey.refundClaimStatus == .requested)

        await store.send(.refundReceivedChanged(true))
        #expect(journey.refundClaimStatus == .received)

        // Taking the claim back also takes back the money.
        await store.send(.refundRequestedChanged(false))
        #expect(journey.refundClaimStatus == .toRequest)
        await store.finish()

        let day = Self.dayAfter
        #expect(Set(saved.value) == [[day, nil], [day, day], [nil, nil]])
    }

    @Test("The card waits for the train to arrive, delay included")
    func showsCardAfterArrival() {
        let journey = makeJourney(delayMinutes: 45)
        let state = JourneyDetailFeature.State(journey: journey, realtimeStatus: journey.persistedRealtimeStatus)
        #expect(!state.showsRefundClaim(at: Self.end.addingTimeInterval(44 * 60)))
        #expect(state.showsRefundClaim(at: Self.end.addingTimeInterval(45 * 60)))
    }

    // MARK: - Times

    @Test("The detail counts down to the delayed times")
    func countsDownWithDelay() {
        let journey = makeJourney(delayMinutes: 45)
        var status = RealtimeStatus(tripID: "trip", lastUpdated: Self.start)
        status.departureDelaySeconds = 10 * 60
        status.arrivalDelaySeconds = 45 * 60
        var state = JourneyDetailFeature.State(journey: journey, realtimeStatus: status)

        #expect(state.progress(at: Self.start) == .departs(inMinutes: 10))
        #expect(state.progress(at: Self.end) == .arrives(inMinutes: 45))
        #expect(state.progress(at: Self.end.addingTimeInterval(45 * 60)) == .completed)

        state.realtimeStatus?.isCancelled = true
        #expect(state.progress(at: Self.start) == .cancelled)
    }

    @Test("The detail keeps the schedule without a delay, or when early", arguments: [nil, 0, -300])
    func countsDownOnSchedule(delay: Int?) {
        let journey = makeJourney(delayMinutes: 0)
        var status = RealtimeStatus(tripID: "trip", lastUpdated: Self.start)
        status.departureDelaySeconds = delay
        status.arrivalDelaySeconds = delay
        let state = JourneyDetailFeature.State(journey: journey, realtimeStatus: status)

        #expect(state.expectedDeparture == Self.start)
        #expect(state.expectedArrival == Self.end)
        #expect(state.progress(at: Self.end) == .completed)
    }

    // MARK: - List

    @Test("Only late, arrived journeys that can still be claimed are listed")
    func listsWhatCanBeClaimed() {
        let late = makeJourney(delayMinutes: 45)
        let onTime = makeJourney(delayMinutes: 5)
        let regional = makeJourney(delayMinutes: 45, company: "TER")
        let dismissed = makeJourney(delayMinutes: 45)
        dismissed.refundBannerDismissed = true
        let journeys = [late, onTime, regional, dismissed]

        func ids(at now: Date) -> [UUID?] {
            RefundableJourney.list(from: journeys, realtimeUpdates: [:], now: now).map(\.id)
        }
        #expect(ids(at: Self.end.addingTimeInterval(30 * 60)).isEmpty, "Still running.")
        #expect(ids(at: Self.dayAfter) == [late.id])
        #expect(ids(at: Self.start.addingTimeInterval(89 * 86_400)) == [late.id])
        #expect(ids(at: Self.start.addingTimeInterval(92 * 86_400)).isEmpty, "Too late to claim.")
    }

    @Test("A claim stays listed after the deadline")
    func keepsClaims() throws {
        let journey = makeJourney(delayMinutes: 45)
        journey.refundRequestedAt = Self.dayAfter
        journey.refundBannerDismissed = true
        let items = RefundableJourney.list(from: [journey], realtimeUpdates: [:], now: Self.start.addingTimeInterval(200 * 86_400))
        #expect(items.map(\.status) == [.requested])
    }

    @Test("OUIGO pays by itself: there is nothing to claim")
    func automaticOperator() async throws {
        let journey = makeJourney(delayMinutes: 90, company: "OUIGO")
        let items = RefundableJourney.list(from: [journey], realtimeUpdates: [:], now: Self.dayAfter)
        #expect(items.map(\.status) == [.requested])
        #expect(items.first?.eligibility?.percentage == 25)

        let state = JourneyDetailFeature.State(journey: journey, realtimeStatus: journey.persistedRealtimeStatus)
        #expect(state.refundFlowState?.asksIfSent == false)
    }

    @Test("A journey of the list opens its detail")
    func opensDetailFromList() async throws {
        let journey = makeJourney(delayMinutes: 45)
        var state = BottomSheetFeature.State()
        state.allJourneys = [journey]
        let store = TestStore(initialState: state) { BottomSheetFeature() } withDependencies: {
            $0.date.now = Self.dayAfter
        }
        store.exhaustivity = .off

        await store.send(.refundsTapped)
        let id = try #require(store.state.path.ids.last)
        #expect(store.state.path[id: id]?.refunds?.items(.toRequest).map(\.journey) == [journey])

        await store.send(.path(.element(id: id, action: .refunds(.journeyTapped(journey)))))
        await store.receive(\.journeyTapped)
        #expect(store.state.path.last?.journeyDetail?.journey.id == journey.id)
        #expect(store.state.path.last?.journeyDetail?.claimEligibility?.percentage == 25)
        await store.skipInFlightEffects()
    }

    // MARK: - Form

    @Test("Closing the form asks if the claim was sent, and records a yes")
    func asksOnClosing() async throws {
        let journey = makeJourney(delayMinutes: 45)
        let store = detailStore(journey) { $0.dataControllerClient.saveRefundClaim = { _, _, _ in } }

        await store.send(.refundBannerTapped)
        await store.send(.refundFlow(.presented(.pageLoaded)))
        await store.send(.refundFlow(.presented(.dismissTapped)))
        #expect(store.state.refundFlow?.isAskingIfSent == true)
        #expect(journey.refundRequestedAt == nil)

        await store.send(.refundFlow(.presented(.sentAnswered(true))))
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.refundFlow == nil)
        #expect(journey.refundRequestedAt == Self.dayAfter)
    }

    @Test("Closing a form that never opened asks nothing")
    func closesWithoutAsking() async throws {
        let journey = makeJourney(delayMinutes: 45)
        let store = detailStore(journey) { _ in }

        await store.send(.refundBannerTapped)
        await store.send(.refundFlow(.presented(.pageFailed(.notLoaded))))
        await store.send(.refundFlow(.presented(.dismissTapped)))
        await store.finish()
        await store.skipReceivedActions()

        #expect(store.state.refundFlow == nil)
        #expect(!journey.hasRefundClaim)
    }

    @Test("Safari opens the operator's form, and counts as having seen it")
    func opensSafari() async throws {
        let journey = makeJourney(delayMinutes: 45)
        let initial = try #require(
            JourneyDetailFeature.State(journey: journey, realtimeStatus: journey.persistedRealtimeStatus).refundFlowState
        )
        let opened = LockIsolated<[URL]>([])
        let store = TestStore(initialState: initial) { RefundFlowFeature() } withDependencies: {
            $0.openURL = OpenURLEffect { url in opened.withValue { $0.append(url) }; return true }
        }

        await store.send(.pageFailed(.notLoaded)) { $0.pageProblem = .notLoaded }
        await store.send(.openInSafariTapped) { $0.hasOpenedForm = true }
        await store.finish()
        #expect(opened.value == [initial.claimURL])

        await store.send(.retryTapped) {
            $0.pageProblem = nil
            $0.loadCount = 1
        }
        // An error page also finishes loading: the hint must stay.
        await store.send(.pageFailed(.refused)) { $0.pageProblem = .refused }
        await store.send(.pageLoaded)
    }

    // MARK: - Helpers

    private func detailStore(
        _ journey: Journey,
        dependencies: (inout DependencyValues) -> Void
    ) -> TestStoreOf<JourneyDetailFeature> {
        let store = TestStore(
            initialState: JourneyDetailFeature.State(journey: journey, realtimeStatus: journey.persistedRealtimeStatus)
        ) {
            JourneyDetailFeature()
        } withDependencies: {
            $0.date.now = Self.dayAfter
            dependencies(&$0)
        }
        store.exhaustivity = .off
        return store
    }

    private func makeJourney(delayMinutes: Int, company: String = "TGV INOUI") -> Journey {
        let journey = Journey()
        journey.id = UUID()
        journey.headsign = "6824"
        journey.company = company
        journey.idVehiculeJourney = "trip-\(UUID().uuidString)"
        journey.startDate = Self.start
        journey.endDate = Self.end
        journey.lastArrivalDelaySeconds = delayMinutes * 60
        journey.stops = []
        context.insert(journey)
        return journey
    }
}
