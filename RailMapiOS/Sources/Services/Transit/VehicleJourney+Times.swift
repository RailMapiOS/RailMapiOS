//
//  VehicleJourney+Times.swift
//  RailMapiOS
//
//  Networks give the times shown by the clocks of the stations. These turn
//  them into dates, for a given day.
//

import CoreLocation
import Foundation

extension VehicleJourney {
    /// When the train arrives at each stop and leaves it, if it starts on a day.
    ///
    /// - Parameter day: Any time of the day in the current time zone, as given
    ///   by the date picker.
    func times(on day: Date) -> [(arrival: Date?, departure: Date?)] {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: day)
        // Clocks give no day: when a time goes back, midnight has passed.
        var previous: Date?

        func date(_ clock: String, in timeZone: TimeZone) -> Date? {
            let digits = clock.filter(\.isNumber)
            guard digits.count >= 4, let hour = Int(digits.prefix(2)), let minute = Int(digits.dropFirst(2).prefix(2)) else {
                return nil
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            var components = components
            components.hour = hour
            components.minute = minute
            components.second = Int(digits.dropFirst(4).prefix(2)) ?? 0
            guard var date = calendar.date(from: components) else { return nil }
            while let earlier = previous, date < earlier {
                guard let nextDay = calendar.date(byAdding: .day, value: 1, to: date) else { return nil }
                date = nextDay
            }
            previous = date
            return date
        }

        return stopTimes.map { stop in
            let timeZone = stop.timeZone.flatMap(TimeZone.init(identifier:)) ?? .france
            return (arrival: date(stop.arrivalTime, in: timeZone), departure: date(stop.departureTime, in: timeZone))
        }
    }

    /// The time from one stop to another. From the first to the last by default.
    func duration(from departureID: String? = nil, to arrivalID: String? = nil, on day: Date = Date()) -> TimeInterval? {
        let times = times(on: day)
        let first = departureID.flatMap { id in stopTimes.firstIndex { $0.stopPoint.id == id } } ?? stopTimes.startIndex
        let last = arrivalID.flatMap { id in stopTimes.firstIndex { $0.stopPoint.id == id } } ?? stopTimes.endIndex - 1
        guard times.indices.contains(first), times.indices.contains(last),
              let departure = times[first].departure, let arrival = times[last].arrival
        else { return nil }
        return arrival.timeIntervalSince(departure)
    }
}

extension VehicleJourney {
    /// Whether two networks publish the same train: it leaves a place at the same
    /// time, with the same number.
    func isSameTrain(as other: VehicleJourney) -> Bool {
        headsign == other.headsign && !headsign.isEmpty && stopTimes.contains { other.leaves($0) }
    }

    /// Whether a network publishes the same train twice, under two operators. One
    /// stop is not enough here: two trains of Berlin with the same number leave
    /// the main station at the same minute, for different places.
    func isDouble(of other: VehicleJourney) -> Bool {
        source == other.source && headsign == other.headsign && !headsign.isEmpty
            && stopTimes.lazy.filter { other.leaves($0) }.prefix(2).count == 2
    }

    /// Whether the train leaves the place of a stop at the same time.
    private func leaves(_ stop: StopTime) -> Bool {
        guard let place = stop.stopPoint.coord.location else { return false }
        return stopTimes.contains {
            $0.departureTime.prefix(5) == stop.departureTime.prefix(5)
                && ($0.stopPoint.coord.location?.distance(from: place) ?? .infinity) < 1000
        }
    }
}

extension VehicleJourney {
    /// Where the train calls at a station, in its list of stops.
    ///
    /// Its id is not enough: two suppliers do not share theirs, and some name the
    /// platform, which changes with the day. As in `TransitStation.merged`, 250 m
    /// is the same station, and a large one with the same name can be longer.
    func stopIndex(at station: StopPoint) -> Int? {
        if let index = stopTimes.firstIndex(where: { $0.stopPoint.id == station.id }) { return index }
        let place = station.coord.location, name = station.name.searchWords

        func distance(to stop: StopPoint) -> Double? {
            let hasSameName = !name.isEmpty && stop.name.searchWords == name
            // Only the name is left when a position is not known.
            guard let place, let other = stop.coord.location else { return hasSameName ? 0 : nil }
            let distance = other.distance(from: place)
            return distance < (hasSameName ? 1000 : 250) ? distance : nil
        }
        return stopTimes.enumerated()
            .compactMap { index, stop in distance(to: stop.stopPoint).map { (index, $0) } }
            .min { $0.1 < $1.1 }?.0
    }
}

private extension Coord {
    /// Nil when it is not known: RailMapAPI writes 0 and 0 then.
    var location: CLLocation? {
        guard let latitude = Double(lat), let longitude = Double(lon), (latitude, longitude) != (0, 0) else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }
}

extension TimeZone {
    /// The time zone of the answers of RailMapAPI, which do not give it.
    static let france = TimeZone(identifier: "Europe/Paris")!
}
