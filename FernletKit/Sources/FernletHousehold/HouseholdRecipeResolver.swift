// HouseholdRecipeResolver.swift
// FernletHousehold
//
// Which copy of a recipe this device shows, and from where (household step 2d; plan section 7, "one resolver",
// and section 18's rules 6, 7 and 11): the person's own book, then their saved web recipes, then the household,
// read only for everybody else's.
//
// For an own shared recipe the book and the household may say different things: ``HouseholdRecipeMerge`` puts the two together,
// part by part, and everything here that shows, saves or publishes one asks for that. NOTHING HERE WRITES THE BOOK: the book
// takes what is shown at the person's next save there.

import FernletDomainModel
import Foundation

/// The person's own recipes, as the household's logic asks for them. The app's store is one; the tests have their
/// own. Read only: what has to be written comes back as a value for the store to write in an act of the person's.
@MainActor
public protocol HouseholdRecipeBookReading: AnyObject {
    /// A recipe of the person's own: the book's, else a saved web one.
    func ownRecipe(_ id: UUID) -> RecipeDefinition?
    /// Whether a recipe is a saved web one, not one of the book.
    func isSavedWebRecipe(_ id: UUID) -> Bool
    /// Every food of the person's own, as the book holds them: told apart from the last ones to know that nothing changed.
    var ownFoods: [FoodItem] { get }
    /// The ids of every recipe of the person's own.
    var ownRecipeIDs: Set<UUID> { get }
    /// A recipe with the foods it uses, and with a copy of each recipe it uses that is not in `sharedRecipes`.
    func content(of id: UUID, sharedRecipes: Set<UUID>) -> HouseholdRecipeContent?
    /// The foods with these ids, catalog rows included, as they are now.
    func foods(_ ids: Set<UUID>) -> [UUID: FoodItem]
    /// The ids of the recipes and foods this device knows were deleted: an id with a mark is never used again.
    var deletedIDs: Set<UUID> { get }
    /// The person's own photo of a recipe, made small enough for a row; `nil` for none.
    func photoToShare(of id: UUID) -> Data?
    /// Reads the saved web recipes again: an import of those rows alone does not reload the app.
    func readSavedRecipesAgain()
}

/// Where a recipe a screen shows comes from.
public nonisolated enum HouseholdRecipePlace: Equatable, Sendable {
    /// The person's own book.
    case book
    /// The person's saved web recipes.
    case saved
    /// The household only: somebody else's, or an own one this book does not hold.
    case household
}

/// The photo to show with a recipe.
public nonisolated enum HouseholdRecipePhoto: Equatable, Sendable {
    /// This device's own photo of the recipe with this id, if it has one.
    case own(UUID)
    /// The household's photo, kept under this digest (`HouseholdSession.photo(digest:)`).
    case household(Data)
    /// No photo.
    case none
}

/// A recipe as this device shows it.
public nonisolated struct HouseholdResolvedRecipe: Equatable, Sendable {
    /// Where it comes from.
    public let place: HouseholdRecipePlace
    /// The recipe with its foods. Read only for whoever is handed it: an edit goes through the store.
    public let content: HouseholdRecipeContent
    /// Its place in the household, when it is there.
    public let key: HouseholdRecipeKey?
    /// Who put it in ("Added by"), off the signed row; `nil` for one that is only this person's.
    public let addedBy: HouseholdMemberID?
    /// Whether the person may edit it here. Nobody may edit another member's: Edit becomes My version.
    public let mayEdit: Bool
    /// Whether somebody else wrote the words: marked so for AI and for screening, whatever the recipe says.
    public let isPeerSupplied: Bool
    /// The photo to show.
    public let photo: HouseholdRecipePhoto

    /// The recipe.
    public var recipe: RecipeDefinition { content.recipe }

    /// Makes one from its parts.
    public init(place: HouseholdRecipePlace, content: HouseholdRecipeContent, key: HouseholdRecipeKey? = nil,
                addedBy: HouseholdMemberID? = nil, mayEdit: Bool, isPeerSupplied: Bool, photo: HouseholdRecipePhoto) {
        self.place = place
        self.content = content
        self.key = key
        self.addedBy = addedBy
        self.mayEdit = mayEdit
        self.isPeerSupplied = isPeerSupplied
        self.photo = photo
    }
}

