//
//  TransitBackendTests.swift
//  RailMapiOSTests
//
//  Which backend answers for a network, and which network a journey belongs to.
//

import Foundation
import Testing
// The app sources are compiled into this test target (see Project.swift),
// so the code under test is already in this module — no import needed.

@Suite("Transit backends")
struct TransitBackendTests {

    // MARK: - Routing

    @Test("A network follows the standard backend, unless it has its own")
    func policy() {
        let policy = BackendPolicy(standard: .onDevice, bySource: ["sncb": .api])
        #expect(policy.choice(for: "sncf-ter") == .onDevice)
        #expect(policy.choice(for: "sncb") == .api)
    }

    @Test("Each network is answered by its backend")
    func routing() async throws {
        let router = TransitRouter(
            policy: { BackendPolicy(standard: .onDevice, bySource: ["sncb": .api]) },
            backends: [.onDevice: StubBackend(name: "device"), .api: StubBackend(name: "server")]
        )
        let french = try await router.backend(for: "sncf-ter").vehicleJourneys(trainNumber: "6123", source: "sncf-ter")
        let belgian = try await router.backend(for: "sncb").vehicleJourneys(trainNumber: "512", source: "sncb")
        #expect(french.map(\.id) == ["device"])
        #expect(belgian.map(\.id) == ["server"])
    }

    @Test("A train of an unknown network is searched by the standard backend")
    func unknownNetwork() async throws {
        let router = TransitRouter(
            policy: { BackendPolicy(standard: .onDevice, bySource: ["sncf-ter": .api]) },
            backends: [.onDevice: StubBackend(name: "device"), .api: StubBackend(name: "server")]
        )
        #expect(try await router.standardBackend().vehicleJourneys(trainNumber: "9471").map(\.id) == ["device"])
    }

