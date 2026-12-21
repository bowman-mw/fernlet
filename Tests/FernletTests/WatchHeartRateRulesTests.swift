import Foundation
import Testing
import FernletFoundation
import FernletDomainModel
@testable import Fernlet

/// The Apple Watch's heart-rate rules in a workout it carries (watch plan step 9, owner 2026-12-20, picks B, C, D and G):
/// the offer to ease off when the heart rate stays high while lifting, the zone tap, the summary that leaves with the
/// finished workout, and the room the waiting workouts may take. Plain values, fed readings by hand: nothing in this file
/// is proof on a watch.
@MainActor
@Suite struct WatchHeartRateRulesTests {
    private typealias F = WatchLinkFixture

    /// A watch whose context lets it read heart rate (or not), holding `plan`.
    private static func watch(_ plan: F.Run, reads: Bool = true) throws -> WatchRunCarrier {
        var desk = WatchDesk(), watch = WatchRunCarrier()
        #expect(desk.offer(plan) == true)
        var context = desk.context
        context.savesToHealth = true
        context.readsHeartRate = reads
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        _ = watch.receive(try F.offer(desk), now: F.start)
        #expect(watch.plan != nil)
        return watch
    }

    /// One cardio part at `pace`, ten minutes long.
    private static func cardio(_ pace: String = F.Run.PaceToken.steady) -> F.Run {
        var plan = F.plan(names: ["Easy run"], sets: 1)
        plan.exercises = [F.Run.Exercise(name: "Easy run", sets: 1, reps: "", roleRaw: "main", fromCatalog: true, restSeconds: 0,
                                         holdSeconds: 600, blockRaw: F.Run.BlockToken.cardio,
                                         segment: .init(paceRaw: pace, round: nil, rounds: nil, descriptor: "Easy run"))]
        return plan
    }

    /// Zone 2 at 120–135, no lifting lines, and the switch as `nudges` says.
    private static func steadyZones(nudges: Bool?) -> WatchZoneRanges {
        WatchZoneRanges(aims: [.init(zone: 2, low: 120, high: 135)], nudges: nudges)
    }

    /// What readings of `bpm` every five seconds from `from` to `to` asked for: the last lifts marked, and every tap.
    private static func feed(
        _ follower: inout WatchHeartRateFollower, _ run: F.Run, _ zones: WatchZoneRanges, bpm: Int, from: Int, to: Int
    ) -> (hotLifts: [String]?, nudges: [(at: Int, band: WorkoutRunZone.Band)]) {
        var lifts: [String]?
        var nudges: [(at: Int, band: WorkoutRunZone.Band)] = []
        for second in stride(from: from, through: to, by: 5) {
            let heard = follower.heard(WatchHeartRateReading(bpm: bpm, at: F.at(Double(second))), in: run, zones: zones)
            lifts = heard.hotLifts ?? lifts
            if let band = heard.nudge { nudges.append((second, band)) }
        }
        return (lifts, nudges)
    }

    // MARK: Staying high (pick B)

    /// Two sets held high mark the lift, and the rest after it offers to ease off, once, by the iPhone's own rule: the
    /// iPhone's follower, given the maximum the two whole lines came from, marks the same lift at the same reading.
    @Test func twoHighSetsOfferToEaseOffInTheNextRest() throws {
        var watch = try Self.watch(F.plan(names: ["Squat", "Row"], sets: 3))
        var run = try F.begin(&watch)
        // 160 and 142 are 90 % and 80 % of 177.5, rounded up.
        let zones = WatchZoneRanges(aims: [], liftHigh: 160, restHigh: 142)
        var follower = WatchHeartRateFollower()
        var phone = GuidedRunHeartRate()
        func moved(_ next: F.Run, at second: Double) {
            run = next
            follower.runChanged(to: run, zones: zones, kept: nil, at: F.at(second))
            phone.runChanged(to: run, maximum: 177.5, at: F.at(second))
        }
        func readings(_ bpm: Int, from: Int, to: Int) -> [String]? {
            for second in stride(from: from, through: to, by: 5) {
                phone.reading(bpm, at: F.at(Double(second)), maximum: 177.5, target: nil)
            }
            return Self.feed(&follower, run, zones, bpm: bpm, from: from, to: to).hotLifts
        }
        moved(run, at: 0)
        #expect(readings(165, from: 0, to: 35) == nil, "one hard set is what lifting is")
        moved(try F.move(&watch) { $0.markSetDone(now: F.at(40)) }, at: 40)
        #expect(!run.offersEasing)
        moved(try F.move(&watch) { $0.skipRest(now: F.at(50)) }, at: 50)
        let marked = readings(165, from: 55, to: 90)
        #expect(marked == ["Squat"] && phone.easing.hotLifts == ["Squat"], "the watch and the iPhone part ways")
        let lifts = try #require(marked)
        run = try F.move(&watch) { $0.noteHotLifts(lifts) }
        #expect(!run.offersEasing, "in a set: the offer waits for the rest")
        moved(try F.move(&watch) { $0.markSetDone(now: F.at(95)) }, at: 95)
        #expect(run.isResting && run.offersEasing)
        #expect(readings(165, from: 100, to: 110) == nil, "marked already: nothing more to mark")
        run = try F.move(&watch) { $0.settleEasing() }
        #expect(!run.offersEasing, "any answer ends it")
        run = try F.move(&watch) { $0.noteHotLifts(["Row"]) }
        #expect(!run.offersEasing, "once in a workout")
    }

