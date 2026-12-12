// HouseholdRecipeDesk+Acts.swift
// FernletHousehold
//
// Writing acts down (household step 2d; plan section 18, rule 1). Each of these is called by a save path of the
// store's, after the save, and by nothing else: never by a sync, a migration, a reload or a fetched picture. The
// store's wall (`HouseholdActsOnlyWallTests`) names every writer of the book as one or the other.
//
// An act is written only for a recipe that is in the household, or on its way in. Anything else the person does to
// their recipes is theirs alone, and nothing is kept of it here.

import FernletDomainModel
import FernletFoundation
import Foundation

extension HouseholdRecipeDesk {
    // MARK: - In and out

    /// Puts recipes of the person's book in the household: the switch on one, the put-in screen's list, or a new
    /// one that starts shared. Sharing again what was taken out brings back its photo and what its body carried.
    public func share(_ ids: [UUID]) {
        readOwnIfNeeded()
        guard shelf.isIn, let book, let resolver else { return }
        let together = Set(ids)
        // R2: bounded by the rows one shelf holds (the ledger refuses more).
        for id in ids {
            guard let content = resolver.contentToPublish(ofBook: id)?.leavingOut(together.subtracting([id])),
                  let words = keepWords(content) else { continue }
            let item = shelf.item(ofBook: id)
            let row = shelf.own[item]
            let photo = row?.recipe?.photoDigest == nil ? book.photoToShare(of: id).flatMap(keepPhoto) : nil
            let link = ledger.link(ofBook: id)
            let at = now()
            ledger.note(item) { acts in
                acts.noteText(words: words, at: at, startedFrom: row?.rowDigest)
                acts.noteSharing(true, at: at, startedFrom: row?.rowDigest)
                if let photo { acts.notePhoto(photo, at: at, startedFrom: row?.rowDigest) }
                if let link { acts.link = link }
                if item.uuid != id { acts.bookID = id }
            }
        }
        noted()
    }

    /// Takes a recipe out of the household, for everyone. The recipe in the book stays.
    public func stopSharing(_ id: UUID) {
        readOwnIfNeeded()
        stopSharing(item: shelf.item(ofBook: id), bookID: id)
    }

    /// The same, by the item: for one the book no longer holds.
    func stopSharing(item: HouseholdItemID, bookID: UUID) {
        readOwnIfNeeded()
        guard shelf.isIn, isSharedOrOnItsWay(item) else { return }
        let at = now()
        let startedFrom = shelf.own[item]?.rowDigest
        ledger.note(item) { $0.noteSharing(false, at: at, startedFrom: startedFrom) }
        // The recipes that use it no longer find it on the shelf: a copy goes into each.
        noteRecipes(using: [bookID], noLongerShared: bookID)
        noted()
    }

    /// Whether a recipe of the book is in the household, or an act here says it will be.
    public func isShared(_ id: UUID) -> Bool { isSharedOrOnItsWay(shelf.item(ofBook: id)) }

    private func isSharedOrOnItsWay(_ item: HouseholdItemID) -> Bool {
        ledger.waiting(for: item)?.sharing?.shares ?? (shelf.own[item]?.isLive == true)
    }

    // MARK: - Saves

    /// The person made a recipe on this device. It starts in the household when `shares` says so, else as the
    /// household's setting says (rule 9). `link` is a version's.
    public func recipeCreated(_ id: UUID, shares: Bool? = nil, link: HouseholdVersionLink? = nil) {
        guard shelf.isIn else { return }
        if let link { ledger.setLink(link, ofBook: id) }
        // With recipes off here no switch was shown, so none of these starts shared: not now, and not once they are on
        // again (review finding 2). A recipe the person put in before switching them off still waits.
        if shares ?? (shelf.isOn && newRecipesStartShared) {
            share([id])
        } else {
            save()
        }
    }

    /// The same for one that came in without the editor: a web page, a picture, the Share sheet, a friend. It starts as
    /// the household's setting says, and its "added" line says which until it is read (``arrivalWasRead(_:)``).
    public func recipeCameIn(_ id: UUID) {
        guard shelf.isIn else { return }
        ledger.noteCameIn(id)
        recipeCreated(id)
    }

    /// The "added" line of a recipe that came in was read, or its Keep it just mine was tapped.
    public func arrivalWasRead(_ id: UUID) {
        ledger.cameIn.removeAll { $0 == id.uuidString }
        save()
    }

    /// The person saved a recipe of theirs in an editor, set what it makes, or read its page again. Also an act on
    /// every shared recipe that holds a copy of it.
    public func recipeSaved(_ id: UUID) {
        readOwnIfNeeded()
        guard shelf.isIn else { return }
        let item = shelf.item(ofBook: id)
        if isSharedOrOnItsWay(item), let content = resolver?.contentToPublish(ofBook: id) {
            noteText(content, item: item)
        } else {
            noteRecipes(using: [id])
        }
        noted()
    }

    /// The person corrected foods (a label scanned, a custom ingredient typed again): an act on every shared recipe
    /// that uses one of them, and on nothing else of those recipes.
    public func foodsCorrected(_ ids: Set<UUID>) {
        readOwnIfNeeded()
        guard shelf.isIn, !ids.isEmpty else { return }
        noteRecipes(using: ids)
        noted()
    }

