//
//  OnDeviceBackendTests.swift
//  RailMapiOSTests
//
//  Trips read on the device must look like those of RailMapAPI, and give the
//  right dates once saved.
//

import Foundation
import OnDeviceTransit
import Testing
// The app sources are compiled into this test target (see Project.swift),
// so the code under test is already in this module — no import needed.

@Suite("On-device timetables")
struct OnDeviceBackendTests {

    @Test("A network that is not read on the device is an error")
    func unknownNetwork() async {
        let backend = OnDeviceBackend(sources: [:], following: APIBackend())
        await #expect(throws: TransitError.unknownNetwork("sncb")) {
            _ = try await backend.vehicleJourneys(trainNumber: "512", source: "sncb")
        }
    }

    @Test("Eurostar and Renfe are read on the device, the others through RailMapAPI")
    func policy() {
        BackendPolicy.debugChoice = nil
        #expect(BackendPolicy.current.choice(for: "eurostar") == .onDevice)
        #expect(BackendPolicy.current.choice(for: "renfe") == .onDevice)
        #expect(BackendPolicy.current.choice(for: "sncf-ter") == .api)
    }

    // MARK: - Times

    @Test("Each stop is read in its time zone")
    func timeZones() throws {
        // 9002: leaves London at 06:31, arrives in Paris at 09:49.
        let journey = VehicleJourney.sample(headsign: "9002", departure: "06:31:00", arrival: "09:49:00")
            .with(timeZones: ["Europe/London", "Europe/Paris"])
        #expect(journey.duration() == 8280.0)

        let times = journey.times(on: try day(2026, 12, 28))
        #expect(times[0].departure == (try Date("2026-12-28T06:31:00Z", strategy: .iso8601)))
        #expect(times[1].arrival == (try Date("2026-12-28T08:49:00Z", strategy: .iso8601)))
    }

    @Test("Without a time zone, times are French")
    func defaultTimeZone() throws {
        let times = VehicleJourney.sample(headsign: "6123").times(on: try day(2026, 7, 1))
        #expect(times[0].departure == (try Date("2026-07-01T06:00:00Z", strategy: .iso8601)))
    }

    @Test("A night train arrives the next day", arguments: ["21:40:00", "214000"])
    func midnight(departure: String) throws {
        let journey = VehicleJourney.sample(headsign: "3731", departure: departure, arrival: "07:10:00")
        #expect(journey.duration() == 9.5 * 3600)

        var row = DateRow(journeyId: journey.id, date: try day(2026, 12, 28), journey: journey)
        row.departureStationID = "paris"
        row.arrivalStationID = "lyon"
        let saved = try #require(row.toNewJourneyModel())
        #expect(saved.endDate == (try Date("2026-12-29T06:10:00Z", strategy: .iso8601)))
    }

    /// Midnight in the current time zone, as given by the date picker.
    private func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(Calendar.current.date(from: DateComponents(year: year, month: month, day: day)))
    }
}

private extension VehicleJourney {
    func with(timeZones: [String]) -> VehicleJourney {
        VehicleJourney(
            id: id, name: name, journeyPattern: journeyPattern,
            stopTimes: zip(stopTimes, timeZones).map { stop, timeZone in
                var stop = stop
                stop.timeZone = timeZone
                return stop
            },
            codes: codes, validityPattern: validityPattern, calendars: calendars,
            trip: trip, disruptions: disruptions, headsign: headsign, source: source
        )
    }
}
