//
//  OnDeviceBackend.swift
//  RailMapiOS
//
//  Answers from the open data of the operators, read by the app itself.
//

import CoreLocation
import Foundation
import OnDeviceTransit

struct OnDeviceBackend: TransitBackend {
    /// One of each for the whole app: they hold the data in memory.
    static let store = TimetableStore()
    static let liveStore = LiveStore()

    let store: TimetableStore
    let liveStore: LiveStore
    let sources: [String: TimetableSource]
    let router: RailRouter

    init(
        store: TimetableStore = Self.store,
        liveStore: LiveStore = Self.liveStore,
        sources: [String: TimetableSource] = TimetableSource.all,
        router: RailRouter = RailRouter()
    ) {
        self.store = store
        self.liveStore = liveStore
        self.sources = sources
        self.router = router
    }

    static func freeMemory() async {
        await store.freeMemory()
        await liveStore.freeMemory()
    }

    private func network(_ source: String) throws -> TimetableSource {
        guard let network = sources[source] else { throw TransitError.unknownNetwork(source) }
        return network
    }

    private func timetable(_ source: String) async throws -> Timetable {
        try await store.timetable(for: network(source))
    }

    func vehicleJourneys(trainNumber: String, source: String) async throws -> [VehicleJourney] {
        try await timetable(source).trips(number: trainNumber).map { VehicleJourney($0, source: source) }
    }

    func vehicleJourneys(trainNumber: String) async throws -> [VehicleJourney] {
        let names = searchedSources, read = try await timetables(names)
        let journeys = read.flatMap { source, timetable in
            timetable.trips(number: trainNumber).map { VehicleJourney($0, source: source) }
        }
        // The train may be in a timetable that could not be read.
        if journeys.isEmpty, read.count < names.count { throw TransitError.incompleteSearch }
        return journeys
    }

    // MARK: - All networks

    /// Those to search when nothing tells the network. SNCF publishes its trains
    /// three times: one is enough.
    private var searchedSources: [String] {
        [TransitNetwork.sncfTER, .trenitaliaFrance, .eurostar, .renfe].map(\.rawValue).filter { sources[$0] != nil }
    }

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

    // MARK: - Stations

    func stations(matching text: String) async throws -> [TransitStation] {
        Self.stations(matching: text, in: try await timetables(searchedSources))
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

    // MARK: - Live data

    func tripUpdate(tripID: String, source: String) async throws -> TripUpdateDTO? {
        let network = try network(source)
        // Delays are worth showing even if the timetable cannot be read.
        let timetable = try? await store.timetable(for: network)
        return try await liveStore.trip(tripID, from: network.live, timetable: timetable).map(TripUpdateDTO.init)
    }

    func vehiclePosition(tripID: String, source: String) async throws -> VehiclePositionDTO? {
        try await liveStore.position(ofTrip: tripID, from: network(source).live).map(VehiclePositionDTO.init)
    }

    func alerts(source: String, tripID: String?) async throws -> [AlertDTO] {
        // The language of the device, even if the app is not translated in it.
        let locale = Locale.preferredLanguages.first.map(Locale.init(identifier:)) ?? .current
        return try await liveStore.alerts(from: network(source).live, aboutTrip: tripID, locale: locale).map(AlertDTO.init)
    }

    // MARK: - Shapes

    func routeShape(trainNumber: String, source: String, tripID: String?) async throws -> TrainShapeResult {
        // Trains that share a number do not all stop at the same stations, or go as
        // far. Without the exact trip, the map uses the stops of the saved journey.
        guard let tripID, let path = try await timetable(source).path(ofTrip: tripID) else { throw TransitError.trainNotFound }
        if path.shape.count >= 2 { return TrainShapeResult(path.shape, shapeSource: "gtfs") }
        return TrainShapeResult(try await router.path(through: path.stops), shapeSource: "signal-osrm")
    }
}

extension TrainShapeResult {
    init(_ points: [GeoPoint], shapeSource: String) {
        self.init(
            coordinates: points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) },
            shapeSource: shapeSource
        )
    }
}
