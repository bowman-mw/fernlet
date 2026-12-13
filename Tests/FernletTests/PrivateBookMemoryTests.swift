import Foundation
import Testing
@testable import Fernlet

/// What the Private hub remembers of its four books while it is open (owner, 2026-12-02: "Each book remembers
/// its page while Private is open. When Private locks, every book goes back to its opening page"): page
/// positions only, forgotten in one step; and how the Journal, the Worry box and Places read a remembered
/// page back into a page of the book.
@MainActor
struct PrivateBookMemoryTests {
    /// A calendar that does not move with the machine's time zone.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// A book with a kept day for each of `count` days, the newest today.
    private static func places(days count: Int) -> PlacesBookModel {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 2_000_030_400))
        return PlacesBookModel(days: (0..<count).map { PlacesBookModel.Day(day: today.addingTimeInterval(-86_400 * Double($0)), stops: 1) },
                               placeCount: 0)
    }

    /// A new memory, and a forgotten one, has every book on its opening page.
    @Test func forgettingPutsEveryBookOnItsOpeningPage() {
        let memory = PrivateBookMemory()
        #expect(memory.journalDayKey == nil && memory.cycleMonthOffset == 0)
        #expect(memory.worryPage == nil && memory.placesPage == nil)
        memory.journalDayKey = "2026-11-28"
        memory.cycleMonthOffset = -2
        memory.worryPage = WorryBookLeaf.box.number
        memory.placesPage = 1
        memory.forget()
        #expect(memory.journalDayKey == nil, "after a lock the journal opens on today")
        #expect(memory.cycleMonthOffset == 0, "after a lock Cycle opens on this month")
        #expect(memory.worryPage == nil, "after a lock the Worry box opens on the page to write on")
        #expect(memory.placesPage == nil, "after a lock Places opens on its newest day")
    }

    /// The journal is remembered by day, not by a count of days back: after midnight the same day is one
    /// page further from today.
    @Test func theJournalsDayIsTheSameDayAfterMidnight() {
        let key = JournalBookDays.key(at: -3, todayKey: "2026-12-01")
        #expect(key == "2026-11-28")
        #expect(JournalBookDays.offset(ofKey: key, todayKey: "2026-12-01") == -3)
        #expect(JournalBookDays.offset(ofKey: key, todayKey: "2026-12-02") == -4)
        #expect(JournalBookDays.offset(ofKey: "not a day", todayKey: "2026-12-02") == nil, "an unreadable key opens today's page")
    }

    /// The Worry box's remembered number names a page whatever it is; nothing remembered is the page to
    /// write on.
    @Test func theWorryBoxOpensOnTheRememberedPage() {
        #expect(WorryBookLeaf(number: WorryBookLeaf.box.number) == .box)
        #expect(WorryBookLeaf(number: WorryBookLeaf.write.number) == .write)
        #expect(WorryBookLeaf(number: 9) == .box && WorryBookLeaf(number: 0) == .write)
    }

    /// Places remembers a page's number, except the opening page, which it remembers as nothing: a book left
    /// on its newest day opens on the newest day again after a newer one is kept.
    @Test func placesRemembersAPageButNotTheOpeningOne() {
        let book = Self.places(days: 4)
        #expect(book.openingPage == 3)
        #expect(book.remembered(book.openingPage) == nil)
        #expect(book.remembered(1) == 1)
        #expect(book.remembered(book.returnedPage) == book.returnedPage)
        #expect(book.remembered(99) == book.returnedPage, "a number past the book is its last page")
        #expect(book.reopening(at: nil) == book.openingPage)
        #expect(book.reopening(at: 1) == 1)
        #expect(Self.places(days: 5).reopening(at: nil) == 4, "the newer day is where it opens")
    }

    /// A remembered page that the book no longer has (days went while another tab was up) is held inside
    /// the book; an empty book has its two pages.
    @Test func aRememberedPagePastTheBookIsHeldInside() {
        #expect(Self.places(days: 2).reopening(at: 7) == 2)
        #expect(Self.places(days: 2).reopening(at: -1) == 0)
        #expect(PlacesBookModel.empty.reopening(at: 1) == 1)
        #expect(PlacesBookModel.empty.reopening(at: nil) == 0)
        #expect(PlacesBookModel.empty.remembered(0) == nil)
    }

    /// The app drops a section's decrypted data the instant its tab is left, so the shelf may never keep that
    /// section's page past that moment (it would draw scrubbed content, and its loads would go on under the
    /// next tab). Pins the source: the page is made in one place only, under `shown == section`, and the book
    /// being left is the empty shell.
    @Test func theShelfNeverKeepsThePageOfASectionThatWasLeft() throws {
        let shelf = try RepoRoot.source("App/Fernlet/World/Private/PrivateBookMotion.swift")
        #expect(shelf.components(separatedBy: "page(shown)").count == 2, "the page is made in one place")
        #expect(shelf.contains("if shown == section {\n                page(shown)"), "only for the section picked")
        #expect(shelf.contains("if let left = leaving ?? (shown == section ? nil : shown) {\n                closing(left)"),
                "the book being left is the empty one from the very update its tab is left")

        let hub = try RepoRoot.source("App/Fernlet/PrivateHubView.swift")
        #expect(hub.contains("PrivateBookShell(cover: left.bookCover)"), "the book being left is drawn empty")
        for section in PrivateHubSection.allCases {
            #expect(String(describing: section.bookCover) == String(describing: section), "each tab closes in its own colour")
        }
    }

    /// The tab change is one unbroken motion (owner, 2026-12-12: "very jerky", "very rushed"): each step starts
    /// before the one ahead of it has come to rest, the next cover never opens before its book is nearly in
    /// place, and the cover swings at the passport's own pace.
    @Test func theTabChangeRunsTogetherAndIsNotRushed() {
        #expect(PrivateBookMotion.slideStart < PrivateBookMotion.swing, "the slide starts as the cover closes")
        let slideEnd = PrivateBookMotion.slideStart + PrivateBookMotion.slideTime
        #expect(PrivateBookMotion.openStart < slideEnd, "the next cover starts to open as its book arrives")
        #expect(PrivateBookMotion.openStart > PrivateBookMotion.slideStart + PrivateBookMotion.slideTime / 2)
        #expect(PrivateBookMotion.swing >= 0.3)
        #expect((0.8...1.0).contains(PrivateBookMotion.total))
        #expect(!PrivateBookMotion.waiting.isOpen)
        var arriving = PrivateBookMotion.open
        arriving.isMoving = true
        #expect(!arriving.isOpen, "the page takes no touches until the change is over")
    }
}
