// HouseholdUnitStampTests.swift
// The stamp every row carries and the hybrid clock that hands stamps out (plan section 2: "A stamp
// is a hybrid clock (time, counter, random tie-break) ... a row stamped more than 24 hours ahead is
// held and not applied until its time comes").

import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitStampTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func timeOrdersFirstThenTheCounterThenTheTieBreak() {
        let base = HouseholdStamp(milliseconds: 100, counter: 5, tieBreak: 50)
        #expect(HouseholdStamp(milliseconds: 99, counter: .max, tieBreak: .max) < base)
        #expect(base < HouseholdStamp(milliseconds: 101, counter: 0, tieBreak: 0))
        #expect(HouseholdStamp(milliseconds: 100, counter: 4, tieBreak: .max) < base)
        #expect(base < HouseholdStamp(milliseconds: 100, counter: 6, tieBreak: 0))
        #expect(HouseholdStamp(milliseconds: 100, counter: 5, tieBreak: 49) < base)
        #expect(base < HouseholdStamp(milliseconds: 100, counter: 5, tieBreak: 51))
        #expect(!(base < base))
        #expect(base == HouseholdStamp(milliseconds: 100, counter: 5, tieBreak: 50))
    }

    @Test func aStampIsTwentyBytesAndRoundTrips() throws {
        let stamp = HouseholdStamp(milliseconds: 0x0102_0304_0506_0708, counter: 0x090a_0b0c, tieBreak: 0x0d0e_0f10_1112_1314)
        var writer = HouseholdByteWriter()
        stamp.write(to: &writer)
        #expect(writer.bytes.count == HouseholdStamp.byteCount)
        #expect(HouseholdUnitBytes.hex(writer.bytes) == "0102030405060708090a0b0c0d0e0f1011121314")
        var reader = HouseholdByteReader(writer.bytes)
        #expect(try HouseholdStamp.read(from: &reader) == stamp)
        try reader.finish()
        var short = HouseholdByteReader(writer.bytes.dropLast())
        #expect(throws: HouseholdDecodingError.truncated) { try HouseholdStamp.read(from: &short) }
    }

    @Test func tickFollowsTheWallClockWhenItMovesForward() {
        var clock = HouseholdClock()
        let first = clock.tick(now: now)
        #expect(first.milliseconds == 1_800_000_000_000)
        #expect(first.counter == 0)
        let second = clock.tick(now: now.addingTimeInterval(0.25))
        #expect(second.milliseconds == 1_800_000_000_250)
        #expect(second.counter == 0)
        #expect(first < second)
        #expect(clock.latest == second)
    }

    @Test func tickIsStrictlyIncreasingWhenTheWallClockStandsStill() {
        var clock = HouseholdClock()
        var last = clock.tick(now: now)
        for step in 1 ... 2_000 {
            let next = clock.tick(now: now)
            #expect(last < next)
            #expect(next.milliseconds == last.milliseconds)
            #expect(next.counter == UInt32(step))
            last = next
        }
    }

    @Test func tickIsStrictlyIncreasingWhenTheWallClockGoesBackwards() {
        var clock = HouseholdClock()
        var last = clock.tick(now: now)
        let earlier: [TimeInterval] = [-0.001, -1, -3_600, -86_400 * 400, -1_800_000_000, -1_900_000_000]
        for offset in earlier {
            let next = clock.tick(now: now.addingTimeInterval(offset))
            #expect(last < next)
            // The time is never taken below the last stamp's.
            #expect(next.milliseconds >= last.milliseconds)
            last = next
        }
        // Once the wall clock passes the floor again the stamp follows it.
        let ahead = clock.tick(now: now.addingTimeInterval(5))
        #expect(last < ahead)
        #expect(ahead.milliseconds == 1_800_000_005_000)
        #expect(ahead.counter == 0)
    }

    @Test func aFullCounterRollsIntoTheNextMillisecond() {
        var clock = HouseholdClock(latest: HouseholdStamp(milliseconds: 1_800_000_000_000, counter: .max, tieBreak: .max))
        let before = clock.latest
        let next = clock.tick(now: now)
        #expect(before < next)
        #expect(next.milliseconds == 1_800_000_000_001)
        #expect(next.counter == 0)
    }

    @Test func observeRaisesTheFloorAndNeverLowersIt() {
        var clock = HouseholdClock()
        let seen = HouseholdStamp(milliseconds: 1_800_003_600_000, counter: 9, tieBreak: .max)
        clock.observe(seen)
        #expect(clock.latest == seen)
        let next = clock.tick(now: now)
        #expect(seen < next)
        #expect(next.milliseconds == seen.milliseconds)
        #expect(next.counter == 10)

        clock.observe(HouseholdStamp(milliseconds: 5, counter: 0, tieBreak: 0))
        #expect(clock.latest == next)
        clock.observe(next)
        #expect(clock.latest == next)
    }

    @Test func observeOrdersByTheWholeStampNotOnlyTheTime() {
        var clock = HouseholdClock(latest: HouseholdStamp(milliseconds: 10, counter: 3, tieBreak: 100))
        clock.observe(HouseholdStamp(milliseconds: 10, counter: 3, tieBreak: 101))
        #expect(clock.latest.tieBreak == 101)
        clock.observe(HouseholdStamp(milliseconds: 10, counter: 2, tieBreak: .max))
        #expect(clock.latest.counter == 3)
    }

    @Test func aStampExactlyTwentyFourHoursAheadIsNotHeld() {
        let ahead = UInt64(1_800_000_000 + 86_400) * 1_000
        #expect(!HouseholdStamp(milliseconds: ahead, counter: 0, tieBreak: 0).isHeld(at: now))
        #expect(!HouseholdStamp(milliseconds: ahead, counter: .max, tieBreak: .max).isHeld(at: now))
        #expect(!HouseholdStamp(milliseconds: ahead - 1, counter: 0, tieBreak: 0).isHeld(at: now))
    }

    @Test func aStampJustPastTwentyFourHoursAheadIsHeld() {
        let ahead = UInt64(1_800_000_000 + 86_400) * 1_000
        #expect(HouseholdStamp(milliseconds: ahead + 1, counter: 0, tieBreak: 0).isHeld(at: now))
        #expect(HouseholdStamp(milliseconds: ahead + 86_400_000, counter: 0, tieBreak: 0).isHeld(at: now))
        // It stops being held once its time comes.
        #expect(!HouseholdStamp(milliseconds: ahead + 1, counter: 0, tieBreak: 0).isHeld(at: now.addingTimeInterval(0.001)))
    }

    @Test func aStampFromThePastIsNeverHeld() {
        #expect(!HouseholdStamp(milliseconds: 0, counter: 0, tieBreak: 0).isHeld(at: now))
        #expect(!HouseholdStamp(milliseconds: 1_800_000_000_000, counter: 0, tieBreak: 0).isHeld(at: now))
    }

    @Test func aLaterDayFlagBeatsAnEarlierOneWhateverTheFlag() {
        #expect(HouseholdStamp.dayFlag(day: 20_000, flag: true) < HouseholdStamp.dayFlag(day: 20_001, flag: false))
        #expect(HouseholdStamp.dayFlag(day: 20_000, flag: false) < HouseholdStamp.dayFlag(day: 20_001, flag: true))
        #expect(HouseholdStamp.dayFlag(day: 0, flag: true) < HouseholdStamp.dayFlag(day: .max, flag: false))
    }

    @Test func onOneDayTrueBeatsFalse() {
        let off = HouseholdStamp.dayFlag(day: 20_000, flag: false)
        let on = HouseholdStamp.dayFlag(day: 20_000, flag: true)
        #expect(off < on)
        #expect(on == HouseholdStamp.dayFlag(day: 20_000, flag: true))
    }

    @Test func aDayFlagStampCarriesTheDayTheFlagAndNothingFiner() {
        let stamp = HouseholdStamp.dayFlag(day: 20_833, flag: true)
        #expect(stamp.milliseconds == 20_833 * 86_400_000)
        #expect(stamp.counter == 1)
        #expect(stamp.tieBreak == 0)
        #expect(stamp.dayNumber == 20_833)
        #expect(stamp.isDayFlag)
        #expect(HouseholdStamp.dayFlag(day: 20_833, flag: false).isDayFlag)
        #expect(HouseholdStamp.dayFlag(day: .max, flag: true).isDayFlag)
        #expect(HouseholdStamp.dayFlag(day: .max, flag: true).dayNumber == .max)
    }

    @Test func isDayFlagRejectsAnythingADayFlagCouldNotBe() {
        let day: UInt64 = 20_833 * 86_400_000
        #expect(!HouseholdStamp(milliseconds: day + 1, counter: 0, tieBreak: 0).isDayFlag)
        #expect(!HouseholdStamp(milliseconds: day - 1, counter: 1, tieBreak: 0).isDayFlag)
        #expect(!HouseholdStamp(milliseconds: day, counter: 2, tieBreak: 0).isDayFlag)
        #expect(!HouseholdStamp(milliseconds: day, counter: .max, tieBreak: 0).isDayFlag)
        #expect(!HouseholdStamp(milliseconds: day, counter: 1, tieBreak: 1).isDayFlag)
        #expect(!HouseholdStamp(milliseconds: day, counter: 0, tieBreak: .max).isDayFlag)
    }

    @Test func aClockStampIsNotADayFlag() {
        var clock = HouseholdClock()
        // A clock stamp has a random tie-break; one that is 0 at midnight exactly is 1 in 2^64.
        let stamp = clock.tick(now: now.addingTimeInterval(0.123))
        #expect(!stamp.isDayFlag)
    }
}
