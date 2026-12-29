import CoreGraphics
import FernletDomainModel
import FernletLook
import Foundation
import WorldMapStore

/// What the onboarding map shows at one moment of the walk.
nonisolated struct OnboardingMapState: Equatable, Sendable {
    /// The stone Sprout stands on, 0...7.
    var step: Int
    /// The furthest stone reached so far (>= step). Mist and props follow this, not `step`.
    var furthest: Int
    /// Sprout's look (body colour picked at step 1).
    var appearance: CompanionAppearance
    /// A Fernlet passcode exists: the gate behind stone 2 (0-based) is shut with a gold lock; otherwise it stands open.
    var passcodeSet: Bool
    /// iCloud was chosen at the storage step: a cloud sits over the house behind stone 3 (0-based).
    var syncsToICloud: Bool
}

/// One art pixel of the onboarding map, counted from the view's top-left corner.
nonisolated struct OnboardingMapCell: Hashable, Sendable {
    /// Columns from the left edge.
    let i: Int
    /// Rows from the top edge.
    let j: Int
}

/// A prop standing on the map: which one, the stone it stands behind, and where it is drawn.
nonisolated struct OnboardingMapProp: Equatable, Identifiable, Sendable {
    /// Which prop.
    let kind: OnboardingMapPropKind
    /// The stone it stands behind, 0...7.
    let stone: Int
    /// Where its sprite is drawn, in the view's points.
    let frame: CGRect

    /// One prop of a kind stands at a time.
    var id: OnboardingMapPropKind { kind }
}

