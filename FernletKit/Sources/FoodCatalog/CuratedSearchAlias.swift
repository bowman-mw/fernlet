import Foundation
import FernletDomainModel

/// A small, curated table of phrases a person types for a food whose catalog NAME does not say them
/// (ingredient-search round, F7 — Docs/Ingredient-Search-Deep-Research-2026-09-29.md §2.3, §8 F7).
///
/// USDA names semisweet chocolate chips "Candies, semisweet chocolate"; the word "chips" lives only in
/// that row's portion text. FTS indexes name, category and tags, and the name floor needs every typed
/// word in the NAME, so "chocolate chips" can never reach the row — the typed list is 24 chip cookies,
/// trail mixes and granola bars instead. The same holds for "garlic clove" ("Garlic, raw"), "red pepper
/// flakes" ("Spices, pepper, red or cayenne") and "vegetable oil" (USDA's soybean salad or cooking oil).
/// Indexing portion text in FTS would not help: the name floor and the scorer's own gate drop such
/// rows anyway (§8 F7). So a handful of phrases name their row directly.
///
/// The rules, all deliberate:
/// - **Typed search only.** ``FoodCatalog`` applies it inside `results(for:limit:stripsStopwords:context:ranking:)`
///   for ``FoodSearchContext/userTyped`` alone. It is NOT built on the correction memory's
///   `promotingCorrection`, which runs for every context — including the resolver's
///   `candidates(for:limit:ranking:)` and the web importer's limit-1 bind — and would inject these rows into
///   meal-resolution pools. The resolver and importer never see an alias.
/// - **Additive.** The target is inserted; nothing is filtered out of the ranked list (the list is
///   re-capped at the caller's limit, so the last row falls below the fold, exactly as a correction
///   does).
/// - **The person's own answers stay above it.** A user item, or a row this person has logged, keeps
///   its place ahead of the alias; a correction (an explicit "when I type this I mean that") is
///   prepended after the alias and so always wins. Curated text is a guess about everyone; the other
///   two are about this person.
/// - **Prefix-aware once the first word is complete**: a query of the phrase's word count whose
///   earlier words are the phrase's and whose last word begins the phrase's last word matches, so
///   "chocolate chi" finds the row while it is being typed. A shorter query never matches a longer
///   phrase ("red pepper" is not "red pepper flakes").
/// - **One word names a food only when it is a brand that IS the food** (owner, 2026-12-03: "Nutella"
///   gave breadsticks, cookies and a brownie, for no row is named by the brand alone). An ordinary
///   single word is still being typed and is never a phrase here; a brand's word matches once
///   ``oneWordLetters`` of its letters are typed.
/// - **One spelling fold**: "semi sweet" reads as "semisweet" (``spellingFolds``), so "semi sweet
///   chocolate chips" and "semi-sweet chocolate chips" reach the same row.
///
/// Every phrase is a FROZEN ENGLISH MATCHING INPUT (localization wall): it is compared against
/// `FoodItemSearch.normalized` output of the typed text over a catalog baked in English. Never localize
/// one; a translated phrase matches nothing. `LocalizationBoundaryTests.frozenCuratedSearchAliases`
/// pins the table. The targets are the rows' deterministic FDC-derived catalog ids (never `food_id`,
/// which a rebuild renumbers); `CuratedSearchAliasTests` proves each resolves to the named row.
///
/// Bounded (Power-of-10 R2/R3): a fixed table of ``entries``, a query of more than twice
/// ``maxPhraseWords`` words is not read, and the fold is one pass over at most that many words.
nonisolated enum CuratedSearchAlias {
    /// One alias: a typed phrase (already in `FoodItemSearch.normalized` form) and the catalog row id
    /// it names.
    struct Entry: Sendable, Equatable {
        /// The phrase, lowercase words separated by single spaces — a frozen matching input.
        let phrase: String
        /// The target row's catalog id, as the committed SQLite `food.id` column stores it.
        let targetID: String

        /// The phrase's words.
        var words: [String] { phrase.split(separator: " ").map(String.init) }
    }

    /// "Candies, semisweet chocolate" — SR Legacy, FDC 167976 (report §2.4's row 818).
    static let semisweetChocolateID = "00000000-0000-5000-8000-000000167976"
    /// "Garlic, raw" — SR Legacy, FDC 169230, the twin that carries USDA's clove (3 g) and cup.
    static let rawGarlicID = "00000000-0000-5000-8000-000000169230"
    /// "Spices, pepper, red or cayenne" — SR Legacy, FDC 170932.
    static let redPepperID = "00000000-0000-5000-8000-000000170932"
    /// "Oil, soybean, salad or cooking" — SR Legacy, FDC 171411: the oil sold as "vegetable oil" in
    /// the US (not the partially hydrogenated twin, FDC 171012).
    static let soybeanOilID = "00000000-0000-5000-8000-000000171411"

    /// "Chocolate hazelnut spread" — FNDDS survey layer, FDC 2710289: the food the import binds for
    /// "Nutella" too. It states its tablespoon (20 g).
    static let chocolateHazelnutSpreadID = "00000000-0000-5000-8000-000002710289"

    // Brands that ARE their food (owner's picks page 4, approved 2026-12-04): each names the plain row a
    // person typing the brand means; the brand's own products still list below it.
    /// "Cookie, chocolate sandwich" — FNDDS survey layer, FDC 2707920 (Oreo, 11 g a cookie).
    static let chocolateSandwichCookieID = "00000000-0000-5000-8000-000002707920"
    /// "Cream cheese, regular, plain" — FNDDS survey layer, FDC 2705760 (Philadelphia).
    static let creamCheeseID = "00000000-0000-5000-8000-000002705760"
    /// "Peanut butter" — FNDDS survey layer, FDC 2707537 (Jif).
    static let peanutButterID = "00000000-0000-5000-8000-000002707537"
    /// "Creamy European Cookie Spread, Creamy" — Lotus's own US product in the shipped base (Biscoff
    /// spread, cookie butter). A product row, on purpose: no plain cookie spread exists (owner's choice 2,
    /// 2026-12-04). The one entry of ``productTargets``.
    static let lotusCookieSpreadID = "00000000-0000-5000-8000-000001884413"
    /// "Dessert topping, semi solid, frozen" — SR Legacy, FDC 170868 (Cool Whip's frozen tub).
    static let frozenWhippedToppingID = "00000000-0000-5000-8000-000000170868"
    /// "Yeast extract spread" — SR Legacy, FDC 167717 (Marmite, Vegemite).
    static let yeastExtractSpreadID = "00000000-0000-5000-8000-000000167717"
    /// "Soft drink, cola" — FNDDS survey layer, FDC 2710541 (Pepsi, Coke).
    static let colaID = "00000000-0000-5000-8000-000002710541"
    /// "Hot pepper sauce" — FNDDS survey layer, FDC 2710093 (Frank's RedHot, Cholula).
    static let hotPepperSauceID = "00000000-0000-5000-8000-000002710093"
    /// "Steak sauce" — FNDDS survey layer, FDC 2709752 (A1).
    static let steakSauceID = "00000000-0000-5000-8000-000002709752"
    /// "Gelatin dessert" — FNDDS survey layer, FDC 2710310 (Jell-O, ready to eat).
    static let gelatinDessertID = "00000000-0000-5000-8000-000002710310"
    /// "Candies, milk chocolate" — SR Legacy, FDC 167587 (Hershey's plain bar).
    static let milkChocolateID = "00000000-0000-5000-8000-000000167587"
    /// "Mayonnaise, regular" — FNDDS survey layer, FDC 2710204 (Kewpie, Best Foods, Hellmann's, Duke's).
    static let mayonnaiseID = "00000000-0000-5000-8000-000002710204"
    /// "Cheese, processed product, spreadable, mini triangle" — Canadian Nutrient File 7759 (Laughing Cow).
    static let cheeseTriangleID = "00000000-0000-5000-8002-000000007759"
    /// "Soup, Nissin, Cup Noodles, ramen noodle, chicken flavour, dry" — Canadian Nutrient File 4904.
    static let cupNoodlesID = "00000000-0000-5000-8002-000000004904"
    /// "Tomatoes, red, ripe, canned, with green chilies" — SR Legacy, FDC 170053 (Ro-Tel).
    static let tomatoesWithChiliesID = "00000000-0000-5000-8000-000000170053"
    /// "Cereal, rice crispy, plain" — FNDDS survey layer, FDC 2708455 (Rice Krispies).
    static let riceCrispyCerealID = "00000000-0000-5000-8000-000002708455"
    /// "Cereal, corn flakes, plain" — FNDDS survey layer, FDC 2708453.
    static let cornFlakesID = "00000000-0000-5000-8000-000002708453"
    /// "Chocolate milk, Nesquik, NS as to type of milk" — FNDDS survey layer, FDC 2705477 (the drink).
    static let nesquikMilkID = "00000000-0000-5000-8000-000002705477"
    /// "Candies, REESE'S Peanut Butter Cups" — SR Legacy, FDC 168763.
    static let peanutButterCupsID = "00000000-0000-5000-8000-000000168763"
    /// "Sports drink (Gatorade G)" — FNDDS survey layer, FDC 2710769.
    static let sportsDrinkID = "00000000-0000-5000-8000-000002710769"

    /// Targets that are a product's row on purpose, where no plain food exists (owner, 2026-12-04).
    static let productTargets: Set<String> = [lotusCookieSpreadID]

    /// The table. Order decides only between phrases that both match a partial last word, and every
    /// such pair names one row.
    static let entries: [Entry] = [
        Entry(phrase: "chocolate chips", targetID: semisweetChocolateID),
        Entry(phrase: "chocolate chip", targetID: semisweetChocolateID),
        Entry(phrase: "choc chips", targetID: semisweetChocolateID),
        Entry(phrase: "choc chip", targetID: semisweetChocolateID),
        Entry(phrase: "semisweet chocolate chips", targetID: semisweetChocolateID),
        Entry(phrase: "semisweet chocolate chip", targetID: semisweetChocolateID),
        Entry(phrase: "semisweet chocolate", targetID: semisweetChocolateID),
        Entry(phrase: "garlic cloves", targetID: rawGarlicID),
        Entry(phrase: "garlic clove", targetID: rawGarlicID),
        Entry(phrase: "red pepper flakes", targetID: redPepperID),
        Entry(phrase: "red pepper flake", targetID: redPepperID),
        Entry(phrase: "crushed red pepper", targetID: redPepperID),
        Entry(phrase: "vegetable oil", targetID: soybeanOilID),
        Entry(phrase: "nutella", targetID: chocolateHazelnutSpreadID),
        Entry(phrase: "nutella spread", targetID: chocolateHazelnutSpreadID),
        Entry(phrase: "oreo", targetID: chocolateSandwichCookieID),
        Entry(phrase: "oreos", targetID: chocolateSandwichCookieID),
        Entry(phrase: "oreo cookie", targetID: chocolateSandwichCookieID),
        Entry(phrase: "oreo cookies", targetID: chocolateSandwichCookieID),
        Entry(phrase: "philadelphia", targetID: creamCheeseID),
        Entry(phrase: "philadelphia cream cheese", targetID: creamCheeseID),
        Entry(phrase: "jif", targetID: peanutButterID),
        Entry(phrase: "jif peanut butter", targetID: peanutButterID),
        Entry(phrase: "biscoff spread", targetID: lotusCookieSpreadID),
        Entry(phrase: "cookie butter", targetID: lotusCookieSpreadID),
        Entry(phrase: "cool whip", targetID: frozenWhippedToppingID),
        Entry(phrase: "marmite", targetID: yeastExtractSpreadID),
        Entry(phrase: "vegemite", targetID: yeastExtractSpreadID),
        Entry(phrase: "pepsi", targetID: colaID),
        Entry(phrase: "coke", targetID: colaID),
        Entry(phrase: "coca cola", targetID: colaID),
        Entry(phrase: "franks red hot", targetID: hotPepperSauceID),
        Entry(phrase: "franks redhot", targetID: hotPepperSauceID),
        Entry(phrase: "cholula", targetID: hotPepperSauceID),
        Entry(phrase: "a1", targetID: steakSauceID),
        Entry(phrase: "a1 sauce", targetID: steakSauceID),
        Entry(phrase: "a1 steak sauce", targetID: steakSauceID),
        Entry(phrase: "jello", targetID: gelatinDessertID),
        Entry(phrase: "hersheys", targetID: milkChocolateID),
        Entry(phrase: "kewpie", targetID: mayonnaiseID),
        Entry(phrase: "kewpie mayo", targetID: mayonnaiseID),
        Entry(phrase: "kewpie mayonnaise", targetID: mayonnaiseID),
        Entry(phrase: "best foods", targetID: mayonnaiseID),
        Entry(phrase: "best foods mayo", targetID: mayonnaiseID),
        Entry(phrase: "best foods mayonnaise", targetID: mayonnaiseID),
        Entry(phrase: "hellmanns", targetID: mayonnaiseID),
        Entry(phrase: "hellmans", targetID: mayonnaiseID),
        Entry(phrase: "hellmanns mayo", targetID: mayonnaiseID),
        Entry(phrase: "hellmanns mayonnaise", targetID: mayonnaiseID),
        Entry(phrase: "dukes mayo", targetID: mayonnaiseID),
        Entry(phrase: "dukes mayonnaise", targetID: mayonnaiseID),
        Entry(phrase: "laughing cow", targetID: cheeseTriangleID),
        Entry(phrase: "the laughing cow", targetID: cheeseTriangleID),
        Entry(phrase: "cup noodles", targetID: cupNoodlesID),
        Entry(phrase: "cup noodle", targetID: cupNoodlesID),
        Entry(phrase: "rotel", targetID: tomatoesWithChiliesID),
        Entry(phrase: "rice krispies", targetID: riceCrispyCerealID),
        Entry(phrase: "rice krispie", targetID: riceCrispyCerealID),
        Entry(phrase: "corn flakes", targetID: cornFlakesID),
        Entry(phrase: "cornflakes", targetID: cornFlakesID),
        Entry(phrase: "nesquik", targetID: nesquikMilkID),
        Entry(phrase: "reeses", targetID: peanutButterCupsID),
        Entry(phrase: "gatorade", targetID: sportsDrinkID),
    ]

    /// Word pairs read as one word before matching. Frozen matching inputs.
    static let spellingFolds: [(first: String, second: String, folded: String)] = [
        (first: "semi", second: "sweet", folded: "semisweet"),
        // A brand's possessive: the apostrophe of "Frank's" normalizes to a space.
        (first: "frank", second: "s", folded: "franks"),
        (first: "hershey", second: "s", folded: "hersheys"),
        (first: "reese", second: "s", folded: "reeses"),
        (first: "duke", second: "s", folded: "dukes"),
        (first: "hellmann", second: "s", folded: "hellmanns"),
        (first: "hellman", second: "s", folded: "hellmans"),
        (first: "jell", second: "o", folded: "jello"),
        (first: "ro", second: "tel", folded: "rotel"),
    ]

    /// How many letters of a one-word brand must be typed before it names its food. A shorter brand
    /// ("oreo", "jif", "coke", "a1") names it only once typed in full (owner's choice 1, 2026-12-04).
    static let oneWordLetters = 5

    /// The longest phrase, in words; a longer query is not an alias query.
    static let maxPhraseWords = 3

    /// The row a typed query names, or nil. `query` is the raw field text.
    static func targetID(forTyped query: String) -> UUID? {
        let raw = FoodItemSearch.normalized(query).split(separator: " ").map(String.init)
        // A fold can only shorten the query, so twice the phrase limit is the most worth reading.
        guard !raw.isEmpty, raw.count <= maxPhraseWords * 2 else { return nil }
        let typed = folded(raw)
        guard !typed.isEmpty, typed.count <= maxPhraseWords,
              let entry = entries.first(where: { matches(typed, $0.words) }) else { return nil }
        return UUID(uuidString: entry.targetID)
    }

    /// Whether `typed` is `phrase` with its last word possibly still being typed; a one-word phrase
    /// needs ``oneWordLetters`` of it, or all of it when it is shorter.
    static func matches(_ typed: [String], _ phrase: [String]) -> Bool {
        guard typed.count == phrase.count, let last = typed.last, let phraseLast = phrase.last,
              last.count >= (typed.count == 1 ? min(oneWordLetters, phraseLast.count) : 1) else { return false }
        return typed.dropLast().elementsEqual(phrase.dropLast()) && phraseLast.hasPrefix(last)
    }

    /// `words` with every ``spellingFolds`` pair joined. One bounded pass.
    static func folded(_ words: [String]) -> [String] {
        var result: [String] = []
        var joinedIntoPrevious = false
        for (index, word) in words.enumerated() {
            guard !joinedIntoPrevious else {
                joinedIntoPrevious = false
                continue
            }
            let next = words.indices.contains(index + 1) ? words[index + 1] : nil
            if let next, let fold = spellingFolds.first(where: { $0.first == word && $0.second == next }) {
                result.append(fold.folded)
                joinedIntoPrevious = true
            } else {
                result.append(word)
            }
        }
        return result
    }
}
