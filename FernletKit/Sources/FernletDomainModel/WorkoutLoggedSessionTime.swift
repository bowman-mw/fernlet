// WorkoutLoggedSessionTime.swift
// FernletDomainModel
//
// The time a LOGGED session's own lines add up to, by the arithmetic the plan card's "~45 min" uses
// (``WorkoutSessionTime``): for a row saved with no minutes, so the exercise score can tell a full
// session from a few sets (owner's pick 2026-12-01, "an estimate that can only confirm a full
// session"). It is working time only and reads low on purpose. Never stored and never drawn.

import Foundation

extension WorkoutSessionTime {
    /// The most lines one estimate reads (a row's text arrives from synced storage).
    public static let maximumEstimatedLines = 64
    /// The most sets one line counts, the cap a set-by-set record keeps.
    public static let maximumEstimatedSets = 20

    /// The minutes a logged workout's own lines add up to, or nil when no line can be read.
    ///
    /// Each line with sets counts 45 seconds a set (a hold counts its own seconds and the lead-in)
    /// and `goal`'s rest between its sets; a line that names its minutes ("Rowing machine - 20 min")
    /// counts those; one minute is added for each change of exercise. A line with neither counts
    /// nothing, and so does everything a line does not say: setting up, warming up, waiting for a
    /// rack. The estimate is therefore a floor, which is what lets it confirm a full session and
    /// never call a real one short.
    ///
    /// The rest is the one an accessory takes (``WorkoutRestGuidance``): a logged line does not say
    /// which lift was the session's main one, and the shorter rest keeps the estimate a floor.
    public static func estimatedMinutes(ofLogged workout: Workout, goal: GoalType) -> Double? {
        var seconds = 0
        var exercises = 0
        for line in workout.exerciseLines.prefix(maximumEstimatedLines) {
            let lineSeconds = estimatedSeconds(ofLoggedLine: line, goal: goal)
            guard lineSeconds > 0 else { continue }
            seconds += lineSeconds
            exercises += 1
        }
        guard seconds > 0 else { return nil }
        seconds += max(0, exercises - 1) * changeoverSeconds
        return Double(seconds) / 60
    }

    /// Seconds one logged line adds up to: its named minutes, else its sets with the rest between
    /// them, else zero.
    static func estimatedSeconds(ofLoggedLine line: String, goal: GoalType) -> Int {
        if let minutes = WorkoutProgram.descriptorMinutes(in: line) { return minutes * 60 }
        guard let reading = setsReading(ofLoggedLine: line) else { return 0 }
        let sets = min(max(reading.sets, 1), maximumEstimatedSets)
        let perSet = reading.holdSeconds.map { $0 + holdLeadInSeconds } ?? workSecondsPerSet
        let rest = WorkoutRestGuidance.restSeconds(forExerciseNamed: reading.name, role: .accessory, goal: goal)
        return sets * perSet + (sets - 1) * rest
    }

    /// A logged line's exercise name, the sets done and, for a hold, its seconds.
    ///
    /// Reads `3 x 8`, `3x8` and `3 × 8` (a hold when "s" follows: "2 x 30 s"), and the hand-typed
    /// "Bench press 3 sets". The sets are the "(did 8, 8, 6)" entries when the line has them (what
    /// happened, one entry per set), else the number before the "x" or before "sets".
    static func setsReading(ofLoggedLine line: String) -> (name: String, sets: Int, holdSeconds: Int?)? {
        let separators = CharacterSet(charactersIn: " -–—:,\t")
        if let match = line.firstMatch(of: /(\d{1,2})\s*[xX×]\s*(\d{1,3})/), let planned = Int(match.output.1) {
            let name = String(line[..<match.range.lowerBound]).trimmingCharacters(in: separators)
            let isHold = line[match.range.upperBound...].prefixMatch(of: /\s*(?:seconds|secs|sec|s)\b/) != nil
            let done = line.firstMatch(of: /\(did ([^)]*)\)/).map { $0.output.1.split(separator: ",").count }
            return (name, done ?? planned, isHold ? Int(match.output.2) : nil)
        }
        if let match = line.firstMatch(of: /(\d{1,2})\s*sets\b/), let sets = Int(match.output.1) {
            return (String(line[..<match.range.lowerBound]).trimmingCharacters(in: separators), sets, nil)
        }
        return nil
    }
}
