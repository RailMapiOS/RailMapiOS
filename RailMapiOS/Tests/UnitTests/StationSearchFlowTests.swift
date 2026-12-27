//
//  StationSearchFlowTests.swift
//  RailMapiOSTests
//
//  Drives the search screen from a station name to the confirmation.
//

import ComposableArchitecture
import Foundation
import Testing
// The app sources are compiled into this test target (see Project.swift),
// so the code under test is already in this module — no import needed.

@MainActor
@Suite("Station search, through the screens")
struct StationSearchFlowTests {

    private let station = TransitStation(name: "Paris Gare de Lyon", stops: ["trenitalia-fr": ["paris"]])

    @Test("A text that is not a train number finds stations")
    func search() async {
        var state = BottomSheetFeature.State()
        state.selectedTab = .search
        let store = TestStore(initialState: state) { BottomSheetFeature() } withDependencies: {
            $0.trainIdentifierParser = .liveValue
            $0.journeyFilterClient = .liveValue
            $0.stationClient.stations = { [station] text in text == "gare de lyon" ? [station] : [] }
        }
        store.exhaustivity = .off

        await store.send(.searchTextChanged("gare de lyon"))
        await store.receive(\.stationsReceived, timeout: .seconds(5))
        #expect(store.state.stations == [station])
        #expect(!store.state.isSearchingAPI)

        // The start of a number searches nothing yet, and the stations go.
        await store.send(.searchTextChanged("6"))
        #expect(store.state.stations.isEmpty)
    }

    @Test("A failure is told apart from an empty answer")
    func failure() async {
        var state = BottomSheetFeature.State()
        state.selectedTab = .search
        let store = TestStore(initialState: state) { BottomSheetFeature() } withDependencies: {
            $0.trainIdentifierParser = .liveValue
            $0.journeyFilterClient = .liveValue
            $0.stationClient.stations = { _ in throw URLError(.notConnectedToInternet) }
        }
        store.exhaustivity = .off

        await store.send(.searchTextChanged("lyon"))
        await store.receive(\.searchFailed, timeout: .seconds(5))
        #expect(store.state.hasSearchFailed)
    }

    @Test("From a station to the confirmation, without asking for the day again")
    func pickTrain() async throws {
        let firstDay = try #require(Date(isoDay: "2026-12-29"))
        let departure = StationDeparture(
            tripID: "T1", source: "trenitalia-fr", stopID: "paris", number: nil, company: "Trenitalia",
            date: firstDay, time: "14:14:00", firstDay: firstDay, nextStations: ["Lyon"]
        )
        let journey = VehicleJourney.sample(id: "T1", headsign: "", source: "trenitalia-fr", departure: "14:14:00", arrival: "16:10:00")
        let store = TestStore(initialState: BottomSheetFeature.State()) { BottomSheetFeature() } withDependencies: {
            $0.stationClient.departures = { _, _ in [departure] }
            $0.stationClient.vehicleJourney = { _ in journey }
            $0.geocoderClient.reverseGeocode = { _, _ in nil }
        }
        store.exhaustivity = .off

        await store.send(.stationTapped(station))
        await store.send(.path(.element(id: 0, action: .departures(.onAppear))))
        await store.receive(\.path[id: 0].departures.departuresReceived)
        await store.send(.path(.element(id: 0, action: .departures(.departureTapped(departure)))))
        await store.receive(\.path[id: 0].departures.delegate.trainPicked)

        let picker = try #require(store.state.path[id: 1]?.stationPicker)
        #expect(picker.departureStation == "paris")
        #expect(picker.pickerMode == .dropOffArrival)

        await store.send(.path(.element(id: 1, action: .stationPicker(.stationTapped(journey.stopTimes[1])))))
        await store.send(.path(.element(id: 1, action: .stationPicker(.confirmTapped))))
        await store.receive(\.path[id: 1].stationPicker.delegate.stationsAndDayConfirmed)

        let picked = try #require(store.state.path[id: 2]?.confirmation?.pickedJourney)
        #expect(picked.date == firstDay)
        #expect(picked.toNewJourneyModel()?.source == "trenitalia-fr")
        await store.skipInFlightEffects()
    }
}
