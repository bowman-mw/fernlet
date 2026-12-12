// HouseholdRefresherAccountTests.swift
// What is done once for the whole account follows the person, never one device (plan section 18).

import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// When the account is told what: listening, going, and what is still to be finished.
@MainActor
@Suite struct HouseholdRefresherAccountTests {
    @Test func theAccountListensOnceALaunch() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        var b = await stage.device("b")
        b.carrier.holdFetches(true)
        b.refresher.cameToFront()
        await stage.settle()
        #expect(b.account.listened.isEmpty, "not before the refresh is over")
        b.carrier.holdFetches(false)
        b.carrier.release()
        await stage.settle()
        #expect(b.account.listened.count == 1)
        for _ in 0 ..< 3 {
            b.refresher.screenOpened()
            await stage.settle()
        }
        await b.refresher.leftFront()
        b.refresher.cameToFront()
        await stage.settle()
        #expect(b.account.listened.count == 1)
        let replica = await b.replica
        let added = replica.roster.view.memberships.first { $0.member == b.member }
        let listening = b.account.listened.first
        #expect(listening?.joining == added?.addID.bytes && listening?.hasAnotherDevice == false)
        #expect(listening?.ownZones == replica.ownZoneNames && listening?.ownAccess == Data("b".utf8))
        b = try await stage.relaunch(b)
        b.refresher.cameToFront()
        await stage.settle()
        #expect(b.account.listened.count == 1, "the next launch asks again, whatever this one remembers")
    }

    @Test func theAccountListensAgainWhenAnotherDeviceComesInAndGoes() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        let first = a.account.listened.first
        await stage.house.advance(60)
        try await stage.house.join("a2", host: "a", as: a.member)
        await stage.house.refresh(["a", "a2"], rounds: 2)
        a.refresher.pushArrived()
        await stage.settle()
        #expect(a.account.listened.count == 2)
        #expect(a.account.listened.last?.hasAnotherDevice == true)
        #expect(a.account.listened.last?.joining != first?.joining, "the person's newest coming-in")
        // Both devices work out the same one.
        let a2 = await stage.device("a2")
        a2.refresher.cameToFront()
        await stage.settle()
        #expect(a2.account.listened.map(\.joining) == [a.account.listened.last?.joining])
        // The second device is removed: the coming-in it belonged to has ended, the person is in.
        await stage.house.advance(60)
        try await stage.house.phone("a2").session.removeThisDevice(now: stage.house.now)
        await stage.house.refresh(["a2"], rounds: 2)
        await stage.advance(60)
        a.refresher.screenOpened()
        await stage.settle()
        #expect(a.account.listened.count == 3)
        #expect(a.account.listened.last?.joining == first?.joining && a.account.listened.last?.hasAnotherDevice == false)
        #expect(await a.account.isStillIn(1) == true, "the save made for the removed device's coming-in is left alone")
    }

    @Test func theAccountListensAgainWhenOnlyOneOfTheTwoChanges() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let me = await stage.house.phone("a").member
        try await stage.house.join("a2", host: "a", as: me)
        #expect(await stage.house.settle(["a", "b", "a2"]) != nil)
        let a2 = await stage.device("a2")
        a2.refresher.cameToFront()
        await stage.settle()
        let first = try #require(a2.account.listened.last)
        #expect(first.hasAnotherDevice)
        // The older device goes: the newest coming-in is still this one's.
        await stage.house.advance(60)
        try await stage.house.phone("a").session.removeThisDevice(now: stage.house.now)
        await stage.house.refresh(["a"], rounds: 2)
        a2.refresher.pushArrived()
        await stage.settle()
        #expect(a2.account.listened.count == 2)
        #expect(a2.account.listened.last?.joining == first.joining && a2.account.listened.last?.hasAnotherDevice == false)
        // A third device comes in: another coming-in, and still another device.
        await stage.house.advance(60)
        try await stage.house.join("a3", host: "a2", as: me)
        await stage.house.refresh(["a2", "a3"], rounds: 2)
        a2.refresher.screenOpened()
        await stage.settle()
        let third = try #require(a2.account.listened.last)
        #expect(a2.account.listened.count == 3 && third.hasAnotherDevice && third.joining != first.joining)
        // Another device of a person whose coming-in changes while whether another is in does not.
        await stage.house.advance(60)
        try await stage.house.join("a4", host: "a2", as: me)
        try await stage.house.phone("a3").session.removeThisDevice(now: stage.house.now)
        await stage.house.refresh(["a2", "a3", "a4"], rounds: 2)
        a2.refresher.screenOpened()
        await stage.settle()
        #expect(a2.account.listened.count == 4 && a2.account.listened.last?.hasAnotherDevice == true)
        #expect(a2.account.listened.last?.joining != third.joining)
    }

    @Test func theAccountListensAgainOnceThePersonsShelfIsBack() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        await stage.house.cloud.deleteShelf(a.member.bytes)
        a.refresher.screenOpened()
        await stage.settle()
        #expect(a.reports.last?.status == .ownShelfGone)
        a.refresher.screenOpened()
        await stage.settle()
        #expect(a.account.listened.count == 1, "not while it is gone")
        try await a.session.edit { $0.shareAgain() }
        a.refresher.screenOpened()
        await stage.settle()
        #expect(a.reports.last?.status == .active)
        #expect(a.account.listened.count == 2)
    }

    @Test func theAnswerToStillInFollowsTheRoster() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        let b = await stage.device("b")
        b.refresher.cameToFront()
        await stage.settle()
        #expect(await b.account.isStillIn(0) == true)
        try await stage.house.phone("a").session.takeOut(b.member, now: stage.clock.now)
        await stage.house.refresh(["a"])
        b.refresher.pushArrived()
        await stage.settle()
        #expect(await b.account.isStillIn(0) == false)
    }

    @Test func afterAWipeNobodyIsIn() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.account.holdListening(true)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(await a.account.isStillIn(0) == true)
        a.refresher.stop(.decoy)
        #expect(await a.account.isStillIn(0) == true, "a decoy session takes nothing back")
        a.refresher.stop(.wipe)
        #expect(await a.account.isStillIn(0) == false, "a save that was under way is taken back")
        a.account.release()
        await stage.settle()
    }

    @Test func aSlowAccountHoldsNothingUpAndIsAskedOnce() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.account.holdListening(true)
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.account.isHeld)
        a.refresher.screenOpened()
        await stage.settle()
        #expect(a.carrier.fetchCount == 2 && a.account.listened.count == 1)
        a.account.holdListening(false)
        a.account.release()
        await stage.settle()
        #expect(a.account.listened.count == 1)
    }

    @Test func aListeningCutShortIsAskedForAgain() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.account.holdListening(true)
        a.refresher.cameToFront()
        await stage.settle()
        await a.refresher.leftFront()
        a.account.holdListening(false)
        a.account.release()
        await stage.settle()
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.account.listened.count == 2)
    }

    @Test func aDeviceThatIsOutWhileItsPersonIsInTellsTheAccountNothing() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let me = await stage.house.phone("a").member
        try await stage.house.join("a2", host: "a", as: me)
        #expect(await stage.house.settle(["a", "b", "a2"]) != nil)
        let a2 = await stage.device("a2")
        a2.refresher.cameToFront()
        await stage.settle()
        #expect(a2.account.listened.count == 1)
        try await a2.session.removeThisDevice(now: stage.clock.now)
        a2.refresher.didEdit()
        a2.refresher.screenClosed()
        await stage.settle()
        for _ in 0 ..< 3 {
            await a2.refresher.leftFront()
            await stage.advance(86_400 * 2)
            a2.refresher.cameToFront()
            await stage.settle()
        }
        let replica = await a2.replica
        #expect(!replica.status.isIn && !replica.personIsOut && replica.ring.keys.isEmpty)
        #expect(a2.account.listened.count == 1 && a2.account.goings.isEmpty)
        #expect(await a2.account.isStillIn(0) == true, "what the account hears of belongs to the other device too")
        #expect(a2.account.finishCount == 4)
    }

    @Test func aPersonWhoLeftIsToldOfOnceAnOpening() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        let b = await stage.device("b")
        b.refresher.cameToFront()
        await stage.settle()
        let joining = b.account.listened.first?.joining
        try await b.session.leave(now: stage.clock.now)
        #expect(b.account.goings.isEmpty, "the statement is not on the shelf yet")
        b.refresher.didEdit()
        await stage.advance(3)
        #expect(b.account.goings.count == 1)
        let going = b.account.goings.first
        #expect(going?.joining == joining && going?.ownAccess == Data("b".utf8))
        #expect(Set(going?.otherShelves ?? []) == [Data("a".utf8), Data("c".utf8)])
        b.refresher.screenOpened()
        await stage.settle()
        #expect(b.account.goings.count == 1)
        await b.refresher.leftFront()
        b.refresher.cameToFront()
        await stage.settle()
        #expect(b.account.goings.count == 2)
        #expect(b.account.listened.count == 1)
        #expect(await b.account.isStillIn(0) == false)
    }

    @Test func aPersonWhoLeftOnOneDeviceIsOutOnBoth() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let me = await stage.house.phone("a").member
        try await stage.house.join("a2", host: "a", as: me)
        #expect(await stage.house.settle(["a", "b", "a2"]) != nil)
        let a2 = await stage.device("a2")
        try await stage.house.leave("a")
        a2.refresher.cameToFront()
        await stage.settle()
        #expect(a2.reports.last?.personIsOut == true && a2.account.goings.isEmpty, "it reads on for its day first")
        await a2.refresher.leftFront()
        await stage.advance(86_401)
        a2.refresher.cameToFront()
        await stage.settle()
        #expect(a2.account.goings.count == 1 && a2.account.listened.isEmpty)
    }

    @Test func aPersonWhoWasTakenOutIsToldOfAfterTheDayOfReadingOn() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        let b = await stage.device("b")
        try await stage.house.phone("a").session.takeOut(b.member, now: stage.clock.now)
        await stage.house.refresh(["a"])
        b.refresher.cameToFront()
        await stage.settle()
        #expect(b.reports.last?.personIsOut == true)
        #expect(b.account.goings.isEmpty && b.account.listened.isEmpty)
        let fetches = b.carrier.fetchCount
        b.refresher.pushArrived()
        await stage.advance(60)
        #expect(b.carrier.fetchCount == fetches, "a push is nothing to a device that is out")
        await b.refresher.leftFront()
        await stage.advance(86_400)
        b.refresher.cameToFront()
        await stage.settle()
        #expect(b.account.goings.count == 1)
        #expect(b.carrier.saveCount == 0)
    }

    @Test func whatIsPendingIsTriedAtEveryOpeningAlsoWithNoHousehold() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let account = HouseholdRefresherAccount()
        let clock = stage.clock
        let refresher = HouseholdRefresher(session: nil, gate: HouseholdRunGate(), account: account, now: { clock.now },
                                           sleep: { try await clock.sleep($0) })
        refresher.cameToFront()
        refresher.resume()
        for _ in 0 ..< 10_000 where !refresher.isIdle { await Task.yield() }
        #expect(account.finishCount == 1)
        await refresher.leftFront()
        refresher.cameToFront()
        refresher.pushArrived()
        refresher.screenOpened()
        refresher.didEdit()
        await refresher.pulledDown()
        for _ in 0 ..< 10_000 where !refresher.isIdle { await Task.yield() }
        #expect(account.finishCount == 2 && refresher.waitCount == 0)
    }

    @Test(arguments: [HouseholdStopReason.decoy, .agePause, .anotherAccount, .wipe])
    func whatIsPendingIsHandedToTheKeeperWhateverStopsTheHousehold(_ reason: HouseholdStopReason) async throws {
        let stage = try await HouseholdRefresherStage(["a", "b"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.account.finishCount == 1)
        a.refresher.stop(reason)
        await stage.settle()
        #expect(a.account.finishCount == 1)
        await a.refresher.leftFront()
        a.refresher.cameToFront()
        await stage.settle()
        #expect(a.account.finishCount == 2, "a wipe's removals go on inside a decoy, and the keeper knows which those are")
        #expect(a.carrier.fetchCount == 1 && a.account.listened.count == 1 && !a.gate.isOpen)
    }
}
