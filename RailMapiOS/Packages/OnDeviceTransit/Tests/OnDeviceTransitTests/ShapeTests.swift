import Foundation
import LocomoSwiftGTFS
import Testing
@testable import OnDeviceTransit

@Suite struct ShapeTests {
    private func feed(points: [ShapePoint]) -> Feed {
        Feed(
            stops: Stops([
                Stop(stopID: "A", name: "Paris", latitude: 48.8, longitude: 2.3),
                Stop(stopID: "B", name: "Lyon", latitude: 45.7, longitude: 4.8),
                Stop(stopID: "C", name: "Nowhere")
            ]),
            trips: Trips([
                Trip(serviceID: "S", tripID: "T", shapeID: "1"), Trip(serviceID: "S", tripID: "U", shapeID: "MISSING"),
                Trip(serviceID: "S", tripID: "V", shapeID: "2")
            ]),
            stopTimes: StopTimes(["T", "U", "V"].flatMap { trip in
                ["A", "C", "B"].enumerated().map { StopTime(tripID: trip, stopID: $1, stopSequenceNumber: UInt($0)) }
            }),
            shapes: Shapes(points)
        )
    }

    @Test("The shape a network publishes is read in order, and saved")
    func published() throws {
        let schedule = Schedule(feed(points: [
            ShapePoint(shapeID: "2", latitude: 1, longitude: 2, sequence: 1),
            ShapePoint(shapeID: "1", latitude: 45.7, longitude: 4.8, sequence: 9),
            ShapePoint(shapeID: "1", latitude: 48.8, longitude: 2.3, sequence: 1),
            ShapePoint(shapeID: "1", latitude: 47.3, longitude: 5.0, sequence: 5),
            ShapePoint(shapeID: "2", latitude: 999, longitude: 2, sequence: 2)
        ]))
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try schedule.write(to: file)

        for schedule in [schedule, try Schedule(contentsOf: file)] {
            let timetable = Timetable(schedule, stationTimeZone: nil)
            #expect(timetable.path(ofTrip: "T")?.shape.map(\.latitude) == [48.8, 47.3, 45.7])
            #expect(timetable.path(ofTrip: "T")?.stops.map(\.latitude) == [48.8, 45.7], "One has no position")
            #expect(timetable.path(ofTrip: "U")?.shape.isEmpty == true)
            #expect(timetable.path(ofTrip: "V")?.shape.map(\.latitude) == [1], "The other point is not on Earth")
            #expect(timetable.path(ofTrip: "X") == nil)
        }
    }

    @Test("A point far away from the tracks is left out, as the one of Eurostar near Brussels")
    func strayPoint() async throws {
        var files = files(trips: "trip_id,route_id,service_id,trip_headsign,shape_id\nT,R,S,6123,1")
        files["shapes.txt"] = """
        shape_id,shape_pt_lat,shape_pt_lon,shape_pt_sequence
        1,50.830,4.330,1
        1,50.832,4.332,2
        1,51.0,4.0,3
        1,50.834,4.334,4
        1,50.836,4.336,5
        """
        let timetable = Timetable(try await Feed(contentsOfURL: folder(files)), stationTimeZone: nil)
        #expect(timetable.path(ofTrip: "T")?.shape.map(\.latitude) == [50.830, 50.832, 50.834, 50.836])
    }
}

@Suite struct RailRouterTests {
    /// Stops along a meridian: their latitude is enough to tell them.
    private func stops(_ latitudes: Double...) -> [GeoPoint] { latitudes.map { GeoPoint(latitude: $0, longitude: 2) } }

    @Test("One request when the router knows the way")
    func direct() async throws {
        let tracks = Tracks()
        let path = try await RailRouter(download: tracks.download).path(through: stops(45, 46, 47))
        #expect(path.map(\.latitude) == [45, 45.5, 46, 46.5, 47])
        #expect(await tracks.requests.count == 1)
    }

    @Test("Next to a station that is on a dead end, wherever it is in the trip", arguments: [45.0, 46, 47])
    func deadEnd(station: Double) async throws {
        let tracks = Tracks(closed: [station])
        let path = try await RailRouter(download: tracks.download).path(through: stops(45, 46, 47))
        #expect(abs(path.first!.latitude - 45) < 0.002)
        #expect(abs(path.last!.latitude - 47) < 0.002)
        #expect(path.contains { abs($0.latitude - 46) < 0.002 })
        #expect(path.count == 5, "Real tracks everywhere")
    }

    @Test("Without any stop between, at both ends of the trip", arguments: [45.0, 46])
    func deadEndWithoutStops(station: Double) async throws {
        let tracks = Tracks(closed: [station])
        #expect(try await RailRouter(download: tracks.download).path(through: stops(45, 46)).count == 3)
    }

