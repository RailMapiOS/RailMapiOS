//
//  DateRow.swift
//  RailMapiOS
//
//  Data model representing a journey on a specific date,
//  with optional departure/arrival station selections.
//

import Foundation

struct DateRow: Identifiable, Hashable {
    let id: UUID = UUID()
    let journeyId: String
    let date: Date
    let journey: VehicleJourney
    var departureStationID: String?
    var arrivalStationID: String?

    var company: String? { journey.company }

    var formattedDate: String {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "d MMM"
        dateFormatter.locale = Locale.current
        return dateFormatter.string(from: date)
    }

    static func == (lhs: DateRow, rhs: DateRow) -> Bool {
        lhs.id == rhs.id && lhs.journeyId == rhs.journeyId && lhs.date == rhs.date
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(journeyId)
        hasher.combine(date)
    }
}

// MARK: - Conversion to NewJourneyModel

extension DateRow {
    func toNewJourneyModel() -> NewJourneyModel? {
        guard let departureID = departureStationID,
              let arrivalID = arrivalStationID,
              let departureIndex = journey.stopTimes.firstIndex(where: { $0.stopPoint.id == departureID }),
              let arrivalIndex = journey.stopTimes.firstIndex(where: { $0.stopPoint.id == arrivalID }) else {
            return nil
        }
        let times = journey.times(on: date)
        guard let startDate = times[departureIndex].departure, let endDate = times[arrivalIndex].arrival else {
            return nil
        }

        let stops = zip(journey.stopTimes, times).compactMap { stopTime, times -> NewStop? in
            guard let arrivalTime = times.arrival, let departureTime = times.departure else { return nil }

            let status: String = {
                if stopTime.stopPoint.id == departureID { return "departure" }
                else if stopTime.stopPoint.id == arrivalID { return "arrival" }
                else { return "" }
            }()

            return NewStop(
                arrivalTimeUTC: arrivalTime,
                departureTimeUTC: departureTime,
                status: status,
                stopInfo: NewStopInfo(
                    id: stopTime.stopPoint.id,
                    label: stopTime.stopPoint.label,
                    // No `?? 0.0` fallback: an unparseable coordinate must stay
                    // nil so the stop is skipped on the map, not pinned to the
                    // Gulf of Guinea and dragged into the camera's bounding box.
                    latitude: stopTime.stopPoint.coord.lat.convertToDouble(),
                    longitude: stopTime.stopPoint.coord.lon.convertToDouble(),
                    adress: "N/A",
                    pickUpAllowed: stopTime.pickupAllowed,
                    dropOffAllowed: stopTime.dropOffAllowed,
                    skippedStop: stopTime.skippedStop
                )
            )
        }

        return NewJourneyModel(
            startDate: startDate,
            endDate: endDate,
            headsign: journey.headsign,
            idVehicleJourney: journey.id,
            company: company ?? "Unknown",
            source: journey.source,
            stops: stops
        )
    }
}
