//
//  FernletMessagesCopy.swift
//  FernletMessagesExtension
//
//  The Messages extension's copy vault (documentation/test/review pass 2026-08-27, Track 3).
//
//  WHY THIS EXISTS. `FernletMessagesViewController` is the only UIKit view controller Fernlet
//  ships, and until this file every sentence in it was a bare English literal: 57 of them, from
//  the composer title down to the four "couldn't prepare this … for review" failures. None was in
//  any catalog, because the target owned no `Localizable.xcstrings` and had no line in
//  `Scripts/sync-string-catalogs.sh` — so even writing `String(localized:)` at those call sites
//  would have harvested nothing. The strings rendered English, correctly, in every language.
//
//  Nothing caught it. The localization wall's rules A and E read `FernletKit/Sources` only; rule F
//  is a TYPE check over `var`/`func` DECLARATIONS, and UIKit sets its copy by property ASSIGNMENT
//  (`label.text = "…"`), which declares nothing; rule G reads only `LocalizedError` members. Rules
//  H1 and H2 in `LocalizationBoundaryTests` were added with this file and close both halves — H1
//  the assignment shape anywhere, H2 every literal in this target.
//
//  WHY A VAULT rather than 57 inline calls, which is the house default (`FernletLockView` carries
//  68). Two reasons specific to this target:
//    * Power of 10 R4 caps a body at 60 code lines. `String(localized:defaultValue:comment:)` is
//      three or four lines per string, and the composer's render path already branches four ways;
//      inlining would have pushed several bodies over on copy alone.
//    * A UIKit controller reaches its copy from four shapes — property assignment, a
//      `UIButton.Configuration` title, a function argument, and a `MSMessageTemplateLayout`
//      caption. Collected here, the target's whole display surface is one auditable list; spread
//      over those four shapes it is exactly what went unnoticed for a round.
//  `FernletUICopy` and `FernletLockCopy` are the precedent.
//
//  NO `bundle:` ARGUMENT, deliberately. This is app-extension source, not package source: an
//  appex's `Bundle.main` IS its own bundle, so the default lookup already resolves against this
//  target's catalog. `bundle: .module` here would not compile, and `bundle: .main` would be a
//  no-op that reads like a decision.
//
//  Members are COMPUTED, never stored, so the lookup happens at use time under the user's current
//  locale — a stored `static let` would freeze whatever language the extension process launched
//  in, and a Messages extension outlives many foregroundings.
//
//  COUNTS carry plural rules. The cards' `servingCount`, `ingredientCount`, `stepCount`, `workoutCount`
//  and `exerciseCount`, all in `FernletMessagesCardCopy`, are hand-authored in the catalog with
//  `one`/`other` variations; `LocalizationBoundaryTests.countBearingKeysCarryPluralVariations()`
//  pins them, because `xcstringstool sync` preserves a plural block but will never invent one.
//
//  THE CARD'S OWN COPY LIVES NEXT DOOR (2026-09-30). What a sent recipe card carries — its captions,
//  wordmark, summary line and counts — moved to `FernletMessagesCardCopy`, keys unchanged, because
//  the card builder (`FernletMessagesCard`) is now compiled into the app too, for the recipe Share
//  screen's "Send in Messages". The workout card's copy followed on 2026-12-12, when Move's share
//  sheet started sending one. This vault stays extension-only.
//

import Foundation

/// Every sentence the Messages extension shows a person, keyed and catalogued.
///
/// Separators (`" · "`) are NOT here and must not be: they carry no letters, so they are format
/// punctuation rather than copy, and rule H2 ignores them by construction.
enum FernletMessagesCopy {

    // MARK: - Chrome

    /// The name beside the pixel fern at the top of the panel (World Review Batch 4, `b4-msg-opening`),
    /// replacing the "⌁  FERNLET" wordmark.
    static var brandName: String {
        String(localized: "messages.brand.name", defaultValue: "Fernlet",
               comment: "The app's name beside its pixel fern mark at the top of the Messages panel, above the title. 'Fernlet' is the product name and must NOT be translated. Translate only if the product ships under a different name in this language.")
    }

