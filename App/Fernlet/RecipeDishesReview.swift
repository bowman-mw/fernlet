// RecipeDishesReview.swift
// Fernlet
//
// Several recipes in one share (owner picks 2026-12-02): the DECISIONS of the list of recipes, with
// no SwiftUI. A share whose pictures hold two to five separate recipes
// (``SharedRecipeReading/dishes(_:)``) opens a list of them; the person ticks the ones to keep, and
// Continue checks each ticked recipe in turn with its own existing check (the parts flow,
// `RecipePartsReviewFlow`, or the recipe editor alone for a recipe in one part with no picture to
// offer). ``RecipeDishesReviewModel`` holds everything that flow decides:
//
// - whether the list is shown at once, or one question comes first ("one dish, or separate
//   recipes?") because the pictures themselves did not say (owner pick 4);
// - what each row of the list shows (``RecipeDishesReviewModel/rows``): the recipe's name, servings
//   and counts, its thumbnail, whether it is ticked and whether it is saved;
// - which recipe Continue checks next (the list's order, passing over the unticked and the saved),
//   what that check opens with (``RecipeDishCheck``: its parts, the photo already chosen for it, and
//   "Recipe 2 of 3"), and what its end means: saved, on to the next ticked recipe, and the review is
//   over after the last; cancelled or stopped partway, back to the list with that recipe unsaved;
// - what stopping a recipe partway means ("Keep what's saved" after some of its own recipes were
//   saved): its row says "Partly saved" and is locked, so it is never checked a second time, which
//   would save those recipes again; it no longer counts among the ticked recipes;
// - when "These are parts of one dish" is still offered: until anything is saved;
// - what a review opened again starts from (owner pick 2026-12-03): a share whose review was stopped
//   partway is kept, and the recipes its note says were saved before
//   (`AppServices/SharedRecipeReviewNote`) are marked saved or partly saved from the start, exactly
//   as if saved in this review: their rows are locked, Continue passes them over, the opening
//   question is skipped and "These are parts of one dish" is no longer offered. A noted recipe marks
//   the recipe at the same place with the same name (trimmed, case ignored), else the one recipe of
//   the list with that name; anything else marks nothing, so a different reading of the share never
//   locks the wrong row. A list whose every row is locked still shows, and Cancel ends it.
//
// What is saved stays saved (owner pick 2): nothing here removes a recipe, and a saved recipe's tick
// is locked. The screens are in `RecipeDishesReviewScreen.swift`. Nothing here saves a recipe: the
// editor does, on the person's tap.

import Foundation
import AIProviders
import AppServices

/// One opening of a recipe's own check from the list of recipes: which recipe, what its check opens
/// with, and where it stands among the ticked recipes. Built once per opening.
struct RecipeDishCheck: Identifiable {
    /// Fresh for every opening, so checking a recipe again after a cancel starts its check afresh.
    let id = UUID()
    /// The recipe being checked (``SharedRecipeDish/id``).
    let dishID: SharedRecipeDish.ID
    /// What the recipe's check opens with: its parts, every shared picture, and the share's source.
    let parts: SharedRecipePartsSeed
    /// The picture the check opens with already chosen as the recipe's photo (owner pick 3), an index
    /// into the shared pictures; nil when none was proposed. The person may clear or change it.
    let initialPhoto: Int?
    /// Where the recipe stands among the ticked ones, counted from 1. A recipe stopped partway is
    /// not counted.
    let position: Int
    /// How many recipes are ticked, without any stopped partway.
    let count: Int
    /// Whether nothing of the share is saved as this check opens. False once an earlier recipe is
    /// saved, wholly or partly: the recipe's parts screen then does not say "Nothing is saved yet."
    let nothingSavedYet: Bool

    /// Whether the check says "Recipe 2 of 3": only when more than one recipe is ticked.
    var showsPosition: Bool { count > 1 }

    /// Whether the check is the recipe editor alone: the recipe is one part and no picture can be
    /// offered as its photo, so the parts screen would have nothing to ask. The same rule by which a
    /// share's pictures read as one recipe open the editor
    /// (``SharedRecipeReader/readAsOneDish(lines:pictures:source:note:progress:)``).
    var opensEditorDirectly: Bool {
        parts.reading.parts.count == 1
            && !parts.reading.textlessPictures.contains { parts.pictures.indices.contains($0) }
    }
}

/// The list of recipes' state and decisions. See the file header.
///
/// A value the list's view keeps in its state. A tick changes only on the list, and a saved recipe's
/// never changes, so what Continue walks is what the person saw.
struct RecipeDishesReviewModel {
    /// Where the review of the recipes is.
    enum Stage: Equatable {
        /// The one question before the list: "one dish, or separate recipes?"
        case asking
        /// The list of recipes.
        case list
        /// This recipe's own check is (or is about to be) open.
        case checking(SharedRecipeDish.ID)
        /// The person said the pictures are one dish: they are being read again as one, and the
        /// share review takes over with that reading.
        case readingAsOneDish
        /// The review of the recipes is over.
        case finished(Finish)
    }

