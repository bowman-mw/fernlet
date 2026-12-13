// HouseholdFoodCopy.swift
// Fernlet
//
// The words of the products and foods screens in a household (step 2e), approved by the owner on 2026-12-12. A line that is
// the recipes' to the letter in every language is the recipes' own (`HouseholdRecipeCopy`); a line that differs only in
// Spanish, where a product is masculine, is here again. One marked NEW in its comment was not on the approved drawings.

import Foundation

/// The products and foods screens' words.
nonisolated enum HouseholdFoodCopy {
    // MARK: - The page and its row in the recipe book
    /// "Products and foods · count"
    static func bookRow(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.book.row", defaultValue: "Products and foods · \(count)",
            comment: "Recipe book in a household: the row that opens the page of products and foods, with how many there are")
    }
    /// "What you've scanned and made by hand"
    static let bookRowLine = LocalizedStringResource(
        "household.foods.book.row.line", defaultValue: "What you've scanned and made by hand",
        comment: "Second line of the row 'Products and foods · 38'")
    /// "Search products and foods"
    static let search = LocalizedStringResource(
        "household.foods.page.search", defaultValue: "Search products and foods",
        comment: "Placeholder of the search field on the page of products and foods")
    /// "All · count"
    static func all(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.page.chip.all", defaultValue: "All · \(count)",
            comment: "Chip on the page of products and foods: everybody's, with how many")
    }
    /// "household · count"
    static func inHousehold(_ household: String, count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.page.chip.household", defaultValue: "\(household) · \(count)",
            comment: "Chip on the page of products and foods: what is shared in the household, by its name, with how many")
    }
    /// "Just you · count"
    static func justYou(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.page.chip.justYou", defaultValue: "Just you · \(count)",
            comment: "Chip on the page of products and foods: the person's own that nobody else sees, with how many")
    }
    /// "Products"
    static let products = LocalizedStringResource(
        "household.foods.page.products", defaultValue: "Products",
        comment: "Sign over the scanned products on the page of products and foods")
    /// "Made by hand"
    static let madeByHand = LocalizedStringResource(
        "household.foods.page.byHand", defaultValue: "Made by hand",
        comment: "Sign over the foods made by hand: several")
    /// "Made by hand", of one food.
    static let madeByHandOne = LocalizedStringResource(
        "household.foods.page.byHand.one", defaultValue: "Made by hand",
        comment: "Title and a line of the page of ONE food made by hand (Spanish: singular)")
    /// "Nothing here yet. Scan a product, or add a food by hand."
    static let empty = LocalizedStringResource(
        "household.foods.page.empty", defaultValue: "Nothing here yet. Scan a product, or add a food by hand.",
        comment: "The page of products and foods, or one of its chips, with nothing in it")
    /// "No products or foods match “query”."
    static func noMatch(_ query: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.page.noMatch", defaultValue: "No products or foods match “\(query)”.",
            comment: "The page of products and foods: the search found nothing. NEW, not on the approved drawings")
    }
    /// "What's already here still scans and logs. Nothing new comes or goes."
    static let pausedLine = LocalizedStringResource(
        "household.foods.page.paused.line", defaultValue: "What's already here still scans and logs. Nothing new comes or goes.",
        comment: "Products and foods, under 'Maple Street is paused'")

    // MARK: - Whose
    /// "Added by name"
    static func addedBy(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.tag.addedBy", defaultValue: "Added by \(name)",
            comment: "Tag on a product or food in a household: who shared it. Masculine in Spanish (producto, alimento)")
    }
    /// "added by name"
    static func spokenBy(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.tag.spoken.by", defaultValue: "added by \(name)",
            comment: "VoiceOver, after a product's name: who shared it")
    }
    /// "added by you"
    static let spokenByYou = LocalizedStringResource(
        "household.foods.tag.spoken.you", defaultValue: "added by you",
        comment: "VoiceOver, after a product's name: the person shared it themself")

    // MARK: - One product or food
    /// "Open product"
    static let openProduct = LocalizedStringResource(
        "household.foods.page.open", defaultValue: "Open product",
        comment: "Button on the card of a saved product: opens its page")
    /// "Anyone here can log it. Only you can change it."
    static let shareOn = LocalizedStringResource(
        "household.foods.share.on", defaultValue: "Anyone here can log it. Only you can change it.",
        comment: "Under the switch 'Share with Maple Street' of a product or food, when it is on")
    /// "Only you can see it."
    static let shareOff = LocalizedStringResource(
        "household.foods.share.off", defaultValue: "Only you can see it.",
        comment: "Under the switch 'Share with Maple Street' of a product or food, when it is off")
    /// "Only name can change this."
    static func onlyCanChange(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.page.onlyThey", defaultValue: "Only \(name) can change this.",
            comment: "Page of somebody else's product or food")
    }
    /// "Only the person who shared it can change this."
    static let onlyTheSharer = LocalizedStringResource(
        "household.foods.page.onlySharer", defaultValue: "Only the person who shared it can change this.",
        comment: "Page of somebody else's product or food, when their name is not known. NEW, not on the approved drawings")
    /// "Nobody can change this now. You can make your own version."
    static let nobodyCanChange = LocalizedStringResource(
        "household.foods.page.nobody", defaultValue: "Nobody can change this now. You can make your own version.",
        comment: "Page of a product or food whose person has left the household")
    /// "The label looks different"
    static let labelDifferent = LocalizedStringResource(
        "household.foods.page.labelDifferent", defaultValue: "The label looks different",
        comment: "Button on somebody else's product: makes the person's own version of it")
    /// "Delete this food"
    static let deleteFood = LocalizedStringResource(
        "household.foods.page.delete", defaultValue: "Delete this food",
        comment: "Last line of the page of one's own product or food")
    /// "Report this food"
    static let report = LocalizedStringResource(
        "household.foods.page.report", defaultValue: "Report this food",
        comment: "Last line of the page of somebody else's product or food")
    /// "Report this food?"
    static let reportTitle = LocalizedStringResource(
        "household.foods.report.title", defaultValue: "Report this food?",
        comment: "Title of the question before reporting the person who shared a product or food")
    /// "A newer Fernlet saved this. You can still log it."
    static let updateToChangeLine = LocalizedStringResource(
        "household.foods.newer.change.line", defaultValue: "A newer Fernlet saved this. You can still log it.",
        comment: "Under 'Update Fernlet to change this', for a product or food")
    /// "You have the new one. household still has the one from before."
    static func changedElsewhereLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.own.line", defaultValue: "You have the new one. \(household) still has the one from before.",
            comment: "Under 'You changed this on another device', for a product or food")
    }

    // MARK: - Why it waits, where the recipes' line would be feminine in Spanish or speak of the book
    /// "Waits: iCloud has no room for it right now."
    static let waitsNoRoom = LocalizedStringResource(
        "household.foods.share.waits.noRoom", defaultValue: "Waits: iCloud has no room for it right now.",
        comment: "Under the share switch of a product or food: the shared iCloud is full")
    /// "The others see it until this device is online."
    static func outUntilOnline(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.share.out.online", defaultValue: "The others see it until this \(device) is online.",
            comment: "Under the share switch, off, of a product the others still have: offline")
    }
    /// "The others see it until you sign in to iCloud."
    static let outUntilSignIn = LocalizedStringResource(
        "household.foods.share.out.signIn", defaultValue: "The others see it until you sign in to iCloud.",
        comment: "Under the share switch, off, of a product the others still have: no iCloud")
    /// "The others see it until household isn't paused."
    static func outWhilePaused(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.share.out.paused", defaultValue: "The others see it until \(household) isn't paused.",
            comment: "Under the share switch, off, of a product the others still have: the household is paused")
    }
    /// "The others can still see it for now."
    static let outLater = LocalizedStringResource(
        "household.foods.share.out.later", defaultValue: "The others can still see it for now.",
        comment: "Under the share switch, off, of a product the others still have: it goes as soon as it can")
    /// "Too big to share, so it's only in your foods."
    static let tooLarge = LocalizedStringResource(
        "household.foods.share.tooLarge", defaultValue: "Too big to share, so it's only in your foods.",
        comment: "Under the share switch of a product or food that a household can't hold. NEW: the recipes' line says 'in your book'")
    /// "Too big to share now. The others still have the one from before."
    static let tooLargeNow = LocalizedStringResource(
        "household.foods.share.tooLarge.now", defaultValue: "Too big to share now. The others still have the one from before.",
        comment: "Under the share switch of a shared product or food that grew too large")

    // MARK: - The amount sheet
    /// "Only you see how much you had."
    static let onlyYouSeeHowMuch = LocalizedStringResource(
        "household.foods.amount.onlyYou", defaultValue: "Only you see how much you had.",
        comment: "Amount sheet, for a product somebody else in the household saved")
    /// "name saved this one too"
    static func savedThisToo(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.foods.amount.savedToo", defaultValue: "\(name) saved this one too",
            comment: "Row on the amount sheet: somebody else in the household saved the same barcode with other numbers. Switches to theirs")
    }
    /// "You saved this one too"
    static let youSavedThisToo = LocalizedStringResource(
        "household.foods.amount.savedToo.you", defaultValue: "You saved this one too",
        comment: "Row on the amount sheet, after switching to somebody else's: switches back to the person's own. NEW, not on the approved drawings")
}
