import CryptoKit
import Foundation
import Testing
@testable import Fernlet
@testable import FernletDomainModel
@testable import FernletExerciseArt

/// The workout pack in the repo (`WorkoutPack/Workouts`, built by `Scripts/workout-pack/convert`) holds
/// exactly what the app bundles, and the app's playback of its baked motions draws as the live engine did.
///
/// Since build step 2 the app serves the pack's rows and text (WorkoutPackServingTests). These tests keep
/// the pack equal to what the app serves, its text equal to the translators' string catalog, and its
/// baked motions equal to the live engine: a translation or an engine change without re-running
/// `convert` fails here. The format is WorkoutPack/README.md.
struct WorkoutPackFormatTests {
    /// The most a body or prop point of the played-back pack may be off the live engine half-way between
    /// two baked frames (model units; the figure is about 110 tall). `convert` bakes every exercise at
    /// the fewest frames that keeps it within this (WorkoutPack/README.md, "Motions").
    static let blendTolerance = 0.5
    /// The most a point may be off at a baked frame: rounding to hundredths (√3 × 0.005 ≈ 0.0087).
    static let frameTolerance = 0.01

    static func packJSON(_ path: String) throws -> Any {
        try JSONSerialization.jsonObject(with: Data(contentsOf: RepoRoot.url("WorkoutPack/Workouts/\(path)")))
    }

    static func manifest() throws -> [String: Any] {
        try #require(try packJSON("Manifest-v1.json") as? [String: Any])
    }

    // MARK: - Catalog rows, animation rows, aliases

    @Test func catalogRowsAreWhatTheAppServes() throws {
        let packData = try Data(contentsOf: RepoRoot.url("WorkoutPack/Workouts/Exercises-v1.json"))
        let rows = try JSONDecoder().decode([ExerciseTarget].self, from: packData)
        #expect(rows.count == WorkoutPackPins.exerciseCount)
        #expect(rows == WorkoutExerciseCatalog.baseExercises)
        let names = try #require(try Self.manifest()["names"] as? [String])
        #expect(names == WorkoutExerciseCatalog.baseExercises.map(\.name))
        #expect(try Self.manifest()["exerciseCount"] as? Int == names.count)
    }

    @Test func animationRowsAreWhatTheAppServes() throws {
        let rows = try ExerciseAnimationCatalog.decodeRows(Data(contentsOf: RepoRoot.url("WorkoutPack/Workouts/Animations-v1.json")))
        #expect(ExerciseAnimationCatalog.keyed(rows) == ExerciseAnimationCatalog.entries)
    }

    @Test func aliasesAreWhatTheAppServes() throws {
        let aliases = try #require(try Self.packJSON("Aliases-v1.json") as? [String: [String]])
        #expect(!aliases.isEmpty)
        #expect(aliases == WorkoutExerciseCatalog.searchAliases)
    }

