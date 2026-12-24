import CoreGraphics
import FernletDomainModel
import FernletLook
import Foundation
import Testing
@testable import Fernlet

/// The onboarding map's geometry, mist and hop (design review "Fernlet Onboarding Walk", 2026-12-02): eight stones
/// spread across the real width on a 4-pt art pixel, anchored from the top by the walk's height; one prop behind
/// every finished stone, kept under the chips where there is room; the page's mist test; and the live map's leap
/// carried from stone to stone.
@MainActor
struct OnboardingMapLayoutTests {
    private static let art = OnboardingMapLayout.art
    /// The phone widths the walk is drawn at, in points.
    private static let widths: [CGFloat] = [375, 393, 402, 440]

    /// A normal map on a 402 × 874 pt phone, with nothing to keep the props under.
    private static let normal = OnboardingMapLayout(width: 402, walkHeight: 301, topInset: 0)

    private static func isOnGrid(_ value: CGFloat) -> Bool {
        (value / art).rounded() * art == value
    }

    private static func state(step: Int, furthest: Int, passcodeSet: Bool = false, syncsToICloud: Bool = false) -> OnboardingMapState {
        OnboardingMapState(step: step, furthest: furthest, appearance: .standard, passcodeSet: passcodeSet, syncsToICloud: syncsToICloud)
    }

    // MARK: Stones

    /// At every phone width the eight stones run left to right on the art grid, the first a margin in, and
    /// Sprout's 56-pt body on any of them is wholly inside the view.
    @Test func stonesSpreadAcrossEveryPhoneWidthWithSproutInside() {
        for width in Self.widths {
            let layout = OnboardingMapLayout(width: width, walkHeight: 301, topInset: 0)
            let stones = (0..<OnboardingMapLayout.stoneCount).map { layout.stone($0) }
            #expect(stones.count == 8)
            #expect(stones.first?.x == OnboardingMapLayout.margin)
            let leftToRight = zip(stones, stones.dropFirst()).allSatisfy { $0.x < $1.x }
            #expect(leftToRight, "left to right at \(width)")
            let onGrid = stones.allSatisfy { Self.isOnGrid($0.x) && Self.isOnGrid($0.y) }
            #expect(onGrid, "on the 4-pt grid at \(width)")
            for index in 0..<OnboardingMapLayout.stoneCount {
                let body = OnboardingMapLayout.sproutBody(feet: layout.sproutFeet(on: index))
                #expect(body.width == 56)
                #expect(body.minX >= 0 && body.maxX <= width, "Sprout on stone \(index) at \(width): \(body)")
                #expect(body.maxY == layout.stone(index).y + 2 * Self.art, "its lowest row sinks one pixel into the stone")
            }
        }
    }

    /// Even stones lie 15 art pixels above the walk's floor, odd ones 10 higher, whatever frame the view is given;
    /// a height off the grid rounds down, never past the walk.
    @Test func theWalkIsAnchoredFromTheTopByItsHeight() {
        let layout = Self.normal
        #expect(layout.floorY == 300)
        #expect(layout.lowLine == 240)
        #expect(layout.highLine == 200)
        for index in 0..<OnboardingMapLayout.stoneCount {
            #expect(layout.stone(index).y == (index.isMultiple(of: 2) ? 240 : 200))
            #expect(layout.stoneFrame(index) == CGRect(x: layout.stone(index).x - 8, y: layout.stone(index).y, width: 20, height: 12))
            #expect(layout.cell(of: index) == OnboardingMapCell(i: Int(layout.stone(index).x / 4), j: Int(layout.stone(index).y / 4)))
        }
        #expect(OnboardingMapLayout(width: 402, walkHeight: 303.9, topInset: 0).lowLine == 240)
        // From 33 art pixels above the high stones to 6 below the low ones.
        let corridor: ClosedRange<CGFloat> = 68...264
        #expect(layout.corridor == corridor)
        #expect(layout.path.contains(200) && layout.path.contains(240 + 12))
    }

