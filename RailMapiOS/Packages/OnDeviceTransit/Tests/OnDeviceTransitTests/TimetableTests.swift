import Foundation
import LocomoSwiftGTFS
import Testing
@testable import OnDeviceTransit

@Suite struct TimetableTests {

    @Test("The number is in the short name, or in the headsign for SNCF")
    func numbers() {
        #expect(Timetable.number(of: Trip(headSign: "Paris-Nord", shortName: "9002")) == "9002")
        #expect(Timetable.number(of: Trip(headSign: "6123")) == "6123")
        #expect(Timetable.number(of: Trip(headSign: "Paris-Nord")) == nil)
        #expect(Timetable.number(of: Trip(headSign: "Porte 5 Nord")) == nil)
        #expect(Timetable.number(of: Trip()) == nil)
    }

    @Test("Renfe numbers are found with or without their zeros")
    func leadingZeros() async throws {
        let timetable = try await sample(trips: "trip_id,route_id,service_id,trip_short_name\nT,R,S,00190")
        for text in ["190", "00190", "0190"] {
            #expect(timetable.trips(number: text, today: .day("2026-12-28")).map(\.number) == ["00190"])
        }
        #expect(timetable.trips(number: "19", today: .day("2026-12-28")).isEmpty)
    }

    @Test("Days combine the week and its exceptions")
    func days() async throws {
        let timetable = try await sample(
            calendar: """
            service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,start_date,end_date
            S,1,1,1,1,1,0,0,20261228,20270104
            """,
            dates: "service_id,date,exception_type\nS,20270101,2\nS,20270103,1"
        )
        let trip = try #require(timetable.trips(number: "6123", today: .day("2026-12-28")).first)
        #expect(trip.days == ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-03", "2027-01-04"])
    }

    @Test("Times are those of the clocks in the station")
    func timeZones() async throws {
        // UTC, as Trenitalia: one hour less than Paris in winter, two in summer.
        let paris = TimeZone(identifier: "Europe/Paris")
        for (day, expected) in [("20261228", "14:14:00"), ("20270601", "15:14:00")] {
            let timetable = try await sample(
                agencyTimeZone: "UTC", stationTimeZone: paris,
                dates: "service_id,date,exception_type\nS,\(day),1",
                stopTimes: "trip_id,stop_id,stop_sequence,arrival_time,departure_time\nT,A,1,13:14:00,13:14:00\nT,B,2,15:10:00,15:10:00"
            )
            #expect(timetable.trips(number: "6123", today: .day("2026-12-27")).first?.stops.first?.departure == expected)
        }
    }

    @Test("A stop can have its own time zone, as London for Eurostar")
    func stopTimeZone() async throws {
        let timetable = try await sample(
            stops: "stop_id,stop_name,stop_lat,stop_lon,stop_timezone\nA,London,51.5,-0.1,Europe/London\nB,Paris,48.8,2.3,Europe/Paris"
        )
        let stops = try #require(timetable.trips(number: "6123", today: .day("2026-12-28")).first).stops
        #expect(stops.map(\.departure) == ["07:00:00", "10:00:00"])
        #expect(stops.map(\.timeZone.identifier) == ["Europe/London", "Europe/Paris"])
    }

    @Test("A train that leaves after midnight runs on the next day")
    func afterMidnight() async throws {
        let timetable = try await sample(
            dates: "service_id,date,exception_type\nS,20261231,1",
            stopTimes: "trip_id,stop_id,stop_sequence,arrival_time,departure_time\nT,A,1,24:30:00,24:30:00\nT,B,2,26:00:00,26:00:00"
        )
        let trip = try #require(timetable.trips(number: "6123", today: .day("2026-12-28")).first)
        #expect(trip.days == ["2027-01-01"])
        #expect(trip.stops.map(\.departure) == ["00:30:00", "02:00:00"])
    }

