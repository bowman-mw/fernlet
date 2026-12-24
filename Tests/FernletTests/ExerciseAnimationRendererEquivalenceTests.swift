import CryptoKit
import Foundation
import JavaScriptCore
import Testing
@testable import Fernlet
@testable import FernletExerciseArt

/// The Swift renderer draws exactly the pixels the approved JavaScript renderer draws, from the poses the
/// app plays.
///
/// A test JavaScriptCore context loads the repository's approved `movements.js` and `motion-engine.js`
/// (WorkoutPack/Engine, the bake source) and the approved reference `renderer.js`
/// (Tests/ExerciseAnimationReference, byte-identical to the r12 package), with a two-method canvas
/// stand-in like the package's `jsc-bench.js`. Since build step 3 the app's poses come from the workout
/// pack's baked frames, so the reference draws the pose the app played (`drawExercise`), framing its
/// camera over the same 49 baked poses the app frames over: the painter and the camera port are held
/// byte for byte, and WorkoutPackFormatTests holds the baked poses to the engine. Every one of the 219
/// exercises is drawn by both characters at three loop phases (0, 0.5, and one spread across the loop by
/// the exercise number): 1,308 frames, each drawn once in JavaScript and once in Swift, and the RGBA
/// buffers must be identical byte for byte: no tolerance.
struct ExerciseAnimationRendererEquivalenceTests {
    /// The exercises in groups of 25, one test case each, so the cases can run side by side.
    static let groups: [ClosedRange<Int>] = stride(from: 1, through: WorkoutPackPins.exerciseCount, by: 25).map { $0...min($0 + 24, WorkoutPackPins.exerciseCount) }

    /// The phases drawn for exercise `number`: the loop's start and middle, and one more spread across
    /// the loop by the number.
    static func phases(for number: Int) -> [Double] {
        [0, 0.5, Double((number * 61) % 97) / 97]
    }

    @Test(arguments: groups)
    func everyFrameMatchesTheReferenceRendererByteForByte(numbers: ClosedRange<Int>) throws {
        let reference = try #require(ExerciseAnimationReferenceRenderer())
        let renderer = try #require(ExerciseAnimationRenderer())
        let clock = ContinuousClock()
        var javaScriptTime = Duration.zero, swiftTime = Duration.zero, frames = 0
        for number in numbers {
            let id = String(format: "exercise-%03d", number)
            for character in ExerciseAnimationCharacter.allCases {
                for phase in Self.phases(for: number) {
                    let start = clock.now
                    let pose = try #require(renderer.pose(exerciseID: id, progress: phase))
                    let framing = try #require(renderer.motion(id)?.framingPoses)
                    let expected = try #require(reference.draw(id: id, pose: pose, framing: framing, person: character.rawValue))
                    let middle = clock.now
                    let raster = try #require(renderer.framePixels(exerciseID: id, progress: phase, character: character))
                    let actual = raster.rgbaData()
                    javaScriptTime += middle - start
                    swiftTime += clock.now - middle
                    frames += 1
                    #expect(actual == expected, "\(id) \(character.rawValue) @\(phase): \(Self.differingPixels(expected, actual)) pixels differ")
                }
            }
        }
        print("ExerciseAnimationRendererEquivalence \(numbers): \(frames) frames, JS \(javaScriptTime / frames) / frame, Swift \(swiftTime / frames) / frame")
    }

    /// How many RGBA pixels differ between two canvases (all of them when the sizes differ).
    static func differingPixels(_ expected: Data, _ actual: Data) -> Int {
        guard expected.count == actual.count else { return max(expected.count, actual.count) / 4 }
        let left = [UInt8](expected), right = [UInt8](actual)
        return stride(from: 0, to: left.count, by: 4).filter { left[$0..<$0 + 4] != right[$0..<$0 + 4] }.count
    }

    /// The comparison is only meaningful against the approved bytes: the app bundle's engine files and
    /// the reference renderer hash to the package manifest's SHA-256 values.
    @Test func theEngineAndReferenceAreTheApprovedPackageBytes() throws {
        let manifest = try JSONSerialization.jsonObject(
            with: Data(contentsOf: RepoRoot.url("Tests/ExerciseAnimationReference/manifest.json"))) as? [String: Any]
        let hashes = try #require(manifest?["files"] as? [String: String])
        let files: [(String, URL)] = [
            ("Resources/FernletAnimations/movements.js", RepoRoot.url("WorkoutPack/Engine/movements.js")),
            ("Resources/FernletAnimations/motion-engine.js", RepoRoot.url("WorkoutPack/Engine/motion-engine.js")),
            ("Resources/FernletAnimations/renderer.js", RepoRoot.url("Tests/ExerciseAnimationReference/renderer.js")),
        ]
        for (key, url) in files {
            let digest = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
            #expect(digest == hashes[key], "\(url.lastPathComponent) is not the approved \(key)")
        }
    }
}

/// The approved JavaScript renderer in its own JavaScriptCore context, drawing into a canvas stand-in
/// (`createImageData` returns `{width, height, data: Uint8ClampedArray}`, `putImageData` keeps it).
final class ExerciseAnimationReferenceRenderer {
    /// The context holding the engine, the reference renderer and the canvas stand-in.
    let context: JSContext
    /// `__fernletRender(id, t, person)`: draws a frame and returns its `ImageData.data`.
    let entryPoint: JSValue

