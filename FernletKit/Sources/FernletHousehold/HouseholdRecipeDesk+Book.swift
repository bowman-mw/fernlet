// HouseholdRecipeDesk+Book.swift
// FernletHousehold
//
// What belongs in the person's own book, handed to the store as values to write in an act of the person's
// (household step 2d; plan section 18, rules 6 to 8, and section 7's versions). A refresh calls none of this.
//
// Each comes in two halves: one that answers with what to write, and one the store calls once it is written.

import FernletDomainModel
import Foundation

/// An original that changed since a version was made from it, or last looked at.
public nonisolated struct HouseholdVersionOffer: Equatable, Sendable {
    /// The version, by its id in the book.
    public let bookID: UUID
    /// The original.
    public let original: HouseholdRecipeKey
    /// What changed, lines first, in the original's order. Empty when what changed is nothing a line says (a version
    /// from before its lines were kept): the card then says only that it changed.
    public let changes: [HouseholdOriginalChange]

    /// Makes one from its parts.
    public init(bookID: UUID, original: HouseholdRecipeKey, changes: [HouseholdOriginalChange]) {
        self.bookID = bookID
        self.original = original
        self.changes = changes
    }
}

extension HouseholdRecipeDesk {
    // MARK: - Before an own save

    /// What the book should hold before the person edits their recipe `id` here: the household's copy put together
    /// with the book's, when that is what they see (rule 6: "the book takes it at the person's next own save there,
    /// as a merge"). `nil` when the book already holds what they see. The store writes it as part of the save, so
    /// that a save of one field (Makes) can't bring an old text back.
    public func bookBeforeSaving(_ id: UUID) -> HouseholdRecipeContent? {
        guard let resolver, resolver.ownToWatch.contains(where: { $0.bookID == id }) else { return nil }
        return bookBeforeSaving(id, resolver)
    }

    private func bookBeforeSaving(_ id: UUID, _ resolver: HouseholdRecipeResolver) -> HouseholdRecipeContent? {
        guard let held = book?.ownRecipe(id), !resolver.bookIsAsShown(held), let shown = resolver.shownContent(ofBook: id) else { return nil }
        var same = shown.recipe
        same.updatedAt = held.updatedAt
        guard same == held, !foodsDiffer(shown) else { return keepingOwnMarks(shown) }
        resolver.noteBookIsAsShown(held)
        return nil
    }

    /// `content` with what never travels put back on each food the book holds: when its label was last looked at, and what
    /// was searched for.
    private func keepingOwnMarks(_ content: HouseholdRecipeContent) -> HouseholdRecipeContent {
        let held = book?.foods(Set(content.foods.map(\.id))) ?? [:]
        var out = content
        for index in out.foods.indices {
            guard let mine = held[out.foods[index].id] else { continue }
            out.foods[index].lastVerified = mine.lastVerified
            out.foods[index].tags = mine.tags
        }
        return out
    }

    /// The same for every recipe of the person's that is in the household or on its way: what the store writes before
    /// ANY save of theirs. A corrected food, a recipe saved or deleted inside another, and a switch turned off are acts on
    /// recipes the person did not open, and each must start from what they would have seen (rule 2). None, as a rule.
    public func bookBeforeAnySave() -> [HouseholdRecipeContent] {
        readOwnIfNeeded()
        guard let resolver else { return [] }
        // R2: bounded by this person's own rows.
        return resolver.ownToWatch.compactMap { bookBeforeSaving($0.bookID, resolver) }
    }

    /// Whether the book holds one of `content`'s foods of the person's own with other numbers or words.
    private func foodsDiffer(_ content: HouseholdRecipeContent) -> Bool {
        let own = content.foods.filter { !$0.source.isBundledReference && !$0.isRecipeFood }
        let held = book?.foods(Set(own.map(\.id))) ?? [:]
        return own.contains { food in
            guard var mine = held[food.id] else { return true }
            mine.lastVerified = food.lastVerified
            mine.tags = food.tags
            return mine != food
        }
    }

