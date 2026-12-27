//
//  Journey.swift
//  
//
//  Created by Jérémie Patot on 04/08/2025.
//
//

public import Foundation
public import SwiftData
import CoreLocation


@Model public class Journey {
    public var id: UUID?
    var archived: Bool? = false
    var company: String?
    /// Network the journey was found in (`sncf-ter`, `trenitalia-fr`…).
    /// Nil for journeys saved before this field: see `networkSource`.
    var source: String?
    var endDate: Date?
    var headsign: String?
    var idVehiculeJourney: String?
    var startDate: Date?
    @Relationship(inverse: \Stop.journey) var stops: [Stop]?

    /// Persisted route shape coordinates (GeoJSON-style: [[lon, lat], ...]).
    /// Nil means shape has not been resolved yet.
    var routeShapeData: Data?

    /// Source of the shape: "gtfs", "signal-osrm", "overpass", "stops-only", or nil.
    var routeShapeSource: String?

    /// User dismissed the refund-eligibility banner for this journey via
    /// swipe-to-delete. Persisted so we don't re-show it on each open.
    var refundBannerDismissed: Bool? = false

    // MARK: - Refund claim
    //
    // Typed or ticked by the user, never sent to RailMapAPI.

    /// Booking reference (PNR) of the ticket, as `BookingReference.normalized`
    /// returns it.
    var bookingReference: String?

    /// When the user said they sent their claim. Always nil for operators that
    /// pay without being asked (OUIGO).
    var refundRequestedAt: Date?

    /// When the user said the money arrived.
    var refundReceivedAt: Date?

    // MARK: - Last known real-time outcome
    //
    // GTFS-RT only describes trains that are running: once a trip has arrived
    // it leaves the feed, and the in-memory `RealtimeStatus` goes with the
    // process. These three fields keep what the feed last said, so a finished
    // journey still knows how late it was — which is all refund eligibility
    // needs. Written by `DataService.saveRealtimeOutcome`.

    /// Last delay reported at the user's arrival stop, in seconds (signed).
    /// `nil` until the feed has said something about that stop.
    var lastArrivalDelaySeconds: Int?

    /// Whether the feed last reported the trip as cancelled.
    var wasCancelled: Bool? = false

    /// When the two fields above were last written.
    var realtimeOutcomeUpdatedAt: Date?

    /// Scheduled arrival pushed back by the last known delay.
    ///
    /// Every "is this journey over?" question below uses it instead of the
    /// timetable: a train running 40 minutes late is still in transit 40
    /// minutes after `endDate`, and that is exactly when its final delay —
    /// the figure a refund depends on — gets published. Early arrivals are
    /// ignored (the window never shrinks), and a cancelled trip keeps its
    /// scheduled end.
    public var effectiveEndDate: Date? {
        guard let endDate else { return nil }
        guard wasCancelled != true, let delay = lastArrivalDelaySeconds, delay > 0 else { return endDate }
        return endDate.addingTimeInterval(TimeInterval(delay))
    }

    /// Active = currently in transit (`startDate ≤ now ≤ effectiveEndDate`).
    /// Used to rank journeys at the top of the saved list.
    public var isActive: Bool { isActive(at: Date()) }

    func isActive(at now: Date) -> Bool {
        guard let startDate, let end = effectiveEndDate else { return false }
        return startDate <= now && now <= end
    }

    /// Best-effort extraction of the SNCF "Line" UUID from the static tripID.
    /// Format observed:
    ///     `OCESN<train>F<x>_F:TER:FR:Line::<UUID>::<stops>:...`
    /// Falls back to `nil` when the format isn't recognised — non-SNCF
    /// operators have their own conventions and may need their own parser.
    public var routeUUID: String? {
        guard let trip = idVehiculeJourney else { return nil }
        guard let range = trip.range(of: "Line::") else { return nil }
        let suffix = trip[range.upperBound...]
        guard let endRange = suffix.range(of: "::") else { return nil }
        return String(suffix[..<endRange.lowerBound])
    }

    /// All stop IDs (`stop_area:SNCF:…`) present on the journey — used to
    /// match station-scoped alerts (closures, platform changes…).
    public var allStopIDs: Set<String> {
        Set((stops ?? []).compactMap { $0.stopinfo?.id })
    }

    public init() {}

    // MARK: - Shape persistence helpers

    func setRouteShape(coordinates: [CLLocationCoordinate2D], source: String) {
        let pairs = coordinates.map { [$0.longitude, $0.latitude] }
        routeShapeData = try? JSONEncoder().encode(pairs)
        routeShapeSource = source
    }

    func getRouteShape() -> [CLLocationCoordinate2D]? {
        guard let data = routeShapeData,
              let pairs = try? JSONDecoder().decode([[Double]].self, from: data) else { return nil }
        return pairs.compactMap { pair -> CLLocationCoordinate2D? in
            guard pair.count >= 2 else { return nil }
            return CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
        }
    }

    /// A journey is considered "past" once its arrival — delay included — is
    /// more than 30 minutes ago.
    /// Used to auto-archive: removed from the active map and listed under "Trajets passés".
    public var isPast: Bool { isPast(at: Date()) }

    func isPast(at now: Date) -> Bool {
        guard let end = effectiveEndDate else { return false }
        return end.addingTimeInterval(30 * 60) < now
    }

    /// Window during which the journey should poll GTFS-RT.
    /// Starts 30 minutes before scheduled departure, ends 3 minutes after the
    /// arrival — the *expected* one, so a late train is followed until it gets
    /// there rather than dropped at the timetable's word.
    /// Outside this window, the journey emits no real-time traffic — keeps API noise low.
    public var isActiveForTracking: Bool { isActiveForTracking(at: Date()) }

    func isActiveForTracking(at now: Date) -> Bool {
        guard let startDate, let end = effectiveEndDate else { return false }
        let from = startDate.addingTimeInterval(-30 * 60)
        let until = end.addingTimeInterval(3 * 60)
        return now >= from && now <= until
    }

    /// Records what the feed just said. Returns `false` when nothing changed,
    /// so callers can skip a save on the 30-second polls that repeat the
    /// same delay.
    ///
    /// A `nil` delay means "the feed no longer says" and leaves the stored
    /// value alone — that is the whole point of keeping it.
    @discardableResult
    func recordRealtimeOutcome(arrivalDelaySeconds: Int?, isCancelled: Bool, at date: Date = Date()) -> Bool {
        let delay = arrivalDelaySeconds ?? lastArrivalDelaySeconds
        guard delay != lastArrivalDelaySeconds || isCancelled != (wasCancelled == true) else { return false }
        lastArrivalDelaySeconds = delay
        wasCancelled = isCancelled
        realtimeOutcomeUpdatedAt = date
        return true
    }

    /// What the feed last said about this journey, rebuilt from the persisted
    /// fields. `nil` when nothing was ever recorded.
    ///
    /// Carries no position, alerts or per-stop updates: those are only
    /// meaningful live. It exists so the list, the detail screen and the
    /// refund banner keep working after the trip has left the feed, and after
    /// a relaunch.
    var persistedRealtimeStatus: RealtimeStatus? {
        guard let tripID = idVehiculeJourney else { return nil }
        let cancelled = wasCancelled == true
        guard cancelled || lastArrivalDelaySeconds != nil else { return nil }
        var status = RealtimeStatus(tripID: tripID, lastUpdated: realtimeOutcomeUpdatedAt ?? .distantPast)
        status.arrivalDelaySeconds = lastArrivalDelaySeconds
        status.isCancelled = cancelled
        return status
    }
}
