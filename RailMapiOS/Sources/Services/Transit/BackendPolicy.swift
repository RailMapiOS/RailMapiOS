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
    /// Who searches by station. One backend for all networks: a station is
    /// often served by several.
    var stations = BackendChoice.onDevice

    func choice(for source: String) -> BackendChoice {
        bySource[source] ?? standard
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

    /// Who searches a train when nothing tells its network.
    func standardBackend() throws -> any TransitBackend {
        let choice = policy().standard
        guard let backend = backends[choice] else {
            throw TransitError.backendUnavailable(choice, source: "all")
        }
        return backend
    }

    func stationBackend() throws -> any TransitBackend {
        let choice = policy().stations
        guard let backend = backends[choice] else {
            throw TransitError.backendUnavailable(choice, source: "stations")
        }
        return backend
    }
}