    /// No name a published pack (or the App Store app) carried is dropped or renamed.
    @Test func everyPublishedNameIsStillInThePack() throws {
        let names = Set(try #require(try Self.manifest()["names"] as? [String]))
        let folder = RepoRoot.url("WorkoutPack/Published")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("Manifest-") && $0.hasSuffix(".json") }
        #expect(!files.isEmpty)
        for file in files {
            let published = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(file)))
            for name in try #require((published as? [String: Any])?["names"] as? [String]) {
                #expect(names.contains(name), "\(name) was published in \(file) and is gone")
            }
        }
    }

    /// Every published name keeps the animation id it went out with (`Scripts/workout-pack/lock-names`), and
    /// every English name it was drawn by still finds it.
    @Test func everyPublishedNameKeepsItsIDAndDrawnNames() throws {
        let data = try Data(contentsOf: RepoRoot.url("WorkoutPack/Published/Names-v1.json"))
        let locks = try #require(try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]])
        let ids = Dictionary(uniqueKeysWithValues: try #require(WorkoutPack.bundled).animations.map { ($0.name, $0.id) })
        #expect(locks.count >= 219)
        for (name, lock) in locks {
            #expect(ids[name] == lock["id"] as? String, "\(name) changed its id")
            for drawn in try #require(lock["drawn"] as? [String]) {
                #expect(WorkoutExerciseCatalog.exercise(named: drawn)?.name == name, "\(drawn) no longer finds \(name)")
            }
        }
    }

    /// The validator's token lists are this build's enums, so a pack can carry no token the app cannot decode.
    @Test func validatorTokensAreTheDomainEnums() throws {
        let data = try Data(contentsOf: RepoRoot.url("Scripts/workout-pack/tokens.json"))
        let tokens = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        func list(_ key: String) -> [String] { tokens[key] as? [String] ?? [] }
        #expect(list("muscle") == MuscleGroup.allCases.map(\.rawValue))
        #expect(list("equipment") == Equipment.allCases.map(\.rawValue))
        #expect(list("movementPattern") == MovementPattern.allCases.map(\.rawValue))
        #expect(list("plane") == MovementPlane.allCases.map(\.rawValue))
        #expect(list("modality") == ExerciseModality.allCases.map(\.rawValue))
        #expect(list("gear") == GymEquipment.allCases.map(\.rawValue))
        #expect(list("bodyArea") == BodyArea.allCases.map(\.rawValue))
        #expect(list("areaLoad") == AreaLoad.allCases.map(\.rawValue))
        #expect(list("tempoStart") == LiftTempoStyle.Start.allCases.map(\.rawValue))
        #expect(list("tempoWords") == LiftTempoStyle.Words.allCases.map(\.rawValue))
        #expect(tokens["difficulty"] as? [Int] == ExerciseDifficulty.allCases.map(\.rawValue))
        #expect(list("inputKind").allSatisfy { ExerciseInputKind(rawValue: $0) != nil } && list("inputKind").count == 4)
        #expect(list("measure").allSatisfy { ExerciseMeasure(rawValue: $0) != nil } && list("measure").count == 2)
    }

    // MARK: - How-to text

    /// The pack's how-to entries are the served ones (name, key stem, cue count), its text for every
    /// language is what the how-to text's string catalog (WorkoutPack/ExerciseText.xcstrings) holds under the
    /// same keys, and its English is what the live entries read.
    @Test func howToTextRoundTripsTheStringCatalog() throws {
        let entries = try #require(try Self.packJSON("HowTo-v1.json") as? [[String: Any]])
        let byName = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            (entry["name"] as? String).map { ($0, entry) }
        })
        #expect(byName.count == ExerciseHowToCatalog.allEntries.count)
        let languages = try #require(try Self.manifest()["languages"] as? [String])
        var texts: [String: [String: String]] = [:]
        for language in languages {
            texts[language] = try #require(try Self.packJSON("Text-v1/\(language).json") as? [String: String])
        }
        for live in ExerciseHowToCatalog.allEntries {
            let entry = try #require(byName[live.name], "\(live.name) has no how-to in the pack")
            #expect(entry["keyStem"] as? String == live.keyStem)
            #expect(entry["cues"] as? Int == live.cues.count)
        }
        // Every language's text is what the translators' string catalog holds under the same keys.
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: RepoRoot.url("WorkoutPack/ExerciseText.xcstrings")))
        let strings = try #require((catalog as? [String: Any])?["strings"] as? [String: [String: Any]])
        for language in languages {
            for entry in entries {
                for key in Self.textKeys(entry) {
                    let unit = ((strings[key]?["localizations"] as? [String: Any])?[language] as? [String: Any])?["stringUnit"]
                    #expect(texts[language]?[key] == (unit as? [String: Any])?["value"] as? String, "\(language) \(key)")
                }
            }
        }
        // The entries as the app serves them in this process's language read the same text.
        let language = WorkoutPack.bundled?.language ?? "?"
        #expect(language == "en", "the suite runs in English, so the live entries check the pack's English text")
        for live in ExerciseHowToCatalog.allEntries {
            let stem = live.keyStem
            func text(_ part: String) -> String? { texts[language]?["exercise.\(stem).\(part)"] ?? texts["en"]?["exercise.\(stem).\(part)"] }
            #expect(live.displayName == text("name"))
            #expect(live.cues == (1...live.cues.count).compactMap { text("cue\($0)") })
            #expect(live.mistake == text("mistake") && live.easier == text("easier"), "\(live.name)")
        }
    }

    static func textKeys(_ entry: [String: Any]) -> [String] {
        let stem = entry["keyStem"] as? String ?? ""
        let cues = (1...max(1, entry["cues"] as? Int ?? 1)).map { "exercise.\(stem).cue\($0)" }
        return ["exercise.\(stem).name"] + cues + ["exercise.\(stem).mistake", "exercise.\(stem).easier"]
    }

    // MARK: - Baked motions against the live engine

    /// The motions were baked from the engine in the repository (WorkoutPack/Engine), unchanged.
    @Test func motionsWereBakedFromTheRepositorysEngine() throws {
        let hashes = try #require(try Self.manifest()["engine"] as? [String: String])
        for name in ["movements.js", "motion-engine.js"] {
            let digest = SHA256.hash(data: try Data(contentsOf: RepoRoot.url("WorkoutPack/Engine/\(name)")))
                .map { String(format: "%02x", $0) }.joined()
            #expect(hashes[name] == digest, "\(name) changed since the bake: run Scripts/workout-pack/convert")
        }
    }

    static let groups: [ClosedRange<Int>] = stride(from: 1, through: WorkoutPackPins.exerciseCount, by: 25).map { $0...min($0 + 24, WorkoutPackPins.exerciseCount) }

    /// The app's own player (`ExerciseAnimationMotion`, reading the repository's pack files) against the
    /// live engine: every baked frame is the engine's pose to the rounding, and playback (two frames
    /// blended, never across a cut) is within `blendTolerance` half-way between every two frames.
    @Test(arguments: groups)
    func bakedFramesPlayBackAsTheLiveEngine(numbers: ClosedRange<Int>) throws {
        let engine = try #require(ExerciseAnimationLiveEngine())
        var worstFrame = 0.0, worstBlend = 0.0
        for number in numbers {
            let id = String(format: "exercise-%03d", number)
            let player = try Self.motion(id)
            let steps = player.info.hold ? 1 : player.framesPerLoop
            for frame in 0...(player.info.hold ? 0 : steps) {
                let live = try #require(engine.pose(id, progress: Double(frame) / Double(steps)))
                let error = try Self.largestError(player.frames[frame], live)
                worstFrame = max(worstFrame, error)
                #expect(error <= Self.frameTolerance, "\(id) frame \(frame): \(error)")
            }
            for interval in 0..<(player.info.hold ? 0 : steps) {
                let progress = (Double(interval) + 0.5) / Double(steps)
                let live = try #require(engine.pose(id, progress: progress))
                let played = try #require(player.pose(at: progress))
                var error = try Self.largestError(played, live)
                if played.objects.count != live.objects.count {
                    // A scrolling prop leaves the scene inside this interval in the engine too: compare the
                    // body as played and the shapes with the neighbouring frame that has the same set.
                    let neighbours = [player.frames[interval], player.frames[interval + 1]]
                        .filter { $0.objects.count == live.objects.count }
                    error = try neighbours.map { try Self.largestError($0, live, bodyFrom: played) }.min() ?? .infinity
                }
                worstBlend = max(worstBlend, error)
                #expect(error <= Self.blendTolerance, "\(id) half-way after frame \(interval): \(error)")
            }
        }
        print("WorkoutPackFormat \(numbers): worst at a frame \(worstFrame), worst half-way \(worstBlend)")
    }

    /// The most the camera framed over the baked poses may differ from the one framed over the live
    /// engine's raw poses: in layout units for the centre (one is two pixels of the 640-wide canvas, so
    /// this is half a pixel), as a fraction for the scale. Measured 2026-12-21: 0.083 and 0.00034, the
    /// rounding of the framing poses to hundredths.
    static let cameraOffsetTolerance = 0.25
    static let cameraScaleTolerance = 0.001

    /// Camera and framing come from the baked poses as the engine's `framing` call did: the exercise
    /// fields equal the engine's, and the camera framed over the 49 baked framing poses is the engine's
    /// camera to the rounding, for every exercise.
    @Test func theCameraFramedOverBakedPosesIsTheEnginesCamera() throws {
        let engine = try #require(ExerciseAnimationLiveEngine())
        var worstOffset = 0.0, worstScale = 0.0
        for number in 1...WorkoutPackPins.exerciseCount {
            let id = String(format: "exercise-%03d", number)
            let motion = try Self.motion(id)
            let info = try #require(engine.exercise(id))
            #expect(motion.info.hold == info.hold && motion.info.viewPreset == info.viewPreset
                    && motion.info.viewElevation == info.viewElevation, "\(id) exercise fields")
            #expect(motion.framingPoses.count == 49, "\(id) framing poses")
            let baked = try #require(ExerciseAnimationCameraRig.frame(motion.info, poses: motion.framingPoses))
            let livePoses = try #require(engine.framingPoses(id))
            let live = try #require(ExerciseAnimationCameraRig.frame(info, poses: livePoses))
            let offset = max(abs(baked.x - live.x), abs(baked.y - live.y)), scale = abs(baked.scale / live.scale - 1)
            worstOffset = max(worstOffset, offset)
            worstScale = max(worstScale, scale)
            #expect(offset <= Self.cameraOffsetTolerance && scale <= Self.cameraScaleTolerance,
                    "\(id) camera: offset \(offset), scale \(scale)")
            #expect(Self.distance(baked.axes.depth, live.axes.depth) < 1e-9, "\(id) camera direction")
        }
        print("WorkoutPackFormat camera: worst offset \(worstOffset), worst scale \(worstScale)")
    }

    /// The repository's motion file for `id`, decoded by the app's player.
    static func motion(_ id: String) throws -> ExerciseAnimationMotion {
        let data = try Data(contentsOf: RepoRoot.url("WorkoutPack/Workouts/Motions-v1/\(id).json"))
        return try ExerciseAnimationMotion(data: data, motionID: id)
    }

    /// The largest distance between a body point (or, with the same shapes, a shape point) of two poses.
    static func largestError(_ pose: ExerciseAnimationPose, _ live: ExerciseAnimationPose,
                             bodyFrom body: ExerciseAnimationPose? = nil) throws -> Double {
        let mine = bodyPoints(body ?? pose), theirs = bodyPoints(live)
        try #require(mine.count == theirs.count, "different body points")
        var worst = zip(mine, theirs).map(distance).max() ?? 0
        for (a, b) in zip(pose.objects, live.objects) {
            let left = shapePoints(a), right = shapePoints(b)
            worst = max(worst, zip(left, right).map(distance).max() ?? 0)
        }
        return worst
    }

    static func bodyPoints(_ pose: ExerciseAnimationPose) -> [ExerciseAnimationVector] {
        [pose.hip, pose.shoulder, pose.head, pose.center] + pose.j.keys.sorted().compactMap { pose.j[$0] }
            + pose.spine + pose.feet.map(\.ankle) + (pose.sockets ?? [])
    }

    static func shapePoints(_ shape: ExerciseAnimationObject) -> [ExerciseAnimationVector] {
        (shape.points ?? []) + (shape.center.map { [$0] } ?? [])
    }

    static func distance(_ a: ExerciseAnimationVector, _ b: ExerciseAnimationVector) -> Double {
        ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + (a.z - b.z) * (a.z - b.z)).squareRoot()
    }
}
