//
//  VehicleJourney+Timetable.swift
//  RailMapiOS
//
//  Gives trips read on the device the shape of those of RailMapAPI, so that
//  the screens cannot tell them apart.
//

import Foundation
import OnDeviceTransit

extension VehicleJourney {
    init(_ trip: TimetableTrip, source: String) {
        let number = trip.number ?? ""
        let pattern = JourneyPattern(id: trip.id, name: number)
        let everyDayOff = WeekPattern(
            monday: false, tuesday: false, wednesday: false, thursday: false, friday: false, saturday: false, sunday: false
        )
        self.init(
            id: trip.id,
            name: number,
            journeyPattern: pattern,
            stopTimes: trip.stops.map { StopTime($0, headsign: number) },
            codes: [Code(type: .source, value: "GTFS")],
            validityPattern: ValidityPattern(beginningDate: "", days: ""),
            // The days are already worked out: list them, without any week.
            calendars: [VehicleCalendar(
                weekPattern: everyDayOff,
                exceptions: trip.days.map { Exception(datetime: $0, type: .add) },
                activePeriods: []
            )],
            trip: pattern,
            disruptions: [],
            headsign: number,
            source: source
        )
    }
}

private extension StopTime {
    init(_ stop: TimetableStop, headsign: String) {
        self.init(
            arrivalTime: stop.arrival ?? "",
            utcArrivalTime: "",
            departureTime: stop.departure ?? "",
            utcDepartureTime: "",
            headsign: headsign,
            stopPoint: StopPoint(
                id: stop.stopID,
                name: stop.name,
                codes: [Code(type: .gtfsStopCode, value: stop.stopID)],
                label: stop.name,
                coord: Coord(lon: stop.longitude.map { "\($0)" } ?? "", lat: stop.latitude.map { "\($0)" } ?? ""),
                links: [],
                equipments: []
            ),
            pickupAllowed: stop.canBoard,
            dropOffAllowed: stop.canLeave,
            skippedStop: false,
            timeZone: stop.timeZone.identifier
        )
    }
}
