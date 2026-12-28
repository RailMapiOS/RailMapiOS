//
//  BackendPolicy.swift
//  RailMapiOS
//
//  Chooses who answers for each network: the device itself, or RailMapAPI.
//

import Foundation

enum BackendChoice: String, CaseIterable, Sendable {
    /// The app reads the open data of the operators itself.
    case onDevice
    /// RailMapAPI reads them for the app.
    case api
}

/// The one place to change to move a network, or all of them, from one backend
/// to the other.
struct BackendPolicy: Equatable, Sendable {
    var standard: BackendChoice
    /// Networks that do not follow `standard`.
    var bySource: [String: BackendChoice] = [:]

    func choice(for source: String) -> BackendChoice {
        bySource[source] ?? standard
    }

    /// The networks that a backend searches when nothing tells the network.
    func sources(of choice: BackendChoice) -> [String] {
        TransitNetwork.searched.map(\.rawValue).filter { self.choice(for: $0) == choice }
    }

    static var current: BackendPolicy {
        var policy = BackendPolicy(standard: .onDevice, bySource: [
            // Too large for a phone, or behind a key that must stay on a server.
            // These networks have no trains while RailMapAPI is off.
            TransitNetwork.db.rawValue: .api,
            TransitNetwork.sbb.rawValue: .api,
            TransitNetwork.sncb.rawValue: .api,
            TransitNetwork.renfeCercanias.rawValue: .api
        ])
        #if DEBUG
        if let choice = debugChoice {
            policy = BackendPolicy(standard: choice)
        }
        #endif
        return policy
    }

    #if DEBUG
    /// Sends every network to one backend, to compare them. Set in the debug menu.
    static var debugChoice: BackendChoice? {
        get { UserDefaults.standard.string(forKey: "debug.backend").flatMap(BackendChoice.init) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "debug.backend") }
    }
    #endif
}

/// Finds the backend of a network.
///
/// There is no fallback from one backend to the other: it would hide failures,
/// and keep a server necessary for networks meant to do without.
struct TransitRouter: Sendable {
    /// Read at each request, so that the debug menu applies at once.
    var policy: @Sendable () -> BackendPolicy
    var backends: [BackendChoice: any TransitBackend]

    static let live = TransitRouter(
        policy: { .current },
        backends: [.api: APIBackend(), .onDevice: OnDeviceBackend()]
    )

    func backend(for source: String) throws -> any TransitBackend {
        let choice = policy().choice(for: source)
        guard let backend = backends[choice] else {
            throw TransitError.backendUnavailable(choice, source: source)
        }
        return backend
    }

    // MARK: - All networks

    /// Those of the device first: they answer without a server, and with the
    /// names of the user.
    private func askAll<Answer: Sendable>(
        _ search: @escaping @Sendable (any TransitBackend, [String]) async throws -> [Answer]
    ) async throws -> [(choice: BackendChoice, answer: Answer)] {
        let policy = policy()
        let asked = BackendChoice.allCases.compactMap { choice in backends[choice].map { (choice, $0, policy.sources(of: choice)) } }
        return try await searchAll(asked.filter { !$0.2.isEmpty }) { choice, backend, sources in
            try await search(backend, sources).map { (choice, $0) }
        }
    }

    func vehicleJourneys(trainNumber: String) async throws -> [VehicleJourney] {
        let found = try await askAll { try await $0.vehicleJourneys(trainNumber: trainNumber, sources: $1) }
        // A TGV to Germany is in both timetables, and so is an ICE to Switzerland.
        return found.reduce(into: []) { trains, new in
            let isKnown = new.choice == .api && trains.contains { $0.source != new.answer.source && $0.isSameTrain(as: new.answer) }
            if !isKnown { trains.append(new.answer) }
        }
    }

    func stations(matching text: String) async throws -> [TransitStation] {
        TransitStation.merged(try await askAll { try await $0.stations(matching: text, sources: $1) }.map(\.answer), matching: text)
    }

    func departures(from station: TransitStation, on day: Date) async throws -> [StationDeparture] {
        let policy = policy()
        let asked = BackendChoice.allCases.compactMap { choice -> (BackendChoice, any TransitBackend, TransitStation)? in
            var part = station
            part.stops = station.stops.filter { policy.choice(for: $0.key) == choice }
            guard !part.stops.isEmpty, let backend = backends[choice] else { return nil }
            return (choice, backend, part)
        }
        let found = try await searchAll(asked) { choice, backend, station in
            try await backend.departures(from: station, on: day).map { (choice: choice, departure: $0) }
        }
        // The first network to publish a train, by its number and time.
        var sources: [String: String] = [:]
        return found.filter { choice, departure in
            guard let number = departure.number else { return true }
            let train = "\(number)|\(departure.time.prefix(5))"
            let source = sources[train] ?? departure.source
            sources[train] = source
            return choice == .onDevice || source == departure.source
        }
            .map(\.departure)
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
}