    /// A step outside the walk is held to its ends, and the furthest stone is never behind Sprout.
    @Test func stepsAreHeldToTheEightStones() {
        #expect(OnboardingMapLayout.stone(for: -3) == 0)
        #expect(OnboardingMapLayout.stone(for: 12) == 7)
        #expect(Self.normal.stone(-1) == Self.normal.stone(0))
        #expect(Self.normal.stone(9) == Self.normal.stone(7))
        let ahead = OnboardingMapTarget(Self.state(step: 5, furthest: 3))
        #expect(ahead.stone == 5 && ahead.furthest == 5)
        let back = OnboardingMapTarget(Self.state(step: 2, furthest: 6))
        #expect(back.stone == 2 && back.furthest == 6)
    }

    /// The short strip (a walk under 220 pt) keeps 8 art pixels of ground and a 4-pixel zig-zag. A taller walk uses
    /// the same lines when the normal ones would lift Sprout's head on the high stones above the chips.
    @Test func theShortStripKeepsLessGroundAndAFlatterZigZag() {
        let short = OnboardingMapLayout(width: 402, walkHeight: 219, topInset: 0)
        #expect(short.isShortStrip)
        // A typed value: `#expect` compares a CGFloat with a bare integer expression as unequal.
        let ground: CGFloat = 216 - 8 * 4
        #expect(short.lowLine == ground)
        #expect(short.highLine == short.lowLine - 4 * 4)
        #expect(!OnboardingMapLayout(width: 402, walkHeight: 220, topInset: 0).isShortStrip)
        #expect(!Self.normal.isShortStrip)
        // 26 % of an 874-pt screen is 227 pt: over the line, but Sprout's head would be at 64 pt, above chips ending at 100.
        let crowded = OnboardingMapLayout(width: 402, walkHeight: 227, topInset: 100)
        #expect(crowded.isShortStrip)
        #expect(crowded.highLine - CGFloat(OnboardingMapLayout.sproutRise) * Self.art >= 100)
        #expect(!OnboardingMapLayout(width: 402, walkHeight: 227, topInset: 60).isShortStrip)
        #expect(!OnboardingMapLayout(width: 402, walkHeight: 301, topInset: 100).isShortStrip)
    }

    /// Sizes that are not finite fall back to a small phone's instead of spreading the stones to nowhere.
    @Test func sizesThatAreNotFiniteStillLayOut() {
        let layout = OnboardingMapLayout(width: .nan, walkHeight: .infinity, topInset: -.infinity)
        #expect(layout.width == 375 && layout.walkHeight == 280 && layout.topInset == 0)
        let finite = (0..<8).allSatisfy { layout.stone($0).x.isFinite && layout.stone($0).y.isFinite }
        #expect(finite)
    }

    // MARK: Props

    /// One prop behind every finished stone: they follow the furthest stone reached, not where Sprout stands, and
    /// the flag joins as soon as the last stone is reached.
    @Test func propsFollowTheFurthestStone() {
        let layout = Self.normal
        #expect(layout.props(for: Self.state(step: 0, furthest: 0)).isEmpty)
        #expect(layout.props(for: Self.state(step: 1, furthest: 1)).map(\.kind) == [.board])
        #expect(layout.props(for: Self.state(step: 1, furthest: 5)).map(\.kind) == [.board, .flowers, .gateOpen, .house, .sign])
        #expect(layout.props(for: Self.state(step: 6, furthest: 6)).map(\.kind) == [.board, .flowers, .gateOpen, .house, .sign, .mailbox])
        let end = layout.props(for: Self.state(step: 7, furthest: 7))
        #expect(end.map(\.kind) == [.board, .flowers, .gateOpen, .house, .sign, .mailbox, .basket, .flag])
        #expect(end.map(\.stone) == [0, 1, 2, 3, 4, 5, 6, 7])
        #expect(Set(end.map(\.id)).count == end.count)
    }

