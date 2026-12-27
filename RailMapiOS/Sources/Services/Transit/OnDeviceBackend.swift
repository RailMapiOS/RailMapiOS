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

    // MARK: - Stations

    /// SNCF publishes its trains three times: one is enough.
    private static let stationSources: [TransitNetwork] = [.sncfTER, .trenitaliaFrance, .eurostar, .renfe]

    /// Reads several timetables at once. One that cannot be downloaded does not
    /// hide the others, unless there is nothing else.
    private func timetables(_ names: [String]) async throws -> [(source: String, timetable: Timetable)] {
        let results = await withTaskGroup(of: (String, Result<Timetable, any Error>).self) { group in
            for name in names {
                group.addTask {
                    do { return (name, .success(try await timetable(name))) } catch { return (name, .failure(error)) }
                }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
        for case (let name, .failure(let error)) in results {
            LogManager.error("No timetable for \(name): \(error.localizedDescription)", category: "timetable")
        }
        let read = names.compactMap { name in (try? results[name]?.get()).map { (source: name, timetable: $0) } }
        if read.isEmpty, case .failure(let error)? = results.values.first { throw error }
        return read
    }

    func stations(matching text: String) async throws -> [TransitStation] {
        let names = Self.stationSources.map(\.rawValue).filter { sources[$0] != nil }
        return Self.stations(matching: text, in: try await timetables(names))
    }

    static func stations(matching text: String, in timetables: [(source: String, timetable: Timetable)]) -> [TransitStation] {
        // One station can have several names: gather those at the same place.
        var places: [TimetableStation] = []
        for (_, timetable) in timetables {
            for station in timetable.stations(matching: text).sorted(by: { $0.trainCount > $1.trainCount }) {
                let isKnown = places.contains { place in
                    guard let latitude = place.latitude, let longitude = place.longitude else { return false }
                    return station.isNear(latitude: latitude, longitude: longitude)
                }
                if !isKnown { places.append(station) }
            }
        }

        let start = text.searchWords.first ?? ""
        return places.map { place -> (station: TransitStation, startsWithText: Bool, trainCount: Int) in
            var stops: [String: [String]] = [:]
            var trainCount = 0
            for (source, timetable) in timetables {
                guard let latitude = place.latitude, let longitude = place.longitude else { continue }
                for station in timetable.stations(nearLatitude: latitude, longitude: longitude) {
                    stops[source, default: []] += station.stopIDs
                    trainCount += station.trainCount
                }
            }
            return (
                TransitStation(name: place.name, stops: stops),
                place.name.searchWords.first?.hasPrefix(start) ?? false,
                trainCount
            )
        }
        .filter { $0.trainCount > 0 }
        .sorted { ($0.startsWithText ? 1 : 0, $0.trainCount) > ($1.startsWithText ? 1 : 0, $1.trainCount) }
        .prefix(20)
        .map(\.station)
    }

    func departures(from station: TransitStation, on day: Date) async throws -> [StationDeparture] {
        let isoDay = day.isoDay
        return try await timetables(station.stops.keys.sorted()).flatMap { source, timetable in
            timetable.departures(fromStops: station.stops[source] ?? [], on: isoDay).map {
                StationDeparture($0, source: source)
            }
        }
        .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    func vehicleJourney(of departure: StationDeparture) async throws -> VehicleJourney {
        guard let trip = try await timetable(departure.source).trip(id: departure.tripID, on: departure.firstDay.isoDay) else {
            throw TransitError.trainNotFound
        }
        return VehicleJourney(trip, source: departure.source)
    }

    // MARK: - Live data and shapes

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
