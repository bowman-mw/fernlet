// DayRowMerge.swift
// CloudKitSync
//
// The per-device day merge (G9-1, Docs/G9-Data-Integrity-Recovery-Plan-2026-11-15.md Part 1): each
// device writes ITS OWN `DayRecord` row for a day, so two devices never write the same CloudKit
// record and CloudKit's whole-record last-writer-wins can no longer drop what the other device
// logged. Every element of a day — each meal, workout, planned workout, journal stub, planned meal,
// planned recipe, hygiene tick, care task, plus sleep and water — carries a stamp (when, by which
// device, and whether it was removed). Reading a day takes, per element, the newest stamp across all
// the day's rows: a later deletion beats an earlier entry, a later edit beats an earlier value. Water
// is the one exception: every device's bottles are added up (`DayWater`), because two taps on two
// devices are two bottles and neither is an older version of the other.
//
// A device saves whole days it has held in memory for hours, so most of what it saves the person did
// not touch. What each copy was handed out with travels with it (`FernletDay.loadedSync`), and an
// element it still holds unchanged never outranks what another device did to it since (two-device
// losses, 2026-12-03).
//
// Pure value arithmetic over `FernletDay`; the Core Data side lives in `DayRecordRepository`.

import Foundation
import FernletDomainModel

/// One element's sync stamp: when it was last written, by which device, and whether that write
/// removed it (a tombstone).
///
/// Ordered by `(at, by)`, so every device picks the same winner. `at` is seconds since 1970 at full
/// precision (the row coders' dates are whole seconds, too coarse for two edits in one second).
/// A tombstone holds no content of the element it removed — only its key, inside the day row.
nonisolated struct DayElementStamp: Codable, Equatable, Sendable {
    /// Seconds since 1970, full precision.
    var at: Double
    /// The writing device's ``DayRecordRepository`` device key; `""` for a pre-G9 (legacy) row.
    var by: String
    /// True when this write removed the element.
    var removed: Bool

    /// Persisted keys, short because every element of every day row carries one stamp.
    enum CodingKeys: String, CodingKey {
        case at = "t"
        case by = "d"
        case removed = "x"
    }

    init(at: Double, by: String, removed: Bool = false) {
        self.at = at
        self.by = by
        self.removed = removed
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        at = try container.decode(Double.self, forKey: .at)
        by = try container.decode(String.self, forKey: .by)
        removed = try container.decodeIfPresent(Bool.self, forKey: .removed) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(at, forKey: .at)
        try container.encode(by, forKey: .by)
        if removed { try container.encode(true, forKey: .removed) }
    }

    /// True when `self` beats `other`: a later `at`, or the same `at` and a greater device key.
    func beats(_ other: DayElementStamp) -> Bool {
        (at, by) > (other.at, other.by)
    }
}

/// A `DayRecord` row's payload: the day itself (encoded flat, so an older build still decodes it as
/// a plain `FernletDay`) plus the row format, the element stamps and this device's bottles under extra
/// keys an older build ignores.
///
/// Format 0 is a pre-G9 row (no stamps); format 1 is this file's shape. A build that reads a row with
/// a format newer than ``currentFormat`` leaves that row alone: it reads only its day, as a legacy
/// row, and never rewrites it (owner call S5 = C). ``water`` (2026-12-03) is an additive key inside
/// format 1: an older build drops it and reads the row's plain total.
nonisolated struct DayRowPayload: Codable {
    /// The format this build writes.
    static let currentFormat = 1

    /// The day as this row's device last wrote it.
    var day: FernletDay
    /// The row format; 0 when absent.
    var format: Int
    /// Every element's stamp, live and removed, keyed by ``DayElementKeys`` key.
    var stamps: [String: DayElementStamp]
    /// The bottles this row's device counted itself, once it has changed the day's water; nil before
    /// that and in an older build's row, whose `bottleCount` is then a whole total.
    var water: DayWaterCount?

    /// The keys added beside the day's own keys. FROZEN, and distinct from every `FernletDay` key.
    enum ExtraKeys: String, CodingKey {
        case format = "syncFormat"
        case stamps = "syncStamps"
        case water = "syncWater"
    }

    init(day: FernletDay, format: Int = DayRowPayload.currentFormat, stamps: [String: DayElementStamp],
         water: DayWaterCount? = nil) {
        self.day = day
        self.format = format
        self.stamps = stamps
        self.water = water
    }

    init(from decoder: Decoder) throws {
        day = try FernletDay(from: decoder)
        let container = try decoder.container(keyedBy: ExtraKeys.self)
        format = try container.decodeIfPresent(Int.self, forKey: .format) ?? 0
        stamps = try container.decodeIfPresent([String: DayElementStamp].self, forKey: .stamps) ?? [:]
        water = try container.decodeIfPresent(DayWaterCount.self, forKey: .water)
    }

    func encode(to encoder: Encoder) throws {
        try day.encode(to: encoder)
        var container = encoder.container(keyedBy: ExtraKeys.self)
        try container.encode(format, forKey: .format)
        try container.encode(stamps, forKey: .stamps)
        try container.encodeIfPresent(water, forKey: .water)
    }
}

