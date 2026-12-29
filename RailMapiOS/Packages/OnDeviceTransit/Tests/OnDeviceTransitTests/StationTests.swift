import Foundation
import Testing
@testable import OnDeviceTransit

@Suite struct StationTests {

    // MARK: - Stations

    @Test("Found without accents, hyphens or case", arguments: [
        "gare de lyon", "GARE LYON", "paris-gare-de-lyon", "Pàris gar", "lyon paris"
    ])
    func search(text: String) async throws {
        #expect(try await stations().stations(matching: text).map(\.name) == ["Paris-Gare-de-Lyon"])
    }

    @Test("Found under the names passengers use", arguments: [
        ("london", "St-Pancras-International"), ("Londres", "St-Pancras-International"),
        ("saint pancras", "St-Pancras-International"), ("Milan", "Milano Centrale")
    ])
    func otherNames(text: String, name: String) async throws {
        #expect(try await stations().stations(matching: text).map(\.name) == [name])
    }

    @Test("An apostrophe does not matter", arguments: [
        ("King's Cross", "KINGS CROSS"), ("king’s", "KINGS CROSS"), ("kings cross", "King's Cross"),
        ("gare de l'est", "Gare de l'Est"), ("est", "Gare de l’Est")
    ])
    func apostrophe(text: String, name: String) async throws {
        let timetable = try await sample(stops: "stop_id,stop_name,stop_lat,stop_lon\nA,\(name),51.53,-0.12\nB,Lyon,45.76,4.86")
        #expect(timetable.stations(matching: text).map(\.name) == [name])
    }

    @Test("Nothing for an empty text or an unknown station", arguments: ["", " - ", "Gotham"])
    func nothing(text: String) async throws {
        #expect(try await stations().stations(matching: text).isEmpty)
    }

    @Test("Platforms are one station, with or without a parent")
    func platforms() async throws {
        let timetable = try await sample(stops: """
        stop_id,stop_name,stop_lat,stop_lon,parent_station
        S,Lyon Part Dieu,45.76,4.86,
        S1,Voie 1,45.76,4.86,S
        S2,Voie 2,45.76,4.86,S
        C1,Clapham Junction,51.46,-0.17,
        C2,Clapham Junction,51.46,-0.17,
        """)
        #expect(timetable.stations(matching: "lyon").map { $0.stopIDs.sorted() } == [["S", "S1", "S2"]])
        #expect(timetable.stations(matching: "clapham").map { $0.stopIDs.sorted() } == [["C1", "C2"]])
        #expect(timetable.stations(matching: "voie").isEmpty)
    }

    @Test("Found by place, whatever the name")
    func near() async throws {
        let timetable = try await stations()
        #expect(timetable.stations(nearLatitude: 48.8415, longitude: 2.3701).map(\.name) == ["Paris-Gare-de-Lyon"])
        #expect(timetable.stations(nearLatitude: 48.845, longitude: 2.37).isEmpty, "500 m away")
    }

    @Test("A position that makes no sense is ignored")
    func badPosition() async throws {
        let timetable = try await sample(stops: "stop_id,stop_name,stop_lat,stop_lon\nA,Paris,1e300,2.37\nB,Lyon,45.76,4.86")
        #expect(timetable.stations(matching: "paris").map(\.latitude) == [nil])
    }

    private func stations() async throws -> Timetable {
        try await sample(stops: """
        stop_id,stop_name,stop_lat,stop_lon
        A,Paris-Gare-de-Lyon,48.84,2.37
        B,Lyon-Part-Dieu,45.76,4.86
        C,St-Pancras-International,51.53,-0.13
        D,Milano Centrale,45.49,9.2
        """)
    }

    // MARK: - Departures

    @Test("Leaves on the day asked, with where it goes")
    func departures() async throws {
        let timetable = try await sample()
        let departures = timetable.departures(fromStops: ["A"], on: "2026-12-28")
        #expect(departures.map(\.time) == ["08:00:00"])
        #expect(departures.first?.nextStations == ["Lyon"])
        #expect((departures.first?.tripStopIDs.count ?? 0) >= 2)
        #expect(departures.first?.number == "6123")
        #expect(timetable.departures(fromStops: ["A"], on: "2026-12-29").isEmpty)
        #expect(timetable.departures(fromStops: ["B"], on: "2026-12-28").isEmpty, "Trains that end here are left out")
    }

    @Test("In a station made of two stops, a train is listed once, and not when it ends there")
    func twoStops() async throws {
        let timetable = try await sample(
            trips: "trip_id,route_id,service_id\nENDS,R,S\nGOES,R,S",
            stops: sampleStops + "\nA2,Paris,48.84,2.37",
            stopTimes: """
            trip_id,stop_id,stop_sequence,arrival_time,departure_time
            ENDS,B,1,06:00:00,06:00:00
            ENDS,A,2,08:00:00,08:01:00
            ENDS,A2,3,08:03:00,08:03:00
            GOES,A,1,09:00:00,09:00:00
            GOES,A2,2,09:03:00,09:04:00
            GOES,B,3,11:00:00,11:00:00
            """
        )
        let departures = timetable.departures(fromStops: ["A", "A2"], on: "2026-12-28")
        #expect(departures.map(\.tripID) == ["GOES"])
        #expect(departures.map(\.time) == ["09:04:00"])
    }

    @Test("Trains nobody can board are left out")
    func noBoarding() async throws {
        let timetable = try await sample(stopTimes: """
        trip_id,stop_id,stop_sequence,arrival_time,departure_time,pickup_type
        T,A,1,08:00:00,08:00:00,1
        T,B,2,10:00:00,10:00:00,1
        """)
        #expect(timetable.departures(fromStops: ["A"], on: "2026-12-28").isEmpty)
    }

    @Test("A night train is found on the day it is taken, and keeps the day it started")
    func nightTrain() async throws {
        let timetable = try await sample(
            stops: sampleStops + "\nC,Nice,43.7,7.3",
            stopTimes: """
            trip_id,stop_id,stop_sequence,arrival_time,departure_time
            T,A,1,21:00:00,21:00:00
            T,B,2,25:30:00,25:40:00
            T,C,3,32:00:00,32:00:00
            """
        )
        #expect(timetable.departures(fromStops: ["B"], on: "2026-12-28").isEmpty)
        let departure = try #require(timetable.departures(fromStops: ["B"], on: "2026-12-29").first)
        #expect(departure.time == "01:40:00")
        #expect(departure.firstDay == "2026-12-28")
        #expect(timetable.trip(id: "T", on: departure.firstDay)?.stops.map(\.departure) == ["21:00:00", "01:40:00", "08:00:00"])
    }

    @Test("A feed in UTC gives the time of the station, in winter and in summer", arguments: [
        ("2026-12-28", "14:14:00"), ("2027-06-01", "15:14:00")
    ])
    func utc(day: String, time: String) async throws {
        let timetable = try await sample(
            agencyTimeZone: "UTC", stationTimeZone: TimeZone(identifier: "Europe/Paris"),
            trips: "trip_id,route_id,service_id\nT,R,S",
            dates: "service_id,date,exception_type\nS,20261228,1\nS,20270601,1",
            stopTimes: "trip_id,stop_id,stop_sequence,arrival_time,departure_time\nT,A,1,13:14:00,13:14:00\nT,B,2,15:10:00,15:10:00"
        )
        let departure = try #require(timetable.departures(fromStops: ["A"], on: day).first)
        #expect(departure.time == time)
        #expect(departure.number == nil)
        #expect(timetable.trip(id: "T", on: day)?.stops.first?.departure == time)
    }
}
