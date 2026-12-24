// MoveTrailProgressTests.swift
// FernletTests
//
// The workout trail's arithmetic (the Move trail review, approved 2026-12-02): how a guided run's steps
// fold into trail stops (`GuidedWorkoutRunState.trailProgress`), which stop the run is at, which were
// skipped — and the small pure pieces the trail draws with (a plan step's kind of stop, a sprite split
// into its ink and its colours, the strip's layout, the hop's arc). Nothing here draws.

import CoreGraphics
import FernletLook
import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// A guided run as trail stops. `@MainActor` because the app target builds with
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, which the run state takes.
@MainActor
struct MoveTrailProgressTests {

    // MARK: Fixtures

    private typealias Step = GuidedWorkoutRunState.Exercise

    private static func run(_ steps: [Step], at index: Int = 0,
                            phase: GuidedWorkoutRunState.Phase = .working) -> GuidedWorkoutRunState {
        GuidedWorkoutRunState(
            sessionID: UUID(), committedDayKey: "2026-12-02", intensityRaw: "moderate", title: "Full Body A",
            suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "strength",
            exercises: steps, exerciseIndex: index, phase: phase, setStartedAt: Date()
        )
    }

    /// A timed stretch or hold in `block`.
    private static func hold(_ name: String, block: String, side: String? = nil) -> Step {
        Step(name: name, sets: 1, reps: "20 s", roleRaw: "accessory", fromCatalog: true, restSeconds: 0,
             holdSeconds: 20, blockRaw: block, sideRaw: side)
    }

    /// A counted movement with no load plan.
    private static func counted(_ name: String, block: String, sets: Int = 2) -> Step {
        Step(name: name, sets: sets, reps: "10–12", roleRaw: "accessory", fromCatalog: true, restSeconds: 60,
             blockRaw: block)
    }

    /// A lift the planner prescribed a load for; `calibration` "ramp" makes it a warm-up set.
    private static func lift(_ name: String, sets: Int = 4, calibration: String? = nil,
                             displayName: String? = nil) -> Step {
        let tracking = GuidedWorkoutRunState.Tracking(
            targetReps: 8, rangeLow: 30, rangeHigh: 40, suggested: 35, step: 5, unitRaw: "lb",
            equipmentRaw: "dumbbell", confidenceRaw: nil, askReasonOnOverride: false, calibrationRaw: calibration,
            easierSession: false, compoundsBefore: 0, selected: 35
        )
        return Step(name: name, sets: calibration == nil ? sets : 1, reps: "8–12", roleRaw: "main", fromCatalog: true,
                    restSeconds: 120, blockRaw: "lifting", tracking: tracking, displayName: displayName)
    }

    /// One timed cardio part of `descriptor`.
    private static func cardio(_ pace: String, round: Int?, of rounds: Int? = nil,
                               descriptor: String = "Intervals - 3 × 1 min hard / 1 min easy") -> Step {
        Step(name: "Intervals", sets: 1, reps: "60 s", roleRaw: "accessory", fromCatalog: false, restSeconds: 0,
             holdSeconds: 60, blockRaw: "cardio",
             segment: GuidedWorkoutRunState.Segment(paceRaw: pace, round: round, rounds: rounds, descriptor: descriptor))
    }

    /// The review page's session: three warm-up stretches, an activation lift, a left and right hold,
    /// a lift behind two warm-up sets, a second lift, two cool-down stretches. Twelve steps, seven stops.
    private static func strengthSteps() -> [Step] {
        [
            hold("Cat-cow", block: "warmUp"), hold("Hip circles", block: "warmUp"), hold("Arm circles", block: "warmUp"),
            counted("Pallof press", block: "activation"),
            hold("Single-leg stance", block: "activation", side: "left"),
            hold("Single-leg stance", block: "activation", side: "right"),
            lift("Goblet squat", calibration: "ramp"), lift("Goblet squat", calibration: "ramp"), lift("Goblet squat"),
            lift("Dumbbell row"),
            hold("Child's pose", block: "coolDown"), hold("Supine twist", block: "coolDown"),
        ]
    }

    // MARK: A strength run