/// The element keys of a day: one string per entry, set member and scalar the merge stamps.
///
/// Keys are FROZEN tokens (they persist inside synced rows): a prefix, a colon, and the element's
/// own id or token. Never localize or rename one.
nonisolated enum DayElementKeys {
    static let meal = "meal:"
    static let workout = "workout:"
    static let plannedWorkout = "plannedWorkout:"
    static let journal = "journal:"
    static let plannedMeal = "plannedMeal:"
    static let plannedRecipe = "plannedRecipe:"
    static let hygiene = "hygiene:"
    static let hygieneToken = "hygieneToken:"
    static let task = "task:"
    static let sleep = "sleep"
    static let water = "water"

    /// Every element key `day` holds.
    static func keys(of day: FernletDay) -> Set<String> {
        var keys = Set<String>()
        keys.formUnion(day.meals.map { meal + "\($0.id)" })
        keys.formUnion(day.workouts.map { workout + "\($0.id)" })
        keys.formUnion(day.plannedWorkouts.map { plannedWorkout + "\($0.id)" })
        keys.formUnion(day.journals.map { journal + "\($0.id)" })
        keys.formUnion((day.plannedMeals ?? []).map { plannedMeal + $0.recipeID.uuidString })
        keys.formUnion(day.plannedRecipeIDs.map { plannedRecipe + $0.uuidString })
        keys.formUnion(day.hygiene.map { hygiene + $0.rawValue })
        keys.formUnion(day.unknownHygieneTokens.map { hygieneToken + $0 })
        keys.formUnion(day.completedPersonalCareTaskIDs.map { task + $0 })
        if day.sleep != nil { keys.insert(sleep) }
        if day.bottleCount > 0 { keys.insert(water) }
        return keys
    }

    /// Every element of `day` but its water (which is counted, not versioned: `DayWater`), keyed, with
    /// the bytes that tell one version of it from another (its sorted-key JSON; empty for a set member,
    /// whose presence is its whole value).
    static func values(of day: FernletDay, encoder: JSONEncoder) throws -> [String: Data] {
        var out: [String: Data] = [:]
        try encode(day.meals, prefix: meal, into: &out, encoder)
        try encode(day.workouts, prefix: workout, into: &out, encoder)
        try encode(day.plannedWorkouts, prefix: plannedWorkout, into: &out, encoder)
        try encode(day.journals, prefix: journal, into: &out, encoder)
        for entry in day.plannedMeals ?? [] { out[plannedMeal + entry.recipeID.uuidString] = try encoder.encode(entry) }
        for id in day.plannedRecipeIDs { out[plannedRecipe + id.uuidString] = Data() }
        for item in day.hygiene { out[hygiene + item.rawValue] = Data() }
        for token in day.unknownHygieneTokens { out[hygieneToken + token] = Data() }
        for id in day.completedPersonalCareTaskIDs { out[task + id] = Data() }
        if let log = day.sleep { out[sleep] = try encoder.encode(log) }
        return out
    }

    private static func encode<Entry: Identifiable & Encodable>(
        _ entries: [Entry], prefix: String, into out: inout [String: Data], _ encoder: JSONEncoder
    ) throws {
        for entry in entries { out[prefix + "\(entry.id)"] = try encoder.encode(entry) }
    }

    /// The encoder ``values(of:encoder:)`` compares with: sorted keys, so equal values give equal bytes,
    /// and the row coders' whole-second dates, so an entry compares equal to itself read back from a row
    /// (with finer dates, what this device logged a moment ago looked changed at its every save, and
    /// each save outranked the other device's Undo of it).
    static func makeFingerprintEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return encoder
    }
}

/// One decoded `DayRecord` row as the merge sees it: its day, its effective stamps, and its order key.
nonisolated struct DayRowView {
    /// The row's day.
    var day: FernletDay
    /// The row's stamps. A legacy or newer-format row gets one live stamp per element, at the row's
    /// `updatedAt` by device `""` (see ``legacy(day:updatedAt:)``).
    var stamps: [String: DayElementStamp]
    /// The row's `updatedAt`, newest-first ordering only.
    var updatedAt: Date
    /// A per-row tiebreak that orders equal `updatedAt`s the same way on every read.
    var tiebreak: String
    /// The bottles the row's device counted itself; nil when its `bottleCount` is a whole total.
    var water: DayWaterCount?

    /// A view of a row whose own stamps this build will not use: every element it holds is live,
    /// stamped at `updatedAt` by the legacy device `""`.
    static func legacy(day: FernletDay, updatedAt: Date, tiebreak: String) -> DayRowView {
        let stamp = DayElementStamp(at: updatedAt.timeIntervalSince1970, by: "")
        let stamps = Dictionary(uniqueKeysWithValues: DayElementKeys.keys(of: day).map { ($0, stamp) })
        return DayRowView(day: day, stamps: stamps, updatedAt: updatedAt, tiebreak: tiebreak)
    }

    /// A view of a current-format row, filling in a legacy stamp for any element it holds unstamped.
    static func stamped(payload: DayRowPayload, updatedAt: Date, tiebreak: String) -> DayRowView {
        var view = legacy(day: payload.day, updatedAt: updatedAt, tiebreak: tiebreak)
        view.stamps.merge(payload.stamps) { _, own in own }
        view.water = payload.water
        return view
    }
}

