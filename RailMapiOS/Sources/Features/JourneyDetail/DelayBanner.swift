//
//  DelayBanner.swift
//  RailMapiOS
//
//  Live status header shown at the top of `JourneyDetailView` when the
//  realtime feed reports a delay or cancellation. A flat material card like
//  the others: only the icon and the headline carry the color.
//
//  Color contract — kept consistent with the rows of the journey list:
//    - Orange = delayed (any positive arrival delay).
//    - Red    = cancelled (reserved exclusively for this state).
//
//  Informational only, *not* swipe-dismissable (unlike `RefundBanner`) — the
//  user cannot make a delay disappear, so the banner stays as long as the
//  realtime feed reports the issue.
//

import SwiftUI

/// Render-ready model: pre-built by the feature state so the View has nothing
/// to compute. `headline` is the main message, `alertMessage` is the
/// operator's GTFS-RT alert text (`AlertDTO.headerText` or descriptionText).
struct DelayInfo: Equatable {
    enum Kind: Equatable {
        /// Measured arrival delay in minutes.
        case delayed(minutes: Int)
        /// Trip cancelled.
        case cancelled
        /// Operator published a disruption alert without a specific measured
        /// delay (e.g. SNCF TER line-wide perturbation). Banner text comes
        /// from `alertMessage`.
        case disrupted
    }

    let kind: Kind
    /// First non-empty alert message from the operator, if published.
    let alertMessage: String?

    /// "45 min" under an hour, then "1h25" or "1h".
    static func format(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let h = minutes / 60
        let m = minutes % 60
        return m == 0 ? "\(h)h" : "\(h)h\(String(format: "%02d", m))"
    }
}

struct DelayBanner: View {
    let info: DelayInfo

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: iconName)
                .font(.title3)
                .foregroundStyle(color)

            VStack(alignment: .leading, spacing: 4) {
                headline
                    .font(.headline)
                    .foregroundStyle(color)

                if let alertMessage = info.alertMessage, !alertMessage.isEmpty {
                    Text(verbatim: alertMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Style derived from kind

    private var color: Color {
        switch info.kind {
        case .delayed, .disrupted: return .orange
        case .cancelled:           return .red
        }
    }

    private var iconName: String {
        switch info.kind {
        case .delayed:    return "clock"
        case .disrupted:  return "exclamationmark.triangle"
        case .cancelled:  return "xmark"
        }
    }

    /// The headline text uses LocalizedStringResource so the catalog picks up
    /// the keys at compile time.
    private var headline: Text {
        switch info.kind {
        case .delayed(let minutes):
            return Text("Delayed by \(DelayInfo.format(minutes: minutes))")
        case .cancelled:
            return Text("Train cancelled")
        case .disrupted:
            return Text("Service disruption")
        }
    }
}
