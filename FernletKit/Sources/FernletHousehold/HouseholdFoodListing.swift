// HouseholdFoodListing.swift
// FernletHousehold
//
// What the screens of step 2e read of the products and foods, as one plain value: everybody's, and the person's own ones that
// are just theirs. No word to show is here: names are the members' own, everything else is for the screens' copy to say. READ
// ONLY, and `nil` in a decoy: the store makes none then. When something was scanned and how much anyone had is in none of it.

import FernletDomainModel
import Foundation

/// The first food a version came from.
public nonisolated struct HouseholdFoodOriginal: Equatable, Sendable {
    /// Whose, and which.
    public let key: HouseholdFoodKey
    /// Its name: as it is now, else as it was when the version was made or last looked at.
    public let name: String?
    /// The name holds a word Fernlet does not show in names it did not write: the screen leaves it out.
    public let nameIsScreened: Bool
    /// Who put it in.
    public let addedBy: HouseholdAddedBy
    /// The original as it is now; `nil` when it is not in the household any more.
    public let food: FoodItem?
    /// Whether it is still there.
    public var isThere: Bool { food != nil }

    /// Makes one from its parts.
    public init(key: HouseholdFoodKey, name: String?, nameIsScreened: Bool = false, addedBy: HouseholdAddedBy, food: FoodItem?) {
        self.key = key
        self.name = name
        self.nameIsScreened = nameIsScreened
        self.addedBy = addedBy
        self.food = food
    }
}

/// One product or food, for a row of the page and for its own page.
public nonisolated struct HouseholdFoodEntry: Equatable, Sendable, Identifiable {
    /// What names an entry.
    public enum ID: Hashable, Sendable {
        /// One of the household's.
        case household(HouseholdFoodKey)
        /// One that is just the person's, by its own id.
        case justMine(UUID)
    }

    /// Its place in the household; `nil` for one that is just the person's, also while it is on its way in for the first time.
    public var key: HouseholdFoodKey?
    /// Its id among the person's own foods; `nil` for somebody else's, and for an own one this device's foods do not hold.
    public var bookID: UUID?
    /// The food as it is shown and logged. `food.id` is what a meal or a recipe's line points at.
    public var food: FoodItem
    /// The name was replaced: somebody else wrote it with a word Fernlet does not show.
    public var nameIsScreened = false
    /// Scanned or made by hand: as its row says, the same on every device, else as it would be shared.
    public var kind: HouseholdFoodKind
    /// The tag; `nil` for one that is just the person's.
    public var addedBy: HouseholdAddedBy?
    /// Whether the person put it in or it is just theirs.
    public var isMine: Bool
    /// Whether the food is what its id means here: what a scan, a search, a meal and a line find by it. Not one that somebody
    /// put in under the id of another food: that is listed as theirs, and opens by its ``key``
    /// (``HouseholdFoodShelf/food(withID:)``).
    public var answersForItsID = true
    /// Whether the switch is on: in the household, or on its way. Always for somebody else's.
    public var isShared: Bool
    /// Whether Edit is offered. For everyone else it becomes The label looks different, or My version.
    public var mayEdit: Bool
    /// Its record, where anyone here may remove it for everyone, since its author has gone: for
    /// `HouseholdSession.edit { try $0.removeDeparted(rowNamed: recordName, now:) }`, then ``HouseholdFoodDesk/householdChanged()``.
    public var departedRecordName: String?
    /// "A newer Fernlet saved this. You can still log it.": this one may not change it, when it is the person's. A save stays
    /// their own and goes up once Fernlet is updated here.
    public var needsUpdate = false
    /// Whether something done here has not gone up yet, whatever the reason.
    public var isWaiting = false
    /// Why it has not, when that is known.
    public var waits: HouseholdRecipeWait?
    /// Whether it was taken out here and the others still have it.
    public var isStillOutThere = false
    /// What became of the last thing done to it here, while there is something to say: ``HouseholdFoodOutcome/needsUpdate`` or
    /// ``HouseholdFoodOutcome/tooLarge``.
    public var outcome: HouseholdFoodOutcome?
    /// What it is a version of; `nil` for one that is none, and for one made from somebody's the person blocked.
    public var versionOf: HouseholdFoodOriginal?
    /// The versions made of it, in key order.
    public var versions: [HouseholdFoodKey] = []
    /// Keep mine, or Use it here too.
    public var originalChanged: HouseholdFoodOffer?
    /// What to ask on its page.
    public var question: HouseholdFoodQuestion?

    /// What names it.
    public var id: ID { key.map(ID.household) ?? .justMine(food.id) }
    /// Whether its author no longer lives there: it stays, with their name.
    public var authorHasLeft: Bool { addedBy?.hasLeft == true }

    /// Makes one that is just the person's.
    public init(food: FoodItem, kind: HouseholdFoodKind, isMine: Bool = true, isShared: Bool = false, mayEdit: Bool = true) {
        self.food = food
        self.kind = kind
        self.isMine = isMine
        self.isShared = isShared
        self.mayEdit = mayEdit
        bookID = isMine ? food.id : nil
    }
}

