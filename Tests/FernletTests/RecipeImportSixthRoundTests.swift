// RecipeImportSixthRoundTests.swift
// FernletTests
//
// What the second independent review of the recipe import found (2026-12-03): kinds written behind a food that the closed
// list lacks, leftover grains, soaked beans and beans at a can's size, popcorn's kernels, half a pack, what counts nothing
// beside a real food, nouns two choices share, USDA rows a brand came before, and saved agreed weights called the person's
// own or taken for another measure. Made-up lines against the shipped catalog, no model.

import Foundation
import Testing
import AIContext
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The sixth round of the recipe importer's matching, against the shipped catalog.
struct RecipeImportSixthRoundTests {
    typealias Bound = (row: PastedIngredientRow, food: FoodItem?, grams: Double?)

    private static func catalog() throws -> FoodCatalog {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        return catalog
    }

    /// `line` read and bound as the import does it.
    private static func bound(_ line: String, in catalog: FoodCatalog) -> Bound {
        let parsed = RecipeWebImporter.parseIngredientLine(line)
        let written = PastedIngredientLine(original: line, quantity: parsed?.quantity, unit: parsed?.unit, food: parsed?.name ?? line)
        let row = PastedRecipeReader.bind(written, readAs: parsed, catalog: catalog)
        let item = row.input.selectedFoodItemId.flatMap { catalog.item(id: $0) }
        return (row, item, item.flatMap { row.input.recipeLine(for: $0).servingConversion(using: $0)?.grams })
    }

    private static func estimate(_ line: String, in catalog: FoodCatalog) -> Macros? {
        RecipeWebImporter.parseIngredientLine(line).flatMap { RecipeWebImporter.lineEstimate(for: $0, written: line, catalog: catalog)?.macros }
    }

    private static func weighs(_ bound: Bound, _ grams: Double) -> Bool {
        bound.grams.map { abs($0 - grams) <= grams * 0.03 } == true
    }

    /// Whether a line counts nothing: no food, sure, and no gap in the totals.
    private static func isNothing(_ line: String, in catalog: FoodCatalog) -> Bool {
        let row = bound(line, in: catalog).row
        return row.input.selectedFoodItemId == nil && row.match == .confident && RecipeNutritionGaps.rowsWithoutNutrition([row.input]) == 0
    }

    /// Every line binds a row whose name says `says`.
    private static func expect(_ lines: [(line: String, says: String)], in catalog: FoodCatalog, sourceLocation: SourceLocation = #_sourceLocation) {
        for (line, says) in lines {
            let name = bound(line, in: catalog).food?.name ?? "nothing"
            #expect(name.localizedCaseInsensitiveContains(says), "\(line) binds \(name)", sourceLocation: sourceLocation)
        }
    }

    /// No line is bound and said to be sure.
    private static func expectDoubt(_ lines: [String], in catalog: FoodCatalog, sourceLocation: SourceLocation = #_sourceLocation) {
        for line in lines {
            let row = bound(line, in: catalog).row
            #expect(row.match != .confident, "\(line) is sure: \(row.input.name)", sourceLocation: sourceLocation)
        }
    }

    // MARK: - Kinds the closed list lacks

    @Test func aTailThatNamesAFoodIsReadBeforeIt() throws {
        let catalog = try Self.catalog()
        Self.expect([
            ("1 cup cheese, cottage", "cottage"), ("8 oz cheese (ricotta)", "ricotta"), ("4 oz cheese, feta", "feta"), ("1 lb steak (ribeye)", "ribeye"),
            ("1 lb steak, flank", "flank"), ("1 lb sausage (chorizo)", "chorizo"), ("1 lb fish, salmon", "salmon"), ("2 cups melon (cantaloupe)", "cantaloupe"),
            ("2 tbsp vinegar, I used balsamic", "balsamic"), ("1 cup sugar (confectioners)", "powdered"), ("3 eggs, yolks", "yolk"), ("2 eggs (whites only)", "white"),
            ("8 oz noodles (soba)", "soba"), ("1 cup nuts (pecans)", "pecan"), ("8 oz noodles (zucchini)", "zucchini")
        ], in: catalog)
        Self.expectDoubt([
            "1 cup cheese (nacho)", "4 tortillas (low carb)", "1 cup coconut milk (carton)", "1 cup coconut milk, from a carton", "8 oz pasta, edamame",
            "1 cup sugar (monk fruit)", "1 cup sugar (Swerve)", "1 cup sugar (sugar free)", "1 cup sugar (zero calorie)", "1 cup flour (cassava)"
        ], in: catalog)
    }

