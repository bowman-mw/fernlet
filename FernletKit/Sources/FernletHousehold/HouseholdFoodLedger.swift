// HouseholdFoodLedger.swift
// FernletHousehold
//
// What this device remembers about the person's products and foods and the household (household step 2e): the acts that have
// not gone up, what the person's own food and the household last both said, which texts it knows to be old, what arrived by
// sync and when it was first noticed, and the link of a version that is still just yours. This device only: it never syncs,
// and it goes with the household's folder. One JSON file beside the recipes' one; the acts carry their food themselves.

import FernletDomainModel
import Foundation

/// Acts on a food that were carried out here, until the row that says them is on the person's shelf.
nonisolated struct HouseholdCarriedFood: Codable, Equatable, Sendable {
    /// The acts.
    var acts: HouseholdWaitingFood
    /// The digest of the row that says them.
    var row: Data
}

/// This device's small state about foods. A plain value; ``HouseholdFoodFiling`` writes it down.
public nonisolated struct HouseholdFoodLedger: Codable, Equatable, Sendable {
    /// The most old texts kept of one food: a body lists sixteen, and this device remembers longer.
    static let maxOldTexts = 64
    /// The most links kept for versions that are just yours.
    static let maxLinks = 1_000

    /// The household this is about, as hex. One of another household is never used (``of(_:filing:)``).
    var household = ""
    /// Acts that have not gone up, by item (hex).
    public internal(set) var waiting: [String: HouseholdWaitingFood] = [:]
    /// Acts carried out here that are not on the shelf yet, by item.
    var carried: [String: HouseholdCarriedFood] = [:]
    /// What the person's own food and the household last both said, by item, as digest tokens.
    var agreed: [String: String] = [:]
    /// What the person's own said when this device took it out of the household, by item, until it is there again.
    var takenOutAs: [String: String] = [:]
    /// What each was once, as found here, newest first.
    var oldTexts: [String: [String]] = [:]
    /// What arrived by sync and is not on the shelf, by item.
    var arrived: [String: HouseholdArrivedText] = [:]
    /// The link of each version that has no row yet, by the food's own id.
    var links: [String: HouseholdFoodLink] = [:]
    /// Who first shared each item somebody else shared, as this device saw it: both as hex.
    var firstAuthors: [String: String] = [:]
    /// When a refresh last finished and the foods were looked at: the questions stand from then until answered.
    var lookedAt: Date?

    /// The keys it is written with.
    enum CodingKeys: String, CodingKey {
        case household, waiting, carried, agreed, takenOutAs, oldTexts, arrived, links, firstAuthors, lookedAt
    }

    /// Nothing remembered.
    public init() {}

    /// Reads a ledger back. TOLERANT, as the recipes' is: one entry that can't be read is left out alone, since the acts that
    /// wait here exist nowhere else.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        household = try container.decode(String.self, forKey: .household)
        waiting = container.entries(.waiting)
        carried = container.entries(.carried)
        agreed = container.entries(.agreed)
        takenOutAs = container.entries(.takenOutAs)
        oldTexts = container.entries(.oldTexts)
        arrived = container.entries(.arrived)
        links = container.entries(.links)
        firstAuthors = container.entries(.firstAuthors)
        lookedAt = container.optional(.lookedAt)
    }

    /// The ledger written down for `household`, or an empty one: what was kept for another household says nothing about this.
    @MainActor
    static func of(_ household: HouseholdID, filing: any HouseholdFoodFiling) -> HouseholdFoodLedger {
        if let kept = filing.loadFoodLedger(), kept.household == household.hex { return kept }
        var fresh = HouseholdFoodLedger()
        fresh.household = household.hex
        return fresh
    }

    // MARK: - Acts

    /// The acts waiting for `item`.
    public func waiting(for item: HouseholdItemID) -> HouseholdWaitingFood? { waiting[item.hex] }

    /// Changes the acts waiting for `item`. Refuses a new food past what one shelf can hold. Returns whether it was written.
    @discardableResult
    mutating func note(_ item: HouseholdItemID, _ change: (inout HouseholdWaitingFood) -> Void) -> Bool {
        guard waiting[item.hex] != nil || waiting.count < HouseholdBounds.maxRowsPerShelf else { return false }
        var acts = waiting[item.hex] ?? HouseholdWaitingFood()
        change(&acts)
        waiting[item.hex] = acts.isEmpty ? nil : acts
        // What the person did here settles what had arrived.
        if acts.text != nil { arrived[item.hex] = nil }
        return true
    }

    /// Forgets the acts waiting for `item`: the food is gone. A "stop sharing" among them still stands.
    mutating func dropAllButAStop(_ item: HouseholdItemID) {
        var left = HouseholdWaitingFood()
        if let sharing = waiting[item.hex]?.sharing, !sharing.shares { left.sharing = sharing }
        waiting[item.hex] = left.isEmpty ? nil : left
    }

    /// Takes the acts `done` off `item`, as `outcome` says. Acts that wait, stay.
    mutating func settle(_ item: HouseholdItemID, done: HouseholdWaitingFood, outcome: HouseholdFoodOutcome) {
        switch outcome {
        case .waits, .needsUpdate: return
        case .overtaken: if let text = done.text { noteOld([text.digest] + text.betweenDigests, item: item) }
        case .done, .gaveWay, .tooLarge, .lost: break
        }
        let left = waiting[item.hex]?.without(done)
        waiting[item.hex] = left?.isEmpty == true ? nil : left
    }

    /// Keeps the acts a row was written for until that row is on the shelf. Those carried out before them and not there yet
    /// stay under them.
    mutating func noteCarried(_ acts: HouseholdWaitingFood, row: Data, item: HouseholdItemID) {
        var all = carried[item.hex]?.acts ?? HouseholdWaitingFood()
        all.take(acts)
        carried[item.hex] = HouseholdCarriedFood(acts: all, row: row)
    }

    /// Looks at the shelf after it was read again: acts whose row is there are done with. Where another row stands in its place
    /// that does not know of them (both of the person's devices wrote at once), they wait again, with the time they had. Returns
    /// whether any do.
    mutating func settleCarried(on shelf: HouseholdFoodShelf) -> Bool {
        var again = false
        // R2: bounded by this person's own rows.
        for (hex, held) in carried {
            guard let item = HouseholdHex.bytes(hex).flatMap({ HouseholdItemID($0) }), let row = shelf.own[item], row.isLive, let food = row.food else {
                // Taken out since, here or on the other device: a removal stands.
                carried[hex] = nil
                continue
            }
            if row.rowDigest == held.row {
                if row.isOnTheShelf { carried[hex] = nil }
                continue
            }
            carried[hex] = nil
            var left = held.acts.notSaid(by: food)
            guard !left.isEmpty else { continue }
            left.take(waiting[hex] ?? HouseholdWaitingFood())
            waiting[hex] = left
            again = true
        }
        return again
    }

    // MARK: - Whose an id is

    /// Notes who shared each item nobody had shared before, and tells `shelf` whose every id is. Two that are new together go
    /// to the first in key order. Kept after the food is gone; past the rows a phone holds, the gone ones go first.
    mutating func noteAuthors(of shelf: inout HouseholdFoodShelf) {
        // R2: bounded by the rows one phone holds.
        for key in shelf.foods.keys.sorted() where key.author != shelf.me && firstAuthors[key.item.hex] == nil {
            firstAuthors[key.item.hex] = key.author.hex
        }
        if firstAuthors.count > HouseholdBounds.maxRowsPerPhone {
            let here = Set(shelf.foods.keys.map(\.item.hex))
            firstAuthors = firstAuthors.filter { here.contains($0.key) }
        }
        shelf.firstAuthors = Dictionary(firstAuthors.compactMap { item, author in
            guard let item = HouseholdHex.bytes(item).flatMap({ HouseholdItemID($0) }),
                  let author = HouseholdHex.bytes(author).flatMap({ HouseholdMemberID($0) }) else { return nil }
            return (item, author)
        }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: - Texts

    /// What `item` was, as this device remembers.
    func old(_ item: HouseholdItemID) -> [HouseholdPartDigest] { (oldTexts[item.hex] ?? []).compactMap { HouseholdPartDigest(token: $0) } }

    /// Remembers what `item` was.
    mutating func noteOld(_ digests: [HouseholdPartDigest], item: HouseholdItemID) {
        let known = oldTexts[item.hex] ?? [], held = Set(known), new = digests.map(\.token).filter { !held.contains($0) }
        if !new.isEmpty { oldTexts[item.hex] = Array((new + known).prefix(Self.maxOldTexts)) }
    }

    /// What both last said of `item`.
    func agreed(_ item: HouseholdItemID) -> HouseholdPartDigest? { agreed[item.hex].flatMap { HouseholdPartDigest(token: $0) } }

    /// Notes that the person's own food and the household say the same now.
    mutating func noteAgreed(_ digest: HouseholdPartDigest, item: HouseholdItemID) {
        agreed[item.hex] = digest.token
        // Not while the taking out itself still waits: the row is there until it went.
        if waiting[item.hex]?.sharing?.shares != false { takenOutAs[item.hex] = nil }
    }

    /// What the person's own is held against when `item`, which is out of the household, is shared again: as this device took
    /// it out, else what both last said where that is still what the household had (`theirs`).
    func whenTakenOut(_ item: HouseholdItemID, theirs: HouseholdPartDigest) -> HouseholdPartDigest? {
        if let kept = takenOutAs[item.hex].flatMap({ HouseholdPartDigest(token: $0) }) { return kept }
        return agreed(item).flatMap { $0.full == theirs.full ? $0 : nil }
    }

    // MARK: - Versions that are just yours

    /// Keeps, or forgets, the link of a version with no row.
    mutating func setLink(_ link: HouseholdFoodLink?, ofBook id: UUID) {
        guard link == nil || links[id.uuidString] != nil || links.count < Self.maxLinks else { return }
        links[id.uuidString] = link
    }

    /// Forgets what was kept for foods with no row of this person's any more. One taken out keeps its texts: it may be shared
    /// again.
    mutating func forget(itemsOtherThan known: Set<HouseholdItemID>, live: Set<HouseholdItemID>) {
        let kept = Set(known.map(\.hex)).union(waiting.keys), shared = Set(live.map(\.hex)).union(waiting.keys)
        agreed = agreed.filter { kept.contains($0.key) }
        oldTexts = oldTexts.filter { kept.contains($0.key) }
        takenOutAs = takenOutAs.filter { kept.contains($0.key) }
        arrived = arrived.filter { shared.contains($0.key) }
    }
}

extension HouseholdWaitingFood {
    /// Reads acts back: one kind that can't be read takes none of the others with it.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        text = container.optional(.text)
        sharing = container.optional(.sharing)
        link = container.optional(.link)
        bookID = container.optional(.bookID)
    }
}

