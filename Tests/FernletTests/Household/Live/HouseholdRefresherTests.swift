// HouseholdRefresherTests.swift
// When one device's household refreshes and sends (plan section 2, "Live updates"): each rule with the
// wrong way of doing it that it rules out. The clock is the test's, and the carrier counts.

import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// When a device refreshes: triggers, pushes, pauses and stops.
@MainActor
@Suite struct HouseholdRefresherTests {
    // MARK: - The gate

    @Test func aGateIsClosedUntilItIsOpenedAndRefusesACancelledTask() async {
        let gate = HouseholdRunGate()
        #expect(!gate.isOpen && !gate.mayRun)
        gate.open()
        #expect(gate.isOpen && gate.mayRun)
        let cancelled = Task { () -> (Bool, Bool) in
            withUnsafeCurrentTask { $0?.cancel() }
            return (gate.isOpen, gate.mayRun)
        }
        let answer = await cancelled.value
        #expect(answer.0 && !answer.1, "an older refresh that was cancelled stays stopped while the gate is open")
        gate.close()
        #expect(!gate.isOpen && !gate.mayRun)
    }

    // MARK: - Triggers

    @Test func nothingRunsBeforeTheOwnerSaysThatNothingStopsTheHousehold() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a", resumed: false)
        a.refresher.cameToFront()
        a.refresher.screenOpened()
        a.refresher.pushArrived()
        a.refresher.networkCameBack()
        await a.refresher.pulledDown()
        await stage.advance(600)
        #expect(a.carrier.fetchCount == 0 && a.refresher.waitCount == 0)
        #expect(a.account.finishCount == 1, "what is written down for the account is the keeper's to judge")
        a.refresher.resume()
        await stage.settle()
        #expect(a.carrier.fetchCount == 1, "what follows is one ordinary refresh, not one for every trigger")
    }

    @Test func everyTriggerInFrontRefreshesOnce() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.screenOpened()
        await stage.settle()
        #expect(a.carrier.fetchCount == 0, "not in front yet")
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.fetchCount == 1)
        a.refresher.screenOpened()
        await stage.settle()
        #expect(a.carrier.fetchCount == 2)
        a.refresher.networkCameBack()
        await stage.settle()
        #expect(a.carrier.fetchCount == 3)
        a.refresher.pushArrived()
        await stage.settle()
        #expect(a.carrier.fetchCount == 4)
        await a.refresher.pulledDown()
        #expect(a.carrier.fetchCount == 5)
        #expect(a.reports.count == 5 && a.reports.allSatisfy(\.ran))
        #expect(a.carrier.saveCount == 0, "with nothing to send, nothing is sent")
    }

    @Test func triggersTogetherBeforeTheReadingAreOneRefresh() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        a.refresher.screenOpened()
        a.refresher.pushArrived()
        a.refresher.networkCameBack()
        await stage.settle()
        #expect(a.carrier.fetchCount == 1)
    }

    @Test func withNothingHappeningNothingIsAskedForAnHour() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.refresher.waitCount == 0, "no polling timer")
        await stage.advance(3_600)
        #expect(a.carrier.fetchCount == 1 && a.carrier.saveCount == 0)
    }

    @Test func aPushInTheBackgroundDoesNothingAndIsNotRemembered() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        for _ in 0 ..< 10 { a.refresher.pushArrived() }
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 0 && a.refresher.waitCount == 0 && a.account.finishCount == 0)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.fetchCount == 1)
        await a.refresher.leftFront()
        let written = a.store.writeCount
        for _ in 0 ..< 10 { a.refresher.pushArrived() }
        #expect(a.refresher.isIdle && a.refresher.waitCount == 0)
        await stage.advance(600)
        #expect(a.carrier.fetchCount == 1 && a.store.writeCount == written)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.fetchCount == 2, "the opening reads once, and no push is made up for")
        a.refresher.pushArrived()
        await stage.settle()
        #expect(a.carrier.fetchCount == 3, "nor counted: the first in front is answered at once")
    }

    // MARK: - Bursts

    @Test func aHundredPushesAtOnceAreOneRefresh() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        for _ in 0 ..< 100 { a.refresher.pushArrived() }
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 2)
    }

    @Test func pushesCloserThanFiveSecondsShareOneRefresh() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.refresher.pushArrived()
        await stage.settle()
        #expect(a.carrier.fetchCount == 2, "the first is answered at once")
        for _ in 0 ..< 40 {
            await stage.advance(0.1)
            a.refresher.pushArrived()
        }
        #expect(a.carrier.fetchCount == 2, "the forty that follow within five seconds wait")
        await stage.advance(1.5)
        #expect(a.carrier.fetchCount == 3, "and share one")
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 3)
        a.refresher.pushArrived()
        await stage.settle()
        #expect(a.carrier.fetchCount == 4, "a push long after the others is answered at once again")
    }

    @Test func aNewOpeningKeepsNoPushApart() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.refresher.pushArrived()
        await stage.settle()
        await a.refresher.leftFront()
        await stage.advance(1)
        a.refresher.cameToFront()
        await stage.settle()
        a.refresher.pushArrived()
        await stage.settle()
        #expect(a.carrier.fetchCount == 4, "the push of the last opening holds nothing back in this one")
    }

    @Test func aHundredPushesOverTenSecondsAreAFewRefreshes() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        for _ in 0 ..< 100 {
            a.refresher.pushArrived()
            await stage.advance(0.1)
        }
        await stage.advance(30)
        #expect(a.carrier.fetchCount == 1 + 3, "at the first, after five seconds and after ten")
    }

    @Test func pushesDuringARefreshAreFollowedByExactlyOneMore() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.carrier.holdFetches(true)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.fetchCount == 1 && a.carrier.isHeld)
        for _ in 0 ..< 50 { a.refresher.pushArrived() }
        await stage.settle()
        #expect(a.carrier.fetchCount == 1, "never two at once")
        a.carrier.holdFetches(false)
        a.carrier.release()
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 2)
        #expect(a.carrier.mostAtOnce == 1)
    }

    @Test func pushesDuringARefreshThatAnsweredAPushKeepTheirDistance() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        // A push in every refresh: without the five seconds they would follow each other without end.
        for round in 0 ..< 5 {
            a.carrier.holdFetches(true)
            if round == 0 { a.refresher.pushArrived() }
            await stage.settle()
            #expect(a.carrier.fetchCount == 2 + round)
            a.refresher.pushArrived()
            a.carrier.holdFetches(false)
            a.carrier.release()
            await stage.settle()
            #expect(a.carrier.fetchCount == 2 + round, "the next waits for the five seconds to be over")
            a.carrier.holdFetches(round < 4)
            await stage.advance(5)
        }
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 7)
    }

    @Test func everyOtherTriggerDuringARefreshIsFollowedByOneMoreAtOnce() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.holdFetches(true)
        a.refresher.screenOpened()
        await stage.settle()
        a.refresher.screenOpened()
        a.refresher.networkCameBack()
        a.refresher.pushArrived()
        a.carrier.holdFetches(false)
        a.carrier.release()
        await stage.settle()
        #expect(a.carrier.fetchCount == 3, "with no clock moved: one that was running, one more")
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 3)
    }

    // MARK: - Pulling down

    @Test func pullingDownWaitsForTheRefreshThatAnswersIt() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.holdFetches(true)
        a.refresher.screenOpened()
        await stage.settle()
        let pulled = Task { @MainActor in
            await a.refresher.pulledDown()
            return a.carrier.fetchCount
        }
        await stage.settle()
        a.carrier.holdFetches(false)
        a.carrier.release()
        #expect(await pulled.value == 3, "the one that was running may have read too early: it waits for the next")
    }

    @Test func pullingDownReturnsAtOnceWhereNothingMayRun() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        await a.refresher.pulledDown()
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.holdFetches(true)
        let pulled = Task { @MainActor in await a.refresher.pulledDown() }
        await stage.settle()
        a.refresher.stop(.decoy)
        await pulled.value
        #expect(a.carrier.isHeld, "nobody waits for a refresh that was stopped")
        a.carrier.release()
        await stage.settle()
        await a.refresher.pulledDown()
        #expect(a.carrier.fetchCount == 2)
    }

    // MARK: - More to come

    @Test func aShelfWithMoreToComeIsReadOnAtOnce() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.carrier.sayMoreComing(6)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.fetchCount == 7, "the six parts and the end, with no clock moved")
    }

    @Test func readingOnIsBounded() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.carrier.sayMoreComing(1_000)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.fetchCount == 1 + HouseholdRefreshTiming.maxMoreComing)
        await stage.advance(3_600)
        #expect(a.carrier.fetchCount == 41, "and goes on only when something happens")
        a.refresher.screenOpened()
        await stage.settle()
        #expect(a.carrier.fetchCount == 82, "each time anew")
    }

    // MARK: - Pauses

    @Test func aPauseTheCarrierAskedForIsWaitedOutByOneRefresh() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.failNextSaves([.retryAfter(seconds: 30)])
        try await a.edit()
        await stage.advance(3)
        #expect(a.carrier.saveCount == 1)
        a.refresher.pushArrived()
        a.refresher.screenOpened()
        a.refresher.networkCameBack()
        await a.refresher.pulledDown()
        try await a.edit("bread")
        a.refresher.screenClosed()
        await stage.advance(29)
        #expect(a.carrier.fetchCount == 1 && a.carrier.saveCount == 1, "nothing is asked of the carrier meanwhile")
        await stage.advance(1)
        #expect(a.carrier.fetchCount == 2 && a.carrier.saveCount == 2, "all of it is one refresh, which carries the edits")
        await stage.advance(600)
        #expect(a.carrier.fetchCount == 2 && a.carrier.saveCount == 2)
    }

    @Test func aPauseOutlivesLeavingTheFront() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.failNextSaves([.retryAfter(seconds: 60)])
        try await a.edit()
        await stage.advance(3)
        await a.refresher.leftFront()
        #expect(a.carrier.saveCount == 1, "leaving the front sends nothing in a pause")
        await stage.advance(20)
        a.refresher.cameToFront()
        await stage.advance(39)
        #expect(a.carrier.fetchCount == 1)
        await stage.advance(1)
        #expect(a.carrier.fetchCount == 2 && a.carrier.saveCount == 2)
        a.carrier.failNextSaves([.retryAfter(seconds: 60)])
        try await a.edit("bread")
        await stage.advance(3)
        await a.refresher.leftFront()
        await stage.advance(600)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.fetchCount == 3, "a pause that ended meanwhile holds nothing up")
    }

    @Test(arguments: [0, -5, 0.01, Double.nan]) func aCarrierThatNamesNoPauseIsNotAskedWithoutEnd(_ seconds: Double) async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.failEverySave(.retryAfter(seconds: seconds))
        try await a.edit()
        await stage.advance(63)
        #expect(a.carrier.saveCount <= 13, "at most one save in five seconds")
        #expect(a.carrier.saveCount >= 2, "and it is tried again")
    }

    // MARK: - Stopping

    @Test(arguments: [HouseholdStopReason.decoy, .agePause, .anotherAccount, .wipe])
    func stopInTheMiddleOfAFetchWritesNothing(_ reason: HouseholdStopReason) async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        let a = await stage.device("a")
        // Something to read, something to send, and a key to make.
        try await stage.house.put("b", .recipe, .random(), "b's bread")
        await stage.house.refresh(["b"])
        try await stage.house.leave("c")
        a.carrier.holdFetches(true)
        a.refresher.cameToFront()
        try await a.edit()
        await stage.settle()
        #expect(a.carrier.isHeld)
        let written = a.store.writeCount
        a.refresher.stop(reason)
        #expect(!a.gate.isOpen)
        a.carrier.release()
        await stage.advance(600)
        #expect(a.carrier.saveCount == 0 && a.carrier.arrangeCount == 0 && a.carrier.settleCount == 0)
        #expect(a.store.writeCount == written, "nothing is written down after a stop")
        #expect(await a.replica.ownRow(.recipe, item: .random()) == nil)
        #expect(a.carrier.fetchCount == 1 && a.reports.isEmpty && a.refresher.waitCount == 0)
        #expect(a.account.listened.isEmpty)
    }

    @Test func stopInTheMiddleOfASaveSendsNothingMore() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        // More than one save's worth.
        for index in 0 ..< HouseholdReplica.outboxBatch + 20 { try await a.edit("line \(index)") }
        a.carrier.holdSaves(true)
        a.refresher.screenClosed()
        await stage.settle()
        #expect(a.carrier.saveCount == 1 && a.carrier.isHeld)
        let written = a.store.writeCount
        a.refresher.stop(.decoy)
        a.carrier.release()
        await stage.advance(600)
        #expect(a.carrier.saveCount == 1 && a.store.writeCount == written)
    }

    @Test func aStopEndsEveryWaitAndSendsNothing() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.refresher.pushArrived()
        await stage.settle()
        a.refresher.pushArrived()
        try await a.edit()
        #expect(a.refresher.waitCount == 2)
        a.refresher.stop(.decoy)
        #expect(a.refresher.waitCount == 0)
        a.refresher.screenClosed()
        a.refresher.didEdit()
        a.refresher.pushArrived()
        await stage.advance(600)
        await a.refresher.leftFront()
        #expect(a.carrier.saveCount == 0 && a.carrier.fetchCount == 2)
        #expect(stage.clock.waitCount == 0)
    }

    @Test func afterAStopOneOrdinaryRefreshFollowsAndCarriesWhatWaited() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        try await a.edit()
        a.refresher.stop(.decoy)
        await stage.advance(60)
        a.refresher.resume()
        a.refresher.resume()
        await stage.settle()
        #expect(a.carrier.fetchCount == 2 && a.carrier.saveCount == 1)
        await stage.house.refresh(["b"])
        #expect(await stage.house.texts("b", .grocery) == ["milk"])
        await a.refresher.leftFront()
        a.refresher.stop(.agePause)
        a.refresher.resume()
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 2, "what stops and starts while not in front refreshes nothing")
    }

    @Test func aRefreshStoppedByOneReasonDoesNotGoOnBesideTheOneThatFollows() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.carrier.holdFetches(true)
        a.refresher.cameToFront()
        try await a.edit()
        await stage.settle()
        a.refresher.stop(.agePause)
        a.refresher.resume()
        await stage.settle()
        #expect(a.carrier.fetchCount == 1, "the next one waits until the stopped one is over")
        a.carrier.holdFetches(false)
        a.carrier.release()
        await stage.settle()
        #expect(a.carrier.fetchCount == 2 && a.carrier.mostAtOnce == 1)
        #expect(a.reports.count == 1, "the stopped one finished nothing")
        #expect(a.carrier.saveCount == 1)
    }

    @Test func aWipeIsFinal() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.refresher.stop(.wipe)
        a.refresher.stop(.decoy)
        a.refresher.resume()
        #expect(!a.gate.isOpen)
        await a.refresher.leftFront()
        a.refresher.cameToFront()
        a.refresher.screenOpened()
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 1)
    }

    @Test func aGateClosedByItsOwnerStopsWhatWaits() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.refresher.pushArrived()
        await stage.settle()
        a.refresher.pushArrived()
        try await a.edit()
        a.gate.close()
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 2 && a.carrier.saveCount == 0)
    }

    @Test func aRefresherThatGoesAwayEndsItsWaits() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        let clock = stage.clock
        let gate = HouseholdRunGate()
        let carrier = a.carrier
        let session = a.session
        weak var gone: HouseholdRefresher?
        do {
            let refresher = HouseholdRefresher(session: session, gate: gate, now: { clock.now }, sleep: { try await clock.sleep($0) })
            gone = refresher
            refresher.resume()
            refresher.cameToFront()
            for _ in 0 ..< 10_000 where !refresher.isIdle { await Task.yield() }
            refresher.pushArrived()
            for _ in 0 ..< 10_000 where !refresher.isIdle { await Task.yield() }
            refresher.pushArrived()
            refresher.didEdit()
            #expect(refresher.waitCount == 2)
        }
        for _ in 0 ..< 100_000 where gone != nil || clock.waitCount > 0 { await Task.yield() }
        #expect(gone == nil && clock.waitCount == 0)
        let fetches = carrier.fetchCount
        await stage.advance(60)
        #expect(carrier.fetchCount == fetches)
    }
}
