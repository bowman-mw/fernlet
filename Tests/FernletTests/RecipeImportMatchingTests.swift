// RecipeImportMatchingTests.swift
// FernletTests
//
// Which food a recipe line binds and what its amount weighs (2026-12-02): only a row that IS the food,
// misspelt words corrected, the twin row that weighs the amount, the state the line says, counts never read
// as 100 g, and what of the on-device helper's reading is kept. Every line here is made up. The lines are
// handed over already read, so these pin the matching and not the line reader. The shipped catalog, no model.

import Foundation
import Testing
import AIContext
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The recipe importer's matcher against the shipped catalog.
struct RecipeImportMatchingTests {
    typealias Reading = ParsedIngredientLine.UnitReading
    typealias Bound = (row: PastedIngredientRow, food: FoodItem?, grams: Double?)

    private static func catalog() throws -> FoodCatalog {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        return catalog
    }

    /// One line, already read, bound.
    private static func bound(
        _ quantity: Double, _ unit: String, _ food: String, _ reading: Reading = .stated, states: Set<RecipeFoodState> = [],
        alternate: RecipeLineMeasure? = nil, line: String? = nil, suggested: String? = nil, in catalog: FoodCatalog
    ) -> Bound {
        var parsed = ParsedIngredientLine(quantity: quantity, unit: unit, name: food, unitReading: reading)
        parsed.states = states
        parsed.alternate = alternate
        var written = PastedIngredientLine(original: line ?? "\(quantity) \(unit) \(food)", quantity: quantity, unit: unit, food: food)
        written.suggestedFood = suggested
        let row = PastedRecipeReader.bind(written, readAs: parsed, catalog: catalog)
        let item = row.input.selectedFoodItemId.flatMap { catalog.item(id: $0) }
        return (row, item, item.flatMap { row.input.recipeLine(for: $0).servingConversion(using: $0)?.grams })
    }

    private static func gramsOf(_ food: String, states: Set<RecipeFoodState> = [], line: String? = nil, in catalog: FoodCatalog) -> Bound {
        bound(100, "g", food, states: states, line: line, in: catalog)
    }

    private static func weighs(_ bound: Bound, _ grams: Double) -> Bool {
        bound.grams.map { abs($0 - grams) <= grams * 0.03 } == true
    }

    // MARK: - The row is the food

    /// Each bound something else before: lobster tails, a ham, stew meat, a cinnamon drink, tomatoseed
    /// oil, blue cheese, a hen's egg for a whole chicken, a fruit yogurt.
    @Test func aLineBindsTheFoodAndNothingNamedLikeIt() throws {
        let catalog = try Self.catalog()
        let foods: [(food: String, name: String)] = [
            ("cold butter", "Butter, salted"), ("garlic", "Garlic, raw"), ("cinnamon", "Spices, cinnamon, ground"),
            ("tomatoes", "Tomatoes, red, ripe, raw, year round average"), ("cheese", "Cheese, NFS"), ("whole chicken", "Chicken, broilers or fryers, meat and skin, raw"),
            ("full fat greek yogurt", "Yogurt, Greek, whole milk, plain"), ("salmon fillets", "Fish, salmon, Atlantic, farmed, raw"),
            ("broccoli florets", "Broccoli, flower clusters, raw"), ("full cream milk", "Milk, whole, 3.25% milkfat, with added vitamin D"), ("bok choy", "Cabbage, bok choy, raw"), ("pine nuts", "Nuts, pine nuts, raw"),
            ("chicken thighs", "Chicken, thigh, boneless, skinless, raw"), ("heavy cream", "Cream, heavy"),
            ("half and half", "Cream, fluid, half and half"), ("vegetable broth", "Soup, vegetable broth, ready to serve"),
            ("kosher salt", "Salt, table"), ("egg yolk", "Egg, yolk, raw, fresh")
        ]
        for expected in foods {
            let found = Self.gramsOf(expected.food, in: catalog).food?.name
            #expect(found == expected.name, "\(expected.food) binds \(found ?? "nothing")")
        }
        let minced = Self.gramsOf("minced beef", in: catalog).food
        #expect(minced.map { !$0.name.contains("stew") && $0.name.hasPrefix("Beef") } ?? true)
    }

