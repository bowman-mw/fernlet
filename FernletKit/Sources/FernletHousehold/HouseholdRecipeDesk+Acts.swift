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
            guard let content = resolver.contentToShare(ofBook: id)?.leavingOut(together.subtracting([id])) else { continue }
            let item = shelf.item(ofBook: id)
            guard noteText(content, item: item) else { continue }
            let row = shelf.own[item]
            let photo = row?.recipe?.photoDigest == nil ? book.photoToShare(of: id).flatMap(keepPhoto) : nil
            let link = ledger.link(ofBook: id)
            let at = now()
            ledger.note(item) { acts in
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
        // A version's answer that has not gone up goes nowhere with the removal: it is kept here, for when it is shared again.
        if let link = link(ofBook: bookID) { ledger.setLink(link, ofBook: bookID) }
        // The book was brought up to what the household says just before (`bookBeforeAnySave()`).
        if let recipe = book?.ownRecipe(bookID), let held = resolver?.bookSide(recipe) { ledger.takenOutAs[item.hex] = held.parts }
        ledger.note(item) { $0.noteSharing(false, at: at, startedFrom: startedFrom) }
        // The recipes that use it no longer find it on the shelf: a copy goes into each.
        noteRecipes(using: [bookID], noLongerShared: bookID)
        noted()
    }

    /// Whether a recipe of the book is in the household, or an act here says it will be.
    public func isShared(_ id: UUID) -> Bool { isSharedOrOnItsWay(shelf.item(ofBook: id)) }

    /// The recipes of this person that an act made here takes out of the household: it may still be waiting for a refresh, with
    /// the row live meanwhile. The grocery lists name none of them.
    public var stoppedItems: Set<HouseholdItemID> {
        Set(Set(ledger.waiting.keys).union(ledger.carried.keys).compactMap { hex in
            guard (ledger.waiting[hex]?.sharing?.shares ?? ledger.carried[hex]?.acts.sharing?.shares) == false else { return nil }
            return HouseholdHex.bytes(hex).flatMap { HouseholdItemID($0) }
        })
    }

    private func isSharedOrOnItsWay(_ item: HouseholdItemID) -> Bool {
        resolver?.isIn(item) ?? false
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
        if isSharedOrOnItsWay(item), let content = wordsOfThisSave(id, item) {
            noteText(content, item: item)
        } else {
            noteRecipes(using: [id])
        }
        noted()
    }

    /// What a save in the book says to the household: the parts it changed, in what the household has of the others. A change that
    /// came from a device where no household is shown, and that the person was not asked about yet or said to leave, does not go
    /// up with it.
    private func wordsOfThisSave(_ id: UUID, _ item: HouseholdItemID) -> HouseholdRecipeContent? {
        guard let resolver, let held = resolver.contentToPublish(ofBook: id) else { return nil }
        guard let before = partsBeforeSave.removeValue(forKey: id), let theirs = resolver.theirSide(item) else { return held }
        let changed = Set(HouseholdRecipeParts(held).differing(from: before).map(\.key))
        return HouseholdRecipeMerge.only(changed, of: held, in: theirs.content.leavingOut(resolver.sharedBookIDs))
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
        } else {
            // Nothing of a recipe that is gone may go up later: neither one that never did, nor what was changed in one the
            // household has. Only a "stop sharing" still stands.
            ledger.drop(item, exceptAStop: true)
        }
        for parent in rewritten where isShared(parent) { noteRewritten(parent) }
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

    /// A recipe of the book that a deletion rewrote: its lines and its steps changed, and nothing else of it did.
    private func noteRewritten(_ id: UUID) {
        let item = shelf.item(ofBook: id)
        guard let resolver, let held = resolver.contentToPublish(ofBook: id) else { return }
        let content = resolver.theirSide(item).map { HouseholdRecipeMerge.only([.lines, .steps], of: held, in: $0.content.leavingOut(resolver.sharedBookIDs)) }
        noteText(content ?? held, item: item)
    }

    /// Writes new words down for a recipe in the household, with what the household says now: from that is told later what the
    /// act changed. Returns whether they are kept.
    @discardableResult
    func noteText(_ content: HouseholdRecipeContent, item: HouseholdItemID) -> Bool {
        // A recipe inside that no line comes to is the person's alone.
        let content = content.onlyWhatIsUsed()
        guard let resolver, let words = keepWords(content) else { return false }
        let at = now(), base = resolver.theirSide(item, withWaiting: false)
        let startedFrom = ledger.carried[item.hex]?.row ?? shelf.own[item]?.rowDigest
        let before = ledger.waiting(for: item)?.text.flatMap { self.words(named: $0.words) }.map(HouseholdRecipeParts.init)
        return ledger.note(item) { acts in
            acts.noteText(words: words, parts: HouseholdRecipeParts(content), before: before, at: at, startedFrom: startedFrom, base: base?.parts)
        }
    }

    /// Notes again what `under`, a row of the person's own, says and `now`, which stands over it, does not know: its words, and
    /// the older texts it lists, which the person's own sync may have taken to any of their books. Returns whether there was
    /// anything.
    func noteAgain(_ under: HouseholdSharedRecipe, over now: HouseholdSharedRecipe) -> Bool {
        let merged = HouseholdRecipeMerge.rows(under, with: now), waits = ledger.waiting(for: now.key.item)?.text
        let listed = Set(now.body.earlier)
        // What loses now is always listed, however full the list is.
        let between = (merged.lost.filter { !listed.contains($0) } + now.body.missing(of: under.body.earlier)).map(\.token)
        // Noted before, or typed over here since: nothing new.
        let isNew = merged.kept.contains { entry in
            guard let waits, waits.changed.contains(entry.key) else { return true }
            return waits.time(entry.key) < under.body.changedAt(entry.key) ?? .distantPast
        } || !Set(between).isSubset(of: waits?.between ?? [])
        guard isNew, let words = keepWords(merged.content) else { return false }
        var act = HouseholdTextAct(at: under.body.actAt ?? self.now(), startedFrom: now.rowDigest, words: words, base: now.parts)
        for entry in merged.kept {
            act.said.append(entry.token)
            act.times[entry.key.token] = under.body.changedAt(entry.key) ?? act.at
        }
        act.saysBetween(between)
        // What waits here already goes over it, where it is the later.
        if let waiting = waits, let typed = self.words(named: waiting.words) {
            let older = act
            let both = HouseholdRecipeMerge.act(typed, said: waiting.changed, base: waiting.base ?? now.parts, with: merged.content) { waiting.time($0) >= older.time($0) }
            guard let words = keepWords(both.content) else { return false }
            act = waiting.without(Set(both.lost.map(\.key)))
            act.words = words
            act.alsoSays(older)
            act.saysBetween(both.lost.map(\.token))
        }
        return ledger.note(now.key.item) { $0.text = act }
    }

    /// Notes the photo of such a row again, as of when it was set.
    func notePhoto(_ bytes: Data?, item: HouseholdItemID, at: Date) {
        let kept = bytes.flatMap(keepPhoto)
        guard bytes == nil || kept != nil else { return }
        ledger.note(item) { $0.notePhoto(kept, at: at, startedFrom: nil) }
    }

    /// Writes an act down for each recipe that is shared, or waits to be, whose lines, or whose copied recipes' lines, point at one of
    /// `ids`, with what changed put into what the household has. Anything else that differs in the book is not this act's: the
    /// person is asked about that. A recipe that is shared as its own item is not
    /// copied, so a change of it touches no other. `noLongerShared` is one that was, and is copied from now on.
    func noteRecipes(using ids: Set<UUID>, noLongerShared: UUID? = nil) {
        guard let book, let resolver else { return }
        let shared = resolver.sharedBookIDs.subtracting([noLongerShared].compactMap { $0 })
        let recipes = Dictionary(ids.compactMap { id in book.ownRecipe(id).map { (id, $0) } }, uniquingKeysWith: { first, _ in first })
        let foods = book.foods(ids), brought = book.foods(Set(recipes.values.flatMap { $0.ingredients.map(\.foodItemId) }))
        // R2: bounded by this person's own rows.
        for recipe in resolver.ownToWatch where recipe.bookID != noLongerShared {
            guard var content = resolver.theirSide(recipe.item)?.content.leavingOut(shared), !content.usedIDs.isDisjoint(with: ids) else { continue }
            // With what the household's copy has none of yet: a recipe that went back inside, or a food a recipe inside uses now.
            if let fuller = book.content(of: recipe.bookID, sharedRecipes: shared)?.inOnePiece() { content = content.addingBlocks(of: fuller) }
            // A sub-recipe with a row of its own says what changed itself.
            let changesSomething = !foods.filter { !$0.value.isRecipeFood }.isEmpty
                || content.blocks.contains { ids.contains($0.id) }
            guard changesSomething else { continue }
            content.foods += brought.filter { id, _ in content.food(id) == nil }.values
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
