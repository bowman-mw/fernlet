// CoachPlanLengthWords.swift
// FernletDomainWire
//
// The minutes and the distance a plan's own words give, which a plan's decode reads where a number was asked
// for. `CoachPlanActivityWords` in FernletDomainModel forwards here, and keeps reading which activity the
// words mean.
//
// Everything matched here is FROZEN English (the localization wall): the prompt Fernlet copies is
// English, so the plan that answers it is too.

import Foundation

/// Reads a length and a distance out of a plan's own words. Pure and deterministic.
public nonisolated enum CoachPlanLengthWords {

    /// The minutes `text` gives, only when it gives exactly one length and no repeats: "30 min easy" is
    /// 30 and "4 x 4 min" is nil, because a wrong total is worse than none. A range is its lower end.
    public static func minutes(in text: String) -> Int? {
        let found = text.matches(of: /(?:^|[^\d.:])(\d{1,3}(?:\.\d{1,2})?)(?:\s*(?:-|–|—|to)\s*\d{1,3})?[\s\-]*(hours|hour|hrs|hr|h|minutes|minute|mins|min)\b/.ignoresCase())
        guard found.count == 1, let match = found.first, !repeats(text), let value = Double(match.output.1) else { return nil }
        let minutes = match.output.2.lowercased().hasPrefix("h") ? value * 60 : value
        return bounded(minutes: Int(minutes.rounded()))
    }

    /// The miles `text` gives, under the same rule: exactly one distance, in miles or kilometres.
    public static func miles(in text: String) -> Double? {
        let found = text.matches(of: /(?:^|[^\d.])(\d{1,3}(?:\.\d{1,2})?)\s*-?\s*(miles|mile|mi|kilometers|kilometres|km|k)\b/.ignoresCase())
        guard found.count == 1, let match = found.first, !repeats(text), let value = Double(match.output.1) else { return nil }
        let miles = match.output.2.lowercased().hasPrefix("m") ? value : value * milesPerKilometer
        return bounded(miles: (miles * 100).rounded() / 100)
    }

    /// `minutes` when it is a length an activity can have (up to a day), else nil.
    public static func bounded(minutes: Int?) -> Int? {
        minutes.flatMap { (1...1_440).contains($0) ? $0 : nil }
    }

    /// `miles` when it is a distance an activity can have, else nil.
    public static func bounded(miles: Double?) -> Double? {
        miles.flatMap { $0 > 0 && $0 <= 500 ? $0 : nil }
    }

    /// `effort` on the 1 to 10 scale the plan sheet uses, else nil.
    public static func bounded(effort: Int?) -> Int? {
        effort.flatMap { (1...10).contains($0) ? $0 : nil }
    }

    private static let milesPerKilometer = 0.621371

    /// Whether the text prescribes rounds or intervals ("4 x 400 m", "6 rounds").
    private static func repeats(_ text: String) -> Bool {
        text.firstMatch(of: /\d\s*[x×]\s*\d|\b(?:rounds?|intervals?|repeats?|sets?)\b/.ignoresCase()) != nil
    }
}