    @Test func aNoteASizeOrAShapeIsNoKind() throws {
        let catalog = try Self.catalog()
        for line in ["8 oz pasta (penne)", "1 cup rice, for serving", "1 lb shrimp, tails removed", "2 cups milk, to thin", "1 onion, thinly sliced", "3 cloves garlic, smashed",
                     "2 tbsp butter, room temperature", "1 cup flour, plus more for dusting", "2 carrots (about 6 inches long)", "1 cup sugar (see note)", "1 lb potatoes, scrubbed well"] {
            #expect(Self.bound(line, in: catalog).row.match == .confident, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
    }

    /// The rest of a list of choices is no kind of the first of them.
    @Test func aListOfChoicesIsNoTail() throws {
        let catalog = try Self.catalog()
        Self.expect([("2 lb steaks \u{2014} flank, sirloin or ribeye", "flank"), ("1 cup cheese, cheddar or swiss", "cheddar")], in: catalog)
    }

    // MARK: - Grains, beans and popcorn

    @Test func leftoverGrainsAreCooked() throws {
        let catalog = try Self.catalog()
        for line in ["4 cups cold rice", "3 cups rice, day old", "2 cups leftover white rice", "2 cups leftover jasmine rice", "3 cups cold rice, preferably day old", "300 g cold rice",
                     "2 cups quinoa, leftover", "2 cups chilled quinoa", "2 cups cold couscous"] {
            #expect(Self.bound(line, in: catalog).food?.name.contains("cooked") == true, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
        for line in ["1 cup rice, rinsed in cold water", "1 cup rice (soak in cold water)", "1 cup quinoa, rinsed under cold water"] {
            #expect(Self.bound(line, in: catalog).food?.name.contains(", cooked") == false, "\(line)")
        }
        let cold = try #require(Self.estimate("4 cups cold rice", in: catalog)), dry = try #require(Self.estimate("4 cups rice", in: catalog))
        #expect(cold.carbs * 2 < dry.carbs, "nobody checks the web estimate")
    }

    @Test func soakedBeansAreDry() throws {
        let catalog = try Self.catalog()
        for line in ["1 cup chickpeas, soaked overnight", "1 cup kidney beans, soaked overnight", "200 g chickpeas, soaked for 8 hours", "1 cup garbanzo beans (soaked overnight)",
                     "2 cups black beans, soaked and drained", "1 cup soaked chickpeas", "1 lb garbanzo beans", "500 g garbanzo beans", "1 lb dry garbanzo beans"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food.map(RecipeDryPulses.isDry) == true, "\(line) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.row.match == .check, "\(line)")
        }
        let soaked = try #require(Self.estimate("1 cup chickpeas, soaked overnight", in: catalog)), can = try #require(Self.estimate("1 cup chickpeas", in: catalog))
        #expect(soaked.carbs > can.carbs * 2)
    }

    /// The owner's answer of 2026-12-03: a can's size with no can said is the drained can, a pound or 500 g a bag of dry ones.
    @Test func beansAtACansSizeAreTheDrainedCan() throws {
        let catalog = try Self.catalog()
        for (line, grams) in [("15 oz black beans", 254.0), ("400 g chickpeas", 239.0), ("425 g chickpeas", 254.0), ("2 x 400 g chickpeas", 478.0), ("14 oz kidney beans", 237.0),
                              ("400 g chickpeas, drained", 239.0)] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.row.match == .check && bound.food.map(RecipeDryPulses.isDry) == false, "\(line) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.grams.map { abs($0 - grams) <= grams * 0.08 } == true, "\(line) weighs \(bound.grams ?? 0)")
        }
        for line in ["1 lb chickpeas", "16 oz black beans", "454 g kidney beans", "500 g chickpeas"] {
            #expect(Self.bound(line, in: catalog).food.map(RecipeDryPulses.isDry) == true, "\(line)")
        }
    }

    @Test func kernelsAreUnpopped() throws {
        let catalog = try Self.catalog()
        for line in ["1/2 cup popcorn kernels", "1/2 cup popcorn, unpopped", "1/2 cup unpopped popcorn", "1/3 cup corn kernels, unpopped"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.row.match != .confident && bound.food?.name.contains("popped") != false, "\(line) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.food?.name.contains("air-popped") != true, "\(line)")
        }
        #expect(Self.bound("1 cup corn kernels", in: catalog).food?.name.contains("Corn, sweet") == true)
        #expect(Self.bound("2 cups popcorn", in: catalog).food?.name.contains("air-popped") == true)
    }

    // MARK: - Counts, packs and shapes

    @Test func oneIsNotItsExtraLargeOne() throws {
        let catalog = try Self.catalog()
        Self.expectDoubt(["1 waffle", "4 pretzels", "20 pretzel sticks"], in: catalog)
        for (line, grams) in [("1 pancake", 50.0), ("8 pancakes", 400), ("1 muffin", 130)] {
            #expect(Self.weighs(Self.bound(line, in: catalog), grams), "\(line): a medium one, and no extra large one")
        }
        for line in ["1 waffle", "4 pretzels", "1 muffin", "2 pancakes"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.row.input.unit != RecipeUnit.serving.rawValue || bound.food?.dataType != .survey, "\(line) counts \(bound.food?.name ?? "nothing")")
        }
    }