    // MARK: - Versions

    /// "My version" of somebody else's recipe: a recipe of the person's own, the way a fork is, with its own id and
    /// everything copied but the photo, and the link to the first recipe. Versions of versions point at the same first one. A web
    /// recipe's lines come as amounts where they can be read (``readPage``).
    public func version(of key: HouseholdRecipeKey) -> (copy: HouseholdBookCopy, link: HouseholdVersionLink)? {
        guard let shared = shelf.recipes[key], let content = readable(key), let link = newLink(to: key) else { return nil }
        return (HouseholdRecipeCopies.copy(content, ids: .fresh(content), photoDigest: nil, isTheirs: !shared.isMine, now: now()), link)
    }

    /// What the version editor opens with: somebody else's recipe with its foods, its lines as amounts. Nothing is made
    /// yet: ``newLink(to:)`` is the link for the recipe the person then saves.
    public func readable(_ key: HouseholdRecipeKey) -> HouseholdRecipeContent? {
        guard let content = resolver?.recipe(key)?.content else { return nil }
        guard content.recipe.ingredients.isEmpty, content.recipe.isWebImport, let readPage else { return content }
        return readPage(content)
    }

    /// The link of a version made now from `key`: to the first recipe, with its text and lines as they are.
    public func newLink(to key: HouseholdRecipeKey) -> HouseholdVersionLink? {
        guard let shared = shelf.recipes[key] else { return nil }
        let original = shared.body.original ?? key
        // Not known while this device can't read the first recipe.
        return HouseholdVersionLink(original: original, basedOn: shelf.recipes[original]?.fullText,
                                    kept: readable(original).map(HouseholdKeptOriginal.init))
    }

    /// The person saved a version they made in the editor: `link` is what ``newLink(to:)`` gave when it opened, so a
    /// change the original made meanwhile is still offered.
    public func versionSaved(_ id: UUID, link: HouseholdVersionLink) {
        guard shelf.isIn else { return }
        if isShared(id) {
            ledger.note(shelf.item(ofBook: id)) { $0.link = link }
        } else {
            ledger.setLink(link, ofBook: id)
        }
        noted()
    }

    /// The link of a version, from its row, from what waits, or from this device while it is just yours.
    public func link(ofBook id: UUID) -> HouseholdVersionLink? {
        let item = shelf.item(ofBook: id)
        if let waiting = ledger.waiting(for: item)?.link { return waiting }
        if let body = shelf.own[item]?.recipe?.body, let original = body.original {
            return HouseholdVersionLink(original: original, basedOn: body.basedOn, kept: body.kept)
        }
        return ledger.link(ofBook: id)
    }

    /// The offer on a version: shown while the original's text is not the one it was based on, with what changed. Keep
    /// mine and Use it here too each end it.
    public func offer(ofBook id: UUID) -> HouseholdVersionOffer? {
        guard let link = link(ofBook: id), let key = link.original, let original = shelf.recipes[key],
              let basedOn = link.basedOn, basedOn != original.fullText, let now = readable(key) else { return nil }
        var changes: [HouseholdOriginalChange] = []
        if let kept = link.kept, let mine = resolver?.shownContent(ofBook: id) {
            changes = HouseholdOriginalComparison(kept: kept, now: HouseholdKeptOriginal(now), yours: HouseholdKeptOriginal(mine)).changes
        }
        return HouseholdVersionOffer(bookID: id, original: key, changes: changes)
    }

    /// What each line of a version is beside the original it was made from ("Was kidney beans", "New in yours"), in the
    /// order of `lines`; empty when the original's lines are not kept.
    public func lineMarks(_ lines: HouseholdRecipeContent, link: HouseholdVersionLink) -> [HouseholdVersionLineMark] {
        link.kept.map { HouseholdOriginalComparison.marks(HouseholdKeptOriginal.lines(of: lines), beside: $0) } ?? []
    }