/// The merge of one day's rows: the day every device converges on, and the winning stamp per element.
nonisolated struct DayMerge {
    /// The merged day (removed elements absent). Its ``FernletDay/loadedSync`` is set.
    var day: FernletDay
    /// The winning stamp per element key, removed ones included.
    var winners: [String: DayElementStamp]
    /// The day's water, every device's bottles added up.
    var water: DayWaterMerge

    /// True when no element is live (every one removed): the day reads as absent.
    var isEmpty: Bool { !day.hasLoggedContent }
}

/// The per-element merge and the own-row write rule (G9-1). `nonisolated`: pure value arithmetic.
nonisolated enum DayRowMerge {
    /// The merge of `rows` for `date`, or nil for no rows.
    static func merge(date: String, rows: [DayRowView]) -> DayMerge? {
        guard !rows.isEmpty else { return nil }
        let ordered = rows.sorted { ($0.updatedAt, $1.tiebreak) > ($1.updatedAt, $0.tiebreak) }
        var winners: [String: DayElementStamp] = [:]
        // R2: bounded by the rows for one day × the elements each holds.
        for row in ordered {
            for (key, stamp) in row.stamps where winners[key].map({ stamp.beats($0) }) ?? true {
                winners[key] = stamp
            }
        }
        let water = DayWater.merge(rows)
        var day = assemble(date: date, rows: ordered, winners: winners)
        day.bottleCount = water.total
        day.loadedSync = handedOut(day, winners: winners, water: water)
        return DayMerge(day: day, winners: winners, water: water)
    }

    /// What the store remembers of a merged day it hands out: the winning stamp of every element in it
    /// and of every one taken out of it, and its water.
    private static func handedOut(_ day: FernletDay, winners: [String: DayElementStamp],
                                  water: DayWaterMerge) -> LoadedDaySync {
        let held = DayElementKeys.keys(of: day)
        var elements: [String: LoadedSyncElement] = [:]
        var removed: [String: LoadedSyncElement] = [:]
        // One copy of each device key, not one per element: the whole history is held this way (R3).
        var devices = Set<String>()
        // R2: bounded by the elements of one day.
        for (key, winner) in winners where key != DayElementKeys.water && (winner.removed || held.contains(key)) {
            let handed = LoadedSyncElement(at: winner.at, by: devices.insert(winner.by).memberAfterInsert)
            if winner.removed { removed[key] = handed } else { elements[key] = handed }
        }
        let newest = water.newest.map { LoadedSyncElement(at: $0.at, by: $0.by) } ?? LoadedSyncElement(at: 0, by: "")
        return LoadedDaySync(day: day, elements: elements, removed: removed,
                             water: LoadedWaterTotal(total: water.total, newest: newest))
    }

    /// The day built from each element's winning row, in newest-row-first order (its water is set by
    /// ``merge(date:rows:)``).
    private static func assemble(date: String, rows: [DayRowView], winners: [String: DayElementStamp]) -> FernletDay {
        func live(_ key: String, in row: DayRowView) -> Bool {
            guard let winner = winners[key], !winner.removed else { return false }
            return row.stamps[key] == winner
        }
        var day = FernletDay(date: date)
        day.meals = pick(rows, \.meals, prefix: DayElementKeys.meal, live)
        day.workouts = pick(rows, \.workouts, prefix: DayElementKeys.workout, live)
        day.plannedWorkouts = pick(rows, \.plannedWorkouts, prefix: DayElementKeys.plannedWorkout, live)
        day.journals = pick(rows, \.journals, prefix: DayElementKeys.journal, live)
        let anyPlan = rows.contains { $0.day.plannedMeals != nil }
        let plan = pickBy(rows, { $0.plannedMeals ?? [] }, key: { DayElementKeys.plannedMeal + $0.recipeID.uuidString }, live)
        day.plannedMeals = anyPlan ? plan : nil
        day.plannedRecipeIDs = pickBy(rows, \.plannedRecipeIDs, key: { DayElementKeys.plannedRecipe + $0.uuidString }, live)
        day.hygiene = Set(pickBy(rows, { Array($0.hygiene) }, key: { DayElementKeys.hygiene + $0.rawValue }, live))
        day.unknownHygieneTokens = pickBy(rows, \.unknownHygieneTokens, key: { DayElementKeys.hygieneToken + $0 }, live)
        day.completedPersonalCareTaskIDs = Set(pickBy(rows, { Array($0.completedPersonalCareTaskIDs) },
                                                      key: { DayElementKeys.task + $0 }, live))
        day.sleep = rows.first { $0.day.sleep != nil && live(DayElementKeys.sleep, in: $0) }?.day.sleep
        // Never synced (the storage strip nils it before any row write); the newest row's, as before.
        day.healthContext = rows.first { $0.day.healthContext != nil }?.day.healthContext
        return day
    }

    /// This device's new row for a day it writes: `incoming` (what the person's copy of the day now
    /// holds) with a stamp per element, plus tombstones for what they removed.
    ///
    /// - An element unchanged from this device's own row keeps that row's stamp, and one unchanged
    ///   from the merged winner keeps the winner's stamp — so re-saving a stale copy never outranks
    ///   another device's later edit or deletion of it.
    /// - An element unchanged from what this copy was handed (`incoming.loadedSync`), which this device
    ///   has not written since, is not something the person did here: the row takes what is true now,
    ///   the winner's version with the winner's stamp, or nothing when it was removed.
    /// - A changed or new element gets a fresh stamp from `deviceKey`, later than every stamp known
    ///   for that key (a clock that went backwards still cannot lose an edit).
    /// - A key this copy was handed or that this device's own row held live, and that `incoming` no
    ///   longer holds, is a deletion: a fresh tombstone, once (an entry another device puts back after
    ///   it is not deleted again by this copy's next save). A key the copy never held is left to the
    ///   rows that hold it.
    /// - This device's earlier tombstones are carried forward unless `incoming` re-adds the key.
    /// - Water is counted, not stamped: see `DayWater`.
    ///
    /// The row's `day` can therefore differ from `incoming`, and never holds a version older than the
    /// newest one this device knows of, unless it is the one this device wrote itself.
    static func ownRow(
        incoming: FernletDay, own: DayRowView?, merged: DayMerge?, deviceKey: String, now: Double
    ) throws -> DayRowPayload {
        var writer = try OwnDayRowWriter(incoming: incoming, own: own, merged: merged, deviceKey: deviceKey, now: now)
        try writer.stampElements()
        writer.stampRemovals()
        writer.carryTombstones()
        writer.countWater()
        return writer.payload
    }

    /// Takes the element `key` of `day` from `source` instead, or out of `day` when `source` (or nil)
    /// does not hold it. Every list keeps its order. Not for water, which is a count.
    static func replaceElement(_ key: String, in day: inout FernletDay, from source: FernletDay?) {
        replace(key, in: &day.meals, from: source?.meals) { DayElementKeys.meal + "\($0.id)" }
        replace(key, in: &day.workouts, from: source?.workouts) { DayElementKeys.workout + "\($0.id)" }
        replace(key, in: &day.plannedWorkouts, from: source?.plannedWorkouts) { DayElementKeys.plannedWorkout + "\($0.id)" }
        replace(key, in: &day.journals, from: source?.journals) { DayElementKeys.journal + "\($0.id)" }
        if var plan = day.plannedMeals {
            replace(key, in: &plan, from: source?.plannedMeals) { DayElementKeys.plannedMeal + $0.recipeID.uuidString }
            day.plannedMeals = plan
        }
        replace(key, in: &day.plannedRecipeIDs, from: source?.plannedRecipeIDs) { DayElementKeys.plannedRecipe + $0.uuidString }
        replace(key, in: &day.unknownHygieneTokens, from: source?.unknownHygieneTokens) { DayElementKeys.hygieneToken + $0 }
        // A set member's presence is its whole value: it can only be taken out.
        day.hygiene = day.hygiene.filter {
            DayElementKeys.hygiene + $0.rawValue != key || source?.hygiene.contains($0) == true
        }
        day.completedPersonalCareTaskIDs = day.completedPersonalCareTaskIDs.filter {
            DayElementKeys.task + $0 != key || source?.completedPersonalCareTaskIDs.contains($0) == true
        }
        if key == DayElementKeys.sleep { day.sleep = source?.sleep }
    }

    private static func replace<Element>(
        _ key: String, in elements: inout [Element], from source: [Element]?, named name: (Element) -> String
    ) {
        guard elements.contains(where: { name($0) == key }) else { return }
        guard let replacement = source?.first(where: { name($0) == key }) else {
            elements.removeAll { name($0) == key }
            return
        }
        elements = elements.map { name($0) == key ? replacement : $0 }
    }

    private static func pick<Entry: Identifiable>(
        _ rows: [DayRowView], _ list: KeyPath<FernletDay, [Entry]>, prefix: String,
        _ live: (String, DayRowView) -> Bool
    ) -> [Entry] {
        pickBy(rows, { $0[keyPath: list] }, key: { prefix + "\($0.id)" }, live)
    }

    private static func pickBy<Element>(
        _ rows: [DayRowView], _ list: (FernletDay) -> [Element], key: (Element) -> String,
        _ live: (String, DayRowView) -> Bool
    ) -> [Element] {
        var seen = Set<String>()
        var out: [Element] = []
        // R2: bounded by the rows for one day × the elements each holds.
        for row in rows {
            for element in list(row.day) {
                let elementKey = key(element)
                guard !seen.contains(elementKey), live(elementKey, row) else { continue }
                seen.insert(elementKey)
                out.append(element)
            }
        }
        return out
    }
}