    @Test func aFoodTheCatalogHasNotIsLeftUnbound() throws {
        let catalog = try Self.catalog()
        for food in ["dragonfruit sauce", "harissa paste", "unicorn dust", "spices", "moon glaze"] {
            let bound = Self.gramsOf(food, in: catalog)
            #expect(bound.row.match == .noMatch && bound.food == nil, "\(food) binds \(bound.food?.name ?? "")")
            #expect(bound.row.input.quantity == 100 && bound.row.input.unit == "g", "the stated amount is kept")
        }
    }

    /// The plain right answer needs no second look, although USDA's name carries words the line does not.
    @Test func thePlainFoodIsConfident() throws {
        let catalog = try Self.catalog()
        for food in ["olive oil", "salt", "parmesan", "heavy cream", "blue cheese", "shrimp", "spinach", "honey", "ground cinnamon",
                     "chicken breast", "cornstarch", "sour cream", "pecans"] {
            let bound = Self.gramsOf(food, in: catalog)
            #expect(bound.row.match == .confident, "\(food) binds \(bound.food?.name ?? "nothing") to check")
        }
    }

    /// Words that do not name the food are left out, never the food itself, and the row is one to check.
    @Test func aShortenedWordingIsOneToCheck() throws {
        let catalog = try Self.catalog()
        let foods: [(food: String, name: String)] = [
            ("toasted walnuts", "Nuts, walnuts, english"), ("toasted pecans", "Nuts, pecans"),
            ("finely chopped onion", "Onions, raw"), ("portobello mushroom", "Mushrooms, portabella, raw"),
            ("full fat unsweetened coconut milk", "Nuts, coconut milk")
        ]
        for expected in foods {
            let bound = Self.gramsOf(expected.food, in: catalog)
            #expect(bound.food?.name.hasPrefix(expected.name) == true, "\(expected.food) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.row.match == .check, "\(expected.food)")
        }
    }

    /// Words run together or apart are the same letters; "A or B" is the first, to check.
    @Test func joinedWordsAndChoices() throws {
        let catalog = try Self.catalog()
        #expect(Self.gramsOf("corn starch", in: catalog).food?.name == Self.gramsOf("cornstarch", in: catalog).food?.name)
        let choice = Self.gramsOf("butter or oil", in: catalog)
        #expect(choice.food?.name == "Butter, salted" && choice.row.match == .check)
        let steak = Self.gramsOf("flank or skirt steak", in: catalog)
        #expect(steak.food?.name.contains("flank") == true && steak.row.match == .check)
    }

    /// A packaged product answers only when its name says nothing but the words, and is one to check.
    @Test func aPackagedProductIsOneToCheck() throws {
        let catalog = try Self.catalog()
        for food in ["gochujang", "meringue powder"] {
            let bound = Self.gramsOf(food, in: catalog)
            #expect(bound.food?.dataType == .branded && bound.row.match == .check, "\(food) binds \(bound.food?.name ?? "nothing")")
        }
    }

    // MARK: - Spelling