/// How many foods of one person a newer Fernlet saved, which this one can't show ("Update Fernlet to see this").
public nonisolated struct HouseholdUnreadableFoods: Equatable, Sendable, Identifiable {
    /// Whose.
    public let addedBy: HouseholdAddedBy
    /// How many.
    public let count: Int
    /// The person's id.
    public var id: HouseholdMemberID { addedBy.member }

    /// Makes one from its parts.
    public init(addedBy: HouseholdAddedBy, count: Int) {
        self.addedBy = addedBy
        self.count = count
    }
}

/// Everything the products and foods screens read of the household.
public nonisolated struct HouseholdFoodListing: Equatable, Sendable {
    /// Whether this device is in a household and shows its products: off, there is no page, as without a household.
    public var isOn = false
    /// Whether the household is there but products and foods are switched off on this device.
    public var isSwitchedOffHere = false
    /// Every food, by name: the household's, and the person's own that are just theirs. Not the ingredients that came in with a
    /// recipe, nor a copy a recipe took: those belong to the recipe.
    public var entries: [HouseholdFoodEntry] = []
    /// The people with foods there, with how many: this person first, then by name.
    public var people: [HouseholdRecipePerson] = []
    /// How many foods of each person need a newer Fernlet to be seen.
    public var unreadable: [HouseholdUnreadableFoods] = []
    /// The person holding this device, as their own tag says them.
    public var me: HouseholdAddedBy?
    /// With products switched off here: the own foods the household holds, by their own ids. Deleting one here leaves it there.
    public var sharedWhileOff: Set<UUID> = []

    /// No household.
    public init() {}

    /// The person's own that are not shared, by name: what the two switches of the put-in screen would put in.
    public func justMine(_ kind: HouseholdFoodKind) -> [UUID] {
        entries.filter { $0.isMine && !$0.isShared && $0.kind == kind }.compactMap(\.bookID)
    }
}

extension HouseholdFoodDesk {
    /// Lists what the screens read. One the person deleted here, or took out where their own foods do not hold it, is gone at
    /// once, though its row may wait to go. `names` are the members' as the household page shows them; `wait` is why this person's
    /// things wait now, if they do. Everything already here stays to read, scan and log whatever `wait` says.
    public func listing(names: [HouseholdMemberID: String], wait: HouseholdRecipeWait? = nil) -> HouseholdFoodListing {
        var out = HouseholdFoodListing()
        guard shelf.isIn, shelf.isRead else { return out }
        effort.listings += 1
        let reader = reader
        out.isOn = shelf.isOn
        out.isSwitchedOffHere = !shelf.isOn
        out.me = shelf.me.map { addedBy($0, names: names) }
        guard shelf.isOn else {
            out.sharedWhileOff = Set(reader.watched.map(\.bookID).filter { reader.own[$0] != nil })
            return out
        }
        let shared = Set(reader.watched.map(\.bookID)), versions = Dictionary(grouping: shelf.foods.values.filter { $0.body.original != nil }) { $0.body.original }
        // R2: bounded by the rows one phone holds, and by the person's own foods.
        let theirs = shelf.foods.values.filter { !$0.isMine || (reader.own[$0.bookID] == nil && reader.isIn($0.key.item)) }.map { entry($0, reader: reader, names: names) }
        let asked = Dictionary(questions.map { ($0.bookID, $0) }, uniquingKeysWith: { first, _ in first })
        let own = reader.own.values.filter { shared.contains($0.id) || Self.isListed($0) }.map { food in
            var entry = entry(ofOwn: food.id, food: food, reader: reader, names: names)
            entry.question = asked[food.id]
            return entry
        }
        out.entries = (theirs + own).map { entry in
            var entry = entry
            entry.versions = (entry.key.flatMap { versions[$0] } ?? []).map(\.key).sorted()
            entry.waits = entry.isWaiting ? wait : nil
            return entry
        }.sorted(by: Self.byName)
        out.people = Dictionary(shelf.foods.keys.map { ($0.author, 1) }, uniquingKeysWith: +).map { HouseholdRecipePerson(addedBy: addedBy($0.key, names: names), count: $0.value) }
            .sorted { Self.precedes($0.addedBy, $1.addedBy) }
        out.unreadable = Dictionary(shelf.unreadable.map { ($0, 1) }, uniquingKeysWith: +).map { HouseholdUnreadableFoods(addedBy: addedBy($0.key, names: names), count: $0.value) }
            .sorted { Self.precedes($0.addedBy, $1.addedBy) }
        return out
    }

