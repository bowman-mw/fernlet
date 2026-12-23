// CoachPlanExerciseMatcher.swift
// FernletDomainModel
//
// Which of the person's exercises a pasted plan means (2026-12-18). An assistant writes "Barbell bench
// press" where Fernlet's list says "Bench press"; taken literally that is an unknown exercise, which
// either blocked the plan or, defined, joined the list as a second bench press with no history and no
// animation. This reads the name by its words instead, and is careful in one direction: it answers with
// a catalog exercise only when the words leave no other reading, and otherwise offers the close ones for
// the person to pick from. An exercise the author marks new is left alone.
//
// Everything matched here is FROZEN English (the localization wall): catalog names are frozen tokens,
// and the aliases below are matching inputs, never display text.

import Foundation

/// What a name in a pasted plan turned out to be.
public nonisolated enum CoachPlanExerciseMatch: Equatable, Sendable {
    /// Already the exact name of an exercise the person has.
    case known
    /// Another name for this one of the person's exercises, with no other reading.
    case same(as: String)
    /// Not one they have, and the plan defines it: it joins their list as a new exercise.
    case new
    /// Not one they have and not defined. The closest of theirs, best first; may be empty.
    case unsure(candidates: [String])
}

/// Matches the exercise names in a pasted plan to the person's own list, by their words.
///
/// Pure and deterministic: built once over a catalog, then asked per name. Both the paste review and
/// Fernlet Coach can use it, which is why it lives in the domain and takes the catalog as a value.
public nonisolated struct CoachPlanExerciseMatcher: Sendable {

    /// One catalog exercise, with every way its name can be written reduced to comparison words.
    private struct Entry: Sendable {
        let target: ExerciseTarget
        let spellings: [[String]]
    }

    /// The most exercises offered for a name that could be several.
    public static let maxCandidates = 5

    private let entries: [Entry]
    private let exactNames: Set<String>

    /// - Parameter catalog: the person's whole list, bundled and their own.
    public init(catalog: [ExerciseTarget]) {
        entries = catalog.map { target in
            let others = (WorkoutExerciseCatalog.searchAliases[target.name] ?? [])
                + (Self.planAliases[target.name] ?? [])
            return Entry(target: target, spellings: ([target.name] + others).map(Self.words))
        }
        exactNames = Set(catalog.map { CoachPlan.normalizedName($0.name) })
    }

    /// The person's exercise called exactly `name`, whatever its case, or by a name a screen drew it by.
    func target(named name: String) -> ExerciseTarget? {
        exactTarget(named: name) ?? drawnTarget(named: name)
    }

    private func exactTarget(named name: String) -> ExerciseTarget? {
        let key = CoachPlan.normalizedName(name)
        return entries.first { CoachPlan.normalizedName($0.target.name) == key }?.target
    }

    /// The bundled exercise `name` is a drawn or former name of, or nil.
    private func drawnTarget(named name: String) -> ExerciseTarget? {
        let stored = WorkoutExerciseCatalog.storedName(for: name)
        return stored == name ? nil : exactTarget(named: stored)
    }

    // MARK: - Matching

    /// What `name` means, given the plan's own definition of it when it has one.
    public func match(_ name: String, definition: CoachExerciseDefinition? = nil) -> CoachPlanExerciseMatch {
        if exactNames.contains(CoachPlan.normalizedName(name)) { return .known }
        // Before "new": a name Fernlet drew for an exercise the person has is that exercise.
        if let drawn = drawnTarget(named: name) { return .same(as: drawn.name) }
        let defined = definition.flatMap { try? $0.resolved().get() }
        if definition?.isNew == true, defined != nil { return .new }
        let query = Self.words(name)
        let found = certainTargets(query, defined: defined)
        if found.count == 1, let only = found.first, agrees(only, query: query, defined: defined) {
            return .same(as: only.name)
        }
        return defined == nil ? .unsure(candidates: candidates(for: query)) : .new
    }

    /// The exercises whose words are exactly the query's: as written, or with the tool named on one side
    /// only ("Barbell bench press" for a Bench press, which is a barbell lift). A plan's own definition
    /// can supply the tool the name leaves out.
    private func certainTargets(_ query: [String], defined: ExerciseTarget?) -> [ExerciseTarget] {
        guard !query.isEmpty else { return [] }
        let asWritten = entries.filter { $0.spellings.contains(query) }.map(\.target)
        guard asWritten.isEmpty else { return asWritten }
        let withoutTool = entries.filter { entry in
            let tools = Self.toolWords(of: entry.target)
            let bare = query.filter { !tools.contains($0) }
            return bare.count < query.count && !bare.isEmpty && entry.spellings.contains(bare)
        }.map(\.target)
        guard withoutTool.isEmpty, let defined else { return withoutTool }
        let completed = Self.toolWords(of: defined).map { (query + [$0]).sorted() }
        return entries.filter { entry in completed.contains { entry.spellings.contains($0) } }.map(\.target)
    }

    /// Whether the plan's definition describes the same lift: it works one of the same main muscles, and
    /// uses a tool the exercise works with, or the name itself says one. With no definition there is
    /// nothing to disagree.
    private func agrees(_ target: ExerciseTarget, query: [String], defined: ExerciseTarget?) -> Bool {
        guard let defined else { return true }
        let tools = Self.toolWords(of: target)
        let sameTool = !tools.isDisjoint(with: Self.toolWords(of: defined)) || !tools.isDisjoint(with: query)
        return sameTool && !target.primaryMuscles.isDisjoint(with: defined.primaryMuscles)
    }

    /// The closest exercises to `query`, best first: they share a word that names the movement, not only
    /// the tool, and ties keep the catalog's order.
    private func candidates(for query: [String]) -> [String] {
        let asked = Set(query)
        let movement = asked.subtracting(Self.allToolWords)
        guard !movement.isEmpty else { return [] }
        let scored = entries.compactMap { entry -> (name: String, score: Double)? in
            let best = entry.spellings.map { spelling -> Double in
                let words = Set(spelling)
                guard !words.isDisjoint(with: movement) else { return 0 }
                return Double(words.intersection(asked).count) / Double(words.union(asked).count)
            }.max() ?? 0
            return best >= Self.closeEnough ? (entry.target.name, best) : nil
        }
        return scored.enumerated()
            .sorted { $0.element.score == $1.element.score ? $0.offset < $1.offset : $0.element.score > $1.element.score }
            .prefix(Self.maxCandidates)
            .map(\.element.name)
    }

    /// The least share of words in common for an exercise to be worth offering.
    private static let closeEnough = 0.3

    // MARK: - Words

    /// `name` as sorted comparison words: lowercased, unhyphenated, singular, with gym shorthand spelled
    /// out and words that name no difference dropped. Sorted, so "Dumbbell incline press" is the Incline
    /// dumbbell press.
    static func words(_ name: String) -> [String] {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacing(/['’]/, with: "")
        let split = folded.split { !$0.isLetter && !$0.isNumber }.map { singular(String($0)) }
        var line = " " + split.flatMap { shorthand[$0] ?? [$0] }.joined(separator: " ") + " "
        for (apart, joined) in joinedWords {
            line = line.replacingOccurrences(of: " \(apart) ", with: " \(joined) ")
        }
        let spelled = line.split(separator: " ").map(String.init)
        let kept = spelled.filter { !fillers.contains($0) }
        return (kept.isEmpty ? spelled : kept).sorted()
    }

    /// `word` without its plural ending, where dropping it is safe.
    private static func singular(_ word: String) -> String {
        if let irregular = irregularPlurals[word] { return irregular }
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss"), !alwaysPlural.contains(word) else { return word }
        if word.hasSuffix("sses") || word.hasSuffix("ches") || word.hasSuffix("shes") { return String(word.dropLast(2)) }
        return String(word.dropLast())
    }

    private static let irregularPlurals = ["flyes": "fly", "flies": "fly", "flye": "fly", "calves": "calf", "ups": "up"]
    private static let alwaysPlural: Set<String> = ["triceps", "biceps", "abs", "quads", "lats", "glutes"]

    /// Gym shorthand and common slips, spelled out.
    private static let shorthand: [String: [String]] = [
        "db": ["dumbbell"], "dumbell": ["dumbbell"], "dumbel": ["dumbbell"], "bb": ["barbell"], "barbel": ["barbell"],
        "kb": ["kettlebell"], "bw": ["bodyweight"], "tricep": ["triceps"], "bicep": ["biceps"],
        "rdl": ["romanian", "deadlift"], "ohp": ["overhead", "press"], "pullup": ["pull", "up"],
        "chinup": ["chin", "up"], "pushup": ["push", "up"], "situp": ["sit", "up"], "stepup": ["step", "up"],
        "extention": ["extension"], "lunging": ["lunge"], "one": ["single"],
    ]

    /// Words written apart as often as together, in the catalog's way of writing them.
    private static let joinedWords: [(apart: String, joined: String)] = [
        ("pull down", "pulldown"), ("push down", "pushdown"), ("skull crusher", "skullcrusher"), ("dead lift", "deadlift"),
        ("kick back", "kickback"), ("pull over", "pullover"), ("cross over", "crossover"), ("body weight", "bodyweight"),
        ("kettle bell", "kettlebell"), ("dumb bell", "dumbbell"), ("wood chop", "woodchopper"), ("wood chopper", "woodchopper"),
        ("woodchop", "woodchopper"), ("stair master", "stairmaster"),
    ]

    /// Words that don't change which lift is meant.
    private static let fillers: Set<String> = [
        "conventional", "standard", "regular", "traditional", "classic", "basic", "flat", "the", "a", "an", "with",
        "on", "using", "and", "or", "of", "exercise",
    ]

    private static func toolWords(of target: ExerciseTarget) -> Set<String> {
        Set(([target.equipment] + target.alternativeEquipment).compactMap { toolWord[$0] })
    }

    private static let toolWord: [Equipment: String] = [
        .barbell: "barbell", .dumbbell: "dumbbell", .machine: "machine", .cable: "cable", .bodyweight: "bodyweight",
        .kettlebell: "kettlebell", .band: "band",
    ]
    private static let allToolWords = Set(toolWord.values)
}
