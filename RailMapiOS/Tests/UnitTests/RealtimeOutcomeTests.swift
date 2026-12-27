//
//  RealtimeOutcomeTests.swift
//  RailMapiOSTests
//
//  A journey's delay used to live only in memory, and tracking stopped three
//  minutes after the *scheduled* arrival. So:
//
//   - a train running 40 minutes late was dropped before it arrived, and its
//     final delay — the figure a refund depends on — was never seen;
//   - whatever delay had been seen was lost on the next poll that came back
//     empty, and in any case at the next launch.
//
//  These tests pin the three pieces that fix it: a snapshot that knows less
//  does not erase one that knew more, the outcome is stored on the journey,
//  and "is this journey over?" counts from the expected arrival.
//
//  The reducers that call these pieces are not driven here. `TestStore` tests
//  for them pass with the current pointfree packages (TCA 1.27.1,
//  swift-dependencies 1.17.2) but crash the test process with the versions
//  pinned in Package.resolved: swift-dependencies 1.12.0 reads Swift Testing's
//  `Test.current` through a hand-copied layout that Xcode 27.3 no longer
//  matches (EXC_BAD_ACCESS in `Test.id.getter`, on any dependency access).
//  Add them once the packages are updated.
//

import Foundation
import SwiftData
import Testing
// The app sources are compiled into this test target (see Project.swift),
// so the code under test is already in this module — no import needed.

@Suite("Real-time outcome of a journey", .tags(.realtime))
@MainActor
struct RealtimeOutcomeTests {

    private let container: ModelContainer
    private let context: ModelContext

    /// Scheduled 10:00 → 12:00.
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let end = start.addingTimeInterval(2 * 3600)

