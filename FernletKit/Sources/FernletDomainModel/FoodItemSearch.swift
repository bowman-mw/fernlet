// FoodItemSearch.swift
// SPM carve-up: pure relevance-search value logic over `FoodItem`, carved out of the
// app-layer FoodDataCatalog. The catalog's SQLite/bundled-store path sits ABOVE this and
// uses it; this layer references only domain value types (FoodItem / FoodItemSource /
// FoodDataType), so it belongs in FernletDomainModel.

import Foundation

/// Restaurant-chain token lexicon for brand-aware food-search ranking.
///
/// Lets ``FoodItemSearch`` detect a brand-flavored query ("mcdonalds fries") and flip the data-type
/// priority so restaurant/branded entries outrank USDA reference foods only when a chain was
/// actually named.
public nonisolated enum FoodBrandLexicon {
    nonisolated private static let chains: Set<String> = [
        "mcdonalds", "wendys", "burger king", "taco bell", "chick fil a", "subway",
        "starbucks", "chipotle", "dominos", "pizza hut", "kfc", "popeyes", "five guys",
        "shake shack", "in n out", "whataburger", "sonic", "jack in the box",
        "panda express", "olive garden", "applebees", "chilis", "red lobster",
        "outback", "panera", "dunkin", "arbys", "dairy queen", "hardees", "carls jr",
        "del taco", "wingstop", "buffalo wild wings", "cracker barrel", "ihop",
        "dennys", "waffle house", "friendlys", "bojangles", "checkers", "rallys",
        "long john silvers", "captain d"
    ]

    nonisolated public static func isRestaurantChain(_ text: String) -> Bool {
        let n = FoodItemSearch.normalized(text)
        return chains.contains { n.contains($0) }
    }

    /// The chain a run-together word spells ("chickfila" → "chick fil a"), or nil. Only multi-word
    /// chains qualify; a one-word chain already is its own spelling. Feeds ``FoodSearchVocabulary``'s
    /// offered suggestion, never a silent rewrite.
    nonisolated public static func chainSpelling(forRunTogether word: String) -> String? {
        chains.first { $0.contains(" ") && $0.replacingOccurrences(of: " ", with: "") == word }
    }

    /// Whether `query` names a restaurant chain as WORDS (`namedChains(in:)`), which flips the
    /// data-type priority to restaurant/branded first.
    ///
    /// Roadmap G1, F11 (2026-11-13): this used to be a raw substring test, so a chain spelled inside
    /// another word or a food word that is also a chain's name flipped the order — "chipotle chicken"
    /// (the pepper) and "green chilis" (the vegetable) came back branded-first. It now shares
    /// ``matchedChainTokens(in:)``'s word-boundary, possessive-aware reading.
    nonisolated public static func queryContainsBrandToken(_ query: String) -> Bool {
        !namedChains(in: query).isEmpty
    }

    /// Chain names that are also ordinary food words — "chipotle" the pepper, "chilis" the plural of
    /// chili — each with the menu words that make a following mention the restaurant ("chipotle
    /// burrito bowl"). Such a chain reads as the restaurant only when typed as a possessive ("Chili's"),
    /// typed alone, or followed by one of its menu words ("chilis burger"); each chain has its own, so
    /// "green chilis quesadilla" stays a dish of chilis. FROZEN ENGLISH MATCHING INPUT.
    nonisolated private static let foodWordChains: [String: Set<String>] = [
        "chipotle": ["burrito", "burritos", "bowl", "bowls", "quesadilla", "quesadillas", "menu"],
        "chilis": ["burger", "burgers", "fajitas", "menu"]
    ]

    /// Every chain `text` names as whole words, sorted: a chain's words must stand as words in the
    /// normalized text or in its possessive-collapsed form ("chili s" → "chilis"); a food-word chain
    /// also needs the restaurant reading described at `foodWordChains`. R2: one pass over `chains`.
    nonisolated static func namedChains(in text: String) -> [String] {
        let plainWords = FoodItemSearch.normalized(apostropheNormalized(text)).split(separator: " ").map(String.init)
        let collapsedWords = possessiveCollapsed(plainWords.joined(separator: " ")).split(separator: " ").map(String.init)
        let plain = " " + plainWords.joined(separator: " ") + " "
        let collapsed = " " + collapsedWords.joined(separator: " ") + " "
        return chains.filter { chain in
            let typedPlain = plain.contains(" \(chain) ")
            guard typedPlain || collapsed.contains(" \(chain) ") else { return false }
            guard let menuWords = foodWordChains[chain] else { return true }
            guard typedPlain else { return true }   // typed as a possessive: the restaurant
            guard let at = collapsedWords.firstIndex(of: chain) else { return false }
            return collapsedWords.count == 1 || collapsedWords[(at + 1)...].contains(where: menuWords.contains)
        }.sorted()
    }

    /// The token-level twin of ``queryContainsBrandToken(_:)``: every chain name (not just whether one
    /// exists) that `text` contains as a normalized substring, sorted for a deterministic order.
    ///
    /// Added for research §26 fix 1.5 — `DishTemplateLexicon` needs to name WHICH chain a description
    /// mentioned (to surface it as an unmatched item) rather than only a yes/no signal, and this reuses
    /// `chains` instead of a caller re-deriving its own copy.
    ///
    /// **Widened by the fix's adversarial review, finding F1 — THIS function only.**
    /// `FoodItemSearch.normalized` maps an apostrophe to a bare SPACE (it keeps only letters/numbers),
    /// so "McDonald's" normalizes to "mcdonald s" — two tokens — while the lexicon entry is spelled
    /// "mcdonalds", the already-collapsed possessive. 12 of `chains`' 43 entries are canonically
    /// possessive (McDonald's, Wendy's, Arby's, Applebee's, Chili's, Denny's, Hardee's, Friendly's,
    /// Rally's, Domino's, Carl's Jr., Long John Silver's), so the CORRECT spelling of each one used to
    /// be silently missed while the incidentally-already-collapsed spelling worked. This also checks a
    /// possessive-collapsed form of `text` (a lone "s" token folded back onto the word before it —
    /// "mcdonald" + "s" → "mcdonalds") in addition to the plain normalized form.
    /// ``queryContainsBrandToken(_:)`` now reads the same way (roadmap G1, F11, 2026-11-13: §37 Q7's
    /// token-boundary question, answered as "words, not substrings"); both go through
    /// `namedChains(in:)`, which also keeps "chipotle" and "chilis" as food words unless the text
    /// reads as the restaurant.
    ///
    /// **Widened again, same review, the Lm-apostrophe finding.** U+2019/U+2018 (the curly "smart
    /// quote" apostrophes iOS text fields insert by default) already work with NO further change here:
    /// they are Unicode punctuation, not letters, so `FoodItemSearch.normalized` already treats them as
    /// a separator exactly like the ASCII `'` — "wendy’s" normalizes to "wendy s" and the possessive
    /// collapse above reunites it. U+02BC (MODIFIER LETTER APOSTROPHE) and U+02BB (MODIFIER LETTER
    /// TURNED COMMA) are different: Unicode category **Lm — letters** — so `Character.isLetter` is
    /// TRUE for them and `normalized()` keeps one fused INSIDE its word run instead of splitting on it:
    /// "wendyʼs" (U+02BC) normalizes to the single token "wendyʼs", which neither the raw substring
    /// check nor the possessive collapse (which needs a SEPARATE trailing "s" token to reunite) can
    /// ever match against the lexicon's "wendys". Reachable from third-party/locale keyboards and text-
    /// canonicalization pipelines that map the apostrophe to U+02BC. `apostropheNormalized` below
    /// pre-maps these to the ASCII apostrophe before normalization runs, so they fall through the SAME
    /// separator + collapse path U+2019/U+2018/`'` already use — `FoodItemSearch.normalized` itself is
    /// still not touched.
    nonisolated public static func matchedChainTokens(in text: String) -> [String] {
        namedChains(in: text)
    }

    /// Replaces Unicode letter-class (Lm) apostrophe look-alikes with the plain ASCII apostrophe —
    /// see ``matchedChainTokens(in:)``'s Lm-apostrophe note. U+A78C (LATIN SMALL LETTER SALTILLO) is
    /// visually near-identical to U+02BC and included for the same reason, though its real source is
    /// different (some Mexican indigenous orthographies use it as a real letter). Deliberately local
    /// to this file: `FoodItemSearch.normalized` is not touched, so nothing outside brand-chain
    /// matching changes shape.
    nonisolated private static func apostropheNormalized(_ text: String) -> String {
        let lmApostrophes: Set<Character> = ["\u{02BC}", "\u{02BB}", "\u{A78C}"]
        return String(text.map { lmApostrophes.contains($0) ? "'" : $0 })
    }

    /// Reunites a normalized possessive split ("mcdonald s" → "mcdonalds") back into one token —
    /// see ``matchedChainTokens(in:)``'s F1 note. A lone single-character "s" token is folded onto
    /// the token immediately before it; every other token passes through unchanged. A standalone "s"
    /// arising from anything OTHER than a stripped apostrophe is not a realistic token in typed food
    /// text, so this is safe as a general collapse rather than a per-chain special case.
    nonisolated static func possessiveCollapsed(_ normalizedText: String) -> String {
        let tokens = normalizedText.split(separator: " ").map(String.init)
        var collapsed: [String] = []
        for token in tokens {
            if token == "s", let last = collapsed.indices.last {
                collapsed[last] += "s"
            } else {
                collapsed.append(token)
            }
        }
        return collapsed.joined(separator: " ")
    }
}

