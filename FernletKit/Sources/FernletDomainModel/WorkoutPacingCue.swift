// WorkoutPacingCue.swift
// FernletDomainModel
//
// The rest a coach prescribes, and the switch between the lifts of a superset, as a plan's line keeps them.
//
// A planned workout stores text, one line per lift, so what a coach sends beside the sets and reps has to be
// said in the line or it is lost (it was, until 2026-12-24: the rest was read, checked and dropped). Like the
// superset and drop-set cues, these travel as FROZEN English in parentheses, "Bench press - 3 x 8 (rest 90 s)".
// A build that doesn't know them shows them as the plan's own words, the history parser drops them, and the
// runner reads them back here.

import Foundation

/// The text cues for a lift's rest and for the switch to the next lift of its superset.
public nonisolated enum WorkoutPacingCue {

    // MARK: - Writing

    /// " (rest 90 s)", the rest kept within ``CoachPlanLimits/restRange``. FROZEN.
    public static func rest(_ seconds: Int) -> String { " (rest \(bounded(rest: seconds)) s)" }

    /// " (switch 0 s)", the switch kept within ``WorkoutSupersets/switchRange``. FROZEN.
    public static func change(_ seconds: Int) -> String { " (switch \(bounded(change: seconds)) s)" }

    /// ``rest(_:)`` as a screen draws it, in the app's language.
    public static func displayedRest(_ seconds: Int) -> String {
        " " + String(localized: "workoutPacing.restCue", defaultValue: "(rest \(bounded(rest: seconds)) s)", bundle: .module,
                     comment: "After an exercise in a workout plan: how long to rest between its sets. The argument is seconds, 0 to 900; 's' is the seconds symbol.")
    }

    /// ``change(_:)`` as a screen draws it, in the app's language.
    public static func displayedChange(_ seconds: Int) -> String {
        " " + String(localized: "workoutPacing.switchCue", defaultValue: "(switch \(bounded(change: seconds)) s)", bundle: .module,
                     comment: "After an exercise done as a superset in a workout plan: how long to take to move to the superset's next exercise. The argument is seconds, 0 to 30; 's' is the seconds symbol.")
    }

    /// `seconds` within ``CoachPlanLimits/restRange``.
    static func bounded(rest seconds: Int) -> Int {
        min(CoachPlanLimits.restRange.upperBound, max(CoachPlanLimits.restRange.lowerBound, seconds))
    }

    /// `seconds` within ``WorkoutSupersets/switchRange``.
    static func bounded(change seconds: Int) -> Int {
        min(WorkoutSupersets.switchRange.upperBound, max(WorkoutSupersets.switchRange.lowerBound, seconds))
    }

    // MARK: - Reading

    /// The rest a plan's line asks for in its parentheses, or nil. The cue comes last, so it wins over a rest
    /// the coach also wrote in their own words ("(RPE 7, rest 2 min)").
    public static func restSeconds(inLine line: String) -> Int? {
        line.matches(of: /\(([^()]*)\)/).compactMap { restSeconds(inWords: String($0.output.1)) }.last
    }

    /// The rest `words` plainly ask for: a clause that says a rest with its unit and nothing else ("rest 2 min",
    /// "90 s rest", "rest 2-3 min between sets", whose lower end counts). Nil for anything looser.
    static func restSeconds(inWords words: String) -> Int? {
        let clauses = words.split(whereSeparator: { $0 == "," || $0 == ";" })
        for clause in clauses {
            let said = clause.trimmingCharacters(in: .whitespaces)
            guard said.wholeMatch(of: restClause) != nil, let seconds = CoachPlanLooseValues.seconds(in: said) else { continue }
            return bounded(rest: seconds)
        }
        return nil
    }

    /// The switch a plan's line gives in its cue, or nil.
    public static func switchSeconds(inLine line: String) -> Int? {
        line.firstMatch(of: changeCue).flatMap { Int($0.output.1) }.map(bounded(change:))
    }

    /// The switch `words` give when they are the cue's own, "switch 10 s"; nil for anything else.
    static func switchSeconds(inClause words: String) -> Int? {
        words.wholeMatch(of: /switch\s+(\d{1,3})\s*s/.ignoresCase()).flatMap { Int($0.output.1) }.map(bounded(change:))
    }

    /// `line` without the two cues. A rest in the coach's own words stays.
    public static func removingCues(_ line: String) -> String {
        line.replacing(/\s*\(\s*rest\s+\d{1,4}\s*s\s*\)/.ignoresCase(), with: "").replacing(changeCue, with: "")
    }

    // Computed: a `Regex` isn't `Sendable`, so it can't be a shared constant.

    private static var changeCue: Regex<(Substring, Substring)> {
        #/\s*\(\s*switch\s+(\d{1,3})\s*s\s*\)/#.ignoresCase()
    }

    private static var restClause: Regex<Substring> {
        #/(?:rest(?:\s+for|\s*:)?\s+(?:\d{1,2}:\d{2}|\d{1,4}(?:[.,]\d{1,2})?(?:\s*(?:-|–|—|to)\s*\d{1,4}(?:[.,]\d{1,2})?)?\s*(?:minutes?|mins?|m|seconds?|secs?|s))|\d{1,4}(?:[.,]\d{1,2})?\s*(?:minutes?|mins?|m|seconds?|secs?|s)\s+rest)(?:\s+between\s+sets)?/#
            .ignoresCase()
    }
}
