//
//  ExerciseAnimationMotion.swift
//  FernletExerciseArt
//
//  One exercise's baked motion from the workout pack (WorkoutPack/README.md, "Motions"), played back.
//  Since build step 3 of the exercises-as-a-pack design these frames replace the live motion engine:
//  the approved `motion-engine.js` runs on the Mac when the pack is built (Scripts/workout-pack/convert),
//  and the app only reads the poses it saved. A frame decodes into the same `ExerciseAnimationPose` the
//  engine's bridge returned, and playback blends the two baked frames around a progress in a straight
//  line, never across a cut, so the painter draws exactly as before. WorkoutPackFormatTests holds the
//  playback to the engine (from the repo's JavaScript) within the bake's tolerance, for all 219.
//

import Foundation

/// One jump in a baked motion (Bird dog switches sides at half-way): the loop progress just before it
/// and at it, and the stored frames holding those two poses.
nonisolated struct ExerciseAnimationCut: Decodable, Sendable {
    /// The progress just before the jump.
    let before: Double
    /// The progress of the jump.
    let at: Double
    /// The stored frame holding the pose at `before`.
    let beforeFrame: Int
    /// The stored frame holding the pose at `at`.
    let atFrame: Int
}

/// Why a motion file was refused. The renderer then draws nothing for that exercise, and its tile
/// stays on the still.
nonisolated enum ExerciseAnimationMotionError: Error, Equatable, Sendable {
    /// The file is not the format this build reads, or names another exercise.
    case header(String)
    /// A channel or a shape run is malformed.
    case channel(String)
    /// A frame does not decode as a pose.
    case frame(Int)
}