    init() throws {
        container = try ModelContainer(
            for: Journey.self, Stop.self, StopInfos.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        context = ModelContext(container)
    }

    // MARK: - A thinner snapshot does not erase a fuller one

    @Test("An empty poll keeps the delay the previous one reported")
    func emptySnapshotKeepsKnownDelay() {
        var earlier = RealtimeStatus(tripID: "trip", lastUpdated: Self.start)
        earlier.arrivalDelaySeconds = 2400
        earlier.departureDelaySeconds = 600
        earlier.departurePlatform = "7"

        let merged = RealtimeStatus(tripID: "trip", lastUpdated: Self.end).carryingForward(earlier)

        #expect(merged.arrivalDelaySeconds == 2400)
        #expect(merged.departureDelaySeconds == 600)
        #expect(merged.departurePlatform == "7")
    }

    @Test("A reported delay always wins, including 0 once the train has caught up")
    func reportedValueWins() {
        var earlier = RealtimeStatus(tripID: "trip", lastUpdated: Self.start)
        earlier.arrivalDelaySeconds = 600

        var latest = RealtimeStatus(tripID: "trip", lastUpdated: Self.end)
        latest.arrivalDelaySeconds = 0

        #expect(latest.carryingForward(earlier).arrivalDelaySeconds == 0)
    }

    @Test("Cancellation survives an empty poll, but not a trip update saying the train runs")
    func cancellationCarriedOnlyWithoutTripUpdate() {
        var cancelled = RealtimeStatus(tripID: "trip", lastUpdated: Self.start)
        cancelled.isCancelled = true

        let empty = RealtimeStatus(tripID: "trip", lastUpdated: Self.end)
        #expect(empty.carryingForward(cancelled).isCancelled)

        var running = RealtimeStatus(tripID: "trip", lastUpdated: Self.end)
        running.stopUpdates = [Self.stopUpdate(arrivalDelay: 0)]
        #expect(!running.carryingForward(cancelled).isCancelled)
    }

    @Test("Nothing is carried over from another trip")
    func otherTripIsIgnored() {
        var other = RealtimeStatus(tripID: "other", lastUpdated: Self.start)
        other.arrivalDelaySeconds = 2400

        let merged = RealtimeStatus(tripID: "trip", lastUpdated: Self.end).carryingForward(other)
        #expect(merged.arrivalDelaySeconds == nil)
    }

    // MARK: - The outcome is stored on the journey

    @Test("A journey with nothing recorded has no stored status")
    func nothingRecordedMeansNoStatus() {
        #expect(makeJourney().persistedRealtimeStatus == nil)
    }

    @Test("The recorded delay comes back as a status")
    func recordedDelayIsRebuilt() {
        let journey = makeJourney()
        #expect(journey.recordRealtimeOutcome(arrivalDelaySeconds: 2400, isCancelled: false))

        let status = journey.persistedRealtimeStatus
        #expect(status?.tripID == journey.idVehiculeJourney)
        #expect(status?.arrivalDelaySeconds == 2400)
        #expect(status?.isCancelled == false)
    }

    @Test("An unknown delay leaves the recorded one alone")
    func unknownDelayDoesNotOverwrite() {
        let journey = makeJourney()
        journey.recordRealtimeOutcome(arrivalDelaySeconds: 2400, isCancelled: false)

        #expect(!journey.recordRealtimeOutcome(arrivalDelaySeconds: nil, isCancelled: false))
        #expect(journey.lastArrivalDelaySeconds == 2400)
    }

    @Test("Repeating the same values reports no change, so no save is made")
    func repeatedValuesAreNotAChange() {
        let journey = makeJourney()
        #expect(journey.recordRealtimeOutcome(arrivalDelaySeconds: 300, isCancelled: false))
        #expect(!journey.recordRealtimeOutcome(arrivalDelaySeconds: 300, isCancelled: false))
        #expect(journey.recordRealtimeOutcome(arrivalDelaySeconds: 360, isCancelled: false))
    }

    // MARK: - "Over" counts from the expected arrival

    @Test("The expected arrival is the scheduled one plus the delay")
    func effectiveEndIncludesDelay() {
        let journey = makeJourney()
        #expect(journey.effectiveEndDate == Self.end)

        journey.recordRealtimeOutcome(arrivalDelaySeconds: 2400, isCancelled: false)
        #expect(journey.effectiveEndDate == Self.end.addingTimeInterval(2400))
    }

    @Test("Running early or being cancelled never moves the expected arrival")
    func effectiveEndIgnoresEarlyAndCancelled() {
        let early = makeJourney()
        early.recordRealtimeOutcome(arrivalDelaySeconds: -180, isCancelled: false)
        #expect(early.effectiveEndDate == Self.end)

        let cancelled = makeJourney()
        cancelled.recordRealtimeOutcome(arrivalDelaySeconds: 2400, isCancelled: true)
        #expect(cancelled.effectiveEndDate == Self.end)
    }

    @Test("A train 40 minutes late is still tracked 30 minutes after its scheduled arrival")
    func lateTrainStaysTracked() {
        let thirtyAfter = Self.end.addingTimeInterval(30 * 60)

        let onTime = makeJourney()
        #expect(!onTime.isActiveForTracking(at: thirtyAfter))
        #expect(!onTime.isActive(at: thirtyAfter))

        let late = makeJourney()
        late.recordRealtimeOutcome(arrivalDelaySeconds: 40 * 60, isCancelled: false)
        #expect(late.isActiveForTracking(at: thirtyAfter))
        #expect(late.isActive(at: thirtyAfter))

        // …and is let go once it has actually arrived (expected arrival + 3 min).
        #expect(!late.isActiveForTracking(at: Self.end.addingTimeInterval(44 * 60)))
    }

    @Test("A late train is not filed under past journeys while it is still running")
    func lateTrainIsNotPastYet() {
        let fortyFiveAfter = Self.end.addingTimeInterval(45 * 60)

        let onTime = makeJourney()
        #expect(onTime.isPast(at: fortyFiveAfter))

        let late = makeJourney()
        late.recordRealtimeOutcome(arrivalDelaySeconds: 40 * 60, isCancelled: false)
        #expect(!late.isPast(at: fortyFiveAfter))
        #expect(late.isPast(at: Self.end.addingTimeInterval(71 * 60)))
    }

    // MARK: - Helpers

    private func makeJourney() -> Journey {
        Journey.fixture(start: Self.start, end: Self.end, in: context)
    }

    private static func stopUpdate(arrivalDelay: Int32) -> StopTimeUpdateDTO {
        StopTimeUpdateDTO(
            stopID: "stop",
            stopSequence: nil,
            arrivalDelay: arrivalDelay,
            arrivalTime: nil,
            departureDelay: nil,
            departureTime: nil,
            scheduleRelationship: 0,
            platform: nil
        )
    }
}

extension Tag {
    @Tag static var realtime: Self
}

private extension Journey {
    /// A journey with no stops: nothing here needs geometry, and a stop-less
    /// journey yields no route, so the map feature has nothing to resolve.
    static func fixture(start: Date, end: Date, in context: ModelContext) -> Journey {
        let journey = Journey()
        journey.id = UUID()
        journey.headsign = "6824"
        journey.company = "TGV INOUI"
        journey.idVehiculeJourney = "trip-\(UUID().uuidString)"
        journey.startDate = start
        journey.endDate = end
        journey.stops = []
        context.insert(journey)
        return journey
    }
}
