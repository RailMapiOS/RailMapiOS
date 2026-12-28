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
    func vehicleJourneys(trainNumber: String, sources: [String]) async throws -> [VehicleJourney]

    // Find a train by its station
    func stations(matching text: String, sources: [String]) async throws -> [TransitStation]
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

/// Asks the same question everywhere at once, and joins the answers in order.
///
/// What fails does not hide the rest, unless nothing was found: then the answer
/// may be where the search failed.
func searchAll<Place: Sendable, Answer: Sendable>(
    _ places: [Place], _ search: @escaping @Sendable (Place) async throws -> [Answer]
) async throws -> [Answer] {
    let results = await withTaskGroup(of: (Int, Result<[Answer], any Error>).self) { group in
        for (index, place) in places.enumerated() {
            group.addTask {
                do { return (index, .success(try await search(place))) } catch { return (index, .failure(error)) }
            }
        }
        return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
    }
    var answers: [Answer] = [], errors: [any Error] = []
    for index in places.indices {
        switch results[index] {
        case .success(let found)?: answers += found
        case .failure(let error)?:
            LogManager.error("Search failed in one place: \(error.localizedDescription)", category: "transit")
            errors.append(error)
        case nil: break
        }
    }
    if answers.isEmpty, let error = errors.first { throw errors.count == places.count ? error : TransitError.incompleteSearch }
    return answers
}
