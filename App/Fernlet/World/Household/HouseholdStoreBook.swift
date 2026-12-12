// HouseholdStoreBook.swift
// Fernlet
//
// The store's recipes as the household's recipe logic reads them (household step 2d): the book and the saved web
// recipes, the foods their lines point at, the person's own photo made small enough for a row, and the deletion
// marks. READ ONLY: it has no way to write, so nothing that runs after a refresh can touch the book.

import DiaryStore
import FernletDomainModel
import FernletHousehold
import FernletPersistence
import FoodCatalog
import Foundation
import PrivateMediaStore
import StoreCore
#if canImport(UIKit)
import UIKit
#endif

/// The store's recipes, read.
@MainActor
final class HouseholdStoreBook: HouseholdRecipeBookReading {
    private weak var store: FernletStore?

    /// A view of `store`'s recipes.
    init(_ store: FernletStore) {
        self.store = store
    }

    func ownRecipe(_ id: UUID) -> RecipeDefinition? {
        store?.recipes.first { $0.id == id } ?? store?.savedRecipes.first { $0.id == id }
    }

    func isSavedWebRecipe(_ id: UUID) -> Bool {
        guard let store, !store.recipes.contains(where: { $0.id == id }) else { return false }
        return store.savedRecipes.contains { $0.id == id }
    }

    var ownFoods: [FoodItem] { store?.foodItems ?? [] }

    var ownRecipeIDs: Set<UUID> { Set((store?.allRecipesForNesting ?? []).map(\.id)) }

    func content(of id: UUID, sharedRecipes: Set<UUID>) -> HouseholdRecipeContent? {
        guard let store, let recipe = ownRecipe(id) else { return nil }
        let lines = Set(recipe.ingredients.map(\.foodItemId))
        // Most recipes use no other: then there is no graph to walk. Asked for every shared recipe at each refresh.
        let all = store.allRecipesForNesting
        guard all.contains(where: { lines.contains($0.id) }) else {
            return HouseholdRecipeContent(gathering: recipe, recipes: [], foods: store.foodCatalog.items(forRecipe: recipe), sharedRecipes: [])
        }
        let used = RecipeNestingGraph(recipes: all).descendants(of: id)
        let foods = store.foodCatalog.items(forRecipes: [recipe] + all.filter { used.contains($0.id) })
        return HouseholdRecipeContent(gathering: recipe, recipes: all, foods: foods, sharedRecipes: sharedRecipes.subtracting([id]))
    }

    func foods(_ ids: Set<UUID>) -> [UUID: FoodItem] {
        let found = store?.foodCatalog.items(ids: Array(ids)) ?? []
        return Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    var deletedIDs: Set<UUID> {
        guard let store else { return [] }
        return (store.diary.repository.deletedRecipeAndFoodIDs ?? []).union(store.savedRecipeService.deletedIDs)
    }

    func photoToShare(of id: UUID) -> Data? {
        guard let store, let recipe = ownRecipe(id) else { return nil }
        return store.pickedRecipePhoto(for: recipe).flatMap(HouseholdPhotoFitting.jpeg)
    }

    func readSavedRecipesAgain() {
        store?.savedRecipeService.reloadFromStore()
    }
}

/// Makes a photo small enough for a household row: at most 1,000 px on its longest side and
/// `HouseholdBounds.maxPhotoBytes`. Drawing it again leaves the camera's metadata (a place among it) behind.
enum HouseholdPhotoFitting {
    /// The longest side, in pixels, largest first, each tried at each quality.
    static let longestSides: [CGFloat] = [1_000, 800, 600, 400]
    /// The JPEG qualities tried.
    static let qualities: [CGFloat] = [0.8, 0.6, 0.4]

    /// `data` as a JPEG that fits, or `nil` for bytes that are no picture.
    static func jpeg(_ data: Data) -> Data? {
        #if canImport(UIKit)
        guard let image = UIImage(data: data) else { return nil }
        for side in longestSides {
            let scaled = image.resizedForFriendSharing(maxDimension: side)
            for quality in qualities {
                if let jpeg = scaled.jpegData(compressionQuality: quality), jpeg.count <= HouseholdBounds.maxPhotoBytes { return jpeg }
            }
        }
        #endif
        return nil
    }
}
