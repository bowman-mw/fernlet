// GuidedRunStateMapFixesTests.swift
// FernletTests
//
// The guided runner's state-map risks fixed on 2026-12-01 (page CXFJn4RDMy8vcfc2CKRbwZ):
// - `guided-workout-run#0`: the rest-over alert after a Lock Screen "Done set" in a process whose
//   store never loaded — `GuidedRunIntentCueArmer` arms it from the run file, worded in the term of
//   address the run saved at its start, until the store takes over.
// - `guided-workout-run#2`: a run kept in memory while its file can't be read keeps its Live
//   Activity — reconcile writes the file again from memory instead of ending the card.
// The stale cutoffs (#1) are pinned in WorkoutProgramTests, the finished-run Siri lines (#3) in
// WorkoutLiveActivityParityTests. What no test here can check — that a cold background launch on a
// phone really runs `FernletApp.init()` before the intent, and that the card comes back on screen — is
// owed on a device.

import Foundation
import Testing
import AppServices
import FernletDomainModel
import FernletUI
@testable import Fernlet

/// Records what an armer asked the notification center to hold, in order.
@MainActor
private final class ArmedCueRecorder {
    /// Every request's cues and term of address, in order.
    var schedules: [(cues: [NotificationService.WorkoutCue], address: TermOfAddress)] = []

    /// A scheduler that records here instead of touching the notification center.
    var scheduler: GuidedRunIntentCueArmer.Scheduler {
        { [self] cues, _, address in schedules.append((cues, address)) }
    }
}

/// Serialized: the store tests stand up a real `FernletStore`, which reaches process-global state (the
/// `Activity<…>` registry and `NotificationCenter.default`, which the intents post on).
@MainActor
@Suite(.serialized) struct GuidedRunStateMapFixesTests {

    private let appGroupDirectory = uniqueAppGroupDirectory()

    private static func run(sets: Int = 3, address: String? = nil) -> GuidedWorkoutRunState {
        var state = GuidedWorkoutRunState(
            sessionID: UUID(), committedDayKey: "2026-12-01", intensityRaw: "moderate", title: "Push",
            suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "strength",
            exercises: [GuidedWorkoutRunState.Exercise(
                name: "Bench press", sets: sets, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 90,
                blockRaw: "lifting"
            )],
            setStartedAt: Date()
        )
        state.addressRaw = address
        return state
    }

    private func session(_ name: String) -> WorkoutProgram.SessionSuggestion {
        let exercises = [PrescribedExercise(name: "Bench Press", sets: 3, reps: "8", role: .main, fromCatalog: true)]
        return WorkoutProgram.SessionSuggestion(
            title: name, timeLabel: "", kind: .strength, exercises: exercises,
            suggestion: WorkoutSuggestion(name: name, exercises: exercises.map(\.line).joined(separator: "\n"), notes: "")
        )
    }

    private func armer(_ recorder: ArmedCueRecorder, center: NotificationCenter,
                       silent: Bool = false) -> GuidedRunIntentCueArmer {
        GuidedRunIntentCueArmer(
            directory: appGroupDirectory, center: center,
            preferences: { FernletFeedbackPreferences(hapticsEnabled: !silent, soundsEnabled: false) },
            schedule: recorder.scheduler
        )
    }

    // MARK: #0 — the launch-time armer

    /// A Lock Screen "Done set" with no store: the intent's post arms the rest-end cue from the file,
    /// in the run's saved form of address; a "Skip rest" after it cancels the cue.
    @Test func aLockScreenDoneSetWithNoStoreArmsTheRestOverAlert() async throws {
        let center = NotificationCenter()
        let recorder = ArmedCueRecorder()
        let armer = armer(recorder, center: center)
        armer.register()
        #expect(GuidedWorkoutRunStateStore(directory: appGroupDirectory).write(Self.run(address: "feminine")))

        #expect(await GuidedWorkoutIntentRunner.markSetDone(directory: appGroupDirectory) == .applied(.resting))
        center.post(name: .guidedWorkoutRunAdvancedByIntent, object: nil)
        await armer.settled()
        let resting = try #require(GuidedWorkoutRunStateStore(directory: appGroupDirectory).read())
        let end = try #require(resting.restEndsAt)
        #expect(recorder.schedules.count == 1)
        #expect(recorder.schedules.first?.cues == [NotificationService.WorkoutCue(kind: .restEnded, fireAt: end)])
        #expect(recorder.schedules.first?.address == .feminine)

        #expect(await GuidedWorkoutIntentRunner.skipRest(directory: appGroupDirectory) == .applied(.working))
        center.post(name: .guidedWorkoutRunAdvancedByIntent, object: nil)
        await armer.settled()
        #expect(recorder.schedules.last?.cues == [], "the rest is over, so its alert is cancelled")
    }