/// One exercise's baked motion: every stored pose, decoded, and the playback the renderer samples.
///
/// A value type built once per exercise (on the renderer's queue) and read-only after that.
nonisolated struct ExerciseAnimationMotion: Sendable {
    /// The poses the camera is framed over: `t = i / 48` for `i = 0 … 48`, as the engine's `frameCamera`.
    static let framingSteps = 48
    /// The most frames one motion may store (768 per loop at most today, plus two per cut).
    static let maxFrames = 2_000
    /// The most channels or shape slots one motion may carry.
    static let maxChannels = 512
    /// The joints `sampleExercise` adds on top of the raw motion pose; framing reads the raw pose.
    static let sampledJoints: Set<String> = ["hip", "shoulder", "head"]

    /// The fields of the motion file outside its poses.
    struct Header: Decodable, Sendable {
        let id: String
        let schema: Int
        let framesPerLoop: Int
        let frameCount: Int
        let hold: Bool
        let viewPreset: String?
        let viewElevation: Double?
        let cuts: [ExerciseAnimationCut]
    }

    /// The exercise fields camera framing reads (what the engine's `exercise` bridge call returned).
    let info: ExerciseAnimationExerciseInfo
    /// Baked frames per loop (a multiple of 48; 1 is never used, a hold stores one frame).
    let framesPerLoop: Int
    /// The jumps, in loop order.
    let cuts: [ExerciseAnimationCut]
    /// Every stored pose: the loop's `framesPerLoop + 1` frames (one for a hold), then the cut frames.
    let frames: [ExerciseAnimationPose]

    /// Decodes and checks the motion file of `motionID`. Throws on the first fault.
    init(data: Data, motionID: String) throws {
        let header = try Self.header(data, motionID: motionID)
        let tree = try ExerciseAnimationMotionDecoding.tree(data)
        frames = try ExerciseAnimationMotionDecoding.frames(tree, count: header.frameCount)
        info = ExerciseAnimationExerciseInfo(id: header.id, hold: header.hold, viewPreset: header.viewPreset,
                                             viewElevation: header.viewElevation)
        framesPerLoop = header.framesPerLoop
        cuts = header.cuts
    }

    /// The file's header, checked: this exercise, schema 1, a frame count that holds the loop and the cuts.
    static func header(_ data: Data, motionID: String) throws -> Header {
        let header: Header
        do {
            header = try JSONDecoder().decode(Header.self, from: data)
        } catch {
            throw ExerciseAnimationMotionError.header("unreadable")
        }
        guard header.id == motionID, header.schema == 1 else { throw ExerciseAnimationMotionError.header("id or schema") }
        guard header.frameCount >= 1, header.frameCount <= maxFrames else { throw ExerciseAnimationMotionError.header("frames") }
        if !header.hold {
            guard header.framesPerLoop >= framingSteps, header.framesPerLoop % framingSteps == 0,
                  header.frameCount >= header.framesPerLoop + 1 else { throw ExerciseAnimationMotionError.header("loop") }
        }
        let inRange = header.cuts.allSatisfy { cut in
            (0..<header.frameCount).contains(cut.beforeFrame) && (0..<header.frameCount).contains(cut.atFrame)
                && cut.before <= cut.at
        }
        guard inRange, header.cuts.count <= maxFrames else { throw ExerciseAnimationMotionError.header("cuts") }
        return header
    }

    /// The pose at loop `progress` (clamped to 0...1): the two baked frames around it blended, never
    /// across a cut (WorkoutPack/README.md, "Playback"). A hold draws its one frame.
    func pose(at progress: Double) -> ExerciseAnimationPose? {
        guard let first = frames.first else { return nil }
        guard !info.hold, framesPerLoop > 0, frames.count > framesPerLoop else { return first }
        let steps = Double(framesPerLoop), t = progress.isNaN ? 0 : min(max(progress, 0), 1)
        let index = min(Int(t * steps), framesPerLoop - 1)
        let start = Double(index) / steps, end = Double(index + 1) / steps
        if let cut = cuts.first(where: { start < $0.at && $0.at <= end }) {
            if t < cut.at {
                let span = cut.before - start
                let u = span <= 0 ? 1 : min((t - start) / span, 1)
                return ExerciseAnimationBlend.pose(frames[index], frames[cut.beforeFrame], u)
            }
            let span = end - cut.at
            return ExerciseAnimationBlend.pose(frames[cut.atFrame], frames[index + 1], span <= 0 ? 0 : (t - cut.at) / span)
        }
        return ExerciseAnimationBlend.pose(frames[index], frames[index + 1], t * steps - Double(index))
    }

    /// The 49 raw poses `frameCamera` bounds (`MOTIONS[e.motion](e, e.hold ? 0 : i / 48)`): baked frames
    /// every `framesPerLoop / 48`, without the joints `sampleExercise` adds or the sockets.
    var framingPoses: [ExerciseAnimationPose] {
        let stride = info.hold ? 0 : framesPerLoop / Self.framingSteps
        return (0...Self.framingSteps).compactMap { step in
            let index = step * stride
            guard frames.indices.contains(index) else { return nil }
            var pose = frames[index]
            for joint in Self.sampledJoints { pose.j[joint] = nil }
            pose.sockets = nil
            return pose
        }
    }
}