    @Test("A backend the app does not have is an error, not an empty answer")
    func missingBackend() {
        let router = TransitRouter(policy: { BackendPolicy(standard: .onDevice) }, backends: [.api: StubBackend(name: "server")])
        #expect(throws: TransitError.backendUnavailable(.onDevice, source: "sncf-ter")) {
            try router.backend(for: "sncf-ter")
        }
    }

    // MARK: - Network of a journey

    @Test("The saved network wins over the company name")
    func savedSource() {
        let journey = Journey()
        journey.company = "TER"
        journey.source = "trenitalia-fr"
        #expect(journey.networkSource == "trenitalia-fr")
    }

    @Test("Journeys saved without a network are found by their company", arguments: [
        ("INOUI", "sncf-tgv"), ("TGV INOUI", "sncf-tgv"), ("OUIGO", "sncf-tgv"), ("TER", "sncf-ter"),
        ("Intercités", "sncf-intercites"), ("Eurostar", "eurostar"), ("Deutsche Bahn", "db"),
        ("Trenitalia", "trenitalia-fr"), ("Unknown", "sncf-ter")
    ])
    func guessedSource(company: String, source: String) {
        let journey = Journey()
        journey.company = company
        #expect(journey.networkSource == source)
    }

    @Test("The network goes from the search to the saved journey")
    func sourceIsKept() throws {
        let trip = VehicleJourney.sample(headsign: "", source: "trenitalia-fr")
        var row = DateRow(journeyId: trip.id, date: Date(), journey: trip)
        row.departureStationID = "paris"
        row.arrivalStationID = "lyon"
        #expect(try #require(row.toNewJourneyModel()).source == "trenitalia-fr")
    }

    // MARK: - Grouping

    @Test("Trips with the same number are one result")
    func sameNumber() {
        let results = SearchResultsService().groupResults([
            .sample(id: "a", headsign: "6123"), .sample(id: "b", headsign: "6123", departure: "09:00:00")
        ])
        #expect(results.count == 1)
        #expect(results.first?.trips.count == 2)
    }

    @Test("Trains without a number stay apart, unless they run at the same times")
    func noNumber() {
        let results = SearchResultsService().groupResults([
            .sample(id: "a", headsign: "", source: "trenitalia-fr"),
            .sample(id: "b", headsign: "", source: "trenitalia-fr"),
            .sample(id: "c", headsign: "", source: "trenitalia-fr", departure: "14:14:00")
        ])
        #expect(results.map(\.trips.count).sorted() == [1, 2])
    }

    @Test("A number shared by two operators, or by two regions, is several trains")
    func sharedNumber() {
        let results = SearchResultsService().groupResults([
            .sample(id: "a", headsign: "287", source: "db", operatorName: "DB", stations: ["München", "Kufstein"]),
            .sample(id: "b", headsign: "287", source: "db", operatorName: "ÖBB", stations: ["Kufstein", "Innsbruck"]),
            .sample(id: "c", headsign: "287", source: "db", operatorName: "DB", stations: ["Kiel", "Husum"])
        ])
        #expect(Set(results.map(\.originName)) == ["München", "Kufstein", "Kiel"])
        #expect(Set(results.map(\.id)).count == 3)
    }

    @Test("A train that starts later on some days stays one result, with its longest route")
    func shorterRoute() {
        let results = SearchResultsService().groupResults([
            .sample(id: "a", headsign: "763", source: "sbb", operatorName: "SBB", stations: ["Zürich", "Chur"]),
            .sample(id: "b", headsign: "763", source: "sbb", operatorName: "SBB", stations: ["Basel", "Zürich", "Chur"])
        ])
        #expect(results.map(\.originName) == ["Basel"])
        #expect(results.first?.trips.count == 2)
    }

    // MARK: - Answer of the server

    @Test("The number comes from train_number, or from the headsign without it", arguments: [
        (#""train_number": "287", "operator": "DB Fernverkehr AG","#, "287", "DB Fernverkehr AG"),
        (#""train_number": "","#, "Kufstein", nil), ("", "Kufstein", nil)
    ])
    func serverNumber(fields: String, number: String, operatorName: String?) throws {
        let json = """
        {\(fields) "id": "1", "name": "Kufstein", "headsign": "Kufstein", "stop_times": [], "codes": [], "calendars": [],
         "journey_pattern": {"id": "1", "name": "Kufstein"}, "trip": {"id": "1", "name": "Kufstein"}, "disruptions": [],
         "validity_pattern": {"beginning_date": "", "days": ""}}
        """
        let journey = try JSONDecoder().decode(VehicleJourney.self, from: Data(json.utf8))
        #expect(journey.headsign == number)
        #expect(journey.operatorName == operatorName)
    }
}

// MARK: - Helpers

private struct StubBackend: TransitBackend {
    let name: String

    func vehicleJourneys(trainNumber: String, source: String) async throws -> [VehicleJourney] {
        [.sample(id: name, headsign: trainNumber, source: source)]
    }
    func vehicleJourneys(trainNumber: String) async throws -> [VehicleJourney] { [.sample(id: name, headsign: trainNumber)] }
    func stations(matching text: String) async throws -> [TransitStation] { [TransitStation(name: name, stops: [:])] }
    func departures(from station: TransitStation, on day: Date) async throws -> [StationDeparture] { [] }
    func vehicleJourney(of departure: StationDeparture) async throws -> VehicleJourney {
        .sample(id: name, headsign: "", source: departure.source)
    }
    func tripUpdate(tripID: String, source: String) async throws -> TripUpdateDTO? { nil }
    func vehiclePosition(tripID: String, source: String) async throws -> VehiclePositionDTO? { nil }
    func alerts(source: String, tripID: String?) async throws -> [AlertDTO] { [] }
    func routeShape(trainNumber: String, source: String, tripID: String?) async throws -> TrainShapeResult {
        TrainShapeResult(coordinates: [], shapeSource: name)
    }
}

extension VehicleJourney {
    /// Paris → Lyon, unless other stations are given.
    static func sample(
        id: String = "trip", headsign: String, source: String? = nil,
        departure: String = "08:00:00", arrival: String = "10:00:00",
        operatorName: String? = nil, stations: [String] = ["paris", "lyon"]
    ) -> VehicleJourney {
        func stop(_ id: String, _ time: String) -> StopTime {
            StopTime(
                arrivalTime: time, utcArrivalTime: "", departureTime: time, utcDepartureTime: "", headsign: headsign,
                stopPoint: StopPoint(
                    id: id, name: id.capitalized, codes: [], label: id.capitalized,
                    coord: Coord(lon: "2.37", lat: "48.84"), links: [], equipments: []
                ),
                pickupAllowed: true, dropOffAllowed: true, skippedStop: false
            )
        }
        return VehicleJourney(
            id: id, name: headsign, journeyPattern: JourneyPattern(id: id, name: headsign),
            stopTimes: stations.map { stop($0, $0 == stations.last ? arrival : departure) }, codes: [],
            validityPattern: ValidityPattern(beginningDate: "", days: ""), calendars: [],
            trip: JourneyPattern(id: id, name: headsign), disruptions: [], headsign: headsign, source: source,
            operatorName: operatorName
        )
    }
}
