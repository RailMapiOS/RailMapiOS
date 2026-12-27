//
//  Timetable.swift
//  OnDeviceTransit
//

import Foundation
import LocomoSwiftGTFS

/// The timetable of a network, ready to be searched.
public struct Timetable: Sendable {
    let index: FeedIndex
    let feedTimeZone: TimeZone
    private let stationTimeZone: TimeZone?
    private let calendars: [ServiceCalendar]
    private let exceptions: [CalendarDate]
    private let tripsByNumber: [String: [String]]
    let stations: [(station: TimetableStation, words: [String])]

    public init(_ feed: Feed, stationTimeZone: TimeZone? = nil) {
        index = FeedIndex(feed)
        feedTimeZone = feed.agency?.timeZone ?? .gmt
        self.stationTimeZone = stationTimeZone
        calendars = feed.serviceCalendars.calendars
        exceptions = feed.calendarDates.dates
        stations = Self.stations(of: feed.stops.stops, in: index)
        tripsByNumber = feed.trips.trips.reduce(into: [:]) { trips, trip in
            guard let number = Self.number(of: trip) else { return }
            trips[Self.searchKey(number), default: []].append(trip.tripID)
        }
    }

    // MARK: - Search by number

    /// All the trips of a train, whatever the day.
    public func trips(number: String, today: Date = Date()) -> [TimetableTrip] {
        trips(tripsByNumber[Self.searchKey(number)] ?? [], today: today)
    }

    /// `trip_short_name` is where the number belongs (Eurostar, Renfe). SNCF
    /// writes it in `trip_headsign`, which is the destination elsewhere.
    static func number(of trip: Trip) -> String? {
        if let name = trip.shortName, !name.isEmpty { return name }
        guard let sign = trip.headSign, sign.contains(where: \.isNumber), !sign.contains(" ") else { return nil }
        return sign
    }

    /// Renfe writes `00190` for the train `190`.
    private static func searchKey(_ number: String) -> String {
        let key = number.uppercased().drop { $0 == "0" }
        return key.isEmpty ? number : String(key)
    }

    // MARK: - Trips

    func trips(_ ids: [String], today: Date) -> [TimetableTrip] {
        let trips = ids.compactMap(index.trip)
        let days = runningDays(of: Set(trips.map(\.serviceID)))
        return trips.compactMap { trip in
            guard let days = days[trip.serviceID], !days.isEmpty else { return nil }
            return makeTrip(trip, days: days, today: ServiceDate(today, in: feedTimeZone))
        }
    }

    private func makeTrip(_ trip: Trip, days: [ServiceDate], today: ServiceDate) -> TimetableTrip? {
        let stopTimes = index.stopTimes(forTrip: trip.tripID)
        guard let first = stopTimes.first else { return nil }

        // Times are the same every day in the time zone of the feed. If the
        // stations have another one, the difference can change with the season:
        // use the next day the train runs.
        let day = days.first { today.distance(to: $0) >= 0 } ?? days[days.count - 1]
        let start = day.start(in: feedTimeZone)

        let stops = stopTimes.map { stopTime in
            let stop = index.stop(stopTime.stopID)
            let timeZone = timeZone(of: stop)
            func clock(_ time: ServiceTime?) -> String? {
                time.map { clockTime($0, from: start, in: timeZone) }
            }
            return TimetableStop(
                stopID: stopTime.stopID,
                name: stop?.name ?? "",
                latitude: stop?.latitude,
                longitude: stop?.longitude,
                // Stations without a time are passed between two others.
                arrival: clock(stopTime.arrival ?? stopTime.departure),
                departure: clock(stopTime.departure ?? stopTime.arrival),
                timeZone: timeZone,
                // No column means that nothing is forbidden (Trenitalia).
                canBoard: stopTime.pickupType ?? .regular != .notAvailable,
                canLeave: stopTime.dropOffType ?? .regular != .notAvailable
            )
        }

        // A train can leave its first station on another day than its service
        // day: after midnight, or because the feed is in another time zone.
        var shift = 0
        if let departure = first.departure ?? first.arrival {
            let leaving = start.addingTimeInterval(TimeInterval(departure.seconds))
            shift = day.distance(to: ServiceDate(leaving, in: timeZone(of: index.stop(first.stopID))))
        }
        return TimetableTrip(
            id: trip.tripID,
            number: Self.number(of: trip),
            stops: stops,
            days: days.map { $0.advanced(by: shift).isoDate }
        )
    }

    func timeZone(of stop: Stop?) -> TimeZone {
        stop?.timeZone ?? stationTimeZone ?? feedTimeZone
    }

    func clockTime(_ time: ServiceTime, from start: Date, in timeZone: TimeZone) -> String {
        var seconds = time.seconds
        if timeZone != feedTimeZone {
            let date = start.addingTimeInterval(TimeInterval(seconds))
            seconds += timeZone.secondsFromGMT(for: date) - feedTimeZone.secondsFromGMT(for: date)
        }
        let day = 86_400
        seconds = (seconds % day + day) % day
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    // MARK: - Days

    func activeServices(on day: ServiceDate) -> Set<String> {
        Feed(calendarDates: CalendarDates(exceptions), serviceCalendars: ServiceCalendars(calendars)).activeServices(on: day)
    }

    /// The days some services run, in order.
    private func runningDays(of services: Set<String>) -> [String: [ServiceDate]] {
        var days: [String: Set<ServiceDate>] = [:]
        for calendar in calendars where services.contains(calendar.serviceID) {
            var day = calendar.startDate
            while day.distance(to: calendar.endDate) >= 0 {
                if calendar.isActive(on: day) { days[calendar.serviceID, default: []].insert(day) }
                day = day.advanced(by: 1)
            }
        }
        for exception in exceptions where services.contains(exception.serviceID) {
            switch exception.exceptionType {
            case .added: days[exception.serviceID, default: []].insert(exception.date)
            case .removed: days[exception.serviceID]?.remove(exception.date)
            }
        }
        return days.mapValues { $0.sorted { $0.distance(to: $1) > 0 } }
    }
}

extension ServiceDate {
    /// `2027-01-31`
    var isoDate: String { String(format: "%04d-%02d-%02d", year, month, day) }
}
