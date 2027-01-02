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
//  The last three tests drive the reducers themselves with a `TestStore`. They
//  need swift-dependencies 1.17 or later: 1.12.0 read Swift Testing's
//  `Test.current` through a hand-copied layout that Xcode 27.3 no longer
//  matches, and crashed the test process on any dependency access.
//

import ComposableArchitecture
import CoreLocation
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

    @Test("The delay of a stop the train has passed outlives its removal from the feed")
    func passedStopsAreKept() {
        var earlier = RealtimeStatus(tripID: "trip", lastUpdated: Self.start)
        earlier.stopUpdates = [Self.stopUpdate("a", arrivalDelay: 600), Self.stopUpdate("b", arrivalDelay: 600), Self.stopUpdate("c", arrivalDelay: 600)]
        var latest = RealtimeStatus(tripID: "trip", lastUpdated: Self.end)
        latest.stopUpdates = [Self.stopUpdate("b-3", arrivalDelay: 300)]

        let merged = latest.carryingForward(earlier)

        // Nothing more is said of `c`, which is still ahead: the delay at `b` applies.
        #expect(merged.stopUpdates.map(\.stopID) == ["a", "b-3"])
        #expect(merged.stopUpdates.map(\.arrivalDelay) == [600, 300])
    }

    @Test("A position missing from a poll is kept for five minutes")
    func recentPositionIsKept() {
        var earlier = RealtimeStatus(tripID: "trip", lastUpdated: Self.start)
        earlier.vehicleCoordinate = CLLocationCoordinate2D(latitude: 45, longitude: 5)
        earlier.vehicleTimestamp = Self.start

        let soon = RealtimeStatus(tripID: "trip", lastUpdated: Self.start.addingTimeInterval(60)).carryingForward(earlier)
        #expect(soon.vehicleCoordinate?.latitude == 45)
        #expect(soon.vehicleTimestamp == Self.start)

        let late = RealtimeStatus(tripID: "trip", lastUpdated: Self.start.addingTimeInterval(600)).carryingForward(earlier)
        #expect(late.vehicleCoordinate == nil)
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

    // MARK: - End to end through the reducers

    @Test("A reported delay is stored, and an empty poll afterwards does not lose it")
    func reducerStoresDelayAndKeepsIt() async throws {
        let journey = makeJourney()
        let journeyID = try #require(journey.id)
        let tripID = try #require(journey.idVehiculeJourney)
        let saved = LockIsolated<[SavedOutcome]>([])

        var state = AppFeature.State()
        state.bottomSheet.allJourneys = [journey]

        let store = TestStore(initialState: state) {
            AppFeature()
        } withDependencies: {
            $0.dataControllerClient.saveRealtimeOutcome = { id, delay, cancelled in
                saved.withValue { $0.append(SavedOutcome(id: id, delay: delay, cancelled: cancelled)) }
            }
        }
        store.exhaustivity = .off

        var late = RealtimeStatus(tripID: tripID, lastUpdated: Self.end)
        late.arrivalDelaySeconds = 2400
        await store.send(.realtimeUpdateReceived(journeyID: journeyID, status: late))
        await store.finish()

        #expect(saved.value == [SavedOutcome(id: journeyID, delay: 2400, cancelled: false)])
        #expect(journey.lastArrivalDelaySeconds == 2400)

        // The trip has left the feed: the next poll carries nothing.
        let empty = RealtimeStatus(tripID: tripID, lastUpdated: Self.end.addingTimeInterval(60))
        await store.send(.realtimeUpdateReceived(journeyID: journeyID, status: empty))
        await store.finish()

        #expect(store.state.realtimeUpdates[journeyID]?.arrivalDelaySeconds == 2400)
        #expect(store.state.bottomSheet.realtimeUpdates[journeyID]?.arrivalDelaySeconds == 2400)
        #expect(saved.value.count == 1, "Nothing changed, so nothing should be written again.")
    }

    @Test("After a relaunch, a finished journey gets its stored delay back")
    func relaunchRestoresStoredDelay() async throws {
        let journey = makeJourney()
        let journeyID = try #require(journey.id)
        journey.recordRealtimeOutcome(arrivalDelaySeconds: 2400, isCancelled: false)

        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.mapClient = .liveValue
            $0.journeyFilterClient = .liveValue
        }
        store.exhaustivity = .off

        await store.send(.journeysLoaded([journey]))

        #expect(store.state.realtimeUpdates[journeyID]?.arrivalDelaySeconds == 2400)
        #expect(store.state.bottomSheet.realtimeUpdates[journeyID]?.arrivalDelaySeconds == 2400)

        await store.skipInFlightEffects()
    }

    @Test("Opening a finished journey shows its stored delay, and an empty fetch keeps it")
    func detailKeepsStoredDelay() async throws {
        let journey = makeJourney()
        let tripID = try #require(journey.idVehiculeJourney)
        journey.recordRealtimeOutcome(arrivalDelaySeconds: 2400, isCancelled: false)

        let store = TestStore(
            initialState: JourneyDetailFeature.State(
                journey: journey,
                realtimeStatus: journey.persistedRealtimeStatus
            )
        ) {
            JourneyDetailFeature()
        }
        store.exhaustivity = .off

        await store.send(.realtimeStatusFetched(RealtimeStatus(tripID: tripID, lastUpdated: Self.end)))
        #expect(store.state.realtimeStatus?.arrivalDelaySeconds == 2400)

        await store.send(.realtimeStatusFetched(nil))
        #expect(store.state.realtimeStatus?.arrivalDelaySeconds == 2400)
    }

    // MARK: - Helpers

    private struct SavedOutcome: Equatable {
        let id: UUID
        let delay: Int?
        let cancelled: Bool
    }

    private func makeJourney() -> Journey {
        Journey.fixture(start: Self.start, end: Self.end, in: context)
    }

    private static func stopUpdate(_ stopID: String = "stop", arrivalDelay: Int32) -> StopTimeUpdateDTO {
        StopTimeUpdateDTO(
            stopID: stopID,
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
