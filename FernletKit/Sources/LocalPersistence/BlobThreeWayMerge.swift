// BlobThreeWayMerge.swift
// LocalPersistence
//
// Two devices on one Apple Account share the aggregate record (`LocalFernletDatabase`), and a save used
// to replace every slice of it with what this device's app held, so a save made before the app had
// reloaded wrote over what the other device had just done (two-device losses, 2026-12-03). The three-way
// merge compares three copies instead: what the app was handed (`base`), what it holds now (`mine`) and
// what is stored now (`theirs`). Only what the person changed here is laid over what is stored.
//
// It works on the copies' JSON, so a slice added later is merged without a line here, and the rules are
// the same for every slice:
//
// - a value changed on one side only takes that side's value;
// - an object (settings, a profile) is merged key by key;
// - a list whose elements have an id is merged element by element: added here and added there both stay,
//   removed on either side is removed, and an element changed on both sides takes the later one whole by
//   its `updatedAt`, else this device's;
// - a list of plain values is merged as a set, in order;
// - anything else changed on both sides takes this device's value.

import Foundation
import FernletFoundation

extension LocalFernletDatabase {
    /// Takes the five book slices (recipes, foods, goals, friends, settings) from `other`. When they have
    /// rows of their own, the record's copy of them is only for older builds, and is the app's.
    public mutating func copyBookSlices(from other: LocalFernletDatabase) {
        recipes = other.recipes
        foodItems = other.foodItems
        goals = other.goals
        trustedProximityPeers = other.trustedProximityPeers
        settings = other.settings
    }
}