    /// The two choices: a passcode shuts the gate behind stone 2, and iCloud floats a cloud over the house behind
    /// stone 3, each only once its stone is finished.
    @Test func theGateAndTheCloudFollowTheTwoChoices() {
        let layout = Self.normal
        let both = layout.props(for: Self.state(step: 4, furthest: 4, passcodeSet: true, syncsToICloud: true))
        #expect(both.map(\.kind) == [.board, .flowers, .gateShut, .house, .cloud])
        let neither = layout.props(for: Self.state(step: 4, furthest: 4))
        #expect(neither.map(\.kind) == [.board, .flowers, .gateOpen, .house])
        let early = layout.props(for: Self.state(step: 3, furthest: 3, passcodeSet: true, syncsToICloud: true))
        #expect(early.map(\.kind) == [.board, .flowers, .gateShut], "the house waits for the storage step to be finished")
        #expect(layout.props(for: Self.state(step: 2, furthest: 2, passcodeSet: true)).map(\.kind) == [.board, .flowers])
    }

    /// With room above, a prop stands with its middle column on its stone's and its bottom edge 16 art pixels above
    /// the stone's top; the cloud floats over the house's roof, as the page draws it (32 above the stone).
    @Test func propsStandBehindTheirStones() {
        let layout = Self.normal
        let props = layout.props(furthest: 7, passcodeSet: true, syncsToICloud: true)
        #expect(props.count == 9)
        for prop in props where prop.kind != .cloud {
            let sprite = OnboardingMapArt.sprite(prop.kind), stone = layout.stone(prop.stone)
            #expect(prop.frame.maxY == stone.y - 16 * Self.art, "\(prop.kind)")
            #expect(prop.frame.minX == stone.x - CGFloat(sprite.width / 2) * Self.art, "\(prop.kind)")
            #expect(prop.frame.size == CGSize(width: CGFloat(sprite.width) * Self.art, height: CGFloat(sprite.height) * Self.art))
            #expect(prop.frame.minX >= 0 && prop.frame.maxX <= layout.width, "\(prop.kind) inside the view")
        }
        let house = props.first { $0.kind == .house }?.frame ?? .zero
        let cloud = props.first { $0.kind == .cloud }?.frame ?? .zero
        #expect(cloud.minX == house.minX)
        #expect(cloud.minY == layout.stone(3).y - 32 * Self.art)
        #expect(cloud.maxY == house.minY - CGFloat(OnboardingMapLayout.cloudFloat) * Self.art)
    }

