// ExchangeWorkoutLine.swift
// FernletExchange
//
// A shared workout's lines are plain text, and a weight written in one ("Squat - 5 x 5 @ 225 lb") used
// to become the friend's own weight when they ran it (found 2026-12-12). Every shared line goes through
// here on the way out and again on the way in, because builds before this one still send the weight.

import Foundation

/// Reads a shared workout's text as lines, and takes the weights out of them.
public nonisolated enum ExchangeWorkoutLine {
    /// `text`'s lines, trimmed, without the empty ones.
    public static func lines(in text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// `text` with the weights taken out of every line. A line that was only a weight goes.
    public static func withoutWeights(inText text: String) -> String {
        lines(in: text).map { withoutWeights($0) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // Both patterns are computed: a `Regex` isn't `Sendable`, so it can't be a shared constant.

    /// The list of weights a logged line keeps in parentheses: "(did 8 @ 100, 8 @ 95)".
    private static var doneSets: some RegexComponent {
        #/\(\s*did\b[^)]*\)/#.ignoresCase()
    }

    /// A weight that says it is one: "@ 185 lb", "@185", "185 lb", "62,5 kg", "135-155 lb". A bare
    /// number stays, as `ExerciseLineParser` leaves it: it can be a rest, a distance or a pace.
    private static var weight: some RegexComponent {
        #/@\s*(?:\d{1,4}(?:[.,]\d{1,2})?)(?:[-–]\d{1,4}(?:[.,]\d{1,2})?)?(?:\s*(?:lbs?|pounds?|libras?|kgs?|kilos?|kilogram(?:me)?s?|kilogramos?)\b)?(?![.,:]?\d|\s*(?:%|rpe|rir))|\b\d{1,4}(?:[.,]\d{1,2})?(?:[-–]\d{1,4}(?:[.,]\d{1,2})?)?\s*-?(?:lbs?|pounds?|libras?|kgs?|kilos?|kilogram(?:me)?s?|kilogramos?)\b/#
            .ignoresCase()
    }

    /// What a line must hold for either pattern to match.
    private static let hints = ["@", "did", "lb", "pound", "libra", "kg", "kilo"]

    /// `line` with its weights, and the punctuation that only held them, taken out.
    public static func withoutWeights(_ line: String) -> String {
        // Every save reads the Messages list's lines through here, so the many with no weight skip the patterns.
        let lowered = line.lowercased()
        guard hints.contains(where: { lowered.contains($0) }) else { return line }
        let weight = weight, doneSets = doneSets
        guard line.contains(weight) || line.contains(doneSets) else { return line }
        return line
            .replacing(doneSets, with: " ")
            .replacing(weight, with: " ")
            .replacing(#/\(\s*[,;:@-]*\s*\)/#, with: " ")
            .replacing(#/\s+([,;)])/#, with: { String($0.output.1) })
            .replacing(#/\s{2,}/#, with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t@,;:-–—"))
    }
}
