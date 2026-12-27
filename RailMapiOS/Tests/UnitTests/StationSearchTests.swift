//
//  StationSearchTests.swift
//  RailMapiOSTests
//
//  From a station to a saved journey, for trains that may have no number.
//

import Foundation
import OnDeviceTransit
import Testing
// The app sources are compiled into this test target (see Project.swift),
// so the code under test is already in this module — no import needed.

@Suite("Station search")
struct StationSearchTests {

    // MARK: - Company

    @Test("SNCF brands come from the stop ids", arguments: [
        ("StopPoint:OCETGV INOUI-87686006", "INOUI"), ("StopPoint:OCETrain TER-87722025", "TER"),
        ("StopPoint:OCECar TER-87722025", "TER"), ("StopPoint:OCEOUIGO-87686006", "OUIGO"),
        ("StopPoint:OCEINTERCITES-87547000", "INTERCITES"), ("StopPoint:OCEINTERCITES de nuit-87547000", "INTERCITES"),
        ("StopPoint:OCELyria-87686006", "Lyria"), ("StopPoint:OCECar à réservation-87686006", "SNCF")
    ])
    func sncfBrands(stopID: String, company: String) {
        #expect(TransitNetwork.company(source: "sncf-ter", stopID: stopID) == company)
    }

    @Test("The other networks have one company each", arguments: [
        ("trenitalia-fr", "10007", "Trenitalia"), ("eurostar", "paris_nord_3", "Eurostar"), ("renfe", "87303", "Renfe")
    ])
    func companies(source: String, stopID: String, company: String) {
        #expect(TransitNetwork.company(source: source, stopID: stopID) == company)
    }

    @Test("A station id alone tells nothing")
    func noCompany() {
        #expect(TransitNetwork.company(source: "sncf-ter", stopID: "StopArea:OCE87686006") == nil)
        #expect(TransitNetwork.company(source: nil, stopID: nil) == nil)
    }

    // MARK: - Departures

    @Test("Filtered by any station on the way", arguments: [
        ("", true), ("lyon", true), ("Part-Dieu", true), ("milan", true), ("Marseille", false)
    ])
    func destination(text: String, isShown: Bool) {
        #expect(departure().goes(to: text) == isShown)
    }

    @Test("A day is the same once written and read")
    func days() throws {
        let day = try #require(Date(isoDay: "2027-03-28"))
        #expect(day.isoDay == "2027-03-28")
        #expect(day == Calendar.current.startOfDay(for: day))
        #expect(Date(isoDay: "tomorrow") == nil)
    }

    @Test("Station search does not depend on the network")
    func policy() async {
        BackendPolicy.debugChoice = nil
        #expect(BackendPolicy.current.stations == .onDevice)
        #expect(BackendPolicy.current.choice(for: "trenitalia-fr") == .onDevice)
        await #expect(throws: TransitError.notSupported) { _ = try await APIBackend().stations(matching: "Lyon") }
    }

    // MARK: - Saving

    @MainActor
    @Test("A Trenitalia train is saved with its network, and without a number")
    func trenitalia() throws {
        var row = DateRow(
            journeyId: "T1", date: try #require(Date(isoDay: "2026-12-29")),
            journey: .sample(id: "T1", headsign: "", source: "trenitalia-fr", departure: "14:14:00", arrival: "16:10:00")
        )
        row.departureStationID = "paris"
        row.arrivalStationID = "lyon"
        let model = try #require(row.toNewJourneyModel())
        #expect(model.source == "trenitalia-fr")
        #expect(model.company == "Trenitalia")
        #expect(model.startDate == (try Date("2026-12-29T13:14:00Z", strategy: .iso8601)))
        #expect(model.endDate == (try Date("2026-12-29T15:10:00Z", strategy: .iso8601)))
    }

    private func departure() -> StationDeparture {
        StationDeparture(
            tripID: "T1", source: "trenitalia-fr", stopID: "10007", number: nil, company: "Trenitalia",
            date: Date(), time: "14:14:00", firstDay: Date(), nextStations: ["Lyon-Part-Dieu", "Milano Centrale"]
        )
    }
}
