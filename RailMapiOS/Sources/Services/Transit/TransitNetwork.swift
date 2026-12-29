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

    /// Those to search when nothing tells the network. SNCF publishes its trains
    /// three times: one is enough.
    static let searched: [TransitNetwork] = [.sncfTER, .trenitaliaFrance, .eurostar, .renfe, .db, .sbb, .sncb, .renfeCercanias]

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

extension TransitNetwork {
    /// The brand of a train, or its operator.
    ///
    /// SNCF writes its brands in its stop ids. Eurostar, Renfe and Trenitalia have
    /// one each. Germany and Switzerland have many operators, named by the server.
    static func company(source: String?, stopID: String?, operatorName: String? = nil) -> String? {
        if let brand = stopID.flatMap(sncfBrand) { return brand }
        switch source.flatMap(TransitNetwork.init(rawValue:)) {
        case .eurostar: return "Eurostar"
        case .renfe, .renfeCercanias: return "Renfe"
        case .trenitaliaFrance: return "Trenitalia"
        default: return operatorName.map(brand)
        }
    }

    /// The same with all the stops of the train, which tell the region of most
    /// TER and tram-trains: `TER Occitanie`.
    static func company(source: String?, tripStopIDs: [String], operatorName: String? = nil) -> String? {
        let company = company(source: source, stopID: tripStopIDs.first, operatorName: operatorName)
        guard let company, ["TER", "TramTrain"].contains(company), let region = TERRegion.name(ofStops: tripStopIDs) else { return company }
        return "\(company) \(region)"
    }

    /// `Schweizerische Bundesbahnen SBB` gives `SBB`. The names that are not here
    /// stay whole.
    private static func brand(operatorName name: String) -> String {
        if name.hasPrefix("DB ") { return "Deutsche Bahn" }
        // Berlin and Hamburg have their own companies. The initials of the first
        // one would be those of the Swiss railways.
        if name.hasPrefix("S-Bahn ") { return "S-Bahn" }
        let words = name.split { !$0.isLetter }
        if words.contains("SBB") { return "SBB" }
        // Swiss names end with their short one: `Schweizerische Südostbahn (sob)`.
        if name.hasSuffix(")"), let short = words.last, (2...4).contains(short.count) { return short.uppercased() }
        switch name {
        case "Österreichische Bundesbahnen": return "ÖBB"
        // The German timetable has both names.
        case "CD", "Ceske Drahy": return "ČD"
        case "Société Nationale des Chemins de fer Français": return "SNCF"
        default: return name
        }
    }

    /// `StopPoint:OCETGV INOUI-87686006` gives `INOUI`.
    private static func sncfBrand(stopID: String) -> String? {
        guard let start = stopID.range(of: ":OCE"),
              let end = stopID.range(of: "-", options: .backwards), start.upperBound < end.lowerBound
        else { return nil }
        let name = String(stopID[start.upperBound..<end.lowerBound])
        switch name {
        case "TGV INOUI": return "INOUI"
        case "Train TER", "Car TER": return "TER"
        case "INTERCITES de nuit": return "INTERCITES"
        case "Train", "Navette", "Car à réservation": return "SNCF"
        default: return name
        }
    }
}

extension Journey {
    /// The network to ask about this journey.
    var networkSource: String {
        source ?? (TransitNetwork(company: company) ?? .fallback).rawValue
    }
}