/// Turns a motion file's channels into poses (WorkoutPack/README.md, "Motions"): each frame's JSON is
/// assembled from its channels as text, then decoded by the same `Decodable` pose the engine's bridge
/// fed, so a frame reads exactly as the engine's JSON did. No recursion: a template's numbers are found
/// by one pass over its text.
nonisolated enum ExerciseAnimationMotionDecoding {
    /// The motion file as a JSON object.
    static func tree(_ data: Data) throws -> [String: Any] {
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw ExerciseAnimationMotionError.header("not JSON")
        }
        guard let tree = object as? [String: Any] else { throw ExerciseAnimationMotionError.header("not an object") }
        return tree
    }

    /// Every stored frame, decoded.
    static func frames(_ tree: [String: Any], count: Int) throws -> [ExerciseAnimationPose] {
        guard let body = tree["body"] as? [String: Any], let runs = tree["shapeRuns"] as? [[String: Any]],
              body.count <= ExerciseAnimationMotion.maxChannels, runs.count <= ExerciseAnimationMotion.maxFrames else {
            throw ExerciseAnimationMotionError.channel("body or shapeRuns")
        }
        var fields = Array(repeating: [String](), count: count)
        var joints = Array(repeating: [String](), count: count)
        for key in body.keys.sorted() {
            guard isPlainKey(key) else { throw ExerciseAnimationMotionError.channel("key") }
            let texts = try channelTexts(body[key] as Any, count: count)
            let isJoint = key.hasPrefix("j.")
            let entry = "\"" + (isJoint ? String(key.dropFirst(2)) : key) + "\":"
            for frame in 0..<count {
                if isJoint { joints[frame].append(entry + texts[frame]) } else { fields[frame].append(entry + texts[frame]) }
            }
        }
        let objects = try shapeTexts(runs, count: count)
        return try (0..<count).map { frame in
            let text = "{" + (fields[frame] + ["\"j\":{" + joints[frame].joined(separator: ",") + "}",
                                               "\"objects\":[" + objects[frame].joined(separator: ",") + "]"])
                .joined(separator: ",") + "}"
            do {
                return try JSONDecoder().decode(ExerciseAnimationPose.self, from: Data(text.utf8))
            } catch {
                throw ExerciseAnimationMotionError.frame(frame)
            }
        }
    }

    /// Each frame's shapes as JSON texts, in draw order, from the shape runs.
    static func shapeTexts(_ runs: [[String: Any]], count: Int) throws -> [[String]] {
        var objects = Array(repeating: [String](), count: count)
        for run in runs {
            guard let from = run["from"] as? Int, let length = run["count"] as? Int,
                  let slots = run["slots"] as? [Any], from >= 0, length >= 0, from + length <= count,
                  slots.count <= ExerciseAnimationMotion.maxChannels else {
                throw ExerciseAnimationMotionError.channel("shape run")
            }
            for slot in slots {
                let texts = try channelTexts(slot, count: length)
                for offset in 0..<length { objects[from + offset].append(texts[offset]) }
            }
        }
        return objects
    }

    /// One channel's JSON text in each of `count` frames: a `value` repeated, `frames` as stored, or a
    /// `template` whose numbers come from its `tracks` (hundredths: a first value, then differences).
    static func channelTexts(_ channel: Any, count: Int) throws -> [String] {
        guard let encoded = channel as? [String: Any] else { throw ExerciseAnimationMotionError.channel("not an object") }
        if let value = encoded["value"] {
            return Array(repeating: try text(value), count: count)
        }
        if let frames = encoded["frames"] as? [Any] {
            guard frames.count == count else { throw ExerciseAnimationMotionError.channel("frames") }
            return try frames.map(text)
        }
        guard let template = encoded["template"], let tracks = encoded["tracks"] as? [[Int]] else {
            throw ExerciseAnimationMotionError.channel("template")
        }
        let segments = numberSegments(try text(template))
        guard segments.count == tracks.count + 1, tracks.allSatisfy({ $0.count == count }) else {
            throw ExerciseAnimationMotionError.channel("tracks")
        }
        let columns = try tracks.map(runningValues)
        return (0..<count).map { frame in
            var out = segments[0]
            for (track, column) in columns.enumerated() {
                out += String(describing: column[frame]) + segments[track + 1]
            }
            return out
        }
    }

    /// A track's values: running sums of hundredths, divided by 100 (as `decode_values` does).
    static func runningValues(_ track: [Int]) throws -> [Double] {
        var total = 0
        return try track.map { step in
            let (sum, overflow) = total.addingReportingOverflow(step)
            guard !overflow else { throw ExerciseAnimationMotionError.channel("track overflow") }
            total = sum
            return Double(total) / 100
        }
    }

    /// `value` as JSON text, object keys sorted (the order the tracks take numbers in).
    static func text(_ value: Any) throws -> String {
        let data: Data
        do {
            data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        } catch {
            throw ExerciseAnimationMotionError.channel("unwritable value")
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// The JSON `text` split around its numbers: one more segment than numbers, with every number (outside
    /// strings) removed. `true`, `false` and `null` are not numbers and stay in the segments.
    static func numberSegments(_ text: String) -> [String] {
        var segments: [String] = [], current: [UInt8] = []
        var inString = false, escaped = false, inNumber = false
        for byte in text.utf8 {
            if inNumber {
                if isNumberByte(byte) { continue }
                inNumber = false
            }
            if inString {
                current.append(byte)
                if escaped { escaped = false } else if byte == UInt8(ascii: "\\") { escaped = true } else if byte == UInt8(ascii: "\"") { inString = false }
                continue
            }
            if byte == UInt8(ascii: "-") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) {
                segments.append(String(decoding: current, as: UTF8.self))
                current = []
                inNumber = true
                continue
            }
            if byte == UInt8(ascii: "\"") { inString = true }
            current.append(byte)
        }
        segments.append(String(decoding: current, as: UTF8.self))
        return segments
    }

    /// A byte that continues a JSON number.
    static func isNumberByte(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || byte == UInt8(ascii: ".") || byte == UInt8(ascii: "e")
            || byte == UInt8(ascii: "E") || byte == UInt8(ascii: "+") || byte == UInt8(ascii: "-")
    }

    /// A channel key that can go into JSON text unescaped (`hip`, `j.lk`, `hipRight`).
    static func isPlainKey(_ key: String) -> Bool {
        !key.isEmpty && key.utf8.count <= 64 && key.utf8.allSatisfy { byte in
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
                || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) || byte == UInt8(ascii: ".")
        }
    }
}

