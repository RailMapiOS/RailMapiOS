//
//  Timetable+Stations.swift
//  OnDeviceTransit
//

import Foundation
import LocomoSwiftGTFS

/// A station, with all its platforms.
public struct TimetableStation: Sendable {
    public let name: String
    public let latitude: Double?
    public let longitude: Double?
    /// The station itself, and its platforms.
    public let stopIDs: [String]
    /// How many trains of the timetable stop there, to put large stations first.
    public let trainCount: Int
}

extension TimetableStation {
    /// Close enough to be the same station: 250 m. Lille-Flandres and
    /// Lille-Europe are 500 m apart.
    public func isNear(latitude: Double, longitude: Double) -> Bool {
        guard let ownLatitude = self.latitude, let ownLongitude = self.longitude else { return false }
        let metersPerDegree = 111_320.0
        let north = (ownLatitude - latitude) * metersPerDegree
        let east = (ownLongitude - longitude) * metersPerDegree * cos(latitude * .pi / 180)
        return (north * north + east * east).squareRoot() < 250
    }
}

/// A train that leaves a station.
public struct TimetableDeparture: Sendable {
    public let tripID: String
    public let stopID: String
    public let number: String?
    public let date: Date
    /// The time shown by the clock of the station, as `HH:mm:ss`.
    public let time: String
    /// The day the train leaves its first station, as `2027-01-31`: the day
    /// before, for a night train taken along the way.
    public let firstDay: String
    /// The stations after this one, in order. The last one is the destination.
    public let nextStations: [String]
    /// All the stops of the train, also those before this one.
    public let tripStopIDs: [String]
}

extension Timetable {

    // MARK: - Stations

    /// The stations whose name has words that start like those of a text.
    ///
    /// Accents, case and punctuation are ignored.
    public func stations(matching text: String) -> [TimetableStation] {
        let searched = StationName.words(in: text)
        guard !searched.isEmpty else { return [] }
        return stations.filter { station in
            searched.allSatisfy { word in station.words.contains { $0.hasPrefix(word) } }
        }.map(\.station)
    }

    /// The stations at a place, whatever their name: operators do not agree on
    /// it (`Paris Gare du Nord`, `Paris-Nord`).
    public func stations(nearLatitude latitude: Double, longitude: Double) -> [TimetableStation] {
        stations.map(\.station).filter { $0.isNear(latitude: latitude, longitude: longitude) }
    }

    /// Groups the platforms of each station.
    static func stations(in schedule: Schedule) -> [(station: TimetableStation, words: [String])] {
        // The name tells apart the platforms that have no parent station. Two
        // stations far apart can share it, hence the position, rounded to 1 km.
        struct Key: Hashable { let name: String, latitude: Int, longitude: Int }
        var groups: [Key: [Int]] = [:]
        var order: [Key] = []
        for stop in 0..<schedule.stopCount {
            let parent = Int(schedule.stopParents[stop]), station = parent >= 0 ? parent : stop
            let name = schedule.stopNames[station]
            guard !name.isEmpty else { continue }
            let key = Key(
                name: name,
                latitude: Int(((schedule.latitude(ofStop: station) ?? 0) * 100).rounded()),
                longitude: Int(((schedule.longitude(ofStop: station) ?? 0) * 100).rounded())
            )
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(stop)
        }
        return order.map { key in
            let stops = groups[key]!
            let main = stops.first { schedule.stopParents[$0] < 0 } ?? stops[0]
            let station = TimetableStation(
                name: key.name,
                latitude: schedule.latitude(ofStop: main), longitude: schedule.longitude(ofStop: main),
                stopIDs: stops.map { schedule.stopIDs[$0] },
                trainCount: stops.reduce(0) { $0 + schedule.visitCount(atStop: $1) }
            )
            return (station, StationName.searchableWords(in: key.name))
        }
    }

    // MARK: - Departures

    /// The trains that leave some stops on a day, in order.
    ///
    /// - Parameter day: The day at the station, as `2027-01-31`.
    public func departures(fromStops ids: [String], on day: String) -> [TimetableDeparture] {
        guard let day = ServiceDate(day.filter(\.isNumber)) else { return [] }
        // A train can belong to the service of the day before, after midnight,
        // or to another day in the time zone of the feed.
        let days = (-1...1).map { offset in
            let serviceDay = day.advanced(by: offset)
            return (day: serviceDay, start: serviceDay.start(in: feedTimeZone))
        }

        var departures: [TimetableDeparture] = []
        let station = Set(ids.compactMap(schedule.stop))
        for stop in station {
            let timeZone = timeZone(ofStop: stop)
            for (trip, position) in schedule.visits(atStop: stop) {
                for (serviceDay, start) in days where schedule.runs(trip, on: serviceDay) {
                    let visits = schedule.visits(ofTrip: trip), visit = visits[position]
                    guard visit.canBoard, let time = visit.departure else { continue }
                    let date = start.addingTimeInterval(TimeInterval(time))
                    guard ServiceDate(date, in: timeZone) == day else { continue }

                    let next = visits[(position + 1)...]
                    // Trains that end here take nobody, even when they stop
                    // twice in the station. Those that go on are listed at
                    // the last stop where one can board.
                    guard let first = visits.first,
                          next.contains(where: { !station.contains($0.stop) }),
                          !next.prefix(while: { station.contains($0.stop) }).contains(where: \.canBoard)
                    else { continue }
                    let firstDate = start.addingTimeInterval(TimeInterval(first.departure ?? time))
                    departures.append(TimetableDeparture(
                        tripID: schedule.tripIDs[trip],
                        stopID: schedule.stopIDs[stop],
                        number: schedule.number(ofTrip: trip),
                        date: date,
                        time: clockTime(time, from: start, in: timeZone),
                        firstDay: ServiceDate(firstDate, in: self.timeZone(ofStop: first.stop)).isoDate,
                        nextStations: next.map { schedule.stopNames[$0.stop] },
                        tripStopIDs: visits.map { schedule.stopIDs[$0.stop] }
                    ))
                }
            }
        }
        return departures.sorted { ($0.date, $0.tripID) < ($1.date, $1.tripID) }
    }

    /// A trip, with its times on a day.
    ///
    /// - Parameter day: The day it leaves its first station, as `2027-01-31`.
    public func trip(id: String, on day: String) -> TimetableTrip? {
        guard let day = ServiceDate(day.filter(\.isNumber)), let trip = schedule.trip(id) else { return nil }
        return trips([trip], today: day.start(in: feedTimeZone)).first
    }
}

/// The words of a station name, to find it.
public enum StationName {
    /// Names passengers use, and the word that tells the station is there.
    private static let otherNames: [String: [String]] = [
        "pancras": ["london", "londres"],
        "milano": ["milan"],
        "torino": ["turin"],
        "bruxelles": ["brussels", "brussel"],
        "antwerpen": ["anvers", "antwerp"],
        "koln": ["cologne"],
        "aachen": ["aix-la-chapelle"],
        "sevilla": ["seville"],
        "barcelona": ["barcelone"],
        "girona": ["gerone"],
        "figueres": ["figueras"]
    ]

    /// The words of a text the user typed.
    public static func words(in text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            // `King's Cross` is also written `KINGS CROSS`.
            .replacing(/['’]s\b/, with: "s")
            .split { !$0.isLetter && !$0.isNumber }
            .map { $0 == "st" ? "saint" : String($0) }
    }

    /// The words of a station, with its other names.
    public static func searchableWords(in name: String) -> [String] {
        let words = words(in: name)
        return words + words.flatMap { otherNames[$0] ?? [] }.flatMap(Self.words)
    }
}
