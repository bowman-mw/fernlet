// ExerciseHowTo.swift
// FernletDomainModel — the bundled how-to text for every catalog exercise, and the one lookup that
// draws an exercise's FROZEN catalog name in the user's language.
//
// The entries and their text are served from the workout pack (`HowTo-v1.json` and `Text-v1/<language>.json`,
// WorkoutPack/README.md), read through ``WorkoutPack/served``: the one sanctioned lookup of display text
// outside a string catalog (LocalizationBoundaryTests, part J).

import Foundation

/// How to do one catalog exercise: its display name, three to five short cues, one common mistake
/// and one easier version, all localized.
///
/// Keyed by ``name``, the FROZEN catalog name (``ExerciseTarget/name``), which is never translated:
/// plans, logs, history, progression keys, exports, AI prompts and the coach-plan wire all carry it.
/// ``displayName`` is the only half a screen draws. In English the two are the same text, save one:
/// the bodyweight "Calf raise" draws as "Calf raise (body weight)" (2026-11-13), so it reads apart
/// from the machine's Standing calf raise; a translation changes only ``displayName``. Every string is the
/// workout pack's text under `exercise.<keyStem>.` (`.name`, `.cue1`…`.cue5`, `.mistake`, `.easier`), where
/// ``keyStem`` is ``name`` in lower camel case ("Farmer's carry" → `farmersCarry`).
///
/// Stretches and timed holds also say where the stretch or effort is felt and how to breathe. The one
/// safety line ("stop if you feel sharp pain") belongs to the sheet that shows this, not to each
/// entry. Display only: nothing persists, exports, prompts with or matches against these strings.
public nonisolated struct ExerciseHowTo: Equatable, Sendable {
    /// The frozen catalog name this entry belongs to. Never localized.
    public let name: String
    /// The stem of every catalog key this entry resolves (`exercise.<keyStem>.cue1`).
    public let keyStem: String
    /// The name a screen draws for the exercise, in the user's language.
    public let displayName: String
    /// Three to five short setup and execution cues, in the order they happen.
    public let cues: [String]
    /// The one common mistake to watch for.
    public let mistake: String
    /// One easier version (for a stretch, a gentler one).
    public let easier: String
}

/// The bundled how-to entries (served by the workout pack), keyed by frozen catalog name, and the
/// display-name lookup.
///
/// The ONE place a frozen exercise name becomes the name a screen draws (``displayName(for:)``): the
/// plan card, the guided runner and its spoken transitions, the editor, exercise history, the
/// pickers, and the Live Activity (through the name the app bakes into the run state). The engine,
/// logs, history keys, exports, AI prompts and wire formats keep the frozen name, so a translated
/// display name can never re-identify an exercise or orphan its progression.
///
/// Matching is EXACT on the frozen spelling, like `StoredWorkoutName`: a name the user typed
/// differently ("bench press") is the user's own text and draws as typed, and a custom exercise
/// draws its own name. The one other match is a name Fernlet itself drew, today's English one or a
/// former one (``WorkoutExerciseCatalog/storedName(for:)``), which draws as the exercise does now. The table resolves once per process, on first use; the process restarts when
/// the device language changes, so it never holds a stale language.
public nonisolated enum ExerciseHowToCatalog {
    /// The fewest cues an entry carries.
    public static let minCues = 3
    /// The most cues an entry carries.
    public static let maxCues = ExerciseHowToBounds.maxSteps

    /// Every entry, in the workout pack's order (the catalog's), its text in
    /// the language this module's strings resolve in. Empty when the build carries no pack.
    public static var allEntries: [ExerciseHowTo] {
        guard let pack = WorkoutPack.served else { return [] }
        return entries(from: pack)
    }

    /// The entries `pack` serves, each string its text in the pack's language, else English.
    public static func entries(from pack: WorkoutPackContents) -> [ExerciseHowTo] {
        pack.howTo.map { entry in
            let stem = "exercise.\(entry.keyStem)"
            return ExerciseHowTo(
                name: entry.name, keyStem: entry.keyStem, displayName: pack.text("\(stem).name"),
                cues: entry.textKeys.filter { $0.hasPrefix("\(stem).cue") }.map(pack.text),
                mistake: pack.text("\(stem).mistake"), easier: pack.text("\(stem).easier"))
        }
    }

    /// The entries by frozen name, resolved once. A duplicate name keeps its first entry (a test pins
    /// that there is none) rather than trapping.
    private static let entriesByName: [String: ExerciseHowTo] = Dictionary(
        allEntries.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })

    /// The how-to entry for the exercise stored as `name`, or nil when the catalog has none (a custom
    /// exercise, a cardio descriptor line, a name typed another way).
    public static func entry(for name: String) -> ExerciseHowTo? {
        guard !name.isEmpty else { return nil }
        return entriesByName[name] ?? entriesByName[WorkoutExerciseCatalog.storedName(for: name)]
    }

    /// The name a screen draws for an exercise stored as `name`: its localized display name when
    /// `name` is a bundled catalog name or one a screen drew, else `name` unchanged. Display only — never persist, export,
    /// prompt with or match against what this returns.
    public static func displayName(for name: String) -> String {
        entry(for: name)?.displayName ?? name
    }
}

extension ExerciseTarget {
    /// The name a screen draws for this exercise (``ExerciseHowToCatalog/displayName(for:)``). Display
    /// only: matching, storage and prompts keep ``name``.
    public var displayName: String { ExerciseHowToCatalog.displayName(for: name) }
}

extension CoachExercise {
    /// ``line`` with the coach's name for the exercise, else its drawn name, and its cues in the app's language, for a screen to draw. ``line``
    /// is what a plan stores, and keeps the frozen name.
    public var displayLine: String {
        plainLine(naming: coachName ?? ExerciseHowToCatalog.displayName(for: name))
            + (restToSay.map(WorkoutPacingCue.displayedRest) ?? "")
            + (switchToSay.map(WorkoutPacingCue.displayedChange) ?? "") + (dropSet?.displayedCue ?? "")
            + (superset.map(WorkoutSupersets.displayedCue) ?? "")
    }
}

extension PrescribedExercise {
    /// The name a screen draws for this step (``ExerciseHowToCatalog/displayName(for:)``). Display
    /// only: the plan text, the log and the progression keys keep ``name``.
    public var displayName: String { ExerciseHowToCatalog.displayName(for: name) }

    /// ``line`` with the step's ``displayName`` in place of its frozen name, and its side and tag in the app's language, for
    /// screens only. ``line`` is the plan text the logged row stores and the history parser reads back, so it keeps the
    /// frozen name; this is never stored.
    public var displayLine: String {
        planLine(naming: displayName, side: \.displayName, tag: ExerciseResult.displayedCalibrationTag,
                 cue: WorkoutSupersets.displayedCue, drop: \.displayedCue)
    }
}