    /// The person deleted a recipe on this device: it goes for everyone (the screen said so first). With recipes off
    /// here it goes from the book only, and the household keeps it: nothing is removed there, now or later, and the
    /// person is asked once on a device where recipes are on (rule 8). One that only waited to go up never does. `rewritten` are the recipes of the book its
    /// deletion changed: each got its steps.
    public func recipeDeleted(_ id: UUID, rewritten: [UUID]) {
        readOwnIfNeeded()
        guard shelf.isIn else { return }
        let item = shelf.item(ofBook: id)
        ledger.setLink(nil, ofBook: id)
        if isSharedOrOnItsWay(item), shelf.isOn {
            let at = now()
            let startedFrom = shelf.own[item]?.rowDigest
            ledger.note(item) { $0.noteSharing(false, at: at, startedFrom: startedFrom) }
        } else if shelf.own[item]?.isLive != true {
            // Never went up, and is gone: nothing of it may go up later.
            ledger.drop(item)
        }
        for parent in rewritten where isShared(parent) {
            if let content = resolver?.contentToPublish(ofBook: parent) { noteText(content, item: shelf.item(ofBook: parent)) }
        }
        noted()
    }

    /// The person picked, replaced or deleted a recipe's photo here. A picture fetched from a recipe's page is not
    /// this: it never replaces a photo in the household (rule 5). Noted for one that was taken out too, so that
    /// sharing it again brings the right photo.
    public func photoChanged(_ id: UUID) {
        readOwnIfNeeded()
        let item = shelf.item(ofBook: id)
        guard shelf.isIn, shelf.own[item] != nil || ledger.waiting(for: item)?.sharing?.shares == true else { return }
        let bytes = book?.photoToShare(of: id)
        let kept = bytes.flatMap(keepPhoto)
        guard bytes == nil || kept != nil else { return }
        let at = now()
        let startedFrom = shelf.own[item]?.rowDigest
        ledger.note(item) { $0.notePhoto(kept, at: at, startedFrom: startedFrom) }
        noted()
    }

    // MARK: - Pieces

    /// Writes new words down for a recipe in the household.
    func noteText(_ content: HouseholdRecipeContent, item: HouseholdItemID, isAnArrivedCopy: Bool = false) {
        guard let words = keepWords(content) else { return }
        let at = now()
        let startedFrom = shelf.own[item]?.rowDigest
        ledger.note(item) { acts in
            acts.noteText(words: words, at: at, startedFrom: startedFrom, isAnArrivedCopy: isAnArrivedCopy)
        }
    }

    /// Writes an act down for each recipe that is shared, or waits to be, whose lines, or whose copied recipes' lines, point at one of
    /// `ids`, with what changed put into the copy the person sees. A recipe that is shared as its own item is not
    /// copied, so a change of it touches no other. `noLongerShared` is one that was, and is copied from now on.
    func noteRecipes(using ids: Set<UUID>, noLongerShared: UUID? = nil) {
        guard let book, let resolver else { return }
        let shared = resolver.sharedBookIDs.subtracting([noLongerShared].compactMap { $0 })
        let recipes = Dictionary(ids.compactMap { id in book.ownRecipe(id).map { (id, $0) } }, uniquingKeysWith: { first, _ in first })
        let foods = book.foods(ids)
        // R2: bounded by this person's own rows.
        for recipe in resolver.ownToWatch where recipe.bookID != noLongerShared {
            guard var content = resolver.shownContent(ofBook: recipe.bookID) ?? shelf.own[recipe.item]?.recipe?.content,
                  !content.usedIDs.isDisjoint(with: ids) else { continue }
            if noLongerShared != nil, let fuller = book.content(of: recipe.bookID, sharedRecipes: shared) {
                content = content.addingBlocks(of: fuller)
            }
            // A sub-recipe with a row of its own says what changed itself.
            let changesSomething = !foods.filter { !$0.value.isRecipeFood }.isEmpty
                || content.blocks.contains { ids.contains($0.id) }
            guard changesSomething else { continue }
            noteText(content.replacing(recipes: recipes, foods: foods), item: recipe.item)
        }
    }

    private func keepWords(_ content: HouseholdRecipeContent) -> String? {
        guard let bytes = HouseholdActWords.bytes(withoutStrangersNames(content)) else { return nil }
        return keep(bytes, kind: "words")
    }

    /// `content` without the name of any recipe that was never in this household: a line may use one of a household the person
    /// left, and what that one was called is nobody's here.
    private func withoutStrangersNames(_ content: HouseholdRecipeContent) -> HouseholdRecipeContent {
        func clean(_ recipe: RecipeDefinition) -> RecipeDefinition {
            var recipe = recipe
            for index in recipe.ingredients.indices where !ledger.knowsAsTheirs(recipe.ingredients[index].foodItemId) {
                recipe.ingredients[index].householdRecipeName = nil
            }
            return recipe
        }
        var out = content
        out.recipe = clean(content.recipe)
        out.blocks = content.blocks.map(clean)
        return out
    }

    private func keepPhoto(_ bytes: Data) -> String? {
        guard bytes.count <= HouseholdBounds.maxPhotoBytes else { return nil }
        return keep(bytes, kind: "photo")
    }

    /// Keeps the bytes of an act until it has gone up. One that can't be written down is no act: the row is then
    /// taken as agreed, and the book's copy is offered a day later like any that arrived.
    private func keep(_ bytes: Data, kind: String) -> String? {
        let name = "\(kind)-\(UUID().uuidString)"
        guard filing.savePart(bytes, named: name) else {
            FernletAuditLog.log("household.recipes.actNotKept", context: ["kind": kind])
            return nil
        }
        return name
    }
}
