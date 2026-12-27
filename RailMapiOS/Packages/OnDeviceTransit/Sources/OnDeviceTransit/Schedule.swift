//
//  Schedule.swift
//  OnDeviceTransit
//

import Foundation
import LocomoSwiftGTFS

/// The trips of a feed, in as little memory as possible.
///
/// A ``Feed`` holds each row as it was written, with its texts. Here, trips,
/// stops and services are numbers, which are positions in a few large arrays.
/// They are saved to a file as they are, and read back without any work: see
/// `ScheduleFile.swift`.
struct Schedule: Sendable {
    var timeZoneID = ""

    // Stops
    var stopIDs = PackedStrings()
    var stopNames = PackedStrings()
    /// Empty when the feed does not give it, as the platform.
    var stopTimeZoneIDs = PackedStrings()
    var stopPlatforms = PackedStrings()
    /// Two for each stop: latitude and longitude. NaN when unknown.
    var stopPositions: [Double] = []
    /// The station a platform belongs to, or -1.
    var stopParents: [Int32] = []
    /// Stops in the order of their ids, to find one.
    var stopsByID: [Int32] = []

    // Trips
    var tripIDs = PackedStrings()
    /// The numbers passengers know. Empty when there is none.
    var tripNumbers = PackedStrings()
    var tripServices: [Int32] = []
    /// Trips in the order of their ids, to find one.
    var tripsByID: [Int32] = []
    /// Trips that have a number, in the order of `Timetable.searchKey`.
    var tripsByNumber: [Int32] = []

    // Visits: the trips one after the other, in travel order.
    var visits: [Visit] = []
    var firstVisits: [Int32] = [0]
    /// Positions in `visits`, one stop after the other.
    var visitsByStop: [Int32] = []
    var firstVisitsByStop: [Int32] = [0]

    // Days: the services one after the other, in order.
    var days: [Int32] = []
    var firstDays: [Int32] = [0]

    // Shapes: their points one shape after the other, in travel order.
    /// The shape of each trip, or -1. Most networks publish none.
    var tripShapes: [Int32] = []
    /// Two for each point: latitude and longitude.
    var shapePositions: [Double] = []
    var firstShapePoints: [Int32] = [0]

    /// The passage of a trip at a stop, in 16 bytes.
    struct Visit: Sendable, BitwiseCopyable {
        var stopNumber: Int32
        /// Seconds since the start of the service day, or -1.
        var arrivalSeconds: Int32
        var departureSeconds: Int32
        /// The number the feed gives to the stop in the trip.
        var sequence: UInt16
        /// 1: nobody can board. 2: nobody can leave.
        var restrictions: UInt16

        var stop: Int { Int(stopNumber) }
        // Stations without a time are passed between two others.
        var arrival: Int? { arrivalSeconds >= 0 ? Int(arrivalSeconds) : departureSeconds >= 0 ? Int(departureSeconds) : nil }
        var departure: Int? { departureSeconds >= 0 ? Int(departureSeconds) : arrivalSeconds >= 0 ? Int(arrivalSeconds) : nil }
        var canBoard: Bool { restrictions & 1 == 0 }
        var canLeave: Bool { restrictions & 2 == 0 }
    }
}

// MARK: - Lookups

extension Schedule {
    var stopCount: Int { stopIDs.count }
    var tripCount: Int { tripIDs.count }

    func stop(_ id: String) -> Int? { stopIDs.find(id, in: stopsByID) }
    func trip(_ id: String) -> Int? { tripIDs.find(id, in: tripsByID) }

    func latitude(ofStop stop: Int) -> Double? { known(stopPositions[2 * stop]) }
    func longitude(ofStop stop: Int) -> Double? { known(stopPositions[2 * stop + 1]) }
    /// A position that is nowhere on Earth is not one.
    /// Empty when the feed has none for this trip.
    func shape(ofTrip trip: Int) -> [GeoPoint] {
        guard tripShapes[trip] >= 0 else { return [] }
        let shape = Int(tripShapes[trip])
        return (Int(firstShapePoints[shape])..<Int(firstShapePoints[shape + 1])).compactMap { point in
            guard let latitude = known(shapePositions[2 * point]), let longitude = known(shapePositions[2 * point + 1]) else { return nil }
            return GeoPoint(latitude: latitude, longitude: longitude)
        }
    }

    private func known(_ value: Double) -> Double? { abs(value) <= 180 ? value : nil }

    func number(ofTrip trip: Int) -> String? {
        let number = tripNumbers[trip]
        return number.isEmpty ? nil : number
    }

    /// The trips of a train number, in the order of the feed.
    func trips(numbered number: String) -> [Int] {
        let key = Timetable.searchKey(number)
        let first = tripsByNumber.partitioningIndex { Timetable.searchKey(tripNumbers[Int($0)]) >= key }
        return tripsByNumber[first...].prefix { Timetable.searchKey(tripNumbers[Int($0)]) == key }.map(Int.init)
    }

