// RecipePartsReview.swift
// Fernlet
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 3b): the DECISIONS of the
// parts flow, with no SwiftUI. A recipe read as parts (several pictures, or text with part headings)
// opens the parts screen; Continue then opens the recipe editor once per planned recipe, sub-recipes
// first and the dish last (owner pick 4A). ``RecipePartsReviewModel`` holds everything that flow
// decides:
//
// - what the parts screen shows for each part (``RecipePartsReviewModel/partRows``), read from the
//   plan as it stands, so a switch or a link never claims something the save would not do;
// - which editor is presented next, and what closing one means: saved, on to the next; cancelled with
//   nothing saved, back to the parts screen (the editor's own "Discard your changes?" came first);
//   cancelled after a save, the person is asked ONE question, "Stop here?": keep what is saved,
//   remove it, or go back to the recipe. That question is asked over the editor, which stays open
//   with what was typed in it, so "Back to the recipe" loses nothing;
// - which picture, if any, becomes the dish's photo (owner pick 6A): the one the person picked from
//   the pictures with no recipe text, else a shared page's own picture, which never replaces a pick;
// - what a review opened again passes over (owner pick 2026-12-03): a share whose review was stopped
//   partway is kept, and its note (`AppServices/SharedRecipeReviewNote`) lists the recipes saved from
//   this dish by then. On Continue each planned recipe that such an entry names, by the plan's id AND
//   by its name as the share was read (trimmed, case ignored), and whose saved recipe is still in the
//   recipe book, counts as saved already: no editor opens on it, the rows that use it are bound to it
//   as to a recipe saved a moment ago, and "Stop here?" counts it. The parts screen's edits change the
//   plan; whatever no entry names is offered as usual. With every planned recipe saved before, the
//   flow ends as saved without opening an editor. "Remove what's saved" takes those recipes out of
//   the book and out of the note.
//
// The screens are in `RecipePartsReviewScreen.swift`; the seeds under the editors and the removal of
// saved recipes are in `FernletStore+RecipeParts.swift`. Nothing here saves a recipe: the editor does,
// on the person's tap.

import Foundation
import AIProviders
import AppServices
import FernletDomainModel
import FernletFoundation

/// One opening of the recipe editor in the parts flow: the planned recipe, where it stands in the
/// sequence, and the seed the editor opens with. Built once per opening, because building a seed
/// prepares the saved sub-recipes its rows are bound to.
struct RecipePartsEditorStep: Identifiable {
    /// Fresh for every opening, so going back to a recipe presents its editor again.
    let id = UUID()
    /// The recipe this editor is for.
    let planned: PlannedRecipe
    /// Where it stands, counted from 1.
    let position: Int
    /// How many recipes the plan makes.
    let count: Int
    /// What the editor opens with.
    let seed: PastedRecipeSeed
    /// Whether a recipe of the plan is already saved. The editor's Cancel then asks the flow's one
    /// question ("Stop here?") in place of its own "Discard your changes?"
    /// (``RecipePartsReviewModel/editorCancelRequested()``).
    let asksBeforeStopping: Bool

    /// Whether the editor says "Recipe 2 of 3": not for a plan that is the dish alone.
    var showsPosition: Bool { count > 1 }
}

/// The parts flow's state and decisions. See the file header.
///
/// A value the flow's view keeps in its state. Every edit of the reading goes through this type and
/// is ignored once an editor has opened, so the plan being saved never changes under its editors.
struct RecipePartsReviewModel {
    /// Where the flow is.
    enum Stage: Equatable {
        /// The parts screen, nothing saved.
        case parts
        /// The editor for this planned recipe is (or is about to be) open.
        case editing(PlannedRecipe.ID)
        /// An editor was cancelled after at least one recipe was saved: the person is being asked.
        /// The editor is still open under the question, unless something else closed it.
        case askingAboutSaved
        /// The flow is over.
        case finished(Finish)
    }

    /// How the flow ended.
    enum Finish: Equatable {
        /// Cancelled from the parts screen: nothing was saved.
        case cancelled
        /// Stopped partway, keeping the recipes saved so far (the dish is not among them).
        case keptPartway
        /// Every planned recipe was saved; the dish's name as saved.
        case saved(dishName: String)
    }

    /// The picture the dish keeps as its photo once it is saved.
    enum DishPhoto: Equatable {
        /// The picture the person picked on the parts screen, out of pictures of their own (no link came with them).
        case picked(Data)
        /// A picture of a shared post or page they chose: it is the post's, so it stays on this device (step 2d).
        case fromThePost(Data)
        /// The shared page's own picture, downloaded after the save; only when nothing was picked.
        case page(URL)
        /// No photo.
        case noPhoto
    }