    @Test func aMisspeltFoodIsCorrectedAndOneToCheck() throws {
        let catalog = try Self.catalog()
        let foods: [(food: String, says: String)] = [
            ("chicken breats", "Chicken, broiler or fryers, breast"), ("groud beef", "Beef, ground"), ("cinammon", "Spices, cinnamon"),
            ("parmesean", "Cheese, parmesan"), ("brocolli", "Broccoli, raw"),
            ("zuchini", "Squash, summer, zucchini"), ("avacado", "Avocados, raw"), ("mozarella", "Cheese, mozzarella"),
            ("worchestershire sauce", "Sauce, worcestershire"), ("siracha", "Sauce, hot chile, sriracha"), ("spagetti", "Pasta, dry"),
            ("buter", "Butter"), ("onoin", "Onions, raw")
        ]
        // Misspellings the owner has since put in the spice list are words of their own.
        for (food, says) in [("parsely", "Parsley"), ("tumeric", "Spices, turmeric"), ("cilanto", "Coriander (cilantro) leaves")] {
            #expect(Self.gramsOf(food, in: catalog).food?.name.hasPrefix(says) == true, "\(food)")
        }
        for expected in foods {
            let bound = Self.gramsOf(expected.food, in: catalog)
            #expect(bound.food?.name.hasPrefix(expected.says) == true, "\(expected.food) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.row.match == .check, "\(expected.food) was corrected")
            #expect(bound.row.original.contains(expected.food), "the line is quoted as written")
        }
        // A plural spelt without its e is the plural, not another word.
        #expect(Self.gramsOf("tomatos", in: catalog).food?.name.hasPrefix("Tomatoes, red, ripe, raw") == true)
        #expect(Self.gramsOf("potatos", in: catalog).food?.name.hasPrefix("Potatoes") == true)
        // A word many products carry is a word of its own.
        #expect(Self.gramsOf("gochujang", in: catalog).food?.name.localizedCaseInsensitiveContains("gochujang") == true)
    }

    @Test func spellingReadsTheReferenceWordsOnly() throws {
        let index = try Self.catalog().referenceIndex()
        #expect(index.knows("parmesan") && !index.knows("parmesean"), "packaged names carry the same misspellings")
        #expect(index.knows("turmeric") && !index.knows("tumeric"))
        #expect(index.nearestWords(to: "brocolli", within: 2).first?.term == "broccoli")
    }

    // MARK: - States

    @Test func theStateTheLineSaysChoosesTheRow() throws {
        let catalog = try Self.catalog()
        let foods: [(food: String, state: RecipeFoodState, name: String)] = [
            ("thyme", .dried, "Spices, thyme, dried"), ("thyme", .fresh, "Thyme, fresh"), ("parsley", .dried, "Spices, parsley, dried"),
            ("parsley", .fresh, "Parsley, fresh"), ("quinoa", .cooked, "Quinoa, cooked"), ("figs", .dried, "Figs, dried, uncooked"),
            ("shrimp", .cooked, "Crustaceans, shrimp, cooked"), ("salmon", .canned, "Fish, salmon, canned"),
            ("chicken breast", .raw, "Chicken, broiler or fryers, breast, skinless, boneless, meat only, raw"), ("black beans", .canned, "Beans, black, canned, sodium added, drained and rinsed")
        ]
        for expected in foods {
            let line = "100 g \(expected.state.rawValue) \(expected.food)"
            let found = Self.gramsOf(expected.food, states: [expected.state], line: line, in: catalog).food?.name
            #expect(found == expected.name, "\(line) binds \(found ?? "nothing")")
        }
        #expect(Self.gramsOf("peas", states: [.frozen], line: "100 g frozen peas", in: catalog).food?.name.hasPrefix("Peas, green, frozen") == true)
        // With nothing said, meat, fish, eggs and vegetables are raw.
        for food in ["chicken thighs", "shrimp", "potatoes", "spinach", "egg whites", "pork tenderloin"] {
            #expect(Self.gramsOf(food, in: catalog).food?.name.contains("raw") == true, "\(food)")
        }
    }

