// ExchangeWorkoutLine.swift
// FernletExchange
//
// A shared workout's lines are plain text, and a weight written in one ("Squat - 5 x 5 @ 225 lb") used
// to become the friend's own weight when they ran it (found 2026-12-12). Every shared line goes through
// here on the way out and again on the way in, because builds before this one still send the weight.

import FernletDomainModel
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

    /// The most of one line that is read. The lines come from other people, and the patterns below take
    /// time with the square of a line's length.
    public static let maximumCharacters = 300

    /// A weight that says it is one: "@ 185 lb", "@185", "185 lb", "62,5 kg", "135-155 lb", "1,050 lb".
    private static var weight: some RegexComponent {
        #/@\s*(?:\d{1,4}(?:[.,]\d{1,2})?)(?:[-–]\d{1,4}(?:[.,]\d{1,2})?)?(?:\s*(?:lbs?|pounds?|libras?|kgs?|kilos?|kilogram(?:me)?s?|kilogramos?)\b)?(?![.,:]?\d|\s*(?:%|rpe|rir))|\b(?:\d{1,3},\d{3}|\d{1,4}(?:[.,]\d{1,2})?)(?:[-–]\d{1,4}(?:[.,]\d{1,2})?)?\s*-?(?:lbs?|pounds?|libras?|kgs?|kilos?|kilogram(?:me)?s?|kilogramos?)\b/#
            .ignoresCase()
    }

    /// A weight in gym shorthand: "225#", "at 225". A rate or a share of a maximum ("at 150 bpm", "at 75%") stays.
    private static var shorthand: some RegexComponent {
        #/\b\d{2,4}(?:[.,]\d{1,2})?\s?#(?!\w)|\bat\s+\d{2,4}(?:[.,]\d{1,2})?\b(?!\s*%|[.,:]\d|\s*(?:bpm|watts?|w|km|kmh|mph|mi|k?cals?|rpm|spm|m|s|secs?|mins?|rpe|rir)\b)/#
            .ignoresCase()
    }

    /// A bare number straight before the sets and reps ("Squat 225 5x5"), or first of three ("225 x 5 x 3").
    private static var bareBeforeSets: some RegexComponent {
        #/\s\d{2,4}(?:[.,]\d{1,2})?(?:\s+(?=\d{1,2}\s*[x×]\s*\d)|\s*[x×]\s*(?=\d{1,3}\s*[x×]\s*\d))/#.ignoresCase()
    }

    /// "185x5": a number too big to be sets, so a weight, or a distance or count in ``countedWords``' work.
    private static var bareTimesReps: some RegexComponent {
        #/\b\d{3,4}\s*[x×]\s*(?=\d)/#.ignoresCase()
    }

    /// Work whose "400 x 4" is a distance or a count, not a weight.
    private static let countedWords: Set<String> = [
        "run", "running", "sprint", "sprints", "stride", "strides", "jog", "swim", "swimming", "bike", "ski", "rope",
        "jump", "jumps", "unders", "carrera", "carreras", "correr", "nadar", "nado", "comba", "cuerda", "saltos",
    ]

    /// What a line must hold for a weight that says it is one, or the list of what was done.
    private static let hints = ["@", "did", "lb", "pound", "libra", "kg", "kilo", "#", "at "]

    /// `line` with its weights, and the punctuation that only held them, taken out.
    public static func withoutWeights(_ written: String) -> String {
        let line = withoutBareWeights(String(written.prefix(maximumCharacters)))
        // Every save reads the Messages list's lines through here, so the many with no weight skip the patterns.
        let lowered = line.lowercased()
        guard hints.contains(where: { lowered.contains($0) }) else { return line }
        let weight = weight, doneSets = doneSets, shorthand = shorthand
        guard line.contains(weight) || line.contains(doneSets) || line.contains(shorthand) else { return line }
        return line
            .replacing(doneSets, with: " ")
            .replacing(weight, with: " ")
            .replacing(shorthand, with: " ")
            .replacing(#/\(\s*[,;:@-]*\s*\)/#, with: " ")
            .replacing(#/\s+([,;)])/#, with: { String($0.output.1) })
            .replacing(#/\s{2,}/#, with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t@,;:-–—"))
    }

    /// `line` without a weight that has no unit. An exercise whose own name holds the number keeps it.
    private static func withoutBareWeights(_ line: String) -> String {
        let beforeSets = bareBeforeSets, timesReps = bareTimesReps
        if let match = line.firstMatch(of: beforeSets) {
            let name = line[..<match.range.upperBound].trimmingCharacters(in: CharacterSet(charactersIn: " \t,:-–—"))
            guard WorkoutExerciseCatalog.exercise(named: name) == nil else { return line }
            return line.replacingCharacters(in: match.range, with: " ")
        }
        guard let match = line.firstMatch(of: timesReps) else { return line }
        let words = line[..<match.range.lowerBound].lowercased().split { !$0.isLetter }.map(String.init)
        guard !words.isEmpty, countedWords.isDisjoint(with: words), !["row", "rowing", "remo"].contains(words[0]) else { return line }
        return line.replacingCharacters(in: match.range, with: "")
    }
}
