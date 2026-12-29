//
//  FinishedWorkoutShare.swift
//  Fernlet
//
//  What sharing a finished workout sends (owner's picks, 2026-12-12): its name, its exercises, and the
//  sets and reps the person was going for. The weights they lifted go only when they turn "Include your
//  weights" on. Notes, effort, calories, heart rate and the date are never read here, so they can't go.
//

import Foundation
import FernletDomainModel
import FernletExchange

/// A finished workout, read into the lines a share sends.
struct FinishedWorkoutShare: Equatable {

    /// One line of the workout, as the sheet lists it and the share sends it.
    struct Line: Identifiable, Equatable {
        /// Its place in the workout.
        let id: Int
        /// What is sent: "Bench press - 3 x 8". Never holds a weight.
        let text: String
        /// The exercise's name; the whole line for one Fernlet can't split.
        let name: String
        /// "3 × 8" or "3 × 30 s"; nil for a line with no sets.
        let setsAndReps: String?
        /// The working weight and its unit, when the log has one.
        let weight: Double?
        /// The weight's unit; nil without a weight.
        let unit: LoadUnit?
        /// Whether Fernlet reads it as an exercise. A line the person wrote their own way stays out
        /// unless they tick it.
        let isReadable: Bool
        /// Whether every word of it is Fernlet's or an exercise the person saved: what may go without
        /// the person seeing it first, as in the Messages list.
        var isKnown = false

        /// The name a person reads, on the sheet and in the shared text: a timed line as Move draws it, an
        /// exercise by its drawn name. ``text``, which a Fernlet reads back, keeps the stored one.
        var drawnName: String {
            setsAndReps == nil ? WorkoutMeasurementEntry.drawnLine(text) : ExerciseHowToCatalog.displayName(for: name)
        }

        /// "185 lb", or nil without a weight.
        var weightText: String? {
            guard let weight, let unit else { return nil }
            return "\(WorkoutLoadEngine.weightText(weight)) \(unit.rawValue)"
        }
    }

    /// The shared item's id: the workout's own, so sharing it twice is the same item.
    let id: UUID
    /// The workout's stored name.
    let name: String
    /// Whether it is an activity rather than strength training.
    let isActivity: Bool
    /// Its lines, in order.
    let lines: [Line]

    /// The share for `workout`, or nil when it has none: an Apple Health import, or a workout without
    /// one exercise in sets and reps (a run, a swim, a row).
    init?(_ workout: Workout) {
        guard !workout.isHealthImported else { return nil }
        let lines = Self.lines(of: workout)
        // Sets and reps in words of the person's own still make it a workout to share, with nothing ticked.
        guard lines.contains(where: { $0.setsAndReps != nil })
                || (!lines.isEmpty && workout.exerciseLines.contains { PlannedWorkoutRun.parsedLine($0) != nil }) else { return nil }
        id = workout.id
        name = workout.name
        isActivity = workout.mode == .activity
        self.lines = lines
    }

    /// The readable lines' ids: what is sent until the person ticks another.
    var readableIDs: Set<Int> { Set(lines.filter(\.isReadable).map(\.id)) }

    /// What the Messages list sends, where the lines aren't shown: only ones with no words of the
    /// person's own, which could say how a knee felt.
    var knownIDs: Set<Int> { Set(lines.filter { $0.isReadable && $0.isKnown }.map(\.id)) }

    /// Whether any line that would go has a weight.
    func hasWeights(including ids: Set<Int>) -> Bool {
        lines.contains { ids.contains($0.id) && $0.weight != nil }
    }

    /// The packet for the lines in `ids`, with the weights only when `includesWeights` is true.
    func packet(including ids: Set<Int>, includesWeights: Bool) throws -> WorkoutPlanExchangePacket {
        let sent = lines.filter { ids.contains($0.id) }
        guard !sent.isEmpty else { throw ExchangePacketError.invalidPayload }
        let plan = ExchangeWorkoutPlanBuilder.finishedPlan(id: id, name: name, isActivity: isActivity,
                                                           lines: sent.map(\.text))
        guard includesWeights else { return try WorkoutPlanExchangePacket(plan: plan) }
        let weights = sent.enumerated().compactMap { index, line -> ExchangeWorkoutWeight? in
            guard let weight = line.weight, let unit = line.unit else { return nil }
            return ExchangeWorkoutWeight(line: index, weight: weight, unit: unit)
        }
        return try WorkoutPlanExchangePacket(plan: plan, weights: weights)
    }

