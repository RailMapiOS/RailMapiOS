//
//  TransitNetwork.swift
//  RailMapiOS
//
//  The networks the app knows, and the only place where they are named.
//

import Foundation

/// A network, named as RailMapAPI and LocomoSwift name it.
enum TransitNetwork: String, CaseIterable, Sendable {
    case sncfTER = "sncf-ter"
    /// Also holds OUIGO: SNCF publishes all its trains in one file, whichever
    /// of its three identifiers is asked for.
    case sncfTGV = "sncf-tgv"
    case sncfIntercites = "sncf-intercites"
    case eurostar = "eurostar"
    case db = "db"
    case sbb = "sbb"
    case renfe = "renfe"
    case renfeCercanias = "renfe-cercanias"
    case sncb = "sncb"
    case trenitaliaFrance = "trenitalia-fr"

    /// Used when nothing tells which network a train belongs to.
    static let fallback = TransitNetwork.sncfTER

    /// Guesses the network from a company name.
    ///
    /// Only for journeys saved before `Journey.source` existed: the name comes
    /// from SNCF stop ids, so it says nothing reliable about other networks.
    init?(company: String?) {
        guard let company = company?.uppercased() else { return nil }
        func mentions(_ names: String...) -> Bool { names.contains { company.contains($0) } }

        if mentions("TGV", "INOUI", "OUIGO") {
            self = .sncfTGV
        } else if mentions("INTERCITES", "INTERCITÉS") {
            self = .sncfIntercites
        } else if mentions("EUROSTAR") {
            self = .eurostar
        } else if mentions("DB", "DEUTSCHE") {
            self = .db
        } else if mentions("SBB", "CFF") {
            self = .sbb
        } else if mentions("RENFE") {
            self = .renfe
        } else if mentions("SNCB", "NMBS") {
            self = .sncb
        } else if mentions("TRENITALIA") {
            self = .trenitaliaFrance
        } else {
            return nil
        }
    }
}

extension Journey {
    /// The network to ask about this journey.
    var networkSource: String {
        source ?? (TransitNetwork(company: company) ?? .fallback).rawValue
    }
}
