//
//  LiveStore.swift
//  OnDeviceTransit
//

import Foundation
import LocomoSwiftRT

/// Where a network says what its trains are doing.
public struct LiveSource: Hashable, Sendable {
    public var tripUpdates: URL?
    public var positions: URL?
    public var alerts: URL?
    /// How long an answer is good for, in seconds.
    public var interval: TimeInterval

    /// Alerts last for hours, and weigh as much as delays.
    static let alertsInterval: TimeInterval = 600

    public init(tripUpdates: URL? = nil, positions: URL? = nil, alerts: URL? = nil, interval: TimeInterval = 120) {
        self.tripUpdates = tripUpdates
        self.positions = positions
        self.alerts = alerts
        self.interval = interval
    }
}

/// Where a train is.
public struct LivePosition: Equatable, Sendable {
    public let tripID: String?
    public let vehicleID: String
    public let latitude: Double?
    public let longitude: Double?
    public let bearing: Float?
    public let speed: Float?
    public let currentStopSequence: UInt32?
    public let currentStatus: Int
    public let timestamp: Date?
    public let occupancyStatus: Int?
}

/// A message to passengers.
public struct LiveAlert: Equatable, Sendable {
    public struct Period: Equatable, Sendable {
        public let start: Date?
        public let end: Date?
    }

    /// What the message is about.
    public struct Entity: Equatable, Sendable {
        public let agencyID: String?
        public let routeID: String?
        public let routeType: Int32?
        public let tripID: String?
        public let stopID: String?
        public let directionID: UInt32?
    }

    public let id: String
    public let cause: Int?
    public let effect: Int?
    public let url: String?
    public let header: String?
    public let description: String?
    public let periods: [Period]
    public let entities: [Entity]
}

/// Downloads live data, once for all the trains that are followed.
///
/// A network publishes one file for all its trains. The app asks for each train
/// several times a minute: most answers come from the last file.
public actor LiveStore {
    public typealias Download = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let now: @Sendable () -> Date
    private let download: Download
    private var latest: [URL: (feed: RealtimeFeed, date: Date)] = [:]
    private var downloads: [URL: Task<RealtimeFeed, any Error>] = [:]

    public init(
        now: @escaping @Sendable () -> Date = { Date() },
        download: @escaping Download = { try await URLSession.shared.data(for: $0) }
    ) {
        self.now = now
        self.download = download
    }

    /// Nil when the network says nothing of the trip.
    ///
    /// - Parameter timetable: Without it, stops are given as the network does.
    public func trip(_ id: String, from source: LiveSource, timetable: Timetable?) async throws -> LiveTrip? {
        guard let url = source.tripUpdates else { return nil }
        let updates = try await feed(at: url, for: source.interval).tripUpdates
        let timetable = timetable ?? .empty, now = now()
        let update = updates.first { $0.tripID == id } ?? timetable.update(replacing: id, in: updates, now: now)
        return update.map { timetable.liveTrip($0, now: now) }
    }

    public func position(ofTrip id: String, from source: LiveSource) async throws -> LivePosition? {
        guard let url = source.positions else { return nil }
        let positions = try await feed(at: url, for: source.interval).vehiclePositions
        return positions.first { $0.tripID == id }.map(LivePosition.init)
    }

    /// - Parameter locale: The language of the passenger. Networks translate some messages.
    public func alerts(from source: LiveSource, aboutTrip id: String?, locale: Locale) async throws -> [LiveAlert] {
        guard let url = source.alerts else { return [] }
        return try await feed(at: url, for: LiveSource.alertsInterval).serviceAlerts
            .filter { alert in id == nil || alert.informedEntities.contains { $0.tripID == id } }
            .map { LiveAlert($0, locale: locale) }
    }

    public func freeMemory() {
        latest.removeAll()
    }

    private func feed(at url: URL, for interval: TimeInterval) async throws -> RealtimeFeed {
        if let latest = latest[url], now().timeIntervalSince(latest.date) < interval { return latest.feed }
        if let download = downloads[url] { return try await download.value }

        let task = Task { [download] in
            let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            let (data, response) = try await download(request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else { throw TimetableStore.StoreError.downloadFailed(status: status) }
            return try ProtobufFeedMessageDecoder().decode(data)
        }
        downloads[url] = task
        defer { downloads[url] = nil }
        let feed = try await task.value
        latest[url] = (feed, now())
        return feed
    }
}

extension LivePosition {
    init(_ position: RealtimeVehiclePosition) {
        tripID = position.tripID
        vehicleID = position.vehicleID ?? ""
        latitude = position.latitude
        longitude = position.longitude
        bearing = position.bearing
        speed = position.speed
        currentStopSequence = position.currentStopSequence
        currentStatus = position.currentStatus.rawValue
        timestamp = position.timestamp
        occupancyStatus = position.occupancyStatus?.rawValue
    }
}

extension LiveAlert {
    init(_ alert: RealtimeServiceAlert, locale: Locale) {
        id = alert.alertID
        cause = alert.cause?.rawValue
        effect = alert.effect?.rawValue
        url = alert.url?.text(for: locale)
        header = alert.headerText?.text(for: locale)
        description = alert.descriptionText?.text(for: locale)
        periods = alert.activePeriods.map { Period(start: $0.start, end: $0.end) }
        entities = alert.informedEntities.map {
            Entity(
                agencyID: $0.agencyID, routeID: $0.routeID, routeType: $0.routeType,
                tripID: $0.tripID, stopID: $0.stopID, directionID: $0.directionID
            )
        }
    }
}
