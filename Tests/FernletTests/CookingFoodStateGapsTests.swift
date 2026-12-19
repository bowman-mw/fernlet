// CookingFoodStateGapsTests.swift
// FernletTests
//
// The cooking & food findings of the state-machine map (2026-12-01), one section per key:
// cooking-run#0 (a Lock Screen finish keeps its log offer), #1 (cooking mode never drives another
// recipe's run), #2 (the step timer's background notification), #3 (Siri says what happened),
// product-web-search#0 (one product lookup at a time) and shared-recipe-review#0 (a share waits for a
// full-screen view). The run file is redirected to a per-test directory, so nothing here races the
// real app group; the notification center is never touched (the scheduler's sink is injected).

import Foundation
import Testing
import UserNotifications
import FernletDomainModel
import FernletUI
@testable import AppServices
@testable import Fernlet

@MainActor
@Suite(.serialized)
struct CookingFoodStateGapsTests {

    /// Per-test app-group directory, shared by the store, the direct file store and the intent runner.
    private let cookingDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("CookingFoodGaps-\(UUID().uuidString)", isDirectory: true)

    private func makeStore() -> FernletStore {
        makeTestStore(appGroupDirectory: cookingDir)
    }

    private var shared: CookingRunStateStore { CookingRunStateStore(directory: cookingDir) }

    /// A manual recipe with three steps, the middle one timed.
    @discardableResult
    private func addSteppedRecipe(_ store: FernletStore, name: String = "Ragù") -> RecipeDefinition {
        store.addRecipe(
            name: name, servings: 2, notes: "",
            ingredients: [ManualRecipeIngredientInput(name: "Onion", quantity: 1, unit: "each", protein: 1, carbs: 9, fat: 0)],
            steps: [RecipeStep(text: "Chop the onion"), RecipeStep(text: "Simmer", durationSeconds: 600), RecipeStep(text: "Serve")]
        )
    }

