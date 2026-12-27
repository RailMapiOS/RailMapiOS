//
//  JourneyStorageTests.swift
//  RailMapiOSTests
//

import CoreLocation
import Foundation
import SwiftData
import Testing

// The app sources are compiled into this test target (see Project.swift),
// so the code under test is already in this module — no import needed.

@MainActor
@Suite("Journeys on disk")
struct JourneyStorageTests {

    private let tracks = [
        CLLocationCoordinate2D(latitude: 48.84, longitude: 2.37), CLLocationCoordinate2D(latitude: 47, longitude: 4),
        CLLocationCoordinate2D(latitude: 45.76, longitude: 4.86)
    ]

    /// - Parameter screenFirst: Whether the screen writes its change before the
    ///   shape arrives, or after.
    @Test("A delay and a shape saved at the same time are both kept", arguments: [true, false])
    func delayAndShape(screenFirst: Bool) throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = try DataService(configuration: ModelConfiguration(url: folder.appending(path: "test.store"), cloudKitDatabase: .none))
        service.save(newJourney: NewJourneyModel(
            startDate: Date(), endDate: Date().addingTimeInterval(7200), headsign: "6153", idVehicleJourney: "T", company: "TGV INOUI"
        ))

        // The journey the screens hold, on which the app records the delay.
        let screen = service.modelContainer.mainContext
        let shown = try #require(try screen.fetch(FetchDescriptor<Journey>()).first)
        let id = try #require(shown.id)
        #expect(shown.recordRealtimeOutcome(arrivalDelaySeconds: 300, isCancelled: false))
        if screenFirst { try screen.save() }
        service.saveRouteShape(journeyID: id, coordinates: tracks, source: "signal-osrm")
        service.saveBookingReference(journeyID: id, reference: "ABCDEF")
        service.saveRealtimeOutcome(journeyID: id, arrivalDelaySeconds: 300, isCancelled: false)
        // What SwiftUI does by itself a little later.
        try? screen.save()

        let saved = try #require(try ModelContext(service.modelContainer).fetch(FetchDescriptor<Journey>()).first)
        #expect(saved.getRouteShape()?.count == 3)
        #expect(saved.bookingReference == "ABCDEF")
        #expect(saved.lastArrivalDelaySeconds == 300)
    }

    @Test("A delay is on the disk at once")
    func delay() throws {
        let service = try DataService(configuration: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        service.save(newJourney: NewJourneyModel(
            startDate: Date(), endDate: Date().addingTimeInterval(7200), headsign: "6153", idVehicleJourney: "T", company: "TGV INOUI"
        ))
        let shown = try #require(try service.modelContainer.mainContext.fetch(FetchDescriptor<Journey>()).first)
        let id = try #require(shown.id)
        shown.recordRealtimeOutcome(arrivalDelaySeconds: 300, isCancelled: false)
        service.saveRealtimeOutcome(journeyID: id, arrivalDelaySeconds: 300, isCancelled: false)
        let saved = try #require(try ModelContext(service.modelContainer).fetch(FetchDescriptor<Journey>()).first)
        #expect(saved.lastArrivalDelaySeconds == 300)
    }
}
