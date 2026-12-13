import FernletDomainModel
import FernletFoundation
import Foundation

// Home's looking-back card (owner, 2026-12-01 and 2026-12-13): a closed card that says a journal page
// exists from a year, six months or three months ago, and opens Private's Journal book at that day.
//
// CAP-2: Home is not behind the lock, so nothing here opens, reads or shows an entry's words. Whether a
// page exists is asked of the day's unsealed entry ids and the sealed store's keyless id column. The page
// itself is only ever drawn by the Journal book, behind Private's own lock.

// MARK: - The moments looked back at

/// How far back the looking-back card looks, in the order it looks: a year, six months, three months.
nonisolated enum LookBackWindow: CaseIterable, Equatable, Sendable {
    /// The same date a year ago.
    case yearAgo
    /// The same date six months ago.
    case sixMonthsAgo
    /// The same date three months ago.
    case threeMonthsAgo

    /// The card's label, and the ribbon's on the journal page it opens.
    var label: String {
        switch self {
        case .yearAgo:
            String(localized: "home.lookBack.yearAgo", defaultValue: "A year ago today",
                   comment: "Home looking-back card: the label over a journal entry written exactly a year ago.")
        case .sixMonthsAgo:
            String(localized: "home.lookBack.sixMonthsAgo", defaultValue: "Six months ago",
                   comment: "Home looking-back card: the label over a journal entry written six months ago.")
        case .threeMonthsAgo:
            String(localized: "home.lookBack.threeMonthsAgo", defaultValue: "Three months ago",
                   comment: "Home looking-back card: the label over a journal entry written three months ago.")
        }
    }

    /// The day this window looks at from `date`: the same calendar date, or the month's last day when
    /// that month is shorter.
    func dayKey(from date: Date, calendar: Calendar = .current) -> String? {
        let months = switch self {
        case .yearAgo: -12
        case .sixMonthsAgo: -6
        case .threeMonthsAgo: -3
        }
        return calendar.date(byAdding: .month, value: months, to: date).map { FernletDate.dayKey(for: $0) }
    }
}

/// A journal page the looking-back card may open: which moment it is from and its day. Never its words.
nonisolated struct LookBackPage: Equatable, Sendable {
    /// The moment looked back at, which the card and the page's ribbon name.
    let window: LookBackWindow
    /// The day of the page (`yyyy-MM-dd`).
    let dayKey: String
}

// MARK: - How often

/// The looking-back card in Home's shared record of which cards showed when (``AmbientReminderSchedule``).
nonisolated extension AmbientReminderSchedule {
    /// The card's token in the record. Frozen: it is stored on the phone.
    static let lookBackToken = "lookBack"
    /// The card rests this many days after it shows (owner, 2026-12-13: at most once a week).
    static let lookBackRestDays = 7

    /// Whether the card may show at `now`: it already showed today and was not put away, or its week is
    /// over and today still has room for a card.
    func mayLookBack(dayKey: String, now: Date) -> Bool {
        if let until = hiddenUntil[Self.lookBackToken], until > now { return false }
        let isToday = self.dayKey == dayKey
        if isToday, shownToday.contains(Self.lookBackToken) { return true }
        guard !isToday || shownToday.count < Self.dailyLimit else { return false }
        guard let shown = lastShown[Self.lookBackToken] else { return true }
        return now.timeIntervalSince(shown) >= Self.lookBackRest
    }

    /// Records that the card shows on `dayKey`, which starts its week. Showing again the same day keeps
    /// the first time.
    mutating func recordLookBack(dayKey: String, now: Date) {
        assert(!dayKey.isEmpty, "a schedule needs the day it is recording")
        roll(to: dayKey)
        guard !shownToday.contains(Self.lookBackToken) else { return }
        shownToday.append(Self.lookBackToken)
        lastShown[Self.lookBackToken] = now
    }

    /// The card's ✕: puts it away until its week is over.
    mutating func hideLookBack(now: Date) {
        hiddenUntil[Self.lookBackToken] = now.addingTimeInterval(Self.lookBackRest)
    }

    /// The rest in seconds, two hours short of the whole week: a card first seen at nine may come back at
    /// seven on the same weekday.
    private static var lookBackRest: TimeInterval { Double(lookBackRestDays) * 86_400 - 7_200 }
}

// MARK: - The store's side

extension FernletStore {
    /// The page Home's looking-back card may offer now: the first of a year, six months and three months
    /// ago with a written journal entry this iPhone holds. Nil in a decoy and while Gentle reminders is off.
    ///
    /// Decrypts nothing and needs no key, so it answers the same whether Private is open or closed (CAP-2).
    func lookBackPage(now: Date = Date()) -> LookBackPage? {
        guard !duressSessionActive, settings.gentleRemindersEnabled else { return nil }
        for window in LookBackWindow.allCases {
            guard let key = window.dayKey(from: now), hasWrittenJournalPage(on: key) else { continue }
            return LookBackPage(window: window, dayKey: key)
        }
        return nil
    }

    /// Opens the way to `page`: Private's Journal book turns there once Private is unlocked
    /// (``takeLookBackRequest(isDecoy:)``). Nothing is asked for in a decoy.
    func requestLookBack(_ page: LookBackPage) {
        lookBackRequest = duressSessionActive ? nil : page
    }

    /// The page asked for, once: the request is gone afterwards, whatever the answer. Nil in a decoy.
    ///
    /// - Parameter isDecoy: What the lock itself says, which can be a moment ahead of the store's own flag.
    func takeLookBackRequest(isDecoy: Bool) -> LookBackPage? {
        defer { lookBackRequest = nil }
        return duressSessionActive || isDecoy ? nil : lookBackRequest
    }
}
