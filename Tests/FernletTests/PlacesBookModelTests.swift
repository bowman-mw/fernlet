import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The Places book's pages (owner, 2026-12-02): a page per kept day with the oldest first, then "Places you
/// return to"; the book opens on the newest day; with nothing kept it has two pages. Which page is which,
/// where the book is after a day goes, and the rows of the contents.
@MainActor
struct PlacesBookModelTests {
    private static let park = GeoPoint(45.5213, -122.6253)
    /// Noon on a fixed day, so a few hours either side stay inside it.
    private static let noon = Date(timeIntervalSince1970: 2_000_030_400)

    /// A calendar that does not move with the machine's time zone.
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }

    /// The start of the day `back` days before the fixed one.
    private static func day(_ back: Int) -> Date {
        calendar.startOfDay(for: noon.addingTimeInterval(-86_400 * Double(back)))
    }

    /// A book with a kept day for each of `back` (days ago), each with one stop more than its place in the list.
    private static func book(daysBack back: [Int], places: Int = 0) -> PlacesBookModel {
        PlacesBookModel(days: back.enumerated().map { PlacesBookModel.Day(day: day($0.element), stops: $0.offset + 1) },
                        placeCount: places)
    }

    // MARK: Which page is which

    /// The days take pages 0 to n-1 with the oldest first, whatever order they come in; the last page is n.
    @Test func theDaysAreThePagesOldestFirstThenThePlaces() {
        let book = Self.book(daysBack: [0, 3, 1])
        #expect(book.days.map(\.day) == [Self.day(3), Self.day(1), Self.day(0)])
        #expect(book.page(at: 0) == .day(Self.day(3)))
        #expect(book.page(at: 1) == .day(Self.day(1)))
        #expect(book.page(at: 2) == .day(Self.day(0)))
        #expect(book.page(at: 3) == .returnedTo)
        #expect(book.returnedPage == 3 && book.pageCount == 4)
        #expect(book.number(of: Self.day(1)) == 1)
        #expect(book.number(of: Self.day(2)) == nil, "a day with no stops has no page")
    }

    /// The book opens on the newest day, so ‹ goes back through the days and › goes on to the places.
    @Test func theBookOpensOnTheNewestDay() {
        let book = Self.book(daysBack: [4, 2, 0])
        #expect(book.openingPage == 2)
        #expect(book.page(at: book.openingPage) == .day(Self.day(0)))
        #expect(book.page(at: book.openingPage + 1) == .returnedTo)
        #expect(Self.book(daysBack: [5]).openingPage == 0)
    }

    /// With nothing kept (also a decoy, and before Private opens) there are two pages: "Nothing here yet",
    /// then the places.
    @Test func nothingKeptIsTwoPages() {
        let book = PlacesBookModel.empty
        #expect(book.pageCount == 2 && book.returnedPage == 1 && book.openingPage == 0)
        #expect(book.page(at: 0) == .nothingYet)
        #expect(book.page(at: 1) == .returnedTo)
        #expect(PlacesBookModel(log: nil, placeCount: 0) == book)
        #expect(PlacesBookModel(log: .empty, placeCount: 0) == book)
    }

    /// A number outside the book draws its nearest end and never reads past the days: a turning leaf asks
    /// for the page just left even after its day went.
    @Test func aNumberOutsideTheBookStillDraws() {
        let book = Self.book(daysBack: [1, 0])
        #expect(book.page(at: -3) == .day(Self.day(1)))
        #expect(book.page(at: 99) == .returnedTo)
        #expect(book.clamped(-3) == 0 && book.clamped(99) == 2 && book.clamped(1) == 1)
        #expect(PlacesBookModel.empty.page(at: -1) == .nothingYet)
        #expect(PlacesBookModel.empty.page(at: 7) == .returnedTo)
        #expect(PlacesBookModel.empty.clamped(7) == 1)
    }

    /// From a log: its days with their stops, a day with none left out.
    @Test func aLogsDaysAndStopsBecomeThePages() {
        let oak = PlaceRecord(label: "Oak Park", point: Self.park, visits: 3)
        let stops = [
            PlaceStop(kind: .visit, at: Self.noon.addingTimeInterval(-2 * 86_400), placeID: oak.id),
            PlaceStop(kind: .visit, at: Self.noon.addingTimeInterval(-3_600), placeID: oak.id),
            PlaceStop(kind: .walk, at: Self.noon, metres: 900, workoutID: UUID()),
            PlaceStop(kind: .visit, at: Self.noon.addingTimeInterval(3_600), placeID: oak.id),
        ]
        let book = PlacesBookModel(log: PlaceLog(places: [oak], stops: stops), placeCount: 1, calendar: Self.calendar)
        #expect(book.days == [PlacesBookModel.Day(day: Self.day(2), stops: 1), PlacesBookModel.Day(day: Self.day(0), stops: 3)])
        #expect(book.placeCount == 1 && book.pageCount == 3)
    }

    // MARK: After a delete

    /// A day that went: the next newer day (which takes its number), else the next older, else "Nothing
    /// here yet".
    @Test func afterADayGoesTheBookIsOnANeighbour() {
        let middleGone = Self.book(daysBack: [3, 0])
        #expect(middleGone.landing(from: .day(Self.day(1))) == 1, "the next newer day")
        #expect(middleGone.page(at: 1) == .day(Self.day(0)))

        let newestGone = Self.book(daysBack: [3, 1])
        #expect(newestGone.landing(from: .day(Self.day(0))) == 1, "no newer day: the next older")
        #expect(newestGone.page(at: 1) == .day(Self.day(1)))

        let oldestGone = Self.book(daysBack: [1, 0])
        #expect(oldestGone.landing(from: .day(Self.day(3))) == 0)
        #expect(oldestGone.page(at: 0) == .day(Self.day(1)))

        #expect(PlacesBookModel.empty.landing(from: .day(Self.day(0))) == 0, "the only day went")
        #expect(PlacesBookModel.empty.page(at: 0) == .nothingYet)
    }

    /// A page that is still there keeps the reader, at its new number when a day before it went; the last
    /// page stays the last page; from "Nothing here yet" the book opens on the newest day.
    @Test func aPageStillThereKeepsTheReader() {
        let book = Self.book(daysBack: [2, 0])
        #expect(book.landing(from: .day(Self.day(0))) == 1, "its older neighbour went: one number down")
        #expect(book.landing(from: .day(Self.day(2))) == 0)
        #expect(book.landing(from: .returnedTo) == 2)
        #expect(PlacesBookModel.empty.landing(from: .returnedTo) == 1)
        #expect(book.landing(from: .nothingYet) == book.openingPage)
        #expect(PlacesBookModel.empty.landing(from: .nothingYet) == 0)
    }

    /// The log's own day delete, then the landing: the newest day's delete lands on the day before it.
    @Test func deletingTheNewestDayOfALogLandsOnTheOneBefore() {
        let stops = [
            PlaceStop(kind: .walk, at: Self.noon.addingTimeInterval(-86_400), metres: 500, workoutID: UUID()),
            PlaceStop(kind: .walk, at: Self.noon, metres: 700, workoutID: UUID()),
        ]
        let log = PlaceLog(places: [], stops: stops)
        let before = PlacesBookModel(log: log, placeCount: 0, calendar: Self.calendar)
        #expect(before.page(at: before.openingPage) == .day(Self.day(0)))
        let after = PlacesBookModel(log: log.deletingDay(Self.day(0), calendar: Self.calendar).log, placeCount: 0, calendar: Self.calendar)
        let landing = after.landing(from: before.page(at: before.openingPage))
        #expect(landing == 0 && after.page(at: landing) == .day(Self.day(1)))
        #expect(after.returnedPage == 1)
    }

    // MARK: The contents

    /// A row per kept day in page order with its stops, then "Places you return to" with how many places.
    @Test func theContentsListEveryDayThenThePlaces() {
        let book = Self.book(daysBack: [0, 2, 1], places: 5)
        let rows = book.rows
        #expect(rows.map(\.page) == [0, 1, 2, 3])
        #expect(rows.map(\.kind) == [.day(Self.day(2)), .day(Self.day(1)), .day(Self.day(0)), .returnedTo])
        #expect(rows.map(\.count) == [2, 3, 1, 5], "each day's stops, then the places")
        #expect(rows.allSatisfy { book.page(at: $0.page) == $0.kind }, "a row turns to the page it names")
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    /// With nothing kept the contents hold the last page alone (the bar opens no contents then), and a
    /// count below zero is none.
    @Test func theContentsOfAnEmptyBook() {
        #expect(PlacesBookModel.empty.rows == [PlacesBookModel.Row(page: 1, kind: .returnedTo, count: 0)])
        #expect(PlacesBookModel(days: [], placeCount: -4).placeCount == 0)
    }
}
