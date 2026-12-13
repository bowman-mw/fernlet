import FernletDomainModel
import FernletHousehold
import FoodCatalog
import Foundation

// The recipe book's show / sort / search / grouping rules (game-feel item 5, review page
// `Rg2AnDCS4BJo8h9ULevfxu`, draft 3, approved by the owner 2026-12-02: "Approve with my picks"). Pure
// values, so `RecipeBookFilterTests` holds them; the book's views only draw what these return.

/// Which of the recipe book's three lists an item belongs to: today's "Your recipes", "Saved from web"
/// and "Imported products", in that order.
nonisolated enum RecipeBookKind: String, CaseIterable, Identifiable, Sendable {
    case yours, web, products

    var id: String { rawValue }
}

/// What the book shows (the filter panel's Show): everything, or one kind. Stored per device by its raw
/// value (`recipeBook.show`), so the raw values are frozen.
nonisolated enum RecipeBookShow: String, CaseIterable, Identifiable, Sendable {
    case all, yours, web, products

    var id: String { rawValue }

    /// The one kind shown, or nil for All.
    var kind: RecipeBookKind? {
        switch self {
        case .all: nil
        case .yours: .yours
        case .web: .web
        case .products: .products
        }
    }
}

/// How the book orders what it shows (the filter panel's Sort). By type groups All under a sign per
/// kind; on a single kind it reads as A–Z. Stored per device by its raw value (`recipeBook.sort`), so the
/// raw values are frozen.
nonisolated enum RecipeBookSort: String, CaseIterable, Identifiable, Sendable {
    case byType, alphabetical, newest

    var id: String { rawValue }

    /// The sorts the panel offers while `show` is chosen: By type only on All.
    static func choices(for show: RecipeBookShow) -> [RecipeBookSort] {
        show == .all ? allCases : [.alphabetical, .newest]
    }
}

/// One item of the book as the rules see it: which kind, its name, the other words a search reaches
/// (a product's brand, a recipe's ingredients) and when it was added.
nonisolated struct RecipeBookEntry: Identifiable, Equatable, Sendable {
    /// Unique across the three kinds (a recipe can sit in both recipe stores).
    var id: String { "\(kind.rawValue)-\(itemID.uuidString)" }
    /// The recipe's or product's own id.
    let itemID: UUID
    let kind: RecipeBookKind
    let name: String
    /// What else a search matches: a product's brand, a manual recipe's ingredient names, a web
    /// recipe's ingredient lines.
    var otherTerms: [String] = []
    /// When it was added, for Newest first.
    var addedAt: Date = .distantPast
    /// Whose it is, in a household (step 2d); nil for what is just the person's, and for a saved product where the household's
    /// products don't show (step 2e).
    var author: RecipeBookAuthor?
    /// A saved product the person's household knows of (step 2e): without an ``author`` it is then really just theirs.
    var isAHouseholdsProduct = false
    /// The group of copies kept from a household it is in, newest household first.
    var copyGroup: Int?
}

/// One run of tiles: a kind's group under its sign, the copies of one household under theirs, or the whole flat grid
/// (both nil).
nonisolated struct RecipeBookGroup: Identifiable, Equatable, Sendable {
    /// The group's kind; nil for the one flat grid.
    let kind: RecipeBookKind?
    let entries: [RecipeBookEntry]
    /// The group of copies this is ("From Maple Street"), by its place among the households left.
    var copyGroup: Int?

    var id: String { copyGroup.map { "copies-\($0)" } ?? kind?.rawValue ?? "all" }
}

