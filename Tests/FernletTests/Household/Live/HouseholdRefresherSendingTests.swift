// HouseholdRefresherSendingTests.swift
// What goes up and when: the person's edits in batches, leaving the front, and echoes.

import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// When a device sends: edits, leaving the front, echoes.
@MainActor
@Suite struct HouseholdRefresherSendingTests {
    // MARK: - Edits

    @Test func tenTicksAreOneSave() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        for index in 0 ..< 10 {
            try await a.edit("line \(index)")
            await stage.advance(1)
        }
        #expect(a.carrier.saveCount == 0, "each tick moves the end of the wait")
        await stage.advance(1.9)
        #expect(a.carrier.saveCount == 0)
        await stage.advance(0.1)
        #expect(a.carrier.saves.map(\.names.count) == [10])
        #expect(a.carrier.fetchCount == 1, "edits go up without another reading")
        await stage.advance(600)
        #expect(a.carrier.saveCount == 1)
        await stage.house.refresh(["b"])
        #expect(await stage.house.texts("b", .grocery).count == 10)
    }

    @Test func steadyTickingIsASaveEveryFifteenSeconds() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        let start = stage.clock.now
        var savedAt: [Int] = []
        stage.afterStep = {
            while savedAt.count < a.carrier.saveCount { savedAt.append(Int(stage.clock.now.timeIntervalSince(start).rounded())) }
        }
        for index in 0 ..< 60 {
            try await a.edit("line \(index)")
            await stage.advance(1)
        }
        await stage.advance(60)
        #expect(savedAt.count == 4 || savedAt.count == 5, "\(savedAt)")
        #expect(savedAt.prefix(3) == [15, 30, 45] || savedAt.prefix(3) == [15, 31, 47], "\(savedAt)")
        #expect(a.carrier.saves.reduce(0) { $0 + $1.names.count } == 60, "each line once")
        #expect(a.carrier.fetchCount == 1)
    }

    @Test func anEditGoesUpAtOnceWhenTheScreenCloses() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.refresher.screenClosed()
        await stage.settle()
        #expect(a.carrier.saveCount == 0, "with nothing edited nothing goes")
        try await a.edit()
        a.refresher.screenClosed()
        await stage.settle()
        #expect(a.carrier.saveCount == 1 && a.carrier.fetchCount == 1)
        await stage.advance(60)
        #expect(a.carrier.saveCount == 1)
        try await a.edit("bread")
        await stage.settle()
        #expect(a.carrier.saveCount == 1, "a screen that closed long ago hurries nothing")
    }

    @Test func noEditGoesUpBeforeTheFirstRefreshIsOver() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.carrier.holdFetches(true)
        a.refresher.cameToFront()
        await stage.settle()
        try await a.edit()
        a.refresher.screenClosed()
        await stage.advance(60)
        #expect(a.carrier.saveCount == 0)
        a.carrier.holdFetches(false)
        a.carrier.release()
        await stage.settle()
        #expect(a.carrier.saveCount == 1 && a.carrier.fetchCount == 1, "the refresh carries them")
        await stage.advance(60)
        #expect(a.carrier.saveCount == 1)
    }

    @Test func aRefreshThatDidNotFinishLetsNothingUp() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.carrier.holdFetches(true)
        a.refresher.cameToFront()
        await stage.settle()
        // The owner closes the gate and opens it again: nothing is read after it.
        a.gate.close()
        a.carrier.holdFetches(false)
        a.carrier.release()
        await stage.settle()
        a.gate.open()
        try await a.edit()
        a.refresher.screenClosed()
        await stage.advance(60)
        #expect(a.reports.isEmpty && a.carrier.saveCount == 0)
        await a.refresher.leftFront()
        #expect(a.carrier.saveCount == 0)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.saveCount == 1)
    }

    @Test func aReadingThatGoesOnIsNotOverYet() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.carrier.sayMoreComing(1)
        a.refresher.cameToFront()
        await stage.settle()
        await a.refresher.leftFront()
        a.carrier.sayMoreComing(1)
        a.refresher.cameToFront()
        a.carrier.holdFetches(true)
        await stage.settle()
        a.carrier.release()
        await stage.settle()
        #expect(a.carrier.isHeld && a.carrier.fetchCount == 4, "its second part is being read")
        try await a.edit()
        let saves = a.carrier.saveCount
        let leaving = Task { @MainActor in await a.refresher.leftFront() }
        await stage.settle()
        a.carrier.release()
        await leaving.value
        #expect(a.carrier.saveCount == saves, "half a roster is not read first")
    }

    @Test func noSaveRunsBesideARefresh() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.holdFetches(true)
        a.refresher.screenOpened()
        await stage.settle()
        try await a.edit()
        await stage.advance(30)
        #expect(a.carrier.saveCount == 0, "its wait is over, but a refresh is half way")
        a.carrier.holdFetches(false)
        a.carrier.release()
        await stage.settle()
        #expect(a.carrier.saveCount == 1 && a.carrier.mostAtOnce == 1)
    }

    @Test func aTriggerDuringASaveIsAnsweredAfterIt() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.holdSaves(true)
        try await a.edit()
        await stage.advance(3)
        #expect(a.carrier.isHeld)
        a.refresher.pushArrived()
        a.refresher.screenOpened()
        try await a.edit("bread")
        await stage.settle()
        #expect(a.carrier.fetchCount == 1)
        a.carrier.holdSaves(false)
        a.carrier.release()
        await stage.advance(60)
        #expect(a.carrier.fetchCount == 2 && a.carrier.mostAtOnce == 1)
        await stage.house.refresh(["b"])
        #expect(await stage.house.texts("b", .grocery) == ["bread", "milk"])
    }

    @Test func aPushDuringASaveIsAnsweredToo() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.holdSaves(true)
        try await a.edit()
        await stage.advance(3)
        a.refresher.pushArrived()
        a.carrier.holdSaves(false)
        a.carrier.release()
        await stage.advance(5)
        #expect(a.carrier.fetchCount == 2)
    }

    @Test func anEditThatMetAnotherDeviceOfThePersonIsReadAndSentAgain() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let me = await stage.house.phone("a").member
        try await stage.house.join("a2", host: "a", as: me)
        #expect(await stage.house.settle(["a", "b", "a2"]) != nil)
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        let line = try await a.edit("milk")
        await stage.advance(3)
        await stage.house.advance(60)
        await stage.house.refresh(["a2"])
        try await stage.house.putJoint("a2", .grocery, line, "milk, two")
        await stage.house.refresh(["a2"])
        await stage.advance(120)
        try await a.edit("milk, three", item: line)
        await stage.advance(3)
        #expect(a.carrier.fetchCount == 2, "the save met the other device's copy, so it reads and sends again")
        await stage.advance(600)
        #expect(a.carrier.fetchCount == 2)
        await stage.house.refresh(["a2", "b"])
        #expect(await stage.house.text("b", .grocery, line) == "milk, three")
    }

    @Test func editsThatCouldNotGoWaitForTheNextTriggerWithoutAPoll() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        await stage.house.cloud.setOffline("a.driven", true)
        try await a.edit()
        await stage.advance(3)
        #expect(a.carrier.saveCount == 1)
        await stage.advance(3_600)
        #expect(a.carrier.saveCount == 1 && a.carrier.fetchCount == 1)
        await stage.house.cloud.setOffline("a.driven", false)
        a.refresher.networkCameBack()
        await stage.settle()
        await stage.house.refresh(["b"])
        #expect(await stage.house.texts("b", .grocery) == ["milk"])
    }

    @Test func moreThanOneRefreshWritesAllGoUp() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        let at = stage.clock.now
        let count = HouseholdReplica.outboxBatch * 8 + 30
        try await a.session.edit { replica in
            for index in 0 ..< count {
                try replica.putJoint(.grocery, item: .random(), body: Data("line \(index)".utf8), now: at)
            }
        }
        a.refresher.didEdit()
        await stage.advance(3)
        #expect(await stage.house.cloud.recordNames(on: a.member.bytes).count >= count)
    }

    @Test func aClockSetBackDoesNotKeepEditsWaiting() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        try await a.edit()
        await stage.settle()
        stage.clock.set(stage.clock.now.addingTimeInterval(-86_400))
        try await a.edit("bread")
        await stage.settle()
        #expect(stage.clock.remaining.allSatisfy { $0 <= 3.01 })
    }

    @Test func aClockSetBackDoesNotStretchASteadyRun() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        try await a.edit("line 0")
        await stage.advance(1)
        stage.clock.set(stage.clock.now.addingTimeInterval(-86_400))
        for index in 1 ... 16 {
            try await a.edit("line \(index)")
            await stage.advance(1)
        }
        #expect(a.carrier.saveCount == 1, "fifteen seconds after the first, by the clock as it is now")
    }

    // MARK: - Leaving the front

    @Test func leavingTheFrontSendsEditsAtOnce() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        try await a.edit()
        await a.refresher.leftFront()
        #expect(a.carrier.saveCount == 1 && a.carrier.fetchCount == 1)
        #expect(a.refresher.waitCount == 0 && a.refresher.isIdle)
        await stage.advance(600)
        #expect(a.carrier.saveCount == 1)
        await stage.house.refresh(["b"])
        #expect(await stage.house.texts("b", .grocery) == ["milk"])
    }

    @Test func leavingTheFrontWithNothingEditedAsksNothing() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        await a.refresher.leftFront()
        await a.refresher.leftFront()
        #expect(a.carrier.saveCount == 0 && a.carrier.fetchCount == 1)
    }

    @Test func leavingTheFrontBeforeTheFirstRefreshIsOverSendsNothing() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        await a.refresher.leftFront()
        a.carrier.holdFetches(true)
        a.refresher.cameToFront()
        await stage.settle()
        try await a.edit()
        let left = Task { @MainActor in await a.refresher.leftFront() }
        await stage.settle()
        #expect(a.refresher.waitCount == 0, "there is nothing to wait for")
        a.carrier.holdFetches(false)
        a.carrier.release()
        await left.value
        await stage.advance(600)
        #expect(a.carrier.saveCount == 0, "a refresh of an earlier opening does not count")
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.saveCount == 1, "the next opening's refresh carries it")
    }

    @Test func leavingTheFrontCancelsARunningRefreshFirstAndThenSends() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        try await stage.house.put("b", .recipe, .random(), "b's bread")
        await stage.house.refresh(["b"])
        a.carrier.holdFetches(true, endingWhenCancelled: true)
        a.refresher.screenOpened()
        await stage.settle()
        try await a.edit()
        await a.refresher.leftFront()
        #expect(a.carrier.saves.map(\.names.count) == [1] && a.carrier.mostAtOnce == 1)
        #expect(a.reports.count == 1, "the cancelled refresh finished nothing")
        a.carrier.holdFetches(false)
        await stage.advance(600)
        #expect(a.carrier.fetchCount == 2 && a.carrier.saveCount == 1)
    }

    @Test func leavingTheFrontGivesUpOnARefreshThatWillNotEnd() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        try await stage.house.put("b", .recipe, .random(), "b's bread")
        await stage.house.refresh(["b"])
        a.carrier.holdFetches(true)
        a.refresher.screenOpened()
        await stage.settle()
        try await a.edit()
        let written = a.store.writeCount
        let left = Task { @MainActor in await a.refresher.leftFront() }
        await stage.advance(HouseholdRefreshTiming.leaveGrace)
        await left.value
        #expect(a.carrier.saveCount == 0, "nothing is sent beside a refresh that is half way")
        a.carrier.holdFetches(false)
        a.carrier.release()
        await stage.advance(600)
        #expect(a.carrier.saveCount == 0 && a.store.writeCount == written, "and it writes nothing when it does end")
        #expect(a.refresher.isIdle)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.saveCount == 1)
    }

    @Test func leavingTheFrontLetsASaveUnderWayEndAndSendsWhatCameAfterIt() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        a.carrier.holdSaves(true)
        try await a.edit()
        await stage.advance(3)
        #expect(a.carrier.isHeld)
        try await a.edit("bread")
        let left = Task { @MainActor in await a.refresher.leftFront() }
        await stage.settle()
        a.carrier.holdSaves(false)
        a.carrier.release()
        await left.value
        await stage.house.refresh(["b"])
        #expect(await stage.house.texts("b", .grocery) == ["bread", "milk"])
        #expect(a.carrier.mostAtOnce == 1)
    }

    @Test func graceThatEndsStopsTheSending() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        for index in 0 ..< HouseholdReplica.outboxBatch + 20 { try await a.edit("line \(index)") }
        a.carrier.holdSaves(true)
        let left = Task { @MainActor in await a.refresher.leftFront() }
        await stage.settle()
        left.cancel()
        a.carrier.release()
        await left.value
        await stage.advance(60)
        #expect(a.carrier.saveCount == 1, "a second save does not follow once the time iOS gave is over")
    }

    @Test func comingBackWhileTheLastEditsGoUpIsOneOrdinaryRefresh() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        try await a.edit()
        a.carrier.holdSaves(true)
        let left = Task { @MainActor in await a.refresher.leftFront() }
        await stage.settle()
        #expect(a.carrier.isHeld)
        a.refresher.cameToFront()
        try await a.edit("bread")
        await stage.settle()
        #expect(a.carrier.fetchCount == 1, "it waits for the save to end")
        a.carrier.holdSaves(false)
        a.carrier.release()
        await left.value
        await stage.advance(30)
        #expect(a.carrier.fetchCount == 2 && a.carrier.mostAtOnce == 1)
        #expect(a.reports.count == 2, "the leaving that ended late cancelled nothing of the new opening")
        await stage.house.refresh(["b"])
        #expect(await stage.house.texts("b", .grocery) == ["bread", "milk"])
    }

    @Test func leavingTheFrontEndsEveryWait() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let b = await stage.device("b")
        try await stage.house.phone("a").session.announceLink(access: Data("new way".utf8), now: stage.clock.now)
        await stage.house.refresh(["a"])
        b.refresher.cameToFront()
        await stage.settle()
        #expect(b.refresher.waitCount == 1, "an echo waits")
        b.refresher.pushArrived()
        await stage.settle()
        b.refresher.pushArrived()
        #expect(b.refresher.waitCount == 2)
        await b.refresher.leftFront()
        #expect(b.refresher.waitCount == 0)
        await stage.advance(3_600)
        #expect(b.carrier.fetchCount == 2 && b.carrier.saveCount == 0)
        #expect(stage.clock.waitCount == 0)
    }

    @Test func aKeyMadeInARefreshCancelledAfterItsFirstSaveIsWrittenDown() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        let a = await stage.device("a")
        try await stage.house.leave("c")
        a.carrier.holdSaves(true)
        a.refresher.cameToFront()
        try await a.edit()
        await stage.settle()
        #expect(a.carrier.isHeld && a.carrier.saveCount == 1)
        await a.refresher.leftFront()
        a.carrier.holdSaves(false)
        a.carrier.release()
        await stage.settle()
        #expect(a.carrier.saveCount == 1)
        let sealedUnder = await stage.house.cloud.records(on: a.member.bytes).compactMap { HouseholdSealer.keyID(ofPayload: $0.payload) }
        let restored = try HouseholdReplica(restoring: a.store.held)
        #expect(sealedUnder.allSatisfy { restored.ring.keys[$0] != nil }, "every record that went up opens after a restart")
        let made = restored.ring.keys.values.filter { $0.certificate.maker == restored.device.signing && $0.certificate.ended == restored.roster.view.endedDigest }
        #expect(made.count == 1, "the key made for the waiting edit is there")
        #expect(restored.writeKey?.certificate.id == made.first?.certificate.id)
        let again = try await stage.relaunch(a)
        again.refresher.cameToFront()
        await stage.advance(60)
        await stage.house.refresh(["b"])
        await stage.house.refresh(["b"])
        #expect(await stage.house.texts("b", .grocery) == ["milk"])
    }

    // MARK: - Echoes

    /// A household in which `a` has just said that its shelf is reached another way: a statement each
    /// other phone repeats on its own shelf.
    private func stageWithAStatementToRepeat(_ labels: [String]) async throws -> HouseholdRefresherStage {
        let stage = try await HouseholdRefresherStage(labels)
        try await stage.house.phone("a").session.announceLink(access: Data("new way".utf8), now: stage.clock.now)
        await stage.house.refresh(["a"])
        return stage
    }

    @Test func aRowWaitsTwentyToNinetySeconds() async throws {
        let stage = try await stageWithAStatementToRepeat(["a", "b"])
        let b = await stage.device("b")
        b.refresher.cameToFront()
        await stage.advance(19.9)
        #expect(b.carrier.saveCount == 0 && b.carrier.fetchCount == 1)
        await stage.advance(71)
        #expect(b.carrier.saveCount == 1 && b.carrier.fetchCount == 2, "one refresh, when it was due")
        await stage.advance(3_600)
        #expect(b.carrier.saveCount == 1 && b.carrier.fetchCount == 2, "and then rest")
        let statements = await stage.house.rows(onShelfOf: b.member, reader: "b").values.filter { $0.header.kind.known == .roster }
        #expect(statements.count == 3, "founding, joining and the new way in")
    }

    @Test func aKeyWaitsTwoToTwentySeconds() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        try await stage.house.leave("c")
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.carrier.saveCount == 1, "the countersign of a going never waits")
        #expect(await a.replica.writeKey == nil)
        await stage.advance(1.9)
        #expect(await a.replica.writeKey == nil)
        await stage.advance(18.5)
        let key = try #require(await a.replica.writeKey?.certificate.id)
        let wraps = await stage.house.rows(onShelfOf: a.member, reader: "a").values.filter { $0.header.kind.known == .keyWrap }
        #expect(wraps.contains { (try? HouseholdKeyWrap.decode($0.body))?.certificate.id == key }, "and its wraps with it")
        await stage.advance(600)
        #expect(a.refresher.waitCount == 0)
    }

    @Test func anEditDoesNotWaitForAnEchoAndDoesNotHurryIt() async throws {
        let stage = try await stageWithAStatementToRepeat(["a", "b"])
        let b = await stage.device("b")
        b.refresher.cameToFront()
        await stage.settle()
        try await b.edit()
        await stage.advance(3)
        #expect(b.carrier.saves.map(\.names.count) == [1], "the edit alone")
        await b.refresher.leftFront()
        #expect(b.carrier.saveCount == 1, "leaving the front sends edits, never echoes")
    }

    @Test func anEchoIsCountedFromWhenItWasFirstNoticedAcrossARestart() async throws {
        let stage = try await stageWithAStatementToRepeat(["a", "b"])
        var b = await stage.device("b")
        b.refresher.cameToFront()
        await stage.advance(10)
        let due = try #require(await b.replica.nextEchoDue)
        await b.refresher.leftFront()
        b = try await stage.relaunch(b)
        b.refresher.cameToFront()
        await stage.advance(1)
        let dueAfterwards = try #require(await b.replica.nextEchoDue)
        #expect(abs(dueAfterwards.timeIntervalSince(due)) < 0.01, "a restart does not begin the wait again")
        #expect(b.carrier.saveCount == 0)
        await b.refresher.leftFront()
        await stage.advance(600)
        b = try await stage.relaunch(b)
        b.refresher.cameToFront()
        await stage.settle()
        #expect(b.carrier.saveCount == 1, "ten seconds at a time: it goes at the opening after its wait")
    }

    /// From here on, whoever saves, the others hear of it, at the same moment of the clock. `saved` is called once for each save.
    private func letThemHearEachOther(_ devices: [HouseholdRefresherDevice], on stage: HouseholdRefresherStage,
                                      saved: @escaping @MainActor (HouseholdRefresherDevice) -> Void = { _ in }) {
        var heard: [String: Int] = [:]
        stage.afterStep = {
            // Until nobody has anything new: a phone whose own echo fell due in the last quarter of a second
            // (`echoSlack`) sends it as it reads for another's, with no step of the clock between the two. Told once
            // a step, the last such save was never heard of, about one run in forty.
            for _ in 0 ..< 100 {
                let savers = devices.filter { $0.carrier.saveCount > heard[$0.label, default: 0] }
                guard !savers.isEmpty else { return }
                for device in savers {
                    for _ in heard[device.label, default: 0] ..< device.carrier.saveCount { saved(device) }
                    heard[device.label] = device.carrier.saveCount
                    for other in devices where other.label != device.label { other.refresher.pushArrived() }
                }
                await stage.settle()
            }
            Issue.record("the phones never stop answering each other")
        }
    }

    @Test func eightOpenPhonesDoNotAnswerOneEditAtOnce() async throws {
        let stage = try await HouseholdRefresherStage(eightPhones)
        var devices: [HouseholdRefresherDevice] = []
        for label in eightPhones { devices.append(await stage.device(label)) }
        for device in devices { device.refresher.cameToFront() }
        await stage.settle()
        let start = stage.clock.now
        var savedAt: [String: [Double]] = [:]
        letThemHearEachOther(devices, on: stage) { savedAt[$0.label, default: []].append(stage.clock.now.timeIntervalSince(start)) }
        try await devices[0].session.announceLink(access: Data("new way".utf8), now: stage.clock.now)
        devices[0].refresher.didEdit()
        await stage.advance(19)
        #expect(savedAt["a"] == [3])
        #expect(savedAt.count == 1, "nobody answers within twenty seconds")
        await stage.advance(200)
        let answers = eightPhones.dropFirst().compactMap { savedAt[$0]?.first }
        #expect(answers.count == 7, "everybody repeats it once")
        #expect(savedAt.values.allSatisfy { $0.count == 1 })
        #expect(Set(answers.map { Int($0) }).count >= 3, "and not at once: \(answers.sorted())")
        #expect(devices.allSatisfy { $0.carrier.fetchCount <= 20 && $0.carrier.mostAtOnce == 1 })
        #expect(devices.allSatisfy { $0.refresher.waitCount == 0 }, "it ends")
    }

    @Test func aKeyChangeAmongSevenOpenPhonesEnds() async throws {
        let stage = try await HouseholdRefresherStage(eightPhones)
        try await stage.house.leave("h")
        var devices: [HouseholdRefresherDevice] = []
        for label in eightPhones.dropLast() { devices.append(await stage.device(label)) }
        for device in devices { device.refresher.cameToFront() }
        await stage.settle()
        letThemHearEachOther(devices, on: stage)
        for device in devices { device.refresher.pushArrived() }
        await stage.advance(600)
        #expect(devices.allSatisfy { $0.refresher.waitCount == 0 && $0.refresher.isIdle }, "it ends")
        var keys = Set<HouseholdKeyID>()
        for device in devices {
            if let key = await device.replica.writeKey { keys.insert(key.certificate.id) }
        }
        #expect(keys.count == 1, "everybody seals under one key")
        // What one writes the others can open.
        try await devices[6].edit("leeks")
        await stage.advance(60)
        for device in devices { #expect(await device.lines() == ["leeks"], "\(device.label)") }
        #expect(devices.allSatisfy { $0.carrier.fetchCount < 40 }, "\(devices.map(\.carrier.fetchCount))")
        #expect(devices.allSatisfy { $0.carrier.saveCount <= 12 }, "what is noticed together goes together: \(devices.map(\.carrier.saveCount))")
    }

    @Test func anEchoThatCannotGoIsNotPolledFor() async throws {
        let stage = try await stageWithAStatementToRepeat(["a", "b"])
        let b = await stage.device("b")
        b.refresher.cameToFront()
        await stage.settle()
        b.carrier.failEverySave(.unreachable)
        await stage.advance(3_600)
        #expect(b.carrier.fetchCount == 2 && b.carrier.saveCount == 1)
        b.carrier.failEverySave(nil)
        b.refresher.networkCameBack()
        await stage.settle()
        #expect(b.carrier.saveCount == 2)
    }

    @Test func moreEchoesThanOneRefreshWritesAllGoUp() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let at = stage.clock.now
        let count = HouseholdReplica.outboxBatch * 8 + 30
        // Lines of b's that a, as the keeper every phone picks for them, copies to its own shelf.
        let keeper = await stage.house.phone("a").member
        try await stage.house.phone("b").session.edit { replica in
            var written = 0
            while written < count {
                let item = HouseholdItemID.random()
                let name = replica.namer.name(kind: HouseholdRowKind(.grocery), author: nil, item: item)
                guard replica.keeper(of: name) == keeper else { continue }
                try replica.putJoint(.grocery, item: item, body: Data("line".utf8), now: at)
                written += 1
            }
        }
        await stage.house.refresh(["b"], rounds: 2)
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.advance(19)
        #expect(a.carrier.saveCount == 0)
        await stage.advance(120)
        #expect(await stage.house.cloud.recordNames(on: a.member.bytes).count >= count)
        #expect(a.carrier.fetchCount <= 5, "\(a.carrier.fetchCount)")
        #expect(a.refresher.waitCount == 0)
    }

    @Test func anEchoThatCannotGoDoesNotHideTheNextOne() async throws {
        let stage = try await stageWithAStatementToRepeat(["a", "b"])
        let b = await stage.device("b")
        b.refresher.cameToFront()
        await stage.settle()
        b.carrier.failNextSaves([.unreachable])
        await stage.advance(91)
        #expect(b.carrier.saveCount == 1, "it could not go, and stays overdue")
        try await stage.house.phone("a").session.announceLink(access: Data("a newer way".utf8), now: stage.clock.now)
        await stage.house.refresh(["a"])
        b.carrier.failEverySave(.unreachable)
        b.refresher.pushArrived()
        await stage.settle()
        #expect(b.refresher.waitCount == 1, "the newer one has a wait of its own")
        b.carrier.failEverySave(nil)
        await stage.advance(91)
        let statements = await stage.house.rows(onShelfOf: b.member, reader: "b").values.filter { $0.header.kind.known == .roster }
        #expect(statements.count == 4)
    }

    @Test func anEchoNobodyWantsAnyMoreIsNotSent() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        try await stage.house.leave("c")
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.advance(1)
        // The other phone makes the key and its wraps first.
        await stage.house.refresh(["b"], rounds: 2)
        a.refresher.pushArrived()
        await stage.advance(600)
        let replica = await a.replica
        #expect(replica.writeKey?.certificate.makerMember != a.member, "one copy of it is enough")
        #expect(a.refresher.waitCount == 0)
    }
}
