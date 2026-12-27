//
//  DeparturesView.swift
//  RailMapiOS
//

import ComposableArchitecture
import SwiftUI

struct DeparturesView: View {
    @Bindable var store: StoreOf<DeparturesFeature>

    private static let formatter = DateFormatterService()

    var body: some View {
        VStack(spacing: 0) {
            filters
            if store.isLoading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.hasFailed {
                ContentUnavailableView {
                    Label("Timetable unavailable", systemImage: "wifi.slash")
                } description: {
                    Text("Check your connection, then try again.")
                } actions: {
                    Button("Try again") { store.send(.retryTapped) }
                }
            } else if store.shownDepartures.isEmpty {
                ContentUnavailableView("No trains", systemImage: "tram", description: Text("Try another day or destination."))
            } else {
                list
            }
        }
        .navigationTitle(Text(verbatim: store.station.name))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { store.send(.onAppear) }
    }

    // MARK: - Filters

    private var filters: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.right.circle")
                    .foregroundStyle(.secondary)
                TextField("Where to?", text: $store.destination)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))

            DatePicker("Day", selection: $store.day, displayedComponents: .date)
                .labelsHidden()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - List

    private var list: some View {
        ScrollViewReader { proxy in
            List(store.shownDepartures) { departure in
                Button { store.send(.departureTapped(departure)) } label: {
                    row(departure)
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .onAppear {
                if let next = store.state.nextDeparture(at: Date()) {
                    proxy.scrollTo(next.id, anchor: .top)
                }
            }
        }
    }

    private func row(_ departure: StationDeparture) -> some View {
        HStack(spacing: 12) {
            Text(verbatim: Self.formatter.formattedHour(from: departure.time))
                .font(.title3).fontWeight(.bold)
                .monospacedDigit()
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: departure.destination)
                    .font(.headline)
                Text(verbatim: [departure.company, departure.number].compactMap { $0 }.joined(separator: " "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            CompanyLogo(departure.company, size: CGSize(width: 28, height: 28))
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
