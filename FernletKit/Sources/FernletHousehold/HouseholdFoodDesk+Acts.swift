// HouseholdFoodDesk+Acts.swift
// FernletHousehold
//
// Writing acts on foods down (household step 2e; plan section 18, rule 1). Each of these is called by a save path of the
// store's, after the save, and by nothing else: never by a sync, a migration, a reload, a logged meal or a recipe that took a
// copy. An act is written only for a food that is in the household, or on its way in.

import FernletDomainModel
import FernletFoundation
import Foundation

extension HouseholdFoodDesk {
    // MARK: - In and out

    /// Puts foods of the person's own in the household: the switch on one, the put-in screen's list, or a new one. Sharing
    /// again what was taken out is the same item, so its versions find it again. One of Fernlet's own list, the stand-in of a
    /// recipe, and one that would not read on the others' devices are not put in (``outcomes``).
    public func share(_ ids: [UUID]) {
        readOwnIfNeeded()
        guard shelf.isIn else { return }
        // Each food once, and what is noted for one says nothing of another: one reading serves them all.
        let reader = reader
        var seen: Set<HouseholdItemID> = []
        // R2: bounded by the rows one shelf holds (the ledger refuses more).
        for id in ids {
            let item = reader.item(ofBook: id), row = shelf.own[item], at = now()
            guard seen.insert(item).inserted else { continue }
            guard let food = reader.shown(ofBook: id, evenIfTakenOut: true)?.food, !food.source.isBundledReference, !food.isRecipeFood,
                  isFit(food, item: item) else { continue }
            let link = ledger.links[id.uuidString], act = HouseholdFoodTextAct(at: at, startedFrom: startedFrom(item), food: food)
            // Said already, here or before it was taken out: what the other device of theirs made of it meanwhile stands.
            let isSaid = reader.theirSide(item)?.digest.full == HouseholdRecipeParts.food(food).full
            ledger.note(item) { acts in
                if !isSaid { acts.noteText(act) }
                acts.noteSharing(true, at: at, startedFrom: row?.rowDigest)
                if let link { acts.link = link }
                if item.uuid != id { acts.bookID = id }
            }
        }
        noted()
    }

    /// Takes a food out of the household, for everyone. The person's own stays. `id` is the food's own, or, for one this device's
    /// foods do not hold, the one its entry says.
    public func stopSharing(_ id: UUID) {
        readOwnIfNeeded()
        let reader = reader, item = reader.item(ofBook: id)
        guard shelf.isIn, reader.isIn(item) else { return }
        let at = now(), startedFrom = shelf.own[item]?.rowDigest
        // A version's answer that has not gone up goes nowhere with the removal: it is kept here, for when it is shared again.
        if let link = link(ofBook: id, reader: reader) { ledger.setLink(link, ofBook: id) }
        if let food = reader.own[id] { ledger.takenOutAs[item.hex] = HouseholdRecipeParts.food(food).token }
        ledger.note(item) { $0.noteSharing(false, at: at, startedFrom: startedFrom) }
        outcomes[item] = nil
        noted()
    }

    /// Whether a food of the person's own is in the household, or an act here says it will be.
    public func isShared(_ id: UUID) -> Bool {
        let reader = reader
        return reader.isIn(reader.item(ofBook: id))
    }

    /// The person's own foods that are in the household or on their way, by their own ids: an ingredient typed under the name of
    /// one, with other numbers, becomes a food of its own instead of changing it for everyone.
    public var sharedFoodIDs: Set<UUID> { Set(reader.watched.map(\.bookID)) }

    // MARK: - Saves

    /// What to write into the person's own foods before ANY save of theirs: each shared one of which the household's copy is
    /// the newer, as it is shown. A save of one field would otherwise bring an old text back for everyone. None, as a rule.
    /// Nobody typed this here, so the store is to write it as what was brought, not as an edit of now.
    public func foodsBeforeAnySave() -> [FoodItem] {
        readOwnIfNeeded()
        let reader = reader
        // R2: bounded by this person's own rows.
        let shown = reader.watched.compactMap { reader.shown(ofBook: $0.bookID) }
        saidBeforeSave = Dictionary(shown.map { ($0.food.id, HouseholdRecipeParts.food($0.food)) }, uniquingKeysWith: { first, _ in first })
        return shown.filter { $0.pick == .household }.map(\.food)
    }

    /// The person saved a new product or food on this device: scanned, looked up, made by hand, or a version. It starts in the
    /// household when `shares` says so; with `nil`, where products are on here. For an ingredient typed into a recipe, and for a
    /// copy a recipe took, call it with `false`, or not at all. `link` is a version's (``version(of:)``).
    public func foodCreated(_ id: UUID, shares: Bool? = nil, link: HouseholdFoodLink? = nil) {
        guard shelf.isIn else { return }
        if let link { ledger.setLink(link, ofBook: id) }
        let isCopy = reader.own[id]?.isHouseholdCopy == true
        if shares ?? (shelf.isOn && !isCopy) { share([id]) } else { noted() }
    }

