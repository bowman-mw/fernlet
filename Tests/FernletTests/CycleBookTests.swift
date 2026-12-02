import Foundation
import Testing
import PrivateHealthStore
@testable import Fernlet

/// The Cycle book's page maths and what a page shows (owner, 2026-12-02): a page per month numbered from this
/// month, forward stopping at this month; which pieces each page carries under every setting that hid or
/// showed one before the book; and the two lists of logged days.
struct CycleBookTests {
    private static let calendar = PeriodTestSupport.gmtCalendar()

    /// Noon on the given day, so the day is the same day in every time zone a test machine may be in.
    private static func noon(_ year: Int, _ month: Int, _ day: Int) -> Date {
        PeriodTestSupport.date(year, month, day, calendar: calendar).addingTimeInterval(12 * 3_600)
    }

    private static func month(_ offset: Int, from now: Date) -> CycleBookMonth {
        CycleBookMonth(offset: offset, now: now, calendar: calendar)
    }

    /// This month's page with both halves on, nothing logged, nothing answered: the starting point each
    /// conditions test changes one thing on.
    private static var fresh: CycleBookConditions {
        CycleBookConditions(
            isThisMonth: true, showsPeriod: true, showsIntimacy: true, hidesPredictions: false,
            hasPrediction: false, periodAwareScoring: false, primerSeen: false, trendCount: 0,
            unopenableNotes: 0, notesDismissed: false, monthEventCount: 0
        )
    }

    // MARK: The month a page is

    /// Page 0 is the month holding today, from its first moment; each page back is one month earlier,
    /// across a year's end too.
    @Test func aPageIsAMonthCountedBackFromThisOne() {
        let now = Self.noon(2026, 12, 2)
        #expect(Self.month(0, from: now).date == PeriodTestSupport.date(2026, 12, 1, calendar: Self.calendar))
        #expect(Self.month(-1, from: now).date == PeriodTestSupport.date(2026, 11, 1, calendar: Self.calendar))
        #expect(Self.month(-12, from: now).date == PeriodTestSupport.date(2025, 12, 1, calendar: Self.calendar))
        let january = Self.noon(2026, 1, 31)
        #expect(Self.month(-1, from: january).date == PeriodTestSupport.date(2025, 12, 1, calendar: Self.calendar))
        #expect(Self.month(-2, from: january).date == PeriodTestSupport.date(2025, 11, 1, calendar: Self.calendar))
    }

    /// Only page 0 is this month, and there is no page after it: a number past either end is brought back in.
    @Test func thereIsNoPageAfterThisMonth() {
        let now = Self.noon(2026, 12, 2)
        #expect(Self.month(0, from: now).isThisMonth)
        #expect(!Self.month(-1, from: now).isThisMonth)
        #expect(Self.month(3, from: now) == Self.month(0, from: now))
        #expect(Self.month(3, from: now).offset == 0)
        #expect(Self.month(.min, from: now).offset == CycleBookMonth.earliestOffset)
    }

    /// A turn moves one page; forward stops at this month and back stops at the earliest page.
    @Test func aTurnMovesOnePageAndStopsAtTheEnds() {
        #expect(CycleBookMonth.offset(0, turnedBy: -1) == -1)
        #expect(CycleBookMonth.offset(-3, turnedBy: 1) == -2)
        #expect(CycleBookMonth.offset(-1, turnedBy: 1) == 0)
        #expect(CycleBookMonth.offset(0, turnedBy: 1) == 0)
        #expect(CycleBookMonth.offset(-3, turnedBy: 0) == -3)
        // A step is one page, whatever number arrives.
        #expect(CycleBookMonth.offset(-3, turnedBy: 5) == -2)
        #expect(CycleBookMonth.offset(-3, turnedBy: -5) == -4)
        #expect(CycleBookMonth.offset(CycleBookMonth.earliestOffset, turnedBy: -1) == CycleBookMonth.earliestOffset)
    }

    // MARK: What a page shows

    /// Nothing logged, both halves on: both legends, the "log 3 cycles" line, the one-time note and "Recent
    /// events" (with its empty line). No forecast, no averages, no trends.
    @Test func nothingLoggedShowsTheHintAndTheOneTimeNote() {
        #expect(Self.fresh.parts == [.flowLegend, .intimacyLegend, .predictionHint, .primer, .recentEvents])
    }

    /// Plenty logged: the forecast and the averages come with a prediction and replace the hint; the trends
    /// need period-aware scoring AND something to report; the note is gone once answered.
    @Test func plentyLoggedShowsTheForecastTheTrendsAndTheAverages() {
        var page = Self.fresh
        page.hasPrediction = true
        page.primerSeen = true
        #expect(page.parts == [.flowLegend, .intimacyLegend, .forecast, .averages, .recentEvents])
        page.trendCount = 2
        #expect(!page.parts.contains(.phaseTrends))
        page.periodAwareScoring = true
        #expect(page.parts == [.flowLegend, .intimacyLegend, .forecast, .averages, .phaseTrends, .recentEvents])
        page.trendCount = 0
        #expect(!page.parts.contains(.phaseTrends))
    }

