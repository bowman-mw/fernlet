// CoachPlan.swift
// The `CoachPlan` wire schema (Fernlet Coach spec §3.5; version 2's additions are in CoachPlanStructure.swift) — a 1-30 day workout plan authored
// outside Fernlet and ingested through a review gate.
//
// Transport-agnostic BY DESIGN. The first shipping producer is the manual clipboard loop (export a
// summary → paste into an AI assistant → paste the returned plan back), but the same bytes are what
// the `fernlet-coach` proximity mesh and the sealed iMessage link will carry once the Coach app
// exists. Nothing in this file knows or cares which pipe it came down.
//
// SECURITY POSTURE: a plan arriving here is UNTRUSTED and UNSIGNED. On the mesh it will be signed
// and sealed before it reaches this type; on the clipboard path it is literally whatever text the
// user pasted. So decoding is deliberately FAIL-CLOSED and bounded — every collection has a hard
// cap, every enum is matched explicitly (never `park`ed — a parked token is the compatibility story
// for a NEWER FERNLET BUILD's bytes, not for a language model's typo), and `validate()` reports
// every problem at once so the review screen can be honest about what is wrong instead of throwing
// one opaque `DecodingError`.

import Foundation

// MARK: - Plan

/// One coach-authored workout plan: 1-30 days of sessions, plus definitions for any exercise
/// Fernlet's catalog doesn't already know.
///
/// The unit of the coach information exchange (spec §3.5). Maps onto shipped types on ingestion —
/// a ``CoachSession`` becomes one `PlannedWorkout` tagged `WorkoutPlanSource.coach`, and each
/// ``CoachExerciseDefinition`` becomes a custom ``ExerciseTarget`` in the user's catalog.
///
/// Never trust a decoded value: `init(from:)` enforces structure and bounds, and ``validate(knownExerciseNames:)``
/// enforces semantics (day numbering, undefined exercise names, absurd set counts). A plan that
/// fails either must not reach `PlannedWorkout` materialization.
public nonisolated struct CoachPlan: Codable, Equatable, Sendable, Identifiable {

    /// `planID` — so a decoded plan can drive a SwiftUI `.sheet(item:)` without a wrapper.
    public var id: UUID { planID }

    /// The first version, and still the one every plan without a structured exercise is written as.
    public static let baseSchemaVersion = 1

    /// The version that carries structured exercises (``CoachExercise/isStructured``) and the coach's id
    /// (``coachID``), 2026-12-24.
    public static let structuredSchemaVersion = 2

    /// The newest version this build can read. NOT the version it writes: that is the lowest one that
    /// carries the plan (``lowestSchemaVersion``), so older builds keep opening everything they can.
    ///
    /// A plan declaring a HIGHER version is rejected outright rather than partially understood —
    /// the same "tell the user to update, don't guess" posture the spec sets for the remote
    /// channels (§3.3).
    public static let newestReadableSchemaVersion = structuredSchemaVersion

    /// The wire format tag, so a pasted blob that happens to be valid JSON but isn't a plan fails
    /// with a useful message instead of a field-by-field decode error.
    public static let formatTag = "fernlet.coach.plan"

    /// The title a plan gets when its author gave none. Stored in the notes' provenance line, so FROZEN
    /// English.
    public static let untitled = "Workout plan"

    public var format: String
    public var schemaVersion: Int
    public var planID: UUID
    public var title: String
    /// Who authored the plan, as free text — "Claude", a trainer's name. Display only; it is NOT an
    /// identity claim and must never be rendered as if it were verified. (On the mesh path the
    /// verified identity comes from the envelope signature, never from this field.)
    ///
    /// Never a key: a coach can change it, so anything kept that points at a coach points at ``coachID``.
    public var coachDisplayName: String
    /// Which coach wrote the plan: their stable id, beside the name they go by today. Not a verified identity
    /// either, only what stays the same when they rename themselves. Nil for a pasted plan and for a friend's
    /// shared workout; with one, the plan is version 2 (``needsStructuredVersion``).
    public var coachID: UUID?
    public var notes: String?
    public var startPolicy: CoachPlanStartPolicy
    public var days: [CoachPlanDay]
    /// Changes to workouts the user has ALREADY planned, targeted by the ids the export echoed.
    ///
    /// This is what makes "the coach adjusts my month" possible rather than only "the coach hands me
    /// a new block": `days` above proposes NEW workouts, while these rewrite or remove existing
    /// ones in place. Empty for a plain new-plan hand-off.
    public var edits: [CoachPlanEdit]
    /// Definitions for exercises this plan uses that Fernlet's catalog doesn't know.
    ///
    /// Metadata is REQUIRED (muscles + equipment + movement pattern) rather than optional: an
    /// exercise with no muscle or movement data is invisible to ``WorkoutSafetyFilter``, so it
    /// could silently prescribe a movement the user's profile avoids. Requiring the metadata is
    /// what keeps the safety pass meaningful for exercises Fernlet has never heard of.
    public var newExercises: [CoachExerciseDefinition]

    /// `schemaVersion` left out is the lowest version that carries what the plan holds
    /// (``lowestSchemaVersion``).
    public init(
        format: String = CoachPlan.formatTag,
        schemaVersion: Int? = nil,
        planID: UUID = UUID(),
        title: String,
        coachDisplayName: String,
        coachID: UUID? = nil,
        notes: String? = nil,
        startPolicy: CoachPlanStartPolicy = .onAccept,
        days: [CoachPlanDay],
        edits: [CoachPlanEdit] = [],
        newExercises: [CoachExerciseDefinition] = []
    ) {
        self.edits = edits
        self.format = format
        self.schemaVersion = schemaVersion ?? CoachPlan.baseSchemaVersion
        self.planID = planID
        self.title = title
        self.coachDisplayName = coachDisplayName
        self.coachID = coachID
        self.notes = notes
        self.startPolicy = startPolicy
        self.days = days
        self.newExercises = newExercises
        if schemaVersion == nil { self.schemaVersion = lowestSchemaVersion }
    }

    /// Decodes leniently about *shape* (a missing `planID` is minted, a missing `format` is assumed)
    /// and strictly about *size* — every collection is capped here, before the values are retained,
    /// so a hostile or runaway blob can't be held in memory in full.
    ///
    /// `planID` is minted rather than required because a language model has no reason to invent a
    /// UUID and shouldn't be asked to; identity of a manually-pasted plan is established at import.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? CoachPlan.formatTag
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? CoachPlan.baseSchemaVersion
        planID = try c.decodeIfPresent(UUID.self, forKey: .planID) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? CoachPlan.untitled
        coachDisplayName = try c.decodeIfPresent(String.self, forKey: .coachDisplayName) ?? ""
        coachID = try? c.decodeIfPresent(UUID.self, forKey: .coachID)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        startPolicy = try c.decodeIfPresent(CoachPlanStartPolicy.self, forKey: .startPolicy) ?? .onAccept

        let decodedDays = try c.decodeIfPresent([CoachPlanDay].self, forKey: .days) ?? []
        guard decodedDays.count <= CoachPlanLimits.maxDays else {
            throw CoachPlanDecodeError.tooManyDays(decodedDays.count)
        }
        days = CoachPlan.numbered(decodedDays)

        let decodedExercises = try c.decodeIfPresent([CoachExerciseDefinition].self, forKey: .newExercises) ?? []
        guard decodedExercises.count <= CoachPlanLimits.maxNewExercises else {
            throw CoachPlanDecodeError.tooManyNewExercises(decodedExercises.count)
        }
        newExercises = decodedExercises

        let decodedEdits = try c.decodeIfPresent([CoachPlanEdit].self, forKey: .edits) ?? []
        guard decodedEdits.count <= CoachPlanLimits.maxEdits else {
            throw CoachPlanDecodeError.tooManyEdits(decodedEdits.count)
        }
        edits = decodedEdits
    }

    /// `days` numbered from 1 in order when NONE of them carries a number. A plan that numbers some
    /// days keeps every number it wrote, so a real gap or repeat is still reported, never papered over.
    private static func numbered(_ days: [CoachPlanDay]) -> [CoachPlanDay] {
        guard days.allSatisfy({ $0.dayIndex == 0 }) else { return days }
        return days.enumerated().map { offset, day in
            var counted = day
            counted.dayIndex = offset + 1
            return counted
        }
    }

    /// Persisted/wire JSON keys for a ``CoachPlan``.
    ///
    /// These names are also what the export prompt tells the model to emit, so renaming a case is a
    /// wire break on both halves of the loop — update `CoachExportPromptBuilder` in the same change.
    private enum CodingKeys: String, CodingKey {
        case format, schemaVersion, planID, title, coachDisplayName, coachID, notes, startPolicy, days
        case edits, newExercises
    }

    /// Every exercise name the plan actually prescribes, in first-seen order.
    ///
    /// Covers `edits` as well as `days`: an exercise introduced only by an edit still has to be
    /// known or defined, or the safety filter has nothing to check it against. A backup counts for the
    /// same reason, straight after the exercise it stands in for.
    public var prescribedExerciseNames: [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        func absorb(_ exercises: [CoachExercise]) {
            for name in exercises.flatMap({ [$0.name] + ($0.backup.map { [$0.name] } ?? []) }) {
                let key = CoachPlan.normalizedName(name)
                guard !key.isEmpty, seen.insert(key).inserted else { continue }
                ordered.append(name)
            }
        }
        for day in days {
            for session in day.sessions { absorb(session.exercises) }
        }
        for edit in edits { absorb(edit.exercises ?? []) }
        return ordered
    }

    /// The count used for the "N sessions over M days" summary on the review screen.
    public var sessionCount: Int { days.reduce(0) { $0 + $1.sessions.count } }

    /// The case- and whitespace-insensitive key used to match a prescribed name against the catalog
    /// and against ``newExercises``.
    ///
    /// A model writes "Bench Press", "bench press", and "Bench  press" interchangeably; matching on
    /// the raw string would treat all three as unknown exercises and mint three catalog duplicates.
    public static func normalizedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}