    static var modeRecipes: String {
        String(localized: "messages.mode.recipes", defaultValue: "Recipes",
               comment: "First segment of the two-way picker choosing what kind of Fernlet item to share. Plural noun, as a category name.")
    }

    static var modeWorkouts: String {
        String(localized: "messages.mode.workouts", defaultValue: "Workouts",
               comment: "Second segment of the two-way picker choosing what kind of Fernlet item to share. Plural noun, as a category name.")
    }

    static var searchRecipesPlaceholder: String {
        String(localized: "messages.search.recipesPlaceholder", defaultValue: "Search recipes",
               comment: "Placeholder in the search field while the recipe segment is selected.")
    }

    static var searchWorkoutsPlaceholder: String {
        String(localized: "messages.search.workoutsPlaceholder", defaultValue: "Search workout plans",
               comment: "Placeholder in the search field while the workout segment is selected. 'Workout plans' is the multi-session plan, not a single session.")
    }

    // MARK: - Actions

    static var browseLibrary: String {
        String(localized: "messages.action.browseLibrary", defaultValue: "Browse your library",
               comment: "Button expanding the compact composer, shown before the catalog has loaded and so before the kind of item is known. The two kind-specific forms are messages.action.browseRecipes and messages.action.browseWorkouts.")
    }

    static var browseRecipes: String {
        String(localized: "messages.action.browseRecipes", defaultValue: "Browse your recipes",
               comment: "Button expanding the compact composer to the full recipe list. A whole sentence rather than 'Browse your %@' on purpose: the noun cannot be spliced into a possessive in every language.")
    }

    static var browseWorkouts: String {
        String(localized: "messages.action.browseWorkouts", defaultValue: "Browse your workouts",
               comment: "Button expanding the compact composer to the full workout list. Sibling of messages.action.browseRecipes — see that comment for why the noun is not interpolated.")
    }

    /// The framed Share button's word; its pixel share icon replaces the old label's ↗ arrow.
    static var shareItem: String {
        String(localized: "messages.action.shareItem", defaultValue: "Share",
               comment: "Button inserting the selected recipe or workout into the Messages conversation's draft (it does not send it). Drawn beside a share icon, top right of the panel, so keep it to one short word.")
    }

    static var reviewInFernlet: String {
        String(localized: "messages.action.review", defaultValue: "Review in Fernlet",
               comment: "Button on a RECEIVED item. It opens the Fernlet app to look the item over before saving — it does not save anything by itself, and must not be translated as 'Save' or 'Import'.")
    }

    // MARK: - VoiceOver hints

    static var browseHint: String {
        String(localized: "messages.hint.browse", defaultValue: "Shows the full bounded Fernlet Messages catalog.",
               comment: "VoiceOver hint on the browse button. 'Bounded' is meaningful: the extension can only ever see a capped catalog the app prepared, never the whole library.")
    }

    static var insertHint: String {
        String(localized: "messages.hint.insert", defaultValue: "Adds the selected Fernlet item to this Messages conversation.",
               comment: "VoiceOver hint on the share button. It adds the item to the conversation's draft; it does not send the message.")
    }

    static var reviewHint: String {
        String(localized: "messages.hint.review", defaultValue: "Opens Fernlet to review this item before saving it.",
               comment: "VoiceOver hint on the review button. 'Before saving' is the point — nothing is saved until the person confirms inside the Fernlet app.")
    }

    // MARK: - Composer titles

    static var shareRecipeTitle: String {
        String(localized: "messages.title.shareRecipe", defaultValue: "Share a recipe",
               comment: "Composer heading while the recipe segment is selected and the catalog has loaded.")
    }