    @Test("A place next to the station must lead to the rest of the network, not to the same siding")
    func siding() async throws {
        // East and west of the station, the tracks only go to each other.
        let tracks = Tracks(closed: [45], siding: 44.999)
        let path = try await RailRouter(download: tracks.download).path(through: stops(45, 46, 47))
        #expect(path.map(\.latitude) == [45.001, 45.5005, 46, 46.5, 47])
    }

    @Test("A station the tracks do not reach is joined by a straight line")
    func farFromTracks() async throws {
        let tracks = Tracks(end: 46.8)
        let path = try await RailRouter(download: tracks.download).path(through: stops(45, 46, 47))
        #expect(path.map(\.latitude) == [45, 45.5, 46, 46.5, 46.8, 47])
        #expect(await tracks.requests.count == 1)
    }

    @Test("A place without any track is skipped, or joined by a straight line at the ends")
    func noTrack() async throws {
        func path(without place: Double) async throws -> [Double] {
            let tracks = Tracks(closed: [place], radius: 0.01)
            return try await RailRouter(download: tracks.download).path(through: stops(45, 46, 47)).map(\.latitude)
        }
        #expect(try await path(without: 45) == [45, 46, 46.5, 47])
        #expect(try await path(without: 46) == [45, 46, 47])
        #expect(try await path(without: 47) == [45, 45.5, 46, 47])
    }

    @Test("It gives up on a trip without tracks, after a limited number of requests")
    func hopeless() async throws {
        let tracks = Tracks(closed: [45], radius: 90)
        await #expect(throws: RailRouter.RouterError.noRoute) {
            _ = try await RailRouter(download: tracks.download).path(through: (0..<40).map { GeoPoint(latitude: 45 + Double($0) / 10, longitude: 2) })
        }
        #expect(await tracks.requests.count < 40)
        await #expect(throws: RailRouter.RouterError.noRoute) { _ = try await RailRouter(download: tracks.download).path(through: stops(45)) }
    }

    @Test("A failure of the service is an error, not a trip without tracks")
    func failure() async throws {
        let tracks = Tracks(status: 503)
        await #expect(throws: RailRouter.RouterError.unavailable(status: 503)) {
            _ = try await RailRouter(download: tracks.download).path(through: stops(45, 46, 47))
        }
        #expect(await tracks.requests.count == 1)
    }

    @Test("Long trips fit in an address, with both ends")
    func longTrip() async throws {
        let tracks = Tracks(), stops = (0..<60).map { GeoPoint(latitude: 40 + Double($0) / 10, longitude: 0.00001) }
        let path = try await RailRouter(download: tracks.download).path(through: stops)
        #expect(path.first == stops.first)
        #expect(path.last == stops.last)
        let request = try #require(await tracks.requests.first)
        #expect(request.count == 25)
        #expect(request.first == "0.000010,40.000000")
    }
}

/// Answers as the router: a straight line, with a point halfway between two stops.
private actor Tracks {
    private(set) var requests: [[String]] = []
    private let closed: [Double], radius: Double, siding: Double?, end: Double, status: Int

    /// - Parameter closed: Latitudes no track goes to.
    /// - Parameter siding: A latitude that is only linked to those that are closed.
    /// - Parameter end: Where the tracks stop.
    init(closed: [Double] = [], radius: Double = 0.0005, siding: Double? = nil, end: Double = 90, status: Int = 200) {
        self.closed = closed
        self.radius = radius
        self.siding = siding
        self.end = end
        self.status = status
    }

    nonisolated var download: LiveStore.Download { { try await self.answer($0) } }

    private func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = request.url!, stops = url.lastPathComponent.split(separator: ";").map(String.init)
        requests.append(stops)
        func response(_ status: Int, _ text: String) -> (Data, URLResponse) {
            (Data(text.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        guard status == 200 else { return response(status, "<html>") }
        let points = stops.map { $0.split(separator: ",").map { Double($0)! } }
        guard !points.contains(where: { point in
            siding == point[1] || closed.contains { abs($0 - point[1]) < radius }
        }) else {
            return response(400, #"{"message":"Impossible route between points","code":"NoRoute"}"#)
        }
        var path = [points[0]]
        for (from, to) in zip(points, points.dropFirst()) { path += [[from[0], (from[1] + to[1]) / 2], [to[0], min(to[1], end)]] }
        return response(200, #"{"code":"Ok","routes":[{"geometry":{"coordinates":\#(path)}}]}"#)
    }
}
