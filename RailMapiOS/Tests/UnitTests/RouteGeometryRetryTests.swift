//
//  RouteGeometryRetryTests.swift
//  RailMapiOSTests
//

import ComposableArchitecture
import CoreLocation
import Foundation
import Testing

// The app sources are compiled into this test target (see Project.swift),
// so the code under test is already in this module — no import needed.

@MainActor
@Suite("Shapes without a network")
struct RouteGeometryRetryTests {

    private let stops = [
        CLLocationCoordinate2D(latitude: 48.84, longitude: 2.37), CLLocationCoordinate2D(latitude: 45.76, longitude: 4.86)
    ]
    private let tracks = [
        CLLocationCoordinate2D(latitude: 48.84, longitude: 2.37), CLLocationCoordinate2D(latitude: 47, longitude: 4),
        CLLocationCoordinate2D(latitude: 45.76, longitude: 4.86)
    ]

    private func store(clock: TestClock<Duration>, answer: @escaping @Sendable () throws -> TrainShapeResult) -> TestStoreOf<MapFeature> {
        let route = TrainRoute(id: UUID(), coordinates: stops, company: "TGV INOUI", headsign: "6123", isPast: false)
        let store = TestStore(initialState: MapFeature.State()) { MapFeature() } withDependencies: {
            $0.continuousClock = clock
            $0.mapClient.generateTrainRoutes = { _ in [route] }
            $0.routeGeometryClient.fetchRouteShape = { _, _, _ in try answer() }
            $0.routeGeometryClient.fetchRouteGeometry = { _ in try answer().coordinates }
        }
        store.exhaustivity = .off
        return store
    }

    @Test("A shape is asked for again until the network is back")
    func offline() async {
        let clock = TestClock(), isOnline = LockIsolated(false), tracks = tracks
        let store = store(clock: clock) {
            guard isOnline.value else { throw URLError(.notConnectedToInternet) }
            return TrainShapeResult(coordinates: tracks, shapeSource: "signal-osrm")
        }
        await store.send(.journeysUpdated([]))
        await store.receive(\.routeGeometryFailed)
        await clock.advance(by: MapFeature.retryInterval)
        await store.receive(\.retryRouteGeometry)
        await store.receive(\.routeGeometryFailed)

        isOnline.setValue(true)
        await clock.advance(by: MapFeature.retryInterval)
        await store.receive(\.routeGeometryResolved)
        #expect(store.state.trainRoutes.first?.routeCoordinates.count == 3)
        await store.finish()
    }

    @Test("A place without tracks is not asked for again")
    func noTracks() async {
        let store = store(clock: TestClock()) { throw TransitError.trainNotFound }
        await store.send(.journeysUpdated([]))
        await store.receive(\.routeGeometryFailed)
        // Nothing left to wait for.
        await store.finish()
    }
}