/// What the household says of an own recipe, as far as this device knows: the row, with what was done here and is not there
/// yet put over it.
nonisolated struct HouseholdTheirSide {
    /// The recipe.
    var content: HouseholdRecipeContent
    /// Its parts.
    var parts: HouseholdRecipeParts
    /// What parts were before.
    var old: [HouseholdPartEntry]
}

/// Resolves recipe ids for screens, plans, cooking and lines.
@MainActor
public struct HouseholdRecipeResolver {
    private let shelf: HouseholdRecipeShelf
    private let ledger: HouseholdRecipeLedger
    private let book: any HouseholdRecipeBookReading
    /// The words of an act that has not gone up, by the name they are kept under.
    private let words: @MainActor (String) -> HouseholdRecipeContent?
    private let cache: HouseholdShownCache?
    /// The book's ids of the recipes of this person that are in the household.
    let sharedBookIDs: Set<UUID>
    let ownRecipeIDs: Set<UUID>

    /// Makes a resolver over what the device holds now.
    public init(shelf: HouseholdRecipeShelf, ledger: HouseholdRecipeLedger, book: any HouseholdRecipeBookReading,
                words: @escaping @MainActor (String) -> HouseholdRecipeContent? = { _ in nil }) {
        self.init(shelf: shelf, ledger: ledger, book: book, words: words, cache: nil)
    }

    init(shelf: HouseholdRecipeShelf, ledger: HouseholdRecipeLedger, book: any HouseholdRecipeBookReading,
         words: @escaping @MainActor (String) -> HouseholdRecipeContent?, cache: HouseholdShownCache?) {
        self.cache = cache
        cache?.noteFoods(book.ownFoods)
        sharedBookIDs = Set(shelf.ownLive.map(\.bookID))
        ownRecipeIDs = book.ownRecipeIDs
        self.shelf = shelf
        self.ledger = ledger
        self.book = book
        self.words = words
    }

    /// The recipe `id` means here, or `nil` when no one's does.
    public func recipe(_ id: UUID) -> HouseholdResolvedRecipe? {
        if book.ownRecipe(id) != nil { return own(id) }
        guard let shared = shelf.recipe(withID: id) else { return nil }
        // An own recipe that was put back under another id is the one in the book.
        if shared.isMine, book.ownRecipe(shared.bookID) != nil { return own(shared.bookID) }
        return household(shared)
    }

    /// One of the household's, by whose it is.
    public func recipe(_ key: HouseholdRecipeKey) -> HouseholdResolvedRecipe? {
        guard let shared = shelf.recipes[key] else { return nil }
        if shared.isMine, book.ownRecipe(shared.bookID) != nil { return own(shared.bookID) }
        return household(shared)
    }

    /// The own shared recipe the book recipe `id` is, when it is in the household now.
    func shared(ofBook id: UUID) -> HouseholdSharedRecipe? {
        guard let row = shelf.own[shelf.item(ofBook: id)], row.isLive else { return nil }
        return row.recipe
    }

    /// Whether the item is in the household, or an act here says it will be.
    func isIn(_ item: HouseholdItemID) -> Bool {
        ledger.waiting(for: item)?.sharing?.shares ?? ledger.carried[item.hex]?.acts.sharing?.shares ?? (shelf.own[item]?.isLive == true)
    }

    /// The content of an own recipe as its screen shows it, and as every act on it starts (rule 2). The same with recipes
    /// switched off here: whoever's the household's are, the person's own are theirs, as they last left them.
    func shownContent(ofBook id: UUID) -> HouseholdRecipeContent? { shown(ofBook: id)?.content }

    /// The book's copy of an own recipe and the household's, put together (``HouseholdRecipeMerge``). One that is not in the
    /// household is the book's, unless `evenIfTakenOut` asks for it as it would come back.
    func shown(ofBook id: UUID, evenIfTakenOut: Bool = false) -> HouseholdMergedRecipe? {
        guard let recipe = book.ownRecipe(id), let mine = bookSide(recipe) else { return nil }
        let item = shelf.item(ofBook: id)
        guard isIn(item) || evenIfTakenOut else { return HouseholdMergedRecipe(content: mine.content) }
        guard !evenIfTakenOut, let cache, isAlone(recipe, item) else { return putTogether(mine, item, isOut: !isIn(item)) }
        return cache.shown(id, key: cacheKey(recipe, item)) { putTogether(mine, item, isOut: false) }
    }