    /// Under the chips the gap to the stone shrinks, a pixel at a time and no more than needed, so no prop is drawn
    /// above their bottom edge while there is room; the house makes room for its cloud.
    @Test func propsStayUnderTheChipsWhenThereIsRoom() {
        for width in Self.widths {
            let layout = OnboardingMapLayout(width: width, walkHeight: 301, topInset: 100)
            let open = OnboardingMapLayout(width: width, walkHeight: 301, topInset: 0)
            let props = layout.props(furthest: 7, passcodeSet: true, syncsToICloud: true)
            for prop in props {
                #expect(prop.frame.minY >= 100, "\(prop.kind) at \(width): \(prop.frame)")
                #expect(Self.isOnGrid(prop.frame.minY) && Self.isOnGrid(prop.frame.minX))
                #expect(prop.frame.maxY <= layout.stone(prop.stone).y - CGFloat(OnboardingMapLayout.leastPropGap) * Self.art)
            }
            // The flag (10 rows on the high line) would top out at 96 pt: one pixel lower clears 100.
            #expect(props.last?.frame.minY == 100)
            // The low stones' props had room all along.
            let unmoved = open.props(furthest: 7, passcodeSet: true, syncsToICloud: true)
            for (prop, was) in zip(props, unmoved) where prop.stone.isMultiple(of: 2) { #expect(prop.frame == was.frame) }
        }
    }

    /// With no room at all the gap stops at its least, and the prop overlaps the chips rather than its stone.
    @Test func aPropNeverSinksOntoItsStone() {
        let layout = OnboardingMapLayout(width: 402, walkHeight: 301, topInset: 400)
        let props = layout.props(furthest: 7, passcodeSet: true, syncsToICloud: false)
        #expect(props.count == 8)
        for prop in props {
            #expect(prop.frame.maxY == layout.stone(prop.stone).y - CGFloat(OnboardingMapLayout.leastPropGap) * Self.art, "\(prop.kind)")
        }
    }

    /// Every sprite is a full rectangle whose keys all have a colour, and the flowers wear Sprout's body colour.
    @Test func everySpriteIsWholeAndTheFlowersTakeTheBodyColour() {
        for kind in OnboardingMapPropKind.allCases {
            let sprite = OnboardingMapArt.sprite(kind, body: 0xB67073)
            let whole = sprite.height > 0 && sprite.rows.allSatisfy { $0.count == sprite.width }
            #expect(whole, "\(kind)")
            let coloured = sprite.rows.joined().allSatisfy { $0 == "." || sprite.palette[$0] != nil }
            #expect(coloured, "\(kind)")
        }
        #expect(OnboardingMapArt.sprite(.flowers, body: 0xB67073).palette["C"] == 0xB67073)
        #expect(OnboardingMapArt.reachedStone(dark: false).palette == ["s": 0xFFF1CF, "d": 0xB59A6A])
        #expect(OnboardingMapArt.reachedStone(dark: true).palette != OnboardingMapArt.reachedStone(dark: false).palette)
        #expect(OnboardingMapArt.mistedStone(dark: true).palette == ["s": 0x8E94A0, "d": 0x5E6470])
        #expect(OnboardingMapArt.stoneRows.map(\.count) == [5, 5, 5])
    }

    /// Four dots to each stretch of trail already walked, each one art pixel between its two stones.
    @Test func theTrailDotsRunBetweenTheStonesReached() {
        let layout = Self.normal
        #expect(layout.trailDots(furthest: 0).isEmpty)
        #expect(layout.trailDots(furthest: 1).count == 4)
        #expect(layout.trailDots(furthest: 7).count == 28)
        for dot in layout.trailDots(furthest: 3) {
            #expect(dot.size == CGSize(width: 4, height: 4) && Self.isOnGrid(dot.minX) && Self.isOnGrid(dot.minY))
            #expect(dot.minX > layout.stone(0).x && dot.maxX < layout.stone(3).x + 4)
            #expect(dot.minY >= layout.highLine && dot.maxY <= layout.lowLine + 2 * 4)
        }
    }

    // MARK: Mist

    /// The mist is lifted round every stone reached and lies over the far ones; the cells cleared only grow as the
    /// walk goes on.
    @Test func theMistLiftsRoundTheStonesReached() {
        let layout = Self.normal, mist = layout.mist
        let first = layout.cell(of: 0), third = layout.cell(of: 3), last = layout.cell(of: 7)
        #expect(!mist.isMisted(i: first.i, j: first.j, furthest: 0), "the stone Sprout starts on")
        #expect(!mist.isMisted(i: first.i, j: first.j - 14, furthest: 0), "the middle of its clearing")
        #expect(mist.isMisted(i: last.i, j: last.j, furthest: 0), "the far end of the walk")
        #expect(mist.isMisted(i: third.i, j: third.j, furthest: 0))
        #expect(!mist.isMisted(i: third.i, j: third.j, furthest: 3))
        #expect(mist.isMisted(i: last.i, j: last.j, furthest: 3))
        #expect(mist.isMisted(i: third.i, j: 0, furthest: 3), "the top edge over a high stone stays misted: the clearing is 25 pixels tall")
        for furthest in 0..<6 {
            for j in 0..<76 {
                for i in 0..<101 where mist.isMisted(i: i, j: j, furthest: furthest + 1) {
                    #expect(mist.isMisted(i: i, j: j, furthest: furthest), "cell \(i),\(j) misted again at \(furthest + 1)")
                }
            }
        }
    }

    /// With the last stone reached there is no mist anywhere, corners included.
    @Test func nothingIsMistedOnceTheLastStoneIsReached() {
        let mist = Self.normal.mist
        for j in 0..<220 {
            for i in 0..<110 { #expect(!mist.isMisted(i: i, j: j, furthest: 7)) }
        }
        #expect(mist.runs(columns: 101, rows: 76, level: 7, rolls: true).isEmpty)
        #expect(mist.runs(columns: 101, rows: 76, level: 7, rolls: false).isEmpty)
        #expect(mist.cover(i: 0, j: 0, level: 7, rolls: true) == .clear)
        #expect(mist.isMisted(i: 0, j: 0, furthest: 6), "until then the far corner stays misted")
    }

    /// The page's own test, cell for cell: beyond the wobbling rim of the nearest ellipse (13 by 25 art pixels,
    /// centred 14 above the stone), with every other cell of the rim's band dithered.
    @Test func theMistTestIsThePages() {
        let layout = Self.normal, mist = layout.mist
        let stones = (0..<OnboardingMapLayout.stoneCount).map { layout.cell(of: $0) }
        for furthest in [0, 2, 5] {
            for j in stride(from: 0, to: 76, by: 3) {
                for i in stride(from: 0, to: 101, by: 2) {
                    var nearest = Double.infinity
                    for stone in stones.prefix(furthest + 1) {
                        nearest = min(nearest, hypot(Double(i - stone.i) / 13, (Double(j - stone.j) + 14) / 25))
                    }
                    let edge = 1 + sin(Double(i) * 0.7) * 0.06 + cos(Double(j) * 0.9) * 0.06
                    let expected = nearest > edge + 0.1 || (nearest > edge - 0.035 && (i + j) % 2 == 0)
                    #expect(mist.isMisted(i: i, j: j, furthest: furthest) == expected, "cell \(i),\(j) at \(furthest)")
                }
            }
        }
        let secondTones = (0..<11).filter { OnboardingMapMist.tone(i: $0, j: 0) == 1 }
        #expect(secondTones.count == 2, "2 cells in 11 take the second tone")
    }

    /// Rolling back, the next stone's clearing grows from its middle; with Reduce Motion the mist it lifts fades
    /// where it lies. At a whole level both draw the same mist, all of it at full strength.
    @Test func theMistRollsBackOrFadesBetweenTwoStones() {
        let layout = Self.normal, mist = layout.mist
        let next = layout.cell(of: 3), middle = OnboardingMapCell(i: next.i, j: next.j - 14)
        for j in 0..<76 {
            for i in 0..<101 {
                let expected: OnboardingMapMist.Cover = mist.isMisted(i: i, j: j, furthest: 2) ? .solid : .clear
                #expect(mist.cover(i: i, j: j, level: 2, rolls: true) == expected)
                #expect(mist.cover(i: i, j: j, level: 2, rolls: false) == expected)
            }
        }
        #expect(mist.cover(i: middle.i, j: middle.j, level: 2, rolls: true) == .solid)
        #expect(mist.cover(i: middle.i, j: middle.j, level: 2.2, rolls: true) == .clear, "the clearing opens from its middle")
        #expect(mist.cover(i: next.i, j: next.j + 6, level: 2.2, rolls: true) == .solid, "and has not reached its rim yet")
        #expect(mist.cover(i: next.i, j: next.j + 6, level: 3, rolls: true) == .clear)
        #expect(mist.cover(i: middle.i, j: middle.j, level: 2.5, rolls: false) == .leaving)
        #expect(mist.cover(i: 100, j: 0, level: 2.5, rolls: false) == .solid)
        #expect(OnboardingMapMist.leavingOpacity(level: 2.5) == 0.5)
        #expect(OnboardingMapMist.leavingOpacity(level: 3) == 1)
    }

    /// Reaching the last stone takes all the mist away: what is left while its clearing grows is on its way out.
    @Test func theLastStoneTakesAllTheMistAway() {
        let mist = Self.normal.mist
        for rolls in [true, false] {
            let runs = mist.runs(columns: 101, rows: 76, level: 6.5, rolls: rolls)
            #expect(!runs.isEmpty)
            let allLeaving = runs.allSatisfy { $0.leaving }
            #expect(allLeaving, "rolls \(rolls)")
        }
        let someStay = mist.runs(columns: 101, rows: 76, level: 5.5, rolls: true).contains { !$0.leaving }
        #expect(someStay, "before the last stone, the mist beyond the rims stays at full strength")
    }

    /// The runs cover exactly the misted cells, inside the picture, each in one tone.
    @Test func theRunsCoverExactlyTheMistedCells() {
        let mist = Self.normal.mist
        let runs = mist.runs(columns: 101, rows: 76, level: 3, rolls: true)
        var misted = 0
        for j in 0..<76 {
            for i in 0..<101 where mist.isMisted(i: i, j: j, furthest: 3) { misted += 1 }
        }
        #expect(runs.map(\.length).reduce(0, +) == misted)
        for run in runs {
            #expect(run.length >= 1 && run.cell.i >= 0 && run.cell.i + run.length <= 101 && run.cell.j >= 0 && run.cell.j < 76)
            let oneTone = (0..<run.length).allSatisfy { OnboardingMapMist.tone(i: run.cell.i + $0, j: run.cell.j) == run.tone }
            #expect(oneTone)
            #expect(!run.leaving)
        }
        #expect(mist.runs(columns: 0, rows: 76, level: 3, rolls: true).isEmpty)
        #expect(mist.runs(columns: 101, rows: 76, level: .nan, rolls: true).isEmpty)
    }

    // MARK: The hop

    /// A hop to the next stone is the live map's leap: 0.6 s in the air, 8 pixels high, a stretch at take-off, a
    /// squash on landing, then standing; its feet go straight from stone to stone on the art grid.
    @Test func aHopIsTheMapsOwnLeap() {
        let layout = Self.normal
        let hop = OnboardingMapHop(from: layout.sproutFeet(on: 2), to: layout.sproutFeet(on: 3), begin: 100, stones: 1, startLift: 0)
        #expect(hop.airtime == WorldFootHops.leapAirtime)
        #expect(hop.feet(at: 99) == hop.from && hop.feet(at: 100) == hop.from)
        #expect(hop.feet(at: 100.6) == hop.to && hop.feet(at: 105) == hop.to)
        #expect(hop.pose(at: 100.05) == WorldHopPose(lift: 2, squash: -1))
        #expect(hop.pose(at: 100.3).lift == Int(WorldFootHops.leapHeight))
        #expect(hop.pose(at: 100.65) == WorldHopPose(lift: 0, squash: 2))
        #expect(hop.pose(at: hop.end) == .rest)
        #expect(hop.isFlying(at: 100.59) && !hop.isFlying(at: 100.6))
        for tick in 0...36 {
            let feet = hop.feet(at: 100 + Double(tick) / 60)
            #expect(Self.isOnGrid(feet.x) && Self.isOnGrid(feet.y))
            #expect(feet.x >= hop.from.x && feet.x <= hop.to.x)
        }
    }

    /// Skipping a stone is one longer hop of the same height; a change of step in mid-air goes on from where
    /// Sprout is, its lift sinking into the new arc instead of snapping to the ground.
    @Test func aLongerHopAndAHopFromMidAir() {
        let layout = Self.normal
        let long = OnboardingMapHop(from: layout.sproutFeet(on: 1), to: layout.sproutFeet(on: 3), begin: 0, stones: 2, startLift: 0)
        #expect(long.airtime > WorldFootHops.leapAirtime && long.airtime < 1)
        #expect(long.airtime == OnboardingMapHop.airtime(stones: 2))
        #expect(OnboardingMapHop.airtime(stones: 1) == WorldFootHops.leapAirtime && OnboardingMapHop.airtime(stones: 0) == WorldFootHops.leapAirtime)
        #expect(long.pose(at: long.airtime / 2).lift == Int(WorldFootHops.leapHeight))
        #expect(long.pose(at: long.airtime + 0.05).squash == 2)
        #expect(OnboardingMapHop(from: .zero, to: .zero, begin: 0, stones: 9, startLift: 0).airtime <= WorldFootHops.leapAirtime * 1.7 + 0.001)
        let first = OnboardingMapHop(from: layout.sproutFeet(on: 2), to: layout.sproutFeet(on: 3), begin: 0, stones: 1, startLift: 0)
        let caught = first.pose(at: 0.3).lift
        let onward = OnboardingMapHop(from: first.feet(at: 0.3), to: layout.sproutFeet(on: 4), begin: 0.3, stones: 1, startLift: caught)
        #expect(onward.pose(at: 0.3) == WorldHopPose(lift: caught, squash: 0))
        #expect(onward.pose(at: 0.33).lift >= caught - 1, "no drop to the ground")
        #expect(onward.feet(at: 0.3) == first.feet(at: 0.3))
        #expect(onward.feet(at: onward.end) == layout.sproutFeet(on: 4))
        #expect(onward.pose(at: onward.end) == .rest)
    }
}
