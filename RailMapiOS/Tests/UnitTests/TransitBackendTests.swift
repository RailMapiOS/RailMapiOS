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

    @Test("A train of an unknown network is searched by the device and the server")
    func unknownNetwork() async throws {
        let trains = try await router(StubBackend(name: "device"), StubBackend(name: "server", departure: "12:00:00"))
            .vehicleJourneys(trainNumber: "9471")
        #expect(trains.map(\.id) == ["device", "server"])
    }

    @Test("A train that both have is the one of the device")
    func sameTrain() async throws {
        let router = router(StubBackend(name: "device"), StubBackend(name: "server"))
        #expect(try await router.vehicleJourneys(trainNumber: "9571").map(\.id) == ["device"])
        let station = TransitStation(name: "Paris", stops: ["sncf-ter": ["a"], "db": ["b"]])
        #expect(try await router.departures(from: station, on: Date()).map(\.tripID) == ["device"])
    }

    @Test("Without the server, the device still answers")
    func serverIsOff() async throws {
        let router = router(StubBackend(name: "device"), StubBackend(name: "server", isOff: true))
        #expect(try await router.vehicleJourneys(trainNumber: "6123").map(\.id) == ["device"])
        #expect(try await router.stations(matching: "paris").map(\.name) == ["device"])
        let station = TransitStation(name: "Paris", stops: ["sncf-ter": ["a"], "db": ["b"]])
        #expect(try await router.departures(from: station, on: Date()).map(\.tripID) == ["device"])
    }

    @Test("Nothing found while the server is off is a failure, not an empty answer")
    func nothingFound() async {
        let router = router(StubBackend(name: "device", isEmpty: true), StubBackend(name: "server", isOff: true))
        await #expect(throws: TransitError.incompleteSearch) { _ = try await router.vehicleJourneys(trainNumber: "763") }
        await #expect(throws: TransitError.incompleteSearch) { _ = try await router.stations(matching: "bern") }
    }

    private func router(_ device: StubBackend, _ server: StubBackend) -> TransitRouter {
        TransitRouter(
            policy: { BackendPolicy(standard: .onDevice, bySource: ["db": .api]) }, backends: [.onDevice: device, .api: server]
        )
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

    @Test("The server names the operator, which gives the logo or its initials", arguments: [
        ("DB Fernverkehr AG", "Deutsche Bahn", "DB"), ("DB Regio AG Bayern", "Deutsche Bahn", "DB"),
        ("Schweizerische Bundesbahnen SBB", "SBB", "SBB"), ("SBB GmbH (Grenzverkehr)", "SBB", "SBB"),
        ("BLS AG (bls)", "BLS", "BLS"), ("CD", "ČD", "ČD"), ("Ceske Drahy", "ČD", "ČD"),
        ("S-Bahn Berlin GmbH", "S-Bahn", "SB"), ("S-Bahn Hamburg", "S-Bahn", "SB"),
        ("Schweizerische Südostbahn (sob)", "SOB", "SOB"), ("Österreichische Bundesbahnen", "ÖBB", "ÖBB"),
        ("Regionalverkehr Bern-Solothurn", "Regionalverkehr Bern-Solothurn", "RBS"),
        ("Bayerische Regiobahn", "Bayerische Regiobahn", "BR"), ("WESTbahn", "WESTbahn", "WE")
    ])
    func operators(name: String, company: String, initials: String) {
        let train = VehicleJourney.sample(headsign: "1", source: "db", operatorName: name)
        #expect(train.company == company)
        #expect(CompanyLogo.initials(of: company) == initials)
        #expect(CompanyLogo.initials(of: "—") == nil)
    }

    @Test("The names of the timetables lead to a logo", arguments: [
        ("Regionalverkehr Bern-Solothurn", "rbs"), ("Rhätische Bahn", "rhb"), ("CFL1", "cfl"),
        ("Matterhorn Gotthard Bahn (fo)", "mgb"), ("ODEG Ostdeutsche Eisenbahn GmbH", "odeg"), ("agilis-Schnellzug", "agilis"),
        ("INTERCITES", "SNCF"), ("TER Grand Est", "fluo"),
        ("TramTrain Grand Est", "fluo"), ("TramTrain Pays de la Loire", "TER"),
        ("TER Provence-Alpes-Côte d'Azur", "zou"), ("TER Occitanie", "TER"), ("Terminal", nil), ("Traditionsverein Kleinbahn", nil)
    ])
    func logos(name: String, image: String?) {
        #expect(CompanyLogo.imageName(of: name) == image)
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
    var departure = "08:00:00"
    var isOff = false
    var isEmpty = false

    private func answer<Answer>(_ answer: Answer) throws -> [Answer] {
        if isOff { throw URLError(.cannotConnectToHost) }
        return isEmpty ? [] : [answer]
    }

    func vehicleJourneys(trainNumber: String, source: String) async throws -> [VehicleJourney] {
        try answer(.sample(id: name, headsign: trainNumber, source: source, departure: departure))
    }
    func vehicleJourneys(trainNumber: String, sources: [String]) async throws -> [VehicleJourney] {
        try answer(.sample(
            id: name, headsign: trainNumber, source: name, departure: departure, arrival: departure == "08:00:00" ? "10:00:00" : "14:00:00"
        ))
    }
    func stations(matching text: String, sources: [String]) async throws -> [TransitStation] {
        try answer(TransitStation(name: name, stops: [:]))
    }
    func departures(from station: TransitStation, on day: Date) async throws -> [StationDeparture] {
        try answer(StationDeparture(
            tripID: name, source: name, stopID: "", number: "9571", company: nil, date: day, time: departure, firstDay: day,
            nextStations: []
        ))
    }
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
        operatorName: String? = nil, stations: [String] = ["paris", "lyon"], platform: String = "", days: [String] = [],
        hasPositions: Bool = true
    ) -> VehicleJourney {
        func stop(_ id: String, _ time: String) -> StopTime {
            // Each name has its own place.
            let latitude = 40 + Double(id.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 1000 }) / 50
            return StopTime(
                arrivalTime: time, utcArrivalTime: "", departureTime: time, utcDepartureTime: "", headsign: headsign,
                stopPoint: StopPoint(
                    id: id + platform, name: id.capitalized, codes: [], label: id.capitalized,
                    coord: hasPositions ? Coord(lon: "2.37", lat: "\(latitude)") : Coord(lon: "0.0", lat: "0.0"), links: [], equipments: []
                ),
                pickupAllowed: true, dropOffAllowed: true, skippedStop: false
            )
        }
        let calendar = VehicleCalendar(
            weekPattern: WeekPattern(
                monday: false, tuesday: false, wednesday: false, thursday: false, friday: false, saturday: false, sunday: false
            ),
            exceptions: days.map { Exception(datetime: $0, type: .add) }, activePeriods: []
        )
        return VehicleJourney(
            id: id, name: headsign, journeyPattern: JourneyPattern(id: id, name: headsign),
            stopTimes: stations.map { stop($0, $0 == stations.last ? arrival : departure) }, codes: [],
            validityPattern: ValidityPattern(beginningDate: "", days: ""), calendars: [calendar],
            trip: JourneyPattern(id: id, name: headsign), disruptions: [], headsign: headsign, source: source,
            operatorName: operatorName
        )
    }
}
