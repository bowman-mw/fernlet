import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What Just you can't take is refused before anything is written, so that nothing is lost without a word; a dinner goes on
/// whole or not at all; and nothing on Everyone's tells how much went on Just you.
@MainActor
@Suite struct HouseholdGroceryRoomTests {
    /// Mike's desk, with room for `rows` more on Just you.
    private func larder(room rows: Int) async throws -> SimLarder {
        let larder = try await SimLarder.make(), session = try #require(larder.drawers["mike"]).session
        let full = (0 ..< HouseholdDrawer.maxRows - rows).map { (item: HouseholdDrawerFixed.item($0), body: Data()) }
        try await session.put(.answer, all: full, now: larder.now)
        await larder.on("mike") { $0.householdChanged() }
        #expect(larder.desk("mike").shelf.justYouRoom == rows)
        return larder
    }

    @Test func aFullListRefusesAndNothingIsWritten() async throws {
        let larder = try await larder(room: 0), desk = larder.desk("mike")
        #expect(desk.addTyped("Tea", to: .mine) == .refused && desk.addTyped("Milk", to: .everyones) == .done)
        await desk.settled()
        let milk = try larder.line("mike", "Milk")
        var edit = HouseholdGroceryEdit(milk)
        (edit.name, edit.list) = ("Oat milk", .mine)
        #expect(desk.move(milk) == .refused && desk.change(milk, to: edit) == .refused && desk.putBack(milk, with: edit) == .refused)
        await desk.settled()
        #expect(larder.list("mike") == ["Milk"] && larder.list("mike", .mine).isEmpty)
    }