/// The work of `DayRowMerge/ownRow(incoming:own:merged:deviceKey:now:)`: one device's row for one day,
/// built up a rule at a time. A value, thrown away with the write.
private nonisolated struct OwnDayRowWriter {
    private let incoming: FernletDay
    private let own: DayRowView?
    private let merged: DayMerge?
    private let deviceKey: String
    private let now: Double
    private let encoder = DayElementKeys.makeFingerprintEncoder()
    /// The bytes of every element (but water) of the copy being saved, of this device's row and of the merge.
    private let incomingValues: [String: Data]
    private let ownValues: [String: Data]
    private let mergedValues: [String: Data]
    private var day: FernletDay
    private var stamps: [String: DayElementStamp] = [:]
    private var water: DayWaterCount?

    init(incoming: FernletDay, own: DayRowView?, merged: DayMerge?, deviceKey: String, now: Double) throws {
        self.incoming = incoming
        self.own = own
        self.merged = merged
        self.deviceKey = deviceKey
        self.now = now
        let encoder = self.encoder
        incomingValues = try DayElementKeys.values(of: incoming, encoder: encoder)
        ownValues = try own.map { try DayElementKeys.values(of: $0.day, encoder: encoder) } ?? [:]
        mergedValues = try merged.map { try DayElementKeys.values(of: $0.day, encoder: encoder) } ?? [:]
        day = incoming
        day.loadedSync = nil
    }

    /// The finished row.
    var payload: DayRowPayload { DayRowPayload(day: day, stamps: stamps, water: water) }

    /// Stamps every element the copy holds, and takes the newer version of one the person did not touch.
    mutating func stampElements() throws {
        var undecided: [String: Data] = [:]
        // R2: bounded by the elements of one day.
        for (key, value) in incomingValues {
            if let mine = own?.stamps[key], !mine.removed, ownValues[key] == value, !isFromBeforeRemoval(key, mine) {
                stamps[key] = mine
            } else if let winner = merged?.winners[key], !winner.removed, mergedValues[key] == value {
                stamps[key] = winner
            } else {
                undecided[key] = value
            }
        }
        guard !undecided.isEmpty else { return }
        let handedOut = incoming.loadedSync
        let handedOutValues = try handedOut.map { try DayElementKeys.values(of: $0.day, encoder: encoder) } ?? [:]
        // R2: bounded by the elements of one day.
        for (key, value) in undecided {
            if let handed = handedOut?.elements[key], handedOutValues[key] == value, !wroteSince(key, handed) {
                keepWhatIsTrue(key, handed)
            } else {
                stamps[key] = fresh(key, removed: false)
            }
        }
    }

    /// An element nobody touched on this device since it was handed out: the row takes the merged
    /// winner, or drops it when the winner is a removal. When no row holds a winner at least as new as
    /// what was handed out (the rows are gone, or one does not decode any more), this copy may be the
    /// last one left, so it stays, with the stamp it was handed out with.
    private mutating func keepWhatIsTrue(_ key: String, _ handed: LoadedSyncElement) {
        let handedStamp = DayElementStamp(at: handed.at, by: handed.by)
        guard let winner = merged?.winners[key], !handedStamp.beats(winner),
              winner.removed || mergedValues[key] != nil else {
            stamps[key] = handedStamp
            return
        }
        DayRowMerge.replaceElement(key, in: &day, from: winner.removed ? nil : merged?.day)
        if !winner.removed { stamps[key] = winner }
    }

    /// A tombstone for everything the person took out of this copy.
    mutating func stampRemovals() {
        let handedOut = incoming.loadedSync?.elements ?? [:]
        let ownLive = (own?.stamps ?? [:]).filter { !$0.value.removed && ownValues[$0.key] != nil }.keys
        // R2: bounded by the elements of one day.
        for key in Set(handedOut.keys).union(ownLive).subtracting(incomingValues.keys) {
            // Already recorded by an earlier save of this copy; whatever is live now came after it.
            if let handed = handedOut[key], own?.stamps[key]?.removed == true, wroteSince(key, handed) { continue }
            // This device's row still lists it, but this copy was handed out after it had been removed:
            // it is not the person's removal, and whatever is live now this copy never held.
            if let mine = own?.stamps[key], !mine.removed, isFromBeforeRemoval(key, mine) { continue }
            // A key this copy was handed gets its tombstone even when another device has removed it too:
            // that is how putting it back here is told from a copy nobody touched.
            guard mergedValues[key] != nil || handedOut[key] != nil else { continue }
            stamps[key] = fresh(key, removed: true)
        }
    }

    /// This device's earlier tombstones stay for good, unless this write put the element back.
    mutating func carryTombstones() {
        // R2: bounded by the elements of one day.
        for (key, stamp) in own?.stamps ?? [:] where stamp.removed && stamps[key] == nil && key != DayElementKeys.water {
            stamps[key] = stamp
        }
    }

    /// This device's bottles (`DayWater`). A row holds a water stamp and total only once its device has
    /// changed the day's water, or when it already held one.
    mutating func countWater() {
        let write = DayWater.write(incoming: incoming, own: own, known: merged?.water ?? .unknown, deviceKey: deviceKey) { removed in
            fresh(DayElementKeys.water, removed: removed)
        }
        day.bottleCount = write.count
        stamps[DayElementKeys.water] = write.stamp
        water = write.water
    }

    /// Whether this device wrote `key` after this copy was handed out. What its row holds then came from
    /// this copy, so a value that differs from it is the person's, even one that is back to what was
    /// handed out (an edit undone, a tick taken off and put back).
    private func wroteSince(_ key: String, _ handed: LoadedSyncElement) -> Bool {
        guard let mine = own?.stamps[key], mine.by == deviceKey else { return false }
        return mine.beats(DayElementStamp(at: handed.at, by: handed.by))
    }

    /// Whether `mine`, this device's row's word on `key`, is from before a removal this copy was handed
    /// out after. The copy never held it: if it does now, the person put it back, and if it does not,
    /// they did not take it out.
    private func isFromBeforeRemoval(_ key: String, _ mine: DayElementStamp) -> Bool {
        guard let gone = incoming.loadedSync?.removed[key] else { return false }
        return !mine.beats(DayElementStamp(at: gone.at, by: gone.by))
    }

    /// A stamp for a change made now: later than every stamp known for `key`, so a clock that went
    /// backwards still cannot lose it.
    private func fresh(_ key: String, removed: Bool) -> DayElementStamp {
        let handedOut = incoming.loadedSync
        let handed = key == DayElementKeys.water
            ? handedOut?.water.newest : handedOut?.elements[key] ?? handedOut?.removed[key]
        let known = [own?.stamps[key]?.at, merged?.winners[key]?.at, handed?.at].compactMap { $0 }.max() ?? 0
        return DayElementStamp(at: max(now, known + 0.001), by: deviceKey, removed: removed)
    }
}