    private func putTogether(_ mine: HouseholdBookSide, _ item: HouseholdItemID, isOut: Bool) -> HouseholdMergedRecipe {
        guard let theirs = theirSide(item) else { return HouseholdMergedRecipe(content: mine.content) }
        var known = HouseholdRecipeMerge.Known(agreed: ledger.agreed[item.hex] ?? HouseholdRecipeParts(), listed: theirs.old, remembered: ledger.old(item))
        if isOut { known.whenTakenOut = ledger.whenTakenOut(item, theirs: theirs.parts) }
        return HouseholdRecipeMerge.book(mine.content, parts: mine.parts, with: theirs.content.leavingOut(sharedBookIDs), theirParts: theirs.parts, known: known)
    }

    /// The book's copy of a recipe, taken apart.
    func bookSide(_ recipe: RecipeDefinition) -> HouseholdBookSide? {
        func make() -> HouseholdBookSide? {
            guard let content = book.content(of: recipe.id, sharedRecipes: sharedBookIDs)?.inOnePiece() else { return nil }
            return HouseholdBookSide(content: content, parts: HouseholdRecipeParts(content))
        }
        guard let cache, isAlone(recipe, nil) else { return make() }
        return cache.book(recipe, make: make)
    }

    /// What the household says of `item`, the acts of this device over it; `nil` where there is nothing to go by. Without
    /// those still waiting, it is what the next act starts from.
    func theirSide(_ item: HouseholdItemID, withWaiting: Bool = true) -> HouseholdTheirSide? {
        let row = shelf.own[item], carried = ledger.carried[item.hex]
        var out = row?.recipe.map { HouseholdTheirSide(content: $0.content, parts: $0.parts, old: $0.body.earlier) }
        if let carried, let act = carried.acts.text, carried.row != row?.rowDigest { put(act, over: &out, recipe: row?.recipe, isLive: row?.isLive == true) }
        if withWaiting, let act = ledger.waiting(for: item)?.text {
            put(act, over: &out, recipe: row?.recipe, isLive: row?.isLive == true && act.startedFrom != carried?.row)
        }
        return out
    }

    /// Puts the words of one act over what the household says, as carrying it out will.
    private func put(_ act: HouseholdTextAct, over side: inout HouseholdTheirSide?, recipe: HouseholdSharedRecipe?, isLive: Bool) {
        guard let said = words(act.words) else { return }
        guard let held = side else {
            side = HouseholdTheirSide(content: said, parts: HouseholdRecipeParts(said), old: [])
            return
        }
        var out = HouseholdTheirSide(content: said, parts: held.parts, old: held.old + act.between.compactMap { HouseholdPartEntry(token: $0) })
        if let base = act.base {
            let merged = HouseholdRecipeMerge.act(said, said: act.changed, base: base, with: held.content) { key in
                recipe?.body.changedAt(key).map { $0 <= HouseholdRecipeStep.floor(act.time(key)) } ?? true
            }
            out.content = merged.content
            out.old += merged.lost
        } else if isLive {
            // Shared from the other device too, with nothing known in common: that stands.
            return
        }
        out.parts = HouseholdRecipeParts(out.content)
        out.old += held.parts.differing(from: out.parts)
        side = out
    }

    /// Whether neither the book's recipe nor the household's uses another: only then is what it looks like kept.
    private func isAlone(_ recipe: RecipeDefinition, _ item: HouseholdItemID?) -> Bool {
        let row = item.flatMap { shelf.own[$0]?.recipe?.content }
        let lines = recipe.ingredients + (row?.recipe.ingredients ?? [])
        return recipe.components == nil && row?.blocks.isEmpty != false && !lines.contains { ownRecipeIDs.contains($0.foodItemId) }
    }

    private func cacheKey(_ recipe: RecipeDefinition, _ item: HouseholdItemID) -> HouseholdShownCache.Key {
        let row = shelf.own[item], waiting = ledger.waiting(for: item), carried = ledger.carried[item.hex]
        return HouseholdShownCache.Key(recipe: recipe, row: row?.rowDigest, isLive: row?.isLive == true,
                                       words: [carried?.acts.text?.words, waiting?.text?.words].compactMap { $0 }, shares: waiting?.sharing?.shares,
                                       oldTexts: ledger.oldTexts[item.hex] ?? [], agreed: ledger.agreed[item.hex])
    }

