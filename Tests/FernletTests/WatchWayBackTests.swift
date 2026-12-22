import FernletDomainModel
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Walks made up for "Back to start" (watch plan step 10b, pick G): corners in metres east and north of a park, walked at
/// 1.4 m a second with a reading each second. Nothing here is proof on a watch.
private nonisolated enum Walks {
    typealias Spot = (x: Double, y: Double)
    static let park = GeoPoint(45.5118, -122.6260)
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// The same numbers every time, so a walk that fails fails again.
    struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    static func walk(_ corners: [Spot], step: Double = 1.4) -> [Spot] {
        var spots = [corners[0]]
        for (from, to) in zip(corners, corners.dropFirst()) {
            let length = ((to.x - from.x) * (to.x - from.x) + (to.y - from.y) * (to.y - from.y)).squareRoot()
            let count = max(1, Int((length / step).rounded(.up)))
            for part in 1...count {
                let share = Double(part) / Double(count)
                spots.append((from.x + share * (to.x - from.x), from.y + share * (to.y - from.y)))
            }
        }
        return spots
    }

    /// `spots` as a watch would read them, off by about `metres` each way, drifting over some twenty seconds as GPS does.
    static func drifting(_ spots: [Spot], by metres: Double, seed: UInt64) -> [Spot] {
        var dice = Dice(state: seed), off: Spot = (0, 0)
        func roll() -> Double { (0..<6).reduce(0.0) { sum, _ in sum + Double.random(in: -1...1, using: &dice) } / 2.0.squareRoot() }
        let kept = 0.95, fresh = (1 - kept * kept).squareRoot() * metres
        return spots.map { spot in
            off = (off.x * kept + roll() * fresh, off.y * kept + roll() * fresh)
            return (spot.x + off.x, spot.y + off.y)
        }
    }

    static func point(_ spot: Spot) -> GeoPoint { park.offset(east: spot.x, north: spot.y) }

    /// The points a line keeps of `spots`: none nearer than the line's least step.
    static func line(_ spots: [Spot]) -> [GeoPoint] {
        var kept: [GeoPoint] = []
        for spot in spots {
            let next = point(spot)
            if let last = kept.last, last.distance(to: next) < RouteLineRules.minStep { continue }
            kept.append(next)
        }
        return kept
    }

    static func reading(_ spot: Spot, at second: Double, accuracy: Double = 8, isPrecise: Bool = true) -> RouteReading {
        RouteReading(point: point(spot), accuracy: accuracy, at: start.addingTimeInterval(second), isPrecise: isPrecise)
    }
}

/// What a walk back came to.
private nonisolated struct WalkedBack {
    var taps: [(tap: WatchWayBack.Tap, second: Int)] = []
    /// The metres left after each reading.
    var left: [Double] = []
    var kinds: [WatchWayBack.Tap] { taps.map(\.tap) }

    /// The largest change of the metres left between two readings.
    var largestJump: Double { zip(left, left.dropFirst()).map { abs($0 - $1) }.max() ?? 0 }
}

@Suite struct WatchWayBackTests {
    private typealias W = Walks

    /// Hands `back` one reading a second along `spots`, from `second` on.
    private func follow(_ back: inout WatchWayBack, _ spots: [W.Spot], from second: Int = 1) -> WalkedBack {
        var walked = WalkedBack()
        for (index, spot) in spots.enumerated() {
            if let tap = back.heard(W.reading(spot, at: Double(second + index))) { walked.taps.append((tap, second + index)) }
            if back.isFollowing { walked.left.append(back.metresLeft) }
        }
        return walked
    }

