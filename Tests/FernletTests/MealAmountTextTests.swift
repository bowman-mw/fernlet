// MealAmountTextTests.swift
// FernletTests
//
// Food search review 2026-11-29, findings F7 and F8: a typed meal's amounts and everyday short forms
// are rewritten once, before any resolver tier reads them (`MealAmountText`). Pure statements about
// the rewrite; what the tiers then log is pinned in `FoodFixRoundResolutionTests`.

import Foundation
import Testing
@testable import FernletDomainModel

@Suite
struct MealAmountTextTests {
    /// Each typed amount and the spelling the tiers read.
    @Test(arguments: [
        ("half a banana", "0.5 banana"), ("half an apple", "0.5 apple"), ("a half cup of rice", "0.5 cup of rice"),
        ("half cup oatmeal", "0.5 cup oatmeal"), ("1/2 cup oatmeal", "0.5 cup oatmeal"),
        ("1 1/2 cups rice", "1.5 cups rice"), ("½ cup milk", "0.5 cup milk"), ("1½ cups milk", "1.5 cups milk"),
        ("3/4 cup yogurt", "0.75 cup yogurt"), ("two eggs", "2 eggs"), ("eggs and two slices of toast", "eggs and 2 slices of toast"),
        ("a dozen eggs", "12 eggs"), ("a couple of eggs", "2 eggs"), ("200g chicken breast", "200 g chicken breast"),
        ("chicken breast 200g", "chicken breast 200 g"), ("12oz steak", "12 oz steak"), ("250ml milk", "250 ml milk"),
        ("1.5 cups rice", "1.5 cups rice"), ("2 eggs and toast", "2 eggs and toast")
    ])
    func amountsAreRewritten(typed: String, read: String) {
        #expect(MealAmountText.canonicalized(typed) == read)
    }

    /// A shot is a count of the drink: the drink's own row says what one is.
    @Test(arguments: [
        ("a shot of vodka", "1 vodka"), ("shot of whiskey", "1 whiskey"), ("2 shots of tequila", "2 tequila"),
        ("two shots of tequila", "2 tequila"), ("1.5 shots of rum", "1.5 rum"),
        ("a beer and a shot of whiskey", "a beer and 1 whiskey"), ("vodka, a shot of lime juice", "vodka, 1 lime juice")
    ])
    func aShotIsACountOfTheDrink(typed: String, read: String) {
        #expect(MealAmountText.canonicalized(typed) == read)
    }

    /// "shot" in a food's name, or mid-item, is left alone.
    @Test(arguments: ["ginger shot", "tequila shot", "a double shot of espresso", "espresso double shot", "wheatgrass shots"])
    func aShotInAFoodsNameIsLeftAlone(typed: String) {
        #expect(MealAmountText.canonicalized(typed) == typed)
    }

    /// A number word inside a food's name, a date-like text and a word that only looks glued stay as typed.
    @Test(arguments: [
        "three bean salad", "four cheese pizza", "five spice chicken", "seven up", "one pot pasta",
        "chicken with five spice", "v8", "7up", "b12 vitamin", "omega3", "10/10/2026", "eggs for two",
        "half", "oatmeal", ""
    ])
    func foodNamesAreLeftAlone(typed: String) {
        #expect(MealAmountText.canonicalized(typed) == typed)
    }

    /// The everyday short forms, wherever they stand in a meal.
    @Test(arguments: [
        ("oj", "orange juice"), ("a glass of oj", "a glass of orange juice"), ("pb", "peanut butter"),
        ("pb and j", "peanut butter and jelly sandwich"), ("pb&j sandwich", "peanut butter and jelly sandwich sandwich"),
        ("mac and cheese", "macaroni and cheese"), ("mac n cheese", "macaroni and cheese"),
        ("toast with pb", "toast with peanut butter"), ("OJ and eggs", "orange juice and eggs")
    ])
    func shortFormsAreSpelledOut(typed: String, read: String) {
        #expect(MealAmountText.canonicalized(typed) == read)
    }

    /// A word that only contains a short form is not one.
    @Test(arguments: ["pbr", "ojai", "macaroni", "big mac", "project"])
    func longerWordsAreNotShortForms(typed: String) {
        #expect(MealAmountText.canonicalized(typed) == typed)
    }

    /// The count a plan item states, decimals kept; none for a bare food.
    @Test func theLeadingCountKeepsItsDecimal() {
        #expect(MealAmountText.leadingCount(in: "2 eggs") == 2)
        #expect(MealAmountText.leadingCount(in: "0.5 cup oatmeal") == 0.5)
        #expect(MealAmountText.leadingCount(in: "1.5 cups rice") == 1.5)
        #expect(MealAmountText.leadingCount(in: "chicken breast 200 g") == 200)
        #expect(MealAmountText.leadingCount(in: "oatmeal") == nil)
        #expect(MealAmountText.leadingCount(in: "2% milk") == nil)
    }

    /// An item's food, its amount set aside: what the resolver scores a bind against.
    @Test(arguments: [
        ("2 eggs", "eggs"), ("0.5 cup oatmeal", "oatmeal"), ("1 slice toasted white bread", "toasted white bread"),
        ("chicken breast 200 g", "chicken breast"), ("1 cup of milk", "milk"), ("a big mac", "big mac"), ("an apple", "apple"), ("some rice", "rice"), ("a", "a"),
        ("2% milk", "2% milk"), ("oatmeal", "oatmeal"), ("2", "2")
    ])
    func theFoodTextDropsTheAmount(item: String, food: String) {
        #expect(MealAmountText.foodText(of: item) == food)
    }

    /// The British spelling is read as the catalog's (F9), in a meal as in a search.
    @Test func yoghurtIsRespelled() {
        #expect(MealAmountText.canonicalized("Greek yoghurt with honey") == "Greek yogurt with honey")
        #expect(FoodShortQuery.expanded("yoghurts") == "yogurts")
        #expect(FoodShortQuery.respelled("frozen yogurt") == "frozen yogurt")
    }

    /// A marked text is one item however many joiners it holds, and comes back with its spaces.
    @Test func aMarkedTextIsOneItem() {
        let dish = "peanut butter and jelly sandwich"
        #expect(MealItemSplitter.items(from: dish).count == 2, "unmarked, it splits at \"and\"")
        #expect(MealItemSplitter.items(from: MealItemSplitter.markedWhole(dish)) == [dish])
        #expect(MealItemSplitter.unmarked(MealItemSplitter.markedWhole("fish  and chips")) == "fish and chips")
    }
}