    /// Readable text for someone without Fernlet: the name, then a line per exercise.
    func text(named displayedName: String, including ids: Set<Int>, includesWeights: Bool) -> String {
        let rows = lines.filter { ids.contains($0.id) }.map { line -> String in
            guard let setsAndReps = line.setsAndReps else { return line.drawnName }
            guard includesWeights, let weightText = line.weightText else { return "\(line.drawnName): \(setsAndReps)" }
            return "\(line.drawnName): \(setsAndReps) · \(weightText)"
        }
        return ([displayedName] + rows).joined(separator: "\n")
    }

    // MARK: Reading the workout

    /// The workout's lines, warm-up sets left out, at most as many as a friend's run can walk.
    private static func lines(of workout: Workout) -> [Line] {
        var results = (workout.exerciseResults ?? []).filter { $0.calibration != .ramp }
        var lines: [Line] = []
        for written in workout.exerciseLines where !WorkoutWarmUpSets.isRampLine(written) {
            guard lines.count < WorkoutPlanRun.maximumLines else { break }
            guard let line = line(written, at: lines.count, results: &results) else { continue }
            lines.append(line)
        }
        return lines
    }

    /// One written line, or nil when nothing is left of it without its weight. A lift's working weight
    /// comes from its structured record when it has one, else from the line. Sets and reps are the ones
    /// written: for a guided lift that is the goal, with what was done kept apart from it.
    private static func line(_ written: String, at id: Int, results: inout [ExerciseResult]) -> Line? {
        if WorkoutTimedSessions.classify(written) != nil {
            let text = withoutEffort(ExchangeWorkoutLine.withoutWeights(written))
            guard !text.isEmpty else { return nil }
            let isPlain = isPlainTimedLine(text)
            return Line(id: id, text: text, name: text, setsAndReps: nil, weight: nil, unit: nil,
                        isReadable: isPlain, isKnown: isPlain)
        }
        guard let parsed = PlannedWorkoutRun.parsedLine(written), let read = exerciseName(parsed, in: written) else {
            let text = withoutEffort(ExchangeWorkoutLine.withoutWeights(written))
            guard !text.isEmpty else { return nil }
            return Line(id: id, text: text, name: text, setsAndReps: nil, weight: nil, unit: nil, isReadable: false)
        }
        let name = WorkoutExerciseCatalog.storedName(for: read)
        var weight = parsed.weight
        var unit = parsed.unit
        let key = WorkoutExerciseCatalog.normalizedName(parsed.name)
        if let index = results.firstIndex(where: { WorkoutExerciseCatalog.normalizedName($0.name) == key }) {
            let result = results.remove(at: index)
            // The line's own weight first: the same lift can be logged twice, and only one have a record.
            if weight == nil {
                weight = result.selectedWeight
                unit = result.unitToken.flatMap(LoadUnit.init(rawValue:))
            }
        }
        let isSendable = weight.map { $0.isFinite && $0 > 0 && $0 <= ExerciseResult.maxWeight } ?? false
        // A weight written without a unit is the unit the person's other lifts default to.
        let shownUnit = unit ?? WorkoutLoadContextBuilder.defaultUnit(for: .current)
        return Line(id: id, text: "\(name) - \(parsed.sets) x \(parsed.reps)", name: name,
                    setsAndReps: "\(parsed.sets) × \(parsed.reps)", weight: isSendable ? weight : nil,
                    unit: isSendable ? shownUnit : nil, isReadable: true,
                    isKnown: WorkoutExerciseCatalog.exercise(named: name) != nil)
    }