    private func begin(_ line: [GeoPoint]) throws -> WatchWayBack { try #require(WatchWayBack(points: line, at: W.start)) }

    /// `degrees` is `other`, give or take `slack`, round the circle.
    private func isNear(_ degrees: Double?, _ other: Double, slack: Double = 5) -> Bool {
        guard let degrees else { return false }
        let apart = abs(degrees - other).truncatingRemainder(dividingBy: 360)
        return min(apart, 360 - apart) <= slack
    }

    // MARK: Following it

    /// Along a straight line: the metres go down with the person, the pointer looks back along it, and arriving is one tap
    /// 30 m from the flag, after which nothing is left to say.
    @Test func aStraightLineLeadsBack() throws {
        var back = try begin(W.line(W.walk([(0, 0), (1_000, 0)])))
        #expect(abs(back.metresLeft - 1_000) < 5 && isNear(back.direction, 270) && back.isFollowing)
        #expect(back.start.distance(to: W.park) < 0.1)
        let walked = follow(&back, W.walk([(1_000, 0), (500, 0)]))
        #expect(walked.taps.isEmpty && walked.largestJump < 6)
        #expect(abs(back.metresLeft - 500) < 5 && isNear(back.direction, 270))
        guard case .left(let metres) = back.plate else {
            Issue.record("the plate says \(back.plate)")
            return
        }
        #expect(metres == back.metresLeft)
        #expect(back.trail.count == 1 && abs((back.trail[0].last?.distance(to: W.park) ?? 99)) < 0.1)
        #expect((back.trail[0].first?.distance(to: W.point((500, 0))) ?? 99) < 5, "the trail starts where the person is")
        let rest = follow(&back, W.walk([(500, 0), (-60, 0)]), from: 400)
        #expect(rest.kinds == [.arrived])
        #expect(!back.isFollowing && back.plate == .arrived && back.trail.isEmpty && back.direction == nil && back.metresLeft == 0)
    }

    /// Round a corner the metres are the line's, not the crow's, and so is the way the pointer looks.
    @Test func theMetresAreAlongTheLine() throws {
        var back = try begin(W.line(W.walk([(0, 0), (600, 0), (600, 600), (100, 600)])))
        #expect(abs(back.metresLeft - 1_700) < 10 && isNear(back.direction, 90), "\(back.metresLeft)")
        let walked = follow(&back, W.walk([(100, 600), (600, 600), (600, 300)]))
        #expect(walked.taps.isEmpty && abs(back.metresLeft - 900) < 10 && isNear(back.direction, 180))
    }

    /// Out 1 km and 600 m back on the same path: 400 m to go, never out to the turn again.
    @Test(arguments: [UInt64(1), 2, 3, 4, 5, 6, 7, 8]) func outAndBackIsNotWalkedAgain(_ seed: UInt64) throws {
        let out = W.drifting(W.walk([(0, 0), (1_000, 0), (400, 0)]), by: 3, seed: seed)
        var back = try begin(W.line(out))
        #expect((390...480).contains(back.metresLeft), "\(back.metresLeft)")
        let walked = follow(&back, W.drifting(W.walk([(400, 0), (0, 0)]), by: 3, seed: seed + 100))
        #expect(walked.kinds == [.arrived], "\(walked.taps)")
    }

    /// Back on the other side of a wide road, too far apart to be one path: the first metres point the long way, and soon
    /// the way home the person walks is the one followed.
    @Test func theOtherSideOfTheRoadIsFoundOnTheWay() throws {
        var back = try begin(W.line(W.walk([(0, 0), (1_000, 0), (1_000, 25), (400, 25)])))
        #expect(back.metresLeft > 1_500)
        let walked = follow(&back, W.walk([(400, 25), (300, 25), (300, 0), (0, 0)]))
        #expect(walked.kinds == [.arrived])
        let after50 = walked.left[40]
        #expect(after50 < 360, "\(after50)")
    }

    // MARK: Loops and passes side by side

    /// A figure of eight: from its second round, the way goes back to the crossing and home from there. The first round is
    /// not walked again, and passing the crossing is no jump.
    @Test func aFigureOfEightLeavesTheRoundOut() throws {
        let eight: [W.Spot] = [(0, 0), (300, 0), (500, 200), (700, 0), (500, -200), (300, 0), (100, 200), (-100, 300)]
        var back = try begin(W.line(W.walk(eight)))
        #expect(abs(back.metresLeft - 806) < 20, "\(back.metresLeft)")
        let walked = follow(&back, W.walk([(-100, 300), (100, 200), (300, 0), (0, 0)]))
        #expect(walked.kinds == [.arrived] && walked.largestJump < 40)
    }

    /// Someone who takes that first round again is still on their line: no tap, and the way goes on from where they are.
    @Test func aRoundWalkedAgainIsStillTheLine() throws {
        let eight: [W.Spot] = [(0, 0), (300, 0), (500, 200), (700, 0), (500, -200), (300, 0), (100, 200)]
        var back = try begin(W.line(W.walk(eight)))
        let walked = follow(&back, W.walk([(100, 200), (300, 0), (500, -200), (700, 0), (500, 200), (300, 0), (0, 0)]))
        #expect(walked.kinds == [.arrived], "\(walked.taps)")
    }

    /// A round nearly closed: the way is the line's, all round, and it is not over because the start is near. Walking
    /// straight to the flag is arriving all the same.
    @Test func aRoundIsFollowedRound() throws {
        let line = W.line(W.walk([(0, 0), (400, 0), (400, 400), (0, 400), (0, 60)]))
        var back = try begin(line)
        #expect(abs(back.metresLeft - 1_540) < 10 && isNear(back.direction, 0))
        let round = follow(&back, W.walk([(0, 60), (0, 400), (400, 400), (400, 0), (0, 0)]))
        #expect(round.kinds == [.arrived] && (round.taps.first?.second ?? 0) > 1_000 && round.largestJump < 40)
        var straight = try begin(line)
        #expect(follow(&straight, W.walk([(0, 60), (0, 0), (0, 1)])).kinds == [.arrived])
    }

    /// Hairpins 25 m apart, readings some metres off: the place never jumps to another leg, the leg above the start is not
    /// the start, and nobody is told they strayed.
    @Test(arguments: [UInt64(1), 2, 3, 4, 5, 6, 7, 8]) func hairpinsAreWalkedLegByLeg(_ seed: UInt64) throws {
        var corners: [W.Spot] = [(0, 0)]
        for leg in 0..<6 {
            let far = leg.isMultiple(of: 2) ? 200.0 : 0
            corners += [(far, Double(leg) * 25), (far, Double(leg + 1) * 25)]
        }
        var back = try begin(W.line(W.drifting(W.walk(corners), by: 3, seed: seed)))
        #expect(back.metresLeft > 1_200, "\(back.metresLeft): a leg was left out")
        let path = W.drifting(W.walk(corners.reversed()), by: 3, seed: seed + 100)
        let walked = follow(&back, path)
        #expect(walked.kinds == [.arrived] && walked.largestJump < 100, "\(walked.taps), \(walked.largestJump)")
        #expect((walked.taps.first?.second ?? 0) > path.count - 60, "arrived a leg early")
    }

    // MARK: Off it, and back on

    /// More than 40 m off is one tap, and the pointer turns to the nearest part; back on it is one more.
    @Test func strayingIsOneTapAndSoIsComingBack() throws {
        var back = try begin(W.line(W.walk([(0, 0), (1_000, 0)])))
        let near = follow(&back, W.walk([(1_000, 0), (700, 0), (700, 38)]))
        #expect(near.taps.isEmpty)
        let off = follow(&back, W.walk([(700, 38), (700, 150)]), from: 400)
        #expect(off.kinds == [.strayed] && back.plate == .offLine && isNear(back.direction, 180))
        let left = back.metresLeft
        let on = follow(&back, W.walk([(700, 150), (500, 100), (500, 0), (450, 0)]), from: 600)
        #expect(on.kinds == [.rejoined] && abs(back.metresLeft - 450) < 10 && left > 690)
        #expect(isNear(back.direction, 270))
    }

    /// Someone who walks on, away from the start, leaves their line too.
    @Test func walkingOnIsStraying() throws {
        var back = try begin(W.line(W.walk([(0, 0), (500, 0)])))
        let on = follow(&back, W.walk([(500, 0), (700, 0)]))
        #expect(on.kinds == [.strayed] && isNear(back.direction, 270) && abs(back.metresLeft - 500) < 10)
    }

    /// Readings that jump about 40 m, or about 30 m, don't tap again and again.
    @Test func readingsAboutTheEdgeTapOnce() throws {
        var back = try begin(W.line(W.walk([(0, 0), (1_000, 0)])))
        let edge = (0..<120).map { second -> W.Spot in (800, second.isMultiple(of: 2) ? 37 : 43) }
        #expect(follow(&back, edge).taps.isEmpty, "never 3 seconds beyond it")
        let beyond = (0..<120).map { second -> W.Spot in (800, [44, 47, 42, 45, 38, 33][second % 6]) }
        #expect(follow(&back, beyond, from: 200).kinds == [.strayed])
        let coming = (0..<120).map { second -> W.Spot in (800, second.isMultiple(of: 2) ? 28 : 33) }
        #expect(follow(&back, coming, from: 400).taps.isEmpty)
        #expect(follow(&back, Array(repeating: (800, 27), count: 10), from: 600).kinds == [.rejoined])
    }

    /// One reading far off is nothing, on the line or at the start.
    @Test func oneWildReadingIsNothing() throws {
        var back = try begin(W.line(W.walk([(0, 0), (1_000, 0)])))
        _ = follow(&back, W.walk([(1_000, 0), (800, 0)]))
        let left = back.metresLeft
        #expect(back.heard(W.reading((800, 300), at: 300)) == nil && back.metresLeft == left)
        #expect(back.heard(W.reading((800, 0), at: 301)) == nil)
        #expect(back.heard(W.reading((5, 0), at: 302)) == nil && abs(back.metresLeft - left) < 5, "at the start for one second")
        #expect(follow(&back, W.walk([(800, 0), (790, 0)]), from: 303).taps.isEmpty && back.isFollowing)
    }

    /// Approximate, poor, early and late readings say nothing, and change nothing.
    @Test func readingsThatDoNotCount() throws {
        var back = try begin(W.line(W.walk([(0, 0), (1_000, 0)])))
        _ = follow(&back, W.walk([(1_000, 0), (900, 0)]))
        let left = back.metresLeft, direction = back.direction
        for second in 200..<220 {
            #expect(back.heard(W.reading((500, 300), at: Double(second), isPrecise: false)) == nil)
            #expect(back.heard(W.reading((500, 300), at: Double(second), accuracy: 60)) == nil)
            #expect(back.heard(W.reading((500, 300), at: Double(second), accuracy: .infinity)) == nil)
            #expect(back.heard(W.reading((500, 300), at: Double(second - 199))) == nil, "out of order")
            #expect(back.heard(W.reading((500, 300), at: Double(-second))) == nil, "from before the tap")
        }
        #expect(back.metresLeft == left && back.direction == direction)
    }

    // MARK: At the start

    /// Still near the start when asked: not there at once, but within 10 m of it, or once the person went away and came back.
    @Test func askedNearTheStart() throws {
        let line = W.line(W.walk([(0, 0), (25, 0)]))
        var near = try begin(line)
        #expect(follow(&near, Array(repeating: (25, 0), count: 30)).taps.isEmpty && near.isFollowing)
        #expect(follow(&near, W.walk([(25, 0), (3, 0), (0, 0), (3, 0), (0, 0)]), from: 60).kinds == [.arrived])
        var standing = try begin(W.line(W.walk([(0, 0), (6, 0)])))
        #expect(follow(&standing, Array(repeating: (6, 0), count: 10)).kinds == [.arrived], "at the flag already")
    }

    /// A round that came back to its own door is at the start, not a whole round from it.
    @Test func aRoundFinishedIsAtTheStart() throws {
        var back = try begin(W.line(W.walk([(0, 0), (400, 0), (400, 400), (0, 400), (0, 22)])))
        let walked = follow(&back, Array(repeating: (0, 22), count: 10))
        #expect(walked.kinds == [.arrived] && walked.taps.first?.second == 4)
    }

    /// Off the line and straight home over a field: arriving is the last tap, and there is only one.
    @Test func straightHomeOverAField() throws {
        var back = try begin(W.line(W.walk([(0, 0), (0, 500), (500, 500)])))
        let walked = follow(&back, W.walk([(500, 500), (0, 0), (0, 0)]))
        #expect(walked.kinds.first == .strayed && walked.kinds.last == .arrived)
        #expect(walked.kinds.count(where: { $0 == .arrived }) == 1 && walked.kinds.count <= 3, "\(walked.taps)")
    }

    // MARK: Lines that are short, broken or long

    @Test func aLineOfOnePointLeadsNowhere() throws {
        #expect(WatchWayBack(points: [], at: W.start) == nil && WatchWayBack(points: [W.park], at: W.start) == nil)
        var two = try begin([W.park, W.point((60, 0))])
        #expect(abs(two.metresLeft - 60) < 0.5 && isNear(two.direction, 270))
        #expect(follow(&two, W.walk([(60, 0), (0, 0)])).kinds == [.arrived])
        var same = try begin([W.park, W.park])
        #expect(same.metresLeft == 0 && same.direction == nil)
        #expect(follow(&same, [(0, 0), (0, 0), (0, 0), (0, 0), (0, 0)]).kinds == [.arrived])
    }

    /// Paused at 300 m, 400 m on another way, and on again: over the ground nobody recorded the pointer leads to where the
    /// line goes on, and there is no "Off your line", whichever way round the person takes.
    @Test func groundNotRecordedIsNobodysLine() throws {
        let line = W.line(W.walk([(0, 0), (300, 0)])) + W.line(W.walk([(300, 400), (300, 800)]))
        var back = try begin(line)
        #expect(abs(back.metresLeft - 1_100) < 10 && back.trail.count == 2, "nothing is drawn between the two")
        let across = follow(&back, W.walk([(300, 800), (300, 400), (450, 300), (450, 200)]))
        #expect(across.taps.isEmpty && back.plate != .offLine)
        // From (450, 200) to the end of the first stretch, and along it.
        #expect(abs(back.metresLeft - (250 + 300)) < 10 && isNear(back.direction, 217))
        let home = follow(&back, W.walk([(450, 200), (300, 0), (0, 0)]), from: 1_000)
        #expect(home.kinds == [.arrived], "\(home.taps)")
    }

    /// A gap in the readings on the way back, through a tunnel: the place is found again on the far side.
    @Test func aSilenceOnTheWayBack() throws {
        var back = try begin(W.line(W.walk([(0, 0), (2_000, 0)])))
        _ = follow(&back, W.walk([(2_000, 0), (1_800, 0)]))
        let after = follow(&back, W.walk([(900, 0), (800, 0)]), from: 900)
        #expect(after.taps.isEmpty && abs(back.metresLeft - 800) < 10)
    }

    /// An hour of standing about on the way out is not walked again.
    @Test func standingAboutIsLeftOut() throws {
        let pause = W.drifting(Array(repeating: (500, 0), count: 3_600), by: 5, seed: 4)
        let back = try begin(W.line(W.walk([(0, 0), (500, 0)]) + pause + W.walk([(500, 0), (1_000, 0)])))
        #expect((960...1_080).contains(back.metresLeft), "\(back.metresLeft)")
    }

    /// The longest line a workout can hold: a reading far from all of it, the dearest, stays cheap even in a test build.
    @Test func aLongLineStaysCheap() throws {
        let corners = (0...430).map { place -> W.Spot in (Double(place) * 250, place.isMultiple(of: 2) ? 0 : 300) }
        let line = Array(W.line(W.walk(corners, step: 3.2)).prefix(WorldRouteCodec.maxPoints))
        #expect(line.count == WorldRouteCodec.maxPoints)
        let clock = ContinuousClock()
        var back = try begin(line)
        let spent = clock.measure {
            for second in 1...10 { _ = back.heard(W.reading((40_000, 5_000), at: Double(second))) }
        }
        #expect(back.plate == .offLine && spent / 10 < .milliseconds(300), "\(spent / 10) a reading")
    }
}

// MARK: - With the run

/// Going back while the run goes on recording, over a relaunch, and past the run's last cardio part.
@MainActor
@Suite struct WatchWayBackRunTests {
    private typealias Fixture = GuidedOutdoorFixture

