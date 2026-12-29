//
//  ExerciseAnimationRenderer.swift
//  FernletExerciseArt
//
//  Draws one frame of an approved exercise animation: the workout pack's baked motion supplies the pose
//  (`ExerciseAnimationMotion`, frames the approved motion engine saved when the pack was built), and a
//  Swift port of the approved `renderer.js` rasterises it, pixel for pixel. Since build step 3 of the
//  exercises-as-a-pack design no script runs in the app.
//

import Foundation
import CoreGraphics
import FernletDomainModel
import FernletFoundation

/// Draws approved exercise-animation frames at the package's 640 × 480 canvas.
///
/// Not thread-safe: one instance lives on one serial queue, and every call happens there.
nonisolated final class ExerciseAnimationRenderer {
    /// The approved canvas width in pixels.
    static let pixelWidth = 640
    /// The approved canvas height in pixels.
    static let pixelHeight = 480
    /// The most motions kept decoded at once (one loop plays at a time; bounded growth).
    static let maxCachedMotions = 8

    /// The workout pack the motions are read from.
    private let pack: WorkoutPackContents
    /// Decoded motions by ID.
    private var motions: [String: ExerciseAnimationMotion] = [:]
    /// Motion IDs that failed to load in this run (each logged once), so they are not read again.
    private var refused: Set<String> = []
    /// Framed cameras by ID, as `frameCamera` caches them (`id|exercise`).
    private var cameras: [String: ExerciseAnimationCamera] = [:]
    /// The packed outline ink (`COLORS.ink`).
    private let outlineInk: UInt32

    /// A renderer over `pack`'s baked motions; nil when the build carries no pack.
    init?(pack: WorkoutPackContents? = WorkoutPack.served) {
        guard let pack else { return nil }
        self.pack = pack
        let outline = ExerciseAnimationPalette.colors["ink"] ?? ""
        outlineInk = ExerciseAnimationPalette.pixelColor(outline)
    }

    /// The frame for `exerciseID` (`exercise-NNN`) at normalized loop `progress` (0...1), drawn by
    /// `character` at the exercise's approved camera; nil for an unknown ID or a refused motion.
    func frame(exerciseID: String, progress: Double, character: ExerciseAnimationCharacter) -> CGImage? {
        guard let pixels = framePixels(exerciseID: exerciseID, progress: progress, character: character) else {
            return nil
        }
        assert(pixels.pixels.count == Self.pixelWidth * Self.pixelHeight, "a frame fills the whole canvas")
        return pixels.makeImage()
    }

    /// The frame's raster (packed `0xAABBGGRR` pixels): `drawExercise(ctx, e, pose, person)` with the
    /// pose the baked frames play back at `progress`.
    func framePixels(exerciseID: String, progress: Double,
                     character: ExerciseAnimationCharacter) -> ExerciseAnimationRaster? {
        guard let pose = pose(exerciseID: exerciseID, progress: progress) else { return nil }
        return rasterize(pose, exerciseID: exerciseID, character: character)
    }

    /// The pose the baked frames play back at `progress` (what `sampleExercise(e, progress)` drew).
    func pose(exerciseID: String, progress: Double) -> ExerciseAnimationPose? {
        motion(exerciseID)?.pose(at: progress)
    }

    /// `drawExercise(ctx, e, pose, person)`: frames the camera (once per exercise, over the baked
    /// framing poses, as the JavaScript frames over the raw loop) and draws `pose`.
    func rasterize(_ pose: ExerciseAnimationPose, exerciseID: String,
                   character: ExerciseAnimationCharacter) -> ExerciseAnimationRaster? {
        guard let camera = camera(exerciseID: exerciseID) else { return nil }
        var painter = ExerciseAnimationPainter(raster: ExerciseAnimationRaster(outlineInk: outlineInk), pose: pose,
                                               camera: camera, character: character)
        painter.draw()
        return painter.raster
    }

    /// `frameCamera(e, 'exercise')` over the motion's 49 framing poses, cached.
    func camera(exerciseID: String) -> ExerciseAnimationCamera? {
        if let cached = cameras[exerciseID] { return cached }
        guard let motion = motion(exerciseID),
              let camera = ExerciseAnimationCameraRig.frame(motion.info, poses: motion.framingPoses) else { return nil }
        cameras[exerciseID] = camera
        return camera
    }

    /// The exercise's baked motion, read from the pack and decoded on first use; nil for an ID the pack
    /// does not animate or a file it refuses (logged once per ID).
    func motion(_ exerciseID: String) -> ExerciseAnimationMotion? {
        if let cached = motions[exerciseID] { return cached }
        guard !refused.contains(exerciseID), pack.animations.contains(where: { $0.id == exerciseID }) else { return nil }
        do {
            let motion = try ExerciseAnimationMotion(data: pack.motionData(exerciseID), motionID: exerciseID)
            if motions.count >= Self.maxCachedMotions {
                motions.removeAll()
                cameras.removeAll()
            }
            motions[exerciseID] = motion
            return motion
        } catch {
            refused.insert(exerciseID)
            FernletAuditLog.log("exercise.animation.motion.refused",
                                context: ["id": exerciseID, "reason": String(describing: error)])
            return nil
        }
    }
}
