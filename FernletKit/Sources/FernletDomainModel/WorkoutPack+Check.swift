// WorkoutPack+Check.swift
// FernletDomainModel — the rules a workout pack must meet before the app takes any of it (WorkoutPack/
// README.md, "Rules"). The same rules as Scripts/workout-pack/validate, for the parts this build reads.

import Foundation

/// The checks ``WorkoutPack/load(from:localizations:)`` runs. Each throws a ``WorkoutPackError`` on
/// the first fault it finds.
nonisolated enum WorkoutPackCheck {
    /// The manifest's names: as many as it says, at most ``WorkoutPack/maxExercises``, none empty, and
    /// no two the same once case and spacing are ignored (rule 1).
    static func names(_ names: [String], count: Int) throws {
        guard names.count == count, !names.isEmpty, names.count <= WorkoutPack.maxExercises else {
            throw WorkoutPackError.names("count \(names.count) of \(count)")
        }
        let keys = Set(names.map(WorkoutExerciseCatalog.foldedName))
        guard keys.count == names.count, !keys.contains("") else { throw WorkoutPackError.names("repeated") }
    }

    /// A downloaded pack's names: every name the bundled copy holds, spelled the same. Names are the
    /// identity of plans, logs and progression, so a pack may add them, never rename or drop one.
    static func keepsNames(_ bundled: [String], in names: [String]) throws {
        let held = Set(names)
        if let gone = bundled.first(where: { !held.contains($0) }) { throw WorkoutPackError.nameGone(gone) }
    }

    /// A downloaded pack's name and id pairs: every bundled exercise keeps its animation id, and no bundled id
    /// goes to another exercise. The stored name and the id both mean the one exercise for good.
    static func keepsIDs(_ bundled: [WorkoutPackAnimation], in animations: [WorkoutPackAnimation]) throws {
        let ids = Dictionary(animations.map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first })
        if let moved = bundled.first(where: { ids[$0.name] != $0.id }) { throw WorkoutPackError.idChanged(moved.name) }
        var owners: [String: String] = [:]
        for animation in animations {
            if let owner = owners[animation.id] {
                throw WorkoutPackError.idChanged("\(animation.id): \(owner), \(animation.name)")
            }
            owners[animation.id] = animation.name
        }
    }

    /// The English drawn names and the former ones: each means one exercise. None is another exercise's stored,
    /// drawn or former name once case and spacing are ignored, and former names are keyed by names the pack
    /// holds, none empty, a bounded few per exercise.
    static func drawnNames(_ entries: [WorkoutPackHowTo], english: [String: String],
                           formerNames: [String: [String]], names: [String]) throws {
        let known = Set(names)
        if let stray = formerNames.first(where: { name, former in
            !known.contains(name) || former.isEmpty || former.count > WorkoutPack.maxAliasesPerExercise
                || former.contains { WorkoutExerciseCatalog.foldedName($0).isEmpty }
        }) { throw WorkoutPackError.drawnName(stray.key) }
        var owners = Dictionary(names.map { (WorkoutExerciseCatalog.foldedName($0), $0) }, uniquingKeysWith: { first, _ in first })
        for entry in entries {
            let drawn = english["exercise.\(entry.keyStem).name"] ?? entry.name
            for spelling in [drawn] + (formerNames[entry.name] ?? []) {
                let key = WorkoutExerciseCatalog.foldedName(spelling)
                if let owner = owners[key], owner != entry.name {
                    throw WorkoutPackError.drawnName("\(spelling): \(owner), \(entry.name)")
                }
                owners[key] = entry.name
            }
        }
    }

    /// The manifest lists a motion and a still per figure for every animation row.
    static func media(_ animations: [WorkoutPackAnimation], manifest: WorkoutPackManifest) throws {
        let listed = Set((manifest.files + manifest.stills).map(\.path))
        for animation in animations {
            let paths = ["\(WorkoutPack.motionsFolder)/\(animation.id).json"]
                + WorkoutPack.figures.map { "\(WorkoutPack.stillsFolder)/\($0)/\(animation.id).png" }
            if let missing = paths.first(where: { !listed.contains($0) }) { throw WorkoutPackError.unreadable(missing) }
        }
    }

    /// The catalog rows: one per name, in order, every token one this build knows.
    static func exercises(_ data: Data, names: [String]) throws -> [ExerciseTarget] {
        // The tokens first, as plain strings: `ExerciseTarget` decodes some of them strictly, and an
        // unknown one should be refused as a token, not as an unreadable file.
        let tokens: [WorkoutPackTokenRow]
        do {
            tokens = try JSONDecoder().decode([WorkoutPackTokenRow].self, from: data)
        } catch {
            throw WorkoutPackError.unreadable(WorkoutPack.exercisesFile)
        }
        guard tokens.map(\.name) == names else { throw WorkoutPackError.names(WorkoutPack.exercisesFile) }
        for row in tokens {
            if let unknown = row.unknownToken { throw WorkoutPackError.token("\(row.name): \(unknown)") }
        }
        do {
            return try JSONDecoder().decode([ExerciseTarget].self, from: data)
        } catch {
            throw WorkoutPackError.unreadable(WorkoutPack.exercisesFile)
        }
    }

    /// The aliases: keyed by names the pack holds, none empty, a bounded few per exercise.
    static func aliases(_ aliases: [String: [String]], names: [String]) throws {
        let known = Set(names)
        for (name, values) in aliases {
            guard known.contains(name) else { throw WorkoutPackError.alias(name) }
            guard !values.isEmpty, values.count <= WorkoutPack.maxAliasesPerExercise,
                  !values.contains(where: \.isEmpty) else { throw WorkoutPackError.alias(name) }
        }
    }

    /// The how-to entries: each for a name the pack holds, once, with 3 to 5 cues, and English text
    /// for every key.
    static func howTo(_ entries: [WorkoutPackHowTo], names: [String], english: [String: String]) throws {
        let known = Set(names)
        var seen = Set<String>()
        for entry in entries {
            guard known.contains(entry.name), seen.insert(entry.name).inserted, !entry.keyStem.isEmpty,
                  (ExerciseHowToCatalog.minCues...ExerciseHowToCatalog.maxCues).contains(entry.cues) else {
                throw WorkoutPackError.howTo(entry.name)
            }
            if let missing = entry.textKeys.first(where: { (english[$0] ?? "").isEmpty }) {
                throw WorkoutPackError.howTo("no English for \(missing)")
            }
        }
    }
}

