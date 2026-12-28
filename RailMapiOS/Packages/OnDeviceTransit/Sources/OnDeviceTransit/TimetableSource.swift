//
//  TimetableSource.swift
//  OnDeviceTransit
//

import Foundation
import LocomoSwiftGTFS

/// Where the timetable and the live data of a network come from.
public struct TimetableSource: Hashable, Sendable {
    public let url: URL
    /// The time zone of the stations, when the feed does not give it.
    let stationTimeZone: TimeZone?
    public let live: LiveSource

    public init(url: URL, stationTimeZone: TimeZone? = nil, live: LiveSource = LiveSource()) {
        self.url = url
        self.stationTimeZone = stationTimeZone
        self.live = live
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
            var live = LiveSource(
                tripUpdates: source.realtimeFeeds[.tripUpdates],
                positions: source.realtimeFeeds[.vehiclePositions],
                alerts: source.realtimeFeeds[.serviceAlerts]
            )
            // 520 KB that are not compressed, against 170 for all of SNCF.
            if source.identifier == DataSource.eurostar.identifier { live.interval = 300 }
            return source.staticFeedURL.map {
                (source.identifier, TimetableSource(url: $0, stationTimeZone: timeZone, live: live))
            }
        })
    }()
}
