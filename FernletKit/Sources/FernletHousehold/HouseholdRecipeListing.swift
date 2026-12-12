// HouseholdRecipeListing.swift
// FernletHousehold
//
// What the recipe screens of step 2d read, as one plain value (household spec section 4): the recipes of the household
// with whose they are, where each of this person's own recipes stands, what to ask, and what can be put in. No word
// to show is here: names are the members' own, everything else is for the screens' copy to say. READ ONLY, and
// `nil` in a decoy: the store makes none then.

import FernletDomainModel
import Foundation

/// Who put a recipe in, as its tag shows it.
public nonisolated struct HouseholdAddedBy: Hashable, Sendable {
    /// The person, off the signed row.
    public let member: HouseholdMemberID
    /// Their name as they wrote it; `nil` until it has arrived.
    public let name: String?
    /// Whether it is the person holding this device.
    public let isMe: Bool
    /// Whether they no longer live there: the recipe stays, with their name.
    public let hasLeft: Bool

    /// Makes one from its parts.
    public init(member: HouseholdMemberID, name: String? = nil, isMe: Bool, hasLeft: Bool) {
        self.member = member
        self.name = name
        self.isMe = isMe
        self.hasLeft = hasLeft
    }
}

/// A recipe of the household, for a tile or the recipe page.
public nonisolated struct HouseholdRecipeEntry: Equatable, Sendable, Identifiable {
    /// Whose, and which.
    public let key: HouseholdRecipeKey
    /// Whose, and which.
    public var id: HouseholdRecipeKey { key }
    /// The id plans, cooking and lines point at (`HouseholdRecipeResolver.recipe(_:)`).
    public let recipeID: UUID
    /// The recipe's name.
    public let name: String
    /// The name holds a word Fernlet does not show in names it did not write: the screen says so instead.
    public let nameIsScreened: Bool
    /// The tag.
    public let addedBy: HouseholdAddedBy
    /// "Version of": the first recipe's name and whose it is; `nil` for a recipe that is no version, and for one made from
    /// a recipe of somebody the person blocked.
    public let versionOf: HouseholdOriginal?
    /// Whether Edit is offered. For everyone else Edit becomes My version.
    public let mayEdit: Bool
    /// Whether the book already holds it: its tile is the book's, with the tag.
    public let isInTheBook: Bool
    /// Whether anyone here may remove it for everyone: only once its author has gone.
    public let mayRemoveForEveryone: Bool

    /// Makes one from its parts.
    public init(key: HouseholdRecipeKey, recipeID: UUID, name: String, nameIsScreened: Bool, addedBy:
                HouseholdAddedBy, versionOf: HouseholdOriginal? = nil, mayEdit: Bool, isInTheBook: Bool,
                mayRemoveForEveryone: Bool) {
        self.key = key
        self.recipeID = recipeID
        self.name = name
        self.nameIsScreened = nameIsScreened
        self.addedBy = addedBy
        self.versionOf = versionOf
        self.mayEdit = mayEdit
        self.isInTheBook = isInTheBook
        self.mayRemoveForEveryone = mayRemoveForEveryone
    }
}

/// The first recipe a version came from.
public nonisolated struct HouseholdOriginal: Equatable, Sendable {
    /// Whose, and which.
    public let key: HouseholdRecipeKey
    /// Its name: as it is now, else as it was when the version was made or last looked at.
    public let name: String?
    /// The name holds a word Fernlet does not show in names it did not write: the screen leaves it out.
    public let nameIsScreened: Bool
    /// Who put it in.
    public let addedBy: HouseholdAddedBy
    /// Whether it is still in the household: "The original isn't shared anymore" otherwise.
    public let isThere: Bool

    /// Makes one from its parts.
    public init(key: HouseholdRecipeKey, name: String? = nil, nameIsScreened: Bool = false, addedBy: HouseholdAddedBy, isThere: Bool) {
        self.key = key
        self.name = name
        self.nameIsScreened = nameIsScreened
        self.addedBy = addedBy
        self.isThere = isThere
    }
}

/// Where one of the person's own recipes stands in the household.
public nonisolated struct HouseholdOwnRecipeStanding: Equatable, Sendable {
    /// Whether the switch is on: in the household, or on its way.
    public var isShared = false
    /// Why what was done here has not gone up yet ("Goes in when this iPhone is online."); `nil` when nothing waits. The
    /// switch's own line says it.
    public var waits: HouseholdRecipeWait?
    /// Whether something waits, whatever the reason: also the moment before a refresh.
    public var isWaiting = false
    /// Whether it was taken out here and the others still have it: the taking-out has not gone up yet.
    public var isStillOutThere = false
    /// "Update Fernlet to change this": a newer Fernlet wrote what the household has. A save stays in the book, and
    /// goes up once Fernlet is updated here.
    public var needsUpdate = false
    /// The recipe is larger than a household can hold, so it was not shared.
    public var isTooLarge = false
    /// Keep mine, or Use it here too: what changed in the recipe this is a version of.
    public var originalChanged: HouseholdVersionOffer?
    /// What it is a version of.
    public var versionOf: HouseholdOriginal?
    /// What to ask on its page.
    public var question: HouseholdRecipeQuestion?

    /// One that is just the person's.
    public init() {}
}

