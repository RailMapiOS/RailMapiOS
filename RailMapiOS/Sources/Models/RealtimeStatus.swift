//
//  RealtimeStatus.swift
//  RailMapiOS
//
//  Per-journey aggregated real-time state (delay, platform, position, alerts).
//  Stored in AppFeature.State.realtimeUpdates keyed by Journey ID.
//

import CoreLocation
import Foundation

struct RealtimeStatus: Equatable, Sendable {
    /// Trip ID that the data was fetched for.
    let tripID: String

    /// Delay at the **departure** of the user's trip (seconds, signed).
    /// Positive = late, negative = early, nil = unknown.
    var departureDelaySeconds: Int?

    /// Delay at the **arrival** of the user's trip.
    var arrivalDelaySeconds: Int?

    /// Platform / quai assigned at the user's departure stop, when published.
    var departurePlatform: String?

    /// Whether the trip is canceled.
    var isCancelled: Bool = false

    /// Live vehicle position, if available.
    var vehicleCoordinate: CLLocationCoordinate2D?
    var vehicleBearing: Double?
    var vehicleSpeed: Double?
    /// When the vehicle was there, which can be well before the poll.
    var vehicleTimestamp: Date?

    /// Active alerts touching this trip.
    var alerts: [AlertDTO] = []

    /// All raw stop-time updates (for finer UI later).
    var stopUpdates: [StopTimeUpdateDTO] = []

    /// When this snapshot was last refreshed (used for staleness UI).
    var lastUpdated: Date

    static func == (lhs: RealtimeStatus, rhs: RealtimeStatus) -> Bool {
        lhs.tripID == rhs.tripID &&
        lhs.departureDelaySeconds == rhs.departureDelaySeconds &&
        lhs.arrivalDelaySeconds == rhs.arrivalDelaySeconds &&
        lhs.departurePlatform == rhs.departurePlatform &&
        lhs.isCancelled == rhs.isCancelled &&
        lhs.alerts == rhs.alerts &&
        lhs.stopUpdates == rhs.stopUpdates &&
        lhs.vehicleTimestamp == rhs.vehicleTimestamp &&
        coordEqual(lhs.vehicleCoordinate, rhs.vehicleCoordinate)
    }

    /// How long a position tells where the train is, and how late it runs.
    static let fixLifetime: TimeInterval = 5 * 60

    /// The last known position of the train, unless it is too old to be of use.
    func vehicleFix(at now: Date) -> VehicleFix? {
        guard let vehicleCoordinate else { return nil }
        let timestamp = vehicleTimestamp ?? lastUpdated
        guard now.timeIntervalSince(timestamp) < Self.fixLifetime else { return nil }
        return VehicleFix(coordinate: vehicleCoordinate, timestamp: timestamp, speed: vehicleSpeed)
    }

    /// Fills what this snapshot does not know from an earlier one.
    ///
    /// A poll can come back with less than the previous one: the operator drops
    /// a stop from `stop_time_update` once the train has passed it, and drops
    /// the whole trip shortly after arrival. Taking each snapshot at face value
    /// made a 40-minute delay vanish the moment the train arrived.
    ///
    /// Only "unknown" is filled — a reported value always wins, including a
    /// delay of 0 after a train has made up its time. Cancellation is carried
    /// over only when this snapshot has no trip update at all, since a trip
    /// update that is present and not cancelled means the train does run.
    func carryingForward(_ earlier: RealtimeStatus?) -> RealtimeStatus {
        guard let earlier, earlier.tripID == tripID else { return self }
        var merged = self
        if merged.arrivalDelaySeconds == nil { merged.arrivalDelaySeconds = earlier.arrivalDelaySeconds }
        if merged.departureDelaySeconds == nil { merged.departureDelaySeconds = earlier.departureDelaySeconds }
        if merged.departurePlatform == nil { merged.departurePlatform = earlier.departurePlatform }
        if merged.stopUpdates.isEmpty, !merged.isCancelled { merged.isCancelled = earlier.isCancelled }
        merged.stopUpdates = earlier.passedStops(before: stopUpdates) + stopUpdates
        if merged.vehicleCoordinate == nil, let fix = earlier.vehicleFix(at: lastUpdated) {
            merged.vehicleCoordinate = fix.coordinate
            merged.vehicleTimestamp = fix.timestamp
            merged.vehicleSpeed = fix.speed
            merged.vehicleBearing = earlier.vehicleBearing
        }
        return merged
    }

    /// The updates of the stops that come before those of a newer snapshot: the
    /// train has passed them. Without their delay, it would jump ahead on the map.
    private func passedStops(before newer: [StopTimeUpdateDTO]) -> [StopTimeUpdateDTO] {
        Array(stopUpdates.prefix { stop in
            // The id changes when the platform is announced, see `AppFeature.matchingStopUpdate`.
            AppFeature.matchingStopUpdate(in: newer, parentID: stop.stopID) == nil
                && !newer.contains { AppFeature.matchingStopUpdate(in: [stop], parentID: $0.stopID) != nil }
        })
    }

    private static func coordEqual(_ a: CLLocationCoordinate2D?, _ b: CLLocationCoordinate2D?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case (let x?, let y?): return x.latitude == y.latitude && x.longitude == y.longitude
        default: return false
        }
    }
}