    /// The visits of a trip, in travel order.
    func visits(ofTrip trip: Int) -> ArraySlice<Visit> {
        visits[Int(firstVisits[trip])..<Int(firstVisits[trip + 1])]
    }

    func visitCount(atStop stop: Int) -> Int { Int(firstVisitsByStop[stop + 1] - firstVisitsByStop[stop]) }

    /// Every visit at a stop, whatever the day: its trip, and its position in
    /// the visits of this trip.
    func visits(atStop stop: Int) -> [(trip: Int, position: Int)] {
        visitsByStop[Int(firstVisitsByStop[stop])..<Int(firstVisitsByStop[stop + 1])].map { position in
            (trip: firstVisits.partitioningIndex { $0 > position } - 1, position: Int(position))
        }
    }

    /// The days a trip runs, in order.
    func days(ofTrip trip: Int) -> [ServiceDate] { dayNumbers(ofTrip: trip).map(ServiceDate.init(number:)) }

    func runs(_ trip: Int, on day: ServiceDate) -> Bool {
        let days = dayNumbers(ofTrip: trip), number = day.number
        let position = days.partitioningIndex { $0 >= number }
        return position < days.endIndex && days[position] == number
    }

    private func dayNumbers(ofTrip trip: Int) -> ArraySlice<Int32> {
        let service = Int(tripServices[trip])
        return days[Int(firstDays[service])..<Int(firstDays[service + 1])]
    }
}

// MARK: - Building

extension Schedule {
    init(_ feed: Feed) {
        timeZoneID = (feed.agency?.timeZone ?? .gmt).identifier

        var stops: [String: Int32] = [:]
        func addStop(_ stop: Stop) {
            guard stops[stop.stopID] == nil else { return }
            stops[stop.stopID] = Int32(stopIDs.count)
            stopIDs.append(stop.stopID)
            stopNames.append(stop.name ?? "")
            stopTimeZoneIDs.append(stop.timeZone?.identifier ?? "")
            stopPlatforms.append(stop.platformCode ?? "")
            stopPositions += [stop.latitude ?? .nan, stop.longitude ?? .nan]
        }
        feed.stops.stops.forEach(addStop)

        var trips: [String: Int32] = [:], services: [String: Int32] = [:]
        trips.reserveCapacity(feed.trips.trips.count)
        for trip in feed.trips.trips where trips[trip.tripID] == nil {
            trips[trip.tripID] = Int32(tripIDs.count)
            tripIDs.append(trip.tripID)
            tripNumbers.append(Timetable.number(of: trip) ?? "")
            let service = services[trip.serviceID] ?? Int32(services.count)
            services[trip.serviceID] = service
            tripServices.append(service)
        }

        let rows = feed.stopTimes.stopTimes
        var tripOfRow: [Int32] = []
        tripOfRow.reserveCapacity(rows.count)
        for row in rows {
            tripOfRow.append(trips[row.tripID] ?? -1)
            // Some stop times refer to a stop that is not in the feed.
            if stops[row.stopID] == nil { addStop(Stop(stopID: row.stopID)) }
        }
        var rowsByTrip: [Int32]
        (firstVisits, rowsByTrip) = Self.group(tripOfRow, count: tripIDs.count)
        for trip in 0..<tripIDs.count {
            // Rows are nearly always in order: do not sort them for nothing.
            let range = Int(firstVisits[trip])..<Int(firstVisits[trip + 1])
            func sequence(_ position: Int) -> UInt { rows[Int(rowsByTrip[position])].stopSequenceNumber }
            guard range.dropFirst().contains(where: { sequence($0 - 1) > sequence($0) }) else { continue }
            rowsByTrip[range].sort { rows[Int($0)].stopSequenceNumber < rows[Int($1)].stopSequenceNumber }
        }
        visits = rowsByTrip.map { position in
            let row = rows[Int(position)]
            return Visit(
                stopNumber: stops[row.stopID]!,
                arrivalSeconds: row.arrival.map { Int32($0.seconds) } ?? -1,
                departureSeconds: row.departure.map { Int32($0.seconds) } ?? -1,
                sequence: UInt16(clamping: row.stopSequenceNumber),
                // No column means that nothing is forbidden (Trenitalia).
                restrictions: (row.pickupType == .notAvailable ? 1 : 0) + (row.dropOffType == .notAvailable ? 2 : 0)
            )
        }
        (firstVisitsByStop, visitsByStop) = Self.group(visits.map(\.stopNumber), count: stopIDs.count)

        stopParents = [Int32](repeating: -1, count: stopIDs.count)
        for stop in feed.stops.stops {
            if let number = stops[stop.stopID], let parent = stop.parentStationID { stopParents[Int(number)] = stops[parent] ?? -1 }
        }
        stopsByID = stopIDs.sortedPositions()
        tripsByID = tripIDs.sortedPositions()
        let keys = (0..<tripIDs.count).map { Timetable.searchKey(tripNumbers[$0]) }
        tripsByNumber = keys.indices.filter { !keys[$0].isEmpty }.sorted { (keys[$0], $0) < (keys[$1], $1) }.map(Int32.init)
        (firstDays, days) = Self.days(of: services, in: feed)
        addShapes(of: feed, trips: trips)
    }

