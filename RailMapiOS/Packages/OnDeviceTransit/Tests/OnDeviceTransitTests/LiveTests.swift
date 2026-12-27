import Foundation
import LocomoSwiftRT
import Testing
@testable import OnDeviceTransit

@Suite struct LiveTripTests {
    private let morning = try! Date("2026-12-28T07:30:00Z", strategy: .iso8601)

    /// A train that leaves Paris at 8:00, and stops in Dijon and Lyon.
    private func timetable() async throws -> Timetable {
        try await sample(
            stops: """
            stop_id,stop_name,stop_lat,stop_lon,platform_code
            A,Paris,48.8,2.3,
            D,Dijon,47.3,5.0,
            B,Lyon,45.7,4.8,
            B7,Lyon,45.7,4.8,7
            """,
            stopTimes: """
            trip_id,stop_id,stop_sequence,arrival_time,departure_time
            T,A,1,08:00:00,08:00:00
            T,D,5,09:30:00,09:35:00
            T,B,9,11:00:00,11:00:00
            """
        )
    }

    private func live(day: String? = "20261228", _ stops: [RealtimeStopTimeUpdate], id: String = "T") async throws -> LiveTrip {
        let update = RealtimeTripUpdate(trip: RealtimeTripDescriptor(tripID: id, startDate: day), stopTimeUpdates: stops)
        return try await timetable().liveTrip(update, now: morning)
    }

    @Test("What the network says is kept as it is")
    func complete() async throws {
        let time = try Date("2026-12-28T10:10:00Z", strategy: .iso8601)
        let trip = try await live([
            RealtimeStopTimeUpdate(stopID: "A", departure: .init(delay: 0)),
            RealtimeStopTimeUpdate(stopID: "D", arrival: .init(delay: 300), departure: .init(delay: 360), scheduleRelationship: .skipped),
            RealtimeStopTimeUpdate(stopID: "B", arrival: .init(delay: 600, time: time))
        ])
        #expect(trip.stops.map(\.stopID) == ["A", "D", "B"])
        #expect(trip.stops.map(\.arrivalDelay) == [nil, 300, 600])
        #expect(trip.stops[1].departureDelay == 360)
        #expect(trip.stops.map(\.scheduleRelationship) == [0, 1, 0])
        #expect(trip.stops.last?.arrivalTime == time)
    }

    @Test("The rank of a stop is enough to know which one it is (Eurostar)")
    func rank() async throws {
        let trip = try await live([RealtimeStopTimeUpdate(stopSequence: 9, arrival: .init(delay: 600))])
        #expect(trip.stops.map(\.stopID) == ["B"])
        #expect(trip.stops.first?.arrivalDelay == 600)
    }

    @Test("The delay at a stop applies to those that follow (Renfe)", arguments: ["20261228", nil])
    func nextStopOnly(day: String?) async throws {
        let trip = try await live(day: day, [RealtimeStopTimeUpdate(stopID: "D", arrival: .init(delay: 420))])
        #expect(trip.stops.map(\.stopID) == ["D", "B"], "Nothing is known of the first stop")
        #expect(trip.stops.map(\.arrivalDelay) == [420, 420])
        #expect(trip.stops.last?.arrivalTime == (try Date("2026-12-28T10:07:00Z", strategy: .iso8601)))
    }

    @Test("A platform is announced by its stop, and the stop stays the one of the timetable")
    func platform() async throws {
        let trip = try await live([
            RealtimeStopTimeUpdate(
                stopSequence: 9, arrival: .init(delay: 0),
                stopTimeProperties: RealtimeStopTimeProperties(assignedStopID: "B7")
            )
        ])
        #expect(trip.stops.map(\.stopID) == ["B"])
        #expect(trip.stops.first?.platform == "7")
    }

    @Test("A stop added on the day is kept")
    func addedStop() async throws {
        let trip = try await live([
            RealtimeStopTimeUpdate(stopID: "A", departure: .init(delay: 0)),
            RealtimeStopTimeUpdate(stopID: "X", arrival: .init(delay: 60)),
            RealtimeStopTimeUpdate(stopID: "B", arrival: .init(delay: 120))
        ])
        #expect(trip.stops.map(\.stopID) == ["A", "D", "B", "X"])
        #expect(trip.stops.map(\.arrivalDelay) == [nil, 0, 120, 60])
    }

