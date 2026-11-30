// FoodFixRoundResolutionTests.swift
// FernletTests
//
// Food search review 2026-11-29, the fix round's end-to-end pins: what Save logs for the typed meals
// the review found wrong, on the bundled catalog with the on-device model OFF. Each line is the whole
// cascade's answer (`FernletStore.resolveMeals`): whether it logged or paused for review, and each
// food with its amount. These are photographs; a line changes only with a reason written beside it.

import Foundation
import Testing
import FernletDomainModel
import FoodCatalog
@testable import Fernlet

@MainActor
struct FoodFixRoundResolutionTests {
    /// "logged" / "review" / "fallback", then each food as "name × amount unit".
    private static func answer(_ typed: String, store: FernletStore) async -> String {
        let resolution = await store.resolveMeals(from: typed)
        let foods = resolution.meals.flatMap(\.componentSnapshots).map {
            "\($0.name) × \(String(format: "%g", $0.quantity)) \($0.unit)"
        }
        let outcome = resolution.isFallback ? "fallback" : resolution.needsReview ? "review" : "logged"
        return "\(outcome): \(foods.joined(separator: " + "))"
    }

    private static func coldStore() throws -> FernletStore {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        let store = makeTestStore(foodCatalog: catalog)
        store.settings.aiStatus = .off
        return store
    }

    /// F7 and F8: amounts and everyday short forms, which used to log a whole banana, a full cup, or
    /// the made-up 338 kcal fallback.
    @Test(arguments: [
        ("half a banana", "logged: Bananas, raw × 0.5 each"),
        ("1/2 cup oatmeal", "logged: Oatmeal, NFS × 0.5 cup"),
        ("two eggs", "logged: Eggs, Grade A, Large, egg whole × 2 each"),
        ("200g chicken breast", "logged: Chicken breast, roasted × 200 g"),
        ("oj", "review: Orange juice, canned, unsweetened × 1 cup"),
        ("a glass of oj", "logged: Orange juice, canned, unsweetened × 1 glass"),
        ("glass of wine", "logged: Alcoholic beverage, wine, table, all × 1 glass"),
        ("a cup of coffee", "logged: Coffee, NS as to type × 1 cup"),
        ("2 slices of toast", "logged: Bread, white, commercially prepared, toasted × 2 slice"),
        ("a bowl of rice", "logged: Rice, white, long-grain, regular, enriched, cooked × 1 cup"),
        ("butter", "review: Butter, NFS × 1 tbsp")
    ])
    func amountsAndShortForms(typed: String, logged: String) async throws {
        let actual = await Self.answer(typed, store: try Self.coldStore())
        #expect(actual == logged, "\(typed) => \(actual)")
    }

    /// F3: a dish with "and" or "with" in its name is one food, not two.
    @Test(arguments: [
        ("pb and j", "logged: Peanut butter and jelly sandwich, NFS × 1 serving"),
        ("peanut butter and jelly sandwich", "logged: Peanut butter and jelly sandwich, NFS × 1 serving"),
        ("mac and cheese", "review: Macaroni or noodles with cheese × 1 cup"),
        ("macaroni and cheese", "review: Macaroni or noodles with cheese × 1 cup"),
        ("biscuits and gravy", "logged: Biscuit with gravy × 100 g"),
        ("eggs and bacon", "review: Eggs, Grade A, Large, egg whole × 1 each + Bacon, NS as to type of meat, cooked × 100 g"),
        ("toasted white bread with butter", "review: Bread, white, commercially prepared, toasted × 100 g + Butter, NFS × 1 tbsp")
    ])
    func wholeDishesAndRealPairs(typed: String, logged: String) async throws {
        let actual = await Self.answer(typed, store: try Self.coldStore())
        #expect(actual == logged, "\(typed) => \(actual)")
    }

    /// F2: an automatic log needs the plain food for what was typed; anything else pauses.
    @Test(arguments: [
        ("beer", "logged: Beer × 1 each"),
        ("egg", "logged: Egg, whole, raw, fresh × 1 each"),
        ("1 cup of milk", "logged: Milk, NFS × 1 cup"),
        ("2 eggs and toast", "logged: Eggs, Grade A, Large, egg whole × 2 each + Bread, white, commercially prepared, toasted × 1 slice"),
        ("a slice of pizza", "logged: Pizza, cheese, from restaurant or fast food, NS as to type of crust × 1 piece"),
        ("spaghetti and meatballs", "logged: Pasta (macaroni, spaghetti), enriched, cooked × 100 g + Meatballs, frozen, Italian style × 100 g"),
        ("chocolate chips", "logged: Chocolate chips × 1 tbsp"),
        ("a big mac", "review: McDONALD'S, BIG MAC × 1 each"),
        ("cheese pizza slice", "logged: Pizza, cheese, from restaurant or fast food, NS as to type of crust × 1 piece")
    ])
    func plainFoodsLogAndTheRestPause(typed: String, logged: String) async throws {
        let actual = await Self.answer(typed, store: try Self.coldStore())
        #expect(actual == logged, "\(typed) => \(actual)")
    }

    /// F9: the British spelling reaches the catalog's generic yogurt, typed or logged.
    @Test func yoghurtIsYogurt() async throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        #expect(catalog.results(for: "yoghurt", limit: 1, context: .userTyped).first?.name == "Yogurt, NFS")
        #expect(catalog.results(for: "greek yoghurt", limit: 1, context: .userTyped).first?.name
            == catalog.results(for: "greek yogurt", limit: 1, context: .userTyped).first?.name)
        #expect(await Self.answer("yoghurt", store: try Self.coldStore()) == Self.answer("yogurt", store: try Self.coldStore()))
    }
}
