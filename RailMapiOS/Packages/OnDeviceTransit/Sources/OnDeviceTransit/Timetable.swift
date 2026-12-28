//
//  Timetable.swift
//  OnDeviceTransit
//

import Foundation
import LocomoSwiftGTFS

/// The timetable of a network, ready to be searched.
public struct Timetable: Sendable {
    let schedule: Schedule
    let feedTimeZone: TimeZone
    /// By stop, for those that have their own.
    private let stopTimeZones: [Int: TimeZone]
    private let stationTimeZone: TimeZone?
    let stations: [(station: TimetableStation, words: [String])]

    /// Keeps what the app needs of a feed, and nothing of the feed itself.
    public init(_ feed: Feed, stationTimeZone: TimeZone? = nil) {
        self.init(Schedule(feed), stationTimeZone: stationTimeZone)
    }

    /// Knows no train.
    static let empty = Timetable(Schedule(), stationTimeZone: nil)

    init(_ schedule: Schedule, stationTimeZone: TimeZone?) {
        self.schedule = schedule
        self.stationTimeZone = stationTimeZone
        feedTimeZone = TimeZone(identifier: schedule.timeZoneID) ?? .gmt
        stations = Self.stations(in: schedule)

        var known: [String: TimeZone] = [:]
        stopTimeZones = (0..<schedule.stopCount).reduce(into: [:]) { timeZones, stop in
            let id = schedule.stopTimeZoneIDs[stop]
            guard !id.isEmpty, let timeZone = known[id] ?? TimeZone(identifier: id) else { return }
            known[id] = timeZone
            timeZones[stop] = timeZone
        }
    }

    // MARK: - Search by number

    /// All the trips of a train, whatever the day.
    public func trips(number: String, today: Date = Date()) -> [TimetableTrip] {
        trips(schedule.trips(numbered: number), today: today)
    }

    /// `trip_short_name` is where the number belongs (Eurostar, Renfe). SNCF
    /// writes it in `trip_headsign`, which is the destination elsewhere.
    static func number(of trip: Trip) -> String? {
        if let name = trip.shortName, !name.isEmpty { return name }
        guard let sign = trip.headSign, sign.contains(where: \.isNumber), !sign.contains(" ") else { return nil }
        return sign
    }

    /// Renfe writes `00190` for the train `190`.
    static func searchKey(_ number: String) -> String {
        let key = number.uppercased().drop { $0 == "0" }
        return key.isEmpty ? number : String(key)
    }

    // MARK: - Trips

    func trips(_ trips: [Int], today: Date) -> [TimetableTrip] {
        let today = ServiceDate(today, in: feedTimeZone)
        return trips.compactMap { makeTrip($0, today: today) }
    }

    private func makeTrip(_ trip: Int, today: ServiceDate) -> TimetableTrip? {
        let visits = schedule.visits(ofTrip: trip), days = schedule.days(ofTrip: trip)
        guard let first = visits.first, let lastDay = days.last else { return nil }

        // Times are the same every day in the time zone of the feed. If the
        // stations have another one, the difference can change with the season:
        // use the next day the train runs.
        let day = days.first { $0 >= today } ?? lastDay
        let start = day.start(in: feedTimeZone)

        let stops = visits.map { visit in
            let timeZone = timeZone(ofStop: visit.stop)
            return TimetableStop(
                stopID: schedule.stopIDs[visit.stop],
                name: schedule.stopNames[visit.stop],
                latitude: schedule.latitude(ofStop: visit.stop),
                longitude: schedule.longitude(ofStop: visit.stop),
                arrival: visit.arrival.map { clockTime($0, from: start, in: timeZone) },
                departure: visit.departure.map { clockTime($0, from: start, in: timeZone) },
                timeZone: timeZone,
                canBoard: visit.canBoard,
                canLeave: visit.canLeave
            )
        }

        // A train can leave its first station on another day than its service
        // day: after midnight, or because the feed is in another time zone.
        var shift = 0
        if let departure = first.departure {
            let leaving = start.addingTimeInterval(TimeInterval(departure))
            shift = day.distance(to: ServiceDate(leaving, in: timeZone(ofStop: first.stop)))
        }
        return TimetableTrip(
            id: schedule.tripIDs[trip],
            number: schedule.number(ofTrip: trip),
            stops: stops,
            days: days.map { $0.advanced(by: shift).isoDate }
        )
    }

    /// Where a train goes.
    public struct Path: Equatable, Sendable {
        public let stops: [GeoPoint]
        /// The tracks, as the network publishes them. Empty when it does not.
        public let shape: [GeoPoint]
    }

    public func path(ofTrip id: String) -> Path? {
        guard let trip = schedule.trip(id) else { return nil }
        let stops = schedule.visits(ofTrip: trip).compactMap { visit -> GeoPoint? in
            guard let latitude = schedule.latitude(ofStop: visit.stop), let longitude = schedule.longitude(ofStop: visit.stop) else { return nil }
            return GeoPoint(latitude: latitude, longitude: longitude)
        }
        return Path(stops: stops, shape: schedule.shape(ofTrip: trip))
    }

    func timeZone(ofStop stop: Int) -> TimeZone {
        stopTimeZones[stop] ?? stationTimeZone ?? feedTimeZone
    }

    func clockTime(_ time: Int, from start: Date, in timeZone: TimeZone) -> String {
        var seconds = time
        if timeZone != feedTimeZone {
            let date = start.addingTimeInterval(TimeInterval(seconds))
            seconds += timeZone.secondsFromGMT(for: date) - feedTimeZone.secondsFromGMT(for: date)
        }
        let day = 86_400
        seconds = (seconds % day + day) % day
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
}

extension ServiceDate {
    /// `2027-01-31`
    var isoDate: String { String(format: "%04d-%02d-%02d", year, month, day) }
}
