//
//  TrainNumberSearchTests.swift
//  RailMapiOSTests
//
//  A number typed alone does not tell the network of the train.
//

import ComposableArchitecture
import Foundation
import OnDeviceTransit
import Testing
// The app sources are compiled into this test target (see Project.swift),
// so the code under test is already in this module — no import needed.

@MainActor
@Suite("Search by train number")
struct TrainNumberSearchTests {

    private let sources = BackendPolicy.current.sources(of: .onDevice)

    // MARK: - Networks

    @Test("A number is searched in all the networks", arguments: [
        ("6123", ["sncf-ter"]), ("9471", ["eurostar"]), ("9002", ["sncf-ter", "eurostar"]), ("1111", [])
    ])
    func allNetworks(number: String, networks: [String]) async throws {
        let backend = try backend(["sncf-ter": ["6123", "9002"], "eurostar": ["9471", "9002"]])
        let journeys = try await backend.vehicleJourneys(trainNumber: number, sources: sources)
        #expect(journeys.map(\.source) == networks)
        #expect(SearchResultsService().groupResults(journeys).count == networks.count)
    }

    @Test("A network that cannot be read hides neither the others, nor that the answer is incomplete")
    func failure() async throws {
        let backend = try backend(["sncf-ter": ["6123"], "eurostar": nil])
        #expect(try await backend.vehicleJourneys(trainNumber: "6123", sources: sources).map(\.source) == ["sncf-ter"])
        await #expect(throws: TransitError.incompleteSearch) { _ = try await backend.vehicleJourneys(trainNumber: "9471", sources: sources) }
    }

    // MARK: - Doubles

    @Test("A train that two suppliers give to two operators is one result, with the most precise ids")
    func double() {
        let stations = ["Frankfurt", "Berlin", "Brandenburg"]
        let results = SearchResultsService().groupResults([
            .sample(id: "3532818683", headsign: "73768", source: "db", operatorName: "Ostdeutsche Eisenbahn GmbH", stations: stations),
            .sample(id: "3519394375", headsign: "73768", source: "db", operatorName: "ODEG Ostdeutsche Eisenbahn GmbH", stations: stations, platform: ":3:54")
        ])
        #expect(results.map(\.representative.id) == ["3519394375"])
        #expect(results.first?.trips.count == 2)
    }

    @Test("Two trains with one number that meet in one station stay apart")
    func sameNumberSameStation() {
        let results = SearchResultsService().groupResults([
            .sample(id: "a", headsign: "3165", source: "db", operatorName: "S-Bahn Berlin GmbH", stations: ["Spandau", "Berlin", "Erkner"]),
            .sample(id: "b", headsign: "3165", source: "db", operatorName: "DB Regio AG Nordost", stations: ["Wustermark", "Berlin", "Südkreuz"])
        ])
        #expect(Set(results.map(\.representative.id)) == ["a", "b"])
    }

    // MARK: - Trip of the day

