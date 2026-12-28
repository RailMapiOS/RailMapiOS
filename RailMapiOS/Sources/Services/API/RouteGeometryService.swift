//
//  RouteGeometryService.swift
//  RailMapiOS
//
//  Asks RailMapAPI for the shape of a train.
//  It cascades through GTFS shapes → signal.eu.org OSRM → Overpass → stop-to-stop.
//

import CoreLocation
import Foundation

// MARK: - Result

struct TrainShapeResult: Sendable {
    let coordinates: [CLLocationCoordinate2D]
    /// "gtfs", "signal-osrm", "overpass", or "stops-only"
    let shapeSource: String
}

// MARK: - Service

struct RouteGeometryService: Sendable {
    let baseURL: String

    init(baseURL: String = APIConfiguration.baseURL) {
        self.baseURL = baseURL
    }

    /// Fetches the route shape for a specific train from RailMapAPI.
    ///
    /// Pass `tripID` (the journey's `idVehiculeJourney`) whenever available so
    /// the backend resolves the exact saved service — a train number maps to
    /// many daily variants with different stop sets, so number-only matching
    /// can return the wrong shape (e.g. one running past the destination).
    func fetchRouteShape(trainNumber: String, source: String, tripID: String? = nil) async throws -> TrainShapeResult {
        let encodedTrain = trainNumber.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trainNumber
        var components = URLComponents(string: "\(baseURL)/train/\(encodedTrain)/shape")
        var queryItems = [URLQueryItem(name: "source", value: source)]
        if let tripID, !tripID.isEmpty {
            queryItems.append(URLQueryItem(name: "tripID", value: tripID))
        }
        components?.queryItems = queryItems
        guard let url = components?.url else {
            throw ServiceError.invalidURL
        }
        // RailMapAPI call → token attached.
        let (data, response) = try await URLSession.shared.data(for: .authorized(url))
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw ServiceError.serverError(response)
        }
        let decoded = try JSONDecoder().decode(TrainShapeAPIResponse.self, from: data)
        let coordinates = decoded.geojson.coordinates.compactMap { pair -> CLLocationCoordinate2D? in
            guard pair.count >= 2 else { return nil }
            return CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
        }
        return TrainShapeResult(coordinates: coordinates, shapeSource: decoded.shapeSource)
    }
}

// MARK: - DTOs (private to file)

private struct TrainShapeAPIResponse: Decodable {
    let trainNumber: String
    let source: String
    let shapeSource: String
    let geojson: GeoJSONResponse

    enum CodingKeys: String, CodingKey {
        case trainNumber = "train_number"
        case source
        case shapeSource = "shape_source"
        case geojson
    }
}

private struct GeoJSONResponse: Decodable {
    let type: String
    let coordinates: [[Double]]
}
