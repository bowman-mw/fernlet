// RecipeImportRoundFiveTests.swift
// FernletTests
//
// What an independent check of ordinary recipes found (2026-12-03): rules made for odd captions that swallowed, moved or
// split ordinary ones. Nothing of a text is lost: every line is in one place of the reading, or of one of the few kinds
// that are no part of a recipe. Every text is made up. The model is not run.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import AIProviders

struct RecipeImportRoundFiveTests {
    private static let english = InputLanguages([.english])

    private static func draft(_ text: String) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: english), "nothing read from \(text)")
    }

    private static func bothWays(_ text: String) -> [String] { [text, RecipePostCaption.lines(fromRunOn: text, languages: english)] }

    private static func originals(_ draft: PastedRecipeDraft) -> [String] { draft.ingredients.map(\.original) }

    private static func parts(_ text: String) -> [String] { (RecipePartsReader.blocks(fromText: text, languages: english) ?? []).compactMap(\.heading) }

    private static func reading(_ text: String) -> RecipePartsReading? {
        guard let blocks = RecipePartsReader.blocks(fromText: text, languages: english) else { return nil }
        var builder = RecipePartsBuilder()
        for block in blocks {
            let outline = RecipeBlockOutline(block: block, languages: english)
            builder.add(block, outline: outline, draft: outline.hasIngredients ? PastedRecipeReader.readLineByLine(outline.body.joined(separator: "\n"), languages: english) : nil)
        }
        return builder.reading()
    }

    private static let method = "\nMethod\nFry the leeks in the oil.\nSimmer with the stock for 20 minutes.\nBlend it."
    private static let list = "\nIngredients\n2 leeks\n1 tbsp oil\n1 l stock"
    private static let steps = ["Fry the leeks in the oil.", "Simmer with the stock for 20 minutes.", "Blend it."]

    // MARK: - Nothing is lost

    /// Every word of a reading, folded.
    private static func said(_ text: String) -> Set<String> {
        var out: [String] = []
        if let split = RecipeDishSplitter.split(text: text, languages: english) {
            for dish in split.dishes { out += [dish.title] + dish.blocks.flatMap { [$0.heading ?? ""] + $0.lines } }
        } else if let reading = reading(text) {
            out += [reading.dishTitle ?? "", reading.dishNotes] + reading.dishSteps
            for part in reading.parts { out += [part.title ?? "", part.notes] + part.lines.map(\.line.original) + part.steps }
        } else if let draft = PastedRecipeReader.readLineByLine(text, languages: english) {
            out += [draft.name, draft.notes] + originals(draft) + draft.steps
        }
        return Set(out.flatMap { words($0) })
    }

    private static func words(_ text: String) -> [String] {
        LanguagePack.folded(RecipeWebImporter.foldingVulgarFractions(text)).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 2 }
    }

    @Test func everyLineOfATextIsSomewhere() {
        let texts = [
            "Grandad's Barley Soup\nBy Wren Ash\n★★★★★ 4.8 from 31 votes\nPrint Recipe\nA soup for muddy boots. It thickens as it sits.\nPrep: 10m   Cook: 45m   Serves: 6\nCourse: Dinner\nCuisine: British\n" + "\nIngredients\n1 cup barley\n2 carrots, diced\n1.5 l stock\nBay leaf\n\nEquipment\nA heavy pot\n\nInstructions\nSweat the carrots.\nAdd the barley and stock and simmer for 45 minutes.\n\nNotes\nUse pearl barley, not pot barley.\nThe soup keeps 3 days.\nNutrition information is an estimate only.\nSwap the stock for water if you must.\n\nNutrition\nCalories: 210\nProtein: 6g\n\nFreeze it in tubs for 2 months.",
            "Plum crumble\n1 lb plums\n1/2 cup sugar\n\nHeat the oven to 375F.\nSlice the plums and toss with the sugar.\n\nTopping\n1 cup flour\n1/2 cup butter\n1/4 cup oats\n\nRub the butter into the flour and oats.\nScatter over the plums and bake 40 minutes.\nServe with custard.\nMy aunt always doubled the topping.",
            "Garden bowls 🌿\nWe eat these every week in June!\nFor the dressing:\n2 tbsp tahini\n1 lemon\nFor the bowls:\n1 cup quinoa\n2 cups greens\nDirections:\n1. Cook the quinoa.\n2. Whisk the dressing.\nMake ahead: the dressing keeps overnight.\nStorage: keep the greens apart for 2 days.\n#bowls #june",
            "Soft rolls\nMakes 12\n\nIngredients\n500g strong flour\n7g yeast\n300ml warm milk\n\nTip\nUse the dough hook.\n\nMix the flour, yeast and milk for 6 minutes.\nRise 1 hour\nShape into 12 balls.\nBake at 350°F for 25 minutes.\nThe rolls should sound hollow."
        ]
        // Kinds of line that are no part of a recipe.
        let closed = ["print recipe", "votes", "#bowls", "calories: 210", "protein: 6g", "nutrition", "ingredients", "equipment", "instructions", "directions", "notes", "makes 12", "serves", "tip"]
        for text in texts {
            for written in Self.bothWays(text) {
                let said = Self.said(written)
                for line in text.split(whereSeparator: \.isNewline).map(String.init) {
                    let folded = LanguagePack.folded(line)
                    guard !closed.contains(where: { folded == $0 || folded.contains("votes") || folded.hasPrefix("#") || folded.hasPrefix($0 + ":") || (folded.hasPrefix($0) && folded.count < $0.count + 4) }) else { continue }
                    let missing = Self.words(line).filter { !said.contains($0) && $0 != "serves" }
                    #expect(missing.isEmpty, "\(missing) of \"\(line)\" is nowhere")
                }
            }
        }
    }

    // MARK: - Blocks end

    @Test func aBlockOfNotesNeverSwallowsTheMethod() throws {
        for block in ["Equipment\nStand mixer", "Notes\nUse bread flour if you can.", "Nutrition\nCalories 320\nFat 9g", "Tips:\n- Keep it warm.", "Macros (per serving)\n480 cal\n42g protein"] {
            let text = "Leek Soup\nServes 4" + Self.list + "\n\n" + block + "\n\nFry the leeks in the oil.\nSimmer with the stock for 20 minutes.\nBlend it."
            for written in Self.bothWays(text) {
                let draft = try Self.draft(written)
                #expect(draft.steps == Self.steps, "\(block): \(draft.steps)")
                #expect(Self.originals(draft) == ["2 leeks", "1 tbsp oil", "1 l stock"] && draft.servings == 4, "\(block): \(Self.originals(draft))")
            }
        }
        let under = try Self.draft("Leek Soup" + Self.list + Self.method + "\n\nNotes\nUse a large pot (6 quarts)\nOther leeks work too (1 1/2 lbs)\nNutrition information is an estimate only.\nStore for a week.\nGood cold.")
        #expect(Self.originals(under) == ["2 leeks", "1 tbsp oil", "1 l stock"] && under.steps == Self.steps, "notes never move among the ingredients: \(Self.originals(under))")
        for note in ["6 quarts", "1 1/2 lbs", "Store for a week.", "Good cold."] { #expect(under.notes.contains(note), "\(note) is lost: \(under.notes)") }
        // A page's talk above its card.
        let page = try Self.draft("Leek Soup\nI grew up on this.\n\nStorage\nKeep in an airtight tin for 2 days.\n\nWhat you'll need\nLeeks - any kind.\nStock - I like vegetable.\n\nLeek Soup\nPrep Time: 15 minutes\nCourse: Dinner\nServings: 10 bowls\nAuthor: Jo\n" + Self.list + Self.method)
        #expect(page.servings == 10 && Self.originals(page) == ["2 leeks", "1 tbsp oil", "1 l stock"] && page.steps == Self.steps, "\(page.servings) \(Self.originals(page)) \(page.steps)")
    }

    // MARK: - Instructions

    @Test func aLineThatOpensWithAnInstructionIsAStep() throws {
        for line in ["Roll into 12 balls.", "Roll beef into 8 balls, smash on a hot griddle and season with salt.", "Cut the potatoes into 8 wedges, toss in oil.", "Reserve 1 cup, then drain the pasta.", "Warm cream, milk, sugar, salt.", "Cream butter and sugar.",
                     "Saute onion, celery, and garlic.", "Shake oil, lemon, honey.", "Shape into 2 loaves.", "Mark into 16.", "Scoop into 20 balls, chill.", "425 for 15 min, then 350 for 40-50 min.", "350 1 hr"] {
            let text = "Plate\n\n1 lb beef\n2 cups flour\n1/2 tsp salt\n\n" + line + "\nServe hot."
            for written in Self.bothWays(text) {
                let draft = try Self.draft(written)
                #expect(draft.steps == [line, "Serve hot."], "\(line): \(draft.steps)")
                #expect(Self.originals(draft) == ["1 lb beef", "2 cups flour", "1/2 tsp salt"], "\(line): \(Self.originals(draft))")
            }
        }
        for line in ["Brown sugar", "Cream cheese", "Roast beef", "Top sirloin", "Melted butter", "Squeeze of lime", "Ground beef 1 lb", "Grated cheese", "Salt, pepper, garlic powder", "Warm water (1 cup)"] {
            #expect(!RecipeLineKind.isInstruction(line), "\(line) is a food")
        }
        let timed = try Self.draft("Dough" + "\nIngredients\n500 g flour\n7 g yeast\nMethod\nMix all, knead 10 min\nRise 1 hr\nBall up, fridge 24 hrs\nBake hot.")
        #expect(timed.steps == ["Mix all, knead 10 min", "Rise 1 hr", "Ball up, fridge 24 hrs", "Bake hot."], "\(timed.steps)")
    }

    @Test func aListBehindTheMethodIsAList() throws {
        for heading in ["Frosting", "Glaze:", "Frost with"] {
            let cake = try Self.draft("Carrot cake\n\n2 c flour\n4 eggs\n\nMix all.\nBake 350 for 35 min.\nCool.\n\n\(heading)\n\n8 oz cream cheese\n1 stick butter\n1 lb powdered sugar\n\nBeat and spread.")
            let foods = Self.originals(cake)
            #expect(["2 c flour", "4 eggs", "8 oz cream cheese", "1 stick butter", "1 lb powdered sugar"].allSatisfy { foods.contains($0) }, "\(heading): \(foods)")
            #expect(cake.steps.contains("Mix all.") && cake.steps.contains { $0.hasSuffix("Beat and spread.") } && !cake.steps.contains { $0.contains("cream cheese") }, "\(heading): \(cake.steps)")
        }
    }

    @Test func foodsBehindTheMethodAreIngredients() throws {
        let cases: [(text: String, foods: [String], steps: [String])] = [
            ("Turkey Balls\n1 lb turkey\n1 egg\nRoll into 20 balls.\nBake 18 min.\nToss with\n1 cup marinara", ["1 lb turkey", "1 egg", "1 cup marinara"], ["Roll into 20 balls.", "Bake 18 min.", "Toss with"]),
            ("Chili\n1 lb beef\n2 cans beans\n\nBrown the beef.\nSimmer with the beans.\nToppings:\ncheese\nsour cream", ["1 lb beef", "2 cans beans", "cheese", "sour cream"], ["Brown the beef.", "Simmer with the beans."]),
            ("Leek Soup\n2 leeks\n1 tbsp oil\nBrown together. Add:\n1 l stock\n1 can beans\nSimmer 20 min.", ["2 leeks", "1 tbsp oil", "1 l stock", "1 can beans"], ["Brown together. Add:", "Simmer 20 min."]),
            ("Katsu\n2 chicken breasts\n50 g flour\n\nTo serve\nSteamed rice\n\nMethod\nCoat the chicken in the flour.\nFry it for 4 minutes.", ["2 chicken breasts", "50 g flour", "Steamed rice"], ["Coat the chicken in the flour.", "Fry it for 4 minutes."])
        ]
        for (text, foods, steps) in cases {
            let draft = try Self.draft(text)
            #expect(Self.originals(draft) == foods && draft.steps == steps, "\(Self.originals(draft)) \(draft.steps)")
        }
    }

    // MARK: - Never nothing

    @Test func aRecipeToldInOneParagraphIsRead() throws {
        let draft = try Self.draft("My house dressing. Whisk 1 tablespoon mustard with 2 tablespoons vinegar, 1 teaspoon honey and a pinch of salt. Slowly stream in 1/3 cup olive oil while whisking. Chill it.")
        #expect(draft.name == "My house dressing." || draft.name == "My house dressing", "\(draft.name)")
        #expect(draft.ingredients.map(\.food).contains("olive oil") && draft.ingredients.count >= 4, "\(Self.originals(draft))")
        #expect(draft.steps.first?.hasPrefix("Whisk 1 tablespoon mustard with 2 tablespoons vinegar") == true && draft.steps.joined().contains("Slowly stream in 1/3 cup olive oil"), "\(draft.steps)")
        let sauce = "Grandma's Sunday sauce. Brown 2 lbs of pork ribs in 1/4 cup olive oil. Add 1 onion and 6 cloves of garlic. Add 1 tbsp sugar and 2 cans crushed tomatoes. Simmer 4 hours. Feeds 8."
        for written in Self.bothWays(sauce) {
            let draft = try Self.draft(written)
            #expect(draft.name.hasPrefix("Grandma's Sunday sauce") && !draft.name.contains("Brown") && draft.servings == 8, "\(draft.name) \(draft.servings)")
            #expect(draft.steps.joined(separator: " ").contains("Brown 2 lbs of pork ribs in 1/4 cup olive oil."), "\(draft.steps)")
        }
        let cooked = try Self.draft("Baked Ziti\n1 lb ziti\n3 c. mozzarella\nCook the ziti; drain. Layer it with the cheese. Top with more. Bake at 350° for 30 minutes. Yield: 8 servings.")
        #expect(cooked.servings == 8 && cooked.steps.count == 4, "\(cooked.servings) \(cooked.steps)")
        let barred = try Self.draft("Shrimp Scampi\nIngredients:\n1 lb shrimp | 8 oz linguine | 4 tbsp butter | red pepper flakes\nDirections:\nBoil the linguine. | Melt the butter. | Toss the shrimp in it.")
        #expect(Self.originals(barred) == ["1 lb shrimp", "8 oz linguine", "4 tbsp butter", "red pepper flakes"] && barred.steps.count == 3, "\(Self.originals(barred)) \(barred.steps)")
    }

    @Test func aListOnItsHeadingsOwnLineIsRead() throws {
        let cases: [(text: String, foods: Int, steps: Int)] = [
            ("Lemon Leeks\nIngredients 2 leeks, 1 lemon\nMethod Fry it all.", 2, 1), ("Lemon Leeks\n\nINGREDIENTS 2 leeks 1 lemon 2 tbsp oil 1 tsp salt\nMETHOD 1. Slice. 2. Fry. 3. Serve.\n#leeks", 4, 3),
            ("Lemon Leeks\nIngredients - 2 leeks - 1 lemon - 2 tbsp oil\nMethod - Slice it - Fry it", 3, 2), ("Lemon Leeks\n\nIngredients • 2 leeks • 1 lemon\n\nMethod • Slice the leeks • Fry them for 8 minutes • Squeeze over the lemon", 2, 3),
            ("Lemon Leeks\n\nIngredients:\n2 leeks\n1 lemon\n\nMethod: 1. Slice the leeks. 2. Fry them in oil. 3. Squeeze over the lemon.", 2, 3), ("Lemon Leeks\nIngredients:\n2 leeks\n1 lemon\nMethod: Step 1: Slice. Step 2: Fry it up.", 2, 2),
            ("My best leeks yet!\n\nYou need 2 leeks, 1 lemon, 2 tbsp olive oil and 1 tsp salt.\n1. Slice the leeks 2. Fry them for 8 minutes 3. Squeeze over the lemon", 4, 3), ("Easy dip - 8 oz cream cheese, 1 cup salsa, 1 cup cheddar\n\nMix and heat until bubbly.\nServe with chips.", 3, 2),
            ("This is my go-to dinner. 2 leeks, 1 lemon, 2 tbsp oil, 1 tsp salt. Fry the leeks 8 minutes.\n\nFollow for more!", 4, 1), ("Garlic Soup\n\nIngredients:\n1️⃣ flour\n2️⃣ eggs\n3️⃣ butter\n\nMethod:\n1. Mix it\n2. Bake it for 20 minutes", 3, 2),
            ("Spice Cake\n\nIngredients: 250g flour 150g sugar 120g butter 2 eggs 1 tsp ginger 1/2 tsp cloves 1/2 tsp nutmeg 200ml milk\n\nMethod:\nMix and bake.", 8, 1), ("Dinner\n\nIngredients:\n-2 leeks -1 lemon -2 tbsp oil\n\nMethod:\nFry it all.", 3, 1)
        ]
        for (text, foods, steps) in cases {
            let draft = try Self.draft(RecipePostCaption.lines(fromRunOn: text, languages: Self.english))
            #expect(draft.ingredients.count == foods && draft.steps.count == steps, "\(text): \(Self.originals(draft)) \(draft.steps)")
        }
        let many = (1...30).map { "\($0) g spice\($0 % 7 == 0 ? " mix" : "")" }.joined(separator: ", ")
        #expect(try Self.draft("Blend\n\nIngredients: \(many)\n\nMethod:\nMix.").ingredients.count == 30, "no cap merges items")
        let numbered = try Self.draft("Curry\n\nIngredients:\n1. 500 g lentils\n2. 3 tbsp oil\n3. Salt to taste\n\nMethod:\n1. Fry the lentils in the oil.\n2. Season.")
        #expect(Self.originals(numbered) == ["500 g lentils", "3 tbsp oil", "Salt to taste"] && numbered.steps.count == 2, "\(Self.originals(numbered))")
        let amounts = try Self.draft("Oat cakes\n\nIngredients:\n2️⃣ ripe bananas\n4️⃣ eggs\n50g oats\n\nMethod:\n1. Mash.")
        #expect(amounts.ingredients.map { $0.quantity ?? 0 } == [2, 4, 50], "\(Self.originals(amounts))")
    }

    @Test func whatAPagePrintsBesideALineIsNoPartOfIt() throws {
        let budget = try Self.draft("Bean Tacos | The Thrifty Bowl\nYield: about 3 cups | Total time: 30 min\n\n1 can pinto beans $0.89\n8 corn tortillas $0.80\nSalsa $0.60\n\nTHE NIGHT BEFORE\nSoak the beans.\nIN THE MORNING\nHeat the beans in a pan.")
        #expect(budget.name == "Bean Tacos" && budget.servings == 1 && budget.notes.contains("The Thrifty Bowl") && budget.notes.contains("about 3 cups"), "\(budget.name) \(budget.servings) \(budget.notes)")
        #expect(budget.ingredients.map(\.food) == ["pinto beans", "corn tortillas", "Salsa"], "\(budget.ingredients.map(\.food))")
        #expect(budget.steps == ["THE NIGHT BEFORE", "Soak the beans.", "IN THE MORNING", "Heat the beans in a pan."], "\(budget.steps)")
        let sifted = try Self.draft("Pancakes\n\nSift together:\n1 1/2 c flour\n1 tsp salt\n\nAdd:\n1 1/4 c milk\n1 egg\n\nCook on a hot griddle.")
        #expect(sifted.ingredients.count == 4 && sifted.steps == ["Sift together:", "Add:", "Cook on a hot griddle."], "\(Self.originals(sifted)) \(sifted.steps)")
        let loaf = try #require(Self.reading("Meatloaf Night\n\nMeatloaf:\n1 1/2 lbs beef\n1 egg\nGlaze:\n1/2 c. ketchup\n1 Tbsp. mustard\n\nMix the meatloaf ingredients and shape a loaf. Spread on the glaze. Bake 45 min."))
        #expect(loaf.dishSteps.count == 3 && loaf.parts.map(\.title) == ["Meatloaf", "Glaze"], "\(loaf.dishSteps) \(loaf.parts.map(\.title))")
    }

    @Test func numberedDishesAreDishes() throws {
        for (first, second) in [("1. Teriyaki Leeks", "2. Taco Skillet"), ("1️⃣ Teriyaki Leeks", "2️⃣ Taco Skillet")] {
            let text = "Easy dinners\n\n\(first)\n4 leeks\n1/3 cup teriyaki sauce\n2 cups broccoli florets\nBake at 400F for 12 minutes.\n\n\(second)\n1 lb lentils\n1 packet taco seasoning\n1 cup salsa\nBrown the lentils, stir in the rest and simmer 10 minutes."
            for written in Self.bothWays(text) {
                let split = try #require(RecipeDishSplitter.split(text: written, languages: Self.english), "\(first)")
                #expect(split.dishes.map(\.title) == ["Teriyaki Leeks", "Taco Skillet"], "\(split.dishes.map(\.title))")
            }
        }
        let sauces = "My two sauces\n\nGreen Sauce\n1 cup herbs\n2 tbsp oil\nBlend the herbs with the oil.\n\nNut Sauce\n1 cup nuts\n1/2 cup water\nSoak the nuts and blend."
        #expect(RecipeDishSplitter.split(text: sauces, languages: Self.english)?.dishes.map(\.title) == ["Green Sauce", "Nut Sauce"])
    }

    // MARK: - Names, cards, servings

    @Test func theTitleOfATextIsItsName() throws {
        let cases: [(title: String, name: String)] = [
            ("✨ Pumpkin Spice Muffins ✨\n\nSo cosy and perfect for a chilly morning!", "Pumpkin Spice Muffins"), ("Chicken Pesto Wraps 👇", "Chicken Pesto Wraps"), ("Grandma's Apple Cake -", "Grandma's Apple Cake"), ("🍗 Sheet Pan Leeks 🍗\n⏰ 45 mins", "Sheet Pan Leeks"),
            ("You asked so here it is!\n\n✨ Pesto Pasta ✨", "Pesto Pasta"), ("Shakshuka\nEggs poached in a spicy tomato sauce", "Shakshuka"), ("My pesto:", "My pesto"), ("**Noodle Bowls**", "Noodle Bowls"), ("Pizza dough (2 pies)", "Pizza dough (2 pies)"), ("#ad Cheesy Leek Dip", "Cheesy Leek Dip")
        ]
        for (title, name) in cases {
            for written in Self.bothWays(title + "\n\nServes 4\n\nIngredients:\n- 200g pasta\n- 2 tbsp pesto\n- 2 eggs\n\nMethod:\n1. Boil the pasta.\n2. Toss it.") {
                let draft = try Self.draft(written)
                #expect(RecipeLineText.withoutEmoji(draft.name).trimmingCharacters(in: CharacterSet(charactersIn: "- ")) == name, "\(title): \(draft.name)")
                #expect(draft.servings == 4 && draft.ingredients.count == 3, "\(title)")
            }
        }
        let told = try Self.draft("Gran's potato soup 🥔 I grew up on this and it tastes like home.\n\nServes 2 · 20 minutes · Vegetarian" + Self.list + Self.method)
        #expect(told.name == "Gran's potato soup" && told.servings == 2, "\(told.name)")
        #expect(told.notes.contains("I grew up on this") && told.notes.contains("20 minutes · Vegetarian"), "\(told.notes)")
        for (title, cut) in [("Thai Green Curry in 20 minutes 💚", "Thai Green Curry"), ("Creamy Pasta in under 15 minutes", "Creamy Pasta"), ("Crispy Potatoes ready in 30 mins", "Crispy Potatoes"), ("Steak Bites under 500 calories", "Steak Bites"), ("Cheesecake Bites with 12g protein", "Cheesecake Bites")] {
            #expect(RecipePostName.title(of: title) == cut, "\(title): \(RecipePostName.title(of: title))")
        }
    }

    @Test func aCardsLinesAreNoFoods() throws {
        let cards = [
            "4.9 from 212 votes", "★★★★★ 5 from 48 reviews", "⭐⭐⭐⭐⭐ 5 stars", "★ 4.7 · 89 ratings", "Rating: 4.8 out of 5 (97 ratings)", "5 Stars 4 Stars 3 Stars 2 Stars 1 Star No reviews", "SCALE 1x 2x 3x", "1x 2x 3x", "0/10 Ingredients", "Course: Dinner", "Author: Jo",
            "By Anika Rao", "Cuisine Indian", "Difficulty: easy", "Dificultad: fácil", "Prep: 5m   Cook: 15m", "Print Recipe", "Filed Under: Soups, Leeks", "Category: Dinner   Method: Slow Cooker   Cuisine: Italian", "Add to Your Grocery List", "_5 ingredients_", "Nutrition per serving\nEnergy 480kcal\nFat 9g\nSaturates 1.2g\nSalt 0.9g"
        ]
        for card in cards {
            for written in Self.bothWays("Leek Soup\n\(card)\nServes 4\n" + Self.list + Self.method) {
                let draft = try Self.draft(written)
                #expect(Self.originals(draft) == ["2 leeks", "1 tbsp oil", "1 l stock"] && draft.steps == Self.steps && draft.servings == 4, "\(card): \(Self.originals(draft)) \(draft.steps)")
                #expect(draft.name == "Leek Soup" && RecipeDishSplitter.split(text: written, languages: Self.english) == nil, "\(card): \(draft.name)")
            }
        }
    }

    @Test func servingsAreReadHoweverACardWritesThem() throws {
        let lines: [(String, Int)] = [
            ("Serves 8 (1½ cups each)", 8), ("Yield: 1 loaf (10 slices)", 10), ("Makes two 12-inch pizzas", 2), ("MAKES 3 DOZ.", 36), ("Original recipe (1X) yields 4 servings", 4), ("Comensales: 4", 4), ("Serves: 4 (2 tacos each)", 4), ("Serves: 4 Prep: 5m Cook: 15m", 4),
            ("yield: SERVES 6 prep time: 15 MINUTES cook time: 1 HOUR", 6), ("Serves: Serves 10", 10), ("Course: Main    Servings: 6", 6), ("Author: Jo   Prep Time: 15 minutes   Yield: 8 servings 1x", 8)
        ]
        for (line, count) in lines {
            let draft = try Self.draft("Leek Soup\n\(line)\n" + Self.list + Self.method)
            #expect(draft.servings == count && draft.ingredients.count == 3, "\(line): \(draft.servings) \(Self.originals(draft))")
        }
        #expect(try Self.draft("Chicken Curry for Two\n\nServes 4" + Self.list + Self.method).servings == 4, "what is stated wins")
        #expect(try Self.draft("Lunch bowls (makes 4)" + Self.list + Self.method).servings == 4)
        let portions = try Self.draft("Chicken Meal Prep 🇬🇷 (4 portions)\n" + Self.list + Self.method)
        #expect(portions.servings == 4 && portions.ingredients.count == 3 && portions.name.hasPrefix("Chicken Meal Prep"), "\(portions.name) \(Self.originals(portions))")
    }

    @Test func theStepsThatBringThePartsTogetherAreTheDishs() throws {
        let text = "Pizza\n\nDough\n500 g flour\n7 g yeast\n\nSauce\n1 can tomatoes\n1 tbsp oil\n\nMETHOD\n\nDough\n1. Mix the flour and yeast.\n2. Rest it.\n\nSauce\n3. Crush the tomatoes.\n\nTo finish\n4. Heat the oven.\n5. Stretch the dough, top it and bake."
        let reading = try #require(Self.reading(text))
        #expect(reading.parts.map(\.title) == ["Dough", "Sauce"])
        #expect(reading.parts.last?.steps == ["Crush the tomatoes."], "\(reading.parts.map(\.steps))")
        #expect(reading.dishSteps.suffix(2) == ["To finish: Heat the oven.", "Stretch the dough, top it and bake."], "\(reading.dishSteps)")
    }

    @Test func writtenAmountsBesideOnesByEyeAreKept() throws {
        let cases: [(line: String, quantity: Double, unit: String)] = [
            ("a splash of milk (2-3 tbsp)", 2, "tbsp"), ("a handful of peas (80g)", 80, "g"), ("a bunch of parsley (30g)", 30, "g"), ("1 thumb-sized knob of ginger, grated", 1, "piece"), ("[ ] 200g spaghetti", 200, "g"), ("[x] 2 lemons", 2, "each"),
            ("1 lb 2 oz beef", 1.125, "lb"), ("5cm piece of ginger", 2, "piece")
        ]
        for (line, quantity, unit) in cases {
            let draft = try Self.draft("Dinner\nIngredients:\n\(line)\n1 cup rice")
            let first = try #require(draft.ingredients.first)
            #expect(draft.ingredients.count == 2 && first.quantity == quantity && (first.unit == unit || unit == "each"), "\(line): \(Self.originals(draft)) \(first.quantity ?? -1) \(first.unit ?? "-")")
        }
        let runOn = try Self.draft(RecipePostCaption.lines(fromRunOn: "Beef pot for a cold night Ingredients: 1 onion, 2 cups stock, 1 lb 2 oz beef, 1 tbsp flour Method: Brown the beef. Simmer it.", languages: Self.english))
        #expect(runOn.ingredients.contains { $0.food == "beef" && $0.quantity == 1.125 }, "\(Self.originals(runOn))")
    }
}
