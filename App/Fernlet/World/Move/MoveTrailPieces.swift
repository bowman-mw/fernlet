import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

// The pieces the workout trail is built from (the Move trail review, "Fernlet Move Trail", approved
// 2026-12-02): what kind of stop a plan row is and its picture, the trail's words and colours, a
// two-tone picture that reads on dark paper, and the small Sprout that stands on a stop. The standing
// trail (``MoveTrailStack``) and the runner's strip (``MoveTrailStrip``) both draw with these.

/// What a stop on the workout trail is, which picks the picture in its round node.
nonisolated enum MoveTrailStopKind: Equatable, Sendable, CaseIterable {
    /// The warm-up stretches, as one stop: the sun.
    case warmUp
    /// A movement counted in sets and reps: the dumbbell.
    case sets
    /// A timed hold or a stretch: the hourglass.
    case hold
    /// Cardio (a steady part, an interval round, a cardio line): the runner.
    case cardio
    /// The cool-down stretches, as one stop: the leaf.
    case coolDown

    /// The stop's picture. The sun is the World sun's shape in the approved page's amber: the map's
    /// bright yellow is too faint on a paper node.
    var sprite: WorldSprite {
        switch self {
        case .warmUp: WorldSprite(rows: WorldSprites.sun.rows, palette: ["y": 0xD9962A])
        case .sets: WorldSprites.dumbbell
        case .hold: MoveSprites.hourglass
        case .cardio: WorldSprites.runner
        case .coolDown: WorldSprites.leaf
        }
    }

    /// The kind of stop a plan step draws as. The warm-up and cool-down blocks are their own kinds; a
    /// cardio step, or a plan line the runner times as cardio ("Intervals - 8 × 1 min hard / 1 min
    /// easy"), is cardio; a stretch-session step, a line the runner times as stretches ("Mobility flow
    /// - 15 min") and any timed hold is a hold; everything else is counted in sets.
    static func kind(for exercise: PrescribedExercise) -> MoveTrailStopKind {
        switch exercise.block {
        case .warmUp: return .warmUp
        case .coolDown: return .coolDown
        case .cardio: return .cardio
        case .mobility: return .hold
        case .activation, .lifting: break
        }
        if WorkoutTimedSessions.isDescriptor(exercise), let timed = WorkoutTimedSessions.classify(exercise.name) {
            switch timed {
            case .steady, .intervals: return .cardio
            case .mobilityFlow, .gentleStretch: return .hold
            }
        }
        return exercise.holdSeconds == nil ? .sets : .hold
    }
}

/// The trail's own words.
nonisolated enum MoveTrailCopy {
    /// The word beside the flag that ends the standing trail; also what VoiceOver reads as the
    /// strip's value once Sprout is at the flag.
    static let finish = LocalizedStringResource(
        "moveTrail.finish", defaultValue: "Finish",
        comment: "Workout trail: labels the flag at the end of the workout trail, after the last exercise")
    /// What VoiceOver adds to a stop of the finished run's trail that was skipped or never reached,
    /// where the eye sees a stop with no tick.
    static let skipped = LocalizedStringResource(
        "moveTrail.stop.skipped", defaultValue: "Skipped",
        comment: "Finished workout, VoiceOver: read after the name of one stop on the list of the workout's stops when that stop was skipped or not reached. One stop, singular.")
    /// The strip's name for VoiceOver.
    static let stripLabel = LocalizedStringResource(
        "moveTrail.strip.label", defaultValue: "Trail",
        comment: "Guided workout, VoiceOver: the name of the row of stops across the top that shows how far through the workout you are")

    /// The strip's spoken value: "Stop 3 of 9, Goblet squat", "Stop 3 of 9" without a name, and
    /// ``finish`` once every stop is behind (`stop` past `count`).
    static func stripValue(stop: Int, of count: Int, name: String?) -> LocalizedStringResource {
        guard stop <= count else { return finish }
        guard let name, !name.isEmpty else {
            return LocalizedStringResource(
                "moveTrail.strip.value", defaultValue: "Stop \(stop) of \(count)",
                comment: "Guided workout, VoiceOver: where you are on the workout trail; the stop's number, then how many stops there are")
        }
        return LocalizedStringResource(
            "moveTrail.strip.value.named", defaultValue: "Stop \(stop) of \(count), \(name)",
            comment: "Guided workout, VoiceOver: where you are on the workout trail; the stop's number, how many stops there are, then the current exercise's name")
    }
}

/// The trail's colours, from the framed look where a surface has one and the World palette otherwise,
/// so both follow Dark Mode and Increase Contrast. Main-actor, as the look it reads is.
struct MoveTrailColours {
    /// A stop still ahead: the look's raised paper.
    let raised: Color
    /// Every stop's 2-pt frame.
    let frame: Color
    /// The dotted line: ink on light paper, cream on dark, as the map's walked line.
    let dots: Color
    /// A finished stop on the standing trail.
    let sage: Color
    /// A finished stop on the strip: the moss of a section label's square.
    let walked: Color
    /// The stop Sprout is on, on the strip: the blue button's teal.
    let here = WorldQuickStartPalette.teal
    /// Text beside the trail.
    let text: Color