    /// The person saved one of their foods again: typed over, its label scanned again, or looked up again.
    public func foodSaved(_ id: UUID) {
        readOwnIfNeeded()
        let reader = reader, item = reader.item(ofBook: id)
        guard shelf.isIn, reader.isIn(item), let food = reader.own[id] else { return }
        let digest = HouseholdRecipeParts.food(food)
        // Nothing of it was changed: what stands otherwise here came from a device where no household is shown, and the person is
        // asked about that.
        if let before = saidBeforeSave.removeValue(forKey: id), before.full == digest.full { return }
        guard reader.theirSide(item)?.digest.full != digest.full, isFit(food, item: item) else { return }
        noteText(food, item: item)
        noted()
    }

    /// The person deleted a food of theirs on this device: it goes for everyone (the screen said so first). With products off
    /// here it goes from their own only, and the household keeps it (rule 8). One that only waited to go up never does.
    public func foodDeleted(_ id: UUID) {
        readOwnIfNeeded()
        guard shelf.isIn else { return }
        let reader = reader, item = reader.item(ofBook: id), at = now(), startedFrom = shelf.own[item]?.rowDigest
        ledger.setLink(nil, ofBook: id)
        outcomes[item] = nil
        if reader.isIn(item), shelf.isOn {
            ledger.note(item) { $0.noteSharing(false, at: at, startedFrom: startedFrom) }
        } else {
            ledger.dropAllButAStop(item)
        }
        noted()
    }

    // MARK: - Put back

    /// An own shared food this device's foods do not hold, as a food to write among them before the person edits it here. Under
    /// its own id, or, where this device knows that id was deleted, one worked out from it. Call ``wasPutBack(_:as:)`` once it
    /// is written.
    public func foodToPutBack(_ key: HouseholdFoodKey) -> FoodItem? {
        guard key.author == shelf.me, let row = shelf.own[key.item], row.isLive, let shared = row.food, let book else { return nil }
        let reader = reader
        guard reader.own[shared.bookID] == nil else { return nil }
        var food = reader.theirSide(key.item)?.food ?? shared.food
        food.id = HouseholdRecipeCopies.returnID(of: shared.bookID, deleted: book.deletedIDs)
        return reader.own[food.id] == nil ? food : nil
    }

    /// The store wrote it back as `id`. The item keeps its own, and the row says which food of the person's it is.
    public func wasPutBack(_ key: HouseholdFoodKey, as id: UUID) {
        guard shelf.own[key.item]?.food.map({ $0.bookID != id }) == true else { return }
        ledger.note(key.item) { $0.bookID = id }
        noted()
    }

    // MARK: - Answers

    /// "Share it": the change made on another device goes up.
    public func shareChange(_ question: HouseholdFoodQuestion) {
        let reader = reader
        guard let food = reader.shown(ofBook: question.bookID)?.food else { return }
        // What an older Fernlet is known to drop comes back from the household's copy.
        let whole = HouseholdRecipeOlderBuilds.isBare(food) ? HouseholdRecipeOlderBuilds.restored(food, from: question.theirs) : food
        guard isFit(whole, item: question.item) else { return }
        noteText(whole, item: question.item)
        noted()
    }

    /// Leave it: this change stays the person's own, and is not offered again on any of their devices.
    public func leaveChange(_ question: HouseholdFoodQuestion) async { await answer(question, .leave) }

    // MARK: - Pieces

    /// Writes the link of a version down: with its row, or on this device while it is just yours.
    func setLink(_ link: HouseholdFoodLink, ofBook id: UUID) {
        let reader = reader, item = reader.item(ofBook: id)
        if reader.isIn(item) { ledger.note(item) { $0.link = link } } else { ledger.setLink(link, ofBook: id) }
    }

    /// The row a new act starts from: the one on this device, also while it has not reached the shelf.
    private func startedFrom(_ item: HouseholdItemID) -> Data? { ledger.carried[item.hex]?.row ?? shelf.own[item]?.rowDigest }

    private func noteText(_ food: FoodItem, item: HouseholdItemID) {
        let act = HouseholdFoodTextAct(at: now(), startedFrom: startedFrom(item), food: food)
        ledger.note(item) { $0.noteText(act) }
    }

    /// Whether a food can be put in: the others' devices would read it, and it fits a row. Said on its page where it can't. One
    /// number that is none would make the whole ledger unwritable, so it is asked before anything is noted.
    private func isFit(_ food: FoodItem, item: HouseholdItemID) -> Bool {
        let bytes = try? HouseholdRecipeCoding.encoder().encode(HouseholdRecipeSending.outgoing(food))
        let isFit = bytes.map { $0.count < HouseholdBounds.maxBodyBytes && HouseholdFoodBody.isReadable(food) } ?? false
        outcomes[item] = isFit ? nil : .tooLarge
        if !isFit { FernletAuditLog.log("household.foods.notFit", context: ["bytes": "\(bytes?.count ?? 0)"]) }
        return isFit
    }
}
