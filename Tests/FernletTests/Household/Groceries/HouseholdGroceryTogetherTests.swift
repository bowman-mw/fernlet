import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Two people on one list, offline too, and one person's two devices: the cases of the approved page "Two people at once, and
/// your own two devices", and what may happen halfway.
@MainActor
@Suite struct HouseholdGroceryTogetherTests {
    /// A list of two things that both have, and neither hears of the other until the next refresh.
    private func larder(_ names: [String] = ["Onions", "Milk"]) async throws -> SimLarder {
        let larder = try await SimLarder.make()
        await larder.on("mike") { desk in for name in names { desk.addTyped(name, amount: .measure(3, unit: "each"), to: .everyones) } }
        await larder.refresh()
        #expect(larder.list("rae") == larder.list("mike"))
        return larder
    }

    private func amount(_ larder: SimLarder, _ label: String, _ name: String, _ number: Double) async throws {
        let line = try larder.line(label, name)
        var edit = HouseholdGroceryEdit(line)
        for part in line.parts { edit.amounts[part.item] = .measure(number, unit: "each") }
        let changed = edit
        await larder.on(label) { #expect($0.change(line, to: changed) == .done) }
    }

    private func tick(_ larder: SimLarder, _ label: String, _ name: String, _ list: HouseholdGroceryList = .everyones) async throws {
        let line = try larder.line(label, name, list)
        await larder.on(label) { $0.setTicked(line, true) }
    }

    private func expect(_ larder: SimLarder, _ expected: [String], _ list: HouseholdGroceryList = .everyones, _ location: SourceLocation = #_sourceLocation) {
        for label in ["mike", "rae"] { #expect(larder.list(label, list) == expected, "\(label)", sourceLocation: location) }
    }

    @Test func twoTickTheSameLine() async throws {
        let larder = try await larder()
        try await tick(larder, "mike", "Onions")
        await larder.advance(2)
        try await tick(larder, "rae", "Onions")
        await larder.refresh()
        expect(larder, ["Milk 3 each", "x Onions 3 each"])
    }

    @Test func theLastAmountStaysForEverybody() async throws {
        let larder = try await larder()
        try await amount(larder, "rae", "Onions", 4)
        await larder.advance(60)
        try await amount(larder, "mike", "Onions", 5)
        await larder.refresh(["rae", "mike"])
        await larder.refresh()
        expect(larder, ["Onions 5 each", "Milk 3 each"])
    }

    /// Rae ticks onions, and Mike makes them 5 a moment later without knowing: they are on the list again.
    @Test func aChangeAfterATickPutsItBack() async throws {
        let larder = try await larder()
        try await tick(larder, "rae", "Onions")
        await larder.advance(60)
        try await amount(larder, "mike", "Onions", 5)
        await larder.refresh()
        expect(larder, ["Onions 5 each", "Milk 3 each"])
    }

    /// The same with the line open when the tick arrives: nothing is written, the person is asked, and may put it back.
    @Test func aLineSomebodyTickedWhileItWasOpen() async throws {
        let larder = try await larder(), open = try larder.line("mike", "Onions")
        try await tick(larder, "rae", "Onions")
        await larder.refresh()
        var edit = HouseholdGroceryEdit(open)
        edit.amounts[open.parts[0].item] = .measure(5, unit: "each")
        #expect(larder.desk("mike").change(open, to: edit) == .tickedMeanwhile)
        await larder.desk("mike").settled()
        expect(larder, ["Milk 3 each", "x Onions 3 each"])
        #expect(larder.desk("mike").putBack(open, with: edit) == .done)
        await larder.desk("mike").settled()
        await larder.refresh()
        expect(larder, ["Onions 5 each", "Milk 3 each"])
    }

    @Test func aLineSomebodyTookOffWhileItWasOpen() async throws {
        let larder = try await larder(), open = try larder.line("mike", "Onions")
        let raes = try larder.line("rae", "Onions")
        await larder.on("rae") { $0.remove(raes) }
        await larder.refresh()
        expect(larder, ["Milk 3 each"])
        var edit = HouseholdGroceryEdit(open)
        edit.name = "Red onions"
        #expect(larder.desk("mike").change(open, to: edit) == .goneMeanwhile)
        #expect(larder.desk("mike").putBack(open, with: edit) == .done)
        await larder.desk("mike").settled()
        await larder.refresh()
        expect(larder, ["Red onions 3 each", "Milk 3 each"])
    }

    @Test func bothTakeTheSameLineToJustYou() async throws {
        let larder = try await larder()
        for label in ["mike", "rae"] {
            let line = try larder.line(label, "Onions")
            await larder.on(label) { $0.move(line) }
            await larder.advance(1)
        }
        await larder.refresh()
        expect(larder, ["Milk 3 each"])
        expect(larder, ["Onions 3 each"], .mine)
    }

    @Test func twoAddMilk() async throws {
        let larder = try await larder(["Eggs"])
        for label in ["mike", "rae"] { await larder.on(label) { $0.addTyped("Milk", amount: .measure(1, unit: "each"), to: .everyones) } }
        await larder.refresh()
        expect(larder, ["Eggs 3 each", "Milk 1 each"])
        #expect(try larder.line("mike", "Milk").parts.count == 2)
        // Ticked once, both are in the basket.
        try await tick(larder, "rae", "Milk")
        await larder.refresh()
        expect(larder, ["Eggs 3 each", "x Milk 1 each"])
    }

    // MARK: - Carrying in

    /// Both have everything ticked and both carry it in, neither knowing of the other: it is the same as one.
    @Test func finishingOnTwoPhonesAtOnce() async throws {
        let larder = try await larder()
        for label in ["mike", "rae"] { await larder.on(label) { $0.pageOpened() } }
        try await tick(larder, "mike", "Onions")
        await larder.refresh()
        // The last tick goes on both phones before either hears of the other's.
        try await tick(larder, "mike", "Milk")
        try await tick(larder, "rae", "Milk")
        expect(larder, [])
        await larder.refresh()
        expect(larder, [])
        #expect(larder.desk("rae").carried[.everyones]?.lines.count == 2)
        let mike = await larder.house.phone("mike").session.replica, rae = await larder.house.phone("rae").session.replica
        let cleared = mike.rows.filter { $0.value.header.kind.known == .grocery }
        #expect(cleared.count == 2 && cleared.allSatisfy { $0.value.header.state == .cleared && rae.rows[$0.key] == $0.value })
        // Nothing comes back, and nobody writes again and again.
        await larder.advance(86_400)
        await larder.refresh()
        expect(larder, [])
        #expect(await larder.house.refresh(["mike", "rae"]) == 0)
    }

    /// A line that was added elsewhere while the last one was ticked here stays, and so does one that was changed.
    @Test func whatWasAddedOrChangedMeanwhileStays() async throws {
        let larder = try await larder()
        try await tick(larder, "mike", "Onions")
        await larder.refresh()
        await larder.on("rae") { $0.addTyped("Bread", to: .everyones) }
        await larder.advance(5)
        // Rae needs more onions after all, and Mike's phone finishes the list without knowing.
        let onions = try larder.line("rae", "Onions")
        await larder.on("rae") { $0.putBack(onions) }
        try await amount(larder, "rae", "Onions", 6)
        try await tick(larder, "mike", "Milk")
        #expect(larder.list("mike").isEmpty)
        await larder.refresh()
        expect(larder, ["Onions 6 each", "Bread"])
    }

    /// Carry it in now takes what the screen showed: a tick that arrives at that moment waits in the new basket.
    @Test func aTickThatArrivesDuringCarryIn() async throws {
        let larder = try await larder(["Onions", "Milk", "Saffron"])
        try await tick(larder, "mike", "Onions")
        let shown = larder.desk("mike").shelf.everyonesBasket
        try await tick(larder, "rae", "Milk")
        await larder.refresh()
        #expect(larder.desk("mike").shelf.everyonesBasket.count == 2)
        await larder.on("mike") { $0.carryIn(.everyones, shown) }
        await larder.refresh()
        expect(larder, ["Saffron 3 each", "x Milk 3 each"])
        // One in the basket that was changed since it was shown waits too.
        let stale = larder.desk("mike").shelf.everyonesBasket
        await larder.advance(1)
        let milk = try larder.line("rae", "Milk")
        var edit = HouseholdGroceryEdit(milk)
        edit.amounts[milk.parts[0].item] = .measure(9, unit: "each")
        let changed = edit
        await larder.on("rae") { #expect($0.change(milk, to: changed) == .done) }
        await larder.refresh()
        await larder.on("mike") { $0.carryIn(.everyones, stale) }
        #expect(larder.list("mike") == ["Saffron 3 each", "x Milk 9 each"])
    }

    /// The state arrives by a refresh: the device that sees everything ticked carries it in.
    @Test func aRefreshFinishesTheListToo() async throws {
        let larder = try await larder()
        await larder.on("rae") { $0.pageOpened() }
        try await tick(larder, "mike", "Onions")
        try await tick(larder, "rae", "Milk")
        #expect(larder.list("mike") == ["Milk 3 each", "x Onions 3 each"] && larder.list("rae") == ["Onions 3 each", "x Milk 3 each"])
        await larder.refresh()
        expect(larder, [])
        #expect(larder.desk("rae").carried[.everyones]?.wasEverything == true)
    }

    // MARK: - One person's two devices

    @Test func justYouOnTwoDevicesWithSync() async throws {
        let larder = try await SimLarder.make(pad: true)
        await larder.on("rae") { $0.addTyped("Cookies", amount: .text("1 box"), to: .mine) }
        await larder.on("pad") { $0.addTyped("Tea", to: .mine) }
        await larder.refresh()
        #expect(larder.list("rae", .mine).sorted() == ["Cookies 1 box", "Tea"] && larder.list("pad", .mine).sorted() == ["Cookies 1 box", "Tea"])
        // Two ticks on two devices, and one of them changed the other's line: the last stands whole.
        try await tick(larder, "rae", "Tea", .mine)
        await larder.advance(3)
        let tea = try larder.line("pad", "Tea", .mine)
        var edit = HouseholdGroceryEdit(tea)
        edit.amounts[tea.parts[0].item] = .text("2")
        let changed = edit
        await larder.on("pad") { #expect($0.change(tea, to: changed) == .done) }
        await larder.refresh()
        #expect(larder.list("rae", .mine).sorted() == ["Cookies 1 box", "Tea 2"] && larder.list("mike", .mine).isEmpty)
    }

    @Test func justYouWithSyncOffOnOneDevice() async throws {
        let larder = try await SimLarder.make(pad: true, padSync: false)
        await larder.on("rae") { $0.addTyped("Cookies", to: .mine) }
        await larder.on("pad") { $0.addTyped("Tea", to: .mine) }
        await larder.refresh()
        #expect(larder.list("rae", .mine) == ["Cookies"] && larder.list("pad", .mine) == ["Tea"])
        // Turned on, the two lists are one.
        await larder.drawers["pad"]?.session.setOn(true)
        await larder.refresh()
        #expect(larder.list("rae", .mine).sorted() == ["Cookies", "Tea"] && larder.list("pad", .mine).sorted() == ["Cookies", "Tea"])
    }

    // MARK: - Halfway

    /// The arrow writes the line where it goes first. When that can't be done it stays where it is.
    @Test func aMoveThatCanNotBeMadeLosesNothing() async throws {
        let larder = try await larder(), milk = try larder.line("mike", "Milk"), gate = try #require(larder.drawers["mike"]).gate
        gate.close()
        await larder.on("mike") { $0.move(milk) }
        #expect(larder.list("mike") == ["Onions 3 each", "Milk 3 each"] && larder.list("mike", .mine).isEmpty)
        gate.open()
        await larder.on("mike") { $0.move(milk) }
        #expect(larder.list("mike") == ["Onions 3 each"] && larder.list("mike", .mine) == ["Milk 3 each"])
        // The way back, with the drawer stopped after the household has it: it is on both, and the next arrow mends it.
        let mine = try larder.line("mike", "Milk", .mine)
        gate.close()
        await larder.on("mike") { $0.move(mine) }
        #expect(larder.list("mike") == ["Onions 3 each", "Milk 3 each"] && larder.list("mike", .mine) == ["Milk 3 each"])
        gate.open()
        await larder.on("mike") { $0.move(mine) }
        #expect(larder.list("mike") == ["Onions 3 each", "Milk 3 each"] && larder.list("mike", .mine).isEmpty)
    }

    /// A full drawer takes nothing more: the line stays everyone's, what was typed is refused, and so is a dinner, its basics too
    /// (``HouseholdGroceryRoomTests``).
    @Test func aFullDrawerLosesNothing() async throws {
        let larder = try await larder(), session = try #require(larder.drawers["mike"]).session, now = larder.now
        for number in 0 ..< HouseholdDrawer.maxRows { try await session.put(.answer, item: HouseholdDrawerFixed.item(number), body: Data(), now: now) }
        let milk = try larder.line("mike", "Milk")
        await larder.on("mike") { $0.addBasic("Olive oil") }
        await larder.on("mike") { desk in
            #expect(desk.move(milk) == .refused && desk.addTyped("Tea", to: .mine) == .refused && desk.add(LarderFixtures.chili(), usesBasics: true) == .refused)
        }
        #expect(larder.list("mike") == ["Onions 3 each", "Milk 3 each"] && larder.list("mike", .mine).isEmpty)
    }

    /// No Just you without a drawer: what would go there is refused, and nothing is lost there either.
    @Test func withoutADrawer() async throws {
        let larder = try await larder(), session = await larder.house.phone("mike").session
        let desk = HouseholdGroceryDesk(session: session, household: await session.replica.household, filing: HouseholdGroceryMemoryFiling(), drawer: nil)
        await desk.settled()
        let milk = try #require(desk.shelf.everyones.last)
        #expect(desk.move(milk) == .refused && desk.addTyped("Tea", to: .mine) == .refused && desk.addTyped("Salt", to: .everyones) == .done)
        await desk.settled()
        desk.remove(try #require(desk.shelf.everyones.last))
        await desk.settled()
        #expect(desk.shelf.everyones.count == 2 && desk.shelf.mine.isEmpty)
    }

    // MARK: - What the desk hasn't read

    /// A refresh brought somebody's tick and their 5 into the replica, and the desk has not been told: the arrow takes the line as
    /// it is by now, and what somebody has in their basket already stays there.
    @Test(arguments: [false, true]) func theArrowTakesALineAsItIsByNow(_ isTicked: Bool) async throws {
        let larder = try await larder(), shown = try larder.line("mike", "Onions")
        try await amount(larder, "rae", "Onions", 5)
        if isTicked { try await tick(larder, "rae", "Onions") }
        await larder.house.refresh(["rae", "mike"])
        #expect(try larder.line("mike", "Onions") == shown, "the page doesn't show it yet")
        await larder.on("mike") { $0.move(shown) }
        #expect(larder.list("mike") == (isTicked ? ["Milk 3 each", "x Onions 5 each"] : ["Milk 3 each"]))
        #expect(larder.list("mike", .mine) == (isTicked ? [] : ["Onions 5 each"]))
        await larder.refresh()
        #expect(larder.list("rae") == larder.list("mike"))
    }

    /// The same with the line's sheet, saved with the other list.
    @Test func aSheetSavedForJustYouLeavesWhatWasTicked() async throws {
        let larder = try await larder(), shown = try larder.line("mike", "Onions")
        try await tick(larder, "rae", "Onions")
        await larder.house.refresh(["rae", "mike"])
        var edit = HouseholdGroceryEdit(shown)
        (edit.name, edit.list) = ("Shallots for me", .mine)
        let changed = edit
        await larder.on("mike") { #expect($0.change(shown, to: changed) == .done) }
        #expect(larder.list("mike") == ["Milk 3 each", "x Onions 3 each"] && larder.list("mike", .mine).isEmpty)
        #expect(await !larder.jointText("mike").contains("Shallots"))
    }

    /// A line taken off is gone, also where somebody changed it and the page doesn't show that yet.
    @Test func takingOffIsMeantWhateverItSaysByNow() async throws {
        let larder = try await larder(), shown = try larder.line("mike", "Onions")
        try await amount(larder, "rae", "Onions", 5)
        await larder.house.refresh(["rae", "mike"])
        await larder.on("mike") { $0.remove(shown) }
        await larder.refresh()
        expect(larder, ["Milk 3 each"])
    }

    // MARK: - Any order

    /// Both people add, tick, move either way, change, take off and carry in on both lists, and refresh, in an order a seed decides.
    /// After every act the device shows what ``LarderModel`` says it should, so a line can't go missing on both phones alike; they end with
    /// one list, and it stays so.
    @Test(arguments: 1 ... 25) func whateverTheOrder(_ seed: UInt64) async throws {
        var random = SeededNumbers(seed: seed), model = LarderModel()
        let larder = try await larder()
        for label in ["mike", "rae"] { model.start(label, larder.desk(label).shelf) }
        for step in 1 ... 60 {
            let label = random.next(2) == 0 ? "mike" : "rae", desk = larder.desk(label)
            await larder.advance(Double(1 + random.next(100)))
            let list: HouseholdGroceryList = random.next(3) == 0 ? .mine : .everyones
            let lines = desk.shelf.open(list) + desk.shelf.basket(list), line = lines.isEmpty ? nil : lines[random.next(lines.count)]
            switch (random.next(9), line) {
            case (0, _):
                desk.addTyped("Thing \(step)", to: list)
                await desk.settled()
                model.added("Thing \(step)", to: list, on: label, desk.shelf, at: step)
            case (1, let line?), (2, let line?):
                desk.setTicked(line, !line.isTicked)
                model.write(line, on: label, at: step) { $0.isTicked = !line.isTicked }
            case (3, let line?):
                desk.remove(line)
                model.remove(line, on: label, at: step)
            case (4, let line?), (5, let line?):
                desk.move(line)
                model.move(line, on: label, at: step)
            case (6, _):
                model.carryIn(desk.shelf.basket(list), list, on: label)
                desk.carryIn(list, desk.shelf.basket(list))
            case (7, let line?):
                let edit = HouseholdGroceryEdit(name: "Changed \(step)", amounts: [:], list: list)
                #expect(desk.change(line, to: edit) == .done)
                model.write(line, on: label, at: step) { $0.name = "Changed \(step)" }
            default:
                await larder.refresh([label], rounds: 1)
                model.refresh(label)
            }
            await desk.settled()
            model.finish(label)
            #expect(LarderModel.shown(desk.shelf) == model.shown(label), "seed \(seed), step \(step), \(label)")
        }
        await larder.refresh(rounds: 4)
        for label in ["mike", "rae", "mike", "rae"] { model.refresh(label) }
        for label in ["mike", "rae"] { #expect(LarderModel.shown(larder.desk(label).shelf) == model.shown(label), "seed \(seed), \(label)") }
        #expect(larder.list("mike") == larder.list("rae"), "seed \(seed)")
        #expect(await larder.house.refresh(["mike", "rae"]) == 0, "seed \(seed)")
    }
}

/// What should be on each phone's lists, worked out with none of the desk's code: for every thing, the last one who wrote it
/// says what it is, a basket takes what it showed and nothing written since, and a list with nothing open on it is carried in.
struct LarderModel {
    /// One thing on one list: what it says, or that it is off it, and when that was said. What a basket took keeps the time the
    /// thing had, and beats it.
    struct Thing: Equatable {
        var name = ""
        var isTicked = false
        var isThere = true
        var at = 0
        var isCarriedIn = false

        func beats(_ other: Thing) -> Bool { (at, isCarriedIn ? 1 : 0) > (other.at, other.isCarriedIn ? 1 : 0) }
    }

    /// Each phone's two lists.
    private var phones: [String: [HouseholdGroceryList: [HouseholdItemID: Thing]]] = [:]
    /// What the household's shelves hold of Everyone's.
    private var cloud: [HouseholdItemID: Thing] = [:]

    /// What `shelf` shows: every row behind every line.
    static func shown(_ shelf: HouseholdGroceryShelf) -> Set<String> {
        Set(HouseholdGroceryList.allCases.flatMap { list in
            (shelf.open(list) + shelf.basket(list)).flatMap { line in line.parts.map { "\(list) \(line.isTicked ? "x " : "")\(line.name) \($0.item.hex)" } }
        })
    }

    func shown(_ label: String) -> Set<String> {
        Set((phones[label] ?? [:]).flatMap { list, things in
            things.filter(\.value.isThere).map { "\(list) \($0.value.isTicked ? "x " : "")\($0.value.name) \($0.key.hex)" }
        })
    }

    mutating func start(_ label: String, _ shelf: HouseholdGroceryShelf) {
        phones[label] = [:]
        for line in shelf.everyones { for part in line.parts { phones[label]?[.everyones, default: [:]][part.item] = Thing(name: line.name) } }
        cloud = phones[label]?[.everyones] ?? [:]
    }

    /// The item's id is the desk's to choose: it is the one the model doesn't know.
    mutating func added(_ name: String, to list: HouseholdGroceryList, on label: String, _ shelf: HouseholdGroceryShelf, at: Int) {
        for line in shelf.open(list) where line.name == name { for part in line.parts { phones[label]?[list, default: [:]][part.item] = Thing(name: name, at: at) } }
    }

    mutating func write(_ line: HouseholdGroceryLine, on label: String, at: Int, _ change: (inout Thing) -> Void) {
        for part in line.parts {
            guard var thing = phones[label]?[line.list]?[part.item] else { continue }
            change(&thing)
            thing.at = at
            phones[label]?[line.list]?[part.item] = thing
        }
    }

    mutating func remove(_ line: HouseholdGroceryLine, on label: String, at: Int) { write(line, on: label, at: at) { $0.isThere = false } }

    mutating func move(_ line: HouseholdGroceryLine, on label: String, at: Int) {
        for part in line.parts {
            guard var thing = phones[label]?[line.list]?[part.item] else { continue }
            thing.at = at
            phones[label]?[line.list.other, default: [:]][part.item] = thing
        }
        remove(line, on: label, at: at)
    }

    mutating func carryIn(_ lines: [HouseholdGroceryLine], _ list: HouseholdGroceryList, on label: String) {
        for part in lines.flatMap(\.parts) {
            phones[label]?[list]?[part.item]?.isThere = false
            phones[label]?[list]?[part.item]?.isCarriedIn = true
        }
    }

    /// Something is ticked and nothing is open: it goes.
    mutating func finish(_ label: String) {
        for (list, things) in phones[label] ?? [:] {
            let there = things.filter(\.value.isThere)
            guard !there.isEmpty, there.allSatisfy(\.value.isTicked) else { continue }
            for item in there.keys {
                phones[label]?[list]?[item]?.isThere = false
                phones[label]?[list]?[item]?.isCarriedIn = true
            }
        }
    }

    /// The phone reads what the others wrote, finishes, and writes what it has.
    mutating func refresh(_ label: String) {
        let newer: (Thing, Thing) -> Thing = { held, other in other.beats(held) ? other : held }
        phones[label]?[.everyones, default: [:]].merge(cloud, uniquingKeysWith: newer)
        finish(label)
        cloud.merge(phones[label]?[.everyones] ?? [:], uniquingKeysWith: newer)
    }
}
