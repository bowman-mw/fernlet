// HouseholdFoodTestFixtures.swift
// Fernlet
//
// The products, foods and people behind the products and foods screens' DEBUG test scenes (`HouseholdFoodTestScenes`): the
// approved drawings' samples. Maple Street; Mike holds the device, Rae and Sam share with him. DEBUG only.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import FoodCatalog
import Foundation
import StoreCore

/// The drawings' products and foods, and the household they are in.
enum HouseholdFoodFixtures {
    static let mike = HouseholdRecipeFixtures.mike, rae = HouseholdRecipeFixtures.rae, sam = HouseholdRecipeFixtures.sam
    /// The cereal's barcode: Rae's, Sam's and a version of the person's own all carry it.
    static let cerealCode = "4006381333931"

    private static func grams(_ protein: Double, _ carbs: Double, _ fat: Double) -> Macros {
        Macros(protein: Int(protein), carbs: Int(carbs), fat: Int(fat))
    }

    /// A product that was scanned.
    static func scanned(_ name: String, brand: String? = nil, serving: String, _ macros: (Double, Double, Double), code: String, source: FoodItemSource = .manual,
                        id: UUID = UUID()) -> FoodItem {
        FoodItem(id: id, name: name, brandSource: brand ?? "Custom ingredient", servingSize: 1, servingUnit: RecipeUnit.serving.rawValue,
                 macros: grams(macros.0, macros.1, macros.2), micronutrients: Micronutrients(), category: "custom ingredient", source: source,
                 servingDescription: serving, lastVerified: nil, tags: ["custom"], barcode: code)
    }

    /// A food made by hand.
    static func byHand(_ name: String, serving: String, _ macros: (Double, Double, Double)) -> FoodItem {
        FoodItem(name: name, brandSource: "Custom ingredient", servingSize: 1, servingUnit: RecipeUnit.serving.rawValue,
                 macros: grams(macros.0, macros.1, macros.2), micronutrients: Micronutrients(), category: "custom ingredient", source: .manual,
                 servingDescription: serving, lastVerified: nil, tags: ["recipe", "custom"])
    }

    /// A product read from a web page.
    static func web(_ name: String, brand: String, serving: String, _ macros: (Double, Double, Double)) -> FoodItem {
        FoodItem(name: name, brandSource: brand, servingSize: 1, servingUnit: RecipeUnit.serving.rawValue, macros: grams(macros.0, macros.1, macros.2),
                 micronutrients: Micronutrients(), category: "web product", source: .aiResolved, dataType: .branded,
                 sourceURL: URL(string: "https://northfieldmills.example/bar"), servingDescription: serving, lastVerified: nil, tags: ["northfieldmills.example", "web-import"])
    }

    static let cereal = scanned("Oat crunch cereal", brand: "Northfield Mills", serving: "40 g", (4, 28, 3), code: cerealCode, source: .openFoodFacts)
    static let samsCereal = scanned("Oat crunch cereal", brand: "Northfield Mills", serving: "45 g", (5, 31, 3), code: cerealCode)
    static let myCereal = scanned("Oat crunch cereal", brand: "Northfield Mills", serving: "50 g", (6, 33, 4), code: cerealCode)
    static let cheddar = scanned("Aged cheddar", serving: "28 g", (7, 1, 9), code: "96385074")
    static let beans = scanned("Black beans, low salt", serving: "½ cup", (7, 20, 0), code: "5901234123457")
    static let peanut = scanned("Crunchy peanut butter", serving: "2 tbsp", (8, 6, 16), code: "4012345678901", source: .openFoodFacts)
    static let oatMilk = scanned("Oat milk", serving: "1 cup", (3, 16, 5), code: "7350053850019")
    static let skyr = scanned("Skyr, plain", serving: "170 g", (19, 6, 0), code: "5690527101004")
    static let bar = scanned("Hazelnut oat bar", serving: "30 g", (4, 18, 7), code: "5012345678900")
    static let chiliBase = byHand("Grandma's chili base", serving: "½ cup", (2, 9, 4))
    static let sourdough = byHand("Sourdough, our loaf", serving: "50 g", (4, 25, 1))
    static let salsa = byHand("Salsa from the market", serving: "2 tbsp", (0, 2, 0))
    static let webCereal = web("Seed crackers", brand: "Northfield Mills", serving: "30 g", (4, 12, 9))
    static let webBar = web("Date and nut bar", brand: "Northfield Mills", serving: "35 g", (5, 20, 8))
    static let webMine = web("Protein granola", brand: "Hill Farm", serving: "45 g", (11, 24, 6))