    /// With every cue switch off nothing is scheduled; a run saved before the token existed reads as
    /// masculine; once the store has taken over, the armer stands down.
    @Test func theArmerFollowsTheSwitchesTheDefaultFormAndTheHandOver() async throws {
        let center = NotificationCenter()
        let recorder = ArmedCueRecorder()
        var resting = Self.run()
        resting.markSetDone(now: Date())
        #expect(GuidedWorkoutRunStateStore(directory: appGroupDirectory).write(resting))

        let silent = armer(recorder, center: center, silent: true)
        silent.armFromFile()
        await silent.settled()
        #expect(recorder.schedules.last?.cues == [])

        let armed = armer(recorder, center: center)
        armed.armFromFile()
        await armed.settled()
        #expect(recorder.schedules.last?.cues.count == 1)
        #expect(recorder.schedules.last?.address == .masculine)

        armed.storeTookOver()
        armed.armFromFile()
        await armed.settled()
        #expect(recorder.schedules.count == 2, "after the hand-over the store's director owns the cue")
    }

    /// The token round-trips, and Start saves the profile's form (an unanswered profile is masculine).
    @Test func startSavesTheFormTheAlertIsWordedIn() throws {
        #expect(GuidedRunCuePlan.termOfAddress(token: GuidedRunCuePlan.addressToken(for: .feminine)) == .feminine)
        #expect(GuidedRunCuePlan.termOfAddress(token: GuidedRunCuePlan.addressToken(for: .masculine)) == .masculine)
        #expect(GuidedRunCuePlan.termOfAddress(token: nil) == .masculine)
        #expect(GuidedWorkoutRunState.AddressToken.feminine == "feminine", "a frozen token in the run file")

        let store = makeTestStore(appGroupDirectory: appGroupDirectory)
        store.settings.userProfile.sex = .female
        #expect(store.startGuidedRun(session("Push")))
        #expect(store.guidedRunState?.addressRaw == "feminine")
        let file = try #require(GuidedWorkoutRunStateStore(directory: appGroupDirectory).read())
        #expect(file.addressRaw == "feminine")
        store.abandonGuidedRun()
    }

    // MARK: #2 — a run that outlived its file

    /// The file goes missing under a live run (a failed write at Start, a failed read): reconcile keeps
    /// the run and writes the file again from memory, so the Lock Screen's buttons find it.
    @Test func aLiveRunWhoseFileWentMissingIsWrittenAgain() throws {
        let store = makeTestStore(appGroupDirectory: appGroupDirectory)
        let s = session("Push")
        #expect(store.startGuidedRun(s))
        store.guidedMarkSetDone()
        let file = GuidedWorkoutRunStateStore(directory: appGroupDirectory)
        #expect(file.clear())

        store.reconcileGuidedRunFromAppGroup()
        #expect(store.guidedRunState?.sessionID == s.id, "the run stays")
        let rewritten = try #require(file.read())
        #expect(rewritten.sessionID == s.id && rewritten.isResting && rewritten.currentSet == 2)
        store.abandonGuidedRun()
    }

    /// With no live run in memory a missing file still means nothing is going: nothing is written.
    @Test func noLiveRunAndNoFileWritesNothing() {
        let store = makeTestStore(appGroupDirectory: appGroupDirectory)
        store.reconcileGuidedRunFromAppGroup()
        #expect(store.guidedRunState == nil)
        #expect(GuidedWorkoutRunStateStore(directory: appGroupDirectory).read() == nil)
    }
}