    /// What a save of the book's recipe `id` publishes: the book's words. The store brought the book up to what the person
    /// saw before it saved, so whatever differs now was typed.
    func contentToPublish(ofBook id: UUID) -> HouseholdRecipeContent? {
        book.ownRecipe(id).flatMap(bookSide)?.content
    }

    /// What sharing it publishes: what is shown, or, taken out before, the recipe as it last was with what the person changed
    /// in their book since.
    func contentToShare(ofBook id: UUID) -> HouseholdRecipeContent? {
        shown(ofBook: id, evenIfTakenOut: true)?.content
    }

    /// The person's recipes the household has or is about to have: every one an act may have to be written for.
    var ownToWatch: [(item: HouseholdItemID, bookID: UUID)] {
        let live = shelf.ownLive.map { (item: $0.key.item, bookID: $0.bookID) }
        let known = Set(live.map(\.item))
        let acts = ledger.carried.mapValues(\.acts).merging(ledger.waiting) { carried, waiting in
            var all = carried
            all.take(waiting)
            return all
        }
        let coming = acts.compactMap { hex, acts -> (item: HouseholdItemID, bookID: UUID)? in
            guard acts.sharing?.shares == true, let item = HouseholdHex.bytes(hex).flatMap({ HouseholdItemID($0) }),
                  !known.contains(item) else { return nil }
            return (item, acts.bookID ?? shelf.own[item]?.recipe?.bookID ?? item.uuid)
        }
        return live + coming.sorted { $0.item < $1.item }
    }

    /// `content` with today's numbers of each of the person's shared recipes it uses: the stand-in food the book holds of one
    /// may be as old as the book's copy of it.
    private func withTodaysNumbers(_ content: HouseholdRecipeContent) -> HouseholdRecipeContent {
        let used = content.usedIDs.intersection(sharedBookIDs)
        guard !used.isEmpty else { return content }
        let stands = used.compactMap { id in
            shownContent(ofBook: id).flatMap { child in RecipeFood.make(for: child.recipe, foodItems: child.foods).map { (id, $0) } }
        }
        return content.replacing(recipes: [:], foods: Dictionary(stands, uniquingKeysWith: { first, _ in first }))
    }

    private func own(_ id: UUID) -> HouseholdResolvedRecipe? {
        guard let content = shownContent(ofBook: id).map(withTodaysNumbers) else { return nil }
        let shared = shelf.isOn ? shared(ofBook: id) : nil
        return HouseholdResolvedRecipe(
            place: book.isSavedWebRecipe(id) ? .saved : .book, content: content, key: shared?.key, addedBy: shared?.key.author,
            mayEdit: shared?.isFromANewerFernlet != true, isPeerSupplied: content.recipe.isPeerSupplied,
            photo: photo(ofBook: id, shared: shared))
    }

    /// The row's photo, except while a photo chosen here has not gone up: rule 5, the newest own row carries it.
    private func photo(ofBook id: UUID, shared: HouseholdSharedRecipe?) -> HouseholdRecipePhoto {
        guard let shared, ledger.waiting(for: shared.key.item)?.photo == nil, ledger.carried[shared.key.item.hex]?.acts.photo == nil,
              let digest = shared.photoDigest else { return isPhotoTakenOff(shared) ? .none : .own(id) }
        return .household(digest)
    }

    /// Whether the person took the photo off, on whichever of their devices: this one's own picture of it is then an old one.
    private func isPhotoTakenOff(_ shared: HouseholdSharedRecipe?) -> Bool {
        guard let shared, shared.photoDigest == nil, shared.body.photoAt != nil else { return false }
        return ledger.waiting(for: shared.key.item)?.photo == nil && ledger.carried[shared.key.item.hex]?.acts.photo == nil
    }

    private func household(_ shared: HouseholdSharedRecipe) -> HouseholdResolvedRecipe {
        // With the recipes it uses that travel as items of their own, as they are now: their steps are there to
        // cook from, and their numbers are today's, not those of the day this one was shared.
        let content = shelf.others.content[shared.key] ?? HouseholdRecipeCopies.standingAlone(shared, in: shelf).replacing(recipes: [:], foods: [:])
        return HouseholdResolvedRecipe(
            place: .household, content: content, key: shared.key, addedBy: shared.key.author,
            mayEdit: shared.isMine && !shared.isFromANewerFernlet, isPeerSupplied: !shared.isMine,
            photo: shared.photoDigest.map(HouseholdRecipePhoto.household) ?? .none)
    }

