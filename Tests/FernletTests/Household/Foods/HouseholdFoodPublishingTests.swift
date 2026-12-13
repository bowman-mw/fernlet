import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What goes up of a person's products and foods, and when (plan section 18), each rule with a try at breaking it. Rae has a
/// phone and an iPad in the household; Mike reads; `out` is a device of Rae's outside it, which only has her foods.
@MainActor
@Suite struct HouseholdFoodPublishingTests {
    /// Cereal scanned on Rae's phone and in both of her devices' foods.
    private func withCereal(_ labels: [String] = ["mike", "rae"]) async throws -> (SimPantry, UUID) {
        let pantry = try await SimPantry.make(labels)
        let id = await pantry.make("rae", PantryFixtures.scanned("Cereal"))
        await pantry.refresh()
        pantry.sync("rae", to: "pad")
        await pantry.refresh()
        #expect(pantry.names() == ["Cereal"])
        return (pantry, id)
    }

    // MARK: - In, changed, out, in again

    @Test func aScannedProductAndAFoodByHandArriveEachAsItsKind() async throws {
        let (pantry, cereal) = try await withCereal()
        let chili = await pantry.make("rae", PantryFixtures.byHand("Chili base"))
        await pantry.make("rae", PantryFixtures.byHand("Typed into a recipe"), shares: false)
        await pantry.refresh()
        #expect(pantry.names() == ["Cereal", "Chili base"], "and the ingredient stays just hers")
        #expect(pantry.row(cereal)?.kind == .scanned && pantry.row(chili)?.kind == .byHand)
        let food = try #require(pantry.row(cereal)?.shown)
        #expect(food.macros == Macros(protein: 4, carbs: 28, fat: 3) && food.micronutrients.sodium == 120 && food.servingDescription == "1 bowl")
        #expect(food.source == .openFoodFacts, "so its credit still shows")
        #expect(pantry.row(cereal)?.isMine == false && pantry.row(cereal, "rae")?.isMine == true)
        #expect(pantry.desk("rae").ledger.waiting.isEmpty && pantry.desk("rae").ledger.carried.isEmpty)
    }

    @Test func onlyAnActPublishesADifferenceNever() async throws {
        let (pantry, id) = try await withCereal()
        await pantry.save("rae", id) { $0.name = "Better cereal" }
        await pantry.refresh()
        #expect(pantry.names() == ["Better cereal"])
        // The iPad still holds the old one: opened again and again, it sends nothing.
        let before = pantry.row(id)?.rowDigest
        #expect(pantry.book("pad").food(id)?.name == "Cereal")
        for _ in 0 ..< 3 {
            await pantry.advance(2 * 86_400)
            await pantry.refresh(["pad", "rae", "mike"], rounds: 1)
        }
        #expect(pantry.row(id)?.rowDigest == before, "not one write")
        #expect(pantry.shownName("pad", id) == "Better cereal", "and shows the household's newer one")
        #expect(pantry.desk("pad").questions.isEmpty)
        // Her next save there starts from it.
        await pantry.save("pad", id) { $0.macros.protein = 7 }
        await pantry.refresh()
        #expect(pantry.names() == ["Better cereal"] && pantry.row(id)?.shown.macros.protein == 7)
    }

    @Test func aSaveThatChangedNothingWritesNothing() async throws {
        let (pantry, id) = try await withCereal()
        let before = pantry.row(id)?.rowDigest
        await pantry.save("rae", id) { $0.tags.append("web-query:that oat thing") }
        await pantry.refresh()
        #expect(pantry.row(id)?.rowDigest == before)
        #expect(pantry.desk("rae").ledger.waiting.isEmpty)
    }

    @Test func anActWaitsForTheOpeningsRefreshAndSurvivesARestart() async throws {
        let (pantry, id) = try await withCereal()
        pantry.desk("rae").cameToFront()
        await pantry.save("rae", id) { $0.name = "Offline cereal" }
        #expect(pantry.desk("rae").ledger.waiting.count == 1, "read, put, send: nothing is put before the reading")
        let entry = try #require(await pantry.entry("rae", id))
        #expect(entry.isWaiting && entry.food.name == "Offline cereal")
        await pantry.open("rae")
        #expect(pantry.desk("rae").ledger.waiting.count == 1)
        await pantry.refresh()
        #expect(pantry.names() == ["Offline cereal"])
        #expect(await pantry.entry("rae", id)?.isWaiting == false)
    }

