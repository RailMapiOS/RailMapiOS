//
//  MapFeature.swift
//  RailMapiOS
//

import ComposableArchitecture
import CoreLocation
import Foundation

@Reducer
struct MapFeature {
    @ObservableState
    struct State: Equatable {
        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.trainRoutes == rhs.trainRoutes &&
            lhs.selectedRoute == rhs.selectedRoute &&
            lhs.journeys.compactMap(\.id) == rhs.journeys.compactMap(\.id) &&
            lhs.vehicleMarkers == rhs.vehicleMarkers &&
            lhs.cameraUpdateTrigger == rhs.cameraUpdateTrigger
        }

        var trainRoutes: [TrainRoute] = []
        var selectedRoute: TrainRoute?
        var journeys: [Journey] = []
        /// Live train markers (GTFS-RT vehicle positions, computed by AppFeature).
        var vehicleMarkers: [VehicleMarker] = []
        /// Incremented whenever camera should update — the View reacts to this.
        var cameraUpdateTrigger: Int = 0
    }

    enum Action {
        case journeysUpdated([Journey])
        case selectRoute(TrainRoute?)
        case clearRouteSelection
        case routeGeometryResolved(routeID: UUID, coordinates: [CLLocationCoordinate2D], source: String, journeyID: UUID?)
        /// - Parameter isOffline: The request did not get through, and can later.
        case routeGeometryFailed(routeID: UUID, isOffline: Bool)
        case retryRouteGeometry(routeID: UUID)
        case vehicleMarkersUpdated([VehicleMarker])
        /// Refetch a route's geometry with a real GPS coordinate inserted as a
        /// waypoint between two stops. Used when a live train drifts off the
        /// precomputed shape (e.g. detour, alternate track).
        case refetchShapeWithWaypoint(routeID: UUID, waypoint: CLLocationCoordinate2D, stopInsertionIndex: Int)
    }

    @Dependency(\.routeGeometryClient) var routeGeometry
    @Dependency(\.dataControllerClient) var dataController
    @Dependency(\.mapClient) var mapClient
    @Dependency(\.continuousClock) var clock

    /// How long to wait before asking again for a shape, without a network.
    static let retryInterval: Duration = .seconds(60)

    private enum CancelID: Hashable {
        case retry(UUID)
    }

    var body: some ReducerOf<Self> {
        Reduce { state, action in
            switch action {
            case .journeysUpdated(let journeys):
                let oldIDs = Set(state.journeys.compactMap(\.id))
                let newIDs = Set(journeys.compactMap(\.id))
                let isSameSet = oldIDs == newIDs && !state.trainRoutes.isEmpty
                state.journeys = journeys
                state.trainRoutes = mapClient.generateTrainRoutes(journeys)
                state.cameraUpdateTrigger += 1
                guard !isSameSet else { return .none }
                return resolveGeometries(for: &state)

            case .selectRoute(let route):
                state.selectedRoute = route
                state.cameraUpdateTrigger += 1
                return .none

            case .clearRouteSelection:
                state.selectedRoute = nil
                state.cameraUpdateTrigger += 1
                return .none

            case .routeGeometryResolved(let routeID, let coordinates, let source, let journeyID):
                if let index = state.trainRoutes.firstIndex(where: { $0.id == routeID }),
                   coordinates.count > state.trainRoutes[index].stopCoordinates.count {
                    state.trainRoutes[index].routeCoordinates = coordinates
                    if let journeyID {
                        return .run { _ in
                            await dataController.saveRouteShape(journeyID, coordinates, source)
                        }
                    }
                }
                return .none

            case .routeGeometryFailed(let routeID, let isOffline):
                // A journey can be added in a tunnel: it would keep its straight
                // lines until the next launch.
                guard isOffline else { return .none }
                return .run { send in
                    try await clock.sleep(for: Self.retryInterval)
                    await send(.retryRouteGeometry(routeID: routeID))
                }
                .cancellable(id: CancelID.retry(routeID), cancelInFlight: true)

            case .retryRouteGeometry(let routeID):
                guard let route = state.trainRoutes.first(where: { $0.id == routeID }), Self.needsGeometry(route) else { return .none }
                return resolveGeometry(of: route, in: state)

            case .vehicleMarkersUpdated(let markers):
                state.vehicleMarkers = markers
                return .none

            case .refetchShapeWithWaypoint(let routeID, let waypoint, let stopInsertionIndex):
                guard let index = state.trainRoutes.firstIndex(where: { $0.id == routeID }) else { return .none }
                let route = state.trainRoutes[index]
                guard route.stopCoordinates.count >= 2 else { return .none }

                // Insert waypoint right after stopInsertionIndex (clamped).
                var mutableStops = route.stopCoordinates
                let insertAt = max(0, min(mutableStops.count, stopInsertionIndex + 1))
                mutableStops.insert(waypoint, at: insertAt)
                let stops = mutableStops

                let matchingJourney = state.journeys.first { $0.id == routeID }
                let journeyID = matchingJourney?.id

                return .run { send in
                    do {
                        let resolved = try await routeGeometry.fetchRouteGeometry(stops)
                        await send(.routeGeometryResolved(
                            routeID: routeID,
                            coordinates: resolved,
                            source: "signal-osrm-waypoint",
                            journeyID: journeyID
                        ))
                    } catch {
                        await send(.routeGeometryFailed(routeID: routeID, isOffline: false))
                    }
                }
            }
        }
    }

    // MARK: - Geometry Resolution

    /// Whether a route only has straight lines between its stops.
    private static func needsGeometry(_ route: TrainRoute) -> Bool {
        route.stopCoordinates.count >= 2 && route.routeCoordinates.count <= route.stopCoordinates.count
    }

    private func resolveGeometries(for state: inout State) -> Effect<Action> {
        .merge(state.trainRoutes.filter(Self.needsGeometry).map { resolveGeometry(of: $0, in: state) })
    }

    private func resolveGeometry(of route: TrainRoute, in state: State) -> Effect<Action> {
        let routeID = route.id
        let headsign = route.headsign
        let stops = route.stopCoordinates
        // Route ids are journey ids — matching on headsign resolved the
        // wrong trip when two saved journeys share a train number, which
        // also persisted the shape onto the wrong journey.
        let matchingJourney = state.journeys.first { $0.id == routeID }
        let journeyID = matchingJourney?.id
        let source = matchingJourney?.networkSource ?? TransitNetwork.fallback.rawValue
        // Exact trip so the backend returns THIS service's shape, not an
        // arbitrary same-number variant (different stops/endpoint).
        let tripID = matchingJourney?.idVehiculeJourney

        return .run { send in
            do {
                if let headsign {
                    let result = try await routeGeometry.fetchRouteShape(headsign, source, tripID)
                    await send(.routeGeometryResolved(routeID: routeID, coordinates: result.coordinates, source: result.shapeSource, journeyID: journeyID))
                } else {
                    let resolved = try await routeGeometry.fetchRouteGeometry(stops)
                    await send(.routeGeometryResolved(routeID: routeID, coordinates: resolved, source: "signal-osrm", journeyID: journeyID))
                }
            } catch {
                do {
                    let fallback = try await routeGeometry.fetchRouteGeometry(stops)
                    await send(.routeGeometryResolved(routeID: routeID, coordinates: fallback, source: "signal-osrm", journeyID: journeyID))
                } catch {
                    await send(.routeGeometryFailed(routeID: routeID, isOffline: error is URLError))
                }
            }
        }
    }
}