    /// How the review of the recipes ended. Either way, every recipe saved on the way stays saved.
    enum Finish: Equatable {
        /// Cancelled from the question or the list.
        case cancelled
        /// The last ticked recipe left to check was saved.
        case saved
        /// The last recipe checked was stopped partway, and every recipe on the list is by then
        /// saved or partly saved: the list would have nothing left to tick or check.
        case keptPartway
    }

    /// One recipe, as the list shows it.
    struct Row: Identifiable, Equatable {
        /// The recipe's id (``SharedRecipeDish/id``).
        let id: SharedRecipeDish.ID
        /// Its place in the list, counted from 1: the stand-in name of a recipe with none ("Recipe 2").
        let number: Int
        /// The recipe's name as read, trimmed; empty when none was found.
        let name: String
        /// How many it serves; 1 when its pictures do not say.
        let servings: Int
        /// The ingredient lines of its parts that are not left out.
        let ingredientCount: Int
        /// The steps of those parts, and the steps given for the whole recipe.
        let stepCount: Int
        /// The picture drawn beside it (an index into the shared pictures): the photo proposed for
        /// it, else its first slide. Nil when it has neither.
        let thumbnail: Int?
        /// Whether it is ticked. A saved recipe stays ticked; one stopped partway is not.
        let isTicked: Bool
        /// Whether it is saved: the row says so, and its tick is locked.
        let isSaved: Bool
        /// Whether its check was stopped partway, keeping the recipes of its own saved by then (the
        /// dish itself is not among them): the row says "Partly saved", and it is locked like a
        /// saved one, because checking it again would save those recipes a second time.
        let isPartlySaved: Bool

        /// Whether the row is no control any more: its recipe is saved, wholly or partly.
        var isLocked: Bool { isSaved || isPartlySaved }

        /// Whether the row states its steps: a count of none is left out, so a recipe with no steps
        /// never reads "0 steps".
        var showsSteps: Bool { stepCount > 0 }
    }

    /// The recipes, in the post's order: at most `AIProviders/RecipeDishSplitter/maxDishes`.
    let dishes: [SharedRecipeDish]
    /// The shared pictures, in share order: what a row's thumbnail and a check's photo index into.
    let pictures: [Data]
    /// Where the share came from.
    let source: SharedRecipeSource
    /// How many more recipes the pictures hold past the ones listed; the list says so when above 0.
    let leftOutCount: Int
    /// Whether the recipes were read from text (a caption, shared text, one screenshot's words), so
    /// the copy says "this text" and no row has a picture.
    let isFromText: Bool
    /// Whether the recipes are a web page's own data (``SharedRecipeDishesSeed/isFromPage``).
    let isFromPage: Bool
    private(set) var stage: Stage
    /// The recipes the person unticked. Never holds a saved recipe.
    private(set) var unticked: Set<SharedRecipeDish.ID> = []
    /// The recipes saved so far.
    private(set) var saved: Set<SharedRecipeDish.ID> = []
    /// The recipes whose check was stopped partway with some of their own recipes kept. Never holds
    /// a saved recipe, and never checked again.
    private(set) var partlySaved: Set<SharedRecipeDish.ID> = []
    /// Whether an interrupted review of the same share already saved something from its list: a
    /// recipe, whether or not it marks a row of this reading, or some of a recipe's own recipes.
    let wasSavedBefore: Bool

    /// Opens on the list when the pictures themselves say the recipes are separate, and on the one
    /// question when they do not (owner pick 4).
    ///
    /// - Parameter seed: The recipes read from the share, with its pictures and where it came from.
    /// - Parameter note: What an interrupted review of the same share noted as saved; the default is
    ///   nothing, as for every review opened the first time and for text pasted inside the app. The
    ///   recipes it names are marked saved or partly saved from the start
    ///   (``marks(for:among:)``), and with anything of the list noted the review opens on the list,
    ///   never on the question: "One dish" would read as one dish what is partly saved as several.
    init(seed: SharedRecipeDishesSeed, savedBefore note: SharedRecipeReviewNote = SharedRecipeReviewNote()) {
        let listed = Array(seed.dishes.prefix(RecipeDishSplitter.maxDishes))
        let marks = Self.marks(for: note.savedDishes, among: listed)
        let before = !note.savedDishes.isEmpty || note.savedParts.contains { $0.dish != nil }
        dishes = listed
        pictures = seed.pictures
        source = seed.source
        leftOutCount = max(seed.leftOutCount, 0)
        isFromText = seed.isFromText
        isFromPage = seed.isFromPage
        wasSavedBefore = before
        stage = (seed.isSure || before) ? .list : .asking
        saved = marks.saved
        partlySaved = marks.partlySaved
    }

