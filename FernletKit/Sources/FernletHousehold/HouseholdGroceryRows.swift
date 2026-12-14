// HouseholdGroceryRows.swift
// FernletHousehold
//
// Reading the grocery rows of both lists (household step 3c), and making the lines a person sees out of them.
//
// THE LINES. The rows of dinners that say one name and whose amounts can be added are ONE line, with the dinners' names under
// it. Typed things with one name and one amount are one line too, with that amount and not a sum: two people who both thought of
// milk want one. A typed thing and a dinner's stay apart, and so do what is open and what is in the basket. A line stands where
// the first of its rows was added, whatever is done to it since.

import FernletDomainModel
import Foundation

/// One grocery row as it was read.
nonisolated struct HouseholdGroceryRow: Equatable, Sendable {
    /// Which thing.
    let item: HouseholdItemID
    /// Which list it is on.
    let list: HouseholdGroceryList
    /// What it says.
    let body: HouseholdGroceryBody
    /// The digest of the row.
    let digest: Data
    /// The dinner a screen may say it is for.
    let dinner: HouseholdGroceryFor?

    /// Where it stands.
    var place: HouseholdGroceryPlace { HouseholdGroceryPlace(minute: body.minute, position: body.position, item: item) }

    /// What a screen sees of it in a line.
    var part: HouseholdGroceryPart {
        HouseholdGroceryPart(item: item, dinnerName: dinner?.name, recipe: dinner?.recipe, cookFor: dinner?.cookFor, amount: body.amount,
                             batch: body.batch, row: digest)
    }
}

/// What a device brings to a reading of the lists.
nonisolated struct HouseholdGroceryAtHand: Sendable {
    /// What it remembers.
    let notes: HouseholdGroceryNotes
    /// Whether anything may be written now.
    let mayEdit: Bool
    /// The recipes an act made here takes out of the household, gone up or not.
    let stopped: Set<HouseholdItemID>
    /// What stands in for a name somebody else wrote that Fernlet doesn't show.
    let hiddenName: String
    /// When it reads.
    let now: Date
}

/// The rows of one list as they were found, before anything is known of the dinners they name.
private nonisolated struct HouseholdGroceryFound {
    var live: [HouseholdItemID: (body: HouseholdGroceryBody, digest: Data)] = [:]
    var cleared: Set<HouseholdItemID> = []
    var items: Set<HouseholdItemID> = []
    var newer = 0

    /// The recipes the rows name.
    var recipes: Set<HouseholdItemID> { Set(live.values.compactMap { $0.body.dinner?.recipe }) }

    mutating func take(_ item: HouseholdItemID, _ state: HouseholdRowState, body: Data, digest: Data, isNewer: Bool) {
        items.insert(item)
        if state == .cleared { cleared.insert(item) }
        guard state == .live else { return }
        if isNewer {
            newer += 1
        } else if let body = HouseholdGroceryBody(decoding: body) {
            live[item] = (body, digest)
        }
    }

    /// The live ones, with the dinner a screen may say of each.
    func rows(on list: HouseholdGroceryList, dinner: (HouseholdGroceryFor) -> HouseholdGroceryFor?) -> [HouseholdGroceryRow] {
        live.map { item, held in
            HouseholdGroceryRow(item: item, list: list, body: held.body, digest: held.digest, dinner: held.body.dinner.flatMap(dinner))
        }
    }
}