    // MARK: - The household's recipes inside one's own

    /// The foods the household brings, for whoever looks one up by id: each recipe's own foods, its stand-in food for a line
    /// that uses it, and its products and foods (`products`). Supplied the way catalog rows are, and never stored (rule 11).
    /// Nothing that the person has themself, or that the catalog serves.
    ///
    /// ANYBODY CAN WRITE A ROW UNDER ANY ID. A product stands for a food inside a recipe, as the newer text of it, only where
    /// the same person wrote both; else the recipe keeps its own. This person's own recipes answer for their foods first. An
    /// id that two people's recipes use for different foods is nobody's, also where one of them shared a product under it.
    /// `open` is the recipe with something open over its page: what is saved or logged from it means its own foods, also where
    /// it was taken out or changed meanwhile.
    public func suppliedFoods(beside products: HouseholdFoodIndex = HouseholdFoodIndex(), open: HouseholdResolvedRecipe? = nil) -> [FoodItem] {
        let mine = ownFoodsOnlyTheHouseholdHas(), stands = standIns()
        var out = mine.merging(shelf.others.foods) { own, _ in own }
        var owners = shelf.others.owners.merging(mine.compactMapValues { _ in shelf.me }) { _, me in me }
        var disputed = shelf.others.disputed.subtracting(mine.keys)
        for food in open?.content.foods ?? [] where !food.source.isBundledReference && (!food.isRecipeFood || stands[food.id] == nil) {
            (out[food.id], owners[food.id]) = (food, open?.addedBy)
            disputed.remove(food.id)
        }
        // R2: bounded by the rows one phone holds.
        for product in products.foods where !disputed.contains(product.id) && (out[product.id] == nil || owners[product.id] == products.authors[product.id]) {
            out[product.id] = product
        }
        // A recipe's id means the recipe, whatever else was put in under it.
        return out.merging(stands) { _, stand in stand }.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// The foods of this person's own recipes that the household holds and their book does not, by id.
    private func ownFoodsOnlyTheHouseholdHas() -> [UUID: FoodItem] {
        let foods = shelf.recipes.values.filter { $0.isMine && !ownRecipeIDs.contains($0.bookID) }.sorted { $0.key < $1.key }.flatMap { household($0).content.foods }
        return Dictionary(foods.filter { !$0.source.isBundledReference && !$0.isRecipeFood }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The food each of the household's recipes is for a line that uses it, by the recipe's id: the same rule as a page and a
    /// plan, a line means whoever's recipe the id does.
    private func standIns() -> [UUID: FoodItem] {
        var out: [UUID: FoodItem] = [:]
        // R2: bounded by the rows one phone holds.
        for shared in shelf.recipes.values where shelf.answers(shared) && !(shared.isMine && ownRecipeIDs.contains(shared.bookID)) {
            let content = household(shared).content
            let stand = shelf.others.standIns[shared.key] ?? (shared.isMine ? RecipeFood.make(for: content.recipe, foodItems: content.foods) : nil)
            if let stand, !ownRecipeIDs.contains(stand.id) { out[stand.id] = stand }
        }
        return out
    }

    /// The names of the household's recipes among `ids` that are not the person's own.
    public func householdNames(_ ids: Set<UUID>) -> [UUID: String] {
        let named = ids.compactMap { id in
            book.ownRecipe(id) == nil ? shelf.recipe(withID: id).flatMap { $0.nameIsScreened ? nil : (id, $0.content.recipe.name) } : nil
        }
        return Dictionary(named, uniquingKeysWith: { first, _ in first })
    }

    /// The foods that this person's recipes in the household use, except the one being edited (`editing`): typing other
    /// numbers under the name of one makes a food of its own instead of changing it for everyone.
    public func foodsInSharedRecipes(except editing: UUID?) -> HouseholdSharedFoods {
        var out = HouseholdSharedFoods()
        // R2: bounded by this person's own rows.
        for recipe in ownToWatch {
            guard let used = theirSide(recipe.item)?.content.usedIDs else { continue }
            out.all.formUnion(used)
            if recipe.bookID != editing { out.keptApart.formUnion(used) }
        }
        return out
    }

    /// The person's own recipes that are in the household or on their way, by their ids in the book: whatever the switch says.
    public var ownInTheHousehold: [UUID] { ownToWatch.map(\.bookID) }
}