    /// The exercise's name, or nil when the line isn't one exercise with a plain name: two exercises in
    /// one line, a weight that could be read as sets ("185x5"), or words that say more than a name
    /// ("Goblet squat (bad knee)"). Such a line is the person's own wording, out until they tick it.
    private static func exerciseName(_ parsed: WorkoutPlanRun.ParsedLine, in written: String) -> String? {
        let line = written.replacing(#/\([^)]*\)/#, with: " ")
        guard parsed.sets <= ExerciseResult.maxSets, line.matches(of: #/\d\s*[xX×]\s*\d/#).count <= 1,
              line.firstMatch(of: #/\d{3,}\s*[xX×]\s*\d|\d\s*[xX×]\s*\d+\s*[xX×]/#) == nil else { return nil }
        let name = withoutEffort(ExchangeWorkoutLine.withoutWeights(parsed.name))
        if WorkoutExerciseCatalog.exercise(named: name) != nil { return name }
        // "Squat 225 5x5": the number before the sets is a weight, never part of a name Fernlet doesn't know.
        let bare = name.replacing(#/\s+\d{2,4}(?:[.,]\d{1,2})?$/#, with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t@,;:-–—"))
        guard bare.wholeMatch(of: #/[\p{L}\p{M}'’ \/&\-]+/#) != nil, !bare.contains(complaint),
              bare.split(separator: " ").count <= maximumNameWords else { return nil }
        return bare
    }

    /// The longest name an exercise Fernlet doesn't know may have before it reads as a sentence.
    private static let maximumNameWords = 5

    /// Words about how a body feels. A second net under the plain-name rule, not the rule.
    private static let complaint =
        #/\b(?:sore|pain|hurt|injur|ache|aching|tight|tweak|rehab|physio|bad|dolor|duele|molest|lesi|lesion|tirante|mal[ao]?\b)/#.ignoresCase()

    /// Whether a timed line is only a kind of cardio or stretching and its minutes, as the planner writes
    /// it ("Easy walk - 20 min"). Calories, a heart rate or a remark after them makes it the person's own.
    private static func isPlainTimedLine(_ text: String) -> Bool {
        guard text.wholeMatch(of: timedShape) != nil else { return false }
        return text.lowercased().split { !$0.isLetter }.allSatisfy { timedWords.contains(String($0)) }
    }

    /// "label - 20 min", or "label - 8 × 1 min hard / 1 min easy".
    private static let timedShape =
        #/[\p{L} ,]+ [-–—] \d{1,3} ?[a-z]+|[\p{L} ,]+ [-–—] \d{1,2} ?[x×] ?\d{1,3} ?[a-z]+ [a-z]+ \/ \d{1,3} ?[a-z]+ [a-z]+/#.ignoresCase()

    /// Every word such a line may hold.
    private static let timedWords: Set<String> = [
        "easy", "steady", "gentle", "recovery", "hard", "fast", "slow", "cardio", "conditioning", "interval", "intervals",
        "walk", "walking", "run", "running", "jog", "jogging", "bike", "biking", "cycle", "cycling", "row", "rowing", "machine",
        "swim", "swimming", "elliptical", "stair", "stairs", "climber", "hike", "hiking", "treadmill", "indoor", "outdoor",
        "mobility", "flow", "stretch", "stretching", "seated", "min", "mins", "minute", "minutes", "s", "sec", "secs", "seconds", "x",
    ]

    /// An effort rating: "(RPE 8)", "@ RPE 8.5", "RPE 7-8", "RIR 2", "8 RPE".
    private static let effort =
        #/\(?\s*(?:@\s*)?\b(?:rpe|rir)\s*[:=]?\s*\d{1,2}(?:[.,]\d)?(?:\s*(?:[-–\/]|to|a)\s*\d{1,2}(?:[.,]\d)?)?\s*\)?|\(?\s*@?\s*\b\d{1,2}(?:[.,]\d)?(?:\s*[-–]\s*\d{1,2}(?:[.,]\d)?)?\s*(?:rpe|rir)\b\s*\)?/#.ignoresCase()

    /// A line without an effort rating ("(RPE 8)", "RIR 2"): how hard it felt never goes.
    static func withoutEffort(_ line: String) -> String {
        line.replacing(effort, with: " ")
            .replacing(#/\s{2,}/#, with: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t@,;:-–—"))
    }
}