    /// A run file written as-is (no re-stamped `updatedAt`), for an aged finish.
    private func writeRaw(_ state: CookingRunState) throws {
        try FileManager.default.createDirectory(at: cookingDir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(state).write(to: cookingDir.appendingPathComponent("CookingRunState.json"), options: .atomic)
    }

    // MARK: cooking-run#0 — a Lock Screen finish keeps "Log this meal"

    @Test func aCookFinishedFromTheLockScreenOffersItsLogOnFood() async throws {
        let store = makeStore()
        let recipe = addSteppedRecipe(store)
        store.startCookingRun(recipe, startDayKey: "2026-11-30")
        // Three Lock Screen "Next"s: the last one finishes the cook while the app is away.
        for _ in 0..<3 { await CookingIntentRunner.advance(directory: cookingDir) }

        store.reconcileCookingRunFromAppGroup()
        let offer = try #require(store.finishedCookingRunAwaitingLog)
        #expect(offer.recipeID == recipe.id)
        #expect(offer.startedDayKey == "2026-11-30")
        // The file survives the reconcile, so a process the system ends in the background loses nothing.
        #expect(shared.read()?.isFinished == true)
        // "Log this meal" on the card reopens cooking mode straight on its finish screen.
        #expect(CookingRunOwnership.opensOnFinish(resuming: true, run: store.cookingRunState, for: recipe.id))
        #expect(!CookingRunOwnership.opensOnFinish(resuming: false, run: store.cookingRunState, for: recipe.id))

        store.endCookingRun()   // Not now
        #expect(store.finishedCookingRunAwaitingLog == nil)
        #expect(shared.read() == nil)
    }

    @Test func aFinishedCookOlderThanSixHoursIsRetired() throws {
        let store = makeStore()
        let recipe = addSteppedRecipe(store)
        var old = CookingRunState(recipeID: recipe.id, recipeName: recipe.name, startedDayKey: "2026-11-30",
                                  steps: [CookingRunState.Step(text: "Serve")], finished: true)
        old.updatedAt = Date().addingTimeInterval(-(CookingRunState.abandonedAfter + 60))
        try writeRaw(old)

        store.reconcileCookingRunFromAppGroup()
        #expect(store.cookingRunState == nil)
        #expect(store.finishedCookingRunAwaitingLog == nil)
        #expect(shared.read() == nil)
    }

    @Test func startingAnotherCookReplacesTheFinishedOffer() async throws {
        let store = makeStore()
        let first = addSteppedRecipe(store)
        let second = addSteppedRecipe(store, name: "Soup")
        store.startCookingRun(first)
        for _ in 0..<3 { await CookingIntentRunner.advance(directory: cookingDir) }
        store.reconcileCookingRunFromAppGroup()
        #expect(store.finishedCookingRunAwaitingLog != nil)

        store.startCookingRun(second)
        #expect(store.finishedCookingRunAwaitingLog == nil)
        #expect(store.cookingRunState?.recipeID == second.id)
    }

    // MARK: cooking-run#1 — cooking mode never drives another recipe's run

    @Test func cookingModeReadsOnlyItsOwnRecipesRun() throws {
        let store = makeStore()
        let live = addSteppedRecipe(store)
        store.startCookingRun(live)
        let run = try #require(store.cookingRunState)

        #expect(CookingRunOwnership.run(run, for: live.id) == run)
        #expect(CookingRunOwnership.run(run, for: UUID()) == nil)
        #expect(CookingRunOwnership.run(nil, for: live.id) == nil)
    }

    @Test func closingAnotherRecipesCookingModeLeavesTheLiveCookAlone() throws {
        let store = makeStore()
        let live = addSteppedRecipe(store)
        store.startCookingRun(live)
        store.cookingAdvanceStep()
        let other = UUID()   // a no-steps recipe cooked meanwhile: Close, Not now or Log this meal

        #expect(store.endCookingRun(ifFor: other) == false)
        let kept = try #require(store.cookingRunState)
        #expect(kept.recipeID == live.id)
        #expect(kept.stepIndex == 1)
        #expect(shared.read()?.recipeID == live.id)

        #expect(store.endCookingRun(ifFor: live.id) == true)
        #expect(store.cookingRunState == nil)
        #expect(shared.read() == nil)
    }

    @Test func endingWithNoRunInMemoryStillClearsAnOrphanFile() {
        let store = makeStore()
        let orphan = CookingRunState(recipeID: UUID(), recipeName: "Left", startedDayKey: "2026-11-30",
                                     steps: [CookingRunState.Step(text: "Stir")])
        #expect(shared.write(orphan))

        #expect(store.endCookingRun(ifFor: UUID()) == true)
        #expect(shared.read() == nil)
    }

    // MARK: cooking-run#2 — the step timer's background notification

    @Test func theCueFiresAtTheRunningTimersEndOnly() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        var run = CookingRunState(recipeID: UUID(), recipeName: "Ragù", startedDayKey: "2026-11-30",
                                  steps: [CookingRunState.Step(text: "Simmer", durationSeconds: 600)])
        #expect(CookingTimerCuePlan.fireDate(for: run, now: now) == nil)   // no timer started
        run.startTimer(now: now)
        #expect(CookingTimerCuePlan.fireDate(for: run, now: now) == now.addingTimeInterval(600))
        #expect(CookingTimerCuePlan.fireDate(for: run, now: now.addingTimeInterval(601)) == nil)   // past
        run.timerEndsAt = now.addingTimeInterval(CookingTimerCuePlan.maxTimerWindow + 60)
        #expect(CookingTimerCuePlan.fireDate(for: run, now: now) == nil)   // absurd window
        run.timerEndsAt = now.addingTimeInterval(-5)
        #expect(CookingTimerCuePlan.fireDate(for: run, now: now) == nil)   // inverted window
        run.startTimer(now: now)
        run.advance()
        #expect(CookingTimerCuePlan.fireDate(for: run, now: now) == nil)   // finished
        #expect(CookingTimerCuePlan.fireDate(for: nil, now: now) == nil)
    }

    @Test func theCueChimesWithTimerSoundOnAndBuzzesOtherwise() {
        let chime = FernletFeedbackPreferences(hapticsEnabled: true, soundsEnabled: true, hapticsLevel: .all)
        let buzz = FernletFeedbackPreferences(hapticsEnabled: true, soundsEnabled: false, hapticsLevel: .all)
        let silent = FernletFeedbackPreferences(hapticsEnabled: true, soundsEnabled: false, hapticsLevel: .off)
        #expect(CookingTimerCuePlan.notificationSound(for: chime) == FernletSound.chime.fileName)
        #expect(CookingTimerCuePlan.notificationSound(for: buzz) == GuidedRunCuePlan.silentNotificationSound)
        #expect(CookingTimerCuePlan.notificationSound(for: silent) == nil)
    }