/// The bottles one device counted itself on one day: what it added to a whole total it knew of, and when.
///
/// Inside a row's payload under `syncWater`, beside a plain `bottleCount` and water stamp that older
/// builds read. Its keys are FROZEN.
nonisolated struct DayWaterCount: Codable, Equatable, Sendable {
    /// Most marks a row keeps (R3). Past it the two oldest become one.
    static let maxMarks = 24

    /// The bottles this device added (fewer than none when it took away some another device added).
    var adds: Int
    /// The whole total they were added to.
    var base: DayWaterBase
    /// The number this device's copy of the day showed when it wrote this. Its next save moves the count
    /// by the difference from it, so a copy nobody touched never changes anything.
    var seen: Int
    /// How ``adds`` came to be, oldest first. A whole total that turns up later, from an older build,
    /// can have in it only what was added before it.
    var marks: [DayWaterMark]

    /// Persisted keys. FROZEN.
    enum CodingKeys: String, CodingKey {
        case adds = "a"
        case baseAt = "t"
        case baseBy = "d"
        case baseCount = "c"
        case seen = "s"
        case marks = "m"
    }

    init(adds: Int, base: DayWaterBase, seen: Int, marks: [DayWaterMark]) {
        self.adds = adds
        self.base = base
        self.seen = seen
        self.marks = marks
    }

    /// A count without marks is taken to have been added right after its base, so any newer whole total
    /// supersedes it.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        adds = DayWater.bounded(try container.decode(Int.self, forKey: .adds))
        base = DayWaterBase(at: try container.decode(Double.self, forKey: .baseAt),
                            by: try container.decode(String.self, forKey: .baseBy),
                            count: DayWater.bounded(try container.decode(Int.self, forKey: .baseCount)))
        seen = DayWater.bounded(try container.decodeIfPresent(Int.self, forKey: .seen) ?? max(0, base.count + adds))
        marks = try container.decodeIfPresent([DayWaterMark].self, forKey: .marks)
            ?? [DayWaterMark(at: base.at, adds: adds)]
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(adds, forKey: .adds)
        try container.encode(base.at, forKey: .baseAt)
        try container.encode(base.by, forKey: .baseBy)
        try container.encode(base.count, forKey: .baseCount)
        try container.encode(seen, forKey: .seen)
        try container.encode(marks, forKey: .marks)
    }

    /// The bottles to add to `other`: all of them when they were counted on that very total, and
    /// otherwise those added after it was written (it may already include the rest).
    func counted(on other: DayWaterBase) -> Int {
        adds - included(in: other)
    }

    /// The marks on top of `other`, with the bottles it may already include taken off.
    func marks(on other: DayWaterBase) -> [DayWaterMark] {
        guard !base.isSameWrite(as: other) else { return marks }
        let before = included(in: other)
        return marks.filter { $0.at > other.at }.map { DayWaterMark(at: $0.at, adds: $0.adds - before) }
    }

    /// How many of these bottles `other` may already include.
    private func included(in other: DayWaterBase) -> Int {
        guard !base.isSameWrite(as: other) else { return 0 }
        return marks.filter { $0.at <= other.at }.max { ($0.at, $0.adds) < ($1.at, $1.adds) }?.adds ?? 0
    }

    /// `marks` within ``maxMarks``: the two oldest become one, at the older's time with the newer's
    /// count, which can only leave bottles out, never add them twice.
    static func bounded(_ marks: [DayWaterMark]) -> [DayWaterMark] {
        guard marks.count > maxMarks, let first = marks.first else { return marks }
        let spare = marks.count - maxMarks
        return [DayWaterMark(at: first.at, adds: marks[spare].adds)] + marks[(spare + 1)...]
    }
}

