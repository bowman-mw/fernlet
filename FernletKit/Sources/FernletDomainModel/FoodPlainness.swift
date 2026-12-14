// FoodPlainness.swift
// Food search review 2026-11-29, finding F1 (Docs/Handoff/Food-Search-Review-2026-11-29.md): plain
// foods were buried under dishes and look-alike names, and that order fed every logging tier. Pure
// value logic: how plainly does a catalog row's NAME answer the food a person typed?

import Foundation

/// How plainly a catalog row answers a typed food — the plain-food key of the standard search order
/// (food search review 2026-11-29, F1).
///
/// **Why a key of its own.** The standard comparator sorted on data type before score, and its score
/// measures literal text overlap. The base catalog's 202 FNDDS survey rows are almost all mixed dishes,
/// so "survey above SR Legacy" put fried rice above every rice and an egg burrito above every egg; the
/// prefix bonus then let "beer" lead with Beerwurst and "apple" with APPLEBEE'S; and among the rows that
/// really are the food the order was name length, so "milk" answered sheep's milk and "bacon" meatless
/// bacon. None of those keys asks the question a person typing one food word is asking: which row is
/// just that food?
///
/// **The levels, best first.** ``Reading/level(of:nameTokens:normalizedName:)`` answers once per row:
///
/// - ``namedDefault``: the row a short hand-picked list names for a word USDA writes another way
///   (`namedDefaults`: "toast" is "Bread, white, commercially prepared, toasted").
/// - ``unspecified``: a reference row whose name is only the typed words, with nothing added but
///   USDA's "NFS" (not further specified) or a group label (`groupLabels`): "Milk, NFS", "Beer",
///   "Ham", "Fish, salmon, NFS". FNDDS codes exactly these rows for a person who reported a food and
///   no variety, which is what a bare typed word is.
/// - ``plainState``: the same, plus a default-state word (`plainStateWords`): "Apple, raw", "Milk,
///   whole", "Egg, whole, raw, fresh".
/// - ``cookedState``: the same, plus "cooked": "Rice, cooked, NFS", "Quinoa, cooked". Below the raw
///   row because where a catalog has both for one food it is produce ("Lettuce, raw" and "Lettuce,
///   cooked").
/// - ``unspecifiedClause``: only the typed words and state words, plus an "NS as to …" clause:
///   "Bacon, NS as to type of meat, cooked", "Coffee, NS as to type". Last of the bare rows, because
///   FNDDS fills what such a clause leaves open with an average: "Quinoa, NS as to fat" carries added
///   fat that "Quinoa, cooked" does not, and "Yogurt, Greek, NS as to type of milk or flavor" is a
///   fruit yogurt's sugar.
/// - ``food``: the row IS the typed food (``FoodIngredientIdentity``'s head-noun reading): "Rice,
///   white, long-grain, regular, enriched, cooked" for "rice".
/// - ``dishOfFood``: it is the food by name and USDA files it as an assembled dish (``isDish(_:)``):
///   "Rice, fried, with beef". Only when the query is not itself a dish: its head is no dish word, and
///   no bare row for it is filed as a dish (``liftingDishCap(_:of:)``, "Chili, NFS").
/// - ``saysWords``: the name says every typed word as a whole word, a regular plural apart: "Beef curry
///   with rice".
/// - 0: a typed word appears only inside a longer one — Beerwurst for "beer", Hamburger for "ham",
///   APPLEBEE'S for "apple" — or the row is a named product the query did not name
///   (`isChainProduct(rawName:normalizedName:)`, `brandCapitals(in:)`): SR Legacy types "PAPA
///   JOHN'S 14\" Pepperoni Pizza" and "Rice, brown, parboiled, cooked, UNCLE BENS" as generic
///   reference data, and for a plain query they are products, not the plain food.
///
/// The levels from ``bareFloor`` up are the "bare" rows. Only reference rows
/// (``FoodIngredientIdentity/followsReferenceNaming(of:)``) are read past ``saysWords``: a product
/// name's word order is free.
///
/// **What it leaves alone.** The score is unchanged, so every confidence gate keeps its meaning. The
/// key is read after history and source, so a person's own and logged foods still lead. It is off for
/// a brand query and for the recipe order (``FoodSearchRanking/ingredientIdentity``), and off while the
/// last word is still being typed (``Reading/isFinishedWord(in:)``), so "chee" lists what it did.
///
/// Every word list here is a FROZEN ENGLISH MATCHING INPUT (localization wall): each is compared with
/// the catalog's English USDA names and categories after `FoodItemSearch.normalized`, never displayed.
/// `LocalizationBoundaryTests.frozenPlainFoodWords` pins them.
///
/// Bounded (Power-of-10 R2/R3): a name is read for at most `maxSegments` comma segments, a query of
/// more than `maxQueryWords` words is not read, and every other loop walks one of those or a fixed table.
public nonisolated enum FoodPlainness {
    /// The row a hand-picked default names for the typed word (`namedDefaults`).
    public static let namedDefault = 8
    /// Only the typed words, plus USDA's "NFS" or a group label.
    public static let unspecified = 7
    /// Only the typed words plus a default-state word (`plainStateWords`).
    public static let plainState = 6
    /// Only the typed words plus "cooked".
    public static let cookedState = 5
    /// Only the typed words and state words, plus an "NS as to …" clause.
    public static let unspecifiedClause = 4
    /// The row is the typed food by its head noun.
    public static let food = 3
    /// The row is the typed food by name, filed as an assembled dish.
    public static let dishOfFood = 2
    /// The name says every typed word whole.
    public static let saysWords = 1

    /// The lowest bare level: a row at or above it answers a bare typed food by itself.
    public static let bareFloor = unspecifiedClause

    /// USDA's "not further specified" word.
    static let unspecifiedWord = "nfs"
    /// The words that open USDA's "not specified as to …" clause ("NS as to type of meat").
    static let unspecifiedClauseWords = ["ns", "as", "to"]
    /// Words that state a food's default form rather than a variety of it.
    static let plainStateWords: Set<String> = ["raw", "whole", "plain", "regular", "fresh"]
    /// The word for a food as eaten after cooking ("Rice, cooked, NFS").
    static let cookedWord = "cooked"

    /// First segments that only label the group a food belongs to, so the food is the next segment:
    /// "Fish, salmon, raw" is salmon, "Nuts, almonds" almonds, "Alcoholic beverage, beer" beer. A
    /// narrower list than `FoodIngredientIdentity.classNames` on purpose: "Egg, turkey, whole, fresh,
    /// raw" is a turkey's egg, never turkey, and "Cheese, cream" is not cream.
    static let groupLabels: Set<String> = [
        "alcoholic beverage", "beverages", "crustaceans", "fish", "mollusks", "nuts", "seaweed", "seeds", "spices"
    ]

    /// Category phrases under which USDA files assembled dishes: FNDDS's "Mixed Dishes" group (its
    /// mixed-dish, Asian, Mexican, pizza and sandwich categories; soups are left out, because USDA
    /// files its broths as soups) and SR Legacy's fast-food, restaurant and entree groups. Matched
    /// against the normalized category.
    static let dishCategoryPhrases: [String] = [
        "mixed dishes", "sandwiches", "burgers", "fried rice and lo chow mein", "egg rolls dumplings sushi",
        "burritos and tacos", "nachos", "stir fry and soy based sauce mixtures",
        "turnovers and other grain based items", "macaroni and cheese", "vegetable dishes",
        "bean pea legume dishes", "pizza", "fast foods", "meals entrees and side dishes", "restaurant foods"
    ]

    /// The typed word USDA writes as a state of another food: "toast" is "Bread, …, toasted". A row that
    /// opens with `food` and says `state` says the word and is the food; a name holding `otherFood`
    /// ("French toast") is a different food unless its first word was typed too.
    static let stateNamedFood = (word: "toast", food: "bread", state: "toasted", otherFood: "french toast")

    /// Closed compounds that are the typed word's own food: a hamburger is a burger. Without them
    /// "burger" would rank "BURGER KING, Chicken Strips" (says the word whole) above "Hamburger, NFS".
    static let compoundSpellings: [String: Set<String>] = [
        "burger": ["hamburger", "hamburgers", "cheeseburger", "cheeseburgers"]
    ]

    /// One hand-picked default: a typed word or short phrase (in `FoodItemSearch.normalized` form,
    /// singular or as commonly typed) and the catalog row id it names.
    struct NamedDefault: Sendable, Equatable {
        /// The typed word or phrase — a frozen matching input.
        let word: String
        /// The target row's catalog id, as the committed SQLite `food.id` column stores it.
        let targetID: String
        /// The word the row's own name uses when it never says `word` ("cola" for "soda"), or nil when
        /// the name says the word and the ordinary gate retrieves the row. A frozen matching input.
        var saidAs: String?

        /// Whether `searchTokens` are exactly this entry's words, in any order, a regular plural apart.
        func names(_ searchTokens: [String]) -> Bool {
            let words = word.split(separator: " ").map(String.init)
            guard words.count == searchTokens.count else { return false }
            let typed = searchTokens.map(FoodIngredientIdentity.forms(of:))
            return words.allSatisfy { word in typed.contains { $0.contains(word) } }
        }
    }

    /// Words whose plain food USDA names another way, or whose unspecified row is not what the word
    /// means or cannot be measured as typed (the owner approved the list on 2026-11-29; "rice" was
    /// added while building it, from the review's own named answer). Each row's own name says the word,
    /// so the ordinary gate retrieves it; the list only ranks it first.
    ///
    /// - rice: "Rice, white, long-grain, regular, enriched, cooked" (SR Legacy, FDC 168878), the review's
    ///   own named answer. FNDDS's bare "Rice, cooked, NFS" states its cup as "cup, cooked", which the
    ///   whole-description probe does not read as a cup, so "1 cup rice" walked past it to brown rice.
    /// - toast, and its spelled-out forms "white toast" and "toasted white bread": "Bread, white,
    ///   commercially prepared, toasted" (SR Legacy, FDC 174925). The resolver rewrites a typed "toast" to
    ///   "1 slice toasted white bread" (`MealResolutionService.canonicalizedToast`), so the phrase must
    ///   answer the row the word does; without it FNDDS's bare "Bread, white, toasted" led the phrase.
    /// - chicken: "Chicken breast, roasted" (FDC 331960), the review's own named answer.
    /// - tea: "Beverages, tea, black, brewed, prepared with tap water" (SR Legacy, FDC 173227).
    /// - spaghetti: "Pasta (macaroni, spaghetti), enriched, cooked" (Canadian Nutrient File 4464).
    /// - cereal: "Cereal, ready-to-eat, NFS" (FNDDS, FDC 2708445), not the cooked-cereal row.
    /// - fries: "Potato, french fries, NFS" (FNDDS, FDC 2709456).
    /// - pizza: "Pizza, cheese, from restaurant or fast food, NS as to type of crust" (FNDDS, FDC 2708614).
    /// - macaroni cheese (typed "macaroni and cheese", "mac and cheese"): "Macaroni or noodles with
    ///   cheese" (FNDDS, FDC 2708811); peanut butter jelly ("pb and j"): "Peanut butter and jelly
    ///   sandwich, NFS" (FNDDS, FDC 2707554). Dishes whose name joins two foods: with a default the
    ///   resolver reads the text as one dish instead of splitting it at "and" (review finding F3).
    /// - wine: "Alcoholic beverage, wine, table, all" (SR Legacy, FDC 173185), a drinking wine; the food
    ///   rows led with cooking wine (the owner, 2026-11-29).
    /// - gin: "Gin" (FNDDS, FDC 2710702; the owner, 2026-11-30). The other spirits lead with their
    ///   plain row by the ordinary order; "gin" could not, because it is also how "ginger" starts on
    ///   989 base rows, so the word read as unfinished and the list stayed ginger first with the plain
    ///   row 17th. A default is finished by definition. The cost, which the owner accepted: ginger no
    ///   longer shows at "gin"; it does from "ging".
    /// - soda: "Beverages, carbonated, cola, regular" (SR Legacy, FDC 174852), a cola (the owner,
    ///   2026-11-29). No reference row both is a cola and says "soda", so this entry names the word
    ///   the row uses (`saidAs`), the catalog fetches the row by id (``reachedByID(for:)``) and the
    ///   scorer scores it for that word; the other soda rows follow it.
    /// - the drinks no row is named for (bourbon, champagne, port, sherry, …): ``drinkNames``.
    static let namedDefaults: [NamedDefault] = [
        NamedDefault(word: "rice", targetID: "00000000-0000-5000-8000-000000168878"),
        NamedDefault(word: "toast", targetID: "00000000-0000-5000-8000-000000174925"),
        NamedDefault(word: "white toast", targetID: "00000000-0000-5000-8000-000000174925"),
        NamedDefault(word: "toasted white bread", targetID: "00000000-0000-5000-8000-000000174925"),
        NamedDefault(word: "chicken", targetID: "00000000-0000-5000-8001-000000331960"),
        NamedDefault(word: "tea", targetID: "00000000-0000-5000-8000-000000173227"),
        NamedDefault(word: "spaghetti", targetID: "00000000-0000-5000-8002-000000004464"),
        NamedDefault(word: "cereal", targetID: "00000000-0000-5000-8000-000002708445"),
        NamedDefault(word: "fries", targetID: "00000000-0000-5000-8000-000002709456"),
        NamedDefault(word: "pizza", targetID: "00000000-0000-5000-8000-000002708614"),
        NamedDefault(word: "cheese pizza", targetID: "00000000-0000-5000-8000-000002708614"),
        NamedDefault(word: "wine", targetID: "00000000-0000-5000-8000-000000173185"),
        NamedDefault(word: "gin", targetID: "00000000-0000-5000-8000-000002710702"),
        NamedDefault(word: "soda", targetID: "00000000-0000-5000-8000-000000174852", saidAs: "cola"),
        NamedDefault(word: "macaroni cheese", targetID: "00000000-0000-5000-8000-000002708811"),
        NamedDefault(word: "peanut butter jelly", targetID: "00000000-0000-5000-8000-000002707554")
    ] + drinkNames

    /// "Whiskey" (FNDDS, FDC 2710700).
    static let whiskeyID = "00000000-0000-5000-8000-000002710700"
    /// "Wine, sparkling" (FNDDS, FDC 2710687).
    static let sparklingWineID = "00000000-0000-5000-8000-000002710687"
    /// "Wine, dessert, sweet" (FNDDS, FDC 2710692): USDA's sweet fortified wine, 15.3 g alcohol and
    /// 13.69 g carbohydrate per 100 g.
    static let sweetDessertWineID = "00000000-0000-5000-8000-000002710692"
    /// "Alcoholic beverage, wine, dessert, dry" (SR Legacy, FDC 175112): USDA's dry fortified wine,
    /// 15.3 g alcohol and 11.67 g carbohydrate per 100 g.
    static let dryDessertWineID = "00000000-0000-5000-8000-000000175112"

    /// "Brandy" (FNDDS, FDC 2710699).
    static let brandyID = "00000000-0000-5000-8000-000002710699"
    /// "Liqueur" (FNDDS, FDC 2710623).
    static let liqueurID = "00000000-0000-5000-8000-000002710623"
    /// "Liqueur, cream" (FNDDS, FDC 2710624).
    static let creamLiqueurID = "00000000-0000-5000-8000-000002710624"
    /// "Liqueur, coffee flavored" (FNDDS, FDC 2710625).
    static let coffeeLiqueurID = "00000000-0000-5000-8000-000002710625"

    /// Drinks no catalog row is named for, each answered by the USDA row that covers it (the owner,
    /// 2026-11-30). Before, a recipe's "bourbon" bound "Bourbon, Cookie", "champagne" a Champagne
    /// mango, "port" a Port Salut cheese and "sherry" a sherry vinegar, which converts a cup, so
    /// "1/4 cup sherry" counted vinegar and no alcohol; "dry sherry", "dry vermouth" and "prosecco"
    /// bound nothing. No row of the base or of either layer says any of these words, so every entry
    /// names the word its row does say (`saidAs`), as "soda" does.
    ///
    /// The source is USDA's own list of the other names a survey row covers (FoodData Central,
    /// `food_attribute.csv`, attribute type 1001, in the archive `Scripts/food-catalog` pins):
    /// - "Whiskey" lists bourbon;
    /// - "Wine, sparkling" lists champagne and prosecco;
    /// - "Wine, dessert, sweet" lists port and sherry;
    /// - "Whiskey" also lists rye, which is entered as "rye whiskey" because "rye" alone is the grain,
    ///   and "whisky" is the same drink spelled the Scottish and Canadian way;
    /// - "Brandy" lists cognac; "Liqueur" lists triple sec, amaretto and cointreau; "Liqueur, coffee
    ///   flavored" lists Kahlua; "Liqueur, cream" lists Bailey's Irish Cream. "bailey" is the word a
    ///   typed "Bailey's" and "Baileys" both read as. Before, "cognac" bound chocolate truffles,
    ///   "amaretto" an almond butter, "irish cream" a coffee creamer and "whisky" a toddy mix.
    ///
    /// USDA names neither vermouth nor marsala. Both are fortified wines of the same strength (US 27
    /// CFR 4.21: sherry at least 17 % alcohol by volume, port 18 %, vermouth an aperitif wine of at
    /// least 15 % with added brandy; USDA's two dessert-wine rows work out near 19 %), so they are
    /// filed with port and sherry. One rule for all four: a name that says "dry" answers USDA's dry
    /// dessert wine, any other its sweet one. The two rows differ by 2 g of carbohydrate per 100 g.
    static let drinkNames: [NamedDefault] = [
        NamedDefault(word: "bourbon", targetID: whiskeyID, saidAs: "whiskey"),
        NamedDefault(word: "bourbon whiskey", targetID: whiskeyID, saidAs: "whiskey"),
        NamedDefault(word: "champagne", targetID: sparklingWineID, saidAs: "sparkling"),
        NamedDefault(word: "prosecco", targetID: sparklingWineID, saidAs: "sparkling"),
        NamedDefault(word: "port", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "port wine", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "ruby port", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "tawny port", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "sherry", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "cream sherry", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "sweet sherry", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "vermouth", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "sweet vermouth", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "marsala", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "marsala wine", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "sweet marsala", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "sweet marsala wine", targetID: sweetDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "dry sherry", targetID: dryDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "dry vermouth", targetID: dryDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "dry marsala", targetID: dryDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "dry marsala wine", targetID: dryDessertWineID, saidAs: "dessert"),
        NamedDefault(word: "rye whiskey", targetID: whiskeyID, saidAs: "whiskey"),
        NamedDefault(word: "whisky", targetID: whiskeyID, saidAs: "whiskey"),
        NamedDefault(word: "cognac", targetID: brandyID, saidAs: "brandy"),
        NamedDefault(word: "triple sec", targetID: liqueurID, saidAs: "liqueur"),
        NamedDefault(word: "amaretto", targetID: liqueurID, saidAs: "liqueur"),
        NamedDefault(word: "cointreau", targetID: liqueurID, saidAs: "liqueur"),
        NamedDefault(word: "kahlua", targetID: coffeeLiqueurID, saidAs: "liqueur"),
        NamedDefault(word: "irish cream", targetID: creamLiqueurID, saidAs: "liqueur"),
        NamedDefault(word: "bailey", targetID: creamLiqueurID, saidAs: "liqueur"),
        NamedDefault(word: "bailey irish cream", targetID: creamLiqueurID, saidAs: "liqueur")
    ]

    /// The hand-picked row a query names whose own name never says the typed word, with the word it
    /// does say — "soda" names a cola row. `searchTokens` are `FoodItemSearch.searchTokens`. The gate
    /// cannot retrieve such a row, so `FoodCatalog` fetches it by id and `FoodItemSearch` scores it for
    /// `saidAs`: a real score for the row's own word, never one made up for the typed one, and under
    /// the confident floor for a name that only contains it.
    ///
    /// `recipeOrder` asks for the recipe surfaces (the recipe editor's ingredient search and the
    /// pasted-recipe reader, `FoodSearchRanking.ingredientIdentity`). Only `drinkNames` answer
    /// there: a recipe's "bourbon" is the drink, while its "soda" is as likely baking soda, so the
    /// other defaults stay out of a recipe as they always have.
    public static func reachedByID(for searchTokens: [String], recipeOrder: Bool = false) -> (id: UUID, saidAs: String)? {
        let table = recipeOrder ? drinkNames : namedDefaults
        guard !searchTokens.isEmpty, searchTokens.count <= maxQueryWords,
              let entry = table.first(where: { $0.saidAs != nil && $0.names(searchTokens) }),
              let saidAs = entry.saidAs, let id = UUID(uuidString: entry.targetID) else { return nil }
        return (id, saidAs)
    }

    /// Bare words a recipe means one plain variety by, where the recipe order's own keys cannot find
    /// that row (the owner's import of 2026-12-01). Among the rows that ARE the typed ingredient the
    /// recipe order ends on the score, which favours the shortest name: "flour" led with "Flour, 00",
    /// a row with no cup or spoon, so "2 tbsp flour" could not be weighed, "mozzarella" with
    /// "Cheese, mozzarella, nonfat", "milk" with sheep's milk, "sugar" with turbinado, "mayonnaise"
    /// with the tofu one, "sour cream" with the light one, "yogurt" with the low-fat one and "ricotta"
    /// with part skim. Each row's own name says the word, so the ordinary gate retrieves it; the list
    /// only ranks it first, on the recipe surfaces only (``recipeDefaultID(for:)``). The standard
    /// order does not read the list.
    ///
    /// Every target states its own cup or spoon (or an ounce, for mozzarella), so a recipe's usual
    /// amounts weigh on the row's own data. A target may be a generic-layer row: the recipe order's
    /// rule that base rows lead the layers (`FoodItemSearch.nonLayerLeadsLayer`) does not hold the
    /// listed row back.
    ///
    /// - flour: "Wheat flour, white, all-purpose, enriched, bleached" (SR Legacy, FDC 168894), USDA's
    ///   cup of 125 g (the owner, 2026-12-01: all-purpose). Its newer twin "Flour, wheat, all-purpose,
    ///   enriched, bleached" (FDC 789890) states only a 30 g reference amount, so a spoon of it
    ///   weighed by a typical size and was a row to check (2026-12-02).
    /// - mozzarella, mozzarella cheese: "Cheese, mozzarella, whole milk" (SR Legacy, FDC 170845).
    /// - the owner's plain defaults of 2026-12-02, each USDA's regular full-fat row:
    ///   - milk: "Milk, whole, 3.25% milkfat, with added vitamin D" (SR Legacy, FDC 171265), whole
    ///     cow's milk with its cup, tablespoon and fluid ounce;
    ///   - sugar: "Sugars, granulated" (SR Legacy, FDC 169655), white granulated sugar;
    ///   - mayonnaise: "Mayonnaise, regular" (FNDDS survey layer, FDC 2710204); SR Legacy's regular
    ///     row opens "Salad dressing", and "salad" is a carrier word the dish demotion sinks;
    ///   - sour cream: "Cream, sour, cultured" (SR Legacy, FDC 171257), the regular one (USDA names
    ///     the lighter ones "reduced fat" and "light");
    ///   - yogurt: "Yogurt, plain, whole milk" (SR Legacy, FDC 171284);
    ///   - ricotta, ricotta cheese: "Cheese, ricotta, whole milk" (SR Legacy, FDC 170851). USDA has a
    ///     second row by that name (FDC 746766) whose 0.2 cup disagrees with its own cup, so no cup of
    ///     it weighs; the typed list's one-row-per-name collapse keeps the listed row
    ///     (`TypeaheadDuplicateCollapse`).
    /// - the owner's picks of 2026-12-02 after an import that could not be saved:
    ///   - pasta: "Pasta, dry, enriched" (SR Legacy, FDC 169736): any box of dry pasta is close to it;
    ///   - american cheese: "Cheese, American" (FNDDS survey layer, FDC 2705764), a 21 g slice; the
    ///     base row "Cheese, American, restaurant" states no portion at all;
    ///   - swiss, swiss cheese: "Cheese, swiss" (SR Legacy, FDC 171251), its slice and cups; its newer
    ///     twin (FDC 746767) states two slices and no cup.
    /// - egg: "Eggs, Grade A, Large, egg whole" (FDC 748967), a hen's egg (the owner, 2026-12-02: "1 egg"
    ///   bound a duck's, the shortest name, at 70 g). It states its own egg of 50.3 g; SR Legacy's "Egg,
    ///   whole, raw, fresh" (FDC 171287) states sizes only, so one of it weighed the medium's 44 g. The
    ///   plural already led with this row.
    ///
    /// FROZEN ENGLISH MATCHING INPUTS; adding a word moves what a pasted or shared recipe binds for
    /// it, so each is the owner's call (`LocalizationBoundaryTests.frozenPlainFoodWords`).
    static let recipeDefaults: [NamedDefault] = [
        NamedDefault(word: "flour", targetID: "00000000-0000-5000-8000-000000168894"),
        NamedDefault(word: "mozzarella", targetID: "00000000-0000-5000-8000-000000170845"),
        NamedDefault(word: "mozzarella cheese", targetID: "00000000-0000-5000-8000-000000170845"),
        NamedDefault(word: "milk", targetID: "00000000-0000-5000-8000-000000171265"),
        NamedDefault(word: "sugar", targetID: "00000000-0000-5000-8000-000000169655"),
        NamedDefault(word: "mayonnaise", targetID: "00000000-0000-5000-8000-000002710204"),
        NamedDefault(word: "sour cream", targetID: "00000000-0000-5000-8000-000000171257"),
        NamedDefault(word: "yogurt", targetID: "00000000-0000-5000-8000-000000171284"),
        NamedDefault(word: "ricotta", targetID: "00000000-0000-5000-8000-000000170851"),
        NamedDefault(word: "ricotta cheese", targetID: "00000000-0000-5000-8000-000000170851"),
        NamedDefault(word: "pasta", targetID: "00000000-0000-5000-8000-000000169736"),
        NamedDefault(word: "american cheese", targetID: "00000000-0000-5000-8000-000002705764"),
        NamedDefault(word: "swiss", targetID: "00000000-0000-5000-8000-000000171251"),
        NamedDefault(word: "swiss cheese", targetID: "00000000-0000-5000-8000-000000171251"),
        NamedDefault(word: "egg", targetID: "00000000-0000-5000-8000-000000748967")
    ]

    /// The row ``recipeDefaults`` names for a query that is exactly one of its entries (a regular
    /// plural apart), or nil: "flour" and "flours", never "almond flour". `searchTokens` are
    /// `FoodItemSearch.searchTokens`.
    public static func recipeDefaultID(for searchTokens: [String]) -> UUID? {
        guard !searchTokens.isEmpty, searchTokens.count <= maxQueryWords else { return nil }
        return recipeDefaults.first { $0.names(searchTokens) }.flatMap { UUID(uuidString: $0.targetID) }
    }

    /// The most comma segments of a name the bare reading takes; a longer name is not bare.
    static let maxSegments = 8
    /// The most query words the key reads; a longer query is a description, not a food word.
    static let maxQueryWords = 6

    /// The query side of the key, prepared once per query.
    public struct Reading: Sendable {
        /// Per typed word, every whole-word spelling a name may say it by.
        private let wordForms: [Set<String>]
        /// The union of `wordForms`: the words a bare name may hold.
        private let allForms: Set<String>
        /// Every word of the typed text, stop words included: a name may hold them too, so a search
        /// string copied from a catalog name ("… prepared with equal volume water") reads as bare.
        private let typedWords: Set<String>
        /// The head-noun reading of the query (``FoodIngredientIdentity``).
        private let head: FoodIngredientIdentity.QueryHead
        /// Whether the query asks for an assembled dish by name, which lifts the dish cap.
        private let wantsDish: Bool
        /// The hand-picked row for this query, when it is exactly one listed word or phrase.
        private let namedID: UUID?
        /// Whether a typed word is the state-named one ("toast").
        private let saysStateNamedWord: Bool
        /// Whether the query typed the other food's first word ("french"), so that food is wanted.
        private let wantsOtherFood: Bool
        /// The closed compounds that are the typed head's food ("hamburger" for "burger").
        private let headCompounds: Set<String>
        /// The analog words the query did not type (``FoodPlainness/analogWords``).
        private let untypedAnalogWords: Set<String>

        /// Prepares `searchTokens` (`FoodItemSearch.searchTokens`); nil when there is no finished head
        /// word to read (no token, more than `FoodPlainness/maxQueryWords`, or the typed text ends
        /// in one letter).
        public init?(searchTokens: [String], normalizedQuery: String) {
            guard !searchTokens.isEmpty, searchTokens.count <= FoodPlainness.maxQueryWords,
                  let head = FoodIngredientIdentity.QueryHead(searchTokens: searchTokens, normalizedQuery: normalizedQuery),
                  let last = searchTokens.last else { return nil }
            self.head = head
            let stateNamed = FoodPlainness.stateNamedFood
            let compounds = FoodIngredientIdentity.forms(of: last)
                .reduce(into: Set<String>()) { $0.formUnion(FoodPlainness.compoundSpellings[$1] ?? []) }
            headCompounds = compounds
            let perWord = searchTokens.map { token in
                let spoken = FoodIngredientIdentity.spokenForms(of: token)
                return token == last ? spoken.union(compounds) : spoken
            }
            let every = perWord.reduce(into: Set<String>()) { $0.formUnion($1) }
            wordForms = perWord
            allForms = every
            let typed = Set(normalizedQuery.split(separator: " ").map(String.init))
            typedWords = typed
            untypedAnalogWords = FoodPlainness.analogWords.subtracting(typed)
            wantsDish = PreparedDishHeuristic.queryWantsDish(normalizedQuery)
            saysStateNamedWord = searchTokens.contains { FoodIngredientIdentity.forms(of: $0).contains(stateNamed.word) }
            wantsOtherFood = stateNamed.otherFood.split(separator: " ").first.map { every.contains(String($0)) } ?? false
            namedID = FoodPlainness.namedDefaults.first { $0.names(searchTokens) }.flatMap { UUID(uuidString: $0.targetID) }
        }

        /// Whether the query is exactly one hand-picked entry, which is finished by definition.
        public var namesDefault: Bool { namedID != nil }

        /// Whether the last typed word is finished for this ranked set — at least one row in
        /// ``FoodIngredientIdentity/completenessDivisor`` says it whole — or the query names a
        /// hand-picked default. While it is not, the key is off and the list is the one it was.
        public func isFinishedWord(in nameTokenSets: [Set<String>]) -> Bool {
            namesDefault || head.sharesHead(nameTokenSets)
        }

        /// `foodItem`'s level for this query — see ``FoodPlainness`` for each. `nameTokens` and
        /// `normalizedName` are the row's `FoodItemSearch.normalized` name, as the search index holds them.
        public func level(of foodItem: FoodItem, nameTokens: Set<String>, normalizedName: String) -> Int {
            if let namedID, foodItem.id == namedID { return FoodPlainness.namedDefault }
            let toastedBread = saysStateNamedWord && isStateNamedFood(nameTokens, normalizedName)
            guard saysEveryWord(nameTokens, toastedBread: toastedBread) else { return 0 }
            guard FoodIngredientIdentity.followsReferenceNaming(of: foodItem),
                  !isOtherFood(normalizedName) else { return FoodPlainness.saysWords }
            let bare = bareLevel(of: foodItem.name, nameTokens: nameTokens, normalizedName: normalizedName, toastedBread: toastedBread)
            guard bare == 0 else { return bare }
            guard !isUnnamedProduct(foodItem.name, normalizedName) else { return 0 }
            guard toastedBread || isTheFood(foodItem), nameTokens.isDisjoint(with: untypedAnalogWords) else {
                return FoodPlainness.saysWords
            }
            return !wantsDish && FoodPlainness.isDish(foodItem) ? FoodPlainness.dishOfFood : FoodPlainness.food
        }

        /// Whether a base row at `level` answers the typed dish, so the generic layers only fill in below
        /// it: it is the food (``FoodPlainness/dishOfFood`` and up), or it says every typed word and one of
        /// its later segments is the food ("Fast foods, taco with chicken" for "chicken taco"). A row that
        /// only says the words does not: a "Burrito bowl, chicken" is a bowl, and a chain's product (level
        /// 0) is not the plain dish. R2: at most `FoodPlainness/maxSegments` segments.
        func isAnswered(by foodItem: FoodItem, level: Int) -> Bool {
            guard level < FoodPlainness.dishOfFood else { return true }
            guard level == FoodPlainness.saysWords, FoodIngredientIdentity.followsReferenceNaming(of: foodItem) else { return false }
            let segments = foodItem.name.split(separator: ",", maxSplits: FoodPlainness.maxSegments, omittingEmptySubsequences: true)
            return segments.contains { segment in
                let words = FoodItemSearch.normalized(String(segment)).split(separator: " ").map(String.init)
                guard let noun = FoodIngredientIdentity.phraseCore(words).last else { return false }
                return !FoodIngredientIdentity.forms(of: noun).isDisjoint(with: head.forms)
            }
        }

        /// Whether the generic layers' rows that are the typed food lead this search: the query names a
        /// food with its kind (two or more words: one typed word keeps the base's order, where a layer's
        /// "Rum and diet cola" must not lead "cola") and no base row is that food
        /// (``isAnswered(by:level:)``). `levels` and `items` are parallel. R2: one bounded pass.
        func layersAnswer(_ levels: [Int], of items: [FoodItem]) -> Bool {
            guard wordForms.count > 1 else { return false }
            return !zip(levels, items).contains { level, item in
                item.dataType != .supplementalReference && isAnswered(by: item, level: level)
            }
        }

        /// Whether a name says every typed word whole; the state-named word may be said by its food
        /// and state ("Bread, rye, toasted" says "toast").
        private func saysEveryWord(_ nameTokens: Set<String>, toastedBread: Bool) -> Bool {
            let stateWord = FoodPlainness.stateNamedFood.word
            return wordForms.allSatisfy { forms in
                !forms.isDisjoint(with: nameTokens) || (toastedBread && forms.contains(stateWord))
            }
        }

        /// Whether a name opens with the state-named food and says its state: "Bread, white, toasted".
        private func isStateNamedFood(_ nameTokens: Set<String>, _ normalizedName: String) -> Bool {
            let stateNamed = FoodPlainness.stateNamedFood
            return nameTokens.contains(stateNamed.state) && normalizedName.hasPrefix(stateNamed.food + " ")
        }

        /// Whether a name is the state-named word's other food ("French toast") when it was not typed.
        private func isOtherFood(_ normalizedName: String) -> Bool {
            saysStateNamedWord && !wantsOtherFood && normalizedName.contains(FoodPlainness.stateNamedFood.otherFood)
        }

        /// Whether the row is the typed food by its head noun, a closed compound of it included.
        private func isTheFood(_ foodItem: FoodItem) -> Bool {
            if head.isNamed(by: foodItem) { return true }
            guard !headCompounds.isEmpty else { return false }
            return !FoodIngredientIdentity.heads(ofName: foodItem.name, referenceNaming: true).isDisjoint(with: headCompounds)
        }

        /// The bare level of a reference name, or 0: every word of it is a typed word, "NFS", a
        /// default-state word, part of an "NS as to …" clause or a leading group label. Most names are refused on
        /// their token set alone; only one with an "NS as to" clause or a group label is read segment
        /// by segment.
        private func bareLevel(of name: String, nameTokens: Set<String>, normalizedName: String, toastedBread: Bool) -> Int {
            let extras = nameTokens.subtracting(allForms).subtracting(typedWords)
            if extras.isSubset(of: FoodPlainness.bareMarkWords) {
                return FoodPlainness.bareLevel(saidFood: true, plain: !extras.isDisjoint(with: FoodPlainness.plainStateWords),
                                              cooked: extras.contains(FoodPlainness.cookedWord), clause: false)
            }
            guard toastedBread || nameTokens.contains(FoodPlainness.unspecifiedClauseWords[0])
                    || FoodPlainness.groupLabels.contains(where: { normalizedName.hasPrefix($0 + " ") }) else { return 0 }
            return segmentedBareLevel(of: name, toastedBread: toastedBread)
        }

        /// `bareLevel(of:nameTokens:normalizedName:toastedBread:)` read segment by segment. R2: at
        /// most `FoodPlainness/maxSegments` segments, each walked once.
        private func segmentedBareLevel(of name: String, toastedBread: Bool) -> Int {
            let segments = name.split(separator: ",", maxSplits: FoodPlainness.maxSegments, omittingEmptySubsequences: true)
            guard segments.count <= FoodPlainness.maxSegments else { return 0 }
            let stateNamed = FoodPlainness.stateNamedFood
            var saidFood = false, plain = false, cooked = false, clause = false
            for (offset, segment) in segments.enumerated() {
                let words = FoodItemSearch.normalized(String(segment)).split(separator: " ").map(String.init)
                if words.starts(with: FoodPlainness.unspecifiedClauseWords) {
                    clause = true
                    continue
                }
                if offset == 0, segments.count > 1, isGroupLabel(words) { continue }
                for word in words {
                    if allForms.contains(word) || (toastedBread && (word == stateNamed.food || word == stateNamed.state)) {
                        saidFood = true
                    } else if FoodPlainness.plainStateWords.contains(word) {
                        plain = true
                    } else if word == FoodPlainness.cookedWord {
                        cooked = true
                    } else if word != FoodPlainness.unspecifiedWord, !typedWords.contains(word),
                              !FoodPlainness.joinerWords.contains(word) {
                        return 0
                    }
                }
            }
            return FoodPlainness.bareLevel(saidFood: saidFood, plain: plain, cooked: cooked, clause: clause)
        }

        /// Whether a reference row is a named product whose name the query did not type: a restaurant
        /// chain's, or one carrying a brand USDA writes in capitals.
        private func isUnnamedProduct(_ rawName: String, _ normalizedName: String) -> Bool {
            if FoodPlainness.isChainProduct(rawName: rawName, normalizedName: normalizedName) { return true }
            return FoodPlainness.brandCapitals(in: rawName).contains { !allForms.contains($0.lowercased()) }
        }

        /// Whether a first segment only labels a group (`FoodPlainness/groupLabels`) and none of its
        /// words was typed.
        private func isGroupLabel(_ words: [String]) -> Bool {
            FoodPlainness.groupLabels.contains(words.joined(separator: " ")) && !words.contains(where: allForms.contains)
        }
    }

    /// Whether USDA files a reference row as an assembled dish: a carrier or prepared-food name
    /// (``PreparedDishHeuristic/isPreparedDish(_:)``) or one of `dishCategoryPhrases`.
    public static func isDish(_ foodItem: FoodItem) -> Bool {
        if PreparedDishHeuristic.isPreparedDish(foodItem) { return true }
        let category = FoodItemSearch.normalized(foodItem.category)
        return dishCategoryPhrases.contains(where: category.contains)
    }

    /// Words that make a row a stand-in for the food, not the food: USDA's "Meatballs, meatless",
    /// "Bacon, meatless", "Cheese, imitation". Such a row is not the typed food unless the word was
    /// typed; "spaghetti and meatballs" auto-logged meatless meatballs because it was the only generic
    /// meatballs row a search led with.
    static let analogWords: Set<String> = ["meatless", "imitation", "substitute", "substitutes", "vegetarian", "vegan", "veggie"]

    /// Words that only join the typed words of a dish: "Biscuit with gravy" is "biscuits and gravy".
    static let joinerWords: Set<String> = ["and", "with", "or"]

    /// The words a bare name may hold beside the typed ones.
    static let bareMarkWords: Set<String> = plainStateWords.union([unspecifiedWord, cookedWord]).union(joinerWords)

    /// The bare level for what a name said beside the typed words, or 0 when it never said the food.
    static func bareLevel(saidFood: Bool, plain: Bool, cooked: Bool, clause: Bool) -> Int {
        guard saidFood else { return 0 }
        if clause { return unspecifiedClause }
        if cooked { return cookedState }
        return plain ? plainState : unspecified
    }

    /// Whether a reference name is a restaurant chain's product in FNDDS's spelling, which puts the
    /// chain in parentheses — "Cheeseburger (Burger King)", "Big Mac (McDonalds)". Only a name with a
    /// parenthesis is held against the chain lexicon; SR Legacy's chain rows write the chain in
    /// capitals and are read by `brandCapitals(in:)`.
    static func isChainProduct(rawName: String, normalizedName: String) -> Bool {
        rawName.contains("(") && !FoodBrandLexicon.namedChains(in: normalizedName).isEmpty
    }

    /// Capitalized words that are not brands: USDA's own marks and three abbreviations.
    static let plainCapitals: Set<String> = ["NFS", "USDA", "DHA", "ARA", "BBQ", "USA"]
    /// The fewest capital letters in a row that read as a brand ("KFC", "SILK").
    static let minBrandCapitals = 3
    /// The most characters of a name the capital scan reads.
    static let maxScannedCharacters = 400

    /// The brand words of a reference name: USDA writes a brand in capitals ("UNCLE BENS", "PAPA
    /// JOHN'S", "McDONALD'S" → "DONALD"), so every run of `minBrandCapitals` or more ASCII capitals
    /// outside `plainCapitals` is one. R2: one pass over at most `maxScannedCharacters` bytes.
    static func brandCapitals(in name: String) -> [String] {
        var runs: [String] = []
        var run: [UInt8] = []
        for byte in name.utf8.prefix(maxScannedCharacters) {
            if byte >= 0x41, byte <= 0x5A {
                run.append(byte)
                continue
            }
            appendBrandRun(run, to: &runs)
            run.removeAll(keepingCapacity: true)
        }
        appendBrandRun(run, to: &runs)
        return runs
    }

    /// Appends `run` to `runs` when it is long enough and not one of `plainCapitals`.
    private static func appendBrandRun(_ run: [UInt8], to runs: inout [String]) {
        guard run.count >= minBrandCapitals else { return }
        let word = String(decoding: run, as: UTF8.self)
        if !plainCapitals.contains(word) { runs.append(word) }
    }

    /// Whether `foodItem` is the plain food for a typed item (`itemName`, amounts and all): the
    /// hand-picked default or a bare row (``bareFloor``). The resolver's question — may this bind stand
    /// without a model and without the confident score? "Milk, whole" scores 120 for "whole milk" and
    /// is exactly what was typed. False for an item that names a restaurant chain, where the key is off.
    public static func isPlainAnswer(_ foodItem: FoodItem, for itemName: String) -> Bool {
        let normalizedItem = FoodItemSearch.normalized(itemName)
        guard !FoodBrandLexicon.queryContainsBrandToken(normalizedItem),
              let reading = Reading(searchTokens: FoodItemSearch.searchTokens(in: itemName), normalizedQuery: normalizedItem) else {
            return false
        }
        let name = FoodItemSearch.normalized(foodItem.name)
        let tokens = Set(name.split(separator: " ").map(String.init))
        return reading.level(of: foodItem, nameTokens: tokens, normalizedName: name) >= bareFloor
    }

    /// Whether `foodItem` is the typed food `itemName` or a variety of it (level ``food`` and up:
    /// "Eggs, Grade A, Large, egg whole" for "eggs", "Bagels, egg" for "bagels"), as opposed to a
    /// row that only says the word ("Root Beers Barrels" candy for "beers"). False for a brand query.
    public static func isTheFood(_ foodItem: FoodItem, for itemName: String) -> Bool {
        let normalizedItem = FoodItemSearch.normalized(itemName)
        guard !FoodBrandLexicon.queryContainsBrandToken(normalizedItem),
              let reading = Reading(searchTokens: FoodItemSearch.searchTokens(in: itemName), normalizedQuery: normalizedItem) else {
            return false
        }
        let name = FoodItemSearch.normalized(foodItem.name)
        let tokens = Set(name.split(separator: " ").map(String.init))
        return reading.level(of: foodItem, nameTokens: tokens, normalizedName: name) >= food
    }

    /// Whether a list led by `foodItem` has reached the typed food `itemName`: it is the food or a variety
    /// of it (``isTheFood(_:for:)``), and a generic layer's row (`.supplementalReference`) only when it is
    /// the plain food (``isPlainAnswer(_:for:)``). The layers fill in where the base has no answer, so a
    /// layer's variety — "Tacos, barbacoa" for "tacos" — leads only for want of a better row
    /// (``rank(level:dataType:layersAnswer:)`` says the same of the order).
    public static func reachesTheFood(_ foodItem: FoodItem, for itemName: String) -> Bool {
        foodItem.dataType == .supplementalReference
            ? isPlainAnswer(foodItem, for: itemName) : isTheFood(foodItem, for: itemName)
    }

    /// Whether `name` says every word of the typed food `item` whole, a closed compound counting as
    /// its word (`compoundSpellings`: a "Cheeseburger" says "burger"). What ``OnePickPerItem`` asks
    /// to tell two versions of one typed food from two different foods. Stop words in `item` ("a big
    /// mac") are not asked for. False for an item with no searchable word.
    /// R2: bounded by the item's words × the name's.
    public static func saysItem(_ name: String, item: String) -> Bool {
        let words = FoodItemSearch.searchTokens(in: item)
        guard !words.isEmpty else { return false }
        let nameTokens = Set(FoodItemSearch.normalized(name).split(separator: " ").map(String.init))
        return words.allSatisfy { word in
            if FoodItemSearch.nameStatesQueryAsWords(name, query: word, stripsStopwords: false) { return true }
            return FoodItemSearch.matchVariants(for: word).contains { !(compoundSpellings[$0] ?? []).isDisjoint(with: nameTokens) }
        }
    }

    /// A row's level once its score is known: for a query of two or more words, a row that is the food
    /// (``food``) and matches as a confident phrase (`score` at or above `confidentScore`) ranks with
    /// the NS-clause rows, the weakest of the bare ones, where the base leads the layers. "Broccoli,
    /// cooked, boiled, drained, with salt" (867 for "broccoli cooked") is the row named as typed, and
    /// FNDDS's "Broccoli, NS as to form, cooked" (119) must not displace it: the dish templates bind
    /// such strings, and a weaker row in front turned a confident bind into a reviewed one. One typed
    /// word never qualifies — every "Bacon, …" row is a confident prefix match for "bacon".
    public static func settled(level: Int, score: Int, wordCount: Int, confidentScore: Int) -> Int {
        level == food && wordCount > 1 && score >= confidentScore ? unspecifiedClause : level
    }

    /// `levels` with the dish cap lifted when the typed food is itself a dish: if a bare row of `items`
    /// is filed as a dish ("Chili, NFS" under FNDDS's meat mixed dishes), every ``dishOfFood`` row is
    /// the food. Without it "chili" ranked chili peppers above "Chili with chicken". `levels` and
    /// `items` are parallel. R2: two bounded passes.
    public static func liftingDishCap(_ levels: [Int], of items: [FoodItem]) -> [Int] {
        guard zip(levels, items).contains(where: { $0.0 >= bareFloor && isDish($0.1) }) else { return levels }
        return levels.map { $0 == dishOfFood ? food : $0 }
    }

    /// The comparator's key for a row at `level`: every bare row first, whatever its dataset; then the
    /// base catalog's rows by level; then the generic layers' rows (`.supplementalReference`) by level.
    /// The layers' rows that are not bare stay beneath every base row, as they were before this key:
    /// they fill in where the base has no answer and never reorder the answers it gives.
    ///
    /// `layersAnswer` says the base has none for this query (``Reading/layersAnswer(_:of:)``): then a
    /// layer row that is the food ranks where a base one would, above the base rows that only say its
    /// words. "Chicken burrito" led with "Burrito bowl, chicken" and a TACO BELL burrito while the
    /// survey layer's "Burrito, chicken, cheese" waited below both (2026-12-14). Off by default.
    public static func rank(level: Int, dataType: FoodDataType, layersAnswer: Bool = false) -> Int {
        if level >= bareFloor { return 2 * bareFloor + level }
        guard dataType == .supplementalReference else { return bareFloor + level }
        return layersAnswer && level >= food ? bareFloor + level : level
    }
}
