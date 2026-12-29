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

    /// Builds DateRows from VehicleJourneys, merging passage days from all journeys
    /// and filtering out past dates.
    ///
    /// Each row carries the trip that runs on its day: in Germany a train has a
    /// new trip every few days, and only the one of the day has live data. When no
    /// trip of a day calls at both stations, the row carries the reference journey,
    /// which does (otherwise downstream UI resolves them to nil).
    func buildDateRows(
        from vehicleJourneys: [VehicleJourney],
        departureStationID: String?,
        arrivalStationID: String?
    ) -> [DateRow] {
        guard let referenceJourney = pickReferenceJourney(
            from: vehicleJourneys,
            departureStationID: departureStationID,
            arrivalStationID: arrivalStationID
        ) else { return [] }

        let passageDays = vehicleJourneyService.passageDays(from: vehicleJourneys).mapValues(Set.init)
        let today = Calendar.current.startOfDay(for: Date())
        let dates = passageDays.values.reduce(into: Set()) { $0.formUnion($1) }.filter { $0 >= today }.sorted()

        let reference = Trip(journey: referenceJourney, departureID: departureStationID, arrivalID: arrivalStationID)
        let trips = vehicleJourneys.compactMap { Trip($0, callingLike: reference) }
            .sorted { $0.isMorePrecise(than: $1) }

        return dates.map { date in
            let trip = trips.first { passageDays[$0.journey.id]?.contains(date) == true } ?? reference
            var row = DateRow(journeyId: trip.journey.id, date: date, journey: trip.journey)
            row.departureStationID = trip.departureID
            row.arrivalStationID = trip.arrivalID
            return row
        }
    }

    /// Picks the journey that contains both station IDs, preferring the one with the
    /// most stops (matches the `representative` used in StationPicker). Falls back to
    /// the longest journey if no exact match (shouldn't happen if user picked from it).
    private func pickReferenceJourney(
        from journeys: [VehicleJourney],
        departureStationID: String?,
        arrivalStationID: String?
    ) -> VehicleJourney? {
        let containingBoth = journeys.filter { journey in
            let ids = Set(journey.stopTimes.map(\.stopPoint.id))
            let depOK = departureStationID.map(ids.contains) ?? true
            let arrOK = arrivalStationID.map(ids.contains) ?? true
            return depOK && arrOK
        }
        return containingBoth.max(by: { $0.stopTimes.count < $1.stopTimes.count })
            ?? journeys.max(by: { $0.stopTimes.count < $1.stopTimes.count })
    }
}

/// A trip, with the ids that it gives to the selected stations.
private struct Trip {
    let journey: VehicleJourney
    let departureID: String?
    let arrivalID: String?
}

private extension Trip {
    /// - Returns: Nil when the journey does not go from one station to the other.
    init?(_ journey: VehicleJourney, callingLike reference: Trip) {
        func index(of id: String?, otherwise end: Int) -> Int? {
            guard let id else { return end }
            guard let station = reference.journey.stopTimes.first(where: { $0.stopPoint.id == id })?.stopPoint else { return nil }
            return journey.stopIndex(at: station)
        }
        guard let departure = index(of: reference.departureID, otherwise: 0),
              let arrival = index(of: reference.arrivalID, otherwise: journey.stopTimes.count - 1),
              departure < arrival
        else { return nil }
        self.init(
            journey: journey,
            departureID: reference.departureID.map { _ in journey.stopTimes[departure].stopPoint.id },
            arrivalID: reference.arrivalID.map { _ in journey.stopTimes[arrival].stopPoint.id }
        )
    }

    /// Which of two trips of one day to keep: the one with live data. Same rule as
    /// in `StationDeparture.withoutDoubles`, which tells where it comes from.
    func isMorePrecise(than other: Trip) -> Bool {
        (departureID?.count ?? 0, journey.stopTimes.count, journey.id)
            > (other.departureID?.count ?? 0, other.journey.stopTimes.count, other.journey.id)
    }
}