    /// The recipes of `dishes` that `noted` says were saved before, wholly or partly.
    ///
    /// A noted recipe marks the recipe at the same place whose name is the same (trimmed, case
    /// ignored; two recipes with no name at the same place are the same). When that place holds
    /// another name, or is not in the list, it marks the ONE recipe of the list with its name; a name
    /// that two recipes share, or no name at all, marks nothing. A recipe noted both ways is saved.
    static func marks(
        for noted: [SharedRecipeReviewNote.SavedDish], among dishes: [SharedRecipeDish]
    ) -> (saved: Set<SharedRecipeDish.ID>, partlySaved: Set<SharedRecipeDish.ID>) {
        var saved: Set<SharedRecipeDish.ID> = []
        var partlySaved: Set<SharedRecipeDish.ID> = []
        for entry in noted.prefix(SharedRecipeInbox.maxNotedRecipes) {
            let name = SharedRecipeResume.nameKey(entry.name)
            let named = dishes.filter { SharedRecipeResume.nameKey($0.name) == name }
            let onlyOneNamed = !name.isEmpty && named.count == 1 ? named.first : nil
            guard let dish = named.first(where: { $0.id == entry.id }) ?? onlyOneNamed else { continue }
            if entry.isPartly {
                partlySaved.insert(dish.id)
            } else {
                saved.insert(dish.id)
            }
        }
        return (saved, partlySaved.subtracting(saved))
    }

    // MARK: - What the list shows

    /// Whether the share's link is an Instagram or TikTok post, which words the list's title: "3
    /// recipes in this post", and "3 recipes in these pictures" for shared or picked pictures.
    var isFromPost: Bool {
        source.url.flatMap(RecipePostLink.init)?.isPostAddress == true
    }

    /// Every recipe in order, with its facts and its tick as they stand.
    var rows: [Row] {
        dishes.enumerated().map { index, dish in
            let reading = dish.parts.reading
            let kept = reading.parts.filter { !$0.isLeftOut }
            return Row(
                id: dish.id, number: index + 1,
                name: dish.name.trimmingCharacters(in: .whitespacesAndNewlines),
                servings: reading.servings,
                ingredientCount: kept.reduce(0) { $0 + $1.lines.count },
                stepCount: kept.reduce(0) { $0 + $1.steps.count } + reading.dishSteps.count,
                thumbnail: thumbnail(of: dish),
                isTicked: !unticked.contains(dish.id) && !partlySaved.contains(dish.id),
                isSaved: saved.contains(dish.id), isPartlySaved: partlySaved.contains(dish.id))
        }
    }

    /// The picture drawn beside `dish`: the photo proposed for it, else its first slide.
    private func thumbnail(of dish: SharedRecipeDish) -> Int? {
        let slides = dish.parts.reading.parts.flatMap(\.pictureIndexes)
        return ([dish.proposedPhoto].compactMap { $0 } + slides).first { pictures.indices.contains($0) }
    }

    /// How many recipes are saved so far, not counting any stopped partway.
    var savedCount: Int { saved.count }

    /// Whether anything of the share is saved: a recipe, or some of a recipe's own recipes, in this
    /// review or in one that was interrupted (``wasSavedBefore``).
    var isAnythingSaved: Bool { !saved.isEmpty || !partlySaved.isEmpty || wasSavedBefore }

    /// What the share's note says of the recipe `id` once it is saved, wholly or partly: its place,
    /// its name as read, and whether only some of its own recipes are saved. Nil while it is neither.
    func savedNote(for id: SharedRecipeDish.ID) -> SharedRecipeReviewNote.SavedDish? {
        guard let dish = dishes.first(where: { $0.id == id }),
              saved.contains(id) || partlySaved.contains(id) else { return nil }
        return SharedRecipeReviewNote.SavedDish(id: id, name: dish.name, isPartly: !saved.contains(id))
    }

    /// Whether "These are parts of one dish" (and the question's "One dish") is offered: on the
    /// question or the list, until anything is saved, a recipe stopped partway included. Reading the
    /// pictures again as one dish would make what is saved a second time.
    var offersOneDish: Bool {
        !isFromPage && !isAnythingSaved && (stage == .asking || stage == .list)
    }

    /// Whether Continue may check `dish`: it is ticked, not saved, and was not stopped partway.
    private func isDue(_ dish: SharedRecipeDish) -> Bool {
        !unticked.contains(dish.id) && !saved.contains(dish.id) && !partlySaved.contains(dish.id)
    }

    /// The next recipe Continue checks: the first in the list's order that is ticked, not saved and
    /// not stopped partway.
    var nextDishID: SharedRecipeDish.ID? {
        dishes.first(where: isDue)?.id
    }