// MARK: - Start policy

/// When the plan's day 1 lands: at accept time, or on a fixed `yyyy-MM-dd` the author chose.
///
/// Encoded as a flat object (`{"kind":"fixedDate","dayKey":"2026-08-17"}`) rather than a Swift
/// enum's default nested-case shape, because the export prompt has to be able to describe it to a
/// language model in one line. On the manual path this is only a *hint* — the user picks the real
/// start date on the review screen — but the Coach app will honour it directly.
public nonisolated enum CoachPlanStartPolicy: Codable, Equatable, Sendable {
    case onAccept
    case fixedDate(dayKey: String)

    /// Wire JSON keys for the flat, tagged encoding (`{"kind":…,"dayKey":…}`).
    ///
    /// Flat rather than Swift's nested-case default so the export prompt can describe the shape to a
    /// language model in one line.
    private enum CodingKeys: String, CodingKey { case kind, dayKey }

    /// A `yyyy-MM-dd` day key, the only bare-string form that can mean `.fixedDate`.
    private static func isDayKey(_ raw: String) -> Bool {
        raw.count == 10 && raw.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil
    }

    public init(from decoder: Decoder) throws {
        // Tolerate the bare string form as well as the object form: handed a one-of description, a
        // model writes `"startPolicy": "onAccept"` or even `"startPolicy": "2026-08-17"` at least as
        // often as the tagged object. Anything else unrecognised falls back to `.onAccept`, which is
        // the safe default — the user picks the real start date on the review screen either way.
        if let single = try? decoder.singleValueContainer(), let raw = try? single.decode(String.self) {
            self = Self.isDayKey(raw) ? .fixedDate(dayKey: raw) : .onAccept
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "onAccept"
        if kind == "fixedDate", let dayKey = try c.decodeIfPresent(String.self, forKey: .dayKey), !dayKey.isEmpty {
            self = .fixedDate(dayKey: dayKey)
        } else {
            self = .onAccept
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .onAccept:
            try c.encode("onAccept", forKey: .kind)
        case .fixedDate(let dayKey):
            try c.encode("fixedDate", forKey: .kind)
            try c.encode(dayKey, forKey: .dayKey)
        }
    }
}

// MARK: - Day / session / exercise

/// One day of a ``CoachPlan``: its 1-based index, a title, and either a rest marker or sessions.
///
/// `dayIndex` is the plan's own numbering, not a calendar date — the calendar anchor is chosen at
/// import. A rest day carries no sessions and materializes no `PlannedWorkout`.
public nonisolated struct CoachPlanDay: Codable, Equatable, Sendable {
    public var dayIndex: Int
    public var title: String
    public var isRestDay: Bool
    public var sessions: [CoachSession]

    public init(dayIndex: Int, title: String, isRestDay: Bool = false, sessions: [CoachSession] = []) {
        self.dayIndex = dayIndex
        self.title = title
        self.isRestDay = isRestDay
        self.sessions = sessions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        dayIndex = try c.looseInt(forKey: .dayIndex)?.value ?? 0
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        isRestDay = try c.looseBool(forKey: .isRestDay) ?? false
        let decoded = try c.decodeIfPresent([CoachSession].self, forKey: .sessions) ?? []
        guard decoded.count <= CoachPlanLimits.maxSessionsPerDay else {
            throw CoachPlanDecodeError.tooManySessions(dayIndex: dayIndex, count: decoded.count)
        }
        sessions = decoded
    }

    /// Wire JSON keys for one plan day; mirrored in the export prompt's schema description.
    private enum CodingKeys: String, CodingKey { case dayIndex, title, isRestDay, sessions }
}

/// One training session within a day: a title, a kind, optional notes/conditioning, and its
/// prescribed exercises.
///
/// Maps onto `WorkoutProgram.SessionSuggestion` on the guided path and onto a single
/// `PlannedWorkout` when materialized. `conditioning` carries the free-text descriptor a cardio or
/// mobility session renders instead of an exercise list.
public nonisolated struct CoachSession: Codable, Equatable, Sendable {
    public var title: String
    /// A ``SessionKind`` raw value. Held as a string so an unrecognised kind degrades to a default
    /// with a *reported* issue rather than failing the whole plan — a wrong session label is
    /// cosmetic, unlike a wrong muscle, which is a safety input.
    public var kind: String
    public var notes: String?
    public var conditioning: String?
    public var exercises: [CoachExercise]
    /// The activity this is (a ``WorkoutActivityType`` token, or words that mean one), for cardio,
    /// sport and classes. Like the three targets under it, optional and written only when set.
    public var activity: String?
    public var durationMinutes: Int?
    public var distanceMiles: Double?
    /// How hard it should feel, 1 to 10.
    public var effort: Int?

    public init(title: String, kind: String = SessionKind.strength.rawValue, notes: String? = nil,
                conditioning: String? = nil, exercises: [CoachExercise] = [], activity: String? = nil, durationMinutes: Int? = nil,
                distanceMiles: Double? = nil, effort: Int? = nil) {
        self.title = title
        self.kind = kind
        self.notes = notes
        self.conditioning = conditioning
        self.exercises = exercises
        self.activity = activity
        self.durationMinutes = durationMinutes
        self.distanceMiles = distanceMiles
        self.effort = effort
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? SessionKind.strength.rawValue
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        conditioning = try c.decodeIfPresent(String.self, forKey: .conditioning)
        activity = try c.decodeIfPresent(String.self, forKey: .activity)
        durationMinutes = try c.looseMinutes(forKey: .durationMinutes)
        distanceMiles = try c.looseDouble(forKey: .distanceMiles)
        effort = try c.looseInt(forKey: .effort)?.value
        let decoded = try c.decodeIfPresent([CoachExercise].self, forKey: .exercises) ?? []
        guard decoded.count <= CoachPlanLimits.maxExercisesPerSession else {
            throw CoachPlanDecodeError.tooManyExercises(sessionTitle: title, count: decoded.count)
        }
        exercises = decoded
    }

    /// The parsed session kind, falling back to `.strength` for an unrecognised raw value.
    public var resolvedKind: SessionKind { SessionKind(rawValue: kind) ?? .strength }

    /// Wire JSON keys for one session; mirrored in the export prompt's schema description.
    private enum CodingKeys: String, CodingKey {
        case title, kind, notes, conditioning, exercises, activity, durationMinutes, distanceMiles, effort
    }
}

/// One prescribed exercise: what to do, how much, how long to rest, and whether it is done as a superset or
/// with a drop set.
///
/// **Structured keys (schema version 2, 2026-12-24).** `superset` ("A"), `switchSeconds`, `dropSet`
/// (`{ "weightPercent": 50, "reps": 8 }`, reps left out for to failure), `block`, `backup`, `coachVideoID`,
/// `description` and `weight` (`{ "value": 60, "unit": "kg" }`, 2026-12-25) are optional keys, read leniently whatever version the plan declares (an assistant writes the
/// first and third in a version 1 paste) and kept in bounds. Each is written only when set, and any of them
/// makes the exercise ``isStructured`` and its plan version 2. That is what keeps old readers safe: a
/// `WorkoutPlanExchangePacket` hashes the plan as encoded, an older reader re-hashes without keys it doesn't
/// know and would call an honest packet corrupt, so a packet holding one has a `formatVersion` of its own
/// (3) that an older reader turns away. An exercise without them encodes byte for byte as it always did.
///
/// ``line`` writes what the guided run needs as FROZEN cues, " (rest 90 s) (switch 0 s) (drop set: 50%, to
/// failure) (superset A)", so an imported calendar plan keeps it as text. The weight is in the line too,
/// " @ 60 kg" after the reps, the form the guided run reads as its starting weight. The block, the backup,
/// the video and the description are not in the line: no screen shows them yet.
///
/// `reps` is a STRING, not an Int, because real programming says "8-10", "AMRAP", "30s each side" —
/// and the shipped `PrescribedExercise.reps` is already a string for exactly that reason.
public nonisolated struct CoachExercise: Codable, Equatable, Sendable {
    public var name: String
    /// The catalog entry this refers to, when the author knew one. Free-text names are legitimate —
    /// they resolve by normalized name at import, and anything still unmatched must be defined in
    /// the plan's ``CoachPlan/newExercises``. One the person's list holds is read before the name
    /// (``CoachPlan/resolvingCatalogIDs(in:)``).
    public var catalogID: String?
    public var sets: Int
    public var reps: String
    /// The rest after each set, in seconds, 0 included (``CoachPlanLimits/restRange``); in a superset, the
    /// first exercise's is the rest after each round. Nil leaves it to Fernlet.
    public var restSeconds: Int?
    /// Coaching cue carried through to the plan notes — "RPE 7", "2s pause at the bottom".
    public var guidance: String?
    /// The superset group the exercise is done in, one of ``WorkoutSupersets/labels``; the exercises next
    /// to it with the same label are its group: two of them are a pair.
    public var superset: String?
    /// The drop set after each working set.
    public var dropSet: WorkoutDropSet?
    /// Seconds from this exercise's set to the next one's in its superset, within
    /// ``WorkoutSupersets/switchRange``; 0 goes straight on. Nil takes the runner's own switch.
    public var switchSeconds: Int?
    /// The block it belongs to, as its author named it ("Warm-up", "Finisher"): exercises next to each other
    /// with the same label are one block. At most ``CoachPlanLimits/maxNameCharacters``; the rest is cut.
    public var block: String?
    /// The exercise to do instead, if the person would rather.
    public var backup: CoachBackupExercise?
    /// The coach's own video of it. An opaque id: never an address, and nothing here fetches it.
    public var coachVideoID: UUID?
    /// The coach's own words on how to do it, in place of Fernlet's. Unlike ``guidance`` it says how the
    /// movement goes, not how today's sets go. At most ``CoachPlanLimits/maxTextCharacters``; the rest is cut.
    public var description: String?
    /// The weight the coach prescribes, in the unit it was entered in; never converted
    /// (``CoachExerciseWeight``). Nil leaves the weight to the person and the guided run.
    public var weight: CoachExerciseWeight?

    /// The author's own name for it, when its `catalogID` made ``name`` Fernlet's
    /// (``CoachPlan/resolvingCatalogIDs(in:)``). Drawn in place of Fernlet's; NEVER encoded, matched or
    /// checked, since ``name`` is what links to history, animation and the safety check.
    public var coachName: String?

    /// Whether it says anything version 1 can't carry (see the type's note).
    public var isStructured: Bool {
        superset != nil || dropSet != nil || switchSeconds != nil || block != nil || backup != nil
            || coachVideoID != nil || description != nil || weight != nil
    }

    public init(name: String, catalogID: String? = nil, sets: Int, reps: String,
                restSeconds: Int? = nil, guidance: String? = nil, superset: String? = nil,
                dropSet: WorkoutDropSet? = nil, switchSeconds: Int? = nil, block: String? = nil,
                backup: CoachBackupExercise? = nil, coachVideoID: UUID? = nil, description: String? = nil,
                weight: CoachExerciseWeight? = nil) {
        self.name = name
        self.catalogID = catalogID
        self.sets = sets
        self.reps = reps
        self.restSeconds = restSeconds
        self.guidance = guidance
        self.superset = superset.flatMap(Self.supersetLabel)
        self.dropSet = dropSet
        self.switchSeconds = switchSeconds.map(WorkoutPacingCue.bounded(change:))
        self.block = Self.bounded(block, to: CoachPlanLimits.maxNameCharacters)
        self.backup = backup
        self.coachVideoID = coachVideoID
        self.description = Self.bounded(description, to: CoachPlanLimits.maxTextCharacters)
        self.weight = weight
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        catalogID = try c.decodeIfPresent(String.self, forKey: .catalogID)
        // A range ("3-4") is read as its lower end, and its own words are kept in the guidance below.
        let setCount = try c.looseInt(forKey: .sets)
        sets = setCount?.value ?? 0
        // Models emit `"reps": 10` as often as `"reps": "8-10"`. Accept both rather than failing a
        // whole plan on a JSON type the schema description didn't fully pin down.
        if let text = try? c.decode(String.self, forKey: .reps) {
            reps = text
        } else if let number = try? c.decode(Int.self, forKey: .reps) {
            reps = String(number)
        } else {
            reps = ""
        }
        restSeconds = try c.looseSeconds(forKey: .restSeconds)
        let cue = try Self.cue(in: decoder, guidance: c.decodeIfPresent(String.self, forKey: .guidance))
        if let text = setCount?.text, CoachPlanLooseValues.isRange(text) {
            let asWritten = text.lowercased().contains("set") ? text : "\(text) sets"
            guidance = [asWritten, cue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        } else {
            guidance = cue
        }
        superset = try Self.decodedSuperset(c)
        dropSet = try Self.decodedDropSet(c)
        // A wrong shape in one of these costs that value, never the whole plan.
        switchSeconds = (try? c.looseSeconds(forKey: .switchSeconds))?.map(WorkoutPacingCue.bounded(change:))
        block = Self.bounded(try? c.decodeIfPresent(String.self, forKey: .block), to: CoachPlanLimits.maxNameCharacters)
        backup = (try? c.decodeIfPresent(CoachBackupExercise.self, forKey: .backup)).flatMap { $0.name.isEmpty ? nil : $0 }
        coachVideoID = try? c.decodeIfPresent(UUID.self, forKey: .coachVideoID)
        description = Self.bounded(try? c.decodeIfPresent(String.self, forKey: .description),
                                   to: CoachPlanLimits.maxTextCharacters)
        // Not a number with a unit, a unit that isn't kg or lb, or a value out of bounds: no weight.
        weight = try? c.decodeIfPresent(CoachExerciseWeight.self, forKey: .weight)
    }

    /// `text` trimmed and cut to `limit` characters (R3: it arrives in someone else's plan); nil when blank.
    private static func bounded(_ text: String?, to limit: Int) -> String? {
        guard let text else { return nil }
        let kept = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
        return kept.isEmpty ? nil : kept
    }

    /// Writes the keys every build reads, and a structured key only when it is set: an exchange packet's
    /// hash covers these bytes (see the type's note).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(catalogID, forKey: .catalogID)
        try c.encode(sets, forKey: .sets)
        try c.encode(reps, forKey: .reps)
        try c.encodeIfPresent(restSeconds, forKey: .restSeconds)
        try c.encodeIfPresent(guidance, forKey: .guidance)
        try c.encodeIfPresent(superset, forKey: .superset)
        try c.encodeIfPresent(switchSeconds, forKey: .switchSeconds)
        if let dropSet {
            var drop = c.nestedContainer(keyedBy: DropSetKeys.self, forKey: .dropSet)
            try drop.encode(dropSet.weightPercent, forKey: .weightPercent)
            try drop.encodeIfPresent(dropSet.reps, forKey: .reps)
        }
        try c.encodeIfPresent(block, forKey: .block)
        try c.encodeIfPresent(backup, forKey: .backup)
        try c.encodeIfPresent(coachVideoID, forKey: .coachVideoID)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(weight, forKey: .weight)
    }

    /// Wire JSON keys for one prescribed exercise. FROZEN. The export prompt describes the ones an
    /// assistant may write; the last six are a coach's app's own.
    private enum CodingKeys: String, CodingKey {
        case name, catalogID, sets, reps, restSeconds, guidance, superset, dropSet
        case switchSeconds, block, backup, coachVideoID, description, weight
    }

    /// The keys of a `dropSet` object.
    private enum DropSetKeys: String, CodingKey { case weightPercent, reps }

    /// `raw` as a superset label ("a" → "A"), or nil when it is none of ``WorkoutSupersets/labels``.
    private static func supersetLabel(_ raw: String) -> String? {
        let label = raw.trimmingCharacters(in: .whitespaces).uppercased()
        return WorkoutSupersets.labels.contains(label) ? label : nil
    }

    /// The `superset` key: a label as text; any other text, a number or null is no group.
    private static func decodedSuperset(_ c: KeyedDecodingContainer<CodingKeys>) throws -> String? {
        guard c.contains(.superset), try !c.decodeNil(forKey: .superset) else { return nil }
        guard let text = try? c.decode(String.self, forKey: .superset) else { return nil }
        return supersetLabel(text)
    }

    /// The `dropSet` key: an object with `weightPercent` (30–90, default 50) and `reps` (left out for to
    /// failure), or `true` for half the weight to failure. `false`, null or another shape is no drop set.
    private static func decodedDropSet(_ c: KeyedDecodingContainer<CodingKeys>) throws -> WorkoutDropSet? {
        guard c.contains(.dropSet), try !c.decodeNil(forKey: .dropSet) else { return nil }
        if let flag = try? c.decode(Bool.self, forKey: .dropSet) { return flag ? WorkoutDropSet() : nil }
        guard let drop = try? c.nestedContainer(keyedBy: DropSetKeys.self, forKey: .dropSet) else { return nil }
        // A wrong shape inside the drop costs the drop's own number, never the whole plan.
        let percent = (try? drop.looseInt(forKey: .weightPercent))?.value ?? WorkoutDropSet.defaultPercent
        let reps = (try? drop.looseInt(forKey: .reps))?.value
        return WorkoutDropSet(weightPercent: percent, reps: reps.flatMap { $0 > 0 ? $0 : nil })
    }

    /// A model asked for tempo in the guidance sometimes gives it a key of its own ("tempo": "3-1-1-0", or 3110).
    private enum TempoKey: String, CodingKey { case tempo }

    /// The guidance, with a tempo written beside it put at its start.
    private static func cue(in decoder: Decoder, guidance: String?) throws -> String? {
        let c = try decoder.container(keyedBy: TempoKey.self)
        let number = (try? c.decode(Int.self, forKey: .tempo)).map(String.init)
        guard let tempo = (try? c.decode(String.self, forKey: .tempo)) ?? number, !tempo.isEmpty else { return guidance }
        let said = [tempo.lowercased().contains("tempo") ? tempo : "tempo \(tempo)", guidance]
        return said.compactMap(\.self).filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The logged/planned free-text line this becomes, matching `PrescribedExercise.line`'s shape so
    /// coach-sourced and app-generated plans read identically in the UI: the guidance, then the FROZEN
    /// cues: the rest, the switch, the drop set and, last, the superset. A tempo in the guidance that can be read is written
    /// "tempo 3-1-1-0", the form the workout reads it back from.
    public var line: String {
        plainLine(naming: name) + (restToSay.map(WorkoutPacingCue.rest) ?? "")
            + (switchToSay.map(WorkoutPacingCue.change) ?? "") + (dropSet?.cue ?? "")
            + (superset.map(WorkoutSupersets.cue) ?? "")
    }

    /// The rest the line has to say in a cue: nil when there is none, or when the guidance already says the
    /// same one in words the run reads ("rest 2 min").
    var restToSay: Int? {
        guard let restSeconds else { return nil }
        let said = guidance.flatMap(WorkoutPacingCue.restSeconds(inWords:))
        return said == WorkoutPacingCue.bounded(rest: restSeconds) ? nil : restSeconds
    }

    /// The switch the line has to say: only a superset has one.
    var switchToSay: Int? { superset == nil ? nil : switchSeconds }

    /// The line without its cues, naming the exercise `name`. The weight goes between the reps and the
    /// guidance, " @ 60 kg", where the guided run reads its starting weight (`ExerciseLineParser`).
    func plainLine(naming name: String) -> String {
        var text = "\(name) - \(sets) x \(reps)"
        if let weight { text += " @ \(weight.text)" }
        if let guidance, !guidance.isEmpty { text += " (\(withTempoSettled(guidance)))" }
        return text
    }
}

nonisolated extension CoachExercise {
    /// The guidance with its tempo in the one form, on a lift counted in reps; as written on anything else.
    private func withTempoSettled(_ guidance: String) -> String {
        guard reps.firstMatch(of: /\d\s*(?:s|sec|secs|seconds?|m|min|mins|minutes?|km|mi|miles?|yds?|yards?)\b/.ignoresCase()) == nil,
              WorkoutExerciseCatalog.takesTempo(WorkoutExerciseCatalog.exercise(named: name)) else { return guidance }
        return LiftTempoReader.settled(guidance, style: WorkoutExerciseCatalog.tempoStyle(for: name))
    }
}

// MARK: - Edits to already-planned workouts

/// What an edit does to the planned workout it targets.
///
/// Three actions rather than two because the distinction is what makes the review summary honest:
/// "replaced" and "adjusted" are very different things to read in a list of proposed changes, even
/// though both end up rewriting the row.
public nonisolated enum CoachPlanEditAction: String, Codable, CaseIterable, Sendable {
    /// Change parts of the workout, keeping everything the edit doesn't mention.
    case adjust
    /// Rewrite the workout wholesale. Requires a full `exercises` list — a "replace" that named no
    /// exercises would silently be an adjust, which is the sort of quiet mismatch between what the
    /// screen says and what happens that this whole flow exists to avoid.
    case replace
    /// Remove the planned workout. Never touches anything already logged.
    case delete
}

/// One change to a workout the user has already planned.
///
/// `targetID` is a `PlannedWorkout.id` the export echoed. Targeting by id rather than by day+name
/// is what makes an edit survive a rename and stay unambiguous when a day holds two workouts with
/// the same name.
///
/// Every field except `targetID` and `action` is optional, and nil means KEEP: an `adjust` that
/// carries only `exercises` changes the exercises and leaves the name, notes, and duration alone.
public nonisolated struct CoachPlanEdit: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID { targetID }

    public var targetID: UUID
    /// A ``CoachPlanEditAction`` raw value, held as a string so an unrecognised action produces a
    /// precise, quotable error instead of failing the whole paste.
    public var action: String
    public var title: String?
    public var kind: String?
    public var notes: String?
    public var conditioning: String?
    public var exercises: [CoachExercise]?
    /// The activity this is (a ``WorkoutActivityType`` token, or words that mean one), for cardio,
    /// sport and classes. Like the three targets under it, optional and written only when set.
    public var activity: String?
    public var durationMinutes: Int?
    public var distanceMiles: Double?
    /// How hard it should feel, 1 to 10.
    public var effort: Int?

    public init(targetID: UUID, action: CoachPlanEditAction, title: String? = nil, kind: String? = nil,
                notes: String? = nil, conditioning: String? = nil, exercises: [CoachExercise]? = nil, activity: String? = nil, durationMinutes: Int? = nil,
                distanceMiles: Double? = nil, effort: Int? = nil) {
        self.targetID = targetID
        self.action = action.rawValue
        self.title = title
        self.kind = kind
        self.notes = notes
        self.conditioning = conditioning
        self.exercises = exercises
        self.activity = activity
        self.durationMinutes = durationMinutes
        self.distanceMiles = distanceMiles
        self.effort = effort
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        targetID = try c.decode(UUID.self, forKey: .targetID)
        action = try c.decodeIfPresent(String.self, forKey: .action) ?? CoachPlanEditAction.adjust.rawValue
        title = try c.decodeIfPresent(String.self, forKey: .title)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        conditioning = try c.decodeIfPresent(String.self, forKey: .conditioning)
        activity = try c.decodeIfPresent(String.self, forKey: .activity)
        durationMinutes = try c.looseMinutes(forKey: .durationMinutes)
        distanceMiles = try c.looseDouble(forKey: .distanceMiles)
        effort = try c.looseInt(forKey: .effort)?.value
        let decoded = try c.decodeIfPresent([CoachExercise].self, forKey: .exercises)
        if let decoded, decoded.count > CoachPlanLimits.maxExercisesPerSession {
            throw CoachPlanDecodeError.tooManyExercises(sessionTitle: title ?? CoachPlanDecodeError.unnamedEditTitle,
                                                        count: decoded.count)
        }
        exercises = decoded
    }

    /// Wire JSON keys for one edit; mirrored in the export prompt's schema description.
    private enum CodingKeys: String, CodingKey {
        case targetID, action, title, kind, notes, conditioning, exercises
        case activity, durationMinutes, distanceMiles, effort
    }

    /// The parsed action, or nil for a value outside the vocabulary.
    public var resolvedAction: CoachPlanEditAction? { CoachPlanEditAction(rawValue: action) }

    /// Whether the change sets anything about an activity.
    public var changesActivity: Bool {
        activity != nil || durationMinutes != nil || distanceMiles != nil || effort != nil
    }
}

// MARK: - New-exercise definitions

/// A definition for an exercise Fernlet's catalog doesn't contain, supplied by the plan's author.
///
/// Converted to an ``ExerciseTarget`` and persisted into the user's custom catalog on accept, which
/// is what makes an imported exercise a first-class citizen: searchable in the picker, visible to
/// ``WorkoutSafetyFilter``, and scoreable by the program engine.
///
/// The enum-valued fields are held as STRINGS here and resolved in ``resolved()`` so an
/// unrecognised value produces a precise, quotable error ("unknown muscle 'pecs'") instead of an
/// opaque `DecodingError` that fails the entire paste.
public nonisolated struct CoachExerciseDefinition: Codable, Equatable, Sendable {
    public var name: String
    public var primaryMuscles: [String]
    public var secondaryMuscles: [String]
    public var equipment: String
    public var movementPattern: String
    public var inputKind: String?
    /// The author means a NEW exercise, not another name for one Fernlet has. Set, it is never matched
    /// to a catalog exercise with a similar name (``CoachPlanExerciseMatcher``); only the exact name of
    /// one still wins, because a pasted plan may not redefine what a known lift targets.
    public var isNew: Bool
    /// Short steps saying how to do it, in order, shown on the exercise's how-to page (a new exercise
    /// has no animation). At most ``ExerciseTarget/maxHowToSteps``, each cut to
    /// ``ExerciseTarget/maxHowToStepCharacters``.
    public var howTo: [String]

    public init(name: String, primaryMuscles: [String], secondaryMuscles: [String] = [],
                equipment: String, movementPattern: String, inputKind: String? = nil,
                isNew: Bool = false, howTo: [String] = []) {
        self.name = name
        self.primaryMuscles = primaryMuscles
        self.secondaryMuscles = secondaryMuscles
        self.equipment = equipment
        self.movementPattern = movementPattern
        self.inputKind = inputKind
        self.isNew = isNew
        self.howTo = ExerciseTarget.boundedHowTo(howTo)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        // R3: an untrusted plan can list any number of muscle tokens, and each list is retained on
        // the definition. There are only so many muscles, so a list longer than the vocabulary is
        // never legitimate — reject rather than hold it.
        let decodedPrimary = try c.looseStrings(forKey: .primaryMuscles) ?? []
        let decodedSecondary = try c.looseStrings(forKey: .secondaryMuscles) ?? []
        let muscleCeiling = MuscleGroup.allCases.count
        guard decodedPrimary.count <= muscleCeiling, decodedSecondary.count <= muscleCeiling else {
            throw CoachPlanDecodeError.tooManyMuscles(
                exerciseName: name, count: max(decodedPrimary.count, decodedSecondary.count))
        }
        primaryMuscles = decodedPrimary
        secondaryMuscles = decodedSecondary
        equipment = try c.decodeIfPresent(String.self, forKey: .equipment) ?? ""
        movementPattern = try c.decodeIfPresent(String.self, forKey: .movementPattern) ?? ""
        inputKind = try c.decodeIfPresent(String.self, forKey: .inputKind)
        isNew = try c.looseBool(forKey: .isNew) ?? false
        howTo = ExerciseTarget.boundedHowTo(try c.decodeIfPresent([String].self, forKey: .howTo) ?? [])
    }

    /// Both added fields are written only when set, so a plan without them encodes as it always did
    /// (`WorkoutPlanExchangePacket` hashes these bytes).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(primaryMuscles, forKey: .primaryMuscles)
        try c.encode(secondaryMuscles, forKey: .secondaryMuscles)
        try c.encode(equipment, forKey: .equipment)
        try c.encode(movementPattern, forKey: .movementPattern)
        try c.encodeIfPresent(inputKind, forKey: .inputKind)
        if isNew { try c.encode(isNew, forKey: .isNew) }
        if !howTo.isEmpty { try c.encode(howTo, forKey: .howTo) }
    }

    /// Wire JSON keys for a new-exercise definition; mirrored in the export prompt's schema description.
    private enum CodingKeys: String, CodingKey {
        case name, primaryMuscles, secondaryMuscles, equipment, movementPattern, inputKind, isNew, howTo
    }

    /// Resolves this definition into a catalog ``ExerciseTarget``, or reports precisely which token
    /// it couldn't understand.
    ///
    /// Deliberately strict: a definition missing its primary muscles, equipment, or movement
    /// pattern is REJECTED rather than defaulted, because each of those is a ``WorkoutSafetyFilter``
    /// input. Defaulting `movementPattern` to `.isolation` would quietly make a squat variation
    /// pass an "avoid squat patterns" profile.
    public func resolved() -> Result<ExerciseTarget, CoachPlanIssue> {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            return .failure(.init(kind: .invalidExerciseDefinition, subject: name,
                                  detail: CoachPlanIssueCopy.definitionHasNoName))
        }
        guard trimmedName.count <= CoachPlanLimits.maxNameCharacters else {
            return .failure(.init(kind: .invalidExerciseDefinition, subject: trimmedName,
                                  detail: CoachPlanIssueCopy.definitionNameTooLong))
        }
        guard !primaryMuscles.isEmpty else {
            return .failure(.init(kind: .invalidExerciseDefinition, subject: trimmedName,
                                  detail: CoachPlanIssueCopy.definitionHasNoPrimaryMuscles(trimmedName)))
        }

        var primary = Set<MuscleGroup>()
        for raw in primaryMuscles {
            guard let muscle = CoachPlanTokens.muscle(raw) else {
                return .failure(.init(kind: .unknownToken, subject: trimmedName,
                                      detail: CoachPlanIssueCopy.unknownMuscle(raw)))
            }
            primary.insert(muscle)
        }
        var secondary = Set<MuscleGroup>()
        for raw in secondaryMuscles {
            guard let muscle = CoachPlanTokens.muscle(raw) else {
                return .failure(.init(kind: .unknownToken, subject: trimmedName,
                                      detail: CoachPlanIssueCopy.unknownMuscle(raw)))
            }
            secondary.insert(muscle)
        }
        guard let gear = CoachPlanTokens.equipment(equipment) else {
            return .failure(.init(kind: .unknownToken, subject: trimmedName,
                                  detail: CoachPlanIssueCopy.unknownEquipment(equipment)))
        }
        guard let pattern = CoachPlanTokens.movementPattern(movementPattern) else {
            return .failure(.init(kind: .unknownToken, subject: trimmedName,
                                  detail: CoachPlanIssueCopy.unknownMovementPattern(movementPattern)))
        }
        let kind = inputKind.flatMap(CoachPlanTokens.inputKind) ?? .strength

        // The traits the planner's filters read beyond these tags — plane, modality, difficulty and
        // required gear — get defaults read from the name (``CoachExerciseTraits``, e8.5).
        return .success(CoachExerciseTraits.applied(to: ExerciseTarget(
            name: trimmedName,
            primaryMuscles: primary,
            secondaryMuscles: secondary.subtracting(primary),
            equipment: gear,
            movementPattern: pattern,
            inputKind: kind,
            howTo: howTo)))
    }
}

