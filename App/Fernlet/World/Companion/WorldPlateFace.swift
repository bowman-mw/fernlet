import Foundation
import FernletDomainModel

/// A face Sprout pulls for a moment on a panel's plate (Game feel item 1, approved 2026-12-02): the chew of a
/// meal landing, the glad face after it, eyes down over the journal, eyes closed over a sip of water.
///
/// App-only, as the widget's feeling faces are widget-only: ``WorldPlatePainter`` swaps it in after
/// ``WorldCompanionPainter`` has painted, so the painter's twin region stays the widget's word for word.
nonisolated enum WorldPlateFace: Equatable, Sendable, CaseIterable {
    /// Mid-chew, mouth open.
    case chewOpen
    /// Mid-chew, mouth shut, cheeks full.
    case chewShut
    /// The glad face: the petted smile and a blush.
    case glad
    /// Eyes lowered over the page, a small mouth.
    case lookDown
    /// Eyes closed over a drink.
    case sip
}

/// What Sprout holds for a plate reaction, in place of its own side item.
nonisolated enum WorldPlateProp: Equatable, Sendable {
    /// The pencil of the journal's scribble; `nudged` is its other frame, a pixel down and left.
    case pencil(nudged: Bool)
    /// The water bottle of a sip.
    case bottle
}

