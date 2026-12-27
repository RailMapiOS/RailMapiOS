//
//  RefundListView.swift
//  RailMapiOS
//

import ComposableArchitecture
import SwiftUI

struct RefundListView: View {
    let store: StoreOf<RefundListFeature>

    var body: some View {
        List {
            section("To claim", items: store.state.items(.toRequest))
            section("Waiting for the refund", items: store.state.items(.requested))
            section("Received", items: store.state.items(.received))

            Text("RailMap estimates these refunds from the delay. The operator decides.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .navigationTitle("Refunds")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringResource, items: [RefundableJourney]) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { item in
                    Button { store.send(.journeyTapped(item.journey)) } label: { row(item) }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                }
            } header: {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundStyle(.secondary)
                    .textCase(nil)
            }
        }
    }

    private func row(_ item: RefundableJourney) -> some View {
        HStack(spacing: 12) {
            CompanyLogo(item.journey.company, size: CGSize(width: 32, height: 32))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Self.route(of: item.journey))
                    .font(.headline)
                    .lineLimit(1)
                Text(verbatim: Self.day(item.journey.startDate))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(verbatim: Self.detail(of: item))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let eligibility = item.eligibility {
                Text(verbatim: "\(eligibility.percentage)%")
                    .font(.headline)
                    .foregroundStyle(.green)
            }
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private static func route(of journey: Journey) -> String {
        [JourneyDataService().getDepartureStop(journey), JourneyDataService().getArrivalStop(journey)]
            .map { JourneyDetailView.city(from: $0?.stopinfo?.label ?? "—") }
            .joined(separator: " → ")
    }

    private static func detail(of item: RefundableJourney) -> String {
        switch item.status {
        case .toRequest:
            return String(localized: "Claim before \(day(item.deadline))", comment: "Refunds list: last day to claim.")
        case .requested where item.journey.refundRequestedAt == nil:
            return String(localized: "Paid without a claim", comment: "Refunds list: the operator pays by itself.")
        case .requested:
            return String(localized: "Claimed on \(day(item.journey.refundRequestedAt))", comment: "Refunds list.")
        case .received:
            return String(localized: "Received on \(day(item.journey.refundReceivedAt))", comment: "Refunds list.")
        }
    }

    private static func day(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .omitted) ?? "—"
    }
}
