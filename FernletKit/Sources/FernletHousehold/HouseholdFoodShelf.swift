// HouseholdFoodShelf.swift
// FernletHousehold
//
// The household's products and foods as one device reads them, worked out of a replica once and kept as a value until the
// next refresh or edit (household step 2e). READ ONLY: nothing in it is ever written into the person's foods or the synced
// record (plan section 18, rule 11).

import FernletDomainModel
import Foundation

/// One product or food of the household.
public nonisolated struct HouseholdSharedFood: Equatable, Sendable, Identifiable {
    /// Whose, and which.
    public let key: HouseholdFoodKey
    /// The record's name: what removes it for everyone once its author has gone.
    public let recordName: String
    /// The digest of the row: what an act says it started from.
    public let rowDigest: Data
    /// Scanned or made by hand, as its row says.
    public let kind: HouseholdFoodKind
    /// The row's body.
    public let body: HouseholdFoodBody
    /// The food under the item's id, checked when somebody else wrote it, its names as they wrote them.
    let food: FoodItem
    /// The same as a screen shows it: a name somebody else wrote that holds a word Fernlet doesn't show is replaced.
    public let shown: FoodItem
    /// Whether the name was replaced.
    public let nameIsScreened: Bool
    /// Whether this person put it in: read off the signed row, never off the food.
    public let isMine: Bool
    /// Whether its author is no longer in: nobody may change it, anyone may remove it.
    public let authorHasLeft: Bool
    /// Whether a newer Fernlet wrote the row: this one may not change it, when it is this person's.
    public let isFromANewerFernlet: Bool
    /// What it says.
    let digest: HouseholdPartDigest
    /// When it last changed, for the order a scan offers: what its author's app says, unless that is later than the row itself
    /// was written, which can't be. Such a one counts as the oldest, or it would come first for good.
    let changedAt: Date

    /// Whose and which.
    public var id: HouseholdFoodKey { key }
    /// The id a meal, a recipe's line and a search row point at.
    public var foodID: UUID { key.item.uuid }
    /// Which food of its author's it is.
    public var bookID: UUID { body.bookID ?? key.item.uuid }
}

/// An own food's row, live or removed, whatever the part switch says.
public nonisolated struct HouseholdOwnFoodRow: Equatable, Sendable {
    /// The digest of the row.
    public let rowDigest: Data
    /// Whether it is in the household now, as far as this device knows.
    public let isLive: Bool
    /// Whether this person's shelf holds exactly this: `false` while it waits to go up.
    public let isOnTheShelf: Bool
    /// The food, when live and readable; the last live form when it was taken out.
    public let food: HouseholdSharedFood?
    /// The row of the person's other device that this one stands over, where both were written at once.
    var under: HouseholdSharedFood?
    /// Whether this person's shelf holds it in any form: the others may read it, whatever was done here since.
    var isOutThere = false
}

