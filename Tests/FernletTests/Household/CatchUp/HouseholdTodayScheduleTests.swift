// HouseholdTodayScheduleTests.swift
// Which device to dial, and when (household step 3a), on a clock the test holds.

import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdTodayScheduleTests {
    private let low = Data(repeating: 1, count: 32)
    private let me = Data(repeating: 5, count: 32)
    private let high = Data(repeating: 9, count: 32)

    private func key(_ number: Int) -> Data { Data([UInt8(100 + number)]) + Data(count: 31) }

    @Test func theLowerKeyDialsAtOnceAndTheOtherAfterTenSeconds() {
        var schedule = HouseholdTodaySchedule(me: me)
        schedule.sighted(high, epoch: 1, now: 100)
        schedule.sighted(low, epoch: 1, now: 100)
        schedule.sighted(me, epoch: 1, now: 100)
        #expect(schedule.near == [low, high] && schedule.nextDue == 100)
        #expect(schedule.takeDue(now: 100) == [high])
        #expect(schedule.takeDue(now: 109) == [] && schedule.nextDue == 110)
        // Seeing it again puts nothing off.
        schedule.sighted(low, epoch: 1, now: 108)
        #expect(schedule.takeDue(now: 110) == [low])
    }

    @Test func aDeviceMetInThisEpochIsLeftAloneUntilTheNext() {
        var schedule = HouseholdTodaySchedule(me: me)
        schedule.sighted(high, epoch: 1, now: 0)
        #expect(schedule.takeDue(now: 0) == [high])
        schedule.finished(high, epoch: 1, again: false, now: 4)
        schedule.sighted(high, epoch: 1, now: 5)
        #expect(schedule.nextDue == nil && schedule.takeDue(now: 800) == [])
        schedule.sighted(high, epoch: 2, now: 900)
        #expect(schedule.takeDue(now: 900) == [high])
        // The one who was dialled remembers it too.
        var other = HouseholdTodaySchedule(me: high)
        other.sighted(me, epoch: 1, now: 0)
        #expect(other.answered(me, now: 1) && !other.answered(me, now: 2))
        other.finished(me, epoch: 1, again: false, now: 4)
        #expect(other.takeDue(now: 600) == [])
    }

    @Test func ownChangesGoSoonAndBroughtOnesAfterARandomWait() {
        var schedule = HouseholdTodaySchedule(me: me)
        for device in [high, key(1), key(2)] {
            schedule.sighted(device, epoch: 1, now: 0)
            _ = schedule.answered(device, now: 0)
            schedule.finished(device, epoch: 1, again: false, now: 0)
        }
        schedule.changedHere(now: 100)
        #expect(schedule.nextDue == 103 && schedule.takeDue(now: 102) == [])
        #expect(schedule.takeDue(now: 103).count == HouseholdTodaySchedule.maxConnections)
        var waits: Set<Int> = []
        for seed in 0 ..< 40 {
            var brought = HouseholdTodaySchedule(me: me)
            for device in [high, low] {
                brought.sighted(device, epoch: 1, now: 0)
                _ = brought.answered(device, now: 0)
                brought.finished(device, epoch: 1, again: false, now: 0)
            }
            var random = HouseholdUnitSeededGenerator(seed: UInt64(seed))
            brought.changed(by: high, now: 100, using: &random)
            let due = brought.nextDue ?? 0
            #expect(due >= 105 && due <= 130)
            waits.insert(Int(due))
            #expect(brought.takeDue(now: 130) == [low], "never back to the phone it came from")
        }
        #expect(waits.count > 5, "a room does not answer all at once")
    }

    @Test func thirtySecondsBetweenTwoAndDoublingAfterFailures() {
        var schedule = HouseholdTodaySchedule(me: me)
        schedule.sighted(high, epoch: 1, now: 0)
        #expect(schedule.takeDue(now: 0) == [high])
        schedule.finished(high, epoch: 1, again: false, now: 10)
        schedule.changedHere(now: 11)
        #expect(schedule.nextDue == 40)
        var now: TimeInterval = 40
        for gap in [30.0, 60, 120, 240, 300, 300, 300] {
            #expect(schedule.takeDue(now: now) == [high])
            schedule.failed(high, now: now)
            #expect(schedule.nextDue == now + gap)
            schedule.changedHere(now: now)
            #expect(schedule.nextDue == now + gap, "nothing goes sooner than the wait")
            now += gap
        }
        #expect(schedule.takeDue(now: now) == [high])
        schedule.finished(high, epoch: 1, again: false, now: now)
        schedule.changedHere(now: now + 60)
        _ = schedule.takeDue(now: now + 63)
        schedule.failed(high, now: now + 63)
        #expect(schedule.nextDue == now + 93, "a catch-up that went well starts the count anew")
    }

    @Test func whatDidNotFitFollowsAfterFiveSeconds() {
        var schedule = HouseholdTodaySchedule(me: me)
        schedule.sighted(high, epoch: 1, now: 0)
        _ = schedule.takeDue(now: 0)
        schedule.finished(high, epoch: 1, again: true, now: 10)
        #expect(schedule.nextDue == 15)
        // One that says so every time is soon treated like any other.
        var now: TimeInterval = 15
        for _ in 0 ..< 20 {
            _ = schedule.takeDue(now: now)
            schedule.finished(high, epoch: 1, again: true, now: now)
            now = schedule.nextDue ?? now
        }
        #expect(now >= 15 + 15 * HouseholdTodaySchedule.gap)
    }

    @Test func aChangeDuringACatchUpFollowsIt() {
        var schedule = HouseholdTodaySchedule(me: me)
        schedule.sighted(high, epoch: 1, now: 0)
        _ = schedule.takeDue(now: 0)
        schedule.changedHere(now: 2)
        #expect(schedule.nextDue == nil)
        schedule.finished(high, epoch: 1, again: false, now: 5)
        #expect(schedule.nextDue == 35)
    }

    @Test func twoAtATimeAndAStuckOneHoldsUpNobody() {
        var schedule = HouseholdTodaySchedule(me: me)
        for index in 0 ..< 23 { schedule.sighted(key(index), epoch: 1, now: 0) }
        let stuck = schedule.takeDue(now: 0)
        #expect(stuck.count == 2 && schedule.takeDue(now: 0) == [] && schedule.nextDue == nil)
        schedule.finished(stuck[1], epoch: 1, again: false, now: 5)
        var met: Set<Data> = [stuck[1]]
        for round in 1 ... 21 {
            let next = schedule.takeDue(now: TimeInterval(5 * round))
            #expect(next.count == 1)
            for device in next {
                schedule.finished(device, epoch: 1, again: false, now: TimeInterval(5 * round + 5))
                met.insert(device)
            }
        }
        #expect(met.count == 22, "everyone but the stuck one was met")
    }

    @Test func aDeviceThatIsGoneIsNotDialledAndWhatIsRememberedIsBounded() {
        var schedule = HouseholdTodaySchedule(me: me)
        schedule.sighted(high, epoch: 1, now: 0)
        schedule.lost(high)
        schedule.changedHere(now: 1)
        #expect(schedule.nextDue == nil && schedule.takeDue(now: 100) == [] && schedule.near == [])
        for index in 0 ..< 500 {
            let device = Data([UInt8(index >> 8), UInt8(index & 255), 200])
            schedule.sighted(device, epoch: 1, now: TimeInterval(index))
            if index % 2 == 0 { schedule.lost(device) }
        }
        #expect(schedule.near.count <= HouseholdTodaySchedule.maxDevices)
        // Word of a device that was never seen changes nothing.
        schedule.finished(key(7), epoch: 1, again: true, now: 0)
        schedule.failed(key(7), now: 0)
        #expect(!schedule.near.contains(key(7)))
    }
}
