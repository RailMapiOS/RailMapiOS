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
    // Find a train
    func vehicleJourneys(trainNumber: String, source: String) async throws -> [VehicleJourney]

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
}
