// MeatFreeRecipeOrderTests.swift
// FernletTests
//
// Food search review 2026-11-29, F15 re-run on main (2026-11-30): the recipe editor's ingredient
// search (`FoodSearchRanking.ingredientIdentity`) listed "Chicken, meatless, breaded, fried" first for
// "fried chicken". The owner's rule: a meatless row goes below the meat rows unless "meatless",
// "vegan" or "veggie" is typed. Bundled catalog, the editor's default six rows.

import Foundation
import Testing
@testable import FernletDomainModel
import FoodCatalog
@testable import Fernlet

struct MeatFreeRecipeOrderTests {
    private static let catalog = FoodCatalog.bundled()

    private static func names(_ query: String) -> [String] {
        catalog.results(for: query, context: .userTyped, ranking: .ingredientIdentity).map(\.name)
    }

    private static func isMeatFree(_ name: String) -> Bool {
        let words = Set(FoodItemSearch.normalized(name).split(separator: " ").map(String.init))
        return !words.isDisjoint(with: FoodIngredientIdentity.meatFreeWords)
    }

    /// A meat query leads with meat, not with its meat-free stand-in.
    @Test(arguments: ["fried chicken", "chicken", "bacon", "sausage", "meatballs", "burger"])
    func aMeatQueryListsMeatFirst(query: String) throws {
        let names = Self.names(query)
        try #require(!names.isEmpty, "\(query) listed nothing")
        #expect(!Self.isMeatFree(names[0]), "\(query) => \(names)")
    }

    /// The probe's case: the meatless breaded row sits below the fried chicken rows that are meat.
    @Test func friedChickenListsTheMeatlessRowBelowMeat() {
        let names = Self.names("fried chicken")
        let meatless = names.firstIndex(of: "Chicken, meatless, breaded, fried") ?? names.count
        let firstMeat = names.firstIndex { $0.hasPrefix("Chicken, broilers or fryers") } ?? names.count
        #expect(firstMeat < meatless, "\(names)")
    }

    /// Typing a meat-free word asks for the stand-in, so it may lead again.
    @Test func typingMeatlessListsTheStandIn() throws {
        let names = Self.names("meatless fried chicken")
        #expect(names.first == "Chicken, meatless, breaded, fried", "\(names)")
    }
}