/// A catalog row's tokens, read as plain strings so a token this build does not know is seen, not
/// skipped. `ExerciseTarget`'s own decoding is lenient on purpose (a newer build's saved rows still
/// open); a pack is held to the stricter rule (WorkoutPack/README.md, rule 3).
nonisolated struct WorkoutPackTokenRow: Decodable, Sendable {
    let name: String
    let primaryMuscles: [String]?
    let secondaryMuscles: [String]?
    let equipment: String?
    let movementPattern: String?
    let inputKind: String?
    let plane: String?
    let modality: String?
    let difficulty: Int?
    let measure: String?
    let alternativeEquipment: [String]?
    let requiredGear: [String]?
    let areaLoads: [String: String]?
    let tempoStart: String?
    let tempoWords: String?

    /// The first token in the row this build does not know, or nil.
    var unknownToken: String? {
        let checks: [(String?, (String) -> Bool)] = [
            (equipment, { Equipment(rawValue: $0) != nil }),
            (movementPattern, { MovementPattern(rawValue: $0) != nil }),
            (inputKind, { ExerciseInputKind(rawValue: $0) != nil }),
            (plane, { MovementPlane(rawValue: $0) != nil }),
            (modality, { ExerciseModality(rawValue: $0) != nil }),
            (measure, { ExerciseMeasure(rawValue: $0) != nil }),
            (tempoStart, { LiftTempoStyle.Start(rawValue: $0) != nil }),
            (tempoWords, { LiftTempoStyle.Words(rawValue: $0) != nil }),
        ]
        if let bad = checks.first(where: { token, known in token.map { !known($0) } ?? false }) { return bad.0 }
        if let difficulty, ExerciseDifficulty(rawValue: difficulty) == nil { return String(difficulty) }
        let muscles = (primaryMuscles ?? []) + (secondaryMuscles ?? [])
        if let bad = muscles.first(where: { MuscleGroup(rawValue: $0) == nil }) { return bad }
        if let bad = (alternativeEquipment ?? []).first(where: { Equipment(rawValue: $0) == nil }) { return bad }
        if let bad = (requiredGear ?? []).first(where: { GymEquipment(rawValue: $0) == nil }) { return bad }
        if let bad = (areaLoads ?? [:]).first(where: { BodyArea(rawValue: $0.key) == nil || AreaLoad(rawValue: $0.value) == nil }) {
            return "\(bad.key)=\(bad.value)"
        }
        return nil
    }
}