    @Test("A trip replaced by another is found by its number, but only on a day it skips")
    func replacedTrip() async throws {
        let timetable = try await sample(
            trips: """
            trip_id,route_id,service_id,trip_short_name
            USUAL,R,WEEKS,9370
            TODAY,R,TODAY,9370
            TOMORROW,R,TOMORROW,9370
            OTHER,R,WEEKS,12
            SAME,R,DAILY,9370
            """,
            calendar: """
            service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date
            WEEKS,0,1,1,1,1,1,1,20261201,20270131
            DAILY,1,1,1,1,1,1,1,20261201,20270131
            TODAY,1,0,0,0,0,0,0,20261228,20261228
            TOMORROW,0,1,0,0,0,0,0,20261229,20261229
            """,
            stopTimes: """
            trip_id,stop_id,stop_sequence,arrival_time,departure_time
            USUAL,A,1,08:00:00,08:00:00
            TODAY,A,1,08:00:00,08:00:00
            TOMORROW,A,1,08:00:00,08:00:00
            OTHER,A,1,08:00:00,08:00:00
            SAME,A,1,18:00:00,18:00:00
            """
        )
        let updates = [RealtimeTripUpdate(trip: RealtimeTripDescriptor(tripID: "TODAY"), stopTimeUpdates: [])]
        func found(_ id: String) -> String? { timetable.update(replacing: id, in: updates, now: morning)?.tripID }
        #expect(found("USUAL") == "TODAY")
        #expect(found("TOMORROW") == nil)
        #expect(found("OTHER") == nil)
        #expect(found("SAME") == nil, "It runs today: the other one is another train")
        #expect(found("UNKNOWN") == nil)
    }

    @Test("A train that is not in the timetable is given as the network does")
    func unknownTrip() async throws {
        let trip = try await live([RealtimeStopTimeUpdate(stopID: "X", arrival: .init(delay: 60))], id: "EXTRA")
        #expect(trip.stops.map(\.stopID) == ["X"])
        #expect(trip.stops.first?.arrivalDelay == 60)
    }
}

@Suite struct LiveStoreTests {
    private let source = LiveSource(
        tripUpdates: URL(string: "https://example.com/trips"), alerts: URL(string: "https://example.com/alerts"), interval: 120
    )

    @Test("One download for all the trains, until it is too old")
    func shared() async throws {
        let server = LiveServer(), clock = Clock()
        let store = LiveStore(now: { clock.now }, download: server.download)
        async let first = store.trip("T1", from: source, timetable: nil), second = store.trip("T2", from: source, timetable: nil)
        #expect(try await [first?.tripID, second?.tripID] == ["T1", "T2"])
        #expect(try await store.trip("T3", from: source, timetable: nil) == nil)
        #expect(await server.count == 1)

        clock.advance(hours: 119.0 / 3600)
        _ = try await store.trip("T1", from: source, timetable: nil)
        #expect(await server.count == 1)
        clock.advance(hours: 1.0 / 3600)
        _ = try await store.trip("T1", from: source, timetable: nil)
        #expect(await server.count == 2)
    }

    @Test("Alerts of a train, in the language of the passenger", arguments: [("fr_FR", "Retard"), ("en_GB", "Delay"), ("ja", "Retard")])
    func alerts(locale: String, text: String) async throws {
        let store = LiveStore(download: LiveServer().download)
        #expect(try await store.alerts(from: source, aboutTrip: "T1", locale: Locale(identifier: locale)).map(\.header) == [text])
        #expect(try await store.alerts(from: source, aboutTrip: "T2", locale: Locale(identifier: locale)).isEmpty)
        #expect(try await store.alerts(from: source, aboutTrip: nil, locale: Locale(identifier: locale)).count == 1)
    }

    @Test("A failure is an error, and the next request tries again")
    func failure() async throws {
        let server = LiveServer()
        let store = LiveStore(download: server.download)
        await server.fail(true)
        await #expect(throws: TimetableStore.StoreError.downloadFailed(status: 503)) {
            _ = try await store.trip("T1", from: source, timetable: nil)
        }
        await server.fail(false)
        #expect(try await store.trip("T1", from: source, timetable: nil) != nil)
    }

    @Test("A network without live data has nothing to say")
    func noLiveData() async throws {
        let store = LiveStore(download: { _ in throw URLError(.badURL) })
        #expect(try await store.trip("T1", from: LiveSource(), timetable: nil) == nil)
        #expect(try await store.position(ofTrip: "T1", from: LiveSource()) == nil)
        #expect(try await store.alerts(from: LiveSource(), aboutTrip: nil, locale: .current).isEmpty)
    }
}

private actor LiveServer {
    private(set) var count = 0
    private var isFailing = false
    func fail(_ isFailing: Bool) { self.isFailing = isFailing }

    nonisolated var download: LiveStore.Download { { try await self.answer($0) } }

    private func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        count += 1
        // The messages of GTFS Realtime, with the numbers of their fields.
        func translation(_ text: String, _ language: String) -> Data { field(1, field(1, text) + field(2, language)) }
        func update(_ trip: String) -> Data { field(2, field(1, trip) + field(3, field(1, field(1, trip)))) }
        let alert = field(5, field(5, field(4, field(1, "T1"))) + field(10, translation("Retard", "fr") + translation("Delay", "en")))
        let data = field(1, field(1, "2.0")) + update("T1") + update("T2") + field(2, field(1, "A") + alert)
        let status = isFailing ? 503 : 200
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

/// A field of a Protobuf message that holds a text or another message.
private func field(_ number: UInt8, _ content: Data) -> Data { Data([number << 3 | 2, UInt8(content.count)]) + content }
private func field(_ number: UInt8, _ text: String) -> Data { field(number, Data(text.utf8)) }
