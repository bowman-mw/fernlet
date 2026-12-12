// HouseholdRecipeQuestions.swift
// FernletHousehold
//
// The two things a person is asked about their shared recipes, and when (household step 2d; plan section 18, rules
// 3 and 8). Both are asked of the person, once, never of the device: the answer is kept in their drawer, so their
// other device does not ask too.
//
//   - A change that arrived by their own sync, made where no household is shown: never sent by itself; a day later
//     its page offers to share it.
//   - A shared recipe that is gone from the book any other way than by deleting it here: nothing is removed, it is
//     shown from the household's copy, and a day later the person is asked.

import FernletCrypto
import FernletDomainModel
import Foundation

/// Something to ask the person about one of their shared recipes.
public nonisolated struct HouseholdRecipeQuestion: Equatable, Sendable, Identifiable {
    /// What is asked.
    public enum Kind: Equatable, Sendable {
        /// The book holds words the household does not have, made on a device where no household is shown: share
        /// them, or leave them in the book only.
        case changedOnAnotherDevice(HouseholdTextDigest)
        /// The book no longer holds the recipe: keep sharing it, remove it for everyone, or put it back in the
        /// book. `personDeletedIt` when a deletion mark says that the person deleted it on another device.
        case goneFromTheBook(personDeletedIt: Bool)
    }

    /// The recipe's item.
    public let item: HouseholdItemID
    /// Which recipe of the book it is, or was.
    public let bookID: UUID
    /// Its name, as the household has it.
    public let name: String
    /// What is asked.
    public let kind: Kind

    /// Which answer answers it: the same on each of the person's devices.
    public var id: HouseholdItemID { HouseholdRecipeAnswer.item(for: self) }

    /// Makes one from its parts.
    public init(item: HouseholdItemID, bookID: UUID, name: String, kind: Kind) {
        self.item = item
        self.bookID = bookID
        self.name = name
        self.kind = kind
    }
}

