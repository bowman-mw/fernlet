import Foundation
import Observation

/// Where each of the Private hub's four books lies open, kept while Private is open (owner, 2026-12-02: "Each
/// book remembers its page while Private is open"). The hub draws only the tab picked, so a book's own view
/// state goes when its tab is left; this is what brings the book back at the page the reader left.
///
/// Owned by ``PrivateHubView`` as `@State` and handed to the books through the environment. A book opens where
/// this says and writes here on every turn. It holds page positions only (a day key, a month offset, two page
/// numbers), never anything read from a sealed store. ``forget()`` runs when Private locks and when the hub
/// goes inactive, so after a lock every book is back on its opening page.
@MainActor
@Observable
final class PrivateBookMemory {
    /// Journal: the day key of the page shown, or nil for today's page. A key, not a count of days back, so
    /// the page is still the same day after midnight.
    var journalDayKey: String?
    /// Cycle: the month shown, in months from this month (0 is this month, negative is earlier).
    var cycleMonthOffset = 0
    /// Worry box: the number of the page shown (1 or 2), or nil for the page a worry is written on.
    var worryPage: Int?
    /// Places: the number of the page shown, or nil for the opening page (the newest kept day).
    var placesPage: Int?

    /// Every book back to its opening page.
    func forget() {
        journalDayKey = nil
        cycleMonthOffset = 0
        worryPage = nil
        placesPage = nil
    }
}
