import AIProviders
import AppServices
import CloudKitSync
import DiaryStore
import FernletDomainModel
import FernletFoundation
import FoodCatalog
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The store's products and foods and an open household (household step 2e, the owner's picks of 2026-12-12): what the person
/// saves goes up and nothing else does, a scan and a search find the others' without any of it becoming theirs, and what they
/// use in a recipe is a copy. Rae's phone is a real `FernletStore`; Mike is simulated.
@MainActor
@Suite(.serialized)
struct HouseholdStoreFoodsTests {
    @MainActor
    struct Pantry {
        let house: SimHouse
        let app: FernletStore
        let runtime: HouseholdRuntime
        /// Who is simulated beside Rae.
        var others = ["mike"]

        /// One turn: Rae's phone refreshes, carries out what waits, and sends; the others read and send.
        func turn(_ rounds: Int = 2) async {
            for _ in 0 ..< rounds {
                await runtime.refresher.pulledDown()
                await runtime.desksSettled()
                _ = await runtime.session.send(now: Date())
                await house.refresh(others)
            }
            await runtime.refresher.pulledDown()
            await runtime.desksSettled()
        }

        /// What Mike reads of Rae's.
        func mikes() async -> [HouseholdSharedFood] {
            let shelf = HouseholdFoodShelf(await house.phone("mike").session.replica, now: Date())
            return shelf.foods.values.filter { !$0.isMine }.sorted { $0.food.name < $1.food.name }
        }

        func mikesNames() async -> [String] { await mikes().map(\.food.name) }

        /// Mike puts a food in, or changes it, as his own phone would, so many minutes ago: a row says its time to the second.
        @discardableResult
        func mikePuts(_ food: FoodItem, minutesAgo: Double = 10) async throws -> HouseholdFoodKey { try await puts("mike", food, minutesAgo: minutesAgo) }

        /// The same of any of the others.
        @discardableResult
        func puts(_ label: String, _ food: FoodItem, minutesAgo: Double = 10) async throws -> HouseholdFoodKey {
            var body = HouseholdFoodBody()
            try body.take(food, at: Date().addingTimeInterval(-60 * minutesAgo))
            let item = HouseholdItemID(uuid: food.id), phone = await house.phone(label)
            try await phone.session.put(HouseholdFoodKind(of: food).row, item: item, body: try body.encoded(), now: Date())
            await house.refresh([label])
            await turn()
            return HouseholdFoodKey(author: phone.member, item: item)
        }

        /// One of the others puts a recipe in, with its foods.
        @discardableResult
        func puts(_ label: String, _ recipe: RecipeDefinition, foods: [FoodItem]) async throws -> HouseholdRecipeKey {
            var body = HouseholdRecipeBody()
            try body.take(HouseholdRecipeContent(recipe: recipe, foods: foods), at: Date())
            let item = HouseholdItemID(uuid: recipe.id), phone = await house.phone(label)
            try await phone.session.put(.recipe, item: item, body: try body.encoded(), photo: HouseholdPhotoEdit.none, now: Date())
            await house.refresh([label])
            await turn()
            return HouseholdRecipeKey(author: phone.member, item: item)
        }
    }