/// Where everything on the onboarding map goes (design review "Fernlet Onboarding Walk", 2026-12-02): the page's
/// drawing code laid out on a 4-pt art pixel, its eight stones spread across the real width.
///
/// Everything is anchored from the view's top with ``walkHeight``, so a view given a taller frame keeps its
/// stones, props and Sprout where they were. Pure values: the scene draws what this says.
nonisolated struct OnboardingMapLayout: Equatable, Sendable {
    /// One art pixel, in points.
    static let art: CGFloat = 4
    /// The stones of the walk, one per onboarding step.
    static let stoneCount = 8
    /// The map's share of the screen's height on a step. 34.5 % as first drawn; the owner asked for a smaller
    /// map on the merged app (2026-12-02), and at 26 % the steps' words fit under it without scrolling. At this
    /// height the walk uses the short strip's lines (``isShortStrip``), so Sprout's head clears the chips.
    static let heightShare: CGFloat = 0.26
    /// The map's share of the screen's height at accessibility text sizes (the short strip).
    static let shortStripShare: CGFloat = 0.26
    /// From the view's side to the first and last stones' centres: room for Sprout's 56-pt body.
    static let margin: CGFloat = 32
    /// A walk lower than this is the short strip: less ground under the stones and a flatter zig-zag.
    static let shortStripHeight: CGFloat = 220
    /// The walk's lines, in art pixels: the ground under the low stones' top edge, and how far the odd stones stand
    /// above the even ones.
    static let normalLines = (ground: 15, zigzag: 10)
    /// The short strip's lines.
    static let shortLines = (ground: 8, zigzag: 4)
    /// How wide Sprout's drawn body is, in art pixels.
    static let sproutWidth = 14
    /// How far Sprout's drawn body rises above its stone's top edge, in art pixels.
    static let sproutRise = 15
    /// A prop's bottom edge above its stone's top edge, in art pixels.
    static let propGap = 16
    /// The least that gap shrinks to under the chips.
    static let leastPropGap = 2
    /// The clear rows between the house's roof and the cloud over it (the page draws the cloud 32 above the stone).
    static let cloudFloat = 2
    /// The walk's corridor, in art pixels: this far above the high stones stays free of trees and rocks.
    static let corridorAbove = 33
    /// The corridor's reach below the low stones, in art pixels.
    static let corridorBelow = 6

    /// The view's width, in points.
    let width: CGFloat
    /// The height the walk is laid out for (the map's normal height).
    let walkHeight: CGFloat
    /// The bottom edge of the Back and "N of 8" chips; props stay below it where they can.
    let topInset: CGFloat

    /// A layout for a view `width` wide whose walk is `walkHeight` tall; sizes that are not finite fall back to a
    /// small phone's.
    init(width: CGFloat, walkHeight: CGFloat, topInset: CGFloat) {
        let least = 2 * Self.margin + CGFloat(Self.stoneCount - 1) * Self.art
        self.width = width.isFinite ? min(max(width, least), 4_000) : 375
        self.walkHeight = walkHeight.isFinite ? min(max(walkHeight, 120), 4_000) : 280
        self.topInset = topInset.isFinite ? max(topInset, 0) : 0
    }

    /// `step` held to the walk's stones.
    static func stone(for step: Int) -> Int {
        min(max(step, 0), stoneCount - 1)
    }

    /// `value` on the art grid.
    static func snapped(_ value: CGFloat) -> CGFloat {
        (value / art).rounded() * art
    }

    /// The walk's floor: ``walkHeight`` on the art grid, never past it.
    var floorY: CGFloat {
        (walkHeight / Self.art).rounded(.down) * Self.art
    }

    /// Whether the walk uses the short strip's lines: a walk under ``shortStripHeight``, or one where the normal
    /// lines would lift Sprout's head on the high stones above the chips' bottom edge.
    var isShortStrip: Bool {
        if walkHeight < Self.shortStripHeight { return true }
        let high = floorY - CGFloat(Self.normalLines.ground + Self.normalLines.zigzag) * Self.art
        return high - CGFloat(Self.sproutRise) * Self.art < topInset
    }

    /// The lines this walk uses (``normalLines`` or ``shortLines``).
    var lines: (ground: Int, zigzag: Int) {
        isShortStrip ? Self.shortLines : Self.normalLines
    }

    /// The top edge of the even stones (0, 2, 4, 6).
    var lowLine: CGFloat {
        floorY - CGFloat(lines.ground) * Self.art
    }

    /// The top edge of the odd stones.
    var highLine: CGFloat {
        lowLine - CGFloat(lines.zigzag) * Self.art
    }

    /// Stone `index`: its centre line (where Sprout's middle stands) and its top edge, both on the art grid.
    func stone(_ index: Int) -> CGPoint {
        let stone = Self.stone(for: index)
        let stride = (width - 2 * Self.margin) / CGFloat(Self.stoneCount - 1)
        return CGPoint(x: Self.snapped(Self.margin + CGFloat(stone) * stride), y: stone.isMultiple(of: 2) ? lowLine : highLine)
    }

    /// Stone `index` as an art pixel: its middle column and its top row.
    func cell(of index: Int) -> OnboardingMapCell {
        let at = stone(index)
        return OnboardingMapCell(i: Int((at.x / Self.art).rounded()), j: Int((at.y / Self.art).rounded()))
    }

    /// Where stone `index`'s 5 × 3 sprite is drawn: its middle column on the stone's centre line.
    func stoneFrame(_ index: Int) -> CGRect {
        let at = stone(index), rows = OnboardingMapArt.stoneRows
        return CGRect(x: at.x - 2 * Self.art, y: at.y, width: CGFloat(rows.first?.count ?? 0) * Self.art,
                      height: CGFloat(rows.count) * Self.art)
    }

    /// Where Sprout's feet stand on stone `index`: its centre line, and the bottom edge of the sprite's lowest row,
    /// which sinks one art pixel into the stone as the page draws it.
    func sproutFeet(on index: Int) -> CGPoint {
        let at = stone(index)
        return CGPoint(x: at.x, y: at.y + 2 * Self.art)
    }

    /// Sprout's drawn body for feet at `feet`: 14 art pixels wide about the centre line, 15 above the stone's top.
    static func sproutBody(feet: CGPoint) -> CGRect {
        let wide = CGFloat(sproutWidth) * art, tall = CGFloat(sproutRise + 2) * art
        return CGRect(x: feet.x - wide / 2, y: feet.y - tall, width: wide, height: tall)
    }

    /// The rows kept free of trees and rocks: from 33 art pixels above the high stones to 6 below the low ones.
    var corridor: ClosedRange<CGFloat> {
        let top = highLine - CGFloat(Self.corridorAbove) * Self.art, bottom = lowLine + CGFloat(Self.corridorBelow) * Self.art
        return min(top, bottom)...bottom
    }

    /// The rows the stones and the trail lie on, with a pixel to spare above and below: long grass and wildflowers
    /// centred on them are left out, so the path reads on the meadow.
    var path: ClosedRange<CGFloat> {
        (highLine - Self.art)...(lowLine + CGFloat(OnboardingMapArt.stoneRows.count + 1) * Self.art)
    }

    /// The dots of the trail between the stones up to `furthest`, each one art pixel: four to a stretch.
    func trailDots(furthest: Int) -> [CGRect] {
        let last = Self.stone(for: furthest)
        guard last > 0 else { return [] }
        var dots: [CGRect] = []
        for index in 0..<last {
            let from = cell(of: index), to = cell(of: index + 1)
            for share in [0.22, 0.41, 0.60, 0.79] {
                let i = NatureFogNoise.jsRoundInt(Double(from.i) + Double(to.i - from.i) * share)
                let j = NatureFogNoise.jsRoundInt(Double(from.j) + 1 + Double(to.j - from.j) * share)
                dots.append(CGRect(x: CGFloat(i) * Self.art, y: CGFloat(j) * Self.art, width: Self.art, height: Self.art))
            }
        }
        return dots
    }

    /// The mist over this walk.
    var mist: OnboardingMapMist {
        OnboardingMapMist(stones: (0..<Self.stoneCount).map { cell(of: $0) })
    }
}

