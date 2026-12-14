// HouseholdGroceryWriting.swift
// FernletHousehold
//
// The one door to a joint grocery row (household step 3c), and what a dinner's recipe stands at. Whatever is written to
// Everyone's goes through ``HouseholdReplica/putGrocery(_:body:recipes:now:)``, so that the name of a recipe that isn't shared is
// in no row the others get, whoever asked for what.
//
// BOTH HAVE TO SAY YES. A dinner is named on Everyone's only while the household's own row of the recipe is live AND no act made
// here takes it out (a stop made offline waits for a refresh, with the row still live meanwhile). And the name is that row's,
// never the one the caller has: a person may have renamed their own copy and not shared that.

import FernletDomainModel
import Foundation

/// What the household says of the recipes some grocery rows are for, as this device knows it.
nonisolated struct HouseholdGroceryRecipes: Equatable, Sendable {
    /// What each one that is in the household now is called there, this person's own first: anybody can write a row under any id.
    /// Nothing of somebody who is blocked here, and nothing while recipes are off on this device: what it holds may be old.
    private(set) var names: [HouseholdItemID: [String]] = [:]
    /// Known to be in it no more, only somebody's who is blocked here, or taken out by an act made here.
    private(set) var takenOut: Set<HouseholdItemID> = []
    /// Those this person put in themself, whatever became of them.
    private(set) var own: Set<HouseholdItemID> = []
    /// Those somebody else put in.
    private(set) var others: Set<HouseholdItemID> = []

    /// Reads the recipes in `wanted` out of `replica`; only their words are read. `stopped` are those the app says are not shared.
    init(_ replica: HouseholdReplica, wanted: Set<HouseholdItemID>, stopped: Set<HouseholdItemID>) {
        let kind = HouseholdRowKind(.recipe)
        var live: [(item: HouseholdItemID, isOwn: Bool, row: HouseholdLastingRow, name: String)] = []
        // R2: bounded by the rows one phone holds.
        for (name, row) in replica.rows where row.header.kind == kind && wanted.contains(row.header.item) && replica.rank(row).standing == 2 {
            let item = row.header.item, isOwn = row.author == replica.me, isBlocked = row.author.map(replica.blocked.contains) ?? false
            if isOwn { own.insert(item) } else { others.insert(item) }
            if row.header.state == .live, !isBlocked, !replica.isRemovedByOthers(name: name, row: row) {
                live.append((item, isOwn, row, name))
            } else {
                takenOut.insert(item)
            }
        }
        takenOut = takenOut.subtracting(live.map(\.item)).union(stopped.intersection(wanted))
        guard replica.isOn(kind) else { return }
        for recipe in live.sorted(by: { $0.isOwn != $1.isOwn ? $0.isOwn : $0.name < $1.name }) where !takenOut.contains(recipe.item) {
            if let name = Self.name(in: recipe.row) { names[recipe.item, default: []].append(name) }
        }
    }

    /// What a dinner is called in the household now; `nil` where it isn't in it, as far as this device knows. Where two people's
    /// rows have one id, the name that was there already is kept if it is one of theirs.
    func name(of dinner: HouseholdGroceryFor) -> String? {
        guard let names = names[dinner.recipe] else { return nil }
        return names.contains(dinner.name) ? dinner.name : names.first
    }

    /// A dinner as a row of Everyone's may say it, or `nil`. `held` is what that row says already: with nothing known of the
    /// recipe here, a name that is there stays as it is.
    func named(_ dinner: HouseholdGroceryFor, held: HouseholdGroceryFor?) -> HouseholdGroceryFor? {
        guard !takenOut.contains(dinner.recipe) else { return nil }
        guard let name = name(of: dinner) ?? (held?.recipe == dinner.recipe ? held?.name : nil) else { return nil }
        return HouseholdGroceryFor(recipe: dinner.recipe, name: name, cookFor: dinner.cookFor)
    }

    /// A dinner as a screen may say it under a line of `list`: by the household's name for it now, and with `hiddenName` for one
    /// somebody else wrote that holds a word Fernlet doesn't show. `nil` for one that may not be named there any more.
    func shown(_ dinner: HouseholdGroceryFor, on list: HouseholdGroceryList, hiddenName: String) -> HouseholdGroceryFor? {
        if list == .everyones, takenOut.contains(dinner.recipe) { return nil }
        // On Just you the person's own recipes have the name the person gave them.
        let isTheirs = !own.contains(dinner.recipe) && (list == .everyones || others.contains(dinner.recipe))
        var shown = dinner
        if list == .everyones || isTheirs { shown.name = name(of: dinner) ?? dinner.name }
        if isTheirs, ItemNameModeration.containsBlockedTerm(shown.name) { shown.name = hiddenName }
        return shown.name.isEmpty ? nil : shown
    }

    /// Whether a dinner was somebody else's and may not be named here any more: this device remembers nothing of it either.
    func isSomebodyElsesAndGone(_ dinner: HouseholdGroceryFor) -> Bool {
        takenOut.contains(dinner.recipe) && others.contains(dinner.recipe) && !own.contains(dinner.recipe)
    }

    /// The name in a recipe's row; `nil` for a row this build can't read.
    private static func name(in row: HouseholdLastingRow) -> String? {
        guard row.header.isReadable, let read = try? HouseholdRecipeCoding.decoder().decode(Named.self, from: row.body) else { return nil }
        let name = HouseholdGroceryBody.line(read.recipe.name, SharedRecipeLimits.maxNameCharacters)
        return name.isEmpty ? nil : name
    }

    /// All that is read of a recipe here.
    private struct Named: Decodable {
        /// The recipe, and of it only what it is called.
        struct Recipe: Decodable { let name: String }
        let recipe: Recipe
    }
}

extension HouseholdReplica {
    /// A live grocery row of Everyone's that this build reads and may change; `nil` for anything else.
    nonisolated func grocery(_ item: HouseholdItemID) -> (body: HouseholdGroceryBody, digest: Data)? {
        guard let row = rows[namer.name(kind: HouseholdRowKind(.grocery), author: nil, item: item)], row.header.state == .live,
              row.header.isReadable, !HouseholdReplica.isFromANewerFernlet(row), let body = HouseholdGroceryBody(decoding: row.body) else { return nil }
        return (body, row.digest)
    }

    /// Writes a grocery row of Everyone's. A dinner is named only as ``HouseholdGroceryRecipes/named(_:held:)`` says. Returns the
    /// dinner the row doesn't say, for this device's notes. A body that says what the row says is not written again.
    mutating func putGrocery(_ item: HouseholdItemID, body: HouseholdGroceryBody, recipes: HouseholdGroceryRecipes,
                             now: Date) throws(HouseholdEditError) -> HouseholdGroceryFor? {
        let held = grocery(item)
        var body = body, unsaid: HouseholdGroceryFor?
        if let dinner = body.dinner {
            body.dinner = recipes.named(dinner, held: held?.body.dinner)
            if body.dinner == nil, !recipes.isSomebodyElsesAndGone(dinner) { unsaid = dinner }
        }
        if held?.body == body { return unsaid }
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
