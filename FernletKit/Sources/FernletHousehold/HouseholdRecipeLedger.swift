// HouseholdRecipeLedger.swift
// FernletHousehold
//
// What this device remembers about the person's recipes and the household (household step 2d; plan section 18): the
// acts that have not gone up, the text last known to be in both the book and the household, which texts it knows to be
// old, what arrived by sync and when it was first noticed,
// which shared recipes its book once held and since when one is missing, and the link of a version that is still
// just yours. This device only: it never syncs, and it goes with the household's folder.

import FernletDomainModel
import Foundation

/// A text that arrived in the book by the person's own sync, on a recipe that is shared.
public nonisolated struct HouseholdArrivedText: Codable, Equatable, Sendable {
    /// Its text digest.
    public var text: HouseholdTextDigest
    /// When this device first noticed it, at a finished refresh.
    public var since: Date
}

/// Acts that were carried out here, until the row that says them is on the person's shelf. Until then they are what this
/// device shows, and if their other device's row took the place of that one meanwhile, they are done again.
nonisolated struct HouseholdCarriedActs: Codable, Equatable, Sendable {
    /// The acts.
    var acts: HouseholdWaitingActs
    /// The digest of the row that says them.
    var row: Data
}

/// This device's small state about recipes. A plain value; ``HouseholdRecipeFiling`` writes it down.
public nonisolated struct HouseholdRecipeLedger: Codable, Equatable, Sendable {
    /// The most old texts kept of one part, and of one recipe: a body lists sixteen of a part, and this device remembers
    /// longer.
    static let maxOldTexts = 64, maxOldTextsInAll = 512
    /// The most links kept for versions that are just yours.
    static let maxLinks = 1_000

    /// The household this is about, as hex. One of another household is never used (``of(_:filing:)``).
    var household = ""
    /// Acts that have not gone up, by item (hex).
    public internal(set) var waiting: [String: HouseholdWaitingActs] = [:]
    /// Acts carried out here that are not on the shelf yet, by item.
    var carried: [String: HouseholdCarriedActs] = [:]
    /// What the book and the household last both said, part by part, by item: an old text too, once the household's
    /// moved on, where the row's list of those has no more room.
    var agreed: [String: HouseholdRecipeParts] = [:]
    /// What the book said of each recipe when this device took it out of the household, by item, until it is there again: what
    /// differs from it since was changed while the recipe was the person's alone.
    var takenOutAs: [String: HouseholdRecipeParts] = [:]
    /// What parts were once, as found here, by item, newest first (``HouseholdPartEntry/token``): they stay old here.
    var oldTexts: [String: [String]] = [:]
    /// What arrived by sync and is not on the shelf, by item.
    var arrived: [String: HouseholdArrivedText] = [:]
    /// The shared recipes this device's book has held.
    var onceHeld: Set<String> = []
    /// Since when one of them is missing from the book, by item.
    var missingSince: [String: Date] = [:]
    /// The link of each version that has no row yet, by the recipe's id in the book.
    var links: [String: HouseholdVersionLink] = [:]
    /// Who first shared each item somebody else shared, as this device saw it: both as hex.
    var firstAuthors: [String: String] = [:]
    /// When this device began to write the copies: until ``copiesMadeAt`` says they are in the book for good, they are
    /// written again at the next chance. Their ids are always the same, so what is there already is left alone.
    var copiesBegunAt: Date?
    /// When the copies were made, once they were.
    public internal(set) var copiesMadeAt: Date?
    /// When a refresh last finished and the book was looked at: the questions stand from then until answered, also
    /// when Fernlet is opened again offline.
    var lookedAt: Date?
    /// Recipes that came in without the editor (a web page, a picture, the Share sheet, a friend), newest first, until
    /// their "added" line was read: it says whether each started shared, and offers Keep it just mine.
    public internal(set) var cameIn: [String] = []
    /// The most of them kept: an older line nobody read is let go.
    static let maxCameIn = 20

    /// The keys it is written with (`HouseholdRecipeLedger+Reading.swift` reads it back).
    enum CodingKeys: String, CodingKey {
        case household, waiting, carried, agreed, takenOutAs, oldTexts, arrived, onceHeld, missingSince, links, firstAuthors
        case copiesBegunAt, copiesMadeAt, lookedAt, cameIn
    }

    /// Nothing remembered.
    public init() {}

    /// The ledger written down for `household`, or an empty one: what was kept for another household (one the
    /// person left before this one) says nothing about this.
    @MainActor
    static func of(_ household: HouseholdID, filing: any HouseholdRecipeFiling) -> HouseholdRecipeLedger {
        if let kept = filing.loadLedger(), kept.household == household.hex { return kept }
        var fresh = HouseholdRecipeLedger()
        fresh.household = household.hex
        return fresh
    }

    // MARK: - Acts

    /// The acts waiting for `item`.
    public func waiting(for item: HouseholdItemID) -> HouseholdWaitingActs? { waiting[item.hex] }

    /// Changes the acts waiting for `item`. Refuses a new recipe past what one shelf can hold. Returns whether
    /// it was written.
    @discardableResult
    mutating func note(_ item: HouseholdItemID, _ change: (inout HouseholdWaitingActs) -> Void) -> Bool {
        guard waiting[item.hex] != nil || waiting.count < HouseholdBounds.maxRowsPerShelf else { return false }
        var acts = waiting[item.hex] ?? HouseholdWaitingActs()
        change(&acts)
        waiting[item.hex] = acts.isEmpty ? nil : acts
        // What the person did here settles what had arrived.
        if acts.text != nil { arrived[item.hex] = nil }
        return true
    }

    /// Forgets the acts waiting for `item`: the recipe is gone from the book. A "stop sharing" among them still stands with
    /// `exceptAStop`.
    mutating func drop(_ item: HouseholdItemID, exceptAStop: Bool) {
        var left = HouseholdWaitingActs()
        if exceptAStop, let sharing = waiting[item.hex]?.sharing, !sharing.shares { left.sharing = sharing }
        waiting[item.hex] = left.isEmpty ? nil : left
    }

    /// Takes the acts `done` off `item`, as `outcome` says. Acts that wait, stay.
    mutating func settle(_ item: HouseholdItemID, done: HouseholdWaitingActs, outcome: HouseholdActOutcome) {
        var done = done
        switch outcome {
        case .waits, .needsUpdate: return
        case .overtaken(let lost): noteOld(lost, item: item)
        case .gaveWay: done.photo = nil
        case .done, .unsure, .tooLarge, .lost: if done.sharing?.shares == false { done.photo = nil }
        }
        // A photo chosen for a recipe that is not shared now waits until it is.
        take(done, off: item)
    }

    private mutating func take(_ done: HouseholdWaitingActs, off item: HouseholdItemID) {
        guard let acts = waiting[item.hex] else { return }
        let left = acts.without(done)
        waiting[item.hex] = left.isEmpty ? nil : left
    }

    /// The files the acts need, those carried out but not on the shelf yet among them; everything else may go.
    var filesInUse: Set<String> {
        Set((waiting.values + carried.values.map(\.acts)).flatMap { [$0.text?.words, $0.photo?.photo].compactMap { $0 } })
    }

    /// Keeps the acts a row was written for until that row is on the shelf. Acts of the same recipe carried out before
    /// them and not there yet stay under them.
    mutating func noteCarried(_ acts: HouseholdWaitingActs, row: Data, item: HouseholdItemID) {
        var all = carried[item.hex]?.acts ?? HouseholdWaitingActs(), acts = acts
        if let older = all.text { acts.text?.alsoSays(older) }
        all.take(acts)
        carried[item.hex] = HouseholdCarriedActs(acts: all, row: row)
    }

    /// Looks at the shelf after it was read again: acts whose row is there are done with. Where another row stands in its
    /// place that does not know of them (both of the person's devices wrote at once), they wait again, from what they
    /// started from. Returns whether any do.
    mutating func settleCarried(on shelf: HouseholdRecipeShelf) -> Bool {
        var again = false
        for (hex, held) in carried {
            guard let item = HouseholdHex.bytes(hex).flatMap({ HouseholdItemID($0) }), let row = shelf.own[item], row.isLive, let recipe = row.recipe else {
                // Taken out since, here or on the other device: a removal stands.
                carried[hex] = nil
                continue
            }
            if row.rowDigest == held.row {
                if row.isOnTheShelf { carried[hex] = nil }
                continue
            }
            carried[hex] = nil
            var left = held.acts.notSaid(by: recipe)
            guard !left.isEmpty else { continue }
            var later = waiting[hex] ?? HouseholdWaitingActs()
            if let older = left.text { later.text?.alsoSays(older) }
            left.take(later)
            waiting[hex] = left
            again = true
        }
        return again
    }

    // MARK: - Whose an id is

    /// Notes who shared each item nobody had shared before, and tells `shelf` whose every id is. Two that are new together
    /// go to the first in key order. Kept after the recipe is gone; past the rows a phone holds, the gone ones go first.
    mutating func noteAuthors(of shelf: inout HouseholdRecipeShelf) {
        // R2: bounded by the rows one phone holds.
        for shared in shelf.recipes.values.sorted(by: { $0.key < $1.key }) where !shared.isMine && firstAuthors[shared.key.item.hex] == nil {
            firstAuthors[shared.key.item.hex] = shared.key.author.hex
        }
        if firstAuthors.count > HouseholdBounds.maxRowsPerPhone {
            let here = Set(shelf.recipes.keys.map(\.item.hex))
            firstAuthors = firstAuthors.filter { here.contains($0.key) }
        }
        shelf.firstAuthors = Dictionary(firstAuthors.compactMap { item, author in
            guard let item = HouseholdHex.bytes(item).flatMap({ HouseholdItemID($0) }),
                  let author = HouseholdHex.bytes(author).flatMap({ HouseholdMemberID($0) }) else { return nil }
            return (item, author)
        }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether `id` is, or was, a recipe somebody shared in this household.
    func knowsAsTheirs(_ id: UUID) -> Bool { firstAuthors[HouseholdItemID(uuid: id).hex] != nil }

    // MARK: - Old texts

    /// What the parts of `item` were, as this device remembers.
    func old(_ item: HouseholdItemID) -> [HouseholdPartEntry] { (oldTexts[item.hex] ?? []).compactMap { HouseholdPartEntry(token: $0) } }

    mutating func noteOld(_ entries: [HouseholdPartEntry], item: HouseholdItemID) {
        let known = oldTexts[item.hex] ?? [], held = Set(known)
        let new = entries.map(\.token).filter { !held.contains($0) }
        guard !new.isEmpty else { return }
        var count: [Substring: Int] = [:]
        // R2: bounded by what one body lists and by what is kept here.
        let kept = (new + known).filter { token in
            let part = token.prefix { $0 != ":" }
            count[part, default: 0] += 1
            return count[part, default: 0] <= Self.maxOldTexts
        }
        oldTexts[item.hex] = Array(kept.prefix(Self.maxOldTextsInAll))
    }

    // MARK: - What both said last

    /// Notes each part that the book and the household say alike now. The others keep what both said last: from it is told
    /// which of the two moved.
    mutating func noteAgreed(_ book: HouseholdRecipeParts, _ row: HouseholdRecipeParts, item: HouseholdItemID) {
        var held = agreed[item.hex] ?? HouseholdRecipeParts()
        for (key, digest) in row.digests where book[key]?.full == digest.full { held[key] = digest }
        if agreed[item.hex] != held { agreed[item.hex] = held }
        // Not while the taking out itself still waits: the row is there until it went.
        if waiting[item.hex]?.sharing?.shares != false { takenOutAs[item.hex] = nil }
    }

    /// The parts a book is held against when `item`, which is out of the household, is shared again: as this device took it out,
    /// else those both last said where that is still what the household had (`theirs`).
    func whenTakenOut(_ item: HouseholdItemID, theirs: HouseholdRecipeParts) -> HouseholdRecipeParts {
        if let kept = takenOutAs[item.hex] { return kept }
        var out = HouseholdRecipeParts()
        for (key, digest) in agreed[item.hex]?.digests ?? [:] where theirs[key]?.full == digest.full { out[key] = digest }
        return out
    }

    // MARK: - Versions that are just yours

    /// The link of a version with no row, by its id in the book.
    public func link(ofBook id: UUID) -> HouseholdVersionLink? { links[id.uuidString] }

    /// Keeps, or forgets, the link of a version with no row.
    mutating func setLink(_ link: HouseholdVersionLink?, ofBook id: UUID) {
        guard link == nil || links[id.uuidString] != nil || links.count < Self.maxLinks else { return }
        links[id.uuidString] = link
    }

    // MARK: - Copies made when the person went out

    /// Notes that the copies were made because the person is out: once.
    mutating func noteCopies(at now: Date) { copiesMadeAt = now }

    /// Notes a recipe that came in without the editor.
    mutating func noteCameIn(_ id: UUID) {
        cameIn = Array(([id.uuidString] + cameIn.filter { $0 != id.uuidString }).prefix(Self.maxCameIn))
    }

    /// Forgets what was kept for recipes that are no longer on the shelf or waiting.
    mutating func forget(itemsOtherThan live: Set<HouseholdItemID>) {
        let kept = Set(live.map(\.hex)).union(waiting.keys)
        arrived = arrived.filter { kept.contains($0.key) }
        missingSince = missingSince.filter { kept.contains($0.key) }
        onceHeld = onceHeld.intersection(kept)
    }

    /// Forgets the texts of items with no row of this person's any more. One taken out keeps its: it may be shared again.
    mutating func forgetTexts(itemsOtherThan known: Set<HouseholdItemID>) {
        let kept = Set(known.map(\.hex)).union(waiting.keys)
        agreed = agreed.filter { kept.contains($0.key) }
        oldTexts = oldTexts.filter { kept.contains($0.key) }
        takenOutAs = takenOutAs.filter { kept.contains($0.key) }
    }
}

/// Where the ledger and the words and photos of waiting acts are written on this device. The app keeps them in
/// the household's own folder (complete protection, out of device backups, gone with Delete Everything).
@MainActor
public protocol HouseholdRecipeFiling: AnyObject {
    /// The ledger as last written; `nil` when there is none or it can't be read.
    func loadLedger() -> HouseholdRecipeLedger?
    /// Writes the ledger. Returns whether it is written.
    func saveLedger(_ ledger: HouseholdRecipeLedger) -> Bool
    /// Keeps the bytes of an act under `name`. Returns whether they are written.
    func savePart(_ bytes: Data, named name: String) -> Bool
    /// The bytes kept under `name`.
    func part(named name: String) -> Data?
    /// Removes every part that is not in `names`.
    func removeParts(except names: Set<String>)
}

/// The same in memory, for a household with no folder and for tests.
@MainActor
public final class HouseholdRecipeMemoryFiling: HouseholdRecipeFiling {
    private var ledger: HouseholdRecipeLedger?
    private(set) var parts: [String: Data] = [:]

    /// An empty place.
    public init() {}

    public func loadLedger() -> HouseholdRecipeLedger? { ledger }
    public func saveLedger(_ ledger: HouseholdRecipeLedger) -> Bool {
        self.ledger = ledger
        return true
    }
    public func savePart(_ bytes: Data, named name: String) -> Bool {
        parts[name] = bytes
        return true
    }
    public func part(named name: String) -> Data? { parts[name] }
    public func removeParts(except names: Set<String>) { parts = parts.filter { names.contains($0.key) } }
}
