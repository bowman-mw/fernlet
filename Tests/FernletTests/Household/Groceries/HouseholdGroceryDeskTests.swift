import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What a person does to the lists on one device, and what each of it leaves in the household and in their drawer.
@MainActor
@Suite struct HouseholdGroceryDeskTests {
    // MARK: - Adding

    @Test func mostMealsPutsEverythingOnEveryones() async throws {
        let larder = try await SimLarder.make()
        try await larder.share("mike", LarderFixtures.chili)
        try await larder.share("mike", LarderFixtures.soup)
        await larder.on("mike") { desk in
            desk.add(LarderFixtures.chili(), usesBasics: false)
            desk.add(LarderFixtures.soup(), usesBasics: false)
            desk.addTyped("  Milk ", amount: .measure(1, unit: "each"), to: .everyones)
            desk.addTyped(" \n ", to: .everyones)
            desk.add([], usesBasics: false)
        }
        let expected = ["Onions, raw 3 each (Turkey chili, Lentil soup)", "Ground turkey 1 lb (Turkey chili)", "Olive oil, extra virgin 2 tbsp (Turkey chili)",
                        "Carrots 3 each (Lentil soup)", "Milk 1 each"]
        #expect(larder.list("mike") == expected && larder.list("mike", .mine).isEmpty)
        #expect(larder.desk("mike").shelf.dinner(LarderFixtures.chili) == HouseholdGroceryDinner(recipe: LarderFixtures.chili, times: 1, cookFor: 4))
        await larder.refresh()
        #expect(larder.list("rae") == expected && larder.desk("rae").shelf.dinner(LarderFixtures.soup)?.times == 1)
        // The same dinner again is there twice, on purpose.
        await larder.on("rae") { $0.add(LarderFixtures.chili(), usesBasics: false) }
        #expect(larder.desk("rae").shelf.dinner(LarderFixtures.chili)?.times == 2 && larder.list("rae").contains("Ground turkey 2 lb (Turkey chili)"))
    }

    @Test func theBasicsGoToEveryonesAndTheRestToJustYou() async throws {
        let larder = try await SimLarder.make()
        try await larder.share("mike", LarderFixtures.chili)
        await larder.on("mike") { desk in
            desk.addBasic("Milk")
            desk.addBasic("milk")
            desk.addBasic("Olive oil")
            desk.addBasic("  ")
        }
        #expect(larder.desk("mike").shelf.basics.map(\.name) == ["Milk", "Olive oil"])
        await larder.on("mike") { $0.add(LarderFixtures.chili(), usesBasics: true) }
        #expect(larder.list("mike") == ["Olive oil, extra virgin 2 tbsp (Turkey chili)"])
        #expect(larder.list("mike", .mine) == ["Onions, raw 2 each (Turkey chili)", "Ground turkey 1 lb (Turkey chili)"])
        await larder.refresh()
        #expect(larder.list("rae").count == 1 && larder.list("rae", .mine).isEmpty && larder.desk("rae").shelf.basics.count == 2)
        // The name this device has for a suggested basic is enough too.
        #expect(!larder.desk("rae").matchesBasic(["Leche entera"]))
        larder.desk("rae").alsoCalled = { $0.name == "Milk" ? ["Leche"] : [] }
        #expect(larder.desk("rae").matchesBasic(["Leche entera"]) && larder.desk("rae").matchesBasic(["2% milk"]) && !larder.desk("rae").matchesBasic(["Coconut milk"]))
        // Taking one off moves nothing.
        await larder.on("rae") { $0.removeBasic(HouseholdGroceryNames.basicID("olive OIL")) }
        await larder.refresh()
        #expect(larder.desk("mike").shelf.basics.map(\.name) == ["Milk"] && larder.list("mike").count == 1)
        await larder.on("mike") { $0.addBasic("Olive Oil") }
        #expect(larder.desk("mike").shelf.basics.map(\.name) == ["Milk", "Olive Oil"])
    }

    // MARK: - What isn't shared isn't named

