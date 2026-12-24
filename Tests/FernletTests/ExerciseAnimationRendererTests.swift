import CoreGraphics
import Foundation
import JavaScriptCore
import Testing
import FernletDomainModel
@testable import Fernlet
@testable import FernletExerciseArt

/// The exercise-animation renderer's seams: the poses come from the bundled workout pack's baked frames
/// (no engine ships since build step 3), a motion file the manifest does not vouch for or that is
/// malformed draws nothing, frames are 640 × 480, unknown IDs draw nothing, and the
/// JavaScript arithmetic the port leans on (`Math.hypot`, `Math.cos`/`Math.sin`, `Math.min`/`Math.max`,
/// `Math.round`, `parseInt`-based `pixelColor`, `tint`) behaves as JavaScriptCore's does.
struct ExerciseAnimationRendererTests {
    @Test func everyBundledExercisePlaysFromTheBundledPack() throws {
        let renderer = try #require(ExerciseAnimationRenderer())
        let pack = try #require(WorkoutPack.bundled)
        #expect(pack.animations.count == WorkoutPackPins.exerciseCount)
        for row in pack.animations {
            let motion = try #require(renderer.motion(row.id), "\(row.id) does not play")
            #expect(motion.info.hold == row.hold, "\(row.id) hold")
            #expect(motion.frames.count == (row.hold ? 1 : motion.framesPerLoop + 1 + 2 * motion.cuts.count), "\(row.id) frames")
            #expect(renderer.camera(exerciseID: row.id) != nil, "\(row.id) has no camera")
        }
    }

    @Test func aMotionTheManifestDoesNotVouchForIsRefused() throws {
        let pack = try #require(WorkoutPack.bundled)
        #expect(throws: (any Error).self) { try pack.motionData("exercise-999") }
        #expect(throws: (any Error).self) { try pack.motionData("../Manifest-v1") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pack-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.copyItem(at: try #require(WorkoutPack.bundledFolder), to: folder)
        let motion = folder.appendingPathComponent("Motions-v1/exercise-001.json")
        var bytes = try Data(contentsOf: motion)
        bytes[bytes.count / 2] ^= 0x01
        try bytes.write(to: motion)
        let changed = try WorkoutPack.load(from: folder, localizations: ["en"])
        #expect(throws: (any Error).self) { try changed.motionData("exercise-001") }
        let renderer = try #require(ExerciseAnimationRenderer(pack: changed))
        #expect(renderer.frame(exerciseID: "exercise-001", progress: 0.5, character: .male) == nil)
        #expect(renderer.frame(exerciseID: "exercise-002", progress: 0.5, character: .male) != nil, "one bad motion refuses only itself")
    }

