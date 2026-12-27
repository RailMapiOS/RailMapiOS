//
//  TimetableSource.swift
//  OnDeviceTransit
//

import Foundation
import LocomoSwiftGTFS

/// Where the timetable of a network comes from.
public struct TimetableSource: Hashable, Sendable {
    public let url: URL
    /// The time zone of the stations, when the feed does not give it.
    let stationTimeZone: TimeZone?

    public init(url: URL, stationTimeZone: TimeZone? = nil) {
        self.url = url
        self.stationTimeZone = stationTimeZone
    }

    /// The networks whose timetable is small enough for a phone, by identifier.
    ///
    /// Left out: `renfe-cercanias` takes 870 MB of memory, `sbb` and `db` even
    /// more, and the key of `sncb` could be extracted from the app.
    ///
    /// The three SNCF networks are the same file, which is downloaded once.
    public static let all: [String: TimetableSource] = {
        let networks: [(DataSource, TimeZone?)] = [
            (.sncfTER, nil),
            (.sncfTGV, nil),
            (.sncfIntercites, nil),
            (.eurostar, nil),
            (.renfe, nil),
            // Its times are in UTC, and nothing says where its stations are.
            // France and Italy share the same time.
            (.trenitaliaFrance, TimeZone(identifier: "Europe/Paris"))
        ]
        return Dictionary(uniqueKeysWithValues: networks.compactMap { source, timeZone in
            source.staticFeedURL.map { (source.identifier, TimetableSource(url: $0, stationTimeZone: timeZone)) }
        })
    }()
}
