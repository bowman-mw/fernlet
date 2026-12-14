// TypedPluralSearchTests.swift
// FernletTests
//
// A typed plural that does not reach its food is answered by the plain food of its singular (the
// owner, 2026-11-30): "beers" leads with "Beer", "tacos" with "Taco, NFS", "margaritas" with
// "Margarita". A plain row is named in the singular, and a plural scored it under the floor, so
// "2 beers" bound a root-beer candy and "margaritas" found nothing. The rule on the bundled catalog,
// then its limits on a made-up one.

import Foundation
import Testing
@testable import FernletDomainModel
import FoodCatalog
@testable import Fernlet

@MainActor
struct TypedPluralSearchTests {
    /// The row a typed word leads with, on the order an automatic log reads and on the typed list.
    private static func leaders(_ typed: String) throws -> (logged: String?, listed: String?) {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount == FoodSearchCorpusTests.loadedRowCount)
        return (catalog.scoredResults(for: typed, limit: 1).first?.item.name,
                catalog.results(for: typed, limit: 1, context: .userTyped).first?.name)
    }

    /// Plurals that landed on another food, or on nothing, lead with the plain food now.
    @Test(arguments: [
        ("beers", "Beer"),                       // was a root-beer candy
        ("tacos", "Taco, NFS"),                  // was a bag of flavored tortilla chips
        ("sandwiches", "Sandwich, NFS"),         // was a salad dressing "for sandwiches"
        ("burritos", "Burrito, NFS"),
        ("quesadillas", "Quesadilla, NFS"),
        ("sausages", "Sausage, NFS"),
        ("cheeses", "Cheese, NFS"),
        ("mangoes", "Mangos, raw"),              // the typed list led with a toddler food
        ("margaritas", "Margarita"),             // found nothing: no catalog name says "margaritas"
        ("vodkas", "Vodka"),
        ("martinis", "Martini"),
        ("wines", "Alcoholic beverage, wine, table, all")   // the hand-picked default for "wine"
    ])
    func aPluralThatMissedItsFoodLeadsWithThePlainOne(typed: String, plain: String) throws {
        let leaders = try Self.leaders(typed)
        #expect(leaders.logged == plain, "\(typed) => \(leaders.logged ?? "nothing")")
        #expect(leaders.listed == plain, "typed list: \(typed) => \(leaders.listed ?? "nothing")")
    }

    /// A plural that already leads with its food, or a variety of it, keeps that row: which variety
    /// should lead a plural is not this rule's question.
    @Test(arguments: [
        ("eggs", "Eggs, Grade A, Large, egg whole"),
        ("bagels", "Bagels, egg"),
        ("waffles", "Waffles, plain, frozen, ready-to-heat"),
        ("potatoes", "Potatoes, baked, flesh, with salt"),
        ("pancakes", "Pancakes, NFS"),
        ("bananas", "Bananas, raw"),
        ("hot dogs", "Hot dog, NFS")
    ])
    func aPluralThatReachesItsFoodIsLeftAlone(typed: String, leader: String) throws {
        #expect(try Self.leaders(typed).logged == leader)
    }

    /// A regional dish asked for by name still leads the typed list: only the bare plural belongs to the
    /// plain food, above the regional rows that say it.
    @Test(arguments: [
        ("tacos de barbacoa", "Tacos, barbacoa ("), ("tacos al pastor", "Tacos al pastor ("),
        ("salmorejo", "Salmorejo ("), ("chorizo", "Chorizo")
    ])
    func aNamedRegionalFoodKeepsTheLead(typed: String, leader: String) throws {
        let listed = try Self.leaders(typed).listed ?? "nothing"
        #expect(listed.hasPrefix(leader), "\(typed) => \(listed)")
    }

    /// A generic layer's variety is not the food reached; a base row's is, and so is a layer's plain row.
    @Test func aLayersVarietyDoesNotAnswerThePlural() {
        let plain = Self.food("Taco, NFS")
        let regional = Self.food("Tacos, barbacoa (slow-cooked lamb)")
        let base = Self.food("Tacos, barbacoa (slow-cooked lamb)", dataType: .srLegacy)
        let leader = { (foods: [FoodItem]) in
            FoodItemSearch.scoredResults(for: "tacos", in: FoodItemSearch.Index(foodItems: foods), limit: 1).first?.item.id
        }
        #expect(leader([regional, plain]) == plain.id)
        #expect(leader([base, plain]) == base.id, "which variety leads is not this rule's question")
        #expect(leader([regional]) == regional.id, "no plain row, so the layer still fills in")
        #expect(FoodPlainness.reachesTheFood(plain, for: "tacos"))
        #expect(!FoodPlainness.reachesTheFood(regional, for: "tacos"))
        #expect(FoodPlainness.isTheFood(regional, for: "tacos"), "it is a taco, only not the plain one")
    }

    private static func food(_ name: String, source: FoodItemSource = .usda, dataType: FoodDataType = .supplementalReference) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 1, carbs: 1, fat: 1),
                 micronutrients: Micronutrients(), category: "Test", source: source, dataType: dataType, tags: [])
    }

    /// The limits, on a made-up catalog: the person's own food keeps the lead, a brand query and the
    /// recipe editor's order are not touched, and the singular must lead with a plain row.
    @Test func theRulesLimits() {
        let beer = Self.food("Beer")
        let candy = Self.food("Root Beers Barrels Candy", dataType: .branded)
        let leader = { (foods: [FoodItem], typed: String) in
            FoodItemSearch.scoredResults(for: typed, in: FoodItemSearch.Index(foodItems: foods), limit: 1).first?.item.name
        }
        #expect(leader([beer, candy], "beers") == "Beer")
        #expect(leader([candy], "beers") == "Root Beers Barrels Candy", "no plain row, so nothing is put first")
        #expect(leader([Self.food("Beer nuts"), candy], "beers") == "Root Beers Barrels Candy",
                "the singular's leader is not the plain food for it")

        let mine = Self.food("My beers log", source: .manual, dataType: .branded)
        #expect(leader([beer, mine], "beers") == "My beers log", "the person's own food keeps the lead")

        let recipeOrder = FoodItemSearch.results(
            for: "beers", in: FoodItemSearch.Index(foodItems: [beer, candy]), limit: 1, ranking: .ingredientIdentity
        ).first?.name
        #expect(recipeOrder == "Root Beers Barrels Candy", "the recipe editor's order is its own")
    }
}