    /// With the basics: the private part of a dinner has no room, so its basics don't go on Everyone's either. Of two dinners that
    /// don't fit together neither goes, so that adding them again doesn't double the first.
    @Test func aDinnerGoesOnWholeOrNotAtAll() async throws {
        let larder = try await larder(room: 3), desk = larder.desk("mike")
        await larder.on("mike") { $0.addBasic("Olive oil") }
        #expect(desk.add(dinners: [LarderFixtures.chili(), LarderFixtures.soup()], usesBasics: true) == .refused)
        await desk.settled()
        #expect(larder.list("mike").isEmpty && larder.list("mike", .mine).isEmpty)
        #expect(desk.add(LarderFixtures.chili(), usesBasics: true) == .done)
        // Asked at once, before the first is written: what was promised counts.
        #expect(desk.add(LarderFixtures.soup(), usesBasics: true) == .refused)
        #expect(desk.addTyped("Tea", to: .mine) == .done && desk.addTyped("Coffee", to: .mine) == .refused)
        await desk.settled()
        #expect(larder.list("mike") == ["Olive oil, extra virgin 2 tbsp"] && larder.list("mike", .mine).count == 3 && desk.shelf.justYouRoom == 0)
        // Everything on Everyone's needs no room.
        #expect(desk.add(LarderFixtures.soup(), usesBasics: false) == .done)
        await desk.settled()
        #expect(larder.list("mike").count == 3)
        // One that was there has its place still.
        let tea = try larder.line("mike", "Tea", .mine)
        await larder.on("mike") { #expect($0.move(tea) == .done) }
        let moved = try larder.line("mike", "Tea")
        await larder.on("mike") { #expect($0.move(moved) == .done) }
        #expect(larder.list("mike", .mine).contains("Tea"))
    }

    /// Everyone's half can't be written after all: Just you's half is taken off again.
    @Test func halfADinnerIsTakenBack() async throws {
        let larder = try await SimLarder.make(), device = try #require(larder.drawers["mike"]), phone = await larder.house.phone("mike")
        await larder.on("mike") { $0.addBasic("Olive oil") }
        let store = device.store, replica = await phone.session.replica, written = store.writeCount
        // The household stops the moment the drawer was written.
        let session = HouseholdSession(replica: replica, identity: phone.identity, transport: HouseholdFakeTransport(cloud: HouseholdFakeCloud(), member: phone.member.bytes, client: "x"),
                                       mayRun: { store.writeCount == written })
        let desk = HouseholdGroceryDesk(session: session, household: replica.household, filing: HouseholdGroceryMemoryFiling(), drawer: device.session)
        await desk.settled()
        desk.add(LarderFixtures.chili(), usesBasics: true)
        await desk.settled()
        #expect(store.writeCount > written && desk.shelf.everyones.isEmpty && desk.shelf.mine.isEmpty)
    }

    /// A dinner goes into the drawer in one go: twenty things are one write of it, and one that doesn't fit brings none of them.
    @Test func aDinnerIsOneWriteOfTheDrawer() async throws {
        let larder = try await SimLarder.make(), device = try #require(larder.drawers["mike"])
        let things = LarderFixtures.dinner(LarderFixtures.soup, "Lentil soup", (0 ..< 20).map { ("Thing \($0)", 1, "each") })
        try await device.carrier.setUnreachable(true)
        let before = device.store.writeCount
        await larder.on("mike") { $0.add(things, usesBasics: true) }
        #expect(larder.list("mike", .mine).count == 20)
        // One for the things, and one for the sending that came after.
        #expect(device.store.writeCount - before <= 2)
        var drawer = await device.session.drawer
        let rows = drawer.rows, many = (0 ..< HouseholdDrawer.maxRows).map { (item: HouseholdDrawerFixed.item($0), body: Data()) }
        #expect(throws: HouseholdDrawerError.full) { try drawer.put(.justYou, all: many, now: larder.now) }
        #expect(drawer.rows == rows)
    }

    /// Positions are counted by list: a dinner's basics stand at 0 and 1 whatever was between them, and a thing typed for Me, or
    /// moved over, leaves no gap and no number.
    @Test func everyonesPositionsSayNothingOfJustYou() async throws {
        let larder = try await SimLarder.make(), desk = larder.desk("mike")
        await larder.on("mike") { desk in
            desk.addBasic("Olive oil")
            desk.addBasic("Salt")
        }
        let things = LarderFixtures.dinner(LarderFixtures.soup, "Lentil soup", [("Leeks", 1, "each"), ("Olive oil", 1, "tbsp"), ("Beans", 1, "can"), ("Carrots", 2, "each"), ("Salt", 1, "tsp")])
        await larder.on("mike") { desk in
            desk.addTyped("Tea", to: .mine)
            desk.add(things, usesBasics: true)
            desk.addTyped("Coffee", to: .mine)
            desk.addTyped("Milk", to: .everyones)
        }
        #expect(desk.shelf.everyones.map(\.name) == ["Olive oil", "Salt", "Milk"] && desk.shelf.everyones.map(\.addedKey.position) == [0, 1, 2])
        #expect(desk.shelf.mine.map(\.addedKey.position) == [0, 1, 2, 3, 4])
        let coffee = try larder.line("mike", "Coffee", .mine)
        await larder.on("mike") { $0.move(coffee) }
        #expect(desk.shelf.everyones.map(\.addedKey.position) == [0, 1, 2, 3] && desk.shelf.everyones.last?.name == "Coffee")
    }

    /// With groceries off here the list is in the drawer still: the copy before leaving needs it, and no screen shows it.
    @Test func justYouIsThereForTheCopyWhileGroceriesAreOff() async throws {
        let larder = try await SimLarder.make()
        await larder.on("mike") { $0.addTyped("Cookies", amount: .text("1 box"), to: .mine) }
        #expect(larder.desk("mike").shelf.mineWhileOff.isEmpty)
        try await larder.house.phone("mike").session.edit { $0.setPart(.groceries, on: false) }
        await larder.on("mike") { $0.householdChanged() }
        let shelf = larder.desk("mike").shelf
        #expect(shelf.mineWhileOff.map(\.name) == ["Cookies"] && shelf.mine.isEmpty && !shelf.isOn)
    }

    /// The basics are read once, not again for every name that is compared: typing asks twice a letter.
    @Test func theBasicsAreReadOnce() async throws {
        let larder = try await SimLarder.make(), desk = larder.desk("mike")
        await larder.on("mike") { desk in for name in ["Milk", "Salt", "Rice"] { desk.addBasic(name) } }
        var asked = 0
        desk.alsoCalled = { basic in
            asked += 1
            return basic.name == "Milk" ? ["Leche"] : []
        }
        for name in ["m", "mi", "mil", "milk", "Leche", "leche entera"] { #expect(desk.matchesBasic([name]) == (name.count > 3), "\(name)") }
        #expect(asked == 3)
        await larder.on("mike") { $0.addBasic("Tea") }
        #expect(desk.matchesBasic(["Tea"]) && asked == 7)
    }
}
