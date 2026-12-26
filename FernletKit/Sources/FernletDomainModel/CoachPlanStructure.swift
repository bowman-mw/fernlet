// CoachPlanStructure.swift
// FernletDomainModel
//
// Version 2 of the coach plan format: what a coach's own app can say about an exercise that version 1
// can't carry (its superset and the switch inside it, its drop set, a backup, a block, a video, a
// description, a weight), which coach wrote it, and which version a plan has to travel as.
//
// Reading and writing are separate questions. Fernlet READS every version up to
// ``CoachPlan/newestReadableSchemaVersion`` and refuses a newer one. It WRITES the lowest version that
// carries the plan (``CoachPlan/lowestSchemaVersion``), so a plan without the new keys is byte for byte
// what it always was and every Fernlet already out there still opens it.

import Foundation

/// The exercise a coach names to do instead of the prescribed one, for that day, at the same sets and reps.
///
/// Names only: nothing here prescribes anything of its own. It has to be an exercise the person has or the
/// plan defines, like any other (``CoachPlan/prescribedExerciseNames``), and it meets the same avoid and
/// equipment check as the exercise it replaces (``CoachPlanSafetyCheck``).
public nonisolated struct CoachBackupExercise: Codable, Equatable, Sendable {
    /// The exercise's name.
    public var name: String
    /// The catalog entry it refers to, read before the name (``CoachPlan/resolvingCatalogIDs(in:)``).
    public var catalogID: String?

    /// Creates a backup.
    public init(name: String, catalogID: String? = nil) {
        self.name = name
        self.catalogID = catalogID
    }

    /// Reads `{ "name": …, "catalogID": … }`, or the name alone as text.
    public init(from decoder: Decoder) throws {
        if let name = try? decoder.singleValueContainer().decode(String.self) {
            self.init(name: name)
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
                  catalogID: try c.decodeIfPresent(String.self, forKey: .catalogID))
    }

    /// Wire JSON keys. FROZEN.
    private enum CodingKeys: String, CodingKey { case name, catalogID }
}

/// The weight a coach prescribes for an exercise: a number and the unit it was entered in
/// (`{ "value": 60, "unit": "kg" }`, 2026-12-25).
///
/// A coach chooses the unit per trainee, so the pair travels as entered and is NEVER converted or rounded:
/// 60 kg stays 60 kg on every screen and in the imported line. The unit is exactly `kg` or `lb`; the value
/// is above 0, at most ``maximumValue`` and has at most two decimals. Anything else is not a weight: the
/// exercise is read without one (``CoachExercise/init(from:)``), and the plan still opens.
public nonisolated struct CoachExerciseWeight: Codable, Equatable, Sendable {
    /// The heaviest weight read, in either unit.
    public static let maximumValue = 5_000.0

    /// The number, as entered.
    public let value: Double
    /// The unit it was entered in.
    public let unit: LoadUnit

    /// A weight, or nil when `value` is out of bounds (see the type's note).
    public init?(value: Double, unit: LoadUnit) {
        guard Self.isInBounds(value) else { return nil }
        self.value = value
        self.unit = unit
    }

    /// Reads `{ "value": 60, "unit": "kg" }`; throws on any other shape, unit or value.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let value = try c.decode(Double.self, forKey: .value)
        guard let unit = LoadUnit(rawValue: try c.decode(String.self, forKey: .unit)), Self.isInBounds(value) else {
            throw DecodingError.dataCorruptedError(forKey: .value, in: c, debugDescription: "Not a weight")
        }
        self.value = value
        self.unit = unit
    }

    /// Wire JSON keys. FROZEN.
    private enum CodingKeys: String, CodingKey { case value, unit }

    /// Finite, above 0, at most ``maximumValue``, at most two decimals.
    private static func isInBounds(_ value: Double) -> Bool {
        guard value.isFinite, value > 0, value <= maximumValue else { return false }
        let hundredths = value * 100
        return abs(hundredths - hundredths.rounded()) < 1e-6
    }

    /// The number exactly as entered, with a point and no grouping whatever the locale: "60", "62.5",
    /// "62.55". The imported line is read back by a parser, so it can't follow the person's language.
    public var valueText: String {
        let hundredths = Int((value * 100).rounded())
        let whole = hundredths / 100
        let part = hundredths % 100
        if part == 0 { return "\(whole)" }
        return part % 10 == 0 ? "\(whole).\(part / 10)" : "\(whole).\(part < 10 ? "0" : "")\(part)"
    }

    /// The weight as the imported line says it after the `@`: "60 kg", "135 lb".
    public var text: String { "\(valueText) \(unit.rawValue)" }
}