    /// "Keep mine": the version stays as it is, and this state of the original is not offered again.
    public func keepMine(_ id: UUID) {
        moveBasedOn(id)
        noted()
    }

    /// "Use it here too": the version with what the original changed brought in, for the store to save. What the person
    /// changed themself stays, and so do its id, its photo and the notes. Call ``tookOriginal(_:)`` once it is saved.
    public func originalForVersion(_ id: UUID) -> HouseholdBookCopy? {
        guard let link = link(ofBook: id), let key = link.original, offer(ofBook: id) != nil,
              let original = readable(key), let mine = resolver?.shownContent(ofBook: id) else { return nil }
        // Without the lines as they were, nothing says what is the person's own: the original's words, whole.
        let kept = link.kept ?? HouseholdKeptOriginal(mine)
        let merged = HouseholdOriginalComparison.merged(original, into: mine, kept: kept)
        return HouseholdRecipeCopies.bringingNew(merged, held: mine)
    }

    /// The store saved the original's changes into the version: a new edit by the version's author.
    public func tookOriginal(_ id: UUID) {
        moveBasedOn(id)
        recipeSaved(id)
    }

    /// Both answers move the digest and the kept lines, together.
    private func moveBasedOn(_ id: UUID) {
        guard let held = link(ofBook: id), let key = held.original, let original = shelf.recipes[key] else { return }
        let moved = HouseholdVersionLink(original: key, basedOn: original.fullText, kept: readable(key).map(HouseholdKeptOriginal.init))
        if isShared(id) {
            ledger.note(shelf.item(ofBook: id)) { $0.link = moved }
        } else {
            ledger.setLink(moved, ofBook: id)
        }
    }

    // MARK: - Answers

    /// "Share it": the change made on another device goes up, with what an older Fernlet drops taken from the row.
    public func shareChange(_ question: HouseholdRecipeQuestion) {
        guard case .changedOnAnotherDevice = question.kind,
              let content = book?.content(of: question.bookID, sharedRecipes: resolver?.sharedBookIDs ?? []) else { return }
        noteText(content, item: question.item, isAnArrivedCopy: true)
        noted()
    }

    /// "Keep it in my book only": this text is not offered again, on any of the person's devices.
    public func leaveChange(_ question: HouseholdRecipeQuestion) async {
        guard case .changedOnAnotherDevice = question.kind else { return }
        await answer(question, .leave)
    }

    /// "Keep sharing": the household goes on showing it, and nobody is asked again.
    public func keepSharing(_ question: HouseholdRecipeQuestion) async {
        guard case .goneFromTheBook = question.kind else { return }
        await answer(question, .keepSharing)
    }

    /// "Remove for everyone".
    public func removeForEveryone(_ question: HouseholdRecipeQuestion) {
        guard case .goneFromTheBook = question.kind else { return }
        stopSharing(item: question.item, bookID: question.bookID)
    }

    /// An own shared recipe the book does not hold, as a recipe to put back in it: "Put it back in my book", an
    /// edit made from the household's copy, or the copy on leaving. Under its own id, or, where this device knows
    /// that id was deleted, under one worked out from it. Call ``wasPutBack(_:as:)`` once it is written.
    public func recipeToPutBack(_ item: HouseholdItemID) -> HouseholdBookCopy? {
        guard let row = shelf.own[item], row.isLive, let shared = row.recipe, let book, book.ownRecipe(shared.bookID) == nil else { return nil }
        let deleted = book.deletedIDs
        let top = shared.content.recipe.id
        let ids = HouseholdCopyIDs(
            recipe: { HouseholdRecipeCopies.returnID(of: $0 == top ? shared.bookID : $0, deleted: deleted) },
            food: { HouseholdRecipeCopies.returnID(of: $0.id, deleted: deleted) })
        return HouseholdRecipeCopies.copy(HouseholdRecipeCopies.standingAlone(shared, in: shelf), ids: ids,
                                          photoDigest: shared.photoDigest, isTheirs: false, now: now())
    }