    static var shareWorkoutTitle: String {
        String(localized: "messages.title.shareWorkout", defaultValue: "Share a workout",
               comment: "Composer heading while the workout segment is selected and the catalog has loaded.")
    }

    static var shareFernletRecipeTitle: String {
        String(localized: "messages.title.shareFernletRecipe", defaultValue: "Share a Fernlet recipe",
               comment: "Composer heading shown when NO catalog could be read, so the app name is spelled out to explain which app is asking. 'Fernlet' is the product name and must not be translated.")
    }

    static var shareFernletWorkoutTitle: String {
        String(localized: "messages.title.shareFernletWorkout", defaultValue: "Share a Fernlet workout",
               comment: "Workout counterpart of messages.title.shareFernletRecipe, shown when no catalog could be read.")
    }

    // MARK: - Catalog availability

    static var sharedStorageUnavailable: String {
        String(localized: "messages.status.sharedStorageUnavailable", defaultValue: "Fernlet shared storage isn't available.",
               comment: "Shown when the App Group container cannot be resolved at all, so the extension has nowhere to read the catalog from. A device/configuration fault, not something the person did.")
    }

    static var catalogUnreadable: String {
        String(localized: "messages.status.catalogUnreadable", defaultValue: "Fernlet couldn't read your Messages catalog. Open Fernlet and try again.",
               comment: "Shown when the App Group container exists but the catalog file is missing or corrupt. Opening the app rewrites it, which is why the second sentence is the remedy.")
    }

    static var emptyCatalog: String {
        String(localized: "messages.status.emptyCatalog", defaultValue: "Open Fernlet to prepare items for Messages.",
               comment: "Shown when the catalog read fine but holds nothing yet. The app publishes the catalog; the extension never builds one.")
    }

    // MARK: - Catalog cards

    static var selected: String {
        String(localized: "messages.card.selected", defaultValue: "Selected",
               comment: "VoiceOver value spoken for the currently chosen catalog card. Spoken after the card's name, as a state — not a button label.")
    }

    static func recipeSubtitleWithNote(summary: String) -> String {
        String(localized: "messages.recipe.subtitleWithNote", defaultValue: "\(summary) · Note included",
               comment: "Recipe card subtitle when the sender's own note travels with the recipe. %@ is the servings/ingredients/steps summary.")
    }

    static func recipePreviewWithoutNote(summary: String) -> String {
        String(localized: "messages.recipe.previewNoNote", defaultValue: "\(summary) · No recipe note",
               comment: "Preview line for a selected recipe the sender chose NOT to attach a note to. %@ is the servings/ingredients/steps summary.")
    }

    static func recipeNotePreview(note: String) -> String {
        String(localized: "messages.recipe.notePreview", defaultValue: "Note: \(note)",
               comment: "Preview line quoting the sender's recipe note. %@ is the note itself, truncated to 120 characters by the caller.")
    }

    static func recipePartsPreview(parts: String, detail: String) -> String {
        String(localized: "messages.recipe.partsPreview", defaultValue: "Parts: \(parts)\n\(detail)",
               comment: "Two-line preview for a recipe made in parts — a salad and its homemade dressing, say. The first %@ is the part names the sender chose, joined by ' · ' and shown verbatim; 'Parts' is the word Fernlet's recipe editor uses for them. The second %@, on its own line, is the recipe's note or its servings/ingredients/steps summary — keep the line break. Deliberately a list, not a count, so no plural form is needed.")
    }

    // MARK: - The workout list

    /// The heading over the finished workouts of the last two weeks.
    static var sectionFinished: String {
        String(localized: "messages.workouts.finished", defaultValue: "Finished",
               comment: "Heading over the list of workouts the person finished in the last two weeks. Plural: it describes workouts.")
    }

    /// The heading over the planned workouts.
    static var sectionPlanned: String {
        String(localized: "messages.workouts.planned", defaultValue: "Planned",
               comment: "Heading over the list of workouts the person has planned. Plural: it describes workouts.")
    }

