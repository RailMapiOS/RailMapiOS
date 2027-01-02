//
//  PositionEstimator.swift
//  RailMapiOS
//
//  Estimates where a train is now: it stands at a station from its arrival to
//  its departure, and moves in a straight line between two stations.
//
//  The times are those of the timetable, corrected by what GTFS-RT says of some
//  of the stops, then by the last known position of the train, if any.
//

import CoreLocation
import Foundation

/// Where a train really was, and when.
struct VehicleFix: Equatable, Sendable {
    let coordinate: CLLocationCoordinate2D
    let timestamp: Date
    /// In metres per second. Nil when the network does not say.
    var speed: Double?

    static func == (lhs: VehicleFix, rhs: VehicleFix) -> Bool {
        lhs.coordinate.latitude == rhs.coordinate.latitude &&
        lhs.coordinate.longitude == rhs.coordinate.longitude &&
        lhs.timestamp == rhs.timestamp &&
        lhs.speed == rhs.speed
    }
}

struct PositionEstimator: Sendable {

    struct Estimate: Equatable, Sendable {
        let coordinate: CLLocationCoordinate2D
        let bearing: Double
    }

    /// The passage of the train at a place, delays included.
    private struct Call {
        let coord: CLLocationCoordinate2D
        var arrival: Date
        var departure: Date
        var status: String?
    }

    /// The train seen between a stop and the next one.
    private struct Leg {
        /// The stop it comes from.
        let index: Int
        /// From the straight line between both stops.
        let distance: CLLocationDistance
        let delay: TimeInterval
    }

    /// Within this distance of a station, a train that does not move is at the platform.
    private static let stationRadius: CLLocationDistance = 300
    /// How long a train seen at the platform after its departure time is kept
    /// there: until the next poll says more, rather than leaving and coming back.
    private static let holdAtPlatform: TimeInterval = 30

    /// Estimates the current position of a journey based on stop times.
    ///
    /// The estimate is confined to the leg the user actually travels (their
    /// boarding stop → their alighting stop). `journey.stops` holds the train's
    /// whole run, which is usually longer at one or both ends, and the rendered
    /// polyline only covers the user's leg: interpolating over the full run put
    /// the marker outside the polyline, where snapping pinned it to an endpoint
    /// and it sat there, apparently frozen.
    ///
    /// - Parameters:
    ///   - journey: persisted Journey with at least 2 stops with coordinates and times.
    ///   - now: reference time (use `Date()` in production, mockable for tests).
    ///   - stopUpdates: optional GTFS-RT delays applied per stop.
    ///   - fix: the last known position of the train, on the user's leg.
    /// - Returns: an `Estimate` or `nil` if the journey is outside its travel window.
    func estimate(
        journey: Journey,
        now: Date = Date(),
        stopUpdates: [StopTimeUpdateDTO] = [],
        fix: VehicleFix? = nil
    ) -> Estimate? {
        // Delays apply to the *whole* trip, before narrowing to the user's leg:
        // one announced upstream of their boarding stop still propagates onto it.
        // The leg is exactly what the map draws, see `MapService.generateTrainRoutes`.
        var calls = Self.travelledLeg(of: Self.calls(of: journey.stops ?? [], updates: stopUpdates))
        guard calls.count >= 2 else { return nil }
        if let fix { calls = Self.correct(calls, with: fix, now: now) }

        for (previous, next) in zip(calls, calls.dropFirst()) {
            // Standing at the platform, facing the next station.
            if now < previous.departure {
                return Estimate(coordinate: previous.coord, bearing: BearingMath.bearing(from: previous.coord, to: next.coord))
            }
            if now <= next.arrival { return Self.estimate(between: previous, and: next, at: now) }
        }

        // After arrival: nothing to estimate. A train whose position is known stays there.
        guard fix != nil else { return nil }
        let end = calls[calls.count - 1].coord
        return Estimate(coordinate: end, bearing: BearingMath.bearing(from: calls[calls.count - 2].coord, to: end))
    }

    private static func estimate(between previous: Call, and next: Call, at now: Date) -> Estimate {
        let (start, end) = (previous.coord, next.coord)
        let duration = next.arrival.timeIntervalSince(previous.departure)
        let fraction = duration > 0 ? max(0, min(1, now.timeIntervalSince(previous.departure) / duration)) : 1
        return Estimate(
            coordinate: CLLocationCoordinate2D(
                latitude: start.latitude + fraction * (end.latitude - start.latitude),
                longitude: start.longitude + fraction * (end.longitude - start.longitude)
            ),
            bearing: BearingMath.bearing(from: start, to: end)
        )
    }

    // MARK: - Times