    @Test("Each day is saved with the trip that runs that day")
    func tripOfTheDay() throws {
        // The trips of ÖBB 23. The first runs every day, but is never in the realtime feed.
        let trips = [
            trip("3466820628", days: ["2099-12-28", "2099-12-31", "2100-01-11"]),
            trip("3532977738", days: ["2099-12-28", "2099-12-31"]),
            trip("3532977742", days: ["2100-01-11"])
        ]
        for trips in [trips, trips.reversed()] {
            #expect(try savedTrips(trips, from: "passau", to: "wien") == [
                "2099-12-28": "3532977738", "2099-12-31": "3532977738", "2100-01-11": "3532977742"
            ])
        }
    }

    @Test("The trip of a day is found when it names its stations otherwise, and the most precise ids win")
    func otherStopIDs() throws {
        let trips = [
            trip("3532819303", days: ["2099-12-28", "2099-12-29"]),
            trip("3519398071", platform: ":1:50", days: ["2099-12-29", "2099-12-30"])
        ]
        let days = ["2099-12-28": "3532819303", "2099-12-29": "3519398071", "2099-12-30": "3519398071"]
        #expect(try savedTrips(trips, from: "passau", to: "wien") == days)
        #expect(try savedTrips(trips, from: "passau:1:50", to: "wien:1:50") == days)
    }

    @Test("A station whose position is not known is found by its name", arguments: [(true, false), (false, true), (false, false)])
    func unknownPositions(first: Bool, second: Bool) throws {
        let trips = [
            trip("a", days: ["2099-12-28"], hasPositions: first),
            trip("b", platform: ":1", days: ["2099-12-29"], hasPositions: second)
        ]
        #expect(try savedTrips(trips, from: "passau", to: "wien") == ["2099-12-28": "a", "2099-12-29": "b"])
        // Two unknown positions are not one place.
        #expect(try savedTrips(trips, from: "linz", to: "wien") == ["2099-12-28": "a", "2099-12-29": "b"])
    }

    @Test("The days when the train does not go from one station to the other are left out")
    func otherStations() throws {
        let trips = [
            trip("full", days: ["2099-12-28"]),
            trip("short", stations: ["linz", "wien"], days: ["2099-12-29"]),
            trip("back", stations: ["wien", "linz", "passau"], days: ["2099-12-30"])
        ]
        #expect(try savedTrips(trips, from: "passau", to: "wien") == ["2099-12-28": "full"])
        #expect(try savedTrips(trips, from: "linz", to: "wien") == ["2099-12-28": "full", "2099-12-29": "short"])
        #expect(try savedTrips(trips, from: "wien", to: "passau") == ["2099-12-30": "back"])
    }

    @Test("The calendar opens on the first day of the train")
    func firstMonth() async throws {
        var state = BottomSheetFeature.State()
        state.rawSearchTrips = [trip("a", days: ["2100-02-03"])]
        state.path.append(.stationPicker(StationPickerFeature.State(journey: state.rawSearchTrips[0])))
        let id = try #require(state.path.ids.first)
        let store = TestStore(initialState: state) { BottomSheetFeature() } withDependencies: { $0.journeyFilterClient = .liveValue }
        store.exhaustivity = .off
        var row = DateRow(journeyId: "a", date: Date(), journey: state.rawSearchTrips[0])
        (row.departureStationID, row.arrivalStationID) = ("passau", "wien")
        await store.send(.path(.element(id: id, action: .stationPicker(.delegate(.stationsConfirmed(row))))))
        guard case .datePicker(let picker)? = store.state.path.last else { return #expect(Bool(false), "No calendar") }
        #expect(picker.displayedMonth.isoDay == "2100-02-03")
    }

    private func trip(
        _ id: String, stations: [String] = ["passau", "linz", "wien"], platform: String = "", days: [String],
        hasPositions: Bool = true
    ) -> VehicleJourney {
        .sample(
            id: id, headsign: "23", source: "db", stations: stations, platform: platform, days: days, hasPositions: hasPositions
        )
    }

    /// The trip id saved for each day, which is the one asked for live data.
    private func savedTrips(_ trips: [VehicleJourney], from departure: String, to arrival: String) throws -> [String: String] {
        let rows = JourneyFilterService().buildDateRows(from: trips, departureStationID: departure, arrivalStationID: arrival)
        return try Dictionary(uniqueKeysWithValues: rows.map { ($0.date.isoDay, try #require($0.toNewJourneyModel()).idVehicleJourney) })
    }

    // MARK: - Screen

    @Test("Only a prefix limits the search to a network", arguments: [
        ("9471", nil), ("EUR9471", "eurostar"), ("TGV 6123", "sncf-tgv"),
        ("ICE 287", "db"), ("763", nil), ("IC 763", nil), ("IR 2123", nil)
    ])
    func prefix(text: String, source: String?) async {
        let asked = LockIsolated<[String?]>([])
        var state = BottomSheetFeature.State()
        state.selectedTab = .search
        let store = TestStore(initialState: state) { BottomSheetFeature() } withDependencies: {
            $0.trainIdentifierParser = .liveValue
            $0.journeyFilterClient = .liveValue
            $0.searchResultsClient = .liveValue
            $0.vehicleJourneyClient.fetchVehicleJourneys = { number, source in
                asked.withValue { $0.append(source) }
                return [.sample(headsign: number, source: source)]
            }
        }
        store.exhaustivity = .off

        await store.send(.searchTextChanged(text))
        await store.receive(\.searchResultsReceived, timeout: .seconds(5))
        #expect(asked.value == [source])
        #expect(store.state.searchResults.count == 1)
    }

    @Test("The days to choose from are those of the train, not of others with its number")
    func daysOfTheTrain() async throws {
        let store = TestStore(initialState: BottomSheetFeature.State()) { BottomSheetFeature() } withDependencies: {
            $0.searchResultsClient = .liveValue
        }
        store.exhaustivity = .off
        await store.send(.searchResultsReceived([
            .sample(id: "a", headsign: "763", source: "sbb", operatorName: "SBB", stations: ["Basel", "Chur"]),
            .sample(id: "b", headsign: "763", source: "sbb", operatorName: "BLM", stations: ["Grütschalp", "Mürren"])
        ]))
        let chur = try #require(store.state.searchResults.first { $0.destinationName == "Chur" })
        await store.send(.searchResultTapped(chur))
        #expect(store.state.rawSearchTrips.map(\.id) == ["a"])
    }

    // MARK: - Helpers

    /// - Parameter networks: The numbers of their trains, or nil for a network that does not answer.
    private func backend(_ networks: [String: [String]?]) throws -> OnDeviceBackend {
        let files = try networks.compactMapValues { try $0.map(Self.zip) }
        return OnDeviceBackend(
            store: TimetableStore(folder: .temporaryDirectory.appending(path: UUID().uuidString), download: { request in
                guard let url = request.url, let file = files[url.lastPathComponent] else { throw URLError(.timedOut) }
                let copy = URL.temporaryDirectory.appending(path: UUID().uuidString)
                try file.write(to: copy)
                return (copy, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }),
            sources: Dictionary(uniqueKeysWithValues: networks.keys.map {
                ($0, TimetableSource(url: URL(string: "https://example.com/\($0)")!))
            })
        )
    }

    /// A timetable with one trip for each number.
    private static func zip(numbers: [String]) throws -> Data {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = [
            "agency.txt": ["agency_id,agency_name,agency_url,agency_timezone", "X,X,https://example.com,Europe/Paris"],
            "routes.txt": ["route_id,agency_id,route_short_name,route_long_name,route_type", "R,X,R,R,2"],
            "stops.txt": ["stop_id,stop_name,stop_lat,stop_lon", "A,Paris,48.8,2.3", "B,Lyon,45.7,4.8"],
            "calendar_dates.txt": ["service_id,date,exception_type", "S,20991228,1"],
            "trips.txt": ["trip_id,route_id,service_id,trip_short_name"] + numbers.map { "T\($0),R,S,\($0)" },
            "stop_times.txt": ["trip_id,stop_id,stop_sequence,arrival_time,departure_time"]
                + numbers.flatMap { ["T\($0),A,1,08:00:00,08:00:00", "T\($0),B,2,10:00:00,10:00:00"] }
        ]
        for (name, lines) in files {
            try lines.joined(separator: "\n").write(to: folder.appending(path: name), atomically: true, encoding: .utf8)
        }
        // The system makes a ZIP file of a folder when asked to upload it.
        var data = Data(), failure: NSError?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &failure) {
            data = (try? Data(contentsOf: $0)) ?? Data()
        }
        if let failure { throw failure }
        return data
    }
}
