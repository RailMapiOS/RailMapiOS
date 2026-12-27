//
//  DataControllerClient.swift
//  RailMapiOS
//
//  Thin TCA adapter for DataService.
//

import CoreLocation
import Dependencies
import DependenciesMacros
import Foundation
import SwiftData

@DependencyClient
struct DataControllerClient {
    var saveJourney: @Sendable (_ journey: NewJourneyModel) async -> Void
    var loadJourneys: @Sendable () async -> [Journey] = { [] }
    var deleteJourney: @Sendable (_ journeyID: UUID) async -> Void
    var deleteAllJourneys: @Sendable () async -> Void
    var saveRouteShape: @Sendable (_ journeyID: UUID, _ coordinates: [CLLocationCoordinate2D], _ source: String) async -> Void
    var setRefundBannerDismissed: @Sendable (_ journeyID: UUID, _ dismissed: Bool) async -> Void
    var saveRealtimeOutcome: @Sendable (_ journeyID: UUID, _ arrivalDelaySeconds: Int?, _ isCancelled: Bool) async -> Void
    var saveBookingReference: @Sendable (_ journeyID: UUID, _ reference: String?) async -> Void
    var saveRefundClaim: @Sendable (_ journeyID: UUID, _ requestedAt: Date?, _ receivedAt: Date?) async -> Void
    var getModelContainer: @Sendable () -> ModelContainer? = { nil }
}

extension DataControllerClient: DependencyKey {
    /// Set at app launch — the DataService is owned by the app.
    nonisolated(unsafe) static var shared: DataService?

    static let liveValue = Self(
        saveJourney: { newJourney in
            await MainActor.run { shared?.save(newJourney: newJourney) }
        },
        loadJourneys: {
            await MainActor.run { shared?.loadJourneys() ?? [] }
        },
        deleteJourney: { id in
            await MainActor.run { shared?.deleteJourney(id: id) }
        },
        deleteAllJourneys: {
            await MainActor.run { shared?.deleteAllJourneys() }
        },
        saveRouteShape: { journeyID, coordinates, source in
            await MainActor.run { shared?.saveRouteShape(journeyID: journeyID, coordinates: coordinates, source: source) }
        },
        setRefundBannerDismissed: { journeyID, dismissed in
            await MainActor.run { shared?.setRefundBannerDismissed(journeyID: journeyID, dismissed: dismissed) }
        },
        saveRealtimeOutcome: { journeyID, arrivalDelaySeconds, isCancelled in
            await MainActor.run {
                shared?.saveRealtimeOutcome(
                    journeyID: journeyID,
                    arrivalDelaySeconds: arrivalDelaySeconds,
                    isCancelled: isCancelled
                )
            }
        },
        saveBookingReference: { journeyID, reference in
            await MainActor.run { shared?.saveBookingReference(journeyID: journeyID, reference: reference) }
        },
        saveRefundClaim: { journeyID, requestedAt, receivedAt in
            await MainActor.run {
                shared?.saveRefundClaim(journeyID: journeyID, requestedAt: requestedAt, receivedAt: receivedAt)
            }
        },
        getModelContainer: { shared?.modelContainer }
    )
}

extension DependencyValues {
    var dataControllerClient: DataControllerClient {
        get { self[DataControllerClient.self] }
        set { self[DataControllerClient.self] = newValue }
    }
}
