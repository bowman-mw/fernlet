// RecipeImportNinthRoundTests.swift
// FernletTests
//
// What a reading check of 300 ordinary texts found the readers still did wrong (2026-12-13): amounts by eye with no
// number, yield lines, parts a title joins, "To finish:" and an oven's gas mark, run-on lists and methods, times and
// counts on one line, a count with its weight. Every text is made up. The model is not run.

import AIContext
import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders

@MainActor
struct RecipeImportNinthRoundTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    nonisolated private static let english = InputLanguages([.english])
    nonisolated private static let spanish = InputLanguages([.spanish])

    private static func draft(_ text: String, _ languages: InputLanguages = english) throws -> PastedRecipeDraft {
        try #require(PastedRecipeReader.readLineByLine(text, languages: languages), "nothing read from \(text)")
    }

    private static func caption(_ text: String) throws -> PastedRecipeDraft { try draft(RecipePostCaption.lines(fromRunOn: text, languages: english)) }

    private static func reading(_ text: String, _ languages: InputLanguages = english) async throws -> RecipePartsReading {
        let blocks = try #require(RecipePartsReader.blocks(fromText: text, languages: languages), "no parts in \(text)")
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(AIDeviceCapability(onDeviceFoundationModels: false)))
        return await RecipePartsReader.read(blocks: blocks, aiEnabled: false, gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off), languages: languages)
    }

    /// Each ingredient as "quantity unit food", the amount left out where none was read.
    private static func rows(_ lines: [PastedIngredientLine]) -> [String] {
        lines.map { line in [line.quantity.map { RecipeLineAmounts.text(of: $0) }, line.unit, line.food].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " ") }
    }

    /// The one line `written` is read as, in a plain list.
    private static func row(_ written: String) throws -> [String] {
        rows(try draft("Plain stew\n\nIngredients:\n500 g beans\n\(written)\n1 tsp salt\n\nMethod:\n1. Simmer everything.\n2. Serve it hot.").ingredients)
            .filter { !["500 g beans", "1 tsp salt"].contains($0) }
    }

    // MARK: - Amounts by eye

    @Test func anAmountByEyeWithNoNumberIsAFoodAndNoDish() throws {
        let jar = """
            Peach breakfast pot

            1 cup oats
            top up with almond milk
            generous spoonful Greek yogurt
            2 tsp honey
            handful of raspberries

            Lid on and chill overnight.
            """
        #expect(RecipeDishSplitter.split(text: jar, languages: Self.english) == nil)
        #expect(try Self.rows(Self.draft(jar).ingredients).contains("Greek yogurt"))
        let bake = """
            Lasagne bianca

            Ingredients:

            400g minced pork
            1 leek, chopped
            2 cloves garlic

            Cheese sauce
            50g butter
            50g flour
            600 ml milk
            a few gratings of nutmeg
            2 egg yolks
            80g gruyere, grated

            Method:

            - Brown the pork with the leek and garlic.
            - Melt the butter, stir in the flour, then whisk in the milk. Beat in the nutmeg, yolks and cheese.
            - Layer up and bake at 190C for 40 min.

            Serves 5
            """
        #expect(RecipeDishSplitter.split(text: bake, languages: Self.english) == nil)
        #expect(try Self.rows(Self.draft(bake).ingredients).contains("nutmeg"))
        #expect(try Self.row("a grating of lemon zest") == ["lemon zest"])
        #expect(try Self.row("a few good grinds of white pepper") == ["white pepper"])
        // A verb, and a food of its own.
        #expect(RecipeEyeAmount.food(of: "Grind white pepper over it") == nil)
        #expect(RecipeEyeAmount.food(of: "lump crab meat") == nil)
    }

    @Test func aFoodByEyeOpensTheListAndALooseCountIsItsFirst() throws {
        let skillet = try Self.draft("""
            Chickpea skillet for two

            Glug of sunflower oil
            1 red onion, sliced
            Pinch or two of cayenne
            1 can chickpeas
            a handful or so of spinach
            2 tbsp tahini

            Soften the onion in the oil, 8 min.
            Chickpeas and cayenne in, 5 min.
            Fold in the spinach and tahini.
            """)
        #expect(Self.rows(skillet.ingredients) == ["1 glug sunflower oil", "1 serving red onion", "1 pinch cayenne", "1 can chickpeas", "1 handful spinach", "2 tbsp tahini"])
        #expect(skillet.notes.isEmpty)
    }

    // MARK: - Yields and headings

    @Test func aYieldLineAndASpanishHeadingAreNoFoods() async throws {
        let arepas = try await Self.reading("""
            Arepas rellenas de pollo

            Cantidad: 10 arepas

            Ingredientes de la masa
            2 tazas de harina de maíz
            2 tazas de agua tibia
            1 cdta. de sal

            Ingredientes del relleno
            300 g de pollo
            1 aguacate
            2 cdas. de mayonesa

            Preparación
            1. Mezcla la harina con el agua y la sal.
            2. Forma las arepas y cocínalas 6 minutos por lado.
            3. Rellena con el pollo, el aguacate y la mayonesa.
            """, Self.spanish)
        #expect(arepas.dishServings == 10)
        #expect(arepas.parts.map(\.title) == ["Masa", "Relleno"])
        #expect(arepas.parts.map { $0.lines.count } == [3, 3])
        #expect(RecipeSectionHeadings.reading(of: "Ingredientes de la receta")?.part == nil)
    }

    @Test func partsATitleJoinsStayTwo() async throws {
        let toast = try await Self.reading("""
            Hummus + hummus toast

            Hummus (makes about 2 cups):
            1 can chickpeas
            3 tbsp tahini
            1 lemon, juiced
            1 garlic clove

            Blend everything until smooth. Loosen with ice water.

            Hummus toast (serves 4):
            4 slices sourdough
            1 cup hummus (above)
            1 cucumber, sliced

            Toast the bread, spread it with the hummus and top with the cucumber.
            """)
        #expect(toast.dishTitle == "Hummus + hummus toast")
        #expect(toast.parts.map(\.title) == ["Hummus (makes about 2 cups)", "Hummus toast"])
        #expect(toast.parts.map { $0.lines.count } == [4, 3])
        #expect(toast.parts.map(\.steps.isEmpty) == [false, false])
        #expect(toast.parts.last?.servings == 4)
    }

    // MARK: - Steps

    @Test func toFinishWithASentenceBehindItIsAStep() async throws {
        let chilli = try await Self.reading("""
            Bean chilli night

            Beans
            2 cans black beans
            1 onion
            500 ml stock

            Salsa
            3 tomatoes
            1 lime
            1 tsp salt

            Salsa: chop the tomatoes, dress them with the lime and salt.

            Beans: simmer the beans with the onion and stock for 30 minutes.

            To finish: 2 tbsp of salsa in each bowl, spoon over the beans, crumbled feta, coriander and a wedge of lime. Hot sauce if you like.
            """)
        #expect(chilli.parts.map(\.title) == ["Beans", "Salsa"])
        let steps = chilli.parts.flatMap(\.steps) + chilli.dishSteps
        #expect(steps.contains { $0.hasPrefix("To finish: 2 tbsp of salsa in each bowl") && $0.contains("wedge of lime") }, "\(steps)")
        // A list behind it is a part's still.
        #expect(RecipeLineSeveral.labelApart("To finish: 2 tbsp butter, 1 lemon", languages: Self.english) == ["To finish:", "2 tbsp butter, 1 lemon"])
    }

    @Test func anOvensMarkIsNoStepsNumber() throws {
        let text = """
            Cheese scones

            225g flour
            50g butter
            150 ml milk
            100g cheddar

            1. Rub the butter into the flour, then stir in the cheddar and milk.
            2. Heat the oven to 220°C / 200°C fan / 425°F / gas 3. Brush the tops with milk and bake 12 minutes.
            3. Cool on a rack.
            """
        for read in [try Self.draft(text), try Self.caption(text)] {
            #expect(read.steps.count == 3, "\(read.steps)")
            #expect(read.steps.dropFirst().first == "Heat the oven to 220°C / 200°C fan / 425°F / gas 3. Brush the tops with milk and bake 12 minutes.")
        }
    }

    // MARK: - Run-on text

    @Test func theMethodBehindTheLastFoodIsKept() throws {
        let matcha = try Self.caption("Iced maple matcha at home 🍵🧊 2 tsp matcha powder (ceremonial is nice), 1 tbsp maple syrup, 1/4 cup hot water, 3/4 cup oat milk, ice. Shake the matcha w the water and maple for like 15 secs til its frothy then pour over ice + top w the milk 💚 #matcha #icedlatte")
        #expect(Self.rows(matcha.ingredients) == ["2 tsp matcha powder", "1 tbsp maple syrup", "0.25 cup water", "0.75 cup oat milk"])
        #expect(matcha.steps.count == 1 && matcha.steps.first?.hasPrefix("Shake the matcha") == true, "\(matcha.steps)")
        let knots = try Self.caption("Lazy Sunday garlic knots 🧄 2 cans pizza dough, 1/2 cup melted butter, 4 cloves garlic, 1 tbsp parsley, 1/2 cup parmesan. Tie the dough in knots, brush w the butter and garlic, cover w foil. 375 for 20 min, uncover 10 more. Marinara from the jar for dipping. So good #garlicknots")
        #expect(knots.ingredients.count == 5, "\(Self.rows(knots.ingredients))")
        #expect(knots.steps.joined(separator: " ").contains("uncover 10 more. Marinara from the jar"), "\(knots.steps)")
    }

    @Test func everyFoodOfARunOnListIsKept() async throws {
        let text = "Pizza bianca. 450g (3 1/2 cups) bread flour, 5g (1 packet) instant yeast, 9g (2 tsp) salt, 320ml warm water, 3 tbsp olive oil plus more for the tin, sage, flaky salt. Mix flour, yeast, salt and water to a loose dough. Leave it covered overnight. Press into an oiled 9x13 tin and let it rise 2 hours. Bake 230C for 20 min."
        for read in [try Self.draft(text), try Self.caption(text)] {
            #expect(Self.rows(read.ingredients) == ["450 g bread flour", "5 g instant yeast", "9 g salt", "320 ml water", "3 tbsp olive oil", "sage", "flaky salt"])
        }
        // A weight behind a count is that food's still.
        #expect(try Self.row("3 leeks, 450g (1 lb), sliced thin").count == 1)
        let loaf = try await Self.reading("""
            Courgette and lime loaf

            For the loaf: 250g (2 cups) plain flour / 2 tsp baking powder / 1 tsp ground cardamom / 200g (1 cup + 1 tbsp) caster sugar / 3 eggs / 150ml sunflower oil / 1 lime, zest and juice / 50g pistachios, chopped

            For the icing: 80g butter / 160g icing sugar / 1 tbsp lime juice

            Whisk the eggs, sugar and oil. Fold in the dry things and the courgette. Bake at 170C for 50 minutes.
            """)
        #expect(loaf.parts.first.map { Self.rows($0.lines.map(\.line)) } == [
            "250 g plain flour", "2 tsp baking powder", "1 tsp ground cardamom", "200 g caster sugar", "3 serving eggs", "150 ml sunflower oil", "1 each lime zest", "1 each lime juice", "50 g pistachios"
        ])
    }

    @Test func whatASauceMakesTakesNothingFromItsFirstFood() throws {
        let sauce = try Self.draft("PEANUT SAUCE Makes about 1 1/2 cups 1 cup (250g) peanut butter 1/4 cup (60ml) soy sauce 2 tbsp honey 1 tbsp rice vinegar 1 tsp garlic powder 1/2 cup (120ml) hot water Put everything in a bowl and whisk. Add more water until it runs off a spoon. Keep it in a jar in the fridge up to 1 week.")
        #expect(Self.rows(sauce.ingredients).prefix(2) == ["1 cup peanut butter", "0.25 cup soy sauce"])
        #expect(sauce.servings == 1)
    }

    // MARK: - One line each

    @Test func aLineOfTimesOrCountsIsNoFood() throws {
        for text in ["""
            Lentil dip

            ⏲ 25 min   🍽 serves 6   🌱 vegan

            1 cup red lentils
            2 tbsp tahini
            1 lemon, juiced

            Method
            Boil the lentils until soft, 15 min. Blend with the tahini and lemon.
            """, """
            Lentil dip
            25 min, serves 6

            1 cup red lentils
            2 tbsp tahini

            Boil the lentils until soft. Blend with the tahini.
            """] {
            let dip = try Self.draft(text)
            #expect(dip.servings == 6)
            #expect(Self.rows(dip.ingredients).first == "1 cup red lentils")
            #expect(dip.notes.contains("25 min"))
        }
        let gnocchi = try Self.draft("""
            Tray Bake Gnocchi

            Ingredients 6 Servings 3 Dishes 1

            Ingredients

            500 g gnocchi
            1 pint cherry tomatoes
            1 tbsp olive oil

            Directions

            1. Oven to 400F.
            2. Roast it all 25 min.
            """)
        #expect(gnocchi.servings == 3)
        #expect(gnocchi.ingredients.count == 3)
    }

    @Test func aCountAndItsWeightAreOneAmount() throws {
        let soup = try Self.draft("""
            Aunt Rosa's root soup

            beef shin 2 lbs (1 kg)
            turnips - 3 medium, 1 lb
            parsnips - 2 large (12 oz/340g)
            celeriac - 1/2 head, about 2 cups diced
            onion 1 big
            tomato paste 2 Tbsp

            Boil the beef for 2 hours, skim the foam.
            Add the vegetables and cook 20 minutes.
            """)
        #expect(Self.rows(soup.ingredients) == ["2 lb beef shin", "1 lb turnips", "12 oz parsnips", "0.5 head celeriac", "1 serving big onion", "2 tbsp tomato paste"])
        #expect(try Self.row("1 lime in wedges") == ["1 serving lime"])
        #expect(try Self.row("4 lemon wedges") == ["4 wedge lemon"])
        // What is said of the food between the two is no part of either.
        #expect(try Self.row("Ghee - more than I admit, about 5 tbsp") == ["5 tbsp Ghee"])
    }

    @Test func whatIsSaidOfTheRecipeListsNothing() async throws {
        let samosas = try await Self.reading("""
            Samosas (Nani approved)

            You need 5 things for the dough and 6 for the filling 👇

            DOUGH
            2 cups flour
            1/4 cup oil
            1 tsp salt

            FILLING
            3 potatoes
            1 cup peas
            1 tsp cumin

            1. Knead the dough and rest it.
            2. Mash the potatoes with the peas and cumin.
            3. Fill, fold and fry.
            """)
        #expect(samosas.parts.map(\.title) == ["DOUGH", "FILLING"])
        #expect(samosas.dishSteps.count == 3, "the steps are the whole dish's")
        #expect(RecipeSectionHeadings.reading(of: "You need 2 eggs, 1 lemon")?.kind == .ingredients)
    }

    @Test func aLineOfFoodsBehindTheMethodIsOfTheList() throws {
        let trifle = try Self.draft("""
            Trifle cake (Uncle Ray)
            3 eggs
            1 cup caster sugar
            1 cup flour
            Beat the eggs with the sugar until pale. Fold in the flour. Bake 180C 25 min. Leave to cool in the tin.
            250 ml cream, raspberries, peaches, mint for top
            """)
        #expect(Self.rows(trifle.ingredients).suffix(4) == ["250 ml cream", "raspberries", "peaches", "mint"])
        // What is done with a food is none.
        #expect(try Self.row("2 burger buns, split, toasted to serve").count == 1)
        #expect(try Self.row("1 lime, quartered, pips out, to serve").count == 1)
        #expect(!trifle.steps.contains { $0.contains("raspberries") })
    }

    // MARK: - Told in one paragraph, and several dishes

    @Test func aRecipeToldInOneParagraphKeepsItsFoodsAndItsSentences() throws {
        let spanish = "Natillas de mi tía: pon a calentar 1 litro de leche con una vaina de vainilla y la cáscara de una naranja. Añade 40 g de maicena disuelta y remueve a fuego suave 10 minutos. Echa 90 g de azúcar, cocina 3 minutos más y reparte en vasitos. Galleta molida por encima."
        for text in [spanish, RecipePostCaption.lines(fromRunOn: spanish, languages: Self.spanish)] {
            let read = try Self.draft(text, Self.spanish)
            #expect(read.name == "Natillas de mi tía")
            #expect(Self.rows(read.ingredients) == ["1 l leche", "40 g maicena disuelta", "90 g azúcar"])
            #expect(read.steps.count == 4 && read.steps.last == "Galleta molida por encima.", "\(read.steps)")
            #expect(read.steps.contains("Echa 90 g de azúcar, cocina 3 minutos más y reparte en vasitos."))
        }
        let english = "Nan's semolina pudding: bring 1 litre whole milk to the boil with a strip of lemon peel. Add 90 g semolina and simmer 10 minutes, stirring. Stir in 80 g sugar, cook 3 minutes more and spoon into bowls. Nutmeg on top."
        for read in [try Self.draft(english), try Self.caption(english)] {
            #expect(Self.rows(read.ingredients) == ["1 l whole milk", "90 g semolina", "80 g sugar"])
            #expect(read.steps.count == 4 && read.steps.last == "Nutmeg on top.", "\(read.steps)")
        }
    }

    @Test func aFoodOnlyAStepOfARunOnTextStatesIsARow() throws {
        let stocked = try Self.caption("Quick corn soup 2 cups corn, 1 onion, 2 tbsp butter. Fry the onion in the butter until soft. Add 500 ml stock and the corn and simmer 15 minutes. Blend it and serve.")
        #expect(Self.rows(stocked.ingredients) == ["2 cup corn", "1 serving onion", "2 tbsp butter", "500 ml stock"])
        #expect(stocked.steps.contains("Add 500 ml stock and the corn and simmer 15 minutes."))
        // One the list names is there already.
        #expect(try Self.caption("Quick corn soup 2 cups corn, 1 onion, 2 tbsp butter. Melt 1 tbsp butter in a pan and fry the onion. Add the corn and simmer 15 minutes. Blend it and serve.").ingredients.count == 3)
    }

    @Test func numberedRecipesWithTheirListsOnOneLineAreDishes() throws {
        let text = """
            Sunday batch cook (3 recipes)

            Recipe 1: Smoky Pork
            Ingredients: 2 lb pork loin, 1/4 cup olive oil, 2 tbsp lime juice, 1 tbsp cumin, 3 garlic cloves
            Method: Marinate 2 hours. Roast at 400F for 25 minutes.

            Recipe 2: Herby Couscous
            Ingredients: 1 1/2 cups couscous, 2 cups vegetable broth, 1 lemon, 1/2 cup parsley
            Method: Pour the hot broth over the couscous. Stir in the lemon juice and parsley.

            Recipe 3: Charred Carrots
            Ingredients: 2 lb carrots, 2 tbsp olive oil, 1/2 tsp salt
            Method: Toss and roast at 425F for 20 minutes.
            """
        for written in [text, RecipePostCaption.lines(fromRunOn: text, languages: Self.english)] {
            let split = try #require(RecipeDishSplitter.split(text: written, languages: Self.english))
            #expect(split.dishes.map(\.title) == ["Smoky Pork", "Herby Couscous", "Charred Carrots"])
            let counts = try split.dishes.map { dish in try Self.draft(dish.blocks.flatMap(\.lines).joined(separator: "\n")).ingredients.count }
            #expect(counts == [5, 4, 3])
        }
    }
}