    @Test("Boarding is allowed unless the feed forbids it")
    func boarding() async throws {
        let silent = try await sample().trips(number: "6123", today: .day("2026-12-28"))
        #expect(silent.first?.stops.map(\.canBoard) == [true, true])

        let explicit = try await sample(stopTimes: """
        trip_id,stop_id,stop_sequence,arrival_time,departure_time,pickup_type,drop_off_type
        T,A,1,08:00:00,08:00:00,0,1
        T,B,2,10:00:00,10:00:00,1,0
        """).trips(number: "6123", today: .day("2026-12-28"))
        #expect(explicit.first?.stops.map(\.canBoard) == [true, false])
        #expect(explicit.first?.stops.map(\.canLeave) == [false, true])
    }
}

@Suite struct TimetableStoreTests {

    @Test("Downloaded once, then read from the disk")
    func reuse() async throws {
        let server = Server(try zip(number: "6123")), folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let store = TimetableStore(folder: folder, download: server.download)
        async let first = store.timetable(for: .sample), second = store.timetable(for: .sample)
        _ = try await (first, second)
        await store.freeMemory()
        _ = try await store.timetable(for: .sample)

        let afterRestart = TimetableStore(folder: folder, download: server.download)
        #expect(try await !afterRestart.timetable(for: .sample).trips(number: "6123", today: .day("2026-12-28")).isEmpty)
        #expect(await server.requests.count == 1)
    }

    @Test("A saved timetable that is damaged, or of an older app, is made again without a download")
    func damagedSave() async throws {
        let server = Server(try zip(number: "6123")), folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        _ = try await TimetableStore(folder: folder, download: server.download).timetable(for: .sample)
        let saved = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .first { $0.pathExtension == "timetable" })
        let original = try Data(contentsOf: saved)

        // The version comes after the number of values, on 8 bytes.
        var older = original
        #expect(older[8] == UInt8(Schedule.version))
        older[8] -= 1