/// Both lists as they were read once.
nonisolated struct HouseholdGroceryRows: Equatable, Sendable {
    /// The live rows of each list, by item.
    var live: [HouseholdGroceryList: [HouseholdItemID: HouseholdGroceryRow]] = [:]
    /// The items of each list that were carried in.
    var cleared: [HouseholdGroceryList: Set<HouseholdItemID>] = [:]
    /// Every item Just you has a row of, in whatever state: writing one of them again takes no more room.
    var justYouItems: Set<HouseholdItemID> = []
    /// What there is to show.
    var shelf = HouseholdGroceryShelf()

    /// Nothing read.
    init() {}

    /// Reads the lists out of the household and the person's drawer. `reading` is what this device brings to it. What is in a joint
    /// row is anybody's choice: call it off the main actor.
    init(_ replica: HouseholdReplica, drawer: HouseholdDrawer?, reading: HouseholdGroceryAtHand) {
        shelf.isRead = true
        shelf.isIn = replica.status.isIn
        shelf.isOn = shelf.isIn && replica.isOn(HouseholdRowKind(.grocery))
        let mine = drawer.map(Self.justYou) ?? HouseholdGroceryFound()
        guard shelf.isOn else {
            if shelf.isIn { shelf.mineWhileOff = Self.lines(mine.rows(on: .mine) { _ in nil }) }
            return
        }
        shelf.mayWrite = reading.mayEdit
        shelf.justYouRoom = drawer?.room(now: reading.now) ?? 0
        justYouItems = mine.items
        let everyones = Self.everyones(replica)
        let recipes = HouseholdGroceryRecipes(replica, wanted: everyones.recipes.union(mine.recipes), stopped: reading.stopped)
        take(everyones, .everyones, recipes, hiddenName: reading.hiddenName)
        take(mine, .mine, recipes, hiddenName: reading.hiddenName)
        shelf.basics = Self.basics(replica)
        let all = HouseholdGroceryList.allCases.flatMap { live[$0].map { Array($0.values) } ?? [] }
        shelf.take(Self.lines(all))
        shelf.dinners = Self.dinners(all, notes: reading.notes)
    }

    private static func everyones(_ replica: HouseholdReplica) -> HouseholdGroceryFound {
        let kind = HouseholdRowKind(.grocery)
        var found = HouseholdGroceryFound()
        // R2: bounded by the rows one phone holds.
        for row in replica.rows.values where row.header.kind == kind {
            let isNewer = !row.header.isReadable || HouseholdReplica.isFromANewerFernlet(row)
            found.take(row.header.item, row.header.state, body: row.body, digest: row.digest, isNewer: isNewer)
        }
        return found
    }

    private static func justYou(_ drawer: HouseholdDrawer) -> HouseholdGroceryFound {
        var found = HouseholdGroceryFound()
        // R2: bounded by the rows one drawer holds.
        for row in drawer.rows.values where row.kind.known == .justYou {
            found.take(row.item, row.state, body: row.body, digest: row.digest, isNewer: row.isFromANewerFernlet)
        }
        return found
    }

    private mutating func take(_ found: HouseholdGroceryFound, _ list: HouseholdGroceryList, _ recipes: HouseholdGroceryRecipes, hiddenName: String) {
        let rows = found.rows(on: list) { recipes.shown($0, on: list, hiddenName: hiddenName) }
        live[list] = Dictionary(rows.map { ($0.item, $0) }, uniquingKeysWith: { first, _ in first })
        cleared[list] = found.cleared
        shelf.newerRows[list] = found.newer
    }

    private static func basics(_ replica: HouseholdReplica) -> [HouseholdGroceryBasic] {
        replica.visibleRows(of: .basic).compactMap { visible in
            guard visible.isReadable, let name = HouseholdBasicBody.name(in: visible.row.body) else { return nil }
            return HouseholdGroceryBasic(id: visible.row.header.item, name: name)
        }.sorted { (HouseholdGroceryNames.folded($0.name), $0.id) < (HouseholdGroceryNames.folded($1.name), $1.id) }
    }

    /// The dinners on either list whose recipe is known here: named by a row, or by this device's notes.
    private static func dinners(_ rows: [HouseholdGroceryRow], notes: HouseholdGroceryNotes) -> [HouseholdGroceryDinner] {
        var batches: [HouseholdItemID: (dinner: HouseholdGroceryFor, place: HouseholdGroceryPlace)] = [:]
        for row in rows {
            guard let batch = row.body.batch, let dinner = row.body.dinner ?? notes.dinner(of: batch) else { continue }
            if batches[batch].map({ row.place < $0.place }) ?? true { batches[batch] = (dinner, row.place) }
        }
        let byRecipe = Dictionary(grouping: batches.values) { $0.dinner.recipe }
        return byRecipe.map { recipe, added in
            HouseholdGroceryDinner(recipe: recipe, times: added.count, cookFor: added.max { $0.place < $1.place }?.dinner.cookFor)
        }.sorted { $0.recipe < $1.recipe }
    }

    // MARK: - Lines

    /// The lines `rows` make.
    static func lines(_ rows: [HouseholdGroceryRow]) -> [HouseholdGroceryLine] {
        var order: [String] = [], groups: [String: [HouseholdGroceryRow]] = [:]
        for row in rows.sorted(by: { ($0.place, $0.list.rawValue) < ($1.place, $1.list.rawValue) }) {
            let key = key(of: row)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(row)
        }
        return order.compactMap { groups[$0].flatMap(line) }
    }

    private static func line(_ rows: [HouseholdGroceryRow]) -> HouseholdGroceryLine? {
        guard let first = rows.first else { return nil }
        let amount = first.body.batch == nil ? first.body.amount : sum(rows.map(\.body.amount))
        return HouseholdGroceryLine(list: first.list, name: first.body.name, amount: amount, isTicked: first.body.isTicked,
                                    parts: rows.map(\.part), addedKey: first.place)
    }

    /// What rows have to have in common to be one line.
    private static func key(of row: HouseholdGroceryRow) -> String {
        let body = row.body, start = "\(row.list.rawValue)|\(body.isTicked)|", name = HouseholdGroceryNames.folded(body.name)
        guard body.batch != nil else { return start + "typed|\(typedKey(body.amount))|\(name)" }
        switch body.amount {
        case .measure(_, let unit, _): return start + "dinner|\(unitKey(unit))|\(name)"
        // Somebody's own words can't be added up.
        case .text: return start + "alone|\(row.item.hex)"
        // Nor can a page's line with a number in it: "2 cups flour" twice is not 2 cups.
        case .none: return start + (name.contains(where: \.isNumber) ? "alone|\(row.item.hex)" : "dinner||\(name)")
        }
    }

    private static func typedKey(_ amount: HouseholdGroceryAmount) -> String {
        switch amount {
        case .none: ""
        case .measure(let quantity, let unit, _): "\(quantity)|\(unitKey(unit))"
        case .text(let words): HouseholdGroceryNames.folded(words)
        }
    }

    /// The unit two amounts share: one of Fernlet's however it is spelled, or the same word.
    private static func unitKey(_ unit: String) -> String {
        RecipeUnit.normalized(unit, languages: .englishOnly)?.rawValue ?? "word:\(HouseholdGroceryNames.folded(unit))"
    }

    /// Amounts of one unit, added up. The grams stay only where each of them has its own.
    private static func sum(_ amounts: [HouseholdGroceryAmount]) -> HouseholdGroceryAmount {
        guard amounts.count > 1 else { return amounts.first ?? .none }
        var total = 0.0, grams: Double? = 0, unit: String?
        for case .measure(let quantity, let said, let weight) in amounts {
            total += quantity
            grams = grams.flatMap { sum in weight.map { sum + $0 } }
            unit = unit ?? said
        }
        return unit.map { .measure((total * 10_000).rounded() / 10_000, unit: $0, grams: grams) } ?? .none
    }
}