nonisolated extension OnboardingMapLayout {
    /// The props standing on the map for `state`.
    func props(for state: OnboardingMapState) -> [OnboardingMapProp] {
        props(furthest: state.furthest, passcodeSet: state.passcodeSet, syncsToICloud: state.syncsToICloud)
    }

    /// The props standing once `furthest` is reached, back to front: one behind every finished stone (those before
    /// `furthest`), the gate shut or open by `passcodeSet`, the cloud over the house with `syncsToICloud`, and the
    /// flag by the last stone as soon as it is reached.
    func props(furthest: Int, passcodeSet: Bool, syncsToICloud: Bool) -> [OnboardingMapProp] {
        let reached = Self.stone(for: furthest)
        // Stone 0 is Sprout's hello (the notice board), stone 1 "Make Sprout yours" (the flowers in its colour).
        let finished: [OnboardingMapPropKind] = [.board, .flowers, passcodeSet ? .gateShut : .gateOpen, .house, .sign, .mailbox, .basket]
        var props: [OnboardingMapProp] = []
        for (stone, kind) in finished.enumerated() where stone < reached {
            let cloud = kind == .house && syncsToICloud
            let frame = propFrame(kind, stone: stone, carrying: cloud ? .cloud : nil)
            props.append(OnboardingMapProp(kind: kind, stone: stone, frame: frame))
            if cloud { props.append(OnboardingMapProp(kind: .cloud, stone: stone, frame: cloudFrame(over: frame))) }
        }
        if reached == Self.stoneCount - 1 {
            props.append(OnboardingMapProp(kind: .flag, stone: reached, frame: propFrame(.flag, stone: reached, carrying: nil)))
        }
        return props
    }

    /// Where `kind` stands behind stone `stone`: its middle column on the stone's, its bottom edge
    /// ``propGap`` art pixels above the stone's top. Where that would reach above the chips' bottom edge
    /// (``topInset``), the gap shrinks a pixel at a time, down to ``leastPropGap``, before anything overlaps them;
    /// `carrying` is what floats over the prop (the house's cloud) and must clear the chips with it.
    func propFrame(_ kind: OnboardingMapPropKind, stone: Int, carrying floating: OnboardingMapPropKind?) -> CGRect {
        let sprite = OnboardingMapArt.sprite(kind), at = self.stone(stone)
        let above = floating.map { OnboardingMapArt.sprite($0).height + Self.cloudFloat } ?? 0
        let tall = CGFloat(sprite.height + above) * Self.art
        var gap = Self.propGap
        // Bounded: at most propGap - leastPropGap turns.
        for _ in Self.leastPropGap..<Self.propGap {
            guard at.y - CGFloat(gap) * Self.art - tall < topInset else { break }
            gap -= 1
        }
        let bottom = at.y - CGFloat(gap) * Self.art
        return CGRect(x: at.x - CGFloat(sprite.width / 2) * Self.art, y: bottom - CGFloat(sprite.height) * Self.art,
                      width: CGFloat(sprite.width) * Self.art, height: CGFloat(sprite.height) * Self.art)
    }

    /// Where the cloud floats over a house drawn in `house`: its left edge on the house's, ``cloudFloat`` clear rows
    /// above the roof.
    func cloudFrame(over house: CGRect) -> CGRect {
        let sprite = OnboardingMapArt.cloud
        let tall = CGFloat(sprite.height) * Self.art
        return CGRect(x: house.minX, y: house.minY - CGFloat(Self.cloudFloat) * Self.art - tall,
                      width: CGFloat(sprite.width) * Self.art, height: tall)
    }
}