    /// The colours under `look`, or the World palette's own without one.
    init(_ look: FernletFramedLook?) {
        raised = look?.raised ?? WorldPalette.paperLight
        frame = look?.ink ?? WorldPalette.ink
        dots = look?.text ?? WorldPalette.bark
        sage = look?.sage ?? WorldPalette.sage
        walked = look?.mark ?? WorldPalette.moss
        text = look?.text ?? WorldPalette.bark
    }

    /// The dotted line's stroke: the map's walked line (`WorldGroundLayer`'s traces), round 3.5-pt dots
    /// 6.5 pt apart.
    static let dotted = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round, dash: [0.5, 6])
}

/// A sprite split in two for drawing on paper: the pixels that are ink, and the rest.
nonisolated struct MoveTrailArt: Equatable, Sendable {
    /// The pixels in the sprite's own colours; nil when it has none.
    let colour: WorldSprite?
    /// The pixels drawn in the ink token (ink on light paper, cream on dark); nil when it has none.
    let ink: WorldSprite?

    /// Splits `sprite`. Its ink pixels are the keys in the design's ink (a flag's pole, the hourglass's
    /// frame) and, for one of the blue button's all-white sprites (the dumbbell, the runner), every pixel.
    init(_ sprite: WorldSprite) {
        let allWhite = !sprite.palette.isEmpty && sprite.palette.values.allSatisfy { $0 == 0xFFFFFF }
        let inkKeys = Set(sprite.palette.filter { allWhite || $0.value == WorldSprite.ink }.keys)
        colour = Self.layer(of: sprite, keeping: Set(sprite.palette.keys).subtracting(inkKeys), ink: false)
        ink = Self.layer(of: sprite, keeping: inkKeys, ink: true)
    }

    /// `sprite` with only `keys` left (every other pixel clear), in the design's ink when `ink` is on;
    /// nil when no key is kept.
    private static func layer(of sprite: WorldSprite, keeping keys: Set<Character>, ink: Bool) -> WorldSprite? {
        guard !keys.isEmpty else { return nil }
        let rows = sprite.rows.map { row in String(row.map { keys.contains($0) ? $0 : "." }) }
        let palette = sprite.palette.filter { keys.contains($0.key) }
        return WorldSprite(rows: rows, palette: ink ? palette.mapValues { _ in WorldSprite.ink } : palette)
    }
}

/// A trail picture: a sprite drawn so it reads on light and dark paper. Its ink pixels take the ink
/// token and the rest keep their colours (``MoveTrailArt``), both through ``WorldSpriteView``.
/// Decoration to VoiceOver.
struct MoveTrailPicture: View {
    /// The sprite to draw.
    let sprite: WorldSprite
    /// Points per sprite pixel.
    var scale: CGFloat = 2

    var body: some View {
        let art = MoveTrailArt(sprite)
        ZStack {
            if let colour = art.colour { WorldSpriteView(sprite: colour, scale: scale) }
            if let ink = art.ink { WorldSpriteView(sprite: ink, scale: scale, tint: WorldPalette.iconInk) }
        }
        .frame(width: CGFloat(sprite.width) * scale, height: CGFloat(sprite.height) * scale)
        .accessibilityHidden(true)
    }
}

/// The person's own Sprout, small, for a stop on the trail: its live look and what it wears, awake,
/// standing still. It never breathes or blinks here, so a sheet holding a trail runs no animation
/// clock. `resting` closes its eyes (the runner's rest). Without a store it is a plain teal dot.
/// Its feet are at the bottom of its layout box. Decoration to VoiceOver.
struct MoveTrailCompanion: View {
    /// The store its look is read from; nil draws the dot.
    var store: FernletStore?
    /// Eyes closed, while the runner rests.
    var resting = false
    /// Points per sprite pixel (the body is 20 × 22 pixels).
    var pixelScale: CGFloat = 1.3
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.fernletFramedLook) private var look

    /// Its layout size at `pixelScale`: the sprite's body, or the dot.
    static func size(pixelScale: CGFloat, hasStore: Bool) -> CGSize {
        hasStore ? WorldCompanionSprite.size(scale: pixelScale) : CGSize(width: 12, height: 12)
    }

    var body: some View {
        if let store {
            let now = WorldCompanionLook.current(store: store, at: Date(), night: .awake)
            let grid = WorldCompanionPainter.paint(state: now.state, look: now.look,
                                                   pose: WorldCompanionPose(drowsy: resting),
                                                   increasedContrast: contrast == .increased)
            WorldCompanionCanvas(grid: grid, scale: pixelScale)
                .accessibilityHidden(true)
        } else {
            Circle()
                .fill(WorldQuickStartPalette.teal)
                .overlay(Circle().strokeBorder(MoveTrailColours(look).frame, lineWidth: FernletFramedLook.frameWidth))
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)
        }
    }
}