    /// A product's web page, and what was read from it.
    static let page = ProductPagePreview(sourceURL: URL(string: "https://northfieldmills.example/bar") ?? URL(fileURLWithPath: "/"), title: "Hazelnut oat bar")
    static let read = ImportedFoodProduct(sourceURL: page.sourceURL, name: "Hazelnut oat bar", brand: "Northfield Mills", servingSize: "30 g",
                                          macros: grams(4, 28, 3), micronutrients: Micronutrients())

    // MARK: - The household

    static func key(_ food: FoodItem, by person: HouseholdAddedBy) -> HouseholdFoodKey {
        HouseholdFoodKey(author: person.member, item: HouseholdItemID(uuid: food.id))
    }

    /// `food` as `person` shares it.
    static func entry(_ food: FoodItem, by person: HouseholdAddedBy) -> HouseholdFoodEntry {
        var entry = HouseholdFoodEntry(food: food, kind: HouseholdFoodKind(of: food), isMine: person.isMe, isShared: true, mayEdit: person.isMe)
        entry.key = key(food, by: person)
        entry.addedBy = person
        return entry
    }

    /// `food` as one that is just the person's.
    static func just(_ food: FoodItem) -> HouseholdFoodEntry { HouseholdFoodEntry(food: food, kind: HouseholdFoodKind(of: food)) }

    /// Maple Street's, and what is just Mike's.
    static var entries: [HouseholdFoodEntry] {
        let samHasLeft = HouseholdAddedBy(member: sam.member, name: "Sam", isMe: false, hasLeft: false)
        return [entry(cheddar, by: sam), entry(beans, by: mike), entry(peanut, by: mike), entry(oatMilk, by: rae), entry(cereal, by: rae), entry(samsCereal, by: sam),
                entry(chiliBase, by: samHasLeft), entry(sourdough, by: mike), entry(webCereal, by: rae), entry(webBar, by: mike),
                just(skyr), just(bar), just(salsa), just(webMine)]
    }

    static func board(_ entries: [HouseholdFoodEntry] = HouseholdFoodFixtures.entries) -> HouseholdFoodBoard {
        var board = HouseholdFoodBoard()
        board.household = "Maple Street"
        board.device = HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true).thisWord
        board.looks = HouseholdRecipeFixtures.board().looks
        board.listing = listing(entries)
        return board
    }

    /// The listing of `entries`, by name, with each person's count.
    static func listing(_ entries: [HouseholdFoodEntry]) -> HouseholdFoodListing {
        var listing = HouseholdFoodListing()
        listing.isOn = true
        listing.me = mike
        listing.entries = entries.sorted { ($0.food.name, $0.addedBy?.name ?? "") < ($1.food.name, $1.addedBy?.name ?? "") }
        listing.people = [mike, rae, sam].map { person in HouseholdRecipePerson(addedBy: person, count: entries.filter { $0.addedBy?.member == person.member }.count) }
        return listing
    }

    // MARK: - A version

    static func original(isThere: Bool = true) -> HouseholdFoodOriginal {
        HouseholdFoodOriginal(key: key(cereal, by: rae), name: cereal.name, addedBy: rae, food: isThere ? cereal : nil)
    }

    /// Mike's version of Rae's cereal, with what changed in hers.
    static func version(isThere: Bool = true, changed: [HouseholdFoodField] = []) -> HouseholdFoodEntry {
        var entry = entry(myCereal, by: mike)
        entry.versionOf = original(isThere: isThere)
        guard !changed.isEmpty else { return entry }
        var now = cereal
        now.macros.protein = 6
        if changed.contains(.carbs) { now.macros.carbs = 30 }
        if changed.contains(.name) { now.name = "Oat crunch cereal, new recipe" }
        entry.originalChanged = HouseholdFoodOffer(bookID: myCereal.id, original: key(cereal, by: rae), was: cereal, now: now,
                                                   changes: changed.map { HouseholdFoodChange(field: $0, comesAlong: $0 != .carbs) })
        return entry
    }

    /// The board with Mike's version in it, linked from Rae's.
    static func boardWithVersion(_ version: HouseholdFoodEntry = version()) -> HouseholdFoodBoard {
        var all = entries
        if version.versionOf?.isThere == false { all.removeAll { $0.food.id == cereal.id } }
        for index in all.indices where all[index].food.id == cereal.id { all[index].versions = [key(myCereal, by: mike)] }
        return board(all + [version])
    }

    /// What the editor opens with for a version of Rae's cereal.
    static func draft() -> HouseholdFoodVersionDraft {
        var food = cereal
        food.id = UUID()
        var draft = HouseholdFoodDraft(food)
        draft.serving = "50 g"
        (draft.protein, draft.carbs, draft.fat) = (6, 33, 4)
        return HouseholdFoodVersionDraft(original: key(cereal, by: rae), source: entry(cereal, by: rae),
                                         link: HouseholdFoodLink(original: key(cereal, by: rae), now: cereal), draft: draft)
    }
}

