//
//  RailRouter.swift
//  OnDeviceTransit
//

import Foundation

/// A place on the map.
public struct GeoPoint: Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Finds the tracks between stations, with the public router of signal.eu.org.
///
/// Most networks do not publish the shape of their trips.
public struct RailRouter: Sendable {
    public enum RouterError: Error, Equatable {
        /// No track goes through these stations.
        case noRoute
        case unavailable(status: Int)
    }

    private let download: LiveStore.Download
    /// Enough to follow a train, and short enough for an address.
    private static let maximumStops = 25

    public init(download: @escaping LiveStore.Download = { try await URLSession.shared.data(for: $0) }) {
        self.download = download
    }

    /// The tracks a train takes to go through stops, from the first to the last.
    ///
    /// The position of some stations is on a siding that leads nowhere, such as
    /// Bordeaux Saint-Jean, and the router then refuses the whole trip. It is
    /// asked again with a place next to the station, or without the station.
    public func path(through stops: [GeoPoint]) async throws -> [GeoPoint] {
        guard stops.count >= 2 else { throw RouterError.noRoute }
        let stops = Self.sample(stops)
        if let path = try await route(through: stops) { return Self.join(path, to: stops) }

        let places = try await reachablePlaces(of: stops)
        guard let path = try await route(through: places) else { throw RouterError.noRoute }
        return Self.join(path, to: stops)
    }

    /// The stops the router can link, or places next to them.
    private func reachablePlaces(of stops: [GeoPoint]) async throws -> [GeoPoint] {
        let last = stops.count - 1
        var places = [GeoPoint?](repeating: nil, count: stops.count)

        // Two stops that are linked are on the network: the others are compared with them.
        var first = 0
        for (start, end) in (0..<last).map({ ($0, $0 + 1) }) + [(0, last)] where try await areLinked(stops[start], stops[end]) {
            (places[start], places[end]) = (stops[start], stops[end])
            first = start
            break
        }
        if places[first] == nil {
            // Such as Paris to Bordeaux without a stop.
            if let place = try await place(near: stops[last], linkedBy: { (stops[0], $0) }) {
                (places[0], places[last]) = (stops[0], place)
            } else if let place = try await place(near: stops[0], linkedBy: { ($0, stops[last]) }) {
                (places[0], places[last]) = (place, stops[last])
            } else {
                throw RouterError.noRoute
            }
        }

        var previous = places[first]!
        for stop in (first + 1)...last {
            if places[stop] == nil { places[stop] = try await place(near: stops[stop], linkedBy: { (previous, $0) }) }
            previous = places[stop] ?? previous
        }
        var next = places[first]!
        for stop in (0..<first).reversed() {
            places[stop] = try await place(near: stops[stop], linkedBy: { ($0, next) })
            next = places[stop] ?? next
        }
        return places.compactMap(\.self)
    }

    /// The stop, or a place around it, that the router can link to another one.
    private func place(near stop: GeoPoint, linkedBy leg: (GeoPoint) -> (GeoPoint, GeoPoint)) async throws -> GeoPoint? {
        for place in [stop] + Self.around(stop) {
            let (start, end) = leg(place)
            if try await areLinked(start, end) { return place }
        }
        return nil
    }

    private func areLinked(_ start: GeoPoint, _ end: GeoPoint) async throws -> Bool {
        try await route(through: [start, end]) != nil
    }

    /// Nil when there is no way.
    private func route(through points: [GeoPoint]) async throws -> [GeoPoint]? {
        // Never in the form 1e-05, which the router does not read.
        let list = points.map { String(format: "%.6f,%.6f", locale: Locale(identifier: "en_US_POSIX"), $0.longitude, $0.latitude) }
        // A train may leave a station the way it came. Otherwise, the router adds
        // detours to turn around: 132 km instead of 89 from Marseille to Hyères.
        let options = "overview=full&geometries=geojson&continue_straight=false"
        guard let url = URL(string: "https://signal.eu.org/osm/eu/route/v1/train/\(list.joined(separator: ";"))?\(options)") else { throw RouterError.noRoute }

        let (data, response) = try await download(URLRequest(url: url, timeoutInterval: 20))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw RouterError.unavailable(status: status) }
        switch answer.code {
        case "Ok":
            let path = answer.routes?.first?.geometry.coordinates.filter { $0.count >= 2 } ?? []
            return path.count >= 2 ? path.map { GeoPoint(latitude: $0[1], longitude: $0[0]) } : nil
        case "NoRoute", "NoSegment": return nil
        default: throw RouterError.unavailable(status: status)
        }
    }

    private struct Answer: Decodable {
        struct Route: Decodable { let geometry: Geometry }
        struct Geometry: Decodable { let coordinates: [[Double]] }

        let code: String
        let routes: [Route]?
    }

    /// The first stop, the last one, and others at regular intervals.
    private static func sample(_ stops: [GeoPoint]) -> [GeoPoint] {
        guard stops.count > maximumStops else { return stops }
        let step = Double(stops.count - 1) / Double(maximumStops - 1)
        return (0..<maximumStops).map { stops[Int((Double($0) * step).rounded())] }
    }

    /// Adds a straight line to the first and last stops, when the tracks end far from them.
    private static func join(_ path: [GeoPoint], to stops: [GeoPoint]) -> [GeoPoint] {
        func isFar(_ first: GeoPoint, _ second: GeoPoint) -> Bool {
            let east = (first.longitude - second.longitude) * cos(first.latitude * .pi / 180)
            return hypot(first.latitude - second.latitude, east) > 0.005 // About 500 m
        }
        return (isFar(path[0], stops[0]) ? [stops[0]] : []) + path
            + (isFar(path[path.count - 1], stops[stops.count - 1]) ? [stops[stops.count - 1]] : [])
    }

    /// Four points at about 100 m: other tracks of the same station.
    private static func around(_ point: GeoPoint) -> [GeoPoint] {
        let north = 0.001, east = north / max(0.1, cos(point.latitude * .pi / 180))
        return [(-north, 0), (0, east), (north, 0), (0, -east)].map {
            GeoPoint(latitude: point.latitude + $0.0, longitude: point.longitude + $0.1)
        }
    }
}
