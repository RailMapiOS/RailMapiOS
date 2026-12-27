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
        let passageDays = vehicleJourneyService.passageDays(from: journeys)
        let today = Calendar.current.startOfDay(for: Date())

        return grouped.compactMap { key, trips -> SearchResult? in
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

    // MARK: - Group key

    /// All trips with the same number and operator are the same train: different
    /// calendars and shorter sub-routes are variants of it.
    ///
    /// Some networks (Trenitalia) publish no number. Their trips are the same
    /// train when they link the same stations at the same times.
    static func groupKey(for journey: VehicleJourney) -> String {
        let first = journey.stopTimes.first, last = journey.stopTimes.last
        guard journey.headsign.isEmpty else {
            let operatorCode = journey.company ?? first?.stopPoint.id ?? "?"
            return "\(operatorCode)|\(journey.headsign)"
        }
        return [
            journey.source, first?.stopPoint.id, first?.departureTime, last?.stopPoint.id, last?.arrivalTime
        ].map { $0 ?? "?" }.joined(separator: "|")
    }
}
