import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import Fernlet

/// The Journal book (owner, 2026-12-02): one page per day, numbered by its distance from today. Pins the page
/// maths (the arrows turn exactly one day, blank days included; forward stops at today), the keys the book
/// reads (a week that may span two months, never more than two weeks and a month), the week strip's cells
/// (the month calendar's own rules), and what a page lists (today newest first, the two honest lines for an
/// entry with no words, the one line an empty day shows).
@MainActor
struct JournalBookTests {
    /// Tuesday, December 1, 2026: the day the approved drawing calls today.
    private static let today = "2026-12-01"

    /// A Gregorian calendar in the device's time zone (the zone day keys are cut in) with the week starting
    /// on `firstWeekday` (1 is Sunday).
    private static func calendar(firstWeekday: Int = 1) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    /// A day holding one journal entry with `tag`.
    private static func day(_ key: String, tag: FeelingTag) -> FernletDay {
        var day = FernletDay(date: key)
        day.journals = [JournalEntry(text: "", tag: tag, isQuickMood: true)]
        return day
    }

    // MARK: - Page numbers

    @Test func forwardStopsAtTodayAndBackKeepsGoing() {
        #expect(JournalBookDays.stepped(from: 0, by: 1) == 0)
        #expect(JournalBookDays.stepped(from: -1, by: 1) == 0)
        #expect(JournalBookDays.stepped(from: 0, by: -1) == -1)
        #expect(JournalBookDays.stepped(from: -3_650, by: -1) == -3_651)
        #expect(JournalBookDays.clamped(5) == 0)
        #expect(JournalBookDays.clamped(Int.min) == JournalBookDays.earliestOffset)
        #expect(JournalBookDays.stepped(from: Int.min, by: Int.min) == JournalBookDays.earliestOffset)
        #expect(JournalBookDays.stepped(from: Int.max, by: Int.max) == 0)
    }

    @Test func eachPageIsExactlyOneDayFromTheNext() {
        let calendar = Self.calendar()
        #expect(JournalBookDays.key(at: 0, todayKey: Self.today, calendar: calendar) == "2026-12-01")
        #expect(JournalBookDays.key(at: -1, todayKey: Self.today, calendar: calendar) == "2026-11-30")
        #expect(JournalBookDays.key(at: -3, todayKey: Self.today, calendar: calendar) == "2026-11-28")
        #expect(JournalBookDays.key(at: -335, todayKey: Self.today, calendar: calendar) == "2025-12-31")
        // A page number past today is today's page.
        #expect(JournalBookDays.key(at: 4, todayKey: Self.today, calendar: calendar) == "2026-12-01")
    }

    /// A day key's place in the run of days, counted in UTC so no clock change touches it.
    private static func ordinal(_ key: String) throws -> Int {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        try #require(parts.count == 3)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        let date = try #require(utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])))
        return Int((date.timeIntervalSince1970 / 86_400).rounded())
    }

    /// Two years of pages, which crosses every clock change the device's zone has: each key is the day
    /// before the last, and reads back to its own page number.
    @Test func pagesAndDayKeysAgreeAcrossClockChanges() throws {
        let calendar = Self.calendar()
        var previous = try Self.ordinal(Self.today)
        for offset in stride(from: -1, through: -730, by: -1) {
            let key = JournalBookDays.key(at: offset, todayKey: Self.today, calendar: calendar)
            let day = try Self.ordinal(key)
            #expect(day == previous - 1, "page \(offset) (\(key)) skips or repeats a day")
            #expect(JournalBookDays.offset(ofKey: key, todayKey: Self.today) == offset)
            previous = day
        }
    }

    @Test func aDayKeyReadsBackToItsPage() {
        #expect(JournalBookDays.offset(ofKey: "2026-12-01", todayKey: Self.today) == 0)
        #expect(JournalBookDays.offset(ofKey: "2026-11-28", todayKey: Self.today) == -3)
        #expect(JournalBookDays.offset(ofKey: "2026-12-04", todayKey: Self.today) == 0, "a future day is today's page")
        #expect(JournalBookDays.offset(ofKey: "not a day", todayKey: Self.today) == nil)
        #expect(JournalBookDays.offset(ofKey: "2026-11-28", todayKey: "") == nil)
    }

