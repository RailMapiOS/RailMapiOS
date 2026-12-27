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

    static let current = BackendPolicy(standard: .api)
}

/// Finds the backend of a network.
///
/// There is no fallback from one backend to the other: it would hide failures,
/// and keep a server necessary for networks meant to do without.
struct TransitRouter: Sendable {
    var policy: BackendPolicy
    var backends: [BackendChoice: any TransitBackend]

    static let live = TransitRouter(policy: .current, backends: [.api: APIBackend()])

    func backend(for source: String) throws -> any TransitBackend {
        let choice = policy.choice(for: source)
        guard let backend = backends[choice] else {
            throw TransitError.backendUnavailable(choice, source: source)
        }
        return backend
    }
}
