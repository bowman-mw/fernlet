import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The walk card's rules (hike Live Activity step 2, 2026-12-30): the snapshot a walk's numbers make, the hill's
/// columns, the words the card shows, when it may be redrawn and when it goes stale.
@MainActor
struct WalkCardRulesTests {
    private typealias State = WalkActivityAttributes.ContentState
    private nonisolated static let start = Date(timeIntervalSince1970: 2_000_000_000)
    private static let us = Locale(identifier: "en_US")
    private static let spain = Locale(identifier: "es_ES")
    private static let mexico = Locale(identifier: "es_MX")

    private static func state(metres: Double = 3_862, up: Double? = 256, down: Double? = 36.6, profile: [UInt8] = [],
                              phase: State.Phase = .walking) -> State {
        State(kind: .walk, metres: metres, up: up, down: down, profile: profile, phase: phase, ended: nil)
    }

    // MARK: The snapshot

    @Test("a walk's numbers become the card's, and a climb that is not known stays unknown")
    func snapshot() {
        let heights: [Double?] = (0..<60).map { 100 + Double($0) }
        let walking = WalkCardState.make(kind: .walk, metres: 3_862, climb: (256, 36.6), altitudes: heights)
        #expect(walking.metres == 3_862 && walking.up == 256 && walking.down == 36.6)
        #expect(walking.phase == .walking && walking.ended == nil && walking.kind == .walk)
        #expect(walking.profile.count == WalkCardState.maxColumns)

        let early = WalkCardState.make(kind: .walk, metres: 320, climb: nil, altitudes: heights)
        #expect(early.up == nil && early.down == nil)
        #expect(early.profile.isEmpty, "no hill is drawn before there is a climb to trust")
    }

    @Test("a number that is not a number is never shown")
    func badNumbers() {
        let bad = WalkCardState.make(kind: .run, metres: .nan, climb: (.infinity, 3), altitudes: [])
        #expect(bad.metres == 0 && bad.up == nil && bad.down == nil && bad.profile.isEmpty)
        let negative = WalkCardState.make(kind: .walk, metres: -4, climb: (-1, 2), altitudes: [])
        #expect(negative.metres == 0 && negative.up == nil)
    }

    @Test("the end time is kept only on the done card")
    func ended() {
        let end = Self.start.addingTimeInterval(9_065)
        let done = WalkCardState.make(kind: .run, metres: 8_208, climb: (451, 446), altitudes: [], phase: .done, ended: end)
        #expect(done.phase == .done && done.ended == end && done.kind == .run)
        let walking = WalkCardState.make(kind: .walk, metres: 8_208, climb: nil, altitudes: [], ended: end)
        #expect(walking.ended == nil)
    }

    @Test("the recorder's values map to the same snapshot")
    func fromRecorder() {
        let park = GeoPoint(45.5205, -122.6255)
        let points = (0..<40).map { RoutePoint(park.offset(east: Double($0) * 14, north: 0), altitude: 100 + Double($0)) }
        let walking = WalkCardState.walking(points: points, liveClimb: (36, 0), kind: .run)
        #expect(walking.kind == .run && walking.up == 36 && walking.down == 0)
        #expect(abs(walking.metres - 39 * 14) < 1)
        #expect(walking.profile.count == 40 && walking.profile.first == 0 && walking.profile.last == 255)

        let walk = WorldWalkRecorder.Walk(points: points, started: Self.start, ended: Self.start.addingTimeInterval(600))
        let done = WalkCardState.done(walk)
        #expect(done.phase == .done && done.ended == walk.ended)
        #expect(done.up == walk.climb?.up && done.down == walk.climb?.down)
        let fixed = WalkCardState.attributes(started: Self.start, imperial: true)
        #expect(fixed.started == Self.start && fixed.imperial)
    }

    // MARK: The hill

    @Test("the hill has at most 48 columns, from 0 at the lowest to 255 at the highest")
    func profileColumns() {
        let climb: [Double?] = (0..<5_000).map { 200 + Double($0) * 0.1 }
        let hill = WalkCardState.profile(climb)
        #expect(hill.count == 48)
        #expect(hill.first == 0 && hill.last == 255)
        #expect(zip(hill, hill.dropFirst()).allSatisfy { $0 <= $1 }, "a steady climb never steps down")
    }

    @Test("a short line has one column per height, and too few heights draw nothing")
    func profileShort() {
        #expect(WalkCardState.profile((0..<7).map { Double($0) }).isEmpty)
        #expect(WalkCardState.profile((0..<12).map { Double($0) * 10 }).count == 12)
        #expect(WalkCardState.profile([]).isEmpty)
    }

    @Test("points without a height are stepped over")
    func profileGaps() {
        var heights: [Double?] = []
        for step in 0..<40 { heights.append(step.isMultiple(of: 2) ? 100 + Double(step) : nil) }
        heights.append(Double.nan)
        heights.append(Double.infinity)
        let hill = WalkCardState.profile(heights)
        #expect(hill.count == 20 && hill.first == 0 && hill.last == 255)
    }

    @Test("a flat walk's wavering does not draw as a mountain")
    func profileFlat() {
        let flat: [Double?] = (0..<100).map { 50 + ($0.isMultiple(of: 2) ? 1.5 : -1.5) }
        let hill = WalkCardState.profile(flat)
        let top = hill.max() ?? 0
        #expect(Double(top) <= 3 / WalkCardState.minSpan * 255 + 1)
    }

    // MARK: The words

