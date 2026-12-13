import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// A person's own foods on one device. It writes as the app's store does: what the person sees is put in first, then the
/// save, then the act.
@MainActor
final class SimFoodBook: HouseholdFoodBookReading {
    var ownFoods: [FoodItem] = []
    var deletedIDs: Set<UUID> = []

    func food(_ id: UUID) -> FoodItem? { ownFoods.first { $0.id == id } }

    /// Writes a food in, in place or at the end. Also what a sync does: no act.
    func write(_ food: FoodItem) {
        if let index = ownFoods.firstIndex(where: { $0.id == food.id }) { ownFoods[index] = food } else { ownFoods.append(food) }
    }
}

/// A household with each device's own foods and desk, over the core's simulated house.
@MainActor
final class SimPantry {
    let house: SimHouse
    private(set) var desks: [String: HouseholdFoodDesk] = [:]
    private(set) var books: [String: SimFoodBook] = [:]
    private(set) var filings: [String: HouseholdFoodMemoryFiling] = [:]
    private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)

    init(house: SimHouse = SimHouse()) { self.house = house }

    /// The products and foods of people whose household is there already, beside their recipes.
    static func make(in house: SimHouse, _ labels: [String]) async -> SimPantry {
        let pantry = SimPantry(house: house)
        for label in labels { await pantry.open(label) }
        await pantry.refresh()
        return pantry
    }

    /// Mike, and Rae with a phone and an iPad, settled. `pad` is Rae's; `out` is a device of hers outside the household.
    static func make(_ labels: [String] = ["mike", "rae"], pad: Bool = true) async throws -> SimPantry {
        let pantry = SimPantry()
        try await pantry.house.foundHousehold(labels)
        if pad { try await pantry.house.join("pad", host: "rae", as: await pantry.house.phone("rae").member) }
        await pantry.house.refreshAll(rounds: 3)
        for label in labels + (pad ? ["pad"] : []) { await pantry.open(label) }
        pantry.books["out"] = SimFoodBook()
        await pantry.refresh()
        return pantry
    }

    /// Opens (or opens again, as after a restart) one device's desk over the foods and the file it has.
    func open(_ label: String, drawer: HouseholdDrawerSession? = nil) async {
        let book = books[label] ?? SimFoodBook(), filing = filings[label] ?? HouseholdFoodMemoryFiling()
        books[label] = book
        filings[label] = filing
        let session = await house.phone(label).session
        let desk = HouseholdFoodDesk(session: session, replica: await session.replica, book: book, filing: filing, drawer: drawer,
                                     now: { [weak self] in self?.now ?? .distantPast })
        desk.hiddenName = "Hidden name"
        desks[label] = desk
        desk.householdChanged()
        await desk.settled()
    }

    func desk(_ label: String) -> HouseholdFoodDesk {
        guard let desk = desks[label] else { preconditionFailure("no desk \(label)") }
        return desk
    }

    func book(_ label: String) -> SimFoodBook {
        guard let book = books[label] else { preconditionFailure("no foods \(label)") }
        return book
    }

    func member(_ label: String) async -> HouseholdMemberID { await house.phone(label).member }

    func advance(_ seconds: TimeInterval) async {
        now += seconds
        await house.advance(seconds)
    }

    /// One opening of each device: read, put, send.
    func refresh(_ labels: [String]? = nil, rounds: Int = 2) async {
        for _ in 0 ..< rounds {
            for label in labels ?? desks.keys.sorted() {
                await house.refresh([label])
                desk(label).refreshFinished()
                await desk(label).settled()
                _ = await house.phone(label).session.send(now: now)
                desk(label).householdChanged()
                await desk(label).settled()
            }
        }
    }

    // MARK: - What a person does on a device

    /// What the app's store does before any save of the person's.
    func takeWords(_ label: String) {
        for food in desks[label]?.foodsBeforeAnySave() ?? [] { book(label).write(food) }
    }

    /// A food saved for the first time: scanned, looked up or made by hand.
    @discardableResult
    func make(_ label: String, _ food: FoodItem, shares: Bool? = nil, link: HouseholdFoodLink? = nil) async -> UUID {
        takeWords(label)
        book(label).write(food)
        desks[label]?.foodCreated(food.id, shares: shares, link: link)
        await desks[label]?.settled()
        return food.id
    }

    /// An editor's save.
    func save(_ label: String, _ id: UUID, _ change: (inout FoodItem) -> Void) async {
        takeWords(label)
        guard var food = book(label).food(id) else { return }
        change(&food)
        food.lastVerified = now
        book(label).write(food)
        desks[label]?.foodSaved(id)
        await desks[label]?.settled()
    }

    /// The person deletes a food on a device: a mark stays.
    func delete(_ label: String, _ id: UUID) async {
        takeWords(label)
        book(label).ownFoods.removeAll { $0.id == id }
        book(label).deletedIDs.insert(id)
        desks[label]?.foodDeleted(id)
        await desks[label]?.settled()
    }

    /// The switch, on or off.
    func put(_ label: String, _ id: UUID, isIn: Bool) async {
        takeWords(label)
        if isIn { desks[label]?.share([id]) } else { desks[label]?.stopSharing(id) }
        await desks[label]?.settled()
    }

    /// The person's own sync brings everything of one device's foods to another: no act anywhere.
    func sync(_ from: String, to label: String) {
        book(label).ownFoods = book(from).ownFoods
        book(label).deletedIDs.formUnion(book(from).deletedIDs)
    }

    /// Puts a row on `label`'s shelf that no honest build of this one would write.
    func plant(_ label: String, _ kind: HouseholdKnownKind, _ item: HouseholdItemID, body: Data, format: UInt16 = HouseholdFormat.body,
               minReader: UInt16 = HouseholdFormat.reader) async throws {
        let phone = await house.phone(label), at = now.addingTimeInterval(1)
        let header = try await phone.session.edit { replica in
            HouseholdRowHeader(format: format, minReader: minReader, household: replica.household, kind: HouseholdRowKind(kind), item: item,
                               stamp: replica.clock.tick(now: at))
        }
        let draft = try HouseholdAuthoredDraft(header: header, author: phone.member, device: phone.identity.keys.signing, body: body)
        let row = try await phone.identity.sign(draft)
        try await phone.session.edit { try $0.commit(row) }
        _ = await phone.session.send(now: now)
    }

    // MARK: - What a device shows

    /// The names of the household's foods as `label` reads them, sorted.
    func names(_ label: String = "mike") -> [String] { desk(label).shelf.foods.values.map(\.shown.name).sorted() }

    /// The household's copy of a food, as `label` reads it.
    func row(_ id: UUID, _ label: String = "mike") -> HouseholdSharedFood? { desk(label).shelf.food(withID: id) }

    /// The name a device shows for an own food.
    func shownName(_ label: String, _ id: UUID) -> String? { desk(label).reader.shown(ofBook: id)?.food.name }

    /// The entry of a food on the page, by the id a meal points at.
    func entry(_ label: String, _ id: UUID) async -> HouseholdFoodEntry? { await listing(label).entries.first { $0.food.id == id } }

    func listing(_ label: String) async -> HouseholdFoodListing {
        var names: [HouseholdMemberID: String] = [:]
        for other in desks.keys.sorted() where other != "pad" { names[await member(other)] = other.capitalized }
        return desk(label).listing(names: names)
    }
}