    /// Whether Continue has a recipe to check: the list is showing and a ticked recipe is unsaved.
    var canContinue: Bool {
        stage == .list && nextDishID != nil
    }

    // MARK: - The question and the list

    /// "N separate recipes", the question's answer that leads to the list.
    mutating func answerSeparate() {
        guard stage == .asking else { return }
        stage = .list
    }

    /// "One dish" on the question, or "These are parts of one dish" on the list: the pictures are to
    /// be read again as ONE dish. False, and nothing changes, when that is not offered.
    @discardableResult
    mutating func requestOneDish() -> Bool {
        guard offersOneDish else { return false }
        stage = .readingAsOneDish
        return true
    }

    /// Ticks or unticks a recipe on the list. Ignored off the list, for a recipe the list does not
    /// hold, and for a recipe saved wholly or partly, whose row is locked.
    mutating func setTicked(_ isTicked: Bool, dish id: SharedRecipeDish.ID) {
        guard stage == .list, !saved.contains(id), !partlySaved.contains(id),
              dishes.contains(where: { $0.id == id }) else { return }
        if isTicked { unticked.remove(id) } else { unticked.insert(id) }
    }

    /// Cancel on the question or the list: the review is over, and what is saved stays saved.
    mutating func cancel() {
        guard stage == .asking || stage == .list else { return }
        stage = .finished(.cancelled)
    }

    // MARK: - One recipe at a time

    /// Continue: moves to the check of the first ticked recipe not yet saved. False when there is none.
    @discardableResult
    mutating func continueToChecks() -> Bool {
        guard canContinue, let next = nextDishID else { return false }
        stage = .checking(next)
        return true
    }

    /// The check to open now; nil unless one is due.
    ///
    /// Its source carries no page picture: a post's own picture belongs to at most one of its
    /// recipes, so no recipe takes it when the person picks no photo.
    var check: RecipeDishCheck? {
        guard case .checking(let id) = stage, let dish = dishes.first(where: { $0.id == id }) else { return nil }
        // "Recipe 2 of 3" counts the ticked recipes, saved ones included, and none stopped partway.
        let ticked = dishes.filter { !unticked.contains($0.id) && !partlySaved.contains($0.id) }
        guard let index = ticked.firstIndex(where: { $0.id == id }) else { return nil }
        var kept = dish.parts.source
        // A post's cover is no recipe's photo; a page's recipe has a picture of its own.
        if !isFromPage { kept?.imageURL = nil }
        let parts = SharedRecipePartsSeed(reading: dish.parts.reading, pictures: dish.parts.pictures, source: kept)
        let proposed = dish.proposedPhoto.flatMap { pictures.indices.contains($0) ? $0 : nil }
        return RecipeDishCheck(
            dishID: id, parts: parts, initialPhoto: proposed, position: index + 1, count: ticked.count,
            nothingSavedYet: !isAnythingSaved)
    }

    /// The recipe being checked was saved. Its row says so from now on, whatever closes its check.
    mutating func recordSaved() {
        guard case .checking(let id) = stage else { return }
        saved.insert(id)
        unticked.remove(id)
    }

    /// The recipe being checked was stopped partway, keeping the recipes of its own saved by then
    /// ("Keep what's saved"). Its row says "Partly saved" and is locked from now on: it is not
    /// checked again in this review, which would save those recipes a second time.
    mutating func recordPartlySaved() {
        guard case .checking(let id) = stage, !saved.contains(id) else { return }
        partlySaved.insert(id)
        unticked.remove(id)
    }

    /// The open check went away. Its recipe saved: on to the next ticked recipe, or the review is
    /// over after the last. Not saved (cancelled, or stopped partway through its own recipes): back
    /// to the list, with every recipe saved earlier untouched. One case ends the review from a
    /// recipe stopped partway: every recipe on the list is by then saved or partly saved, so the
    /// list would have nothing left to tick or check.
    mutating func checkClosed() {
        guard case .checking(let id) = stage else { return }
        guard saved.contains(id) else {
            let everyRowIsLocked = dishes.allSatisfy { saved.contains($0.id) || partlySaved.contains($0.id) }
            stage = partlySaved.contains(id) && everyRowIsLocked ? .finished(.keptPartway) : .list
            return
        }
        if let next = nextDishID {
            stage = .checking(next)
        } else {
            stage = .finished(.saved)
        }
    }

    /// A recipe's parts flow ended: `.saved` records the recipe and moves on; `.cancelled` returns
    /// to the list with it unsaved (owner pick 2); `.keptPartway` returns to the list with it marked
    /// partly saved and locked.
    mutating func checkFinished(_ finish: RecipePartsReviewModel.Finish) {
        switch finish {
        case .saved: recordSaved()
        case .keptPartway: recordPartlySaved()
        case .cancelled: break
        }
        checkClosed()
    }
}
