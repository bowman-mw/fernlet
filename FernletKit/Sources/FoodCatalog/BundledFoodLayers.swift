import Foundation
import FernletFoundation
import FernletDomainModel

/// The generic-food layers that ship BESIDE `FoodCatalog.sqlite` as their own small SQLite files, in
/// the base's runtime schema (``FoodCatalogSchema``), read by ``SQLiteBundledFoodSource``.
///
/// The owner's 2026-11-13 "compact option": the committed base catalog is never regenerated for a data
/// change and holds only 202 of FNDDS's survey foods, so the rest ship as layers and
/// ``FoodCatalog/bundled(bundle:includesLayers:homeRegion:)`` unions them in through ``LayeredBundledFoodSource``:
///
/// - `FoodCatalogSurvey.sqlite` — FNDDS 2021-2023 (USDA, CC0): the 5,219 survey foods the base lacks,
///   with the base's own FDC-derived ids (`00000000-0000-5000-8000-<fdcId>`), source `usda`, category
///   "Survey (FNDDS) - …", per 100 g with FNDDS's household portions.
/// - `FoodCatalogCNF.sqlite` — Health Canada's Canadian Nutrient File 2026 (Open Government Licence –
///   Canada): the 2,339 foods that are Canadian rather than a copy of USDA data Fernlet already ships,
///   ids `00000000-0000-5000-8002-<Food_Code>`, source `FoodItemSource/canadianNutrientFile` (which
///   carries the licence's attribution line).
/// - `FoodCatalogRegional.sqlite` — Spain's everyday foods (AESAN's 2022 labels, source
///   `FoodItemSource/aesan`) regional dishes worked out from USDA foods (`FoodItemSource/fernletEstimate`)
///   and Chinese foods measured by Taiwan's Food and Drug Administration (`FoodItemSource/taiwanFDA`),
///   the owner's lists of 2026-12-02 and, for the Chinese dishes, 2026-12-30 (``RegionalFoods``).
///
/// Every layer row is typed `FoodDataType.supplementalReference`, the layers' own search tier: below
/// the base's foundation / survey / SR Legacy rows and above branded data for a plain query. Typed as
/// `survey`, the FNDDS rows displaced 238 pinned answers across the corpus suites — SR Legacy
/// ingredients lost to survey dishes ("salt" showed salted nuts) — so the layers fill in where the base
/// has no answer rather than reorder the answers it gives. On the recipe surfaces' identity order a
/// layer row sits below every base and branded row that is the typed ingredient
/// (`FoodItemSearch.ranksAhead`).
///
/// All are generated, never authored by hand: `Scripts/food-catalog/generic_layers.py` (and
/// `regional_layer.py` for the regional one) writes them by rule from
/// manifest-pinned inputs (`FoodDataSource/FoodCatalogLayerManifest.json`) and refuses to run if an id
/// repeats or collides with the base. A missing layer is logged and skipped; the catalog then answers
/// from what remains.
public nonisolated enum BundledFoodLayers {
    /// FNDDS 2021-2023's survey foods the base catalog does not ship.
    public static let surveyResourceName = "FoodCatalogSurvey"
    /// The Canadian Nutrient File 2026 foods kept by the generator's rules.
    public static let canadianNutrientFileResourceName = "FoodCatalogCNF"
    /// Spain's everyday foods and the regional dishes (``RegionalFoods``).
    public static let regionalResourceName = "FoodCatalogRegional"
    /// Every layer, in the order ``LayeredBundledFoodSource`` consults them after the base.
    public static let resourceNames = [surveyResourceName, canadianNutrientFileResourceName, regionalResourceName]

    /// Whose rows each layer file holds: what picks the layer a restored drink
    /// (``BundledAlcohol/restoredLayerItems(source:bundle:)``) belongs to.
    private static let rowSources: [String: FoodItemSource] = [
        surveyResourceName: .usda, canadianNutrientFileResourceName: .canadianNutrientFile
    ]

    /// The layers present in `bundle` (`nil` resolves to `.module`), each opened read-only; an absent or
    /// unreadable layer is logged and left out. Each layer is served with the drinks its build left
    /// out because their calories are all alcohol ("Vodka", "Gin": ``BundledAlcohol``), searched and
    /// resolved exactly like rows of the file.
    public static func sources(bundle: Bundle? = nil) -> [BundledFoodSource] {
        resourceNames.compactMap { name -> BundledFoodSource? in
            guard let source = SQLiteBundledFoodSource(bundle: bundle, resourceName: name) else {
                FernletAuditLog.log("foodCatalog.layer.missing", context: ["resource": name])
                return nil
            }
            let restored = rowSources[name].map { BundledAlcohol.restoredLayerItems(source: $0, bundle: bundle) } ?? []
            return restored.isEmpty ? source : SupplementedBundledFoodSource(primary: source, supplement: restored)
        }
    }
}

