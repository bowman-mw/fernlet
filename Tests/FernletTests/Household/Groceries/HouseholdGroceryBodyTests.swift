import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// The bytes of a grocery row and of a basic, which are frozen, what is read of one anybody may have written, and how rows
/// become lines.
@Suite struct HouseholdGroceryBodyTests {
    private static let batch = HouseholdItemID(unchecked: HouseholdUnitBytes.run(0x30, 16))
    private static let chili = HouseholdGroceryFor(recipe: HouseholdItemID(unchecked: HouseholdUnitBytes.run(0x10, 16)), name: "Turkey chili", cookFor: 4)

    private func text(_ body: HouseholdGroceryBody) throws -> String { String(decoding: try #require(body.encoded()), as: UTF8.self) }

    /// FROZEN: these bytes are inside rows.
    @Test func theBytesAreFrozen() throws {
        var body = HouseholdGroceryBody(name: "Onions, raw", amount: .measure(1.5, unit: "cup"), minute: 30_000_000, position: 2, batch: Self.batch, dinner: Self.chili)
        #expect(try text(body) == #"{"added":30000000,"batch":"303132333435363738393a3b3c3d3e3f","dinner":{"for":4,"name":"Turkey chili","recipe":"101112131415161718191a1b1c1d1e1f"},"name":"Onions, raw","position":2,"quantity":1.5,"unit":"cup"}"#)
        body.isTicked = true
        body.dinner = nil
        body.amount = .measure(2, unit: "medium", grams: 236)
        #expect(try text(body) == #"{"added":30000000,"batch":"303132333435363738393a3b3c3d3e3f","grams":236,"name":"Onions, raw","position":2,"quantity":2,"ticked":true,"unit":"medium"}"#)
        #expect(try text(HouseholdGroceryBody(name: "Birthday cookies", amount: .text("1 box"), minute: 1, position: 0))
                == #"{"added":1,"name":"Birthday cookies","position":0,"text":"1 box"}"#)
        #expect(try String(decoding: #require(HouseholdBasicBody(name: "Milk").encoded), as: UTF8.self) == #"{"name":"Milk"}"#)
        #expect(HouseholdKnownKind.grocery.rawValue == "grocery" && HouseholdKnownKind.basic.rawValue == "basic" && HouseholdKnownDrawerKind.justYou.rawValue == "just-you")
    }

    @Test func whatIsWrittenIsReadBack() throws {
        let body = HouseholdGroceryBody(name: "Carrots", amount: .measure(1.0 / 3, unit: "cup", grams: 12.5), minute: 12, position: 7, batch: Self.batch, dinner: Self.chili)
        let bytes = try #require(body.encoded())
        let read = try #require(HouseholdGroceryBody(decoding: bytes))
        #expect(read == body && read.amount == .measure(0.3333, unit: "cup", grams: 12.5) && read.minute == 12 && read.position == 7)
        #expect(read.batch == Self.batch && read.dinner == Self.chili && !read.isTicked && read.name == "Carrots")
    }

    /// A key a later Fernlet added goes through every edit made here, in the body and in the dinner.
    @Test func whatIsNotKnownStays() throws {
        let later = #"{"added":5,"aisle":{"n":3},"dinner":{"cook":"x","name":"Soup","recipe":"101112131415161718191a1b1c1d1e1f"},"name":"Milk","position":0}"#
        var body = try #require(HouseholdGroceryBody(decoding: Data(later.utf8)))
        body.isTicked = true
        body.name = "Oat milk"
        body.amount = .text("2 cartons")
        body.dinner = body.dinner
        #expect(try text(body) == #"{"added":5,"aisle":{"n":3},"dinner":{"cook":"x","name":"Soup","recipe":"101112131415161718191a1b1c1d1e1f"},"name":"Oat milk","position":0,"text":"2 cartons","ticked":true}"#)
    }

    /// Anybody in the household may write anything: every length and number is bounded as it is read, and what is none is passed over.
    @Test func everythingIsBounded() throws {
        func read(_ text: String) -> HouseholdGroceryBody? { HouseholdGroceryBody(decoding: Data(text.utf8)) }
        #expect(read("") == nil && read("[]") == nil && read("{}") == nil && read(#"{"name":7}"#) == nil && read(#"{"name":" ​\n "}"#) == nil)
        let name = String(repeating: "a", count: 5_000)
        #expect(read(#"{"name":"\#(name)"}"#)?.name.count == HouseholdGroceryBody.maxNameCharacters)
        #expect(read(#"{"name":"\#(String(repeating: "a", count: 17_000))"}"#) == nil)
        #expect(read(#"{"name":"Mi‮lk\nnow"}"#)?.name == "Milk now")
        for quantity in ["-1", "0", "1e300", "100001", #""2""#, "true"] {
            #expect(read(#"{"name":"Milk","quantity":\#(quantity),"unit":"cup"}"#)?.amount == HouseholdGroceryAmount.none, "\(quantity)")
        }
        #expect(read(#"{"name":"Milk","quantity":2}"#)?.amount == .measure(2, unit: ""))
        let odd = try #require(read(#"{"name":"Milk","added":-4,"position":99999999999,"ticked":1,"batch":"zz","dinner":{"recipe":"00","name":"X"}}"#))
        #expect(odd.minute == 0 && odd.position == 0 && !odd.isTicked && odd.batch == nil && odd.dinner == nil)
        let servings = read(#"{"name":"Milk","dinner":{"recipe":"101112131415161718191a1b1c1d1e1f","name":"Soup","for":100000}}"#)?.dinner
        #expect(servings?.name == "Soup" && servings?.cookFor == nil)
        #expect(HouseholdBasicBody.name(in: Data(#"{"name":"  "}"#.utf8)) == nil && HouseholdBasicBody.name(in: Data("Milk".utf8)) == nil)
        #expect(HouseholdBasicBody.name(in: Data(#"{"name":"\#(name)"}"#.utf8))?.count == HouseholdGroceryNames.maxBasicCharacters)
        #expect(HouseholdGroceryBody(name: "Milk", amount: .measure(.infinity, unit: "g"), minute: -1, position: -1).amount == .none)
    }

    // MARK: - Lines

    private func row(_ number: Int, _ name: String, _ amount: HouseholdGroceryAmount = .none, dinner: String? = nil, batch: Int? = nil, ticked: Bool = false,
                     list: HouseholdGroceryList = .everyones, minute: Int64 = 1) -> HouseholdGroceryRow {
        var body = HouseholdGroceryBody(name: name, amount: amount, minute: minute, position: number, batch: batch.map { HouseholdDrawerFixed.item(1_000 + $0) })
        body.isTicked = ticked
        let dinner = dinner.map { HouseholdGroceryFor(recipe: HouseholdDrawerFixed.item(2_000 + (batch ?? 0)), name: $0, cookFor: 4) }
        return HouseholdGroceryRow(item: HouseholdDrawerFixed.item(number), list: list, body: body, digest: Data([UInt8(number)]), dinner: dinner)
    }

    @Test func dinnersAreAddedUpAndNamed() {
        let lines = HouseholdGroceryRows.lines([
            row(5, "onions, RAW", .measure(1, unit: "each"), dinner: "Lentil soup", batch: 2, minute: 2), row(1, "Onions, raw", .measure(2, unit: "each"), dinner: "Turkey chili", batch: 1),
            row(2, "Milk", .measure(1, unit: "cup"), dinner: "Turkey chili", batch: 1), row(6, "Milk", .measure(0.5, unit: "cups"), dinner: "Lentil soup", batch: 2, minute: 2),
            row(3, "Milk", .measure(200, unit: "g"), dinner: "Turkey chili", batch: 1), row(7, "Carrots", .measure(1, unit: "medium", grams: 61), batch: 2, minute: 2),
            row(8, "Carrots", .measure(2, unit: "Medium", grams: 122), dinner: "Turkey chili", batch: 1, minute: 2)
        ])
        #expect(lines.map(\.name) == ["Onions, raw", "Milk", "Milk", "Carrots"])
        #expect(lines.map(\.amount) == [.measure(3, unit: "each"), .measure(1.5, unit: "cup"), .measure(200, unit: "g"), .measure(3, unit: "medium", grams: 183)])
        #expect(lines.map(\.dinnerNames) == [["Turkey chili", "Lentil soup"], ["Turkey chili", "Lentil soup"], ["Turkey chili"], ["Turkey chili"]])
        #expect(lines.first?.parts.map(\.item) == [HouseholdDrawerFixed.item(1), HouseholdDrawerFixed.item(5)])
        #expect(Set(lines.map(\.id)).count == lines.count)
    }

    @Test func typedThingsAreOneUntilTheAmountsDiffer() {
        let lines = HouseholdGroceryRows.lines([
            row(1, "Milk", .measure(1, unit: "each")), row(2, "milk ", .measure(1, unit: "each")), row(3, "Milk", .measure(2, unit: "each")),
            row(4, "Milk", .measure(1, unit: "each"), dinner: "Soup", batch: 1), row(5, "Milk"), row(6, "MILK"), row(7, "Milk", .text("1 Box")), row(8, "Milk", .text("1 box"))
        ])
        #expect(lines.map(\.parts.count) == [2, 1, 1, 2, 2])
        #expect(lines.map(\.amount) == [.measure(1, unit: "each"), .measure(2, unit: "each"), .measure(1, unit: "each"), .none, .text("1 Box")])
    }

    /// What a page wrote can't be added up once there is a number in it, and neither can somebody's own words.
    @Test func linesOfAPageAreLeftAlone() {
        let lines = HouseholdGroceryRows.lines([
            row(1, "2 cups rolled oats", dinner: "A", batch: 1), row(2, "2 cups rolled oats", dinner: "B", batch: 2), row(3, "Salt, to taste", dinner: "A", batch: 1),
            row(4, "Salt, to taste", dinner: "B", batch: 2), row(5, "Yeast", .text("1 bag"), dinner: "A", batch: 1), row(6, "Yeast", .text("1 bag"), dinner: "B", batch: 2)
        ])
        #expect(lines.map(\.parts.count) == [1, 1, 2, 1, 1])
    }

    @Test func listsAndBasketsStayApartAndTheOrderIsThatOfAdding() {
        let lines = HouseholdGroceryRows.lines([
            row(9, "Milk", minute: 1), row(1, "Eggs", minute: 2), row(2, "Milk", ticked: true, minute: 2), row(3, "Milk", list: .mine, minute: 3)
        ])
        let shelf = HouseholdGroceryShelf(lines: lines)
        #expect(shelf.everyones.map(\.name) == ["Milk", "Eggs"] && shelf.everyonesBasket.map(\.name) == ["Milk"] && shelf.mine.count == 1 && shelf.mineBasket.isEmpty)
        #expect(shelf.open(.everyones) == shelf.everyones && shelf.basket(.mine).isEmpty && !shelf.hasNewerRows)
    }
}
