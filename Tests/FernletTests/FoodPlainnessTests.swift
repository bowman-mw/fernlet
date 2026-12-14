// FoodPlainnessTests.swift
// FernletTests
//
// Food search review 2026-11-29, finding F1 (Docs/Handoff/Food-Search-Review-2026-11-29.md): the
// standard search order puts the plain food first for a typed food word. Three kinds of statement:
// the RULES (`FoodPlainness`'s levels, on the catalog's own names), the COMPARATOR on small in-memory
// catalogs (where the key sits, and where it is off), and the SHIPPED catalog's answers for the
// review's own table — the typed list and the row an automatic log binds, which must agree.

import Foundation
import Testing
@testable import FernletDomainModel
import FoodCatalog

@Suite
struct FoodPlainnessTests {

    private static func food(
        _ name: String, _ dataType: FoodDataType = .srLegacy, category: String = "Test", id: UUID = UUID()
    ) -> FoodItem {
        FoodItem(id: id, name: name, servingSize: 100, servingUnit: "g",
                 macros: Macros(protein: 1, carbs: 2, fat: 3), micronutrients: Micronutrients(),
                 category: category, source: .usda, dataType: dataType, tags: [])
    }

    private static func level(
        _ name: String, for query: String, _ dataType: FoodDataType = .srLegacy, category: String = "Test"
    ) throws -> Int {
        let tokens = FoodItemSearch.searchTokens(in: query)
        let reading = try #require(FoodPlainness.Reading(searchTokens: tokens, normalizedQuery: FoodItemSearch.normalized(query)))
        let normalized = FoodItemSearch.normalized(name)
        return reading.level(
            of: food(name, dataType, category: category),
            nameTokens: Set(normalized.split(separator: " ").map(String.init)), normalizedName: normalized
        )
    }

    private static func names(_ query: String, in foods: [FoodItem], ranking: FoodSearchRanking = .standard) -> [String] {
        FoodItemSearch.results(for: query, in: foods, limit: 20, ranking: ranking).map(\.name)
    }

    // MARK: - The levels

