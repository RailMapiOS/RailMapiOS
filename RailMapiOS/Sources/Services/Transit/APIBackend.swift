//
//  APIBackend.swift
//  RailMapiOS
//
//  Answers through RailMapAPI.
//

import Foundation

struct APIBackend: TransitBackend {
    private let journeys: VehicleJourneyService
    private let realtime: RealtimeService
    private let geometry: RouteGeometryService

    init(baseURL: String = APIConfiguration.baseURL) {
        journeys = VehicleJourneyService(baseURL: baseURL)
        realtime = RealtimeService(baseURL: baseURL)
        geometry = RouteGeometryService(baseURL: baseURL)
    }

    func vehicleJourneys(trainNumber: String, source: String) async throws -> [VehicleJourney] {
        try await journeys.fetchVehicleJourneys(headsign: trainNumber, source: source).map { journey in
            var journey = journey
            journey.source = source
            return journey
        }
    }

    // RailMapAPI searches one network at a time.
    func vehicleJourneys(trainNumber: String) async throws -> [VehicleJourney] {
        try await vehicleJourneys(trainNumber: trainNumber, source: TransitNetwork.fallback.rawValue)
    }

    // RailMapAPI has no public route for stations yet.
    func stations(matching text: String) async throws -> [TransitStation] { throw TransitError.notSupported }
    func departures(from station: TransitStation, on day: Date) async throws -> [StationDeparture] { throw TransitError.notSupported }
    func vehicleJourney(of departure: StationDeparture) async throws -> VehicleJourney { throw TransitError.notSupported }

    func tripUpdate(tripID: String, source: String) async throws -> TripUpdateDTO? {
        try await realtime.fetchTripUpdate(tripID: tripID, source: source)
    }

    func vehiclePosition(tripID: String, source: String) async throws -> VehiclePositionDTO? {
        try await realtime.fetchVehiclePosition(tripID: tripID, source: source)
    }

    func alerts(source: String, tripID: String?) async throws -> [AlertDTO] {
        try await realtime.fetchAlerts(source: source, tripID: tripID)
    }

    func routeShape(trainNumber: String, source: String, tripID: String?) async throws -> TrainShapeResult {
        try await geometry.fetchRouteShape(trainNumber: trainNumber, source: source, tripID: tripID)
    }
}