    private func recorded(_ run: GuidedWorkoutRunState, to metres: Int = 400) throws -> WatchRouteLine {
        var line = try #require(WatchRouteLine(for: run))
        for second in 0...(metres / 2) { _ = line.record(Fixture.fix(Double(second) * 2, TimeInterval(second)).reading, in: run) }
        return line
    }

    /// The run records the way back too, and none of it joins the line followed.
    @Test func theWayBackIsNoPartOfTheLineFollowed() throws {
        let run = Fixture.run([Fixture.part(1_200)])
        var line = try #require(WatchRouteLine(for: run))
        #expect(!line.leadsBack && !line.beginWayBack() && line.wayBack(here: nil, at: Fixture.start) == nil)
        line = try recorded(run)
        #expect(line.wayBack(here: nil, at: Fixture.at(200)) == nil, "not before it is asked for")
        let began = line.beginWayBack()
        var back = try #require(line.wayBack(here: nil, at: Fixture.at(200)))
        let before = line.points.count, total = back.metresLeft
        #expect(began && abs(total - 400) < 6)
        for second in 1...100 {
            let reading = Fixture.fix(400 - Double(second) * 2, TimeInterval(200 + second)).reading
            _ = line.record(reading, in: run)
            #expect(back.heard(reading) == nil)
        }
        #expect(line.points.count > before && (line.metres ?? 0) > 590, "the run goes on counting")
        #expect(abs(back.metresLeft - 200) < 6)
        // The summary and the saved line hold the whole run, there and back.
        #expect((line.finished(in: run)?.summary?.metres ?? 0) > 590)
    }

