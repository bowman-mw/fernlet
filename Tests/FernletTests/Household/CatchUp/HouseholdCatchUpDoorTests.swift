// HouseholdCatchUpDoorTests.swift
// What the shared table (step 3b) reads of the household radio: the devices behind who is here, and with which device near
// catching up fails again and again.

import FernletConnections
import Foundation
import Testing
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

@MainActor
@Suite(.serialized)
struct HouseholdCatchUpDoorTests {
    /// Two phones with desks that say nothing after the first word, so that every talk runs out of time.
    private func pair(_ home: CatchUpHome, isOwn: Bool = false) throws -> (a: CatchUpPhone, b: CatchUpPhone, desks: [ScriptedDesk]) {
        let two = [try home.phone("one"), try home.phone("two")].sorted { $0.keys.signing.lexicographicallyPrecedes($1.keys.signing) }
        let desks = [ScriptedDesk([two[1].partner(isOwn: isOwn)]), ScriptedDesk([two[0].partner(isOwn: isOwn)])]
        for (phone, desk) in zip(two, desks) { phone.open(home.household, desk) }
        return (two[0], two[1], desks)
    }

    private func meet(_ phones: [CatchUpPhone]) async {
        for phone in phones { phone.radio?.start() }
        #expect(await comesTrue { phones.allSatisfy { !($0.radio?.sightings.isEmpty ?? true) } })
        for phone in phones { phone.radio?.tick() }
    }

    private func isTalking(_ phone: CatchUpPhone) -> Bool { phone.radio?.connections.contains { $0.phase == .talking } == true }

    @Test func theIPhonesBehindWhoIsHere() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        home.iPhones = ["sam"]
        try await home.live(["me", "sam"])
        let (me, sam) = (home.the("me"), home.the("sam"))
        #expect(me.radio?.iPhonesHere.isEmpty == true)
        await meet([me, sam])
        #expect(await comesTrue { me.caughtUp.count == 1 && sam.caughtUp.count == 1 })
        #expect(me.radio?.iPhonesHere == [sam.keys.signing])
        #expect(sam.radio?.iPhonesHere.isEmpty == true && sam.radio?.here.count == 1, "somebody is here, by a device that didn't say")
        #expect(me.radio?.failedTalks.isEmpty == true)
        me.radio?.stop()
        #expect(me.radio?.iPhonesHere.isEmpty == true, "gone with who is here")
    }

    @Test func failedCatchUpsAreCountedWhileTheDeviceIsNearAndEndWithOneThatWorks() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, desks) = try pair(home)
        var told = 0
        a.radio?.onTroubleChanged = { told += 1 }
        await meet([a, b])
        // R2: bounded by the three failures looked for, each after one longer wait.
        for count in 1 ... 3 {
            #expect(await comesTrue { self.isTalking(a) })
            await home.pass(21)
            #expect(a.radio?.failedTalks[b.keys.signing] == count)
            for _ in 0 ..< 400 where count < 3 && !isTalking(a) {
                await home.pass(5)
                await letThingsHappen()
            }
        }
        #expect(told == 3)
        for desk in desks { await desk.answerBegin(HouseholdTodayReply(messages: [], ending: .finished(again: false))) }
        for _ in 0 ..< 400 where a.caughtUp.isEmpty {
            await home.pass(5)
            await letThingsHappen()
        }
        #expect(a.caughtUp.count == 1 && a.radio?.failedTalks.isEmpty == true && told == 4)
    }

    @Test func onesOwnOtherDeviceAndAStopAreNoTrouble() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, _) = try pair(home, isOwn: true)
        await meet([a, b])
        #expect(await comesTrue { self.isTalking(a) })
        await home.pass(21)
        #expect(a.radio?.failures[b.keys.signing] == 1 && a.radio?.failedTalks.isEmpty == true, "it is counted and not told")
    }

    /// Put away and opened again, the radio says nothing fails before it has tried.
    @Test func startedAgainItCountsAfresh() async throws {
        let home = CatchUpHome()
        defer { home.forget() }
        let (a, b, _) = try pair(home)
        await meet([a, b])
        #expect(await comesTrue { self.isTalking(a) })
        await home.pass(21)
        #expect(a.radio?.failedTalks == [b.keys.signing: 1])
        #expect(await comesTrue { await home.pass(5); return self.isTalking(a) })
        a.radio?.stop()
        #expect(a.radio?.failures.isEmpty == true, "neither those before, nor the talk that stopping ended")
        a.radio?.start()
        #expect(await comesTrue { a.radio?.meetings.isEmpty == false })
        #expect(a.radio?.failedTalks.isEmpty == true)
    }
}
