//
//  RouteGeometryClient.swift
//  RailMapiOS
//
//  Finds the shape of a journey, through the backend of its network.
//

import CoreLocation
import Dependencies
import DependenciesMacros
import Foundation
import OnDeviceTransit

@DependencyClient
struct RouteGeometryClient {
    var fetchRouteShape: @Sendable (_ trainNumber: String, _ source: String, _ tripID: String?) async throws -> TrainShapeResult
    var fetchRouteGeometry: @Sendable (_ stops: [CLLocationCoordinate2D]) async throws -> [CLLocationCoordinate2D] = { stops in stops }
}

extension RouteGeometryClient: DependencyKey {
    static let liveValue: Self = {
        let router = TransitRouter.live
        let tracks = RailRouter()
        return Self(
            fetchRouteShape: { try await router.backend(for: $1).routeShape(trainNumber: $0, source: $1, tripID: $2) },
            fetchRouteGeometry: { stops in
                let points = stops.map { GeoPoint(latitude: $0.latitude, longitude: $0.longitude) }
                return TrainShapeResult(try await tracks.path(through: points), shapeSource: "signal-osrm").coordinates
            }
        )
    }()
}

extension DependencyValues {
    var routeGeometryClient: RouteGeometryClient {
        get { self[RouteGeometryClient.self] }
        set { self[RouteGeometryClient.self] = newValue }
    }
}