        for damaged in [Data(), original.dropLast(), Data("<html>".utf8), older] {
            try Data(damaged).write(to: saved)
            let store = TimetableStore(folder: folder, download: server.download)
            #expect(try await !store.timetable(for: .sample).trips(number: "6123", today: .day("2026-12-28")).isEmpty)
            #expect(try Data(contentsOf: saved) == original)
        }
        #expect(await server.requests.count == 1)
    }

    @Test("No damage to a saved timetable can crash the app")
    func anyDamage() async throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try Schedule(try await Feed(contentsOfURL: folder(files()))).write(to: url)
        let original = try Data(contentsOf: url)
        for position in original.indices {
            for value: UInt8 in [0x00, 0x01, 0x7F, 0xFF] where original[position] != value {
                var damaged = original
                damaged[position] = value
                try damaged.write(to: url)
                guard let schedule = try? Schedule(contentsOf: url) else { continue }
                let timetable = Timetable(schedule, stationTimeZone: nil)
                _ = timetable.trips(number: "6123")
                _ = timetable.stations(matching: "paris")
                _ = timetable.departures(fromStops: ["A", "B"], on: "2026-12-28")
                _ = timetable.trip(id: "T", on: "2026-12-28")
                _ = timetable.path(ofTrip: "T")
            }
        }
    }

    @Test("Checked once a day with its version, and replaced when it changed")
    func refresh() async throws {
        let server = Server(try zip(number: "6123")), clock = Clock()
        let store = TimetableStore(
            folder: .temporaryDirectory.appending(path: UUID().uuidString), now: { clock.now }, download: server.download
        )
        _ = try await store.timetable(for: .sample)

        // The next day, nothing new.
        clock.advance(hours: 25)
        _ = try await store.timetable(for: .sample)
        await store.waitForRefreshes()
        #expect(await server.requests.last?.value(forHTTPHeaderField: "If-None-Match") == "v1")
        #expect(await server.requests.count == 2)
        _ = try await store.timetable(for: .sample)
        await store.waitForRefreshes()
        #expect(await server.requests.count == 2)

        // The day after, a new version.
        await server.publish(try zip(number: "9999"), version: "v2")
        clock.advance(hours: 25)
        _ = try await store.timetable(for: .sample)
        await store.waitForRefreshes()
        #expect(try await !store.timetable(for: .sample).trips(number: "9999", today: .day("2026-12-28")).isEmpty)
    }

    @Test("Checked over Wi-Fi only, until the timetable is a week old")
    func mobileData() async throws {
        let server = Server(try zip(number: "6123")), clock = Clock()
        let store = TimetableStore(
            folder: .temporaryDirectory.appending(path: UUID().uuidString), now: { clock.now }, download: server.download
        )
        func search() async throws -> Int {
            _ = try await store.timetable(for: .sample)
            await store.waitForRefreshes()
            return await server.requests.count
        }
        // There is nothing without the first one.
        await server.useMobileData(true)
        #expect(try await search() == 1)

        // Refused by the system: tried again soon, not at each search.
        await server.publish(try zip(number: "9999"), version: "v2")
        clock.advance(hours: 25)
        #expect(try await search() == 2)
        #expect(try await search() == 2)
        clock.advance(hours: 0.1)
        #expect(try await search() == 3)
        #expect(await server.requests.allSatisfy {
            $0.allowsExpensiveNetworkAccess == $0.allowsCellularAccess && $0.allowsConstrainedNetworkAccess == $0.allowsCellularAccess
        })
        #expect(try await !store.timetable(for: .sample).trips(number: "6123", today: .day("2026-12-28")).isEmpty)

        // A week after the last check.
        clock.advance(hours: 6 * 24)
        #expect(try await search() == 4)
        #expect(try await !store.timetable(for: .sample).trips(number: "9999", today: .day("2026-12-28")).isEmpty)
    }

    @Test("Back on Wi-Fi, a timetable of the day before is replaced")
    func backOnWiFi() async throws {
        let server = Server(try zip(number: "6123")), clock = Clock()
        let store = TimetableStore(
            folder: .temporaryDirectory.appending(path: UUID().uuidString), now: { clock.now }, download: server.download
        )
        _ = try await store.timetable(for: .sample)
        await server.publish(try zip(number: "9999"), version: "v2")
        await server.useMobileData(true)
        clock.advance(hours: 25)
        _ = try await store.timetable(for: .sample)
        await store.waitForRefreshes()

        await server.useMobileData(false)
        clock.advance(hours: 0.1)
        _ = try await store.timetable(for: .sample)
        await store.waitForRefreshes()
        #expect(try await !store.timetable(for: .sample).trips(number: "9999", today: .day("2026-12-28")).isEmpty)
    }

    @Test("A failed or damaged download keeps the timetable there is", arguments: [Server.Failure.offline, .status(500), .damaged])
    func failure(_ failure: Server.Failure) async throws {
        let server = Server(try zip(number: "6123")), clock = Clock()
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let store = TimetableStore(folder: folder, now: { clock.now }, download: server.download)
        _ = try await store.timetable(for: .sample)

        await server.fail(failure)
        clock.advance(hours: 48)
        _ = try await store.timetable(for: .sample)
        await store.waitForRefreshes()
        await store.freeMemory()
        #expect(try await !store.timetable(for: .sample).trips(number: "6123", today: .day("2026-12-28")).isEmpty)
        // Not tried again at each search.
        await store.waitForRefreshes()
        #expect(await server.requests.count == 2)
    }

    @Test("Without any timetable, a failure is an error")
    func noTimetable() async throws {
        let server = Server(Data())
        await server.fail(.status(500))
        let store = TimetableStore(folder: .temporaryDirectory.appending(path: UUID().uuidString), download: server.download)
        await #expect(throws: TimetableStore.StoreError.downloadFailed(status: 500)) {
            _ = try await store.timetable(for: .sample)
        }
    }
}

// MARK: - Helpers

extension TimetableSource {
    static let sample = TimetableSource(url: URL(string: "https://example.com/gtfs.zip")!)
}

extension Date {
    /// Noon in Paris.
    static func day(_ text: String) -> Date { try! Date(text + "T11:00:00Z", strategy: .iso8601) }
}