// MARK: - Versions

nonisolated extension CoachPlan {

    /// Every prescribed exercise, in the plan's days and then in its changes to planned workouts.
    var allExercises: [CoachExercise] {
        days.flatMap(\.sessions).flatMap(\.exercises) + edits.flatMap { $0.exercises ?? [] }
    }

    /// Whether any exercise says something only version 2 carries (``CoachExercise/isStructured``).
    public var carriesStructuredExercises: Bool { allExercises.contains(where: \.isStructured) }

    /// Whether the plan says anything only version 2 carries: a structured exercise, or which coach wrote it.
    public var needsStructuredVersion: Bool { coachID != nil || carriesStructuredExercises }

    /// The lowest schema version that carries this plan whole.
    public var lowestSchemaVersion: Int {
        needsStructuredVersion ? CoachPlan.structuredSchemaVersion : CoachPlan.baseSchemaVersion
    }

    /// This plan stamped with ``lowestSchemaVersion``, as it is written. A plan from a newer build than
    /// this one keeps its number: what else it holds isn't known here.
    public var atLowestSchemaVersion: CoachPlan {
        guard schemaVersion <= CoachPlan.newestReadableSchemaVersion else { return self }
        var plan = self
        plan.schemaVersion = lowestSchemaVersion
        return plan
    }
}

// MARK: - Catalog ids

nonisolated extension CoachPlan {

    /// This plan with every exercise and backup whose `catalogID` is one of `catalog`'s under that
    /// exercise's own name; every other keeps the name it was written with, and is matched by it as before.
    ///
    /// The id is read FIRST because the name is the author's words: a coach may call the Bench press "Sam's
    /// bench". Renaming, rather than keeping the two side by side, is what makes the exercise the person is
    /// shown, the one that is safety-checked and the one that runs the same one. The author's own name for it is
    /// kept in ``CoachExercise/coachName``, which screens draw. An id nobody here knows is
    /// ignored. A definition left with nothing to define goes too, so it isn't added as a new exercise.
    public func resolvingCatalogIDs(in catalog: [ExerciseTarget]) -> CoachPlan {
        guard allExercises.contains(where: { $0.catalogID != nil || $0.backup?.catalogID != nil }) else { return self }
        let known = Dictionary(catalog.map { (Self.normalizedName($0.id), $0.name) }, uniquingKeysWith: { first, _ in first })
        func named(_ id: String?, _ name: String) -> String {
            guard let id else { return name }
            return known[Self.normalizedName(WorkoutExerciseCatalog.storedName(for: id))] ?? name
        }
        let before = Set(prescribedExerciseNames.map(Self.normalizedName))
        var plan = mappingExercises { exercise in
            var copy = exercise
            copy.name = named(exercise.catalogID, exercise.name)
            if WorkoutExerciseCatalog.normalizedName(copy.name) != WorkoutExerciseCatalog.normalizedName(exercise.name) {
                copy.coachName = Self.oneLine(exercise.name)
            }
            if let backup = exercise.backup { copy.backup?.name = named(backup.catalogID, backup.name) }
            return copy
        }
        let unused = before.subtracting(plan.prescribedExerciseNames.map(Self.normalizedName))
        plan.newExercises = newExercises.filter { !unused.contains(Self.normalizedName($0.name)) }
        return plan
    }

    /// `name` on one line and within ``CoachPlanLimits/maxNameCharacters`` (R3: it is kept with the planned
    /// workout); nil when nothing is left.
    private static func oneLine(_ name: String) -> String? {
        let kept = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(CoachPlanLimits.maxNameCharacters))
        return kept.isEmpty ? nil : kept
    }

    /// This plan with `change` made to every prescribed exercise, in its days and its changes.
    func mappingExercises(_ change: (CoachExercise) -> CoachExercise) -> CoachPlan {
        var plan = self
        plan.days = days.map { day in
            var copy = day
            copy.sessions = day.sessions.map { session in
                var kept = session
                kept.exercises = session.exercises.map(change)
                return kept
            }
            return copy
        }
        plan.edits = edits.map { edit in
            var copy = edit
            copy.exercises = edit.exercises.map { $0.map(change) }
            return copy
        }
        return plan
    }
}
