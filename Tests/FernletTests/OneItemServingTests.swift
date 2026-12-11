// OneItemServingTests.swift
// FernletTests
//
// TestFlight review, 2026-12: a generic burrito picked from search logged "1 serving", which was the
// 100 g its row is stored on. A generic row on its 100 g basis now starts on one whole item of the
// food when its source states one (`FoodItem.oneItemGrams`, `FoodItem.pickedAmount`).

import Foundation
import Testing
import FernletDomainModel

struct OneItemServingTests {
    private static func food(_ name: String, portions: [FoodPortion], size: Double = 100, unit: String = "g",
                             macros: Macros = Macros(protein: 11, carbs: 26, fat: 6)) -> FoodItem {
        FoodItem(name: name, servingSize: size, servingUnit: unit, macros: macros,
                 micronutrients: Micronutrients(), category: "Test", source: .usda, dataType: .survey,
                 tags: [], portions: portions)
    }

    /// FNDDS's burrito sizes: "small/regular" beside "large", with no medium.
    private static let burritoSizes = [
        FoodPortion(amount: 1, unit: "miniature", gramWeight: 110, description: "miniature"),
        FoodPortion(amount: 1, unit: "small/regular", gramWeight: 220, description: "small/regular"),
        FoodPortion(amount: 1, unit: "large", gramWeight: 330, description: "large"),
        FoodPortion(amount: 1, unit: "cup", gramWeight: 120, description: "cup")
    ]

    @Test func aBurritoStartsOnTheRegularSize() {
        let burrito = Self.food("Burrito, chicken, with beans and rice, cheese", portions: Self.burritoSizes)
        #expect(burrito.oneItemGrams == 220)
        #expect(burrito.pickedAmount == ChosenAmount(quantity: 220, unit: .measure(.gram)))
    }

    @Test func aPortionNamedForTheFoodIsOneOfIt() {
        let frozen = Self.food("Burrito, beef and bean, frozen", portions: [
            FoodPortion(amount: 1, unit: "oz", gramWeight: 28.35, description: "oz"),
            FoodPortion(amount: 1, unit: "burrito frozen", gramWeight: 139, description: "burrito frozen")
        ])
        #expect(frozen.oneItemGrams == 139)
        let item = Self.food("Fast food burrito supreme", portions: [
            FoodPortion(amount: 1, unit: "item", gramWeight: 248, description: "item")
        ])
        #expect(item.oneItemGrams == 248)
    }

    @Test func aRowWithNoWholeItemKeepsOneServing() {
        let rice = Self.food("Rice, white, cooked", portions: [
            FoodPortion(amount: 1, unit: "cup", gramWeight: 158, description: "cup")
        ])
        #expect(rice.oneItemGrams == nil)
        #expect(rice.pickedAmount == .oneServing)
    }

    @Test func aServingThatIsAlreadyOneIsLeftAlone() {
        let bowl = Self.food("Burrito bowl, chicken", portions: [
            FoodPortion(amount: 1, unit: "item", gramWeight: 225, description: "1 item, any size")
        ], size: 1, unit: "item")
        #expect(bowl.oneItemGrams == nil)
        #expect(bowl.pickedAmount == .oneServing)
    }

    @Test func anEnergyDenseFoodKeepsItsHundredGrams() {
        let butter = Self.food("Butter, salted", portions: [
            FoodPortion(amount: 1, unit: "stick", gramWeight: 113, description: "stick")
        ], macros: Macros(protein: 1, carbs: 0, fat: 81))
        #expect(butter.oneItemGrams == nil)
    }

    @Test func anImplausibleItemIsNotOne() {
        let tray = Self.food("Lasagna, cheese", portions: [
            FoodPortion(amount: 1, unit: "lasagna", gramWeight: 2_400, description: "lasagna, whole pan")
        ])
        #expect(tray.oneItemGrams == nil)
    }
}