final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date.day("2026-12-28")
    var now: Date { lock.withLock { date } }
    func advance(hours: Double) { lock.withLock { date += hours * 3600 } }
}

actor Server {
    enum Failure: Sendable { case offline, status(Int), damaged }
    private var file: Data
    private var version = "v1"
    private var failure: Failure?
    private var isOnMobileData = false
    private(set) var requests: [URLRequest] = []

    init(_ file: Data) { self.file = file }
    func publish(_ file: Data, version: String) { (self.file, self.version) = (file, version) }
    func fail(_ failure: Failure) { self.failure = failure }
    func useMobileData(_ isOnMobileData: Bool) { self.isOnMobileData = isOnMobileData }

    nonisolated var download: TimetableStore.Download { { try await self.answer($0) } }

    private func answer(_ request: URLRequest) throws -> (URL, URLResponse) {
        requests.append(request)
        if isOnMobileData, !request.allowsCellularAccess {
            // As the system does.
            let reason = URLError.NetworkUnavailableReason.cellular.rawValue
            throw URLError(.notConnectedToInternet, userInfo: [NSURLErrorNetworkUnavailableReasonKey: reason])
        }
        var status = request.value(forHTTPHeaderField: "If-None-Match") == version ? 304 : 200
        var body = status == 200 ? file : Data()
        switch failure {
        case .offline: throw URLError(.notConnectedToInternet)
        case .status(let code): status = code
        case .damaged: (status, body) = (200, Data("<html>".utf8))
        case nil: break
        }
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try body.write(to: url)
        return (url, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["ETag": version])!)
    }
}

let sampleStops = "stop_id,stop_name,stop_lat,stop_lon\nA,Paris,48.8,2.3\nB,Lyon,45.7,4.8"
let sampleStopTimes = """
trip_id,stop_id,stop_sequence,arrival_time,departure_time
T,A,1,08:00:00,08:00:00
T,B,2,10:00:00,10:00:00
"""

/// A feed of one trip, unless told otherwise.
func files(
    agencyTimeZone: String = "Europe/Paris", trips: String? = nil, calendar: String? = nil,
    dates: String? = nil, stops: String? = nil, stopTimes: String? = nil
) -> [String: String] {
    var files = [
        "agency.txt": "agency_id,agency_name,agency_url,agency_timezone\nX,X,https://example.com,\(agencyTimeZone)",
        "routes.txt": "route_id,agency_id,route_short_name,route_long_name,route_type\nR,X,R,R,2",
        "trips.txt": trips ?? "trip_id,route_id,service_id,trip_headsign\nT,R,S,6123",
        "stops.txt": stops ?? sampleStops,
        "stop_times.txt": stopTimes ?? sampleStopTimes
    ]
    files["calendar.txt"] = calendar
    files["calendar_dates.txt"] = dates ?? (calendar == nil ? "service_id,date,exception_type\nS,20261228,1" : nil)
    return files
}

func folder(_ files: [String: String]) throws -> URL {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, content) in files { try content.write(to: folder.appending(path: name), atomically: true, encoding: .utf8) }
    return folder
}

func sample(
    agencyTimeZone: String = "Europe/Paris", stationTimeZone: TimeZone? = nil, trips: String? = nil,
    calendar: String? = nil, dates: String? = nil, stops: String? = nil, stopTimes: String? = nil
) async throws -> Timetable {
    let folder = try folder(files(
        agencyTimeZone: agencyTimeZone, trips: trips, calendar: calendar, dates: dates, stops: stops, stopTimes: stopTimes
    ))
    return Timetable(try await Feed(contentsOfURL: folder), stationTimeZone: stationTimeZone)
}

/// The system makes a ZIP file of a folder when asked to upload it.
func zip(number: String) throws -> Data {
    let folder = try folder(files(trips: "trip_id,route_id,service_id,trip_headsign\nT,R,S,\(number)"))
    var data = Data(), failure: NSError?
    NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &failure) {
        data = (try? Data(contentsOf: $0)) ?? Data()
    }
    if let failure { throw failure }
    return data
}
