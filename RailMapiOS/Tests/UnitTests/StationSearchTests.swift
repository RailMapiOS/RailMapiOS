//
//  StationSearchTests.swift
//  RailMapiOSTests
//
//  From a station to a saved journey, for trains that may have no number.
//

import ComposableArchitecture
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

    // MARK: - All networks

    @Test("The device and the server share the networks")
    func policy() {
        BackendPolicy.debugChoice = nil
        #expect(BackendPolicy.current.sources(of: .onDevice) == ["sncf-ter", "trenitalia-fr", "eurostar", "renfe"])
        #expect(BackendPolicy.current.sources(of: .api) == ["db", "sbb", "sncb", "renfe-cercanias"])
    }

    @Test("A station of several networks is one result, and the busiest are the first")
    func merge() {
        func station(_ name: String, _ source: String, _ latitude: Double, trains: Int) -> TransitStation {
            TransitStation(name: name, stops: [source: [name]], latitude: latitude, longitude: 7.59, trainCount: trains)
        }
        let stations = TransitStation.merged([
            station("Basel Dreispitz", "sbb", 47.530, trains: 90), station("Bâle", "sncf-ter", 47.5474, trains: 40),
            station("Basel SBB", "sbb", 47.5476, trains: 900), station("S+U Basel West", "db", 47.60, trains: 300),
            station("Solothurn Baseltor", "sbb", 47.2, trains: 5000)
        ], matching: "bas")
        #expect(stations.map(\.name) == ["Bâle", "S+U Basel West", "Basel Dreispitz", "Solothurn Baseltor"])
        #expect(stations.first?.stops == ["sncf-ter": ["Bâle"], "sbb": ["Basel SBB"]])
    }

    // MARK: - Server

    @Test("The stations of the server, without the networks it does not have")
    func serverStations() async throws {
        let server = server { url in
            url.query()?.contains("source=sbb") == true
                ? (200, #"{"stations": [{"id": "P1", "name": "Bern", "lat": 46.9, "lon": 7.4, "train_count": 12}]}"#) : (400, "{}")
        }
        let stations = try await server.stations(matching: "bern", sources: ["sncb", "sbb"])
        #expect(stations.map(\.name) == ["Bern"])
        #expect(stations.first?.stops == ["sbb": ["P1"]])
        #expect(stations.first?.trainCount == 12)
    }

    @Test("A day with many trains is read in several answers, each train once")
    func serverDepartures() async throws {
        // One train a minute from midnight to 05:00.
        let asked = LockIsolated<[String]>([])
        let server = server { url in
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let from = query.first { $0.name == "from" }?.value ?? ""
            asked.withValue { $0.append(from) }
            let clock = from.split(separator: ":").compactMap { Int($0) }
            let trains = ((clock[0] * 60 + clock[1])...300).prefix(200).map { minute in
                let time = String(format: "%02d:%02d:00", minute / 60, minute % 60)
                return #"{"trip_id": "T\#(minute)", "stop_id": "P1", "service_date": "2026-12-29", "departure_time": "\#(time)", "#
                    + #""train_number": "\#(minute)", "operator": "SBB", "next_stations": ["Olten", "Chur"]}"#
            }
            return (200, #"{"timezone": "Europe/Zurich", "departures": [\#(trains.joined(separator: ","))]}"#)
        }
        let station = TransitStation(name: "Bern", stops: ["sbb": ["P1"]])
        let departures = try await server.departures(from: station, on: try #require(Date(isoDay: "2026-12-29")))
        #expect(asked.value == ["00:00", "03:19"])
        #expect(departures.count == 301)
        #expect(departures.first?.date == (try Date("2026-12-28T23:00:00Z", strategy: .iso8601)))
        #expect(departures.first?.company == "SBB")
        #expect(departures.first?.goes(to: "olten") == true)
    }

    @Test("A trip id is sent whole, and a trip that is gone is an error")
    func serverTrip() async throws {
        let paths = LockIsolated<[String]>([])
        let server = server { url in
            paths.withValue { $0.append(url.absoluteString) }
            return (404, "{}")
        }
        let day = Date()
        let departure = StationDeparture(
            tripID: "a/b:c é", source: "sbb", stopID: "", number: nil, company: nil, date: day, time: "", firstDay: day, nextStations: []
        )
        await #expect(throws: TransitError.trainNotFound) { _ = try await server.vehicleJourney(of: departure) }
        #expect(paths.value == ["https://example.com/trips/a%2Fb%3Ac%20%C3%A9?source=sbb"])
    }

    private func server(_ answer: @escaping @Sendable (URL) -> (Int, String)) -> APIBackend {
        APIBackend(baseURL: "https://example.com", load: { request in
            guard let url = request.url else { throw URLError(.badURL) }
            let (status, body) = answer(url)
            return (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        })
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
