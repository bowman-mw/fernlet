//
//  FoodNameFields.swift
//  Fernlet
//
//  Food names on screen and in editable fields (owner, 2026-12-02). A built-in food's English catalog
//  name is its frozen identity: it is what is saved, synced, shared, exported, matched and given to the
//  on-device model. A screen draws `FoodNames.shown(_:)`, and a field seeded with a drawn name stores the
//  English again while its text is left as drawn (the rule of `Workout.savedName(editing:)`).
//

import FernletDomainModel
import FoodCatalog
import SwiftUI

nonisolated extension Meal {
    /// The meal's title as a screen draws it: a title that is its foods' catalog names in the app's
    /// language, a title the person wrote as written. A saved recipe's meal keeps the recipe's own name.
    ///
    /// Drawing only. ``name`` stays what is stored, matched and grouped by.
    var shownName: String {
        guard mealSource == .manual else { return name }
        return FoodNames.shownTitle(name, components: componentSnapshots.map(\.name))
    }
}

nonisolated extension FoodNames {
    /// The name to STORE (or to compare, or search by) when a field seeded with `drawn` reads `typed`:
    /// the stored English while the text is as drawn (spaces at its ends aside), else what the person
    /// typed.
    ///
    /// - Parameters:
    ///   - typed: The field's text.
    ///   - drawn: The text the field was seeded with, as a screen draws `stored`.
    ///   - stored: The frozen English name behind `drawn`.
    static func savedName(editing typed: String, drawn: String, stored: String) -> String {
        typed.trimmingCharacters(in: .whitespacesAndNewlines) == drawn ? stored : typed
    }

    /// `name`, a row's stored name, as a screen draws it: the food's shown name while `food` is the food
    /// the row is bound to and still has that name; else the name as it is (the person's own words).
    static func shown(_ name: String, boundTo food: FoodItem?) -> String {
        guard let food, food.name == name else { return name }
        return shown(food)
    }
}

extension FoodNames {
    /// The binding of a row's name field: the bound food's shown name, writing the English name back
    /// while the text is left as drawn. `name` itself when nothing is bound and for a food drawn by its
    /// own name, as nearly every food is in English.
    ///
    /// The stored text is what decides whether the row is still bound
    /// (`RecipeIngredientEditor.syncSelection`), so a drawn name never unbinds its food, and the first
    /// edit of it does.
    ///
    /// - Parameters:
    ///   - name: The row's stored name.
    ///   - food: The food the row is bound to, or nil.
    static func field(_ name: Binding<String>, boundTo food: FoodItem?) -> Binding<String> {
        guard let food, food.name == name.wrappedValue else { return name }
        let stored = food.name
        let drawn = shown(food)
        guard drawn != stored else { return name }
        return Binding(
            get: { name.wrappedValue == stored ? drawn : name.wrappedValue },
            set: { name.wrappedValue = $0 == drawn ? stored : $0 }
        )
    }
}
