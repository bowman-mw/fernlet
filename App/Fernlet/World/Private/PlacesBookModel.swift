import Foundation
import WorldMapStore

/// The pages of the Places book (owner, 2026-12-02): one page per kept day, the oldest first, then a last
/// page, "Places you return to". The book opens on the newest day, so ‹ goes back through the kept days and ›
/// goes on to the places. With nothing kept (and in a decoy) it has two pages: "Nothing here yet", then the
/// places.
///
/// Page numbers run from 0: the days take 0 to n-1 and the last page is n (1 with nothing kept). Pure: which
/// page is which, where the book opens, where to be after the log changes, and the rows of the contents.
nonisolated struct PlacesBookModel: Equatable, Sendable {
    /// One kept day: the start of the day and how many stops it has.
    nonisolated struct Day: Equatable, Sendable {
        let day: Date
        let stops: Int
    }

    /// What a page of the book shows.
    nonisolated enum Page: Equatable, Sendable {
        /// A kept day, named by the start of the day.
        case day(Date)
        /// The first page while nothing is kept.
        case nothingYet
        /// The last page, "Places you return to".
        case returnedTo
    }

    /// One row of the contents: the page it turns to, what that page is, and the number on its right (a
    /// day's stops, or how many places you return to).
    nonisolated struct Row: Equatable, Sendable, Identifiable {
        let page: Int
        let kind: Page
        let count: Int

        var id: Int { page }
    }

    /// The kept days, the oldest first.
    let days: [Day]
    /// How many places "Places you return to" lists.
    let placeCount: Int

    /// Nothing kept: the two pages a closed Private page and a decoy show.
    static let empty = PlacesBookModel(days: [], placeCount: 0)

    /// The pages for `days` in any order and `placeCount` places.
    init(days: [Day], placeCount: Int) {
        self.days = days.sorted { $0.day < $1.day }
        self.placeCount = max(0, placeCount)
    }

    /// The pages for `log` (nil while Private is closed, and in a decoy) and `placeCount` places.
    init(log: PlaceLog?, placeCount: Int, calendar: Calendar = .current) {
        guard let log else {
            self.init(days: [], placeCount: placeCount)
            return
        }
        self.init(days: log.days(calendar: calendar).map { Day(day: $0, stops: log.stops(on: $0, calendar: calendar).count) },
                  placeCount: placeCount)
    }

    /// The last page's number, "Places you return to".
    var returnedPage: Int { max(days.count, 1) }

    /// How many pages the book has: the days (or "Nothing here yet") and the last page.
    var pageCount: Int { returnedPage + 1 }

    /// The page the book opens on: the newest day, or "Nothing here yet".
    var openingPage: Int { max(days.count - 1, 0) }

    /// Where the book opens when the Private hub remembers page `remembered` for it (nil: nothing
    /// remembered): that page, held inside the book, else the opening page.
    func reopening(at remembered: Int?) -> Int {
        remembered.map(clamped) ?? openingPage
    }

    /// What the hub remembers for page `number`: nothing for the opening page, so a book left on its newest
    /// day opens on the newest day again after a newer one is kept; else the page's number.
    func remembered(_ number: Int) -> Int? {
        let held = clamped(number)
        return held == openingPage ? nil : held
    }

    /// `number` held inside the book.
    func clamped(_ number: Int) -> Int {
        min(max(number, 0), returnedPage)
    }

    /// What page `number` shows. A number outside the book shows its nearest end, so a page asked for after
    /// its day went still draws.
    func page(at number: Int) -> Page {
        guard number < returnedPage else { return .returnedTo }
        guard !days.isEmpty else { return .nothingYet }
        return .day(days[max(number, 0)].day)
    }

    /// The number of `day`'s page, or nil when the day is not kept.
    func number(of day: Date) -> Int? {
        days.firstIndex { $0.day == day }
    }

    /// Where to be in this book after the log changed, having been on `page` before: the same page when it is
    /// still here; for a day that went, the next newer day, else the next older, else "Nothing here yet";
    /// from "Nothing here yet", the opening page.
    func landing(from page: Page) -> Int {
        switch page {
        case .returnedTo:
            return returnedPage
        case .nothingYet:
            return openingPage
        case .day(let day):
            if let same = number(of: day) { return same }
            guard let newer = days.firstIndex(where: { $0.day > day }) else { return openingPage }
            return newer
        }
    }

    /// The contents: a row per kept day in page order with its stops, then "Places you return to" with how
    /// many places. With nothing kept, the last row alone (the bar opens no contents then).
    var rows: [Row] {
        let dayRows = days.enumerated().map { Row(page: $0.offset, kind: .day($0.element.day), count: $0.element.stops) }
        return dayRows + [Row(page: returnedPage, kind: .returnedTo, count: placeCount)]
    }
}
