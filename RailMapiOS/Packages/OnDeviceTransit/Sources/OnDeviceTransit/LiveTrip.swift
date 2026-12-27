//
//  LiveTrip.swift
//  OnDeviceTransit
//

import Foundation
import LocomoSwiftGTFS
import LocomoSwiftRT

/// What a network says of a train now.
public struct LiveTrip: Equatable, Sendable {
    public let tripID: String
    public let routeID: String?
    /// The values of GTFS Realtime: 0 is scheduled, 1 added, 3 canceled.
    public let scheduleRelationship: Int
    public let delay: Int32?
    public let timestamp: Date?
    public let vehicleID: String?
    public let stops: [LiveStop]
}

/// What a network says of the passage of a train at a station.
public struct LiveStop: Equatable, Sendable {
    /// The stop of the timetable, even when the train is sent to another platform.
    public let stopID: String
    public let stopSequence: UInt32?
    /// In seconds. Negative when the train is early.
    public let arrivalDelay: Int32?
    public let arrivalTime: Date?
    public let departureDelay: Int32?
    public let departureTime: Date?
    /// The values of GTFS Realtime: 0 is scheduled, 1 skipped, 2 no data.
    public let scheduleRelationship: Int
    public let platform: String?
}

extension Timetable {

    /// Completes what a network says of a train with its timetable.
    ///
    /// Networks send as little as they can. Eurostar gives the rank of a stop
    /// without its id, and Renfe the delay at the next stop only, which applies
    /// to those that follow.
    func liveTrip(_ update: RealtimeTripUpdate, now: Date) -> LiveTrip {
        let tripID = update.tripID ?? ""
        var stops: [LiveStop]?
        if let trip = schedule.trip(tripID) { stops = liveStops(of: trip, update, now: now) }
        return LiveTrip(
            tripID: tripID,
            routeID: update.routeID,
            scheduleRelationship: update.scheduleRelationship?.rawValue ?? 0,
            delay: update.delay,
            timestamp: update.timestamp,
            vehicleID: update.vehicleID,
            // A train that is not in the timetable: all there is is what the network says.
            stops: stops ?? update.stopTimeUpdates.map { LiveStop($0, platform: platform($0)) }
        )
    }

    /// The update of the train that has the same number, for a trip the network does not mention.
    ///
    /// SNCF replaces a trip by another one when a train is modified for some days.
    func update(replacing id: String, in updates: [RealtimeTripUpdate], now: Date) -> RealtimeTripUpdate? {
        guard let trip = schedule.trip(id), let number = schedule.number(ofTrip: trip) else { return nil }
        // The trip must skip today, between two days it runs. If it runs today, the
        // other one is another train. Eurostar has one trip a day: that of tomorrow
        // is not late yet.
        let days = schedule.days(ofTrip: trip), today = ServiceDate(now, in: feedTimeZone)
        guard let first = days.first, let last = days.last, first < today, today < last, !schedule.runs(trip, on: today) else {
            return nil
        }

        let others = Set(schedule.trips(numbered: number).map { schedule.tripIDs[$0] })
        return updates.first { $0.tripID.map(others.contains) ?? false }
    }

    private func liveStops(of trip: Int, _ update: RealtimeTripUpdate, now: Date) -> [LiveStop]? {
        let stops = predictions(of: trip, update, now: now)
        guard !stops.isEmpty else { return nil }
        let bySequence = Dictionary(
            update.stopTimeUpdates.compactMap { stop in stop.stopSequence.map { (UInt($0), stop) } },
            uniquingKeysWith: { first, _ in first }
        )
        let byID = Dictionary(
            update.stopTimeUpdates.compactMap { stop in stop.stopID.map { ($0, stop) } },
            uniquingKeysWith: { first, _ in first }
        )
        // Stops added on the day are not in the timetable.
        let stopIDs = Set(stops.compactMap(\.stopTime?.stopID)), sequences = Set(stops.map(\.id.stopSequenceNumber))
        let added = update.stopTimeUpdates.filter { stop in
            !(stop.stopID.map(stopIDs.contains) ?? false) && !(stop.stopSequence.map { sequences.contains(UInt($0)) } ?? false)
        }
        return stops.compactMap { stop in
            let numbered = bySequence[stop.id.stopSequenceNumber]
            // The id wins: some networks number stops differently in both files.
            let own = stop.stopTime.flatMap { byID[$0.stopID] } ?? numbered
            // Nothing is known of the stops before the first one it talks about.
            guard own != nil || stop.estimatedArrival != nil || stop.estimatedDeparture != nil else { return nil }
            return LiveStop(
                stopID: stop.stopTime?.stopID ?? stop.stopID,
                stopSequence: own?.stopSequence ?? UInt32(stop.id.stopSequenceNumber),
                arrivalDelay: own?.arrivalDelay ?? stop.arrivalDelay.map { Int32($0) },
                arrivalTime: own?.arrivalTime ?? stop.estimatedArrival,
                departureDelay: own?.departureDelay ?? stop.departureDelay.map { Int32($0) },
                departureTime: own?.departureTime ?? stop.estimatedDeparture,
                scheduleRelationship: own?.scheduleRelationship.rawValue ?? 0,
                platform: own.flatMap(platform)
            )
        } + added.map { LiveStop($0, platform: platform($0)) }
    }

    /// LocomoSwift knows how to apply an update to a feed: give it one that
    /// holds this trip only.
    private func predictions(of trip: Int, _ update: RealtimeTripUpdate, now: Date) -> [LiveStopTime] {
        let tripID = schedule.tripIDs[trip], days = schedule.days(ofTrip: trip)
        let feed = Feed(
            agencies: Agencies([Agency(timeZone: feedTimeZone)]),
            trips: Trips([Trip(serviceID: "S", tripID: tripID)]),
            stopTimes: StopTimes(schedule.visits(ofTrip: trip).map { visit in
                StopTime(
                    tripID: tripID,
                    arrival: visit.arrival.map(ServiceTime.init(seconds:)),
                    departure: visit.departure.map(ServiceTime.init(seconds:)),
                    stopID: schedule.stopIDs[visit.stop],
                    stopSequenceNumber: UInt(visit.sequence)
                )
            }),
            calendarDates: CalendarDates(days.map { CalendarDate(serviceID: "S", date: $0, exceptionType: .added) })
        )
        let live = FeedIndex(feed).applying([update], at: now)
        // Renfe does not say the day: it is the one LocomoSwift chose.
        let today = ServiceDate(now, in: feedTimeZone)
        let candidates = [update.trip.startDate.flatMap { ServiceDate($0) }].compactMap { $0 } + [0, -1, 1].map(today.advanced(by:))
        for day in candidates {
            let stops = live.stopTimes(forTrip: tripID, on: day)
            if stops.first?.update != nil { return stops }
        }
        return []
    }

    private func platform(_ stop: RealtimeStopTimeUpdate) -> String? {
        guard let id = stop.stopTimeProperties?.assignedStopID ?? stop.stopID, let number = schedule.stop(id) else { return nil }
        let platform = schedule.stopPlatforms[number]
        return platform.isEmpty ? nil : platform
    }
}

extension LiveStop {
    fileprivate init(_ stop: RealtimeStopTimeUpdate, platform: String?) {
        self.init(
            stopID: stop.stopID ?? "",
            stopSequence: stop.stopSequence,
            arrivalDelay: stop.arrivalDelay,
            arrivalTime: stop.arrivalTime,
            departureDelay: stop.departureDelay,
            departureTime: stop.departureTime,
            scheduleRelationship: stop.scheduleRelationship.rawValue,
            platform: platform
        )
    }
}
