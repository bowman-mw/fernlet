import FernletDomainModel
import FernletFoundation
import Foundation

/// The Journal book's page maths (owner, 2026-12-02): one page per day, numbered by its distance from today
/// (0 is today, -1 yesterday). Forward stops at today; back stops only where the book's own page numbers do.
///
/// Every date it hands out is noon of its day, so a day's key and its weekday stay right across a clock
/// change, whichever calendar lays the week out. Day keys are the app's canonical ones (``FernletDate``).
nonisolated enum JournalBookDays {
    /// The furthest page back: about 2,190 years, inside the page numbers ``PrivateBook`` can turn to.
    static let earliestOffset = -800_000

    /// `offset` held between the furthest page back and today.
    static func clamped(_ offset: Int) -> Int {
        min(max(offset, earliestOffset), 0)
    }

    /// The page `days` on from `offset` (negative is back), held inside the book.
    static func stepped(from offset: Int, by days: Int) -> Int {
        guard days != 0 else { return clamped(offset) }
        // Clamped first, so the sum cannot overflow whatever is passed.
        return clamped(clamped(offset) + min(max(days, earliestOffset), -earliestOffset))
    }

    /// Noon of the day `offset` days from the day `todayKey` names (today's noon if the key cannot be read).
    static func date(at offset: Int, todayKey: String, calendar: Calendar = .current) -> Date {
        let today = noon(ofKey: todayKey) ?? calendar.startOfDay(for: .now).addingTimeInterval(halfDay)
        guard offset != 0 else { return today }
        return calendar.date(byAdding: .day, value: clamped(offset), to: today) ?? today
    }

    /// The day key of the page `offset` days from today.
    static func key(at offset: Int, todayKey: String, calendar: Calendar = .current) -> String {
        guard offset != 0 else { return todayKey }
        return FernletDate.dayKey(for: date(at: offset, todayKey: todayKey, calendar: calendar))
    }

    /// The page of the day `key` names, or nil when either key cannot be read. A day after today is today's page.
    static func offset(ofKey key: String, todayKey: String) -> Int? {
        guard let day = noon(ofKey: key), let today = noon(ofKey: todayKey) else { return nil }
        // Noon to noon is a whole number of days, give or take a clock change's hour.
        return clamped(Int((day.timeIntervalSince(today) / (halfDay * 2)).rounded()))
    }

    /// The seven days of the week holding `date`, in the calendar's own weekday order (its first weekday first).
    static func weekDates(holding date: Date, calendar: Calendar = .current) -> [Date] {
        let weekday = calendar.component(.weekday, from: date)
        let daysIn = (weekday - calendar.firstWeekday + 7) % 7
        return (0 ..< 7).compactMap { calendar.date(byAdding: .day, value: $0 - daysIn, to: date) }
    }

    /// The day keys of the week holding `date`, in the calendar's weekday order.
    static func weekKeys(holding date: Date, calendar: Calendar = .current) -> [String] {
        weekDates(holding: date, calendar: calendar).map { FernletDate.dayKey(for: $0) }
    }

    /// The day keys of the month holding `date`: at most 31.
    static func monthKeys(holding date: Date, calendar: Calendar = .current) -> [String] {
        guard let month = calendar.dateInterval(of: .month, for: date) else { return [] }
        var keys: [String] = []
        keys.reserveCapacity(31)
        // A month has at most 31 days, so the loop is bounded whatever the calendar answers.
        for day in 0 ..< 31 {
            guard let next = calendar.date(byAdding: .day, value: day, to: month.start), next < month.end else { break }
            keys.append(FernletDate.dayKey(for: next))
        }
        return keys
    }

    /// The days the book reads to draw itself: the week of the page shown, the week of the page a turn is
    /// leaving (both are drawn while the leaf swings), and the month the month sheet shows while it is open.
    /// At most 45 keys; 7 on a still page.
    static func wantedKeys(shown: Int, left: Int?, month: Date?, todayKey: String,
                           calendar: Calendar = .current) -> Set<String> {
        var keys = Set(weekKeys(holding: date(at: shown, todayKey: todayKey, calendar: calendar), calendar: calendar))
        if let left, left != shown {
            keys.formUnion(weekKeys(holding: date(at: left, todayKey: todayKey, calendar: calendar), calendar: calendar))
        }
        if let month {
            keys.formUnion(monthKeys(holding: month, calendar: calendar))
        }
        return keys
    }

    /// The days whose journal entries (their words opened) the book holds: the page shown and the page a
    /// turn is leaving, less today, whose entries are read live from the store. At most two.
    static func entryKeys(shown: Int, left: Int?, todayKey: String, calendar: Calendar = .current) -> Set<String> {
        var keys: Set<String> = []
        for offset in [shown, left].compactMap({ $0 }) where offset != 0 {
            keys.insert(key(at: offset, todayKey: todayKey, calendar: calendar))
        }
        return keys
    }

    /// Half a day, in seconds.
    private static let halfDay: TimeInterval = 43_200

    /// Noon of the day `key` names.
    private static func noon(ofKey key: String) -> Date? {
        FernletDate.date(fromDayKey: key)?.addingTimeInterval(halfDay)
    }
}