/// Why what is this person's waits on this device.
public nonisolated enum HouseholdRecipeWait: Equatable, Sendable {
    /// iCloud can't be reached.
    case offline
    /// Nobody is signed in to iCloud here, or the account may not use it.
    case noICloud
    /// The person's iCloud is full.
    case iCloudFull
    /// iCloud had no room for the household: not said to be the person's own iCloud.
    case noRoomToShare
    /// The household is paused here: an age pause, or another Apple Account.
    case paused
    /// The person's own things are gone from iCloud until they share again.
    case ownThingsGone
}

/// A recipe that came in without the editor, for its "added" line.
public nonisolated struct HouseholdCameIn: Equatable, Sendable, Identifiable {
    /// The recipe's id in the book.
    public let id: UUID
    /// Its name.
    public let name: String
    /// Whether it started in the household: the line then says so, with Keep it just mine.
    public let isShared: Bool

    /// Makes one from its parts.
    public init(id: UUID, name: String, isShared: Bool) {
        self.id = id
        self.name = name
        self.isShared = isShared
    }
}

/// A recipe of the book or of the household, for the Food panel's three newest.
public nonisolated struct HouseholdNewestRecipe: Equatable, Sendable, Identifiable {
    /// The id plans, cooking and lines point at.
    public let id: UUID
    /// Its name.
    public let name: String
    /// The tag; `nil` for one that is not in the household.
    public let addedBy: HouseholdAddedBy?
    /// When it was made.
    public let madeAt: Date

    /// Makes one from its parts.
    public init(id: UUID, name: String, addedBy: HouseholdAddedBy? = nil, madeAt: Date) {
        self.id = id
        self.name = name
        self.addedBy = addedBy
        self.madeAt = madeAt
    }
}

/// The copies made from one household, as one group of the book ("From Maple Street"): on the device that made them, each
/// the person's to change.
public nonisolated struct HouseholdCopyGroup: Codable, Equatable, Sendable {
    /// One copy.
    public struct Copy: Codable, Equatable, Sendable, Identifiable {
        /// The recipe's id in the book.
        public var id: UUID
        /// The name of who added it there, for its tag; `nil` when it never arrived.
        public var addedBy: String?

        /// Makes a copy's mark.
        public init(id: UUID, addedBy: String?) {
            self.id = id
            self.addedBy = addedBy
        }
    }

    /// The household's name then; `nil` when it had none here.
    public var household: String?
    /// When the copies were made.
    public var madeAt: Date
    /// The copies.
    public var copies: [Copy]
    /// Whether the line that says they are in the book was closed.
    public var isRead: Bool?

    /// Makes a group.
    public init(household: String?, madeAt: Date, copies: [Copy]) {
        self.household = household
        self.madeAt = madeAt
        self.copies = copies
    }
}

/// A recipe that can be put in, for the put-in screen: nothing starts ticked.
public nonisolated struct HouseholdPutInCandidate: Equatable, Sendable, Identifiable {
    /// The recipe's id in the book.
    public let id: UUID
    /// Its name.
    public let name: String
    /// Whether it is a saved web recipe.
    public let isSavedWebRecipe: Bool

    /// Makes one from its parts.
    public init(id: UUID, name: String, isSavedWebRecipe: Bool) {
        self.id = id
        self.name = name
        self.isSavedWebRecipe = isSavedWebRecipe
    }
}