    private mutating func addShapes(of feed: Feed, trips: [String: Int32]) {
        tripShapes = [Int32](repeating: -1, count: tripIDs.count)
        let points = feed.shapes.points
        guard !points.isEmpty else { return }

        var shapes: [String: Int32] = [:]
        let shapeOfPoint = points.map { point in
            let shape = shapes[point.shapeID] ?? Int32(shapes.count)
            shapes[point.shapeID] = shape
            return shape
        }
        let (starts, positions) = Self.group(shapeOfPoint, count: shapes.count)
        firstShapePoints = starts
        for shape in 0..<shapes.count {
            let sorted = positions[Int(starts[shape])..<Int(starts[shape + 1])]
                .sorted { (points[Int($0)].sequence, $0) < (points[Int($1)].sequence, $1) }
            for point in sorted { shapePositions += [points[Int(point)].latitude, points[Int(point)].longitude] }
        }
        for trip in feed.trips.trips {
            guard let number = trips[trip.tripID], let shape = trip.shapeID.flatMap({ shapes[$0] }) else { continue }
            tripShapes[Int(number)] = shape
        }
    }

    /// Sorts positions by group: `starts` gives where each group begins, and
    /// where the last one ends. Those in the group -1 are left out.
    private static func group(_ groups: [Int32], count: Int) -> (starts: [Int32], positions: [Int32]) {
        var starts = [Int32](repeating: 0, count: count + 1)
        for group in groups where group >= 0 { starts[Int(group) + 1] += 1 }
        for group in 0..<count { starts[group + 1] += starts[group] }
        var next = starts
        var positions = [Int32](repeating: 0, count: Int(starts[count]))
        for (position, group) in groups.enumerated() where group >= 0 {
            positions[Int(next[Int(group)])] = Int32(position)
            next[Int(group)] += 1
        }
        return (starts, positions)
    }

    private static func days(of services: [String: Int32], in feed: Feed) -> (starts: [Int32], days: [Int32]) {
        var days = [Set<Int32>](repeating: [], count: services.count)
        for calendar in feed.serviceCalendars.calendars {
            guard let service = services[calendar.serviceID], calendar.startDate <= calendar.endDate else { continue }
            for day in calendar.startDate...calendar.endDate where calendar.isActive(on: day) {
                days[Int(service)].insert(day.number)
            }
        }
        for exception in feed.calendarDates.dates {
            guard let service = services[exception.serviceID] else { continue }
            switch exception.exceptionType {
            case .added: days[Int(service)].insert(exception.date.number)
            case .removed: days[Int(service)].remove(exception.date.number)
            }
        }
        var starts: [Int32] = [0], all: [Int32] = []
        for service in days {
            all += service.sorted()
            starts.append(Int32(all.count))
        }
        return (starts, all)
    }
}

// MARK: - Helpers

extension ServiceDate {
    private static let first = ServiceDate(year: 1970, month: 1, day: 1)!

    fileprivate var number: Int32 { Int32(Self.first.distance(to: self)) }
    fileprivate init(number: Int32) { self = Self.first.advanced(by: Int(number)) }
}

extension RandomAccessCollection {
    /// The first position that matches, when all those that match are at the end.
    fileprivate func partitioningIndex(where matches: (Element) -> Bool) -> Index {
        var low = startIndex, count = count
        while count > 0 {
            let half = count / 2, middle = index(low, offsetBy: half)
            if matches(self[middle]) {
                count = half
            } else {
                low = index(after: middle)
                count -= half + 1
            }
        }
        return low
    }
}

/// Texts one after the other in the same memory. An id of SNCF is 100 bytes
/// long, and an array of texts would take as much again to manage them.
struct PackedStrings: Sendable {
    var bytes: [UInt8] = []
    var starts: [Int32] = [0]

    var count: Int { starts.count - 1 }

    mutating func append(_ text: String) {
        bytes += text.utf8
        starts.append(Int32(bytes.count))
    }

    subscript(position: Int) -> String { String(decoding: slice(position), as: UTF8.self) }

    private func slice(_ position: Int) -> ArraySlice<UInt8> { bytes[Int(starts[position])..<Int(starts[position + 1])] }

    func sortedPositions() -> [Int32] {
        (0..<Int32(count)).sorted { slice(Int($0)).lexicographicallyPrecedes(slice(Int($1))) }
    }

    /// Finds a text, among positions in the order of the texts.
    func find(_ text: String, in positions: [Int32]) -> Int? {
        let searched = Array(text.utf8)
        let index = positions.partitioningIndex { !slice(Int($0)).lexicographicallyPrecedes(searched) }
        guard index < positions.count, slice(Int(positions[index])).elementsEqual(searched) else { return nil }
        return Int(positions[index])
    }
}