/// What the person answered.
public nonisolated enum HouseholdRecipeAnswer: String, Sendable {
    /// The change stays in the book only.
    case leave
    /// Go on sharing the recipe though the book has none.
    case keepSharing = "keep"
    /// Put back in the book.
    case putBack = "back"

    /// The drawer item an answer is kept under: a digest of the recipe and the question, so that another change,
    /// or a deletion that arrives after the recipe was put back, is another question.
    static func item(for question: HouseholdRecipeQuestion) -> HouseholdItemID {
        switch question.kind {
        case .changedOnAnotherDevice(let text): return item(question.item, 0x01, Data(text.hex.utf8))
        case .goneFromTheBook(let deleted): return gone(question.item, book: question.bookID, deleted: deleted)
        }
    }

    static func gone(_ item: HouseholdItemID, book: UUID, deleted: Bool) -> HouseholdItemID {
        self.item(item, deleted ? 0x03 : 0x02, HouseholdItemID(uuid: book).bytes)
    }

    private static func item(_ item: HouseholdItemID, _ question: UInt8, _ detail: Data) -> HouseholdItemID {
        HouseholdItemID(unchecked: HouseholdDigest.sixteen(FernletCryptoPurpose.Hash.householdRecipeV1,
                                                           [Data([0x03, question]), item.bytes, detail]))
    }

    /// The bytes an answer is written with: one JSON object with the answer and the recipe's item (frozen: the
    /// drawer's rows last). The item is there so that the answers of a recipe that is no longer shared can go.
    func body(for item: HouseholdItemID) -> Data {
        Data(#"{"answer":"\#(rawValue)","item":"\#(item.hex)"}"#.utf8)
    }

    /// Reads an answer back; `nil` for one this build does not know.
    static func read(_ body: Data) -> (answer: HouseholdRecipeAnswer, item: HouseholdItemID)? {
        guard let fields = try? JSONDecoder().decode([String: String].self, from: body),
              let answer = fields["answer"].flatMap(HouseholdRecipeAnswer.init(rawValue:)),
              let item = fields["item"].flatMap(HouseholdHex.bytes).flatMap({ HouseholdItemID($0) }) else { return nil }
        return (answer, item)
    }
}

extension HouseholdRecipeLedger {
    /// How long a change that arrived, or a recipe that is missing, waits before the person is asked: the other
    /// device's copy may still be on its way.
    static let questionWait: TimeInterval = 24 * 60 * 60

    /// Looks at the book after a refresh has finished: what arrived, what went missing, which texts are old. Called
    /// at no other time, so no question is asked before a refresh has finished. Writes nothing but this ledger.
    ///
    /// `kept` gives the parts of a recipe of the book that stand though the household says something else
    /// (``HouseholdRecipeMerge``): what the person is asked about. `nil` for one the book does not hold.
    @MainActor
    mutating func look(at shelf: HouseholdRecipeShelf, now: Date, kept: (UUID) -> [HouseholdPartEntry]?) {
        // With recipes off here nothing is asked, and what the shelf last said is not to be trusted (rule 10).
        guard shelf.isIn, shelf.isOn else { return }
        let live = shelf.ownLive
        // R2: bounded by this person's own rows (HouseholdBounds.maxRowsPerShelf).
        for recipe in live {
            let item = recipe.key.item
            noteOld(recipe.body.earlier, item: item)
            guard let held = kept(recipe.bookID) else {
                arrived[item.hex] = nil
                if onceHeld.contains(item.hex), missingSince[item.hex] == nil { missingSince[item.hex] = now }
                continue
            }
            onceHeld.insert(item.hex)
            missingSince[item.hex] = nil
            noteArrival(held, of: item, now: now)
        }
        forget(itemsOtherThan: Set(live.map(\.key.item)))
        forgetTexts(itemsOtherThan: Set(shelf.own.keys))
        lookedAt = now
    }

    private mutating func noteArrival(_ kept: [HouseholdPartEntry], of item: HouseholdItemID, now: Date) {
        guard waiting(for: item)?.text == nil, !kept.isEmpty else {
            arrived[item.hex] = nil
            return
        }
        let text = HouseholdTextDigest(change: kept)
        if arrived[item.hex]?.text != text { arrived[item.hex] = HouseholdArrivedText(text: text, since: now) }
    }

    /// What to ask now, in item order. `at` is when the last refresh finished; `answers` are the drawer's.
    public func questions(shelf: HouseholdRecipeShelf, deleted: Set<UUID>,
                          answers: [HouseholdItemID: HouseholdRecipeAnswer], at: Date) -> [HouseholdRecipeQuestion] {
        guard shelf.isIn, shelf.isOn else { return [] }
        return shelf.ownLive.compactMap { recipe in
            guard waiting(for: recipe.key.item)?.sharing == nil else { return nil }
            return change(recipe, answers: answers, at: at) ?? gone(recipe, shelf: shelf, deleted: deleted, answers: answers, at: at)
        }
    }

    private func change(_ recipe: HouseholdSharedRecipe, answers: [HouseholdItemID: HouseholdRecipeAnswer],
                        at: Date) -> HouseholdRecipeQuestion? {
        guard let arrived = arrived[recipe.key.item.hex], at.timeIntervalSince(arrived.since) >= Self.questionWait else { return nil }
        let question = HouseholdRecipeQuestion(item: recipe.key.item, bookID: recipe.bookID, name: recipe.content.recipe.name,
                                               kind: .changedOnAnotherDevice(arrived.text))
        return answers[question.id] == nil ? question : nil
    }

    private func gone(_ recipe: HouseholdSharedRecipe, shelf: HouseholdRecipeShelf, deleted: Set<UUID>,
                      answers: [HouseholdItemID: HouseholdRecipeAnswer], at: Date) -> HouseholdRecipeQuestion? {
        // None while the shelf is gone or just made again: the other device may have been wiped.
        guard shelf.isSettled, let since = missingSince[recipe.key.item.hex] else { return nil }
        let wasDeleted = deleted.contains(recipe.bookID)
        guard wasDeleted || at.timeIntervalSince(since) >= Self.questionWait else { return nil }
        let question = HouseholdRecipeQuestion(item: recipe.key.item, bookID: recipe.bookID, name: recipe.content.recipe.name,
                                               kind: .goneFromTheBook(personDeletedIt: wasDeleted))
        let before = answers[HouseholdRecipeAnswer.gone(recipe.key.item, book: recipe.bookID, deleted: false)]
        // Asked once more only where the recipe had been put back and a deletion mark arrived after that.
        guard answers[question.id] == nil, before == nil || (wasDeleted && before == .putBack) else { return nil }
        return question
    }
}