/// The straight blend between two baked poses (WorkoutPack/README.md, "Playback"): numbers move in a
/// line, strings come from the first frame, and a part whose structure differs between the two (a shape
/// entering the scene) comes whole from the nearer frame. Unit direction vectors are renormalized after
/// blending, so a frame's axes stay unit length mid-swing as the engine's are.
nonisolated enum ExerciseAnimationBlend {
    /// How far from unit length a vector may be and still count as a direction (rounding to hundredths).
    static let unitSlack = 0.02

    /// `a` blended toward `b` by `u` (0 is `a`, 1 is `b`).
    static func pose(_ a: ExerciseAnimationPose, _ b: ExerciseAnimationPose, _ u: Double) -> ExerciseAnimationPose {
        if u <= 0 { return a }
        if u >= 1 { return b }
        var out = a
        out.center = point(a.center, b.center, u)
        out.view = ExerciseAnimationMath.mix(a.view, b.view, u)
        out.hip = point(a.hip, b.hip, u)
        out.up = direction(a.up, b.up, u)
        out.forward = direction(a.forward, b.forward, u)
        out.right = direction(a.right, b.right, u)
        out.hipRight = direction(a.hipRight, b.hipRight, u)
        out.shoulder = point(a.shoulder, b.shoulder, u)
        out.head = point(a.head, b.head, u)
        out.headUp = optional(a.headUp, b.headUp, u, direction)
        out.headRight = optional(a.headRight, b.headRight, u, direction)
        out.spine = points(a.spine, b.spine, u)
        out.j = Set(a.j.keys) == Set(b.j.keys)
            ? a.j.reduce(into: [:]) { joints, pair in joints[pair.key] = point(pair.value, b.j[pair.key] ?? pair.value, u) }
            : (u < 0.5 ? a.j : b.j)
        out.feet = a.feet.count == b.feet.count ? zip(a.feet, b.feet).map { foot($0, $1, u) } : (u < 0.5 ? a.feet : b.feet)
        out.objects = a.objects.count == b.objects.count
            ? zip(a.objects, b.objects).map { object($0, $1, u) } : (u < 0.5 ? a.objects : b.objects)
        out.sockets = a.sockets.flatMap { left in b.sockets.map { points(left, $0, u) } } ?? (u < 0.5 ? a.sockets : b.sockets)
        return out
    }

    /// A position: `V.mix`.
    static func point(_ a: ExerciseAnimationVector, _ b: ExerciseAnimationVector, _ u: Double) -> ExerciseAnimationVector {
        ExerciseAnimationMath.mix(a, b, u)
    }

    /// A direction: blended, then renormalized when both ends are unit vectors.
    static func direction(_ a: ExerciseAnimationVector, _ b: ExerciseAnimationVector, _ u: Double) -> ExerciseAnimationVector {
        let mixed = ExerciseAnimationMath.mix(a, b, u)
        let isUnit = abs(ExerciseAnimationMath.hypot3(a) - 1) <= unitSlack && abs(ExerciseAnimationMath.hypot3(b) - 1) <= unitSlack
        return isUnit ? ExerciseAnimationMath.unit(mixed) : mixed
    }

    /// Two point lists: blended pairwise when they are the same length, else the nearer one.
    static func points(_ a: [ExerciseAnimationVector], _ b: [ExerciseAnimationVector], _ u: Double) -> [ExerciseAnimationVector] {
        a.count == b.count ? zip(a, b).map { point($0, $1, u) } : (u < 0.5 ? a : b)
    }

    /// Two optionals: blended when both are set, else the nearer one.
    static func optional<Value>(_ a: Value?, _ b: Value?, _ u: Double,
                                _ blend: (Value, Value, Double) -> Value) -> Value? {
        if let a, let b { return blend(a, b, u) }
        return u < 0.5 ? a : b
    }

    /// One foot: the ankle moves, its frame turns.
    static func foot(_ a: ExerciseAnimationFoot, _ b: ExerciseAnimationFoot, _ u: Double) -> ExerciseAnimationFoot {
        ExerciseAnimationFoot(ankle: point(a.ankle, b.ankle, u), right: direction(a.right, b.right, u),
                              forward: direction(a.forward, b.forward, u), up: direction(a.up, b.up, u))
    }

    /// One shape: blended when both frames draw the same kind with the same fields, else the nearer one.
    static func object(_ a: ExerciseAnimationObject, _ b: ExerciseAnimationObject, _ u: Double) -> ExerciseAnimationObject {
        guard signature(a) == signature(b) else { return u < 0.5 ? a : b }
        var out = a
        out.points = optional(a.points, b.points, u, points)
        out.width = optional(a.width, b.width, u, ExerciseAnimationMath.mix)
        out.center = optional(a.center, b.center, u, point)
        out.size = optional(a.size, b.size, u, point)
        out.basis = optional(a.basis, b.basis, u) { left, right, fraction in
            ExerciseAnimationBasis(right: direction(left.right, right.right, fraction), forward: direction(left.forward, right.forward, fraction),
                                   up: direction(left.up, right.up, fraction))
        }
        out.axis = optional(a.axis, b.axis, u, point)
        out.half = optional(a.half, b.half, u, ExerciseAnimationMath.mix)
        out.radius = optional(a.radius, b.radius, u, ExerciseAnimationMath.mix)
        out.length = optional(a.length, b.length, u, ExerciseAnimationMath.mix)
        out.direction = optional(a.direction, b.direction, u, point)
        return out
    }

    /// A shape's structure: its kind, which fields it sets and how many points it has.
    static func signature(_ shape: ExerciseAnimationObject) -> [String] {
        let present = [shape.width != nil, shape.center != nil, shape.size != nil, shape.basis != nil, shape.axis != nil,
                       shape.half != nil, shape.radius != nil, shape.length != nil, shape.direction != nil]
        return [shape.type, present.map { $0 ? "1" : "0" }.joined(), String(shape.points?.count ?? -1)]
    }
}
