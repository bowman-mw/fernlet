// MacroGramEntry.swift
// FernletDomainWire
//
// The precision a typed gram value is stored at. Reading what a person typed and writing it back in their
// locale (`parse`, `display`) stay in FernletDomainModel.

import Foundation

/// Parses and displays the grams a person types into a macro field ("3.4 g protein").
///
/// One rule for both directions, so a value always survives the trip from field to model and back:
/// ``parse(_:in:allowsDecimals:locale:)`` reads what was typed and ``display(_:locale:)`` writes what
/// the field is prefilled with and what the row shows. Both work in tenths of a gram
/// (``quantized(_:)``), so what is stored is exactly what is shown.
///
/// Separators follow ``LocaleTolerantNumber``: `.` and `,` are both accepted, and the locale only
/// settles a genuinely ambiguous spelling ("1,500"). The display writes the locale's own decimal
/// separator and never groups, so its output re-parses to the same value in that locale.
///
/// Pure and stateless: the format style is a value built per call, not a shared `NumberFormatter`.
public nonisolated enum MacroGramEntry {
    /// Tenths of a gram: the precision a typed value is stored and shown at.
    public static let stepsPerGram = 10.0

    /// `grams` rounded to the nearest tenth, half away from zero; non-finite becomes 0 and `-0` becomes
    /// `+0`, so neither can ever be displayed.
    public static func quantized(_ grams: Double) -> Double {
        guard grams.isFinite else { return 0 }
        let tenths = (grams * stepsPerGram).rounded(.toNearestOrAwayFromZero) / stepsPerGram
        guard tenths.isFinite, tenths != 0 else { return 0 }
        return tenths
    }
}