/// Paints Sprout for a plate reaction: the app's painter first, then the reaction's face and prop over it.
///
/// **The eyes follow the owner's rule for the petted face** (2026-11-15): round eyes change with the
/// reaction; every other style, and any eyes behind glasses, stay as painted and only the mouth changes.
/// Only bare body is drawn on, so a scarf, a cap or a Studio piece stays on top.
nonisolated enum WorldPlatePainter {
    /// The bottle's colour when Sprout doesn't already hold its own.
    static let water: UInt32 = 0x5FB8D9

    /// The pencil, 6 × 7: `p` its eraser, `y` its barrel, `k` ink, `w` its bare wood tip.
    static let pencil = [".....p", "....yk", "...yyk", "..yyk.", ".yyk..", ".wk...", "k....."]

    /// Whether Sprout reacts at all: awake, and not on a resting or a sick day (its own day comes first).
    static func reacts(state: CompanionState, pose: WorldCompanionPose) -> Bool {
        !WorldCompanionPainter.closesEyes(state: state, pose: pose)
    }

    /// The frame for `state`, `look` and `pose` with `face` and `prop` over it. A Sprout that doesn't react
    /// (``reacts(state:pose:)``) is painted as the map paints it.
    static func paint(state: CompanionState, look: WorldCompanionLook, pose: WorldCompanionPose, face: WorldPlateFace?,
                      prop: WorldPlateProp?, increasedContrast: Bool = false) -> WorldCompanionGrid {
        guard reacts(state: state, pose: pose) else {
            return WorldCompanionPainter.paint(state: state, look: look, pose: pose, increasedContrast: increasedContrast)
        }
        var worn = look
        switch prop {
        case .pencil: worn.side = .none
        case .bottle where worn.side != .bottle: (worn.side, worn.sideColor) = (.bottle, water)
        case .bottle, nil: break
        }
        var grid = WorldCompanionPainter.paint(state: state, look: worn, pose: pose, increasedContrast: increasedContrast)
        let body = WorldCompanionBody(state: state, shape: worn.shape, color: worn.body, pose: pose,
                                      increasedContrast: increasedContrast)
        let layout = WorldCompanionFaceLayout(body: body, face: .state(state, pose: pose))
        if let face { swap(face, on: &grid, body: body, layout: layout, look: worn) }
        if case .pencil(let nudged) = prop { hold(pencilOn: &grid, body: body, nudged: nudged) }
        return grid
    }

    /// Swaps the painted face for `face`: the mouth and blush always, the eyes only when they are round and bare.
    private static func swap(_ face: WorldPlateFace, on grid: inout WorldCompanionGrid, body: WorldCompanionBody,
                             layout: WorldCompanionFaceLayout, look: WorldCompanionLook) {
        let changesEyes = look.eyes == .round && look.topper != .glasses && look.faceWear != .glasses
        let bare = bareColours(body: body, layout: layout, pattern: look.pattern)
        for y in 0..<WorldCompanionGrid.height {
            for x in 0..<WorldCompanionGrid.width {
                guard let piece = grid.piece(frameX: x + WorldCompanionGrid.frameX, y: y + WorldCompanionGrid.frameY) else { continue }
                let isEye = piece == .eye || (piece == .body && isLid(x, y, eyeRow: layout.eye))
                let erased = piece == .mouth || piece == .blush || piece == .tear || (changesEyes && isEye)
                if erased, let hex = bare(x, y) { grid.put(x, y, hex, as: .body) }
            }
        }
        let cells = Self.cells(of: face, eye: layout.eye, mouth: layout.mouth)
        for (x, y) in (changesEyes ? cells.eyes : []) { dot(&grid, x, y, WorldCompanionPainter.ink, as: .eye) }
        for (x, y) in cells.mouth { dot(&grid, x, y, WorldCompanionPainter.ink, as: .mouth) }
        guard cells.blushes, let cheeks = layout.cheeks else { return }
        dot(&grid, cheeks.left, layout.mouth + cheeks.rowOffset, WorldCompanionPainter.blush, as: .blush)
        dot(&grid, cheeks.right, layout.mouth + cheeks.rowOffset, WorldCompanionPainter.blush, as: .blush)
    }

    /// A tired day's upper lid: body-coloured, over a round eye's top cell.
    private static func isLid(_ x: Int, _ y: Int, eyeRow: Int) -> Bool {
        y == eyeRow && (x == 7 || x == 12)
    }

    /// Paints one cell where the body is bare, so nothing worn is drawn over.
    private static func dot(_ grid: inout WorldCompanionGrid, _ x: Int, _ y: Int, _ hex: UInt32, as piece: WorldCompanionPiece) {
        guard grid.piece(frameX: x + WorldCompanionGrid.frameX, y: y + WorldCompanionGrid.frameY) == .body else { return }
        grid.put(x, y, hex, as: piece)
    }

    /// A face's ink cells with the eyes on row `eye` and the mouth on row `mouth`, and whether it blushes.
    static func cells(of face: WorldPlateFace, eye: Int, mouth: Int) -> (eyes: [(Int, Int)], mouth: [(Int, Int)], blushes: Bool) {
        let arcs = [7, 12].flatMap { x in [(x - 1, eye + 1), (x, eye), (x + 1, eye + 1)] }
        switch face {
        case .chewOpen:
            return (arcs, [(9, mouth), (10, mouth), (9, mouth + 1), (10, mouth + 1)], false)
        case .chewShut:
            return (arcs, [(9, mouth), (10, mouth)], true)
        case .glad:
            return (arcs, [(8, mouth), (9, mouth + 1), (10, mouth + 1), (11, mouth)], true)
        case .lookDown:
            return ([7, 12].flatMap { x in [(x, eye + 1), (x, eye + 2)] }, [(9, mouth + 1), (10, mouth + 1)], false)
        case .sip:
            return ([6, 7, 12, 13].map { ($0, eye + 1) }, [(9, mouth), (10, mouth)], false)
        }
    }

    /// The body's colour under the face at a cell: its pattern's shade where the pattern paints, else the
    /// body's own (``WorldCompanionBody/pixelColor(_:_:sick:)``), as the painter leaves a cell with no face on it.
    private static func bareColours(body: WorldCompanionBody, layout: WorldCompanionFaceLayout,
                                    pattern: WorldCompanionPattern) -> (Int, Int) -> UInt32? {
        let darker = WorldCompanionPainter.mix(body.base, WorldCompanionPainter.shade, 0.38)
        let lighter = WorldCompanionPainter.mix(body.base, 0xFFFFFF, 0.45)
        var patterned: [Int: UInt32] = [:]
        for (x, y, tone) in pattern.cells(body: body, eye: layout.eye, mouth: layout.mouth)
        where body.contains(x, y) && !body.isOutline(x, y) {
            patterned[y * WorldCompanionGrid.width + x] = switch tone {
            case .darker: darker
            case .lighter: lighter
            case .moss: WorldCompanionLook.leaf
            case .mossDark: 0x557E4A
            }
        }
        return { x, y in patterned[y * WorldCompanionGrid.width + x] ?? body.pixelColor(x, y, sick: false) }
    }

    /// The pencil against the body's right side, where a side item is held; its other frame sits a pixel
    /// down and left, so the two read as a scribble.
    private static func hold(pencilOn grid: inout WorldCompanionGrid, body: WorldCompanionBody, nudged: Bool) {
        let palette: [Character: UInt32] = ["p": WorldCompanionPainter.blush, "y": WorldCompanionPainter.sun,
                                            "k": WorldCompanionPainter.ink, "w": WorldCompanionPainter.cream]
        let x0 = nudged ? 13 : 14, y0 = Int(body.cy.rounded()) + (nudged ? 1 : 0)
        for (dy, row) in pencil.enumerated() {
            for (dx, key) in row.enumerated() {
                guard let hex = palette[key] else { continue }
                grid.put(x0 + dx, y0 + dy, hex, as: .side)
            }
        }
    }
}
