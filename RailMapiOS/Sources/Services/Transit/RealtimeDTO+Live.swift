//
//  RealtimeDTO+Live.swift
//  RailMapiOS
//
//  The live data read on the device, in the form RailMapAPI gives it.
//

import Foundation
import OnDeviceTransit

extension TripUpdateDTO {
    init(_ trip: LiveTrip) {
        self.init(
            tripID: trip.tripID,
            routeID: trip.routeID,
            scheduleRelationship: trip.scheduleRelationship,
            delay: trip.delay,
            timestamp: trip.timestamp ?? Date(),
            vehicleID: trip.vehicleID,
            stopTimeUpdates: trip.stops.map { stop in
                StopTimeUpdateDTO(
                    stopID: stop.stopID,
                    stopSequence: stop.stopSequence,
                    arrivalDelay: stop.arrivalDelay,
                    arrivalTime: stop.arrivalTime,
                    departureDelay: stop.departureDelay,
                    departureTime: stop.departureTime,
                    scheduleRelationship: stop.scheduleRelationship,
                    platform: stop.platform
                )
            }
        )
    }
}

extension VehiclePositionDTO {
    init(_ position: LivePosition) {
        self.init(
            tripID: position.tripID,
            vehicleID: position.vehicleID,
            latitude: position.latitude,
            longitude: position.longitude,
            bearing: position.bearing,
            speed: position.speed,
            currentStopSequence: position.currentStopSequence,
            currentStatus: position.currentStatus,
            timestamp: position.timestamp ?? Date(),
            occupancyStatus: position.occupancyStatus
        )
    }
}

extension AlertDTO {
    init(_ alert: LiveAlert) {
        self.init(
            alertID: alert.id,
            cause: alert.cause,
            effect: alert.effect,
            url: alert.url,
            headerText: alert.header,
            descriptionText: alert.description,
            activePeriods: alert.periods.map { TimePeriodDTO(start: $0.start, end: $0.end) },
            informedEntities: alert.entities.map {
                EntityDTO(
                    agencyID: $0.agencyID, routeID: $0.routeID, routeType: $0.routeType,
                    tripID: $0.tripID, stopID: $0.stopID, directionID: $0.directionID
                )
            }
        )
    }
}
