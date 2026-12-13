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

/// Both lists as they were read once.
nonisolated struct HouseholdGroceryRows: Equatable, Sendable {
    /// The live rows of each list, by item.
    var live: [HouseholdGroceryList: [HouseholdItemID: HouseholdGroceryRow]] = [:]
    /// The items of each list that were carried in.
    var cleared: [HouseholdGroceryList: Set<HouseholdItemID>] = [:]
    /// What there is to show.
    var shelf = HouseholdGroceryShelf()

    /// Nothing read.
    init() {}

    /// Reads the lists out of the household and the person's drawer. What is in a joint row is anybody's choice: call it off the
    /// main actor.
    init(_ replica: HouseholdReplica, drawer: HouseholdDrawer?, notes: HouseholdGroceryNotes, mayEdit: Bool) {
        shelf.isRead = true
        shelf.isIn = replica.status.isIn
        shelf.isOn = shelf.isIn && replica.isOn(HouseholdRowKind(.grocery))
        guard shelf.isOn else { return }
        shelf.mayWrite = mayEdit
        readEveryones(replica)
        if let drawer { readMine(drawer) }
        shelf.basics = Self.basics(replica)
        let all = HouseholdGroceryList.allCases.flatMap { live[$0].map { Array($0.values) } ?? [] }
        shelf.take(Self.lines(all))
        shelf.dinners = Self.dinners(all, notes: notes)
    }

    private mutating func readEveryones(_ replica: HouseholdReplica) {
        let recipes = HouseholdGroceryRecipes(replica), kind = HouseholdRowKind(.grocery)
        var rows: [HouseholdItemID: HouseholdGroceryRow] = [:], gone: Set<HouseholdItemID> = [], newer = 0
        // R2: bounded by the rows one phone holds.
        for row in replica.rows.values where row.header.kind == kind {
            if row.header.state == .cleared { gone.insert(row.header.item) }
            guard row.header.state == .live else { continue }
            guard row.header.isReadable, !HouseholdReplica.isFromANewerFernlet(row) else {
                newer += 1
                continue
            }
            guard let body = HouseholdGroceryBody(decoding: row.body) else { continue }
            let dinner = body.dinner.flatMap { recipes.takenOut.contains($0.recipe) ? nil : $0 }
            rows[row.header.item] = HouseholdGroceryRow(item: row.header.item, list: .everyones, body: body, digest: row.digest, dinner: dinner)
        }
        take(rows, cleared: gone, newer: newer, list: .everyones)
    }

    private mutating func readMine(_ drawer: HouseholdDrawer) {
        var rows: [HouseholdItemID: HouseholdGroceryRow] = [:], gone: Set<HouseholdItemID> = [], newer = 0
        // R2: bounded by the rows one drawer holds.
        for row in drawer.rows.values where row.kind.known == .justYou {
            if row.state == .cleared { gone.insert(row.item) }
            guard row.state == .live else { continue }
            guard !row.isFromANewerFernlet else {
                newer += 1
                continue
            }
            guard let body = HouseholdGroceryBody(decoding: row.body) else { continue }
            rows[row.item] = HouseholdGroceryRow(item: row.item, list: .mine, body: body, digest: row.digest, dinner: body.dinner)
        }
        take(rows, cleared: gone, newer: newer, list: .mine)
    }

    private mutating func take(_ rows: [HouseholdItemID: HouseholdGroceryRow], cleared gone: Set<HouseholdItemID>, newer: Int, list: HouseholdGroceryList) {
        live[list] = rows
        cleared[list] = gone
        shelf.newerRows[list] = newer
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