    /// The store wrote the recipe back as `id`. The item keeps its own id, so plans, versions, the tag and the
    /// photo hold; the row says which recipe of the book it is.
    public func wasPutBack(_ item: HouseholdItemID, as id: UUID) async {
        guard let shared = shelf.own[item]?.recipe else { return }
        let question = HouseholdRecipeQuestion(item: item, bookID: shared.bookID, name: shared.content.recipe.name,
                                               kind: .goneFromTheBook(personDeletedIt: book?.deletedIDs.contains(shared.bookID) == true))
        if id != shared.bookID { ledger.note(item) { $0.bookID = id } }
        noted()
        await answer(question, .putBack)
    }

    // MARK: - Copies

    /// What to do about the copies made when the person is out, now.
    public func copiesDecision(syncIsOn: Bool, lastImportAt: Date?) async -> HouseholdCopiesDecision {
        let replica = await session.replica
        guard let book else { return .nothing }
        let standing = replica.outStanding
        let ids = Set(await reading(replica).recipes.values.filter { !$0.isMine }
            .map { HouseholdRecipeCopies.copyID(household: replica.household, recordName: $0.recordName) })
        return HouseholdCopiesInputs(
            personIsOut: replica.personIsOut, leftHere: standing.leftHere, hadAnotherDevice: standing.hadAnotherDevice,
            begunHere: ledger.copiesBegunAt != nil, syncIsOn: syncIsOn, learnedAt: standing.since, lastImportAt: lastImportAt,
            alreadyMade: ledger.copiesMadeAt != nil,
            someAreInTheBook: !book.ownRecipeIDs.isDisjoint(with: ids)).decision
    }

    /// Every copy to make for a person who is out on every device: the others' recipes, and this person's own ones
    /// that the book does not hold or holds older. Empty while the person is in: one device out is not the person
    /// out.
    public func leavingCopies() async -> HouseholdLeavingCopies {
        let replica = await session.replica
        guard replica.personIsOut else { return HouseholdLeavingCopies() }
        var read = await reading(replica)
        ledger.noteAuthors(of: &read)
        shelf = read
        var out = await othersCopies(in: replica)
        for shared in shelf.ownLive {
            if let back = recipeToPutBack(shared.key.item) {
                out.returned.append(back)
            } else if let brought = broughtUpToDate(shared) {
                out.brought.append(brought)
            }
        }
        follow(&out, household: replica.household)
        return out
    }

    /// What the person's own recipes and plans that pointed at a recipe of the household point at from now on: its copy, or,
    /// where there is none (they deleted it, or it can't be copied), a food of their own with its numbers.
    private func follow(_ out: inout HouseholdLeavingCopies, household: HouseholdID) {
        let held = book?.ownRecipeIDs ?? [], made = out.copyIDs
        for shared in shelf.recipes.values where !shared.isMine && shelf.answers(shared) {
            let id = HouseholdRecipeCopies.copyID(household: household, recordName: shared.recordName)
            if made.contains(id) || held.contains(id) {
                out.renames[shared.recipeID] = id
            } else if let content = resolver?.recipe(shared.key)?.content, let stand = RecipeFood.make(for: content.recipe, foodItems: content.foods) {
                var food = RecipeFoodSync.frozen(stand)
                food.id = HouseholdRecipeCopies.foodID(household: household, food: food)
                out.standIns[shared.recipeID] = food
            }
        }
        // An own one that was put back under another id, or is now.
        for shared in shelf.ownLive where shared.recipeID != shared.bookID { out.renames[shared.recipeID] = shared.bookID }
        for (shared, back) in zip(shelf.ownLive.filter { book?.ownRecipe($0.bookID) == nil }, out.returned) where shared.recipeID != back.recipe.id {
            out.renames[shared.recipeID] = back.recipe.id
            out.renames[shared.bookID] = back.recipe.id
        }
        out.renames = out.renames.filter { $0.key != $0.value && !held.contains($0.key) }
    }

