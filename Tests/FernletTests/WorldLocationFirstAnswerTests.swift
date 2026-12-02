import CoreLocation
import Foundation
import Testing
@testable import Fernlet

/// The launch hang of 2026-12-02: building `WorldLocationSource` asks CoreLocation nothing (reading the manager's
/// permission before CoreLocation has answered is a synchronous call to iOS's location service on the main thread,
/// and launches in the simulator were sampled waiting in it on "Getting Fernlet ready…"). The permission comes from the delegate's first answer,
/// and what was asked for before it waits for it.
///
/// The tests of what waits are synchronous on the main actor, so the real manager's own answer (a hop to the main
/// actor) cannot land in the middle of one. The async ones hold whichever answer lands first.
@MainActor
struct WorldLocationFirstAnswerTests {
    @Test func aNewSourceAwaitsCoreLocationsAnswer() {
        let source = WorldLocationSource()
        #expect(!source.hasAnswer)
        #expect(source.permission == .notAsked)
        #expect(source.awaitsAnswer, "Home shows the first day's map, not the off scene, until the answer comes")
        source.answer(status: .denied, accuracy: .reducedAccuracy)
        #expect(source.hasAnswer)
        #expect(!source.awaitsAnswer)
        #expect(source.permission == .denied)
    }

    @Test func theMapsUpdatesAskedForBeforeTheAnswerStartWhenItComes() {
        let source = WorldLocationSource()
        source.startForeground()
        #expect(!source.isFollowingMap, "nothing starts before the answer")
        source.answer(status: .authorizedWhenInUse, accuracy: .fullAccuracy)
        #expect(source.isFollowingMap, "the launch's start runs with the answer")
        #expect(source.isPrecise)
        source.stopForeground(leavingFront: false)
    }

    @Test func aStopBeforeTheAnswerCancelsTheWaitingStart() {
        let source = WorldLocationSource()
        source.startForeground()
        source.stopForeground()
        source.answer(status: .authorizedWhenInUse, accuracy: .fullAccuracy)
        #expect(!source.isFollowingMap, "Fernlet went to the background before the answer came")
    }

    @Test func aWaitingStartNeedsThePermissionTheAnswerGives() {
        let source = WorldLocationSource()
        source.startForeground()
        source.answer(status: .denied, accuracy: .reducedAccuracy)
        #expect(!source.isFollowingMap)
        source.answer(status: .authorizedWhenInUse, accuracy: .fullAccuracy)
        #expect(!source.isFollowingMap, "only the first answer runs what waited; a later one is a change")
    }

    @Test func aTestsOwnAnswerCountsAsTheFirst() {
        let source = WorldLocationSource()
        source.apply(status: .authorizedWhenInUse, accuracy: .fullAccuracy, observed: false)
        #expect(source.hasAnswer)
        source.startForeground()
        #expect(source.isFollowingMap, "with an answer in, a start runs at once, as before")
        source.stopForeground(leavingFront: false)
    }

    /// A hint (Driving Focus, the Start a drive action) on a cold launch comes before the answer: its listen waits for
    /// Always and runs then, rather than being refused for a permission nobody knew yet.
    @Test func aListenAskedForBeforeTheAnswerRunsWhenAlwaysComes() {
        let source = WorldLocationSource(backgroundMapping: { true })
        source.hintDrive(true)
        #expect(!source.isListening, "nothing starts before the answer")
        source.answer(status: .authorizedAlways, accuracy: .fullAccuracy)
        #expect(source.isListening == WorldLocationSource.declaresBackgroundLocation,
                "the listen runs with the answer where the app declares background location")
        source.answer(status: .denied, accuracy: .reducedAccuracy)
    }

    @Test func aListenAskedForBeforeTheAnswerNeedsAlways() {
        let source = WorldLocationSource(backgroundMapping: { true })
        source.hintDrive(true)
        source.answer(status: .authorizedWhenInUse, accuracy: .fullAccuracy)
        #expect(!source.isListening, "a listen needs Always and background mapping, as before")
    }

    // MARK: A drive hint on a cold background launch

    /// An on keeps its action running until the first answer is in, so the listen that waited has started (or been
    /// refused) before iOS may suspend Fernlet.
    @Test func aDriveHintReturnsOnlyOnceTheAnswerIsIn() async {
        let source = WorldLocationSource(backgroundMapping: { true })
        let answer = Task { source.answer(status: .authorizedWhenInUse, accuracy: .fullAccuracy) }
        #expect(!source.hasAnswer)
        await WorldDriveSignal.hand(true, fromFocus: false, to: source)
        #expect(source.hasAnswer, "the action waited for the answer")
        await answer.value
    }

    @Test func aWaitEndsAtOnceWithAnAnswerAndAtItsLimitWithoutOne() async {
        let source = WorldLocationSource()
        #expect(await !source.waitForAnswer(atMost: 0), "no time, no answer: it returns rather than waiting on")
        source.answer(status: .denied, accuracy: .reducedAccuracy)
        #expect(await source.waitForAnswer(atMost: 0), "already answered")
        #expect(WorldLocationSource.answerWait > 0 && WorldLocationSource.answerWait <= 5, "an intent's time is short")
    }

    /// A cancelled wait returns at once instead of spinning through its looks.
    @Test func aCancelledWaitEnds() async {
        let source = WorldLocationSource()
        let wait = Task { await source.waitForAnswer(atMost: 60) }
        wait.cancel()
        #expect(await wait.value == source.hasAnswer)
    }
}
