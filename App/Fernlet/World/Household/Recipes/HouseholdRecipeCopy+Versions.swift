// HouseholdRecipeCopy+Versions.swift
// Fernlet
//
// The words about versions and the recipe they came from (household step 2d, spec section 16).

import Foundation

nonisolated extension HouseholdRecipeCopy {
    // MARK: - Versions and the original
    /// "Versions"
    static let versions = LocalizedStringResource(
        "household.recipes.versions.title", defaultValue: "Versions",
        comment: "Recipe page in a household: heading over the versions people made of this recipe")
    /// "Your version"
    static let yourVersion = LocalizedStringResource(
        "household.recipes.versions.yours", defaultValue: "Your version",
        comment: "A recipe the person made from somebody else's: the tag on its page, the row under Versions, and the editor's title")
    /// "name's version"
    static func theirVersion(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.versions.theirs", defaultValue: "\(name)'s version",
            comment: "Row under Versions: whose version it is")
    }
    /// "My version"
    static let myVersion = LocalizedStringResource(
        "household.recipes.versions.my", defaultValue: "My version",
        comment: "Recipe page of somebody else's recipe: button that opens the editor to make one's own version")
    /// "From name's recipe"
    static func fromTheirs(_ name: String, recipe: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.versions.from", defaultValue: "From \(name)'s \(recipe)",
            comment: "Which recipe a version came from: the person, then the recipe's name")
    }
    /// "From your recipe" NOT YET APPROVED.
    static func fromYours(_ recipe: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.versions.fromYours", defaultValue: "From your \(recipe)",
            comment: "Which recipe a version came from, when it is the person's own")
    }
    /// "name's recipe"
    static func theirs(_ name: String, recipe: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.versions.original.theirs", defaultValue: "\(name)'s \(recipe)",
            comment: "The original a version came from, by name: the person, then the recipe")
    }
    /// "From name's recipe" NOT YET APPROVED.
    static func fromTheirRecipe(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.versions.from.noName", defaultValue: "From \(name)'s recipe",
            comment: "Which recipe a version came from, when the recipe's name isn't known or isn't shown: the person")
    }
    /// "From your recipe" NOT YET APPROVED.
    static let fromYourRecipe = LocalizedStringResource(
        "household.recipes.versions.fromYours.noName", defaultValue: "From your recipe",
        comment: "Which recipe a version came from, when it is the person's own and its name isn't known")
    /// "name's recipe" NOT YET APPROVED.
    static func theirRecipe(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.versions.original.theirs.noName", defaultValue: "\(name)'s recipe",
            comment: "The original a version came from, when the recipe's name isn't known or isn't shown: the person")
    }
    /// "The original"
    static let theOriginal = LocalizedStringResource(
        "household.recipes.versions.original", defaultValue: "The original",
        comment: "Under the name of the recipe a version came from")
    /// "The original isn't shared anymore."
    static let originalGone = LocalizedStringResource(
        "household.recipes.versions.original.gone", defaultValue: "The original isn't shared anymore.",
        comment: "Under the name of the recipe a version came from, once it was taken out")
    /// "Was line"
    static func wasLine(_ line: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.versions.was", defaultValue: "Was \(line)",
            comment: "Editor of one's own version, under an ingredient put in the place of another, e.g. 'Was kidney beans', or with another amount, e.g. 'Was 1 tsp'")
    }
    /// "New in yours"
    static let newInYours = LocalizedStringResource(
        "household.recipes.versions.new", defaultValue: "New in yours",
        comment: "Editor of one's own version, under an ingredient the original doesn't have")
    /// "name's recipe stays as it is."
    static func staysAsItIs(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.versions.stays", defaultValue: "\(name)'s recipe stays as it is.",
            comment: "Above 'Save my version'")
    }
    /// "Save my version"
    static let saveMyVersion = LocalizedStringResource(
        "household.recipes.versions.save", defaultValue: "Save my version",
        comment: "Editor of one's own version: the save button")
    /// "Read from the web page. Check the amounts before you save."
    static let readFromPage = LocalizedStringResource(
        "household.recipes.versions.readFromPage", defaultValue: "Read from the web page. Check the amounts before you save.",
        comment: "Editor of one's own version of a recipe saved from the web")
    /// "name changed the original"
    static func changedOriginal(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.title", defaultValue: "\(name) changed the original",
            comment: "Card on a version's page: the recipe it came from changed")
    }
    /// "What name changed"
    static func whatChangedTitle(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.sheet", defaultValue: "What \(name) changed",
            comment: "Title of the sheet that lists what changed in the original")
    }
    /// "Yours hasn't changed."
    static let yoursHasnt = LocalizedStringResource(
        "household.recipes.change.yoursHasnt", defaultValue: "Yours hasn't changed.",
        comment: "Follows what changed in the original, on a version's page")
    /// "count things changed."
    static func thingsChanged(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.count", defaultValue: "\(count) things changed.",
            comment: "How many things changed in the original Needs plural forms.")
    }
    /// "See what changed"
    static let seeWhatChanged = LocalizedStringResource(
        "household.recipes.change.see", defaultValue: "See what changed",
        comment: "Button that lists what changed in the original")
    /// "Keep mine"
    static let keepMine = LocalizedStringResource(
        "household.recipes.change.keep", defaultValue: "Keep mine",
        comment: "Button: one's own version stays as it is")
    /// "Use it here too"
    static let useItHereToo = LocalizedStringResource(
        "household.recipes.change.use", defaultValue: "Use it here too",
        comment: "Button: brings what changed in the original into one's own version")
    /// "What you changed yourself stays. Meals you've logged don't change."
    static let changeNote = LocalizedStringResource(
        "household.recipes.change.note", defaultValue: "What you changed yourself stays. Meals you've logged don't change.",
        comment: "Sheet that lists what changed, above its buttons")
    /// "food went from was to now."
    static func amountSentence(_ food: String, was: String, now: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.one.amount", defaultValue: "\(food) went from \(was) to \(now).",
            comment: "The one thing that changed in the original: an ingredient's amount, e.g. 'Cumin went from 1 tsp to 2 tsp.'")
    }
    /// "Added: food." NOT YET APPROVED.
    static func addedSentence(_ food: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.one.added", defaultValue: "Added: \(food).",
            comment: "The one thing that changed in the original: an ingredient it did not have")
    }
    /// "Taken out: food." NOT YET APPROVED.
    static func removedSentence(_ food: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.one.removed", defaultValue: "Taken out: \(food).",
            comment: "The one thing that changed in the original: an ingredient that is gone")
    }
    /// "The nutrition of food was corrected." NOT YET APPROVED.
    static func numbersSentence(_ food: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.one.numbers", defaultValue: "The nutrition of \(food) was corrected.",
            comment: "The one thing that changed in the original: the numbers of one of its foods")
    }
    /// "The steps changed." NOT YET APPROVED.
    static let stepsSentence = LocalizedStringResource(
        "household.recipes.change.one.steps", defaultValue: "The steps changed.",
        comment: "The one thing that changed in the original")
    /// "It's called name now." NOT YET APPROVED.
    static func nameSentence(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.one.name", defaultValue: "It's called \(name) now.",
            comment: "The one thing that changed in the original: its name")
    }
    /// "It went from was to now servings." NOT YET APPROVED.
    static func servingsSentence(_ was: String, now: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.one.servings", defaultValue: "It went from \(was) to \(now) servings.",
            comment: "The one thing that changed in the original: how many servings it makes")
    }
    /// "How much it makes changed." NOT YET APPROVED.
    static let makesSentence = LocalizedStringResource(
        "household.recipes.change.one.makes", defaultValue: "How much it makes changed.",
        comment: "The one thing that changed in the original: its 'Makes' amount")
    /// "It isn't the same as when you made yours." NOT YET APPROVED.
    static let somethingChanged = LocalizedStringResource(
        "household.recipes.change.one.unknown", defaultValue: "It isn't the same as when you made yours.",
        comment: "The original changed, and Fernlet can't say what")
    /// "Was was, now now"
    static func wasNow(_ was: String, now: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.row.wasNow", defaultValue: "Was \(was), now \(now)",
            comment: "Row of the list of what changed: before and now, e.g. 'Was 1 tsp, now 2 tsp'")
    }
    /// "Was was, now now. You use food, so yours stays."
    static func wasNowStays(_ was: String, now: String, food: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.row.wasNowStays", defaultValue: "Was \(was), now \(now). You use \(food), so yours stays.",
            comment: "Row of the list of what changed, for an ingredient the person replaced: before, now, and what their version has instead")
    }
    /// "Added: amount"
    static func addedRow(_ amount: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.change.row.added", defaultValue: "Added: \(amount)",
            comment: "Row of the list of what changed: an ingredient the original did not have, with its amount")
    }
    /// "Taken out" NOT YET APPROVED.
    static let removedRow = LocalizedStringResource(
        "household.recipes.change.row.removed", defaultValue: "Taken out",
        comment: "Row of the list of what changed: an ingredient that is gone")
    /// "Its nutrition was corrected" NOT YET APPROVED.
    static let numbersRow = LocalizedStringResource(
        "household.recipes.change.row.numbers", defaultValue: "Its nutrition was corrected",
        comment: "Row of the list of what changed: the numbers of a food")
    /// "Changed" NOT YET APPROVED.
    static let changedRow = LocalizedStringResource(
        "household.recipes.change.row.changed", defaultValue: "Changed",
        comment: "Row of the list of what changed, for the steps and for how much the recipe makes")
    /// "Yours is different, so it stays." NOT YET APPROVED.
    static let yoursStays = LocalizedStringResource(
        "household.recipes.change.row.yoursStays", defaultValue: "Yours is different, so it stays.",
        comment: "Follows a row of the list of what changed, when the person changed that very thing")
    /// "Name" NOT YET APPROVED.
    static let nameRow = LocalizedStringResource(
        "household.recipes.change.row.name", defaultValue: "Name",
        comment: "Row of the list of what changed: the recipe's name")
    /// "How much it makes" NOT YET APPROVED.
    static let makesRow = LocalizedStringResource(
        "household.recipes.change.row.makes", defaultValue: "How much it makes",
        comment: "Row of the list of what changed: the recipe's 'Makes' amount")
}