    /// Without the lifting lines nothing counts as high, and nothing at all is followed without the iPhone's numbers.
    @Test func withoutTheLinesNothingIsHigh() throws {
        var watch = try Self.watch(F.plan(names: ["Squat"], sets: 3))
        var run = try F.begin(&watch)
        var follower = WatchHeartRateFollower()
        follower.runChanged(to: run, zones: Self.steadyZones(nudges: true), kept: nil, at: F.start)
        #expect(Self.feed(&follower, run, Self.steadyZones(nudges: true), bpm: 200, from: 0, to: 35).hotLifts == nil)
        run = try F.move(&watch) { $0.markSetDone(now: F.at(40)) }
        run = try F.move(&watch) { $0.skipRest(now: F.at(50)) }
        follower.runChanged(to: run, zones: nil, kept: nil, at: F.at(50))
        let heard = follower.heard(WatchHeartRateReading(bpm: 200, at: F.at(55)), in: run, zones: nil)
        #expect(heard == WatchHeartRateFollower.Heard())
    }

    // MARK: Zone taps (pick C)

    /// A drift out of range taps once, after the part settled and the drift lasted, as on the iPhone; only with the
    /// iPhone's "Zone nudges" on, and never while paused.
    @Test func aDriftTapsOnceAndOnlyWithTheSwitchOn() throws {
        for nudges in [true, false] {
            var watch = try Self.watch(Self.cardio())
            let run = try F.begin(&watch)
            let zones = Self.steadyZones(nudges: nudges ? true : nil)
            var follower = WatchHeartRateFollower()
            follower.runChanged(to: run, zones: zones, kept: nil, at: F.start)
            let taps = Self.feed(&follower, run, zones, bpm: 150, from: 0, to: 120).nudges
            if nudges {
                #expect(taps.map(\.at) == [60] && taps.first?.band == .high, "settle 30 s, drift 30 s, once a drift")
            } else {
                #expect(taps.isEmpty, "Zone nudges is off on the iPhone")
            }
        }
        var watch = try Self.watch(Self.cardio())
        _ = try F.begin(&watch)
        let paused = try F.move(&watch) { $0.pause(now: F.at(1)) }
        var follower = WatchHeartRateFollower()
        follower.runChanged(to: paused, zones: Self.steadyZones(nudges: true), kept: nil, at: F.start)
        #expect(Self.feed(&follower, paused, Self.steadyZones(nudges: true), bpm: 150, from: 0, to: 120).nudges.isEmpty)
    }

    // MARK: The summary (D)

    /// A cardio part's highest rate held for 15 seconds, and a workout above its range, go with the finished workout
    /// and nowhere else.
    @Test func theSummaryLeavesWithTheFinishedWorkout() throws {
        var watch = try Self.watch(Self.cardio())
        let run = try F.begin(&watch)
        let zones = Self.steadyZones(nudges: nil)
        var follower = WatchHeartRateFollower()
        follower.runChanged(to: run, zones: zones, kept: nil, at: F.start)
        _ = Self.feed(&follower, run, zones, bpm: 150, from: 0, to: 200)
        let summary = follower.summary
        #expect(summary.peaks.map(\.bpm) == [150] && summary.peaks.first?.stepID == run.exercises[0].id)
        #expect(summary.cardioAboveTarget == true, "above its range for most of a cardio workout")
        watch.noteHeartRate(summary, for: run.sessionID)
        #expect(watch.heartRateShown == summary, "kept in the file until the workout ends")
        let finished = try F.finish(&watch)
        #expect(finished.watchHeartRate == summary && watch.waiting.first?.watchHeartRate == summary)
        #expect(watch.heartRateShown == nil, "the summary left with the workout")

        var off = try Self.watch(Self.cardio(), reads: false)
        let offRun = try F.begin(&off)
        off.noteHeartRate(summary, for: offRun.sessionID)
        #expect(try F.finish(&off).watchHeartRate == nil, "without heart rate there is nothing to send")
    }