    /// A relaunch goes on with the same line, and finds the place again; stopped or arrived, nothing goes on.
    @Test func goingBackOutlivesARelaunch() throws {
        let run = Fixture.run([Fixture.part(1_200)])
        var line = try recorded(run)
        _ = line.beginWayBack()
        for second in 1...100 { _ = line.record(Fixture.fix(400 - Double(second) * 2, TimeInterval(200 + second)).reading, in: run) }
        let kept = try JSONDecoder().decode(WatchRouteLine.self, from: JSONEncoder().encode(line))
        #expect(kept == line)
        var back = try #require(kept.wayBack(here: nil, at: Fixture.at(330)))
        #expect(abs(back.metresLeft - 400) < 6, "the line followed is the one at the tap")
        for second in 331...340 { #expect(back.heard(Fixture.fix(150 - Double(second - 331) * 2, TimeInterval(second)).reading) == nil) }
        #expect(abs(back.metresLeft - 132) < 6, "\(back.metresLeft)")
        line.endWayBack()
        #expect(line.wayBack(here: nil, at: Fixture.at(400)) == nil)
    }

    /// A file kept by an earlier build has no word of going back, and opens.
    @Test func anEarlierBuildsLineStillOpens() throws {
        let line = try recorded(Fixture.run([Fixture.part(600)]))
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(line)) as? [String: Any])
        #expect(object["followedBack"] == nil)
        #expect(try JSONDecoder().decode(WatchRouteLine.self, from: JSONEncoder().encode(line)).followedBack == nil)
    }

