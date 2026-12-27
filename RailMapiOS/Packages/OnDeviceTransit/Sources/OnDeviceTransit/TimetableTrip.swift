//
//  TimetableTrip.swift
//  OnDeviceTransit
//

import Foundation

/// A train, its stops, and the days it runs.
public struct TimetableTrip: Identifiable, Sendable {
    public let id: String
    /// The number passengers know. Nil when the network does not publish it.
    public let number: String?
    public let stops: [TimetableStop]
    /// The days it leaves its first station, as `2027-01-31`, in order.
    public let days: [String]
}

/// The passage of a train at a station.
public struct TimetableStop: Sendable {
    public let stopID: String
    public let name: String
    public let latitude: Double?
    public let longitude: Double?
    /// The times shown by the clock of the station, as `HH:mm:ss`: a train
    /// that arrives after midnight has an arrival before its departure.
    public let arrival: String?
    public let departure: String?
    public let timeZone: TimeZone
    public let canBoard: Bool
    public let canLeave: Bool
}