/// Several bundled sources served as ONE: the base catalog (with its supplement) first, then each
/// generic layer (``BundledFoodLayers``).
///
/// Every read is a union in layer order, de-duplicated by id with the earlier layer winning, so a row
/// the base already serves is never shown twice even if a layer were regenerated against an older
/// base. Point lookups (`item(id:)`, `exactMatch`, barcode) answer from the first layer that has the
/// row — the base before any layer, which keeps an exact-name bind on the row it has always bound.
/// Bounded forms fetch at most `limit` rows per layer and keep the first `limit` of the union, base
/// first. `count` is the sum of the layers' counts (their ids are disjoint by construction), and the
/// spelling vocabulary is every layer's words (`FoodSearchVocabulary` sums a word's counts).
///
/// **Typed searches only, bare rows apart.** The layers answer a search only inside a typed search
/// (`TypedSearchScope/isTyped`): exact-name lookups, brand-field and initialism pools and bounded
/// fetches from a machine-generated search (quick-log, the resolver, the swap sheet's pool) read the base
/// alone. Measured 2026-11-13: with the layers in the machine pools, "cup of
/// coffee" bound CONFIDENTLY to "Coffee creamer, liquid" and "string cheese" / "sprinkles" fell from a
/// confident bind to review. A person choosing from a typed list can weigh a layer row; an automatic
/// bind cannot. Id lookups (`item(id:)`, `items(ids:)`) always answer from every layer, so a logged
/// layer row still resolves.
///
/// One kind of layer row does reach a machine-generated candidate fetch (food search review
/// 2026-11-29, F1, the owner's call): the BARE row for the query (`FoodPlainness.bareFloor`) — "Milk,
/// NFS" for "milk", "Cheese, NFS" for "cheese", "Beer" for "beer", and a hand-picked default. The
/// base names its plain foods in long form ("Milk, whole, 3.25% milkfat, with added vitamin D"), so
/// without those rows an automatic bind for "1 cup of milk" chose among sheep, buffalo and dry milk by
/// name length. A bare row is the food typed and nothing else, so it cannot be the look-alike the
/// 11-13 measurement found ("Coffee creamer, liquid" is not bare for "coffee").
///
/// The other kind is a regional food asked for by its own name ("salmorejo", "tinga de pollo"):
/// ``RegionalFoods/isNamed(_:by:)``, whole names only, and in English only where the base has no row.
///
/// The recipe importer reads the rows' names rather than a fetch (`RecipeFoodMatcher`, 2026-12-02) and has a wider
/// rule of its own, in one place: AIProviders' `RecipeLayerRule` (the owner's decision of 2026-12-03). A bare row, a
/// regional food named whole and a row the owner picked by id answer as they do elsewhere; the layers' other rows
/// answer an import only when nothing else names the line's food, and the person is asked to check each one. No
/// other automatic search and no estimate nobody reviews reads those other rows.
///
/// Thread-safety: immutable after init; every layer is itself `Sendable`.
public nonisolated final class LayeredBundledFoodSource: BundledFoodSource, @unchecked Sendable {
    /// The most layers one source serves; more are dropped at init (a bound, not a use case).
    public static let maximumLayers = 8

    private let layers: [BundledFoodSource]

    /// Serves `layers` in order, the first being the one whose rows win a shared id.
    public init(layers: [BundledFoodSource]) {
        self.layers = Array(layers.prefix(Self.maximumLayers))
    }

    /// The layers a search may read: every layer inside a typed search, the base alone otherwise
    /// (see the type's "Typed searches only").
    private var searchLayers: ArraySlice<BundledFoodSource> {
        TypedSearchScope.isTyped ? layers[...] : layers.prefix(1)
    }

    /// Every layer's rows.
    public var count: Int { layers.reduce(0) { $0 + $1.count } }

    public func candidates(forQuery query: String, stripsStopwords: Bool) -> [FoodItem] {
        guard !TypedSearchScope.isTyped, layers.count > 1,
              let reading = FoodPlainness.Reading(
                searchTokens: FoodItemSearch.searchTokens(in: query, stripsStopwords: stripsStopwords),
                normalizedQuery: FoodItemSearch.normalized(query)
              ) else {
            return Self.union(searchLayers.map { $0.candidates(forQuery: query, stripsStopwords: stripsStopwords) })
        }
        // A machine-generated search: the base, plus each layer's bare rows for the query (see the
        // type's "Typed searches only"). R2: bounded by the layers and each one's capped fetch.
        var lists = [layers[0].candidates(forQuery: query, stripsStopwords: stripsStopwords)]
        // In English a regional food answers its own name only where the base has nothing for those words,
        // so "chorizo" binds what it always did.
        let readsNames = !InputLanguages.current.packs.isEmpty || lists[0].isEmpty
        for layer in layers.dropFirst() {
            lists.append(layer.candidates(forQuery: query, stripsStopwords: stripsStopwords).filter {
                Self.isBare($0, for: reading) || (readsNames && RegionalFoods.isNamed($0, by: query))
            })
        }
        return Self.union(lists)
    }

    /// Whether a layer row answers `reading`'s query by itself (``FoodPlainness/bareFloor``): the one
    /// kind of layer row a machine-generated search may read.
    private static func isBare(_ item: FoodItem, for reading: FoodPlainness.Reading) -> Bool {
        let name = FoodItemSearch.normalized(item.name)
        let tokens = Set(name.split(separator: " ").map(String.init))
        return reading.level(of: item, nameTokens: tokens, normalizedName: name) >= FoodPlainness.bareFloor
    }

    public func candidates(forQuery query: String, stripsStopwords: Bool, limit: Int) -> [FoodItem] {
        guard limit > 0 else { return [] }
        let lists = searchLayers.map { $0.candidates(forQuery: query, stripsStopwords: stripsStopwords, limit: limit) }
        return Array(Self.union(lists).prefix(limit))
    }

    public func item(id: UUID) -> FoodItem? {
        for layer in layers {
            if let item = layer.item(id: id) { return item }
        }
        return nil
    }

    /// Each layer is asked only for the ids the layers before it did not resolve.
    public func items(ids: [UUID]) -> [FoodItem] {
        guard !ids.isEmpty else { return [] }
        var remaining = ids
        var found: [FoodItem] = []
        for layer in layers where !remaining.isEmpty {
            let rows = layer.items(ids: remaining)
            let resolved = Set(rows.map(\.id))
            found += rows
            remaining.removeAll { resolved.contains($0) }
        }
        return found
    }

    public func exactMatch(normalizedName: String) -> FoodItem? {
        for layer in searchLayers {
            if let match = layer.exactMatch(normalizedName: normalizedName) { return match }
        }
        return nil
    }

    public func item(barcode: String) -> FoodItem? {
        for layer in layers {
            if let match = layer.item(barcode: barcode) { return match }
        }
        return nil
    }

    public func brandFieldCandidates(brandWord: String, productQuery: String, stripsStopwords: Bool, limit: Int) -> [FoodItem] {
        guard limit > 0 else { return [] }
        let lists = searchLayers.map {
            $0.brandFieldCandidates(brandWord: brandWord, productQuery: productQuery, stripsStopwords: stripsStopwords, limit: limit)
        }
        return Array(Self.union(lists).prefix(limit))
    }

    /// Every layer's index words, at most `limit` per layer.
    public func searchVocabulary(limit: Int) -> [FoodSearchTerm] {
        guard limit > 0 else { return [] }
        return layers.flatMap { $0.searchVocabulary(limit: limit) }
    }

    public func initialismCandidates(letters: [String], productQuery: String, limit: Int) -> [FoodItem] {
        guard limit > 0 else { return [] }
        let lists = searchLayers.map { $0.initialismCandidates(letters: letters, productQuery: productQuery, limit: limit) }
        return Array(Self.union(lists).prefix(limit))
    }

    /// Every layer's reference rows, the base's first, each id once.
    public func referenceNames(limit: Int) -> [FoodReferenceName] {
        var seen = Set<UUID>()
        let all = layers.flatMap { $0.referenceNames(limit: limit) }
        return Array(all.filter { seen.insert($0.id).inserted }.prefix(max(limit, 0)))
    }

    /// The base's products: the layers hold none.
    public func packagedCandidates(forQuery query: String, maxNameCharacters: Int, limit: Int) -> [FoodItem] {
        layers.first?.packagedCandidates(forQuery: query, maxNameCharacters: maxNameCharacters, limit: limit) ?? []
    }

    /// The word's count across the layers.
    public func documentCount(of word: String) -> Int {
        layers.reduce(0) { $0 + $1.documentCount(of: word) }
    }

    /// The lists concatenated in order, each id once (its first occurrence kept).
    private static func union(_ lists: [[FoodItem]]) -> [FoodItem] {
        var seen = Set<UUID>()
        var merged: [FoodItem] = []
        for list in lists {
            for item in list where seen.insert(item.id).inserted {
                merged.append(item)
            }
        }
        return merged
    }
}
