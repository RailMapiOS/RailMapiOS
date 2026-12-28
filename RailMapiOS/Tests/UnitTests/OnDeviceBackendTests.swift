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
        let backend = OnDeviceBackend(sources: [:])
        await #expect(throws: TransitError.unknownNetwork("sncb")) {
            _ = try await backend.vehicleJourneys(trainNumber: "512", source: "sncb")
        }
    }

    @Test("A canceled train is known, even without a timetable")
    func canceled() async throws {
        // A file of GTFS Realtime: the trip T1, whose schedule relationship is 3.
        let trip = Data([0x0A, 2]) + Data("T1".utf8) + Data([0x20, 3])
        let update = Data([0x0A, UInt8(trip.count)]) + trip
        let entity = Data([0x0A, 1]) + Data("1".utf8) + Data([0x1A, UInt8(update.count)]) + update
        let file = Data([0x0A, 5, 0x0A, 3]) + Data("2.0".utf8) + Data([0x12, UInt8(entity.count)]) + entity

        let url = URL(string: "https://example.com/feed")!
        let backend = OnDeviceBackend(
            store: TimetableStore(folder: .temporaryDirectory.appending(path: UUID().uuidString), download: { _ in throw URLError(.timedOut) }),
            liveStore: LiveStore(download: { _ in
                (file, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }),
            sources: ["test": TimetableSource(url: url, live: LiveSource(tripUpdates: url))]
        )
        #expect(try await backend.tripUpdate(tripID: "T1", source: "test")?.isCancelled == true)
        #expect(try await backend.tripUpdate(tripID: "T2", source: "test") == nil)
        #expect(try await backend.vehiclePosition(tripID: "T1", source: "test") == nil)
        #expect(try await backend.alerts(source: "test", tripID: "T1").isEmpty)
    }

    @Test("A network is read on the device if it can be, and through RailMapAPI otherwise", arguments: TransitNetwork.allCases)
    func policy(network: TransitNetwork) {
        BackendPolicy.debugChoice = nil
        let canBeRead = TimetableSource.all[network.rawValue] != nil
        #expect(BackendPolicy.current.choice(for: network.rawValue) == (canBeRead ? .onDevice : .api))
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

    @MainActor
    @Test("The duration is that of the passenger, who may leave before the last station", arguments: [
        ("paris", "lyon", "03h20"), ("lyon", "dortmund", "01h28"), (nil, nil, "04h48")
    ])
    func pickedStations(from departureID: String?, to arrivalID: String?, duration: String) {
        let journey = VehicleJourney.sample(headsign: "9471", departure: "17:55:00", arrival: "21:15:00")
            .extended(to: "dortmund", at: "22:43:00")
        let row = SearchJourneyDataSource(journey: journey, departureStationID: departureID, arrivalStationID: arrivalID)
        #expect(row.duration == duration)
    }

    /// Midnight in the current time zone, as given by the date picker.
    private func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(Calendar.current.date(from: DateComponents(year: year, month: month, day: day)))
    }
}

private extension VehicleJourney {
    func extended(to station: String, at time: String) -> VehicleJourney {
        let stop = StopTime(
            arrivalTime: time, utcArrivalTime: "", departureTime: time, utcDepartureTime: "", headsign: headsign,
            stopPoint: StopPoint(
                id: station, name: station, codes: [], label: station,
                coord: Coord(lon: "7.46", lat: "51.52"), links: [], equipments: []
            ),
            pickupAllowed: true, dropOffAllowed: true, skippedStop: false
        )
        return VehicleJourney(
            id: id, name: name, journeyPattern: journeyPattern, stopTimes: stopTimes + [stop],
            codes: codes, validityPattern: validityPattern, calendars: calendars,
            trip: trip, disruptions: disruptions, headsign: headsign, source: source
        )
    }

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
