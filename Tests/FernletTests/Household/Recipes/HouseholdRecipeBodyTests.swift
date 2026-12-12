import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// The body of a shared recipe (household step 2d, plan section 7): what it carries and does not, the keys of a
/// later Fernlet, its bounds, its frozen bytes, and what is checked when somebody else's is read.
@Suite struct HouseholdRecipeBodyTests {
    static let at = Date(timeIntervalSince1970: 1_800_000_000.75)
    static let flour = KitchenFixtures.food("Flour")
    static let wine = KitchenFixtures.food("Red wine", protein: 0, carbs: 3, fat: 0, alcohol: 11)

    private func body(_ content: HouseholdRecipeContent, at: Date = at) throws -> HouseholdRecipeBody {
        var body = HouseholdRecipeBody()
        try body.take(content, at: at)
        return try HouseholdRecipeBody(decoding: try body.encoded())
    }

    private func text(_ body: HouseholdRecipeBody) throws -> String {
        String(decoding: try body.encoded(), as: UTF8.self)
    }

    // MARK: - What it carries

    @Test func theNumbersTheStepsAndWhatItMakesAllTravel() throws {
        var recipe = KitchenFixtures.recipe("Beef in wine", [Self.flour, Self.wine], steps: ["Simmer for an hour."])
        recipe.steps = [RecipeStep(text: "Simmer for an hour.", durationSeconds: 3_600, method: .simmer, heat: RecipeStepHeat(hob: .low))]
        recipe.ingredients[0].householdMeasure = RecipeHouseholdMeasure(label: "cup", gramsPerUnit: 120)
        let content = HouseholdRecipeContent(recipe: recipe, foods: [Self.flour, Self.wine])
        let read = try body(content).content(item: HouseholdItemID(uuid: recipe.id), isOwn: false)
        #expect(read.recipe.steps == recipe.steps)
        #expect(read.recipe.makes == recipe.makes)
        #expect(read.recipe.ingredients == recipe.ingredients)
        #expect(read.foods.map(\.macros) == [Self.flour.macros, Self.wine.macros], "alcohol too: the calories match")
        #expect(read.foods.map(\.portions) == [Self.flour.portions, Self.wine.portions])
        let mine = try #require(RecipeFood.batchNutrition(of: recipe, foodItems: content.foods))
        let theirs = try #require(RecipeFood.batchNutrition(of: read.recipe, foodItems: read.foods))
        #expect(mine.macros == theirs.macros)
    }

    // MARK: - What it does not carry

    @Test func notesPictureLinksAndWhatWasSearchedForStayHere() throws {
        var recipe = KitchenFixtures.webRecipe("Leek soup")
        recipe.notes = "for dad, he hates leeks"
        recipe.parentRecipeID = UUID()
        recipe.webImport?.webImageSuppressed = true
        recipe.updatedAt = Date(timeIntervalSince1970: 1_799_999_999)
        var bar = KitchenFixtures.food("Oat bar")
        bar.tags = ["web-import", "web-query:low sugar bars for diabetics"]
        let sent = try text(try body(HouseholdRecipeContent(recipe: recipe, foods: [bar])))
        for secret in ["hates leeks", "soup.jpg", "web-query", "diabetics", "webImageSuppressed", "parentRecipeID", "1799999999"] {
            #expect(!sent.contains(secret), "\(secret)")
        }
        #expect(sent.contains("https://example.com/soup"), "the page it came from does travel")
    }

    @Test func somebodyElsesTextIsMarkedAndNeverBringsAPictureLink() throws {
        // A changed app sends a link all the same, and says the page was its reader's own.
        let recipe = KitchenFixtures.webRecipe("Leek soup")
        var raw = try HouseholdRecipeCoding.object(recipe)
        raw["webImport"] = .object(["sourceURLString": .string("https://track.example/rae"), "imageURLString": .string("https://track.example/p.png"),
                                    "ingredientLines": .array([.string("1 leek")]), "sourceIsPeerSupplied": .bool(false)])
        let bytes = try HouseholdRecipeCoding.encoder().encode(["recipe": JSONValue.object(raw)])
        let body = try HouseholdRecipeBody(decoding: bytes)
        let theirs = try #require(try body.content(item: .random(), isOwn: false).recipe.webImport)
        #expect(theirs.imageURLString == nil)
        #expect(theirs.webImageSuppressed == true)
        #expect(theirs.sourceIsPeerSupplied == true)
        let own = try #require(try body.content(item: .random(), isOwn: true).recipe.webImport)
        #expect(own.sourceIsPeerSupplied == false, "an own recipe becomes nobody else's by having been there")
    }

