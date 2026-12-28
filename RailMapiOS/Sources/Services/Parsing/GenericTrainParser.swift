//
//  GenericTrainParser.swift
//  RailMapiOS
//
//  Last-resort parser: digits-only train numbers without operator prefix.
//  Most users type just the number (e.g. "6234"), so this is the most common case.
//

import Foundation

struct GenericTrainParser: TrainParser {

    /// 3 to 6 digits — enforces a minimum length so partial input
    /// (single keystrokes like "6", "68") is rejected and no premature API call fires.
    /// Swiss and German long-distance trains often have 3 digits, like IC 763.
    private static let pattern = #"^(\d{3,6})$"#

    /// Trains that run in several countries, or in one without its own parser.
    private static let prefixedPattern = #"^(IR|RJX?|NJ|EN)(\d{1,5})$"#

    /// Service to assume when the operator is unknown.
    /// Defaults to `.unknown`; callers can override (e.g. set to `.sncfTER` if app is France-first).
    let fallbackService: TrainService

    init(fallbackService: TrainService = .unknown) {
        self.fallbackService = fallbackService
    }

    func parse(_ normalized: String) -> TrainIdentifier? {
        if let groups = captures(of: normalized, pattern: Self.prefixedPattern), groups.count == 2 {
            return TrainIdentifier(raw: normalized, normalized: normalized, number: groups[1], prefix: groups[0], service: .unknown)
        }
        guard let groups = captures(of: normalized, pattern: Self.pattern), groups.count == 1 else {
            return nil
        }
        return TrainIdentifier(
            raw: normalized,
            normalized: normalized,
            number: groups[0],
            prefix: nil,
            service: fallbackService
        )
    }
}
