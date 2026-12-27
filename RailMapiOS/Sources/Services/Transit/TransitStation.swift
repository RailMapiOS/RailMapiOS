//
//  TransitStation.swift
//  RailMapiOS
//
//  A station and its departures, whichever networks serve it.
//

import Foundation
import OnDeviceTransit

/// A station, with its stops in each network that serves it.
struct TransitStation: Identifiable, Hashable, Sendable {
    let name: String
    /// Stop ids by network.
    let stops: [String: [String]]

    var id: String {
        stops.keys.sorted().map { "\($0):\(stops[$0]?.first ?? "")" }.joined(separator: "|")
    }
}

/// A train that leaves a station.
struct StationDeparture: Identifiable, Hashable, Sendable {
    let tripID: String
    let source: String
    let stopID: String
    /// Nil for the networks that do not give it, such as Trenitalia.
    let number: String?
    let company: String?
    let date: Date
    /// The time shown by the clock of the station, as `HH:mm:ss`.
    let time: String
    /// The day the train leaves its first station, at midnight here.
    let firstDay: Date
    /// The stations after this one, in order.
    let nextStations: [String]

    var id: String { "\(source)|\(tripID)|\(stopID)" }
    var destination: String { nextStations.last ?? "" }

    /// Whether the train goes to a station whose name has words that start
    /// like those of a text.
    func goes(to text: String) -> Bool {
        let searched = text.searchWords
        return searched.isEmpty || nextStations.contains { station in
            let words = station.searchWords
            return searched.allSatisfy { word in words.contains { $0.hasPrefix(word) } }
        }
    }
}

extension StationDeparture {
    init(_ departure: TimetableDeparture, source: String) {
        let company = TransitNetwork.company(source: source, stopID: departure.stopID)
        self.init(
            tripID: departure.tripID,
            // The three SNCF networks hold the same trains: name the right one.
            source: source == TransitNetwork.sncfTER.rawValue
                ? (TransitNetwork(company: company) ?? .sncfTER).rawValue
                : source,
            stopID: departure.stopID,
            number: departure.number,
            company: company,
            date: departure.date,
            time: departure.time,
            firstDay: Date(isoDay: departure.firstDay) ?? departure.date,
            nextStations: departure.nextStations
        )
    }
}

extension String {
    /// Words to compare names with: no accents, case or punctuation, and the
    /// other names of the station.
    var searchWords: [String] { StationName.searchableWords(in: self) }
}

extension Date {
    /// The day here, as `2027-01-31`.
    var isoDay: String {
        let day = Calendar.current.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0)
    }

    /// Midnight here, on a day such as `2027-01-31`.
    init?(isoDay: String) {
        let parts = isoDay.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return nil }
        self = date
    }
}
