//
//  TransitBackend.swift
//  RailMapiOS
//
//  What the app asks about trains, whoever answers.
//

import Foundation

/// Answers questions about the trains of a network.
///
/// The screens never use it directly: they go through the TCA clients, which
/// ask `TransitRouter` for the backend of the network at hand.
protocol TransitBackend: Sendable {
    // Find a train by its number
    func vehicleJourneys(trainNumber: String, source: String) async throws -> [VehicleJourney]
    /// When nothing tells the network: the same number can be a train in several.
    func vehicleJourneys(trainNumber: String) async throws -> [VehicleJourney]

    // Find a train by its station, in all the networks of the backend
    func stations(matching text: String) async throws -> [TransitStation]
    func departures(from station: TransitStation, on day: Date) async throws -> [StationDeparture]
    func vehicleJourney(of departure: StationDeparture) async throws -> VehicleJourney

    // Follow it
    func tripUpdate(tripID: String, source: String) async throws -> TripUpdateDTO?
    func vehiclePosition(tripID: String, source: String) async throws -> VehiclePositionDTO?
    func alerts(source: String, tripID: String?) async throws -> [AlertDTO]
    func routeShape(trainNumber: String, source: String, tripID: String?) async throws -> TrainShapeResult
}

enum TransitError: Error, Equatable {
    /// The policy sends this network to a backend the app does not have.
    case backendUnavailable(BackendChoice, source: String)
    /// The backend does not have this network.
    case unknownNetwork(String)
    /// The backend cannot do this yet.
    case notSupported
    /// Nothing was found, but a network could not be searched.
    case incompleteSearch
    /// The train is no longer in the timetable.
    case trainNotFound
}
