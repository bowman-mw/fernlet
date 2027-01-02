// CoachPlanStructure.swift
// FernletDomainWire
//
// Version 2 of the coach plan format as stored: an exercise's backup and prescribed weight, and which version
// a plan has to travel as. Resolving catalogue ids stays in FernletDomainModel.

import FernletDomainCore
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
    package var allExercises: [CoachExercise] {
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