    @Test func theBracketOfHalfAPackIsHowMuchItIs() throws {
        let catalog = try Self.catalog()
        for (line, grams) in [("1/2 block feta (100g)", 100.0), ("1/2 jar pesto (95g)", 95.0), ("1/2 onion (75g)", 75.0), ("1/2 can coconut milk (200ml)", 191.0),
                              ("1 block feta (200g)", 200.0)] {
            #expect(Self.weighs(Self.bound(line, in: catalog), grams), "\(line) weighs \(Self.bound(line, in: catalog).grams ?? 0)")
        }
        Self.expectDoubt(["1/2 tin chopped tomatoes (400g)", "1/2 can coconut milk (400ml)"], in: catalog)
        #expect(Self.weighs(Self.bound("1/2 tin chopped tomatoes (400g)", in: catalog), 200), "its own size, so the half of it")
    }

    @Test func aShapeMakesNoSauceOfAFood() throws {
        let catalog = try Self.catalog()
        for line in ["1 lb soy chunks", "1 cup soy crumbles", "1 cup soy strips", "100 g soya chunks", "1 cup soy pieces"] {
            #expect(Self.bound(line, in: catalog).food?.name.contains("sauce") != true, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
        Self.expectDoubt(["1 cup mustard strips", "1 cup pepper strips", "1 cup peanut butter chunks"], in: catalog)
        #expect(Self.bound("2 salmon fillets", in: catalog).food?.name.contains("salmon") == true)
    }

    // MARK: - What counts nothing

    @Test func aSeasoningIsReadFromTheFoodsOwnWords() throws {
        let catalog = try Self.catalog()
        Self.expect([
            ("2 pork chops, seasoning to taste", "Pork"), ("2 steaks, rub with oil", "steak"), ("2 avocados, seasoning of choice", "Avocado"), ("3 potatoes (seasoning of choice)", "Potato"),
            ("2 ears corn, husks removed", "Corn"), ("1 lb ground beef, seasoning of choice", "Beef, ground"), ("8 oz steak, rub with oil", "steak")
        ], in: catalog)
        for line in ["2 corn, husks removed", "1 fennel, fronds removed", "2 limes, leaves"] {
            #expect(!Self.isNothing(line, in: catalog), "\(line)")
        }
        #expect(RecipeFoodWording.seasoning(named: "pork chops", in: "2 pork chops, seasoning to taste") == nil)
        #expect(RecipeFoodWording.seasoning(named: "celery", in: "1 tsp dried celery leaf") == "dried celery leaf")
    }

    @Test func realFoodBesideASweetenerIsNeverLost() throws {
        let catalog = try Self.catalog()
        for line in ["1/2 cup stevia or honey", "1/3 cup Swerve or sugar", "1/4 cup sweetener (honey or maple syrup)", "1/4 cup sweetener, such as honey", "3 tbsp sweetener, I used honey",
                     "1/2 cup sweetener/honey", "1 cup splenda or sugar", "1/4 cup sugar substitute (honey)", "1/2 cup monk fruit or sugar"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.row.match == .check && bound.food != nil && bound.grams != nil, "\(line): \(bound.row.match) \(bound.food?.name ?? "nothing")")
            #expect(Self.estimate(line, in: catalog) != .zero, "\(line)")
        }
        for line in ["2 tbsp cajun seasoning, butter", "2 tbsp rub (brown sugar, paprika)", "2 tbsp za'atar mixed with olive oil"] {
            #expect(!Self.isNothing(line, in: catalog), "\(line)")
        }
        for line in ["1 tbsp cajun seasoning (I like Tony Chachere's)", "1 tsp garam masala, or to taste", "2 tsp cajun seasoning (for the meat)", "1 tbsp za'atar, plus more to serve",
                     "1/4 cup erythritol (powdered)", "2 tsp stevia, optional", "1 tsp Old Bay, paprika and salt"] {
            #expect(Self.isNothing(line, in: catalog), "\(line): \(Self.bound(line, in: catalog).row.input.name)")
        }
    }