// MARK: - Token matching

/// Case- and separator-insensitive matching from an author's raw string onto Fernlet's enums, plus
/// the human-readable vocabulary lists the export prompt and the error messages both quote.
///
/// A plan author writes "upper back", "upperBack", and "Upper-Back" for the same muscle; matching
/// only the exact raw value would reject all but one. Matching is still an ALLOWLIST — an
/// unrecognised token fails rather than falling back to a default, because these feed the safety
/// filter.
public nonisolated enum CoachPlanTokens {

    /// Folds a raw token to its comparison form: lowercased, with spaces, hyphens, and underscores
    /// removed, so "upper back" / "upper-back" / "upperBack" all collapse together.
    public static func fold(_ raw: String) -> String {
        raw.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
    }

    /// FROZEN English aliases for ``MuscleGroup`` — never translate, never generate.
    ///
    /// These used to be read live off `MuscleGroup.displayName`. That was a display string acting
    /// as a wire-format parser allowlist, and it breaks in two directions the moment display
    /// localizes: a plan written today against "Upper Back" stops parsing on a translated device,
    /// and a plan a coach authored while their phone was in German becomes un-reimportable the
    /// moment anyone switches back to English. A parser's accepted vocabulary is a contract with
    /// every file already in the world, so it is pinned here as literals rather than derived.
    ///
    /// The strings are the English display names as of the fork. Entries are folded on comparison
    /// (see ``fold(_:)``), so "upper back", "Upper-Back", and "upperBack" all reach the same case.
    /// ADD to this table when a case is added; never edit or remove an existing line.
    private static let frozenMuscleAliases: [String: MuscleGroup] = [
        "chest": .chest, "upperback": .upperBack, "lats": .lats, "lowerback": .lowerBack,
        "traps": .traps, "frontdelts": .frontDelts, "sidedelts": .sideDelts,
        "reardelts": .rearDelts, "biceps": .biceps, "triceps": .triceps, "forearms": .forearms,
        "abs": .abs, "obliques": .obliques, "quads": .quads, "hamstrings": .hamstrings,
        "glutes": .glutes, "calves": .calves, "adductors": .adductors,
        "abductors": .abductors, "fullbody": .fullBody,
    ]

    /// FROZEN English aliases for ``Equipment`` — same contract as ``frozenMuscleAliases``.
    ///
    /// Equipment gates the safety filter (an exercise is only prescribable where its gear exists),
    /// so a token that stops parsing is not a cosmetic miss: the whole plan is rejected with an
    /// "Unknown equipment" error rather than quietly mis-prescribed, which is the right failure but
    /// still a plan the coach cannot deliver.
    private static let frozenEquipmentAliases: [String: Equipment] = [
        "barbell": .barbell, "dumbbell": .dumbbell, "machine": .machine, "cable": .cable,
        "bodyweight": .bodyweight, "kettlebell": .kettlebell, "band": .band, "bench": .bench,
        "cardio": .cardio, "none": Equipment.none,
    ]

    public static func muscle(_ raw: String) -> MuscleGroup? {
        let key = fold(raw)
        if let exact = MuscleGroup.allCases.first(where: { fold($0.rawValue) == key }) { return exact }
        if let byAlias = frozenMuscleAliases[key] { return byAlias }
        return MuscleGroup.fromLegacyString(raw.lowercased())
    }

    public static func equipment(_ raw: String) -> Equipment? {
        let key = fold(raw)
        if let exact = Equipment.allCases.first(where: { fold($0.rawValue) == key }) { return exact }
        return frozenEquipmentAliases[key]
    }

    public static func movementPattern(_ raw: String) -> MovementPattern? {
        let key = fold(raw)
        return MovementPattern.allCases.first(where: { fold($0.rawValue) == key })
    }

    public static func inputKind(_ raw: String) -> ExerciseInputKind? {
        switch fold(raw) {
        case "strength": .strength
        case "treadmill": .treadmill
        // Spelled out: in an `ExerciseInputKind?` context a bare `.none` resolves to
        // `Optional.none`, which silently turned the vocabulary's own "none" token into a
        // miss (and so into the `.strength` fallback) instead of the no-input kind it names.
        case "none": ExerciseInputKind.none
        default: nil
        }
    }

    public static var muscleVocabulary: String {
        MuscleGroup.allCases.map(\.rawValue).joined(separator: ", ")
    }
    public static var equipmentVocabulary: String {
        Equipment.allCases.map(\.rawValue).joined(separator: ", ")
    }
    public static var movementVocabulary: String {
        MovementPattern.allCases.map(\.rawValue).joined(separator: ", ")
    }
    public static var sessionKindVocabulary: String {
        SessionKind.allCases.map(\.rawValue).joined(separator: ", ")
    }
    /// Every activity a cardio, sport or class session can be.
    public static var activityVocabulary: String {
        WorkoutActivityType.allCases.map(\.rawValue).joined(separator: ", ")
    }
}

