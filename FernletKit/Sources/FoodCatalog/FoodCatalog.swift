import Foundation
import FernletDomainModel

/// Whether a catalog query came directly from a person's search field or was synthesized by code.
/// History is a personalization signal for the former only; token filtering is an independent
/// retrieval choice and must never stand in for this context.
public nonisolated enum FoodSearchContext: Sendable, Equatable {
    case userTyped
    case machineGenerated
}

/// The app's food lookup surface — search, point lookups, and resolver candidate pools over the
/// bundled USDA/curated foods plus the user's own items.
///
/// Replaces the old in-memory `allFoodItems` array: the ~13k bundled USDA/curated foods live in a
/// read-only SQLite store (``BundledFoodSource``) and are queried on demand, while the small mutable
/// set of user-added items is held as a snapshot kept in sync from `FernletStore.foodItems` via
/// ``setUserItems(_:)``. Search runs the existing `FoodItemSearch` scorer over (SQLite candidates +
/// user items), preserving all of the preparation / form / data-type ranking; point lookups resolve
/// ingredient IDs straight from SQLite. A second ``BundledFoodSource`` — the ~364k-product branded
/// catalog delivered as an asset pack Apple hosts — can be attached and detached at runtime
/// (``attachBrandedSource(_:)`` / ``detachBrandedSource()``); every read unions base + branded +
/// user items with source priority user > base > branded.
///
/// Consumers span the module graph: `DiaryStore`, the app's `FernletStore` and meal-resolution /
/// barcode / grocery flows, and the walled `AIProviders` module all query it — this module sits
/// below the S3 wall and holds no sealed data, so that edge is wall-legal.
///
/// A third snapshot, added for research §26 fix 1.10, is the **local correction memory**: normalized
/// query → the food id the user picked when they replaced a wrong match for that query
/// (``setSearchAliases(_:)``). It is a pure ranking input on ``results(for:limit:stripsStopwords:context:ranking:)``,
/// holds no nutrition data of its own, and is empty on every catalog the app has not hydrated — so
/// the measured cold path (`Tests/FernletTests/FoodSearchCorpusTests`) is untouched by it.
///
/// A fourth, added for research §26 fix 1.9, is the **history profile**: the foods this user has
/// actually logged, weighted by frequency and recency (``setSearchHistory(_:)``). It is the top key
/// of the search comparator on ``results(for:limit:stripsStopwords:context:ranking:)`` for a TYPED query only, is
/// derived from `DiaryStore.recentMeals` rather than persisted anywhere new, and — like the alias
/// snapshot — is empty on any catalog the app has not hydrated.
///
/// A fifth, added for ingredient-search round F9b, is the **recipe picks**: normalized query → the
/// food the person chose for it from below the top of a recipe ingredient list
/// (``setRecipeSearchPicks(_:)``). It is promoted exactly like a correction, but only for a search that
/// asks for `FoodSearchRanking.ingredientIdentity` (the recipe surfaces), and a correction for the
/// same query answers first; like the others it is empty on any catalog the app has not hydrated.
///
/// A sixth, added for household step 2e, is the **household's foods** (``setHouseholdFoods(_:ownAsShown:)``): what other
/// people of the person's household put in, found by a scan after the person's own foods and by a TYPED search, and by nothing
/// else (`HouseholdFoodSupply`). Empty with no household.
///
/// Thread-safe: the SQLite source serializes its own access, and the user-items snapshot, the
/// correction-alias snapshot, the recipe picks, the history profile and the branded-source slot are
/// guarded by one lock, so the catalog can be queried from any actor (the AI meal-resolution path runs
/// off the main actor) — hence the nonisolated `@unchecked Sendable` class.
public nonisolated final class FoodCatalog: @unchecked Sendable {
    private let source: BundledFoodSource
    private let lock = NSLock()
    private var _userItems: [FoodItem] = []
    /// `_userItems` without recipe foods, kept beside it at every set (see ``userItems``).
    private var _searchableUserItems: [FoodItem] = []
    /// Optional secondary bundled source — the full branded catalog delivered later as an
    /// asset pack and removable at runtime. Guarded by the SAME `lock` as `_userItems`; every read
    /// snapshots it into a local `let` so a concurrent `detachBrandedSource()` mid-query is safe.
    private var _brandedSource: BundledFoodSource?
    /// Research §26 fix 1.10's snapshot: normalized query → the food id the user themselves chose
    /// for that query. Guarded by the SAME `lock` as `_userItems`; empty until the app pushes its
    /// device-local memory in via ``setSearchAliases(_:)``, which is what keeps every catalog built
    /// in a test (or before hydration) on the cold, alias-free path.
    private var _searchAliases: [String: UUID] = [:]
    /// Ingredient-search round F9b's snapshot: normalized query → the food the person picked for it
    /// from below the top of a RECIPE ingredient list. Guarded by the SAME `lock`; empty until the app
    /// publishes its device-local memory via ``setRecipeSearchPicks(_:)``. Read only by a search that
    /// asks for `FoodSearchRanking.ingredientIdentity` — the recipe surfaces.
    private var _recipeSearchPicks: [String: UUID] = [:]
    /// Research §26 fix 1.9's snapshot: the weighted foods this user has actually logged. Guarded by
    /// the SAME `lock` as `_userItems`; `FoodSearchHistory.empty` until `DiaryStore` publishes one,
    /// which is what keeps every catalog built in a test (or before hydration) on the cold path.
    private var _searchHistory: FoodSearchHistory = .empty
    /// The fallback visits at most three variants × 24 rows × two bundled sources, plus this many
    /// user rows. It is intentionally smaller than the normal FTS cap: partial matching is a
    /// zero-result aid.
    private static let partialUserCandidateLimit = 72
    /// Rows each source may hand the brand route for one reading of the query.
    private static let brandFieldCandidateLimit = 400
    /// The shortest last word a typed query may end in for its brand-field pools to be fetched. A
    /// two-letter product prefix ("kind ch") passes a six-figure share of the branded catalog through
    /// the brand filter on every keystroke; from three letters the filter reads a few thousand rows.
    private static let brandPoolMinimumLastWord = 3
    /// The most index words read per source for the spelling suggestion.
    private static let vocabularyLimit = 250_000
    private var _searchVocabulary: FoodSearchVocabulary?
    /// The reference rows' names, built on first use (``referenceIndex()``). Guarded by the SAME `lock`;
    /// the base and its layers never change, so it is never rebuilt.
    private var _referenceIndex: FoodReferenceIndex?

    /// The region whose foods lead a typed search, when Fernlet has any for it ("ES", "CN", "VN"); nil elsewhere, so
    /// nothing changes there.
    private let homeRegion: String?

    /// Creates a catalog over `source` with an empty user-items snapshot and no branded source.
    ///
    /// - Parameter source: Where the bundled foods are read from.
    /// - Parameter homeRegion: The device's region, injected by tests.
    public init(source: BundledFoodSource, homeRegion: String? = Locale.current.region?.identifier) {
        self.source = source
        self.homeRegion = homeRegion.flatMap { RegionalFoods.hasLeadingFoods(inRegion: $0) ? $0 : nil }
    }

    /// Convenience for production: opens the bundled `FoodCatalog.sqlite` together with the rows that
    /// ship beside it (``BundledFoodSupplement`` and ``BundledAlcohol``'s restored spirits, served
    /// through ``SupplementedBundledFoodSource``) and
    /// the generic layers (``BundledFoodLayers``: FNDDS survey foods and the Canadian Nutrient File,
    /// unioned after the base through ``LayeredBundledFoodSource``), falling back to an empty catalog
    /// (user items only) if the base database is missing. `bundle` defaults to this module's resource
    /// bundle (`.module`); it is passed as `nil` here because `.module` is synthesized as internal and
    /// cannot appear as a default-argument value in this public API. `includesLayers: false` serves the
    /// base and its supplement only — the catalog as it was before the layers, which the search probes
    /// replay to measure what the layers change.
    public static func bundled(
        bundle: Bundle? = nil, includesLayers: Bool = true, homeRegion: String? = Locale.current.region?.identifier
    ) -> FoodCatalog {
        guard let base = SQLiteBundledFoodSource(bundle: bundle) else {
            return FoodCatalog(source: InMemoryBundledFoodSource())
        }
        let supplemented = SupplementedBundledFoodSource(
            primary: base,
            supplement: BundledFoodSupplement.items(bundle: bundle) + BundledAlcohol.restoredBaseItems(bundle: bundle)
        )
        let layers = includesLayers ? BundledFoodLayers.sources(bundle: bundle) : []
        guard !layers.isEmpty else { return FoodCatalog(source: supplemented, homeRegion: homeRegion) }
        return FoodCatalog(source: LayeredBundledFoodSource(layers: [supplemented] + layers), homeRegion: homeRegion)
    }

    /// The person's foods that search offers: every user food except recipe foods
    /// (``FoodItem/isRecipeFood``), which stand in for a saved recipe used inside another and are
    /// offered only by the recipe editor's own recipe list, never mixed into food results.
    private var userItems: [FoodItem] {
        lock.lock(); defer { lock.unlock() }
        return _searchableUserItems
    }

    /// Foods another person's recipe supplies while it can be read (a household's, step 2d): guarded by the SAME
    /// `lock`, found by id only and after every other source, and never searched, listed or stored.
    private var _suppliedItems: [UUID: FoodItem] = [:]

    /// The household's foods (household step 2e) and those of them a typed search offers beside the person's own. Guarded by
    /// the SAME `lock`; see `HouseholdFoodSupply` for who may look.
    private var _householdFoods = HouseholdFoodSupply()
    private var _searchableHouseholdFoods: [FoodItem] = []

    private var householdFoods: HouseholdFoodSupply {
        lock.lock(); defer { lock.unlock() }
        return _householdFoods
    }

    /// What a typed search looks through beside the bundled lists: the person's own, as they are shown, and the household's.
    private var typedItems: [FoodItem] {
        lock.lock()
        let own = _searchableUserItems, household = _householdFoods, others = _searchableHouseholdFoods
        lock.unlock()
        return household.isEmpty ? own : own.map(household.shown) + others
    }

    /// Replaces the household's foods; empty takes them all away (no household, a decoy, products switched off).
    ///
    /// - Parameters:
    ///   - foods: Everybody else's, in the order a scan offers them, each under the id a meal points at. One whose id is a
    ///     bundled food's is left out: it would answer for that one.
    ///   - ownAsShown: The person's own foods the household has a newer copy of, as they are shown until their next save.
    public func setHouseholdFoods(_ foods: [FoodItem], ownAsShown: [FoodItem] = []) {
        let bundled = foods.isEmpty ? [] : Set((source.items(ids: foods.map(\.id)) + (brandedSource?.items(ids: foods.map(\.id)) ?? [])).map(\.id))
        let supply = HouseholdFoodSupply(foods: foods.filter { !bundled.contains($0.id) }, ownAsShown: ownAsShown)
        lock.lock(); defer { lock.unlock() }
        _householdFoods = supply
        _searchableHouseholdFoods = supply.searchable(beside: _searchableUserItems)
    }

    private var suppliedItems: [UUID: FoodItem] {
        lock.lock(); defer { lock.unlock() }
        return _suppliedItems
    }

    /// Replaces the supplied foods (``items(ids:)`` alone reads them); empty takes them all away. The writer bounds them.
    public func setSuppliedItems(_ items: [FoodItem]) {
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        lock.lock(); _suppliedItems = byID; lock.unlock()
    }

    /// Whether a food is only supplied: no source of the person's or of Fernlet's has it.
    public func isOnlySupplied(_ id: UUID) -> Bool {
        suppliedItems[id] != nil && !allUserItems.contains { $0.id == id } && source.items(ids: [id]).isEmpty
    }

    /// Every user food, recipe foods included: what an id or barcode resolves against, so a recipe line
    /// that points at a recipe food always finds it.
    private var allUserItems: [FoodItem] {
        lock.lock(); defer { lock.unlock() }
        return _userItems
    }

    private var brandedSource: BundledFoodSource? {
        lock.lock(); defer { lock.unlock() }
        return _brandedSource
    }

    private var searchAliases: [String: UUID] {
        lock.lock(); defer { lock.unlock() }
        return _searchAliases
    }

    private var recipeSearchPicks: [String: UUID] {
        lock.lock(); defer { lock.unlock() }
        return _recipeSearchPicks
    }

    private var searchHistory: FoodSearchHistory {
        lock.lock(); defer { lock.unlock() }
        return _searchHistory
    }

    /// Keeps the catalog's view of user-added foods in sync with `FernletStore.foodItems`.
    public func setUserItems(_ items: [FoodItem]) {
        let searchable = items.filter { !$0.isRecipeFood }
        lock.lock(); defer { lock.unlock() }
        _userItems = items
        _searchableUserItems = searchable
        _searchableHouseholdFoods = _householdFoods.searchable(beside: searchable)
    }

    /// Publishes the local correction memory (research §26 fix 1.10): normalized query → the food id
    /// the user picked when they replaced a wrong match for that query.
    ///
    /// Replaces the snapshot wholesale, exactly like ``setUserItems(_:)`` — the app owns the durable
    /// copy (a device-local, never-synced sidecar) and re-publishes after every write, at launch, and
    /// after "Delete everything" (which pushes an empty map, so a wipe empties the live catalog too
    /// rather than leaving corrections answering searches until relaunch).
    ///
    /// **Bounded growth (Power-of-10 R3) is the WRITER's job**, as it is for `setUserItems`: the app's
    /// `FoodSearchCorrectionMemory` caps what it stores and evicts oldest-first, so this snapshot is
    /// bounded by that cap. Nothing here re-caps a map it did not author.
    public func setSearchAliases(_ aliases: [String: UUID]) {
        lock.lock(); _searchAliases = aliases; lock.unlock()
    }

    /// Publishes the recipe picks (ingredient-search round F9b): normalized query → the food the person
    /// chose for it from below the top of a recipe ingredient list, in the recipe editor or the swap
    /// sheet.
    ///
    /// A NARROWER signal than ``setSearchAliases(_:)``'s corrections, and kept in its own snapshot for
    /// that reason: a pick answers only a search that asks for `FoodSearchRanking.ingredientIdentity`
    /// (the recipe editor's typeahead, the swap sheet's pool and its AI rebinding), where it goes first,
    /// above the identity order, history and the curated alias — in the pool for the whole typed text,
    /// not only for a sub-phrase, and never sunk as a dish (``candidates(for:limit:ranking:)``, fix
    /// round 1). Quick-log, the meal composer, Adjust meal,
    /// the meal resolver's pool and ``recentIngredientPersonalization()`` never see it — the owner scoped
    /// this to recipes, and a pick is not the explicit "this search was wrong" a correction is. A query
    /// with both answers with the correction; the app's memory keeps one answer per query anyway.
    ///
    /// Replaced wholesale like every other snapshot, and bounded by its WRITER (the app's
    /// `FoodSearchCorrectionMemory`, which holds picks and corrections under one cap); a wipe publishes
    /// an empty map.
    public func setRecipeSearchPicks(_ picks: [String: UUID]) {
        lock.lock(); _recipeSearchPicks = picks; lock.unlock()
    }

    /// Publishes this user's meal history as a ranking input (research §26 fix 1.9).
    ///
    /// Replaces the snapshot wholesale, exactly like ``setUserItems(_:)`` and ``setSearchAliases(_:)``.
    /// `DiaryStore` owns the derivation and republishes on every `recentMeals` write — including the
    /// `recentMeals = []` inside `resetDiary()`, which is how a wipe empties the live catalog's copy
    /// instead of leaving it promoting the deleted meals' foods until the app relaunches.
    ///
    /// **No durable copy lives here or anywhere else.** The profile is derived from `recentMeals`,
    /// which is already in the synced snapshot; fix 1.9 adds no persisted surface of its own. See
    /// `FoodSearchHistory`'s header for why that divergence from §26's data note was taken.
    ///
    /// **Bounded growth (Power-of-10 R3) is the WRITER's job**, as it is for `setUserItems`:
    /// `FoodSearchHistory.from(recentMeals:)` reads at most its own meal and component caps.
    public func setSearchHistory(_ history: FoodSearchHistory) {
        lock.lock(); _searchHistory = history; lock.unlock()
    }

    /// Captures the existing correction and derived-history inputs for one deterministic resolver
    /// pass. The snapshot is intentionally read-only: `DiaryStore.recentMeals` remains the only
    /// source of history and `FoodSearchCorrectionMemory` remains the only correction store.
    public func recentIngredientPersonalization() -> FoodIngredientPersonalization {
        lock.lock(); defer { lock.unlock() }
        return FoodIngredientPersonalization(corrections: _searchAliases, history: _searchHistory)
    }

    /// Attaches the optional branded catalog (e.g. once its asset pack has downloaded).
    /// Replaces any previously attached source. Every read unions base + branded + user items.
    public func attachBrandedSource(_ source: BundledFoodSource) {
        lock.lock(); _brandedSource = source; _searchVocabulary = nil; lock.unlock()
    }

    /// Drops the branded catalog (e.g. when its pack is removed). Reads fall back to base + user items.
    public func detachBrandedSource() {
        lock.lock(); _brandedSource = nil; _searchVocabulary = nil; lock.unlock()
    }

    /// Whether a branded source is currently attached.
    public var hasBrandedSource: Bool {
        lock.lock(); defer { lock.unlock() }
        return _brandedSource != nil
    }

    /// Number of bundled foods — used by callers that previously guarded on `!foodItems.isEmpty`.
    /// Includes the branded source's rows when one is attached.
    public var bundledCount: Int { source.count + (brandedSource?.count ?? 0) }

    // MARK: - Search

    /// The top `limit` foods for a free-text query, ranked by the `FoodItemSearch` scorer over
    /// bundled + branded candidates plus the user items.
    ///
    /// As of research §26 fixes 1.6/1.7a/1.8 the two floors and the prepared-dish demotion apply
    /// here AND on the resolver's ``candidates(for:limit:ranking:)``, so the two surfaces no longer disagree
    /// about whether a dish outranks an ingredient or whether a tag-only row is presentable.
    ///
    /// They still differ in two ways, both deliberate. `candidates` splits the description into
    /// sub-phrases first, reaching rows a single AND gate cannot — and for exactly that reason it
    /// passes `stripsStopwords: false`, because in a sub-phrase a quantity word is the discriminator
    /// rather than leading noise. Fix 1.6 applies to the query a PERSON TYPED, which is this one.
    /// A third difference exists as of research §26 fix 1.10: a query the user has already corrected
    /// once returns their own choice first, ahead of — and independently of — the FTS gate. See
    /// `promotingCorrection(_:for:limit:ranking:)`. `candidates(for:limit:ranking:)` inherits it by construction,
    /// per sub-phrase, because it draws its pool from this method (and on the identity surface it also
    /// looks up the whole description, F9b fix round 1); ``scoredResults(for:limit:stripsStopwords:)``
    /// deliberately does NOT (see its doc).
    ///
    /// **A fourth difference, research §26 fix 1.9: the history tier applies to a TYPED query only.**
    /// ``FoodSearchContext`` is the explicit discriminator; `stripsStopwords` remains solely a token-
    /// retrieval policy. `candidates(for:limit:ranking:)` passes `.machineGenerated` and gets cold ranking.
    /// That is a deliberate narrowing of §26's "add a tier to the comparator", for three measured
    /// reasons. (1) A sub-phrase is a FRAGMENT of a description, so promoting on it applies a
    /// whole-food signal to one word: an alias-style promotion on the sub-phrase `cheese` of
    /// `cheese pizza slice` is a cheese the user likes shouldering into a pizza decomposition. (2) The
    /// promotion DISPLACES — fix 1.10 measured one evicted row per fired phrase in an 18-row pool —
    /// and history is orders of magnitude denser than corrections (dozens of foods versus a handful),
    /// so the resolver pool would be substantially rewritten by it. (3) Keeping the pool cold means
    /// the resolver's bind firewall needs no new proof: `deterministicIngredients`' alias-free
    /// re-search, `bindConfidence`'s re-score and `retrievalGatedConfidence`'s cap are all measuring a
    /// pool this fix never touched.
    ///
    /// **Precedence, when a query has BOTH a correction and history (fix 1.10 vs fix 1.9): the
    /// correction wins**, structurally — history re-ranks inside `FoodItemSearch`, and
    /// `promotingCorrection` then prepends. That ordering is the intended one: a correction is an
    /// explicit statement ("when I type this, I mean that food") made by a person who was looking at
    /// the wrong answer, while history is an inference from behaviour. An inference must not overrule
    /// a statement. `FoodSearchHistoryCatalogTests` pins it rather than leaving it to code order.
    /// A curated alias (`CuratedSearchAlias`, ingredient-search round F7) ranks beneath both personal
    /// signals and above the rest: a correction first, then this person's own and logged rows, then the
    /// alias's row, then the cold list — `CuratedSearchAliasTests` pins the order.
    /// - Parameter query: The free text to search for.
    /// - Parameter limit: The most foods to return.
    /// - Parameter stripsStopwords: See `FoodItemSearch.results(for:in:limit:stripsStopwords:)`.
    /// - Parameter context: `.userTyped` enables history, shows one row per catalog name
    ///   (`TypeaheadDuplicateCollapse`, ingredient-search round F6) AND answers a curated alias
    ///   phrase with the row it names (`CuratedSearchAlias`, F7 — "chocolate chips" is USDA's
    ///   "Candies, semisweet chocolate"); synthesized resolver/import queries pass
    ///   `.machineGenerated` and see every row, unaliased. Required so every caller states which
    ///   surface it serves.
    /// - Parameter ranking: `FoodSearchRanking.ingredientIdentity` for the recipe ingredient surfaces
    ///   only (ingredient-search round F5): a row that IS the typed ingredient ranks first, and among
    ///   those this person's own and logged rows still lead — the compound level ("Milk, whole" for
    ///   "whole milk") orders only the catalog's USDA rows beneath them (F5 fix round 2). The personal
    ///   order above therefore holds inside the identity group; a personal row that is NOT the
    ///   ingredient sits below every row that is. Independent of `context` — the swap sheet's pool is
    ///   machine-generated and still ranks by identity. The default keeps every other surface
    ///   (quick-log, the meal composer, Adjust meal, the resolver) on the standard order. It also
    ///   admits this person's recipe picks (F9b, ``setRecipeSearchPicks(_:)``): a pick goes first,
    ///   above the identity order, history and a curated alias, and beneath only a correction.
    public func results(
        for query: String,
        limit: Int = 6,
        stripsStopwords: Bool = true,
        context: FoodSearchContext,
        ranking: FoodSearchRanking = .standard
    ) -> [FoodItem] {
        let typed = context == .userTyped
        // In Spain, Spain's own foods lead the US rows for the same words (owner, 2026-12-02), and in
        // mainland China and Vietnam their own dishes (owner, 2026-12-30).
        guard typed, let region = homeRegion, limit > 0 else {
            let rows = languageResults(
                for: query, limit: limit, stripsStopwords: stripsStopwords, typed: typed, ranking: ranking)
            return typed ? Self.withoutCopiesOfFound(rows).map(householdFoods.shown) : rows
        }
        let rows = languageResults(
            for: query, limit: limit * Self.regionalFetchFactor, stripsStopwords: stripsStopwords, typed: typed, ranking: ranking)
        return Self.withoutCopiesOfFound(Array(leadingWithRegionalFoods(rows, for: query, region: region).prefix(limit))).map(householdFoods.shown)
    }

    /// `rows` without each copy of a household food (`FoodItem.isHouseholdCopy`) whose original this same search found: the two
    /// would stand side by side. Where the original is not found (its person left, took it out or is blocked, a decoy, or it
    /// has another name now) the copy stays: a food of the person's own recipe is never unfindable.
    private static func withoutCopiesOfFound(_ rows: [FoodItem]) -> [FoodItem] {
        guard rows.contains(where: \.isHouseholdCopy) else { return rows }
        let found = Set(rows.map(\.id))
        return rows.filter { row in row.householdCopyOriginal.map { !found.contains($0) } ?? true }
    }

    /// How many times the asked limit a search fetches where a region's foods may lead, so one ranked below
    /// the list is still found.
    private static let regionalFetchFactor = 4

    /// `rows` with `region`'s own foods that `query` asks for moved up, beneath the leading run of what is
    /// this person's own (their foods, the ones they have logged, a remembered answer).
    private func leadingWithRegionalFoods(_ rows: [FoodItem], for query: String, region: String) -> [FoodItem] {
        let leads: (FoodItem) -> Bool = { RegionalFoods.leads($0, query: query, inRegion: region) }
        guard rows.contains(where: leads) else { return rows }
        let ownIDs = Set(typedItems.map(\.id))
        let history = searchHistory
        let now = Date()
        let own = rows.prefix { ownIDs.contains($0.id) || history.weight(for: $0.id, now: now) > 0 }
        let rest = rows.dropFirst(own.count)
        return Array(own) + rest.filter(leads) + rest.filter { !leads($0) }
    }

    /// ``results(for:limit:stripsStopwords:context:ranking:)`` in the app's language, before any region's
    /// foods lead.
    private func languageResults(
        for query: String, limit: Int, stripsStopwords: Bool, typed: Bool, ranking: FoodSearchRanking
    ) -> [FoodItem] {
        // A text in the app's language is read in the catalog's English (localization plan §5.3); an
        // English-only app has no table, so it takes the line below as it always did.
        if let reading = FoodQueryTranslation.reading(of: query, completing: typed) {
            return translatedResults(
                for: query, reading: reading, limit: limit, stripsStopwords: stripsStopwords, typed: typed, ranking: ranking
            )
        }
        return untranslatedResults(
            for: query, limit: limit, stripsStopwords: stripsStopwords, typed: typed, ranking: ranking
        )
    }

    /// ``results(for:limit:stripsStopwords:context:ranking:)`` for a text read in English
    /// (``FoodQueryTranslation``): the English answer leads, beneath what is this person's own.
    ///
    /// - A typed search lists, in order: the person's remembered answer, their own and logged foods that
    ///   the words as typed find, the English answer, then the catalog rows whose names state the typed
    ///   words ("Arroz con leche" for "arroz"). Rows that only begin with a typed word are left out: "pollo"
    ///   used to show pollock. A dish of Vietnam's named whole comes before the English answer
    ///   (``RegionalFoods/isNamedInItsOwnWords(_:by:)``).
    /// - A guess about a word still being typed shares the list with the rows found as typed, one each.
    /// - A machine-generated search takes the English answer alone, then, when that finds nothing, the
    ///   answer for the words the table knows, then the text as it stands.
    private func translatedResults(
        for query: String, reading: FoodQueryTranslation.Reading, limit: Int, stripsStopwords: Bool,
        typed: Bool, ranking: FoodSearchRanking
    ) -> [FoodItem] {
        guard limit > 0 else { return [] }
        func search(_ text: String) -> [FoodItem] {
            untranslatedResults(for: text, limit: limit, stripsStopwords: stripsStopwords, typed: typed, ranking: ranking)
        }
        var english = search(reading.english)
        if english.isEmpty, reading.readWords != reading.english { english = search(reading.readWords) }
        let remembered = rememberedAnswer(for: query, ranking: ranking, typed: typed).map { [$0] } ?? []
        guard typed else {
            return Self.merged([remembered, english.isEmpty ? search(query) : english], limit: limit)
        }
        guard !isSuperseded(typed) else { return [] }
        let asTyped = search(query)
        let dishes = asTyped.filter { RegionalFoods.isNamedInItsOwnWords($0, by: query) }
        if reading.isCompletion {
            return Self.merged([remembered, dishes, Self.interleaved(english, asTyped)], limit: limit)
        }
        let ownIDs = Set(typedItems.map(\.id))
        let history = searchHistory
        let now = Date()
        let own = asTyped.filter { ownIDs.contains($0.id) || history.weight(for: $0.id, now: now) > 0 }
        let stated = english.isEmpty ? asTyped : asTyped.filter {
            FoodItemSearch.nameStatesQueryAsWords($0.name, query: query, stripsStopwords: stripsStopwords)
        }
        return Self.merged([remembered, own, dishes, english, stated], limit: limit)
    }

    /// The lists one after another, each food once, at most `limit`.
    private static func merged(_ lists: [[FoodItem]], limit: Int) -> [FoodItem] {
        var seen = Set<UUID>()
        return Array(lists.joined().filter { seen.insert($0.id).inserted }.prefix(limit))
    }

    /// The two lists turn by turn, `first` leading.
    private static func interleaved(_ first: [FoodItem], _ second: [FoodItem]) -> [FoodItem] {
        (0..<max(first.count, second.count)).flatMap { index in
            [first, second].compactMap { $0.indices.contains(index) ? $0[index] : nil }
        }
    }

    /// ``results(for:limit:stripsStopwords:context:ranking:)`` for the text as it stands.
    private func untranslatedResults(
        for query: String, limit: Int, stripsStopwords: Bool, typed: Bool, ranking: FoodSearchRanking
    ) -> [FoodItem] {
        // Roadmap G1: a typed abbreviation ("pb", "oj") searches the words it stands for (F9), and a
        // typed search runs in `TypedSearchScope`, so the SQLite fetch beneath it stops as soon as a
        // newer keystroke cancels it (F8).
        return TypedSearchScope.$isTyped.withValue(typed) {
            scopedResults(
                for: typed ? FoodShortQuery.expanded(query) : query, limit: limit,
                stripsStopwords: stripsStopwords, typed: typed, ranking: ranking
            )
        }
    }

    /// ``results(for:limit:stripsStopwords:context:ranking:)`` inside its search scope.
    private func scopedResults(
        for query: String, limit: Int, stripsStopwords: Bool, typed: Bool, ranking: FoodSearchRanking
    ) -> [FoodItem] {
        // A query too short to search is answered BEFORE retrieval. The scorer, the partial path, the
        // alias and the correction all refuse one under `minimumQueryLength` anyway, but the FTS fetch
        // did not: typing "ch" hydrated and indexed the 10,000-row cap (~0.4 s on the simulator, F5's
        // latency measurement) to return nothing, on every typeahead. A short food word ("v8",
        // ``FoodShortQuery``) is the one exception.
        let normalizedQuery = FoodItemSearch.normalized(query)
        guard normalizedQuery.count >= FoodItemSearch.minimumQueryLength
                || FoodShortQuery.isShortWord(normalizedQuery) else { return [] }
        let rankingNow = Date()
        let fetchLimit = typed ? TypeaheadDuplicateCollapse.fetchLimit(for: limit) : limit
        let candidates = index(for: query, stripsStopwords: stripsStopwords, beside: typed ? typedItems : userItems)
        guard !isSuperseded(typed) else { return [] }
        let pools = typed ? brandFieldPools(for: query, stripsStopwords: stripsStopwords) : []
        guard !isSuperseded(typed) else { return [] }
        let normal = FoodItemSearch.results(
            for: query,
            in: candidates,
            limit: fetchLimit,
            stripsStopwords: stripsStopwords,
            history: typed ? searchHistory : .empty,
            now: rankingNow,
            ranking: ranking,
            brandAware: typed,
            brandFieldPools: pools
        )
        guard !isSuperseded(typed) else { return [] }
        let answered = normal.isEmpty && typed
            ? typedFallback(for: query, limit: fetchLimit, stripsStopwords: stripsStopwords, now: rankingNow, ranking: ranking)
            : normal
        guard typed else { return promotingCorrection(answered, for: query, limit: limit, ranking: ranking) }
        let ranked = Self.withoutCopiesOfFound(
            leadingWithInitialism(answered, for: query, limit: fetchLimit, now: rankingNow, ranking: ranking))
        let ownIDs = Set(typedItems.map(\.id))
        let history = searchHistory
        let isPersonal: (FoodItem) -> Bool = { item in
            ownIDs.contains(item.id) || history.weight(for: item.id, now: rankingNow) > 0
        }
        let preferred = ranking == .ingredientIdentity
            ? FoodPlainness.recipeDefaultID(for: FoodItemSearch.searchTokens(in: query, stripsStopwords: stripsStopwords)) : nil
        let shown = TypeaheadDuplicateCollapse.collapsing(ranked, limit: limit, preferred: preferred, isProtected: isPersonal)
        let aliased = insertingCuratedAlias(into: shown, for: query, limit: limit, isPersonal: isPersonal)
        return promotingCorrection(aliased, for: query, limit: limit, ranking: ranking)
    }

    /// Puts a single-letter brand's own rows first (``FoodBrandInitialism``, 2026-11-09): "m&m's" has
    /// no search token and "m&ms" searched `ms*`, so the brand's rows are fetched by exact phrase and
    /// lead whatever the ordinary search answered. Inert — `rows` returned as they came — unless the
    /// query opens with two or more single characters AND some food's NAME states them.
    ///
    /// Typed surface only. With product words ("m&m peanut") the phrase rows are ranked by the ordinary
    /// scorer over those words; with none, ``initialismOrder(_:letters:now:)`` ranks them. Bounded:
    /// ``brandFieldCandidateLimit`` rows per source.
    private func leadingWithInitialism(
        _ rows: [FoodItem], for query: String, limit: Int, now: Date, ranking: FoodSearchRanking
    ) -> [FoodItem] {
        guard limit > 0, let reading = FoodBrandInitialism.reading(of: query), !Task.isCancelled else { return rows }
        let cap = Self.brandFieldCandidateLimit
        let fetched = source.initialismCandidates(letters: reading.letters, productQuery: reading.product, limit: cap)
            + (brandedSource?.initialismCandidates(letters: reading.letters, productQuery: reading.product, limit: cap) ?? [])
            + typedItems
        let pool = fetched.filter { FoodBrandAgreement.states(reading.letters, in: FoodItemSearch.normalized($0.name)) }
        guard !pool.isEmpty else { return rows }
        let led = reading.product.isEmpty
            ? initialismOrder(pool, letters: reading.letters, now: now)
            : FoodItemSearch.results(
                for: reading.product, in: FoodItemSearch.Index(foodItems: pool), limit: limit,
                stripsStopwords: false, history: searchHistory, now: now, ranking: ranking
            )
        let ledIDs = Set(led.map(\.id))
        return Array((led + rows.filter { !ledIDs.contains($0.id) }).prefix(limit))
    }

    /// A single-letter brand's rows when only the brand was typed ("m&m's"): this person's logged rows
    /// first, then names that OPEN with the brand, then the maker with the most rows (Mars before a
    /// supermarket bakery's "M&M cookies"), then the shortest name — the plain product before its
    /// variations. R2: one sort over at most two capped source pools and the person's own items.
    private func initialismOrder(_ pool: [FoodItem], letters: [String], now: Date) -> [FoodItem] {
        let history = searchHistory
        let opening = letters.joined(separator: " ") + " "
        var rowsPerMaker: [String: Int] = [:]
        for item in pool { rowsPerMaker[FoodItemSearch.normalized(item.brandSource ?? ""), default: 0] += 1 }
        let keyed = pool.map { item -> (item: FoodItem, weight: Int, opens: Bool, maker: Int) in
            (item, history.weight(for: item.id, now: now),
             (FoodItemSearch.normalized(item.name) + " ").hasPrefix(opening),
             rowsPerMaker[FoodItemSearch.normalized(item.brandSource ?? "")] ?? 0)
        }
        return keyed.sorted { first, second in
            if first.weight != second.weight { return first.weight > second.weight }
            if first.opens != second.opens { return first.opens }
            if first.maker != second.maker { return first.maker > second.maker }
            if first.item.name.count != second.item.name.count { return first.item.name.count < second.item.name.count }
            return first.item.name.localizedStandardCompare(second.item.name) == .orderedAscending
        }.map(\.item)
    }

    /// A typed query's answer when the full gate presented nothing: first the brand-field route
    /// (``brandFieldResults(for:limit:stripsStopwords:now:ranking:)``), then the leave-one-out fallback.
    private func typedFallback(
        for query: String, limit: Int, stripsStopwords: Bool, now: Date, ranking: FoodSearchRanking
    ) -> [FoodItem] {
        let byBrand = brandFieldResults(for: query, limit: limit, stripsStopwords: stripsStopwords, now: now, ranking: ranking)
        guard byBrand.isEmpty, mayRelaxOneToken(of: query, stripsStopwords: stripsStopwords) else { return byBrand }
        return FoodItemSearch.partialResults(
            for: query,
            in: partialIndex(for: query, stripsStopwords: stripsStopwords),
            limit: limit,
            stripsStopwords: stripsStopwords,
            history: searchHistory,
            now: now,
            ranking: ranking,
            brandAware: true
        )
    }

    /// The zero-result brand route (2026-10-29 brand fixes): reads the query as brand + product
    /// (``FoodBrandAgreement/splits(of:)``, leading runs first) and answers the first reading whose
    /// brand the rows' BRAND FIELD states as whole words and whose product words their NAMES carry —
    /// "quest protein bar" finds Quest's bars, whose names never say "Quest".
    ///
    /// Typed surface only and only after the full gate presented nothing, so it never reorders a query
    /// that already had answers and never reaches the resolver or a confidence gate. Bounded: at most
    /// four readings, each fetching at most ``brandFieldCandidateLimit`` rows per source.
    private func brandFieldResults(
        for query: String, limit: Int, stripsStopwords: Bool, now: Date, ranking: FoodSearchRanking
    ) -> [FoodItem] {
        let tokens = FoodItemSearch.searchTokens(in: query, stripsStopwords: stripsStopwords)
        for split in FoodBrandAgreement.splits(of: tokens) {
            guard !Task.isCancelled else { continue }
            let product = split.product.joined(separator: " ")
            let pool = brandFieldRows(run: split.brand, product: product, stripsStopwords: stripsStopwords)
            guard !pool.isEmpty else { continue }
            let found = FoodItemSearch.results(
                for: product, in: FoodItemSearch.Index(foodItems: pool), limit: limit,
                stripsStopwords: stripsStopwords, history: searchHistory, now: now, ranking: ranking
            )
            if !found.isEmpty { return found }
        }
        return []
    }

    /// The rows of both bundled sources whose BRAND FIELD states the whole `run` and whose index passes
    /// the gate for `product`. The sources match on the run's first word, read at its singular so a
    /// brand typed without its apostrophe ("amys", "kelloggs") still reaches "Amy's Kitchen" and
    /// "Kellogg Company"; ``FoodBrandAgreement/statesBrand(_:in:)`` then checks the whole run. Bounded
    /// by ``brandFieldCandidateLimit`` per source.
    private func brandFieldRows(run: [String], product: String, stripsStopwords: Bool) -> [FoodItem] {
        guard let first = run.first else { return [] }
        let word = FoodItemSearch.matchVariants(for: first)
            .filter { first.hasPrefix($0) }
            .min { $0.count < $1.count } ?? first
        let fetched = source.brandFieldCandidates(
            brandWord: word, productQuery: product, stripsStopwords: stripsStopwords, limit: Self.brandFieldCandidateLimit
        ) + (brandedSource?.brandFieldCandidates(
            brandWord: word, productQuery: product, stripsStopwords: stripsStopwords, limit: Self.brandFieldCandidateLimit
        ) ?? [])
        return Self.offered(fetched).filter { FoodBrandAgreement.statesBrand(run, in: FoodItemSearch.normalized($0.brandSource ?? "")) }
    }

    /// The brand-field pools for a typed query's LEADING runs (2026-11-09), fetched beside the normal
    /// gate so a brand's products are offered even when a few rows already matched by name: "chobani
    /// blueberry yogurt" matched one row and hid Chobani's other twenty. The pools only supply
    /// candidates; ``FoodItemSearch`` adds a pool's rows when the brand rule reads its run as the typed
    /// brand, so a generic first word adds nothing.
    ///
    /// Typed surface only. Bounded: at most ``FoodBrandAgreement/maximumRunWords`` pools, each at most
    /// ``brandFieldCandidateLimit`` rows per source, and none while the last word is still shorter than
    /// ``brandPoolMinimumLastWord``. The product words are already search tokens, so the sources are
    /// asked not to strip them again.
    private func brandFieldPools(for query: String, stripsStopwords: Bool) -> [FoodItemSearch.BrandFieldPool] {
        let tokens = FoodItemSearch.searchTokens(in: query, stripsStopwords: stripsStopwords)
        guard tokens.count >= 2, (tokens.last?.count ?? 0) >= Self.brandPoolMinimumLastWord else { return [] }
        var pools: [FoodItemSearch.BrandFieldPool] = []
        for length in 1...min(FoodBrandAgreement.maximumRunWords, tokens.count - 1) {
            guard !Task.isCancelled else { break }
            let run = Array(tokens.prefix(length))
            let product = Array(tokens.dropFirst(length))
            let rows = brandFieldRows(run: run, product: product.joined(separator: " "), stripsStopwords: false)
            if !rows.isEmpty { pools.append(FoodItemSearch.BrandFieldPool(run: run, product: product, foodItems: rows)) }
        }
        return pools
    }

    /// A spelling to OFFER for a typed query ("chobanni yogurt" → "chobani yogurt"), or nil — the
    /// 2026-10-29 brand fixes' labelled suggestion. Never applied by the catalog: the search surface shows
    /// it and runs it only when the person taps it. Reads the base and branded indexes' own vocabulary
    /// (`FoodSearchVocabulary`), built on first use and rebuilt when the branded catalog attaches or
    /// detaches. Nil when the corrected query would itself find nothing.
    ///
    /// The first call reads up to `vocabularyLimit` words per source on the calling thread; call it
    /// off the main actor, as the typeahead does.
    public func spellingSuggestion(for query: String) -> String? {
        let vocabulary = searchVocabulary()
        guard !vocabulary.isEmpty, let suggestion = vocabulary.suggestion(for: query) else { return nil }
        // Offered only when tapping it would show something: the words are each known to the index,
        // which does not mean one food carries them all.
        guard !results(for: suggestion, limit: 1, context: .userTyped).isEmpty else { return nil }
        return suggestion
    }

    private func searchVocabulary() -> FoodSearchVocabulary {
        lock.lock()
        let cached = _searchVocabulary
        let branded = _brandedSource
        lock.unlock()
        if let cached { return cached }
        let terms = source.searchVocabulary(limit: Self.vocabularyLimit)
            + (branded?.searchVocabulary(limit: Self.vocabularyLimit) ?? [])
        let built = FoodSearchVocabulary(terms: terms)
        lock.lock(); _searchVocabulary = built; lock.unlock()
        return built
    }

    // MARK: - The recipe importer's matcher

    /// The names of the bundled reference rows, whole word by whole word (``FoodReferenceIndex``). Built
    /// once, on first use, on the calling thread; safe to ask from any.
    public func referenceIndex() -> FoodReferenceIndex {
        lock.lock()
        let cached = _referenceIndex
        lock.unlock()
        if let cached { return cached }
        let built = FoodReferenceIndex(source.referenceNames(limit: FoodReferenceIndex.maximumRows))
        lock.lock(); defer { lock.unlock() }
        if let other = _referenceIndex { return other }
        _referenceIndex = built
        return built
    }

    /// How many packaged and reference foods the search indexes say carry `word` whole: a word many
    /// products are named by ("gochujang") is a word, not a misspelling.
    public func documentCount(of word: String) -> Int {
        let branded = brandedSource
        return source.documentCount(of: word) + (branded?.documentCount(of: word) ?? 0)
    }

    /// The person's own answer for exactly these words on a recipe surface (a correction, else a recipe
    /// pick), or nil. What a recipe search promotes to its first row.
    public func rememberedRecipeFood(for query: String) -> FoodItem? {
        rememberedAnswer(for: query, ranking: .ingredientIdentity)
    }

    /// The person's own searchable foods (recipe foods are not offered).
    public func ownFoods() -> [FoodItem] { userItems }

    /// The packaged products whose names pass the search gate for `query` and say little more, the
    /// base's and the branded file's, at most `limit` from each.
    public func packagedFoods(for query: String, maxNameCharacters: Int, limit: Int) -> [FoodItem] {
        let branded = brandedSource
        return source.packagedCandidates(forQuery: query, maxNameCharacters: maxNameCharacters, limit: limit)
            + (branded?.packagedCandidates(forQuery: query, maxNameCharacters: maxNameCharacters, limit: limit) ?? [])
    }

    /// Whether a TYPED search has been superseded: the task running it was cancelled because a newer
    /// keystroke replaced it (ingredient-search round, F9 — the recipe editor's typeahead cancels its
    /// detached search when the field changes). The typed path then stops at its next stage boundary,
    /// after retrieval or after scoring, and answers `[]`, which that caller already discards; a broad
    /// prefix such as "choc" hydrates ~9,000 rows and scores them for ~0.7 s on the simulator, so a
    /// fast typist no longer queues that work once per keystroke. A machine-generated query never stops
    /// early: a resolver or importer caller that happens to run in a cancelled task still gets its
    /// whole answer, never a silently truncated one.
    private func isSuperseded(_ typed: Bool) -> Bool {
        typed && Task.isCancelled
    }


    /// Inserts the row a `CuratedSearchAlias` phrase names (ingredient-search round, F7) — typed
    /// search only, so the resolver's `candidates(for:limit:ranking:)` and the importer's bind never see it.
    ///
    /// The row goes directly beneath the leading run of this person's own rows (their items and the
    /// rows they have logged), so on a cold catalog it is first; a correction is prepended afterwards
    /// by `promotingCorrection(_:for:limit:ranking:)` and so still wins. Nothing is filtered out: a copy of
    /// the target already in the list moves up, and the list is re-capped at `limit`. Inert when no
    /// phrase matches or the target does not resolve (an in-memory test catalog, a future rebuild).
    private func insertingCuratedAlias(
        into shown: [FoodItem], for query: String, limit: Int, isPersonal: (FoodItem) -> Bool
    ) -> [FoodItem] {
        guard limit > 0, let id = CuratedSearchAlias.targetID(forTyped: query),
              let target = source.item(id: id) else { return shown }
        var rows = shown.filter { $0.id != target.id }
        let slot = rows.prefix(limit - 1).prefix(while: isPersonal).count
        rows.insert(target, at: slot)
        return Array(rows.prefix(limit))
    }

    /// Like ``results(for:limit:stripsStopwords:context:ranking:)`` but pairs each item with its match score, for callers that gate
    /// on match quality (e.g. the meal-resolution review floor). Every row returned already carries
    /// every search token in its NAME.
    ///
    /// **Correction memory (fix 1.10) deliberately does not apply here.** A promoted correction has no
    /// score of its own, and every caller of this method spends the score on a CONFIDENCE gate —
    /// `minimumBindScore` / `confidentBindScore` in `DishTemplateLexicon` and
    /// `FoundationDishDecomposition` (fixes 1.1/1.2). Synthesising a score would silently let one
    /// correction promote a future quick-log past the review sheet, which is a different (and much
    /// larger) product decision than "show me my own answer first". The correction is a RETRIEVAL
    /// signal here, never a bind-confidence one.
    ///
    /// **This abstention is one of three defences, and on its own it is the weakest** — the 2026-08-23
    /// review found that the plan tier reaches its scores through `FoundationFoodSelectionModel`, which
    /// calls `FoodItemSearch.scoredResults(for:in:)` over its OWN index, not this method. The two that
    /// actually carry the weight are `FoundationFoodSelectionModel.deterministicIngredients`
    /// re-deriving every bind against an alias-free index, and `MealResolutionService.bindConfidence`
    /// re-scoring the whole item name through fix 1.8's `carries` floor. The AI-selection tier, which
    /// has neither, is capped by `MealResolutionService.retrievalGatedConfidence`.
    ///
    /// **Two ungated machine consumers of `results(for:limit: 1)` remain, both by design.**
    /// `MealResolutionService.fallbackMicronutrients` borrows the top row's micronutrient profile for a
    /// keyword-parsed meal — an ESTIMATE on a meal that is already `.low`/reviewed, where the user's
    /// own correction is a better guess than the scorer's — and
    /// `RecipeWebImporter.ingredientEstimate` binds imported ingredient lines the same way,
    /// on a recipe the user reviews before saving.
    /// Neither gates auto-commit, so neither needs the floor above.
    ///
    /// Research §26 fix 1.9's history tier does NOT reach those consumers: resolver and importer
    /// callers explicitly pass `.machineGenerated`. Whether they strip stopwords is independent.
    public func scoredResults(for query: String, limit: Int = 6, stripsStopwords: Bool = true) -> [(item: FoodItem, score: Int)] {
        FoodItemSearch.scoredResults(for: query, in: index(for: query, stripsStopwords: stripsStopwords, beside: userItems), limit: limit, stripsStopwords: stripsStopwords)
    }

    /// Puts the user's own remembered answer for `query` at rank 1 (research §26 fix 1.10).
    ///
    /// This is the "check aliases BEFORE the FTS gate" half of the fix: the promoted row is fetched by
    /// id, so it appears even when the FTS5 prefix-AND gate excludes it — which is the whole point,
    /// since the query that needed correcting is usually one whose gate returned the wrong rows (or
    /// none). A promotion never grows the result list: the row is de-duplicated out of `ranked` and the
    /// list is re-truncated to `limit`, so a caller asking for one row still gets one.
    ///
    /// **That truncation DISPLACES a row, and the displacement compounds through
    /// ``candidates(for:limit:ranking:)``.** The promoted food takes rank 1 and the previous last row of the
    /// window falls off — per FIRED PHRASE, so a resolver pool assembled from several sub-phrases loses
    /// one row for each phrase an alias answers (measured during the 2026-08-23 review: an alias on the
    /// SUB-PHRASE `cheese`, resolving the description `cheese pizza slice`, evicted
    /// *Cheeseburger (McDonalds)* from an 18-row pool — note the key was one word of the description,
    /// not the description itself, which is exactly how a short alias reaches many meals). Deliberate — the
    /// alternative is a pool one row longer than every caller's limit — but it means a correction is
    /// not purely additive, and a resolver bank pinned against a WARM catalog will differ from the cold
    /// one by more than the promoted row alone.
    ///
    /// Inert in three cases, all silent by design: no alias for this query, a query below
    /// `minimumQueryLength` (the searcher itself returns nothing there, so a two-letter key must not
    /// become a back door into the catalog), and an alias whose food no longer resolves — a branded
    /// row whose asset pack has been removed, or a user item since deleted.
    ///
    /// **A recipe pick (F9b) is promoted the same way, for `FoodSearchRanking.ingredientIdentity`
    /// only**, and only when the query has no correction: a correction is the explicit statement and
    /// answers first on every surface.
    private func promotingCorrection(
        _ ranked: [FoodItem], for query: String, limit: Int, ranking: FoodSearchRanking
    ) -> [FoodItem] {
        guard limit > 0,
              let corrected = rememberedAnswer(for: query, ranking: ranking, typed: TypedSearchScope.isTyped) else { return ranked }
        var promoted: [FoodItem] = [corrected]
        promoted.append(contentsOf: ranked.filter { $0.id != corrected.id })
        return Array(promoted.prefix(limit))
    }

    /// The person's own remembered answer for exactly `query`'s words: their correction (fix 1.10), or —
    /// on a `FoodSearchRanking.ingredientIdentity` search only — their recipe pick (F9b), the
    /// correction winning. Nil when neither exists, when the query is under `minimumQueryLength`, or
    /// when the food no longer resolves (a purged branded row, a deleted user item), or, for a `typed`
    /// search, when it is a catalog row such a search leaves out (`BundledRowCorrection.isMissingCarbohydrate`).
    /// The one lookup `promotingCorrection(_:for:limit:ranking:)` and ``candidates(for:limit:ranking:)`` share.
    private func rememberedAnswer(for query: String, ranking: FoodSearchRanking, typed: Bool = false) -> FoodItem? {
        let aliases = searchAliases
        let picks = ranking == .ingredientIdentity ? recipeSearchPicks : [:]
        guard !aliases.isEmpty || !picks.isEmpty else { return nil }
        let key = FoodItemSearch.normalized(query)
        guard key.count >= FoodItemSearch.minimumQueryLength,
              let rememberedID = aliases[key] ?? picks[key], let remembered = item(id: rememberedID) else { return nil }
        let isLeftOut = typed && BundledRowCorrection.isMissingCarbohydrate(remembered) && !userItems.contains { $0.id == rememberedID }
        return isLeftOut ? nil : remembered
    }

    /// The single food whose normalized name equals `normalizedName`, or nil. Priority: the user's
    /// manual entries, then the base catalog, then the branded catalog, then remaining user items.
    public func exactNameMatch(forNormalized normalizedName: String) -> FoodItem? {
        let users = userItems
        let branded = brandedSource
        // Manual user entries win ties (source priority manual > usda > aiResolved), matching the old
        // in-memory `Index.exactNameMatch`.
        if let manual = users.first(where: { $0.source == .manual && FoodItemSearch.normalized($0.name) == normalizedName }) {
            return manual
        }
        if let bundled = source.exactMatch(normalizedName: normalizedName) { return bundled }
        if let brandedMatch = branded?.exactMatch(normalizedName: normalizedName) { return brandedMatch }
        return users.first(where: { FoodItemSearch.normalized($0.name) == normalizedName })
    }

    /// Builds the candidate pool a meal description should be resolved against, mirroring the legacy
    /// `FoodSelectionCandidateBuilder.candidates(for:foodItems:)` but sourcing matches from SQLite.
    ///
    /// - Parameter description: The meal description to build the pool for.
    /// - Parameter limit: The most candidates in the pool.
    /// - Parameter ranking: how each sub-phrase's rows are ordered before they join the pool. The meal
    ///   resolver keeps the default; the recipe swap sheet passes
    ///   `FoodSearchRanking.ingredientIdentity` (F5), so a pool built from an ingredient's name leads
    ///   with rows that ARE that ingredient.
    ///
    /// **On the identity surface the person's remembered answer for the WHOLE description leads**
    /// (F9b, fix round 1): their correction or recipe pick for exactly those words is first, ahead of
    /// every sub-phrase block and exempt from the dish demotion, and the pool keeps its limit. The
    /// sub-phrases alone cannot carry it — they drop stop words, short and numeric tokens and every
    /// word past three ("2% milk" searches only "milk", "low sodium chicken broth" only 3-word runs),
    /// so a key the person typed is often never a sub-phrase, and a picked "Salad dressing, NFS, for
    /// salads" carries the carrier word "salad", so the demotion sank it beneath "Dressing, honey
    /// mustard, fat-free" (measured). The meal resolver (`.standard`) keeps
    /// the sub-phrase promotion only, so its pool and bind firewall are untouched.
    public func candidates(
        for description: String, limit: Int = 18, ranking: FoodSearchRanking = .standard
    ) -> [FoodSelectionCandidate] {
        let remembered = ranking == .ingredientIdentity && limit > 0
            ? rememberedAnswer(for: description, ranking: ranking) : nil
        let budget = remembered == nil ? limit : limit - 1
        // A remembered answer that fills the whole limit leaves no budget; with none, the pool is the
        // resolver's exactly as before this fix, whatever the limit.
        var rememberedIDs = Set(remembered.map { [$0.id] } ?? [])
        let selected = budget > 0 || remembered == nil
            ? pooledSubPhraseRows(
                for: description, limit: budget, ranking: ranking, excluding: remembered?.id, remembered: &rememberedIDs)
            : []
        // Prefer raw ingredients over assembled/prepared dishes for a bare-ingredient query (mirrors
        // FoodSelectionCandidateBuilder.candidates), so the candidate pool the resolver/AI draws from
        // isn't dominated by FNDDS "sandwich"/"on-bun" composites that outrank raw foods on data-type.
        let ordered = (remembered.map { [$0] } ?? []) + PreparedDishHeuristic.demotingDishes(selected, forQuery: description)
        return ordered.enumerated().map {
            FoodSelectionCandidate(id: $0.offset + 1, foodItem: $0.element, isRemembered: rememberedIDs.contains($0.element.id))
        }
    }

    /// Up to `limit` rows for `description`, de-duplicated and never `excluded` (the remembered answer
    /// ``candidates(for:limit:ranking:)`` puts first).
    ///
    /// **The resolver's pool is built per typed item** (food search review 2026-11-29, F7): the
    /// description is split the way the plan tier splits it (`MealItemSplitter`), each item's LEADING
    /// row comes first — the row a typed search for that item shows first, measure words stripped, so
    /// "a glass of wine" pools wine and not a branded "glass" — and then four rows from each of that
    /// item's own sub-phrases. Phrases used to be windows over the whole description, so "toasted
    /// white bread with butter" searched "bread butter" and pooled bread-and-butter pickles, while the
    /// cap could leave no room for plain butter. The recipe swap sheet's pool
    /// (`FoodSearchRanking.ingredientIdentity`) is one ingredient's name and keeps the old shape.
    private func pooledSubPhraseRows(
        for description: String, limit: Int, ranking: FoodSearchRanking, excluding excluded: UUID?,
        remembered: inout Set<UUID>
    ) -> [FoodItem] {
        var selected: [FoodItem] = []
        // Appends new rows up to `cap`; true once `selected` holds `cap`.
        func add(_ rows: [FoodItem], cap: Int) -> Bool {
            for match in rows where match.id != excluded && !selected.contains(where: { $0.id == match.id }) {
                guard selected.count < cap else { return true }
                selected.append(match)
            }
            return selected.count >= cap
        }
        let perItem = ranking == .standard
        let items = perItem ? Array(MealItemSplitter.items(from: description).prefix(Self.maximumPooledItems)) : [description]
        if perItem {
            // Each item's lead row: the person's own correction for one of the item's SUB-PHRASES when
            // there is one (it reaches the pool by sub-phrase alone, as it always did, so the bind
            // firewall measures the same thing), else the COLD scorer's leader for the item's food,
            // which reads no correction, pick or history.
            for item in items {
                let own = FoodSelectionCandidateBuilder.searchPhrases(from: item).lazy
                    .compactMap { self.rememberedAnswer(for: $0, ranking: ranking) }.first
                if let own { remembered.insert(own.id) }
                let lead = own.map { [$0] } ?? scoredResults(for: MealAmountText.foodText(of: item), limit: 1).map(\.item)
                if add(lead, cap: limit) { return selected }
            }
        }
        // Each item fills its share, then whatever room is left goes to the items in order.
        let share = max(4, (limit - selected.count) / max(items.count, 1))
        for pass in 0..<2 {
            for item in items {
                let cap = pass == 0 ? min(limit, selected.count + share) : limit
                // These are synthesized SUB-PHRASES: keep quantity tokens and keep history cold.
                for phrase in FoodSelectionCandidateBuilder.searchPhrases(from: item) where add(
                    results(for: phrase, limit: 4, stripsStopwords: false, context: .machineGenerated, ranking: ranking), cap: cap
                ) { break }
                if selected.count >= limit { return selected }
            }
        }
        return selected
    }

    /// The most typed items a resolver pool is built from; a longer meal's later items share the room
    /// the phrases of the first ones leave.
    static let maximumPooledItems = 8

    /// The fetched catalog rows a search may offer. A TYPED search (``TypedSearchScope``) leaves out the
    /// reference rows whose source gives no carbohydrate figure (`BundledRowCorrection.isMissingCarbohydrate`,
    /// the owner's decision of 2026-12-04), also one this person has logged: logging it again would
    /// count a wrong figure again. Every other search gets the rows as they are, and the person's own
    /// foods never pass through here.
    private static func offered(_ rows: [FoodItem]) -> [FoodItem] {
        guard TypedSearchScope.isTyped else { return rows }
        return rows.filter { !BundledRowCorrection.isMissingCarbohydrate($0) }
    }

    /// `stripsStopwords` reaches the SOURCE, not just the scorer: retrieval and scoring must gate on
    /// the same token set or the fetch cap truncates a set the scorer never asked for.
    ///
    /// A superseded typed search (``TypedSearchScope``) skips the branded fetch and the index build:
    /// its answer is dropped anyway (roadmap G1, F8).
    ///
    /// `own` are the rows beside the bundled lists: the person's own, and for a typed search the household's too.
    private func index(for query: String, stripsStopwords: Bool, beside own: [FoodItem]) -> FoodItemSearch.Index {
        let branded = brandedSource
        let base = source.candidates(forQuery: query, stripsStopwords: stripsStopwords)
        guard !TypedSearchScope.isSuperseded else { return .empty }
        let candidates = Self.offered(base + (branded?.candidates(forQuery: query, stripsStopwords: stripsStopwords) ?? []))
        guard !TypedSearchScope.isSuperseded else { return .empty }
        return FoodItemSearch.Index(foodItems: candidates + defaultReachedByID(for: query, stripsStopwords: stripsStopwords, among: candidates) + own)
    }

    /// The hand-picked default a query names that the gate cannot retrieve, because its name never
    /// says the typed word ("soda" names "Beverages, carbonated, cola, regular"): fetched by id so the
    /// scorer can rank it (`FoodPlainness.reachedByID(for:)`, food search review 2026-11-29, F1). Empty
    /// for every other query, and when the fetch already holds the row.
    private func defaultReachedByID(for query: String, stripsStopwords: Bool, among candidates: [FoodItem]) -> [FoodItem] {
        let tokens = FoodItemSearch.searchTokens(in: query, stripsStopwords: stripsStopwords)
        guard let reached = FoodPlainness.reachedByID(for: tokens), !candidates.contains(where: { $0.id == reached.id }),
              let row = source.item(id: reached.id) else { return [] }
        return [row]
    }

    /// Whether the leave-one-out fallback is allowed to run for `query` — it is, only when every
    /// token in the query is a word this catalog actually carries somewhere.
    ///
    /// **The distinction this draws, and why it is the whole point.** Relaxing a token is a
    /// zero-result aid for a word that is REAL but missing from a particular NAME: "plain" is
    /// ordinary food vocabulary, and "Yogurt, Greek, nonfat" simply does not spell it, so dropping
    /// it to find the yogurt helps. A word the catalog has never seen anywhere is a different
    /// situation wearing the same shape. Relaxing THAT one makes the app quietly decide the user
    /// mistyped, and answer a question they did not ask: type "apple zzznotfood" and get apples
    /// back, with nothing on screen admitting that half the query was discarded.
    ///
    /// The honest answer there is the deterministic miss, because a food the catalog does not stock
    /// is exactly the case the by-hand entry path exists for — and the seam that user-added
    /// ingredients will hang off, which is why the miss has to survive rather than be papered over.
    /// `FoodComposerSearchUITests.testEditedQueryMakesSettledRowsImmediatelyUntappable` is the
    /// behavioural pin.
    ///
    /// Bounded like the fetch it guards: it runs only on the typed zero-result path, only when a
    /// leave-one-out variant exists at all (2–3 tokens), and asks each source for a single row.
    private func mayRelaxOneToken(of query: String, stripsStopwords: Bool) -> Bool {
        guard !FoodItemSearch.partialQueryVariants(in: query, stripsStopwords: stripsStopwords).isEmpty
        else { return false }
        let tokens = FoodItemSearch.searchTokens(in: query, stripsStopwords: stripsStopwords)
        guard !tokens.isEmpty else { return false }
        let branded = brandedSource
        let user = typedItems
        return tokens.allSatisfy { token in
            if !source.candidates(forQuery: token, stripsStopwords: stripsStopwords, limit: 1).isEmpty {
                return true
            }
            if let branded,
               !branded.candidates(forQuery: token, stripsStopwords: stripsStopwords, limit: 1).isEmpty {
                return true
            }
            return user.contains {
                FoodItemSearch.nameCarriesQuery($0.name, query: token, stripsStopwords: stripsStopwords)
            }
        }
    }

    /// Fetches only leave-one-out AND variants after normal retrieval produced no presented rows.
    /// Source and scorer share ``FoodItemSearch/partialQueryVariants(in:stripsStopwords:)``; no
    /// single-token OR query exists, and every source fetch is bounded before hydration.
    private func partialIndex(for query: String, stripsStopwords: Bool) -> FoodItemSearch.Index {
        let variants = FoodItemSearch.partialQueryVariants(in: query, stripsStopwords: stripsStopwords)
        let branded = brandedSource
        var selected: [FoodItem] = []
        for variant in variants {
            let base = source.candidates(
                forQuery: variant, stripsStopwords: stripsStopwords,
                limit: FoodItemSearch.partialMatchCandidateLimit)
            let brandedItems = branded?.candidates(
                forQuery: variant, stripsStopwords: stripsStopwords,
                limit: FoodItemSearch.partialMatchCandidateLimit) ?? []
            for item in Self.offered(base + brandedItems) where !selected.contains(where: { $0.id == item.id }) {
                selected.append(item)
            }
        }
        for item in typedItems.prefix(Self.partialUserCandidateLimit)
        where !selected.contains(where: { $0.id == item.id }) {
            selected.append(item)
        }
        return FoodItemSearch.Index(foodItems: selected)
    }

    // MARK: - Resolution

    /// Point lookup by food-item id: user items first, then the base catalog, then the branded catalog.
    public func item(id: UUID) -> FoodItem? {
        let branded = brandedSource
        return allUserItems.first(where: { $0.id == id }) ?? source.item(id: id) ?? branded?.item(id: id)
    }

    /// Resolves a scanned product barcode: the food ``scan(_:)`` finds.
    public func item(forBarcode raw: String) -> FoodItem? { scan(raw)?.food }

    /// What a scan of `raw` finds: the person's own food first (a product they already paired via the label-scan flow: their
    /// numbers win), then the household's in its order, then the bundled lists (which only answer when the backing file is v2
    /// with barcode data; the shipped v1 file returns nil). `raw` may be any scanner rendering (UPC-A/EAN-13/EAN-8/GTIN-14) —
    /// comparison is on the normalized GTIN.
    ///
    /// A copy of a household food that only a recipe took (`FoodItem.isHouseholdCopy`) is no product the person saved: it
    /// never answers.
    public func scan(_ raw: String) -> FoodScan? {
        guard let normalized = FoodBarcode.normalized(raw) else { return nil }
        let household = householdFoods, branded = brandedSource
        let theirs = household.foods(withBarcode: normalized)
        if let user = allUserItems.first(where: { !$0.isHouseholdCopy && FoodBarcode.normalized(household.shown($0).barcode) == normalized }) {
            let shown = household.shown(user)
            return FoodScan(food: shown, place: .own, others: Self.saying(otherNumbersThan: shown, theirs))
        }
        if let first = theirs.first {
            return FoodScan(food: first, place: .household, others: Self.saying(otherNumbersThan: first, theirs))
        }
        return (source.item(barcode: normalized) ?? branded?.item(barcode: normalized)).map { FoodScan(food: $0, place: .catalog) }
    }

    /// Those of `foods` whose numbers differ from `chosen`'s and from those before them.
    private static func saying(otherNumbersThan chosen: FoodItem, _ foods: [FoodItem]) -> [FoodItem] {
        var seen = [chosen]
        // R2: bounded by the household's foods with one barcode.
        for food in foods where !seen.contains(where: { $0.hasSameNumbers(as: food) }) { seen.append(food) }
        return Array(seen.dropFirst())
    }

    /// Batch point lookup — each id resolves from the first source that has it (user > base >
    /// branded). Results are grouped by source, not returned in the caller's `ids` order.
    public func items(ids: [UUID]) -> [FoodItem] {
        guard !ids.isEmpty else { return [] }
        let branded = brandedSource
        let wanted = Set(ids)
        let users = allUserItems.filter { wanted.contains($0.id) }
        var resolvedIDs = Set(users.map(\.id))
        let bundled = source.items(ids: ids.filter { !resolvedIDs.contains($0) })
        resolvedIDs.formUnion(bundled.map(\.id))
        let brandedItems = branded?.items(ids: ids.filter { !resolvedIDs.contains($0) }) ?? []
        resolvedIDs.formUnion(brandedItems.map(\.id))
        let supplied = suppliedItems
        let rest = supplied.isEmpty ? [] : wanted.subtracting(resolvedIDs).compactMap { supplied[$0] }
        // First source that has an id wins: user items > base > branded > supplied (dedupe by id).
        return users + bundled + brandedItems + rest
    }

    /// The foods referenced by a single recipe's ingredients — what callers pass to MealBuilder /
    /// RecipeShareCodec instead of the whole catalog.
    public func items(forRecipe recipe: RecipeDefinition) -> [FoodItem] {
        items(ids: recipe.ingredients.map(\.foodItemId))
    }

    /// The foods referenced across several recipes (deduplicated) — for the meal-plan builder, which
    /// may match any existing recipe.
    public func items(forRecipes recipes: [RecipeDefinition]) -> [FoodItem] {
        items(ids: Array(Set(recipes.flatMap { $0.ingredients.map(\.foodItemId) })))
    }

    /// The (zero or one) food a recipe-editor input is currently bound to — enough to resolve its
    /// locked macros without materializing the full catalog.
    public func resolved(for input: ManualRecipeIngredientInput) -> [FoodItem] {
        items(ids: [input.selectedFoodItemId].compactMap { $0 })
    }
}