/// The three-way merge of the aggregate record's slices (see the file comment for the rules).
///
/// Pure value arithmetic over the JSON the record is stored as. `nonisolated`; the caller decides when
/// a merge is needed (only when the stored record is not the one the app's copy was made from).
public nonisolated enum BlobThreeWayMerge {
    /// The slices the app holds and saves, by their persisted keys. Every other key of the record
    /// (`days`, the row-derived tables, the migration flags) is the store's own and is taken from
    /// `theirs`. Frozen tokens: they are the record's keys.
    static let sliceKeys = [
        "settings", "recentMeals", "previousJournals", "goals", "workshop", "foodItems", "recipes",
        "dailyScores", "retryQueue", "connectionSessionLogs", "trustedProximityPeers", "trainerAuditEvents"
    ]

    /// What an element of a slice's list is known by, when it is not `"id"`: two devices mint a day's
    /// score under ids of their own, and the day is what makes them the same score.
    private static let identityKeys = ["dailyScores": "dateKey"]

    /// Slices whose elements are merged field by field when both sides changed one: a friend seen here
    /// and blocked there keeps the block.
    private static let fieldwiseSlices: Set<String> = ["trustedProximityPeers"]

    /// Newest-first slices with a length of their own (R3), so a merge of two full lists cannot grow.
    private static let caps = ["recentMeals": 50]

    /// A copy that did not encode to a JSON object, which a struct never does; thrown rather than
    /// answered with one of the copies, which would drop the other.
    enum Failure: Error {
        case notAnObject
    }

    /// `theirs` with what changed between `base` and `mine` laid over it. Throws when a copy will not
    /// encode or the result will not decode; nothing has been written then.
    public static func merged(
        base: LocalFernletDatabase, mine: LocalFernletDatabase, theirs: LocalFernletDatabase
    ) throws -> LocalFernletDatabase {
        let baseObject = try object(base), mineObject = try object(mine)
        var result = try object(theirs)
        // R2: bounded by the slice list.
        for key in sliceKeys {
            let slice = Slice(
                identity: identityKeys[key] ?? "id", fieldwise: fieldwiseSlices.contains(key), cap: caps[key]
            )
            result[key] = merge(baseObject[key], mineObject[key], result[key], slice)
        }
        let data = try JSONSerialization.data(withJSONObject: result)
        var database = try RowPayloadCoders.makeDecoder().decode(LocalFernletDatabase.self, from: data)
        // The decode gave the whole-second copy of a date the store may hold more finely; keep the
        // store's own for what was not merged.
        database.updatedAt = theirs.updatedAt
        database.days = theirs.days
        database.memories = theirs.memories
        return database
    }

    /// Two records left by two first launches as one: `newer`, with whatever only `older` holds laid in.
    ///
    /// A merge whose base is the empty record: a value `newer` still has at its default takes `older`'s,
    /// and both records' lists are joined. Days, memories and the migration flag are joined too, so a
    /// record whose days have not moved to rows yet loses none.
    public static func joined(newer: LocalFernletDatabase, older: LocalFernletDatabase) throws -> LocalFernletDatabase {
        var joined = try merged(base: LocalFernletDatabase(), mine: newer, theirs: older)
        joined.days = older.days.merging(newer.days) { _, new in new }
        joined.daysMigratedToRows = newer.daysMigratedToRows && older.daysMigratedToRows
        joined.dayContentSummary = newer.dayContentSummary
        joined.updatedAt = newer.updatedAt
        // Rows are the truth only when both records said so: an older build's record still has items to adopt.
        joined.bookItemsInRows = min(newer.bookItemsInRows, older.bookItemsInRows)
        let known = Set(newer.memories.map(\.id))
        joined.memories = newer.memories + older.memories.filter { !known.contains($0.id) }
        joined.clearDerivedTables()
        // The workshop's built-in notes are minted with ids of their own on each device: one set, not two.
        joined.workshop.handoffEntries = newer.workshop.handoffEntries
        joined.workshop.claudeNotesEntries = newer.workshop.claudeNotesEntries
        return joined
    }

    /// How one slice's elements are told apart and merged.
    struct Slice {
        var identity = "id"
        var fieldwise = false
        var cap: Int?
    }

    private static func object(_ database: LocalFernletDatabase) throws -> [String: Any] {
        let data = try RowPayloadCoders.makeEncoder().encode(database)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure.notAnObject
        }
        return object
    }

    /// The merge of one value; nil is "absent" (an optional that is not set).
    static func merge(_ base: Any?, _ mine: Any?, _ theirs: Any?, _ slice: Slice) -> Any? {
        if same(mine, base) { return theirs }
        if same(theirs, base) || same(mine, theirs) { return mine }
        if let mine = mine as? [String: Any], let theirs = theirs as? [String: Any], mine["id"] == nil {
            return mergedObject(base as? [String: Any] ?? [:], mine, theirs, slice)
        }
        if let mine = mine as? [Any], let theirs = theirs as? [Any] {
            return mergedList(base as? [Any] ?? [], mine, theirs, slice)
        }
        return mine
    }

    private static func mergedObject(
        _ base: [String: Any], _ mine: [String: Any], _ theirs: [String: Any], _ slice: Slice
    ) -> [String: Any] {
        var out: [String: Any] = [:]
        // R2: bounded by the keys of the two objects.
        for key in Set(mine.keys).union(theirs.keys) {
            let nested = Slice(identity: "id", fieldwise: slice.fieldwise, cap: nil)
            if let value = merge(base[key], mine[key], theirs[key], nested) { out[key] = value }
        }
        return out
    }

    private static func mergedList(_ base: [Any], _ mine: [Any], _ theirs: [Any], _ slice: Slice) -> [Any] {
        var merged: [Any]
        if let ids = identified(base, mine, theirs, by: slice.identity) {
            merged = mergedElements(ids, slice)
        } else if (base + mine + theirs).allSatisfy({ $0 is String || $0 is NSNumber }) {
            merged = mergedScalars(base, mine, theirs)
        } else {
            return mine
        }
        if let cap = slice.cap, merged.count > cap { merged = Array(merged.prefix(cap)) }
        return merged
    }

    /// One list's elements by id, with the order the ids came in.
    struct Identified {
        var order: [String]
        var byID: [String: [String: Any]]
    }

    /// The three lists by id, or nil when an element has none or a list holds an id twice.
    private static func identified(
        _ base: [Any], _ mine: [Any], _ theirs: [Any], by identity: String
    ) -> (base: Identified, mine: Identified, theirs: Identified)? {
        func index(_ list: [Any]) -> Identified? {
            var out = Identified(order: [], byID: [:])
            for element in list {
                guard let object = element as? [String: Any], let id = object[identity] as? String,
                      out.byID[id] == nil else { return nil }
                out.order.append(id)
                out.byID[id] = object
            }
            return out
        }
        guard let base = index(base), let mine = index(mine), let theirs = index(theirs) else { return nil }
        return (base, mine, theirs)
    }

    private static func mergedElements(
        _ lists: (base: Identified, mine: Identified, theirs: Identified), _ slice: Slice
    ) -> [Any] {
        var kept: [String: Any] = [:]
        // R2: bounded by the elements of the two lists.
        for id in Set(lists.mine.order).union(lists.theirs.order) {
            kept[id] = mergedElement(lists.base.byID[id], lists.mine.byID[id], lists.theirs.byID[id], slice)
        }
        // This device's order, with each element only the other device added put after the one it
        // follows there (a recipe added at the top stays at the top).
        var order = lists.mine.order
        var previous: String?
        for id in lists.theirs.order {
            if lists.mine.byID[id] == nil {
                let at = previous.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                order.insert(id, at: at)
            }
            previous = id
        }
        return order.compactMap { kept[$0] }
    }

    /// One element of a list with ids: nil when either side removed it.
    private static func mergedElement(
        _ base: [String: Any]?, _ mine: [String: Any]?, _ theirs: [String: Any]?, _ slice: Slice
    ) -> Any? {
        guard let mine else { return base == nil ? theirs : nil }
        guard let theirs else { return base == nil ? mine : nil }
        if same(mine, base) { return theirs }
        if same(theirs, base) || same(mine, theirs) { return mine }
        if slice.fieldwise { return mergedObject(base ?? [:], mine, theirs, slice) }
        // Both changed it: the later one, whole. ISO-8601 dates of one format order as text.
        if let here = mine["updatedAt"] as? String, let there = theirs["updatedAt"] as? String, there > here {
            return theirs
        }
        return mine
    }

    /// A list of plain values: what is there, with what this device added and without what it removed.
    private static func mergedScalars(_ base: [Any], _ mine: [Any], _ theirs: [Any]) -> [Any] {
        func set(_ list: [Any]) -> Set<NSObject> { Set(list.compactMap { $0 as? NSObject }) }
        let before = set(base), here = set(mine), there = set(theirs)
        var seen = Set<NSObject>()
        var out: [Any] = []
        for value in theirs + mine {
            guard let key = value as? NSObject, !seen.contains(key) else { continue }
            if before.contains(key), !here.contains(key) { continue }
            if before.contains(key), !there.contains(key) { continue }
            seen.insert(key)
            out.append(value)
        }
        return out
    }

    private static func same(_ first: Any?, _ second: Any?) -> Bool {
        switch (first as? NSObject, second as? NSObject) {
        case (nil, nil): true
        case (let first?, let second?): first.isEqual(second)
        default: false
        }
    }
}