// MARK: - Limits

/// The hard bounds a decoded plan must satisfy.
///
/// Enforced during decode where they bound memory (collection counts) and in ``CoachPlan/validate(knownExerciseNames:)``
/// where they bound sense (set counts, name lengths). `maxDays` is the spec's own 1-30 range (§3.5).
public nonisolated enum CoachPlanLimits {
    public static let maxDays = 30
    public static let maxSessionsPerDay = 4
    public static let maxExercisesPerSession = 20
    public static let maxNewExercises = 60
    /// Upper bound on edits to already-planned workouts in one paste. Generous enough to rework a
    /// full month (a 30-day plan with a workout most days), bounded so a runaway blob can't be held.
    public static let maxEdits = 60
    public static let maxSets = 20
    /// The rest a plan may prescribe, in seconds. The ONE place it is set: what is read, clamped, written
    /// into a plan's line and carried to the guided run all go by it. 0 is a real answer, "no rest": a
    /// back-to-back pair needs it.
    ///
    /// Settled by the owner on 2026-12-24: 0 to 900, as the wire has always had it. It is wider than the
    /// runner's own editor (``WorkoutRestGuidance/editableRange``, 20 to 300), which is unchanged: a coach's
    /// rest is honoured as sent until the person edits it.
    public static let restRange: ClosedRange<Int> = 0...900
    public static let maxNameCharacters = 80
    /// One free-text field: the plan's notes, a session's notes or description, an exercise's guidance.
    /// Long enough for a page of coaching (it was 500 until 2026-12-18, which real plans ran past);
    /// ``maxPastedBytes`` still bounds the plan as a whole.
    public static let maxTextCharacters = 5_000
    /// Upper bound on the pasted text itself, checked before any JSON parsing is attempted.
    public static let maxPastedBytes = 512 * 1024
}