/// The week strip at the top of a Journal page: the week of the day shown, as seven of the month calendar's
/// own cells (``JournalMonthCell``) under the calendar's weekday initials.
///
/// The cells come from ``JournalMonthModel`` itself, one model per month the week touches, so a day is
/// filled, marked as today, dimmed as a future day and spoken exactly as the month calendar does it.
struct JournalBookWeek {
    /// The weekday initials, in the calendar's weekday order.
    let symbols: [String]
    /// The week's seven cells, in the same order.
    let cells: [JournalMonthCell]
    /// The day key of the page shown.
    let shownKey: String

    /// The week holding `shownDate`, filled from `days` (only the week's own days are read).
    init(shownDate: Date, days: [String: FernletDay], todayKey: String, calendar: Calendar = .current) {
        var months: [DateComponents: JournalMonthModel] = [:]
        var cells: [JournalMonthCell] = []
        var symbols: [String] = []
        for date in JournalBookDays.weekDates(holding: shownDate, calendar: calendar) {
            let month = calendar.dateComponents([.era, .year, .month], from: date)
            let model = months[month] ?? JournalMonthModel(date: date, allDays: days, todayKey: todayKey, calendar: calendar)
            months[month] = model
            if symbols.isEmpty { symbols = model.weekdaySymbols }
            let key = FernletDate.dayKey(for: date)
            cells.append(model.cells.first { $0.dateKey == key }
                ?? JournalMonthCell(day: nil, dateKey: nil, tag: nil, isToday: false))
        }
        self.symbols = symbols
        self.cells = cells
        self.shownKey = FernletDate.dayKey(for: shownDate)
    }

    /// Whether `cell` is the page shown and should carry the mark for it: today is already outlined.
    func marksAsShown(_ cell: JournalMonthCell) -> Bool {
        cell.dateKey == shownKey && !cell.isToday
    }
}

/// What a Journal page lists under the date: the day's entries, or the one line a day without any shows.
nonisolated enum JournalBookListing: Equatable {
    /// The day's entries, in the order the page draws them.
    case entries([JournalEntry])
    /// Today with nothing written: "How was today?", which opens the writing sheet.
    case invitation
    /// A past day with nothing written: "No journal entries".
    case nothing

    /// The listing for a day. Today's entries read newest first (the one just saved on top), as the journal
    /// always listed them; a past day's read in the order they were written, as its day page lists them.
    init(entries: [JournalEntry], isToday: Bool) {
        if entries.isEmpty {
            self = isToday ? .invitation : .nothing
        } else {
            self = .entries(isToday ? entries.reversed() : entries)
        }
    }
}

/// The words an entry shows under its feeling: its own words, or the quiet line that stands in for them.
nonisolated enum JournalBookEntryWords: Equatable {
    /// The entry's own words.
    case written(String)
    /// A one-tap mood with no words: "A quick mood check-in."
    case quickMood
    /// Words that cannot be read right now: "This entry is sealed."
    case sealed

    /// An entry with no words is a quick mood only when it says so itself; otherwise its words are sealed and
    /// the page must never call it "just a check-in" (the rule ``JournalRow`` keeps).
    init(_ entry: JournalEntry) {
        if !entry.text.isEmpty {
            self = .written(entry.text)
        } else {
            self = entry.isQuickMood ? .quickMood : .sealed
        }
    }
}