    /// Whether an own food that is just the person's is on the page: not Fernlet's own, a recipe's stand-in, an ingredient of an
    /// imported recipe, or a copy a recipe took.
    static func isListed(_ food: FoodItem) -> Bool {
        !food.source.isBundledReference && !food.isRecipeFood && !food.isHouseholdCopy && !(food.tags.contains("recipe") && food.tags.contains("imported"))
    }

    /// One of the household's that is not among this device's foods: somebody else's, or an own one.
    private func entry(_ shared: HouseholdSharedFood, reader: HouseholdFoodReader, names: [HouseholdMemberID: String]) -> HouseholdFoodEntry {
        var out = HouseholdFoodEntry(food: shared.shown, kind: shared.kind, isMine: shared.isMine, isShared: true,
                                     mayEdit: shared.isMine && !shared.isFromANewerFernlet)
        out.bookID = nil
        out.key = shared.key
        out.answersForItsID = shelf.answers(shared)
        out.nameIsScreened = shared.nameIsScreened
        out.addedBy = addedBy(shared.key.author, names: names)
        out.departedRecordName = shared.authorHasLeft ? shared.recordName : nil
        out.needsUpdate = shared.isMine && shared.isFromANewerFernlet
        out.versionOf = shared.body.original.flatMap { original($0, keptName: shared.body.kept?.name ?? shared.body.keptName, names: names) }
        if shared.isMine {
            out.isShared = reader.isIn(shared.key.item)
            note(shared.key.item, on: &out)
        }
        return out
    }

    /// One of the person's own, shared or not.
    private func entry(ofOwn id: UUID, food: FoodItem, reader: HouseholdFoodReader, names: [HouseholdMemberID: String]) -> HouseholdFoodEntry {
        let item = reader.item(ofBook: id), row = shelf.own[item]
        var out = HouseholdFoodEntry(food: reader.shown(ofBook: id)?.food ?? food, kind: row?.food?.kind ?? HouseholdFoodKind(of: food))
        out.isShared = reader.isIn(item)
        if row?.isLive == true, let me = shelf.me { out.key = HouseholdFoodKey(author: me, item: item) }
        out.addedBy = out.isShared ? shelf.me.map { addedBy($0, names: names) } : nil
        out.needsUpdate = outcomes[item] == .needsUpdate || (out.isShared && row?.food?.isFromANewerFernlet == true)
        out.mayEdit = !out.needsUpdate
        note(item, on: &out)
        out.originalChanged = offer(ofBook: id, reader: reader)
        out.versionOf = link(ofBook: id, reader: reader).flatMap { link in link.original.flatMap { original($0, keptName: link.kept?.name, names: names) } }
        return out
    }

    /// Where what was done here to an own food stands.
    private func note(_ item: HouseholdItemID, on entry: inout HouseholdFoodEntry) {
        let row = shelf.own[item]
        entry.isWaiting = ledger.waiting(for: item) != nil || row.map { !$0.isOnTheShelf } ?? false
        entry.isStillOutThere = !entry.isShared && row.map { $0.isOutThere && ($0.isLive || !$0.isOnTheShelf) } ?? false
        entry.outcome = outcomes[item]
    }

    private func original(_ key: HouseholdFoodKey, keptName: String?, names: [HouseholdMemberID: String]) -> HouseholdFoodOriginal? {
        guard !shelf.blocked.contains(key.author) else { return nil }
        let now = shelf.foods[key], name = now?.food.name ?? keptName
        return HouseholdFoodOriginal(key: key, name: name, nameIsScreened: key.author != shelf.me && name.map(ItemNameModeration.containsBlockedTerm) == true,
                                     addedBy: addedBy(key.author, names: names), food: now?.shown)
    }

    private func addedBy(_ member: HouseholdMemberID, names: [HouseholdMemberID: String]) -> HouseholdAddedBy {
        HouseholdAddedBy(member: member, name: names[member], isMe: member == shelf.me, hasLeft: !shelf.currentMembers.contains(member))
    }

    private static func precedes(_ lhs: HouseholdAddedBy, _ rhs: HouseholdAddedBy) -> Bool {
        if lhs.isMe != rhs.isMe { return lhs.isMe }
        return precedes((lhs.name ?? "", lhs.member.hex), (rhs.name ?? "", rhs.member.hex))
    }

    private static func byName(_ lhs: HouseholdFoodEntry, _ rhs: HouseholdFoodEntry) -> Bool {
        func tie(_ entry: HouseholdFoodEntry) -> String { (entry.key?.author.hex ?? "") + entry.food.id.uuidString }
        return precedes((lhs.food.name, tie(lhs)), (rhs.food.name, tie(rhs)))
    }

    /// By name as a person reads it, then by id, so that equal names keep their places.
    private static func precedes(_ lhs: (name: String, id: String), _ rhs: (name: String, id: String)) -> Bool {
        switch lhs.name.localizedStandardCompare(rhs.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return lhs.id < rhs.id
        }
    }
}
