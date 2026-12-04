// RecipeImportThirdRoundTests.swift
// FernletTests
//
// What four reviewers found wrong in the recipe import's second round (2026-12-03): kinds written after a food,
// pieces weighed as one, states a hand-picked food ignored, words taken for misspellings, cuts and fish of another
// kind, real food counted as nothing, a person's own foods, and the layers only a person may choose from. Made-up
// lines against the shipped catalog, no model.

import Foundation
import Testing
import AIContext
@testable import AIProviders
@testable import FernletDomainModel
@testable import FoodCatalog

/// The third round of the recipe importer's matching, against the shipped catalog.
struct RecipeImportThirdRoundTests {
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

    private static func weighs(_ bound: Bound, _ grams: Double) -> Bool {
        bound.grams.map { abs($0 - grams) <= grams * 0.03 } == true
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
            #expect(row.match != .confident, "\(line) is sure", sourceLocation: sourceLocation)
        }
    }

    // MARK: - Kinds written after the food

    @Test func aKindBehindACommaOrInBracketsIsRead() throws {
        let catalog = try Self.catalog()
        Self.expect([
            ("1 cup greek yogurt, nonfat", "nonfat"), ("1 cup greek yogurt (2%)", "low fat"), ("1 cup milk, skim", "nonfat"), ("1 cup milk (2%)", "2% milkfat"),
            ("1/4 cup mayonnaise, light", "light"), ("1 cup cream cheese, fat free", "fat free"), ("6 slices bacon, turkey", "turkey"),
            ("1 lb sausage, turkey", "turkey"), ("1 cup milk, almond", "almond"), ("1 cup milk (evaporated)", "evaporated"), ("2 potatoes, sweet", "sweet potato"),
            ("1 cup squash, butternut", "butternut"), ("1 cup flour (almond)", "almond"), ("1 cup rice, brown", "brown"), ("8 oz pasta, whole wheat", "whole-wheat"),
            ("8 oz salmon, smoked", "smoked"), ("1 lb turkey (ground)", "ground"), ("1 cup sugar (powdered)", "powdered"), ("1 cup corn, creamed", "creamed"),
            ("1 cup milk (I used 2%)", "2% milkfat")
        ], in: catalog)
        Self.expectDoubt(["1 cup cheese (vegan)", "1 cup mozzarella (vegan)", "1 lb chicken, rotisserie"], in: catalog)
    }

    @Test func aPreparationAfterTheFoodIsNoKind() throws {
        let catalog = try Self.catalog()
        for line in ["1 onion, finely chopped", "2 tbsp butter, melted", "1/2 cup sugar, divided", "4 cloves garlic, minced", "2 eggs, beaten",
                     "1 cup flour, plus more for dusting", "2 tbsp peanut butter (16g fat, 8g protein)"] {
            #expect(Self.bound(line, in: catalog).row.match == .confident, "\(line)")
        }
        #expect(RecipeLineKinds.said(in: "1 lb beef (90/10)", name: "beef").isEmpty, "a lean is read with the lean")
        #expect(RecipeLineKinds.said(in: "1 cup yogurt (120g, 12g protein)", name: "yogurt").isEmpty)
        #expect(RecipeLineKinds.said(in: "1 lb chicken, cut into almond-size pieces", name: "chicken").isEmpty)
    }

    // MARK: - The wrong food or piece

    @Test func groundCutsAreBeef() throws {
        let catalog = try Self.catalog()
        for line in ["1 lb ground round", "1 1/2 lb ground chuck", "500 g ground sirloin", "1 lb ground beef round"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food?.name.contains("Chicken") == false && bound.row.match == .check, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
        Self.expect([("1 lb ground round, 85% lean", "85% lean")], in: catalog)
        #expect(Self.bound("1 lb ground", in: catalog).food == nil, "ground names no food")
    }

    @Test func aPieceIsNeverOne() throws {
        let catalog = try Self.catalog()
        #expect(Self.weighs(Self.bound("1 medium cantaloupe", in: catalog), 552))
        #expect(Self.weighs(Self.bound("1 honeydew", in: catalog), 1_000))
        #expect(Self.weighs(Self.bound("1 small honeydew melon", in: catalog), 800) && Self.weighs(Self.bound("1 large honeydew melon", in: catalog), 1_320))
        let whole = Self.bound("1 watermelon", in: catalog)
        #expect(whole.grams == nil && whole.row.match == .check, "a whole one is more than a line may weigh: \(whole.grams ?? -1)")
        #expect((Self.bound("1/4 watermelon", in: catalog).grams ?? 0) > 1_000)
        #expect(Self.weighs(Self.bound("4 leaves of lettuce", in: catalog), 32) && Self.weighs(Self.bound("4 lettuce leaves", in: catalog), 32))
        #expect(Self.bound("1 broccoli", in: catalog).grams != 151, "one broccoli is no stalk")
    }

    @Test func aHandPickedFoodRespectsItsState() throws {
        let catalog = try Self.catalog()
        Self.expect([("1 cup dried milk", "Milk, dry"), ("1 cup canned milk", "evaporated"), ("1 cup frozen yogurt", "Frozen yogurt"),
                     ("1 cup dried split peas", "mature seeds, raw"), ("1 lb dried black beans", "mature seeds, raw"), ("1 cup dried mung beans", "mature seeds, raw"),
                     ("1 cup dried lentils", "Lentils, dry")], in: catalog)
        Self.expectDoubt(["1 cup dried mozzarella", "1 cup canned milk", "1 cup frozen milk"], in: catalog)
        #expect(Self.weighs(Self.bound("1 cup dried black beans", in: catalog), 194), "no drained cup on dry beans")
    }

    @Test func aShapeLeftOutMayBeAnotherFood() throws {
        let catalog = try Self.catalog()
        Self.expectDoubt(["1 cup mustard leaves", "1 cup cassava leaves", "1 cup vanilla pods", "1 lb fish balls", "1 lb chicken balls", "8 oz rice balls",
                          "2 lb salmon heads", "8 oz rice sheets"], in: catalog)
        Self.expect([("12 lasagne sheets", "Pasta"), ("12 lasagna sheets", "Pasta"), ("1 lb lasagna sheets", "Pasta")], in: catalog)
        #expect(Self.weighs(Self.bound("12 lasagne sheets", in: catalog), 276), "the owner's 23 g a sheet")
    }

    @Test func aWeightThatCountsBoneOrShellIsToCheck() throws {
        let catalog = try Self.catalog()
        Self.expectDoubt(["2 lb dungeness crab", "4 lb chicken", "1 (5-lb) roasting chicken", "2 lb chicken drumsticks", "2 lb chicken legs", "3 lb chicken leg quarters",
                          "2 lb corn on the cob", "1 lb edamame in pods", "500 g bone-in, skin-on chicken thighs"], in: catalog)
        #expect(Self.bound("1 lb chicken breast", in: catalog).row.match == .confident)
    }

    @Test func aWordWithTwoMeaningsIsNotSure() throws {
        let catalog = try Self.catalog()
        Self.expect([("1 cup amaranth", "grain, uncooked"), ("1 egg roll", "Egg roll")], in: catalog)
        Self.expectDoubt(["1 cup amaranth", "1 egg roll", "1 tsp chili"], in: catalog)
        Self.expect([("1 tbsp arrowroot", "Arrowroot flour")], in: catalog)
    }

    // MARK: - Spelling

    @Test func aWordProductsSayIsNoMisspelling() throws {
        let catalog = try Self.catalog()
        for line in ["1 cup fanta", "1 can pepsi", "1 cup special k", "1 cup wheaties", "1 cup frisee", "1 lb skate", "2 tbsp milo", "1 cup trix", "1/2 cup crisco",
                     "1 can coke", "1 cup fluff", "1 lb skate wing"] {
            let name = Self.bound(line, in: catalog).food?.name ?? ""
            let asked = line.split(separator: " ").dropFirst(2).joined(separator: " ")
            // Pepsi and Coke are the owner's cola.
            let isCola = ["pepsi", "coke"].contains(asked) && name.localizedCaseInsensitiveContains("cola")
            #expect(name.isEmpty || isCola || name.localizedCaseInsensitiveContains(asked), "\(line) binds \(name)")
        }
        Self.expect([("1 cup brocolli", "Broccoli"), ("1 lb chiken breats", "breast"), ("2 tbsp olive oli", "Oil, olive"), ("1 large onoin", "Onions"),
                     ("1 tbsp soy sause", "Soy sauce"), ("1/2 cup gruyere chese", "gruyere"), ("1/2 cup sour creme", "Cream, sour"), ("1/4 cup bleu cheese", "blue")], in: catalog)
    }

    @Test func aMisspeltWordIsComparedWithAFewWords() throws {
        let index = try Self.catalog().referenceIndex()
        let start = ContinuousClock.now
        for word in ["kochgemuse", "zwiebelringe", "pimenton", "harinadetrigo", "aubergineeeee", "xqzzvkw"] { _ = index.nearestWords(to: word, within: 2) }
        #expect(start.duration(to: .now) < .milliseconds(200), "not the whole vocabulary each")
        #expect(index.nearestWords(to: "brocolli", within: 2).contains { $0.term == "broccoli" })
        #expect(index.nearestWords(to: "ppepper", within: 1).contains { $0.term == "pepper" } && index.nearestWords(to: "nion", within: 1).contains { $0.term == "onion" })
        #expect(index.namesAFood("cisco") && !index.namesAFood("state"), "a word of a place is no food")
    }

    // MARK: - Cuts and fish

    @Test func rawBeforeCookedAndTheCutItself() throws {
        let catalog = try Self.catalog()
        Self.expect([("1 lb sea scallops", "scallop, mixed species, raw"), ("1 lb bay scallops", "scallop, mixed species, raw"), ("1 lb calamari", "frozen"), ("1 lb flounder fillets", "flatfish"),
                     ("1 lb halibut", "Atlantic and Pacific"), ("1 lb veal cutlets", "cutlet"), ("1 lb beef shank", "shank"), ("1 lb denver steak", "Denver"),
                     ("1 lb rack of lamb", "rack"), ("3 lb leg of lamb", "leg")], in: catalog)
        #expect(Self.bound("1 lb king salmon", in: catalog).food?.name.localizedCaseInsensitiveContains("liver") == false)
        for line in ["1 beyond burger", "4 veggie burgers", "4 turkey burgers"] {
            let name = Self.bound(line, in: catalog).food?.name ?? ""
            #expect(!name.contains(" bun"), "\(line) binds \(name)")
        }
    }

    // MARK: - What counts nothing

    @Test func aRealFoodBesideASeasoningCounts() throws {
        let catalog = try Self.catalog()
        for name in ["sugar & stevia", "sugar + stevia", "brown sugar and Swerve", "steak with seasoning", "lemon and pepper", "five spice sugar", "cajun brown sugar",
                     "Splenda Sugar Blend", "Truvia, Brown Sugar Blend", "za'atar brown sugar", "sugar or stevia"] {
            #expect(!RecipeFoodWording.countsNothing(name), "\(name)")
            #expect(!RecipeSeasonings.isSeasoning(named: name), "\(name) would hide that the totals are low")
            let line = ParsedIngredientLine(quantity: 1, unit: "cup", name: name, unitReading: .stated)
            #expect(RecipeWebImporter.estimatedMacros(for: line, catalog: catalog) != .zero, "\(name)")
        }
        for name in ["Swerve confectioners", "confectioners Swerve", "granulated sugar substitute", "zero calorie sweetener", "stevia and monk fruit", "Old Bay seasoning",
                     "five spice powder", "Tony Chachere's", "Lakanto monkfruit sweetener"] {
            #expect(RecipeFoodWording.countsNothing(name) && RecipeSeasonings.isSeasoning(named: name), "\(name): one rule for both")
        }
    }

    // MARK: - The person's own foods

    private static func own(_ name: String, kilocalories: Int = 30) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 10, carbs: kilocalories, fat: 1), micronutrients: Micronutrients(),
                 category: "Custom", source: .manual, tags: [])
    }

    @Test func theirOwnFoodComesBeforeThePicks() throws {
        let catalog = try Self.catalog()
        let mine = ["Greek yogurt", "Rice", "Truvia"].map { Self.own($0) }
        catalog.setUserItems(mine)
        for (line, food) in zip(["1 cup greek yogurt", "200 g rice", "100 g truvia"], mine) {
            #expect(Self.bound(line, in: catalog).food?.id == food.id, "\(line)")
        }
        #expect(Self.bound("200 g uncooked rice", in: catalog).row.match != .noMatch)
    }

    @Test func anEmptyFoodOfTheirsIsNoAnswer() throws {
        let catalog = try Self.catalog()
        var saved: [FoodItem] = []
        let empty = CustomIngredientUpsert.resolve(ingredient: ManualRecipeIngredientInput(name: "chiken thighs"), in: &saved, verifiedAt: .now)
        #expect(empty.isCustomIngredientWithoutNutrition)
        catalog.setUserItems([empty])
        #expect(Self.bound("500 g chiken thighs", in: catalog).food?.id != empty.id)
    }

    @Test func aRememberedAnswerOfAnotherStateIsToCheck() throws {
        let catalog = try Self.catalog()
        let cooked = try #require(UUID(uuidString: "00000000-0000-5000-8000-000000168878"))
        catalog.setSearchAliases(["rice": cooked])
        let rice = Self.bound("2 cups uncooked rice", in: catalog)
        #expect(rice.food?.id == cooked && rice.row.match == .check, "their answer, in another state")
    }

    // MARK: - Agreed weights

    @Test func anAgreedWeightIsAnEstimateAndNotTheirOwnSize() throws {
        let catalog = try Self.catalog()
        for line in ["1 head garlic", "8 baby potatoes", "1 can black beans", "1 bag tortilla chips"] {
            let bound = Self.bound(line, in: catalog)
            let food = try #require(bound.food)
            #expect(bound.row.isEstimatedAmount && bound.row.match == .check && bound.row.input.portion?.source == .agreedSize, "\(line)")
            let saved = bound.row.input.recipeLine(for: food).savingHouseholdAsGrams(using: food)
            #expect(saved.isAgreedSizeEstimate(using: food), "\(line) is still an estimate once saved")
            let reopened = RecipePortionPicker.reopened(saved, foodItem: food, choices: RecipePortionPicker.choices(for: food))
            #expect(reopened.portion?.source == .agreedSize, "\(line) is no size of the person's: \(String(describing: reopened.portion?.source))")
        }
    }

    @Test func aContainerWeighsTheSameInEitherWordOrder() throws {
        let catalog = try Self.catalog()
        for food in ["spinach", "shrimp"] {
            let before = Self.bound("1 pouch \(food)", in: catalog), after = Self.bound("1 \(food) pouch", in: catalog)
            #expect(before.grams == nil && after.grams == nil, "\(food): a bag's weight is no pouch's")
        }
        #expect(Self.weighs(Self.bound("2 pouches microwave rice", in: catalog), 500), "the owner wrote pouch for it")
        #expect(Set(RecipeFoodWords.containerWords.keys).isDisjoint(with: RecipeCountNoun.otherWords.keys), "one table")
    }

    // MARK: - The unreviewed estimate, and the layers

    @Test func theUnreviewedEstimateWeighsAsTheReviewedImport() throws {
        let catalog = try Self.catalog()
        for line in ["1 (15 oz) can black beans, drained and rinsed", "2 cans (400 g each) chickpeas, drained"] {
            let reviewed = Self.bound(line, in: catalog)
            let parsed = try #require(RecipeWebImporter.parseIngredientLine(line))
            let estimate = try #require(RecipeWebImporter.lineEstimate(for: parsed, written: line, catalog: catalog))
            let food = try #require(reviewed.food)
            let conversion = try #require(reviewed.row.input.recipeLine(for: food).servingConversion(using: food))
            #expect(abs(estimate.macros.carbs - conversion.scaledMacros(for: food).carbs) <= 1 && estimate.isEstimated, "\(line)")
        }
    }

    /// A leaf is no root, a counted fruit's juice is its own, a survey row of beans is cooked, and a dip's own name is a dip.
    @Test func aFoodIsItsOwnPartAndForm() throws {
        let catalog = try Self.catalog()
        let sweetPotatoes = Self.bound("2 cups sweet potatoes, cooked", in: catalog)
        #expect(sweetPotatoes.food?.name.contains("leaves") == false && Self.weighs(sweetPotatoes, 656), "\(sweetPotatoes.food?.name ?? "nothing")")
        let juice = Self.bound("2 oranges, juiced", in: catalog)
        #expect(juice.food?.name.hasPrefix("Orange juice, raw") == true && Self.weighs(juice, 172), "\(juice.food?.name ?? "nothing")")
        Self.expectDoubt(["1 lb black eyed peas", "1 cup tzatziki", "8 sprays olive oil"], in: catalog)
        Self.expect([("8 sprays olive oil", "olive")], in: catalog)
    }

    /// The owner's decision of 2026-12-03: a layer's row that is not bare for the words, a regional food or a pick answers only
    /// when nothing else does, and is one to check. Changing the setting is the owner's call, so it is pinned.
    @Test func otherLayerRowsAnswerLastAndToCheck() throws {
        #expect(RecipeLayerRule.setting == .othersLast)
        let catalog = try Self.catalog()
        for line in ["1 ham hock", "2 cups special k cereal", "1 lb arctic char", "1/2 cup crushed pork rinds", "1 lb carnitas", "1 cup emmental"] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food?.dataType == .supplementalReference && bound.row.match == .check, "\(line) binds \(bound.food?.name ?? "nothing")")
        }
        // A layer's row is sure only when it is bare for the words, or the owner picked it.
        let bare = ["1 grapefruit", "1 papaya", "1 jicama", "1 cup guacamole", "1 cup trail mix", "1 cup coleslaw"]
        for line in bare + ["1 400g can lentils", "1 cup cooked corn", "1 package smoked salmon", "1 lb flounder fillets", "1 lb king salmon", "1 cup asiago",
                            "1 cup consomme", "1 lb lamb leg", "1 can cheddar cheese soup", "1 cup coffee", "8 oz string cheese", "1 tbsp sprinkles"] {
            let bound = Self.bound(line, in: catalog)
            guard let food = bound.food, food.dataType == .supplementalReference, bound.row.match == .confident else {
                #expect(!bare.contains(line), "\(line) is a bare row's own words: \(bound.food?.name ?? "nothing")")
                continue
            }
            let parsed = RecipeWebImporter.parseIngredientLine(line)
            let words = RecipeFoodMatcher.contentWords(parsed?.name ?? ""), name = FoodItemSearch.normalized(food.name)
            let isBare = RecipeLayerRule.readings(of: words, states: parsed?.states ?? []).contains {
                $0.plainness.level(of: food, nameTokens: Set(FoodWordStem.words(in: name)), normalizedName: name) >= FoodPlainness.bareFloor
            }
            let isPick = RecipeFoodWording.entries.contains { $0.target == .row(food.id) }
            #expect(bare.contains(line) ? isBare && !isPick : isPick || isBare, "\(line) is sure of \(food.name)")
        }
        #expect(Self.bound("1 lb king salmon", in: catalog).food?.name.contains("Indigenous") == false, "a row of the base answers first")
        let estimate = RecipeWebImporter.parseIngredientLine("1 ham hock").flatMap { RecipeWebImporter.lineEstimate(for: $0, written: "1 ham hock", catalog: catalog) }
        #expect(estimate == nil, "nobody checks the web estimate")
    }

    // MARK: - Beans by the pound

    /// The owner's decision of 2026-12-03.
    @Test func beansByThePoundAreDry() throws {
        let catalog = try Self.catalog()
        for (line, says) in [("1 lb black beans", "Beans, black, mature seeds, raw"), ("500 g chickpeas", "Chickpeas"), ("8 oz kidney beans", "Beans, kidney"),
                             ("1 lb black eyed peas", "Cowpeas"), ("1 kg pinto beans, soaked overnight", "Beans, pinto"), ("250 g white beans", "Beans, ")] {
            let bound = Self.bound(line, in: catalog)
            #expect(bound.food.map(RecipeDryPulses.isDry) == true && bound.food?.name.hasPrefix(says) == true, "\(line) binds \(bound.food?.name ?? "nothing")")
            #expect(bound.row.match == .check, "\(line)")
        }
        for line in ["1 cup black beans", "1 can black beans", "1 (15 oz) can black beans", "400 g tinned chickpeas", "1 lb cooked black beans", "500 g chickpeas, drained",
                     "200 g chickpeas", "4 oz black beans", "1 lb green beans", "1 lb baked beans", "1 lb frozen peas"] {
            #expect(Self.bound(line, in: catalog).food.map(RecipeDryPulses.isDry) != true, "\(line)")
        }
        let parsed = try #require(RecipeWebImporter.parseIngredientLine("1 lb black beans"))
        let estimate = try #require(RecipeWebImporter.lineEstimate(for: parsed, written: "1 lb black beans", catalog: catalog))
        #expect(estimate.macros.carbs > 250, "the web estimate weighs them as the reviewed import does")
    }
}