    @Test("the card's distance and heights read as the app's own outdoor forms", arguments: [true, false])
    func wordsMatchTheApp(imperial: Bool) {
        for locale in [Self.us, Self.spain, Self.mexico] {
            for metres in [0, 12, 95, 160, 804, 3_862, 8_208, 42_195, 160_934] as [Double] {
                #expect(WalkCardText.distance(metres: metres, imperial: imperial, locale: locale)
                            == OutdoorDistance.text(metres: metres, imperial: imperial, locale: locale))
            }
            for metres in [0.4, 1, 25.6, 36.6, 256, 451.1, 8_849] as [Double] {
                guard let app = OutdoorWords.height(metres: metres, imperial: imperial, locale: locale) else { continue }
                #expect(WalkCardText.height(metres: metres, imperial: imperial, locale: locale) == app)
            }
        }
        #expect(WalkCardText.metresPerMile == OutdoorDistance.metresPerMile)
    }

    @Test("the approved pages' numbers")
    func drawnNumbers() {
        #expect(WalkCardText.distance(metres: 3_862, imperial: true, locale: Self.us) == "2.4 mi")
        #expect(WalkCardText.height(metres: 256, imperial: true, locale: Self.us) == "840 ft")
        #expect(WalkCardText.height(metres: 451.1, imperial: true, locale: Self.us) == "1,480 ft")
        #expect(WalkCardText.distance(metres: 3_862, imperial: false, locale: Self.spain) == "3,9 km")
        #expect(WalkCardText.distance(metres: 3_862, imperial: false, locale: Self.mexico) == "3.9 km")
        #expect(WalkCardText.height(metres: 256, imperial: false, locale: Self.spain) == "256 m")
        #expect(WalkCardText.height(metres: nil, imperial: true, locale: Self.us) == nil)
        #expect(WalkCardText.height(metres: 0, imperial: true, locale: Self.us) == "0 ft")
        #expect(WalkCardText.distance(metres: 3_862, imperial: true, locale: Self.us, wide: true) == "2.4 miles")
        #expect(WalkCardText.height(metres: 256, imperial: false, locale: Self.spain, wide: true) == "256 metros")
    }

    @Test("a measurement splits into its number and its unit")
    func parts() {
        let miles = WalkCardText.parts("2.4 mi")
        #expect(miles.number == "2.4" && miles.unit == "mi")
        let feet = WalkCardText.parts("1,480 ft")
        #expect(feet.number == "1,480" && feet.unit == "ft")
        let spain = WalkCardText.parts("3,9\u{A0}km")
        #expect(spain.number == "3,9" && spain.unit == "km")
        let bare = WalkCardText.parts("12")
        #expect(bare.number == "12" && bare.unit.isEmpty)
    }

    @Test("the done card's time is the walk's length")
    func elapsed() {
        let end = Self.start.addingTimeInterval(2 * 3_600 + 31 * 60 + 5)
        #expect(WalkCardText.elapsed(from: Self.start, to: end, locale: Self.us) == "2:31:05")
        #expect(WalkCardText.elapsed(from: end, to: Self.start, locale: Self.us) == "0:00:00")
    }

    // MARK: When to redraw

    private static func posts(_ next: State, over shown: State?, after seconds: TimeInterval?) -> Bool {
        WalkCardRule.shouldPost(next, over: shown, postedAt: seconds == nil ? nil : start,
                                now: start.addingTimeInterval(seconds ?? 0), imperial: true, locale: us)
    }

    @Test("the first snapshot always goes")
    func firstPost() {
        #expect(Self.posts(Self.state(), over: nil, after: nil))
        #expect(Self.posts(Self.state(), over: Self.state(), after: nil))
    }

    @Test("nothing a person can read changed: no redraw, however long ago the last one was")
    func sameWords() {
        let shown = Self.state(metres: 3_862)
        // 3,870 m is still "2.4 mi", and 256.1 m still "840 ft".
        #expect(!Self.posts(Self.state(metres: 3_870, up: 256.1), over: shown, after: 600))
        #expect(!Self.posts(Self.state(profile: [1, 2, 3]), over: shown, after: 600), "the hill alone never redraws the card")
    }

    @Test("a changed number waits for 15 seconds since the last redraw")
    func gap() {
        let shown = Self.state(metres: 3_862)
        let farther = Self.state(metres: 4_100)
        #expect(!Self.posts(farther, over: shown, after: 14.9))
        #expect(Self.posts(farther, over: shown, after: 15))
        #expect(Self.posts(Self.state(up: 300), over: shown, after: 20))
        #expect(Self.posts(Self.state(down: 80), over: shown, after: 20))
        #expect(Self.posts(Self.state(up: nil, down: nil), over: shown, after: 20))
        #expect(Self.posts(farther, over: shown, after: -30), "a clock that went backwards does not hold the card")
    }

    @Test("the end is never held back")
    func endPosts() {
        #expect(Self.posts(Self.state(phase: .done), over: Self.state(), after: 1))
    }

    @Test("a walking card goes stale 30 minutes after it was sent; a done card never does")
    func stale() {
        #expect(WalkCardRule.staleDate(posted: Self.start, phase: .walking) == Self.start.addingTimeInterval(1_800))
        #expect(WalkCardRule.staleDate(posted: Self.start, phase: .done) == nil)
        #expect(WalkCardRule.clockEnd(started: Self.start) > Self.start)
        #expect(WalkCardRule.minimumGap == 15 && WalkCardRule.doneStays == 1_800)
    }

    @Test("the snapshot round-trips through the form the system carries it in")
    func codable() throws {
        let state = State(kind: .run, metres: 8_208, up: 451.1, down: 446.5, profile: Array(0..<48), phase: .done,
                          ended: Self.start)
        let data = try JSONEncoder().encode(state)
        #expect(try JSONDecoder().decode(State.self, from: data) == state)
        #expect(data.count < 600, "well inside the system's 4 KB")
    }
}