    /// The canvas stand-in and the render entry point, after the approved scripts.
    static let harness = """
    const __canvas = { width: 640, height: 480 };
    const __ctx = { canvas: __canvas,
                    createImageData: (w, h) => ({ width: w, height: h, data: new Uint8ClampedArray(w * h * 4) }),
                    putImageData: (image) => { __ctx.last = image; } };
    function __fernletRender(id, t, person) {
      const e = movements.find(m => m.id === id);
      if (!e) return null;
      renderExercise(__ctx, e, t, person, 'exercise');
      return __ctx.last.data;
    }
    // The Swift painter draws a pose's limbs from the bridge's `sockets` (the engine's `socket(p, s)`,
    // which honours its own `armSockets`, saved per frame). A played pose carries them in `__sockets`, so
    // the reference reads the same points; an engine pose has none and is unchanged.
    const __liveSocket = socket;
    socket = function (p, s, arm = true) {
      return p.__sockets ? p.__sockets[(s < 0 ? 0 : 1) + (arm ? 0 : 2)] : __liveSocket(p, s, arm);
    };
    function __fernletDraw(id, poseJSON, framingJSON, person) {
      const e = movements.find(m => m.id === id);
      if (!e) return null;
      const framing = JSON.parse(framingJSON), live = MOTIONS[e.motion], key = e.id + '|exercise';
      MOTIONS[e.motion] = (x, t) => JSON.parse(JSON.stringify(framing[Math.round(t * 48)]));
      cameraCache.delete(key);
      const pose = JSON.parse(poseJSON);
      pose.__sockets = pose.sockets;
      try { drawExercise(__ctx, e, pose, person, 'exercise'); }
      finally { MOTIONS[e.motion] = live; cameraCache.delete(key); }
      return __ctx.last.data;
    }
    """

    /// Loads the repository's engine files and reference renderer; nil if any is missing or throws.
    init?() {
        guard let context = JSContext() else { return nil }
        let sources = [RepoRoot.url("WorkoutPack/Engine/movements.js"), RepoRoot.url("WorkoutPack/Engine/motion-engine.js"),
                       RepoRoot.url("Tests/ExerciseAnimationReference/renderer.js")]
        for url in sources {
            guard let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            context.evaluateScript(source)
        }
        context.evaluateScript(Self.harness)
        guard context.exception == nil, let entryPoint = context.objectForKeyedSubscript("__fernletRender") else { return nil }
        self.context = context
        self.entryPoint = entryPoint
    }

    /// The RGBA bytes the reference renderer draws for `id` at `progress` from the live engine, or nil on
    /// a JavaScript error.
    func render(id: String, progress: Double, person: String) -> Data? {
        bytes(entryPoint.call(withArguments: [id, progress, person]))
    }

    /// The RGBA bytes `drawExercise` draws for `id` from `pose`, its camera framed over `framing` (the 49
    /// raw poses `frameCamera` reads), or nil on a JavaScript error.
    func draw(id: String, pose: ExerciseAnimationPose, framing: [ExerciseAnimationPose], person: String) -> Data? {
        guard let poseJSON = ExerciseAnimationPoseJSON.text(ExerciseAnimationPoseJSON.object(pose)),
              let framingJSON = ExerciseAnimationPoseJSON.text(framing.map(ExerciseAnimationPoseJSON.object)),
              let draw = context.objectForKeyedSubscript("__fernletDraw") else { return nil }
        return bytes(draw.call(withArguments: [id, poseJSON, framingJSON, person]))
    }

    /// A drawn canvas's bytes (an `ImageData.data`), or nil after a JavaScript error.
    private func bytes(_ data: JSValue?) -> Data? {
        guard let data, context.exception == nil, !data.isNull, let reference = data.jsValueRef else { return nil }
        let global = context.jsGlobalContextRef
        var exception: JSValueRef?
        guard let bytes = JSObjectGetTypedArrayBytesPtr(global, reference, &exception), exception == nil else { return nil }
        let count = JSObjectGetTypedArrayByteLength(global, reference, &exception)
        return Data(bytes: bytes, count: count)
    }
}

/// A pose as the engine's bridge JSON (`poseOut`), for the reference renderer: every number exactly
/// (JSON writes a double so it reads back to the same bits), and an unset field left out.
enum ExerciseAnimationPoseJSON {
    static func vector(_ v: ExerciseAnimationVector) -> [Double] {
        [v.x, v.y, v.z]
    }

    static func object(_ pose: ExerciseAnimationPose) -> [String: Any] {
        var out: [String: Any] = [
            "center": vector(pose.center), "view": pose.view, "hip": vector(pose.hip), "up": vector(pose.up),
            "forward": vector(pose.forward), "right": vector(pose.right), "hipRight": vector(pose.hipRight),
            "shoulder": vector(pose.shoulder), "head": vector(pose.head), "spine": pose.spine.map(vector),
            "j": pose.j.mapValues(vector),
            "feet": pose.feet.map { ["ankle": vector($0.ankle), "right": vector($0.right), "forward": vector($0.forward), "up": vector($0.up)] },
            "objects": pose.objects.map(shape),
        ]
        out["headUp"] = pose.headUp.map(vector)
        out["headRight"] = pose.headRight.map(vector)
        out["grip"] = pose.grip
        out["handStyle"] = pose.handStyle
        out["sockets"] = pose.sockets?.map(vector)
        return out
    }

    static func shape(_ o: ExerciseAnimationObject) -> [String: Any] {
        var out: [String: Any] = ["type": o.type]
        out["color"] = o.color
        out["points"] = o.points?.map(vector)
        out["width"] = o.width
        out["center"] = o.center.map(vector)
        out["size"] = o.size.map(vector)
        out["basis"] = o.basis.map { ["right": vector($0.right), "forward": vector($0.forward), "up": vector($0.up)] }
        out["axis"] = o.axis.map(vector)
        out["half"] = o.half
        out["radius"] = o.radius
        out["length"] = o.length
        out["direction"] = o.direction.map(vector)
        return out
    }

    static func text(_ value: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: value) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
