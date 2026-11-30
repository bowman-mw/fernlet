// OnePickPerItemTests.swift
// FernletTests
//
// Food search review 2026-11-29, findings F5 and F6: a model's meal answer keeps one catalog food for
// each typed food and pauses for review when it dropped one or still names more foods than the text
// (`OnePickPerItem`), and Save waits a bounded time for the model (`MealResolutionService.withinBudget`).
// No model runs here: the picks are the ones the review recorded the model making.

import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

@MainActor
struct OnePickPerItemTests {
    private static func food(_ name: String) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 10, carbs: 10, fat: 10),
                 micronutrients: Micronutrients(), category: "Fixtures", source: .usda, tags: [])
    }

    private static func kept(_ names: [String], typed: String) -> (names: [String], outcome: OnePickPerItem.Outcome) {
        let outcome = OnePickPerItem.outcome(for: names.map(food), description: typed)
        return (outcome.keptIndexes.map { names[$0] }, outcome)
    }

    /// The review's "burger with fries": two burgers and two chains' fries logged as four foods.
    @Test func twoVersionsOfATypedFoodKeepOne() {
        let answer = Self.kept(
            ["Hamburger, plain", "Cheeseburger, with condiments", "French fries, fast food", "Fries, frozen, oven-heated"],
            typed: "burger with fries"
        )
        #expect(answer.names.count == 2)
        #expect(answer.names.contains { $0.hasSuffix("burger, plain") || $0.hasPrefix("Cheeseburger") })
        #expect(answer.outcome.droppedCount == 2)
        #expect(answer.outcome.needsReview, "a dropped pick is always shown to the person")
        #expect(!answer.outcome.namesMoreFoodsThanTyped)
    }

    /// The review's "a big mac": five rows. The three that say "big mac" keep one; the two that do not
    /// stay, and the answer still names more foods than were typed.
    @Test func picksThatDoNotSayTheTypedFoodStayAndAskForReview() {
        let answer = Self.kept(
            ["Big Mac", "Big Mac, without sauce", "Mac and chicken sausage big bowl", "Cookies, coconut macaroon", "Big Breakfast"],
            typed: "a big mac"
        )
        #expect(answer.names == ["Big Mac", "Cookies, coconut macaroon", "Big Breakfast"])
        #expect(answer.outcome.droppedCount == 2)
        #expect(answer.outcome.namesMoreFoodsThanTyped)
    }

    /// The same row picked twice is two versions of it.
    @Test func theSameRowTwiceKeepsOne() {
        let answer = Self.kept(["Quesadilla, cheese", "Quesadilla, cheese"], typed: "cheese quesadilla")
        #expect(answer.names == ["Quesadilla, cheese"])
        #expect(answer.outcome.needsReview)
    }

    /// One pick per typed food changes nothing and asks for nothing.
    @Test func oneFoodPerTypedFoodIsLeftAlone() {
        let answer = Self.kept(["Egg, whole, cooked, scrambled", "Bread, white, toasted"], typed: "2 eggs and toast")
        #expect(answer.names.count == 2)
        #expect(!answer.outcome.isChanged)
        #expect(!answer.outcome.needsReview)
    }

    /// Parts of a dish the catalog has no row for are kept (they say different words), and reviewed:
    /// nothing here can tell them from stray picks.
    @Test func partsOfOneTypedDishAreKeptAndReviewed() {
        let answer = Self.kept(["Cheese, cheddar", "Bread, sourdough"], typed: "grilled cheese")
        #expect(answer.names.count == 2)
        #expect(!answer.outcome.isChanged)
        #expect(answer.outcome.namesMoreFoodsThanTyped)
        #expect(answer.outcome.needsReview)
    }

    /// The selection tier's plan loses the dropped picks and any item left empty.
    @Test func aPlanLosesItsSecondVersions() {
        let foods = ["Hamburger, plain", "Cheeseburger, with condiments", "French fries, fast food", "Fries, frozen, oven-heated"].map(Self.food)
        let candidates = foods.enumerated().map { FoodSelectionCandidate(id: $0.offset + 1, foodItem: $0.element) }
        func pick(_ id: Int) -> FoodSelectionIngredient {
            FoodSelectionIngredient(candidateId: id, foodName: foods[id - 1].name, quantity: 1, unit: "each")
        }
        let plan = FoodSelectionPlan(mealName: "Burger with fries", mealType: .lunch, items: [
            FoodSelectionMealItem(name: "burger", ingredients: [pick(1), pick(2)]),
            FoodSelectionMealItem(name: "fries", ingredients: [pick(3)]),
            FoodSelectionMealItem(name: "more fries", ingredients: [pick(4)])
        ])
        let checked = MealResolutionService.onePickPerItem(plan, description: "burger with fries", candidates: candidates)
        #expect(checked.needsReview)
        #expect(checked.plan.items.count == 2, "the item whose only pick was a second version is gone")
        #expect(checked.plan.ingredients.count == 2)
        let untouched = MealResolutionService.onePickPerItem(
            FoodSelectionPlan(mealName: "Burger", mealType: .lunch, items: [FoodSelectionMealItem(name: "burger", ingredients: [pick(1)])]),
            description: "burger", candidates: candidates
        )
        #expect(!untouched.needsReview)
        #expect(untouched.plan.ingredients.count == 1)
    }

    /// Save waits fifteen seconds for the model, the owner's number.
    @Test func theModelBudgetIsFifteenSeconds() {
        #expect(MealResolutionService.modelBudget == .seconds(15))
    }

    /// An answer inside the budget is returned; one that takes longer is given up on without waiting.
    @Test func aSlowModelIsGivenUpOn() async {
        let quick = await MealResolutionService.withinBudget(.seconds(5)) { "answer" }
        #expect(quick == "answer")
        let none: String? = await MealResolutionService.withinBudget(.seconds(5)) { nil }
        #expect(none == nil)
        let started = ContinuousClock.now
        let slow = await MealResolutionService.withinBudget(.milliseconds(100)) {
            try? await Task.sleep(for: .seconds(30))
            return "late"
        }
        #expect(slow == nil)
        #expect(ContinuousClock.now - started < .seconds(5), "the wait ends at the budget, not when the work does")
    }
}