// MARK: - Errors and issues

/// A structural failure that stops a plan being decoded at all.
///
/// Distinct from ``CoachPlanIssue``: these abort the decode (the blob is too big or too deep to
/// hold), whereas issues are collected and shown together on the review screen.
public nonisolated enum CoachPlanDecodeError: Error, Equatable, Sendable {
    case tooManyDays(Int)
    case tooManySessions(dayIndex: Int, count: Int)
    case tooManyExercises(sessionTitle: String, count: Int)
    case tooManyNewExercises(Int)
    case tooManyEdits(Int)
    /// A new-exercise definition listed more muscle tokens than the vocabulary has muscles.
    case tooManyMuscles(exerciseName: String, count: Int)

    /// The `sessionTitle` an over-long change to a planned workout reports when it carries no title.
    /// A token, not copy: ``message`` draws its own whole sentence for it.
    public static let unnamedEditTitle = "an edit"

    /// Copy shown to the user; every case names the actual number so the message is checkable.
    /// Localized through `CoachPlanIssueCopy` (2026-10-20).
    public var message: String {
        switch self {
        case .tooManyDays(let n):
            CoachPlanIssueCopy.tooManyDays(n)
        case .tooManySessions(let dayIndex, let count):
            CoachPlanIssueCopy.tooManySessions(dayIndex: dayIndex, count: count)
        case .tooManyExercises(let title, let count):
            CoachPlanIssueCopy.tooManyExercises(sessionTitle: title, count: count)
        case .tooManyNewExercises(let n):
            CoachPlanIssueCopy.tooManyNewExercises(n)
        case .tooManyEdits(let n):
            CoachPlanIssueCopy.tooManyEdits(n)
        case .tooManyMuscles(let exerciseName, let count):
            CoachPlanIssueCopy.tooManyMuscles(exerciseName: exerciseName, count: count)
        }
    }
}