    /// Location goes on past the last cardio part while the person goes back, and never past the run, nor for one indoors.
    @Test func locationLastsAsLongAsTheWayBack() {
        var run = Fixture.run([Fixture.part(60), Fixture.lift()])
        #expect(WatchSessionRules.wantsLocation(for: run, isGoingBack: false))
        run.markSetDone(now: Fixture.at(60))
        #expect(!run.isDone && !WatchSessionRules.wantsLocation(for: run, isGoingBack: false))
        #expect(WatchSessionRules.wantsLocation(for: run, isGoingBack: true))
        #expect(!GuidedOutdoorGate.keepsReading(run, at: Fixture.at(70)), "nothing joins the line there")
        for second in 1...20 where !run.isDone { run.isResting ? run.skipRest(now: Fixture.at(70 + Double(second))) : run.markSetDone(now: Fixture.at(70 + Double(second))) }
        #expect(run.isDone && !WatchSessionRules.wantsLocation(for: run, isGoingBack: true))
        #expect(!WatchSessionRules.wantsLocation(for: Fixture.run([Fixture.part(60)], outdoor: nil), isGoingBack: true))
        #expect(!WatchSessionRules.wantsLocation(for: nil, isGoingBack: true))
    }

    /// The approved words (owner, 2026-12-21), in English as the key and one Spanish for all three.
    @Test func theWordsAreTheApprovedOnes() throws {
        let data = try Data(contentsOf: RepoRoot.url("App/FernletWatch/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let approved = ["Back to start": "Volver al inicio", "Stop going back": "Dejar de volver", "%@ back": "%@ para volver",
                        "Off your line": "Fuera de tu línea", "Back at the start": "De vuelta en el inicio"]
        let words = try RepoRoot.source("App/FernletWatch/WatchWords.swift")
        for (english, spanish) in approved {
            let entries = try #require(strings[english]?["localizations"] as? [String: [String: [String: String]]], "\(english)")
            for language in ["es", "es-MX", "es-419"] {
                #expect(entries[language]?["stringUnit"]?["value"] == spanish && entries[language]?["stringUnit"]?["state"] == "translated")
            }
            #expect(words.contains("LocalizedStringResource(\"\(english.replacingOccurrences(of: "%@", with: "\\(distance)"))\""))
        }
        let us = Locale(identifier: "en_US"), spain = Locale(identifier: "es_ES")
        #expect(OutdoorDistance.text(metres: 1_800, imperial: false, locale: us) == "1.8 km")
        #expect(OutdoorDistance.text(metres: 1_800, imperial: true, locale: us) == "1.1 mi")
        #expect(OutdoorDistance.text(metres: 1_800, imperial: false, locale: spain) == "1,8 km")
    }

    /// The keeper, which only the watch compiles: each tap goes through its own path, so it comes with the wrist down;
    /// VoiceOver hears the plate; the ten seconds end with it; and going back ends with the run.
    @Test func theKeeperGivesTheTaps() throws {
        let keeper = try RepoRoot.source("App/FernletWatch/WatchRunKeeper.swift")
        for line in ["case .strayed: give(.start)", "case .rejoined: give(.selection)", "give(.success)\n            arrivedBack()",
                     "arrivalEnd?.cancel()\n    }", "WatchAnnouncer.say(WatchWords.wayBack(plate"] {
            #expect(keeper.contains(line), "\(line)")
        }
        let drop = try #require(keeper.components(separatedBy: "private func dropRoute() {").dropFirst().first?.components(separatedBy: "\n    }").first)
        #expect(drop.contains("endWayBack()"))
        let stop = try #require(keeper.components(separatedBy: "func stopGoingBack() {").dropFirst().first?.components(separatedBy: "\n    }").first)
        #expect(!stop.contains("give(") && !stop.contains("sayPlate"), "stopping by hand taps nothing")
        #expect(WatchWayBack.arrivedSeconds == 10 && WatchWayBack.strayMetres == 40 && WatchWayBack.startMetres == 30)
    }
}