    @Test func theLeanTheLineSaysChoosesTheMeat() throws {
        let catalog = try Self.catalog()
        let lines: [(line: String, food: String, says: String, match: PastedIngredientMatch)] = [
            ("1 lb 80/20 ground beef", "ground beef", "80% lean", .confident), ("1 lb ground beef (90% lean)", "ground beef", "90% lean", .confident),
            ("1 lb 93% lean ground turkey", "ground turkey", "93% lean", .confident),
            // "Lean" is a label's claim, not a number: the owner's row for it, else the nearest, to check.
            ("1 lb lean ground beef", "lean ground beef", "90% lean", .confident),
            ("1 lb extra lean ground turkey", "extra lean ground turkey", "fat free", .confident), ("1 lb lean ground chicken", "lean ground chicken", "Chicken, ground", .check)
        ]
        for expected in lines {
            let bound = Self.bound(1, "lb", expected.food, line: expected.line, in: catalog)
            #expect(bound.food?.name.contains(expected.says) == true, "\(expected.line) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.row.match == expected.match, "\(expected.line)")
        }
        #expect(RecipeLeanRatio.stated(in: "1 1/2 cups milk") == nil && RecipeLeanRatio.stated(in: "1 lb beef, 60/30") == nil)
    }

    // MARK: - Twin rows and cuts

    /// USDA keeps many foods twice; the row that weighs the amount answers.
    @Test func theTwinThatWeighsTheAmountIsBound() throws {
        let catalog = try Self.catalog()
        let lines: [(quantity: Double, unit: String, food: String, grams: Double)] = [
            (1, "cup", "chicken broth", 249), (1, "cup", "cottage cheese", 210), (1, "cup", "full fat cottage cheese", 210),
            (1, "cup", "greek yogurt", 245), (1, "tbsp", "sesame seeds", 9), (2, "tbsp", "toasted sesame seeds", 18), (1, "cup", "romaine", 47),
            (1, "tsp", "minced garlic", 2.8)
        ]
        for expected in lines {
            let bound = Self.bound(expected.quantity, expected.unit, expected.food, in: catalog)
            #expect(Self.weighs(bound, expected.grams), "\(expected.food): \(bound.food?.name ?? "nothing") \(bound.grams ?? -1)")
        }
        // Two rows of one name: the one that states the cup.
        #expect(Self.weighs(Self.bound(1, "cup", "whole milk ricotta", in: catalog), 246))
        #expect(Self.weighs(Self.bound(1, "cup", "whole milk", in: catalog), 244), "the plain milk's own name")
        let thighs = Self.bound(4, "serving", "chicken thighs", .bareCount, line: "4 boneless, skinless chicken thighs", in: catalog)
        #expect(Self.weighs(thighs, 596) && thighs.food?.name.contains("skinless") == true, "never the thigh weighed with its skin")
        // A cup of a row with several cups is the cut the line says, else the usual one.
        let cuts: [(line: String, food: String, grams: Double)] = [
            ("1 cup onion", "onion", 160), ("1 cup sliced onion", "onion", 115), ("1 cup strawberries, sliced", "strawberries", 166),
            ("1 cup cabbage", "cabbage", 89), ("1 cup shredded cabbage", "cabbage", 70)
        ]
        for expected in cuts {
            let bound = Self.bound(1, "cup", expected.food, line: expected.line, in: catalog)
            #expect(Self.weighs(bound, expected.grams), "\(expected.line) weighs \(bound.grams ?? -1)")
        }
    }

    // MARK: - Counts

    /// A count nothing weighs stays a count the editor asks about: never 100 g of a reference row, never
    /// a label's serving.
    @Test func aCountNothingWeighsIsNeverServings() throws {
        func food(_ name: String, type: FoodDataType, size: Double, category: String) -> FoodItem {
            FoodItem(name: name, servingSize: size, servingUnit: "g", macros: Macros(protein: 2, carbs: 20, fat: 1),
                     micronutrients: Micronutrients(), category: category, source: .usda, dataType: type, tags: [])
        }
        let root = food("Zorp root, raw", type: .srLegacy, size: 100, category: "Vegetables and Vegetable Products")
        let wrap = food("Zorp Wraps", type: .branded, size: 42, category: "Breads & Buns")
        let catalog = FoodCatalog(source: InMemoryBundledFoodSource([root, wrap]))
        let roots = Self.bound(2, "serving", "zorp roots", .bareCount, line: "2 zorp roots", in: catalog)
        #expect(roots.food?.id == root.id && roots.grams == nil && roots.row.input.unit == "each" && roots.row.match == .check)
        let wraps = Self.bound(2, "serving", "zorp wraps", .bareCount, line: "2 zorp wraps", in: catalog)
        #expect(wraps.food?.id == wrap.id && wraps.grams == nil && wraps.row.match == .check, "a label's serving is not one item")
        let bag = Self.bound(1, "bag", "zorp root", .countNoun(.bag), line: "1 bag zorp root", in: catalog)
        #expect(bag.food?.id == root.id && bag.grams == nil && bag.row.input.unit == "each" && bag.row.match == .check)
    }

