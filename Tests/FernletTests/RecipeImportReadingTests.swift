// RecipeImportReadingTests.swift
// FernletTests
//
// How an imported recipe's lines are READ (2026-12-03), whatever they came from: a caption with its line
// breaks, one that lost them, pasted text, a page's list, a picture's words. What a line then binds in the
// catalog is RecipeImportWeighingTests' business.
//
// The owner's own posts and an audit of 1,600 lines and 144 captions found the faults; every text here is
// made up in their shapes, and none is a creator's. The model is not run.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import AIProviders

struct RecipeImportReadingTests {
    private static let english = InputLanguages([.english])

    // MARK: - Reading helpers

    /// What one line under an ingredients heading reads as: "2 cup|flour", one for each food it names.
    private static func readings(_ line: String) -> [String] {
        let draft = PastedRecipeReader.readLineByLine("Soup\nIngredients:\n" + line, languages: english)
        return (draft?.ingredients ?? []).map { reading in
            let amount = reading.quantity.map { RecipeLineAmounts.text(of: $0) } ?? "-"
            return "\(amount) \(reading.unit ?? "-")|\(reading.food)"
        }
    }

    private static func parsed(_ line: String) throws -> ParsedIngredientLine {
        try #require(RecipeWebImporter.parseIngredientLine(line, languages: english), "\(line) no longer parses")
    }