    @Test func aMeatWithItsSeasoningIsTheMeat() throws {
        let catalog = try Self.catalog()
        for line in ["1 lb beef with seasoning", "1 lb steak and seasoning", "2 lb brisket with rub", "1 lb shrimp with seasoning", "1 lb potatoes & seasoning", "1 lb fish + seasoning"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.row.match == .check && bound.food?.name.localizedCaseInsensitiveContains("seasoning") == false, "\(line) binds \(bound.food?.name ?? "nothing")")
            #expect(Self.estimate(line, in: catalog) != .zero, "\(line) is never counted as zero")
        }
        #expect(Self.isNothing("1 tsp herb and garlic seasoning", in: catalog), "one blend")
    }

    @Test func noFormOfASweetenerIsInvented() {
        for name in ["liquid sweetener", "brown sweetener", "pure sweetener", "Splenda brown sugar", "Truvia sugar", "Truvia brown sugar", "stevia brown sugar", "monk fruit sugar",
                     "Splenda granulated sugar"] {
            #expect(!RecipeCountsNothing.isNothing(named: name), "\(name)")
        }
        for name in ["powdered sweetener", "granulated sweetener", "brown swerve", "swerve brown sugar", "liquid stevia", "powdered erythritol", "granulated monk fruit", "Swerve sweetener",
                     "stevia al gusto", "Splenda para servir", "stevia for serving", "lemon pepper to garnish", "steak seasoning for serving"] {
            #expect(RecipeCountsNothing.isNothing(named: name), "\(name)")
        }
    }

    @Test func theTopOfARangeDecides() throws {
        let catalog = try Self.catalog()
        for line in ["2-3 tbsp garam masala", "1-4 tbsp za'atar", "1 to 3 tablespoons cajun seasoning", "10-20 curry leaves", "10 to 30 g garam masala"] {
            #expect(!Self.isNothing(line, in: catalog), "\(line)")
            #expect(Self.bound(line, in: catalog).row.match != .confident, "\(line)")
        }
        #expect(Self.isNothing("1-2 tbsp garam masala", in: catalog) && Self.isNothing("8-10 curry leaves", in: catalog))
    }

    @Test func theImportTheEditorAndASavedRecipeAgreeOverTheGuard() throws {
        let catalog = try Self.catalog()
        let masala = FoodItem(name: "Garam Masala", servingSize: 5, servingUnit: "g", macros: Macros(protein: 1, carbs: 2, fat: 1), micronutrients: Micronutrients(),
                              category: "Herbs & Spices", source: .usda, dataType: .branded, tags: [])
        #expect(RecipeSeasonings.isSeasoning(masala, amount: .volume(5)) && !RecipeSeasonings.isSeasoning(masala, amount: .packed), "whatever aisle it is filed in")
        let salt = FoodItem(name: "Salt, table", servingSize: 100, servingUnit: "g", macros: .zero, micronutrients: Micronutrients(), category: "Spices and Herbs", source: .usda,
                            dataType: .srLegacy, tags: [])
        #expect(RecipeSeasonings.isSeasoning(salt, amount: .packed), "salt and plain herbs never leave the totals low")
        for line in ["1 bunch fresh sage", "1/2 cup sage leaves", "1/4 cup fresh oregano", "1 cup dried celery"] {
            #expect(Self.bound(line, in: catalog).food == nil && Self.estimate(line, in: catalog) == nil, "\(line)")
        }
    }

    @Test func aBrandIsMetAsItIsWritten() throws {
        let catalog = try Self.catalog()
        for line in ["1 tsp Kinder's The Blend", "1 tsp Kinder\u{2019}s The Blend", "1 tsp Peychaud's Bitters", "1 tsp Dan-O's Seasoning", "1 tsp Slap Ya Mama", "1 tsp Emeril's Essence",
                     "1 tsp Zatarain's Crab Boil", "1 tsp Frank's Redhot Seasoning", "1 tsp Bishop's Weed", "1 tsp Tony Chachere's Original Creole Seasoning"] {
            #expect(Self.isNothing(line, in: catalog), "\(line): \(Self.bound(line, in: catalog).row.input.name)")
        }
        #expect(Self.bound("1 tsp Kinder's The Blend", in: catalog).row.input.name == "Kinder's The Blend", "the row keeps the writer's words")
    }

    @Test func aDozenRootsAreNoLeaves() {
        for (name, count) in [("galangal", 12.0), ("fresh turmeric", 12), ("dried limes", 12), ("kombu", 12), ("pho spice packets", 3), ("curry leaves", 13)] {
            #expect(!RecipeCountsNothing.amount(count, unit: "each", of: name).isLittle, "\(count) \(name)")
        }
        for (name, count) in [("galangal", 2.0), ("dried limes", 4), ("curry leaves", 12), ("star anise", 6), ("vanilla pods", 12), ("makrut lime leaves", 10)] {
            #expect(RecipeCountsNothing.amount(count, unit: "each", of: name).isLittle, "\(count) \(name)")
        }
    }

    /// The owner's answer of 2026-12-03: matcha, xanthan gum and vanilla bean by any name are the foods the first lists weigh.
    @Test func sisterWordsAreTheFoodTheFirstListsWeigh() throws {
        let catalog = try Self.catalog()
        for (words, food) in RecipeLineRereading.sisters {
            for word in words.components(separatedBy: ", ") {
                #expect(RecipeLineRereading.sister(of: word) == food && !RecipeCountsNothing.isNothing(named: word), "\(word)")
                #expect(!Self.isNothing("1 tsp \(word)", in: catalog) && !Self.isNothing("1 \(word)", in: catalog), "\(word)")
            }
        }
        for word in ["hojicha powder", "guar gum", "vanilla seed", "vanilla bean powder", "ground vanilla"] {
            #expect(Self.isNothing("1 tsp \(word)", in: catalog), "\(word): the first lists have no food of it")
        }
    }

    // MARK: - Choices, and rows of the base file

    @Test func twoChoicesShareTheirNoun() throws {
        let catalog = try Self.catalog()
        Self.expect([
            ("1 cup red or green grapes", "Grapes"), ("1 cup seedless red or green grapes", "Grapes"), ("1 cup pink or red lentils", "Lentils"), ("1 cup white or red quinoa", "Quinoa"),
            ("1 cup regular or quick oats", "oats"), ("8 oz thick or thin spaghetti", "Pasta"), ("1 red, yellow or orange bell pepper", "Peppers"), ("8 oz white or cremini mushrooms", "Mushrooms"),
            ("1 red or green jalapeno", "jalapeno"), ("1 cup white or yellow corn", "Corn"), ("1 cup butter or olive oil", "Butter"),
            ("2 tbsp creamy or crunchy peanut butter", "Peanut butter"), ("2 tbsp light or dark brown sugar", "Sugars, brown"), ("1 cup whole or 2% milk", "Milk, whole")
        ], in: catalog)
        Self.expectDoubt(["1 cup red or green grapes", "8 oz thick or thin spaghetti"], in: catalog)
        for name in ["red", "old-fashioned", "thick", "white", "seedless red"] { #expect(RecipeLineRereading.isOnlyAKind(name), "\(name) names no food") }
        for name in ["grapes", "orange", "red lentils", "cremini"] { #expect(!RecipeLineRereading.isOnlyAKind(name), "\(name)") }
    }

    @Test func aBaseRowThatWeighsComesBeforeOneThatDoesNot() throws {
        let catalog = try Self.catalog()
        for (line, says) in [("1 cup pear nectar", "Pear nectar, canned"), ("1 cup peach nectar", "Peach nectar, canned"), ("1 cup pearl barley", "Barley, pearled"),
                             ("9 oz cheese tortellini", "Tortellini, pasta with cheese filling"), ("1/4 cup bacon fat", "bacon grease"), ("1 cup prepared stuffing", "stuffing"),
                             ("1 cup meatless chicken", "Chicken, meatless"), ("1 cup no salt added tomato sauce", "no salt added"), ("2 tbsp pickled ginger", "Ginger root, pickled, canned")] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food?.name.contains(says) == true && bound.grams != nil, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
        Self.expect([("1 lb artichokes", "globe"), ("1 lb pork sirloin chops", "raw"), ("1 lb pork sirloin", "raw"), ("1 lb pork rib chops", "raw")], in: catalog)
        let chips = Self.bound("12 oz white chocolate chips", in: catalog)
        #expect(chips.food?.name.localizedCaseInsensitiveContains("white chocolate") == true, "\(chips.food?.name ?? "nothing")")
        #expect(Self.bound("1 cup white barbecue sauce", in: catalog).food?.name != "Sauce, barbecue")
    }

    // MARK: - The owner's own words

    /// The owner, 2026-12-03: gold chocolate is white chocolate, and a colour of chocolate is never lost.
    @Test func aChocolateKeepsItsColour() throws {
        let catalog = try Self.catalog()
        let white = "Candies, white chocolate"
        for line in ["100 g gold chocolate", "60 g blond chocolate", "60 g blonde chocolate", "1/2 cup blonde chocolate chips", "100 g caramelized white chocolate", "100 g caramelised white chocolate"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food?.name == white && bound.row.match == .check, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
        for line in ["60 g toasted white chocolate", "60 g roasted white chocolate", "90 g white chocolate chips", "1 white chocolate bar", "3 oz white chocolate bar", "3 oz white chocolate baking bar",
                     "3 oz white chocolate melting wafers", "3 oz white chocolate melts", "1 cup white chocolate chunks", "60 g white chocolate callets"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food?.name == white && bound.row.match == .confident, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
        Self.expect([
            ("1 cup milk chocolate chips", "milk chocolate"), ("3 oz milk chocolate bar", "milk chocolate"), ("1 cup milk chocolate chunks", "milk chocolate"), ("1 cup dark chocolate chips", "dark"),
            ("3 oz dark chocolate bar", "dark"), ("1 cup semisweet chocolate chunks", "semisweet"), ("3 oz semisweet chocolate baking bar", "semisweet")
        ], in: catalog)
        for line in ["60 g ruby chocolate", "1/2 cup ruby chocolate chips", "60 g ruby chocolate callets"] {
            #expect(Self.bound(line, in: catalog).food?.name.localizedCaseInsensitiveContains("ruby") != false, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
        #expect(Self.bound("1 cup chocolate chips", in: catalog).food?.name == "Candies, semisweet chocolate", "the owner's pick for the bare words")
        #expect(Self.bound("1 cup white chocolate chips", in: catalog).food?.name == white, "by the owner's cup of chips")
    }

    @Test func brownedButterIsButter() throws {
        let catalog = try Self.catalog()
        for (line, grams) in [("1/2 cup brown butter", 113.5), ("1/2 cup browned butter", 113.5), ("100 g unsalted browned butter", 100)] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food?.name == "Butter, salted" && bound.row.match == .check && Self.weighs(bound, grams), "\(line) binds \(bound.food?.name ?? "nothing")")
        }
    }

    @Test func aMilkPowderIsDryMilk() throws {
        let catalog = try Self.catalog()
        Self.expect([
            ("30 g nonfat dry milk powder", "Milk, dry, nonfat"), ("1/4 cup dry milk powder", "Milk, dry, nonfat"), ("1/4 cup milk powder", "Milk, dry, nonfat"), ("30 g nonfat milk powder", "Milk, dry, nonfat"),
            ("30 g skim milk powder", "Milk, dry, nonfat"), ("30 g whole milk powder", "Milk, dry, whole"), ("2 tbsp egg white powder", "Egg, white, dried")
        ], in: catalog)
    }

    /// The owner, 2026-12-03: every dried shape is the dry pasta rigatoni and penne are, cooked the cooked row.
    @Test func everyShapeOfPastaIsPasta() throws {
        let catalog = try Self.catalog()
        let dry = try #require(Self.bound("8 oz rigatoni", in: catalog).food)
        let shapes = try #require(RecipeApprovedFoods.ownWords.first { $0.words.hasPrefix("radiatori") }).words.components(separatedBy: ", ")
        #expect(shapes.count == 110)
        for shape in shapes {
            let bound = Self.bound("8 oz \(shape)", in: catalog)
            #expect(bound.food?.id == dry.id && bound.row.match == .confident, "\(shape) binds \(bound.food?.name ?? "nothing")")
        }
        for shape in ["radiatori", "orecchiette", "lumache", "fregola", "casarecce"] {
            #expect(Self.bound("8 oz \(shape) pasta", in: catalog).food?.id == dry.id, "\(shape) pasta")
            #expect(Self.bound("2 cups cooked \(shape)", in: catalog).food?.name.contains("cooked") == true, "cooked \(shape)")
        }
        #expect(Self.bound("9 oz fresh pappardelle", in: catalog).food?.name.contains("fresh") == true, "fresh pasta stays what it is")
    }

    /// The owner, 2026-12-03: however many words for its colour, taste, age or make stand before a food that is surely in the
    /// catalog, it is the food, to check.
    @Test func stackedDescribingWordsLeaveTheFood() throws {
        let catalog = try Self.catalog()
        let words = ["sweet", "mild", "mellow", "white", "red", "brown", "yellow", "aged", "young", "smooth", "rich", "organic"]
        for food in ["miso", "miso paste"] {
            let plain = try #require(Self.bound("2 tbsp \(food)", in: catalog).food)
            for first in words {
                for second in words where second != first {
                    let bound = Self.bound("2 tbsp \(first) \(second) \(food)", in: catalog)
                    #expect(bound.food?.id == plain.id || bound.food?.name.localizedCaseInsensitiveContains("miso") == true, "\(first) \(second) \(food) binds \(bound.food?.name ?? "nothing")")
                }
            }
        }
        let barley = Self.bound("2 tbsp barley miso", in: catalog)
        #expect(barley.food?.name == "Miso" && barley.row.match == .check && barley.grams != nil)
        Self.expect([
            ("2 tbsp sweet brown miso paste", "Miso"), ("2 tbsp smooth mellow tahini", "tahini"), ("8 oz young mild feta", "feta"), ("1 cup rich creamy coconut milk", "coconut milk"),
            ("2 organic sweet potatoes", "Sweet potato"), ("1 cup mild red lentils", "Lentils, pink or red"), ("1 cup hearty brown rice", "Rice, brown"), ("1 cup rich sour cream", "sour"), ("1/2 cup soft brown sugar", "Sugars, brown"),
            ("1 cup creamy black beans", "black"), ("1 cup soft white chocolate chips", "white chocolate")
        ], in: catalog)
        Self.expectDoubt(["2 tbsp sweet brown miso paste", "8 oz young mild feta", "1 cup rich creamy coconut milk"], in: catalog)
        let leaves = Self.bound("4 crisp leaves of lettuce", in: catalog)
        #expect(leaves.grams.map { $0 < 100 } ?? true, "four leaves weigh \(leaves.grams ?? 0) g of \(leaves.food?.name ?? "nothing")")
        for line in ["1 tbsp smooth butter", "1 tbsp rustic butter", "1 tbsp creamy salted butter"] {
            #expect(Self.bound(line, in: catalog).food?.name.hasPrefix("Butter") == true, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
        #expect(Self.bound("1 tbsp smooth peanut butter", in: catalog).food?.name.contains("eanut butter") == true)
        for line in ["1 cup smooth orange", "1 cup sweet tea", "2 tbsp sweet chili sauce"] {
            let name = Self.bound(line, in: catalog).food?.name ?? ""
            #expect(!name.hasPrefix("Oranges") && !name.hasPrefix("Beverages, tea, black") && !name.contains("tomato chili"), "\(line) binds \(name)")
        }
    }

    /// The owner, 2026-12-03: crispy or fried shallots are the same food as crispy fried onions, to check; shallots a line
    /// only goes on to fry are raw.
    @Test func crispyShallotsAreCrispyOnions() throws {
        let catalog = try Self.catalog()
        let onions = Self.bound("1/4 cup crispy fried onions", in: catalog)
        for line in ["1/4 cup crispy shallots", "1/4 cup fried shallots", "1/4 cup crispy fried shallots", "1/4 cup shallot crisps"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food?.id == onions.food?.id && bound.grams == onions.grams && bound.row.match != .confident, "\(line) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.row.isEstimatedAmount == onions.row.isEstimatedAmount && bound.row.original == line)
        }
        for line in ["2 shallots, sliced and fried", "2 shallots, fried until crisp", "1/4 cup sliced shallots"] {
            #expect(Self.bound(line, in: catalog).food?.name.hasPrefix("Shallots") == true, "\(line) binds \(Self.bound(line, in: catalog).food?.name ?? "nothing")")
        }
        let raw = FoodItem(name: "Shallots, raw", servingSize: 100, servingUnit: "g", macros: Macros(protein: 3, carbs: 17, fat: 0), micronutrients: Micronutrients(),
                           category: "Vegetables and Vegetable Products", source: .usda, dataType: .srLegacy, tags: [])
        let bare = FoodCatalog(source: InMemoryBundledFoodSource([raw]))
        #expect(Self.bound("2 tbsp fried shallots", in: bare).food == nil && Self.bound("2 tbsp shallots", in: bare).food?.id == raw.id, "never raw shallots, where the onions are missing")
    }

    // MARK: - Saved recipes

    /// A saved line keeps its row, a label and the grams of one: those three and nothing looser say it is an agreed weight.
    @Test func aSavedAgreedWeightIsKnownByItsRowLabelAndGrams() throws {
        let catalog = try Self.catalog()
        for line in ["1 bunch mint", "8 lasagna sheets", "1 can sweetcorn", "1 bunch scallions", "3 sprigs thyme", "1 cinnamon stick", "1 bunch parsley", "1 head garlic", "1 can black beans",
                     "1 cup black beans", "2 tbsp agave"] {
            let bound = Self.bound(line, in: catalog)
            let food = try #require(bound.food, "\(line)")
            let portion = try #require(bound.row.input.portion, "\(line) keeps its measure")
            let saved = bound.row.input.recipeLine(for: food).savingHouseholdAsGrams(using: food)
            let reopened = RecipePortionPicker.reopened(saved, foodItem: food, choices: RecipePortionPicker.choices(for: food))
            #expect(saved.householdMeasure?.label == portion.label, "\(line)")
            #expect(reopened.portion?.label == portion.label && reopened.portion?.source == portion.source, "\(line) re-opens as \(String(describing: reopened.portion)) \(reopened.unit)")
            #expect(saved.isAgreedSizeEstimate(using: food) == (portion.source == .agreedSize), "\(line)")
        }
    }

    @Test func noOtherMeasureIsCalledAnAgreedWeight() throws {
        let catalog = try Self.catalog()
        for line in ["2 slices bacon", "2 tbsp vegetable oil", "1 cup cooked chicken, diced", "2 slices prosciutto"] {
            let bound = Self.bound(line, in: catalog)
            let food = try #require(bound.food, "\(line)")
            guard bound.row.input.portion?.source != .agreedSize else { continue }
            let saved = bound.row.input.recipeLine(for: food).savingHouseholdAsGrams(using: food)
            #expect(!saved.isAgreedSizeEstimate(using: food), "\(line): the row's own measure")
        }
        let garlic = try #require(Self.bound("1 head garlic", in: catalog).food)
        #expect(RecipeAgreedSize.isAgreed(label: "head", grams: 36, for: garlic))
        for (label, grams) in [("head", 40.0), ("item", 36.0), ("bulb, large", 36.0)] {
            #expect(!RecipeAgreedSize.isAgreed(label: label, grams: grams, for: garlic), "\(label) of \(grams) g")
        }
        let onion = try #require(Self.bound("1 onion", in: catalog).food)
        #expect(!RecipeAgreedSize.isAgreed(label: "head", grams: 36, for: onion), "another row")
    }

    /// Every label and weight the list keeps is one of the table's, of the unit it is saved by.
    @Test func everyListedSizeIsTheTables() {
        let spoons = Set([RecipeUnit.cup, .tablespoon, .teaspoon].map(\.rawValue))
        for line in RecipeAgreedSizeRows.lines.split(separator: "\n") {
            let head = line.split(separator: ":")[0].split(separator: "=")
            let label = String(head[0]), grams = head.count == 2 ? Double(head[1]) ?? 0 : 0
            let noun = label == RecipePortionPicker.gramsForOneLabel ? RecipeUnit.each.rawValue : label
            let isTheTables = RecipeAgreedSize.table.contains { size in
                let nouns = size.nouns.split(separator: " ").map(String.init)
                return nouns.contains(noun) && abs(size.grams - grams) < 0.001 || (spoons.contains(label) && !spoons.isDisjoint(with: nouns))
            }
            #expect(isTheTables && grams > 0, "\(line)")
        }
    }
}
