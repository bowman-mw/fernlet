import FernletDomainModel
import FernletLook
import SwiftUI

/// A plate reaction under way: which one, and when it began.
nonisolated struct WorldPlatePlay: Equatable, Sendable {
    /// The reaction.
    let reaction: WorldPlateReaction
    /// When its first frame showed.
    let began: Date
}

/// Sprout on a panel's plate or a sheet's title line (Game feel item 1): the map's own painter at the map's
/// size, breathing at its band's tempo, with a reaction's frames over it while one plays.
///
/// Sprout's own day comes first: asleep, winding down, or on a resting or sick day it is drawn exactly as the
/// map draws it and no reaction shows (``WorldPlatePainter/reacts(state:pose:)``); only the Sleep sheet's doze
/// adds its "z"s. Reduce Motion stops the breath and turns a reaction into one still
/// (``WorldPlateReaction/frame(at:reduceMotion:)``). It lays out at the body's 20 × 22 footprint, the shadow
/// under its feet on the second-last row, and is hidden from VoiceOver: whoever places it names it.
struct WorldPlateSprite: View {
    /// The companion as every World picture draws it now.
    let now: WorldCompanionNow
    /// The reaction playing, or nil at rest.
    var play: WorldPlatePlay?
    /// Whether its screen is in front; off, the clock stops.
    var isActive = true
    /// Points per sprite pixel: the map's 3.
    var scale: CGFloat = WorldPlateSprite.scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    /// Points per sprite pixel on a plate and a sheet (the owner's pick Z2: the map's size).
    static let scale: CGFloat = 3

    /// Its layout size at `scale`.
    static func size(scale: CGFloat = WorldPlateSprite.scale) -> CGSize {
        WorldCompanionSprite.size(scale: scale)
    }

    var body: some View {
        let shown = WorldPlatePainter.reacts(state: now.state, pose: now.pose) || play?.reaction == .doze ? play : nil
        let tempo = shown?.reaction.frameInterval ?? now.state.animationTempo
        TimelineView(.animation(minimumInterval: tempo, paused: !isActive || (reduceMotion && shown == nil))) { timeline in
            picture(at: timeline.date, play: shown)
        }
        .frame(width: Self.size(scale: scale).width, height: Self.size(scale: scale).height)
        .accessibilityHidden(true)
    }

    /// One frame: the reaction's, or the breath's.
    private func picture(at date: Date, play: WorldPlatePlay?) -> some View {
        let frame = play.map { $0.reaction.frame(at: max(0, date.timeIntervalSince($0.began)), reduceMotion: reduceMotion) }
            ?? WorldPlateFrame()
        var pose = now.pose
        pose.drowsy = pose.drowsy || frame.drowsy
        if play == nil {
            let beat = Int(date.timeIntervalSinceReferenceDate / now.state.animationTempo)
            pose.breathIn = !reduceMotion && isActive && beat % 2 == 1
        }
        let grid = WorldPlatePainter.paint(state: now.state, look: now.look, pose: pose, face: frame.face, prop: frame.prop,
                                           increasedContrast: contrast == .increased)
        return WorldCompanionCanvas(grid: grid, scale: scale, hop: frame.hop)
            .overlay(alignment: .topLeading) {
                if frame.zees > 0 { WorldPlateZees(count: frame.zees, scale: scale) }
            }
    }
}

/// The doze's "z"s by Sprout's head: a small one, then a bigger one over the frame's top right corner, kept
/// inside a sheet's side margin. Drawn in the text colour, so they read on wood and on paper in both modes.
struct WorldPlateZees: View {
    /// One, or both.
    let count: Int
    /// Points per sprite pixel.
    let scale: CGFloat

    /// The small z, 3 × 3, and where it sits from the body's top-left cell.
    static let small = (rows: ["kkk", ".k.", "kkk"], x: 16, y: 3)
    /// The big z, 5 × 5 (the widget's asleep "z"), and where it sits.
    static let big = (rows: ["kkkkk", "...k.", "..k..", ".k...", "kkkkk"], x: 18, y: -3)

    var body: some View {
        Canvas { context, _ in
            for (index, zee) in [Self.small, Self.big].enumerated() where index < count {
                for (row, cells) in zee.rows.enumerated() {
                    for (column, key) in cells.enumerated() where key == "k" {
                        let cell = CGRect(x: CGFloat(zee.x + column) * scale, y: CGFloat(zee.y + row + 3) * scale,
                                          width: scale, height: scale)
                        context.fill(Path(cell), with: .color(WorldPalette.bark))
                    }
                }
            }
        }
        .frame(width: 26 * scale, height: 12 * scale)
        .offset(y: -3 * scale)
        .allowsHitTesting(false)
    }
}