/// One problem found while validating a decoded plan.
///
/// Collected rather than thrown so the review screen can list everything wrong with a pasted plan
/// at once — a paste-and-fix loop where each attempt reveals one more problem is a bad experience
/// and encourages people to stop reading the errors.
public nonisolated struct CoachPlanIssue: Error, Equatable, Sendable, Identifiable {
    /// What sort of problem an issue describes, which also decides whether it blocks the import
    /// (see ``CoachPlanIssue/isBlocking``).
    public enum Kind: Equatable, Sendable {
        /// The plan can't be imported at all until this is fixed.
        case blocking
        /// An exercise name is used but never defined and isn't in the catalog.
        case undefinedExercise
        /// An edit targets a planned workout that can't be changed — gone, already done, or in the past.
        case unresolvableEdit
        /// A ``CoachExerciseDefinition`` is unusable.
        case invalidExerciseDefinition
        /// A muscle / equipment / movement token didn't match Fernlet's vocabulary.
        case unknownToken
        /// A value was out of range and was clamped; the plan is still importable.
        case clamped
    }

    public var id = UUID()
    public var kind: Kind
    /// What the issue is about — an exercise or session name — for grouping in the UI. Never drawn,
    /// so its fallbacks ("a planned workout", "Day 3") stay English.
    public var subject: String
    /// The sentence the review screen shows, localized (`CoachPlanIssueCopy`).
    public var detail: String

    public init(id: UUID = UUID(), kind: Kind, subject: String, detail: String) {
        self.id = id
        self.kind = kind
        self.subject = subject
        self.detail = detail
    }

    /// Whether this issue stops the import. Clamps are advisory; everything else is fatal, because
    /// each remaining kind means Fernlet would have to guess at a training instruction.
    public var isBlocking: Bool { kind != .clamped }
}

