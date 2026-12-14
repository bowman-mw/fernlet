import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What a row of Everyone's says of the dinner it is for, with real recipe rows in the household: only a recipe that both the app
/// and the household's own row say is shared, by the name that row has, and by a name a screen may show.
@MainActor
@Suite struct HouseholdGroceryNamingTests {
    private static let chili = LarderFixtures.chili

    private func isSilent(_ larder: SimLarder, _ secrets: [String]? = nil) async -> Bool {
        let secrets = secrets ?? ["Turkey chili", Self.chili.hex]
        let text = await larder.jointText("mike") + larder.jointText("rae")
        return !secrets.contains { text.contains($0) }
    }

    private func save(_ larder: SimLarder, _ line: HouseholdGroceryLine, on list: HouseholdGroceryList, isPutBack: Bool = false) async {
        var edit = HouseholdGroceryEdit(line)
        edit.list = list
        let changed = edit
        await larder.on("mike") { #expect((isPutBack ? $0.putBack(line, with: changed) : $0.change(line, to: changed)) == .done) }
    }

    // MARK: - Stopped here, and not gone up

    /// She takes the recipe out with no signal: its row is still live in the replica, and the app knows better.
    @Test func aLiveRowIsNotEnough() async throws {
        let larder = try await SimLarder.make()
        try await larder.share("mike", Self.chili)
        await larder.on("mike") { $0.add(LarderFixtures.chili(isShared: false), usesBasics: false) }
        #expect(larder.list("mike").first == "Onions, raw 2 each")
        #expect(await isSilent(larder))
        #expect(larder.desk("mike").shelf.dinner(Self.chili)?.times == 1, "this device knows which dinner it is")
    }

    /// The same whatever is done: moved over, saved with the other list, put back, put back with a change. And a line that has the
    /// name already loses it at the next change, and shows none here at once.
    @Test func aRecipeBeingTakenOutIsNamedByNothing() async throws {
        let larder = try await SimLarder.make()
        try await larder.share("mike", Self.chili)
        await larder.on("mike") { desk in
            desk.pageOpened()
            desk.add(LarderFixtures.chili(), usesBasics: false)
        }
        #expect(await !isSilent(larder))
        let before = larder.desk("mike").shelf.everyones
        larder.desk("mike").stoppedRecipes = { [Self.chili] }
        await larder.on("mike") { $0.householdChanged() }
        #expect(larder.list("mike").allSatisfy { !$0.contains("chili") }, "\(larder.list("mike"))")
        for line in larder.desk("mike").shelf.everyones { await larder.on("mike") { $0.setTicked(line, !line.isTicked) } }
        #expect(larder.list("mike").isEmpty)
        #expect(await isSilent(larder), "cleared rows say nothing")
        for (number, line) in before.enumerated() {
            if number == 0 { await larder.on("mike") { $0.putBack(line) } } else { await save(larder, line, on: .everyones, isPutBack: true) }
        }
        #expect(larder.list("mike").count == 3)
        #expect(await isSilent(larder))
        // Over to Just you they have it again, and on the way back they lose it.
        for line in larder.desk("mike").shelf.everyones { await larder.on("mike") { $0.move(line) } }
        #expect(larder.list("mike", .mine).allSatisfy { $0.hasSuffix("(Turkey chili)") } && larder.list("mike", .mine).count == 3)
        let mine = larder.desk("mike").shelf.mine
        await larder.on("mike") { $0.move(mine[0]) }
        await save(larder, mine[1], on: .everyones)
        await save(larder, mine[2], on: .everyones, isPutBack: true)
        #expect(larder.list("mike").count == 3 && larder.list("mike", .mine).isEmpty)
        #expect(await isSilent(larder))
    }

    // MARK: - The household's name

    /// She renamed it in her own book and shared nothing of that: the rows say the name the household has.
    @Test func theNameIsTheOneInTheHouseholdsRow() async throws {
        let larder = try await SimLarder.make(), secret = "Chili for the new job"
        try await larder.share("mike", Self.chili)
        await larder.on("mike") { $0.add(LarderFixtures.dinner(Self.chili, secret, [("Onions, raw", 2, "each")]), usesBasics: false) }
        #expect(larder.list("mike") == ["Onions, raw 2 each (Turkey chili)"])
        // An old line of Just you with a name that was never shared.
        await larder.on("mike") { $0.add(LarderFixtures.dinner(Self.chili, secret, [("Beans", 1, "can")]), usesBasics: true) }
        #expect(larder.list("mike", .mine) == ["Beans 1 can (\(secret))"], "on her own list it is her own name")
        let beans = try larder.line("mike", "Beans", .mine)
        await larder.on("mike") { $0.move(beans) }
        #expect(larder.list("mike").last == "Beans 1 can (Turkey chili)")
        #expect(await isSilent(larder, [secret]))
    }

    /// A rename that is shared shows on the lines that are there, and is in the row after its next change.
    @Test func aSharedRenameShowsOnOldLines() async throws {
        let larder = try await SimLarder.make()
        try await larder.share("mike", Self.chili)
        await larder.refresh()
        await larder.on("rae") { $0.add(LarderFixtures.chili(), usesBasics: false) }
        await larder.advance(5)
        try await larder.share("mike", Self.chili, "Smoky chili")
        await larder.refresh()
        for label in ["mike", "rae"] { #expect(larder.list(label).allSatisfy { $0.hasSuffix("(Smoky chili)") }, "\(label)") }
        let onions = try larder.line("rae", "Onions, raw")
        await larder.on("rae") { $0.setTicked(onions, true) }
        let row = try #require(await larder.house.phone("rae").session.replica.grocery(onions.parts[0].item))
        #expect(row.body.dinner == HouseholdGroceryFor(recipe: Self.chili, name: "Smoky chili", cookFor: 4))
    }

    /// With recipes off on this device nothing new is named, and what a row says already is neither lost nor changed.
    @Test func withRecipesOffNothingNewIsNamed() async throws {
        let larder = try await SimLarder.make()
        try await larder.share("rae", Self.chili)
        await larder.refresh()
        await larder.on("rae") { $0.add(LarderFixtures.chili(), usesBasics: false) }
        await larder.refresh()
        try await larder.house.phone("mike").session.edit { $0.setPart(.recipes, on: false) }
        await larder.on("mike") { $0.householdChanged() }
        let onions = try larder.line("mike", "Onions, raw")
        await larder.on("mike") { desk in
            desk.setTicked(onions, true)
            desk.add(LarderFixtures.dinner(Self.chili, "Turkey chili", [("Beans", 1, "can")]), usesBasics: false)
        }
        let replica = await larder.house.phone("mike").session.replica
        #expect(replica.grocery(onions.parts[0].item)?.body.dinner?.name == "Turkey chili")
        #expect(larder.list("mike").contains("Beans 1 can"))
    }

    // MARK: - Names somebody else wrote

    /// Somebody named their recipe with a word Fernlet doesn't show: their own device says it, the others say the hidden name, and
    /// the row says neither device's words for that.
    @Test func aNameFernletDoesNotShowIsHiddenInTheLinesToo() async throws {
        let larder = try await SimLarder.make(), name = "Dumbass chili"
        try await larder.share("rae", Self.chili, name)
        await larder.refresh()
        // Mike's app calls it by the hidden name, and adds it.
        await larder.on("mike") { $0.add(LarderFixtures.dinner(Self.chili, SimLarder.hiddenName, [("Onions, raw", 2, "each")]), usesBasics: false) }
        await larder.on("mike") { $0.add(LarderFixtures.dinner(Self.chili, SimLarder.hiddenName, [("Beans", 1, "can")]), usesBasics: true) }
        await larder.refresh()
        #expect(larder.list("mike") == ["Onions, raw 2 each (Hidden name)"] && larder.list("mike", .mine) == ["Beans 1 can (Hidden name)"])
        #expect(larder.list("rae") == ["Onions, raw 2 each (\(name))"])
        #expect(await !larder.jointText("mike").contains(SimLarder.hiddenName))
        // Moved over, it is still hidden.
        let onions = try larder.line("mike", "Onions, raw")
        await larder.on("mike") { $0.move(onions) }
        #expect(larder.list("mike", .mine) == ["Beans 1 can (Hidden name)", "Onions, raw 2 each (Hidden name)"])
        // A recipe of one's own may be called what one likes.
        await larder.on("mike") { $0.add(LarderFixtures.dinner(.random(), "Shitake soup", [("Leeks", 1, "each")]), usesBasics: true) }
        #expect(larder.list("mike", .mine).last == "Leeks 1 each (Shitake soup)")
    }

    /// What may not be named on Everyone's any more isn't named by taking the line to Just you, also after a tick here.
    @Test(arguments: [false, true]) func aHiddenNameDoesNotComeBackOnJustYou(_ isTicked: Bool) async throws {
        for isBlocked in [false, true] {
            let larder = try await SimLarder.make()
            try await larder.share("rae", Self.chili)
            await larder.refresh()
            await larder.on("rae") { $0.add(LarderFixtures.chili(), usesBasics: false) }
            await larder.refresh()
            let rae = await larder.house.phone("rae").member
            if isBlocked {
                try await larder.house.phone("mike").session.edit { $0.setBlocked(rae, true) }
            } else {
                try await larder.house.remove("rae", .recipe, Self.chili)
            }
            await larder.refresh()
            if isTicked {
                let line = try larder.line("mike", "Onions, raw")
                await larder.on("mike") { $0.setTicked(line, true) }
            }
            let line = try larder.line("mike", "Onions, raw")
            await larder.on("mike") { $0.move(line) }
            let there = larder.list("mike", .mine) + larder.desk("mike").shelf.mineBasket.map(\.name)
            #expect(there.allSatisfy { !$0.contains("chili") }, "blocked \(isBlocked): \(there)")
            let bodies = await larder.drawers["mike"]?.bodies().joined() ?? ""
            #expect(!bodies.contains("Turkey chili") && larder.filings["mike"]?.loadGroceryNotes()?.dinners.isEmpty != false)
        }
    }

    /// A key a later Fernlet put on a row of Just you may be private: a move takes over what this build knows, and nothing else.
    @Test func onlyWhatThisBuildKnowsCrossesToEveryones() async throws {
        let larder = try await SimLarder.make(), item = HouseholdItemID.random()
        try await larder.share("mike", Self.chili)
        let body = #"{"added":5,"dinner":{"for":4,"mood":"sad","name":"Chili","recipe":"\#(Self.chili.hex)"},"batch":"\#(HouseholdItemID.random().hex)","name":"Beans","position":7,"shop":"the one by work","text":"2 cans"}"#
        try await larder.drawers["mike"]?.put(item, body, now: larder.now)
        await larder.on("mike") { $0.householdChanged() }
        #expect(larder.list("mike", .mine) == ["Beans 2 cans (Chili)"])
        let beans = try larder.line("mike", "Beans", .mine)
        await larder.on("mike") { $0.move(beans) }
        #expect(larder.list("mike") == ["Beans 2 cans (Turkey chili)"] && larder.list("mike", .mine).isEmpty)
        let text = await larder.jointText("mike")
        for secret in ["shop", "by work", "mood", "sad", #""position":7"#] { #expect(!text.contains(secret), "\(secret)") }
    }
}
