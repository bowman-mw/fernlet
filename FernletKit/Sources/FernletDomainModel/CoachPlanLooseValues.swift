// CoachPlanLooseValues.swift
// FernletDomainModel
//
// The small slips an assistant makes in a plan's JSON (2026-12-18): `"sets": "3-4"`, `"restSeconds":
// "90s"`, `"dayIndex": "Day 2"`, one muscle where a list was asked for. Each of those used to fail the
// WHOLE paste with a decoding path nobody can act on. They are read here instead, and only where the
// meaning is plain: a value of the wrong shape (an object where a number belongs) still fails, and the
// limits in `CoachPlanLimits` and the review screen's checks see the read value exactly as before.
//
// The words matched are FROZEN English (the localization wall): the copied prompt is English, so the
// plan that answers it is too.

import Foundation

/// Reads plain numbers and times out of the text an assistant wrote where a number was asked for.
///
/// Pure and deterministic. Where the text holds a range the LOWER end is used, so a misread can only
/// ask for less work, never more.
public nonisolated enum CoachPlanLooseValues {

    /// The first whole number in `text` ("3-4" is 3, "Day 2" is 2, "3.5" is 3), or nil when there is
    /// none, or it is too long to be a set, day or rest count.
    public static func wholeNumber(in text: String) -> Int? {
        guard let match = text.firstMatch(of: /\d+/), match.output.count <= 5 else { return nil }
        return Int(match.output)
    }

    /// Whether `text` names more than one number: a range or a list, whose own words are worth keeping.
    public static func isRange(_ text: String) -> Bool {
        text.matches(of: /\d+(?:[.,]\d+)?/).count > 1
    }

    /// The seconds `text` asks to rest: "90", "90s", "1:30", "2 min", "2-3 minutes", "1 min 30 sec".
    /// Nil when it names no time ("as needed").
    public static func seconds(in text: String) -> Int? {
        let lowered = text.lowercased()
        if let clock = lowered.firstMatch(of: /(\d{1,2}):(\d{2})\b/),
           let minutes = Int(clock.output.1), let seconds = Int(clock.output.2) {
            return minutes * 60 + seconds
        }
        let span = /(\d{1,4}(?:[.,]\d{1,2})?)(?:\s*(?:-|–|—|to)\s*\d{1,4}(?:[.,]\d{1,2})?)?\s*(minutes|minute|mins|min|m\b|seconds|second|secs|sec|s\b)?/
        guard let match = lowered.firstMatch(of: span),
              let value = Double(match.output.1.replacingOccurrences(of: ",", with: ".")) else { return nil }
        guard let unit = match.output.2, unit.hasPrefix("m") else { return Int(value.rounded()) }
        var total = value * 60
        if let extra = lowered[match.range.upperBound...].prefixMatch(of: /\s*(\d{1,2})\s*(?:seconds|secs|sec|s)\b/),
           let seconds = Double(extra.output.1) {
            total += seconds
        }
        return Int(total.rounded())
    }
}

extension KeyedDecodingContainer {

    /// A whole number an assistant wrote as a number or as text, with the text when it was text. Nil
    /// when the key is missing or null; throws when the value is neither, so a wrong shape still fails.
    nonisolated func looseInt(forKey key: Key) throws -> (value: Int?, text: String?)? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        if let number = try? decode(Int.self, forKey: key) { return (number, nil) }
        if let number = try? decode(Double.self, forKey: key), abs(number) < 100_000 { return (Int(number), nil) }
        let text = try decode(String.self, forKey: key)
        return (CoachPlanLooseValues.wholeNumber(in: text), text)
    }

    /// Seconds an assistant wrote as a number or as text ("90s", "2 min").
    nonisolated func looseSeconds(forKey key: Key) throws -> Int? {
        guard let found = try looseInt(forKey: key) else { return nil }
        guard let text = found.text else { return found.value }
        return CoachPlanLooseValues.seconds(in: text)
    }

    /// Minutes an assistant wrote as a number or as text ("45 min", "1 hour").
    nonisolated func looseMinutes(forKey key: Key) throws -> Int? {
        guard let found = try looseInt(forKey: key) else { return nil }
        guard let text = found.text else { return found.value }
        return CoachPlanActivityWords.minutes(in: text) ?? found.value
    }

    /// A decimal an assistant wrote as a number or as text ("3.1", "3 miles").
    nonisolated func looseDouble(forKey key: Key) throws -> Double? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        if let number = try? decode(Double.self, forKey: key) { return number }
        let text = try decode(String.self, forKey: key)
        return CoachPlanActivityWords.miles(in: text) ?? text.firstMatch(of: /\d+(?:\.\d+)?/).flatMap { Double($0.output) }
    }

    /// A yes or no an assistant wrote as a Boolean or as text. Nil when missing, null, or any other word.
    nonisolated func looseBool(forKey key: Key) throws -> Bool? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        if let flag = try? decode(Bool.self, forKey: key) { return flag }
        switch try decode(String.self, forKey: key).lowercased() {
        case "true", "yes": return true
        case "false", "no": return false
        default: return nil
        }
    }

    /// A list an assistant wrote as a list, or as one string of names with commas between them.
    nonisolated func looseStrings(forKey key: Key) throws -> [String]? {
        guard contains(key), try !decodeNil(forKey: key) else { return nil }
        if let text = try? decode(String.self, forKey: key) {
            return text.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return try decode([String].self, forKey: key)
    }
}