    @Test func aCountIsWeighedByTheFoodsOwnPortion() throws {
        let catalog = try Self.catalog()
        let nouns: [(quantity: Double, noun: RecipeCountNoun, food: String, grams: Double)] = [
            (2, .stalk, "celery", 80), (2, .ear, "corn", 210), (6, .strip, "bacon", 168), (2, .head, "cauliflower", 1176),
            (10, .spear, "asparagus", 160), (1, .packet, "yeast", 7.2)
        ]
        for expected in nouns {
            let line = "\(Int(expected.quantity)) \(expected.noun.rawValue)s \(expected.food)"
            let bound = Self.bound(expected.quantity, expected.noun.rawValue, expected.food, .countNoun(expected.noun), line: line, in: catalog)
            #expect(Self.weighs(bound, expected.grams), "\(line): \(bound.food?.name ?? "nothing") \(bound.grams ?? -1)")
            #expect(!expected.noun.isContainer || bound.row.match == .check, "\(line): a packet may be another size")
        }
        let sizes: [(line: String, unit: Reading, grams: Double)] = [
            ("2 onions", .bareCount, 220), ("2 large onions", .countWord, 300), ("2 small onions", .countWord, 140)
        ]
        for expected in sizes {
            let bound = Self.bound(2, expected.unit == .bareCount ? "serving" : "each", "onions", expected.unit, line: expected.line, in: catalog)
            #expect(Self.weighs(bound, expected.grams) && bound.row.match == .confident, "\(expected.line) weighs \(bound.grams ?? -1)")
        }
        let jumbo = Self.bound(12, "serving", "shrimp", .bareCount, line: "12 jumbo shrimp", in: catalog)
        #expect(jumbo.food?.name.contains("shrimp") == true && jumbo.row.match == .check, "a jumbo shrimp is not the row's medium one")
        // The shape a name ends in is what a bare count counts.
        let stalks = Self.bound(3, "serving", "celery stalks", .bareCount, line: "3 celery stalks", in: catalog)
        #expect(Self.weighs(stalks, 120) && stalks.row.match == .confident)
    }

    /// A line's second amount answers when the first weighs nothing, or is contradicted by a weight.
    @Test func theSecondAmountOfALine() throws {
        let catalog = try Self.catalog()
        let can = Self.bound(1, "can", "black beans", .countNoun(.can), alternate: RecipeLineMeasure(quantity: 15, unit: "oz"),
                             line: "1 can (15 oz) black beans", in: catalog)
        // The label's weight counts the can's liquid: the owner's drained weight of that size.
        #expect(Self.weighs(can, 254) && can.row.input.unit == "g" && can.row.match == .check)
        let agreeing = Self.bound(1, "cup", "flour", alternate: RecipeLineMeasure(quantity: 120, unit: "g"), line: "1 cup (120 g) flour", in: catalog)
        #expect(agreeing.row.input.unit == "cup" && agreeing.row.match == .confident)
        let contradicting = Self.bound(1, "cup", "flour", alternate: RecipeLineMeasure(quantity: 300, unit: "g"), line: "1 cup (300 g) flour", in: catalog)
        #expect(Self.weighs(contradicting, 300) && contradicting.row.match == .check)
    }

    // MARK: - The helper's reading