/// The book's Show and Sort, and what they make of the book's items and the search query.
nonisolated struct RecipeBookFilter: Equatable, Sendable {
    var show: RecipeBookShow = .all
    var sort: RecipeBookSort = .byType
    /// Whose recipes, in a household (step 2d). Not remembered.
    var addedBy: RecipeBookAddedBy = .anyone

    /// All, by type: the book as it has always been ordered, and the state Clear returns to.
    static let standard = RecipeBookFilter()

    /// The sort in force: By type on a single kind reads as A–Z.
    var effectiveSort: RecipeBookSort {
        show != .all && sort == .byType ? .alphabetical : sort
    }

    /// Whether the book draws a sign per kind (All, by type) rather than one flat grid.
    var isGrouped: Bool { show == .all && sort == .byType }

    /// Whether anything other than All by type is chosen: the button fills and the state line shows.
    var isFiltered: Bool { show != .all || sort != .byType || addedBy != .anyone }

    /// The runs of tiles to draw for `entries` and the search `query` (already trimmed by the caller or
    /// not; it is trimmed here). Grouped: one group per kind that has items, in kind order, each A–Z.
    /// Otherwise one flat group (none when nothing is left). Within each run, name matches come before
    /// matches on other words.
    func groups(of entries: [RecipeBookEntry], query: String) -> [RecipeBookGroup] {
        let shown = Self.matching(entries.filter { (show.kind == nil || $0.kind == show.kind) && addedBy.shows($0) }, query: query)
        guard !shown.isEmpty else { return [] }
        guard isGrouped else {
            return [RecipeBookGroup(kind: nil, entries: Self.ordered(shown, by: effectiveSort))]
        }
        // Today's groups, with the copies of each household left between the person's own and the web's (step 2d).
        return RecipeBookKind.allCases.flatMap { kind in
            let run = shown.filter { $0.entry.kind == kind && $0.entry.copyGroup == nil }
            let own = run.isEmpty ? [] : [RecipeBookGroup(kind: kind, entries: Self.ordered(run, by: .alphabetical))]
            return kind == .yours ? own + Self.copies(in: shown) : own
        }
    }

    /// One group for each household whose copies are among `shown`.
    private static func copies(in shown: [Match]) -> [RecipeBookGroup] {
        Set(shown.compactMap(\.entry.copyGroup)).sorted().map { index in
            RecipeBookGroup(kind: nil, entries: ordered(shown.filter { $0.entry.copyGroup == index }, by: .alphabetical),
                            copyGroup: index)
        }
    }

    /// How many items of each kind the query leaves (the panel's counts and the signs' numbers).
    static func counts(of entries: [RecipeBookEntry], query: String) -> [RecipeBookKind: Int] {
        matching(entries, query: query).reduce(into: [:]) { counts, match in counts[match.entry.kind, default: 0] += 1 }
    }

    /// Whether `entry` matches `query`: 0 when its name does, 1 when only another word does, nil when
    /// nothing does. An empty query matches everything by name.
    static func matchRank(of entry: RecipeBookEntry, query: String) -> Int? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        if entry.name.localizedCaseInsensitiveContains(trimmed) { return 0 }
        let other = entry.otherTerms.prefix(400).contains { $0.localizedCaseInsensitiveContains(trimmed) }
        return other ? 1 : nil
    }

    /// The kinds folded away, read from their stored form (`recipeBook.foldedGroups`: raw values
    /// joined by commas). Unknown words are skipped.
    static func foldedKinds(from stored: String) -> Set<RecipeBookKind> {
        Set(stored.split(separator: ",").prefix(8).compactMap { RecipeBookKind(rawValue: String($0)) })
    }

    /// The word that folds the copies kept from households, beside the kinds' raw values (step 2d).
    static let foldedCopies = "copies"

    /// Whether the copies' groups are folded away, read from the same stored form.
    static func foldsCopies(_ stored: String) -> Bool {
        stored.split(separator: ",").prefix(8).contains { $0 == foldedCopies }
    }

    /// The stored form of `kinds` with the copies' groups folded or not.
    static func storedFolds(_ kinds: Set<RecipeBookKind>, copies: Bool) -> String {
        [storedFoldedKinds(kinds), copies ? foldedCopies : ""].filter { !$0.isEmpty }.joined(separator: ",")
    }

    /// The stored form of `kinds`, in kind order so the same set always stores the same text.
    static func storedFoldedKinds(_ kinds: Set<RecipeBookKind>) -> String {
        RecipeBookKind.allCases.filter(kinds.contains).map(\.rawValue).joined(separator: ",")
    }

    /// One entry with its match rank.
    private struct Match {
        let entry: RecipeBookEntry
        let rank: Int
    }

    /// The entries `query` matches, each with its rank.
    private static func matching(_ entries: [RecipeBookEntry], query: String) -> [Match] {
        entries.compactMap { entry in matchRank(of: entry, query: query).map { Match(entry: entry, rank: $0) } }
    }

    /// `matches` in `sort` order, name matches first.
    private static func ordered(_ matches: [Match], by sort: RecipeBookSort) -> [RecipeBookEntry] {
        matches.sorted { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if sort == .newest, lhs.entry.addedAt != rhs.entry.addedAt { return lhs.entry.addedAt > rhs.entry.addedAt }
            let order = lhs.entry.name.localizedCaseInsensitiveCompare(rhs.entry.name)
            return order == .orderedSame ? lhs.entry.id < rhs.entry.id : order == .orderedAscending
        }
        .map(\.entry)
    }
}