/// One moment in a device's count: how many bottles it had added by then. Its keys are FROZEN.
nonisolated struct DayWaterMark: Codable, Equatable, Sendable {
    /// When, seconds since 1970: the stamp of that write.
    var at: Double
    /// The device's bottles once that was written.
    var adds: Int

    /// Persisted keys. FROZEN.
    enum CodingKeys: String, CodingKey {
        case at = "t"
        case adds = "a"
    }

    init(at: Double, adds: Int) {
        self.at = at
        self.adds = adds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        at = try container.decode(Double.self, forKey: .at)
        adds = DayWater.bounded(try container.decode(Int.self, forKey: .adds))
    }
}

/// A whole water total and the write it came from: what each device's own bottles are added to.
nonisolated struct DayWaterBase: Equatable, Sendable {
    /// The write's time, seconds since 1970; 0 for ``none``.
    var at: Double
    /// The device that wrote it; `""` for ``none`` and for a row from before devices had a key.
    var by: String
    /// The total.
    var count: Int

    /// A day nobody has written a whole total for.
    static let none = DayWaterBase(at: 0, by: "", count: 0)

    /// Whether this is the same write as `other`.
    func isSameWrite(as other: DayWaterBase) -> Bool { at == other.at && by == other.by }

    /// The order of the writes; two equal ones (two old rows with one date) go by the larger total, so
    /// every device picks the same one.
    static func isOlder(_ left: DayWaterBase, _ right: DayWaterBase) -> Bool {
        (left.at, left.by, left.count) < (right.at, right.by, right.count)
    }
}

