// HouseholdRecipeResolver.swift
// FernletHousehold
//
// Which copy of a recipe this device shows, and from where (household step 2d; plan section 7, "one resolver",
// and section 18's rules 6, 7 and 11): the person's own book, then their saved web recipes, then the household,
// read only for everybody else's.
//
// For an own shared recipe the book may hold an old copy, or one an older Fernlet stripped. The row is shown when
// the book's text is the row's, or one it had before; otherwise the book's is. NOTHING HERE WRITES THE BOOK: the
// book takes the row at the person's next own save there, as ``HouseholdRecipeMerge`` puts the two together.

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

/// Which of an own shared recipe's two copies this device shows.
public nonisolated enum HouseholdShownCopy: Equatable, Sendable {
    /// The row's: the book holds the same text, one the row had before, or no recipe.
    case row
    /// The book's: text the household does not have.
    case book
}

/// Puts a row and the book's copy of the same recipe together (rule 6).
public nonisolated enum HouseholdRecipeMerge {
    /// The row's recipe as this person's book holds it: the private notes, the picture link, whether a web
    /// picture may be fetched, where the link came from and when it was made are the book's. Nothing of an own
    /// recipe becomes supplied by somebody else by having been in the household.
    public static func merged(_ row: HouseholdRecipeContent, into book: RecipeDefinition) -> HouseholdRecipeContent {
        var out = row
        out.recipe.id = book.id
        out.recipe.notes = book.notes
        out.recipe.parentRecipeID = book.parentRecipeID
        out.recipe.createdAt = book.createdAt
        out.recipe.webImport?.imageURLString = book.webImport?.imageURLString
        out.recipe.webImport?.webImageSuppressed = book.webImport?.webImageSuppressed
        out.recipe.webImport?.sourceIsPeerSupplied = book.webImport?.sourceIsPeerSupplied
        // That somebody else wrote its words is never taken off by a row that does not say so.
        if book.isPeerSupplied { out.recipe.markPeerSupplied() }
        return out
    }

    /// Which copy is shown of an own shared recipe.
    public static func shown(_ shared: HouseholdSharedRecipe, book: HouseholdRecipeContent?,
                             ledger: HouseholdRecipeLedger) -> HouseholdShownCopy {
        guard let book else { return .row }
        return isKnown(HouseholdTextDigest(text: book), to: shared, ledger: ledger) ? .row : .book
    }

    /// Whether a text is the row's, or one the row had before, as far as this device knows.
    static func isKnown(_ text: HouseholdTextDigest, to shared: HouseholdSharedRecipe, ledger: HouseholdRecipeLedger) -> Bool {
        text == shared.text || shared.body.earlierTexts.contains(text) || ledger.isOld(text, item: shared.key.item)
    }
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
    private let ownRecipeIDs: Set<UUID>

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

    /// The content of an own recipe as its screen shows it, and as every act on it starts (rule 2): the words of an act
    /// made here that has not gone up, else the row's put together with the book's, else the book's. The same with
    /// recipes switched off here: whoever's the household's are, the person's own are theirs, as they last left them.
    func shownContent(ofBook id: UUID) -> HouseholdRecipeContent? {
        guard let recipe = book.ownRecipe(id) else { return nil }
        guard let cache, let key = cacheKey(recipe) else { return makeShownContent(recipe) }
        return cache.content(id, key: key) { makeShownContent(recipe) }
    }

    /// What the shown content of `recipe` is made of; nil for one that uses another recipe, which is worked out each time.
    private func cacheKey(_ recipe: RecipeDefinition) -> HouseholdShownCache.Key? {
        let item = shelf.item(ofBook: recipe.id), row = shelf.own[item]
        let lines = recipe.ingredients + (row?.recipe?.content.recipe.ingredients ?? [])
        guard row?.recipe?.content.blocks.isEmpty != false, !lines.contains(where: { ownRecipeIDs.contains($0.foodItemId) }) else { return nil }
        let acts = ledger.waiting(for: item)
        return HouseholdShownCache.Key(recipe: recipe, row: row?.rowDigest, isLive: row?.isLive == true, words: acts?.text?.words,
                                       shares: acts?.sharing?.shares, oldTexts: ledger.oldTexts[item.hex]?.count ?? 0)
    }

    /// Whether the book was found to hold what is shown of `recipe`, with nothing changed since.
    func bookIsAsShown(_ recipe: RecipeDefinition) -> Bool {
        guard let cache, let key = cacheKey(recipe) else { return false }
        return cache.bookIsAsShown(recipe.id, key: key)
    }

    /// Notes that the book holds what is shown of `recipe`.
    func noteBookIsAsShown(_ recipe: RecipeDefinition) {
        guard let cache, let key = cacheKey(recipe) else { return }
        cache.noteBookIsAsShown(recipe.id, key: key)
    }

    private func makeShownContent(_ recipe: RecipeDefinition) -> HouseholdRecipeContent? {
        let id = recipe.id
        if let mine = waitingWords(shelf.item(ofBook: id)) { return HouseholdRecipeMerge.merged(mine, into: recipe) }
        let held = book.content(of: id, sharedRecipes: sharedBookIDs)
        guard let shared = shared(ofBook: id), HouseholdRecipeMerge.shown(shared, book: held, ledger: ledger) == .row else { return held }
        return HouseholdRecipeMerge.merged(shared.content, into: recipe)
    }

    /// The words waiting to go up for `item`; none once it was taken out here.
    private func waitingWords(_ item: HouseholdItemID) -> HouseholdRecipeContent? {
        guard let acts = ledger.waiting(for: item), acts.sharing?.shares != false else { return nil }
        return acts.text.flatMap { words($0.words) }
    }

    /// What a save, a deletion or a sharing of the book's recipe `id` publishes: the book's words, which the store brought
    /// up to what the person saw before it saved, with two things the book alone can't know. A recipe inside this one is
    /// the household's copy of it, not this book's, which may be old: what the person does to it here is written into
    /// that copy by its own act. And a recipe that is shared again while the book holds a text it had before comes back
    /// as it last was.
    func contentToPublish(ofBook id: UUID) -> HouseholdRecipeContent? {
        guard let recipe = book.ownRecipe(id), let held = book.content(of: id, sharedRecipes: sharedBookIDs.subtracting([id])) else { return nil }
        let item = shelf.item(ofBook: id)
        if let mine = waitingWords(item) { return held.takingBlocks(of: mine) }
        guard let row = shelf.own[item], let last = row.recipe else { return held }
        if row.isLive { return held.takingBlocks(of: last.content) }
        let text = HouseholdTextDigest(text: held)
        guard text != last.text, HouseholdRecipeMerge.isKnown(text, to: last, ledger: ledger) else { return held }
        return HouseholdRecipeMerge.merged(last.content, into: recipe).leavingOut(sharedBookIDs)
    }

    /// The person's recipes the household has or is about to have: every one an act may have to be written for.
    var ownToWatch: [(item: HouseholdItemID, bookID: UUID)] {
        let live = shelf.ownLive.map { (item: $0.key.item, bookID: $0.bookID) }
        let known = Set(live.map(\.item))
        let waiting = ledger.waiting.compactMap { hex, acts -> (item: HouseholdItemID, bookID: UUID)? in
            guard acts.sharing?.shares == true, let item = HouseholdHex.bytes(hex).flatMap({ HouseholdItemID($0) }),
                  !known.contains(item) else { return nil }
            return (item, acts.bookID ?? shelf.own[item]?.recipe?.bookID ?? item.uuid)
        }
        return live + waiting.sorted { $0.item < $1.item }
    }

    private func own(_ id: UUID) -> HouseholdResolvedRecipe? {
        guard let content = shownContent(ofBook: id) else { return nil }
        let shared = shelf.isOn ? shared(ofBook: id) : nil
        return HouseholdResolvedRecipe(
            place: book.isSavedWebRecipe(id) ? .saved : .book, content: content, key: shared?.key, addedBy: shared?.key.author,
            mayEdit: shared?.isFromANewerFernlet != true, isPeerSupplied: content.recipe.isPeerSupplied,
            photo: photo(ofBook: id, shared: shared))
    }

    /// The row's photo, except while a photo chosen here has not gone up: rule 5, the newest own row carries it.
    private func photo(ofBook id: UUID, shared: HouseholdSharedRecipe?) -> HouseholdRecipePhoto {
        guard let shared, ledger.waiting(for: shared.key.item)?.photo == nil, let digest = shared.photoDigest else { return .own(id) }
        return .household(digest)
    }

    private func household(_ shared: HouseholdSharedRecipe) -> HouseholdResolvedRecipe {
        // With the recipes it uses that travel as items of their own, as they are now: their steps are there to
        // cook from, and their numbers are today's, not those of the day this one was shared.
        let content = HouseholdRecipeCopies.standingAlone(shared, in: shelf).replacing(recipes: [:], foods: [:])
        return HouseholdResolvedRecipe(
            place: .household, content: content, key: shared.key, addedBy: shared.key.author,
            mayEdit: shared.isMine && !shared.isFromANewerFernlet, isPeerSupplied: !shared.isMine,
            photo: shared.photoDigest.map(HouseholdRecipePhoto.household) ?? .none)
    }

    // MARK: - The household's recipes inside one's own

    /// The foods the household's recipes bring, for whoever looks one up by id: each recipe's own foods, and its
    /// stand-in food for a line that uses it. Supplied the way catalog rows are, and never stored (rule 11). Nothing
    /// that the person has themself, or that the catalog serves.
    public func suppliedFoods() -> [FoodItem] {
        let own = book.ownRecipeIDs
        var out: [UUID: FoodItem] = [:], owners: [UUID: HouseholdMemberID] = [:], disputed: Set<UUID> = []
        // R2: bounded by the rows one phone holds.
        for shared in shelf.recipes.values.sorted(by: { $0.key < $1.key }) where !(shared.isMine && own.contains(shared.bookID)) {
            let content = household(shared).content
            for food in content.foods where !food.source.isBundledReference && !food.isRecipeFood {
                guard let owner = owners[food.id] else {
                    out[food.id] = food
                    owners[food.id] = shared.key.author
                    continue
                }
                // Two people's foods under one id: neither answers for the other. Each recipe's own page reads its own.
                if owner != shared.key.author, out[food.id] != food { disputed.insert(food.id) }
            }
            // The same rule as a page and a plan: a line means whoever's recipe the id does.
            if shelf.answers(shared), let stand = RecipeFood.make(for: content.recipe, foodItems: content.foods), !own.contains(stand.id) {
                out[stand.id] = stand
            }
        }
        for id in disputed where shelf.recipe(withID: id) == nil { out[id] = nil }
        return out.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// The names of the household's recipes among `ids` that are not the person's own.
    public func householdNames(_ ids: Set<UUID>) -> [UUID: String] {
        let named = ids.compactMap { id in
            book.ownRecipe(id) == nil ? shelf.recipe(withID: id).map { (id, $0.content.recipe.name) } : nil
        }
        return Dictionary(named, uniquingKeysWith: { first, _ in first })
    }

    /// The foods that this person's recipes in the household use, except the one being edited (`editing`): typing other
    /// numbers under the name of one makes a food of its own instead of changing it for everyone.
    public func foodsInSharedRecipes(except editing: UUID?) -> Set<UUID> {
        shelf.ownLive.filter { $0.bookID != editing }.reduce(into: Set<UUID>()) { $0.formUnion($1.content.usedIDs) }
    }
}
