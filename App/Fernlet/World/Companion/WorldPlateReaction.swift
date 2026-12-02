import Foundation

/// One of Sprout's small reactions on a panel's plate or a sheet's title line (Game feel item 1, approved
/// 2026-12-02): it eats when a meal lands, stretches when Move opens, dozes on the Sleep sheet, writes in the
/// journal, sips when water is logged and hops when something else is saved.
///
/// Each is a short run of frames (``frame(at:reduceMotion:)``) built from pieces the app already draws: the
/// plate's faces (``WorldPlateFace``), the map's hop pose and a held prop. Under Reduce Motion nothing moves:
/// a reaction is one still face for its length.
nonisolated enum WorldPlateReaction: Equatable, Sendable, CaseIterable {
    case eat, stretch, doze, write, sip, hop

    /// How long it plays, in seconds; nil while it lasts as long as its sheet shows (the doze).
    var duration: TimeInterval? {
        switch self {
        case .eat: 2.8
        case .stretch: 2.6
        case .doze: nil
        case .write, .sip: 2.2
        case .hop: 1.5
        }
    }

    /// The hop's poses, 70 ms each: a squat, the rise, the top, the fall, the landing's squash.
    static let hopPoses: [WorldHopPose] = [
        WorldHopPose(lift: 0, squash: 1), WorldHopPose(lift: 2, squash: -1), WorldHopPose(lift: 4, squash: -1),
        WorldHopPose(lift: 5, squash: 0), WorldHopPose(lift: 5, squash: 0), WorldHopPose(lift: 4, squash: 0),
        WorldHopPose(lift: 2, squash: 0), WorldHopPose(lift: 0, squash: 2), WorldHopPose(lift: 0, squash: 1), .rest,
    ]

    /// The frame `elapsed` seconds in. With `reduceMotion`, one still: no chew, no squash, no hop, no scribble.
    func frame(at elapsed: TimeInterval, reduceMotion: Bool) -> WorldPlateFrame {
        switch self {
        case .eat:
            guard !reduceMotion, elapsed < 1.2 else { return WorldPlateFrame(face: .glad) }
            return WorldPlateFrame(face: Int(elapsed / 0.2) % 2 == 0 ? .chewOpen : .chewShut)
        case .stretch:
            return WorldPlateFrame(face: .glad, hop: reduceMotion ? .rest : Self.stretchPose(at: elapsed))
        case .doze:
            return WorldPlateFrame(drowsy: true, zees: reduceMotion ? 1 : 1 + Int(elapsed / 1.1) % 2)
        case .write:
            return WorldPlateFrame(face: .lookDown, prop: .pencil(nudged: !reduceMotion && Int(elapsed / 0.22) % 2 == 1))
        case .sip:
            return elapsed < 1.3 ? WorldPlateFrame(face: .sip, prop: .bottle) : WorldPlateFrame(face: .glad, prop: .bottle)
        case .hop:
            let step = min(Self.hopPoses.count - 1, max(0, Int(elapsed / 0.07)))
            return WorldPlateFrame(face: .glad, hop: reduceMotion ? .rest : Self.hopPoses[step])
        }
    }

    /// The stretch: up tall for a second, a breath at rest, out wide for half a second, then at rest.
    private static func stretchPose(at elapsed: TimeInterval) -> WorldHopPose {
        switch elapsed {
        case 0.2..<1.2: WorldHopPose(lift: 0, squash: -2)
        case 1.4..<1.9: WorldHopPose(lift: 0, squash: 2)
        default: .rest
        }
    }

    /// Seconds between frames while it plays: the hop's 70 ms steps, or a calmer beat.
    var frameInterval: TimeInterval { self == .hop ? 0.07 : 0.1 }
}

/// One frame of a plate reaction: the face and prop over Sprout, its hop pose, and the doze's closed eyes and "z"s.
nonisolated struct WorldPlateFrame: Equatable, Sendable {
    /// The reaction's face, or nil for Sprout's own.
    var face: WorldPlateFace?
    /// What it holds for the reaction, or nil for its own side item.
    var prop: WorldPlateProp?
    /// Lifted, squashed or stretched; at rest otherwise.
    var hop = WorldHopPose.rest
    /// The doze: eyes closed in its own colour (the painter's winding-down pose).
    var drowsy = false
    /// How many "z"s float by its head: none, the small one, or both.
    var zees = 0
}
