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
    /// The original as it is now.
    public let content: HouseholdRecipeContent
}

extension HouseholdRecipeDesk {
    // MARK: - Before an own save

    /// What the book should hold before the person edits their recipe `id` here: the household's copy put together
    /// with the book's, when that is what they see (rule 6: "the book takes it at the person's next own save there,
    /// as a merge"). `nil` when the book already holds what they see. The store writes it as part of the save, so
    /// that a save of one field (Makes) can't bring an old text back.
    public func bookBeforeSaving(_ id: UUID) -> HouseholdRecipeContent? {
        guard let book, let resolver, let held = book.ownRecipe(id), let shown = resolver.shownContent(ofBook: id),
              let shared = resolver.shared(ofBook: id), shelf.isOn,
              HouseholdRecipeMerge.shown(shared, book: book.content(of: id, sharedRecipes: resolver.sharedBookIDs),
                                         ledger: ledger) == .row else { return nil }
        var same = shown.recipe
        same.updatedAt = held.updatedAt
        return same == held ? nil : shown
    }

    // MARK: - Versions

    /// "My version" of somebody else's recipe: a recipe of the person's own, the way a fork is, with its own id and
    /// everything copied, and the link to the first recipe. Versions of versions point at the same first one.
    public func version(of key: HouseholdRecipeKey) -> (copy: HouseholdBookCopy, link: HouseholdVersionLink)? {
        guard let shared = shelf.recipes[key], let resolved = resolver?.recipe(key) else { return nil }
        let original = shared.body.original ?? key
        // Based on the first recipe as it is now; not known while this device can't read it.
        let link = HouseholdVersionLink(original: original, basedOn: shelf.recipes[original]?.fullText)
        return (HouseholdRecipeCopies.copy(resolved.content, ids: .fresh(resolved.content), photoDigest: shared.photoDigest,
                                           now: now()), link)
    }

    /// The link of a version, from its row, from what waits, or from this device while it is just yours.
    public func link(ofBook id: UUID) -> HouseholdVersionLink? {
        let item = shelf.item(ofBook: id)
        if let waiting = ledger.waiting(for: item)?.link { return waiting }
        if let body = shelf.own[item]?.recipe?.body, let original = body.original {
            return HouseholdVersionLink(original: original, basedOn: body.basedOn)
        }
        return ledger.link(ofBook: id)
    }

    /// The offer on a version: shown while the original's text is not the one it was based on. Keep mine and Use it
    /// here too each end it.
    public func offer(ofBook id: UUID) -> HouseholdVersionOffer? {
        guard let link = link(ofBook: id), let key = link.original, let original = shelf.recipes[key],
              let basedOn = link.basedOn, basedOn != original.fullText, let resolved = resolver?.recipe(key) else { return nil }
        return HouseholdVersionOffer(bookID: id, original: key, content: resolved.content)
    }

    /// "Keep mine": the version stays as it is, and this state of the original is not offered again.
    public func keepMine(_ id: UUID) {
        moveBasedOn(id)
        noted()
    }

    /// "Use it here too": the original's words as this version would hold them, for the store to save over it. The
    /// version keeps its id, its photo and the person's notes. Call ``tookOriginal(_:)`` once it is saved.
    public func originalForVersion(_ id: UUID) -> HouseholdBookCopy? {
        guard let offer = offer(ofBook: id), let held = book?.ownRecipe(id) else { return nil }
        var ids = HouseholdCopyIDs.fresh(offer.content)
        let top = offer.content.recipe.id
        let fresh = ids.recipe
        ids.recipe = { $0 == top ? id : fresh($0) }
        var copy = HouseholdRecipeCopies.copy(offer.content, ids: ids, photoDigest: nil, now: now())
        copy.recipe.notes = held.notes
        copy.recipe.createdAt = held.createdAt
        copy.recipe.parentRecipeID = held.parentRecipeID
        return copy
    }

    /// The store saved the original's words over the version: a new edit by the version's author.
    public func tookOriginal(_ id: UUID) {
        moveBasedOn(id)
        recipeSaved(id)
    }

    private func moveBasedOn(_ id: UUID) {
        guard let link = link(ofBook: id), let key = link.original, let original = shelf.recipes[key] else { return }
        let moved = HouseholdVersionLink(original: key, basedOn: original.fullText)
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
                                          photoDigest: shared.photoDigest, now: now())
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
        let ids = Set(HouseholdRecipeShelf(replica, previous: shelf, now: now()).recipes.values.filter { !$0.isMine }
            .map { HouseholdRecipeCopies.copyID(household: replica.household, recordName: $0.recordName) })
        return HouseholdCopiesInputs(
            personIsOut: replica.personIsOut, leftHere: standing.leftHere, hadAnotherDevice: standing.hadAnotherDevice,
            syncIsOn: syncIsOn, learnedAt: standing.since, lastImportAt: lastImportAt, alreadyMade: ledger.copiesMadeAt != nil,
            someAreInTheBook: !book.ownRecipeIDs.isDisjoint(with: ids)).decision
    }

    /// Every copy to make for a person who is out on every device: the others' recipes, and this person's own ones
    /// that the book does not hold or holds older. Empty while the person is in: one device out is not the person
    /// out.
    public func leavingCopies() async -> HouseholdLeavingCopies {
        let replica = await session.replica
        guard replica.personIsOut else { return HouseholdLeavingCopies() }
        shelf = HouseholdRecipeShelf(replica, previous: shelf, now: now())
        var out = await othersCopies(in: replica)
        for shared in shelf.ownLive {
            if let back = recipeToPutBack(shared.key.item) {
                out.returned.append(back)
            } else if let brought = broughtUpToDate(shared) {
                out.brought.append(brought)
            }
        }
        return out
    }

    /// "Copy the others' recipes to my book", for the one who lives there alone: the same copies, while still in.
    public func othersCopies() async -> HouseholdLeavingCopies {
        await othersCopies(in: await session.replica)
    }

    /// Notes that the copies were written, and whose each was: the tag stays on this device.
    public func copiesWereMade(_ copies: HouseholdLeavingCopies, isLeaving: Bool) {
        ledger.noteCopies(copies.tags, at: isLeaving ? now() : nil)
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
                                                  photoDigest: shared.photoDigest, now: now())
            out.copies.append(copy)
            out.tags[id] = shared.key.author
        }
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