/// One day's water over all its rows.
nonisolated struct DayWaterMerge: Equatable {
    /// The newest whole total any row knows of.
    var base: DayWaterBase
    /// ``base`` plus the bottles of every device counted on top of it; can be under zero when two
    /// devices each took away the same bottle.
    var sum: Int
    /// The day's total, as shown.
    var total: Int
    /// The newest water write of any row, nil when no row has one.
    var newest: DayElementStamp?

    /// The water of a day no row says anything about.
    static let unknown = DayWaterMerge(base: .none, sum: 0, total: 0, newest: nil)
}

/// What one device's row says about water: the plain total and stamp (none until this device has
/// changed the day's water) and its own bottles.
nonisolated struct DayWaterWrite: Equatable {
    var count: Int
    var stamp: DayElementStamp?
    var water: DayWaterCount?

    /// What `row` says now, or nothing for no row.
    init(of row: DayRowView?) {
        stamp = row?.stamps[DayElementKeys.water]
        count = stamp.map { $0.removed ? 0 : DayWater.bounded(row?.day.bottleCount ?? 0) } ?? 0
        water = stamp == nil ? nil : row?.water
    }

    init(count: Int, stamp: DayElementStamp?, water: DayWaterCount?) {
        self.count = count
        self.stamp = stamp
        self.water = water
    }

    /// The number this device's copy showed when it last wrote water, nil when it never has.
    var shown: Int? { stamp == nil ? nil : (water?.seen ?? count) }
}