    /// Mike and Rae (and whoever else is among `others`), sharing the basics only (products start shared all the same), Rae's
    /// phone as a store.
    static func pantry(_ others: [String] = ["mike"]) async throws -> Pantry {
        let house = SimHouse()
        // The store asks the real clock.
        await house.advance(Date().timeIntervalSince(await house.now))
        try await house.foundHousehold(["mike", "rae"] + others.filter { $0 != "mike" })
        try await house.phone("mike").session.edit {
            try $0.putJoint(.sharingSetting, item: HouseholdRowReading.sharingItem, body: HouseholdRowReading.body(for: .basics), now: Date())
        }
        await house.refreshAll(rounds: 2)
        let rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app)
        let pantry = Pantry(house: house, app: app, runtime: runtime, others: others)
        await pantry.turn()
        return pantry
    }

    private nonisolated static let code = PantryFixtures.cerealCode
    private nonisolated static let otherCode = "96385074"

    /// A product whose label was scanned and named.
    private nonisolated static func label(_ name: String, barcode: String = otherCode, protein: Double = 8) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: name, quantity: 1, unit: "serving", protein: protein, carbs: 6, fat: 16, barcode: barcode,
                                    servingDescription: "2 tbsp")
    }

    private static func webProduct(_ name: String, protein: Int = 5) throws -> ImportedFoodProduct {
        ImportedFoodProduct(sourceURL: try #require(URL(string: "https://northfieldmills.example/bar")), name: name, brand: "Northfield Mills",
                            servingSize: "30 g", calories: 120, macros: Macros(protein: protein, carbs: 15, fat: 5), micronutrients: Micronutrients())
    }

    private func flour(_ carbs: Double = 140) -> ManualRecipeIngredientInput {
        ManualRecipeIngredientInput(name: "Flour", quantity: 200, unit: "g", protein: 20, carbs: carbs, fat: 2)
    }

    // MARK: - What goes up

    /// Pick 6: a scan, a web product and a food added by hand start shared, though the household shares the basics only. An
    /// ingredient typed into a recipe or a meal, and what came with an import, start just hers.
    @Test func whatIsScannedLookedUpOrAddedByHandStartsSharedAndAnIngredientDoesNot() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let clif = try OpenFoodFactsLookupTests.product(OpenFoodFactsLookupTests.clifJSON, code: OpenFoodFactsLookupTests.clifCode)
        _ = app.saveOpenFoodFactsFood(clif, named: "Energy bar")
        app.saveWebImportedFoodProduct(try Self.webProduct("Oat bar"))
        _ = app.saveCustomIngredient(Self.label("Peanut butter"), start: .shared())
        _ = app.saveCustomIngredient(ManualRecipeIngredientInput(name: "Salsa", quantity: 1, unit: "serving", protein: 1, carbs: 4, fat: 0), start: .shared())
        // Not these.
        _ = app.saveCustomIngredient(ManualRecipeIngredientInput(name: "Cumin", quantity: 5, unit: "g", protein: 1, carbs: 2, fat: 1))
        app.addRecipe(name: "Bread", servings: 4, ingredients: [flour()])
        let leeks = KitchenFixtures.food("Leeks")
        let friends = RecipeShareCodec.payload(for: KitchenFixtures.recipe("Soup", [leeks]), foodItems: [leeks])
        try app.importRecipe(from: String(decoding: JSONEncoder().encode(friends), as: UTF8.self))
        await pantry.turn()
        #expect(await pantry.mikesNames() == ["Energy bar", "Oat bar", "Peanut butter", "Salsa"])
        #expect(await pantry.mikes().map(\.kind) == [.scanned, .scanned, .scanned, .byHand])
        #expect(await pantry.mikes().allSatisfy { $0.food.lastVerified == nil }, "never when it was scanned")
        let board = app.household.foods
        #expect(board.isOn && board.entries(.household).count == 4)
        #expect(Set(board.entries(.justMine).map(\.food.name)).isSuperset(of: ["Cumin", "Flour"]), "on the page under Just you, with the switch")
        #expect(app.foodItems.contains { $0.name == "Leeks" } && !board.listing.entries.contains { $0.food.name == "Leeks" }, "those belong to their recipe")
        #expect(board.tag(try #require(app.foodItems.first { $0.name == "Salsa" }).id)?.isMe == true)
        #expect(board.tag(try #require(app.foodItems.first { $0.name == "Cumin" }).id) == nil)
    }

    /// The switch under the name decides, a food saved again stays where it is, and one that was only an ingredient becomes a
    /// product once its label is scanned.
    @Test func theSwitchDecidesAndASaveAgainMovesNothing() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let butter = try #require(app.saveCustomIngredient(Self.label("Peanut butter"), start: .shared(false)))
        #expect(app.household.foods.entry(butter.id)?.isShared == false)
        _ = app.saveCustomIngredient(Self.label("Peanut butter", protein: 9), start: .shared())
        #expect(app.household.foods.entry(butter.id)?.isShared == false, "she had taken it out: a scan again does not put it in")
        _ = app.saveCustomIngredient(Self.label("Peanut butter", protein: 9), start: .shared(true))
        #expect(app.household.foods.entry(butter.id)?.isShared == true)
        _ = app.saveCustomIngredient(ManualRecipeIngredientInput(name: "Oats", quantity: 1, unit: "serving", protein: 5, carbs: 27, fat: 3))
        let oats = try #require(app.foodItems.first { $0.name == "Oats" })
        #expect(app.household.foods.entry(oats.id)?.isShared == false)
        _ = app.saveCustomIngredient(Self.label("Oats", barcode: Self.code), start: .shared())
        #expect(app.household.foods.entry(oats.id)?.isShared == true)
        await pantry.turn()
        #expect(await pantry.mikes().map(\.food.macros.protein) == [8, 9])
    }

    /// Only an act publishes: not her own sync, not the background work, not a reload.
    @Test func aSyncAndTheBackgroundWorkPublishNothing() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let butter = try #require(app.saveCustomIngredient(Self.label("Peanut butter"), start: .shared()))
        await pantry.turn()
        let before = try #require(await pantry.mikes().first).rowDigest
        // Her other device's: a new product, and this one with other numbers. A sync brings both.
        var changed = butter
        changed.macros.protein = 20
        app.setBookForTesting(foodItems: [changed, PantryFixtures.scanned("From the iPad")])
        app.householdBookWasSynced()
        app.syncRecipeFoods()
        app.migrateRecipePartsAndSync()
        app.followDeletedFoods()
        await pantry.turn(3)
        #expect(await pantry.mikesNames() == ["Peanut butter"])
        #expect(await pantry.mikes().first?.rowDigest == before)
        #expect(app.household.foods.entries(.justMine).map(\.food.name) == ["From the iPad"], "it is on the page, with its switch")
        #expect(app.household.foods.entry(butter.id)?.food.macros.protein == 20, "and what she typed there is what she sees")
    }

    /// Rule 2: her phone holds an older text of a product than the household. Any save takes the newer one first, as brought.
    @Test func anySaveTakesTheHouseholdsNewerNumbersFirst() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let old = try #require(app.saveCustomIngredient(Self.label("Peanut butter"), start: .shared()))
        await pantry.turn()
        var draft = try #require(app.household.foodActions.editDraft(old.id))
        draft.protein = 11
        #expect(app.household.foodActions.save(draft, nil)?.macros.protein == 11)
        await pantry.turn()
        // An old copy of her foods comes back by sync.
        app.setBookForTesting(foodItems: [old])
        app.householdBookWasSynced()
        #expect(app.household.foods.entry(old.id)?.food.macros.protein == 11, "shown as the household has it")
        #expect(app.foodCatalog.scan(Self.otherCode)?.food.macros.protein == 11 && app.foodCatalog.scan(Self.otherCode)?.place == .own)
        #expect(app.foodItems.first { $0.id == old.id }?.macros.protein == 8, "a refresh writes nothing")
        _ = app.saveCustomIngredient(ManualRecipeIngredientInput(name: "Cumin", quantity: 5, unit: "g", protein: 1, carbs: 2, fat: 1))
        #expect(app.foodItems.first { $0.id == old.id }?.macros.protein == 11, "a save of something else took it in")
        await pantry.turn()
        #expect(await pantry.mikes().map(\.food.macros.protein) == [11], "and nothing old went up")
    }

    /// An ingredient typed under a shared product's name, with other numbers, is a food of her own: everybody's stays.
    @Test func otherNumbersUnderASharedProductsNameMakeAFoodOfOnesOwn() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let salsa = ManualRecipeIngredientInput(name: "Salsa", quantity: 100, unit: "g", protein: 1, carbs: 4, fat: 0)
        let shared = try #require(app.saveCustomIngredient(salsa, start: .shared()))
        await pantry.turn()
        var hot = salsa
        hot.carbs = 9
        let tacos = app.addRecipe(name: "Tacos", servings: 2, ingredients: [hot])
        #expect(tacos.ingredients.first?.foodItemId != shared.id)
        await pantry.turn()
        #expect(await pantry.mikes().map(\.food.macros.carbs) == [4])
    }

    // MARK: - Scans and searches

    /// Somebody else's goes to the amount sheet as it is; logging it keeps the numbers in the meal and stores nothing.
    @Test func aScanOfSomebodyElsesLogsItAndStoresNothing() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let cereal = PantryFixtures.scanned("Oat crunch cereal")
        try await pantry.mikePuts(cereal)
        var other = PantryFixtures.scanned("Oat crunch, big box", protein: 6)
        other.id = UUID()
        try await pantry.mikePuts(other, minutesAgo: 5)
        let scan = try #require(app.foodCatalog.scan(Self.code))
        #expect(scan.place == .household && scan.food.id == other.id, "the one changed last")
        #expect(scan.others.map(\.id) == [cereal.id], "and the other one tap away")
        #expect(app.household.foods.tag(scan.food.id)?.isMe == false)
        let meal = app.logBarcodeScannedFoodItem(scan.food, servings: 2)
        #expect(meal.macros.protein == 12 && meal.componentSnapshots.first?.foodItemId == other.id)
        #expect(app.foodItems.isEmpty, "nothing of it became hers")
        #expect(app.dataAttribution(for: meal) == FoodItemSource.openFoodFactsAttribution, "its licence line shows all the same")
        #expect(app.foodCatalog.results(for: "oat crunch", context: .userTyped).count == 2)
        await pantry.turn()
        #expect(await pantry.mikes().isEmpty)
        // Her own comes first once she has one.
        let own = try #require(app.saveCustomIngredient(Self.label("Cereal", barcode: Self.code), start: .shared()))
        #expect(app.foodCatalog.scan(Self.code)?.food.id == own.id)
        #expect(app.foodCatalog.scan(Self.code)?.others.count == 2)
    }

    /// Pick 7: used in a recipe, the product is a marked copy of her own with the numbers it had. It counts as nothing she
    /// saved: a scan still finds Mike's, the page and the book's products do not list it, and it never goes up as a product.
    @Test func somebodyElsesInARecipeIsAMarkedCopyThatKeepsItsNumbers() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        var cereal = PantryFixtures.scanned("Oat crunch cereal", sourceURL: "https://northfieldmills.example/crunch")
        (cereal.tags, cereal.source) = (["web-import"], .aiResolved)
        try await pantry.mikePuts(cereal)
        let row = ManualRecipeIngredientInput(name: cereal.name, selectedFoodItemId: cereal.id, quantity: 80, unit: "g")
        let granola = app.addRecipe(name: "Granola", servings: 2, ingredients: [row], startsShared: true)
        let copy = try #require(app.foodItems.first { $0.name == cereal.name })
        #expect(granola.ingredients.map(\.foodItemId) == [copy.id] && copy.id != cereal.id)
        #expect(copy.householdCopyOriginal == cereal.id)
        #expect(app.macroTotals(for: granola).protein == 8)
        #expect(app.webImportedFoodItems.isEmpty, "the recipe book lists no product of hers")
        #expect(app.cachedWebImportedFoodProduct(for: cereal.name) == nil)
        #expect(app.foodCatalog.scan(Self.code)?.food.id == cereal.id)
        #expect(app.household.foods.entry(copy.id) == nil)
        #expect(app.household.foods.othersImportedProducts.map(\.food.id) == [cereal.id])
        // Another recipe with the same one uses the same copy.
        app.addRecipe(name: "Muesli", servings: 2, ingredients: [row], startsShared: false)
        #expect(app.foodItems.filter(\.isHouseholdCopy).count == 1)

        // Mike changes his: her recipe keeps what it had, and the next one takes the new numbers.
        cereal.macros.protein = 10
        try await pantry.mikePuts(cereal, minutesAgo: 5)
        #expect(app.foodCatalog.scan(Self.code)?.food.macros.protein == 10)
        #expect(app.macroTotals(for: try #require(app.recipes.first { $0.name == "Granola" })).protein == 8)
        app.addRecipe(name: "Bars", servings: 2, ingredients: [row], startsShared: false)
        #expect(app.macroTotals(for: try #require(app.recipes.first { $0.name == "Bars" })).protein == 20)
        #expect(await pantry.mikes().isEmpty, "no product went up with the recipe")
        // Looked up again by its name: a product of hers beside the copy, not over it.
        app.saveWebImportedFoodProduct(try Self.webProduct(cereal.name))
        #expect(app.webImportedFoodItems.count == 1 && app.webImportedFoodItems.first?.id != copy.id)
        #expect(app.macroTotals(for: try #require(app.recipes.first { $0.name == "Granola" })).protein == 8)
    }

    /// A fork and a recipe kept from a review reach the same door as the editor.
    @Test func everyRecipeThatTakesSomebodyElsesTakesACopy() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let cereal = PantryFixtures.scanned("Oat crunch cereal")
        try await pantry.mikePuts(cereal)
        let line = RecipeIngredient(foodItemId: cereal.id, quantity: 40, unit: "g")
        func recipe(_ name: String) -> RecipeDefinition {
            RecipeDefinition(name: name, servings: 1, ingredients: [line], source: "manual", createdAt: Date(), updatedAt: Date())
        }
        app.addForkedRecipe(recipe("Swapped"))
        app.commitResolution(MealResolution(meals: [], createdRecipes: [recipe("Kept")], confidence: .high, isFallback: false))
        #expect(app.recipes.count == 2 && app.recipes.allSatisfy { $0.ingredients.first?.foodItemId != cereal.id })
        let copies = app.foodItems.filter(\.isHouseholdCopy)
        #expect(copies.count == 1 && app.foodItems.count == 1)
        // Looked up by its barcode later: a product of hers beside the copy, not over it.
        var items = app.foodItems, looked = PantryFixtures.scanned("Cereal", protein: 9)
        looked.id = UUID()
        #expect(OpenFoodFactsImport.upsert(looked, into: &items).id == looked.id && items.count == 2)
    }

    /// With no household, in a decoy, with products off here, while everything is deleted and once she left: a scan and a search
    /// find her own alone, every action does nothing, and what is saved then is not put in later.
    @Test func whereThereIsNoHouseholdOnlyOnesOwnIsFound() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let cereal = PantryFixtures.scanned("Oat crunch cereal")
        let key = try await pantry.mikePuts(cereal)
        let own = try #require(app.saveCustomIngredient(Self.label("Peanut butter"), start: .shared(false)))
        func findsOnlyOwn() -> Bool {
            app.foodCatalog.scan(Self.code) == nil && app.foodCatalog.results(for: "oat crunch", context: .userTyped).isEmpty
                && app.foodCatalog.items(ids: [cereal.id]).isEmpty && app.foodCatalog.scan(Self.otherCode)?.food.id == own.id
        }
        #expect(!findsOnlyOwn())

        app.duressSessionActive = true
        #expect(app.householdFoods == nil && findsOnlyOwn())
        #expect(app.household.foods == HouseholdFoodBoard())
        let actions = app.household.foodActions
        actions.setShared(own.id, true)
        actions.putInAll([.scanned, .byHand])
        #expect(actions.editDraft(own.id) == nil && actions.versionDraft(key) == nil && !actions.delete(own.id))
        let decoy = try #require(app.saveCustomIngredient(ManualRecipeIngredientInput(name: "Made in a decoy", quantity: 1, unit: "serving"), start: .shared()))
        app.duressSessionActive = false
        app.applyHouseholdGate(force: true)
        await pantry.turn()
        #expect(await pantry.mikes().isEmpty, "nothing of the decoy goes up")
        #expect(app.household.foods.entry(decoy.id)?.isShared == false)
        #expect(app.foodCatalog.scan(Self.code)?.food.id == cereal.id, "back with the household")

        #expect(await app.household.actions.setPart(.products, false))
        await pantry.turn()
        #expect(findsOnlyOwn() && !app.household.foods.isOn && app.household.foods.listing.isSwitchedOffHere)
        _ = app.saveCustomIngredient(ManualRecipeIngredientInput(name: "Made with it off", quantity: 1, unit: "serving"), start: .shared())
        #expect(await app.household.actions.setPart(.products, true))
        await pantry.turn()
        #expect(await pantry.mikes().isEmpty)
        #expect(app.foodCatalog.scan(Self.code)?.food.id == cereal.id)

        app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        app.applyHouseholdGate()
        await HouseholdAppRig.wait { app.household.foods.isPaused }
        #expect(app.foodCatalog.scan(Self.code)?.food.id == cereal.id && app.household.foods.isPaused, "paused, what is here still scans")

        #expect(await app.closeHouseholdForWipe())
        #expect(app.householdFoods == nil && pantry.runtime.foods == nil && findsOnlyOwn())
        #expect(app.household.foods == HouseholdFoodBoard())
    }

    /// Pick 8: their products stay behind. What a copied recipe brings along is the recipe's, so a scan does not find it.
    @Test func leavingLeavesTheOthersProductsBehind() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let cereal = PantryFixtures.scanned("Oat crunch cereal")
        try await pantry.mikePuts(cereal)
        var body = HouseholdRecipeBody()
        let granola = KitchenFixtures.recipe("Mike's granola", [cereal])
        try body.take(HouseholdRecipeContent(recipe: granola, foods: [cereal]), at: Date())
        try await pantry.house.phone("mike").session.put(.recipe, item: HouseholdItemID(uuid: granola.id), body: try body.encoded(), now: Date())
        await pantry.house.refresh(["mike"])
        let butter = try #require(app.saveCustomIngredient(Self.label("Peanut butter"), start: .shared()))
        await pantry.turn()
        _ = HouseholdCopyGroups.standard?.remove()
        defer { _ = HouseholdCopyGroups.standard?.remove() }
        #expect(await app.leaveHousehold())
        await pantry.runtime.desksSettled()
        #expect(app.foodCatalog.scan(Self.code) == nil, "Mike's stayed there, also where his recipe came along")
        #expect(app.foodCatalog.scan(Self.otherCode)?.food.id == butter.id, "her own stay")
        let copy = try #require(app.recipes.first { $0.name == "Mike's granola" })
        #expect(app.foods(of: copy).map(\.macros.protein) == [4], "the copied recipe keeps its food")
        #expect(app.foodItems.filter(\.isHouseholdCopy).map(\.name) == ["Oat crunch cereal"] && app.webImportedFoodItems.isEmpty)
    }

    /// Pick 5's limit: what reads a whole meal in words, or a photo of one, never finds a household food.
    @Test func wholeMealReadingAndMealPhotosNeverFindTheOthers() async throws {
        let pantry = try await Self.pantry(), app = pantry.app
        let stew = PantryFixtures.byHand("Zorblatt stew")
        try await pantry.mikePuts(stew)
        #expect(app.foodCatalog.results(for: "zorblatt stew", context: .userTyped).map(\.id) == [stew.id], "a typed search does")
        let answer = MealPhotoAnswer(showsFood: true, dish: "Zorblatt stew", foods: [MealPhotoFood(name: "zorblatt stew", grams: 200, isUnsure: false)])
        for typed in [nil, "zorblatt stew"] {
            let draft = MealPhotoBinder.draft(from: answer, typedName: typed, mealType: .dinner, catalog: app.foodCatalog, namesDish: true)
            #expect(draft?.items.contains { $0.component.foodItemId == stew.id } != true)
        }
        let read = await app.resolveMeals(from: "zorblatt stew")
        #expect(!read.meals.flatMap(\.componentSnapshots).contains { $0.foodItemId == stew.id })
        // Nor after she logged it, or picked it once for those words.
        app.logCatalogFoodItem(stew)
        app.rememberFoodSearchCorrections([try #require(FoodSearchCorrection(searchText: "zorblatt stew", foodItemID: stew.id))])
        let again = await app.resolveMeals(from: "zorblatt stew")
        #expect(!again.meals.flatMap(\.componentSnapshots).contains { $0.foodItemId == stew.id })
        #expect(MealPhotoBinder.draft(from: answer, typedName: nil, mealType: .dinner, catalog: app.foodCatalog, namesDish: true)?
            .items.contains { $0.component.foodItemId == stew.id } != true)
    }
}