    /// What a picked finished workout leaves behind.
    static var finishedGoesWithout: String {
        String(localized: "messages.workouts.finishedGoesWithout",
               defaultValue: "Goes without weights or notes. To include your weights, share it from Move.",
               comment: "Shown when a finished workout is picked in the list. 'Move' is Fernlet's Move tab, with the name it has in this language.")
    }

    /// The same for a finished workout with lines Fernlet doesn't know, which stay out of this list.
    static var finishedLeavesLinesOut: String {
        String(localized: "messages.workouts.finishedLeavesLinesOut",
               defaultValue: "Goes without weights, notes or the lines Fernlet doesn't recognize. To choose what goes, share it from Move.",
               comment: "Shown when a finished workout is picked in the list and some of its lines are left out, because they are in the person's own words. 'Move' is Fernlet's Move tab, with the name it has in this language.")
    }

    /// What a picked planned workout without notes leaves behind. One with notes says "Notes included" instead.
    static var plannedGoesWithout: String {
        String(localized: "messages.workouts.plannedGoesWithout", defaultValue: "Goes without weights.",
               comment: "Shown when a planned workout with no notes is picked in the list: any weight written in it is not sent.")
    }

    // MARK: - Inserting

    static var chooseRecipe: String {
        String(localized: "messages.status.chooseRecipe", defaultValue: "Choose a recipe to share.",
               comment: "Shown when the share button is pressed with no recipe card selected.")
    }

    static var chooseWorkout: String {
        String(localized: "messages.status.chooseWorkout", defaultValue: "Choose a workout plan to share.",
               comment: "Shown when the share button is pressed with no workout card selected.")
    }

    static var recipeInserted: String {
        String(localized: "messages.status.recipeInserted", defaultValue: "Recipe inserted.",
               comment: "Confirms the recipe card is now in the conversation's draft. It has NOT been sent — the person still presses Messages' own send button.")
    }

    static var workoutInserted: String {
        String(localized: "messages.status.workoutInserted", defaultValue: "Workout plan inserted.",
               comment: "Confirms the workout card is now in the conversation's draft. Not sent yet — see messages.status.recipeInserted.")
    }

    /// The status after a recipe too long for a card went into the draft as a `.fernletrecipe` file
    /// (owner's wording, 2026-11-30). Not sent yet, as with a card.
    static var recipeAttachedAsFile: String {
        String(localized: "messages.status.recipeAttachedAsFile", defaultValue: "Too long for a card, so it's attached as a Fernlet recipe file.",
               comment: "Shown when the recipe was too long for a Messages card and went into the conversation's draft as a file instead. It has NOT been sent — the person still presses Messages' own send button. 'Fernlet recipe file' is the kind of file the friend opens in Fernlet.")
    }

    /// The workout twin of ``recipeAttachedAsFile``, a `.fernletplan` file.
    static var workoutAttachedAsFile: String {
        String(localized: "messages.status.workoutAttachedAsFile", defaultValue: "Too long for a card, so it's attached as a Fernlet workout file.",
               comment: "Shown when the planned workout was too long for a Messages card and went into the conversation's draft as a file instead. Not sent yet — see messages.status.recipeAttachedAsFile.")
    }

    static var insertFailed: String {
        String(localized: "messages.status.insertFailed", defaultValue: "Fernlet couldn't insert this item.",
               comment: "Shown when the card could not be prepared for a reason other than its size, or Messages itself refused it. Nothing was added to the conversation.")
    }

    // MARK: - Received items

    static var receivedRecipe: String {
        String(localized: "messages.received.recipe", defaultValue: "Fernlet recipe",
               comment: "Status line under the title of a received recipe that carries no note.")
    }

    static var receivedRecipeWithNote: String {
        String(localized: "messages.received.recipeWithNote", defaultValue: "Fernlet recipe · note included",
               comment: "Status line under the title of a received recipe that carries the sender's note.")
    }