/// Pure relevance search over ``FoodItem``s: normalization, tokenization, scoring, and ranking.
///
/// The in-memory half of food search — the SQLite-backed `FoodCatalog` sits above it and reuses
/// the same normalization/token/variant helpers (`searchTokens`, `matchVariants`) so its FTS5
/// candidate query stays in lockstep with this scorer's hard match gate.
///
/// **Ranking, in the order the keys are applied.** Research §26's coupled increment (fixes
/// 1.6/1.7a/1.8) changed steps 1 and 4 and added step 5 and left steps 2 and 3 as they were — option
/// (a), data type above the score. F1 (2026-11-29) added step 2a above the data type for the standard
/// order; where 2a is off, data type still outranks the score. Fix 1.9 then added
/// step 1a ABOVE all of them, and only for callers that hand in a non-empty ``FoodSearchHistory``.
/// 1. the hard match gate — every *search token* must equal-or-prefix some indexed token, where the
///    search tokens are stopword-filtered by position (fix 1.6, see ``searchTokens(in:stripsStopwords:)``);
/// 1a. **the history tier** — a food this person has logged outranks one they have not, and among
///    logged foods the `log(1 + count)` × recency-decayed weight orders them (fix 1.9, see
///    ``FoodSearchHistory``). It sits above `sourcePriority`, which is §14's published hierarchy
///    ("From History" is tier 1, above Custom and Common). It **re-ranks only**: the key is read
///    after the gate and both of fix 1.8's floors have already rejected everything they reject, so a
///    history weight can never present a row the cold pipeline refused. `history` defaults to
///    ``FoodSearchHistory/empty`` on every entry point, and ``scoredResults(for:in:limit:stripsStopwords:)``
///    has no parameter for it at all — so every confidence gate is cold by construction;
/// 1b. **the ingredient-identity key, recipe surfaces only** (ingredient-search round F5, 2026-09-30)
///    — ABOVE 1a, and only for a caller that passes ``FoodSearchRanking/ingredientIdentity``: a row
///    whose name IS the typed ingredient (``FoodIngredientIdentity``) outranks every row that only
///    contains its words, and the keys below order each side. For a typed compound a USDA reference
///    row that names it ("Milk, whole" for "whole milk") is a higher identity level, read AFTER history
///    and source (between step 2's two halves), so it orders USDA rows and never outranks the person's
///    own or logged food. Like history it re-ranks rows the floors already admitted and never adds
///    one; unlike history it reaches no resolver pool and no confidence gate (`scoredResults` passes
///    ``FoodSearchRanking/standard``). One row is added, as under 2a: a drink the query names by a
///    word its row never says ("bourbon" names "Whiskey", `FoodPlainness.drinkNames`) is fetched by
///    id, scored for the row's own word, and leads as the typed ingredient, below a row this person
///    has logged (2026-11-30). And one row may lead the catalog rows that are the ingredient: the
///    row a hand-picked recipe default names for a query that is exactly its word (a bare "flour" is
///    all-purpose wheat flour, `FoodPlainness.recipeDefaults`, 2026-12-01), read where the compound
///    level is, so never above the person's own or logged food;
/// 2. `sourcePriority` (manual > Open Food Facts > USDA > AI), then brand-aware `dataTypePriority`,
///    ABOVE the score.
///    A plain ingredient query therefore keeps generic USDA rows above commercial titles whose
///    supplier is only stored in `brandSource`; an explicit recognized restaurant cue is the exception;
/// 2a. **the plain-food key, standard order only** (food search review 2026-11-29, F1) — between
///    step 2's two halves, for a finished query that names no brand: generic reference rows lead
///    commercial ones, as before, and among each ``FoodPlainness`` decides before the data type does.
///    The row that is just the typed food leads ("Milk, NFS", "Beer", "Apple, raw"), then rows that
///    are the food, dishes of it, rows that say the words whole, and last rows that only hold a typed
///    word inside a longer one (Beerwurst for "beer") or are a product the query did not name. With
///    the key on, survey rows share SR Legacy's tier, so the score orders them. It re-ranks rows the
///    floors already admitted and changes no score, so every confidence gate keeps its meaning. One
///    exception to "already admitted": a hand-picked default whose name never says the typed word
///    ("soda" names a cola row) is fetched by id and scored for the word its name does use
///    (``FoodPlainness/reachedByID(for:recipeOrder:)``), so its score stays a real one, under the confident floor;
/// 3. the relevance score (exact/prefix/substring name hits, per-token coverage, length penalty,
///    preparation and form-specificity biases), then the name as a final tie-break;
/// 4. **the search floor** — a row whose NAME does not carry every search token is dropped rather
///    than presented undifferentiated beside real hits, AND it must clear ``minimumBindScore``
///    (fix 1.8's two halves — see ``nameCarriesQuery(_:query:stripsStopwords:)``). Applied during scoring, so a
///    floored row never enters the ranking at all;
/// 5. **prepared-dish demotion** — for a query whose head noun is not a dish word, assembled dishes
///    sink below the raw ingredients, but only below ingredients that match at least as well
///    (fix 1.7a, see ``PreparedDishHeuristic/demotingDishes(scored:forQuery:)``). Applied to a
///    bounded window (`demotionWindow`) BEFORE the caller's `limit`, so it can surface a row the
///    top-6 truncation would otherwise have hidden, without paying a per-keystroke cost over the
///    whole result set.
///
/// `minimumBindScore`/`confidentBindScore` are the confidence floors quick-log binding applies to
/// `scoredResults`.
public nonisolated enum FoodItemSearch {
    nonisolated public static let minimumQueryLength = 3

    /// Minimum score for a query to be allowed to *bind* to a catalog item. Below this the top
    /// hit matched only via category/tags (no real name signal) and is treated as no match.
    nonisolated public static let minimumBindScore = 1
    /// At or above this score a single-item bind is considered confident. The 57-query cold panel
    /// fixes this at 368: it caps confidently-wrong top rows at 13 (from 19 at 250), preserves the
    /// source-backed whole-description acceptance boundary, and leaves 68 of 95 audited template
    /// components high. Between `minimumBindScore` and this, the bind is kept but reviewed.
    nonisolated public static let confidentBindScore = 368
    /// Storage-only upper bound for a persisted component bind score. It does not participate in
    /// retrieval or ranking; it rejects corrupt or foreign values before they imply a real match.
    nonisolated public static let maximumStoredBindScore = 10_000

    /// Partial matching is a last resort for a typed multi-word query. At most this many token
    /// variants may be queried, which keeps a misspelling from becoming an unbounded OR search.
    nonisolated public static let partialMatchMaximumVariants = 3
    /// A fallback may hydrate only this many rows per leave-one-out variant before ranking.
    nonisolated public static let partialMatchCandidateLimit = 24

    /// How many ranked rows the prepared-dish demotion considers before the caller's
    /// `limit` is applied.
    ///
    /// Bounded on purpose (Power-of-10 rule 2): a broad prefix hydrates up to `candidateFetchLimit`
    /// (10,000) rows, and `PreparedDishHeuristic.isPreparedDish` normalizes a name per row, so an
    /// unbounded pass would add a five-figure string fold to every typeahead keystroke. Ten times the
    /// default result limit is far more than any surface shows and leaves ample room for demotion to
    /// pull a raw ingredient up from below the fold.
    nonisolated static let demotionWindow = 60

    /// A prebuilt search index over a food list: normalized names and token sets per item.
    ///
    /// Build once per catalog snapshot and reuse across queries — construction does the per-item
    /// normalization so each query only normalizes itself.
    public struct Index: Sendable {
        fileprivate let entries: [Entry]

        public init(foodItems: [FoodItem]) {
            self.entries = foodItems.map { foodItem in
                let name = FoodItemSearch.normalized(foodItem.name)
                let category = FoodItemSearch.normalized(foodItem.category)
                let tags = foodItem.tags.map { FoodItemSearch.normalized($0) }.joined(separator: " ")
                let searchable = [name, category, tags].joined(separator: " ")
                return Entry(
                    foodItem: foodItem,
                    normalizedName: name,
                    nameTokens: Set(name.split(separator: " ").map(String.init)),
                    searchableTokens: FoodItemSearch.indexTokens(in: searchable)
                )
            }
        }

        /// The immutable empty index. `Index`/`Entry` hold only `Sendable` values and `entries`
        /// is assigned once in `init`, so the constant is concurrency-safe by construction.
        public static let empty = Index(foodItems: [])

        fileprivate func matches(
            _ query: SearchQuery, limit: Int, history: FoodSearchHistory, now: Date, ranking: FoodSearchRanking,
            brandAware: Bool, brandFieldPools: [BrandFieldPool]
        ) -> [FoodItem] {
            scoredMatches(
                query, limit: limit, history: history, now: now, ranking: ranking, brandAware: brandAware,
                brandFieldPools: brandFieldPools
            ).map(\.foodItem)
        }

        /// Scores, ranks, floors and demotes — steps 1–5 of the ordering documented on
        /// ``FoodItemSearch``. `query` carries both the stopword-stripped tokens the gate and the
        /// scorer use and the full normalized text the brand lexicon and the dish heuristic read.
        ///
        /// `history` has NO default here on purpose (fix 1.9): both call sites state which path they
        /// are on, so `scoredResults`' cold guarantee is visible at the call site rather than inferred
        /// from an omitted argument. `ranking` has none for the same reason (F5): `scoredResults` passes
        /// ``FoodSearchRanking/standard`` explicitly, so no confidence gate ever reads identity.
        fileprivate func scoredMatches(
            _ query: SearchQuery,
            limit: Int,
            history: FoodSearchHistory,
            now: Date,
            ranking: FoodSearchRanking,
            brandAware: Bool,
            brandFieldPools: [BrandFieldPool] = []
        ) -> [(foodItem: FoodItem, score: Int)] {
            let isBrandQuery = FoodBrandLexicon.queryContainsBrandToken(query.normalized)
            // Fix 1.8's BOTH floors, applied as part of scoring so a floored row never enters the
            // ranking: name-substring carriage (`carries`) and the score floor at `minimumBindScore`. Fix
            // 1.7a then reorders a bounded window of what survives (see `demotionWindow`), before
            // `limit`, so demotion can surface a row from below the fold.
            // Fix 1.9's weight is resolved ONCE PER ROW here, not inside the comparator. A broad prefix
            // hydrates up to `candidateFetchLimit` (10,000) rows, so a lookup inside `ranksAhead` would
            // run O(n log n) times — a six-figure count of dictionary probes on a per-keystroke path —
            // to answer a question with only n distinct answers. F5's identity key is resolved the
            // same way, once per row, by `markingIdentity` — and only on the recipe surfaces.
            // F1 (2026-11-29): one hand-picked default never says the typed word ("soda" names a cola
            // row). The catalog fetched it by id; it is scored for the word its own name uses.
            // The recipe order reads the drinks among them (2026-11-30): there the row leads as the
            // typed ingredient (`RankedRow.namesDrink`), because no plain order ranks it first.
            let recipeOrder = ranking == .ingredientIdentity
            let reached = isBrandQuery ? nil : FoodPlainness.reachedByID(for: query.tokens, recipeOrder: recipeOrder)
            let scored = entries.compactMap { entry -> RankedRow? in
                if let reached, entry.foodItem.id == reached.id {
                    var row = FoodItemSearch.rowReachedByID(entry, saidAs: reached.saidAs, history: history, now: now)
                    row?.namesDrink = recipeOrder
                    return row
                }
                guard FoodItemSearch.carries(query.tokens, nameTokens: entry.nameTokens, name: entry.normalizedName),
                      let score = FoodItemSearch.score(entry, query: query),
                      score >= FoodItemSearch.minimumBindScore else { return nil }
                return RankedRow(entry: entry, score: score, history: history.weight(for: entry.foodItem.id, now: now))
            }
            let branded = brandAware
                ? FoodItemSearch.markingTypedBrand(scored, query: query, pools: brandFieldPools, history: history, now: now)
                : scored
            let identified = FoodItemSearch.markingIdentity(branded, query: query, ranking: ranking, isBrandQuery: isBrandQuery)
            // F1 (2026-11-29): the standard order of a finished query that names no brand reads the
            // plain-food key and ranks survey rows with SR Legacy's. The recipe order, a brand query and
            // a word still being typed do not.
            let plain = FoodItemSearch.markingPlainness(identified, query: query, ranking: ranking, isBrandQuery: isBrandQuery)
            let rows = (plain ?? identified)
                .sorted { first, second in
                    FoodItemSearch.ranksAhead(first, second, isBrandQuery: isBrandQuery, plainOrder: plain != nil)
                }
            let ranked = leadingWithTheSingularsPlainRow(
                rows.map { (foodItem: $0.foodItem, score: $0.score) },
                leaderIsThePersonsOwn: rows.first.map {
                    $0.history > 0 || FoodItemSearch.sourcePriority($0.foodItem.source) > FoodItemSearch.sourcePriority(.usda)
                } ?? false,
                query: query, standardOrder: ranking == .standard && !isBrandQuery
            )
            return FoodItemSearch.demotingWindow(of: ranked, limit: limit, query: query.normalized)
        }

        /// A typed plural that does not reach its food is answered by the plain food of its singular
        /// (the owner, 2026-11-30): "beers" leads with "Beer", "tacos" with "Taco, NFS", "margaritas"
        /// with "Margarita". A plain row is named in the singular, and a plural's phrase score has no
        /// singular reading, so the row scored under the floor: "2 beers" bound a root-beer candy,
        /// "2 tacos" a bag of tortilla chips, and "margaritas" found nothing.
        ///
        /// Narrow on purpose. It reads the standard order of a query that names no brand, whether or
        /// not the plural reads as a finished word: no catalog name says "margaritas", so that word
        /// looked half typed and the plain order was off for it. It does nothing when the plural already leads with its food or a
        /// variety of it (`FoodPlainness.reachesTheFood`: "eggs" keeps "Eggs, Grade A, Large", "bagels"
        /// its egg bagel, "potatoes" its baked potato; which variety should lead a plural is not this
        /// rule's question), or with the person's own or logged food. A generic layer's variety is not
        /// the food reached: a regional row written in the plural ("Tacos, barbacoa", "Frankfurter-type
        /// pork sausages, Spain") led "tacos" and "sausages" only because the plain row is singular.
        /// And it takes the singular's LEADING row only when that row is the plain answer for the
        /// singular (`FoodPlainness.isPlainAnswer`). The row comes first with the score its singular reading
        /// earned; the rest of the list is unchanged.
        /// R2: at most ``SearchQuery/maximumSingularReadings`` more scoring passes over this index.
        private func leadingWithTheSingularsPlainRow(
            _ ranked: [(foodItem: FoodItem, score: Int)], leaderIsThePersonsOwn: Bool, query: SearchQuery, standardOrder: Bool
        ) -> [(foodItem: FoodItem, score: Int)] {
            guard standardOrder, !leaderIsThePersonsOwn, !query.singularReadings.isEmpty else { return ranked }
            if let leader = ranked.first, FoodPlainness.reachesTheFood(leader.foodItem, for: query.effective) { return ranked }
            for reading in query.singularReadings {
                let lead = scoredMatches(
                    reading, limit: 1, history: .empty, now: Date(timeIntervalSince1970: 0), ranking: .standard, brandAware: false
                ).first
                guard let lead, FoodPlainness.isPlainAnswer(lead.foodItem, for: reading.effective) else { continue }
                return [lead] + ranked.filter { $0.foodItem.id != lead.foodItem.id }
            }
            return ranked
        }

        public func exactNameMatch(for normalizedName: String) -> FoodItem? {
            entries
                .filter { $0.normalizedName == normalizedName }
                .sorted {
                    if FoodItemSearch.sourcePriority($0.foodItem.source) != FoodItemSearch.sourcePriority($1.foodItem.source) {
                        return FoodItemSearch.sourcePriority($0.foodItem.source) > FoodItemSearch.sourcePriority($1.foodItem.source)
                    }
                    return $0.foodItem.name.localizedStandardCompare($1.foodItem.name) == .orderedAscending
                }
                .first?
                .foodItem
        }

        /// One indexed food with its precomputed normalized name and token sets.
        ///
        /// Internal to the index; exists so scoring never re-normalizes catalog text per query.
        fileprivate struct Entry: Sendable {
            var foodItem: FoodItem
            var normalizedName: String
            var nameTokens: Set<String>
            var searchableTokens: [String]
        }
    }

    /// One row that passed the gate and both floors, with every per-row ranking input already resolved
    /// — the history weight (fix 1.9) and, on the recipe surfaces, the ingredient-identity flag (F5) —
    /// so the comparator only compares integers.
    fileprivate struct RankedRow {
        let foodItem: FoodItem
        let score: Int
        let history: Int
        let nameTokens: Set<String>
        /// The row's ``FoodIngredientIdentity`` level: ``FoodIngredientIdentity/compoundLevel`` (2) for a
        /// USDA reference row naming the typed compound, ``FoodIngredientIdentity/ingredientLevel`` (1)
        /// for any other row that IS the typed ingredient, 0 otherwise — and 0 for every row under
        /// ``FoodSearchRanking/standard``, which makes the key inert there. `ranksAhead` reads it twice:
        /// non-zero first, above history; the level itself after history and source.
        var identity = 0
        /// Whether the row agrees with a brand the person typed (``FoodBrandAgreement``). Set only on the
        /// typed surface (`brandAware`); false everywhere else, which makes the key inert there.
        var brandAgrees = false
        /// Whether the row came from a ``BrandFieldPool``: its brand field says the typed brand and its
        /// name does not. False for every row the gate matched, which makes the key inert without pools.
        var viaBrandField = false
        /// The row's plain-food key (``FoodPlainness/rank(level:dataType:)``) under the standard order;
        /// 0 for every row when the plain order is off (`markingPlainness`).
        var plainness = 0
        /// Whether the row is the drink the query names by another word, on the recipe surfaces
        /// (`FoodPlainness.drinkNames`: "bourbon" names "Whiskey"). It then counts as the typed
        /// ingredient and leads the rows that merely contain the word; a row this person has logged
        /// still comes first. False for every row under ``FoodSearchRanking/standard``, where the
        /// plain order ranks the same row.
        var namesDrink = false
        let normalizedName: String

        init(entry: Index.Entry, score: Int, history: Int) {
            self.foodItem = entry.foodItem
            self.score = score
            self.history = history
            self.nameTokens = entry.nameTokens
            self.normalizedName = entry.normalizedName
        }
    }

    /// Marks the rows that agree with a brand the query names (the 2026-10-29 targeted brand fixes, see
    /// ``FoodBrandAgreement``), and adds the typed brand's products whose names never say it (`pools`,
    /// 2026-11-09). Inert — nothing marked or added, the order unchanged — when the query names no
    /// brand. Typed surface only: `scoredResults` and the resolver never pass `brandAware`.
    ///
    /// The brand fields are normalized here, over the rows that survived the gate, and only when the
    /// query could name a brand at all (two or more words, or a chain) — not in ``Index``, which would
    /// pay for every hydrated row of every broad one-word prefix.
    /// R2: bounded passes over `rows` and over each of the (at most two) pools.
    fileprivate static func markingTypedBrand(
        _ rows: [RankedRow], query: SearchQuery, pools: [BrandFieldPool], history: FoodSearchHistory, now: Date
    ) -> [RankedRow] {
        guard query.tokens.count >= 2 || FoodBrandLexicon.queryContainsBrandToken(query.normalized) else { return rows }
        let texts = rows.map(brandText)
        let matchedIDs = Set(rows.map(\.foodItem.id))
        let extras = pools.map { brandFieldRows(of: $0, excluding: matchedIDs, history: history, now: now) }
        var brandFieldOnly: [[String]: Int] = [:]
        for (pool, extra) in zip(pools, extras) { brandFieldOnly[pool.run] = extra.count }
        guard let typed = FoodBrandAgreement.typedBrand(
            tokens: query.tokens, normalizedQuery: query.normalized, matched: texts, brandFieldOnly: brandFieldOnly
        ) else { return rows }
        let marked = zip(rows, texts).map { row, text in
            var marked = row
            marked.brandAgrees = typed.agrees(text)
            return marked
        }
        guard let run = typed.run, let chosen = zip(pools, extras).first(where: { $0.0.run == run }) else { return marked }
        return marked + chosen.1
    }

    /// One ranked row as the brand rule reads it. A food the person made by hand or had estimated for
    /// them is personal: its brand field is the app's label, so its name speaks for the brand.
    private static func brandText(_ row: RankedRow) -> FoodBrandAgreement.Row {
        FoodBrandAgreement.Row(
            normalizedName: row.normalizedName,
            normalizedBrand: normalized(row.foodItem.brandSource ?? ""),
            isPersonal: row.foodItem.source == .manual || row.foodItem.source == .aiResolved
        )
    }

    /// A pool's rows as ranked rows: those whose brand field states the pool's whole run and whose NAME
    /// carries every product word, scored against the product words alone (the name never says the
    /// brand). Rows the gate already matched are left to it. Every row returned agrees with the brand.
    /// R2: one bounded pass over the pool.
    private static func brandFieldRows(
        of pool: BrandFieldPool, excluding matchedIDs: Set<UUID>, history: FoodSearchHistory, now: Date
    ) -> [RankedRow] {
        let phrase = pool.product.joined(separator: " ")
        let product = SearchQuery(tokens: pool.product, effective: phrase, normalized: phrase)
        return pool.index.entries.compactMap { entry -> RankedRow? in
            guard !matchedIDs.contains(entry.foodItem.id),
                  FoodBrandAgreement.statesBrand(pool.run, in: normalized(entry.foodItem.brandSource ?? "")),
                  carries(pool.product, nameTokens: entry.nameTokens, name: entry.normalizedName),
                  let score = score(entry, query: product), score >= minimumBindScore else { return nil }
            var row = RankedRow(entry: entry, score: score, history: history.weight(for: entry.foodItem.id, now: now))
            row.brandAgrees = true
            row.viaBrandField = true
            return row
        }
    }

    /// The products of one brand a typed query may name, fetched by BRAND FIELD (2026-11-09): rows whose
    /// brand field has the leading `run` and whose names pass the gate for the remaining `product`
    /// words. "chobani blueberry yogurt" matches one row by name; Chobani's other twenty blueberry
    /// yogurts are named "Greek Yogurt, Blueberry" and reach the list only through this.
    ///
    /// A pool is a CANDIDATE set. Its rows join the answer only when ``FoodBrandAgreement`` reads the
    /// run as the typed brand, counting these rows, so a generic first word ("turkey burger") adds
    /// nothing. `FoodCatalog` builds at most ``FoodBrandAgreement/maximumRunWords`` pools, each capped.
    public struct BrandFieldPool: Sendable {
        /// The leading brand run, in query order.
        public let run: [String]
        /// The product words left over (never empty).
        public let product: [String]
        fileprivate let index: Index

        public init(run: [String], product: [String], foodItems: [FoodItem]) {
            self.run = run
            self.product = product
            self.index = Index(foodItems: foodItems)
        }
    }

    /// Resolves F5's identity key once per row, for ``FoodSearchRanking/ingredientIdentity`` only.
    ///
    /// Inert — every row stays 0, so the standard order stands byte for byte — when the ranking is
    /// standard, when the head noun has not been typed yet (``FoodIngredientIdentity/QueryHead``), or
    /// when too few ranked rows say the head whole for it to be a finished word
    /// (``FoodIngredientIdentity/QueryHead/sharesHead(_:)``). A row whose name does not say a head
    /// noun as a whole word is never parsed, which keeps a broad prefix's cost to one set test per row.
    /// `isBrandQuery` withholds the compound level (a brand query's tier already leads). A meat-free
    /// stand-in (``FoodIngredientIdentity/meatFreeWords``) keeps 0, so it sorts below the rows that
    /// are the ingredient, unless the query typed one of those words. The row a hand-picked recipe
    /// default names for the query (`FoodPlainness.recipeDefaultID(for:)`, never in a brand query) is
    /// ``FoodIngredientIdentity/namedLevel``, so it leads the other catalog rows that are the ingredient.
    /// R2: two bounded passes over `rows`.
    fileprivate static func markingIdentity(
        _ rows: [RankedRow], query: SearchQuery, ranking: FoodSearchRanking, isBrandQuery: Bool
    ) -> [RankedRow] {
        guard ranking == .ingredientIdentity, !rows.isEmpty,
              let head = FoodIngredientIdentity.QueryHead(searchTokens: query.tokens, normalizedQuery: query.normalized),
              head.sharesHead(rows.map(\.nameTokens)) else { return rows }
        let meatFree = FoodIngredientIdentity.meatFreeWords
        let typesMeatFree = query.normalized.split(separator: " ").contains { meatFree.contains(String($0)) }
        let named = isBrandQuery ? nil : FoodPlainness.recipeDefaultID(for: query.tokens)
        return rows.map { row in
            guard head.isSaid(in: row.nameTokens),
                  typesMeatFree || row.nameTokens.isDisjoint(with: meatFree) else { return row }
            var marked = row
            marked.identity = row.foodItem.id == named
                ? FoodIngredientIdentity.namedLevel : head.level(of: row.foodItem, brandQuery: isBrandQuery)
            return marked
        }
    }

    /// A hand-picked default fetched by id (``FoodPlainness/reachedByID(for:)``) as a ranked row,
    /// scored against the word its own name uses; nil when even that word does not pass the floors.
    fileprivate static func rowReachedByID(_ entry: Index.Entry, saidAs: String, history: FoodSearchHistory, now: Date) -> RankedRow? {
        let said = SearchQuery(tokens: [saidAs], effective: saidAs, normalized: saidAs)
        guard carries(said.tokens, nameTokens: entry.nameTokens, name: entry.normalizedName),
              let score = score(entry, query: said), score >= minimumBindScore else { return nil }
        return RankedRow(entry: entry, score: score, history: history.weight(for: entry.foodItem.id, now: now))
    }

    /// Resolves the plain-food key once per row (``FoodPlainness``, food search review 2026-11-29, F1),
    /// or returns nil when the plain order is off and the list keeps the order it had before F1.
    ///
    /// Off for the recipe order, for a query that names a brand, for a query with no finished head
    /// word, and when too few ranked rows say the last word whole for it to be finished
    /// (``FoodPlainness/Reading/isFinishedWord(in:)``): "chee" lists what it did. A row that does not
    /// say every typed word whole is never parsed. R2: bounded passes over `rows`.
    fileprivate static func markingPlainness(
        _ rows: [RankedRow], query: SearchQuery, ranking: FoodSearchRanking, isBrandQuery: Bool
    ) -> [RankedRow]? {
        guard ranking == .standard, !isBrandQuery, !rows.isEmpty,
              let reading = FoodPlainness.Reading(searchTokens: query.tokens, normalizedQuery: query.normalized),
              reading.isFinishedWord(in: rows.map(\.nameTokens)) else { return nil }
        let read = rows.map { reading.level(of: $0.foodItem, nameTokens: $0.nameTokens, normalizedName: $0.normalizedName) }
        let levels = FoodPlainness.liftingDishCap(read, of: rows.map(\.foodItem))
        let layersAnswer = reading.layersAnswer(levels, of: rows.map(\.foodItem))
        return zip(rows, levels).map { row, level in
            let settled = FoodPlainness.settled(
                level: level, score: row.score, wordCount: query.tokens.count, confidentScore: confidentBindScore
            )
            var marked = row
            marked.plainness = FoodPlainness.rank(level: settled, dataType: row.foodItem.dataType, layersAnswer: layersAnswer)
            return marked
        }
    }

    /// One prepared query: the tokens the gate and scorer work in, the text the score bonuses are
    /// measured against, and the full normalized text the brand lexicon and dish heuristic read.
    ///
    /// The three are NOT the same string once stopwords are stripped (research §26 fix 1.6), and
    /// which one each consumer gets is load-bearing:
    ///
    /// * `tokens` — stopword-stripped, so `bowl of oatmeal` reaches the 690 `oatmeal` rows instead of
    ///   AND-ing an `of*` term nothing satisfies. `BundledFoodStore` builds its FTS5 MATCH expression
    ///   from the same ``searchTokens(in:stripsStopwords:)``, so the retrieval gate and this scorer's gate stay the
    ///   identical set (the "FTS gate == scorer gate" invariant).
    /// * `effective` — the tokens rejoined, so the exact / prefix / substring name bonuses and the
    ///   length penalty are measured against what was actually searched for. Without it every row for
    ///   `bowl of oatmeal` would score a bare +60 and the tier would be resolved alphabetically.
    ///   Byte-identical to `normalized` whenever no stopword was dropped, so a query without one
    ///   scores exactly as it did before the fix.
    /// * `normalized` — the untouched fold of the typed text. Brand detection reads it so its
    ///   substring test is unchanged, and ``PreparedDishHeuristic`` reads it because a stripped word
    ///   is often the very word that reveals the intent: the head noun of `cheese pizza slice` is
    ///   "slice", which says a PIECE of something, not the assembled dish.
    /// * `iesPhrase` — `effective` with each consonant-"y" word in its "-ies" plural, or nil when no
    ///   word has one (2026-11-13). A regular plural keeps the singular as its prefix, so `egg` already
    ///   earns *Eggs, raw* its prefix and substring bonuses; "strawberry" is no substring of
    ///   "strawberries", so without this spelling *Strawberries, raw* scored 0 and the score floor
    ///   refused it. Scored beside the other two phrasings, best wins; never used for the +60
    ///   token-equality bonus, so a plural row earns exactly what *Eggs, raw* earns for `egg`.
    /// * `singularReadings` — the query with each regular plural read in the singular ("beers" as
    ///   "beer", "sandwiches" as "sandwich"), at most ``maximumSingularReadings`` of them because a
    ///   plural can have two stems ("cookies": "cooky", "cookie"). Empty when no word is a plural,
    ///   and on a reading itself. Used by one rule only: `Index.leadingWithTheSingularsPlainRow`.
    fileprivate struct SearchQuery {
        let tokens: [String]
        let effective: String
        let normalized: String
        let iesPhrase: String?
        let singularReadings: [SearchQuery]

        /// The most singular readings one query has: a plural's nearest stem, then its other one.
        static let maximumSingularReadings = 2

        init(tokens: [String], effective: String, normalized: String, readsSingular: Bool = true) {
            self.tokens = tokens
            self.effective = effective
            self.normalized = normalized
            let plurals = tokens.map { FoodItemSearch.iesPlural(of: $0) ?? $0 }
            self.iesPhrase = plurals == tokens ? nil : plurals.joined(separator: " ")
            let stems = readsSingular ? tokens.map(FoodItemSearch.singularStems) : []
            var readings: [SearchQuery] = []
            // R2: bounded by `maximumSingularReadings`.
            for choice in 0..<Self.maximumSingularReadings where stems.contains(where: { !$0.isEmpty }) {
                let singular = zip(tokens, stems).map { token, forms in forms.isEmpty ? token : forms[min(choice, forms.count - 1)] }
                guard !readings.contains(where: { $0.tokens == singular }) else { continue }
                let phrase = singular.joined(separator: " ")
                readings.append(SearchQuery(tokens: singular, effective: phrase, normalized: phrase, readsSingular: false))
            }
            self.singularReadings = readings
        }
    }

    /// Prepares `query`, or nil when it cannot search (too short, or no usable token).
    ///
    /// `stripsStopwords` is what confines fix 1.6 to the surface it was designed for — see
    /// ``results(for:in:limit:stripsStopwords:)``.
    private static func searchQuery(_ query: String, stripsStopwords: Bool) -> SearchQuery? {
        let normalizedQuery = normalized(query)
        guard normalizedQuery.count >= minimumQueryLength || FoodShortQuery.isShortWord(normalizedQuery) else { return nil }
        let rawTokens = tokens(in: query)
        let searchTokens = stripsStopwords ? stopWordFiltered(rawTokens) : rawTokens
        guard !searchTokens.isEmpty else { return nil }
        return SearchQuery(
            tokens: searchTokens,
            effective: searchTokens.count == rawTokens.count ? normalizedQuery : searchTokens.joined(separator: " "),
            normalized: normalizedQuery
        )
    }

    public static func results(
        for query: String,
        in foodItems: [FoodItem],
        limit: Int = 6,
        stripsStopwords: Bool = true,
        history: FoodSearchHistory = .empty,
        now: Date = Date(),
        ranking: FoodSearchRanking = .standard,
        brandAware: Bool = false
    ) -> [FoodItem] {
        results(
            for: query, in: Index(foodItems: foodItems), limit: limit,
            stripsStopwords: stripsStopwords, history: history, now: now, ranking: ranking, brandAware: brandAware
        )
    }

    /// - Parameter query: The text to search for, as typed or as a resolver sub-phrase.
    /// - Parameter index: The prepared catalog rows to search.
    /// - Parameter limit: The most rows to return; zero or less returns none.
    /// - Parameter now: The moment the history tier measures recency from.
    /// - Parameter stripsStopwords: Whether fix 1.6's position-based stopword filter applies.
    ///   **True only for a query a PERSON TYPED.** `FoodSelectionCandidateBuilder.searchPhrases`
    ///   already decomposes a description into overlapping 3/2/1-word sub-phrases, which is its own
    ///   way of un-sticking "bowl of oatmeal", and it keeps quantity words on purpose because in a
    ///   sub-phrase they are the DISCRIMINATOR, not leading noise. Stripping them again there was
    ///   measured to reintroduce §29's hazard on the resolver surface: the sub-phrase "slices pizza"
    ///   became "pizza", and `two slices of pizza` lost every sliced-pizza row from its candidate
    ///   pool. Callers that pass a sub-phrase pass `false`.
    /// - Parameter history: research §26 fix 1.9's history tier. Defaults to
    ///   ``FoodSearchHistory/empty``, so a caller that says nothing measures the cold pipeline.
    ///   `FoodCatalog` passes a real profile ONLY on the typed-query surface — see its `results`.
    /// - Parameter ranking: ``FoodSearchRanking/ingredientIdentity`` puts the rows that ARE the typed
    ///   ingredient first (F5, the recipe surfaces only); the default keeps the standard order.
    /// - Parameter brandAware: The typed surface only (2026-10-29 brand fixes): rows agreeing with a brand
    ///   the query names rank first, above history (``FoodBrandAgreement``). False everywhere else.
    /// - Parameter brandFieldPools: The typed brand's products fetched by brand field
    ///   (``BrandFieldPool``); read only when `brandAware`. Empty everywhere but `FoodCatalog`'s typed path.
    public static func results(
        for query: String,
        in index: Index,
        limit: Int = 6,
        stripsStopwords: Bool = true,
        history: FoodSearchHistory = .empty,
        now: Date = Date(),
        ranking: FoodSearchRanking = .standard,
        brandAware: Bool = false,
        brandFieldPools: [BrandFieldPool] = []
    ) -> [FoodItem] {
        // R5: `limit` reaches `prefix(_:)`, which traps on a negative length. Asking for no results
        // is answered with no results.
        guard limit > 0, let prepared = searchQuery(query, stripsStopwords: stripsStopwords) else { return [] }
        return index.matches(
            prepared, limit: limit, history: history, now: now, ranking: ranking, brandAware: brandAware,
            brandFieldPools: brandAware ? brandFieldPools : []
        )
    }

    /// Bounded leave-one-out fallback for a typed query whose normal AND result was empty.
    ///
    /// This deliberately does NOT feed ``scoredResults(for:in:limit:stripsStopwords:)`` or resolver candidates: a row missing a
    /// token is a discovery aid, not evidence strong enough to bind or auto-commit. Callers must
    /// first run the ordinary gate and pass only the fetched fallback candidates here.
    public static func partialResults(
        for query: String,
        in index: Index,
        limit: Int,
        stripsStopwords: Bool,
        history: FoodSearchHistory,
        now: Date,
        ranking: FoodSearchRanking = .standard,
        brandAware: Bool = false
    ) -> [FoodItem] {
        guard limit > 0, let prepared = searchQuery(query, stripsStopwords: stripsStopwords),
              partialQueryVariants(for: prepared).isEmpty == false else { return [] }
        let requiredMatches = prepared.tokens.count - 1
        let isBrandQuery = FoodBrandLexicon.queryContainsBrandToken(prepared.normalized)
        let scored = index.entries.compactMap { entry -> RankedRow? in
            let nameMatches = prepared.tokens.filter { token in
                carries([token], nameTokens: entry.nameTokens, name: entry.normalizedName)
            }
            guard nameMatches.count >= requiredMatches else { return nil }
            let score = nameMatches.count * 100 + phraseScore(
                name: entry.normalizedName, phrase: nameMatches.joined(separator: " ")
            )
            return RankedRow(entry: entry, score: score, history: history.weight(for: entry.foodItem.id, now: now))
        }
        let branded = brandAware
            ? markingTypedBrand(scored, query: prepared, pools: [], history: history, now: now)
            : scored
        // A leave-one-out row is missing a typed word, so the plain-food key has nothing to read; the
        // fallback keeps the order it had.
        let ranked = markingIdentity(branded, query: prepared, ranking: ranking, isBrandQuery: isBrandQuery)
        .sorted { ranksAhead($0, $1, isBrandQuery: isBrandQuery, plainOrder: false) }
        .map { (foodItem: $0.foodItem, score: $0.score) }
        return demotingWindow(of: ranked, limit: limit, query: prepared.normalized).map(\.foodItem)
    }

    /// The first `limit` ranked rows with fix 1.7a's dish demotion applied to the first
    /// `demotionWindow` of them. Rows past the window follow in ranked order, untouched: a caller
    /// asking for more than the window (the typed surface's duplicate collapse, roadmap G1, which reads
    /// past 60 rows when one product fills them, as 53 "Candy Corn" rows did) gets the same top 60 as
    /// every other caller. R2: bounded by `limit`.
    ///
    /// The window counts `demotionWindow` rows that are NOT generic-layer rows
    /// (`.supplementalReference`, 2026-11-13), and carries every layer row ranked among them: the
    /// layers rank above branded data, so counted they pushed the branded rows that set the window's
    /// best ingredient score out of it, and "salmon" stopped sinking "Salmon nuggets, breaded".
    fileprivate static func demotingWindow(
        of ranked: [(foodItem: FoodItem, score: Int)], limit: Int, query: String
    ) -> [(foodItem: FoodItem, score: Int)] {
        let window = Array(ranked.prefix(windowLength(of: ranked)))
        let demoted = PreparedDishHeuristic.demotingDishes(scored: window, forQuery: query)
        let rest = ranked.dropFirst(window.count).prefix(max(0, limit - window.count))
        return Array((demoted + rest).prefix(limit))
    }

    /// How many leading rows of `ranked` hold `demotionWindow` non-layer rows (see
    /// `demotingWindow`). R2: one bounded pass over `ranked`.
    private static func windowLength(of ranked: [(foodItem: FoodItem, score: Int)]) -> Int {
        var counted = 0
        for (offset, row) in ranked.enumerated() {
            if row.foodItem.dataType != .supplementalReference { counted += 1 }
            if counted == demotionWindow { return offset + 1 }
        }
        return ranked.count
    }

    /// Exact, bounded queries the source may run after the full AND query returns zero. A one-word
    /// query can never enter this path, and a long phrase cannot fan out past three source queries.
    nonisolated public static func partialQueryVariants(in query: String, stripsStopwords: Bool = true) -> [String] {
        guard let prepared = searchQuery(query, stripsStopwords: stripsStopwords) else { return [] }
        return partialQueryVariants(for: prepared)
    }

    private static func partialQueryVariants(for query: SearchQuery) -> [String] {
        guard query.tokens.count >= 2, query.tokens.count <= partialMatchMaximumVariants else { return [] }
        var variants: [String] = []
        for index in query.tokens.indices {
            let variant = query.tokens.enumerated().compactMap { offset, token in
                offset == index ? nil : token
            }.joined(separator: " ")
            if !variant.isEmpty, !variants.contains(variant) { variants.append(variant) }
        }
        return variants
    }

    /// Like `results(for:in:limit:)` but returns the internal relevance score alongside each item
    /// so callers can apply a confidence floor (e.g. drop weak binds, flag low-confidence matches).
    ///
    /// Every returned row already carries every search token in its NAME (fix 1.8's floor,
    /// ``nameCarriesQuery(_:query:stripsStopwords:)``), so a caller's own `minimumBindScore` check now sits on top of
    /// a name-signal guarantee rather than being the only thing standing between a tag-only match and
    /// a logged meal.
    ///
    /// **There is deliberately NO `history` parameter (research §26 fix 1.9).** Every caller of this
    /// method spends its output on a confidence decision — `MealResolutionService.bindConfidence`
    /// re-scores whole item names through it, `FoundationFoodSelectionModel.deterministicIngredients`
    /// re-derives binds through it, `DishTemplateLexicon` gates components on it. Those are the
    /// mechanisms that decide whether a meal auto-commits or opens the review sheet, and the absence
    /// of the parameter is what proves fix 1.9 cannot reach them: not a convention and not an omitted
    /// argument, but a signature that will not accept the profile.
    public static func scoredResults(for query: String, in index: Index, limit: Int = 6, stripsStopwords: Bool = true) -> [(item: FoodItem, score: Int)] {
        guard limit > 0, let prepared = searchQuery(query, stripsStopwords: stripsStopwords) else { return [] }
        return index.scoredMatches(prepared, limit: limit, history: .empty, now: Date(), ranking: .standard, brandAware: false)
            .map { (item: $0.foodItem, score: $0.score) }
    }

    /// Folds arbitrary text to the canonical form the food index is keyed by: diacritics stripped,
    /// case flattened, every non-alphanumeric run collapsed to a single space, trimmed.
    ///
    /// The `locale: nil` is load-bearing, and pinning it fixes a live bug rather than preparing for
    /// one. This same function bakes the 118,317-row `FoodCatalog.sqlite` index at build time, on an
    /// English machine — so the index is, permanently, whatever English folding produced. Passing
    /// `locale: .current` meant the QUERY side folded by the user's locale instead: on any locale
    /// whose case or diacritic rules differ from English (Turkish dotless ı is the classic — "I"
    /// folds to "ı", not "i") the query and the index stopped agreeing, and the search returned
    /// nothing with no error anywhere to say why. The two sides have to fold identically, and the
    /// index side cannot be re-baked per user, so both are pinned to the locale-independent rules.
    ///
    /// `nil` (not `en_US_POSIX`) because it is what `folding` documents for "use the non-localized,
    /// default Unicode rules" — the identical pin `ItemNameModeration` already uses. It is the same
    /// invariant `FernletDate` states for its `en_US_POSIX` day keys: a value that other stored data
    /// is matched against must never vary with the user's locale.
    ///
    /// "đ" folds to "d" (owner, 2026-12-30), so "bun dau" finds "bún đậu" as "pho bo" finds "phở bò". No row of
    /// the base index holds the letter; the regional layer's builder folds it the same way.
    nonisolated public static func normalized(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .lowercased()
            .map { (character: Character) -> Character in
                // Vietnamese "đ" is a letter of its own, which diacritic folding leaves alone.
                if character == "đ" { return "d" }
                return character.isLetter || character.isNumber ? character : " "
            }
            .reduce(into: "") { result, character in
                if character == " ", result.last == " " { return }
                result.append(character)
            }
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The comparator: **history weight**, then source priority, then brand-aware data-type priority,
    /// then score, then name.
    ///
    /// Data type still outranks the score — research §26 fix 1.7 **option (b)**, score first, was not
    /// taken. Fix 1.7a leaves that ordering alone and reorders afterwards; F1's plain-food key (below)
    /// sits above the data type instead of removing it.
    ///
    /// **Fix 1.9 added the top key**, and its position is §14's published hierarchy: "From History"
    /// is tier 1, above Custom and Common, because "most people frequently eat a lot of the same
    /// foods". A single `Int` carries both halves of §26's prescription — membership (any weight > 0
    /// beats weight 0) and ordering within the tier (`log(1 + count)` × recency decay, see
    /// ``FoodSearchHistory/scaledWeight(count:lastLoggedAt:now:)``). Equal weights — including the
    /// overwhelmingly common 0 vs 0 — fall straight through to the old first key, so an empty profile
    /// makes this function behave exactly as it did before the fix.
    ///
    /// **Two rows can only reach this comparator by passing the gate and both of fix 1.8's floors**,
    /// so history reorders answers; it never invents one. What history CANNOT do is reach a row
    /// retrieval never fetched (fix 1.10's alias promotion can, by id, and that asymmetry is why the
    /// two need different defences — see `FoodCatalog.promotingCorrection`).
    ///
    /// Each row arrives with its history weight already resolved (`history`, 0 for a food never
    /// logged) rather than with the profile to look it up in — see `scoredMatches`, which resolves it
    /// once per row instead of once per comparison.
    ///
    /// **F5 (2026-09-30) added a key above history, for the recipe surfaces only**: a row that IS the
    /// typed ingredient (`identity` above 0) ranks ahead of every row that is not, and the keys below
    /// order each side — so among plain rows your own logged food still comes first, then source (a food
    /// you made or scanned before the catalog's), then the generic-first data type and the score. The
    /// owner's call: "for the recipe it's more important to rank the plain ingredients first".
    ///
    /// **The compound level sits after history and source** (F5 fix round 2). A USDA reference row that
    /// names the typed compound (`identity` 2, "Oil, olive" for "olive oil") leads the other rows of its
    /// history and source — the other USDA rows, reference or branded — and nothing else. Read first, as
    /// fix round 1 built it, it sank a person's own "Ground beef" to #46 and every logged branded "Whole
    /// Milk" under each "Milk, whole" row: 32 of 158 multi-word queries carry six or more of those rows,
    /// enough to fill the list. Only a `.usda` row can reach level 2, so the key never reorders two
    /// sources. Under ``FoodSearchRanking/standard`` every row carries 0, both identity comparisons are
    /// equal, and this function is the one it was before.
    ///
    /// **F1 (2026-11-29) added the plain-food key, for the standard order of a finished query that
    /// names no brand** (`plainOrder`, see `markingPlainness`). After history and source, generic reference rows lead commercial ones,
    /// as the data-type key already ordered them; among each, ``FoodPlainness`` decides before the data
    /// type does — the row that is just the typed food, then rows that are the food, then rows that
    /// say the words whole, then rows that only hold them inside a longer word — and the data-type key
    /// below ranks survey rows with SR Legacy's (`plainDataTypePriority`). The score is untouched.
    fileprivate static func ranksAhead(_ first: RankedRow, _ second: RankedRow, isBrandQuery: Bool, plainOrder: Bool) -> Bool {
        if first.brandAgrees != second.brandAgrees { return first.brandAgrees }
        let firstIsIngredient = first.identity > 0 || first.namesDrink
        let secondIsIngredient = second.identity > 0 || second.namesDrink
        if firstIsIngredient != secondIsIngredient { return firstIsIngredient }
        if first.history != second.history { return first.history > second.history }
        if first.namesDrink != second.namesDrink { return first.namesDrink }
        // A row that NAMES the typed brand leads the brand's rows that do not ("Heinz, Tomato Ketchup"
        // before Kraft Heinz's "Tomato Ketchup"): the two are scored against different words — the
        // whole query and the product alone — so their scores cannot order them. Below history, so
        // the brand's product this person logs still comes first.
        if first.viaBrandField != second.viaBrandField { return second.viaBrandField }
        if sourcePriority(first.foodItem.source) != sourcePriority(second.foodItem.source) {
            return sourcePriority(first.foodItem.source) > sourcePriority(second.foodItem.source)
        }
        if let baseFirst = nonLayerLeadsLayer(first, second) { return baseFirst }
        if first.identity != second.identity { return first.identity > second.identity }
        if plainOrder {
            let firstGeneric = isGenericReference(first.foodItem.dataType)
            if firstGeneric != isGenericReference(second.foodItem.dataType) { return firstGeneric }
            if first.plainness != second.plainness { return first.plainness > second.plainness }
        }
        let firstType = plainOrder
            ? plainDataTypePriority(first.foodItem.dataType)
            : dataTypePriority(first.foodItem.dataType, brandQuery: isBrandQuery)
        let secondType = plainOrder
            ? plainDataTypePriority(second.foodItem.dataType)
            : dataTypePriority(second.foodItem.dataType, brandQuery: isBrandQuery)
        if firstType != secondType { return firstType > secondType }
        if first.score != second.score { return first.score > second.score }
        return first.foodItem.name.localizedStandardCompare(second.foodItem.name) == .orderedAscending
    }

    /// Whether `dataType` is generic reference data (not a branded or restaurant product).
    private static func isGenericReference(_ dataType: FoodDataType) -> Bool {
        switch dataType {
        case .foundation, .survey, .srLegacy, .supplementalReference: true
        case .branded, .restaurant: false
        }
    }

    /// The data-type key of the plain order (F1, 2026-11-29): ``dataTypePriority(_:brandQuery:)`` for a
    /// plain query with `.survey` and `.srLegacy` on one tier, so the score orders them. The base
    /// catalog's 202 survey rows are almost all assembled dishes, and a tier of their own put "Popcorn
    /// cake" above every cake and a stewed chicken breast above the roasted one.
    private static func plainDataTypePriority(_ dataType: FoodDataType) -> Int {
        dataType == .survey ? dataTypePriority(.srLegacy, brandQuery: false) : dataTypePriority(dataType, brandQuery: false)
    }

    /// Among rows that ARE the typed ingredient (the identity order of the recipe surfaces), every
    /// base-catalog row leads a generic-layer row (`.supplementalReference`, 2026-11-13) whatever their
    /// identity levels: there the layers fill in where the base and branded data have no answer, never
    /// reorder the answers they give. Measured on the ingredient corpus: with the layer rows competing on
    /// identity, "salmon" led with "Salmon nuggets", and "mayonnaise" filled its six with layer
    /// variants (light, fat free) and lost its plain row. Layer rows stay one block below, so the order
    /// is still total. `nil` when the rule does not decide the pair. The one row a hand-picked recipe
    /// default names (``FoodIngredientIdentity/namedLevel``, `FoodPlainness.recipeDefaults`) is not
    /// filled in: it is the answer the owner picked for the word, so the identity key orders it even
    /// when it is a layer row ("Mayonnaise, regular" for a bare "mayonnaise", 2026-12-02).
    private static func nonLayerLeadsLayer(_ first: RankedRow, _ second: RankedRow) -> Bool? {
        guard first.identity > 0, second.identity > 0,
              first.identity != FoodIngredientIdentity.namedLevel,
              second.identity != FoodIngredientIdentity.namedLevel else { return nil }
        let firstLayer = first.foodItem.dataType == .supplementalReference
        let secondLayer = second.foodItem.dataType == .supplementalReference
        guard firstLayer != secondLayer else { return nil }
        return secondLayer
    }

    /// Half of the search path's presentation floor — research §26 fix 1.8: **does this row's own
    /// NAME carry everything that was typed?** The other half is the score floor at
    /// ``minimumBindScore``, applied beside it in `scoredMatches`.
    ///
    /// **The two are complementary, not alternatives, and each one alone was measured wrong.**
    ///
    /// * Carriage alone keeps junk. Rows literally NAMED *Chili* and *Beef Chili* carry `chilis`
    ///   perfectly well and score **0**, because the +60 coverage bonus needs token EQUALITY and the
    ///   name token is the singular. Only the SCORE floor refuses them (§9(b)).
    /// * The score floor alone deletes correct answers, because the +60 coverage bonus requires a
    ///   query token to EQUAL a name token (§8's own defect list), so a stem-reached match earns
    ///   nothing and the length penalty carries it negative.
    /// * Carriage by whole-token prefix ALONE deletes canonical rows. `burger` loses *Hamburger, NFS*
    ///   and *Cheeseburger, NFS*, because "hamburger" does not START with "burger" — while keeping
    ///   *BURGER KING, Chicken Strips*, where the brand put the word at a token boundary. So carriage
    ///   also accepts a SUBSTRING hit anywhere in the name, which is not a loosening but an
    ///   alignment: it is the same notion of "the name says this" that the scorer's own +250
    ///   substring bonus uses, and it is what makes that bonus and this floor agree about `burger`.
    ///
    /// **Category and tags both stay OUT, and the category half was tried and measured wrong.**
    /// Admitting the category — an obvious reading of "the row's own taxonomy" — resurrected exactly
    /// the rows this fix exists to remove: *Calzone, with cheese, meatless* is categorised
    /// `Survey (FNDDS) - Pizza`, so `cheese pizza` handed its top-1 straight back to §29's calzone,
    /// and *Banquet Breakfast Chicken Sandwich* is categorised `Sandwiches/Filled Rolls/Wraps`, whose
    /// "Filled" satisfies the brand fragment "fil" and cost `chick fil a sandwich` its correct
    /// CHICK-FIL-A row. A category says what a food is FILED UNDER, not what it IS. The substring
    /// rule above recovers every canonical row the category was wanted for, without either.
    ///
    /// Token matching is the gate's own equality-or-prefix over ``matchVariants(for:)``, so the floor
    /// can never reject a row the gate accepted for a reason the gate would not recognise.
    nonisolated private static func carries(_ queryTokens: [String], nameTokens: Set<String>, name: String) -> Bool {
        queryTokens.allSatisfy { queryToken in
            let variants = matchVariants(for: queryToken)
            return variants.contains { variant in
                name.contains(variant) || nameTokens.contains { $0 == variant || $0.hasPrefix(variant) }
            }
        }
    }

    /// The retrieval floor's carriage rule (the private `carries(_:nameTokens:name:)`) over a raw name,
    /// for callers that hold a food rather than an index entry (the corpus instrument asserts the RULE
    /// with this, not a pinned row list).
    ///
    /// - Parameter name: The food's name, normalized here before the check.
    /// - Parameter query: The search text whose tokens the name must carry.
    /// - Parameter stripsStopwords: Must match the call that produced the row. It defaults to `true`
    ///   (the typed-query surface) and the default is a TRAP for anyone checking a row that came back
    ///   from a `stripsStopwords: false` search: tested with stripping on, "cheese pizza slice" asks
    ///   only whether the name carries "cheese pizza", which is a weaker question than the one the
    ///   floor actually asked. Parameterized rather than documented-around.
    nonisolated public static func nameCarriesQuery(_ name: String, query: String, stripsStopwords: Bool = true) -> Bool {
        let folded = normalized(name)
        return carries(searchTokens(in: query, stripsStopwords: stripsStopwords),
                       nameTokens: Set(folded.split(separator: " ").map(String.init)),
                       name: folded)
    }

    /// Whether `name` states every token of `query` as a WHOLE word — the token itself or a regular
    /// singular/plural of it — rather than only inside a longer word.
    ///
    /// A stricter question than ``nameCarriesQuery(_:query:stripsStopwords:)``, and asked for a
    /// different purpose. Carriage is the RETRIEVAL floor and deliberately accepts a word found inside
    /// a longer one ("burger" in *Hamburger, NFS*, see `carries(_:nameTokens:name:)`), and the
    /// scorer's +500 prefix / +250 substring bonuses reward it the same way — so a row can clear
    /// ``confidentBindScore`` on a word it never says. `apple` scores *APPLEBEE'S, chili* 749, because
    /// the brand begins with the five letters. This is what a CONFIDENCE stamp must also ask: did the
    /// name say what was typed? (Fix round 1 of the 2026-09-29 ingredient-search round, finding
    /// u1-L-R1; `MealResolutionService.bindConfidence` is the caller.)
    ///
    /// The singular/plural bridge is ``matchVariants(for:)``'s in both directions — `apple` is stated
    /// by *Apples, raw* and `eggs` by *Egg, whole* — and nothing wider: a compound word ("hamburger",
    /// "pineapple", "applebees") never states the shorter word inside it.
    nonisolated public static func nameStatesQueryAsWords(_ name: String, query: String, stripsStopwords: Bool = true) -> Bool {
        let nameTokens = normalized(name).split(separator: " ").map(String.init)
        let queryTokens = searchTokens(in: query, stripsStopwords: stripsStopwords)
        guard !queryTokens.isEmpty, !nameTokens.isEmpty else { return false }
        // R2: bounded by the query's tokens × the name's tokens.
        return queryTokens.allSatisfy { queryToken in
            let forms = Set(matchVariants(for: queryToken))
            return nameTokens.contains { token in
                forms.contains(token) || singularStems(token).contains { forms.contains($0) }
            }
        }
    }

    /// Scores one gate-passing entry, or nil when it does not pass the gate.
    ///
    /// The gate below is kept even though `scoredMatches` now applies the strictly narrower name
    /// floor first (a name token is a searchable token, so passing the floor implies passing this):
    /// `score` is the definition of "does this row match at all", and a function that answers that
    /// question by assuming its caller already did is a trap for the next caller.
    private static func score(_ entry: Index.Entry, query: SearchQuery) -> Int? {
        guard query.tokens.allSatisfy({ queryToken in
            let variants = matchVariants(for: queryToken)
            return entry.searchableTokens.contains { foodToken in
                variants.contains { variant in
                    foodToken == variant || foodToken.hasPrefix(variant)
                }
            }
        }) else {
            return nil
        }

        var score = 0
        let name = entry.normalizedName
        score += max(phraseScore(name: name, phrase: query.normalized),
                     phraseScore(name: name, phrase: query.effective),
                     query.iesPhrase.map { phraseScore(name: name, phrase: $0) } ?? Int.min)
        score += query.tokens.reduce(0) { partial, queryToken in
            partial + (entry.nameTokens.contains(queryToken) ? 60 : 0)
        }
        score += preparationBias(queryTokens: query.tokens, normalizedQuery: query.effective, candidateName: entry.foodItem.name)
        score += formSpecificityBias(queryTokens: query.tokens, candidateName: entry.foodItem.name)
        score += percentWithTailBias(queryTokens: query.tokens, name: name)
        return score
    }

    /// Roadmap G1, lone digit: a typed percent ("2% milk") describes the food itself, so a row that says
    /// it only after "with" — "Puddings, rice, dry mix, prepared with 2% milk" — is a dish MADE with that
    /// milk and sinks below the milk. Inert for every query without a single-digit word (a digit
    /// survives tokenizing only with a percent sign, ``tokens(in:)``), so no other ranking moves.
    private static func percentWithTailBias(queryTokens: [String], name: String) -> Int {
        let digits = queryTokens.filter { $0.count == 1 && $0.first?.isNumber == true }
        guard !digits.isEmpty, let with = name.range(of: " with ") else { return 0 }
        let before = Set(name[..<with.lowerBound].split(separator: " ").map(String.init))
        return digits.allSatisfy(before.contains) ? 0 : -300
    }

    /// The whole-phrase half of the score — exact / prefix / substring name hits, less the length
    /// penalty — measured against one candidate phrasing of the query.
    ///
    /// Evaluated against BOTH the typed phrase and the stopword-stripped phrase, best wins, because
    /// each is right for a different caller and neither is right for both:
    ///
    /// * The typed phrase is what a long ENGINEERED search string needs. `DishTemplates.json` binds
    ///   its components with strings copied from catalog names — "soup tomato canned prepared with
    ///   equal volume water" — and the name it must reach contains "with". Scoring only the stripped
    ///   phrase costs that bind its +500 prefix AND +250 substring bonuses at once, which measurably
    ///   handed the tomato-soup component to a *bisque* row on a tie-break.
    /// * The stripped phrase is what a TYPED query needs. `bowl of oatmeal` is a substring of no
    ///   name, so scoring only the typed phrase leaves every candidate on a bare +60 and resolves the
    ///   whole tier alphabetically; against "oatmeal" the same bonuses fire and *Oatmeal, NFS* wins.
    ///
    /// When no stopword was dropped the two phrases are identical, so a query without one scores
    /// exactly as it did before fix 1.6 — bit for bit, including the length penalty.
    nonisolated private static func phraseScore(name: String, phrase: String) -> Int {
        var score = 0
        if name == phrase { score += 1_000 }
        if name.hasPrefix(phrase) { score += 500 }
        if name.contains(phrase) { score += 250 }
        return score - max(name.count - phrase.count, 0) / 8
    }

    // Penalises candidates that are a derivative/sub-part *form* of a food the user named plainly.
    // e.g. query "egg" should resolve to whole egg, not "egg yolk", "egg white", or "egg powder";
    // "orange" should beat "orange juice"/"orange peel". Only fires when the candidate carries a
    // form qualifier the query did NOT ask for, so naming the part ("egg whites") keeps it neutral.
    private static func formSpecificityBias(queryTokens: [String], candidateName: String) -> Int {
        let querySet = Set(queryTokens)
        let candidateTokens = Set(normalized(candidateName).split(separator: " ").map(String.init))
        let extraneousForms = candidateTokens.intersection(formQualifierTokens).subtracting(querySet)
        return extraneousForms.isEmpty ? 0 : -130 * extraneousForms.count
    }

    // Tokens that mark a non-default form / derivative of a base food.
    nonisolated private static let formQualifierTokens: Set<String> = [
        "yolk", "yolks", "white", "whites", "powder", "powdered", "dried", "dehydrated",
        "concentrate", "paste", "juice", "extract", "substitute", "imitation", "peel",
        "skin", "skins", "flour", "flakes", "puree"
    ]

    // M1a: Additive preparation bias — rewards matching preparation, penalises conflicting ones.
    // Not a hard filter: a missing fresh entry still wins over nothing.
    private static func preparationBias(queryTokens: [String], normalizedQuery: String, candidateName: String) -> Int {
        let querySet = Set(queryTokens)
        let impliesRaw     = !querySet.isDisjoint(with: rawImpliedTokens)
        let impliesGrilled = !querySet.isDisjoint(with: grilledImpliedTokens)
        let impliesBaked   = !querySet.isDisjoint(with: bakedImpliedTokens)
        let impliesFried   = !querySet.isDisjoint(with: friedImpliedTokens)
        let impliesCanned  = !querySet.isDisjoint(with: cannedImpliedTokens)
            || normalizedQuery.contains("in water") || normalizedQuery.contains("in oil")
        let impliesSmoked  = querySet.contains("smoked")
        let impliesDried   = !querySet.isDisjoint(with: driedImpliedTokens)

        guard impliesRaw || impliesGrilled || impliesBaked || impliesFried
                || impliesCanned || impliesSmoked || impliesDried else { return 0 }

        let cand = normalized(candidateName)
        let isRaw     = cand.contains("raw") || cand.contains("fresh")
        let isGrilled = cand.contains("grilled")
        let isBaked   = cand.contains("baked") || cand.contains("roasted")
        let isFried   = cand.contains("fried") || cand.contains("breaded")
        let isCanned  = cand.contains("canned") || cand.contains("in water") || cand.contains("in oil")
        let isSmoked  = cand.contains("smoked")
        let isDried   = cand.contains("dried") || cand.contains("jerky")

        var bias = 0
        if impliesRaw {
            if isRaw                              { bias += 150 }
            else if isCanned || isDried || isSmoked { bias -= 200 }
        }
        if impliesGrilled {
            if isGrilled                    { bias += 150 }
            else if isCanned || isFried     { bias -= 200 }
        }
        if impliesBaked {
            if isBaked                      { bias += 150 }
            else if isCanned || isFried     { bias -= 150 }
        }
        if impliesFried {
            if isFried          { bias += 150 }
            else if isRaw       { bias -= 100 }
        }
        if impliesCanned {
            if isCanned                     { bias += 150 }
            else if isRaw || isGrilled      { bias -= 150 }
        }
        if impliesSmoked {
            if isSmoked                     { bias += 150 }
            else if isRaw || isCanned       { bias -= 100 }
        }
        if impliesDried {
            if isDried          { bias += 150 }
            else if isRaw       { bias -= 100 }
        }
        return bias
    }

    // Dish-context tokens that imply a preparation even without an explicit word
    nonisolated private static let rawImpliedTokens: Set<String>     = ["raw", "fresh", "sashimi", "sushi", "nigiri", "poke", "tartare", "ceviche"]
    nonisolated private static let grilledImpliedTokens: Set<String> = ["grilled", "grill", "bbq", "charbroiled"]
    nonisolated private static let bakedImpliedTokens: Set<String>   = ["baked", "roasted"]
    nonisolated private static let friedImpliedTokens: Set<String>   = ["fried", "breaded", "crispy", "tempura"]
    nonisolated private static let cannedImpliedTokens: Set<String>  = ["canned", "tinned"]
    nonisolated private static let driedImpliedTokens: Set<String>   = ["dried", "jerky", "dehydrated"]

    /// Step 2's source key. The comparators (`ranksAhead`, `Index.exactNameMatch`) compare these
    /// PRIORITIES, not the sources themselves, so two sources sharing a number fall through to the
    /// data-type and score keys together — a consistent order.
    ///
    /// `.openFoodFacts` sits just below `.manual`: a barcode product the user looked up, reviewed and
    /// chose to keep has the standing of the products they remember by hand (which is what the same
    /// screen saves without the lookup), minus the authorship — so it outranks reference and
    /// AI-estimated lookalikes, and never the user's own entry.
    ///
    /// `.canadianNutrientFile` SHARES `.usda`'s number (2026-11-13): both are bundled reference data, so
    /// a Canadian Nutrient File row and a USDA row are ordered by data type and score like two USDA
    /// rows — generic before branded — rather than one database always above the other.
    private static func sourcePriority(_ source: FoodItemSource) -> Int {
        switch source {
        case .manual, .recipe: 4
        case .openFoodFacts: 3
        case .usda, .canadianNutrientFile, .aesan, .fernletEstimate, .taiwanFDA: 2
        case .aiResolved: 1
        }
    }

    /// The data-type key. `.supplementalReference` (the bundled generic layers, 2026-11-13) sits below
    /// every base reference tier and above branded data for a plain query, and last for a brand query:
    /// measured on the corpus suites, ranking the FNDDS layer's rows as `.survey` handed 238 pinned
    /// answers from SR Legacy ingredients to survey dishes ("salt" showed salted nuts).
    public static func dataTypePriority(_ dataType: FoodDataType, brandQuery: Bool) -> Int {
        if brandQuery {
            switch dataType {
            case .restaurant: return 5
            case .branded: return 4
            case .foundation: return 3
            case .survey: return 2
            case .srLegacy: return 1
            case .supplementalReference: return 0
            }
        } else {
            switch dataType {
            case .foundation: return 6
            case .survey: return 5
            case .srLegacy: return 4
            case .supplementalReference: return 3
            case .branded: return 2
            case .restaurant: return 1
            }
        }
    }

    /// A row's indexed words: every normalized word of two or more characters, and every single
    /// DIGIT, so a typed "2%" can be held against "2% milkfat" (roadmap G1, lone digit). A row's own
    /// words can only widen what it matches; which words a QUERY demands is ``tokens(in:)``.
    private static func indexTokens(in text: String) -> [String] {
        normalized(text)
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count >= 2 || $0.first?.isNumber == true }
    }

    /// A query's words: normalized words of two or more characters, plus two readings of a lone digit
    /// that used to vanish (roadmap G1, 2026-11-13). A digit typed with a percent sign ("2% milk",
    /// "1 % milk") is kept as its own word, the way the catalog writes "2% milkfat". A digit followed by
    /// a one- or two-letter word that is not a unit ("7 up") joins it, the way the catalog writes
    /// "7UP". Every other lone digit is a count ("2 eggs") and is dropped, as before.
    /// R2: one bounded pass over the words.
    private static func tokens(in text: String) -> [String] {
        let words = normalized(text).split(separator: " ").map(String.init)
        let percent = percentDigits(in: text)
        var kept: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index]
            let isDigit = word.count == 1 && word.first?.isNumber == true
            if isDigit, index + 1 < words.count, joinsDigit(words[index + 1]) {
                kept.append(word + words[index + 1])
                index += 2
                continue
            }
            if word.count >= 2 || (isDigit && percent.contains(word)) { kept.append(word) }
            index += 1
        }
        return kept
    }

    /// Unit abbreviations a count digit precedes ("2 oz"), which must never join it.
    /// FROZEN ENGLISH MATCHING INPUT.
    nonisolated private static let shortUnitWords: Set<String> = [
        "g", "kg", "mg", "oz", "lb", "ml", "l", "dl", "cl", "tb", "ts", "pc", "pk", "ct", "c", "t"
    ]

    /// Whether `next` is a short brand word that joins the digit before it ("7 up" → "7up").
    private static func joinsDigit(_ next: String) -> Bool {
        next.count <= 2 && next.allSatisfy(\.isLetter) && !shortUnitWords.contains(next)
            && !functionStopWords.contains(next)
    }

    /// The single digits `text` writes with a percent sign ("2%", "2 %"). R2: one pass over `text`.
    private static func percentDigits(in text: String) -> Set<String> {
        var digits: Set<String> = []
        var lastDigit: Character?
        var beforeDigit: Character = " "
        var previous: Character = " "
        for character in text.prefix(maxPercentScanCharacters) {
            if character == "%", let digit = lastDigit, !beforeDigit.isNumber, beforeDigit != "." {
                digits.insert(String(digit))
            }
            if character.isNumber {
                beforeDigit = previous
                lastDigit = character
            } else if character != " " {
                lastDigit = nil
            }
            previous = character
        }
        return digits
    }

    /// How much of a query ``percentDigits(in:)`` reads: far longer than any typed food.
    nonisolated private static let maxPercentScanCharacters = 512

    /// The query tokens used by the scorer's hard match gate (normalized, length ≥ 2, stopwords
    /// dropped unless `stripsStopwords` is false). Exposed so the SQLite candidate source can build
    /// an FTS5 prefix-AND query that mirrors the gate exactly: a row passes FTS iff every token
    /// matches some indexed token by equality or prefix.
    ///
    /// **Both sides call this function AND must pass the same `stripsStopwords`.** Sharing the
    /// function is necessary and not sufficient: while the flag existed only on the scorer side,
    /// retrieval stripped quantity words on the resolver path while scoring kept them, and the two
    /// gates silently described different row sets — see
    /// `SQLiteBundledFoodSource.candidates(forQuery:stripsStopwords:)` for the measured consequence.
    nonisolated public static func searchTokens(in text: String, stripsStopwords: Bool = true) -> [String] {
        stripsStopwords ? stopWordFiltered(tokens(in: text)) : tokens(in: text)
    }

    // MARK: - Stopwords (research §26 fix 1.6)

    /// Words that are never part of a food's name and only ever narrow the AND gate. Dropped wherever
    /// they appear.
    ///
    /// This is the function-word half of the 18-word set at `FoodSelectionCandidateBuilder`'s
    /// `searchPhrases` — which has stripped them for the RESOLVER since long before search did, which
    /// is exactly why the two surfaces disagree on `bowl of oatmeal` (nothing vs a full pool). "a" is
    /// absent because the length-2 filter already removes it.
    ///
    /// **Frozen English matching input** (localization wall): these are compared against
    /// `normalized()` output, which folds an index baked in English at build time. They must never be
    /// localized, and no display string is derived from them.
    nonisolated private static let functionStopWords: Set<String> = [
        "and", "with", "plus", "then", "for", "the", "an", "of", "my"
    ]

    /// Whether a normalized word is only a function word, never part of what names a food. Read by
    /// ``FoodQueryTranslation``: a text whose only known words are these was not read.
    nonisolated static func isFunctionWord(_ word: String) -> Bool {
        functionStopWords.contains(word)
    }

    /// Household-measure and count words — dropped only from the LEADING run of the query.
    ///
    /// The position rule is the whole safety margin, and §29 is why it exists. A measure word
    /// quantifies what FOLLOWS it: "bowl of oatmeal", "two scrambled eggs", "slice of toast" all name
    /// the food after the measure, so dropping the leading word recovers the food. A TRAILING one is
    /// part of the dish's name — "chicken burrito bowl", "chipotle chicken bowl", "cheese pizza
    /// slice" — and §29 demonstrates the cost of stripping it anyway: with "slice" gone, `cheese pizza
    /// slice` stops being a branded sliced-pizza query and the survey tier hands back a 1,655 kcal
    /// calzone. Leading-only strips nothing from those three queries at all.
    ///
    /// Frozen English matching input, as above.
    nonisolated private static let quantityStopWords: Set<String> = [
        "bowl", "bowls", "glass", "glasses", "plate", "plates", "cup", "cups",
        "handful", "handfuls", "piece", "pieces", "slice", "slices",
        "serving", "servings", "half", "two", "three", "four", "five", "six", "dozen"
    ]

    /// Meal-occasion words — dropped only from the TRAILING run, the mirror of the rule above.
    ///
    /// An occasion qualifies the food it follows ("pizza for dinner", "yogurt post workout"), while a
    /// LEADING occasion word is part of the food's name — "breakfast burrito", "breakfast sandwich",
    /// "dinner rolls", "snack mix" are all real catalog rows that a positionless strip would silently
    /// dissolve.
    ///
    /// Frozen English matching input, as above.
    nonisolated private static let occasionStopWords: Set<String> = [
        "meal", "breakfast", "lunch", "dinner", "snack", "pre", "post", "workout"
    ]

    /// The three sets, exposed read-only for the freeze pin in `FoodSearchCorpusTests`. They are
    /// frozen English matching inputs and the localization wall's own machinery cannot see them (it
    /// parses enum rawValues, and these are bare `Set<String>` literals), so a test asserts their
    /// contents instead.
    nonisolated public static var functionStopWordsForTesting: Set<String> { functionStopWords }
    /// See ``functionStopWordsForTesting``.
    nonisolated public static var quantityStopWordsForTesting: Set<String> { quantityStopWords }
    /// See ``functionStopWordsForTesting``.
    nonisolated public static var occasionStopWordsForTesting: Set<String> { occasionStopWords }

    /// Applies the three stopword rules, in order, and never returns empty.
    ///
    /// The never-empty guarantee is the second half of §29's rule ("never widen the pool without the
    /// floor and the demotion catching what floods in"): a query made only of stopwords — "a bowl",
    /// "pre workout" — must search for what was typed rather than for nothing at all, which would
    /// present an empty list for a query that has perfectly good matches.
    nonisolated private static func stopWordFiltered(_ tokens: [String]) -> [String] {
        let withoutFunctionWords = tokens.filter { !functionStopWords.contains($0) }
        let withoutLeadingMeasures = withoutFunctionWords.drop { quantityStopWords.contains($0) }
        var kept = Array(withoutLeadingMeasures)
        // R2: bounded — one pass, at most `kept.count` removals.
        while let last = kept.last, occasionStopWords.contains(last) { kept.removeLast() }
        return kept.isEmpty ? tokens : kept
    }

    /// Minimum token length before we attempt singular/plural normalization. Keeps short tokens
    /// ("as", "is", "gas") from being stemmed into over-broad 2-letter prefixes; the derived stem is
    /// always ≥ 3 characters.
    nonisolated private static let minimumStemTokenLength = 4

    /// A food word as USDA's names spell it, and the other spelling a few product labels use (food
    /// search review 2026-11-29, F9). A typed "yoghurt" is searched as "yogurt"
    /// (``FoodShortQuery/spellings``), so without this the handful of products named "Yoghurt" could no
    /// longer be found by their own word. FROZEN ENGLISH MATCHING INPUT (localization wall): compared
    /// with normalized typed tokens, never displayed.
    nonisolated static let labelSpellings: [String: String] = ["yogurt": "yoghurt", "yogurts": "yoghurts"]

    /// The acceptable match forms for a single query token, used by BOTH the in-memory scorer gate
    /// (above) and the SQLite FTS5 candidate query (`BundledFoodStore.candidates`). Returns the token
    /// itself plus, when it looks like a regular English plural, its singular stems — so a plural query
    /// ("eggs", "oats", "grapes", "berries") can reach the singular canonical food ("egg", "oat",
    /// "grape", "berry") that the one-directional prefix gate would otherwise miss (`egg*` matches but
    /// `eggs*` doesn't). Each form is applied as an equality-or-prefix match by the scorer and as a
    /// `form*` prefix term by FTS, so the two paths stay in lockstep: a food token passes iff some
    /// variant is a prefix of it, exactly what `form*` matches in the index.
    ///
    /// A consonant-"y" singular adds its "-ies" plural (`iesPlural(of:)`: "strawberry" →
    /// "strawberries"), the one regular plural its own `form*` prefix does not reach.
    ///
    /// A word some labels spell another way adds that spelling (`labelSpellings`: "yogurt" →
    /// "yoghurt"), so the word reaches rows of either spelling.
    ///
    /// In an active ``LanguagePack``'s language its plural rules add their singulars too (Spanish
    /// "limones" → "limon", "nueces" → "nuez"), so a Spanish plural the alias table does not know
    /// still reaches a singular catalog name. English alone returns exactly what it always did.
    nonisolated public static func matchVariants(for token: String) -> [String] {
        var forms = [token]
        if let label = labelSpellings[token] { forms.append(label) }
        for stem in singularStems(token) where stem != token && !forms.contains(stem) { forms.append(stem) }
        if let plural = iesPlural(of: token) { forms.append(plural) }
        // R2: bounded by the active packs and their few rules.
        for pack in InputLanguages.current.packs {
            for form in pack.singularForms(of: token) where form.count >= 3 && !forms.contains(form) {
                forms.append(form)
            }
        }
        return forms
    }

    /// Conservative singular stems for a regular English plural, nearest spelling first:
    /// - `ies → y` and `ies → ie` (berries → berry; cookies → cookie, brownies → brownie);
    /// - a trailing `s` (eggs → egg, oats → oat, grapes → grape);
    /// - `es` after a sibilant or an `o` (sandwiches → sandwich, boxes → box, tomatoes → tomato).
    ///
    /// We deliberately do NOT strip `es` wholesale: "grapes" must not become "grap", which prefixes
    /// "grapefruit". Possessive/mass `ss` endings ("grass") are left alone.
    ///
    /// The `ie` and sibilant stems were added on 2026-11-09: with only `ies → y`, "cookies" searched
    /// `cookies*` and `cooky*` and never reached a row named "Cookie", and "sandwiches" reached 3,824 of
    /// the 6,795 rows "sandwich" does.
    nonisolated private static func singularStems(_ token: String) -> [String] {
        guard token.count >= minimumStemTokenLength else { return [] }
        if token.hasSuffix("ies"), token.count >= 5 {
            return [String(token.dropLast(3)) + "y", String(token.dropLast(1))]
        }
        guard token.hasSuffix("s"), !token.hasSuffix("ss") else { return [] }
        var stems = [String(token.dropLast(1))]
        let withoutES = String(token.dropLast(2))
        if token.hasSuffix("es"), token.count >= 5, esPluralEndings.contains(where: { withoutES.hasSuffix($0) }) {
            stems.append(withoutES)
        }
        return stems
    }

    /// The "-ies" plural of a consonant-"y" word ("strawberry" → "strawberries", "candy" → "candies"),
    /// or nil for any other word.
    ///
    /// Every other regular plural keeps its singular as a PREFIX, so the `form*` FTS term and the
    /// scorer's prefix gate reach it from the singular for free (`egg*` matches "eggs"). A
    /// consonant-"y" word is the one regular plural that does not — `strawberry*` never matches
    /// "strawberries" — so typed "strawberry" never retrieved *Strawberries, raw* (found in roadmap
    /// G1, 2026-11-13). A vowel before the "y" takes a plain `s` ("turkey" → "turkeys") and needs
    /// nothing. Tokens under ``minimumStemTokenLength`` are left alone, as for the singular stems.
    nonisolated static func iesPlural(of token: String) -> String? {
        guard token.count >= minimumStemTokenLength, token.hasSuffix("y") else { return nil }
        let beforeY = token.dropLast()
        guard let previous = beforeY.last, previous.isLetter, !"aeiou".contains(previous) else { return nil }
        return String(beforeY) + "ies"
    }

    /// The endings a noun takes `es` after ("sandwich", "dish", "box", "glass", "fizz", "tomato").
    /// Frozen English matching input (localization wall).
    nonisolated private static let esPluralEndings = ["ch", "sh", "x", "ss", "z", "o"]
}
