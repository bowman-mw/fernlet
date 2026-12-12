// HouseholdRecipeCopy.swift
// Fernlet
//
// The words of the recipe screens in a household (step 2d, spec section 16, approved 2026-12-11), verbatim, keyed
// `household.recipes.*`: the tags, the filter and the recipe page. What a person made from somebody's recipe is in
// `+Versions`, and every question, prompt and the put-in sheets in `+Asking`. A line marked NOT YET APPROVED is a gap the
// drawings left: it is the owner's to read before households are switched on. Names are people's own, never looked up.

import Foundation

/// The recipe screens' words in a household.
nonisolated enum HouseholdRecipeCopy {
    // MARK: - Tags, tiles and the filter
    /// "Recipes"
    static let recipesSign = LocalizedStringResource(
        "household.recipes.tiles.sign", defaultValue: "Recipes",
        comment: "Recipe book in a household: the sign over everyone's own recipes (without a household it reads 'Your recipes')")
    /// "You"
    static let you = LocalizedStringResource(
        "household.recipes.tag.you", defaultValue: "You",
        comment: "Recipe tag in a household: the person holding this device shared this recipe")
    /// "name · count versions"
    static func tileVersions(_ name: String, count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.tag.versions", defaultValue: "\(name) · \(count) versions",
            comment: "Recipe tile in a household: who added the recipe, then how many versions others made of it, e.g. 'Rae · 2 versions' Needs plural forms.")
    }
    /// "count versions"
    static func spokenVersions(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.tag.versions.spoken", defaultValue: "\(count) versions",
            comment: "Recipe tile in a household, spoken: how many versions of the recipe there are Needs plural forms.")
    }
    /// "added by you"
    static let spokenByYou = LocalizedStringResource(
        "household.recipes.tag.spoken.you", defaultValue: "added by you",
        comment: "Recipe tile in a household, spoken after the name: the person shared this one")
    /// "added by name"
    static func spokenBy(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.tag.spoken.by", defaultValue: "added by \(name)",
            comment: "Recipe tile in a household, spoken after the name: who shared it")
    }
    /// "Added by name"
    static func addedBy(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.tag.addedBy", defaultValue: "Added by \(name)",
            comment: "Recipe page in a household: the tag under the name, who shared the recipe")
    }
    /// "Added by"
    static let filterAddedBy = LocalizedStringResource(
        "household.recipes.filter.title", defaultValue: "Added by",
        comment: "Recipe book filter panel: the heading over the people's chips")
    /// "Anyone"
    static let anyone = LocalizedStringResource(
        "household.recipes.filter.anyone", defaultValue: "Anyone",
        comment: "Recipe book filter panel, Added by: everyone's recipes")
    /// "Just me"
    static let justMe = LocalizedStringResource(
        "household.recipes.filter.justMe", defaultValue: "Just me",
        comment: "Recipe book filter panel, Added by: only the recipes nobody else can see")
    /// "Hidden name" NOT YET APPROVED.
    static let hiddenName = LocalizedStringResource(
        "household.recipes.tag.hiddenName", defaultValue: "Hidden name",
        comment: "In place of the name of a recipe somebody else shared, when the name holds a word Fernlet doesn't show")
    /// "Update Fernlet to see this"
    static let updateToSee = LocalizedStringResource(
        "household.recipes.newer.see", defaultValue: "Update Fernlet to see this",
        comment: "Recipe tile in a household: a recipe a newer Fernlet saved, which this one can't read")
    // MARK: - The recipe page
    /// "Share with household"
    static func shareWith(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.share.title", defaultValue: "Share with \(household)",
            comment: "Recipe page and editor: the switch that puts the recipe in the household, by name. Not the Share button, which hands a copy to someone")
    }
    /// "With its photo and the foods it uses. Only you can change it."
    static let shareOn = LocalizedStringResource(
        "household.recipes.share.on", defaultValue: "With its photo and the foods it uses. Only you can change it.",
        comment: "Under 'Share with Maple Street' while the switch is on")
    /// "Only you can see it."
    static let shareOff = LocalizedStringResource(
        "household.recipes.share.off", defaultValue: "Only you can see it.",
        comment: "Under 'Share with Maple Street' while the switch is off")
    /// "Off keeps this version just for you."
    static let shareVersion = LocalizedStringResource(
        "household.recipes.share.version", defaultValue: "Off keeps this version just for you.",
        comment: "Under 'Share with Maple Street' for the person's own version of somebody's recipe")
    /// "Goes in when this device is online."
    static func waitsOnline(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.share.waits.online", defaultValue: "Goes in when this \(device) is online.",
            comment: "Under 'Share with Maple Street': the recipe waits for a connection. The argument is 'iPhone' or 'iPad'")
    }
    /// "Goes in when you sign in to iCloud."
    static let waitsSignIn = LocalizedStringResource(
        "household.recipes.share.waits.signIn", defaultValue: "Goes in when you sign in to iCloud.",
        comment: "Under 'Share with Maple Street': nobody is signed in to iCloud")
    /// "Waits: your iCloud is full."
    static let waitsFull = LocalizedStringResource(
        "household.recipes.share.waits.full", defaultValue: "Waits: your iCloud is full.",
        comment: "Under 'Share with Maple Street': the person's iCloud is full")
    /// "Waits: iCloud has no room for it right now." NOT YET APPROVED.
    static let waitsNoRoom = LocalizedStringResource(
        "household.recipes.share.waits.noRoom", defaultValue: "Waits: iCloud has no room for it right now.",
        comment: "Under 'Share with Maple Street': iCloud had no room for the household. Not said to be the person's own iCloud")
    /// "Goes in when household isn't paused." NOT YET APPROVED.
    static func waitsPaused(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.share.waits.paused", defaultValue: "Goes in when \(household) isn't paused.",
            comment: "Under 'Share with Maple Street': the household is paused on this device")
    }
    /// "Waits until you share again on the household page." NOT YET APPROVED.
    static let waitsShareAgain = LocalizedStringResource(
        "household.recipes.share.waits.shareAgain", defaultValue: "Waits until you share again on the household page.",
        comment: "Under 'Share with Maple Street': the person's own things are gone from iCloud; the household page has a Share again button")
    /// "The others see it until this device is online." NOT YET APPROVED.
    static func outUntilOnline(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.share.out.online", defaultValue: "The others see it until this \(device) is online.",
            comment: "Under 'Share with Maple Street' just switched off, while the others still see the recipe: there is no connection. The argument is 'iPhone' or 'iPad'")
    }
    /// "The others see it until you sign in to iCloud." NOT YET APPROVED.
    static let outUntilSignIn = LocalizedStringResource(
        "household.recipes.share.out.signIn", defaultValue: "The others see it until you sign in to iCloud.",
        comment: "Under 'Share with Maple Street' just switched off, while the others still see the recipe: nobody is signed in to iCloud")
    /// "The others see it until household isn't paused." NOT YET APPROVED.
    static func outWhilePaused(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.share.out.paused", defaultValue: "The others see it until \(household) isn't paused.",
            comment: "Under 'Share with Maple Street' just switched off, while the others still see the recipe: the household is paused on this device")
    }
    /// "The others can still see it for now." NOT YET APPROVED.
    static let outLater = LocalizedStringResource(
        "household.recipes.share.out.later", defaultValue: "The others can still see it for now.",
        comment: "Under 'Share with Maple Street' just switched off, while the others still see the recipe: any other reason")
    /// "Too big to share now. The others still have the one from before." NOT YET APPROVED.
    static let tooLargeNow = LocalizedStringResource(
        "household.recipes.share.tooLarge.now", defaultValue: "Too big to share now. The others still have the one from before.",
        comment: "Under 'Share with Maple Street': a shared recipe grew larger than a household can hold")
    /// "Too big to share, so it's only in your book." NOT YET APPROVED.
    static let tooLarge = LocalizedStringResource(
        "household.recipes.share.tooLarge", defaultValue: "Too big to share, so it's only in your book.",
        comment: "Under 'Share with Maple Street': the recipe is larger than a household can hold")
    /// "Only name can change this recipe."
    static func onlyCanChange(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.page.onlyThey", defaultValue: "Only \(name) can change this recipe.",
            comment: "Recipe page of somebody else's recipe in a household")
    }
    /// "Only the person who shared it can change this recipe." NOT YET APPROVED.
    static let onlyTheSharer = LocalizedStringResource(
        "household.recipes.page.onlySharer", defaultValue: "Only the person who shared it can change this recipe.",
        comment: "Recipe page of somebody else's recipe in a household, until that person's name has arrived")
    /// "The recipe's photo" NOT YET APPROVED.
    static let photoOfRecipe = LocalizedStringResource(
        "household.recipes.page.photo", defaultValue: "The recipe's photo",
        comment: "VoiceOver: the photo on the page of somebody else's recipe in a household")
    /// "Nobody can change this recipe now. You can make your own version."
    static let nobodyCanChange = LocalizedStringResource(
        "household.recipes.page.nobody", defaultValue: "Nobody can change this recipe now. You can make your own version.",
        comment: "Recipe page of a recipe whose person no longer lives in the household")
    /// "Only you see your notes."
    static let onlyYourNotes = LocalizedStringResource(
        "household.recipes.page.notes", defaultValue: "Only you see your notes.",
        comment: "Under the private notes of a recipe the person shared with a household")
    /// "Report this recipe"
    static let report = LocalizedStringResource(
        "household.recipes.page.report", defaultValue: "Report this recipe",
        comment: "Recipe page of somebody else's recipe in a household: link at the end")
    /// "Report this recipe?"
    static let reportTitle = LocalizedStringResource(
        "household.recipes.report.title", defaultValue: "Report this recipe?",
        comment: "Title of the report question for a recipe somebody shared in a household")
    /// "It stops showing on your devices, and name is blocked, in household too. The report stays on your device."
    static func reportLine(_ name: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.report.line", defaultValue: "It stops showing on your devices, and \(name) is blocked, in \(household) too. The report stays on your device.",
            comment: "Report question for a recipe: what reporting does. The person, then the household")
    }
    /// "Recipes already here stay to read and cook. Nothing new comes or goes."
    static let pausedLine = LocalizedStringResource(
        "household.recipes.page.paused.line", defaultValue: "Recipes already here stay to read and cook. Nothing new comes or goes.",
        comment: "Recipe page while the household is paused, under 'Maple Street is paused'")
    /// "Update Fernlet to change this"
    static let updateToChange = LocalizedStringResource(
        "household.recipes.newer.change", defaultValue: "Update Fernlet to change this",
        comment: "Prompt at Edit: a newer Fernlet saved the recipe")
    /// "A newer Fernlet saved this recipe. You can still cook it and log it."
    static let updateToChangeLine = LocalizedStringResource(
        "household.recipes.newer.change.line", defaultValue: "A newer Fernlet saved this recipe. You can still cook it and log it.",
        comment: "Under 'Update Fernlet to change this'")
    /// "This change is only in your book for now"
    static let onlyInBook = LocalizedStringResource(
        "household.recipes.newer.onlyInBook", defaultValue: "This change is only in your book for now",
        comment: "Recipe page: a change made before Fernlet knew that a newer one saved the recipe")
    /// "Update Fernlet, and it goes to household."
    static func onlyInBookLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.newer.onlyInBook.line", defaultValue: "Update Fernlet, and it goes to \(household).",
            comment: "Under 'This change is only in your book for now'")
    }
    /// "A household recipe, so it isn't on this device."
    static func notOnDevice(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.page.notOnDevice", defaultValue: "A household recipe, so it isn't on this \(device).",
            comment: "A planned dinner or an ingredient that is a household's recipe, on a device outside the household. 'iPhone' or 'iPad'")
    }
    /// "It isn't shared anymore."
    static let notShared = LocalizedStringResource(
        "household.recipes.page.notShared", defaultValue: "It isn't shared anymore.",
        comment: "A planned dinner or an ingredient that was a household's recipe and was taken out")
    /// "A planned meal" NOT YET APPROVED.
    static let plannedNoName = LocalizedStringResource(
        "household.recipes.page.plannedNoName", defaultValue: "A planned meal",
        comment: "In place of the name of a planned household recipe, when the plan has no name for it")
    /// "count dinners aren't counted: their recipes aren't on this device."
    static func dinnersNotCounted(_ count: Int, device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.recipes.page.notCounted", defaultValue: "\(count) dinners aren't counted: their recipes aren't on this \(device).",
            comment: "Shopping list: how many planned meals it leaves out, then 'iPhone' or 'iPad' Needs plural forms.")
    }
}