/// Everything the recipe screens read of the household.
public nonisolated struct HouseholdRecipeListing: Equatable, Sendable {
    /// Whether this device is in a household and shows its recipes. Off, the book is exactly as without one.
    public var isOn = false
    /// Whether the household is there but recipes are switched off on this device.
    public var isSwitchedOffHere = false
    /// Whether a new recipe made here starts shared: what the editor's switch starts as.
    public var newRecipesStartShared = false
    /// Every recipe of the household, by name.
    public var entries: [HouseholdRecipeEntry] = []
    /// Where each of the person's own recipes stands, by its id in the book. None for one that has nothing to do
    /// with the household.
    public var own: [UUID: HouseholdOwnRecipeStanding] = [:]
    /// The people with recipes there, for the Added by filter, with how many: this person first, then by name.
    public var people: [HouseholdRecipePerson] = []
    /// The shared recipes that are gone from the book, to ask about together.
    public var goneFromTheBook: [HouseholdRecipeQuestion] = []
    /// What can be put in, by name.
    public var putIn: [HouseholdPutInCandidate] = []
    /// The recipes that came in without the editor and whose line was not read yet, newest first.
    public var cameIn: [HouseholdCameIn] = []
    /// The newest recipes, everyone's and the person's own, newest first (the Food panel shows three).
    public var newest: [HouseholdNewestRecipe] = []
    /// How many recipes this person put in that are no version, and how many versions ("Recipes you put in · 9",
    /// "Versions and products · 17").
    public var recipesPutIn = 0, versionsPutIn = 0
    /// The copies kept from households, newest first. The app fills it: they outlive the household.
    public var copyGroups: [HouseholdCopyGroup] = []
    /// The person holding this device, as their own tag says them; `nil` with no household.
    public var me: HouseholdAddedBy?
    /// Who wrote each recipe that needs a newer Fernlet to be seen.
    public var unreadable: [HouseholdAddedBy] = []
    /// With recipes switched off here: the own recipes the household holds, by their ids in the book. Deleting one here
    /// leaves it there, and the question says so.
    public var sharedWhileOff: Set<UUID> = []

    /// No household.
    public init() {}
}

/// Someone in the Added by filter.
public nonisolated struct HouseholdRecipePerson: Equatable, Sendable, Identifiable {
    /// The person.
    public let addedBy: HouseholdAddedBy
    /// How many recipes they put in.
    public let count: Int

    /// The person's id.
    public var id: HouseholdMemberID { addedBy.member }

    /// Makes one from its parts.
    public init(addedBy: HouseholdAddedBy, count: Int) {
        self.addedBy = addedBy
        self.count = count
    }
}

extension HouseholdRecipeDesk {
    /// Lists what the screens read. `names` are the members' as the household page shows them; `wait` is why this
    /// person's things wait now, if they do. Everything already here stays to read and cook whatever `wait` says.
    public func listing(names: [HouseholdMemberID: String], wait: HouseholdRecipeWait? = nil) -> HouseholdRecipeListing {
        var out = HouseholdRecipeListing()
        guard shelf.isIn, shelf.isRead, let book, let resolver else { return out }
        out.isOn = shelf.isOn
        out.me = shelf.me.map { addedBy($0, names: names) }
        out.isSwitchedOffHere = !shelf.isOn
        out.newRecipesStartShared = shelf.isOn && newRecipesStartShared
        guard shelf.isOn else {
            out.sharedWhileOff = Set(shelf.ownLive.map(\.bookID).filter { book.ownRecipe($0) != nil })
            return out
        }
        out.entries = shelf.recipes.values.map { entry($0, names: names, book: book) }.sorted(by: Self.byName)
        out.people = people(names: names)
        out.unreadable = shelf.unreadable.map { addedBy($0, names: names) }
        out.goneFromTheBook = questions.filter { question in
            if case .goneFromTheBook = question.kind { return true }
            return false
        }
        // R2: bounded by the person's own recipes.
        for id in book.ownRecipeIDs {
            let standing = standing(ofBook: id, names: names, wait: wait, resolver: resolver)
            if standing != HouseholdOwnRecipeStanding() { out.own[id] = standing }
            if !standing.isShared, let recipe = book.ownRecipe(id) {
                out.putIn.append(HouseholdPutInCandidate(id: id, name: recipe.name,
                                                         isSavedWebRecipe: book.isSavedWebRecipe(id)))
            }
        }
        out.cameIn = ledger.cameIn.compactMap { hex in
            guard let id = UUID(uuidString: hex), let recipe = book.ownRecipe(id) else { return nil }
            return HouseholdCameIn(id: id, name: recipe.name, isShared: isShared(id))
        }
        out.newest = newest(names: names, book: book, resolver: resolver)
        out.versionsPutIn = shelf.ownLive.filter { $0.body.original != nil }.count
        out.recipesPutIn = shelf.ownLive.count - out.versionsPutIn
        out.putIn.sort { Self.precedes(($0.name, $0.id.uuidString), ($1.name, $1.id.uuidString)) }
        return out
    }

    /// Where one own recipe stands.
    public func standing(ofBook id: UUID, names: [HouseholdMemberID: String],
                         wait: HouseholdRecipeWait? = nil) -> HouseholdOwnRecipeStanding {
        standing(ofBook: id, names: names, wait: wait, resolver: resolver)
    }

