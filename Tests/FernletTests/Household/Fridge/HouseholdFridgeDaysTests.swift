import Foundation
import Testing
@testable import FernletHousehold

/// How old a tub is (household step 4d): calendar days on this device, across midnight and across a change of the clocks, and it
/// leaves at the start of day 5.
@Suite struct HouseholdFridgeDaysTests {
    private static func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }

    private static func at(_ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    private func age(_ cooked: Date, _ now: Date, _ calendar: Calendar) -> Int? { HouseholdFridgeDays.age(of: cooked, now: now, calendar: calendar) }

    @Test func aTubPutAwayTonightIsCookedTodayAndOneDayOldAtMidnight() throws {
        let utc = try Self.calendar("UTC"), cooked = try Self.at(utc, 2027, 1, 15, 23, 59)
        #expect(age(cooked, cooked, utc) == 0)
        #expect(age(cooked, cooked + 59, utc) == 0)
        #expect(age(cooked, cooked + 60, utc) == 1, "midnight")
        #expect(age(cooked, try Self.at(utc, 2027, 1, 19, 23, 59), utc) == 4)
        #expect(age(cooked, try Self.at(utc, 2027, 1, 20, 0), utc) == nil, "the start of day 5")
        #expect(HouseholdFridgeDays.leavesAt(cooked, calendar: utc) == (try Self.at(utc, 2027, 1, 20, 0)))
    }

    /// Clocks go forward on 14 March 2027 in New York, and back on 7 November: the days are still the calendar's.
    @Test func theDaysAreTheCalendarsAcrossAChangeOfTheClocks() throws {
        let york = try Self.calendar("America/New_York")
        let spring = try Self.at(york, 2027, 3, 12, 20)
        #expect(age(spring, try Self.at(york, 2027, 3, 14, 0, 30), york) == 2)
        #expect(age(spring, try Self.at(york, 2027, 3, 14, 23, 59), york) == 2)
        #expect(age(spring, try Self.at(york, 2027, 3, 16, 23, 59), york) == 4)
        #expect(age(spring, try Self.at(york, 2027, 3, 17, 0), york) == nil)
        #expect(HouseholdFridgeDays.leavesAt(spring, calendar: york) == (try Self.at(york, 2027, 3, 17, 0)))
        let autumn = try Self.at(york, 2027, 11, 6, 22)
        #expect(age(autumn, try Self.at(york, 2027, 11, 7, 23, 59), york) == 1)
        #expect(age(autumn, try Self.at(york, 2027, 11, 10, 23, 59), york) == 4)
        #expect(age(autumn, try Self.at(york, 2027, 11, 11, 0), york) == nil)
        #expect(HouseholdFridgeDays.leavesAt(autumn, calendar: york).timeIntervalSince(autumn) == (5 * 24 + 1 - 22) * 3_600)
    }

    /// Dated a little ahead of this device it is "Cooked today"; more than a day ahead, it is nowhere.
    @Test func aTubDatedAheadIsTodayUntilADayAhead() throws {
        let utc = try Self.calendar("UTC"), now = try Self.at(utc, 2027, 1, 15, 22)
        #expect(age(now + 3 * 3_600, now, utc) == 0)
        #expect(age(now + 24 * 3_600, now, utc) == 0)
        #expect(age(now + 24 * 3_600 + 1, now, utc) == nil)
    }

    /// Owner 2026-12-15: a dish's row is kept its 2 days; a tub's words are kept to the start of day 5 and a margin, within a row's 7 days.
    @Test func theLastDayIsFourAndATubsWordsOutliveIt() throws {
        #expect(HouseholdTub.lastDay == 4 && HouseholdTableDish.stays == 48 * 3_600)
        let utc = try Self.calendar("UTC"), cooked = try Self.at(utc, 2027, 1, 15, 0, 1)
        let until = HouseholdTableDesk.tubKeepUntil(cooked, calendar: utc)
        #expect(until == (try Self.at(utc, 2027, 1, 20, 6)))
        #expect(UInt64(until.timeIntervalSince(cooked) * 1_000) < HouseholdTodayBounds.maxKeepMilliseconds)
    }
}
