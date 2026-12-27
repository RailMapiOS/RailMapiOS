//
//  RefundListFeature.swift
//  RailMapiOS
//
//  The journeys to claim, claimed, and refunded.
//

import ComposableArchitecture
import Foundation

@Reducer
struct RefundListFeature {
    @ObservableState
    struct State: Equatable {
        let journeys: [Journey]
        let realtimeUpdates: [UUID: RealtimeStatus]
        let now: Date

        /// Computed each time: the claim changes on the detail screen, and the
        /// user comes back here.
        func items(_ status: RefundClaimStatus) -> [RefundableJourney] {
            RefundableJourney.list(from: journeys, realtimeUpdates: realtimeUpdates, now: now)
                .filter { $0.status == status }
        }
    }

    enum Action {
        case journeyTapped(Journey)
        case delegate(Delegate)

        @CasePathable
        enum Delegate {
            case journeyPicked(Journey)
        }
    }

    var body: some ReducerOf<Self> {
        Reduce { _, action in
            switch action {
            case .journeyTapped(let journey):
                return .send(.delegate(.journeyPicked(journey)))
            case .delegate:
                return .none
            }
        }
    }
}
