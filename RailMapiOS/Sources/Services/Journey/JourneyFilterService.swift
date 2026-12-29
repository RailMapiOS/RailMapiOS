//
//  JourneyFilterService.swift
//  RailMapiOS
//
//  Pure business logic for filtering and transforming journeys.
//  Stateless, testable.
//

import Foundation

struct JourneyFilterService: Sendable {
    private let vehicleJourneyService: VehicleJourneyService

    init(vehicleJourneyService: VehicleJourneyService = VehicleJourneyService()) {
        self.vehicleJourneyService = vehicleJourneyService
    }

    /// Filters saved journeys by search text (case-insensitive headsign match).
    func filter(journeys: [Journey], by searchText: String) -> [Journey] {
        guard !searchText.isEmpty else { return journeys }
        return journeys.filter { journey in
            guard let headsign = journey.headsign else { return false }
            return headsign.localizedCaseInsensitiveContains(searchText)
        }
    }

    /// Builds one DateRow for each coming day when the train goes from one station
    /// to the other.
    ///
    /// Each row carries the trip that runs on its day: in Germany a train has a
    /// new trip every few days, and only the one of the day has live data. The days
    /// when the train does not call at both stations are left out.
    func buildDateRows(
        from vehicleJourneys: [VehicleJourney],
        departureStationID: String?,
        arrivalStationID: String?
    ) -> [DateRow] {
        let stops = vehicleJourneys.lazy.flatMap(\.stopTimes).map(\.stopPoint)
        guard let departure = stops.first(where: { $0.id == departureStationID }),
              let arrival = stops.first(where: { $0.id == arrivalStationID })
        else { return [] }

        let passageDays = vehicleJourneyService.passageDays(from: vehicleJourneys)
        let today = Calendar.current.startOfDay(for: Date())
        let trips = vehicleJourneys.compactMap { Trip($0, from: departure, to: arrival) }
            .sorted { $0.isMorePrecise(than: $1) }

        var rows: [Date: DateRow] = [:]
        for trip in trips {
            for date in passageDays[trip.journey.id] ?? [] where date >= today && rows[date] == nil {
                var row = DateRow(journeyId: trip.journey.id, date: date, journey: trip.journey)
                row.departureStationID = trip.departureID
                row.arrivalStationID = trip.arrivalID
                rows[date] = row
            }
        }
        return rows.values.sorted { $0.date < $1.date }
    }
}

/// A trip, with the ids that it gives to the selected stations.
private struct Trip {
    let journey: VehicleJourney
    let departureID: String
    let arrivalID: String

    /// - Returns: Nil when the journey does not go from one station to the other.
    init?(_ journey: VehicleJourney, from departure: StopPoint, to arrival: StopPoint) {
        guard let start = journey.stopIndex(at: departure), let end = journey.stopIndex(at: arrival), start < end else { return nil }
        self.journey = journey
        departureID = journey.stopTimes[start].stopPoint.id
        arrivalID = journey.stopTimes[end].stopPoint.id
    }

    /// Which of two trips of one day to keep: the one with live data. Same rule as
    /// in `StationDeparture.withoutDoubles`, which tells where it comes from.
    func isMorePrecise(than other: Trip) -> Bool {
        (departureID.count, journey.stopTimes.count, journey.id)
            > (other.departureID.count, other.journey.stopTimes.count, other.journey.id)
    }
}
