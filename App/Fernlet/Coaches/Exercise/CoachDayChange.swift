import FernletDomainModel
import Foundation

/// The two things "Swap for today" does to one day's planned workout. Pure: nothing is saved here.
///
/// A planned workout holds its exercises as lines of text, so this does to the lines what ``CoachLinkPlanSettler`` does to a
/// plan before it is saved. An exercise is meant by the name Fernlet stores for it, on every line that starts with it.
nonisolated enum CoachDayChange {
    /// Whether `line` is one of the exercise stored as `name`.
    static func isLine(_ line: String, of name: String) -> Bool { line.hasPrefix("\(name) - ") }

    // MARK: Swapping

    /// `row` with `backup` in place of the exercise `name`, at its sets, reps, rests and cues. The weight was for the other
    /// movement, and so were the coach's name, video and words, which stay under the other's name. Nil when `name` isn't in it, or
    /// `backup` is in it already.
    static func swapped(_ row: PlannedWorkout, _ name: String, for backup: String) -> PlannedWorkout? {
        let lines = row.exerciseLines
        guard name != backup, lines.contains(where: { isLine($0, of: name) }), !lines.contains(where: { isLine($0, of: backup) }) else { return nil }
        var changed = with(lines.map { isLine($0, of: name) ? backup + withoutWeight(String($0.dropFirst(name.count))) : $0 }, in: row)
        // What the plan said first, also when a backup is swapped for its own.
        let original = changed.coach?.insteadOf.removeValue(forKey: name) ?? name
        if original != backup { changed.coach?.insteadOf[backup] = original }
        return changed
    }

    /// The rest of a line, after its exercise's name, without the weight. Only what stands before the first cue is read: a cue can say
    /// a number of its own.
    private static func withoutWeight(_ text: String) -> String {
        let cues = text.firstIndex(of: "(") ?? text.endIndex
        let plain = text[..<cues].replacing(#/\s*(?:@\s*\d{1,4}(?:[.,]\d{1,2})?(?:\s*(?:lbs?|kgs?|kilos?)\b)?|\b\d{1,4}(?:[.,]\d{1,2})?\s*(?:lbs?|kgs?|kilos?)\b)/#.ignoresCase(), with: "")
        return String(plain + text[cues...])
    }

    // MARK: Skipping

    /// `row` without the exercise `name`, its supersets mended; nil when `name` isn't in it. It can come back with nothing left to do.
    static func skipped(_ row: PlannedWorkout, _ name: String) -> PlannedWorkout? {
        let lines = row.exerciseLines, groups = supersets(in: lines)
        let stays = lines.indices.filter { !isLine(lines[$0], of: name) }
        guard stays.count < lines.count else { return nil }
        var changed = with(regrouped(stays, of: lines, groups: groups), in: row)
        changed.coach?.insteadOf[name] = nil
        return changed
    }

    /// `row` with other lines, and the muscles that follow from them.
    private static func with(_ lines: [String], in row: PlannedWorkout) -> PlannedWorkout {
        var changed = row
        changed.exercises = lines.joined(separator: "\n")
        let targets = lines.compactMap { PlannedWorkoutRun.parsedLine($0).flatMap { WorkoutExerciseCatalog.exercise(named: $0.name) } }
        changed.muscleGroups = targets.reduce(into: []) { $0.formUnion($1.primaryMuscles) }
        return changed
    }

    /// Which superset each line is in: neighbours with the same letter are one, up to ``WorkoutSupersets/maximumMembers``.
    private static func supersets(in lines: [String]) -> [Int?] {
        var groups: [Int?] = [], before: String?, number = 0, members = 0
        for line in lines {
            let label = WorkoutSupersets.label(inLine: line)
            if label != nil, label != before || members == WorkoutSupersets.maximumMembers { (number, members) = (number + 1, 0) }
            if label != nil { members += 1 }
            groups.append(label == nil ? nil : number)
            before = label
        }
        return groups
    }

    /// The lines at `stays`. The rest after a round is the first member's, so whoever is first now takes it; one left alone is an
    /// ordinary exercise; and two supersets that became neighbours under one letter stay two. A line none of that is about keeps every letter.
    private static func regrouped(_ stays: [Int], of lines: [String], groups: [Int?]) -> [String] {
        var usedLabels = Set(lines.compactMap(WorkoutSupersets.label(inLine:)))
        var labels: [Int: String] = [:], result: [String] = []
        for (place, position) in stays.enumerated() {
            let line = lines[position]
            guard let group = groups[position], let own = WorkoutSupersets.label(inLine: line) else {
                result.append(line)
                continue
            }
            var rest = WorkoutPacingCue.restSeconds(inLine: line)
            if place == 0 || groups[stays[place - 1]] != group, let first = groups.firstIndex(of: group) {
                rest = WorkoutPacingCue.restSeconds(inLine: lines[first]) ?? rest
                if result.last.flatMap(WorkoutSupersets.label(inLine:)) == own, let free = WorkoutSupersets.labels.first(where: { !usedLabels.contains($0) }) {
                    usedLabels.insert(free)
                    labels[group] = free
                }
            }
            let isAlone = stays.count { groups[$0] == group } == 1
            result.append(rewritten(line, rest: rest, label: isAlone ? nil : labels[group] ?? own))
        }
        return result
    }

    /// `line` with this rest and this superset, and no switch once it is in none.
    private static func rewritten(_ line: String, rest: Int?, label: String?) -> String {
        guard rest != WorkoutPacingCue.restSeconds(inLine: line) || label != WorkoutSupersets.label(inLine: line) else { return line }
        var text = WorkoutPacingCue.removingCues(WorkoutSupersets.removingCue(line))
        if let rest, rest != WorkoutPacingCue.restSeconds(inLine: text) { text += WorkoutPacingCue.rest(rest) }
        guard let label else { return text }
        return text + (WorkoutPacingCue.switchSeconds(inLine: line).map(WorkoutPacingCue.change) ?? "") + WorkoutSupersets.cue(label)
    }
}
