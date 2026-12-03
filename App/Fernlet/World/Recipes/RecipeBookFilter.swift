import FernletDomainModel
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
}

/// One run of tiles: a kind's group under its sign, or the whole flat grid (`kind == nil`).
nonisolated struct RecipeBookGroup: Identifiable, Equatable, Sendable {
    /// The group's kind; nil for the one flat grid.
    let kind: RecipeBookKind?
    let entries: [RecipeBookEntry]

    var id: String { kind?.rawValue ?? "all" }
}

/// The book's Show and Sort, and what they make of the book's items and the search query.
nonisolated struct RecipeBookFilter: Equatable, Sendable {
    var show: RecipeBookShow = .all
    var sort: RecipeBookSort = .byType

    /// All, by type: the book as it has always been ordered, and the state Clear returns to.
    static let standard = RecipeBookFilter()

    /// The sort in force: By type on a single kind reads as A–Z.
    var effectiveSort: RecipeBookSort {
        show != .all && sort == .byType ? .alphabetical : sort
    }

    /// Whether the book draws a sign per kind (All, by type) rather than one flat grid.
    var isGrouped: Bool { show == .all && sort == .byType }

    /// Whether anything other than All by type is chosen: the button fills and the state line shows.
    var isFiltered: Bool { show != .all || sort != .byType }

    /// The runs of tiles to draw for `entries` and the search `query` (already trimmed by the caller or
    /// not; it is trimmed here). Grouped: one group per kind that has items, in kind order, each A–Z.
    /// Otherwise one flat group (none when nothing is left). Within each run, name matches come before
    /// matches on other words.
    func groups(of entries: [RecipeBookEntry], query: String) -> [RecipeBookGroup] {
        let shown = Self.matching(entries.filter { show.kind == nil || $0.kind == show.kind }, query: query)
        guard !shown.isEmpty else { return [] }
        guard isGrouped else {
            return [RecipeBookGroup(kind: nil, entries: Self.ordered(shown, by: effectiveSort))]
        }
        return RecipeBookKind.allCases.compactMap { kind in
            let run = shown.filter { $0.entry.kind == kind }
            return run.isEmpty ? nil : RecipeBookGroup(kind: kind, entries: Self.ordered(run, by: .alphabetical))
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

    init(recipes: [RecipeDefinition], savedRecipes: [RecipeDefinition], products: [FoodItem], foodItems: [FoodItem]) {
        let foods = RecipeTileModel.foodIndex(foodItems)
        self.foods = foods
        manualRecipes = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.savedRecipes = Dictionary(savedRecipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.products = Dictionary(products.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        entries = recipes.map { Self.entry($0, kind: .yours, foods: foods) }
            + savedRecipes.map { Self.entry($0, kind: .web, foods: foods) }
            + products.map { product in
                RecipeBookEntry(itemID: product.id, kind: .products, name: product.name,
                                otherTerms: product.brandSource.map { [$0] } ?? [],
                                addedAt: product.lastVerified ?? .distantPast)
            }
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
    private static func entry(_ recipe: RecipeDefinition, kind: RecipeBookKind, foods: [UUID: FoodItem]) -> RecipeBookEntry {
        let items = recipe.ingredients.prefix(200).compactMap { foods[$0.foodItemId] }
        let names = items.map(\.name)
        // A search finds a food by the name drawn too, in the app's language (``FoodNames``).
        let drawn = items.filter { FoodNames.shown($0) != $0.name }.map { FoodNames.shown($0) }
        let lines = recipe.webImport?.ingredientLines ?? []
        return RecipeBookEntry(itemID: recipe.id, kind: kind, name: recipe.name, otherTerms: names + drawn + lines,
                               addedAt: recipe.createdAt)
    }
}

/// A recipe a book tile opened: its id and the store half that owns it (`isSaved`: saved from web). The
/// book pushes it through `navigationDestination(item:)` and resolves the recipe live.
nonisolated struct RecipeBookOpenTarget: Hashable, Sendable {
    let id: UUID
    let isSaved: Bool
}
