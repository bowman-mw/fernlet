// HouseholdGrocerySuggestions.swift
// Fernlet
//
// The sixteen things What are the basics? offers (step 3c). A basic that was added from here is saved under its frozen English
// name, so one that somebody with a Spanish iPhone tapped is the same row as the one somebody tapped in English, and each
// device words it. One that was typed is saved, and shown to everybody, as it was typed.

import FernletDomainModel
import Foundation

/// One thing the sheet suggests.
nonisolated struct HouseholdGrocerySuggestion: Identifiable, Sendable {
    /// What is saved: FROZEN, in English.
    let token: String
    /// What this device says.
    let title: LocalizedStringResource

    var id: String { token }
    /// What this device says, as plain text.
    var word: String { AddressedCopy.plain(title) }
}

/// The suggestions, in the order the sheet draws them.
nonisolated enum HouseholdGrocerySuggestions {
    /// All of them.
    static let all: [HouseholdGrocerySuggestion] = [
        HouseholdGrocerySuggestion(token: "Milk", title: milk),
        HouseholdGrocerySuggestion(token: "Olive oil", title: oliveOil),
        HouseholdGrocerySuggestion(token: "Paper towels", title: paperTowels),
        HouseholdGrocerySuggestion(token: "Eggs", title: eggs),
        HouseholdGrocerySuggestion(token: "Butter", title: butter),
        HouseholdGrocerySuggestion(token: "Bread", title: bread),
        HouseholdGrocerySuggestion(token: "Salt", title: salt),
        HouseholdGrocerySuggestion(token: "Pepper", title: pepper),
        HouseholdGrocerySuggestion(token: "Sugar", title: sugar),
        HouseholdGrocerySuggestion(token: "Flour", title: flour),
        HouseholdGrocerySuggestion(token: "Rice", title: rice),
        HouseholdGrocerySuggestion(token: "Onions", title: onions),
        HouseholdGrocerySuggestion(token: "Garlic", title: garlic),
        HouseholdGrocerySuggestion(token: "Coffee", title: coffee),
        HouseholdGrocerySuggestion(token: "Dish soap", title: dishSoap),
        HouseholdGrocerySuggestion(token: "Toilet paper", title: toiletPaper)
    ]

    // MARK: - The words

    /// "Milk"
    static let milk = LocalizedStringResource(
        "household.groceries.suggested.milk", defaultValue: "Milk",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Olive oil"
    static let oliveOil = LocalizedStringResource(
        "household.groceries.suggested.oliveOil", defaultValue: "Olive oil",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Paper towels"
    static let paperTowels = LocalizedStringResource(
        "household.groceries.suggested.paperTowels", defaultValue: "Paper towels",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Eggs"
    static let eggs = LocalizedStringResource(
        "household.groceries.suggested.eggs", defaultValue: "Eggs",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Butter"
    static let butter = LocalizedStringResource(
        "household.groceries.suggested.butter", defaultValue: "Butter",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Bread"
    static let bread = LocalizedStringResource(
        "household.groceries.suggested.bread", defaultValue: "Bread",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Salt"
    static let salt = LocalizedStringResource(
        "household.groceries.suggested.salt", defaultValue: "Salt",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Pepper"
    static let pepper = LocalizedStringResource(
        "household.groceries.suggested.pepper", defaultValue: "Pepper",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Sugar"
    static let sugar = LocalizedStringResource(
        "household.groceries.suggested.sugar", defaultValue: "Sugar",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Flour"
    static let flour = LocalizedStringResource(
        "household.groceries.suggested.flour", defaultValue: "Flour",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Rice"
    static let rice = LocalizedStringResource(
        "household.groceries.suggested.rice", defaultValue: "Rice",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Onions"
    static let onions = LocalizedStringResource(
        "household.groceries.suggested.onions", defaultValue: "Onions",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Garlic"
    static let garlic = LocalizedStringResource(
        "household.groceries.suggested.garlic", defaultValue: "Garlic",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Coffee"
    static let coffee = LocalizedStringResource(
        "household.groceries.suggested.coffee", defaultValue: "Coffee",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Dish soap"
    static let dishSoap = LocalizedStringResource(
        "household.groceries.suggested.dishSoap", defaultValue: "Dish soap",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
    /// "Toilet paper"
    static let toiletPaper = LocalizedStringResource(
        "household.groceries.suggested.toiletPaper", defaultValue: "Toilet paper",
        comment: "What are the basics?: one of the suggestions; a thing people keep at home")
}
