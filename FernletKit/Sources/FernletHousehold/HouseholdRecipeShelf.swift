// HouseholdRecipeShelf.swift
// FernletHousehold
//
// The household's recipes as one device reads them, worked out of a replica once and kept as a value until the
// next refresh or edit (household step 2d). READ ONLY: nothing in it is ever written into the person's book, the
// synced record or the saved recipes (plan section 18, rule 11), and whoever reads a recipe here is handed its
// foods with it.

import FernletDomainModel
import Foundation

/// One recipe of the household.
public nonisolated struct HouseholdSharedRecipe: Equatable, Sendable, Identifiable {
    /// Whose, and which.
    public let key: HouseholdRecipeKey
    /// The record's name: what removes it for everyone once its author has gone.
    public let recordName: String
    /// The digest of the row: what an act says it started from.
    public let rowDigest: Data
    /// The row's body.
    public let body: HouseholdRecipeBody
    /// The recipe with its foods, checked when somebody else wrote it.
    public let content: HouseholdRecipeContent
    /// The digest its photo is kept under, when it has one.
    public let photoDigest: Data?
    /// Whether this person put it in: read off the signed row, never off the recipe.
    public let isMine: Bool
    /// Whether its author is no longer in: nobody may change it, anyone may remove it.
    public let authorHasLeft: Bool
    /// Whether this Fernlet may change it, when it is this person's: a newer one wrote it otherwise.
    public let isFromANewerFernlet: Bool

    /// Whose and which.
    public var id: HouseholdRecipeKey { key }
    /// The id plans, cooking runs and lines point at.
    public var recipeID: UUID { key.item.uuid }
    /// Which recipe of its author's book it is.
    public var bookID: UUID { body.bookID ?? key.item.uuid }
    /// The digest of its words.
    public var text: HouseholdTextDigest { HouseholdTextDigest(text: content) }
    /// The digest versions compare: the words, the steps and what it makes.
    public var fullText: HouseholdTextDigest { HouseholdTextDigest(full: content) }
}

/// An own recipe's row, live or removed, whatever the part switch says.
public nonisolated struct HouseholdOwnRecipeRow: Equatable, Sendable {
    /// The digest of the row.
    public let rowDigest: Data
    /// Whether it is in the household now, as far as this device knows.
    public let isLive: Bool
    /// Whether this person's shelf holds exactly this, as far as this device knows: `false` while it waits to go up.
    public let isOnTheShelf: Bool
    /// The recipe, when live and readable; the last live form when it was taken out.
    public let recipe: HouseholdSharedRecipe?
}