    @Test func theStoreRefilesTheCueOnEveryTimerChange() async throws {
        let store = makeStore()
        let recipe = addSteppedRecipe(store)
        let recorder = CueRecorder()
        let prefs = FernletFeedbackPreferences(hapticsEnabled: true, soundsEnabled: false, hapticsLevel: .all)
        store.cookingTimerCue = CookingTimerCueScheduler(schedule: { fireAt, _ in recorder.calls.append(fireAt) }, preferences: { prefs })

        store.startCookingRun(recipe)
        store.cookingAdvanceStep()            // onto "Simmer"
        store.cookingStartTimer()
        let end = try #require(CookingTimerCuePlan.fireDate(for: store.cookingRunState, now: Date()))
        store.reconcileCookingRunFromAppGroup()   // the same timer read back: no second request
        store.cookingAdvanceStep()            // Next clears the timer
        await store.cookingTimerCue.settled()

        #expect(recorder.calls.first == .some(nil))   // the first change always clears a leftover cue
        #expect(recorder.calls.filter { $0 != nil } == [end])
        #expect(recorder.calls.last == .some(nil))
    }

    @Test func bothCookingChannelsOffFilesNoCue() async {
        let recorder = CueRecorder()
        let off = FernletFeedbackPreferences(hapticsEnabled: true, soundsEnabled: false, hapticsLevel: .off)
        let scheduler = CookingTimerCueScheduler(schedule: { fireAt, _ in recorder.calls.append(fireAt) }, preferences: { off })
        var run = CookingRunState(recipeID: UUID(), recipeName: "Ragù", startedDayKey: "2026-11-30",
                                  steps: [CookingRunState.Step(text: "Simmer", durationSeconds: 600)])
        run.startTimer(now: Date())
        scheduler.runChanged(to: run)
        await scheduler.settled()
        #expect(recorder.calls == [nil])
    }

    @Test func theCueShowsInFernletOnlyWhenTheCookingScreenIsClosed() {
        let id = NotificationService.cookingTimerCueID
        #expect(FernletNotificationDelegate.foregroundPresentation(for: id, cookingScreenOpen: true).isEmpty)
        #expect(FernletNotificationDelegate.foregroundPresentation(for: id, cookingScreenOpen: false).contains(.banner))
        // The workout cue keeps its rule.
        let rest = NotificationService.workoutCueID(for: .restEnded)
        #expect(FernletNotificationDelegate.foregroundPresentation(for: rest, cookingScreenOpen: false).isEmpty)
    }

    @Test func theCueNamesNoRecipeAndCarriesItsSound() {
        let content = NotificationService.cookingTimerCueContent(soundFileName: FernletSound.chime.fileName, addressing: .masculine)
        #expect(!content.title.isEmpty)
        #expect(!content.body.isEmpty)
        #expect(content.sound != nil)
        #expect(content.interruptionLevel == .active)
        #expect(NotificationService.cookingTimerCueContent(soundFileName: nil, addressing: .feminine).sound == nil)
    }

    // MARK: cooking-run#3 — Siri says what happened