    @Test func aMalformedMotionFileIsRefused() throws {
        let good = try Data(contentsOf: RepoRoot.url("WorkoutPack/Workouts/Motions-v1/exercise-001.json"))
        #expect(throws: ExerciseAnimationMotionError.self) { try ExerciseAnimationMotion(data: good, motionID: "exercise-002") }
        #expect(throws: ExerciseAnimationMotionError.self) { try ExerciseAnimationMotion(data: Data("{}".utf8), motionID: "exercise-001") }
        var tree = try #require(try JSONSerialization.jsonObject(with: good) as? [String: Any])
        tree["frameCount"] = 5_000
        #expect(throws: ExerciseAnimationMotionError.self) {
            try ExerciseAnimationMotion(data: JSONSerialization.data(withJSONObject: tree), motionID: "exercise-001")
        }
        tree["frameCount"] = 49
        var body = try #require(tree["body"] as? [String: Any])
        body["j.lk"] = ["template": [1, 2, 3], "tracks": [[100]]]
        tree["body"] = body
        #expect(throws: ExerciseAnimationMotionError.self) {
            try ExerciseAnimationMotion(data: JSONSerialization.data(withJSONObject: tree), motionID: "exercise-001")
        }
    }

    @Test func templateNumbersAreFoundOutsideStringsOnly() {
        let segments = ExerciseAnimationMotionDecoding.numberSegments(##"{"a":[-1.5,2e3],"c":"#12-34","n":null,"t":true}"##)
        #expect(segments == [##"{"a":["##, ",", ##"],"c":"#12-34","n":null,"t":true}"##])
    }

    @Test func playbackBlendsNeighbouringFramesAndRenormalizesDirections() throws {
        let renderer = try #require(ExerciseAnimationRenderer())
        let motion = try #require(renderer.motion("exercise-218"))
        let steps = Double(motion.framesPerLoop)
        let a = motion.frames[3], b = motion.frames[4]
        let half = try #require(motion.pose(at: 3.5 / steps))
        #expect(abs(half.hip.x - (a.hip.x + b.hip.x) / 2) < 1e-9)
        #expect(abs(ExerciseAnimationMath.hypot3(half.up) - 1) < 1e-12)
        let first = try #require(motion.pose(at: 0)), clamped = try #require(motion.pose(at: -2))
        #expect(first.hip == motion.frames[0].hip && clamped.hip == first.hip)
        let last = try #require(motion.pose(at: 1))
        #expect(last.hip == motion.frames[motion.framesPerLoop].hip)
    }

    @Test func aFrameIsTheApprovedCanvasSize() throws {
        let renderer = try #require(ExerciseAnimationRenderer())
        let image = try #require(renderer.frame(exerciseID: "exercise-001", progress: 0.25, character: .male))
        #expect(image.width == ExerciseAnimationRenderer.pixelWidth)
        #expect(image.height == ExerciseAnimationRenderer.pixelHeight)
        #expect(image.bitsPerPixel == 32)
    }

    @Test func anUnknownExerciseDrawsNothing() throws {
        let renderer = try #require(ExerciseAnimationRenderer())
        #expect(renderer.frame(exerciseID: "exercise-999", progress: 0, character: .female) == nil)
        #expect(renderer.frame(exerciseID: "", progress: 0.5, character: .male) == nil)
    }

    @Test func aBuildWithoutThePackLoadsNothing() {
        #expect(ExerciseAnimationRenderer(pack: nil) == nil)
    }

    @Test func aHeldPoseDrawsTheSameFrameAtEveryProgress() throws {
        let renderer = try #require(ExerciseAnimationRenderer())
        let held = try #require(WorkoutPack.bundled?.animations.first { $0.hold }?.id)
        let start = try #require(renderer.framePixels(exerciseID: held, progress: 0, character: .male))
        let later = try #require(renderer.framePixels(exerciseID: held, progress: 0.7, character: .male))
        #expect(start.rgbaData() == later.rgbaData())
    }

    @Test func theCharactersDifferOnlyInLook() throws {
        let renderer = try #require(ExerciseAnimationRenderer())
        let male = try #require(renderer.framePixels(exerciseID: "exercise-005", progress: 0.5, character: .male))
        let female = try #require(renderer.framePixels(exerciseID: "exercise-005", progress: 0.5, character: .female))
        #expect(male.rgbaData() != female.rgbaData())
        let shirt = ExerciseAnimationPalette.pixelColor("#71815B"), femaleShirt = ExerciseAnimationPalette.pixelColor("#B16F59")
        #expect(male.pixels.contains(shirt) && !male.pixels.contains(femaleShirt))
        #expect(female.pixels.contains(femaleShirt) && !female.pixels.contains(shirt))
    }

    @Test func hypotMatchesJavaScriptCoreBitForBit() throws {
        let context = try #require(JSContext())
        var generator = ExerciseAnimationTestRandom(seed: 0x5EED)
        let vectors = (0..<4_000).map { _ in
            let scale = pow(10, generator.unit() * 6 - 3)
            return [generator.unit() * 2 - 1, generator.unit() * 2 - 1, generator.unit() * 2 - 1].map { $0 * scale }
        }
        context.setObject(vectors, forKeyedSubscript: "vectors" as NSString)
        let lengths = try #require(context.evaluateScript("vectors.map(v => Math.hypot(...v))")?.toArray() as? [Double])
        for (vector, length) in zip(vectors, lengths) {
            let swift = ExerciseAnimationMath.hypot3(ExerciseAnimationVector(x: vector[0], y: vector[1], z: vector[2]))
            #expect(swift.bitPattern == length.bitPattern, "hypot\(vector)")
        }
    }

    @Test func theRenderersAnglesMatchJavaScriptCoreTrigonometry() throws {
        let context = try #require(JSContext())
        var angles: [Double] = [45, 135, 0, 15, 90, 14, 18, 25, 55].map { $0 * ExerciseAnimationMath.rad }
        for segments in [8, 12, 16, 40] {
            for index in 0...segments {
                angles.append(Double(index) / Double(segments) * Double.pi * 2)
                angles.append((Double(index) + 0.5) / Double(segments) * Double.pi * 2)
            }
        }
        context.setObject(angles, forKeyedSubscript: "angles" as NSString)
        let cosines = try #require(context.evaluateScript("angles.map(Math.cos)")?.toArray() as? [Double])
        let sines = try #require(context.evaluateScript("angles.map(Math.sin)")?.toArray() as? [Double])
        for (index, angle) in angles.enumerated() {
            #expect(cos(angle).bitPattern == cosines[index].bitPattern, "cos(\(angle))")
            #expect(sin(angle).bitPattern == sines[index].bitPattern, "sin(\(angle))")
        }
    }

    @Test func minMaxAndRoundFollowJavaScript() {
        #expect(ExerciseAnimationMath.jsMin(0, -0.0).sign == .minus)
        #expect(ExerciseAnimationMath.jsMax(-0.0, 0).sign == .plus)
        #expect(ExerciseAnimationMath.jsMin(.nan, 1).isNaN && ExerciseAnimationMath.jsMax(1, .nan).isNaN)
        #expect(ExerciseAnimationMath.jsRound(0.49999999999999994) == 0)
        #expect(ExerciseAnimationMath.jsRound(2.5) == 3 && ExerciseAnimationMath.jsRound(-2.5) == -2)
    }

    @Test func pixelColorAndTintMatchTheReferenceRenderer() throws {
        let reference = try #require(ExerciseAnimationReferenceRenderer())
        let samples: [(String, Double)] = [("#392F26", 1), ("#F7EEDC", 0.86), ("#71815B", 1.08), ("#e8ddc6", 0.8),
                                           ("weight", 0.88), ("", 1), ("#12345", 0.96), ("#ABCDEF", 1.2)]
        for (color, shade) in samples {
            let script = "pixelColor(tint('\(color)', \(shade)))"
            let expected = try #require(reference.context.evaluateScript(script)?.toUInt32())
            let ink = ExerciseAnimationInk(colorString: color).tinted(shade)
            #expect(ink.pixel == expected, "\(script)")
        }
        #expect(ExerciseAnimationPalette.pixelColor("weight") == 0xFF0E_0000)
    }

    @Test func thePaletteIsTheReferenceRenderersColors() throws {
        let reference = try #require(ExerciseAnimationReferenceRenderer())
        let colors = try #require(reference.context.evaluateScript("COLORS")?.toDictionary() as? [String: String])
        #expect(colors == ExerciseAnimationPalette.colors)
    }
}

/// A small deterministic generator (ExerciseAnimationTestRandom64) for reproducible test vectors.
struct ExerciseAnimationTestRandom {
    /// The running state.
    var state: UInt64

    /// A generator seeded with `seed`.
    init(seed: UInt64) {
        state = seed
    }

    /// The next value in [0, 1).
    mutating func unit() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}