    /// Period hidden, intimacy on: the heart-only legend and nothing of the period half, whatever the period
    /// store still holds. (The title and the privacy line are the view's; the Log control logs intimacy.)
    @Test func periodHiddenLeavesOnlyTheHeartLegend() {
        var page = Self.fresh
        page.showsPeriod = false
        page.hasPrediction = true
        page.periodAwareScoring = true
        page.trendCount = 3
        page.unopenableNotes = 2
        page.monthEventCount = 4
        #expect(page.parts == [.intimacyLegend])
        page.isThisMonth = false
        #expect(page.parts == [.intimacyLegend])
    }

    /// Intimacy hidden, period on: everything of the period half, no heart in the legend.
    @Test func intimacyHiddenDropsOnlyTheHeartLegend() {
        var page = Self.fresh
        page.showsIntimacy = false
        #expect(page.parts == [.flowLegend, .predictionHint, .primer, .recentEvents])
    }

    /// "Hide predictions" takes the forecast, the averages, the hint and the trends; the one-time note, the
    /// earlier-notes note and "Recent events" stay.
    @Test func hidePredictionsTakesTheForecastTheHintAndTheTrends() {
        var page = Self.fresh
        page.hidesPredictions = true
        page.unopenableNotes = 1
        #expect(page.parts == [.flowLegend, .intimacyLegend, .earlierNotes, .primer, .recentEvents])
        page.hasPrediction = true
        page.periodAwareScoring = true
        page.trendCount = 2
        #expect(page.parts == [.flowLegend, .intimacyLegend, .earlierNotes, .primer, .recentEvents])
    }

    /// The earlier-notes note shows while there are notes to name, until "Not now" hides it for the visit.
    @Test func theEarlierNotesNoteShowsUntilNotNow() {
        var page = Self.fresh
        #expect(!page.parts.contains(.earlierNotes))
        page.unopenableNotes = 3
        #expect(page.parts.contains(.earlierNotes))
        page.notesDismissed = true
        #expect(!page.parts.contains(.earlierNotes))
    }

    /// A past month: the grid's legends and, when that month has something logged, its list. No forecast,
    /// tip, note, trends, recent events or averages, whatever this month's page would show.
    @Test func aPastMonthShowsOnlyWhatWasLoggedThen() {
        var page = Self.fresh
        page.isThisMonth = false
        page.hasPrediction = true
        page.periodAwareScoring = true
        page.trendCount = 2
        page.unopenableNotes = 1
        #expect(page.parts == [.flowLegend, .intimacyLegend])
        page.monthEventCount = 5
        #expect(page.parts == [.flowLegend, .intimacyLegend, .monthEvents])
    }

    // MARK: The lists

    /// "Recent events": the newest days with something logged, newest first, at most ten; a day with nothing
    /// logged is skipped.
    @Test func recentEventsAreTheNewestTenLoggedDays() {
        // Oldest first, as the store publishes them: 14 logged days with a blank day after every one.
        let entries = (1...14).flatMap { day -> [CycleDayEntry] in
            [PeriodTestSupport.entry(on: Self.noon(2026, 10, day * 2 - 1), flow: .light),
             PeriodTestSupport.entry(on: Self.noon(2026, 10, day * 2), flow: nil)]
        }
        let recent = CycleBookEvents.recent(entries)
        #expect(recent.count == CycleBookEvents.recentLimit)
        #expect(recent.first?.date == Self.noon(2026, 10, 27))
        #expect(recent.last?.date == Self.noon(2026, 10, 9))
        let allLogged = recent.allSatisfy { $0.hasObservedEvent }
        #expect(allLogged)
        #expect(CycleBookEvents.recent([]).isEmpty)
    }

    /// "Logged in November": that month's logged days only, newest first; another month's days and blank
    /// days are left out, and a month with nothing logged has no list.
    @Test func aMonthsListIsItsOwnLoggedDaysNewestFirst() {
        let entries = [
            PeriodTestSupport.entry(on: Self.noon(2026, 10, 31), flow: .heavy),
            PeriodTestSupport.entry(on: Self.noon(2026, 11, 14), flow: .light),
            PeriodTestSupport.entry(on: Self.noon(2026, 11, 15), flow: nil),
            PeriodTestSupport.entry(on: Self.noon(2026, 11, 16), flow: .heavy, symptoms: [.cramps, .fatigue]),
            PeriodTestSupport.entry(on: Self.noon(2026, 11, 30), flow: .medium),
            PeriodTestSupport.entry(on: Self.noon(2026, 12, 1), flow: .light)
        ]
        let november = Self.month(-1, from: Self.noon(2026, 12, 2))
        let logged = CycleBookEvents.logged(in: november.date, entries: entries, calendar: Self.calendar)
        #expect(logged.map(\.date) == [Self.noon(2026, 11, 30), Self.noon(2026, 11, 16), Self.noon(2026, 11, 14)])

        let september = Self.month(-3, from: Self.noon(2026, 12, 2))
        #expect(CycleBookEvents.logged(in: september.date, entries: entries, calendar: Self.calendar).isEmpty)
        #expect(CycleBookEvents.logged(in: november.date, entries: [], calendar: Self.calendar).isEmpty)
    }
}