/// Foods the tests scan and make.
enum PantryFixtures {
    static let scannedAt = Date(timeIntervalSince1970: 1_799_000_123)
    static let cerealCode = "0012345678905"

    static func scanned(_ name: String, protein: Int = 4, carbs: Int = 28, fat: Int = 3, serving: Double = 40, barcode: String = cerealCode,
                        sourceURL: String? = nil) -> FoodItem {
        FoodItem(name: name, brandSource: "Northfield Mills", servingSize: serving, servingUnit: "g", macros: Macros(protein: protein, carbs: carbs, fat: fat),
                 micronutrients: Micronutrients(fiber: 5, sodium: 120), category: "product", source: .openFoodFacts, dataType: .branded,
                 sourceURL: sourceURL.flatMap { URL(string: $0) }, servingDescription: "1 bowl", lastVerified: scannedAt, tags: ["label-scan"],
                 portions: [FoodPortion(amount: 1, unit: "cup", gramWeight: 55)], barcode: FoodBarcode.normalized(barcode))
    }

    static func byHand(_ name: String, protein: Int = 9, carbs: Int = 20, fat: Int = 6) -> FoodItem {
        FoodItem(name: name, brandSource: "Custom ingredient", servingSize: 130, servingUnit: "g", macros: Macros(protein: protein, carbs: carbs, fat: fat),
                 micronutrients: Micronutrients(), category: "custom ingredient", source: .manual, lastVerified: scannedAt, tags: ["recipe", "custom"])
    }
}