/// The household's recipes, as this device reads them.
public nonisolated struct HouseholdRecipeShelf: Equatable, Sendable {
    /// Whether the rows were read. A shelf of headers only (``init(headersOf:now:)``) says who is in and which of the
    /// person's own recipes are there, and shows none: nothing may be taken for missing until it was read.
    public var isRead = false
    /// How many rows' words were read to make this shelf, those known from the last one left out: what a refresh costs.
    private(set) var rowsRead = 0
    /// Whether this device takes part now. Everything else is empty when it does not.
    public var isIn = false
    /// Whether recipes are on for this device: off, none are shown, published, removed or asked about here.
    public var isOn = false
    /// Whether the person is in on another device too.
    public var hasAnotherOwnDevice = false
    /// Whether this person's shelf is there and was not just made again: questions about what is missing wait
    /// otherwise, since the other device may have been wiped.
    public var isSettled = false
    /// This person.
    public var me: HouseholdMemberID?
    /// Who is in now.
    public var currentMembers: Set<HouseholdMemberID> = []
    /// Every recipe there is to show, by key.
    public var recipes: [HouseholdRecipeKey: HouseholdSharedRecipe] = [:]
    /// Who this device first saw share each item, of those that are not this person's: remembered by the ledger.
    public var firstAuthors: [HouseholdItemID: HouseholdMemberID] = [:]
    /// This person's own rows, the removed ones among them.
    public private(set) var own: [HouseholdItemID: HouseholdOwnRecipeRow] = [:]
    /// This person's live recipes, in item order.
    public private(set) var ownLive: [HouseholdSharedRecipe] = []
    /// The item each own recipe of the book is shared under, for those with a row that says which recipe it is.
    private var itemOfBook: [UUID: HouseholdItemID] = [:]
    /// Who wrote each recipe a newer Fernlet saved, which this one keeps and can't show ("Update Fernlet to see this"),
    /// in row order.
    public var unreadable: [HouseholdMemberID] = []
    /// How many there are.
    public var unreadableCount: Int { unreadable.count }
    /// Whom the person blocked: nothing of theirs shows, and a version made from one of theirs shows no link.
    public var blocked: Set<HouseholdMemberID> = []

    /// No household.
    public init() {}

    /// Reads the recipes out of `replica`. `previous` is the last shelf made: a row whose bytes did not change
    /// is not read again.
    ///
    /// Reading a body is work, and what is in somebody else's is theirs to choose: call it off the main actor.
    public init(_ replica: HouseholdReplica, previous: HouseholdRecipeShelf? = nil, now: Date) {
        self.init(standingOf: replica, now: now)
        isRead = true
        guard replica.status.isIn || replica.personIsOut else { return }
        let known = Self.byDigest(previous)
        for visible in replica.visibleRows(of: .recipe) {
            // Somebody this person blocked: what they put in is not shown here, on any of the person's devices.
            if let author = visible.row.author, author != replica.me, replica.blocked.contains(author) { continue }
            if known[visible.row.digest] == nil { rowsRead += 1 }
            guard visible.isReadable, let recipe = Self.recipe(visible.row, name: visible.name, left: visible.authorHasLeft,
                                                               me: replica.me, known: known) else {
                if let author = visible.row.author { unreadable.append(author) }
                continue
            }
            recipes[recipe.key] = recipe
        }
        readOwn(replica, known: known)
    }

    /// Who is in, and which of this person's own recipes are there, with no word of any recipe read: what a desk opens with.
    init(headersOf replica: HouseholdReplica, now: Date) {
        self.init(standingOf: replica, now: now)
        guard replica.status.isIn || replica.personIsOut else { return }
        var rows: [HouseholdItemID: HouseholdOwnRecipeRow] = [:]
        for (name, row) in replica.ownRows(of: .recipe) {
            rows[row.header.item] = HouseholdOwnRecipeRow(
                rowDigest: row.digest, isLive: row.header.state == .live,
                isOnTheShelf: replica.holdings[replica.me]?[name]?.digest == row.digest, recipe: nil)
        }
        setOwn(rows)
    }

    private init(standingOf replica: HouseholdReplica, now: Date) {
        guard replica.status.isIn || replica.personIsOut else { return }
        isIn = replica.status.isIn
        isOn = replica.isOn(HouseholdRowKind(.recipe))
        me = replica.me
        currentMembers = Set(replica.roster.view.currentMembers)
        hasAnotherOwnDevice = replica.roster.view.currentDevices(of: replica.me).count > 1
        isSettled = replica.status == .active && !replica.wasJustSharedAgain(now: now)
        blocked = replica.blocked
    }

    /// Reads this person's own rows, and nobody else's: for an act made before the shelf was read.
    mutating func readOwn(_ replica: HouseholdReplica, known: [Data: HouseholdSharedRecipe] = [:]) {
        var rows: [HouseholdItemID: HouseholdOwnRecipeRow] = [:]
        for (name, row) in replica.ownRows(of: .recipe) {
            let isLive = row.header.state == .live
            let shown = isLive ? row : replica.lastLiveOwnRow(.recipe, item: row.header.item)
            rows[row.header.item] = HouseholdOwnRecipeRow(
                rowDigest: row.digest, isLive: isLive, isOnTheShelf: replica.holdings[replica.me]?[name]?.digest == row.digest,
                recipe: shown.flatMap { Self.recipe($0, name: name, left: false, me: replica.me, known: known) })
        }
        setOwn(rows)
    }

    /// Takes this person's rows, and works out once what is asked of them for every recipe of the book.
    private mutating func setOwn(_ rows: [HouseholdItemID: HouseholdOwnRecipeRow]) {
        own = rows
        ownLive = rows.values.filter(\.isLive).compactMap(\.recipe).sorted { $0.key < $1.key }
        // Live before removed, then in item order: the first one names it.
        let named = rows.sorted { $0.value.isLive != $1.value.isLive ? $0.value.isLive : $0.key < $1.key }
        itemOfBook = Dictionary(named.compactMap { item, row in (row.recipe?.bookID).map { ($0, item) } }, uniquingKeysWith: { first, _ in first })
    }

    private static func byDigest(_ previous: HouseholdRecipeShelf?) -> [Data: HouseholdSharedRecipe] {
        guard let previous else { return [:] }
        let all = Array(previous.recipes.values) + previous.own.values.compactMap(\.recipe)
        return Dictionary(all.map { ($0.rowDigest, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func recipe(_ row: HouseholdLastingRow, name: String, left: Bool, me: HouseholdMemberID,
                               known: [Data: HouseholdSharedRecipe]) -> HouseholdSharedRecipe? {
        guard let author = row.author, row.header.isReadable else { return nil }
        let item = row.header.item
        let read: (body: HouseholdRecipeBody, content: HouseholdRecipeContent)
        if let held = known[row.digest] {
            read = (held.body, held.content)
        } else if author == me {
            guard let body = try? HouseholdRecipeBody(decoding: row.body), let content = try? body.content(item: item, isOwn: true) else { return nil }
            read = (body, content)
        } else {
            // What this build knows, and nothing else of it: nobody changes somebody else's row, so nothing is stripped.
            guard let theirs = HouseholdRecipeBody.readingTheirs(row.body, item: item) else { return nil }
            read = theirs
        }
        let (body, content) = read
        return HouseholdSharedRecipe(
            key: HouseholdRecipeKey(author: author, item: row.header.item), recordName: name, rowDigest: row.digest,
            body: body, content: content, photoDigest: row.header.photoDigest, isMine: author == me, authorHasLeft: left,
            isFromANewerFernlet: HouseholdReplica.isFromANewerFernlet(row))
    }

    // MARK: - Looking things up

    /// The item an own recipe of the book is shared under, or would be: the one whose row says it is this recipe,
    /// live before removed, else the recipe's own id.
    public func item(ofBook id: UUID) -> HouseholdItemID {
        itemOfBook[id] ?? HouseholdItemID(uuid: id)
    }

    /// The recipe a plan, a cooking run or a line means by `id`: this person's own first, then that of whoever this device
    /// first saw share it (``firstAuthors``). Anybody can write a row under an id that is somebody else's recipe: it is
    /// listed as theirs, and never answers for the other one, also once that one is gone.
    public func recipe(withID id: UUID) -> HouseholdSharedRecipe? {
        let item = HouseholdItemID(uuid: id)
        if let me, let mine = recipes[HouseholdRecipeKey(author: me, item: item)] { return mine }
        if let first = firstAuthors[item] { return recipes[HouseholdRecipeKey(author: first, item: item)] }
        return recipes.values.filter { $0.key.item == item }.min { $0.key < $1.key }
    }

    /// Whether `shared` is what its id means here: the one rule, for a page, a line and a plan alike.
    func answers(_ shared: HouseholdSharedRecipe) -> Bool { recipe(withID: shared.recipeID)?.key == shared.key }

    /// The people who put recipes in, with how many: the Added by filter.
    public var addedBy: [HouseholdMemberID: Int] {
        Dictionary(recipes.values.map { ($0.key.author, 1) }, uniquingKeysWith: +)
    }

    /// The versions of `original`, in key order.
    public func versions(of original: HouseholdRecipeKey) -> [HouseholdSharedRecipe] {
        recipes.values.filter { $0.body.original == original }.sorted { $0.key < $1.key }
    }
}

extension HouseholdReplica {
    /// This person's own rows of a kind, by record name, the removed ones and those of a part that is switched
    /// off among them: what an act is weighed against, never what a screen lists.
    public func ownRows(of kind: HouseholdKnownKind) -> [String: HouseholdLastingRow] {
        let wanted = HouseholdRowKind(kind)
        return rows.filter { $0.value.author == me && $0.value.header.kind == wanted && rank($0.value).standing == 2 }
    }
}