    /// The owner's pick: the name of a recipe that isn't in the household is in no joint row, whatever is done to it, and this
    /// device alone remembers which dinner it was.
    @Test func noRowOfEveryonesNamesARecipeThatIsNotShared() async throws {
        let larder = try await SimLarder.make()
        let item = LarderFixtures.chili.hex
        func isSilent() async -> Bool {
            let text = await larder.jointText("mike") + larder.jointText("rae")
            return !text.contains("Turkey chili") && !text.contains(item)
        }
        await larder.on("mike") { $0.add(LarderFixtures.chili(isShared: false), usesBasics: false) }
        #expect(larder.list("mike").first == "Onions, raw 2 each")
        #expect(await isSilent())
        #expect(larder.desk("mike").shelf.dinner(LarderFixtures.chili)?.cookFor == 4)
        // What the app says of a recipe is not believed over what the household holds.
        await larder.on("mike") { $0.add(LarderFixtures.chili(isShared: true), usesBasics: false) }
        #expect(await isSilent())
        await larder.refresh()
        #expect(larder.desk("rae").shelf.dinners.isEmpty)
        // Over to Just you it has its dinner again, and back it loses it again.
        let turkey = try larder.line("mike", "Ground turkey")
        await larder.on("mike") { $0.move(turkey) }
        #expect(larder.list("mike", .mine) == ["Ground turkey 2 lb (Turkey chili)"])
        let mine = try larder.line("mike", "Ground turkey", .mine)
        await larder.on("mike") { $0.move(mine) }
        #expect(larder.list("mike", .mine).isEmpty && larder.list("mike").contains("Ground turkey 2 lb"))
        #expect(await isSilent())
        // After a restart too.
        await larder.open("mike")
        #expect(larder.desk("mike").shelf.dinner(LarderFixtures.chili)?.times == 2)
        // A line of Just you with a dinner, changed over to Everyone's in its sheet.
        await larder.on("mike") { $0.add(LarderFixtures.soup(isShared: false), usesBasics: true) }
        let carrots = try larder.line("mike", "Carrots", .mine)
        var edit = HouseholdGroceryEdit(carrots)
        edit.list = .everyones
        let changed = edit
        await larder.on("mike") { #expect($0.change(carrots, to: changed) == .done) }
        #expect(larder.list("mike").contains("Carrots 3 each"))
        #expect(await !larder.jointText("mike").contains("Lentil soup"))
    }

    @Test func aRecipeTakenOutIsNotNamedAnyMore() async throws {
        let larder = try await SimLarder.make()
        try await larder.share("mike", LarderFixtures.chili)
        await larder.refresh()
        await larder.on("rae") { $0.add(LarderFixtures.chili(), usesBasics: false) }
        await larder.refresh()
        #expect(larder.list("mike").first == "Onions, raw 2 each (Turkey chili)")
        try await larder.house.remove("mike", .recipe, LarderFixtures.chili)
        await larder.refresh()
        for label in ["mike", "rae"] { #expect(larder.list(label).first == "Onions, raw 2 each") }
        // The next change takes it out of the row as well.
        let onions = try larder.line("mike", "Onions, raw")
        await larder.on("mike") { $0.setTicked(onions, true) }
        let row = try #require(await larder.house.phone("mike").session.replica.grocery(onions.parts[0].item))
        #expect(row.body.dinner == nil && row.body.batch != nil && row.body.isTicked)
        // A recipe of somebody who is blocked here is not named here.
        try await larder.share("mike", LarderFixtures.soup)
        await larder.on("mike") { $0.add(LarderFixtures.soup(), usesBasics: false) }
        await larder.refresh()
        #expect(larder.list("rae").contains("Carrots 3 each (Lentil soup)"))
        let mike = await larder.house.phone("mike").member
        try await larder.house.phone("rae").session.edit { $0.setBlocked(mike, true) }
        await larder.on("rae") { $0.householdChanged() }
        #expect(larder.list("rae").contains("Carrots 3 each"))
    }

    // MARK: - The basket

    @Test func tickingPuttingBackAndFinishing() async throws {
        let larder = try await SimLarder.make()
        await larder.on("mike") { desk in
            desk.pageOpened()
            desk.addTyped("Milk", to: .everyones)
            desk.addTyped("Eggs", to: .everyones)
            desk.addTyped("Cookies", to: .mine)
        }
        let milk = try larder.line("mike", "Milk")
        await larder.on("mike") { $0.setTicked(milk, true) }
        #expect(larder.list("mike") == ["Eggs", "x Milk"])
        let ticked = try larder.line("mike", "Milk")
        #expect(ticked.id == milk.id && ticked.seen != milk.seen)
        await larder.on("mike") { $0.putBack(ticked) }
        #expect(larder.list("mike") == ["Milk", "Eggs"])
        for name in ["Milk", "Eggs"] {
            let line = try larder.line("mike", name)
            await larder.on("mike") { $0.setTicked(line, true) }
        }
        // The last tick carries it in; the other list isn't touched.
        #expect(larder.list("mike").isEmpty && larder.list("mike", .mine) == ["Cookies"])
        let carried = try #require(larder.desk("mike").carried[.everyones])
        #expect(carried.wasEverything && carried.lines.map(\.name) == ["Milk", "Eggs"] && larder.desk("mike").lastCarried == .everyones)
        // Put something back.
        await larder.on("mike") { $0.putBack(carried.lines[1]) }
        #expect(larder.list("mike") == ["Eggs"] && larder.desk("mike").carried[.everyones]?.lines.map(\.name) == ["Milk"])
        await larder.refresh()
        #expect(larder.list("rae") == ["Eggs"] && larder.desk("rae").carried.isEmpty)
        // Until the page is left.
        await larder.on("mike") { $0.leftPage() }
        #expect(larder.desk("mike").carried.isEmpty && larder.desk("mike").lastCarried == nil)
    }

    /// Just you is cleared in the drawer, with the stamp that was seen, and the person's other device hears of it.
    @Test func justYouHasABasketOfItsOwn() async throws {
        let larder = try await SimLarder.make(pad: true)
        await larder.on("rae") { $0.addTyped("Cookies", amount: .text("1 box"), to: .mine) }
        await larder.refresh()
        #expect(larder.list("pad", .mine) == ["Cookies 1 box"] && larder.list("mike", .mine).isEmpty)
        #expect(await larder.jointText("rae").isEmpty)
        let cookies = try larder.line("pad", "Cookies", .mine)
        await larder.on("pad") { $0.setTicked(cookies, true) }
        #expect(larder.list("pad", .mine).isEmpty)
        let rows = try #require(await larder.drawers["pad"]?.session.drawer.rows.values)
        #expect(rows.map(\.state) == [.cleared] && rows.first?.body.isEmpty == true)
        await larder.refresh()
        #expect(larder.list("rae", .mine).isEmpty && larder.desk("rae").shelf.mineBasket.isEmpty)
        #expect(larder.desk("rae").justYouText.isEmpty)
    }

    @Test func takingTheLastOpenLineOffOrAwayFinishesToo() async throws {
        for isMoved in [false, true] {
            let larder = try await SimLarder.make()
            await larder.on("mike") { desk in
                desk.addTyped("Milk", to: .everyones)
                desk.addTyped("Saffron", to: .everyones)
            }
            let milk = try larder.line("mike", "Milk"), saffron = try larder.line("mike", "Saffron")
            await larder.on("mike") { $0.setTicked(milk, true) }
            #expect(larder.list("mike") == ["Saffron", "x Milk"])
            await larder.on("mike") { if isMoved { $0.move(saffron) } else { $0.remove(saffron) } }
            #expect(larder.list("mike").isEmpty && larder.list("mike", .mine) == (isMoved ? ["Saffron"] : []))
            // With the page closed nothing is kept of it.
            #expect(larder.desk("mike").carried.isEmpty)
        }
    }

    /// Never by time, and never with nothing ticked.
    @Test func nothingIsCarriedInByItself() async throws {
        let larder = try await SimLarder.make()
        await larder.on("mike") { desk in
            desk.addTyped("Milk", to: .everyones)
            desk.addTyped("Saffron", to: .everyones)
        }
        let milk = try larder.line("mike", "Milk")
        await larder.on("mike") { $0.setTicked(milk, true) }
        await larder.advance(40 * 86_400)
        await larder.refresh()
        #expect(larder.list("rae") == ["Saffron", "x Milk"])
        await larder.on("rae") { $0.carryIn(.everyones, $0.shelf.everyonesBasket) }
        await larder.refresh()
        #expect(larder.list("mike") == ["Saffron"] && larder.list("rae") == ["Saffron"])
    }

    // MARK: - The sheet of a line

    @Test func aChangeIsOnlyOfWhatWasChanged() async throws {
        let larder = try await SimLarder.make()
        try await larder.share("mike", LarderFixtures.chili)
        try await larder.share("mike", LarderFixtures.soup)
        await larder.on("mike") { desk in
            desk.add(LarderFixtures.chili(), usesBasics: false)
            desk.add(LarderFixtures.soup(), usesBasics: false)
            desk.addTyped("Milk", amount: .text("1"), to: .everyones)
            desk.addTyped("Milk", amount: .text("1"), to: .everyones)
        }
        let onions = try larder.line("mike", "Onions, raw")
        var edit = HouseholdGroceryEdit(onions)
        edit.amounts[onions.parts[1].item] = .measure(4, unit: "each")
        let changed = edit
        await larder.on("mike") { #expect($0.change(onions, to: changed) == .done) }
        #expect(try larder.line("mike", "Onions, raw").parts.map(\.amount) == [.measure(2, unit: "each"), .measure(4, unit: "each")])
        #expect(try larder.line("mike", "Onions, raw").addedKey == onions.addedKey)
        // One amount for a typed line, whichever of its rows it is given for.
        let milk = try larder.line("mike", "Milk")
        #expect(milk.parts.count == 2)
        var other = HouseholdGroceryEdit(milk)
        other.name = "Oat milk"
        other.amounts[milk.parts[1].item] = .text("2")
        let oat = other
        await larder.on("mike") { #expect($0.change(milk, to: oat) == .done) }
        #expect(larder.list("mike").contains("Oat milk 2") && !larder.list("mike").contains { $0.hasPrefix("Milk") })
        // An empty name is no name.
        let now = try larder.line("mike", "Oat milk")
        var empty = HouseholdGroceryEdit(now)
        empty.name = "  "
        let none = empty
        await larder.on("mike") { #expect($0.change(now, to: none) == .done) }
        #expect(larder.list("mike").contains("Oat milk 2"))
    }

    // MARK: - Off, stopped, newer

    /// With groceries off here there is no list, and nothing is written. The household's goes on, and both are there again.
    @Test func switchedOffThereIsNothingHere() async throws {
        let larder = try await SimLarder.make()
        await larder.on("mike") { desk in
            desk.addTyped("Milk", to: .everyones)
            desk.addTyped("Cookies", to: .mine)
            desk.addBasic("Milk")
        }
        await larder.refresh()
        let milk = try larder.line("mike", "Milk")
        try await larder.house.phone("mike").session.edit { $0.setPart(.groceries, on: false) }
        await larder.on("mike") { $0.householdChanged() }
        let shelf = larder.desk("mike").shelf
        #expect(shelf.isIn && !shelf.isOn && !shelf.mayWrite && shelf.everyones.isEmpty && shelf.mine.isEmpty && shelf.basics.isEmpty && shelf.dinners.isEmpty)
        await larder.on("mike") { desk in
            desk.setTicked(milk, true)
            desk.addTyped("Eggs", to: .everyones)
            desk.addTyped("Eggs", to: .mine)
            desk.remove(milk)
            #expect(desk.change(milk, to: HouseholdGroceryEdit(milk)) == .refused && desk.putBack(milk, with: HouseholdGroceryEdit(milk)) == .refused)
        }
        await larder.on("rae") { $0.addTyped("Bread", to: .everyones) }
        await larder.refresh()
        #expect(larder.list("rae") == ["Milk", "Bread"])
        try await larder.house.phone("mike").session.edit { $0.setPart(.groceries, on: true) }
        await larder.refresh()
        #expect(larder.list("mike") == ["Milk", "Bread"] && larder.list("mike", .mine) == ["Cookies"])
    }

    /// Stopped (a decoy, an age pause, Delete Everything): the list can be read and not changed, and nothing finishes by itself.
    @Test func stoppedNothingIsWritten() async throws {
        let gate = HouseholdDrawerGate(), larder = try await SimLarder.make()
        await larder.on("mike") { $0.addTyped("Milk", to: .everyones) }
        let phone = await larder.house.phone("mike"), replica = await phone.session.replica
        let milk = try larder.line("mike", "Milk")
        // Somebody ticked it on another device, and it is the whole list.
        var body = try #require(replica.grocery(milk.parts[0].item)?.body)
        body.isTicked = true
        var ticked = replica
        try ticked.putJoint(.grocery, item: milk.parts[0].item, body: #require(body.encoded()), now: larder.now)
        let session = HouseholdSession(replica: ticked, identity: phone.identity, transport: HouseholdFakeTransport(cloud: HouseholdFakeCloud(), member: phone.member.bytes, client: "x"),
                                       mayRun: { gate.mayRun })
        gate.close()
        let desk = HouseholdGroceryDesk(session: session, household: replica.household, filing: HouseholdGroceryMemoryFiling(), drawer: larder.drawers["mike"]?.session)
        await desk.settled()
        #expect(desk.shelf.isOn && !desk.shelf.mayWrite && desk.shelf.everyonesBasket.count == 1)
        desk.add([HouseholdGroceryNew(name: "Eggs")], usesBasics: true)
        desk.carryIn(.everyones, desk.shelf.everyonesBasket)
        desk.move(desk.shelf.everyonesBasket[0])
        await desk.settled()
        #expect(await session.replica.rows == ticked.rows)
        #expect(await larder.drawers["mike"]?.session.drawer.rows.isEmpty == true)
        // Let go again, it finishes.
        gate.open()
        desk.householdChanged()
        await desk.settled()
        #expect(desk.shelf.everyonesBasket.isEmpty)
        desk.stop()
        desk.addTyped("Eggs", to: .everyones)
        await desk.settled()
        #expect(await session.replica.grocery(milk.parts[0].item) == nil)
    }

    @Test func aNewerFernletsRowIsKeptCountedAndNeverCarriedIn() async throws {
        let larder = try await SimLarder.make(), newer = HouseholdItemID.random()
        try await larder.plant("rae", item: newer, body: Data(#"{"name":"Later"}"#.utf8), format: HouseholdFormat.body + 1, minReader: HouseholdFormat.reader + 1)
        try await larder.plant("rae", body: Data("nothing".utf8))
        await larder.on("mike") { $0.addTyped("Milk", to: .everyones) }
        await larder.refresh()
        #expect(larder.list("mike") == ["Milk"] && larder.desk("mike").shelf.newerRows[.everyones] == 1 && larder.desk("mike").shelf.hasNewerRows)
        let milk = try larder.line("mike", "Milk")
        await larder.on("mike") { $0.setTicked(milk, true) }
        await larder.refresh()
        for label in ["mike", "rae"] { #expect(larder.list(label) == ["x Milk"], "\(label)") }
        // Carry it in now takes what can be seen.
        await larder.on("mike") { $0.carryIn(.everyones, $0.shelf.everyonesBasket) }
        await larder.refresh()
        #expect(larder.list("rae").isEmpty && larder.desk("rae").shelf.newerRows[.everyones] == 1)
        // The same in the drawer.
        let device = try #require(larder.drawers["mike"])
        let row = HouseholdDrawerFixed.row(at: larder.now, body: "{}", format: HouseholdDrawerFormat.body + 1)
        _ = try await device.session.edit { (drawer) throws(HouseholdDrawerError) in
            drawer.rows[drawer.sealer.name(kind: row.kind, item: row.item)] = row
            return true
        }
        await larder.on("mike") { $0.addTyped("Cookies", to: .mine) }
        let cookies = try larder.line("mike", "Cookies", .mine)
        await larder.on("mike") { $0.setTicked(cookies, true) }
        #expect(larder.list("mike", .mine) == ["x Cookies"] && larder.desk("mike").shelf.newerRows[.mine] == 1)
    }

    /// Two dinners added in one minute stay in the order they were picked in, and the notes of what is off the list go.
    @Test func placesAndNotes() async throws {
        let larder = try await SimLarder.make()
        await larder.on("mike") { desk in
            desk.add(LarderFixtures.soup(isShared: false), usesBasics: false)
            desk.add(LarderFixtures.chili(isShared: false), usesBasics: false)
        }
        #expect(larder.desk("mike").shelf.everyones.map(\.name) == ["Onions, raw", "Carrots", "Ground turkey", "Olive oil, extra virgin"])
        #expect(larder.desk("mike").shelf.everyones.map(\.addedKey.position) == [0, 1, 3, 4])
        #expect(larder.filings["mike"]?.loadGroceryNotes()?.dinners.count == 2)
        for line in larder.desk("mike").shelf.everyones { await larder.on("mike") { $0.remove(line) } }
        await larder.refresh()
        #expect(larder.filings["mike"]?.loadGroceryNotes()?.dinners.isEmpty == true)
        // Another household's notes are none of this one's.
        let filing = try #require(larder.filings["mike"])
        let other = HouseholdGroceryNotes.of(.random(), filing: filing)
        #expect(other.dinners.isEmpty)
        var full = HouseholdGroceryNotes()
        for number in 0 ..< HouseholdGroceryNotes.maxDinners + 5 {
            full.note(HouseholdGroceryFor(recipe: .random(), name: "D", cookFor: nil), batch: HouseholdDrawerFixed.item(number), minute: Int64(number))
        }
        #expect(full.dinners.count == HouseholdGroceryNotes.maxDinners && full.dinner(of: HouseholdDrawerFixed.item(0)) == nil)
    }
}