    /// One proposed link of a part, as the parts screen shows it.
    struct LinkRow: Identifiable, Equatable {
        /// The line's id in the reading.
        let id: Int
        /// The line as written ("90 ml dill oil").
        let text: String
        /// The part the line uses as the plan stands, or nil for "Not linked".
        let chosenPartID: Int?
        /// Whether Fernlet was unsure of the link: marked for the person to check.
        let needsCheck: Bool
        /// The parts the line may be pointed at.
        let choices: [Int]
    }

    /// The counts a part's card states.
    enum Counts: Equatable {
        /// Ingredients and steps.
        case both
        /// Ingredients only: the part has no steps (or nothing at all).
        case ingredients
        /// Steps only: the part has no ingredients.
        case steps
    }

    /// One part, as the parts screen shows it.
    struct PartRow: Identifiable, Equatable {
        /// The part's id in the reading.
        let id: Int
        /// Its place in the list, counted from 1: the stand-in name of a part with no title ("Part 2").
        let number: Int
        /// The part's own title, or nil.
        let title: String?
        let ingredientCount: Int
        let stepCount: Int
        /// The pictures it was read from (indexes into the flow's pictures).
        let pictureIndexes: [Int]
        let isLeftOut: Bool
        /// Whether the plan saves it as its own recipe.
        let isOwnRecipe: Bool
        /// Whether the "Its own recipe" switch is offered: the part has ingredients and is not the only one kept.
        let canBeOwnRecipe: Bool
        let canJoinWithPartAbove: Bool
        /// Its lines that carry a proposed link; empty for a part left out.
        let links: [LinkRow]

        /// Which of the two counts the card states ("3 ingredients · 2 steps"): a count of none is
        /// left out, so a part with no steps never reads "0 steps".
        var counts: Counts {
            if stepCount <= 0 { return .ingredients }
            return ingredientCount <= 0 ? .steps : .both
        }
    }

    /// The reading as the person has edited it.
    private(set) var reading: RecipePartsReading
    /// The pictures the parts were read from, in share order; empty for text.
    let pictures: [Data]
    /// Where the share came from; nil for text pasted inside the app.
    let source: SharedRecipeSource?
    /// The picture picked as the dish's photo: one of ``photoCandidates``, or nil for none.
    private(set) var photoIndex: Int?
    private(set) var stage = Stage.parts
    /// The plan being saved, from Continue until the flow ends or returns to the parts screen.
    private(set) var save: LinkedRecipeSave?
    /// The reading as the share was read, before any edit on the parts screen: where a planned
    /// recipe's name for the share's note comes from (``nameAsRead(_:)``).
    private let readingAsRead: RecipePartsReading

    /// - Parameter parts: The dish read in parts, with its pictures and where it came from.
    /// - Parameter initialPhoto: The picture the parts screen opens with already chosen as the dish's
    ///   photo (one recipe of a share that holds several comes with a proposal, owner pick
    ///   2026-12-02). Only a picture the photo offer lists is taken, so the person always sees the
    ///   choice and can clear it; nil, the default, opens with none chosen.
    init(parts: SharedRecipePartsSeed, initialPhoto: Int? = nil) {
        reading = parts.reading
        readingAsRead = parts.reading
        pictures = parts.pictures
        source = parts.source
        if let initialPhoto, photoCandidates.contains(initialPhoto) { photoIndex = initialPhoto }
    }

    // MARK: - What the parts screen shows

    /// Every part in order, with what the plan makes of it as the reading stands.
    var partRows: [PartRow] {
        let plan = reading.plan()
        let subIDs = Set(plan.subRecipes.map(\.id))
        var linkedLines: Set<Int> = []
        for recipe in plan.recipes {
            linkedLines.formUnion(recipe.uses.compactMap(\.lineID))
        }
        let keptCount = reading.parts.filter { !$0.isLeftOut }.count
        return reading.parts.prefix(RecipePartsReader.maxBlocks).enumerated().map { index, part in
            PartRow(
                id: part.id, number: index + 1, title: part.title,
                ingredientCount: part.lines.count, stepCount: part.steps.count,
                pictureIndexes: part.pictureIndexes.filter { pictures.indices.contains($0) },
                isLeftOut: part.isLeftOut, isOwnRecipe: subIDs.contains(part.id),
                canBeOwnRecipe: !part.isLeftOut && !part.lines.isEmpty && keptCount > 1,
                canJoinWithPartAbove: reading.canJoinWithPartAbove(part.id),
                links: part.isLeftOut ? [] : linkRows(for: part, linkedLines: linkedLines))
        }
    }