    /// "Copy the others' recipes to my book", for the one who lives there alone: the same copies, while still in.
    public func othersCopies() async -> HouseholdLeavingCopies {
        await othersCopies(in: await session.replica)
    }

    /// Notes that this device is about to write the copies.
    public func leavingCopiesAreBegun() {
        ledger.copiesBegunAt = ledger.copiesBegunAt ?? now()
        save()
    }

    /// Notes that the copies made because the person is out ARE SAVED: call it once the book says so, not before. Whose each was is kept by the app, beside the
    /// book: the household's own folder goes.
    public func leavingCopiesWereMade() {
        ledger.noteCopies(at: now())
        save()
    }

    private func othersCopies(in replica: HouseholdReplica) async -> HouseholdLeavingCopies {
        let held = book?.ownRecipeIDs ?? []
        let deleted = book?.deletedIDs ?? []
        var out = HouseholdLeavingCopies()
        // R2: bounded by the rows one phone holds.
        for shared in shelf.recipes.values.filter({ !$0.isMine }).sorted(by: { $0.key < $1.key }) {
            let id = HouseholdRecipeCopies.copyID(household: replica.household, recordName: shared.recordName)
            // One copied before, or copied and then deleted by the person, is not made again.
            guard !held.contains(id), !deleted.contains(id) else { continue }
            let content = resolver?.recipe(shared.key)?.content ?? shared.content
            let copy = HouseholdRecipeCopies.copy(content, ids: copyIDs(of: shared, household: replica.household),
                                                  photoDigest: shared.photoDigest, isTheirs: true, now: now())
            out.copies.append(copy)
            out.tags[id] = shared.key.author
        }
        out.copies = HouseholdRecipeCopies.withoutLoops(out.copies)
        return out
    }

    /// The ids of one copy: a recipe it uses that is shared as its own item gets that item's copy's id, so that the
    /// two copies are linked and nothing is made twice.
    private func copyIDs(of shared: HouseholdSharedRecipe, household: HouseholdID) -> HouseholdCopyIDs {
        let shelf = shelf
        return HouseholdCopyIDs(recipe: { id in
            let key = HouseholdRecipeKey(author: shared.key.author, item: HouseholdItemID(uuid: id))
            if let item = shelf.recipes[key] { return HouseholdRecipeCopies.copyID(household: household, recordName: item.recordName) }
            return HouseholdRecipeCopies.copyID(household: household, recordName: shared.recordName, block: id)
        }, food: { HouseholdRecipeCopies.foodID(household: household, food: $0) })
    }

    /// An own recipe the book holds an older text of, as the household had it: going out is the person's act, and
    /// the household's copy is gone after it.
    private func broughtUpToDate(_ shared: HouseholdSharedRecipe) -> HouseholdRecipeContent? {
        guard let book, let held = book.ownRecipe(shared.bookID) else { return nil }
        let content = book.content(of: shared.bookID, sharedRecipes: [])
        guard HouseholdRecipeMerge.shown(shared, book: content, ledger: ledger) == .row else { return nil }
        let merged = HouseholdRecipeMerge.merged(shared.content, into: held)
        var same = merged.recipe
        same.updatedAt = held.updatedAt
        return same == held ? nil : merged
    }
}

extension HouseholdReplica {
    /// How this person went, for the copies: whether they left on this device, whether they ever had another, and
    /// since when this device knows.
    public var outStanding: (leftHere: Bool, hadAnotherDevice: Bool, since: Date?) {
        let others = roster.view.memberships.contains { $0.member == me && $0.keys.signing != device.signing }
        var leftHere = false
        if case .out(let ending) = deviceStanding { leftHere = ending == .leftHere }
        switch status {
        case .left(let at), .takenOut(let at): return (leftHere, others, learnedGone[me] ?? at)
        case .active, .ownShelfGone, .suspended, .askingToLeave, .leaving: return (leftHere, others, learnedGone[me])
        }
    }
}