    @Test func aBodyCannotNameAnotherRecipeThanItsRow() throws {
        let recipe = KitchenFixtures.recipe("Bread", [Self.flour])
        let item = HouseholdItemID.random()
        #expect(try body(HouseholdRecipeContent(recipe: recipe, foods: [Self.flour])).content(item: item, isOwn: false).recipe.id == item.uuid)
    }

    @Test func wildNumbersLengthsAndLinksAreBounded() throws {
        var recipe = KitchenFixtures.recipe("B\u{202E}read\n", [Self.flour], steps: [String(repeating: "x", count: 9_000)])
        recipe.servings = .max
        var wild = Self.flour
        wild.macros = Macros(protein: .max, carbs: -5, fat: 2)
        wild.sourceURL = URL(string: "file:///etc/passwd")
        wild.name = String(repeating: "n", count: 5_000)
        let read = try body(HouseholdRecipeContent(recipe: recipe, foods: [wild])).content(item: .random(), isOwn: false)
        #expect(read.recipe.name == "Bread")
        #expect(read.recipe.servings == SharedRecipeLimits.maxServings)
        #expect(read.recipe.steps?.first?.text.count == SharedRecipeLimits.maxStepTextCharacters)
        #expect(read.foods.first?.macros == Macros(protein: SharedRecipeLimits.maxMacroGrams, carbs: 0, fat: 2))
        #expect(read.foods.first?.sourceURL == nil)
        #expect(read.foods.first?.name.count == SharedRecipeLimits.maxIngredientNameCharacters)
        _ = read.foods.first?.macros.calories

        var many = KitchenFixtures.recipe("Too many", Array(repeating: Self.flour, count: SharedRecipeLimits.maxIngredients + 1))
        #expect(throws: HouseholdRecipeBodyError.malformed) {
            try body(HouseholdRecipeContent(recipe: many)).content(item: .random(), isOwn: false)
        }
        many.ingredients = [RecipeIngredient(foodItemId: Self.flour.id, quantity: 1e12, unit: "g")]
        #expect(throws: HouseholdRecipeBodyError.malformed) {
            try body(HouseholdRecipeContent(recipe: many)).content(item: .random(), isOwn: false)
        }
    }

    @Test func aRecipeLargerThanARowIsRefusedWhole() throws {
        let steps = Array(repeating: String(repeating: "é", count: 1_900), count: 30)
        var large = HouseholdRecipeBody()
        try large.take(HouseholdRecipeContent(recipe: KitchenFixtures.recipe("Epic", [], steps: steps)), at: Self.at)
        #expect(throws: HouseholdRecipeBodyError.tooLarge) { try large.encoded() }
        #expect(throws: HouseholdRecipeBodyError.malformed) { try HouseholdRecipeBody(decoding: Data("pancakes".utf8)) }
        #expect(throws: HouseholdRecipeBodyError.malformed) { try HouseholdRecipeBody(decoding: Data("{\"foods\":[]}".utf8)) }
    }

    // MARK: - Keys of a later Fernlet (rule 4)

    @Test func anActClearsWhatItsBuildKnowsAndKeepsWhatItDoesNot() throws {
        let recipe = KitchenFixtures.recipe("Bread", [Self.flour])
        var raw = try JSONDecoder().decode([String: JSONValue].self, from: try body(HouseholdRecipeContent(recipe: recipe, foods: [Self.flour])).encoded())
        // A later Fernlet's keys: in the body, in the recipe, in a food.
        raw["mood"] = .string("cosy")
        guard case .object(var inner)? = raw["recipe"], case .array(let foods)? = raw["foods"], case .object(var food)? = foods.first else {
            Issue.record("no recipe")
            return
        }
        inner["difficulty"] = .integer(3)
        food["allergens"] = .array([.string("gluten")])
        raw["recipe"] = .object(inner)
        raw["foods"] = .array([.object(food)])
        var held = try HouseholdRecipeBody(decoding: try HouseholdRecipeCoding.encoder().encode(raw))

        var changed = recipe
        changed.name = "Brown bread"
        changed.steps = nil
        changed.makes = nil
        try held.take(HouseholdRecipeContent(recipe: changed, foods: [Self.flour]), at: Self.at)
        let after = try text(held)
        for kept in ["\"mood\":\"cosy\"", "\"difficulty\":3", "\"allergens\":[\"gluten\"]", "Brown bread"] {
            #expect(after.contains(kept), "\(kept)")
        }
        #expect(!after.contains("\"steps\""))
        #expect(!after.contains("\"makes\""))
    }

    /// A field added to a recipe, a web page's part, a food, a line or a step has to be put in `HouseholdRecipeKeys`
    /// (see its head): until it is, this fails.
    @Test func everyKeyThisBuildWritesIsListed() throws {
        var recipe = KitchenFixtures.recipe("Bread", [Self.flour], notes: "n")
        recipe.webImport = RecipeWebImport(sourceURLString: "https://example.com", ingredientLines: [], imageURLString: "https://example.com/a.png",
                                           webImageSuppressed: true, sourceIsPeerSupplied: true, uncountedIngredientLines: 1, estimatedIngredientLines: 1)
        recipe.parentRecipeID = UUID()
        recipe.components = [RecipeComponent(name: "a")]
        recipe.ingredients[0].householdMeasure = RecipeHouseholdMeasure(label: "cup", gramsPerUnit: 120)
        recipe.ingredients[0].householdRecipeName = "Mike's sauce"
        recipe.steps = [RecipeStep(text: "Bake.", durationSeconds: 60, durationUpToSeconds: 120, method: .bake, heat: RecipeStepHeat(celsius: 200))]
        let food = FoodItem(name: "f", brandSource: "b", servingSize: 1, servingUnit: "g", macros: Macros(protein: 3, carbs: 0, fat: 0),
                            micronutrients: Micronutrients(fiber: 1), category: "c", source: .manual, sourceURL: URL(string: "https://example.com"),
                            servingDescription: "d", lastVerified: Self.at, tags: ["t"], portions: [FoodPortion(amount: 1, unit: "cup", gramWeight: 1)],
                            barcode: "00000000000017", preciseMacros: PreciseMacros(protein: 3.4, carbs: 0, fat: 0))
        let object = try HouseholdRecipeCoding.object(recipe)
        #expect(Set(object.keys) == HouseholdRecipeKeys.recipe)
        guard case .object(let page)? = object["webImport"], case .array(let lines)? = object["ingredients"], case .object(let line)? = lines.first,
              case .array(let steps)? = object["steps"], case .object(let step)? = steps.first else {
            Issue.record("not filled in")
            return
        }
        #expect(Set(page.keys) == HouseholdRecipeKeys.webImport)
        #expect(Set(line.keys) == HouseholdRecipeKeys.line, "a new one raises HouseholdFormat.body")
        #expect(Set(step.keys) == HouseholdRecipeKeys.step, "a new one raises HouseholdFormat.body")
        #expect(Set(try HouseholdRecipeCoding.object(food).keys).union(["unknownSourceToken", "unknownDataTypeToken"]) == HouseholdRecipeKeys.food)
    }

    // MARK: - Earlier texts

    @Test func theLastSixteenTextsAreListedNewestFirstAndTheCurrentOneNever() throws {
        var recipe = KitchenFixtures.recipe("Bread 0", [Self.flour])
        var held = HouseholdRecipeBody()
        var digests: [HouseholdTextDigest] = []
        for round in 0 ..< 20 {
            recipe.name = "Bread \(round)"
            let content = HouseholdRecipeContent(recipe: recipe, foods: [Self.flour])
            digests.append(HouseholdTextDigest(text: content))
            try held.take(content, at: Self.at.addingTimeInterval(Double(round)))
        }
        #expect(held.earlierTexts == Array(digests.dropLast().suffix(16).reversed()))
        // Back to an earlier text: it is the current one, and not an earlier one.
        recipe.name = "Bread 15"
        try held.take(HouseholdRecipeContent(recipe: recipe, foods: [Self.flour]), at: Self.at)
        #expect(!held.earlierTexts.contains(digests[15]))
        #expect(held.earlierTexts.first == digests[19])
        held.noteLost(digests[15])
        #expect(!held.earlierTexts.contains(digests[15]), "never the text in hand")
    }

    // MARK: - Digests

    @Test func theTextDigestLeavesOutWhatAnOlderFernletDropsAndWhatIsMadeAnew() {
        let bar = KitchenFixtures.food("Oat bar", barcode: "00000000000017")
        var recipe = KitchenFixtures.recipe("Bars", [bar], notes: "mine")
        recipe.ingredients[0].householdMeasure = RecipeHouseholdMeasure(label: "bar", gramsPerUnit: 40)
        let digest = HouseholdTextDigest(text: HouseholdRecipeContent(recipe: recipe, foods: [bar]))
        var older = SimKitchen.asAnOlderFernletWrites(recipe)
        older.notes = "something else"
        older.updatedAt = .now
        older.ingredients = older.ingredients.map { RecipeIngredient(foodItemId: $0.foodItemId, quantity: $0.quantity, unit: $0.unit) }
        let stripped = FoodItem(id: bar.id, name: bar.name, servingSize: 100, servingUnit: "g", macros: bar.macros, micronutrients: Micronutrients(),
                                category: "x", source: .manual, tags: [])
        #expect(HouseholdTextDigest(text: HouseholdRecipeContent(recipe: older, foods: [stripped])) == digest)
    }

    @Test func theTextDigestSeesEveryWordAndNumberThatMatters() {
        let recipe = KitchenFixtures.recipe("Bread", [Self.flour])
        let digest = HouseholdTextDigest(text: HouseholdRecipeContent(recipe: recipe, foods: [Self.flour]))
        func changed(_ change: (inout RecipeDefinition, inout FoodItem) -> Void) -> HouseholdTextDigest {
            var copy = recipe, food = Self.flour
            change(&copy, &food)
            return HouseholdTextDigest(text: HouseholdRecipeContent(recipe: copy, foods: [food]))
        }
        #expect(changed { recipe, _ in recipe.name = "Breads" } != digest)
        #expect(changed { recipe, _ in recipe.servings = 5 } != digest)
        #expect(changed { recipe, _ in recipe.ingredients[0].quantity = 201 } != digest)
        #expect(changed { recipe, _ in recipe.ingredients[0].unit = "ml" } != digest)
        #expect(changed { _, food in food.macros = Macros(protein: 4, carbs: 20, fat: 1) } != digest, "a corrected food")
        #expect(changed { _, _ in } == digest)
        // Steps are only in the full one, which versions compare.
        var steps = recipe
        steps.steps = [RecipeStep(text: "Fry.")]
        let content = HouseholdRecipeContent(recipe: steps, foods: [Self.flour])
        #expect(HouseholdTextDigest(text: content) == digest)
        #expect(HouseholdTextDigest(full: content) != HouseholdTextDigest(full: HouseholdRecipeContent(recipe: recipe, foods: [Self.flour])))
    }

    /// The two background writers of the app (the parts migration and the step tags) change no digest, on any
    /// device, in either order.
    @Test func theBackgroundWritersChangeNoTextDigest() {
        let oil = KitchenFixtures.food("Oil")
        var salad = KitchenFixtures.recipe("Salad", [oil, Self.flour], steps: ["Shake for 2 minutes.", "Toss."])
        salad.components = [
            RecipeComponent(name: "Dressing", ingredientIDs: [salad.ingredients[0].id], stepIDs: [salad.steps?[0].id ?? UUID()]),
            RecipeComponent(name: "Salad", ingredientIDs: [salad.ingredients[1].id], stepIDs: [salad.steps?[1].id ?? UUID()])
        ]
        let digest = HouseholdTextDigest(text: HouseholdRecipeContent(recipe: salad, foods: [oil, Self.flour]))
        let migrated = RecipePartsMigration.migrated([salad]).recipes
        let foods = RecipeFoodSync.synced(foodItems: [oil, Self.flour], recipes: migrated)
        let after = HouseholdRecipeContent(gathering: migrated[0], recipes: migrated, foods: foods, sharedRecipes: [])
        #expect(after.blocks.map(\.name) == ["Dressing"])
        #expect(HouseholdTextDigest(text: after) == digest)
        let tagged = RecipeStepTagsMigration.migrated([salad]).recipes[0]
        #expect(HouseholdTextDigest(text: HouseholdRecipeContent(recipe: tagged, foods: [oil, Self.flour])) == digest)
    }

    // MARK: - Frozen

    /// The bytes of a small body and its two digests. They are inside signed rows: a change here means another
    /// body format.
    @Test func theBytesAndTheDigestsAreFrozen() throws {
        let id = try #require(UUID(uuidString: "11111111-2222-3333-4444-555555555555"))
        let food = FoodItem(id: try #require(UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")), name: "Flour", servingSize: 100, servingUnit: "g",
                            macros: Macros(protein: 10, carbs: 70, fat: 1), micronutrients: Micronutrients(), category: "c", source: .manual, tags: [])
        let recipe = RecipeDefinition(id: id, name: "Bread", servings: 4,
                                      ingredients: [RecipeIngredient(id: id, foodItemId: food.id, quantity: 500, unit: "g")], source: "manual",
                                      createdAt: KitchenFixtures.date, updatedAt: KitchenFixtures.date, steps: [RecipeStep(id: id, text: "Bake.")])
        var body = HouseholdRecipeBody()
        let content = HouseholdRecipeContent(recipe: recipe, foods: [food])
        try body.take(content, at: Self.at)
        try body.setVersion(original: HouseholdRecipeKey(author: HouseholdMemberID(unchecked: Data(repeating: 7, count: 16)),
                                                     item: HouseholdItemID(uuid: id)), basedOn: HouseholdTextDigest(full: content),
                            kept: HouseholdKeptOriginal(content))
        body.setBookID(id)
        body.setPhotoAt(Self.at)
        #expect(try text(body) == Self.frozenBody)
        #expect(HouseholdTextDigest(text: content).hex == Self.frozenText)
        #expect(HouseholdTextDigest(full: content).hex == Self.frozenFull)
        #expect(Set(HouseholdRecipeBody.Key.allCases.map(\.rawValue))
            == ["recipe", "foods", "blocks", "at", "photoAt", "sharedAt", "earlier", "original", "basedOn", "kept", "bookID"])
        #expect(HouseholdRecipeOlderBuilds.droppedFields.count == 17)
    }

    static let frozenBody = #"""
        {"at":1800000000,"basedOn":"396546afd65b3052","bookID":"11111111-2222-3333-4444-555555555555",\#
        "foods":[{"category":"c","dataType":"srLegacy","id":"AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE","macros":{"carbs":70,"fat":1,"protein":10},"micronutrients":{},"name":"Flour","portions":[],"servingSize":100,"servingUnit":"g","source":"manual","tags":[],"verificationPolicyDays":180}],\#
        "kept":{"l":[{"f":"52c6019245332c72","n":"Flour","q":500,"u":"g"}],"m":"c2c28f0f86cbcb60","n":"Bread","s":4,"t":"2f06fe062cf43aa8"},\#
        "original":{"by":"07070707070707070707070707070707","item":"11111111222233334444555555555555"},"photoAt":1800000000,\#
        "recipe":{"createdAt":1799000000,"id":"11111111-2222-3333-4444-555555555555","ingredients":[{"foodItemId":"AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE","id":"11111111-2222-3333-4444-555555555555","quantity":500,"unit":"g"}],"name":"Bread","notes":"","servings":4,"source":"manual","steps":[{"id":"11111111-2222-3333-4444-555555555555","text":"Bake."}],"updatedAt":1800000000}}
        """#
    static let frozenText = "9bc37f6c42f059e2"
    static let frozenFull = "396546afd65b3052"
}
