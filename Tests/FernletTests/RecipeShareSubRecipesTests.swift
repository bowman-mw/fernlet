import Foundation
import Testing
import FernletDomainModel
import FernletExchange
import FernletSocial
import FoodCatalog
@testable import Fernlet

/// Recipes as building blocks, step 6 (design §9, pick P09a): a recipe that uses others is shared with
/// them, older readers still total it and see the sub-recipes' steps, and the hash-covered packet sends
/// the sub-recipes as fixed ingredients.
@MainActor
struct RecipeShareSubRecipesTests {
    /// A store holding Pasta, which uses 2 of Dragonfruit sauce's 4 servings.
    private func pastaStore() -> (store: FernletStore, pasta: RecipeDefinition, sauce: RecipeDefinition) {
        let store = makeTestStore()
        let sauce = store.addRecipe(name: "Dragonfruit sauce", servings: 4,
                                    ingredients: [ManualRecipeIngredientInput(name: "Dragonfruit", quantity: 400, unit: "g",
                                                                              protein: 4, carbs: 80, fat: 0)],
                                    steps: [RecipeStep(text: "Blend")])
        let pasta = store.addRecipe(name: "Pasta", servings: 2,
                                    ingredients: [ManualRecipeIngredientInput(name: sauce.name, selectedFoodItemId: sauce.id,
                                                                              quantity: 2, unit: "serving"),
                                                  ManualRecipeIngredientInput(name: "Spaghetti", quantity: 200, unit: "g",
                                                                              protein: 26, carbs: 150, fat: 3)],
                                    steps: [RecipeStep(text: "Toss")])
        return (store, pasta, sauce)
    }

    private func localPayload(_ store: FernletStore, _ recipe: RecipeDefinition) throws -> SharedRecipePayload {
        try #require(store.proximityRecipeSharePayload(for: recipe).recipe.local)
    }

    @Test func theShareCarriesTheSubRecipeAndLabelledStepsForOlderReaders() throws {
        let (store, pasta, _) = pastaStore()
        let payload = try localPayload(store, pasta)
        #expect(payload.subRecipes?.map(\.name) == ["Dragonfruit sauce"])
        #expect(payload.ingredients.first?.subRecipeIndex == 0)
        #expect(payload.ingredients.first?.carbs == 40)   // 2 of 4 servings, inline for older readers
        #expect(payload.steps?.map(\.text) == ["Dragonfruit sauce: Blend", "Pasta: Toss"])
        #expect(payload.components?.map(\.name) == ["Dragonfruit sauce", "Pasta"])

        let decoded = try JSONDecoder().decode(SharedRecipePayload.self, from: JSONEncoder().encode(payload))
        #expect(decoded == payload)
    }

