//
//  VehicleJourneyClient.swift
//  RailMapiOS
//
//  Finds trains, through the backend of their network.
//

import Dependencies
import DependenciesMacros
import Foundation

@DependencyClient
struct VehicleJourneyClient {
    /// Without a source, searches all the networks.
    var fetchVehicleJourneys: @Sendable (_ headsign: String, _ source: String?) async throws -> [VehicleJourney] = { _, _ in [] }
    var fetchTrainInfo: @Sendable (_ trainNumber: String, _ source: String?) async throws -> TrainInfoResult
    var getPassageDays: @Sendable (_ journeys: [VehicleJourney]) -> [String: [Date]] = { _ in [:] }
}

extension VehicleJourneyClient: DependencyKey {
    static let liveValue: Self = {
        let router = TransitRouter.live
        let service = VehicleJourneyService()
        return Self(
            fetchVehicleJourneys: { number, source in
                guard let source else { return try await router.standardBackend().vehicleJourneys(trainNumber: number) }
                return try await router.backend(for: source).vehicleJourneys(trainNumber: number, source: source)
            },
            fetchTrainInfo: { try await service.fetchTrainInfo(trainNumber: $0, source: $1) },
            getPassageDays: { service.passageDays(from: $0) }
        )
    }()
}

extension DependencyValues {
    var vehicleJourneyClient: VehicleJourneyClient {
        get { self[VehicleJourneyClient.self] }
        set { self[VehicleJourneyClient.self] = newValue }
    }
}