extension HouseholdFoodTextAct {
    /// Reads an act back: without its food or its time it is none.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(at: try container.decode(Date.self, forKey: .at), startedFrom: container.optional(.startedFrom),
                  food: try container.decode(FoodItem.self, forKey: .food), between: container.value(.between, or: []))
    }
}

/// Where the ledger is written on this device. The app keeps it in the household's own folder (complete protection, out of
/// device backups, gone with Delete Everything).
@MainActor
public protocol HouseholdFoodFiling: AnyObject {
    /// The ledger as last written; `nil` when there is none or it can't be read.
    func loadFoodLedger() -> HouseholdFoodLedger?
    /// Writes the ledger. Returns whether it is written.
    func saveFoodLedger(_ ledger: HouseholdFoodLedger) -> Bool
}

/// The same in memory, for a household with no folder and for tests.
@MainActor
public final class HouseholdFoodMemoryFiling: HouseholdFoodFiling {
    private var ledger: HouseholdFoodLedger?

    /// An empty place.
    public init() {}

    /// The ledger as last written.
    public func loadFoodLedger() -> HouseholdFoodLedger? { ledger }

    /// Keeps the ledger.
    public func saveFoodLedger(_ ledger: HouseholdFoodLedger) -> Bool {
        self.ledger = ledger
        return true
    }
}