    /// A name that is only the typed words, with USDA's "NFS" or a group label, is the unspecified
    /// row; a default-state word, "cooked" and an "NS as to …" clause are each one level below.
    @Test func aBareRowIsOnlyTheTypedWords() throws {
        #expect(try Self.level("Milk, NFS", for: "milk") == FoodPlainness.unspecified)
        #expect(try Self.level("Beer", for: "beer") == FoodPlainness.unspecified)
        #expect(try Self.level("Fish, salmon, NFS", for: "salmon") == FoodPlainness.unspecified)
        #expect(try Self.level("Nuts, almonds", for: "almonds") == FoodPlainness.unspecified)
        #expect(try Self.level("Milk, whole", for: "whole milk") == FoodPlainness.unspecified,
                "a typed kind is one of the typed words")
        #expect(try Self.level("Apple, raw", for: "apple") == FoodPlainness.plainState)
        #expect(try Self.level("Bananas, raw", for: "banana") == FoodPlainness.plainState)
        #expect(try Self.level("Milk, whole", for: "milk") == FoodPlainness.plainState)
        #expect(try Self.level("Egg, whole, raw, fresh", for: "egg") == FoodPlainness.plainState)
        #expect(try Self.level("Rice, cooked, NFS", for: "1 cup rice") == FoodPlainness.cookedState)
        #expect(try Self.level("Quinoa, cooked", for: "quinoa") == FoodPlainness.cookedState)
        #expect(try Self.level("Bacon, NS as to type of meat", for: "bacon") == FoodPlainness.unspecifiedClause)
        #expect(try Self.level("Bacon, NS as to type of meat, cooked", for: "bacon") == FoodPlainness.unspecifiedClause)
        #expect(try Self.level("Quinoa, NS as to fat", for: "quinoa", .supplementalReference) == FoodPlainness.unspecifiedClause,
                "FNDDS fills an open clause with an average: this row carries added fat")
        #expect(try Self.level("Egg, whole, cooked, NS as to cooking method", for: "egg") == FoodPlainness.unspecifiedClause)
        #expect(FoodPlainness.bareFloor == FoodPlainness.unspecifiedClause)
    }

    /// A variety, a group that is not a label, or a clause that only mentions the word is not bare.
    @Test func aVarietyIsNotBare() throws {
        #expect(try Self.level("Milk, sheep, fluid", for: "milk") == FoodPlainness.food)
        #expect(try Self.level("Coffee, NS as to brewed or instant, decaffeinated", for: "coffee") == FoodPlainness.food)
        #expect(try Self.level("Egg, turkey, whole, fresh, raw", for: "turkey") < FoodPlainness.bareFloor,
                "a turkey's egg is not turkey: `egg` is no group label")
        #expect(try Self.level("Cheese, cream", for: "cream") < FoodPlainness.bareFloor, "cream cheese is not cream")
        #expect(try Self.level("Bacon, NS as to type of meat", for: "meat") < FoodPlainness.bareFloor,
                "a word said only inside the unspecified clause names nothing")
    }

    /// The row is the food by its head noun; a dish of it, by USDA's own filing, sits one level down
    /// unless the query asks for a dish by name.
    @Test func aDishOfTheFoodIsBelowTheFood() throws {
        #expect(try Self.level("Rice, white, long-grain, regular, enriched, cooked", for: "rice") == FoodPlainness.food)
        #expect(try Self.level("Rice, fried, with beef", for: "rice", .survey,
                               category: "Survey (FNDDS) - Fried rice and lo/chow mein") == FoodPlainness.dishOfFood)
        #expect(try Self.level("Spaghetti with meat sauce, frozen entree", for: "spaghetti",
                               category: "Meals, Entrees, and Side Dishes") == FoodPlainness.dishOfFood)
        #expect(try Self.level("Pizza with pepperoni, from frozen, thin crust", for: "pepperoni pizza", .survey,
                               category: "Survey (FNDDS) - Pizza") == FoodPlainness.food,
                "a query whose head is a dish word wants the dish")
        #expect(try Self.level("Beef curry with rice", for: "rice", .survey,
                               category: "Survey (FNDDS) - Meat mixed dishes") == FoodPlainness.saysWords)
        #expect(try Self.level("Milk and cereal bar", for: "milk") == FoodPlainness.saysWords)
        #expect(try Self.level("Water convolvulus,raw", for: "water") == FoodPlainness.saysWords)
        #expect(try Self.level("Spaghetti squash, cooked", for: "spaghetti") == FoodPlainness.saysWords)
    }

    /// A typed word found only inside a longer one is level 0: the review's look-alikes.
    @Test func aWordInsideALongerWordSaysNothing() throws {
        #expect(try Self.level("Beerwurst, pork and beef", for: "beer") == 0)
        #expect(try Self.level("Hamburger, NFS", for: "ham") == 0)
        #expect(try Self.level("APPLEBEE'S, chili", for: "apple") == 0)
        #expect(try Self.level("Mozzarella sticks, breaded, baked, or fried", for: "bread") == 0)
        #expect(try Self.level("Cheeseburger slider", for: "cheese") == 0)
        #expect(try Self.level("Salmonberries, raw (Alaska Native)", for: "salmon") == 0)
        #expect(try Self.level("Apples, raw, with skin", for: "apple") == FoodPlainness.food, "a regular plural is the word")
    }

    /// A reference row that carries a brand the query did not type is a product, not the plain food.
    @Test func aNamedProductIsNotThePlainFood() throws {
        #expect(try Self.level("Rice, brown, parboiled, cooked, UNCLE BENS", for: "brown rice") == 0)
        #expect(try Self.level("PAPA JOHN'S 14\" Pepperoni Pizza, Original Crust", for: "pepperoni pizza") == 0)
        #expect(try Self.level("McDONALD'S, Hamburger", for: "hamburger") == 0)
        #expect(try Self.level("Cheeseburger (Burger King)", for: "cheeseburger", .survey) == 0)
        #expect(try Self.level("Yogurt, Greek, 2% fat, apricot, CHOBANI", for: "chobani greek yogurt") == FoodPlainness.food,
                "a typed brand is not an unnamed one")
        #expect(try Self.level("Yogurt, Greek, plain, CHOBANI", for: "chobani greek yogurt") == FoodPlainness.plainState)
        #expect(FoodPlainness.brandCapitals(in: "Oatmeal, NFS").isEmpty)
        #expect(FoodPlainness.brandCapitals(in: "Apples, raw (Includes foods for USDA's Food Distribution Program)").isEmpty)
        #expect(FoodPlainness.brandCapitals(in: "McDONALD'S, BIG MAC") == ["DONALD", "BIG", "MAC"])
        #expect(FoodPlainness.brandCapitals(in: "Infant formula, with DHA and ARA").isEmpty)
    }

    /// "toast" is USDA's toasted bread, and French toast is another food unless "french" was typed.
    @Test func toastIsToastedBread() throws {
        #expect(try Self.level("Bread, rye, toasted", for: "rye toast") == FoodPlainness.unspecified)
        #expect(try Self.level("Bread, whole-wheat, commercially prepared, toasted", for: "whole wheat toast") == FoodPlainness.food)
        #expect(try Self.level("French toast, NFS", for: "toast", .survey) == FoodPlainness.saysWords)
        #expect(try Self.level("French toast, NFS", for: "french toast", .survey) == FoodPlainness.unspecified)
        #expect(try Self.level("Bread, NS as to major flour, toasted", for: "toast", .supplementalReference) == FoodPlainness.unspecifiedClause)
        #expect(try Self.level("Crackers, melba toast, rye", for: "rye toast") == FoodPlainness.saysWords)
        #expect(try Self.level("Bread, rye", for: "toast") == 0, "untoasted bread is not toast")
    }

    /// A hamburger is a burger, so "burger" does not rank a chain's chicken strips above it.
    @Test func aHamburgerIsABurger() throws {
        #expect(try Self.level("Hamburger, NFS", for: "burger", .survey) == FoodPlainness.unspecified)
        #expect(try Self.level("Cheeseburger, from fast food, 1 large patty", for: "burger", .survey) == FoodPlainness.food)
        #expect(try Self.level("BURGER KING, Chicken Strips", for: "burger") == 0)
    }

    /// Every bare row leads; then the base's rows by level; then the layers' rows by level.
    @Test func layerRowsLeadOnlyWhenBare() {
        let bareLayer = FoodPlainness.rank(level: FoodPlainness.bareFloor, dataType: .supplementalReference)
        let baseFood = FoodPlainness.rank(level: FoodPlainness.food, dataType: .srLegacy)
        let baseNothing = FoodPlainness.rank(level: 0, dataType: .survey)
        let layerFood = FoodPlainness.rank(level: FoodPlainness.food, dataType: .supplementalReference)
        #expect(bareLayer > baseFood)
        #expect(baseFood > baseNothing)
        #expect(baseNothing > layerFood, "a layer row that is not bare never outranks a base row")
        #expect(FoodPlainness.rank(level: FoodPlainness.namedDefault, dataType: .srLegacy)
                > FoodPlainness.rank(level: FoodPlainness.unspecified, dataType: .supplementalReference))
    }

    // MARK: - The comparator

    /// The review's "milk": the bare row, the foods, the row that only says the word, the look-alike.
    @Test func thePlainFoodLeadsATypedWord() {
        let foods = [
            Self.food("Milk and cereal bar"), Self.food("Milk, sheep, fluid"), Self.food("Milkfish, raw"),
            Self.food("Milk, whole, 3.25% milkfat, with added vitamin D"),
            Self.food("Milk, NFS", .supplementalReference), Self.food("Milk, malted", .supplementalReference),
            Self.food("Milk Chocolate Bar", .branded)
        ]
        #expect(Self.names("milk", in: foods) == [
            "Milk, NFS", "Milk, sheep, fluid", "Milk, whole, 3.25% milkfat, with added vitamin D",
            "Milk and cereal bar", "Milkfish, raw", "Milk, malted", "Milk Chocolate Bar"
        ])
        #expect(Self.names("1 cup of milk", in: foods).first == "Milk, NFS", "a leading amount is not part of the food")
    }

    /// When the typed food is itself a dish — its bare row is filed as one — its dishes are the food:
    /// "chili" lists chili before chili peppers.
    @Test func aTypedDishKeepsItsDishes() {
        let mixed = "Survey (FNDDS) - Meat mixed dishes"
        let foods = [
            Self.food("Peppers, chili, green, canned"),
            Self.food("Chili with chicken", .survey, category: "Survey (FNDDS) - Poultry mixed dishes"),
            Self.food("Chili, NFS", .survey, category: mixed)
        ]
        #expect(Self.names("chili", in: foods) == ["Chili, NFS", "Chili with chicken", "Peppers, chili, green, canned"])
        let rice = [
            Self.food("Rice, fried, with beef", .survey, category: "Survey (FNDDS) - Fried rice and lo/chow mein"),
            Self.food("Rice, white, glutinous, unenriched, cooked"),
            Self.food("Rice, cooked, NFS", .supplementalReference, category: "Survey (FNDDS) - Rice")
        ]
        #expect(Self.names("rice", in: rice) == ["Rice, cooked, NFS", "Rice, white, glutinous, unenriched, cooked", "Rice, fried, with beef"])
    }

    /// A layer row that is the typed dish leads base rows that only say its words, and only when no base
    /// row is the dish.
    @Test func aLayerDishLeadsOnlyWhereTheBaseHasNone() {
        let layer = Self.food("Burrito, chicken, cheese", .supplementalReference, category: "Survey (FNDDS) - Burritos and tacos")
        let bowl = Self.food("Burrito bowl, chicken", .survey, category: "Survey (FNDDS) - Other Mexican mixed dishes")
        let chain = Self.food("TACO BELL, BURRITO SUPREME with chicken", category: "Fast Foods")
        #expect(Self.names("chicken burrito", in: [bowl, chain, layer]) == [layer, bowl, chain].map(\.name))
        let frozen = Self.food("Burrito, chicken and rice, frozen", category: "Meals, Entrees, and Side Dishes")
        #expect(Self.names("chicken burrito", in: [bowl, layer, frozen]) == [frozen, bowl, layer].map(\.name),
                "the base has the dish, so the layer fills in below")
        let fastFood = Self.food("Fast foods, burrito, with chicken", category: "Fast Foods")
        #expect(Self.names("chicken burrito", in: [bowl, layer, fastFood]).last == layer.name,
                "a later segment naming the dish is the dish too")
    }

    /// Survey dishes no longer lead SR Legacy foods at the same level: the score orders the two.
    @Test func surveyRowsRankWithSRLegacyRows() {
        let foods = [
            Self.food("Popcorn cake", .survey, category: "Survey (FNDDS) - Popcorn"),
            Self.food("Cake, angelfood, commercially prepared")
        ]
        #expect(Self.names("cake", in: foods) == ["Cake, angelfood, commercially prepared", "Popcorn cake"])
    }

    /// While the last word is still being typed the key is off and the order is the one before F1,
    /// survey tier included.
    @Test func anUnfinishedWordKeepsItsOrder() {
        var foods = [Self.food("Cheeseburger slider", .survey), Self.food("Cheese, blue")]
        foods += (1...5).map { Self.food("Cheesecake number \($0), plain") }
        #expect(Self.names("chee", in: foods).first == "Cheeseburger slider")
        #expect(Self.names("cheese", in: foods).first == "Cheese, blue")
    }

    /// A query that names a restaurant chain keeps the brand order, and the recipe order keeps its own
    /// keys: with or without a bare row in the list, both rank as they did.
    @Test func brandQueriesAndTheRecipeOrderAreUntouched() {
        let chain = [
            Self.food("McDONALD'S, french fries", .restaurant), Self.food("Potato, french fries, NFS", .supplementalReference),
            Self.food("French Fries", .branded)
        ]
        #expect(Self.names("mcdonalds fries", in: chain).first == "McDONALD'S, french fries")
        let milks = [
            Self.food("Milk and cereal bar"), Self.food("Milk, sheep, fluid"),
            Self.food("Milk, NFS", .supplementalReference)
        ]
        #expect(Self.names("milk", in: milks, ranking: .ingredientIdentity)
                == ["Milk, sheep, fluid", "Milk, NFS", "Milk and cereal bar"],
                "the recipe order: identity rows, the base before the layer, then the rest")
    }

    /// The key orders rows; it never changes a score, so every confidence gate keeps its meaning.
    @Test func theScoreIsUnchanged() {
        let foods = [Self.food("Beerwurst, beer salami, pork"), Self.food("Beer", .supplementalReference)]
        let scored = FoodItemSearch.scoredResults(for: "beer", in: FoodItemSearch.Index(foodItems: foods))
        #expect(scored.map(\.item.name) == ["Beer", "Beerwurst, beer salami, pork"])
        #expect(scored.map(\.score) == [1_810, 808], "exact name 1000 + prefix 500 + substring 250 + word 60; the look-alike's 808 as before")
    }

    // MARK: - The hand-picked defaults

    /// The rows the defaults name, in the shipped catalog.
    static let expectedDefaults: [String: String] = [
        "rice": "Rice, white, long-grain, regular, enriched, cooked",
        "toast": "Bread, white, commercially prepared, toasted",
        "white toast": "Bread, white, commercially prepared, toasted",
        "toasted white bread": "Bread, white, commercially prepared, toasted",
        "chicken": "Chicken breast, roasted",
        "tea": "Beverages, tea, black, brewed, prepared with tap water",
        "spaghetti": "Pasta (macaroni, spaghetti), enriched, cooked",
        "cereal": "Cereal, ready-to-eat, NFS",
        "fries": "Potato, french fries, NFS",
        "pizza": "Pizza, cheese, from restaurant or fast food, NS as to type of crust",
        "cheese pizza": "Pizza, cheese, from restaurant or fast food, NS as to type of crust",
        "wine": "Alcoholic beverage, wine, table, all",
        "gin": "Gin",
        "soda": "Beverages, carbonated, cola, regular",
        "macaroni cheese": "Macaroni or noodles with cheese",
        "peanut butter jelly": "Peanut butter and jelly sandwich, NFS",
        // The drinks no row is named for (`FoodPlainness.drinkNames`).
        "bourbon": "Whiskey",
        "bourbon whiskey": "Whiskey",
        "champagne": "Wine, sparkling",
        "prosecco": "Wine, sparkling",
        "port": "Wine, dessert, sweet",
        "port wine": "Wine, dessert, sweet",
        "ruby port": "Wine, dessert, sweet",
        "tawny port": "Wine, dessert, sweet",
        "sherry": "Wine, dessert, sweet",
        "cream sherry": "Wine, dessert, sweet",
        "sweet sherry": "Wine, dessert, sweet",
        "vermouth": "Wine, dessert, sweet",
        "sweet vermouth": "Wine, dessert, sweet",
        "marsala": "Wine, dessert, sweet",
        "marsala wine": "Wine, dessert, sweet",
        "sweet marsala": "Wine, dessert, sweet",
        "sweet marsala wine": "Wine, dessert, sweet",
        "dry sherry": "Alcoholic beverage, wine, dessert, dry",
        "dry vermouth": "Alcoholic beverage, wine, dessert, dry",
        "dry marsala": "Alcoholic beverage, wine, dessert, dry",
        "dry marsala wine": "Alcoholic beverage, wine, dessert, dry",
        "rye whiskey": "Whiskey",
        "whisky": "Whiskey",
        "cognac": "Brandy",
        "triple sec": "Liqueur",
        "amaretto": "Liqueur",
        "cointreau": "Liqueur",
        "kahlua": "Liqueur, coffee flavored",
        "irish cream": "Liqueur, cream",
        "bailey": "Liqueur, cream",
        "bailey irish cream": "Liqueur, cream"
    ]

    /// Each default is the row it claims, generic reference data, and a row its own word retrieves:
    /// the list only ranks a row the gate already admits.
    @Test func everyDefaultIsTheNamedRowInTheShippedCatalog() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        #expect(Set(FoodPlainness.namedDefaults.map(\.word)) == Set(Self.expectedDefaults.keys))
        for entry in FoodPlainness.namedDefaults {
            let id = try #require(UUID(uuidString: entry.targetID), "\(entry.targetID) is not a UUID")
            let row = try #require(catalog.item(id: id), "\(entry.word)'s row is missing from the shipped catalog")
            #expect(row.name == Self.expectedDefaults[entry.word])
            #expect(FoodIngredientIdentity.followsReferenceNaming(of: row), "\(row.name) must be generic reference data")
            let said = entry.saidAs ?? entry.word
            #expect(FoodItemSearch.nameCarriesQuery(row.name, query: said), "\(row.name) must say \"\(said)\"")
            #expect(entry.saidAs == nil || !FoodItemSearch.nameCarriesQuery(row.name, query: entry.word),
                    "\(entry.word) names a second word only when the row never says the first")
            #expect(FoodItemSearch.normalized(entry.word) == entry.word, "\(entry.word) is not in normalized form")
        }
    }

    // MARK: - The shipped catalog

    /// The review's F1 and F2 tables, and a few words measured beside them: what a person typed, and
    /// the plain food that must lead.
    static let plainAnswers: [(query: String, top: String)] = [
        ("apple", "Apple, raw"), ("egg", "Egg, whole, raw, fresh"), ("rice", "Rice, white, long-grain, regular, enriched, cooked"),
        ("1 cup rice", "Rice, white, long-grain, regular, enriched, cooked"), ("toast", "Bread, white, commercially prepared, toasted"),
        ("cheese", "Cheese, NFS"), ("chicken", "Chicken breast, roasted"), ("beef", "Beef, NFS"),
        ("potato", "Potato, NFS"), ("ham", "Ham"), ("milk", "Milk, NFS"), ("1 cup of milk", "Milk, NFS"),
        ("whole milk", "Milk, whole"), ("beer", "Beer"), ("bread", "Bread, NS as to major flour"),
        ("butter", "Butter, NFS"), ("coffee", "Coffee, NS as to type"), ("water", "Water, NFS"),
        ("tea", "Beverages, tea, black, brewed, prepared with tap water"),
        ("spaghetti", "Pasta (macaroni, spaghetti), enriched, cooked"), ("salmon", "Fish, salmon, NFS"),
        ("brown rice", "Rice, brown, cooked, NS as to fat"),
        ("pizza", "Pizza, cheese, from restaurant or fast food, NS as to type of crust"),
        ("fries", "Potato, french fries, NFS"), ("banana", "Bananas, raw"),
        ("bacon", "Bacon, NS as to type of meat, cooked"), ("beans", "Beans, NFS"),
        ("cereal", "Cereal, ready-to-eat, NFS"), ("hot dog", "Hot dog, NFS"), ("oatmeal", "Oatmeal, NFS"),
        ("burger", "Hamburger, NFS"), ("turkey", "Turkey, NFS"), ("yogurt", "Yogurt, NFS"),
        ("quinoa", "Quinoa, cooked"), ("greek yogurt", "Yogurt, Greek, NS as to type of milk, plain"),
        ("wine", "Alcoholic beverage, wine, table, all"), ("glass of wine", "Alcoholic beverage, wine, table, all"),
        ("soda", "Beverages, carbonated, cola, regular"),
        ("white toast", "Bread, white, commercially prepared, toasted"),
        ("toasted white bread", "Bread, white, commercially prepared, toasted")
    ]

    /// The typed list and the automatic bind lead with the same plain food, on the shipped catalog.
    @Test func theReviewsTypedWordsLeadWithThePlainFood() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        for answer in Self.plainAnswers {
            let typed = catalog.results(for: answer.query, limit: 6, context: .userTyped).first?.name
            let bound = catalog.scoredResults(for: answer.query, limit: 1).first?.item.name
            #expect(typed == answer.top, "typed \"\(answer.query)\" leads with \(typed ?? "nothing")")
            #expect(bound == answer.top, "an automatic bind for \"\(answer.query)\" picks \(bound ?? "nothing")")
        }
    }

    /// A typed dish the base does not hold is answered by the survey layer's row for it. A bowl is not
    /// a burrito and a chain's product is not the plain dish, so "chicken burrito" leads with USDA's
    /// chicken burritos. Where the base does hold the dish its rows still lead, and a plain word keeps
    /// the order it had.
    @Test func aTypedDishLeadsOverRowsThatOnlySayItsWords() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        func typed(_ query: String) -> [String] {
            catalog.results(for: query, limit: 6, context: .userTyped).map(\.name)
        }
        for query in ["chicken burrito", "chicken burritos", "burrito with chicken"] {
            let rows = typed(query)
            #expect(rows.first == "Burrito, chicken, cheese", "\(query): \(rows)")
            #expect(rows.prefix(4).allSatisfy { $0.hasPrefix("Burrito, chicken") }, "\(query): \(rows)")
        }
        #expect(typed("pork burrito").first == "Burrito, pork, cheese")
        #expect(typed("chicken burrito bowl").first?.hasPrefix("Burrito bowl, chicken") == true, "a typed bowl is still a bowl")
        #expect(typed("burrito bowl").first == "Burrito bowl, NFS")
        #expect(typed("beef burrito").first == "Burrito, beef, cheese", "the base's own row leads where it has one")
        #expect(typed("chicken taco").first == "Fast foods, taco with chicken, lettuce and cheese, soft", "USDA's fast-food taco is a taco")
        #expect(typed("cola").first == "Beverages, carbonated, cola, regular", "one typed word keeps its order")
    }

    /// The resolver's toast rewrite ("1 slice toasted white bread") pools the row a typed "toast" leads
    /// with, and a longer or different phrase names no default.
    @Test func theToastPhraseAnswersTheToastRow() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount)
        let toast = "Bread, white, commercially prepared, toasted"
        #expect(catalog.candidates(for: "1 slice toasted white bread").first?.foodItem.name == toast)
        #expect(catalog.candidates(for: "2 eggs and 1 slice toasted white bread").contains { $0.foodItem.name == toast })
        let entry = try #require(FoodPlainness.namedDefaults.first { $0.word == "toasted white bread" })
        #expect(entry.names(["toasted", "white", "bread"]) && entry.names(["white", "bread", "toasted"]))
        #expect(!entry.names(["toasted", "white"]) && !entry.names(["toasted", "wheat", "bread"]))
        #expect(!entry.names(["toasted", "white", "bread", "crumbs"]))
        #expect(catalog.results(for: "whole wheat toast", limit: 1, context: .userTyped).first?.name == "Bread, whole wheat, toasted")
    }

    /// "soda" names a cola row whose name never says "soda": it leads, the rows that do say soda
    /// follow, and its score is the row's own for "cola", under the confident floor.
    @Test func sodaLeadsWithACola() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount)
        let typed = catalog.results(for: "soda", limit: 6, context: .userTyped).map(\.name)
        #expect(typed.first == "Beverages, carbonated, cola, regular")
        #expect(typed.dropFirst().allSatisfy { FoodItemSearch.nameCarriesQuery($0, query: "soda") }, "the rest say soda: \(typed)")
        let bound = try #require(catalog.scoredResults(for: "soda", limit: 1).first)
        #expect(bound.item.name == "Beverages, carbonated, cola, regular")
        #expect(bound.score == catalog.scoredResults(for: "cola", limit: 60).first { $0.item.id == bound.item.id }?.score)
        #expect(bound.score < FoodItemSearch.confidentBindScore, "a bind on it pauses for review")
        #expect(catalog.results(for: "baking soda", limit: 1, context: .userTyped).first?.name.lowercased().contains("baking soda") == true)
        #expect(catalog.results(for: "soda", limit: 6, context: .userTyped, ranking: .ingredientIdentity).first?.name
                != "Beverages, carbonated, cola, regular", "the recipe order is untouched")
    }

    /// The hand-picked recipe defaults (owner 2026-12-01 and 2026-12-02): a recipe's bare "flour" is
    /// all-purpose wheat flour, "mozzarella" the whole-milk cheese, "milk" whole cow's milk, "sugar"
    /// white granulated, "mayonnaise" and "sour cream" the regular ones, "yogurt" plain whole-milk,
    /// "ricotta" whole-milk and "egg" a hen's. The list names a row only for a query that is exactly one of its entries,
    /// ranks it first on the recipe surfaces only, and never above a person's own food.
    @Test func aRecipeDefaultLeadsTheRecipeOrderOnly() throws {
        let defaults: [(query: [String], id: String, name: String)] = [
            (["flour"], "168894", "Wheat flour, white, all-purpose, enriched, bleached"),
            (["mozzarella"], "170845", "Cheese, mozzarella, whole milk"),
            (["mozzarella", "cheese"], "170845", "Cheese, mozzarella, whole milk"),
            (["milk"], "171265", "Milk, whole, 3.25% milkfat, with added vitamin D"),
            (["sugar"], "169655", "Sugars, granulated"),
            (["mayonnaise"], "002710204", "Mayonnaise, regular"),
            (["sour", "cream"], "171257", "Cream, sour, cultured"),
            (["yogurt"], "171284", "Yogurt, plain, whole milk"),
            (["ricotta"], "170851", "Cheese, ricotta, whole milk"),
            (["ricotta", "cheese"], "170851", "Cheese, ricotta, whole milk"),
            (["egg"], "748967", "Eggs, Grade A, Large, egg whole")
        ]
        func id(_ fdc: String) -> UUID? { UUID(uuidString: "00000000-0000-5000-8000-" + String(repeating: "0", count: 12 - fdc.count) + fdc) }
        for entry in defaults {
            #expect(FoodPlainness.recipeDefaultID(for: entry.query) == id(entry.id), "\(entry.query)")
        }
        #expect(FoodPlainness.recipeDefaultID(for: ["flours"]) == id("168894"), "a regular plural apart")
        #expect(FoodPlainness.recipeDefaultID(for: ["sugars"]) == id("169655"), "a regular plural apart")
        #expect(FoodPlainness.recipeDefaultID(for: ["eggs"]) == id("748967"), "a regular plural apart")
        let others = [
            ["almond", "flour"], ["bread", "flour"], ["flour", "tortillas"], ["mozzarella", "sticks"], ["oat", "milk"],
            ["coconut", "milk"], ["milk", "chocolate"], ["brown", "sugar"], ["powdered", "sugar"], ["light", "mayonnaise"],
            ["light", "sour", "cream"], ["greek", "yogurt"], ["cream"], ["sour"], ["duck", "egg"], ["egg", "white"],
            ["egg", "yolk"], ["egg", "noodles"], []
        ]
        for other in others {
            #expect(FoodPlainness.recipeDefaultID(for: other) == nil, "\(other) names no default")
        }

        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        func recipe(_ query: String, _ context: FoodSearchContext) -> FoodItem? {
            catalog.results(for: query, limit: 1, context: context, ranking: .ingredientIdentity).first
        }
        for context in [FoodSearchContext.userTyped, .machineGenerated] {
            for entry in defaults {
                let query = entry.query.joined(separator: " ")
                let first = recipe(query, context)
                #expect(first?.id == id(entry.id) && first?.name == entry.name, "\(query) should lead with \(entry.name) (\(entry.id)), not \(first?.name ?? "nothing")")
            }
            #expect(recipe("almond flour", context)?.name == "Flour, almond", "a named variety keeps its row")
            #expect(recipe("brown sugar", context)?.name.lowercased().contains("brown") == true, "a named variety keeps its row")
            #expect(recipe("greek yogurt", context)?.name.lowercased().contains("greek") == true, "a named variety keeps its row")
        }
        #expect(catalog.results(for: "flour", limit: 1, context: .machineGenerated).first?.name == "Flour, 00",
                "the standard order does not read the list")

        let own = FoodSearchHistoryRankingTests.food("Flour", source: .manual, dataType: .branded)
        catalog.setUserItems([own])
        #expect(recipe("flour", .userTyped)?.id == own.id, "a person's own flour still leads")
    }

    /// A drink no row is named for leads with the USDA row that covers it, in the typed list, the
    /// automatic bind and the recipe order alike; its score is the row's own for the word its name
    /// says, so a row that opens with that word ("Whiskey", "Liqueur, cream") binds without a review
    /// and a wine, whose name only holds it, pauses for one as "soda" does.
    @Test(arguments: [
        ("bourbon", "Whiskey"), ("bourbon whiskey", "Whiskey"), ("rye whiskey", "Whiskey"), ("whisky", "Whiskey"),
        ("champagne", "Wine, sparkling"), ("prosecco", "Wine, sparkling"),
        ("port", "Wine, dessert, sweet"), ("port wine", "Wine, dessert, sweet"), ("tawny port", "Wine, dessert, sweet"),
        ("sherry", "Wine, dessert, sweet"), ("cream sherry", "Wine, dessert, sweet"),
        ("vermouth", "Wine, dessert, sweet"), ("sweet vermouth", "Wine, dessert, sweet"),
        ("marsala", "Wine, dessert, sweet"), ("marsala wine", "Wine, dessert, sweet"),
        ("dry sherry", "Alcoholic beverage, wine, dessert, dry"), ("dry vermouth", "Alcoholic beverage, wine, dessert, dry"),
        ("dry marsala wine", "Alcoholic beverage, wine, dessert, dry"),
        ("cognac", "Brandy"), ("triple sec", "Liqueur"), ("amaretto", "Liqueur"), ("cointreau", "Liqueur"),
        ("kahlua", "Liqueur, coffee flavored"), ("irish cream", "Liqueur, cream"), ("baileys", "Liqueur, cream"),
        ("bailey's irish cream", "Liqueur, cream")
    ])
    func aDrinkNoRowIsNamedForLeadsWithUSDAsRow(word: String, row: String) throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        #expect(catalog.results(for: word, limit: 6, context: .userTyped).first?.name == row, "typed \(word)")
        #expect(catalog.results(for: word, limit: 1, context: .machineGenerated).first?.name == row, "a recipe line's \(word)")
        #expect(catalog.results(for: word, limit: 1, context: .machineGenerated, ranking: .ingredientIdentity).first?.name == row,
                "the recipe order's \(word)")
        let bound = try #require(catalog.scoredResults(for: word, limit: 1).first, "\(word) binds nothing")
        #expect(bound.item.name == row, "an automatic bind for \(word) picks \(bound.item.name)")
        #expect(bound.item.macros.alcohol > 0, "\(row) carries its alcohol")
        #expect((bound.score >= FoodItemSearch.confidentBindScore) == !row.lowercased().contains("wine"), "\(word): \(bound.score)")
    }

    /// The drink names move no neighbour: a food that says the word keeps its own row, a longer
    /// phrase names no drink, and the other defaults stay out of the recipe order.
    @Test func theDrinkNamesMoveNoNeighbour() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount, "the shipped catalog must be loaded")
        let kept: [(query: String, says: String)] = [
            ("port salut", "port"), ("sherry vinegar", "vinegar"), ("champagne vinegar", "vinegar"),
            ("bourbon chicken", "chicken"), ("chicken marsala", "chicken"), ("portobello", "portobello"),
            ("rye bread", "bread"), ("rye", "rye"), ("extra dry vermouth", "ginger")
        ]
        for (query, says) in kept {
            let lead = catalog.results(for: query, limit: 1, context: .userTyped).first?.name ?? ""
            #expect(FoodItemSearch.normalized(lead).contains(says), "\(query) leads with \(lead)")
        }
        for word in ["whiskey", "brandy", "liqueur", "gin", "rum", "vodka", "tequila", "scotch"] {
            #expect(catalog.results(for: word, limit: 1, context: .userTyped).first?.name.lowercased() == word, "\(word)")
        }
        // A typed "port" still lists the cheese and the mushrooms under the wine.
        let port = catalog.results(for: "port", limit: 4, context: .userTyped).map(\.name)
        #expect(port.dropFirst().contains("Cheese, port de salut"), "\(port)")
        // The recipe order answers the drinks only: "soda" there is still not a cola, and no other
        // hand-picked default is reached by id.
        #expect(FoodPlainness.reachedByID(for: ["soda"], recipeOrder: true) == nil)
        #expect(FoodPlainness.reachedByID(for: ["soda"])?.saidAs == "cola")
        #expect(FoodPlainness.reachedByID(for: ["bourbon"], recipeOrder: true)?.saidAs == "whiskey")
        #expect(FoodPlainness.reachedByID(for: ["sherries"], recipeOrder: true)?.saidAs == "dessert", "a regular plural names it too")
        #expect(FoodPlainness.reachedByID(for: ["bourbon", "chicken"]) == nil && FoodPlainness.reachedByID(for: ["rye"]) == nil)
    }

    /// A word still being typed lists what it listed before F1.
    @Test func partTypedWordsAreUnchanged() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount)
        #expect(catalog.results(for: "ric", limit: 6, context: .userTyped).first?.name == "Rice, fried, NFS")
        #expect(catalog.results(for: "chee", limit: 6, context: .userTyped).first?.name == "Cheeseburger slider")
        #expect(catalog.results(for: "chick", limit: 6, context: .userTyped).first?.name == "Chicken curry with rice")
    }

    /// A machine-generated search reads one kind of layer row: the bare row for its query. Every other
    /// layer row stays typed-only, as the owner decided on 2026-11-13.
    @Test func automaticSearchesReadOnlyBareLayerRows() throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount >= FoodSearchCorpusTests.shippedRowCount)
        for query in ["milk", "rice", "coffee", "cup of coffee", "chicken", "cheese", "beer", "string cheese", "whole wheat toast"] {
            let tokens = FoodItemSearch.searchTokens(in: query)
            let reading = try #require(FoodPlainness.Reading(searchTokens: tokens, normalizedQuery: FoodItemSearch.normalized(query)))
            let layerRows = catalog.scoredResults(for: query, limit: 400).map(\.item).filter { $0.dataType == .supplementalReference }
            for row in layerRows {
                let normalized = FoodItemSearch.normalized(row.name)
                let level = reading.level(of: row, nameTokens: Set(normalized.split(separator: " ").map(String.init)), normalizedName: normalized)
                #expect(level >= FoodPlainness.bareFloor, "\"\(query)\" read the layer row \(row.name), which is not bare")
            }
        }
        let milk = catalog.scoredResults(for: "milk", limit: 400).map(\.item.name)
        #expect(milk.contains("Milk, NFS") && !milk.contains("Milk, malted"))
        let typedMilk = catalog.results(for: "milk", limit: 400, context: .userTyped).map(\.name)
        #expect(typedMilk.contains("Milk, malted"), "a typed search still reads every layer row")
        // The 2026-11-13 hazard: with whole layers in the machine pools "cup of coffee" bound to a
        // coffee creamer. A creamer is not bare for "coffee".
        #expect(catalog.scoredResults(for: "cup of coffee", limit: 1).first?.item.name == "Coffee, NS as to type")
    }
}