    /// When the train arrives at each stop and leaves it, delays included.
    ///
    /// Networks often give some of the stops only: the delay at a stop applies to
    /// those that follow, until another one is given. A train that arrives early
    /// still leaves on time, unless the network says otherwise.
    private static func calls(of stops: [Stop], updates: [StopTimeUpdateDTO]) -> [Call] {
        // Sorted by *scheduled* time: delays may not preserve order.
        let scheduled = stops.compactMap { stop -> (stop: Stop, call: Call)? in
            guard let latitude = stop.stopinfo?.latitude, let longitude = stop.stopinfo?.longitude,
                  let arrival = stop.arrivalTimeUTC ?? stop.departureTimeUTC,
                  let departure = stop.departureTimeUTC ?? stop.arrivalTimeUTC
            else { return nil }
            let coord = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
            return (stop, Call(coord: coord, arrival: arrival, departure: departure, status: stop.status?.lowercased()))
        }
        .sorted { $0.call.departure < $1.call.departure }

        var delay: TimeInterval = 0
        var previousDeparture = Date.distantPast
        return scheduled.map { stop, call in
            let update = stop.stopinfo?.id.flatMap { AppFeature.matchingStopUpdate(in: updates, parentID: $0) }
            let arrivalDelay = update?.arrivalDelay.map(TimeInterval.init)
                ?? update?.arrivalTime?.timeIntervalSince(call.arrival)
                ?? delay
            let departureDelay = update?.departureDelay.map(TimeInterval.init)
                ?? update?.departureTime?.timeIntervalSince(call.departure)
                ?? max(0, arrivalDelay)
            delay = departureDelay

            // A train cannot arrive before it left the previous stop.
            let arrival = max(call.arrival.addingTimeInterval(arrivalDelay), previousDeparture)
            // 1 is SKIPPED: the train goes through without stopping.
            let departure = update?.scheduleRelationship == 1
                ? arrival
                : max(call.departure.addingTimeInterval(departureDelay), arrival)
            previousDeparture = departure
            return Call(coord: call.coord, arrival: arrival, departure: departure, status: call.status)
        }
    }

    /// The slice of the run between the stop the user boards at (`departure`)
    /// and the one they get off at (`arrival`). Every other stop carries an
    /// empty status — see `DateRow.toNewJourneyModel`.
    ///
    /// Falls back to the whole run when the markers are missing or inverted, so
    /// a malformed journey still yields a position rather than none.
    private static func travelledLeg(of run: [Call]) -> [Call] {
        guard let depIdx = run.firstIndex(where: { $0.status == "departure" }),
              let arrIdx = run.lastIndex(where: { $0.status == "arrival" }),
              depIdx < arrIdx
        else { return run }
        return Array(run[depIdx...arrIdx])
    }

    // MARK: - Known position

    /// Restarts the trip from where the train was seen, and moves the times that
    /// follow by how late or early it was there.
    ///
    /// Networks give a position every 30 seconds at best: this is what keeps the
    /// train moving from one to the next.
    private static func correct(_ calls: [Call], with fix: VehicleFix, now: Date) -> [Call] {
        // The clock of the network can be ahead of the phone's.
        let time = min(fix.timestamp, now)

        if (fix.speed ?? 0) < 1, let index = calls.firstIndex(where: { distance($0.coord, fix.coordinate) < stationRadius }) {
            var call = calls[index]
            let isLate = time > call.departure
            let departure = isLate ? time.addingTimeInterval(holdAtPlatform) : call.departure
            let delay = departure.timeIntervalSince(call.departure)
            call.arrival = time
            call.departure = departure
            return [call] + calls[(index + 1)...].map { delayed($0, by: delay) }
        }

        // Between which stops? The line can turn back at a station, and pass twice
        // near the same place: then the times tell which passage it is.
        let legs = calls.indices.dropLast().compactMap { index -> Leg? in
            let (start, end) = (calls[index], calls[index + 1])
            guard let snap = BearingMath.snap(point: fix.coordinate, to: [start.coord, end.coord]) else { return nil }
            let (done, left) = (distance(start.coord, fix.coordinate), distance(fix.coordinate, end.coord))
            let fraction = done + left > 0 ? done / (done + left) : 0
            let expected = start.departure.addingTimeInterval(fraction * end.arrival.timeIntervalSince(start.departure))
            return Leg(index: index, distance: snap.distanceMeters, delay: time.timeIntervalSince(expected))
        }
        let closest = legs.map(\.distance).min() ?? 0
        guard let leg = legs.filter({ $0.distance <= closest + 500 }).min(by: { abs($0.delay) < abs($1.delay) }) else { return calls }

        var following = Array(calls[(leg.index + 1)...])
        if leg.delay > 0 {
            following = following.map { delayed($0, by: leg.delay) }
        } else {
            // Early: it waits at the next station for its departure time.
            following[0].arrival.addTimeInterval(leg.delay)
        }
        return [Call(coord: fix.coordinate, arrival: time, departure: time)] + following
    }

    private static func delayed(_ call: Call, by delay: TimeInterval) -> Call {
        var call = call
        call.arrival.addTimeInterval(delay)
        call.departure.addTimeInterval(delay)
        return call
    }

    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> CLLocationDistance {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }
}
