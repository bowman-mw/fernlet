// HouseholdFoodCopy+Versions.swift
// Fernlet
//
// The words about versions, the editor, putting in, taking out and deleting (household step 2e).

import Foundation

nonisolated extension HouseholdFoodCopy {
    // MARK: - Versions
    /// "From name's food"
    static func fromTheirs(_ name: String, food: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.versions.from", defaultValue: "From \(name)'s \(food)",
            comment: "Tag over the editor of the person's own version of somebody else's product")
    }
    /// "From name's food"
    static func fromTheirFood(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.versions.from.noName", defaultValue: "From \(name)'s food",
            comment: "The same when the product's name is hidden or not known. NEW, not on the approved drawings")
    }
    /// "name's food"
    static func theirFood(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.versions.original.theirs.noName", defaultValue: "\(name)'s food",
            comment: "Row that opens the original of a version, when its name is hidden or not known. NEW, not on the approved drawings")
    }
    /// "The original"
    static let theOriginal = LocalizedStringResource(
        "household.foods.versions.original", defaultValue: "The original",
        comment: "Second line of the row that opens the product a version was made from")
    /// "The original isn't shared anymore."
    static let originalGone = LocalizedStringResource(
        "household.foods.versions.original.gone", defaultValue: "The original isn't shared anymore.",
        comment: "On a version, when the product it was made from was taken out")
    /// "name's stays as it is."
    static func staysAsItIs(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.versions.stays", defaultValue: "\(name)'s stays as it is.",
            comment: "Over Save my version, in the editor of a version of somebody else's product")
    }
    /// "name changed the original"
    static func changedOriginal(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.change.title", defaultValue: "\(name) changed the original",
            comment: "Card on the page of the person's own version of a product")
    }
    /// "Protein went from was to now."
    static func proteinSentence(_ was: String, now: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.change.one.protein", defaultValue: "Protein went from \(was) to \(now).",
            comment: "Under 'Rae changed the original': grams, e.g. 4 g and 6 g")
    }
    /// "Carbs went from was to now."
    static func carbsSentence(_ was: String, now: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.change.one.carbs", defaultValue: "Carbs went from \(was) to \(now).",
            comment: "Under 'Rae changed the original': grams. NEW: like the approved protein line")
    }
    /// "Fat went from was to now."
    static func fatSentence(_ was: String, now: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.change.one.fat", defaultValue: "Fat went from \(was) to \(now).",
            comment: "Under 'Rae changed the original': grams. NEW: like the approved protein line")
    }
    /// "The serving went from was to now."
    static func servingSentence(_ was: String, now: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.change.one.serving", defaultValue: "The serving went from \(was) to \(now).",
            comment: "Under 'Rae changed the original': the serving in words. NEW: like the approved protein line")
    }
    /// "Brand"
    static let brandRow = LocalizedStringResource(
        "household.foods.change.row.brand", defaultValue: "Brand",
        comment: "What Rae changed, as a list: the product's brand. NEW, not on the approved drawings")
    /// "Barcode"
    static let barcodeRow = LocalizedStringResource(
        "household.foods.change.row.barcode", defaultValue: "Barcode",
        comment: "What Rae changed, as a list: the product's barcode. NEW, not on the approved drawings")
    /// "Nutrition"
    static let nutritionRow = LocalizedStringResource(
        "household.foods.change.row.nutrition", defaultValue: "Nutrition",
        comment: "What Rae changed, as a list: vitamins and the rest of the label. NEW, not on the approved drawings")
    /// "Yours hasn't changed."
    static let yoursHasnt = LocalizedStringResource(
        "household.foods.change.yoursHasnt", defaultValue: "Yours hasn't changed.",
        comment: "After what changed in the original of a version of a product")
    /// "Yours is different, so it stays."
    static let yoursStays = LocalizedStringResource(
        "household.foods.change.yoursStays", defaultValue: "Yours is different, so it stays.",
        comment: "After what changed in the original, where the person changed the same thing in their version")

    // MARK: - The editor
    /// "Your recipes that use it change too. Meals you've logged don't."
    static let editNote = LocalizedStringResource(
        "household.foods.edit.note", defaultValue: "Your recipes that use it change too. Meals you've logged don't.",
        comment: "Over Save, in the editor of one's own product or food")
    /// "Write an amount, like 50 g."
    static let servingHint = LocalizedStringResource(
        "household.foods.edit.servingHint", defaultValue: "Write an amount, like 50 g.",
        comment: "Under Serving size, when what is typed can't be read as an amount. NEW, not on the approved drawings")

    // MARK: - Putting in, taking out, deleting
    /// "Also"
    static let also = LocalizedStringResource(
        "household.foods.putIn.also", defaultValue: "Also",
        comment: "Put-in sheet: heading over the switches for products and foods")
    /// "Products you've scanned · count"
    static func putInScanned(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.putIn.scanned", defaultValue: "Products you've scanned · \(count)",
            comment: "Put-in sheet: switch that puts in every scanned product that is just the person's")
    }
    /// "Foods you made by hand · count"
    static func putInByHand(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.putIn.byHand", defaultValue: "Foods you made by hand · \(count)",
            comment: "Put-in sheet: switch that puts in every food made by hand that is just the person's")
    }
    /// "To choose them one by one, open Products and foods."
    static let putInOneByOne = LocalizedStringResource(
        "household.foods.putIn.oneByOne", defaultValue: "To choose them one by one, open Products and foods.",
        comment: "Put-in sheet, under the two switches")
    /// "Take food out of household?"
    static func takeOutTitle(_ food: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.takeOut.title", defaultValue: "Take \(food) out of \(household)?",
            comment: "Question when the share switch of a product or food is turned off")
    }
    /// "It goes for everyone here, and stays in your foods. Versions others made stay. So do recipes that use it and meals already logged."
    static let takeOutLine = LocalizedStringResource(
        "household.foods.takeOut.line", defaultValue: "It goes for everyone here, and stays in your foods. Versions others made stay. So do recipes that use it and meals already logged.",
        comment: "Under 'Take Oat crunch cereal out of Maple Street?'")
    /// "Take it out"
    static let takeItOut = LocalizedStringResource(
        "household.foods.takeOut.yes", defaultValue: "Take it out",
        comment: "Button: takes the product or food out for everyone")
    /// "Keep it shared"
    static let keepItShared = LocalizedStringResource(
        "household.foods.takeOut.no", defaultValue: "Keep it shared",
        comment: "Button: leaves the product or food shared")
    /// "It goes for everyone in household, not just for you. Versions others made stay. So do recipes that use it and meals already logged. Fernlet can't undo this."
    static func deleteLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.delete.line", defaultValue: "It goes for everyone in \(household), not just for you. Versions others made stay. So do recipes that use it and meals already logged. Fernlet can't undo this.",
            comment: "Question before deleting a product or food that is shared")
    }
    /// "It goes from your foods. Recipes that use it keep its numbers, and meals already logged stay. Fernlet can't undo this."
    static let deleteMineLine = LocalizedStringResource(
        "household.foods.delete.mine.line", defaultValue: "It goes from your foods. Recipes that use it keep its numbers, and meals already logged stay. Fernlet can't undo this.",
        comment: "Question before deleting a product or food that is just the person's")
}