// MARK: - Validation

extension CoachPlan {

    /// Checks everything decode deliberately didn't: version, day numbering, set/rest sanity, and —
    /// the load-bearing one — that every prescribed exercise either exists in `knownExerciseNames`
    /// or is defined in ``newExercises``.
    ///
    /// - Parameter knownExerciseNames: the names the user's catalog already has (base + custom),
    ///   which the caller supplies so this type stays free of any catalog or bundle dependency.
    /// - Returns: every issue found, blocking ones included. An empty result means the plan is
    ///   importable as-is; `.clamped` issues alone still mean importable, with the noted adjustments.
    public func validate(knownExerciseNames: Set<String>) -> [CoachPlanIssue] {
        let envelope = envelopeIssues()
        guard !envelope.stop else { return envelope.issues }

        // Definitions must resolve before the undefined-name check, so a name that IS defined but
        // whose definition is broken reports the real problem rather than "undefined exercise".
        let (definedNames, definitionIssues) = resolvedDefinitionNames()
        return envelope.issues
            + textLengthIssues()
            + dayIssues()
            + definitionIssues
            + editIssues()
            + undefinedNameIssues(known: knownExerciseNames, defined: definedNames)
    }

    /// Envelope checks: schema version, format tag, emptiness, day count. `stop` is `true` when the
    /// plan is unreadable enough that every later pass would be guesswork.
    private func envelopeIssues() -> (issues: [CoachPlanIssue], stop: Bool) {
        if schemaVersion > CoachPlan.newestReadableSchemaVersion {
            // A newer schema means every other check is guesswork — stop here rather than
            // producing a misleading list of "problems" caused by fields this build can't read.
            return ([.init(kind: .blocking, subject: title,
                           detail: CoachPlanIssueCopy.newerFormat(schemaVersion))],
                    true)
        }
        if format != CoachPlan.formatTag {
            return ([.init(kind: .blocking, subject: title,
                           detail: CoachPlanIssueCopy.notAFernletPlan)], true)
        }
        // A plan may legitimately carry NO new days — "adjust what I already have" is a whole plan
        // on its own. Only a paste that proposes nothing at all is empty.
        if days.isEmpty && edits.isEmpty {
            return ([.init(kind: .blocking, subject: title,
                           detail: CoachPlanIssueCopy.planIsEmpty)], true)
        }
        if days.count > CoachPlanLimits.maxDays {
            return ([.init(kind: .blocking, subject: title,
                           detail: CoachPlanIssueCopy.tooManyDays(days.count))],
                    false)
        }
        return ([], false)
    }

