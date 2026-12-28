// PlannedWorkoutCoach.swift
// FernletDomainModel
//
// What a planned workout remembers of the coach whose plan it came from (2026-12-24): which coach, and what
// they call its exercises. A plan's line keeps Fernlet's own name for an exercise, because that name is the
// key to its history, its animation and the safety check; the coach's name for it is kept here and only drawn.
// Since 2026-12-28 also what the exercise page shows of theirs: which video, their words, and their backup.

import Foundation

/// The coach a planned workout came from, and what they say about its exercises.
///
/// **The coach is a UUID, never a name.** Coaches rename themselves, so nothing stored may find one by what
/// they are called: ``id`` is the plan's ``CoachPlan/coachID``, and a screen that wants the coach's name looks
/// it up by that.
///
/// Everything about an exercise is kept by the name Fernlet stores for it, the one its line starts with.
///
/// Synced with its planned workout as one optional key. A build from before it ignores the key, draws
/// Fernlet's names, and drops it if it saves the day again. The keys after ``exerciseNames`` came on
/// 2026-12-28: each is written only when it says something, so a record without them has the bytes it always
/// had, and an entry that can't be read costs only itself. A video is here as an opaque id; the video itself
/// is never synced. The words are the coach's text about an exercise and hold no health data.
public nonisolated struct PlannedWorkoutCoach: Codable, Equatable, Sendable {
    /// The coach's stable id; nil when the plan gave none (a pasted plan).
    public var id: UUID?
    /// The coach's name for an exercise, by the name Fernlet stores for it. Only those that differ.
    public var exerciseNames: [String: String]
    /// The id of the coach's own video of an exercise. The video is on the phone, or not yet.
    public var videoIDs: [String: UUID]
    /// The coach's own words on how to do an exercise (``CoachExercise/description``), in the coach's language.
    public var words: [String: String]
    /// The stored name of the exercise the coach picked to do instead (``CoachExercise/backup``).
    public var backups: [String: String]
    /// What was swapped for one day: by the stored name of the exercise that is in the plan now, the stored
    /// name of the one it stands in for.
    public var insteadOf: [String: String]

    /// Creates a coach's record; nil when it would say nothing.
    public init?(id: UUID?, exerciseNames: [String: String] = [:], videoIDs: [String: UUID] = [:], words: [String: String] = [:],
                 backups: [String: String] = [:], insteadOf: [String: String] = [:]) {
        guard id != nil || !exerciseNames.isEmpty || !videoIDs.isEmpty || !words.isEmpty || !backups.isEmpty || !insteadOf.isEmpty else { return nil }
        self.id = id
        self.exerciseNames = exerciseNames
        self.videoIDs = Self.bounded(videoIDs)
        self.words = Self.bounded(words).mapValues { String($0.prefix(CoachPlanLimits.maxTextCharacters)) }
        self.backups = Self.bounded(backups)
        self.insteadOf = Self.bounded(insteadOf)
    }

    /// The record for a workout of `exercises` from the coach `id`. An exercise that comes twice in one workout
    /// keeps what was said first. Without an id there is nobody to show a video, words or a backup from, so
    /// none are kept.
    public init?(id: UUID?, exercises: [CoachExercise]) {
        let kept = exercises.prefix(CoachPlanLimits.maxExercisesPerSession)
        func by<Value>(_ value: (CoachExercise) -> Value?) -> [String: Value] {
            Dictionary(kept.compactMap { exercise in value(exercise).map { (exercise.name, $0) } }, uniquingKeysWith: { first, _ in first })
        }
        guard id != nil else {
            self.init(id: nil, exerciseNames: by(\.coachName))
            return
        }
        self.init(id: id, exerciseNames: by(\.coachName), videoIDs: by(\.coachVideoID), words: by(\.description), backups: by { exercise in
            exercise.backup.flatMap { CoachPlan.normalizedName($0.name) == CoachPlan.normalizedName(exercise.name) ? nil : $0.name }
        })
    }

    /// Reads ``id`` and ``exerciseNames`` as they always were, and of the rest whatever can be read.
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        func entries<Value: Decodable>(_ key: CodingKeys) throws -> [String: Value] {
            let read = try fields.decodeIfPresent(Lenient<[String: Lenient<Value>]>.self, forKey: key)?.value
            return Self.bounded((read ?? [:]).compactMapValues(\.value))
        }
        id = try fields.decodeIfPresent(UUID.self, forKey: .id)
        exerciseNames = try fields.decode([String: String].self, forKey: .exerciseNames)
        videoIDs = try entries(.videoIDs)
        words = try entries(.words).mapValues { (text: String) in String(text.prefix(CoachPlanLimits.maxTextCharacters)) }
        backups = try entries(.backups)
        insteadOf = try entries(.insteadOf)
    }

    /// Writes the two keys every build reads, and each later one only when it says something.
    public func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encodeIfPresent(id, forKey: .id)
        try fields.encode(exerciseNames, forKey: .exerciseNames)
        if !videoIDs.isEmpty { try fields.encode(videoIDs, forKey: .videoIDs) }
        if !words.isEmpty { try fields.encode(words, forKey: .words) }
        if !backups.isEmpty { try fields.encode(backups, forKey: .backups) }
        if !insteadOf.isEmpty { try fields.encode(insteadOf, forKey: .insteadOf) }
    }

    /// The stored keys. FROZEN.
    private enum CodingKeys: String, CodingKey { case id, exerciseNames, videoIDs, words, backups, insteadOf }

    /// A value, or nil where the bytes hold something else.
    private struct Lenient<Value: Decodable>: Decodable {
        let value: Value?

        init(from decoder: Decoder) throws {
            do { value = try decoder.singleValueContainer().decode(Value.self) } catch { value = nil }
        }
    }

    /// At most as many entries as a workout has exercises (R3: this comes in someone else's plan, and from sync).
    private static func bounded<Value>(_ entries: [String: Value]) -> [String: Value] {
        guard entries.count > CoachPlanLimits.maxExercisesPerSession else { return entries }
        return Dictionary(uniqueKeysWithValues: entries.sorted { $0.key < $1.key }.prefix(CoachPlanLimits.maxExercisesPerSession).map { ($0.key, $0.value) })
    }

    /// A plan's `line` with the coach's name for its exercise in place of the stored one, or nil when the coach
    /// has none for it. Display only: the stored line keeps Fernlet's name.
    public func drawnLine(_ line: String) -> String? {
        let named = exerciseNames.first { line.hasPrefix("\($0.key) - ") }
        return named.map { Self.line(line, naming: $0.key, as: $0.value) }
    }

    /// `line` with `drawn` in place of the stored name `stored` it starts with; unchanged when it starts with
    /// anything else.
    public static func line(_ line: String, naming stored: String, as drawn: String) -> String {
        guard line.hasPrefix("\(stored) - ") else { return line }
        return drawn + line.dropFirst(stored.count)
    }
}