    // MARK: - What the book reads

    @Test func theWeekFollowsTheCalendarsFirstWeekdayAndMaySpanTwoMonths() {
        let sunday = Self.calendar(firstWeekday: 1)
        let shown = JournalBookDays.date(at: 0, todayKey: Self.today, calendar: sunday)
        #expect(JournalBookDays.weekKeys(holding: shown, calendar: sunday) == [
            "2026-11-29", "2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05"
        ])
        let monday = Self.calendar(firstWeekday: 2)
        #expect(JournalBookDays.weekKeys(holding: shown, calendar: monday) == [
            "2026-11-30", "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06"
        ])
    }

    @Test func theBookReadsAWeekATurnsTwoWeeksAndTheOpenMonthOnly() {
        let calendar = Self.calendar()
        let still = JournalBookDays.wantedKeys(shown: 0, left: nil, month: nil, todayKey: Self.today, calendar: calendar)
        #expect(still.count == 7)
        #expect(still.contains("2026-11-29") && still.contains("2026-12-05"))

        let sameWeek = JournalBookDays.wantedKeys(shown: -1, left: 0, month: nil, todayKey: Self.today, calendar: calendar)
        #expect(sameWeek == still)

        let turning = JournalBookDays.wantedKeys(shown: -3, left: 0, month: nil, todayKey: Self.today, calendar: calendar)
        #expect(turning.count == 14)
        #expect(turning.contains("2026-11-22") && turning.contains("2026-12-05"))

        let november = JournalBookDays.date(at: -3, todayKey: Self.today, calendar: calendar)
        let withMonth = JournalBookDays.wantedKeys(shown: -3, left: nil, month: november, todayKey: Self.today, calendar: calendar)
        #expect(withMonth.count == 30, "November's 30 days hold the shown week's seven")
        let widest = JournalBookDays.wantedKeys(shown: -3, left: -60, month: JournalBookDays.date(at: 0, todayKey: Self.today, calendar: calendar),
                                                todayKey: Self.today, calendar: calendar)
        #expect(widest.count == 45, "two weeks and a month, none shared")
        #expect(JournalBookDays.monthKeys(holding: november, calendar: calendar).first == "2026-11-01")
        #expect(JournalBookDays.monthKeys(holding: november, calendar: calendar).last == "2026-11-30")
    }

    @Test func onlyThePastDaysOnShowHaveTheirWordsRead() {
        let calendar = Self.calendar()
        #expect(JournalBookDays.entryKeys(shown: 0, left: nil, todayKey: Self.today, calendar: calendar).isEmpty,
                "today's entries are read live from the store")
        #expect(JournalBookDays.entryKeys(shown: -3, left: nil, todayKey: Self.today, calendar: calendar) == ["2026-11-28"])
        #expect(JournalBookDays.entryKeys(shown: -3, left: 0, todayKey: Self.today, calendar: calendar) == ["2026-11-28"])
        #expect(JournalBookDays.entryKeys(shown: 0, left: -3, todayKey: Self.today, calendar: calendar) == ["2026-11-28"])
        #expect(JournalBookDays.entryKeys(shown: -4, left: -3, todayKey: Self.today, calendar: calendar)
            == ["2026-11-27", "2026-11-28"])
    }

    // MARK: - The week strip

    @Test func theWeekStripIsTheMonthCalendarsCells() throws {
        let calendar = Self.calendar()
        let days = [
            "2026-11-29": Self.day("2026-11-29", tag: .good),
            "2026-11-30": Self.day("2026-11-30", tag: .neutral),
            "2026-12-01": Self.day("2026-12-01", tag: .bright)
        ]
        let shown = JournalBookDays.date(at: 0, todayKey: Self.today, calendar: calendar)
        let week = JournalBookWeek(shownDate: shown, days: days, todayKey: Self.today, calendar: calendar)

        #expect(week.cells.map(\.day) == [29, 30, 1, 2, 3, 4, 5])
        #expect(week.cells.compactMap(\.dateKey) == JournalBookDays.weekKeys(holding: shown, calendar: calendar))
        #expect(week.symbols.count == 7)
        #expect(week.symbols == MonthGridModel(date: shown, todayKey: Self.today, calendar: calendar).weekdaySymbols)
        #expect(week.cells[0].tag == .good)
        #expect(week.cells[1].tag == .neutral)
        // Today is outlined and never tinted, as in the month.
        #expect(week.cells[2].isToday)
        #expect(week.cells[2].tag == nil)
        #expect(week.cells[2].hasData)
        #expect(week.cells[3...].allSatisfy { $0.isFuture && $0.tag == nil })
        #expect(week.cells[..<3].allSatisfy { !$0.isFuture })
        // The page shown is today, which is already outlined: nothing else is marked.
        #expect(week.cells.allSatisfy { !week.marksAsShown($0) })

        // Each cell is the very cell the month calendar builds for that day.
        let december = JournalMonthModel(date: shown, allDays: days, todayKey: Self.today, calendar: calendar)
        let monthCell = try #require(december.cells.first { $0.dateKey == "2026-12-02" })
        #expect(week.cells[3].weekdayName == monthCell.weekdayName)
        #expect(week.cells[3].isFuture == monthCell.isFuture)
    }

    @Test func aPastPageMarksItsOwnDayAndNoOther() {
        let calendar = Self.calendar()
        let days = ["2026-11-28": Self.day("2026-11-28", tag: .good), "2026-11-26": Self.day("2026-11-26", tag: .tired)]
        let shown = JournalBookDays.date(at: -3, todayKey: Self.today, calendar: calendar)
        let week = JournalBookWeek(shownDate: shown, days: days, todayKey: Self.today, calendar: calendar)

        #expect(week.shownKey == "2026-11-28")
        #expect(week.cells.map(\.day) == [22, 23, 24, 25, 26, 27, 28])
        #expect(week.cells.filter { week.marksAsShown($0) }.map(\.dateKey) == ["2026-11-28"])
        #expect(week.cells[6].tag == .good, "the shown day keeps its own fill under the mark")
        #expect(week.cells[4].tag == .tired)
        #expect(week.cells.allSatisfy { !$0.isFuture && !$0.isToday })
    }

    @Test func aMondayFirstWeekStartsOnMonday() {
        let calendar = Self.calendar(firstWeekday: 2)
        let shown = JournalBookDays.date(at: 0, todayKey: Self.today, calendar: calendar)
        let week = JournalBookWeek(shownDate: shown, days: [:], todayKey: Self.today, calendar: calendar)
        #expect(week.cells.map(\.day) == [30, 1, 2, 3, 4, 5, 6])
        #expect(week.cells[1].isToday)
        #expect(week.symbols == MonthGridModel(date: shown, todayKey: Self.today, calendar: calendar).weekdaySymbols)
    }

    // MARK: - What a page lists

    @Test func todayListsNewestFirstAndAPastDayAsWritten() {
        let first = JournalEntry(text: "first", tag: .good)
        let second = JournalEntry(text: "second", tag: .bright)
        #expect(JournalBookListing(entries: [first, second], isToday: true) == .entries([second, first]))
        #expect(JournalBookListing(entries: [first, second], isToday: false) == .entries([first, second]))
    }

    @Test func anEmptyDayShowsItsOneLine() {
        #expect(JournalBookListing(entries: [], isToday: true) == .invitation)
        #expect(JournalBookListing(entries: [], isToday: false) == .nothing)
    }

    @Test func anEntryWithNoWordsIsNeverCalledACheckInUnlessItIsOne() {
        #expect(JournalBookEntryWords(JournalEntry(text: "Slept badly.", tag: .tired)) == .written("Slept badly."))
        #expect(JournalBookEntryWords(JournalEntry(text: "", tag: .good, isQuickMood: true)) == .quickMood)
        // Empty words without the marker: sealed and unavailable right now.
        #expect(JournalBookEntryWords(JournalEntry(text: "", tag: .tired)) == .sealed)
        // A check-in that later gained words reads as written.
        #expect(JournalBookEntryWords(JournalEntry(text: "more", tag: .good, isQuickMood: true)) == .written("more"))
    }
}
