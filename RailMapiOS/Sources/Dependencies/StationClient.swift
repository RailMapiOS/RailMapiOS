//
//  StationClient.swift
//  RailMapiOS
//
//  Finds stations, and the trains that leave them.
//

import Dependencies
import DependenciesMacros
import Foundation

@DependencyClient
struct StationClient {
    var stations: @Sendable (_ text: String) async throws -> [TransitStation]
    var departures: @Sendable (_ station: TransitStation, _ day: Date) async throws -> [StationDeparture]
    var vehicleJourney: @Sendable (_ departure: StationDeparture) async throws -> VehicleJourney
}

extension StationClient: DependencyKey {
    static let liveValue: Self = {
        let router = TransitRouter.live
        return Self(
            stations: { try await router.stations(matching: $0) },
            departures: { try await router.departures(from: $0, on: $1) },
            vehicleJourney: { try await router.backend(for: $0.source).vehicleJourney(of: $0) }
        )
    }()
}

extension DependencyValues {
    var stationClient: StationClient {
        get { self[StationClient.self] }
        set { self[StationClient.self] = newValue }
    }
}