    private static func expect(_ lines: [(String, String)]) {
        for (line, expected) in lines { #expect(readings(line) == [expected], "\(line) reads \(readings(line))") }
    }

    private static func lined(_ caption: String) -> [String] {
        RecipePostCaption.lines(fromRunOn: caption, languages: english).components(separatedBy: "\n")
    }

    private static func draft(_ text: String) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: english))
    }

    private static func captionDraft(_ caption: String) throws -> PastedRecipeDraft {
        try draft(RecipePostCaption.lines(fromRunOn: caption, languages: english))
    }

    /// A caption as the phone page gives it: one line, its breaks a space.
    private static func runOn(_ caption: String) -> String {
        caption.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    // MARK: - Amounts

    @Test func numberWordsAndHedgesAreAmounts() {
        Self.expect([
            ("a cup of flour", "1 cup|flour"), ("half a cup of butter", "0.5 cup|butter"), ("a half cup of butter", "0.5 cup|butter"),
            ("half an onion, chopped", "0.5 serving|onion"), ("half lemon", "0.5 serving|lemon"), ("quarter cup olive oil", "0.25 cup|olive oil"),
            ("three quarters of a cup of milk", "0.75 cup|milk"), ("one onion, diced", "1 serving|onion"), ("two eggs", "2 serving|eggs"),
            ("three cloves of garlic", "3 each|garlic"), ("a dozen eggs", "12 serving|eggs"), ("2 dozen eggs", "24 serving|eggs"),
            ("couple of cloves garlic", "2 each|garlic"), ("a few cloves of garlic", "3 each|garlic"), ("several cloves garlic", "4 each|garlic"),
            ("about 2 cups flour", "2 cup|flour"), ("approx 200g chicken breast", "200 g|chicken breast"), ("roughly 1 tbsp oil", "1 tbsp|oil"),
            ("4ish cloves garlic", "4 each|garlic"), (".5 oz lime juice", "0.5 oz|lime juice"), ("1-1/2 cups flour", "1.5 cup|flour"),
            ("1 and a half cups flour", "1.5 cup|flour"), ("1/2 an onion", "0.5 serving|onion"), ("2x eggs", "2 serving|eggs"), ("x2 eggs", "2 serving|eggs"),
            ("6-8 fresh mint leaves", "6 leaf|mint"), ("4–6 chicken thighs", "4 serving|chicken thighs"), ("200g to 250g pasta", "200 g|pasta"),
            ("one to two cups milk", "1 cup|milk"), ("can of black beans", "1 can|black beans")
        ])
        // A number word that counts nothing stays in the name.
        #expect(Self.readings("half and half") == ["- -|half and half"])
        #expect(Self.readings("1 tsp five spice powder") == ["1 tsp|five spice powder"])
        // Before any heading a number word opens prose as often as an amount.
        #expect(PastedRecipeReader.readLineByLine("Two old favorites, made lighter", languages: Self.english) == nil)
        #expect(PastedRecipeReader.readLineByLine("One pot pasta\nA few of my favourite things", languages: Self.english) == nil)
    }

    @Test func aMeasuresFillingAndAnotherSpellingOfItsUnitAreReadPast() {
        Self.expect([
            ("1 heaping cup shredded cheese", "1 cup|cheese"), ("1 heaped tbsp flour", "1 tbsp|flour"), ("1 scant cup milk", "1 cup|milk"),
            ("1 rounded tablespoon peanut butter", "1 tbsp|peanut butter"), ("1/2 cup packed brown sugar", "0.5 cup|brown sugar"),
            ("⅓ cup loosely packed basil leaves", "0.3333 cup|basil"),
            ("2 T butter", "2 tbsp|butter"), ("1 t salt", "1 tsp|salt"), ("2 tbs oil", "2 tbsp|oil"), ("1 Tblsp oil", "1 tbsp|oil"), ("2 c flour", "2 cup|flour"),
            ("1/4 c. oil", "0.25 cup|oil"), ("200 gr flour", "200 g|flour"), ("200 grms rice", "200 g|rice"), ("2 kilos potatoes", "2 kg|potatoes"),
            ("2# ground beef", "2 lb|ground beef"), ("1 pint cherry tomatoes", "2 cup|cherry tomatoes"), ("1 quart stock", "4 cup|stock"),
            ("1 gallon milk", "16 cup|milk"), ("20 cc oil", "20 ml|oil"), ("1 lg onion", "1 each|onion"),
            ("2 tablspoons butter", "2 tbsp|butter"), ("1 tabelspoon oil", "1 tbsp|oil"), ("1 teasppon salt", "1 tsp|salt"), ("2 cpus rice", "2 cup|rice"),
            ("2 tbps butter", "2 tbsp|butter"), ("1 thsp oil", "1 tbsp|oil")
        ])
        #expect(Self.readings("1 T-bone steak") == ["1 serving|T-bone steak"], "a hyphen makes the letter part of a name")
        // Real words near a unit's are never one.
        #expect(Self.readings("2 rounds bread") == ["2 serving|rounds bread"] && Self.readings("2 cuts beef") == ["2 serving|cuts beef"])
    }

    @Test func aPackageThatStatesItsSizeIsThatMuch() throws {
        Self.expect([
            ("1 (15 oz) can black beans", "15 oz|black beans"), ("1 15-oz can black beans", "15 oz|black beans"), ("15 oz can black beans", "15 oz|black beans"),
            ("2 (15oz) cans black beans", "30 oz|black beans"), ("2 x 400g tins chopped tomatoes", "800 g|tomatoes"), ("1 can (14 oz) coconut milk", "14 oz|coconut milk"),
            ("1 can black beans (15 oz)", "15 oz|black beans"), ("2 (6 oz) chicken breasts", "12 oz|chicken breasts"), ("2 6oz salmon fillets", "12 oz|salmon fillets"),
            ("one 8oz block cream cheese", "8 oz|cream cheese"), ("8oz block of cheddar", "8 oz|cheddar"), ("16 oz box spaghetti", "16 oz|spaghetti"),
            ("1 x 400g/14oz tin chopped tomatoes", "400 g|tomatoes"), ("1 scoop (30g) protein powder", "30 g|protein powder")
        ])
        #expect(try Self.parsed("1 (15 oz) can black beans").states == [.canned])
        #expect(try Self.parsed("2 x 400g tins chickpeas, drained and rinsed").states == [.canned, .drained])
        #expect(try Self.parsed("12 oz can beer").states.isEmpty, "a drink's can only holds it")
        #expect(try Self.parsed("1 1/2 lb ground beef").quantity == 1.5, "a fraction is no package of half a pound")
    }

    @Test func aCountedThingIsItsNounBeforeOrAfterItsFood() throws {
        Self.expect([
            ("1 head garlic", "1 head|garlic"), ("1 large head of cauliflower", "1 head|cauliflower"), ("2 stalks celery", "2 stalk|celery"), ("2 celery stalks", "2 stalk|celery"),
            ("1 stick celery, sliced", "1 stalk|celery"), ("2 celery ribs, diced", "2 rib|celery"), ("10 asparagus spears", "10 spear|asparagus"),
            ("2 ears corn", "2 ear|corn"), ("3 sage leaves", "3 leaf|sage"), ("3 thyme sprigs", "3 sprig|thyme"), ("2 sprigs fresh rosemary", "2 sprig|rosemary"),
            ("1 bunch cilantro", "1 bunch|cilantro"), ("2 salmon fillets", "2 fillet|salmon"), ("4 bacon strips", "4 strip|bacon"), ("4 rashers bacon", "4 rasher|bacon"),
            ("1 can coconut milk", "1 can|coconut milk"), ("1 packet taco seasoning", "1 packet|taco seasoning"), ("1 pkg cream cheese", "1 package|cream cheese"),
            ("1 small can tomato paste", "1 can|tomato paste"), ("2 garlic cloves", "2 each|garlic"), ("5 garlic cloves minced", "5 each|garlic"),
            ("3 large cloves garlic", "3 each|garlic"), ("1 fat garlic clove, grated", "1 each|garlic"), ("1 inch piece of ginger", "1 piece|ginger"),
            ("a thumb-sized piece of ginger, peeled", "1 piece|ginger"), ("a 2-inch piece of ginger", "2 piece|ginger"), ("2 medium-size potatoes", "2 serving|potatoes")
        ])
        #expect(try Self.parsed("1 head garlic").unitReading == .countNoun(.head))
        #expect(try Self.parsed("1 can of coconut milk").unitReading == .countNoun(.can))
        // Words that only open a food's own name.
        for line in ["1 stick butter", "2 strip steaks", "2 bay leaves", "2 filet mignon"] {
            if case .countNoun = try Self.parsed(line).unitReading { Issue.record("\(line) counts no noun") }
        }
        // Slips a spelling check cannot see.
        Self.expect([("4 garlic gloves", "4 each|garlic"), ("2 gloves of garlic, minced", "2 each|garlic"), ("1 cup all purpose flower", "1 cup|all purpose flour"),
                     ("1 tsp garlic power", "1 tsp|garlic powder"), ("2 leaks", "2 serving|leeks")])
    }

    @Test func aSecondAmountOfTheSameFoodStandsBesideTheFirst() throws {
        let cases: [(line: String, quantity: Double, unit: String, name: String, alternate: RecipeLineMeasure)] = [
            ("200g/7oz chicken breast", 200, "g", "chicken breast", .init(quantity: 7, unit: "oz")),
            ("1 cup / 240ml milk", 1, "cup", "milk", .init(quantity: 240, unit: "ml")),
            ("1 cup (125 g) flour", 1, "cup", "flour", .init(quantity: 125, unit: "g")),
            ("100g (1 cup) rice", 100, "g", "rice", .init(quantity: 1, unit: "cup")),
            ("2 chicken breasts (about 1 lb)", 2, "serving", "chicken breasts", .init(quantity: 1, unit: "lb")),
            ("2 chicken breasts (6 oz each)", 2, "serving", "chicken breasts", .init(quantity: 12, unit: "oz")),
            ("1 medium cabbage (about 1½ lb / 650-700 g), shredded", 1, "each", "cabbage", .init(quantity: 1.5, unit: "lb")),
            ("1/4 cup Honey (4 1/4 ish tbsp)", 0.25, "cup", "Honey", .init(quantity: 4.25, unit: "tbsp"))
        ]
        for expected in cases {
            let line = try Self.parsed(expected.line)
            #expect(abs(line.quantity - expected.quantity) < 1e-9 && line.unit == expected.unit && line.name == expected.name, "\(expected.line): \(line)")
            #expect(line.alternate == expected.alternate, "\(expected.line): \(String(describing: line.alternate))")
        }
        #expect(try Self.parsed("110g cornstarch (some is left over - about 20g goes in)").alternate == nil, "a note that says an amount in passing")
        // Added when both are volumes or both masses; with a food between they are two foods.
        Self.expect([("1 cup + 2 tbsp flour", "1.125 cup|flour"), ("¾ cup olive oil + 2 tablespoons", "0.875 cup|olive oil"), ("2 tbsp + 1 tsp taco seasoning", "2.3333 tbsp|taco seasoning"), ("1 lb 4 oz ground pork", "1.25 lb|ground pork")])
        #expect(Self.readings("2 tbsp butter + 1 tbsp oil") == ["2 tbsp|butter", "1 tbsp|oil"])
    }

    @Test func anAmountAfterItsFoodIsItsAmount() {
        Self.expect([
            ("Flour - 2 cups", "2 cup|Flour"), ("Flour: 2 cups", "2 cup|Flour"), ("Flour 2 cups", "2 cup|Flour"), ("Garlic – 4 cloves", "4 each|Garlic"),
            ("Chicken breast, 2 lbs", "2 lb|Chicken breast"), ("Eggs: 3", "3 serving|Eggs"), ("Eggs x2", "2 serving|Eggs"), ("eggs x 3", "3 serving|eggs"), ("Butter 50g", "50 g|Butter"),
            ("Pepper, a pinch", "1 pinch|Pepper"), ("Chili Oil, a dash", "1 dash|Chili Oil"), ("Rapeseed Oil, ¾ tsp (for frying)", "0.75 tsp|Rapeseed Oil"),
            ("Onion – 1 medium, chopped", "1 each|Onion"), ("Garlic cloves: 4", "4 each|Garlic"), ("chicken breast 200g - 46g protein", "200 g|chicken breast")
        ])
        #expect(RecipeTrailingAmount.first("Serves 4", languages: Self.english) == nil && RecipeTrailingAmount.first("Protein: 40g", languages: Self.english) == nil)
        #expect(RecipeTrailingAmount.first("Step 2", languages: Self.english) == nil && RecipeTrailingAmount.first("Farina 00", languages: Self.english) == nil)
        #expect(RecipeTrailingAmount.first("Circa 2012", languages: Self.english) == nil)
        // A list that does it throughout needs no heading, and runs on as well as it breaks.
        let list = "Sticky tofu\nTofu 400g\nGarlic - 4 cloves\nSoy sauce: 3 tbsp\nHoney - 2 tbsp\nMethod\nFry the tofu until golden."
        let headed = list.replacingOccurrences(of: "tofu\nTofu", with: "tofu\nIngredients:\nTofu")
        for text in [list, headed, RecipePostCaption.lines(fromRunOn: Self.runOn(headed), languages: Self.english)] {
            let foods = PastedRecipeReader.readLineByLine(text, languages: Self.english)?.ingredients.map(\.food)
            #expect(foods == ["Tofu", "Garlic", "Soy sauce", "Honey"], "\(text): \(String(describing: foods))")
        }
    }

    @Test func aMeasureByEyeAJuiceAndAZestAreRead() throws {
        Self.expect([
            ("Pinch table salt (to taste)", "1 pinch|table salt"), ("pinch salt", "1 pinch|salt"), ("Dash Of White Pepper", "1 dash|White Pepper"),
            ("drizzled of sesame oil", "1 drizzle|sesame oil"), ("a healthy dollop of cream", "1 dollop|cream"), ("a splash of white wine to deglaze", "1 splash|white wine"),
            ("Few sprigs of rosemary", "3 sprig|rosemary"), ("few drops vanilla extract", "3 dash|vanilla extract"),
            ("juice of 1 orange", "1 each|orange juice"), ("juice from 1/2 lemon", "0.5 each|lemon juice"), ("1/2 lemon, juiced", "0.5 each|lemon juice"),
            ("Juice of half a lime", "0.5 each|lime juice"), ("zest of 1 orange", "1 each|orange zest")
        ])
        #expect(try Self.parsed("juice of 1 orange").unitReading == .bareCount, "the fruit is counted, and the juice's own row weighs one")
        #expect(Self.readings("Zest and juice of 1 lemon") == ["1 each|lemon zest", "1 each|lemon juice"])
        #expect(SubjectiveMeasure.reading(of: "pinch salt") == nil, "outside a list the word is a verb")
    }

    // MARK: - The food's name

    @Test func theFoodIsNamedWithoutItsPreparationAndNotes() {
        let named: [(String, String)] = [
            ("1 cup finely grated pecorino", "pecorino"), ("1 tbsp freshly grated ginger", "ginger"), ("2 tbsp butter divided", "butter"), ("1 onion chopped", "onion"),
            ("650g Cubed Boneless & Skinless Turkey Thigh (raw weight)", "Turkey Thigh"), ("1/4 cup cold butter, cubed", "butter"), ("4 tbsp butter room temperature", "butter"),
            ("2 tbsp olive oil plus more for drizzling", "olive oil"), ("1/4 cup cilantro + more for serving", "cilantro"), ("1 tbsp vinegar, or to taste", "vinegar"),
            ("1 cup stock to deglaze the pan", "stock"), ("1 cup flour for dredging", "flour"), ("2 tbsp butter #shopname", "butter"), ("1 cup @dairyname milk", "milk"),
            ("1 cup flour https://example.com/x", "flour"), ("1 cup flour*", "flour"), ("*optional 1 tbsp butter", "butter"), ("1 tbsp oil - 120 calories", "oil"),
            ("200g chicken breast - 46g protein", "chicken breast"), ("3 ripe bananas - the spottier the better", "bananas"), ("1 tbsp oil (I used the good one", "oil"),
            ("8oz Corner Shop's smoked cheddar cheese", "smoked cheddar cheese"), ("1 cup confectioner's sugar", "confectioner's sugar"),
            ("1 carton of low-fat, unsweetened almond milk", "almond milk"), ("2 tbsp cracked black pepper", "black pepper"), ("1/4 cup hot water", "water"),
            // Words that are the food stay.
            ("1 lb ground beef", "ground beef"), ("1 cup crushed tomatoes", "crushed tomatoes"), ("1 cup whole milk", "whole milk"), ("1 cup brown sugar", "brown sugar"),
            ("1/4 cup sun-dried tomatoes", "sun-dried tomatoes"), ("2 tsp red pepper flakes", "red pepper flakes"), ("1 tsp ground ginger", "ground ginger"),
            ("1 cup hot sauce", "hot sauce"), ("500g minced beef", "minced beef"), ("1 cup shredded wheat", "shredded wheat"), ("1 cup 2% milk", "2% milk"),
            // A lean ratio stays with its meat, wherever it stands.
            ("1 lb ground beef, 80/20", "ground beef 80/20"), ("1 lb ground turkey (93/7)", "ground turkey 93/7"), ("1 lb 93% lean ground beef", "93% lean ground beef"),
            // The first of a choice, with the noun the two share.
            ("5 oz fontina or Swiss cheese", "fontina cheese"), ("750ml veg or fish stock", "veg stock"), ("1 lb ground beef or turkey", "ground beef"),
            ("2 tbsp butter or olive oil", "butter"), ("1 lb flank or skirt steak", "flank steak"), ("120g Cornflour/Cornstarch", "Cornflour"), ("1 tbsp tamari or soy sauce", "tamari"), ("100g soft butter", "butter"), ("1 cup of your favorite salsa", "salsa")
        ]
        for (line, name) in named {
            let food = Self.readings(line).first?.split(separator: "|").last.map(String.init)
            #expect(food == name, "\(line) names \(food ?? "nothing")")
        }
        for (line, food) in [("I added more ground cumin", "ground cumin"), ("Fresh cilantro (optional)", "cilantro"), ("enough oil to fry", "oil"),
                             ("Salt – to taste", "Salt"), ("More cheddar", "cheddar"), ("optional: cilantro", "cilantro"), ("EV olive oil", "EV olive oil")] {
            #expect(Self.readings(line) == ["- -|\(food)"], "\(line) reads \(Self.readings(line))")
        }
    }

    @Test func whatALineSaysOfItsFoodsStateIsKeptBesideTheName() throws {
        let cases: [(String, Set<RecipeFoodState>)] = [
            ("2 cups cooked rice", [.cooked]), ("1 cup rice, uncooked", [.uncooked]), ("320g pasta (dry weight)", [.dry]), ("1 tsp dried basil", [.dried]),
            ("700g chicken (raw weight)", [.raw]), ("2 tbsp butter, melted", [.melted]), ("1 bag frozen peas", [.frozen]), ("1 can corn, drained", [.canned, .drained]),
            ("1 tbsp fresh dill", [.fresh]), ("1 cup flour", []), ("1 cup dry white wine", []), ("1/4 cup sun-dried tomatoes", []), ("1 chicken, patted dry", []), ("150g noodles, cooked according to the packet", [])
        ]
        for (line, states) in cases {
            let read = try Self.parsed(line).states
            #expect(read == states, "\(line): \(read)")
        }
    }

    // MARK: - Several foods on one line

    @Test func aLineThatNamesSeveralFoodsIsEachOfThem() {
        let cases: [(String, [String])] = [
            ("Salt & pepper as needed", ["- -|Salt", "- -|pepper"]), ("S&P", ["- -|Salt", "- -|Pepper"]), ("Salt/pepper", ["- -|Salt", "- -|Pepper"]),
            ("Salt, pepper, dried Greek herbs", ["- -|Salt", "- -|pepper", "- -|Greek herbs"]), ("salt, pepper, garlic powder & paprika", ["- -|salt", "- -|pepper", "- -|garlic powder", "- -|paprika"]),
            ("Herbs: Dill and tarragon", ["- -|Dill", "- -|tarragon"]), ("1 tsp each salt, pepper and paprika", ["1 tsp|salt", "1 tsp|pepper", "1 tsp|paprika"]),
            ("1 tsp salt and 1/2 tsp pepper", ["1 tsp|salt", "0.5 tsp|pepper"]), ("1 Tsp Salt, 1/4 Tsp Celery Seed, 2 Tsp Sweet Paprika", ["1 tsp|Salt", "0.25 tsp|Celery Seed", "2 tsp|Sweet Paprika"]),
            ("1 tsp curry powder and 2 tsp mustard seeds", ["1 tsp|curry powder", "2 tsp|mustard seeds"]), ("a pinch of salt and cumin", ["1 pinch|salt", "1 pinch|cumin"]),
            ("1 red and 1 green bell pepper", ["1 serving|red bell pepper", "1 serving|green bell pepper"]), ("2 large eggs plus 1 yolk", ["2 each|eggs", "1 serving|egg yolk"]),
            ("4 cups stock, salt, pepper, lemon juice", ["4 cup|stock", "- -|salt", "- -|pepper", "- -|lemon juice"]),
            ("1/2 cup mozzarella and parmesan", ["0.25 cup|mozzarella", "0.25 cup|parmesan"])
        ]
        for (line, expected) in cases { #expect(Self.readings(line) == expected, "\(line) reads \(Self.readings(line))") }
        // One food, however its line is worded.
        for line in ["1 cup mac and cheese", "1 cup half and half", "1 bag salt and vinegar chips", "1 cup sweet and sour sauce", "chicken, boneless and skinless",
                     "1 onion, peeled and diced", "3 eggs, 2 beaten", "1 can beans, 15 oz", "Butter, softened", "Parmesan, for serving", "2 tbsp black and white sesame"] {
            #expect(Self.readings(line).count == 1, "\(line) reads \(Self.readings(line))")
        }
    }

    /// Each share is that food's own part of the line, and reads the same again.
    @Test func aSharesOwnWordsReadTheSameAgain() throws {
        let text = "Soup\nIngredients:\n1 tsp each salt and paprika\n2 tbsp butter + 1 tbsp oil\n1 (15 oz) can beans\n2 celery stalks\n1 cup + 2 tbsp flour\njuice of half a lemon\n5 garlic cloves minced"
        let draft = try Self.draft(text)
        #expect(draft.ingredients.map(\.original).prefix(4) == ["1 tsp salt", "1 tsp paprika", "2 tbsp butter", "1 tbsp oil"])
        for line in draft.ingredients {
            let again = try Self.parsed(line.original)
            #expect(again.quantity == line.quantity && again.unit == line.unit && again.name == line.food, "\(line.original): \(again)")
            let composed = "\(RecipeLineAmounts.text(of: again.quantity)) \(again.unit) \(again.name)"
            #expect(try Self.parsed(composed).name == again.name, "\(composed) reads back")
        }
    }

    // MARK: - A caption that has its lines

    @Test func aCaptionWithItsLinesIsNotCutApart() {
        let lines = [
            "Weeknight beans", "Ingredients:", "1 (15 oz) can black beans", "1 cup (240ml) milk", "2 cups (240g) flour", "1 stick (1/2 cup) butter", "650g Cubed Boneless Turkey Thigh",
            "110g cornflour (some is left over - roughly 20g - 35g goes in)", "250ml Fat Free Natural Yogurt (the thick one)", "1 lb 93% lean ground beef", "1 cup 2% milk",
            "Flour - 2 cups", "juice of 1 lime", "Method:", "Fry 2 tbsp oil and 1 tsp cumin, then add 3 tomatoes and cook 5 minutes."
        ]
        #expect(Self.lined(lines.joined(separator: "\n")) == lines)
        let tagged = Self.lined("Beans\nIngredients: 1 can beans\n2 cups rice\n\n#beans #dinner")
        #expect(tagged == ["Beans", "Ingredients:", "1 can beans", "2 cups rice"], "a heading with text behind it is broken, and the tags go")
        #expect(Self.lined("Flatbread\n1 cup yogurt · 2 eggs · 1/2 tsp garlic powder\nBlend and bake.").contains("2 eggs"))
        #expect(Self.lined("Feta pasta\nIngredients: 1 block feta / 2 cups tomatoes / fresh basil\nBake.").contains("fresh basil"))
    }

    // MARK: - A run-on caption

    @Test func everyKindOfBulletBreaksARunOnCaption() throws {
        let items = ["500g tofu", "2 tbsp soy sauce", "1 tsp sesame oil"]
        for bullet in ["* ", "✳️", "✅ ", "▪️ ", "- ", "🌿 ", "→ "] {
            let caption = "Tofu bowl 🥣 INGREDIENTS: " + items.map { bullet + $0 }.joined(separator: " ") + " " + bullet + "Salt METHOD: 1. Fry the tofu. 2. Add the rest."
            let draft = try Self.captionDraft(caption)
            #expect(draft.ingredients.map(\.food) == ["tofu", "soy sauce", "sesame oil", "Salt"], "\(bullet): \(draft.ingredients.map(\.original))")
            #expect(draft.steps == ["Fry the tofu.", "Add the rest."], "\(bullet): \(draft.steps)")
        }
        let keycaps = try Self.captionDraft("Tofu bowl Ingredients: 500g tofu 2 tbsp soy sauce Directions: 1️⃣ Fry the tofu until golden 2️⃣ Add the soy sauce and serve")
        #expect(keycaps.steps == ["Fry the tofu until golden", "Add the soy sauce and serve"] && keycaps.ingredients.count == 2)
    }

    @Test func headingsWithNoColonStayWholeInARunOnCaption() throws {
        let caption = "SMOKY BEAN TACOS 🌮🔥 Every rainy evening I end up making these FULL RECIPE 👇 INGREDIENTS: * 2 cans beans * 8 corn tortillas * Salt & pepper, as needed "
            + "* Cilantro to serve HOW TO COOK 👨🏽‍🍳 1. Warm the beans. 2. Fill the tortillas. MACROS FOR THE WHOLE RECIPE: 1,260 calories | 98g protein | 81g carbs "
            + "HALF THE RECIPE: 630 calories | 49g protein Macros exclude bread. Save this for later! 🇰🇷 #tacos #beans"
        let draft = try Self.captionDraft(caption)
        #expect(draft.name.hasPrefix("SMOKY BEAN TACOS"))
        #expect(draft.ingredients.map(\.food) == ["beans", "corn tortillas", "Salt", "pepper", "Cilantro"])
        #expect(draft.steps == ["Warm the beans.", "Fill the tortillas."], "\(draft.steps)")
    }

    @Test func partsWithNoColonAndAmountsLastReadFromARunOnCaption() throws {
        let caption = "MEH or WOW  Chickpea Flour Crepe This one sells out at every picnic 👀 👨‍🍳 Ingredients, makes 1 big crepe For the Crepe ✅ Chickpea Flour, 90g ✅ Oat Milk, 180ml ✅ Curry Powder, 2 tsp "
            + "✅ Pepper, a pinch ✅ Rapeseed Oil, ¾ tsp (for frying) For the Filling ✅ Roast Cauliflower, 120g ✅ Cucumber, 50g For the Mint Sauce ✅ Yoghurt, 80g ✅ Chili Oil, a dash "
            + "👉 Method 1. Whisk the batter. 2. Fill the crepe and serve. 📊 Estimated Macros Whole Recipe Around 380 kcal | P: 52g | C: 31g | F: 9g Recipe Credit: @made.up.cook"
        let blocks = try #require(RecipePartsReader.blocks(fromText: RecipePostCaption.lines(fromRunOn: caption, languages: Self.english), languages: Self.english))
        #expect(blocks.compactMap(\.heading) == ["Crepe", "Filling", "Mint Sauce"])
        #expect(blocks[1].lines == ["90 g Chickpea Flour", "180 ml Oat Milk", "2 tsp Curry Powder", "a pinch of Pepper", "3/4 tsp Rapeseed Oil (for frying)"], "\(blocks[1].lines)")
        #expect(RecipeBlockOutline(block: blocks[0], languages: Self.english).title == "Chickpea Flour Crepe", "a hook is not the dish's name")
        #expect(blocks.last?.lines.contains { $0.contains("kcal") || $0.contains("@") } == false)
    }

    @Test func aListWithNoMarksIsCutBetweenItsFoods() {
        let lines = Self.lined("Soup night. Makes enough for 5 1 large head of cauliflower 3 garlic cloves 2 carrots 750ml veg or fish stock 90g emmental Toasted bread Sesame oil Cream Salt and pepper "
                               + "1. Soften the garlic in the oil 2. Add the rest and simmer")
        for expected in ["Makes enough for 5", "1 large head of cauliflower", "3 garlic cloves", "750ml veg or fish stock", "90g emmental", "Toasted bread", "Sesame oil", "Cream", "Salt and pepper"] {
            #expect(lines.contains(expected), "missing \(expected) in \(lines)")
        }
        let seasoned = Self.lined("Turkey Ingredients: 650g Cubed Boneless & Skinless Turkey Thigh (raw weight) 1 Tsp Salt, 1/4 Tsp Celery Seed 1 Egg 110g Cornflour/Cornstarch (about 20g - 35g goes in) "
                                  + "40g Molasses Dash Of White Pepper 250ml Fat Free Natural Yogurt (the thick one) ⅓ cup (30 g) coarsely grated Pecorino-Romano 2 tbsp low fat cream cheese")
        for expected in ["650g Cubed Boneless & Skinless Turkey Thigh (raw weight)", "1 Tsp Salt", "1 Egg", "110g Cornflour/Cornstarch (about 20g - 35g goes in)", "40g Molasses", "Dash Of White Pepper",
                         "250ml Fat Free Natural Yogurt (the thick one)", "⅓ cup (30 g) coarsely grated Pecorino-Romano", "2 tbsp low fat cream cheese"] {
            #expect(seasoned.contains(expected), "missing \(expected) in \(seasoned)")
        }
    }

    @Test func aRunOnMethodIsOneStepToASentence() throws {
        let caption = "Bean soup Ingredients: 2 cans beans 1 l stock 1 onion Method: Soften the onion in hot oil. Add the beans and the stock and simmer for 10 minutes. Blend until smooth. Follow for more soups!"
        #expect(try Self.captionDraft(caption).steps == ["Soften the onion in hot oil.", "Add the beans and the stock and simmer for 10 minutes.", "Blend until smooth."])
        let lined = "Bean soup\nIngredients:\n2 cans beans\n1 l stock\nMethod:\nSoften the onion. Add the beans. Blend until smooth."
        #expect(try Self.captionDraft(lined).steps.count == 1, "a paragraph the writer laid out stays theirs")
    }

    // MARK: - Headings

    @Test func everyWordingOfAHeadingIsOne() throws {
        for heading in ["Ingredients", "INGREDIENTS 👇🏼", "What you’ll need:", "You will need", "What you need 📝", "Here's what you need:", "Shopping list:", "Ingredients below ⬇️", "Ingredients -", "Ingrediants:", "𝗜𝗻𝗴𝗿𝗲𝗱𝗶𝗲𝗻𝘁𝘀:", "Ingredientes"] {
            #expect(RecipeSectionHeadings.reading(of: heading)?.kind == .ingredients, "\(heading)")
        }
        for heading in ["Method", "HOW TO MAKE IT 👨🏽‍🍳", "How to:", "How to cook", "WHAT TO DO:", "Directions 👩🏼‍🍳", "Method (30 mins):", "The method -", "Instructions below ⬇️", "Let's cook", "Directons:", "Preparación:", "Elaboración"] {
            #expect(RecipeSectionHeadings.reading(of: heading)?.kind == .steps, "\(heading)")
        }
        for line in ["Method acting for beginners", "Steps to success", "Cooking spray", "Prep the veg", "To make the sauce, whisk it", "You need 2 things", "Preparation Time: 5 min"] {
            #expect(RecipeSectionHeadings.reading(of: line) == nil, "\(line) heads nothing")
        }
        #expect(RecipeSectionHeadings.reading(of: "Directions for the broth:")?.part == "for the broth")
        let servings: [(String, Int)] = [
            ("Soup\nIngredients (serves 4):\n2 leeks\n1 l stock", 4), ("Soup\nINGREDIENTS per 2\n2 leeks\n1 l stock", 2), ("Soup\nIngredients: Serves 3:\n- 2 leeks\n- 1 l stock", 3),
            ("Soup\nIngredients, makes 1 big roll\n2 leeks\n1 l stock", 1), ("Soup\nServes: 2 | Cal 450 | P 40g\nIngredients:\n2 leeks", 2), ("Soup\n4 servings\n450 calories per serving\nIngredients\n2 leeks", 4),
            ("Soup 🌭 serves 4\n\n2 leeks\n1 l stock", 4), ("Spicy soup for two ❤️\nIngredients\n2 leeks", 2), ("Soup\n(Macros: Per Serving - 6 Total)\n540 Calories\nIngredients:\n2 leeks", 6),
            ("Soup\nFeeds 2\n2 leeks\n1 l stock", 2), ("Soup\nIngredients:\n2 leeks\nMethod:\nSimmer the leeks.\nNutrition (whole recipe serves 5)\nCalories per serve – 412 kcal", 5)
        ]
        for (text, count) in servings { #expect(try Self.draft(text).servings == count, "\(text)") }
    }

    @Test func notesAndTipsAreNotStepsAndNutritionIsNothing() throws {
        let draft = try Self.draft("Banana bread\nIngredients -\n3 ripe bananas\n1 cup flour\nMethod -\nMash the bananas.\nBake for 50 mins in a tin.\nTips:\nFreezes well for a month\nEquipment:\nA loaf tin\nNutrition\nCalories: 420\nProtein\n11g")
        #expect(draft.steps == ["Mash the bananas.", "Bake for 50 mins in a tin."], "\(draft.steps)")
        #expect(draft.notes == "Freezes well for a month" && draft.name == "Banana bread")
    }

    // MARK: - Noise

    @Test func macrosTimesAndRequestsAreNeverPartOfARecipe() throws {
        for line in ["48g Protein", "48g Protein Lunch Prep 💪🏼", "540 Calories", "61gC | 14gF | 48gP", "Around 380 kcal | P: 52g | C: 31g | F: 9g", "98g protein |", "1,260 calories", "Calories per serve – 412 kcal",
                     "🔥 480 kcal | 💪 38g protein", "450 calories per serving", "Macros: 330 calories, 38P, 30C, 8F"] {
            #expect(RecipeLineNoise.isMacros(line), "\(line) is macros")
        }
        for line in ["30g protein powder", "200g fat free yogurt", "2 carb balance tortillas", "1 protein bar", "1 cup fat free milk", "100g duck fat", "2 tbsp oil"] {
            #expect(!RecipeLineNoise.isMacros(line), "\(line) is a food")
        }
        for line in ["⏱ 20 mins", "Prep time: 10 mins", "3 hr + overnight chilling", "15-18 minutes", "Cook 15 min"] { #expect(RecipeLineNoise.isTime(line), "\(line) is a time") }
        for line in ["2 day old bread", "2 minute steaks", "8 oz pasta", "2 heads garlic"] { #expect(!RecipeLineNoise.isTime(line), "\(line) is a food") }
        for line in ["Save this for later! 📌", "Follow @notreal for more", "Comment RECIPE and I'll DM you", "Link in bio 🔗", "Full recipe is up on the blog!", "#dinner #easy", "@made.up.cook", ".", "Cheers!", "Recipe Credit: @made.up.cook",
                     "Dont forget to grab my ebook with ninety dinners", "Lemon orzo, summer recipes, quick orzo, garlic sauce"] {
            #expect(RecipeLineNoise.isRequest(line), "\(line) is the post's")
        }
        for line in ["Save the pasta water", "Follow the packet instructions", "Add 2 tbsp ghee", "Turn on the oven", "Enjoy cold with a spoon"] {
            #expect(!RecipeLineNoise.isRequest(line), "\(line) is the recipe's")
        }
        let draft = try Self.draft("Traybake\n⏱ 20 mins\nIngredients:\n2 leeks\n1 tbsp oil\n⏲️ 160C for 35 mins\nMethod:\nRoast the leeks.\n@made.up.cook #tray\nAnyway, sorry I was away! I recorded the next few and I am glad to be posting again.")
        #expect(draft.ingredients.map(\.food) == ["leeks", "oil"], "\(draft.ingredients.map(\.original))")
        #expect(draft.steps == ["160C for 35 mins", "Roast the leeks."], "\(draft.steps)")
    }

    @Test func aPostThatIsNoRecipeReadsAsNone() {
        let post = "POV: you finally got your dream kitchen 😭✨\nDay 1 of 30 of my renovation series. We spent 12 weeks and 2 contractors to get here.\nCabinets: 3 weeks\nCountertops: 1 week\nComment HOME and I'll send you the links!"
        for text in [RecipePostCaption.lines(fromRunOn: post, languages: Self.english), RecipePostCaption.lines(fromRunOn: Self.runOn(post), languages: Self.english)] {
            #expect(PastedRecipeReader.readLineByLine(text, languages: Self.english) == nil, "\(text)")
        }
    }

    // MARK: - Part names

    @Test func aBareNameIsAPartOnlyWhenSomethingConfirmsIt() throws {
        // The same names again under the steps.
        let repeated = "Fishcake plate\nIngredients\n\nFishcakes\n- 450g flaked cod\n- Salt\n- Butter\n\nRelish\n- 1 cup tomatoes\n- 2 cups peppers\n\nInstructions\n\nFishcakes\n- Mix and shape the cod.\n\nRelish\n- Simmer the peppers with the tomatoes."
        let blocks = try #require(RecipePartsReader.blocks(fromText: repeated, languages: Self.english))
        #expect(blocks.compactMap(\.heading) == ["Fishcakes", "Relish"])
        #expect(blocks[1].lines.filter { $0 == "Salt" || $0 == "Butter" }.count == 2, "ingredients with no amount stay ingredients")
        #expect(blocks[2].lines.contains { $0.contains("Simmer the peppers") }, "a part's own steps go to it")
        // The same from a run-on line of dashes.
        let runOn = RecipePostCaption.lines(fromRunOn: Self.runOn(repeated), languages: Self.english)
        #expect(RecipePartsReader.blocks(fromText: runOn, languages: Self.english)?.compactMap(\.heading) == ["Fishcakes", "Relish"], "\(runOn)")
        // Capitals, a decoration, a word parts are named by.
        let tacos = "Korean beef tacos\n\nMARINADE\n1 lb steak\n2 tbsp soy sauce\n\nSlaw 👇\n2 cups cabbage\n\n*Sauce*\n1/2 cup mayo\n\n➕ TOPPING ➕\n2 limes\n\nSteps:\n1. Marinate the steak."
        #expect(RecipePartsReader.blocks(fromText: tacos, languages: Self.english)?.compactMap(\.heading) == ["MARINADE", "Slaw", "Sauce", "TOPPING"])
        // Nothing confirms these.
        for text in ["Chicken\nIngredients\nChicken thighs\nSoy sauce\n1 tbsp honey\nHot sauce\n2 cloves garlic\nSalad\n1 lime\nMethod\nBake.", "Toast\nIngredients:\nCrusty bread\nButter\n2 eggs\nOlive oil\n1 tsp salt"] {
            #expect(RecipePartsReader.blocks(fromText: text, languages: Self.english) == nil)
            #expect(try Self.draft(text).ingredients.count >= 5)
        }
    }

    @Test func aParagraphOfTheIngredientsIsNamedByTheLineThatOpensIt() throws {
        let caption = "Pumpkin Rolls 🧡 Tender little rolls, crisp on top and light right through!🧡\n\nMakes 8 rolls\n\nINGREDIENTS\n\nSponge\n\n* 30 g rye flour\n* 110 ml water\n\nRoll Dough\n\n* 380 g rye flour\n"
            + "* 5 g instant yeast or 12 g cake yeast\n\nFinishing\n\n* Toasted seeds, optional\n\nMETHOD\n\n1. Make the Sponge\nStir the rye and water in a bowl.\n\n2. Make the Dough\nMix in the rest. Knead until smooth.\n\n"
            + "3. Bake\nBake at 200°C for 18 minutes. Enjoy! 💌 #baking #rolls"
        let text = RecipePostCaption.lines(fromRunOn: caption, languages: Self.english)
        let blocks = try #require(RecipePartsReader.blocks(fromText: text, languages: Self.english))
        #expect(blocks.compactMap(\.heading) == ["Sponge", "Roll Dough", "Finishing"])
        #expect(blocks[0].lines.first.map(RecipeNameLine.name) == "Pumpkin Rolls", "a title ends at its emoji: \(blocks[0].lines)")
        #expect(RecipeBlockOutline(block: blocks[0], languages: Self.english).servings == 8)
        #expect(RecipeBlockOutline(block: blocks[3], languages: Self.english).hasIngredients, "one food under a part's name is its list")
        #expect(blocks[4].lines.dropFirst() == ["1. Make the Sponge: Stir the rye and water in a bowl.", "2. Make the Dough: Mix in the rest. Knead until smooth.",
                                                "3. Bake: Bake at 200°C for 18 minutes. Enjoy! 💌"], "a step's title and its sentence are one step: \(blocks[4].lines)")
        #expect(Self.readings("5 g instant yeast or 12 g cake yeast") == ["5 g|instant yeast"])
        // No ingredients heading at all: two paragraphs opened alike confirm each other.
        let groups = "Pork with Apple Sauce & Roast Carrots\n\nPork\n3 chops — loin, leg or shoulder, around 150–180 g each\n3 sprigs sage and tarragon\nSalt\n\nApple Pan\n250 g apples, sliced\n"
            + "1 medium leek or spring onion thinly sliced\nJuices from the roasting tin\n\n🥕 Roast Carrots\n400 g young carrots\n1 tsp cumin\nAirfry carrots for 15-18 minutes at 185°c or till the edges char then toss in the mustard glaze"
        let plate = try #require(RecipePartsReader.blocks(fromText: RecipePostCaption.lines(fromRunOn: groups, languages: Self.english), languages: Self.english))
        #expect(plate.compactMap(\.heading) == ["Pork", "Apple Pan", "Roast Carrots"], "\(plate.compactMap(\.heading))")
        #expect(Self.readings("3 sprigs sage and tarragon") == ["3 sprig|sage", "3 sprig|tarragon"])
        #expect(Self.readings("1 medium leek or spring onion thinly sliced") == ["1 each|leek"])
        let chops = try Self.parsed("3 chops — loin, leg or shoulder, around 150–180 g each")
        #expect(chops.name == "loin chop" && chops.quantity == 3 && chops.alternate == RecipeLineMeasure(quantity: 450, unit: "g"), "\(chops)")
        // A description, or a list whose every line is a paragraph, names nothing.
        for plain in ["Soup\n\nA quick dinner\n\n2 leeks\n1 l stock\n\nSalt\n1 tsp thyme", "Cream\n\n.5 cup cream\n\nSugar\n\n3 tbsp honey\n\nSalt\n\n1 tsp vanilla"] {
            #expect(RecipePartsReader.blocks(fromText: RecipePostCaption.lines(fromRunOn: plain, languages: Self.english), languages: Self.english) == nil, "\(plain)")
        }
    }

    @Test func aCapitalisedFoodAfterAnAmountIsNoSentence() throws {
        let lined = "Careful: one bite and you’ll want them daily 🌶️🔥\n\nSTUFFED BUTTERNUT BOATS\n\nIngredients:\n\n- 2 tbsp Corner Shop Chili Maple Classic, to serve\n- 40 g Ginger cookies, finely crumbled (+ more for the top)\n"
            + "- 6 pieces of Pistachio paste, chilled into little cubes\n- Chopped green onions\n- Chocolate drops, plus more for the tin\n- Almond spread, however much suits\n\n—\n\nInstructions:\n\n1. Bake the squash.\n2. Fill the boats."
        let draft = try Self.captionDraft(lined)
        #expect(draft.name == "STUFFED BUTTERNUT BOATS")
        #expect(draft.ingredients.map(\.food) == ["Corner Shop Chili Maple Classic", "Ginger cookies", "Pistachio paste", "green onions", "Chocolate drops", "Almond spread"], "\(draft.ingredients.map(\.food))")
        #expect(draft.steps == ["Bake the squash.", "Fill the boats."])
        #expect(try Self.draft("Fig Crumble Bars 🎄❤️🍫\n\nChewy and full of figs!❤️\n\nMakes: 8–10 squares\n\nIngredients\n\n* 150 g butter\n* 1 cup figs").name == "Fig Crumble Bars 🎄❤️🍫", "an emoji's own marks are no pointer")
    }

    @Test func anAmountAloneOnItsLineJoinsItsFood() throws {
        let next = try Self.draft("Dumplings\nIngredients:\n1 cup (230 g)\nskim-milk quark, drained\n⅓ cup (30 g)\ncoarsely grated pecorino\n1 large egg")
        #expect(next.ingredients.map(\.food) == ["skim-milk quark", "pecorino", "egg"], "\(next.ingredients.map(\.original))")
        let before = try Self.draft("Curry\nIngredients:\nCoconut milk\n400 ml\nCurry paste\n2 tbsp\nChicken\n500g")
        #expect(before.ingredients.map(\.food) == ["Coconut milk", "Curry paste", "Chicken"] && before.ingredients.map(\.quantity) == [400, 2, 500], "\(before.ingredients.map(\.original))")
    }

    @Test func aNumberedListOfIngredientsLosesItsNumbers() throws {
        let caption = "Butter curry\nIngredients (2 servings)\n1. 500g chicken\n2. 3 tbsp butter\n3. 1 onion\n4. Salt to taste\nHow to cook\n1. Cook the onion in butter.\n2. Add the chicken."
        for text in [caption, RecipePostCaption.lines(fromRunOn: Self.runOn(caption), languages: Self.english)] {
            let draft = try Self.draft(text)
            #expect(draft.ingredients.map(\.food) == ["chicken", "butter", "onion", "Salt"], "\(draft.ingredients.map(\.original))")
            #expect(draft.steps.count == 2 && draft.servings == 2)
        }
        #expect(PastedRecipeReader.numberedStep("Step 3: Bake it") == "Bake it")
    }

    // MARK: - Told in sentences

    @Test func aRecipeToldInSentencesGivesItsFoodsAndKeepsItsSentences() throws {
        let caption = "Halloumi stew\n\nIngredients:\nInto a pan of hot stock, stir 1 cup yogurt (240g)\n2 green peppers\n4 tomatoes, cut into quarters\n15g turmeric\nLet it bubble for 12 minutes.\n\n"
            + "On the side, take 250g halloumi.\nSlice it into strips\nbrush with 2 tsp oil and pan-fry over a high heat for 6 minutes.\n\nWhen the pan smokes, toss in 1 tsp fennel seeds\n2 bay leaves\n"
            + "Add 1 tsp curry powder and 2 tsp mustard seeds.\nEnd with a handful of chopped dill.\n\nNutrition (whole recipe serves 5)\nProtein – 13g"
        for text in [caption, RecipePostCaption.lines(fromRunOn: caption, languages: Self.english), RecipePostCaption.lines(fromRunOn: Self.runOn(caption), languages: Self.english)] {
            let draft = try Self.draft(text)
            #expect(draft.ingredients.map(\.food) == ["yogurt", "green peppers", "tomatoes", "turmeric", "halloumi", "oil", "fennel seeds", "bay leaves", "curry powder", "mustard seeds", "dill"],
                    "\(draft.ingredients.map(\.original))")
            #expect(draft.steps.first?.hasPrefix("Into a pan of hot stock, stir 1 cup yogurt (240g), 2 green peppers, 4 tomatoes") == true, "\(draft.steps)")
            #expect(draft.steps.contains { $0.hasSuffix("brush with 2 tsp oil and pan-fry over a high heat for 6 minutes.") })
            #expect(draft.servings == 5)
            #expect(RecipeDishSplitter.split(text: text, languages: Self.english) == nil, "one dish, however many sentences")
        }
        // An ordinary recipe lists its foods first, so it is never told in sentences.
        let listed = try Self.draft("Shrimp\n1 lb shrimp\n3 tbsp butter\nMelt 2 tbsp butter over a low heat.\nAdd the other 1 tbsp butter and toss.")
        #expect(listed.ingredients.count == 2 && listed.steps.count == 2, "\(listed.ingredients.map(\.original))")
    }

    @Test func anInstructionAmongTheIngredientsIsAStep() throws {
        let draft = try Self.draft("Noodles\n8 oz noodles\n2 tbsp butter\n2 tsp oil and pan-fry over a high heat for 6 minutes.\nStir through the spinach until wilted\nSeason and serve!")
        #expect(draft.ingredients.map(\.food) == ["noodles", "butter", "oil"], "\(draft.ingredients.map(\.original))")
        #expect(draft.steps == ["2 tsp oil and pan-fry over a high heat for 6 minutes.", "Stir through the spinach until wilted", "Season and serve!"])
        let foods = try Self.draft("Roast\nIngredients:\n1 cup rice\nBrown sugar\nCream cheese\nTop sirloin\nRoast beef\nMelted butter")
        #expect(foods.ingredients.count == 6, "words that are also verbs open foods: \(foods.ingredients.map(\.original))")
    }

    // MARK: - Names

    @Test func aHookIsNotTheName() throws {
        let hooked = try Self.draft("MEH or WOW\nSmoky Lentil Flatbread\n\nHalf the office asked me for this.\n\nIngredients\n1 cup lentils\n1 flatbread")
        #expect(hooked.name == "Smoky Lentil Flatbread")
        let long = try Self.draft("Here's a Basque stew that rarely leaves home, and one I make every single week.\nTuna Marmitako with Roast Peppers\nIngredients\n1 lb tuna\n2 roast peppers")
        #expect(long.name == "Tuna Marmitako with Roast Peppers")
        let talk = try Self.draft("Sticky orange sesame tofu!! So happy I kept it saucy enough for noodles\nIngredients:\n400g tofu\n2 oranges")
        #expect(talk.name == "Sticky orange sesame tofu!!")
        let plain = try Self.draft("Grilled Cheese\n\nButter\n2 slices bread\nGrill until golden.")
        #expect(plain.name == "Grilled Cheese", "one shared word names no dish")
        let numbered = try Self.draft("3 ingredient banana pancakes 🥞\nYou will need\n2 bananas\n2 eggs\n1/2 cup oats")
        #expect(numbered.name.hasPrefix("3 ingredient banana pancakes") && numbered.ingredients.count == 3)
        #expect(try Self.draft("15 minute noodles 🍜\nFeeds 2\n8 oz noodles\n2 tbsp butter").name.hasPrefix("15 minute noodles"))
    }

    // MARK: - Two languages, and a picture's lines

    @Test func aCaptionInTwoLanguagesIsReadOnce() throws {
        let slashed = try Self.draft("Arroz con pollo\nIngredients / Ingredientes:\n2 lbs chicken / 2 lb pollo\n2 cups rice / 2 tazas de arroz\n1 onion / 1 cebolla\nInstructions / Instrucciones:\nBrown the chicken. / Dorar el pollo.")
        #expect(slashed.ingredients.map(\.food) == ["chicken", "rice", "onion"] && slashed.steps == ["Brown the chicken."], "\(slashed.ingredients.map(\.original)) \(slashed.steps)")
        let twice = "Salsa\nINGREDIENTES:\n500 g tomatillos\n2 chiles\nPREPARACIÓN:\n1. Licuar todo.\n\nENGLISH 🇺🇸\nINGREDIENTS:\n500 g tomatillos\n2 serrano peppers\nINSTRUCTIONS:\n1. Blend everything."
        let once = try Self.draft(twice)
        #expect(once.ingredients.map(\.food) == ["tomatillos", "serrano peppers"] && once.steps == ["Blend everything."])
        #expect(RecipeDishSplitter.split(text: twice, languages: Self.english) == nil)
    }

    @Test func aCoverATipsSlideAndAClosingSlideAreNotParts() async throws {
        func block(_ index: Int, _ lines: [String], title: String? = nil) -> RecipeTextBlock {
            RecipeTextBlock(picture: PictureRecipeLines(lines: lines, title: title), pictureIndex: index)
        }
        func reading(_ blocks: [RecipeTextBlock]) -> RecipePartsReading {
            var builder = RecipePartsBuilder()
            for block in blocks {
                let outline = RecipeBlockOutline(block: block, languages: Self.english)
                builder.add(block, outline: outline, draft: outline.hasIngredients ? PastedRecipeReader.readLineByLine(outline.body.joined(separator: "\n"), languages: Self.english) : nil)
            }
            return builder.reading()
        }
        // A cover with the name, a slide headed "Ingredients", tips read a letter out.
        let oil = reading([block(0, ["Basil Oil"]), block(1, ["Ingredients", "• 45 g basil", "• 180 ml oil", "Method", "1. Warm the oil.", "2. Blend and strain."], title: "Ingredients"),
                           block(2, ["Chef Lips", "• Never squeeze the cloth.", "• Use a neutral oil."])])
        #expect(oil.dishName == "Basil Oil" && oil.parts.count == 1, "\(oil.parts.map(\.title))")
        #expect(oil.parts[0].steps == ["Warm the oil.", "Blend and strain."], "\(oil.parts[0].steps)")
        #expect(oil.parts[0].notes == "Never squeeze the cloth.\nUse a neutral oil.")
        // A shout, a description with the servings, a closing call.
        let salad = reading([block(0, ["OKAY. THIS IS", "AN OLD", "FAMILY PLATE.", "Chive oil.", "Pickled beets."]), block(1, ["YOU ASKED. BEETS WON!", "Fresh beet salad, yogurt and chive oil.", "SERVES 5"]),
                             block(2, ["BEET SALAD", "500g beets", "90g walnuts", "Slice the beets thinly."]), block(3, ["THAT WAS PLATE #07.", "Save it.", "Cook it.", "Tag me in your photos.", "Send this to a friend who hates beets."])])
        #expect(salad.parts.map(\.title) == ["BEET SALAD"] && salad.dishName == "BEET SALAD" && salad.servings == 5, "\(salad.parts.map(\.title))")
        #expect(salad.parts[0].steps == ["Slice the beets thinly."], "\(salad.parts[0].steps)")
        // A heading said twice, a lone number, a label with nothing under it.
        let leeks = reading([block(0, ["Crunchy Leeks", "Ingredients:", "3 leeks, cut in rings", "40g rye flour", "Method:", "METHOD", "1. Coat the leeks in flour.", "3.", "Bake until crisp.", "BEST WITH", "WITH"])])
        #expect(leeks.parts[0].steps == ["Coat the leeks in flour.", "Bake until crisp."], "\(leeks.parts[0].steps)")
    }

    @Test func aPicturesWrappedLineAndItsStepTextAreNotIngredients() throws {
        let lines = ["3 hr + overnight chilling", "Mustard sauce:", "2 tbsp oil", "1 small jar pink peppercorns, rinsed", "3 times in cold water", "1 tbsp soft butter",
                     "thighs with salt, honey,", "Rinse and dry the thighs,", "and roast for 1½-2 hours", "and set aside."]
        let draft = try Self.draft(lines.joined(separator: "\n"))
        #expect(draft.ingredients.map(\.food) == ["oil", "pink peppercorns", "butter"], "\(draft.ingredients.map(\.original))")
        #expect(draft.steps.count == 1 && draft.steps[0].hasSuffix("and set aside."))
        #expect(PictureRecipeText.startsNewItem("3 times") && !PictureRecipeText.startsNewItem("roughly 2 cm wide"))
    }
}
