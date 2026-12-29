//
//  APIBackend.swift
//  RailMapiOS
//
//  Answers through RailMapAPI.
//

import Foundation

struct APIBackend: TransitBackend {
    private let baseURL: String
    private let load: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    private let realtime: RealtimeService
    private let geometry: RouteGeometryService

    init(
        baseURL: String = APIConfiguration.baseURL,
        load: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    ) {
        self.baseURL = baseURL
        self.load = load
        realtime = RealtimeService(baseURL: baseURL)
        geometry = RouteGeometryService(baseURL: baseURL)
    }

    // MARK: - Trains

    func vehicleJourneys(trainNumber: String, source: String) async throws -> [VehicleJourney] {
        try await vehicleJourneys(trainNumber: trainNumber, source: source, timeout: 20)
    }

    func vehicleJourneys(trainNumber: String, sources: [String]) async throws -> [VehicleJourney] {
        try await searchAll(sources) {
            try await vehicleJourneys(trainNumber: trainNumber, source: $0, timeout: Self.searchTimeout)
        }
    }

    private func vehicleJourneys(trainNumber: String, source: String, timeout: TimeInterval) async throws -> [VehicleJourney] {
        try await journeys("stop", trainNumber, source: source, timeout: timeout)
    }

    private func journeys(_ route: String, _ id: String, source: String, timeout: TimeInterval) async throws -> [VehicleJourney] {
        let answer: VehicleJourneys? = try await get([route, id], ["source": source], timeout: timeout)
        return (answer?.vehicleJourneys ?? []).map { journey in
            var journey = journey
            journey.source = source
            return journey
        }
    }

    // MARK: - Stations

    func stations(matching text: String, sources: [String]) async throws -> [TransitStation] {
        try await searchAll(sources) { source in
            let answer: StationsAnswer? = try await get(
                ["stations"], ["source": source, "q": text, "limit": "50"], timeout: Self.searchTimeout
            )
            return (answer?.stations ?? []).map {
                TransitStation(name: $0.name, stops: [source: [$0.id]], latitude: $0.lat, longitude: $0.lon, trainCount: $0.trainCount)
            }
        }
    }

    func departures(from station: TransitStation, on day: Date) async throws -> [StationDeparture] {
        // A station can have several ids in one network, with the same trains.
        let stations = station.stops.sorted { $0.key < $1.key }.flatMap { source, ids in ids.map { (source, $0) } }
        var known = Set<String>()
        let found = try await searchAll(stations) { source, id in try await departures(from: id, source: source, on: day) }
            .filter { known.insert($0.id).inserted }
        return StationDeparture.withoutDoubles(found)
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    /// Reads the whole day: the server gives 200 trains at a time.
    private func departures(from stationID: String, source: String, on day: Date) async throws -> [StationDeparture] {
        var departures: [StationDeparture] = []
        var start = "00:00"
        for _ in 0..<20 {
            let answer: DeparturesAnswer? = try await get(
                ["stations", stationID, "departures"],
                ["source": source, "date": day.isoDay, "from": start, "limit": "\(DeparturesAnswer.limit)"], timeout: 20
            )
            guard let answer else { break }
            departures += answer.departures.compactMap { StationDeparture($0, source: source, day: day, timeZone: answer.timezone) }
            // The next answer starts at the last minute of this one.
            guard answer.departures.count == DeparturesAnswer.limit, let last = answer.departures.last?.departureTime.prefix(5),
                  last != start else { break }
            start = String(last)
        }
        return departures
    }

    func vehicleJourney(of departure: StationDeparture) async throws -> VehicleJourney {
        guard let journey = try await journeys("trips", departure.tripID, source: departure.source, timeout: 20).first else {
            throw TransitError.trainNotFound
        }
        return journey
    }

    // MARK: - Live data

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

    // MARK: - Requests

    /// A search asks several networks. One that the server is still loading must
    /// not hold back the others.
    private static let searchTimeout: TimeInterval = 8

    /// - Returns: Nil when the server has no such train or station (404), or does
    ///   not have the network (400), as for Belgium without its key.
    private func get<Answer: Decodable>(_ path: [String], _ query: [String: String], timeout: TimeInterval) async throws -> Answer? {
        // A trip id can hold any character, even a slash.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        func encoded(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text }
        let items = query.sorted { $0.key < $1.key }.map { "\($0.key)=\(encoded($0.value))" }
        guard let url = URL(string: "\(baseURL)/\(path.map(encoded).joined(separator: "/"))?\(items.joined(separator: "&"))") else {
            throw ServiceError.invalidURL
        }
        var request = URLRequest.authorized(url)
        request.timeoutInterval = timeout
        let (data, response) = try await load(request)
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200...299: return try JSONDecoder().decode(Answer.self, from: data)
        case 400, 404: return nil
        default: throw ServiceError.serverError(response)
        }
    }
}

// MARK: - Answers

private struct StationsAnswer: Decodable {
    struct Station: Decodable {
        let id, name: String
        let lat, lon: Double?
        let trainCount: Int

        enum CodingKeys: String, CodingKey {
            case id, name, lat, lon
            case trainCount = "train_count"
        }
    }

    let stations: [Station]
}

private struct DeparturesAnswer: Decodable {
    /// The most that the server gives at once.
    static let limit = 200

    struct Departure: Decodable {
        let tripID, stopID, serviceDate, departureTime: String
        let trainNumber, operatorName: String?
        let nextStations: [String]

        enum CodingKeys: String, CodingKey {
            case tripID = "trip_id"
            case stopID = "stop_id"
            case serviceDate = "service_date"
            case departureTime = "departure_time"
            case trainNumber = "train_number"
            case operatorName = "operator"
            case nextStations = "next_stations"
        }
    }

    let timezone: String
    let departures: [Departure]
}

private extension StationDeparture {
    init?(_ departure: DeparturesAnswer.Departure, source: String, day: Date, timeZone: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: timeZone) ?? .france
        let clock = departure.departureTime.split(separator: ":").compactMap { Int($0) }
        var components = Calendar.current.dateComponents([.year, .month, .day], from: day)
        guard clock.count == 3 else { return nil }
        (components.hour, components.minute, components.second) = (clock[0], clock[1], clock[2])
        guard let date = calendar.date(from: components), let firstDay = Date(isoDay: departure.serviceDate) else { return nil }
        self.init(
            tripID: departure.tripID,
            source: source,
            stopID: departure.stopID,
            number: departure.trainNumber,
            company: TransitNetwork.company(source: source, stopID: departure.stopID, operatorName: departure.operatorName),
            date: date,
            time: departure.departureTime,
            firstDay: firstDay,
            nextStations: departure.nextStations
        )
    }
}
