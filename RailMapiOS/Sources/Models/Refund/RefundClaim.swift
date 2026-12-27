//
//  RefundClaim.swift
//  RailMapiOS
//
//  Where the user stands with the refund of a late journey: to claim, claimed,
//  received. RailMap cannot know any of it by itself, since the claim is made
//  on the operator's website: the user says so.
//

import Foundation

enum RefundClaimStatus: CaseIterable, Sendable {
    case toRequest
    /// Claimed, or paid by the operator without being asked: nothing to do.
    case requested
    case received
}

enum BookingReference {
    /// What the user typed, as operators write it: capitals, without spaces.
    /// Nil when nothing is left. The length is not checked, because it depends
    /// on the operator (6 characters at SNCF, more at Deutsche Bahn).
    static func normalized(_ text: String) -> String? {
        let reference = text.uppercased().filter { !$0.isWhitespace }
        return reference.isEmpty ? nil : reference
    }
}

extension Journey {
    /// The user has said something about the claim.
    var hasRefundClaim: Bool { refundRequestedAt != nil || refundReceivedAt != nil }

    var refundClaimStatus: RefundClaimStatus {
        if refundReceivedAt != nil { return .received }
        let isAutomatic = ClaimRegistry.rules(for: company)?.isAutomaticCompensation == true
        return refundRequestedAt != nil || isAutomatic ? .requested : .toRequest
    }

    /// The last day to claim.
    func refundDeadline(for eligibility: ClaimEligibility) -> Date? {
        startDate.flatMap { Calendar.current.date(byAdding: .day, value: eligibility.deadlineDays, to: $0) }
    }
}

/// A journey listed on the refunds screen.
struct RefundableJourney: Identifiable, Equatable {
    let id: UUID
    let journey: Journey
    let status: RefundClaimStatus
    /// Nil when the user made a claim for a delay that RailMap did not see.
    let eligibility: ClaimEligibility?
    let deadline: Date?

    /// The journeys that seem to give a right to a refund, and those the user
    /// has already claimed.
    ///
    /// A claim that was made stays listed for good. A journey with nothing done
    /// yet is only listed once it has arrived, since the delay can still change,
    /// until the deadline, and unless the user swiped its banner away.
    static func list(
        from journeys: [Journey],
        realtimeUpdates: [UUID: RealtimeStatus],
        now: Date
    ) -> [RefundableJourney] {
        journeys.compactMap { journey in
            guard let id = journey.id else { return nil }
            let delay = realtimeUpdates[id]?.arrivalDelaySeconds ?? journey.lastArrivalDelaySeconds
            let eligibility = delay.flatMap { ClaimRegistry.rules(for: journey.company)?.evaluate(delayMinutes: max(0, $0 / 60)) }
            let deadline = eligibility.flatMap(journey.refundDeadline)

            if !journey.hasRefundClaim {
                guard eligibility != nil, let delay, let end = journey.endDate, let deadline,
                      end.addingTimeInterval(TimeInterval(delay)) <= now, now <= deadline,
                      journey.refundBannerDismissed != true
                else { return nil }
            }
            return RefundableJourney(
                id: id, journey: journey, status: journey.refundClaimStatus, eligibility: eligibility, deadline: deadline
            )
        }
        .sorted { ($0.journey.startDate ?? .distantPast) > ($1.journey.startDate ?? .distantPast) }
    }
}