    @Test func badSubRecipeReferencesAreRefused() throws {
        let (store, pasta, _) = pastaStore()
        var payload = try localPayload(store, pasta)
        payload.ingredients[0].subRecipeIndex = 3
        #expect(throws: RecipeImportError.invalidPayload) {
            try JSONDecoder().decode(SharedRecipePayload.self, from: JSONEncoder().encode(payload))
        }
        var selfReferencing = try localPayload(store, pasta)
        selfReferencing.subRecipes?[0].ingredients[0].subRecipeIndex = 0
        #expect(throws: RecipeImportError.invalidPayload) {
            try JSONDecoder().decode(SharedRecipePayload.self, from: JSONEncoder().encode(selfReferencing))
        }
    }

    @Test func aSubRecipeNeverCarriesSubRecipesOfItsOwn() throws {
        let (store, pasta, _) = pastaStore()
        var payload = try localPayload(store, pasta)
        let nested = payload
        payload.subRecipes?[0].subRecipes = [nested]
        let decoded = try JSONDecoder().decode(SharedRecipePayload.self, from: JSONEncoder().encode(payload))
        #expect(decoded.subRecipes?[0].subRecipes == nil)
    }

    @Test func thePacketSendsSubRecipesAsFixedIngredientsWithTheirSteps() throws {
        let (store, pasta, _) = pastaStore()
        let packet = try RecipeExchangePacket(recipe: store.sharingDefinition(for: pasta),
                                              foodItems: store.foodCatalog.items(forRecipe: pasta), includesNotes: true)
        #expect(!packet.recipe.carriesSubRecipes)
        #expect(packet.formatVersion == RecipeExchangePacket.multipartFormatVersion)
        #expect(packet.recipe.steps?.map(\.text) == ["Dragonfruit sauce: Blend", "Pasta: Toss"])
        #expect(try RecipeExchangePacket.decode(packet.encodedData()) == packet)
    }

    /// A store holding Noodles, which uses Chili paste, which uses Chili oil. Every one of the three has
    /// notes and steps, and each holds the word "SECRET" so a leak shows anywhere in the sent bytes.
    private func storeOfThreeWithNotesAndSteps() -> (store: FernletStore, noodles: RecipeDefinition) {
        let store = makeTestStore()
        let oil = store.addRecipe(name: "Chili oil", servings: 8, notes: "SECRET oil note",
                                  ingredients: [ManualRecipeIngredientInput(name: "Rapeseed oil", quantity: 100, unit: "g",
                                                                            protein: 0, carbs: 0, fat: 100)],
                                  steps: [RecipeStep(text: "SECRET warm the oil")])
        let paste = store.addRecipe(name: "Chili paste", servings: 4, notes: "SECRET paste note",
                                    ingredients: [ManualRecipeIngredientInput(name: oil.name, selectedFoodItemId: oil.id,
                                                                              quantity: 2, unit: "serving"),
                                                  ManualRecipeIngredientInput(name: "Dragonfruit", quantity: 400, unit: "g",
                                                                              protein: 4, carbs: 80, fat: 0)],
                                    steps: [RecipeStep(text: "SECRET pound it")])
        let noodles = store.addRecipe(name: "Noodles", servings: 2, notes: "SECRET noodle note",
                                      ingredients: [ManualRecipeIngredientInput(name: paste.name, selectedFoodItemId: paste.id,
                                                                                quantity: 2, unit: "serving"),
                                                    ManualRecipeIngredientInput(name: "Spaghetti", quantity: 200, unit: "g",
                                                                                protein: 26, carbs: 150, fat: 3)],
                                      steps: [RecipeStep(text: "SECRET toss")])
        return (store, noodles)
    }

    /// "Include notes" off withholds the words of the recipes the shared one uses too, at every depth:
    /// nothing the person wrote in any of them is in the bytes that leave, and what is left still
    /// passes the receiver's decode and imports as three recipes with the same totals.
    @Test func notesOffWithholdsTheSubRecipesNotesAndStepsToo() throws {
        let (sender, noodles) = storeOfThreeWithNotesAndSteps()
        let share = sender.proximityRecipeSharePayload(for: noodles)
        #expect(share.recipe.local?.subRecipes?.map(\.notes) == ["SECRET oil note", "SECRET paste note"])

        let withheld = share.omittingShareNotes()
        let bytes = try JSONEncoder().encode(withheld)
        #expect(!String(decoding: bytes, as: UTF8.self).contains("SECRET"))
        #expect(!withheld.hasShareNotes)

        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: bytes)
        let subs = try #require(received.recipe.local?.subRecipes)
        #expect(subs.map(\.name) == ["Chili oil", "Chili paste"])
        #expect(subs.allSatisfy { $0.notes.isEmpty && $0.steps == nil })
        // Only the words go: every line, and every line's link to a sub-recipe, is as it was.
        #expect(subs.map(\.ingredients) == share.recipe.local?.subRecipes?.map(\.ingredients))
        #expect(received.recipe.local?.ingredients == share.recipe.local?.ingredients)

        let receiver = makeTestStore()
        _ = try receiver.importProximityRecipeShare(received)
        #expect(Set(receiver.recipes.map(\.name)) == ["Chili oil", "Chili paste", "Noodles"])
        #expect(receiver.recipes.allSatisfy { $0.notes.isEmpty && ($0.steps ?? []).isEmpty })
        let imported = try #require(receiver.recipes.first { $0.name == "Noodles" })
        #expect(receiver.macroTotals(for: imported) == sender.macroTotals(for: noodles))
    }

    /// With notes on, the sub-recipes go with every word they have.
    @Test func notesOnSendsTheSubRecipesNotesAndSteps() throws {
        let (sender, noodles) = storeOfThreeWithNotesAndSteps()
        let share = sender.proximityRecipeSharePayload(for: noodles)
        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(share))
        #expect(received.recipe.local == share.recipe.local)
        let subs = try #require(received.recipe.local?.subRecipes)
        #expect(subs.map(\.notes) == ["SECRET oil note", "SECRET paste note"])
        #expect(subs.map { $0.steps?.map(\.text) } == [["SECRET warm the oil"], ["SECRET pound it"]])
    }

    /// A sub-recipe's own partition is rewritten with its steps gone, or the receiver would refuse the
    /// whole share; and a note that only a sub-recipe has still counts as one the share carries.
    @Test func notesOffKeepsASubRecipesPartsValid() throws {
        let line = SharedRecipeIngredient(name: "Oil", quantity: 1, unit: "g", protein: 0, carbs: 0, fat: 1)
        let sauce = SharedRecipePayload.assembled(name: "Sauce", servings: 2, notes: "SECRET", parts: [
            SharedRecipeComponentContent(name: "Base", ingredients: [line], steps: [RecipeStep(text: "Heat")]),
            SharedRecipeComponentContent(name: "Finish", ingredients: [line], steps: [RecipeStep(text: "Stir")])
        ])
        let dish = SharedRecipePayload(
            name: "Dish", servings: 2, notes: "",
            ingredients: [SharedRecipeIngredient(name: "Sauce", quantity: 1, unit: "serving", protein: 0, carbs: 0, fat: 1,
                                                 subRecipeIndex: 0)],
            subRecipes: [sauce])
        let share = ProximityRecipeSharePayload(recipe: ProximitySharedRecipe(kind: .local, local: dish))
        #expect(share.hasShareNotes)

        let withheld = share.omittingShareNotes()
        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(withheld))
        let sub = try #require(received.recipe.local?.subRecipes?.first)
        #expect(sub.notes.isEmpty && sub.steps == nil)
        #expect(sub.componentSlices?.map(\.name) == ["Base", "Finish"])
        #expect(!received.hasShareNotes)
    }

    @Test func importingMakesTheSubRecipeAndReusesItTheSecondTime() throws {
        let (sender, pasta, _) = pastaStore()
        let text = String(decoding: try JSONEncoder().encode(try localPayload(sender, pasta)), as: UTF8.self)
        let senderTotals = sender.macroTotals(for: pasta)

        let receiver = makeTestStore()
        let imported = try receiver.importRecipe(from: text)
        let sauce = try #require(receiver.recipes.first { $0.name == "Dragonfruit sauce" })
        #expect(imported.ingredients.first?.foodItemId == sauce.id)
        #expect(sauce.steps?.map(\.text) == ["Blend"])
        #expect(imported.steps?.map(\.text) == ["Toss"])
        #expect(!imported.isMultipart)
        #expect(receiver.macroTotals(for: imported) == senderTotals)
        #expect(receiver.cookingSteps(for: imported).map(\.step.text) == ["Blend", "Toss"])

        let again = try receiver.importRecipe(from: text)
        #expect(receiver.recipes.filter { $0.name == "Dragonfruit sauce" }.count == 1)
        #expect(again.ingredients.first?.foodItemId == sauce.id)
    }
}