/// The water arithmetic (two-device losses, 2026-12-03): two devices' bottles add up.
///
/// Each device's row says how many bottles that device added, and to which whole total (its base). A
/// whole total is what an older build's row says, or one from before this change, or nothing at all. The
/// day's base is the newest whole total any row knows of, and the day's water is that plus every
/// device's own bottles: all of those added to that very total, and otherwise those added after it was
/// written, because it may already include the rest. All of it is a plain function of the rows, whatever
/// their order, and no bottle is ever counted twice.
///
/// A device writes only when the person changed the count on it: its bottles move by the difference
/// from the number its copy was handed (or last wrote), never to the number its copy shows, so a stale
/// copy's taps are added to what is true now and a copy nobody touched changes nothing.
nonisolated enum DayWater {
    /// The largest count a row is taken at its word for, so that a damaged row cannot overflow a sum.
    private static let limit = 1_000_000

    /// `count` within the bounds a row is believed in.
    static func bounded(_ count: Int) -> Int { min(max(count, -limit), limit) }

    /// The day's water over `rows`.
    static func merge(_ rows: [DayRowView]) -> DayWaterMerge {
        let entries = rows.map { DayWaterWrite(of: $0) }.filter { $0.stamp != nil }
        guard !entries.isEmpty else { return .unknown }
        let counted = newestPerDevice(entries.filter { $0.water != nil })
        let totals = entries.filter { $0.water == nil && !isCopy($0, of: counted) }
        let bases = totals.compactMap(asBase) + counted.compactMap { $0.water?.base }
        let base = bases.max(by: DayWaterBase.isOlder) ?? .none
        let sum = counted.reduce(base.count) { $0 + ($1.water?.counted(on: base) ?? 0) }
        let newest = entries.compactMap(\.stamp).max { $1.beats($0) }
        return DayWaterMerge(base: base, sum: sum, total: max(0, sum), newest: newest)
    }

    /// What this device's row says about water now that `incoming` is saved over `own`, with `known` the
    /// merge of every row (its own included). `fresh` makes a stamp for a change made now.
    static func write(
        incoming: FernletDay, own: DayRowView?, known: DayWaterMerge, deviceKey: String,
        fresh: (_ removed: Bool) -> DayElementStamp
    ) -> DayWaterWrite {
        let mine = DayWaterWrite(of: own)
        let handed = incoming.loadedSync?.water
        guard handed != nil || !incoming.isDecodedCopy else {
            return wholeTotal(of: incoming, mine: mine, known: known, fresh: fresh)
        }
        // Nothing says anything about water any more (the rows are gone): the total this copy was handed
        // is the newest there is.
        let gone = known.newest == nil ? handed.flatMap { $0.total > 0 ? $0 : nil } : nil
        let base = gone.map { DayWaterBase(at: $0.newest.at, by: $0.newest.by, count: $0.total) } ?? known.base
        let total = gone?.total ?? known.total
        let others = gone?.total ?? known.sum - (mine.water?.counted(on: base) ?? 0)

        let before = countBefore(mine: mine, handed: handed, deviceKey: deviceKey)
        let change = bounded(incoming.bottleCount) - before
        guard change != 0 else {
            guard let gone else { return mine }
            let stamp = DayElementStamp(at: gone.newest.at, by: gone.newest.by)
            return DayWaterWrite(count: gone.total, stamp: stamp, water: nil)
        }
        let newTotal = max(0, total + change)
        let stamp = fresh(newTotal == 0)
        let adds = bounded(newTotal - others)
        let marks = (mine.water?.marks(on: base) ?? []) + [DayWaterMark(at: stamp.at, adds: adds)]
        let water = DayWaterCount(adds: adds, base: base, seen: bounded(incoming.bottleCount),
                                  marks: DayWaterCount.bounded(marks))
        return DayWaterWrite(count: newTotal, stamp: stamp, water: water)
    }

    /// The number the copy being saved showed before the person changed it: what its last save of water
    /// showed, when this device has saved water since the copy was handed out, or else what it was
    /// handed. A copy nobody handed out (a fresh day) started at nothing.
    private static func countBefore(mine: DayWaterWrite, handed: LoadedWaterTotal?, deviceKey: String) -> Int {
        guard let handed else { return mine.shown ?? 0 }
        let newest = DayElementStamp(at: handed.newest.at, by: handed.newest.by)
        guard let stamp = mine.stamp, stamp.by == deviceKey, stamp.beats(newest), let shown = mine.shown else {
            return handed.total
        }
        return shown
    }

    /// The water of a copy that came out of stored JSON (a blob day): a whole total, written as an older
    /// build writes it, because every device that holds the same stored day would add it again.
    private static func wholeTotal(of incoming: FernletDay, mine: DayWaterWrite, known: DayWaterMerge,
                                   fresh: (_ removed: Bool) -> DayElementStamp) -> DayWaterWrite {
        let count = max(0, bounded(incoming.bottleCount))
        guard count != (mine.shown ?? 0), count != known.total else { return mine }
        return DayWaterWrite(count: count, stamp: fresh(count == 0), water: nil)
    }

    /// The newest of each device's rows: a device has one, and a duplicate must not count twice. A row
    /// with bottles of its own always carries its own device's water stamp.
    private static func newestPerDevice(_ entries: [DayWaterWrite]) -> [DayWaterWrite] {
        var newest: [String: DayWaterWrite] = [:]
        // R2: bounded by the rows for one day.
        for entry in entries {
            guard let stamp = entry.stamp else { continue }
            if let held = newest[stamp.by], let heldStamp = held.stamp, !isOlder(held, heldStamp, than: entry, stamp) { continue }
            newest[stamp.by] = entry
        }
        return Array(newest.values)
    }

    /// The order of two rows of one device; equal stamps go by their bottles, so every device agrees.
    private static func isOlder(_ left: DayWaterWrite, _ leftStamp: DayElementStamp,
                                than right: DayWaterWrite, _ rightStamp: DayElementStamp) -> Bool {
        if leftStamp.at != rightStamp.at { return leftStamp.at < rightStamp.at }
        return (left.water?.adds ?? 0, left.count) < (right.water?.adds ?? 0, right.count)
    }

    /// Whether a plain total is only an older build's copy of the total one of `counted` wrote: its
    /// stamp is that device's, and newer than the total that device counts on. The device's own row says
    /// the same and more.
    private static func isCopy(_ entry: DayWaterWrite, of counted: [DayWaterWrite]) -> Bool {
        guard let stamp = entry.stamp else { return false }
        return counted.contains { other in
            guard let base = other.water?.base, other.stamp?.by == stamp.by else { return false }
            return stamp.beats(DayElementStamp(at: base.at, by: base.by))
        }
    }

    /// A plain total as a base to count on; a removal is a total of nothing.
    private static func asBase(_ entry: DayWaterWrite) -> DayWaterBase? {
        guard let stamp = entry.stamp else { return nil }
        return DayWaterBase(at: stamp.at, by: stamp.by, count: max(0, entry.count))
    }
}
