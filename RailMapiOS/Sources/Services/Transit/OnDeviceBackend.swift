//
//  OnDeviceBackend.swift
//  RailMapiOS
//
//  Answers from the timetables of the operators, read by the app itself.
//

import Foundation
import OnDeviceTransit

struct OnDeviceBackend: TransitBackend {
    /// One for the whole app: it holds the timetables in memory.
    static let store = TimetableStore()

    let store: TimetableStore
    let sources: [String: TimetableSource]
    /// Live data and shapes are not read on the device yet.
    let following: any TransitBackend

    init(
        store: TimetableStore = Self.store,
        sources: [String: TimetableSource] = TimetableSource.all,
        following: any TransitBackend
    ) {
        self.store = store
        self.sources = sources
        self.following = following
    }

    private func timetable(_ source: String) async throws -> Timetable {
        guard let timetable = sources[source] else { throw TransitError.unknownNetwork(source) }
        return try await store.timetable(for: timetable)
    }

    func vehicleJourneys(trainNumber: String, source: String) async throws -> [VehicleJourney] {
        try await timetable(source).trips(number: trainNumber).map { VehicleJourney($0, source: source) }
    }

    func tripUpdate(tripID: String, source: String) async throws -> TripUpdateDTO? {
        try await following.tripUpdate(tripID: tripID, source: source)
    }

    func vehiclePosition(tripID: String, source: String) async throws -> VehiclePositionDTO? {
        try await following.vehiclePosition(tripID: tripID, source: source)
    }

    func alerts(source: String, tripID: String?) async throws -> [AlertDTO] {
        try await following.alerts(source: source, tripID: tripID)
    }

    func routeShape(trainNumber: String, source: String, tripID: String?) async throws -> TrainShapeResult {
        try await following.routeShape(trainNumber: trainNumber, source: source, tripID: tripID)
    }
}