    /// A short workout says nothing about being above its range, and a lift's readings reach no cardio summary.
    @Test func aShortOrLiftingWorkoutCarriesNoVerdict() throws {
        var watch = try Self.watch(Self.cardio())
        let run = try F.begin(&watch)
        var follower = WatchHeartRateFollower()
        follower.runChanged(to: run, zones: Self.steadyZones(nudges: nil), kept: nil, at: F.start)
        _ = Self.feed(&follower, run, Self.steadyZones(nudges: nil), bpm: 150, from: 0, to: 100)
        #expect(follower.summary.cardioAboveTarget == nil && follower.summary.peaks.count == 1)

        var lifting = try Self.watch(F.plan(names: ["Squat"], sets: 2))
        let lift = try F.begin(&lifting)
        let lines = WatchZoneRanges(aims: [], liftHigh: 160, restHigh: 142)
        var lifter = WatchHeartRateFollower()
        lifter.runChanged(to: lift, zones: lines, kept: nil, at: F.start)
        _ = Self.feed(&lifter, lift, lines, bpm: 190, from: 0, to: 60)
        #expect(lifter.summary.isEmpty, "a lift's readings never reach the maximum")
    }

    /// A watch app that starts over mid-workout picks the summary up from the file, and a part keeps one highest.
    @Test func theSummaryOutlivesTheAppAndKeepsOnePeakAPart() throws {
        var watch = try Self.watch(Self.cardio())
        let run = try F.begin(&watch)
        let zones = Self.steadyZones(nudges: nil)
        var follower = WatchHeartRateFollower()
        follower.runChanged(to: run, zones: zones, kept: nil, at: F.start)
        _ = Self.feed(&follower, run, zones, bpm: 140, from: 0, to: 30)
        watch.noteHeartRate(follower.summary, for: run.sessionID)
        let reopened = try JSONDecoder().decode(WatchRunCarrier.self, from: JSONEncoder().encode(watch))
        var again = WatchHeartRateFollower()
        again.runChanged(to: reopened.run, zones: reopened.zones?.ranges, kept: reopened.heartRateShown, at: F.at(40))
        #expect(again.summary.peaks.map(\.bpm) == [140])
        _ = Self.feed(&again, run, zones, bpm: 146, from: 45, to: 70)
        #expect(again.summary.peaks.map(\.bpm) == [146], "the same part, one highest")

        var many = GuidedWorkoutRunState.WatchHeartRate()
        for part in 0..<(GuidedWorkoutRunState.WatchHeartRate.maxPeaks + 6) {
            many.note(150, stepID: UUID(), set: part, at: F.start)
        }
        #expect(many.peaks.count == GuidedWorkoutRunState.WatchHeartRate.maxPeaks)
    }

    /// A run kept before the summary existed opens, and one with it comes back as it went.
    @Test func aRunWithoutTheSummaryStillOpens() throws {
        var watch = try Self.watch(Self.cardio())
        var run = try F.begin(&watch)
        run.watchHeartRate = .init(peaks: [.init(stepID: run.exercises[0].id, set: 1, bpm: 171, at: F.at(80))], cardioAboveTarget: true)
        let data = try JSONEncoder().encode(run)
        #expect(try JSONDecoder().decode(F.Run.self, from: data) == run)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["watchHeartRate"] = nil
        let older = try JSONDecoder().decode(F.Run.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(older.watchHeartRate == nil && older.sessionID == run.sessionID)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(watch)) as? [String: Any])
        for key in ["zones", "planZones", "heartRateShown"] { json[key] = nil }
        let carrier = try JSONDecoder().decode(WatchRunCarrier.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(carrier.run == watch.run && carrier.zones == nil, "a carrier kept by an earlier build opens")
    }

    // MARK: Room for the waiting workouts (pick G)

    /// Beside the count of five, at most 1 MB together: at either no new workout starts, and nothing is dropped.
    @Test func aMegabyteOfWaitingWorkoutsHoldsTheNextStart() throws {
        var desk = WatchDesk(), watch = WatchRunCarrier()
        func offerAndFinish(_ round: Int) throws -> Bool {
            var plan = F.plan(names: ["Lift \(round)"], sets: 1)
            plan.suggestionNotes = String(repeating: "x", count: 300_000)
            #expect(desk.offer(plan) == true)
            _ = watch.receive(try F.context(desk), now: F.start)
            _ = watch.receive(try F.offer(desk), now: F.start)
            guard watch.canStart, watch.start(now: F.start) != nil else { return false }
            _ = try F.finish(&watch)
            return true
        }
        for round in 1...3 { #expect(try offerAndFinish(round)) }
        #expect(watch.waitingBytes < WatchRunCarrier.maxWaitingBytes && !watch.isFull)
        #expect(try offerAndFinish(4))
        #expect(watch.waiting.count == 4 && watch.waitingBytes >= WatchRunCarrier.maxWaitingBytes)
        #expect(watch.isFull && !watch.canStart, "four long workouts fill the room before the count")
        #expect(try !offerAndFinish(5))
        #expect(watch.waiting.count == 4, "nothing is dropped to make room")
        let saved = watch.waiting[0]
        desk.noteSaved(saved.sessionID)
        _ = watch.receive(try F.message(WatchLink.Kind.saved, WatchNothing(), about: saved, link: desk.linkID), now: F.start)
        #expect(watch.waiting.count == 3 && watch.canStart, "saved on the iPhone: room again")
    }
}
