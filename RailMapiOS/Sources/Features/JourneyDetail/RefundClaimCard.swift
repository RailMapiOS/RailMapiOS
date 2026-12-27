//
//  RefundClaimCard.swift
//  RailMapiOS
//
//  Follows the refund of a journey: claim sent, money received. The user ticks
//  both, since RailMap has no way to know.
//

import SwiftUI

struct RefundClaimCard: View {
    let journey: Journey
    let eligibility: ClaimEligibility?
    /// The operator pays without being asked: there is no claim to send.
    let isAutomatic: Bool
    let onRequested: (Bool) -> Void
    let onReceived: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Refund")
                .font(.footnote)
                .fontWeight(.medium)
                .foregroundStyle(.secondary)
                .padding(.leading, 6)

            VStack(spacing: 0) {
                if !isAutomatic {
                    row(
                        icon: "paperplane.fill", color: .blue, title: "Claim sent",
                        detail: requestDetail,
                        isOn: Binding(get: { journey.refundRequestedAt != nil }, set: onRequested)
                    )
                    Divider().padding(.leading, 56).opacity(0.5)
                }
                row(
                    icon: "eurosign", color: .green, title: "Refund received",
                    detail: journey.refundReceivedAt.map(Self.day),
                    isOn: Binding(get: { journey.refundReceivedAt != nil }, set: onReceived)
                )
                .disabled(!isAutomatic && journey.refundRequestedAt == nil)
            }
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private var requestDetail: String? {
        if let date = journey.refundRequestedAt { return Self.day(date) }
        guard let deadline = eligibility.flatMap(journey.refundDeadline) else { return nil }
        return String(localized: "Before \(Self.day(deadline))", comment: "Last day to claim a refund.")
    }

    private static func day(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    private func row(icon: String, color: Color, title: LocalizedStringResource, detail: String?, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 30, height: 30)
                    .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