    static var receivedWorkoutPlan: String {
        String(localized: "messages.received.workoutPlan", defaultValue: "Fernlet workout plan",
               comment: "Status line under the title of a received workout plan whose sender set no display name.")
    }

    static func receivedWorkoutPlan(from sender: String) -> String {
        String(localized: "messages.received.workoutPlanFrom", defaultValue: "Fernlet workout plan · \(sender)",
               comment: "Status line under the title of a received workout plan. %@ is the sender's chosen display name, which they typed and which is shown verbatim.")
    }

    static func scheduled(dayKey: String) -> String {
        String(localized: "messages.received.scheduled", defaultValue: "Scheduled \(dayKey)",
               comment: "Says which day a received workout plan is proposed to start on. %@ is a calendar day key (ISO yyyy-MM-dd), not a sentence.")
    }

    static var chooseDateInFernlet: String {
        String(localized: "messages.received.chooseDate", defaultValue: "Choose a date in Fernlet",
               comment: "Shown instead of a start day when the sender proposed none, so the recipient picks one in the app.")
    }

    static var invalidTitle: String {
        String(localized: "messages.invalid.title", defaultValue: "This Fernlet item can't be opened",
               comment: "Heading shown for a received card whose payload failed to decode — a corrupted, truncated, or foreign message. Deliberately not alarming: it is almost always a version mismatch.")
    }

    static var invalidStatus: String {
        String(localized: "messages.invalid.status", defaultValue: "The message data is unsupported or invalid.",
               comment: "Status line under messages.invalid.title, naming the two causes: a format this build does not understand, or damaged bytes.")
    }

    static var invalidPreview: String {
        String(localized: "messages.invalid.preview", defaultValue: "No item was saved or imported.",
               comment: "Reassurance under messages.invalid.status. The extension never writes anything on the failure path, and this says so.")
    }

    // MARK: - Handing off to the app

    static var prepareItemFailed: String {
        String(localized: "messages.error.prepareItem", defaultValue: "Fernlet couldn't prepare this item for review.",
               comment: "Shown when the review button is pressed but neither a recipe nor a workout is held — the kind is unknown, hence the generic 'item'.")
    }

    static var prepareRecipeFailed: String {
        String(localized: "messages.error.prepareRecipe", defaultValue: "Fernlet couldn't prepare this recipe for review.",
               comment: "Shown when the received recipe could not be written to the hand-off inbox the app reads. Nothing was saved.")
    }

    static var openRecipeFailed: String {
        String(localized: "messages.error.openRecipe", defaultValue: "Fernlet couldn't open this recipe for review.",
               comment: "Shown when the recipe reached the hand-off inbox but the Fernlet app would not open. Distinct from messages.error.prepareRecipe: here the item IS waiting, and opening the app by hand will find it.")
    }

    static var prepareWorkoutFailed: String {
        String(localized: "messages.error.prepareWorkout", defaultValue: "Fernlet couldn't prepare this workout plan for review.",
               comment: "Workout counterpart of messages.error.prepareRecipe. Nothing was saved.")
    }

    static var openWorkoutFailed: String {
        String(localized: "messages.error.openWorkout", defaultValue: "Fernlet couldn't open this workout plan for review.",
               comment: "Workout counterpart of messages.error.openRecipe — the plan IS waiting in the hand-off inbox.")
    }

    static var openingFernlet: String {
        String(localized: "messages.status.openingFernlet", defaultValue: "Opening Fernlet for review…",
               comment: "Shown while the Fernlet app is being brought to the front. Keep the trailing ellipsis if this language uses one.")
    }

    static var openFernletToReview: String {
        String(localized: "messages.status.openFernletToReview", defaultValue: "Open Fernlet to review this item.",
               comment: "Shown when the system declined to open the Fernlet app, so the person must open it themselves. The item is already waiting in the hand-off inbox.")
    }
}