    /// The part's lines that carry a proposed link. A link shows as linked only when the plan honours
    /// it: on, to a part that is kept and is its own recipe, closing no loop.
    private func linkRows(for part: RecipePart, linkedLines: Set<Int>) -> [LinkRow] {
        part.lines.prefix(RecipeLimits.maxIngredients).compactMap { line in
            guard let link = reading.link(forLine: line.id) else { return nil }
            let isLinked = linkedLines.contains(line.id)
            return LinkRow(
                id: line.id, text: line.line.shown, chosenPartID: isLinked ? link.partID : nil,
                needsCheck: isLinked && !link.isSure,
                choices: reading.linkChoices(forLine: line.id).map(\.id))
        }
    }

    /// Whether the reading is one part only (several pictures, one of them the recipe): the screen
    /// then offers the photo and the name, and nothing about parts.
    var isSinglePart: Bool { reading.parts.count == 1 }

    /// The pictures with no recipe text, offered as the dish's photo (indexes into ``pictures``).
    var photoCandidates: [Int] {
        reading.textlessPictures.filter { pictures.indices.contains($0) }
    }

    /// How many recipes Continue would open, as the reading stands.
    var plannedCount: Int { reading.plan().recipes.count }

    /// Whether Continue has a recipe to open: some part is kept and holds an ingredient.
    var canContinue: Bool {
        stage == .parts && reading.plan().recipes.contains { !$0.draft.ingredients.isEmpty }
    }

    /// How many recipes are saved so far.
    var savedCount: Int { save?.saved.count ?? 0 }

    /// How many recipes the plan being saved makes; 0 on the parts screen.
    var savingCount: Int { save?.count ?? 0 }

    // MARK: - The parts screen's edits

    /// Applies one edit of the reading. Ignored once an editor has opened.
    private mutating func edit(_ change: (inout RecipePartsReading) -> Void) {
        guard stage == .parts else { return }
        change(&reading)
    }

    mutating func rename(_ partID: Int, to title: String) {
        edit { $0.renamePart(partID, to: title) }
    }

    mutating func joinWithPartAbove(_ partID: Int) {
        edit { $0.joinWithPartAbove(partID) }
    }

    mutating func setLeftOut(_ isLeftOut: Bool, part partID: Int) {
        edit { $0.setLeftOut(isLeftOut, part: partID) }
    }

    /// The "Its own recipe" switch.
    mutating func setOwnRecipe(_ isOwnRecipe: Bool, part partID: Int) {
        edit { $0.setRole(isOwnRecipe ? .ownRecipe : .dish, part: partID) }
    }

    /// Points a line at another part, or at none ("Not linked").
    mutating func pointLink(line lineID: Int, at partID: Int?) {
        edit { $0.pointLink(line: lineID, at: partID) }
    }

    /// Picks a picture as the dish's photo. Picking the chosen one again, or nil, picks none.
    mutating func choosePhoto(_ index: Int?) {
        guard stage == .parts else { return }
        guard let index, index != photoIndex, photoCandidates.contains(index) else {
            photoIndex = nil
            return
        }
        photoIndex = index
    }

    // MARK: - The editor sequence

    /// Continue: plans the recipes and moves to the first editor. False when there is nothing to open.
    ///
    /// - Parameter noted: The recipes an interrupted review of the same share saved from this dish
    ///   (``SharedRecipeResume/savedParts``); none by default. A planned recipe one of them names, by
    ///   the plan's id and by its name as read, counts as saved already when its saved recipe is in
    ///   `recipeBook` (``LinkedRecipeSave/recordSavedBefore(_:nameAsRead:recipeBook:)``): the first
    ///   editor is the first recipe not saved before. When every planned recipe was saved before, no
    ///   editor opens and the flow is finished as saved, which is true too.
    /// - Parameter recipeBook: The recipes saved now; a noted recipe that is not among them was
    ///   deleted since, and is offered again.
    @discardableResult
    mutating func continueToEditors(
        savedBefore noted: [SharedRecipeReviewNote.SavedPart] = [], recipeBook: [RecipeDefinition] = []
    ) -> Bool {
        guard canContinue else { return false }
        var planned = LinkedRecipeSave(
            parts: SharedRecipePartsSeed(reading: reading, pictures: pictures, source: source))
        let asRead = readingAsRead
        planned.recordSavedBefore(
            noted, nameAsRead: { Self.name(of: $0, asReadIn: asRead) }, recipeBook: recipeBook)
        guard let first = planned.next else {
            // An empty plan has nothing to open. Otherwise every planned recipe was saved before the
            // review was interrupted: nothing is left to check.
            guard !planned.plan.recipes.isEmpty else { return false }
            let dishName = planned.plan.dish.flatMap { planned.saved[$0.id] }?.name ?? ""
            save = planned
            stage = .finished(.saved(dishName: dishName))
            return true
        }
        save = planned
        stage = .editing(first.id)
        return true
    }