    @Test func nextReportsEachOutcome() async {
        #expect(await CookingIntentRunner.advance(directory: cookingDir) == .noRunInProgress)
        let seed = CookingRunState(recipeID: UUID(), recipeName: "Ragù", startedDayKey: "2026-11-30",
                                   steps: [CookingRunState.Step(text: "Chop"), CookingRunState.Step(text: "Serve")])
        #expect(shared.write(seed))

        #expect(await CookingIntentRunner.advance(directory: cookingDir)
                == .advanced(stepNumber: 2, stepCount: 2, text: "Serve"))
        #expect(await CookingIntentRunner.advance(directory: cookingDir) == .finished(recipeName: "Ragù"))
        #expect(await CookingIntentRunner.advance(directory: cookingDir) == .alreadyFinished(recipeName: "Ragù"))
    }

    @Test func repeatReportsEachOutcomeAndAStepWithNoTimerChangesNothing() async throws {
        #expect(await CookingIntentRunner.repeatStep(directory: cookingDir) == .noRunInProgress)
        let seed = CookingRunState(recipeID: UUID(), recipeName: "Ragù", startedDayKey: "2026-11-30",
                                   steps: [CookingRunState.Step(text: "Chop"),
                                           CookingRunState.Step(text: "Simmer", durationSeconds: 300)])
        #expect(shared.write(seed))
        let before = try #require(shared.read())

        #expect(await CookingIntentRunner.repeatStep(directory: cookingDir) == .noTimer)
        #expect(shared.read()?.updatedAt == before.updatedAt)   // nothing written

        await CookingIntentRunner.advance(directory: cookingDir)
        #expect(await CookingIntentRunner.repeatStep(directory: cookingDir) == .restarted(seconds: 300))
        #expect(shared.read()?.hasRunningTimer == true)
    }

    @Test func aWriteThatDoesNotLandIsReportedAsNotSaved() async throws {
        let seed = CookingRunState(recipeID: UUID(), recipeName: "Ragù", startedDayKey: "2026-11-30",
                                   steps: [CookingRunState.Step(text: "Chop"), CookingRunState.Step(text: "Serve")])
        #expect(shared.write(seed))
        // Read-only directory: the run still reads, the atomic replace cannot land.
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: cookingDir.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cookingDir.path) }

        #expect(await CookingIntentRunner.advance(directory: cookingDir) == .notSaved)
        #expect(shared.read()?.stepIndex == 0)
    }

    @Test func everyCookingIntentReturnsADialog() throws {
        let runner = try RepoRoot.source("App/FernletWidgets/CookingLiveActivityIntents.swift")
        #expect(runner.components(separatedBy: "some IntentResult & ProvidesDialog").count - 1 == 2)
        #expect(!runner.contains("return .result()"))
        let promoted = try RepoRoot.source("App/Fernlet/FernletAppIntents.swift")
        let control = try #require(promoted.range(of: "struct ControlCookingIntent"))
        let body = promoted[control.lowerBound...].prefix(1_200)
        #expect(body.contains("some IntentResult & ProvidesDialog"))
    }

    // MARK: product-web-search#0 — one product lookup at a time

    @Test func aSecondLookupIsRefusedWhileOneRuns() async {
        let run = ProductLookupRun()
        let counter = LookupCounter()
        #expect(run.start { counter.started += 1; try? await Task.sleep(for: .milliseconds(50)) })
        #expect(run.isRunning)
        #expect(!run.start { counter.started += 1 })   // Return pressed during the search
        await run.settled()
        #expect(counter.started == 1)
        #expect(!run.isRunning)
        #expect(run.start { counter.started += 1 })    // a new search after it ended
        await run.settled()
        #expect(counter.started == 2)
    }

    @Test func leavingTheScreenCancelsTheLookup() async {
        let run = ProductLookupRun()
        let counter = LookupCounter()
        run.start {
            do { try await Task.sleep(for: .seconds(30)) } catch { counter.cancelled = true }
        }
        run.cancel()
        #expect(!run.isRunning)
        for _ in 0..<100 where !counter.cancelled { await Task.yield() }
        #expect(counter.cancelled)
    }

    // MARK: shared-recipe-review#0 — a share waits for a full-screen view

    @Test func aShareWaitsForAFullScreenViewThenOpens() {
        func decide(launched: Bool = true, rootSheet: Bool = false, showing: Bool = false,
                    decoy: Bool = false, cover: Bool = false, strip: Bool = false,
                    background: Bool = false) -> SharedRecipeReviewGate.Decision {
            SharedRecipeReviewGate.decide(launcherDone: launched, rootSheetUp: rootSheet,
                                          reviewShowing: showing, decoySession: decoy, coverUp: cover,
                                          stripUp: strip, inBackground: background)
        }
        #expect(decide() == .present)
        #expect(decide(cover: true) == .waitForCover)   // cooking mode, a workout, the camera
        #expect(decide(launched: false, cover: true) == .hold)
        #expect(decide(rootSheet: true, cover: true) == .hold)
        #expect(decide(showing: true) == .hold)
        #expect(decide(decoy: true, cover: true) == .hold)
        // Nothing opens in the background, with or without a full-screen view (owner pick 2026-12-03).
        #expect(decide(background: true) == .hold)
        #expect(decide(cover: true, background: true) == .hold)
        // A logged strip is read first (2026-12-19); a full-screen view over it is answered first.
        #expect(decide(strip: true) == .waitForStrip)
        #expect(decide(cover: true, strip: true) == .waitForCover)
        #expect(decide(showing: true, strip: true) == .hold)
        #expect(decide(strip: true, background: true) == .hold)
        #expect(SharedRecipeReviewGate.coverRecheckLimit > 0)
    }
}

/// Records the cooking cue scheduler's requests.
@MainActor
private final class CueRecorder {
    var calls: [Date?] = []
}

/// Counts product lookups for the single-flight tests.
@MainActor
private final class LookupCounter {
    var started = 0
    var cancelled = false
}
