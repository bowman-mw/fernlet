import Foundation

extension MacroGramEntry {
    /// The grams `text` spells, rounded to a tenth, or `nil` when it is not a value `range` accepts.
    ///
    /// Rejects empty text, a leading minus (including "-0"), anything ``LocaleTolerantNumber``
    /// refuses ("3.4.5", "1e3", "inf", "12g", over-long input), and anything outside `range` after
    /// rounding. With `allowsDecimals` false only a whole number is accepted, so a whole-gram field
    /// never silently rounds "3.4" to 3.
    public static func parse(
        _ text: String,
        in range: ClosedRange<Double>,
        allowsDecimals: Bool = true,
        locale: Locale = .current
    ) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("-") else { return nil }
        let candidate = allowsDecimals
            ? LocaleTolerantNumber.double(from: trimmed, locale: locale)
            : LocaleTolerantNumber.int(from: trimmed, locale: locale).map(Double.init)
        guard let parsed = candidate else { return nil }
        let grams = quantized(parsed)
        guard range.contains(grams) else { return nil }
        return grams
    }

    /// `grams` as a field shows it: at most one decimal place in `locale`'s separator, no grouping,
    /// and no ".0" on a whole number ("3", "3.4", "3,4").
    public static func display(_ grams: Double, locale: Locale = .current) -> String {
        let style = FloatingPointFormatStyle<Double>(locale: locale)
            .precision(.fractionLength(0...1))
            .grouping(.never)
            .rounded(rule: .toNearestOrAwayFromZero)
        return quantized(grams).formatted(style)
    }
}