    /// The planned recipe `id`'s name as the share was read, before any edit on the parts screen: a
    /// part's own title, or the dish's name; empty when it has none. This, never the name typed on
    /// the parts screen or in the editor, is what the share's note keeps and what a review opened
    /// again compares, so a recipe renamed before it was saved is still known when the share is read
    /// afresh.
    func nameAsRead(_ id: PlannedRecipe.ID) -> String {
        Self.name(of: id, asReadIn: readingAsRead)
    }

    /// The planned recipe `id`'s name in `reading`: the title of the part with that id, or the name
    /// of the dish the reading plans; empty when it has none.
    private static func name(of id: PlannedRecipe.ID, asReadIn reading: RecipePartsReading) -> String {
        if id == RecipeLinkPlan.dishID { return reading.plan().dish?.draft.name ?? "" }
        return reading.part(id)?.title ?? ""
    }

    /// What the share's note says of `recipe`, which an editor of the plan being saved has just
    /// saved: the planned recipe's id, the saved recipe's id, and the planned recipe's name as read.
    /// Nil when the plan holds no such saved recipe.
    func notedPart(for recipe: RecipeDefinition) -> SharedRecipeReviewNote.SavedPart? {
        guard let save,
              let planned = save.plan.recipes.first(where: { save.saved[$0.id]?.id == recipe.id }) else { return nil }
        return SharedRecipeReviewNote.SavedPart(
            plannedID: planned.id, recipeID: recipe.id, name: nameAsRead(planned.id))
    }

    /// The editor to present now, with its seed built against what is saved so far; nil unless an
    /// editor is due.
    func editorStep(in store: FernletStore) -> RecipePartsEditorStep? {
        guard case .editing(let id) = stage, let save, let planned = save.plan.recipe(id),
              let position = save.plan.recipes.firstIndex(where: { $0.id == id }) else { return nil }
        return RecipePartsEditorStep(
            planned: planned, position: position + 1, count: save.count,
            seed: store.recipeSeed(for: planned, in: save), asksBeforeStopping: !save.saved.isEmpty)
    }

    /// The open editor saved `recipe` (its `onCreated`). Returns the photo the recipe keeps: the
    /// dish's, and none for a sub-recipe.
    @discardableResult
    mutating func recordSaved(_ recipe: RecipeDefinition) -> DishPhoto {
        guard case .editing(let id) = stage, let planned = save?.plan.recipe(id) else { return .noPhoto }
        save?.recordSaved(recipe, for: id)
        return planned.isDish ? dishPhoto : .noPhoto
    }

    /// The photo the dish keeps: the person's pick, else the shared page's own picture.
    var dishPhoto: DishPhoto {
        if let photoIndex, photoCandidates.contains(photoIndex) {
            return source?.url == nil ? .picked(pictures[photoIndex]) : .fromThePost(pictures[photoIndex])
        }
        if let url = source?.imageURL { return .page(url) }
        return .noPhoto
    }

    /// Cancel in the open editor once a recipe of the plan is saved: the person is asked whether to
    /// stop, and the editor stays open under the question. Ignored while nothing is saved (the editor
    /// asks its own "Discard your changes?" and closes) and once the open editor has saved its recipe.
    mutating func editorCancelRequested() {
        guard case .editing(let id) = stage, let save, !save.saved.isEmpty, save.saved[id] == nil else { return }
        stage = .askingAboutSaved
    }