/// A staged household's foods, changed by the buttons as the real ones would be, so that a UI test can go through a whole
/// path: share, take out, edit, delete, a version, an answer, a report. Nothing is sent or kept.
@MainActor
final class HouseholdFoodSceneKitchen {
    private weak var store: FernletStore?

    init(_ store: FernletStore) { self.store = store }

    private var entries: [HouseholdFoodEntry] { store?.household.foods.listing.entries ?? [] }

    /// Puts `entries` on the screens, and what is somebody else's where a scan and a search look.
    func show(_ entries: [HouseholdFoodEntry]) {
        guard let store else { return }
        var board = store.household.foods
        let unreadable = board.listing.unreadable
        board.listing = HouseholdFoodFixtures.listing(entries)
        board.listing.unreadable = unreadable
        store.household.showFoods(board)
        supply()
    }

    func supply() {
        guard let store, store.household.foods.isOn else { return }
        store.foodCatalog.setHouseholdFoods(entries.filter { !$0.isMine }.map(\.food))
    }

    /// A food saved on the scene's own screens is in the household, as a scan's and one added by hand are.
    func takeInNewFoods(since known: Set<UUID>) {
        let here = Set(entries.map(\.food.id))
        let new = (store?.foodItems ?? []).filter { !known.contains($0.id) && !here.contains($0.id) && !$0.source.isBundledReference }
        if !new.isEmpty { show(entries + new.map { HouseholdFoodFixtures.entry($0, by: HouseholdFoodFixtures.mike) }) }
    }

    private func change(_ id: UUID, _ edit: (inout HouseholdFoodEntry) -> Void) {
        var all = entries
        for index in all.indices where all[index].food.id == id { edit(&all[index]) }
        show(all)
    }

    private func setShared(_ id: UUID, _ isShared: Bool) {
        change(id) { entry in
            entry.isShared = isShared
            entry.addedBy = isShared ? HouseholdFoodFixtures.mike : nil
            entry.key = isShared ? HouseholdFoodFixtures.key(entry.food, by: HouseholdFoodFixtures.mike) : nil
        }
    }

    /// The staged household's actions.
    func actions() -> HouseholdFoodActions {
        var actions = HouseholdFoodActions.inert
        actions.setShared = { self.setShared($0, $1) }
        actions.putInAll = { kinds in for kind in kinds { self.store?.household.foods.listing.justMine(kind).forEach { self.setShared($0, true) } } }
        actions.editDraft = { id in self.entries.first { $0.food.id == id && $0.isMine && $0.mayEdit }.map { HouseholdFoodDraft($0.food) } }
        actions.save = { draft, shares in
            guard let food = draft.food else { return nil }
            self.change(food.id) { $0.food = food }
            if let shares { self.setShared(food.id, shares) }
            return food
        }
        actions.versionDraft = { key in
            guard let source = self.store?.household.foods.entry(key) else { return nil }
            var food = source.food
            food.id = UUID()
            return HouseholdFoodVersionDraft(original: key, source: source, link: HouseholdFoodLink(original: key, now: source.food), draft: HouseholdFoodDraft(food))
        }
        actions.saveVersion = { version, shares in self.save(version, shares: shares ?? true) }
        actions.delete = { id in
            self.show(self.entries.filter { $0.food.id != id })
            return true
        }
        actions.keepMine = { id in self.change(id) { $0.originalChanged = nil } }
        actions.useItHereToo = { id in
            self.change(id) { entry in
                if let now = entry.originalChanged?.now { entry.food.macros = now.macros }
                entry.originalChanged = nil
            }
            return true
        }
        actions.shareChange = { question in self.change(question.bookID) { $0.question = nil } }
        actions.leaveChange = { question in self.change(question.bookID) { $0.question = nil } }
        actions.report = { key, _ in self.show(self.entries.filter { $0.addedBy?.member != key.author }) }
        return actions
    }

    private func save(_ version: HouseholdFoodVersionDraft, shares: Bool) -> FoodItem? {
        guard let food = version.draft.food else { return nil }
        var entry = shares ? HouseholdFoodFixtures.entry(food, by: HouseholdFoodFixtures.mike) : HouseholdFoodFixtures.just(food)
        entry.versionOf = version.source.map { HouseholdFoodOriginal(key: version.original, name: $0.food.name, addedBy: $0.addedBy ?? HouseholdFoodFixtures.rae, food: $0.food) }
        var all = entries
        for index in all.indices where all[index].key == version.original { all[index].versions += entry.key.map { [$0] } ?? [] }
        show(all + [entry])
        return food
    }
}
#endif
