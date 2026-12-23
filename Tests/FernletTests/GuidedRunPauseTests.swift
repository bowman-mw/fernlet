import Foundation
import Testing
import AppServices
import FernletDomainModel
import FernletUI
@testable import Fernlet

/// Pausing a guided workout (watch plan step 3; the look approved 2026-12-19): the time stands still where it
/// was, nothing cues or moves on, "Resume" goes on from the same second, and the Lock Screen can resume but
/// never pause.
@MainActor
@Suite struct GuidedRunPauseTests {
    private typealias Run = GuidedWorkoutRunState
    private typealias Zone = WorkoutActivityAttributes.ContentState.Zone

    /// "Now" on a whole second, so a run written to the app group reads back with the same dates.
    private let start = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))

    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    /// A two-lift run, its first set begun at ``start``; `hold` makes each step a timed one.
    private func run(sets: Int = 3, hold: Int? = nil, cardio: Bool = false) -> Run {
        var run = Run(
            sessionID: UUID(), committedDayKey: "2026-12-19", intensityRaw: "moderate", title: "Legs",
            suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: cardio ? "cardio" : "fullBody",
            exercises: ["Goblet squat", "Row"].map {
                Run.Exercise(name: $0, sets: sets, reps: "10", roleRaw: "main", fromCatalog: true, restSeconds: 90,
                             holdSeconds: hold, blockRaw: cardio ? "cardio" : "lifting",
                             segment: cardio ? Run.Segment(paceRaw: "hard", round: nil, rounds: nil, descriptor: $0) : nil)
            }, updatedAt: start)
        run.begin(now: start)
        return run
    }

    private func resting() -> Run {
        var run = run()
        run.markSetDone(now: start)
        return run
    }

    // MARK: The time left

    @Test func thePausedTimeIsTheCountdownsOwnSecond() {
        var rest = resting()
        #expect(rest.pausedSecondsLeft == nil, "nothing is paused yet")
        rest.pause(now: at(5.6))
        #expect(rest.pausedSecondsLeft == 85, "84.4 s left draws as 1:25, as the countdown does")

        var over = resting()
        over.pause(now: at(200))
        #expect(over.pausedSecondsLeft == 0, "a rest that had run out stands at zero")

        var leadIn = run(hold: 30)
        leadIn.pause(now: at(2))
        #expect(leadIn.pausedSecondsLeft == 30, "the whole hold is still to come")
        var holding = run(hold: 30)
        holding.pause(now: at(15))
        #expect(holding.pausedSecondsLeft == 20)

        var counted = run()
        counted.pause(now: at(15))
        #expect(counted.isPaused && counted.pausedSecondsLeft == nil)
    }

    /// The file keeps whole seconds; a relaunch must show the time the pause showed.
    @Test func thePausedTimeIsTheSameAfterARelaunch() {
        let file = GuidedWorkoutRunStateStore(directory: uniqueAppGroupDirectory())
        for (begun, paused) in [(0.8, 1.1), (0.2, 0.9), (0.5, 7.4), (0.99, 30.01)] {
            for hold in [nil, 45] {
                var run = run(hold: hold)
                run.begin(now: at(begun))
                if hold == nil { run.markSetDone(now: at(begun)) }
                run.pause(now: at(paused))
                #expect(file.write(run))
                #expect(run.pausedSecondsLeft != nil && file.read()?.pausedSecondsLeft == run.pausedSecondsLeft)
                #expect((run.pausedAt ?? .distantFuture) <= at(paused))
            }
        }
    }

    @Test func thePausedTimeIsDrawnAsAClock() {
        #expect(GuidedPausedTime.clock(84) == "1:24")
        #expect(GuidedPausedTime.clock(20) == "0:20")
        #expect(GuidedPausedTime.clock(-3) == "0:00")
        #expect(GuidedPausedTime.clock(3_661) == "1:01:01")
    }

    @Test func aPausedRestIsNeverOverAndComesBackOver() throws {
        var rest = resting()
        let end = try #require(rest.restEndsAt)
        #expect(rest.isRestOver(finishedEnd: end))
        rest.pause(now: at(95))
        #expect(!rest.isRestOver(finishedEnd: end), "paused, the button says Resume")
        rest.resume(now: at(155))
        #expect(rest.restEndsAt == end.addingTimeInterval(60))
        #expect(rest.isRestOver(finishedEnd: rest.restEndsAt))
    }

    // MARK: Cues

    @Test func nothingCuesWhilePaused() {
        for sample in [resting(), run(hold: 30)] {
            #expect(!GuidedRunCuePlan.timedCues(for: sample, sheetDrivesHoldEnd: false).isEmpty)
            #expect(!GuidedRunCuePlan.backgroundCues(for: sample).isEmpty)
            var paused = sample
            paused.pause(now: at(3))
            #expect(GuidedRunCuePlan.timedCues(for: paused, sheetDrivesHoldEnd: false).isEmpty)
            #expect(GuidedRunCuePlan.backgroundCues(for: paused).isEmpty)
            paused.resume(now: at(63))
            let before = GuidedRunCuePlan.timedCues(for: sample, sheetDrivesHoldEnd: false)
            let after = GuidedRunCuePlan.timedCues(for: paused, sheetDrivesHoldEnd: false)
            #expect(after.map(\.event) == before.map(\.event))
            #expect(after.map(\.fireAt) == before.map { $0.fireAt.addingTimeInterval(60) })
        }
    }

    @Test func aPausedCardioPartShowsNoHeartRate() {
        var cardio = run(sets: 1, hold: 60, cardio: true)
        let reading = GuidedZoneReading(bpm: 150, at: start)
        #expect(GuidedZonePlan.zone(for: cardio, zones: HeartRateZones(age: 40), reading: reading, now: start)?.isLive == true)
        cardio.pause(now: at(1))
        #expect(GuidedZonePlan.zone(for: cardio, zones: HeartRateZones(age: 40), reading: reading, now: start) == nil)
    }

    // MARK: VoiceOver

    @Test func voiceOverHearsThePauseAndTheResume() {
        func words(_ before: Run, _ after: Run) -> String? {
            GuidedRunAnnouncement.spoken(from: before, to: after).map { AddressedCopy.plain($0.sentence) }
        }
        let rest = resting()
        var paused = rest
        paused.pause(now: at(5))
        var going = paused
        going.resume(now: at(50))
        #expect(words(rest, paused) == "Paused")
        #expect(words(paused, going) == "Workout in progress")
        var skipped = paused
        skipped.skipRest(now: at(50))
        #expect(words(paused, skipped) == "Set 2 of 3.", "a skip says where it went")
    }

    // MARK: The Live Activity

    @Test func theCardCarriesThePauseAndNothingWhenGoingOn() throws {
        var rest = resting()
        let keys = try payloadKeys(rest)
        #expect(!keys.contains("isPaused") && !keys.contains("pausedSecondsLeft"))
        rest.pause(now: at(6))
        #expect(rest.contentState.isPaused == true && rest.contentState.pausedSecondsLeft == 84)
        #expect(try payloadKeys(rest).isSuperset(of: ["isPaused", "pausedSecondsLeft"]))
        #expect(rest.staleDate(postedAt: at(6)) == at(6 + Run.abandonedAfter), "a pause outlasts a rest's own grace")
    }

    private func payloadKeys(_ run: Run) throws -> Set<String> {
        let data = try JSONEncoder().encode(run.contentState)
        return Set(try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]).keys)
    }

    /// "Resume" on the Lock Screen goes on from the pause; on a run that isn't paused it changes nothing.
    @Test func theLockScreenResumesTheStoredRun() async throws {
        let directory = uniqueAppGroupDirectory()
        let file = GuidedWorkoutRunStateStore(directory: directory)
        #expect(await GuidedWorkoutIntentRunner.resume(directory: directory) == .noRunInProgress)

        var rest = resting()
        rest.pause(now: start)
        #expect(file.write(rest))
        #expect(await GuidedWorkoutIntentRunner.resume(directory: directory) == .applied(.resting))
        let resumed = try #require(file.read())
        #expect(!resumed.isPaused && resumed.isResting)
        #expect(await GuidedWorkoutIntentRunner.resume(directory: directory) == .wrongPhase)

        rest.end(now: at(10))
        #expect(file.write(rest))
        #expect(await GuidedWorkoutIntentRunner.resume(directory: directory) == .runFinished)
    }

    /// The card never starts a pause, so a pocket can't: its only pause control is "Resume".
    @Test func theLockScreenOnlyResumes() throws {
        let card = try RepoRoot.source("App/FernletWidgets/WorkoutLiveActivity.swift")
        #expect(card.contains("Button(intent: GuidedWorkoutResumeIntent())"))
        #expect(!card.contains("PauseIntent"))
    }

    // MARK: The store

    @Test func theStorePausesAndResumesAndMirrorsBoth() throws {
        let directory = uniqueAppGroupDirectory()
        let store = makeTestStore(appGroupDirectory: directory)
        store.guidedResume()
        store.guidedPause()
        #expect(store.guidedRunState == nil, "nothing to pause")

        let file = GuidedWorkoutRunStateStore(directory: directory)
        #expect(file.write(resting()))
        store.reconcileGuidedRunFromAppGroup()
        store.guidedPause()
        #expect(store.guidedRunState?.isPaused == true)
        #expect(file.read()?.isPaused == true)
        store.guidedPause()
        store.guidedResume()
        #expect(store.guidedRunState?.isPaused == false && store.guidedRunState?.isResting == true)
        #expect(file.read()?.isPaused == false)
        store.clearGuidedRun()
    }
}