    /// The open editor closed. Saved: on to the next recipe, or the flow is finished after the dish.
    /// Cancelled: back to the parts screen when nothing is saved, else the person is asked. Nothing
    /// happens when the question was already answered over the editor (the flow closed it).
    mutating func editorClosed() {
        guard case .editing(let id) = stage, let save else { return }
        guard save.saved[id] != nil else {
            if save.saved.isEmpty {
                self.save = nil
                stage = .parts
            } else {
                stage = .askingAboutSaved
            }
            return
        }
        if let next = save.next {
            stage = .editing(next.id)
        } else {
            let dishName = save.plan.dish.flatMap { save.saved[$0.id] }?.name ?? ""
            stage = .finished(.saved(dishName: dishName))
        }
    }

    /// "Keep what's saved": the flow ends with the recipes saved so far.
    mutating func keepSaved() {
        guard stage == .askingAboutSaved else { return }
        stage = .finished(.keptPartway)
    }

    /// "Remove what's saved": the recipes saved so far leave the book, and the parts screen is back
    /// as it was before Continue. The recipes saved before an interruption are among them, since the
    /// plan holds them as saved.
    ///
    /// - Parameter store: The app's store, whose recipe book the recipes leave.
    /// - Parameter resume: The share's resume, whose note forgets every recipe the plan held as
    ///   saved, once the removal is on disk (``SharedRecipeResume/forgetParts(savedAs:)``); nil, the
    ///   default, when there is no share to note anything for.
    mutating func removeSaved(from store: FernletStore, resume: SharedRecipeResume? = nil) {
        guard stage == .askingAboutSaved, let save else { return }
        store.removeRecipes(savedIn: save)
        resume?.forgetParts(savedAs: save.saved.values.map(\.id))
        self.save = nil
        stage = .parts
    }

    /// "Back to the recipe": the cancelled editor is the one being edited again. Asked over an open
    /// editor, that editor simply stays; asked after one closed, the flow presents it again.
    mutating func returnToEditor() {
        guard stage == .askingAboutSaved, let next = save?.next else { return }
        stage = .editing(next.id)
    }

    /// Cancel on the parts screen: the flow ends with nothing saved.
    mutating func cancel() {
        guard stage == .parts else { return }
        stage = .finished(.cancelled)
    }
}

extension FernletStore {
    /// Gives a dish saved from the parts flow its photo: the picked picture at once, or a shared
    /// page's own picture by download (``keepSharedRecipePicture(from:for:)``, which never replaces a
    /// photo already there).
    func keepDishPhoto(_ photo: RecipePartsReviewModel.DishPhoto, for recipeID: UUID) {
        switch photo {
        case .picked(let data):
            if !saveRecipePhoto(data: data, for: recipeID) {
                FernletAuditLog.log("recipe.partsReview.photoNotSaved", context: [:])
            }
        case .fromThePost(let data):
            if !keepFetchedRecipePhoto(data: data, for: recipeID) {
                FernletAuditLog.log("recipe.partsReview.photoNotSaved", context: [:])
            }
        case .page(let url):
            Task { await keepSharedRecipePicture(from: url, for: recipeID) }
        case .noPhoto:
            break
        }
    }

    /// Makes the recipe foods a seed's linked rows are bound to, where they are missing. A recipe food
    /// lasts only while a saved recipe uses it, so the ones a seed prepared are dropped by any
    /// `syncRecipeFoods()` that runs before the seed's own recipe is saved (an editor going away runs
    /// one, and so does every recipe save); a bound row without its food cannot be saved.
    func prepareLinkedRecipeFoods(for seed: PastedRecipeSeed) {
        let linked = Self.linkedRecipeIDs(in: seed)
        guard !linked.isEmpty else { return }
        for recipe in recipes.filter({ linked.contains($0.id) }).prefix(RecipeLimits.maxIngredients)
        where prepareRecipeFood(for: recipe) == nil {
            FernletAuditLog.log("recipe.partsReview.linkedFoodNotMade", context: [:])
        }
    }

    /// Whether a recipe food one of the seed's linked rows is bound to is not there now. The editor
    /// of the parts flow watches this and makes the foods again when it turns true.
    func isMissingLinkedRecipeFoods(for seed: PastedRecipeSeed) -> Bool {
        let linked = Self.linkedRecipeIDs(in: seed)
        guard !linked.isEmpty else { return false }
        let made = Set(foodItems.filter(\.isRecipeFood).map(\.id))
        return !linked.isSubset(of: made)
    }

    /// The saved recipes the seed's rows were bound to (a recipe's food carries its recipe's id).
    private static func linkedRecipeIDs(in seed: PastedRecipeSeed) -> Set<UUID> {
        Set(seed.rowNotes.values.filter { $0.linkedRecipeName != nil }.compactMap(\.seededFoodItemId))
    }
}
