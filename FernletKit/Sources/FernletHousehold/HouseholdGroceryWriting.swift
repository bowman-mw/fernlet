// HouseholdGroceryWriting.swift
// FernletHousehold
//
// The one door to a joint grocery row (household step 3c), and what a dinner's recipe stands at. Whatever is written to
// Everyone's goes through ``HouseholdReplica/putGrocery(_:body:isNew:recipes:now:)``, so that the name of a recipe that isn't
// shared is in no row the others get, whoever asked for what.

import Foundation

/// Which recipes are in the household, as this device knows it.
nonisolated struct HouseholdGroceryRecipes: Equatable, Sendable {
    /// In it now, by somebody who isn't blocked here. Empty while recipes are off on this device: what it holds of them may be old.
    var shared: Set<HouseholdItemID> = []
    /// Known to be in it no more, or only somebody's who is blocked here.
    var takenOut: Set<HouseholdItemID> = []

    /// Nothing known.
    init() {}

    /// Reads them out of `replica`.
    init(_ replica: HouseholdReplica) {
        let kind = HouseholdRowKind(.recipe)
        // R2: bounded by the rows one phone holds.
        for (name, row) in replica.rows where row.header.kind == kind && replica.rank(row).standing == 2 {
            let isBlocked = row.author.map(replica.blocked.contains) ?? false
            if row.header.state == .live, !isBlocked, !replica.isRemovedByOthers(name: name, row: row) {
                shared.insert(row.header.item)
            } else {
                takenOut.insert(row.header.item)
            }
        }
        takenOut.subtract(shared)
        if !replica.isOn(kind) { shared = [] }
    }
}

extension HouseholdReplica {
    /// A live grocery row of Everyone's that this build reads and may change; `nil` for anything else.
    nonisolated func grocery(_ item: HouseholdItemID) -> (body: HouseholdGroceryBody, digest: Data)? {
        guard let row = rows[namer.name(kind: HouseholdRowKind(.grocery), author: nil, item: item)], row.header.state == .live,
              row.header.isReadable, !HouseholdReplica.isFromANewerFernlet(row), let body = HouseholdGroceryBody(decoding: row.body) else { return nil }
        return (body, row.digest)
    }

    /// Writes a grocery row of Everyone's. A dinner is named only for a recipe that is in the household now; a row that names one
    /// already keeps the name until that recipe is known to be out. Returns the dinner the row doesn't say, for this device's
    /// notes. A body that says what the row says is not written again.
    mutating func putGrocery(_ item: HouseholdItemID, body: HouseholdGroceryBody, isNew: Bool, recipes: HouseholdGroceryRecipes,
                             now: Date) throws(HouseholdEditError) -> HouseholdGroceryFor? {
        var body = body, unsaid: HouseholdGroceryFor?
        if let dinner = body.dinner, isNew ? !recipes.shared.contains(dinner.recipe) : recipes.takenOut.contains(dinner.recipe) {
            body.dinner = nil
            unsaid = dinner
        }
        if let held = grocery(item), held.body == body { return unsaid }
        guard let bytes = body.encoded() else { throw .tooLarge }
        try putJoint(.grocery, item: item, body: bytes, now: now)
        return unsaid
    }

    /// Clears exactly the rows in `seen`: each is still the one the screen showed, and ticked. What was changed since stays.
    /// Returns how many went.
    mutating func clearGroceries(_ seen: [HouseholdItemID: Data]) throws(HouseholdEditError) -> Int {
        let items = seen.filter { item, digest in
            guard let held = grocery(item) else { return false }
            return held.digest == digest && held.body.isTicked
        }
        return try clear(.grocery, items: items.keys.sorted())
    }
}