/// The morning mist over the onboarding map, as the review page computes it: lifted in an ellipse round every
/// stone reached so far (13 art pixels to each side, 25 up and down, centred 14 above the stone), its edge
/// wobbling and dithered, and gone entirely once the last stone is reached.
///
/// A `level` is the furthest stone reached as a number that can sit between two stones: the whole part's stones
/// are lifted in full, and the next stone's ellipse has grown by the fraction, which is how the mist rolls back.
nonisolated struct OnboardingMapMist: Equatable, Sendable {
    /// How a cell is drawn at one moment.
    enum Cover: Equatable, Sendable {
        /// No mist.
        case clear
        /// Mist at full strength.
        case solid
        /// Mist on its way out, at ``OnboardingMapMist/leavingOpacity(level:)``.
        case leaving
    }

    /// A run of cells in one row that draw alike.
    struct Run: Equatable, Sendable {
        /// The first cell.
        let cell: OnboardingMapCell
        /// How many cells, left to right.
        let length: Int
        /// Which of the mist's two tones (0 or 1).
        let tone: Int
        /// Whether the run is on its way out.
        let leaving: Bool
    }

    /// The lifted ellipse's reach to each side, in art pixels.
    static let radiusX = 13.0
    /// The lifted ellipse's reach up and down, in art pixels.
    static let radiusY = 25.0
    /// How far the ellipse's centre sits above a stone's top, in art pixels.
    static let lift = 14.0
    /// The most columns and rows one picture of the mist covers.
    static let reach = 400

    /// The eight stones, each its middle column and top row.
    let stones: [OnboardingMapCell]

    /// The last stone: with it reached there is no mist.
    private var last: Int { max(stones.count - 1, 0) }

    /// How far cell (`i`, `j`) is from the nearest lifted ellipse at `level`, in ellipse radii (1 on its rim).
    func distance(i: Int, j: Int, level: Double) -> Double {
        guard level.isFinite else { return .infinity }
        let whole = level.rounded(.down), part = level - whole
        var nearest = Double.infinity
        for (index, stone) in stones.enumerated() {
            let grown = Double(index) <= whole ? 1 : Double(index) == whole + 1 ? part : 0
            guard grown > 0 else { continue }
            let away = hypot(Double(i - stone.i) / Self.radiusX, (Double(j - stone.j) + Self.lift) / Self.radiusY)
            nearest = min(nearest, away / grown)
        }
        return nearest
    }

    /// The page's mist test at `level`, whatever the level: beyond the wobbling rim, or on its dithered band.
    func isBeyondRim(i: Int, j: Int, level: Double) -> Bool {
        let away = distance(i: i, j: j, level: level)
        let edge = 1 + sin(Double(i) * 0.7) * 0.06 + cos(Double(j) * 0.9) * 0.06
        return away > edge + 0.1 || (away > edge - 0.035 && (i + j) % 2 == 0)
    }

    /// Whether cell (`i`, `j`) is misted with `furthest` the furthest stone reached; never once the last stone is.
    func isMisted(i: Int, j: Int, furthest: Int) -> Bool {
        guard furthest < last else { return false }
        return isBeyondRim(i: i, j: j, level: Double(max(furthest, 0)))
    }

    /// Which of the two tones cell (`i`, `j`) takes: the second on 2 cells in 11.
    static func tone(i: Int, j: Int) -> Int {
        (i * 7 + j * 13) % 11 < 2 ? 1 : 0
    }

    /// How strong the mist on its way out is at `level`: full at a stone, gone at the next.
    static func leavingOpacity(level: Double) -> Double {
        guard level.isFinite else { return 0 }
        return 1 - (level - level.rounded(.down))
    }

    /// How cell (`i`, `j`) draws at `level`. Rolling (`rolls`), the next stone's ellipse grows and the mist is
    /// whatever lies beyond the rims, all of it on its way out while the last stone's grows. Otherwise (Reduce
    /// Motion) the mist the next stone lifts fades where it lies.
    func cover(i: Int, j: Int, level: Double, rolls: Bool) -> Cover {
        guard level.isFinite, level < Double(last) else { return .clear }
        let from = max(level, 0), whole = Int(from.rounded(.down))
        if rolls {
            guard isBeyondRim(i: i, j: j, level: from) else { return .clear }
            return whole + 1 >= last ? .leaving : .solid
        }
        guard isMisted(i: i, j: j, furthest: whole) else { return .clear }
        guard from > Double(whole) else { return .solid }
        return isMisted(i: i, j: j, furthest: whole + 1) ? .solid : .leaving
    }

    /// The mist over `columns` × `rows` cells at `level`, as runs of like cells, row by row.
    func runs(columns: Int, rows: Int, level: Double, rolls: Bool) -> [Run] {
        guard columns > 0, rows > 0, level.isFinite, level < Double(last) else { return [] }
        var runs: [Run] = []
        for j in 0..<min(rows, Self.reach) {
            var open: Run?
            for i in 0..<min(columns, Self.reach) {
                let drawn = cover(i: i, j: j, level: level, rolls: rolls), tone = Self.tone(i: i, j: j)
                if let run = open, drawn != .clear, run.tone == tone, run.leaving == (drawn == .leaving) {
                    open = Run(cell: run.cell, length: run.length + 1, tone: tone, leaving: run.leaving)
                    continue
                }
                if let run = open { runs.append(run) }
                open = drawn == .clear ? nil : Run(cell: OnboardingMapCell(i: i, j: j), length: 1, tone: tone, leaving: drawn == .leaving)
            }
            if let run = open { runs.append(run) }
        }
        return runs
    }
}

