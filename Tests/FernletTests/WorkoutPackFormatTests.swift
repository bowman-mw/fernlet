import CryptoKit
import Foundation
import Testing
@testable import Fernlet
@testable import FernletDomainModel

/// The workout pack in the repo (`WorkoutPack/Workouts`, built by `Scripts/workout-pack/convert`) holds
/// exactly what the app bundles today, and its baked motions play back as the live engine draws.
///
/// Build step 1 of the exercises-as-a-pack design: nothing in the app reads the pack yet, so these
/// tests are what keeps it equal to its sources. A change to the catalog JSON, a how-to, a translation,
/// an alias or the engine without re-running `convert` fails here. The format is WorkoutPack/README.md.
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

    @Test func catalogRowsRoundTripTheBundledCatalog() throws {
        let packData = try Data(contentsOf: RepoRoot.url("WorkoutPack/Workouts/Exercises-v1.json"))
        let rows = try JSONDecoder().decode([ExerciseTarget].self, from: packData)
        #expect(rows.count == 218)
        #expect(rows == WorkoutExerciseCatalog.baseExercises)
        let source = try JSONSerialization.jsonObject(with: Data(contentsOf: RepoRoot.url("App/Fernlet/WorkoutExercises.json")))
        #expect((source as? NSArray) == (try JSONSerialization.jsonObject(with: packData) as? NSArray))
        let names = try #require(try Self.manifest()["names"] as? [String])
        #expect(names == WorkoutExerciseCatalog.baseExercises.map(\.name))
        #expect(try Self.manifest()["exerciseCount"] as? Int == names.count)
    }

    @Test func animationRowsRoundTripTheBundledCatalog() throws {
        let source = try JSONSerialization.jsonObject(with: Data(contentsOf: RepoRoot.url("App/Fernlet/ExerciseAnimationCatalog.json")))
        #expect((source as? NSArray) == (try Self.packJSON("Animations-v1.json") as? NSArray))
    }

    @Test func aliasesRoundTripTheSearchAliases() throws {
        let aliases = try #require(try Self.packJSON("Aliases-v1.json") as? [String: [String]])
        #expect(aliases == WorkoutExerciseCatalog.searchAliases)
    }

    /// No name a published pack (or the App Store app) carried is dropped or renamed.
    @Test func everyPublishedNameIsStillInThePack() throws {
        let names = Set(try #require(try Self.manifest()["names"] as? [String]))
        let folder = RepoRoot.url("WorkoutPack/Published")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".json") }
        #expect(!files.isEmpty)
        for file in files {
            let published = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent(file)))
            for name in try #require((published as? [String: Any])?["names"] as? [String]) {
                #expect(names.contains(name), "\(name) was published in \(file) and is gone")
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
        #expect(tokens["difficulty"] as? [Int] == ExerciseDifficulty.allCases.map(\.rawValue))
        #expect(list("inputKind").allSatisfy { ExerciseInputKind(rawValue: $0) != nil } && list("inputKind").count == 4)
        #expect(list("measure").allSatisfy { ExerciseMeasure(rawValue: $0) != nil } && list("measure").count == 2)
    }

    // MARK: - How-to text

    /// The pack's how-to entries are the bundled ones (name, key stem, cue count), its text for every
    /// translation is what the app's compiled string table holds under the same keys, and its English is
    /// what the live entries read.
    @Test func howToTextRoundTripsTheStringCatalog() throws {
        let entries = try #require(try Self.packJSON("HowTo-v1.json") as? [[String: Any]])
        let byName = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            (entry["name"] as? String).map { ($0, entry) }
        })
        #expect(byName.count == ExerciseHowToCatalog.allEntries.count)
        let domain = try #require(Bundle.main.url(forResource: "FernletKit_FernletDomainModel", withExtension: "bundle"))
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
        // English is the catalog's source language: it compiles to no strings (en.lproj holds only a
        // stringsdict) and is the code's `defaultValue`, so it is checked against the live entries below.
        for language in languages where language != "en" {
            let table = try #require(Bundle(url: domain.appendingPathComponent("\(language).lproj")), "no \(language).lproj")
            for entry in entries {
                for key in Self.textKeys(entry) {
                    let compiled = table.localizedString(forKey: key, value: "\u{1}", table: nil)
                    #expect(texts[language]?[key] == (compiled == "\u{1}" ? nil : compiled), "\(language) \(key)")
                }
            }
        }
        // The entries as the app resolves them in this process's language read the same text.
        let language = Bundle(url: domain)?.preferredLocalizations.first ?? "en"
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

    /// The motions were baked from the engine this build bundles, unchanged.
    @Test func motionsWereBakedFromTheBundledEngine() throws {
        let hashes = try #require(try Self.manifest()["engine"] as? [String: String])
        let engine = try #require(Bundle.main.url(forResource: "ExerciseAnimations", withExtension: "bundle"))
        for name in ["movements.js", "motion-engine.js"] {
            let digest = SHA256.hash(data: try Data(contentsOf: engine.appendingPathComponent(name)))
                .map { String(format: "%02x", $0) }.joined()
            #expect(hashes[name] == digest, "\(name) changed since the bake: run Scripts/workout-pack/convert")
        }
    }

    static let groups: [ClosedRange<Int>] = stride(from: 1, through: 218, by: 25).map { $0...min($0 + 24, 218) }

    /// Every baked frame is the live engine's pose to the rounding, and the reference playback (two frames
    /// blended, never across a cut) is within `blendTolerance` half-way between every two frames.
    @Test(arguments: groups)
    func bakedFramesPlayBackAsTheLiveEngine(numbers: ClosedRange<Int>) throws {
        let engine = try #require(ExerciseAnimationEngine(bundle: .main))
        var worstFrame = 0.0, worstBlend = 0.0
        for number in numbers {
            let id = String(format: "exercise-%03d", number)
            let motion = try #require(try Self.packJSON("Motions-v1/\(id).json") as? [String: Any])
            let player = try WorkoutPackMotionPlayer(motion)
            let steps = player.hold ? 1 : player.framesPerLoop
            for frame in 0...(player.hold ? 0 : steps) {
                let progress = Double(frame) / Double(steps)
                let live = try #require(engine.pose(id, progress: progress))
                let error = try Self.largestError(player.frame(frame), live)
                worstFrame = max(worstFrame, error)
                #expect(error <= Self.frameTolerance, "\(id) frame \(frame): \(error)")
            }
            for interval in 0..<(player.hold ? 0 : steps) {
                let progress = (Double(interval) + 0.5) / Double(steps)
                let live = try #require(engine.pose(id, progress: progress))
                let played = try player.pose(at: progress)
                var error = try Self.largestError(played, live)
                if played.objects.count != live.objects.count {
                    // A scrolling prop leaves the scene inside this interval in the engine too: compare the
                    // body as played and the shapes with the neighbouring frame that has the same set.
                    let neighbours = try [player.frame(interval), player.frame(interval + 1)]
                        .filter { $0.objects.count == live.objects.count }
                    error = try neighbours.map { try Self.largestError($0, live, bodyFrom: played) }.min() ?? .infinity
                }
                worstBlend = max(worstBlend, error)
                #expect(error <= Self.blendTolerance, "\(id) half-way after frame \(interval): \(error)")
            }
        }
        print("WorkoutPackFormat \(numbers): worst at a frame \(worstFrame), worst half-way \(worstBlend)")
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

/// A test-only reader of one pack motion file (WorkoutPack/README.md, "Motions"): the Swift twin of
/// `expand_motion` and `sample` in Scripts/workout-pack/workout_pack.py. Poses decode through the
/// app's own `ExerciseAnimationPose`, so a frame the app could not read fails here.
struct WorkoutPackMotionPlayer {
    /// One jump in the motion: the frames just before it and at it.
    struct Cut {
        let before: Double, at: Double, beforeFrame: Int, atFrame: Int
    }

    let hold: Bool
    let framesPerLoop: Int
    let cuts: [Cut]
    /// Every stored frame as the bridge's JSON tree (loop frames, then the cut frames).
    let frames: [[String: Any]]

    init(_ motion: [String: Any]) throws {
        hold = try #require(motion["hold"] as? Bool)
        framesPerLoop = try #require(motion["framesPerLoop"] as? Int)
        let count = try #require(motion["frameCount"] as? Int)
        cuts = try (motion["cuts"] as? [[String: Any]] ?? []).map { cut in
            try Cut(before: #require(cut["before"] as? Double), at: #require(cut["at"] as? Double),
                    beforeFrame: #require(cut["beforeFrame"] as? Int), atFrame: #require(cut["atFrame"] as? Int))
        }
        var frames = Array(repeating: ["j": [String: Any]()] as [String: Any], count: count)
        for (key, encoded) in try #require(motion["body"] as? [String: [String: Any]]) {
            for (index, value) in try Self.decode(encoded, count: count).enumerated() {
                if key.hasPrefix("j.") {
                    var joints = frames[index]["j"] as? [String: Any] ?? [:]
                    joints[String(key.dropFirst(2))] = value
                    frames[index]["j"] = joints
                } else {
                    frames[index][key] = value
                }
            }
        }
        for run in try #require(motion["shapeRuns"] as? [[String: Any]]) {
            let from = try #require(run["from"] as? Int), runCount = try #require(run["count"] as? Int)
            let slots = try (run["slots"] as? [[String: Any]] ?? []).map { try Self.decode($0, count: runCount) }
            for offset in 0..<runCount {
                frames[from + offset]["objects"] = slots.map { $0[offset] }
            }
        }
        self.frames = frames
    }

    /// Stored frame `index` as the app's pose.
    func frame(_ index: Int) throws -> ExerciseAnimationPose {
        try Self.pose(frames[index])
    }

    /// The pose at loop `progress`: two frames blended, never across a cut.
    func pose(at progress: Double) throws -> ExerciseAnimationPose {
        guard !hold else { return try frame(0) }
        let steps = Double(framesPerLoop), t = min(max(progress, 0), 1)
        let index = min(Int(t * steps), framesPerLoop - 1)
        let start = Double(index) / steps, end = Double(index + 1) / steps
        if let cut = cuts.first(where: { start < $0.at && $0.at <= end }) {
            if t < cut.at {
                let span = cut.before - start
                return try Self.pose(Self.blend(frames[index], frames[cut.beforeFrame], span <= 0 ? 1 : min((t - start) / span, 1)))
            }
            let span = end - cut.at
            return try Self.pose(Self.blend(frames[cut.atFrame], frames[index + 1], span <= 0 ? 0 : (t - cut.at) / span))
        }
        return try Self.pose(Self.blend(frames[index], frames[index + 1], t * steps - Double(index)))
    }

    static func pose(_ tree: Any) throws -> ExerciseAnimationPose {
        try JSONDecoder().decode(ExerciseAnimationPose.self, from: JSONSerialization.data(withJSONObject: tree))
    }

    /// `decode_values`: a channel's value in each of `count` frames.
    static func decode(_ encoded: [String: Any], count: Int) throws -> [Any] {
        if let value = encoded["value"] { return Array(repeating: value, count: count) }
        if let frames = encoded["frames"] as? [Any] { return frames }
        let template = try #require(encoded["template"])
        let tracks = try #require(encoded["tracks"] as? [[Int]])
        let columns = tracks.map { track in
            var total = 0
            return track.map { step -> Double in total += step; return Double(total) / 100 }
        }
        return (0..<count).map { frame in
            var position = 0
            return fill(template, columns.map { $0[frame] }, &position)
        }
    }

    /// `fill`: the template with its numbers replaced in track order (object keys sorted).
    static func fill(_ template: Any, _ values: [Double], _ position: inout Int) -> Any {
        switch template {
        case let object as [String: Any]:
            var out: [String: Any] = [:]
            for key in object.keys.sorted() { out[key] = fill(object[key] as Any, values, &position) }
            return out
        case let array as [Any]:
            return array.map { fill($0, values, &position) }
        case let number as NSNumber where !isBool(number):
            position += 1
            return values[position - 1]
        default:
            return template
        }
    }

    /// `blend`: numbers straight between two frames; a different structure keeps the nearer frame's.
    static func blend(_ a: Any, _ b: Any, _ u: Double) -> Any {
        switch (a, b) {
        case let (left as [String: Any], right as [String: Any]):
            guard Set(left.keys) == Set(right.keys), left["type"] as? String == right["type"] as? String else { return u < 0.5 ? a : b }
            return left.mapValues { $0 }.reduce(into: [String: Any]()) { out, pair in out[pair.key] = blend(pair.value, right[pair.key] as Any, u) }
        case let (left as [Any], right as [Any]):
            guard left.count == right.count else { return u < 0.5 ? a : b }
            return zip(left, right).map { blend($0, $1, u) }
        case let (left as NSNumber, right as NSNumber) where !isBool(left):
            return left.doubleValue + (right.doubleValue - left.doubleValue) * u
        default:
            return a
        }
    }

    static func isBool(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }
}