/// The household's products and foods, as this device reads them.
public nonisolated struct HouseholdFoodShelf: Equatable, Sendable {
    /// Whether the rows were read: nothing may be taken for missing until then.
    public private(set) var isRead = false
    /// Whether this device takes part now. Everything else is empty when it does not.
    public private(set) var isIn = false
    /// Whether products and foods are on for this device: off, none are shown, scanned, published, removed or asked about here.
    public private(set) var isOn = false
    /// Whether this person's shelf is there and was not just made again.
    public private(set) var isSettled = false
    /// This person.
    public private(set) var me: HouseholdMemberID?
    /// Who is in now.
    public private(set) var currentMembers: Set<HouseholdMemberID> = []
    /// Every food there is to show, by key.
    public private(set) var foods: [HouseholdFoodKey: HouseholdSharedFood] = [:]
    /// This person's own rows, the removed ones among them.
    public private(set) var own: [HouseholdItemID: HouseholdOwnFoodRow] = [:]
    /// This person's live foods, in item order.
    public private(set) var ownLive: [HouseholdSharedFood] = []
    /// Who wrote each food a newer Fernlet saved, which this one keeps and can't show, in row order.
    public private(set) var unreadable: [HouseholdMemberID] = []
    /// Whom the person blocked: nothing of theirs shows or scans, and a version made from one of theirs shows no link.
    public private(set) var blocked: Set<HouseholdMemberID> = []
    /// Who this device first saw share each item, of those that are not this person's: remembered by the ledger.
    var firstAuthors: [HouseholdItemID: HouseholdMemberID] = [:]
    /// The item each own food is shared under, for those with a row that says which food it is.
    private var itemOfBook: [UUID: HouseholdItemID] = [:]

    /// No household.
    public init() {}

    /// Reads the foods out of `replica`. `previous` is the last shelf made: a row whose bytes did not change is not read
    /// again. `hiddenName` stands in for a name somebody else wrote that Fernlet doesn't show.
    ///
    /// What is in somebody else's is theirs to choose: call it off the main actor.
    public init(_ replica: HouseholdReplica, previous: HouseholdFoodShelf? = nil, now: Date, hiddenName: String = "") {
        self.init(standingOf: replica, now: now)
        isRead = true
        guard isIn || replica.personIsOut else { return }
        let known = Self.byDigest(previous)
        var stamps: [HouseholdFoodKey: HouseholdStamp] = [:]
        // R2: bounded by the rows one phone holds.
        for visible in HouseholdFoodKind.allCases.flatMap({ replica.visibleRows(of: $0.row) }) {
            guard let author = visible.row.author, author == replica.me || !replica.blocked.contains(author) else { continue }
            guard visible.isReadable else {
                unreadable.append(author)
                continue
            }
            guard let food = Self.food(visible.row, name: visible.name, left: visible.authorHasLeft, me: replica.me, known: known, hiddenName: hiddenName),
                  stamps[food.key].map({ $0 < visible.row.header.stamp }) ?? true else { continue }
            // One food under both kinds: the newer row is it.
            stamps[food.key] = visible.row.header.stamp
            foods[food.key] = food
        }
        readOwn(replica, known: known)
    }

    /// Who is in, with no food read: what a desk opens with.
    init(standingOf replica: HouseholdReplica, now: Date) {
        guard replica.status.isIn || replica.personIsOut else { return }
        isIn = replica.status.isIn
        isOn = replica.isOn(HouseholdRowKind(.product))
        me = replica.me
        currentMembers = Set(replica.roster.view.currentMembers)
        isSettled = replica.status == .active && !replica.wasJustSharedAgain(now: now)
        blocked = replica.blocked
    }

    /// Reads this person's own rows, and nobody else's: for an act made before the shelf was read.
    mutating func readOwn(_ replica: HouseholdReplica, known: [Data: HouseholdSharedFood] = [:]) {
        var rows: [HouseholdItemID: [(name: String, row: HouseholdLastingRow)]] = [:]
        for kind in HouseholdFoodKind.allCases {
            for (name, row) in replica.ownRows(of: kind.row) { rows[row.header.item, default: []].append((name, row)) }
        }
        own = rows.compactMapValues { Self.ownRow($0.sorted { HouseholdReplica.foodOrder($1.row, $0.row) }, in: replica, known: known) }
        ownLive = own.values.filter(\.isLive).compactMap(\.food).sorted { $0.key < $1.key }
        // Live before removed, then in item order: the first one names it.
        let named = own.sorted { $0.value.isLive != $1.value.isLive ? $0.value.isLive : $0.key < $1.key }
        itemOfBook = Dictionary(named.compactMap { item, row in (row.food?.bookID).map { ($0, item) } }, uniquingKeysWith: { first, _ in first })
    }

    /// One own food out of its rows, the one to go by first.
    private static func ownRow(_ rows: [(name: String, row: HouseholdLastingRow)], in replica: HouseholdReplica, known: [Data: HouseholdSharedFood]) -> HouseholdOwnFoodRow? {
        guard let (name, row) = rows.first, let kind = row.header.kind.known else { return nil }
        func read(_ row: HouseholdLastingRow?) -> HouseholdSharedFood? {
            row.flatMap { food($0, name: name, left: false, me: replica.me, known: known, hiddenName: "") }
        }
        let isLive = row.header.state == .live, shelf = replica.holdings[replica.me]
        // The other kind's row is another text of the same food, as one the person's other device wrote at once is.
        let other = rows.dropFirst().first { $0.row.header.state == .live }?.row
        return HouseholdOwnFoodRow(rowDigest: row.digest, isLive: isLive, isOnTheShelf: shelf?[name]?.digest == row.digest,
                                   food: read(isLive ? row : replica.lastLiveOwnRow(kind, item: row.header.item)),
                                   under: isLive ? read(replica.rowsUnder[name] ?? other) : nil,
                                   isOutThere: rows.contains { shelf?[$0.name] != nil })
    }

    private static func byDigest(_ previous: HouseholdFoodShelf?) -> [Data: HouseholdSharedFood] {
        guard let previous else { return [:] }
        let all = Array(previous.foods.values) + previous.own.values.flatMap { [$0.food, $0.under].compactMap { $0 } }
        return Dictionary(all.map { ($0.rowDigest, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private static func food(_ row: HouseholdLastingRow, name: String, left: Bool, me: HouseholdMemberID, known: [Data: HouseholdSharedFood],
                             hiddenName: String) -> HouseholdSharedFood? {
        guard let author = row.author, let kind = HouseholdFoodKind(row.header.kind), row.header.isReadable else { return nil }
        let item = row.header.item, isMine = author == me
        let read: (body: HouseholdFoodBody, food: FoodItem), digest: HouseholdPartDigest
        if let held = known[row.digest] {
            (read, digest) = ((held.body, held.food), held.digest)
        } else if isMine {
            guard let body = try? HouseholdFoodBody(decoding: row.body), let food = body.food(item: item) else { return nil }
            (read, digest) = ((body, food), HouseholdRecipeParts.food(food))
        } else {
            guard let theirs = HouseholdFoodBody.readingTheirs(row.body, item: item) else { return nil }
            (read, digest) = (theirs, HouseholdRecipeParts.food(theirs.food))
        }
        let isScreened = !isMine && ItemNameModeration.containsBlockedTerm(read.food.name)
        let said = read.body.actAt ?? .distantPast
        return HouseholdSharedFood(
            key: HouseholdFoodKey(author: author, item: item), recordName: name, rowDigest: row.digest, kind: kind, body: read.body,
            food: read.food, shown: isMine ? read.food : screened(read.food, hiddenName: hiddenName), nameIsScreened: isScreened,
            isMine: isMine, authorHasLeft: left, isFromANewerFernlet: HouseholdReplica.isFromANewerFernlet(row), digest: digest,
            changedAt: said > row.header.stamp.date.addingTimeInterval(clockSlack) ? .distantPast : said)
    }

    /// How far two devices' clocks may be apart before a date is taken for impossible.
    private static let clockSlack: TimeInterval = 24 * 60 * 60

    /// `food` with nothing in it that holds a word Fernlet doesn't show: `hiddenName` for its name, and the rest left out.
    private static func screened(_ food: FoodItem, hiddenName: String) -> FoodItem {
        func isFine(_ text: String) -> Bool { !ItemNameModeration.containsBlockedTerm(text) }
        var out = food
        if !isFine(food.name) { out.name = hiddenName }
        out.brandSource = food.brandSource.flatMap { isFine($0) ? $0 : nil }
        out.servingDescription = food.servingDescription.flatMap { isFine($0) ? $0 : nil }
        if !isFine(food.servingUnit) { out.servingUnit = RecipeUnit.serving.rawValue }
        if !isFine(food.category) { out.category = "" }
        out.portions = food.portions.filter { isFine($0.unit) && isFine($0.description ?? "") }
        return out
    }

    // MARK: - Looking things up

    /// The item an own food is shared under, or would be: the one whose row says it is this food, live before removed, else the
    /// food's own id. Sharing one again that was taken out is therefore the same item.
    public func item(ofBook id: UUID) -> HouseholdItemID { itemOfBook[id] ?? HouseholdItemID(uuid: id) }

    /// The food a meal, a line or a search row means by `id`: this person's own first, then that of whoever this device first
    /// saw share it. Anybody can write a row under an id that is somebody else's: it is listed as theirs, and never answers for
    /// the other one, also once that one is gone.
    public func food(withID id: UUID) -> HouseholdSharedFood? {
        let item = HouseholdItemID(uuid: id)
        if let me, let mine = foods[HouseholdFoodKey(author: me, item: item)] { return mine }
        if let first = firstAuthors[item] { return foods[HouseholdFoodKey(author: first, item: item)] }
        return foods.values.filter { $0.key.item == item }.min { $0.key < $1.key }
    }

    /// Whether `shared` is what its id means here.
    func answers(_ shared: HouseholdSharedFood) -> Bool { food(withID: shared.foodID)?.key == shared.key }

    /// The versions of `original`, in key order.
    public func versions(of original: HouseholdFoodKey) -> [HouseholdSharedFood] {
        foods.values.filter { $0.body.original == original }.sorted { $0.key < $1.key }
    }
}