    /// Taken out, and put in again: the same item, so a version made of it finds it again, and what a later Fernlet wrote in the
    /// body is still there.
    @Test func sharingAgainIsTheSameItemWithWhatItsBodyCarried() async throws {
        let (pantry, id) = try await withCereal()
        let rae = await pantry.member("rae"), item = HouseholdItemID(uuid: id)
        let pad = await pantry.house.phone("pad")
        var raw = try #require(await pad.session.replica.ownRow(.product, item: item)).body
        raw = Data(String(decoding: raw, as: UTF8.self).replacingOccurrences(of: #"{"at":"#, with: #"{"aisle":"four","at":"#).utf8)
        try await pantry.plant("pad", .product, item, body: raw)
        await pantry.refresh()
        await pantry.put("rae", id, isIn: false)
        await pantry.refresh()
        #expect(pantry.names().isEmpty)
        #expect(pantry.book("rae").food(id) != nil, "hers stays")
        #expect(await pantry.entry("rae", id)?.isShared == false)
        await pantry.advance(60)
        await pantry.save("rae", id) { $0.macros.fat = 9 }
        await pantry.put("rae", id, isIn: true)
        await pantry.refresh()
        let row = try #require(pantry.desk("mike").shelf.foods[HouseholdFoodKey(author: rae, item: item)])
        #expect(row.shown.macros.fat == 9, "with what she changed while it was just hers")
        let held = try #require(await pantry.house.phone("rae").session.replica.ownRow(.product, item: item))
        #expect(try HouseholdFoodBody(decoding: held.body).raw["aisle"] == .string("four"))
    }

    /// The same from her other device, whose own copy is an older one: the household's last one comes back, not that.
    @Test func sharingAgainFromADeviceWithAnOldCopyBringsTheLastOne() async throws {
        let (pantry, id) = try await withCereal()
        await pantry.save("rae", id) { $0.name = "Better cereal" }
        await pantry.refresh()
        await pantry.put("rae", id, isIn: false)
        await pantry.refresh()
        #expect(pantry.book("pad").food(id)?.name == "Cereal")
        pantry.desk("pad").share([id])
        await pantry.desk("pad").settled()
        await pantry.refresh()
        #expect(pantry.names() == ["Better cereal"])
    }

    @Test func aFoodDeletedHereGoesForEveryoneAndOneThatOnlyWaitedNeverArrives() async throws {
        let (pantry, id) = try await withCereal()
        await pantry.delete("rae", id)
        await pantry.refresh()
        #expect(pantry.names().isEmpty && pantry.names("pad").isEmpty)
        pantry.desk("rae").cameToFront()
        let soon = await pantry.make("rae", PantryFixtures.byHand("Never mind"))
        await pantry.delete("rae", soon)
        await pantry.refresh()
        #expect(pantry.names().isEmpty)
        #expect(await pantry.house.phone("rae").session.replica.ownRow(.food, item: HouseholdItemID(uuid: soon)) == nil)
    }

    /// Offline the row still stands on the shelf; on the device it was deleted on it is gone at once, also from a scan.
    @Test func aDeletedFoodIsGoneHereBeforeItsRowIs() async throws {
        let (pantry, id) = try await withCereal()
        pantry.desk("rae").cameToFront()
        await pantry.delete("rae", id)
        #expect(pantry.row(id, "rae") != nil, "nothing has gone up")
        #expect(await pantry.listing("rae").entries.isEmpty)
        #expect(pantry.desk("rae").index.foods.isEmpty)
        // One only lost from her foods, with no act of hers, still shows and scans.
        let other = await pantry.make("rae", PantryFixtures.scanned("Milk", barcode: "96385074"))
        await pantry.refresh()
        pantry.book("rae").ownFoods = []
        #expect(await pantry.listing("rae").entries.map(\.food.id) == [other])
        #expect(pantry.desk("rae").index.foods.map(\.id) == [other])
    }

    // MARK: - Two devices at once

    /// Changed on both devices before they meet: the later one, whichever goes up first; the other joins what it was before, and
    /// neither device goes on showing it or asks about it.
    @Test(arguments: [true, false], [true, false])
    func theActMadeLaterStandsAndTheOtherIsListed(phoneIsLater: Bool, phoneGoesFirst: Bool) async throws {
        let (pantry, id) = try await withCereal()
        for label in ["rae", "pad"] { pantry.desk(label).cameToFront() }
        for label in phoneIsLater ? ["pad", "rae"] : ["rae", "pad"] {
            await pantry.advance(60)
            await pantry.save(label, id) { $0.name = "From \(label)" }
        }
        await pantry.refresh(phoneGoesFirst ? ["rae", "pad"] : ["pad", "rae"])
        await pantry.refresh()
        let (winner, loser) = phoneIsLater ? ("rae", "pad") : ("pad", "rae")
        #expect(pantry.names() == ["From \(winner)"])
        for label in ["rae", "pad"] { #expect(pantry.shownName(label, id) == "From \(winner)", "\(label)") }
        let lost = HouseholdRecipeParts.food(try #require(pantry.book(loser).food(id)))
        #expect(pantry.book(loser).food(id)?.name == "From \(loser)", "its own was not touched")
        #expect(pantry.row(id, "rae")?.body.earlier.map(\.full).contains(lost.full) == true)
        pantry.sync(loser, to: winner)
        await pantry.advance(3 * 86_400)
        await pantry.refresh()
        #expect(pantry.names() == ["From \(winner)"])
        for label in ["rae", "pad"] { #expect(pantry.desk(label).questions.isEmpty && pantry.shownName(label, id) == "From \(winner)", "\(label)") }
    }

    /// Both rows are written before either device hears of the other: only one stands on the shelf, and what the other said is
    /// done again with the time it had.
    @Test(arguments: [true, false])
    func twoRowsWrittenAtOnceEndTheSame(phoneIsLater: Bool) async throws {
        let (pantry, id) = try await withCereal()
        for label in phoneIsLater ? ["pad", "rae"] : ["rae", "pad"] {
            await pantry.advance(60)
            await pantry.save(label, id) { $0.name = "From \(label)" }
            #expect(pantry.desk(label).ledger.waiting.isEmpty, "carried out at once, and not sent")
        }
        await pantry.refresh()
        await pantry.refresh()
        let winner = phoneIsLater ? "rae" : "pad"
        #expect(pantry.names() == ["From \(winner)"])
        for label in ["rae", "pad"] { #expect(pantry.shownName(label, id) == "From \(winner)", "\(label)") }
    }

    /// Taken out on one device, changed on the other without knowing: it stays out, in either order.
    @Test(arguments: [true, false], [true, false])
    func anEditGivesWayToARemovalItDidNotKnowOf(editIsLater: Bool, editGoesFirst: Bool) async throws {
        let (pantry, id) = try await withCereal()
        for label in ["rae", "pad"] { pantry.desk(label).cameToFront() }
        if editIsLater { await pantry.put("rae", id, isIn: false) } else { await pantry.save("pad", id) { $0.name = "iPad cereal" } }
        await pantry.advance(60)
        if editIsLater { await pantry.save("pad", id) { $0.name = "iPad cereal" } } else { await pantry.put("rae", id, isIn: false) }
        await pantry.refresh(editGoesFirst ? ["pad", "rae"] : ["rae", "pad"])
        await pantry.refresh()
        #expect(pantry.names().isEmpty)
        #expect(pantry.book("pad").food(id)?.name == "iPad cereal")
        await pantry.put("pad", id, isIn: true)
        await pantry.refresh()
        #expect(pantry.names() == ["iPad cereal"], "sharing it again, knowing, is an act like any other")
    }

    /// Out on both, then in again on the phone, whose "in" is the last word: the iPad's older "out", carried out later, gives way.
    @Test func puttingItInAgainStandsAgainstAnEarlierTakingOut() async throws {
        let (pantry, id) = try await withCereal()
        await pantry.put("pad", id, isIn: false)
        await pantry.advance(60)
        await pantry.put("rae", id, isIn: false)
        await pantry.advance(60)
        await pantry.put("rae", id, isIn: true)
        await pantry.refresh()
        await pantry.refresh()
        #expect(pantry.names() == ["Cereal"])
    }

    // MARK: - The kind stays

    @Test func aFoodByHandThatGetsABarcodeStaysInItsRow() async throws {
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.byHand("Salsa"))
        await pantry.refresh()
        await pantry.save("rae", id) { $0.barcode = FoodBarcode.normalized(PantryFixtures.cerealCode) }
        await pantry.refresh()
        #expect(pantry.row(id)?.kind == .byHand && pantry.row(id)?.shown.barcode != nil)
        await pantry.put("rae", id, isIn: false)
        await pantry.refresh()
        await pantry.put("rae", id, isIn: true)
        await pantry.refresh()
        #expect(pantry.row(id)?.kind == .byHand, "also when it is shared again")
        #expect(await pantry.house.phone("rae").session.replica.ownRow(.product, item: HouseholdItemID(uuid: id)) == nil)
        #expect(pantry.desk("mike").index.candidates(forBarcode: PantryFixtures.cerealCode).map(\.name) == ["Salsa"], "and scans")
    }

    /// Shared first on two devices that did not know of each other, and that chose differently: one food, and taking it out takes
    /// out both rows.
    @Test func twoKindsOfOneItemAreOneFood() async throws {
        let pantry = try await SimPantry.make()
        for label in ["rae", "pad"] { pantry.desk(label).cameToFront() }
        var food = PantryFixtures.byHand("Salsa")
        await pantry.make("rae", food)
        food.barcode = FoodBarcode.normalized(PantryFixtures.cerealCode)
        food.name = "Salsa with a label"
        await pantry.advance(60)
        await pantry.make("pad", food)
        // Read and carried out on both, before either sends.
        for label in ["rae", "pad"] {
            pantry.desk(label).refreshFinished()
            await pantry.desk(label).settled()
        }
        await pantry.refresh()
        await pantry.refresh()
        #expect(pantry.names() == ["Salsa with a label"])
        #expect(pantry.shownName("rae", food.id) == "Salsa with a label")
        await pantry.put("rae", food.id, isIn: false)
        await pantry.refresh()
        #expect(pantry.names().isEmpty)
    }

    // MARK: - Switched off, a newer Fernlet, blocked, gone

    @Test func withProductsOffHereNothingGoesUpShowsOrScansAndActsWait() async throws {
        let (pantry, id) = try await withCereal()
        await pantry.make("mike", PantryFixtures.byHand("Mike's dip"))
        await pantry.refresh()
        let rae = await pantry.house.phone("rae").session
        try await rae.edit { $0.setPart(.products, on: false) }
        await pantry.refresh()
        #expect(pantry.names("rae").isEmpty && pantry.desk("rae").index.foods.isEmpty)
        let listing = await pantry.listing("rae")
        #expect(listing.isSwitchedOffHere && listing.entries.isEmpty && listing.sharedWhileOff == [id])
        await pantry.save("rae", id) { $0.name = "Changed while off" }
        let new = await pantry.make("rae", PantryFixtures.byHand("Made while off"))
        await pantry.refresh()
        #expect(pantry.names() == ["Cereal", "Mike's dip"])
        #expect(pantry.desk("rae").ledger.waiting.count == 1, "the save waits, and the new one starts just hers")
        // Deleted while off: the household keeps it, and the save that waited goes nowhere.
        await pantry.delete("rae", id)
        try await rae.edit { $0.setPart(.products, on: true) }
        await pantry.refresh()
        #expect(pantry.names() == ["Cereal", "Mike's dip"])
        #expect(!pantry.desk("rae").isShared(new))
        let entry = try #require(await pantry.entry("rae", id))
        #expect(entry.isMine && entry.isShared && entry.bookID == nil, "shown from the household's copy, and nothing is asked")
        #expect(pantry.desk("rae").questions.isEmpty)
        pantry.desk("rae").stopSharing(id)
        await pantry.desk("rae").settled()
        await pantry.refresh()
        #expect(pantry.names() == ["Mike's dip"], "deleted from its page")
    }

    @Test func anActThatWaitedWhileOffGoesUpOnceItIsOn() async throws {
        let (pantry, id) = try await withCereal()
        let rae = await pantry.house.phone("rae").session
        try await rae.edit { $0.setPart(.products, on: false) }
        await pantry.refresh()
        await pantry.save("rae", id) { $0.name = "Changed while off" }
        await pantry.refresh()
        #expect(pantry.names() == ["Cereal"])
        try await rae.edit { $0.setPart(.products, on: true) }
        await pantry.refresh()
        #expect(pantry.names() == ["Changed while off"])
    }

    @Test func aRowOfANewerFernletIsNeverWrittenOver() async throws {
        let (pantry, id) = try await withCereal()
        let item = HouseholdItemID(uuid: id)
        let held = try #require(await pantry.house.phone("pad").session.replica.ownRow(.product, item: item))
        try await pantry.plant("pad", .product, item, body: held.body, format: HouseholdFormat.body + 1)
        await pantry.refresh()
        await pantry.save("rae", id) { $0.name = "From a device behind" }
        await pantry.refresh()
        #expect(pantry.names() == ["Cereal"], "still read and logged")
        #expect(pantry.desk("rae").outcomes[item] == .needsUpdate && pantry.desk("rae").ledger.waiting.count == 1)
        let entry = try #require(await pantry.entry("rae", id))
        #expect(entry.needsUpdate && !entry.mayEdit && entry.outcome == .needsUpdate && entry.isWaiting)
        #expect(entry.food.name == "From a device behind", "and the save is hers")
        await pantry.put("rae", id, isIn: false)
        await pantry.refresh()
        #expect(pantry.names().isEmpty, "taking it out stays possible")
    }

    @Test func aRowThisFernletCantReadIsCountedByWhoseItIs() async throws {
        let (pantry, _) = try await withCereal()
        for number in 0 ..< 2 {
            try await pantry.plant("mike", number == 0 ? .product : .food, HouseholdItemID(uuid: UUID()), body: Data("{}".utf8), minReader: HouseholdFormat.reader + 1)
        }
        // One of this Fernlet's form that is no food at all needs no update: it is passed over.
        try await pantry.plant("mike", .food, HouseholdItemID(uuid: UUID()), body: Data("[1]".utf8))
        await pantry.refresh()
        let listing = await pantry.listing("rae")
        #expect(listing.unreadable.map(\.count) == [2] && listing.unreadable.map(\.addedBy.name) == ["Mike"])
        #expect(pantry.names("rae") == ["Cereal"])
    }

    @Test func aBlockedPersonsFoodsShowAndScanNowhereHere() async throws {
        let pantry = try await SimPantry.make(["mike", "rae", "sam"])
        let id = await pantry.make("mike", PantryFixtures.scanned("Mike's cereal"))
        await pantry.refresh()
        let version = try #require(pantry.desk("rae").version(of: HouseholdFoodKey(author: await pantry.member("mike"), item: HouseholdItemID(uuid: id))))
        var mine = version.food
        mine.macros.protein = 6
        await pantry.make("rae", mine, link: version.link)
        await pantry.refresh()
        #expect(await pantry.entry("rae", mine.id)?.versionOf?.name == "Mike's cereal")
        let mike = await pantry.member("mike")
        try await pantry.house.phone("rae").session.edit { $0.setBlocked(mike, true) }
        pantry.desk("rae").householdChanged()
        await pantry.desk("rae").settled()
        #expect(pantry.desk("rae").shelf.food(withID: id) == nil)
        #expect(pantry.desk("rae").index.foods.isEmpty)
        let entries = await pantry.listing("rae").entries
        #expect(entries.map(\.food.id) == [mine.id] && entries.first?.versionOf == nil && entries.first?.originalChanged == nil, "the version stays")
        #expect(pantry.desk("sam").index.candidates(forBarcode: PantryFixtures.cerealCode).count == 2)
    }

    /// Someone who has left: their foods stay, marked so, nobody may change them, and anyone may remove one for everyone.
    @Test func aDepartedPersonsFoodStaysUntilAnybodyRemovesItForEveryone() async throws {
        let pantry = try await SimPantry.make(["mike", "rae", "sam"])
        let id = await pantry.make("mike", PantryFixtures.scanned("Mike's cereal"))
        await pantry.refresh()
        #expect(await pantry.entry("rae", id)?.departedRecordName == nil)
        try await pantry.house.phone("mike").session.leave(now: pantry.now)
        await pantry.house.refresh(["mike"])
        await pantry.refresh(["rae", "sam"], rounds: 3)
        let entry = try #require(await pantry.entry("rae", id))
        #expect(entry.authorHasLeft && !entry.mayEdit && entry.addedBy?.hasLeft == true)
        #expect(pantry.desk("rae").index.foods.map(\.id) == [id], "and scans")
        let name = try #require(entry.departedRecordName), at = pantry.now
        try await pantry.house.phone("rae").session.edit { try $0.removeDeparted(rowNamed: name, now: at) }
        pantry.desk("rae").householdChanged()
        await pantry.desk("rae").settled()
        #expect(pantry.names("rae").isEmpty)
        await pantry.refresh(["rae", "sam"], rounds: 2)
        #expect(pantry.names("sam").isEmpty)
    }

    /// Anybody can write a row under an id that is somebody else's food: it is listed as theirs and never answers for the other.
    /// On the shelf, for a scan and a search, and for the screens, which are told which entry answers for its id.
    @Test func anIdIsWhoeverSharedItFirsts() async throws {
        let pantry = try await SimPantry.make(["mike", "rae", "sam"])
        let id = await pantry.make("rae", PantryFixtures.scanned("Rae's cereal"))
        await pantry.refresh()
        var copy = PantryFixtures.scanned("Mike's under her id", protein: 90)
        copy.id = id
        await pantry.make("mike", copy)
        await pantry.refresh()
        #expect(pantry.names("sam") == ["Mike's under her id", "Rae's cereal"])
        #expect(pantry.row(id, "sam")?.shown.name == "Rae's cereal")
        #expect(pantry.desk("sam").index.foods.map(\.name) == ["Rae's cereal"], "a scan and a search offer hers alone")
        let entries = await pantry.listing("sam").entries
        #expect(entries.map(\.food.name) == ["Mike's under her id", "Rae's cereal"] && Set(entries.map(\.id)).count == 2, "each is listed, by its key")
        #expect(entries.map(\.answersForItsID) == [false, true], "and only hers is what the id means")
        #expect(pantry.desk("rae").index.foods.isEmpty, "and never his for an id of her own")
        await pantry.put("rae", id, isIn: false)
        await pantry.refresh()
        #expect(pantry.row(id, "sam") == nil && pantry.desk("sam").index.foods.isEmpty, "also once hers is gone")
        #expect(await pantry.listing("sam").entries.map(\.answersForItsID) == [false])
    }

    // MARK: - What can't be put in

    @Test func aFoodTheOthersCouldNotReadIsNotPutInAndSaysSo() async throws {
        let pantry = try await SimPantry.make()
        var wild = PantryFixtures.byHand("Not a number")
        wild.micronutrients.sugar = .nan
        await pantry.make("rae", wild)
        var empty = PantryFixtures.byHand("No serving")
        empty.servingSize = 0
        await pantry.make("rae", empty)
        var long = PantryFixtures.byHand("Too long")
        long.portions = (0 ..< 4_000).map { FoodPortion(amount: 1, unit: "piece \($0)", gramWeight: 10) }
        await pantry.make("rae", long)
        let fine = await pantry.make("rae", PantryFixtures.byHand("Fine"))
        await pantry.refresh()
        #expect(pantry.names() == ["Fine"], "and none of them keeps another from going up")
        for food in [wild, empty, long] { #expect(await pantry.entry("rae", food.id)?.outcome == .tooLarge, "\(food.name)") }
        #expect(await pantry.entry("rae", fine)?.outcome == nil)
        // Only the person's own are theirs to put in.
        let catalog = FoodItem(name: "Oats, raw", servingSize: 100, servingUnit: "g", macros: Macros(protein: 13, carbs: 68, fat: 7),
                               micronutrients: Micronutrients(), category: "Cereal", source: .usda, tags: [])
        await pantry.make("rae", catalog, shares: true)
        #expect(!pantry.desk("rae").isShared(catalog.id))
    }

    // MARK: - Put back

    @Test func anOwnFoodOnlyTheHouseholdHoldsIsPutBackUnderANewIdWhenItsOwnWasDeleted() async throws {
        let (pantry, id) = try await withCereal()
        // Deleted on the device outside: her own sync takes it off both, the household keeps it.
        pantry.book("rae").ownFoods = []
        pantry.book("rae").deletedIDs = [id]
        await pantry.refresh()
        let key = HouseholdFoodKey(author: await pantry.member("rae"), item: HouseholdItemID(uuid: id))
        #expect(pantry.desk("rae").index.foods.map(\.id) == [id], "it still scans")
        let back = try #require(pantry.desk("rae").foodToPutBack(key))
        #expect(back.id != id && back.name == "Cereal")
        pantry.book("rae").write(back)
        pantry.desk("rae").wasPutBack(key, as: back.id)
        await pantry.save("rae", back.id) { $0.name = "Put back and changed" }
        await pantry.refresh()
        #expect(pantry.row(id)?.shown.name == "Put back and changed", "the item keeps its id")
        #expect(pantry.row(id)?.bookID == back.id)
        let entries = await pantry.listing("rae").entries
        #expect(entries.map(\.bookID) == [back.id] && entries.map(\.key) == [key], "one entry")
    }
}