    @Test func theHelpersReadingIsHeldToTheText() throws {
        let text = "Creamy Skillet\nIngredients:\n4 garlic cloves\n1/2 cup heavy cream\n1 lb chicken breast\nSteps:\n1. Cook it all."
        let draft = PastedRecipeDraft(name: "Creamy Skillet", servings: 4, ingredients: [
            PastedIngredientLine(original: "1/2 cup heavy cream", quantity: 0.5, unit: nil, food: "cream"),
            PastedIngredientLine(original: "4 garlic cloves", quantity: 4, unit: nil, food: "garlic"),
            PastedIngredientLine(original: "2 cups rice", quantity: 2, unit: "cup", food: "rice")
        ], steps: ["Cook it all."], reader: .model)
        let grounded = try #require(PastedRecipeReader.grounded(draft, in: text, languages: InputLanguages([.english])))
        #expect(grounded.ingredients.map(\.original) == ["4 garlic cloves", "1/2 cup heavy cream", "1 lb chicken breast"],
                "in the text's order, the dropped line added back, the one not in the text left out")
        #expect(grounded.ingredients[1].unit == "cup" && grounded.ingredients[1].food == "heavy cream", "code reads the amount, unit and food")
        #expect(grounded.ingredients[1].suggestedFood == "cream", "the helper's food is a second wording")
        #expect(grounded.servings == 1, "no line says it serves 4")
        #expect(grounded.steps == ["Cook it all."] && grounded.name == "Creamy Skillet")
    }

    @Test func servingsAreKeptOnlyWhenTheTextStatesThem() {
        #expect(PastedRecipeReader.statesServings(4, in: "Serves 4"))
        #expect(PastedRecipeReader.statesServings(6, in: "makes 6 servings"))
        #expect(PastedRecipeReader.statesServings(4, in: "feeds about 4 people"))
        #expect(!PastedRecipeReader.statesServings(4, in: "4 cloves garlic\nServe hot with plenty of rice and lime"))
        #expect(!PastedRecipeReader.statesServings(2, in: "Serves 4"))
    }

    /// The helper's word for a food answers only when the line's own words name none, and is one to check.
    @Test func theHelpersFoodIsASecondWording() throws {
        let catalog = try Self.catalog()
        let own = Self.bound(4, "oz", "cheddar cheese", suggested: "cheese", in: catalog)
        #expect(own.food?.name == "Cheese, cheddar" && own.row.match == .confident)
        let second = Self.bound(4, "oz", "grannys secret glorp", suggested: "cheddar cheese", in: catalog)
        #expect(second.food?.name == "Cheese, cheddar" && second.row.match == .check)
    }

    // MARK: - The web estimate

    /// Nobody reviews the web estimate, so it counts no respelled or shortened wording.
    @Test func theWebEstimateCountsOnlySureFoods() throws {
        let catalog = try Self.catalog()
        func estimate(_ name: String) -> Bool {
            let line = ParsedIngredientLine(quantity: 100, unit: "g", name: name, unitReading: .stated)
            return RecipeWebImporter.estimatedMacros(for: line, catalog: catalog) != nil
        }
        #expect(estimate("chicken breast") && estimate("olive oil") && estimate("flour"))
        #expect(!estimate("chicken breats") && !estimate("dragonfruit sauce"))
    }

    // MARK: - Speed

    /// Every line of a long recipe is bound by one index and short fetches.
    @Test func aLongRecipeBindsQuickly() throws {
        let catalog = try Self.catalog()
        let foods = ["olive oil", "chicken breats", "groud beef", "heavy cream", "parmesean", "gochujang", "dragonfruit sauce", "flour", "sugar",
                     "toasted walnuts", "baby spinach", "garlic", "onoin", "soy sauce", "brown sugar", "cinammon", "unsalted butter", "milk",
                     "corn starch", "vegetable broth", "kosher salt", "salmon fillets", "avacado", "siracha", "fresh mozzarella"]
        let start = ContinuousClock.now
        for food in foods { _ = Self.gramsOf(food, in: catalog) }
        #expect(start.duration(to: .now) < .seconds(6), "25 lines take well under a second on a Mac; the bound only catches a stall")
    }
}
