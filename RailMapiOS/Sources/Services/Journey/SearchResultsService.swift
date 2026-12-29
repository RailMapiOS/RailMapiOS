//
//  SearchResultsService.swift
//  RailMapiOS
//
//  Groups raw VehicleJourney results into deduplicated SearchResults.
//  Two journeys with same origin, destination, departure & arrival times are
//  considered the same trip (just with different operating calendars).
//

import Foundation

struct SearchResultsService: Sendable {
    private let vehicleJourneyService: VehicleJourneyService

    init(vehicleJourneyService: VehicleJourneyService = VehicleJourneyService()) {
        self.vehicleJourneyService = vehicleJourneyService
    }

    /// Groups raw API results into unique trips, sorted by next departure date.
    /// Two journeys sharing the same headsign + operator are considered the same train,
    /// even if some have shorter routes (skipped stops) or different calendars.
    /// The representative is the trip with the most stops (the most complete route).
    func groupResults(_ journeys: [VehicleJourney]) -> [SearchResult] {
        let grouped = Dictionary(grouping: journeys) { Self.groupKey(for: $0) }
            .flatMap { key, trips in
                Self.trains(in: trips).enumerated().map { ($0.offset == 0 ? key : "\(key)|\($0.offset)", $0.element) }
            }
        let results = Self.withoutDoubles(grouped)
        let passageDays = vehicleJourneyService.passageDays(from: journeys)
        let today = Calendar.current.startOfDay(for: Date())

        return results.compactMap { key, trips -> SearchResult? in
            // Pick the trip with the most stops as the canonical "full route" representation
            let representative = trips.max(by: { $0.stopTimes.count < $1.stopTimes.count }) ?? trips.first
            guard let representative else { return nil }

            // Merge passage days across all calendars
            let allDates = trips.flatMap { passageDays[$0.id] ?? [] }
            let nextDeparture = allDates.filter { $0 >= today }.min()

            return SearchResult(
                id: key,
                representative: representative,
                trips: trips,
                nextDeparture: nextDeparture
            )
        }
        .sorted { lhs, rhs in
            switch (lhs.nextDeparture, rhs.nextDeparture) {
            case (nil, nil): return lhs.originTime < rhs.originTime
            case (nil, _): return false
            case (_, nil): return true
            case (let a?, let b?): return a < b
            }
        }
    }

    // MARK: - Doubles

    /// Joins the results that are one train under two operators: the German
    /// timetable has `ODEG Ostdeutsche Eisenbahn GmbH` and `Ostdeutsche Eisenbahn
    /// GmbH`, from two suppliers.
    ///
    /// The one with the most precise stop ids comes first and gives its name: it
    /// is the one with live data, as in `StationDeparture.withoutDoubles`.
    private static func withoutDoubles(_ results: [(String, [VehicleJourney])]) -> [(String, [VehicleJourney])] {
        func precision(_ result: (String, [VehicleJourney])) -> Double {
            let lengths = result.1.flatMap(\.stopTimes).map(\.stopPoint.id.count)
            return Double(lengths.reduce(0, +)) / Double(max(lengths.count, 1))
        }
        return results.sorted { (precision($1), $0.0) < (precision($0), $1.0) }.reduce(into: []) { trains, new in
            if let index = trains.firstIndex(where: { train in new.1.contains { trip in train.1.contains { trip.isDouble(of: $0) } } }) {
                trains[index].1 += new.1
            } else {
                trains.append(new)
            }
        }
    }

    // MARK: - Group key

    /// Separates the trips that have no station in common: some operators give
    /// the same number to trains of different regions.
    private static func trains(in trips: [VehicleJourney]) -> [[VehicleJourney]] {
        func stations(_ trip: VehicleJourney) -> Set<String> { Set(trip.stopTimes.map(\.stopPoint.name)) }
        var trains: [(stations: Set<String>, trips: [VehicleJourney])] = []
        // The most complete trips first: the shorter ones are parts of them.
        for trip in trips.sorted(by: { ($1.stopTimes.count, $0.id) < ($0.stopTimes.count, $1.id) }) {
            let names = stations(trip)
            if let index = trains.firstIndex(where: { !$0.stations.isDisjoint(with: names) }) {
                trains[index].stations.formUnion(names)
                trains[index].trips.append(trip)
            } else {
                trains.append((names, [trip]))
            }
        }
        return trains.map(\.trips)
    }

    /// All trips with the same number and operator are the same train: different
    /// calendars and shorter sub-routes are variants of it.
    ///
    /// Some networks (Trenitalia) publish no number. Their trips are the same
    /// train when they link the same stations at the same times.
    static func groupKey(for journey: VehicleJourney) -> String {
        let first = journey.stopTimes.first, last = journey.stopTimes.last
        guard journey.headsign.isEmpty else {
            // One brand can have several operators, as DB Fernverkehr and DB Regio.
            let names = [journey.company, journey.operatorName].compactMap { $0 }
            let operatorCode = names.isEmpty ? first?.stopPoint.id ?? "?" : names.joined(separator: "|")
            return "\(operatorCode)|\(journey.headsign)"
        }
        return [
            journey.source, first?.stopPoint.id, first?.departureTime, last?.stopPoint.id, last?.arrivalTime
        ].map { $0 ?? "?" }.joined(separator: "|")
    }
}
