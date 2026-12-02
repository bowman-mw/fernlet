import Foundation
import PrivateHealthStore

/// One page of the Cycle book (owner, 2026-12-02): a month, numbered from this month.
///
/// The book's page number is the month's offset: 0 is this month, -1 the month before, and so on back. Forward
/// stops at this month, so an offset is never above 0. `date` is the first moment of that month in the layout
/// calendar, which is all the month grid, the HealthKit month read and the titles need.
nonisolated struct CycleBookMonth: Equatable, Sendable {
    /// Months from this month: 0, or negative for an earlier month.
    let offset: Int
    /// The first moment of the month.
    let date: Date

    /// The furthest back the book turns (two thousand years): a bound for the arithmetic, not a limit a
    /// person meets.
    static let earliestOffset = -24_000

    /// The month `offset` months from the one holding `now`. An offset past either end is brought back in.
    init(offset: Int, now: Date = .now, calendar: Calendar = .current) {
        let bounded = Self.bounded(offset)
        let start = calendar.dateInterval(of: .month, for: now)?.start ?? now
        self.offset = bounded
        self.date = calendar.date(byAdding: .month, value: bounded, to: start) ?? start
    }

    /// Whether this is the month holding today: the page with the forecast, the tips and "Recent events".
    var isThisMonth: Bool { offset == 0 }

    /// The month and year in the person's locale ("December 2026"): the header's detail and the bar's middle.
    /// The same format the shared month grid titles a month with.
    var title: String { date.formatted(.dateTime.month(.wide).year()) }

    /// The month's own name ("November"): a past page's title, and the name in "Logged in November".
    var name: String { date.formatted(.dateTime.month(.wide)) }

    /// `offset` kept between the earliest page and this month.
    static func bounded(_ offset: Int) -> Int {
        min(0, max(earliestOffset, offset))
    }

    /// The page reached from `offset` by `step` pages (-1 back, 1 forward), stopping at either end.
    static func offset(_ offset: Int, turnedBy step: Int) -> Int {
        guard step != 0 else { return bounded(offset) }
        return bounded(bounded(offset) + min(1, max(-1, step)))
    }
}

/// A piece of a Cycle page that some setting or fact can hide. The header row, the title, the month grid and
/// the privacy line are on every page and are not listed.
nonisolated enum CycleBookPart: Hashable, Sendable, CaseIterable {
    /// "Likely next period", the dates, the confidence chip and "Cycles tracked", under the title.
    case forecast
    /// The "Some earlier cycle notes can't be opened here" note.
    case earlierNotes
    /// The Light, Medium and Heavy swatches of the legend.
    case flowLegend
    /// The heart and "Intimacy" in the legend.
    case intimacyLegend
    /// "Log at least 3 cycles to see predictions."
    case predictionHint
    /// The one-time "Period-aware care" note.
    case primer
    /// "How your phases tend to go" and its lines.
    case phaseTrends
    /// "Recent events" and its list (or its empty line).
    case recentEvents
    /// "Logged in November" and that month's list.
    case monthEvents
    /// The average cycle length and the variation line.
    case averages
}

/// The settings and facts that decide which pieces a Cycle page shows: the same conditions the page had before
/// it became a book, gathered so the rule is one function and can be tested without a view.
nonisolated struct CycleBookConditions: Equatable, Sendable {
    /// Whether the page is this month's (a past month shows the grid, the legend and what was logged).
    var isThisMonth: Bool
    /// Whether the period half is visible (`FernletStore.isPeriodTrackingVisible`).
    var showsPeriod: Bool
    /// Whether the intimacy half is visible (`FernletStore.isIntimacyTrackingVisible`).
    var showsIntimacy: Bool
    /// Settings' "Hide predictions".
    var hidesPredictions: Bool
    /// Whether the period store has a prediction to show.
    var hasPrediction: Bool
    /// Whether period-aware scoring is on.
    var periodAwareScoring: Bool
    /// Whether the one-time "Period-aware care" note has been answered.
    var primerSeen: Bool
    /// How many phase trends are worth reporting.
    var trendCount: Int
    /// How many earlier cycle notes cannot be opened on this iPhone.
    var unopenableNotes: Int
    /// Whether "Not now" hid the earlier-notes note for this visit.
    var notesDismissed: Bool
    /// How many days of the page's month have something logged (a past month's list).
    var monthEventCount: Int

    /// The pieces the page shows.
    var parts: Set<CycleBookPart> {
        var parts: Set<CycleBookPart> = []
        if showsIntimacy { parts.insert(.intimacyLegend) }
        // The hidden half leaves no trace: with the period half off, only the intimacy legend remains.
        guard showsPeriod else { return parts }
        parts.insert(.flowLegend)
        guard isThisMonth else {
            if monthEventCount > 0 { parts.insert(.monthEvents) }
            return parts
        }
        parts.insert(.recentEvents)
        if unopenableNotes > 0, !notesDismissed { parts.insert(.earlierNotes) }
        if !primerSeen { parts.insert(.primer) }
        guard !hidesPredictions else { return parts }
        if hasPrediction {
            parts.formUnion([.forecast, .averages])
        } else {
            parts.insert(.predictionHint)
        }
        if periodAwareScoring, trendCount > 0 { parts.insert(.phaseTrends) }
        return parts
    }
}

/// The lists of logged days a Cycle page shows, cut from the period store's loaded entries.
nonisolated enum CycleBookEvents {
    /// The most rows "Recent events" shows.
    static let recentLimit = 10

    /// "Recent events" on this month's page: the newest days with something logged, at most ten. The rule the
    /// page had before the book (the store's loaded window, read from its newest end).
    static func recent(_ entries: [CycleDayEntry]) -> [CycleDayEntry] {
        Array(entries.filter(\.hasObservedEvent).reversed().prefix(recentLimit))
    }

    /// "Logged in November" on a past month's page: every day of `month` with something logged, newest first.
    /// A month older than the store's loaded window has none.
    static func logged(in month: Date, entries: [CycleDayEntry], calendar: Calendar = .current) -> [CycleDayEntry] {
        guard !entries.isEmpty else { return [] }
        return entries
            .filter { $0.hasObservedEvent && calendar.isDate($0.date, equalTo: month, toGranularity: .month) }
            .sorted { $0.dateKey > $1.dateKey }
    }
}