/// The book's items read once per drawing: the three stores as entries, plus lookups back from an
/// entry to its recipe or product, and the food index the tiles' main ingredient is resolved through.
nonisolated struct RecipeBookCatalog {
    let entries: [RecipeBookEntry]
    let manualRecipes: [UUID: RecipeDefinition]
    let savedRecipes: [UUID: RecipeDefinition]
    let products: [UUID: FoodItem]
    /// Every food by id, for ingredient names and the main ingredient.
    let foods: [UUID: FoodItem]
    /// The household's recipes (step 2d); empty without one.
    let household: HouseholdRecipeBoard
    /// Its products and foods (step 2e); empty without one.
    let sharedFoods: HouseholdFoodBoard

    init(recipes: [RecipeDefinition], savedRecipes: [RecipeDefinition], products: [FoodItem], foodItems: [FoodItem],
         household: HouseholdRecipeBoard = HouseholdRecipeBoard(), sharedFoods: HouseholdFoodBoard = HouseholdFoodBoard()) {
        self.household = household
        self.sharedFoods = sharedFoods
        // The person's own as they last left it on any of their devices, and everybody else's beside them.
        let products = products.map { sharedFoods.entry($0.id)?.food ?? $0 } + sharedFoods.othersImportedProducts.map(\.food)
        let others = household.fromOthers.compactMap { household.shown[$0.recipeID] }
        let foods = RecipeTileModel.foodIndex(foodItems).merging(household.suppliedFoods) { own, _ in own }
        self.foods = foods
        // The person's own as they last left it on any of their devices, and everybody else's beside them.
        let recipes = recipes.map { household.shown[$0.id]?.recipe ?? $0 } + others.map(\.recipe).filter { !$0.isWebImport }
        let savedRecipes = savedRecipes.map { household.shown[$0.id]?.recipe ?? $0 } + others.map(\.recipe).filter(\.isWebImport)
        manualRecipes = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.savedRecipes = Dictionary(savedRecipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.products = Dictionary(products.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        entries = recipes.map { Self.entry($0, kind: .yours, foods: foods, household: household) }
            + savedRecipes.map { Self.entry($0, kind: .web, foods: foods, household: household) }
            + products.map { Self.entry($0, sharedFoods: sharedFoods) }
    }

    /// A saved product as an entry, with whose it is.
    private static func entry(_ product: FoodItem, sharedFoods: HouseholdFoodBoard) -> RecipeBookEntry {
        let shown = sharedFoods.entry(product.id)
        return RecipeBookEntry(itemID: product.id, kind: .products, name: shown.map(HouseholdFoodWording.name) ?? product.name,
                               otherTerms: product.brandSource.map { [$0] } ?? [], addedAt: product.lastVerified ?? .distantPast,
                               author: sharedFoods.tag(product.id).map { .member($0.member) }, isAHouseholdsProduct: shown != nil)
    }

    /// Whether the book holds nothing at all (no recipes, saved recipes or products).
    var isEmpty: Bool { entries.isEmpty }

    /// The recipe behind a recipe entry; nil for a product or a recipe gone since.
    func recipe(for entry: RecipeBookEntry) -> RecipeDefinition? {
        switch entry.kind {
        case .yours: manualRecipes[entry.itemID]
        case .web: savedRecipes[entry.itemID]
        case .products: nil
        }
    }

    /// A recipe as an entry: its ingredients' food names, English and as drawn, and a web recipe's ingredient lines.
    private static func entry(_ recipe: RecipeDefinition, kind: RecipeBookKind, foods: [UUID: FoodItem],
                              household: HouseholdRecipeBoard) -> RecipeBookEntry {
        let items = recipe.ingredients.prefix(200).compactMap { foods[$0.foodItemId] }
        let names = items.map(\.name)
        // A search finds a food by the name drawn too, in the app's language (``FoodNames``).
        let drawn = items.filter { FoodNames.shown($0) != $0.name }.map { FoodNames.shown($0) }
        let lines = recipe.webImport?.ingredientLines ?? []
        let name = household.entry(recipe.id).map(HouseholdRecipeBoard.name) ?? recipe.name
        return RecipeBookEntry(itemID: recipe.id, kind: kind, name: name, otherTerms: names + drawn + lines,
                               addedAt: recipe.createdAt, author: household.author(recipe.id), copyGroup: household.copy(recipe.id)?.group)
    }
}

/// A recipe a book tile opened: its id and the store half that owns it (`isSaved`: saved from web). The
/// book pushes it through `navigationDestination(item:)` and resolves the recipe live.
nonisolated struct RecipeBookOpenTarget: Hashable, Sendable {
    let id: UUID
    let isSaved: Bool
    /// Whether only the household had it when it was opened (step 2d): its page then closes once it is gone, for whatever reason.
    var isHouseholds = false

    /// Whether the page closes: its recipe is gone from the household (taken out, its person blocked, recipes switched off here,
    /// or after the duress code), and nothing is open over it. One of the book's own keeps its page without a household, as ever.
    func closes(isThere: Bool, on board: HouseholdRecipeBoard) -> Bool {
        !isThere && (board.isOn || isHouseholds) && board.held?.id != id
    }
}