    @Test func aStrengthRunFoldsItsStepsIntoStops() {
        let trail = Self.run(Self.strengthSteps()).trailProgress
        #expect(trail.count == 7)
        #expect(trail.stops.map(\.steps) == [0..<3, 3..<4, 4..<5, 5..<6, 6..<9, 9..<10, 10..<12])
        #expect(trail.names == ["Cat-cow", "Pallof press", "Single-leg stance", "Single-leg stance", "Goblet squat",
                                "Dumbbell row", "Child's pose"])
        #expect(trail.stops.map(\.block) == ["warmUp", "activation", "activation", "activation", "lifting", "lifting",
                                             "coolDown"])
        #expect(trail.current == 0)
        #expect(trail.currentName == "Cat-cow")
        #expect(trail.skipped.isEmpty)
    }

    /// The current stop is the one holding the run's step; its name is that step's, so the warm-up stop
    /// names the stretch being held.
    @Test func theCurrentStopFollowsTheRunsStep() {
        let expected: [(step: Int, stop: Int, name: String)] = [
            (1, 0, "Hip circles"), (2, 0, "Arm circles"), (3, 1, "Pallof press"), (4, 2, "Single-leg stance"),
            (5, 3, "Single-leg stance"), (6, 4, "Goblet squat"), (7, 4, "Goblet squat"), (8, 4, "Goblet squat"),
            (9, 5, "Dumbbell row"), (10, 6, "Child's pose"), (11, 6, "Supine twist"),
        ]
        for row in expected {
            let trail = Self.run(Self.strengthSteps(), at: row.step).trailProgress
            #expect(trail.current == row.stop, "step \(row.step)")
            #expect(trail.currentName == row.name, "step \(row.step)")
        }
    }

    /// Resting between sets leaves the trail where it is.
    @Test func restingKeepsTheStop() {
        let trail = Self.run(Self.strengthSteps(), at: 8, phase: .resting).trailProgress
        #expect(trail.current == 4)
        #expect(trail.currentName == "Goblet squat")
    }

    /// Names are the drawn ones (a translated run), while grouping reads the frozen name.
    @Test func stopsCarryTheDrawnName() {
        let steps = [Self.lift("Goblet squat", calibration: "ramp", displayName: "Sentadilla goblet"),
                     Self.lift("Goblet squat", displayName: "Sentadilla goblet")]
        let trail = Self.run(steps, at: 1).trailProgress
        #expect(trail.count == 1)
        #expect(trail.names == ["Sentadilla goblet"])
        #expect(trail.currentName == "Sentadilla goblet")
    }

    /// The same movement in two blocks is two stops, and an untagged step reads as lifting.
    @Test func aBlockChangeStartsANewStop() {
        var untagged = Self.counted("Glute bridge", block: "lifting")
        untagged.blockRaw = nil
        let steps = [Self.counted("Glute bridge", block: "activation"), Self.counted("Glute bridge", block: "lifting"), untagged]
        let trail = Self.run(steps).trailProgress
        #expect(trail.stops.map(\.steps) == [0..<1, 1..<3])
    }

    // MARK: Skipped stops

    @Test func aSkippedLiftIsASkippedStop() {
        var steps = Self.strengthSteps()
        steps[9].tracking?.skipped = true
        let trail = Self.run(steps, at: 10).trailProgress
        #expect(trail.skipped == [5])
        #expect(trail.current == 6)
    }

    /// Skipping a lift's warm-up sets does not skip the lift; skipping its working sets does, even
    /// when its warm-up sets were done.
    @Test func warmUpSetsDoNotDecideWhetherALiftWasSkipped() {
        var warmUpsSkipped = Self.strengthSteps()
        warmUpsSkipped[6].tracking?.skipped = true
        warmUpsSkipped[7].tracking?.skipped = true
        #expect(Self.run(warmUpsSkipped, at: 8).trailProgress.skipped.isEmpty)

        var workSkipped = Self.strengthSteps()
        workSkipped[8].tracking?.skipped = true
        #expect(Self.run(workSkipped, at: 9).trailProgress.skipped == [4])
    }

    /// A step with no load plan cannot be marked skipped, so a hold or stretch never reads as one.
    @Test func aStepWithNoLoadPlanIsNeverSkipped() {
        var run = Self.run(Self.strengthSteps(), at: 4)
        run.markCurrentSkipped()
        #expect(run.trailProgress.skipped.isEmpty)
    }

    /// "Finish early" ends the run where it stands: the stops after that one were never walked.
    @Test func aRunEndedEarlyLeavesTheStopsAfterItSkipped() {
        var steps = (1...5).map { Self.hold("Stretch \($0)", block: "mobility") }
        steps[0].heldSeconds = 20
        steps[1].heldSeconds = 6
        var run = Self.run(steps, at: 1)
        run.end(now: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(run.trailProgress.current == 5)
        #expect(run.trailProgress.skipped == [2, 3, 4])

        var strength = Self.run(Self.strengthSteps(), at: 8)
        strength.end(now: Date())
        #expect(strength.trailProgress.skipped == [5, 6])
    }

    /// A timed cardio round left behind with no time held was jumped ("Skip cardio"); one that held
    /// any time was walked. A run that recorded no held time at all is not judged.
    @Test func aTimedStopLeftWithNothingHeldIsSkipped() {
        var steps = [
            Self.cardio("steady", round: nil, descriptor: "Easy cardio - 5 min"),
            Self.cardio("hard", round: 1, of: 3), Self.cardio("easy", round: 1, of: 3),
            Self.cardio("hard", round: 2, of: 3), Self.cardio("easy", round: 2, of: 3),
            Self.cardio("hard", round: 3, of: 3), Self.cardio("easy", round: 3, of: 3),
            Self.hold("Child's pose", block: "coolDown"),
        ]
        #expect(Self.run(steps, at: 7).trailProgress.skipped.isEmpty)
        for index in 0...2 { steps[index].heldSeconds = 60 }
        // Round 2 held nothing and round 3 a few seconds of its hard part; the cool-down is where the run is.
        steps[5].heldSeconds = 4
        #expect(Self.run(steps, at: 7).trailProgress.skipped == [2])
        // The stop the run is on is never judged.
        #expect(Self.run(steps, at: 3).trailProgress.skipped.isEmpty)
    }

    // MARK: Cardio and stretch runs

    /// An interval run: a part with no round is its own stop, then one stop per round.
    @Test func anIntervalRunIsOneStopPerRound() {
        let steps = [
            Self.cardio("steady", round: nil, descriptor: "Easy cardio - 5 min"),
            Self.cardio("hard", round: 1, of: 3), Self.cardio("easy", round: 1, of: 3),
            Self.cardio("hard", round: 2, of: 3), Self.cardio("easy", round: 2, of: 3),
            Self.cardio("hard", round: 3, of: 3), Self.cardio("easy", round: 3, of: 3),
            Self.cardio("steady", round: nil, descriptor: "Easy cardio - 5 min"),
            Self.cardio("steady", round: nil, descriptor: "Easy cardio - 5 min"),
        ]
        let trail = Self.run(steps, at: 4).trailProgress
        #expect(trail.stops.map(\.steps) == [0..<1, 1..<3, 3..<5, 5..<7, 7..<8, 8..<9])
        #expect(trail.current == 2)
        #expect(trail.currentName == "Intervals")
        #expect(trail.skipped.isEmpty)
    }

    /// The same round number of two different lines is two stops.
    @Test func roundsOfDifferentLinesStayApart() {
        let steps = [Self.cardio("easy", round: 1, of: 1, descriptor: "Intervals - 1 × 1 min hard / 1 min easy"),
                     Self.cardio("hard", round: 1, of: 1, descriptor: "Sprints - 1 × 30 s hard / 1 min easy")]
        #expect(Self.run(steps).trailProgress.count == 2)
    }

    /// The plan's own interval line, expanded as the runner expands it: eight rounds, eight stops.
    @Test func thePlansIntervalLineExpandsToOneStopPerRound() {
        let line = PrescribedExercise(name: "Intervals - 8 × 1 min hard / 1 min easy", sets: 0, reps: "",
                                      role: .accessory, fromCatalog: false, block: .cardio)
        let steps = WorkoutTimedSessions.expand([line], feasible: []).map { step in
            Step(id: step.id, name: step.name, sets: step.sets, reps: step.reps, roleRaw: "accessory",
                 fromCatalog: step.fromCatalog, restSeconds: 0, holdSeconds: step.holdSeconds,
                 blockRaw: step.block.rawValue, segment: GuidedRunTimedLog.runSegment(step.segment))
        }
        #expect(steps.count == 16)
        let trail = Self.run(steps, at: 15).trailProgress
        #expect(trail.count == 8)
        #expect(trail.current == 7)
        #expect(Set(trail.names) == ["Intervals"])
    }

    /// A stretch session: every stretch its own stop, a left and a right side included.
    @Test func aMobilityRunIsOneStopPerStretch() {
        let steps = [
            Self.hold("Cat-cow", block: "mobility"), Self.hold("Cat-cow", block: "mobility"),
            Self.hold("Low lunge stretch", block: "mobility", side: "left"),
            Self.hold("Low lunge stretch", block: "mobility", side: "right"),
            Self.hold("Child's pose", block: "mobility"),
        ]
        let trail = Self.run(steps, at: 3).trailProgress
        #expect(trail.count == 5)
        #expect(trail.stops.map(\.steps) == [0..<1, 1..<2, 2..<3, 3..<4, 4..<5])
        #expect(trail.current == 3)
        #expect(trail.currentName == "Low lunge stretch")
    }

    // MARK: Done, empty, damaged

    /// A finished run is at the flag: `current == count`, with no current name; what was skipped stays.
    @Test func aDoneRunIsAtTheFlag() {
        var steps = Self.strengthSteps()
        steps[9].tracking?.skipped = true
        var run = Self.run(steps, at: 11)
        run.end(now: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(run.isDone)
        let trail = run.trailProgress
        #expect(trail.count == 7)
        #expect(trail.current == 7)
        #expect(trail.currentName.isEmpty)
        #expect(trail.skipped == [5])
    }

    @Test func anEmptyRunHasNoStops() {
        for phase in [GuidedWorkoutRunState.Phase.working, .done] {
            let trail = Self.run([], phase: phase).trailProgress
            #expect(trail.count == 0)
            #expect(trail.current == 0)
            #expect(trail.currentName.isEmpty)
            #expect(trail.names.isEmpty)
            #expect(trail.skipped.isEmpty)
        }
    }

    /// A cursor outside the run (a damaged file) reads as its nearest step instead of trapping.
    @Test func aCursorOutsideTheRunReadsAsItsNearestStep() {
        #expect(Self.run(Self.strengthSteps(), at: 40).trailProgress.current == 6)
        #expect(Self.run(Self.strengthSteps(), at: -3).trailProgress.current == 0)
    }
}

/// The trail's pure drawing rules: a plan step's kind of stop, a sprite's two layers, the strip's
/// layout and the hop's arc.
@MainActor
struct MoveTrailPiecesTests {

    private static func step(_ name: String, sets: Int = 3, fromCatalog: Bool = true, block: SessionBlock = .lifting,
                             holdSeconds: Int? = nil) -> PrescribedExercise {
        PrescribedExercise(name: name, sets: sets, reps: "8", role: .accessory, fromCatalog: fromCatalog, block: block,
                           holdSeconds: holdSeconds)
    }

    @Test func aPlanStepsKindOfStop() {
        #expect(MoveTrailStopKind.kind(for: Self.step("Cat-cow", block: .warmUp, holdSeconds: 20)) == .warmUp)
        #expect(MoveTrailStopKind.kind(for: Self.step("Child's pose", block: .coolDown, holdSeconds: 40)) == .coolDown)
        #expect(MoveTrailStopKind.kind(for: Self.step("Goblet squat")) == .sets)
        #expect(MoveTrailStopKind.kind(for: Self.step("Pallof press", block: .activation)) == .sets)
        #expect(MoveTrailStopKind.kind(for: Self.step("Plank", block: .activation, holdSeconds: 30)) == .hold)
        #expect(MoveTrailStopKind.kind(for: Self.step("Wall sit", holdSeconds: 45)) == .hold)
        #expect(MoveTrailStopKind.kind(for: Self.step("Cat-cow", block: .mobility, holdSeconds: 30)) == .hold)
        #expect(MoveTrailStopKind.kind(for: Self.step("Intervals", sets: 1, fromCatalog: false, block: .cardio,
                                                      holdSeconds: 60)) == .cardio)
    }

    /// A plan's descriptor line takes the kind the runner times it as; one it cannot time is counted.
    @Test func aDescriptorLinesKindOfStop() {
        func line(_ text: String) -> PrescribedExercise { Self.step(text, sets: 0, fromCatalog: false) }
        #expect(MoveTrailStopKind.kind(for: line("Intervals - 8 × 1 min hard / 1 min easy")) == .cardio)
        #expect(MoveTrailStopKind.kind(for: line("Easy cardio - 20 min")) == .cardio)
        #expect(MoveTrailStopKind.kind(for: line("Mobility flow - 15 min")) == .hold)
        #expect(MoveTrailStopKind.kind(for: line("Sport drills - 20 min")) == .sets)
    }

    @Test func everyKindHasAPictureWithEvenRows() {
        for kind in MoveTrailStopKind.allCases {
            let sprite = kind.sprite
            #expect(sprite.height > 0)
            #expect(Set(sprite.rows.map(\.count)).count == 1, "\(kind)")
        }
        for sprite in [MoveSprites.hourglass, MoveSprites.rework] {
            #expect(Set(sprite.rows.map(\.count)) == [7])
        }
        #expect(MoveSprites.rework.isMonoInk)
    }

    /// Ink pixels and the blue button's all-white sprites take the ink token; colours keep their own.
    @Test func aSpriteSplitsIntoInkAndColour() {
        let hourglass = MoveTrailArt(MoveSprites.hourglass)
        #expect(hourglass.ink?.palette == ["k": WorldSprite.ink])
        #expect(hourglass.colour?.palette == ["y": 0xD9962A])
        #expect(hourglass.ink?.rows[1] == ".k...k.")
        #expect(hourglass.colour?.rows[1] == "..yyy..")

        let dumbbell = MoveTrailArt(WorldSprites.dumbbell)
        #expect(dumbbell.colour == nil)
        #expect(dumbbell.ink?.rows == WorldSprites.dumbbell.rows)

        let leaf = MoveTrailArt(WorldSprites.leaf)
        #expect(leaf.ink == nil)
        #expect(leaf.colour == WorldSprites.leaf)

        let flag = MoveTrailArt(WorldSprites.flag)
        #expect(flag.ink?.palette == ["k": WorldSprite.ink])
        #expect(Set(flag.colour?.palette.keys.map { $0 } ?? []) == ["T", "w"])

        #expect(MoveTrailArt(WorldSprites.check).colour == nil)
    }

    /// Nine stops across 362 pt fit: the first at the left edge, the flag at the right, evenly spaced.
    @Test func aStripThatFitsSpreadsItsStops() {
        let strip = MoveTrailStripGeometry(count: 9, available: 362)
        #expect(!strip.scrolls)
        #expect(strip.width == 362)
        #expect(abs(strip.pitch - 344.0 / 9) < 0.001)
        #expect(strip.nodeCentre(0) == 7)
        #expect(strip.flagLeft == 344)
        #expect(strip.companionCentre(0) == 7)
        #expect(abs(strip.companionCentre(8) - strip.nodeCentre(8)) < 0.001)
        // At the flag Sprout stands just left of the pole, on the ground.
        #expect(abs(strip.companionCentre(9) - 334) < 0.001)
        #expect(strip.standLift(3, onNode: 7) == 7)
        #expect(strip.standLift(9, onNode: 7) == 2)
    }

    /// Fifteen stops still fit on a phone; sixteen scroll, 22 pt apart.
    @Test func aStripWithTooManyStopsScrolls() {
        #expect(!MoveTrailStripGeometry(count: 15, available: 362).scrolls)
        let strip = MoveTrailStripGeometry(count: 16, available: 362)
        #expect(strip.scrolls)
        #expect(strip.pitch == 22)
        let sixteenStopsAndTheFlag: CGFloat = 16 * 22 + 18
        #expect(strip.width == sixteenStopsAndTheFlag)
    }

    @Test func aStripWithNoStopsIsOnlyTheFlag() {
        let strip = MoveTrailStripGeometry(count: 0, available: 300)
        #expect(strip.count == 0)
        #expect(!strip.scrolls)
        #expect(strip.companionCentre(0) == strip.flagLeft - MoveTrailStripGeometry.flagStandInset)
        #expect(MoveTrailStripGeometry(count: -4, available: 300).count == 0)
    }

    /// The hop is one arc: on the ground at both ends, highest half-way, and flat when nothing moved.
    @Test func theHopIsOneArc() {
        #expect(MoveTrailHop.arc(position: 3, from: 3, to: 4, lift: 6) == 0)
        #expect(abs(MoveTrailHop.arc(position: 3.5, from: 3, to: 4, lift: 6) - 6) < 0.001)
        #expect(abs(MoveTrailHop.arc(position: 4, from: 3, to: 4, lift: 6)) < 0.001)
        #expect(abs(MoveTrailHop.arc(position: 6, from: 3, to: 9, lift: 6) - 6) < 0.001)
        #expect(MoveTrailHop.arc(position: 4, from: 4, to: 4, lift: 6) == 0)
    }

    /// VoiceOver's value: the stop's number and name, the number alone, and "Finish" at the flag.
    @Test func theStripsSpokenValue() {
        let english = Locale(identifier: "en")
        func spoken(_ resource: LocalizedStringResource) -> String {
            var resource = resource
            resource.locale = english
            return String(localized: resource)
        }
        #expect(spoken(MoveTrailCopy.stripValue(stop: 3, of: 9, name: "Goblet squat")) == "Stop 3 of 9, Goblet squat")
        #expect(spoken(MoveTrailCopy.stripValue(stop: 3, of: 9, name: nil)) == "Stop 3 of 9")
        #expect(spoken(MoveTrailCopy.stripValue(stop: 3, of: 9, name: "")) == "Stop 3 of 9")
        #expect(spoken(MoveTrailCopy.stripValue(stop: 10, of: 9, name: nil)) == "Finish")
    }
}
