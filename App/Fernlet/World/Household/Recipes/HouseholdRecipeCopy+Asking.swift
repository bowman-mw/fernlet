// HouseholdRecipeCopy+Asking.swift
// Fernlet
//
// What the recipe screens ask in a household, and say before something goes for everyone; the put-in sheets
// (household step 2d, spec sections 15 and 16).

import Foundation

nonisolated extension HouseholdRecipeCopy {
    // MARK: - Asked once, the added line and the copies
    /// "“recipe” added to your recipes and shared with household."
    static func cameInShared(_ recipe: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.arrival.line", defaultValue: "“\(recipe)” added to your recipes and shared with \(household).",
            comment: "Recipe book: a recipe that came in from a web page, a picture or the Share sheet started shared")
    }
    /// "Keep it just mine"
    static let keepJustMine = LocalizedStringResource(
        "household.recipes.arrival.keep", defaultValue: "Keep it just mine",
        comment: "Button under 'added to your recipes and shared with Maple Street'")
    /// "You changed this on another device"
    static let changedElsewhere = LocalizedStringResource(
        "household.recipes.own.title", defaultValue: "You changed this on another device",
        comment: "Card on the page of the person's own shared recipe")
    /// "Your book has the new one. household still has the one from before."
    static func changedElsewhereLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.own.line", defaultValue: "Your book has the new one. \(household) still has the one from before.",
            comment: "Under 'You changed this on another device'")
    }
    /// "Share the change"
    static let shareTheChange = LocalizedStringResource(
        "household.recipes.own.share", defaultValue: "Share the change",
        comment: "Button under 'You changed this on another device'")
    /// "Leave it as it is"
    static let leaveIt = LocalizedStringResource(
        "household.recipes.own.leave", defaultValue: "Leave it as it is",
        comment: "Button under 'You changed this on another device'")
    /// "recipe is gone from your book"
    static func goneTitle(_ recipe: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.gone.title", defaultValue: "\(recipe) is gone from your book",
            comment: "Card at the top of the recipe book: one of the person's shared recipes is missing from it")
    }
    /// "You deleted recipe on another device"
    static func deletedTitle(_ recipe: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.gone.deleted", defaultValue: "You deleted \(recipe) on another device",
            comment: "Card at the top of the recipe book: the person deleted a shared recipe on another device")
    }
    /// "It's still in household. What should happen to it?"
    static func goneLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.gone.line", defaultValue: "It's still in \(household). What should happen to it?",
            comment: "Under 'Banana bread is gone from your book'")
    }
    /// "Put it back in my book"
    static let putItBack = LocalizedStringResource(
        "household.recipes.gone.putBack", defaultValue: "Put it back in my book",
        comment: "Answer about a missing shared recipe")
    /// "Keep it in household only"
    static func keepItThere(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.gone.keep", defaultValue: "Keep it in \(household) only",
            comment: "Answer about a missing shared recipe")
    }
    /// "Remove it for everyone"
    static let removeIt = LocalizedStringResource(
        "household.recipes.gone.remove", defaultValue: "Remove it for everyone",
        comment: "Answer about a missing shared recipe")
    /// "count recipes are gone from your book"
    static func goneSeveral(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.gone.several", defaultValue: "\(count) recipes are gone from your book",
            comment: "Card at the top of the recipe book: several shared recipes are missing from it Needs plural forms.")
    }
    /// "They're still in household."
    static func goneSeveralLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.gone.several.line", defaultValue: "They're still in \(household).",
            comment: "Under '3 recipes are gone from your book'")
    }
    /// "Choose what happens"
    static let chooseWhat = LocalizedStringResource(
        "household.recipes.gone.choose", defaultValue: "Choose what happens",
        comment: "Button under '3 recipes are gone from your book'")
    /// "Gone from your book"
    static let goneSheet = LocalizedStringResource(
        "household.recipes.gone.sheet", defaultValue: "Gone from your book",
        comment: "Title of the sheet that lists the missing shared recipes")
    /// "These are still in household. Your answer is for the ones you tick."
    static func goneSheetLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.gone.sheet.line", defaultValue: "These are still in \(household). Your answer is for the ones you tick.",
            comment: "Sheet that lists the missing shared recipes")
    }
    /// "Put back in my book"
    static let putThemBack = LocalizedStringResource(
        "household.recipes.gone.sheet.putBack", defaultValue: "Put back in my book",
        comment: "Answer for the ticked recipes")
    /// "Keep in household only"
    static func keepThemThere(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.gone.sheet.keep", defaultValue: "Keep in \(household) only",
            comment: "Answer for the ticked recipes")
    }
    /// "Remove for everyone"
    static let removeThem = LocalizedStringResource(
        "household.recipes.gone.sheet.remove", defaultValue: "Remove for everyone",
        comment: "Answer for the ticked recipes")
    /// "count recipes from household are in your book"
    static func copiesTitle(_ count: Int, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.copies.title", defaultValue: "\(count) recipes from \(household) are in your book",
            comment: "Card at the top of the recipe book after leaving a household, or being taken out Needs plural forms.")
    }
    /// "They're copies, yours to change. Tags show who added each one."
    static let copiesLine = LocalizedStringResource(
        "household.recipes.copies.line", defaultValue: "They're copies, yours to change. Tags show who added each one.",
        comment: "Under '15 recipes from Maple Street are in your book'")
    /// "From household"
    static func fromHousehold(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.copies.sign", defaultValue: "From \(household)",
            comment: "Recipe book: the sign over the copies kept from a household")
    }
    // MARK: - Taking out and deleting
    /// "Take recipe out of household?"
    static func takeOutTitle(_ recipe: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.takeOut.title", defaultValue: "Take \(recipe) out of \(household)?",
            comment: "Prompt when the switch 'Share with Maple Street' is turned off")
    }
    /// "It goes for everyone here, and stays in your book. Versions others made stay. So do meals already logged."
    static let takeOutLine = LocalizedStringResource(
        "household.recipes.takeOut.line", defaultValue: "It goes for everyone here, and stays in your book. Versions others made stay. So do meals already logged.",
        comment: "Under 'Take Turkey chili out of Maple Street?'")
    /// "Your shared recipes that use it keep a copy of it." NOT YET APPROVED.
    static let usedInside = LocalizedStringResource(
        "household.recipes.takeOut.usedInside", defaultValue: "Your shared recipes that use it keep a copy of it.",
        comment: "Under 'Take Turkey chili out of Maple Street?' and 'Delete Turkey chili?', only when another shared recipe uses this one as an ingredient")
    /// "Take it out"
    static let takeItOut = LocalizedStringResource(
        "household.recipes.takeOut.yes", defaultValue: "Take it out",
        comment: "Button of 'Take Turkey chili out of Maple Street?'")
    /// "Keep it shared"
    static let keepItShared = LocalizedStringResource(
        "household.recipes.takeOut.no", defaultValue: "Keep it shared",
        comment: "Button of 'Take Turkey chili out of Maple Street?'")
    /// "It goes for everyone in household, not just for you. Versions others made stay. So do meals already logged. Fernlet can't undo this."
    static func deleteLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.delete.line", defaultValue: "It goes for everyone in \(household), not just for you. Versions others made stay. So do meals already logged. Fernlet can't undo this.",
            comment: "Under 'Delete Turkey chili?' for a recipe the person shared")
    }
    /// "Delete for everyone"
    static let deleteForEveryone = LocalizedStringResource(
        "household.recipes.delete.yes", defaultValue: "Delete for everyone",
        comment: "Button that deletes a recipe the person shared")
    /// "It goes from your book. Recipes are off on this device, so it stays in household."
    static func deleteOffLine(_ device: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.delete.off.line", defaultValue: "It goes from your book. Recipes are off on this \(device), so it stays in \(household).",
            comment: "Under 'Delete Turkey chili?' where the household's recipes are switched off: 'iPhone' or 'iPad', then the household")
    }
    /// "Delete from my book"
    static let deleteFromBook = LocalizedStringResource(
        "household.recipes.delete.off.yes", defaultValue: "Delete from my book",
        comment: "Button that deletes a shared recipe where the household's recipes are switched off")
    /// "It goes for everyone in household too. Fernlet can't undo this."
    static func deletePhotoLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.delete.photo.line", defaultValue: "It goes for everyone in \(household) too. Fernlet can't undo this.",
            comment: "Under 'Delete this photo?' for the photo of a recipe the person shared")
    }
    // MARK: - Putting recipes in
    /// "Put in your recipes?"
    static let putInTitle = LocalizedStringResource(
        "household.recipes.putIn.title", defaultValue: "Put in your recipes?",
        comment: "Sheet after joining a household, asked once. 'Put in' = share into the household (Spanish: compartir)")
    /// "You joined household. Nothing has been shared yet."
    static func putInLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.putIn.line", defaultValue: "You joined \(household). Nothing has been shared yet.",
            comment: "Under 'Put in your recipes?'")
    }
    /// "Your recipes · count"
    static func putInYours(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.putIn.yours", defaultValue: "Your recipes · \(count)",
            comment: "Heading over the person's recipes to tick, with their number")
    }
    /// "Choose all"
    static let chooseAll = LocalizedStringResource(
        "household.recipes.putIn.all", defaultValue: "Choose all",
        comment: "Row that ticks every recipe")
    /// "count more"
    static func putInMoreRows(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.putIn.more", defaultValue: "\(count) more",
            comment: "Row that shows the rest of the recipes")
    }
    /// "A recipe brings its photo and the foods it uses. Your private notes stay yours."
    static let putInNote = LocalizedStringResource(
        "household.recipes.putIn.note", defaultValue: "A recipe brings its photo and the foods it uses. Your private notes stay yours.",
        comment: "Sheet 'Put in your recipes?', under the list")
    /// "You're asked once, not on each device. From now on, new ones start shared, with a switch."
    static let putInAskedOnce = LocalizedStringResource(
        "household.recipes.putIn.askedOnce", defaultValue: "You're asked once, not on each device. From now on, new ones start shared, with a switch.",
        comment: "Sheet 'Put in your recipes?', above its buttons, in a household that shares most meals")
    /// "You're asked once, not on each device. From now on, new ones start just yours, with a switch."
    static let putInAskedOnceBasics = LocalizedStringResource(
        "household.recipes.putIn.askedOnce.basics", defaultValue: "You're asked once, not on each device. From now on, new ones start just yours, with a switch.",
        comment: "Sheet 'Put in your recipes?', above its buttons, in a household that shares the basics")
    /// "Put in count recipes"
    static func putInButton(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.putIn.button", defaultValue: "Put in \(count) recipes",
            comment: "Button of 'Put in your recipes?' with how many are ticked Needs plural forms.")
    }
    /// "Put in"
    static let putIn = LocalizedStringResource(
        "household.recipes.putIn.buttonNone", defaultValue: "Put in",
        comment: "Button of the put-in sheets with nothing ticked")
    /// "Put in more"
    static let putInMore = LocalizedStringResource(
        "household.recipes.putMore.title", defaultValue: "Put in more",
        comment: "Household page row, and the title of its sheet")
    /// "Not shared yet · count"
    static func notSharedYet(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.putMore.notYet", defaultValue: "Not shared yet · \(count)",
            comment: "Heading over the person's recipes that are not in the household")
    }
    /// "In household · count"
    static func inHousehold(_ household: String, count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.putMore.in", defaultValue: "In \(household) · \(count)",
            comment: "Heading over the person's recipes that are in the household")
    }
    /// "Shared"
    static let shared = LocalizedStringResource(
        "household.recipes.putMore.shared", defaultValue: "Shared",
        comment: "Value of a recipe that is in the household already")
    /// "To take one out, open the recipe."
    static let takeOneOut = LocalizedStringResource(
        "household.recipes.putMore.note", defaultValue: "To take one out, open the recipe.",
        comment: "Sheet 'Put in more', above its button")
    /// "Choose what to put in"
    static let choosePutIn = LocalizedStringResource(
        "household.recipes.joined.choose", defaultValue: "Choose what to put in",
        comment: "Button of 'You're in Maple Street', after joining")
}