    /// Enforces ``CoachPlanLimits/maxNameCharacters`` and ``CoachPlanLimits/maxTextCharacters`` on
    /// every free-text field the plan carries (R5: the plan is untrusted pasted text, and these
    /// strings are projected into `PlannedWorkout` rows in the synced blob, so an unbounded `notes`
    /// would be persisted and synced forever).
    private func textLengthIssues() -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        issues += Self.nameIssues(title, subject: title, field: .planTitle)
        issues += Self.nameIssues(coachDisplayName, subject: title, field: .coachName)
        issues += Self.textIssues(notes, subject: title, field: .planNotes)
        for day in days {
            let label = day.title.isEmpty ? "Day \(day.dayIndex)" : day.title
            issues += Self.nameIssues(day.title, subject: label, field: .dayTitle)
            for session in day.sessions {
                issues += Self.sessionTextIssues(session, label: label)
            }
        }
        for edit in edits {
            let label = edit.title ?? "a planned workout"
            issues += Self.nameIssues(edit.title, subject: label, field: .workoutTitle)
            issues += Self.textIssues(edit.notes, subject: label, field: .notes)
            issues += Self.textIssues(edit.conditioning, subject: label, field: .conditioning)
            for exercise in edit.exercises ?? [] {
                issues += Self.exerciseTextIssues(exercise)
            }
        }
        return issues
    }

    /// Free-text length checks for one session and its exercises.
    private static func sessionTextIssues(_ session: CoachSession, label: String) -> [CoachPlanIssue] {
        var issues = nameIssues(session.title, subject: label, field: .sessionTitle)
        issues += textIssues(session.notes, subject: label, field: .sessionNotes)
        issues += textIssues(session.conditioning, subject: label, field: .conditioning)
        for exercise in session.exercises {
            issues += exerciseTextIssues(exercise)
        }
        return issues
    }

    /// Free-text length checks for one prescribed exercise.
    private static func exerciseTextIssues(_ exercise: CoachExercise) -> [CoachPlanIssue] {
        let subject = exercise.name.isEmpty ? "an exercise" : exercise.name
        var issues = nameIssues(exercise.name, subject: subject, field: .exerciseName)
        issues += textIssues(exercise.reps, subject: subject, field: .reps)
        issues += textIssues(exercise.guidance, subject: subject, field: .guidance)
        return issues
    }

    /// A blocking issue when `value` exceeds ``CoachPlanLimits/maxNameCharacters``.
    private static func nameIssues(_ value: String?, subject: String, field: CoachPlanTextField) -> [CoachPlanIssue] {
        guard let value, value.count > CoachPlanLimits.maxNameCharacters else { return [] }
        return [.init(kind: .blocking, subject: subject,
                      detail: CoachPlanIssueCopy.tooLong(field, count: value.count, limit: CoachPlanLimits.maxNameCharacters))]
    }

    /// A blocking issue when `value` exceeds ``CoachPlanLimits/maxTextCharacters``.
    private static func textIssues(_ value: String?, subject: String, field: CoachPlanTextField) -> [CoachPlanIssue] {
        guard let value, value.count > CoachPlanLimits.maxTextCharacters else { return [] }
        return [.init(kind: .blocking, subject: subject,
                      detail: CoachPlanIssueCopy.tooLong(field, count: value.count, limit: CoachPlanLimits.maxTextCharacters))]
    }

    /// Day numbering, duplicate days, empty non-rest days, and the per-session checks.
    private func dayIssues() -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        var seenIndices = Set<Int>()
        for day in days {
            let label = day.title.isEmpty ? "Day \(day.dayIndex)" : day.title
            if day.dayIndex < 1 || day.dayIndex > CoachPlanLimits.maxDays {
                issues.append(.init(kind: .blocking, subject: label,
                                    detail: CoachPlanIssueCopy.dayOutOfRange(day.dayIndex)))
            } else if !seenIndices.insert(day.dayIndex).inserted {
                issues.append(.init(kind: .blocking, subject: "Day \(day.dayIndex)",
                                    detail: CoachPlanIssueCopy.dayRepeated(day.dayIndex)))
            }
            if !day.isRestDay && day.sessions.isEmpty {
                issues.append(.init(kind: .clamped, subject: label,
                                    detail: CoachPlanIssueCopy.dayTreatedAsRest(day.dayIndex)))
            }
            for session in day.sessions {
                issues.append(contentsOf: Self.validate(session: session, dayIndex: day.dayIndex))
            }
        }
        return issues
    }

    /// Resolves every ``newExercises`` definition, returning the normalized names that resolved and
    /// an issue for each that did not.
    private func resolvedDefinitionNames() -> (names: Set<String>, issues: [CoachPlanIssue]) {
        var definedNames = Set<String>()
        var issues: [CoachPlanIssue] = []
        for definition in newExercises {
            switch definition.resolved() {
            case .success(let target):
                definedNames.insert(CoachPlan.normalizedName(target.name))
            case .failure(let issue):
                issues.append(issue)
            }
        }
        return (definedNames, issues)
    }

    /// Edit shape. Whether a target actually EXISTS is checked store-side (this type has no view of
    /// the user's calendar); what's checkable here is that the instruction is coherent.
    private func editIssues() -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        var seenTargets = Set<UUID>()
        for edit in edits {
            let label = edit.title ?? "a planned workout"
            guard let action = edit.resolvedAction else {
                issues.append(.init(kind: .unknownToken, subject: label,
                                    detail: CoachPlanIssueCopy.unknownChangeType(edit.action)))
                continue
            }
            if !seenTargets.insert(edit.targetID).inserted {
                issues.append(.init(kind: .blocking, subject: label,
                                    detail: CoachPlanIssueCopy.duplicateChangeTarget))
            }
            issues.append(contentsOf: Self.editContentIssues(edit, action: action, label: label))
        }
        return issues
    }

    /// The per-edit content checks: a replacement must say what it becomes, a no-op change is
    /// skipped, and each replacement exercise needs a name and a sane set count.
    private static func editContentIssues(_ edit: CoachPlanEdit, action: CoachPlanEditAction,
                                          label: String) -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        if action == .replace, (edit.exercises ?? []).isEmpty, (edit.conditioning ?? "").isEmpty, edit.activity == nil {
            issues.append(.init(kind: .blocking, subject: label,
                                detail: CoachPlanIssueCopy.replacementListsNothing))
        }
        if action != .delete, edit.exercises == nil, edit.title == nil, edit.notes == nil,
           edit.kind == nil, edit.conditioning == nil, !edit.changesActivity {
            issues.append(.init(kind: .clamped, subject: label,
                                detail: CoachPlanIssueCopy.changeAltersNothing(title: edit.title)))
        }
        for exercise in edit.exercises ?? [] {
            if exercise.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.init(kind: .blocking, subject: label,
                                    detail: CoachPlanIssueCopy.changeHasUnnamedExercise(title: edit.title)))
            }
            if exercise.sets < 1 || exercise.sets > CoachPlanLimits.maxSets {
                issues.append(.init(kind: .clamped, subject: exercise.name,
                                    detail: CoachPlanIssueCopy.setsClamped(name: exercise.name, sets: exercise.sets)))
            }
        }
        return issues
    }

    /// Names the plan prescribes that neither the user's catalog nor the plan itself defines.
    private func undefinedNameIssues(known knownExerciseNames: Set<String>,
                                     defined definedNames: Set<String>) -> [CoachPlanIssue] {
        let known = Set(knownExerciseNames.map(CoachPlan.normalizedName))
        return prescribedExerciseNames.compactMap { name in
            let key = CoachPlan.normalizedName(name)
            guard !known.contains(key), !definedNames.contains(key) else { return nil }
            return .init(kind: .undefinedExercise, subject: name,
                         detail: CoachPlanIssueCopy.undefinedExercise(name))
        }
    }

    /// Per-session checks: a title, and set/rep/rest values that mean something.
    private static func validate(session: CoachSession, dayIndex: Int) -> [CoachPlanIssue] {
        var issues: [CoachPlanIssue] = []
        let label = session.title.isEmpty ? "Day \(dayIndex) session" : session.title

        if SessionKind(rawValue: session.kind) == nil {
            issues.append(.init(kind: .clamped, subject: label,
                                detail: CoachPlanIssueCopy.unknownSessionKind(session.kind)))
        }
        // A session with no exercises, no conditioning descriptor and no activity prescribes nothing at all.
        if session.exercises.isEmpty && (session.conditioning?.isEmpty ?? true) && session.activityTarget == nil {
            issues.append(.init(kind: .blocking, subject: label,
                                detail: CoachPlanIssueCopy.sessionPrescribesNothing(title: session.title, dayIndex: dayIndex)))
        }
        for exercise in session.exercises {
            let name = exercise.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty {
                issues.append(.init(kind: .blocking, subject: label, detail: CoachPlanIssueCopy.sessionHasUnnamedExercise(title: session.title, dayIndex: dayIndex)))
                continue
            }
            if exercise.sets < 1 || exercise.sets > CoachPlanLimits.maxSets {
                issues.append(.init(kind: .clamped, subject: name,
                                    detail: CoachPlanIssueCopy.setsClamped(name: name, sets: exercise.sets)))
            }
            if exercise.reps.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.init(kind: .blocking, subject: name, detail: CoachPlanIssueCopy.exerciseHasNoReps(name)))
            }
            if let rest = exercise.restSeconds, !CoachPlanLimits.restRange.contains(rest) {
                issues.append(.init(kind: .clamped, subject: name,
                                    detail: CoachPlanIssueCopy.restClamped(name: name, seconds: rest)))
            }
        }
        return issues
    }
}