    /// The same with the resolver at hand: making one looks at the whole book, and a listing asks for each recipe of it.
    private func standing(ofBook id: UUID, names: [HouseholdMemberID: String], wait: HouseholdRecipeWait?,
                          resolver: HouseholdRecipeResolver?) -> HouseholdOwnRecipeStanding {
        var out = HouseholdOwnRecipeStanding()
        let item = shelf.item(ofBook: id)
        out.isShared = resolver?.isIn(item) ?? false
        out.isWaiting = ledger.waiting(for: item).map { !$0.isEmpty } ?? false || shelf.own[item].map { !$0.isOnTheShelf } ?? false
        out.waits = out.isWaiting ? wait : nil
        out.isStillOutThere = !out.isShared && shelf.own[item].map { $0.isOutThere && ($0.isLive || !$0.isOnTheShelf) } ?? false
        out.needsUpdate = outcomes[item] == .needsUpdate || (out.isShared && shelf.own[item]?.recipe?.isFromANewerFernlet == true)
        out.isTooLarge = outcomes[item] == .tooLarge
        out.originalChanged = offer(ofBook: id)
        out.versionOf = link(ofBook: id).flatMap { link in link.original.flatMap { original($0, kept: link.kept, names: names) } }
        out.question = questions.first { $0.bookID == id }
        return out
    }

    /// How many of the newest are listed.
    static let newestCount = 3

    /// The newest of everyone's and the person's own, each once: an own recipe that is in the household has its tag.
    private func newest(names: [HouseholdMemberID: String], book: any HouseholdRecipeBookReading,
                        resolver: HouseholdRecipeResolver) -> [HouseholdNewestRecipe] {
        let mine = book.ownRecipeIDs.compactMap { id in
            book.ownRecipe(id).map { recipe in
                let isIn = shelf.own[shelf.item(ofBook: id)]?.isLive == true
                return HouseholdNewestRecipe(id: id, name: (isIn ? resolver.shownContent(ofBook: id)?.recipe.name : nil) ?? recipe.name, addedBy: isIn ? shelf.me.map { addedBy($0, names: names) } : nil,
                                             madeAt: recipe.createdAt)
            }
        }
        let others = shelf.recipes.values.filter { !$0.isMine || book.ownRecipe($0.bookID) == nil }.map { shared in
            HouseholdNewestRecipe(id: shared.recipeID, name: shared.content.recipe.name, addedBy: addedBy(shared.key.author, names: names),
                                  madeAt: shared.madeAt)
        }
        return Array((mine + others).sorted { lhs, rhs in
            lhs.madeAt != rhs.madeAt ? lhs.madeAt > rhs.madeAt : lhs.id.uuidString < rhs.id.uuidString
        }.prefix(Self.newestCount))
    }

    private func entry(_ shared: HouseholdSharedRecipe, names: [HouseholdMemberID: String],
                       book: any HouseholdRecipeBookReading) -> HouseholdRecipeEntry {
        HouseholdRecipeEntry(
            key: shared.key, recipeID: shared.recipeID, name: shared.content.recipe.name,
            nameIsScreened: shared.nameIsScreened,
            addedBy: addedBy(shared.key.author, names: names), versionOf: shared.body.original.flatMap { original($0, kept: shared.body.kept, names: names) },
            mayEdit: shared.isMine && !shared.isFromANewerFernlet,
            isInTheBook: shared.isMine && book.ownRecipe(shared.bookID) != nil, mayRemoveForEveryone: shared.authorHasLeft)
    }

    private func original(_ key: HouseholdRecipeKey, kept: HouseholdKeptOriginal?,
                          names: [HouseholdMemberID: String]) -> HouseholdOriginal? {
        guard !shelf.blocked.contains(key.author) else { return nil }
        let now = shelf.recipes[key]?.content.recipe.name
        let name = now ?? kept?.name
        return HouseholdOriginal(key: key, name: name, nameIsScreened: key.author != shelf.me && name.map(ItemNameModeration.containsBlockedTerm) == true, addedBy: addedBy(key.author, names: names), isThere: now != nil)
    }

    private func addedBy(_ member: HouseholdMemberID, names: [HouseholdMemberID: String]) -> HouseholdAddedBy {
        HouseholdAddedBy(member: member, name: names[member], isMe: member == shelf.me,
                         hasLeft: !shelf.currentMembers.contains(member))
    }

    private func people(names: [HouseholdMemberID: String]) -> [HouseholdRecipePerson] {
        shelf.addedBy.map { HouseholdRecipePerson(addedBy: addedBy($0.key, names: names), count: $0.value) }.sorted { lhs, rhs in
            if lhs.addedBy.isMe != rhs.addedBy.isMe { return lhs.addedBy.isMe }
            return Self.precedes((lhs.addedBy.name ?? "", lhs.id.hex), (rhs.addedBy.name ?? "", rhs.id.hex))
        }
    }

    private static func byName(_ lhs: HouseholdRecipeEntry, _ rhs: HouseholdRecipeEntry) -> Bool {
        precedes((lhs.name, lhs.key.author.hex + lhs.key.item.hex), (rhs.name, rhs.key.author.hex + rhs.key.item.hex))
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
