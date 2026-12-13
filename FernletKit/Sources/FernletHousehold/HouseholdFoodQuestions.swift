// HouseholdFoodQuestions.swift
// FernletHousehold
//
// The one thing a person is asked about their shared products and foods, and when (household step 2e; plan section 18, rule
// 3): a change that arrived by their own sync, made where no household is shown, is never sent by itself; a day later its page
// offers to share it. Asked of the person, once, never of the device: the answer is kept in their drawer. NOTHING is asked
// about a food that is missing from their own: the household's copy stays until they delete it from its page (owner,
// 2026-12-12).

import FernletCrypto
import FernletDomainModel
import Foundation

/// "You have the new one. Maple Street still has the one from before."
public nonisolated struct HouseholdFoodQuestion: Equatable, Sendable, Identifiable {
    /// The food's item.
    public let item: HouseholdItemID
    /// Which food of the person's it is.
    public let bookID: UUID
    /// What the household has.
    public let theirs: FoodItem
    /// What the person has.
    public let mine: FoodItem
    /// What their copy says: another change is another question.
    let text: HouseholdTextDigest

    init(item: HouseholdItemID, bookID: UUID, theirs: FoodItem, mine: FoodItem, text: HouseholdTextDigest) {
        self.item = item
        self.bookID = bookID
        self.theirs = theirs
        self.mine = mine
        self.text = text
    }

    /// The question about `mine`, which says something else than the household's `theirs`; `nil` for a food with no text.
    public init?(item: HouseholdItemID, bookID: UUID, theirs: FoodItem, mine: FoodItem) {
        guard let text = HouseholdTextDigest(hex: HouseholdRecipeParts.food(mine).full) else { return nil }
        self.init(item: item, bookID: bookID, theirs: theirs, mine: mine, text: text)
    }

    /// Which answer answers it: the same on each of the person's devices.
    public var id: HouseholdItemID {
        HouseholdItemID(unchecked: HouseholdDigest.sixteen(FernletCryptoPurpose.Hash.householdRecipeV1,
                                                           [Data([0x0A, 0x01]), item.bytes, Data(text.hex.utf8)]))
    }
}

/// What the person answered about a food. The recipes' answers lie in the same drawer: these tokens are none of theirs, so the
/// recipe desk neither reads nor tidies them.
nonisolated enum HouseholdFoodAnswer: String, Sendable {
    /// The change stays the person's own.
    case leave = "food-leave"

    /// The bytes an answer is written with: one JSON object with the answer and the food's item (frozen: the drawer's rows
    /// last). The item is there so that the answers of a food that is no longer shared can go.
    func body(for item: HouseholdItemID) -> Data { Data(#"{"answer":"\#(rawValue)","item":"\#(item.hex)"}"#.utf8) }

    /// Reads an answer back; `nil` for one of another kind.
    static func read(_ body: Data) -> (answer: HouseholdFoodAnswer, item: HouseholdItemID)? {
        guard let fields = try? JSONDecoder().decode([String: String].self, from: body),
              let answer = fields["answer"].flatMap(HouseholdFoodAnswer.init(rawValue:)),
              let item = fields["item"].flatMap(HouseholdHex.bytes).flatMap({ HouseholdItemID($0) }) else { return nil }
        return (answer, item)
    }
}

extension HouseholdFoodLedger {
    /// How long a change that arrived waits before the person is asked: the other device's act may still be on its way.
    static let questionWait: TimeInterval = 24 * 60 * 60

    /// Looks at the person's foods after a refresh has finished: what arrived, and which texts are old. Called at no other
    /// time, so no question is asked before a refresh has finished. Writes nothing but this ledger.
    mutating func look(_ reader: HouseholdFoodReader, now: Date) {
        // With products off here nothing is asked (rule 10).
        guard reader.shelf.isIn, reader.shelf.isOn else { return }
        // R2: bounded by this person's own rows.
        for shared in reader.shelf.ownLive {
            let item = shared.key.item
            noteOld(shared.body.earlier, item: item)
            guard waiting(for: item)?.text == nil, let held = reader.shown(ofBook: shared.bookID), held.pick == .book,
                  let text = HouseholdTextDigest(hex: HouseholdRecipeParts.food(held.food).full) else {
                arrived[item.hex] = nil
                continue
            }
            if arrived[item.hex]?.text != text { arrived[item.hex] = HouseholdArrivedText(text: text, since: now) }
        }
        forget(itemsOtherThan: Set(reader.shelf.own.keys), live: Set(reader.shelf.ownLive.map(\.key.item)))
        lookedAt = now
    }

    /// What to ask now, in item order. `at` is when the last refresh finished; `answered` are the drawer's.
    func questions(_ reader: HouseholdFoodReader, answered: Set<HouseholdItemID>, at: Date) -> [HouseholdFoodQuestion] {
        guard reader.shelf.isIn, reader.shelf.isOn else { return [] }
        return reader.shelf.ownLive.compactMap { shared in
            let item = shared.key.item
            guard waiting(for: item)?.sharing == nil, let arrived = arrived[item.hex], at.timeIntervalSince(arrived.since) >= Self.questionWait,
                  let held = reader.shown(ofBook: shared.bookID), held.pick == .book else { return nil }
            let question = HouseholdFoodQuestion(item: item, bookID: shared.bookID, theirs: shared.food, mine: held.food, text: arrived.text)
            return answered.contains(question.id) ? nil : question
        }
    }
}
