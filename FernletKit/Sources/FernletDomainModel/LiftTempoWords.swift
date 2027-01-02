// LiftTempoWords.swift
// FernletDomainModel
//
// A lift's tempo as a plan's line shows it, "Tempo 3-1-1-0" (owner, 2026-12-22). The words it is counted and read with
// (`LiftTempoWord.text`, `LiftTempo.spokenText(style:)`, `LiftTempoClock.repText(_:)`) are in `FernletDomainWords`,
// which this module re-exports, with their own string catalog, so the Apple Watch draws them without this module.

import Foundation

nonisolated extension LiftTempo {
    /// "Tempo 3-1-1-0".
    public var lineText: String { Self.lineText(text) }

    /// "Tempo 3-1-1-0" for a tempo kept as ``text``.
    public static func lineText(_ numbers: String) -> String {
        String(localized: "liftTempo.line", defaultValue: "Tempo \(numbers)", bundle: .module, comment: "A lift's tempo as an imported plan gives it, e.g. 'Tempo 3-1-1-0': seconds lowering, pause, lifting, pause.")
    }
}