/// One hop of Sprout's from stone to stone: the live map's own leap (``WorldFootHop``, 8 pixels high over 0.6 s,
/// a stretch at take-off and a squash on landing), its feet carried along the straight line between the stones in
/// whole art pixels. A hop over two stones is the same leap, longer.
nonisolated struct OnboardingMapHop: Equatable, Sendable {
    /// Where Sprout's feet take off from, in the view's points.
    let from: CGPoint
    /// Where they land.
    let to: CGPoint
    /// When it takes off, in seconds since the reference date.
    let begin: TimeInterval
    /// How many stones it crosses.
    let stones: Int
    /// The lift Sprout already had, in sprite pixels, when a step change caught it in the air: it sinks away as
    /// this hop rises, so the body never snaps to the ground.
    let startLift: Int

    /// The live map's leap, whose pose every hop here replays.
    private static let leap = WorldFootHop(kind: .leap, from: GeoPoint(0, 0), to: GeoPoint(0, 0), begin: 0)
    /// How much longer each further stone keeps Sprout in the air.
    static let stretchPerStone = 0.35

    /// Seconds in the air for a hop over `stones` stones: the leap's 0.6 s for one, about a third longer for each
    /// further one (three at most).
    static func airtime(stones: Int) -> Double {
        leap.airtime * (1 + stretchPerStone * Double(min(max(stones, 1), 3) - 1))
    }

    /// Seconds this hop is in the air.
    var airtime: Double {
        Self.airtime(stones: stones)
    }

    /// When Sprout has landed and its landing squash is over.
    var end: TimeInterval {
        begin + airtime + Self.leap.landing.seconds
    }

    /// Whether Sprout is still in the air at `now`.
    func isFlying(at now: TimeInterval) -> Bool {
        now < begin + airtime
    }

    /// The body's pose at `now`: the leap's arc and take-off stretch over this hop's own airtime, then its
    /// landing squash, and standing from ``end`` on.
    func pose(at now: TimeInterval) -> WorldHopPose {
        let age = now - begin
        guard age >= 0, airtime > 0 else { return WorldHopPose(lift: startLift, squash: 0) }
        guard now < end else { return .rest }
        guard age < airtime else { return Self.leap.pose(at: Self.leap.airtime + (age - airtime)) }
        let share = age / airtime
        var pose = Self.leap.pose(at: share * Self.leap.airtime)
        guard startLift > 0 else { return pose }
        pose.lift = max(pose.lift, Int((Double(startLift) * (1 - share)).rounded()))
        pose.squash = 0
        return pose
    }

    /// Where Sprout's feet are at `now`, on the art grid.
    func feet(at now: TimeInterval) -> CGPoint {
        guard airtime > 0 else { return to }
        let share = min(max((now - begin) / airtime, 0), 1)
        return CGPoint(x: OnboardingMapLayout.snapped(from.x + (to.x - from.x) * share),
                       y: OnboardingMapLayout.snapped(from.y + (to.y - from.y) * share))
    }
}
