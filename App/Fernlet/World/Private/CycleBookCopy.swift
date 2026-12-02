import Foundation

/// The Cycle book's words that are not drawn straight from a `Text` literal: the bar's spoken names and the
/// one new line. Every key but ``logged(in:)`` is one the calendar card already used, so the catalog gains a
/// single string.
nonisolated enum CycleBookCopy {
    /// "Previous month": the bar's ‹ (the name the calendar card's arrow had).
    static let previousMonth = LocalizedStringResource("Previous month")
    /// "Next month": the bar's ›.
    static let nextMonth = LocalizedStringResource("Next month")
    /// "Today": the quiet word after a past month in the bar, and Voice Control's first name for it.
    static let today = LocalizedStringResource("Today")
    /// "This month": Voice Control's second name for the bar's middle on a past month.
    static let thisMonth = LocalizedStringResource("This month")

    /// "November 2026. Back to this month": VoiceOver's name for the bar's middle on a past month.
    static func backToThisMonth(_ title: String) -> LocalizedStringResource {
        LocalizedStringResource("\(title). Back to this month")
    }

    /// "Logged in November": the heading over a past month's list. The argument is the month's own name.
    static func logged(in monthName: String) -> LocalizedStringResource {
        LocalizedStringResource("Logged in \(monthName)",
                                comment: "Cycle book, a past month's page: the heading over what was logged that month. The argument is the month's name, e.g. 'November'.")
    }
}