extension HouseholdFoodLedger {
    /// Notes again what `under`, a row of the person's own, says and `now`, which stands over it, does not know: of two rows
    /// both of their devices wrote without hearing of each other only one stands on the shelf. The later of the two texts is an
    /// act again, with the time it had; the other one, and the older ones `under` lists, join what the food was, as far as
    /// there is room. Returns whether there was anything new.
    mutating func noteAgain(_ under: HouseholdSharedFood, over now: HouseholdSharedFood) -> Bool {
        let item = now.key.item, before = waiting[item.hex]
        guard before?.sharing?.shares != false else { return false }
        let listed = now.body.earlier, known = Set(listed.map(\.full) + [now.digest.full])
        let room = max(HouseholdFoodBody.maxEarlier - listed.count, 0)
        let older = under.body.earlier.filter { !known.contains($0.full) }.prefix(room).map(\.token)
        let (here, there) = (under.body.actAt ?? .distantPast, now.body.actAt ?? .distantPast)
        // In the same second both devices have to say the same.
        let isLater = here != there ? here > there : under.digest.full > now.digest.full
        var act: HouseholdFoodTextAct
        if known.contains(under.digest.full) || !isLater {
            let lost = known.contains(under.digest.full) ? [] : [under.digest.token]
            guard !(lost + older).isEmpty else { return false }
            act = HouseholdFoodTextAct(at: there, startedFrom: now.rowDigest, food: now.food)
            act.saysBetween(lost + older)
        } else {
            act = HouseholdFoodTextAct(at: here, startedFrom: under.rowDigest, food: under.food)
            act.saysBetween(older)
        }
        if var held = before?.text {
            if held.at >= act.at {
                // Typed over here since: that goes up, and lists the rest.
                held.saysBetween([act.digest.token] + act.between)
                act = held
            } else {
                // What waited here is the older one: said of all, or it would count as typed outside on this very device.
                act.follows(held)
            }
        }
        guard act != before?.text else { return false }
        return note(item) { $0.text = act } && waiting[item.hex] != before
    }
}
