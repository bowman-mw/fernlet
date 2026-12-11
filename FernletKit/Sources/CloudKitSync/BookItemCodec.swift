// BookItemCodec.swift
// CloudKitSync
//
// Two devices, Steps 2 and 3 (two-device build design, Sections D and D2b): recipes, foods, goals, friends
// and settings each travel as one small row per item (`BookItemRecord`), so a phone and an iPad each write
// only what they changed and never a whole slice over the other's. This file is the pure codec between the
// aggregate record's five slices (`LocalFernletDatabase`) and those items' bytes. Storage is
// `BookItemRepository`; `CoreDataFernletRepository` decides what to write, when, and with which date.
//
// Item keys (FROZEN, they are rows' `idString`):
//   recipe:<UUID>   food:<UUID>   goal:<UUID>          the item's own id, `UUID.uuidString`
//   friend:<id>     friendSafety:<id>                  id = base64url, no padding, of the signing key
//   setting:<name>  setting:<name>/<entry>             a settings key; an entry of a map whose default is {}
// A friend's block, revoke and report live in `friendSafety:`, apart from the rest of the record, so a
// "last seen" written on one device can never lift a block made on the other.
//
// Payload (FROZEN): `{"f": format, "v": value}`. `v` is JSON null for a removed friend or setting (recipes,
// foods and goals are removed by a tombstone row instead, which this file never reads). A payload whose
// format is newer than this build's is unreadable here: it is reported, never decoded as this format.

import Foundation
import FernletFoundation
import FernletDomainModel
import LocalPersistence

/// The codec between the record's five book slices and one JSON item per recipe, food, goal, friend
/// (two items) and setting. Pure and `nonisolated`; see the file comment for the keys and the payload.
nonisolated enum BookItemCodec {
    /// The payload format this build writes, and the newest it reads.
    static let currentFormat = 1

    /// What an item is, by the prefix of its key. The raw values are the key prefixes: FROZEN.
    nonisolated enum Kind: String, CaseIterable, Sendable {
        case recipe, food, goal, friend, friendSafety, setting
    }

    /// One item's payload, its date and whether it may replace a newer-looking row: what adoption
    /// offers storage (`BookItemRepository.adopt`).
    typealias Candidate = (payload: Data, at: Date, replaceOlder: Bool)

    /// The kind of the item `key` names, or nil for a key with no prefix this build knows (a newer
    /// build's kind, or a tombstone's own key).
    static func kind(of key: String) -> Kind? {
        guard let colon = key.firstIndex(of: ":") else { return nil }
        return Kind(rawValue: String(key[..<colon]))
    }

    /// The key of the item of `kind` known by `id`.
    static func key(_ kind: Kind, _ id: String) -> String {
        "\(kind.rawValue):\(id)"
    }

    /// What follows the kind's prefix in `key`, or nil when it has none.
    static func id(in key: String) -> String? {
        guard let colon = key.firstIndex(of: ":") else { return nil }
        return String(key[key.index(after: colon)...])
    }

    /// The id a friend's two items are known by: base64url, without padding, of the friend's signing key.
    static func friendID(_ signingPublicKey: Data) -> String {
        signingPublicKey.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Whether an item of `kind` that is gone is removed for good by a tombstone row: recipes, foods and
    /// goals, whose ids are never reused. A friend can be met again and a setting set again, so those are
    /// removed by a row holding ``removedValue``, and the newest row wins.
    static func hasPermanentTombstone(_ kind: Kind) -> Bool {
        switch kind {
        case .recipe, .food, .goal: true
        case .friend, .friendSafety, .setting: false
        }
    }

    /// The payload of a removed friend, friend's safety item or setting: the envelope of JSON null. The
    /// same bytes ``items(of:)`` gives a setting that is absent.
    static let removedValue = Data("{\"f\":\(currentFormat),\"v\":null}".utf8)
}

// MARK: - The payload envelope

nonisolated extension BookItemCodec {
    /// Why a payload could not be read.
    nonisolated enum Failure: Error {
        /// The payload's format is not one this build reads (a newer build wrote it).
        case unreadableFormat(Int)
        /// The payload has no `v` key, not even a null one.
        case missingValue
    }

    /// One item's payload, `{"f": format, "v": value}` (keys FROZEN). `value` nil is JSON null.
    nonisolated struct Envelope<Value: Codable>: Codable {
        /// The item, or nil for a removal.
        var value: Value?

        /// The persisted keys, short because every row carries them. FROZEN.
        enum CodingKeys: String, CodingKey {
            case format = "f"
            case value = "v"
        }

        init(value: Value?) {
            self.value = value
        }

        /// Reads the format first: a format this build does not know throws before the value is read,
        /// so a newer build's payload is never decoded as this build's.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let format = try container.decode(Int.self, forKey: .format)
            guard (1...BookItemCodec.currentFormat).contains(format) else { throw Failure.unreadableFormat(format) }
            guard container.contains(.value) else { throw Failure.missingValue }
            value = try container.decodeIfPresent(Value.self, forKey: .value)
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(BookItemCodec.currentFormat, forKey: .format)
            if let value {
                try container.encode(value, forKey: .value)
            } else {
                try container.encodeNil(forKey: .value)
            }
        }
    }

    /// What one payload holds.
    nonisolated enum Decoded<Value> {
        case value(Value)
        case removed
        case unreadable
    }

    /// The item in `payload`, a removal, or unreadable (not JSON, not an envelope, a newer format, or a
    /// value that does not decode as `Value`).
    static func decode<Value: Codable>(_ type: Value.Type, from payload: Data) -> Decoded<Value> {
        guard let envelope = try? RowPayloadCoders.makeDecoder().decode(Envelope<Value>.self, from: payload) else {
            return .unreadable
        }
        guard let value = envelope.value else { return .removed }
        return .value(value)
    }

    /// `value`'s payload.
    static func payload<Value: Codable>(_ value: Value, encoder: JSONEncoder) throws -> Data {
        try encoder.encode(Envelope(value: value))
    }
}

// MARK: - Friends' safety fields

nonisolated extension BookItemCodec {
    /// A friend's block, revoke and report, the item `friendSafety:<id>` holds. Its keys are the record's
    /// own (FROZEN); an absent one is nil, and a key this build does not know is ignored.
    nonisolated struct FriendSafety: Codable, Equatable {
        var revokedAt: Date?
        var blockedAt: Date?
        var reportedAt: Date?
        var reportReason: String?

        init(revokedAt: Date? = nil, blockedAt: Date? = nil, reportedAt: Date? = nil, reportReason: String? = nil) {
            self.revokedAt = revokedAt
            self.blockedAt = blockedAt
            self.reportedAt = reportedAt
            self.reportReason = reportReason
        }

        /// The four fields of `peer`.
        init(_ peer: ProximityTrustedPeerRecord) {
            self.init(
                revokedAt: peer.revokedAt, blockedAt: peer.blockedAt,
                reportedAt: peer.reportedAt, reportReason: peer.reportReason)
        }

        /// The latest of the three dates, or nil when none is set.
        var latestDate: Date? {
            [revokedAt, blockedAt, reportedAt].compactMap { $0 }.max()
        }

        /// `peer` with these four fields in place of its own.
        func applied(to peer: ProximityTrustedPeerRecord) -> ProximityTrustedPeerRecord {
            var updated = peer
            updated.revokedAt = revokedAt
            updated.blockedAt = blockedAt
            updated.reportedAt = reportedAt
            updated.reportReason = reportReason
            return updated
        }
    }
}

// MARK: - Items

nonisolated extension BookItemCodec {
    /// Every item the five slices hold, by key: each recipe, food and goal; each friend as two items (the
    /// record without its block, revoke and report, and those four in `friendSafety:`); and EVERY settings
    /// key this build knows or holds, a map whose default is `{}` as one item per entry
    /// (`setting:<name>/<entry>`). A setting that is absent (an unset optional, or a value written only
    /// when it differs from its default) is an item holding ``removedValue``, so going back to it still
    /// changes the item. When two elements of a list share an id, the first is the item.
    static func items(of database: LocalFernletDatabase) throws -> [String: Data] {
        let encoder = RowPayloadCoders.makeEncoder()
        var items: [String: Data] = [:]
        // R2: each loop is bounded by its slice.
        for recipe in database.recipes {
            try add(recipe, key: key(.recipe, recipe.id.uuidString), to: &items, encoder: encoder)
        }
        for food in database.foodItems {
            try add(food, key: key(.food, food.id.uuidString), to: &items, encoder: encoder)
        }
        for goal in database.goals {
            try add(goal, key: key(.goal, goal.id.uuidString), to: &items, encoder: encoder)
        }
        for peer in database.trustedProximityPeers {
            let id = friendID(peer.signingPublicKey)
            guard items[key(.friend, id)] == nil else { continue }
            // The record with its four safety fields cleared, so they are absent from its JSON.
            items[key(.friend, id)] = try payload(FriendSafety().applied(to: peer), encoder: encoder)
            items[key(.friendSafety, id)] = try payload(FriendSafety(peer), encoder: encoder)
        }
        items.merge(try settingItems(of: database.settings, encoder: encoder)) { mine, _ in mine }
        return items
    }

    /// Adds `value`'s payload under `key` unless an earlier element already holds the key.
    private static func add<Value: Codable>(
        _ value: Value, key: String, to items: inout [String: Data], encoder: JSONEncoder
    ) throws {
        guard items[key] == nil else { return }
        items[key] = try payload(value, encoder: encoder)
    }

    /// The settings' items (see ``items(of:)``).
    static func settingItems(of settings: FernletSettings, encoder: JSONEncoder) throws -> [String: Data] {
        let object = try settingsObject(settings, encoder: encoder)
        var items: [String: Data] = [:]
        // R2: bounded by the known keys and the settings' own (at most `maxParkedUnknownKeys` more).
        for name in knownSettingKeys.union(object.keys) {
            let value = object[name]
            if expandedSettingMaps.contains(name), value == nil { continue }
            if expandedSettingMaps.contains(name), case .object(let entries)? = value {
                for (entry, entryValue) in entries {
                    items[key(.setting, "\(name)/\(entry)")] = try payload(entryValue, encoder: encoder)
                }
                continue
            }
            items[key(.setting, name)] = try value.map { try payload($0, encoder: encoder) } ?? removedValue
        }
        return items
    }

    /// The settings as their JSON object, key by key.
    static func settingsObject(_ settings: FernletSettings, encoder: JSONEncoder) throws -> [String: JSONValue] {
        let data = try encoder.encode(settings)
        return try RowPayloadCoders.makeDecoder().decode([String: JSONValue].self, from: data)
    }

    /// The settings maps kept as one item per entry: those whose default is `{}`, where each entry is a
    /// value of its own (a day marked sick, a slot's piece, an exercise's count), so two devices adding
    /// entries keep both. FROZEN: the names are part of the items' keys. Every other setting, a map whose
    /// default is absent included, is one item.
    static let expandedSettingMaps: Set<String> = [
        "equippedItemIDsBySlot", "lastWornAtByItemID", "knownDesignerNames", "sickDays",
        "intentDismissedDays", "nutrientBubbleDismissedUntil", "workoutProgression"
    ]

    /// Every top-level key `FernletSettings`' decoder reads (see ``SettingsKeyProbe``).
    static let knownSettingKeys: Set<String> = SettingsKeyProbe.probe().keys
}

// MARK: - Applying rows

nonisolated extension BookItemCodec {
    /// The five slices rebuilt from `rows` over `database`, and the keys of the rows that could not be read.
    ///
    /// - Lists come from the rows only; `database`'s lists give their order. An item it does not list goes
    ///   at the top for recipes (newest `createdAt` first, as the app adds them) and at the end for foods,
    ///   goals and friends (which the app appends): foods and goals by id, friends by first accepted.
    /// - A friend is served with its `friendSafety:` item's fields. When that item is missing or
    ///   unreadable, the fields `database` holds for the friend are kept, so a block is never lifted by a
    ///   row that is not there yet.
    /// - Settings are a fresh `FernletSettings()`'s JSON with every setting row laid over it (null removes
    ///   a key or a map entry), decoded by `FernletSettings`' own decoder; `database.settings` is not read.
    /// - A row that will not decode is skipped and its key reported; when a friend's item is skipped, its
    ///   `friendSafety:` key is reported with it. A row of a kind this build does not know is reported too.
    ///   Nothing reported may be treated as removed: it is still in storage.
    static func applying(
        _ rows: [String: Data], to database: LocalFernletDatabase
    ) -> (database: LocalFernletDatabase, unreadable: Set<String>) {
        var unreadable = Set<String>()
        var byKind: [Kind: [String: Data]] = [:]
        // R2: bounded by the rows.
        for (key, payload) in rows {
            guard let kind = kind(of: key) else {
                unreadable.insert(key)
                continue
            }
            byKind[kind, default: [:]][key] = payload
        }
        var result = database
        result.recipes = ordered(
            identified(byKind[.recipe] ?? [:], as: RecipeDefinition.self, id: \.id, unreadable: &unreadable),
            copyOrder: database.recipes.map(\.id), newAtTop: true
        ) { $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id.uuidString < $1.id.uuidString }
        result.foodItems = ordered(
            identified(byKind[.food] ?? [:], as: FoodItem.self, id: \.id, unreadable: &unreadable),
            copyOrder: database.foodItems.map(\.id), newAtTop: false
        ) { $0.id.uuidString < $1.id.uuidString }
        result.goals = ordered(
            identified(byKind[.goal] ?? [:], as: FitnessGoal.self, id: \.id, unreadable: &unreadable),
            copyOrder: database.goals.map(\.id), newAtTop: false
        ) { $0.id.uuidString < $1.id.uuidString }
        result.trustedProximityPeers = friends(
            byKind[.friend] ?? [:], safety: byKind[.friendSafety] ?? [:],
            over: database.trustedProximityPeers, unreadable: &unreadable)
        result.settings = settings(from: byKind[.setting] ?? [:], unreadable: &unreadable)
        return (result, unreadable)
    }

    /// The readable items of one kind whose id is a UUID, by id. A row whose key is not a UUID, whose
    /// payload does not decode, is a removal (these kinds have tombstones instead), or whose item has
    /// another id than its key is reported.
    private static func identified<Item: Codable>(
        _ rows: [String: Data], as type: Item.Type, id: (Item) -> UUID, unreadable: inout Set<String>
    ) -> [UUID: Item] {
        var items: [UUID: Item] = [:]
        // R2: bounded by the rows.
        for (key, payload) in rows {
            guard let raw = self.id(in: key), let uuid = UUID(uuidString: raw),
                  case .value(let item) = decode(Item.self, from: payload), id(item) == uuid else {
                unreadable.insert(key)
                continue
            }
            items[uuid] = item
        }
        return items
    }

    /// `items` in `copyOrder`, with the ones it does not list sorted by `newBefore` and put at the top or
    /// the end. An id listed twice counts once, where it first appears.
    static func ordered<ID: Hashable, Item>(
        _ items: [ID: Item], copyOrder: [ID], newAtTop: Bool, newBefore: (Item, Item) -> Bool
    ) -> [Item] {
        var listed = Set<ID>()
        var known: [Item] = []
        // R2: bounded by the copy's list.
        for id in copyOrder where listed.insert(id).inserted {
            if let item = items[id] { known.append(item) }
        }
        let added = items.filter { !listed.contains($0.key) }.map(\.value).sorted(by: newBefore)
        return newAtTop ? added + known : known + added
    }

    /// The friends the rows hold (see ``applying(_:to:)``).
    private static func friends(
        _ rows: [String: Data], safety: [String: Data], over copy: [ProximityTrustedPeerRecord],
        unreadable: inout Set<String>
    ) -> [ProximityTrustedPeerRecord] {
        let copied = Dictionary(copy.map { (friendID($0.signingPublicKey), $0) }, uniquingKeysWith: { first, _ in first })
        var byID: [String: ProximityTrustedPeerRecord] = [:]
        // R2: bounded by the rows.
        for (rowKey, payload) in rows {
            let id = self.id(in: rowKey) ?? ""
            switch decode(ProximityTrustedPeerRecord.self, from: payload) {
            case .removed:
                continue
            case .value(let peer) where friendID(peer.signingPublicKey) == id:
                byID[id] = safetyFields(for: id, rows: safety, copied: copied[id], unreadable: &unreadable)
                    .applied(to: peer)
            case .value, .unreadable:
                unreadable.formUnion([rowKey, key(.friendSafety, id)])
            }
        }
        return ordered(byID, copyOrder: copy.map { friendID($0.signingPublicKey) }, newAtTop: false) {
            $0.firstAcceptedAt != $1.firstAcceptedAt
                ? $0.firstAcceptedAt < $1.firstAcceptedAt
                : friendID($0.signingPublicKey) < friendID($1.signingPublicKey)
        }
    }

    /// The block, revoke and report fields of the friend `id`: its `friendSafety:` row's, none when that
    /// row is a removal, and the copy's when the row is missing or unreadable (fail closed: a block the
    /// record shows is never lifted by a row that has not arrived or cannot be read).
    private static func safetyFields(
        for id: String, rows: [String: Data], copied: ProximityTrustedPeerRecord?, unreadable: inout Set<String>
    ) -> FriendSafety {
        let safetyKey = key(.friendSafety, id)
        let fallback = copied.map(FriendSafety.init) ?? FriendSafety()
        guard let payload = rows[safetyKey] else { return fallback }
        switch decode(FriendSafety.self, from: payload) {
        case .value(let fields): return fields
        case .removed: return FriendSafety()
        case .unreadable:
            unreadable.insert(safetyKey)
            return fallback
        }
    }
}

// MARK: - Applying setting rows

nonisolated extension BookItemCodec {
    /// One setting row: the settings key it belongs to, the map entry (nil for the whole key) and its value
    /// (nil for a removal).
    struct SettingRow {
        var key: String
        var name: String
        var entry: String?
        var value: JSONValue?
    }

    /// The settings the rows hold: a fresh `FernletSettings()`'s JSON with every readable row laid over
    /// it, decoded by `FernletSettings`' own decoder. When that decode fails, each settings key's rows are
    /// tried alone and the keys whose rows break it are reported; if it still fails, every setting row is
    /// reported and the settings are a fresh `FernletSettings()`.
    static func settings(from rows: [String: Data], unreadable: inout Set<String>) -> FernletSettings {
        var groups: [String: [SettingRow]] = [:]
        // R2: bounded by the rows.
        for (rowKey, payload) in rows {
            let path = id(in: rowKey) ?? ""
            let slash = path.firstIndex(of: "/")
            let name = slash.map { String(path[..<$0]) } ?? path
            let entry = slash.map { String(path[path.index(after: $0)...]) }
            switch name.isEmpty ? .unreadable : decode(JSONValue.self, from: payload) {
            case .value(let value):
                groups[name, default: []].append(SettingRow(key: rowKey, name: name, entry: entry, value: value))
            case .removed:
                groups[name, default: []].append(SettingRow(key: rowKey, name: name, entry: entry, value: nil))
            case .unreadable:
                unreadable.insert(rowKey)
            }
        }
        let encoder = RowPayloadCoders.makeEncoder()
        let fresh = (try? settingsObject(FernletSettings(), encoder: encoder)) ?? [:]
        if let settings = decodedSettings(laying: groups, over: fresh, encoder: encoder) { return settings }
        // Find the keys whose rows break the decode. R2: bounded by the settings keys the rows name.
        var kept: [String: [SettingRow]] = [:]
        for (name, group) in groups {
            if decodedSettings(laying: [name: group], over: fresh, encoder: encoder) != nil {
                kept[name] = group
            } else {
                unreadable.formUnion(group.map(\.key))
            }
        }
        if let settings = decodedSettings(laying: kept, over: fresh, encoder: encoder) { return settings }
        unreadable.formUnion(kept.values.flatMap { $0.map(\.key) })
        return FernletSettings()
    }

    /// `object` with each group's rows laid over it, decoded as settings; nil when that will not decode.
    private static func decodedSettings(
        laying groups: [String: [SettingRow]], over object: [String: JSONValue], encoder: JSONEncoder
    ) -> FernletSettings? {
        var object = object
        // R2: bounded by the groups and their rows.
        for (name, group) in groups {
            // The whole key first, so an entry row always lands on what the whole row left.
            for row in group where row.entry == nil {
                object[name] = row.value
            }
            for row in group {
                guard let entry = row.entry else { continue }
                var map: [String: JSONValue] = [:]
                if case .object(let existing)? = object[name] { map = existing }
                guard row.value != nil || object[name] != nil else { continue }
                map[entry] = row.value
                object[name] = .object(map)
            }
        }
        guard let data = try? encoder.encode(object) else { return nil }
        return try? RowPayloadCoders.makeDecoder().decode(FernletSettings.self, from: data)
    }
}

// MARK: - Adoption and background changes

nonisolated extension BookItemCodec {
    /// What a record written without rows (by an older build, or before the update) brings, per key: its
    /// payload, its date and whether it may replace a newer-looking row.
    ///
    /// - A recipe is dated by its own `updatedAt` and may replace an older row.
    /// - A friend is dated by the later of `firstAcceptedAt` and `lastSeenAt`, and may replace an older row.
    /// - A friend's safety item is dated by the latest of its three dates and may replace an older row;
    ///   with none set it is dated `recordStamp` and never replaces one, so an empty item cannot lift a
    ///   block another device made.
    /// - Foods, goals and settings are dated `recordStamp` and never replace a row. A setting is offered
    ///   only when its item differs from a fresh `FernletSettings()`'s, so an empty iPad's defaults never
    ///   beat the phone's choices.
    static func adoptionCandidates(
        from database: LocalFernletDatabase, recordStamp: Date
    ) throws -> [String: Candidate] {
        let items = try items(of: database)
        var candidates: [String: Candidate] = [:]
        func offer(_ key: String, at date: Date, replaceOlder: Bool) {
            guard candidates[key] == nil, let payload = items[key] else { return }
            candidates[key] = (payload, date, replaceOlder)
        }
        // R2: each loop is bounded by its slice.
        for recipe in database.recipes { offer(key(.recipe, recipe.id.uuidString), at: recipe.updatedAt, replaceOlder: true) }
        for food in database.foodItems { offer(key(.food, food.id.uuidString), at: recordStamp, replaceOlder: false) }
        for goal in database.goals { offer(key(.goal, goal.id.uuidString), at: recordStamp, replaceOlder: false) }
        for peer in database.trustedProximityPeers {
            let id = friendID(peer.signingPublicKey)
            offer(key(.friend, id), at: max(peer.firstAcceptedAt, peer.lastSeenAt), replaceOlder: true)
            let safetyDate = FriendSafety(peer).latestDate
            offer(key(.friendSafety, id), at: safetyDate ?? recordStamp, replaceOlder: safetyDate != nil)
        }
        let defaults = try settingItems(of: FernletSettings(), encoder: RowPayloadCoders.makeEncoder())
        for (key, payload) in items where kind(of: key) == .setting && payload != (defaults[key] ?? removedValue) {
            offer(key, at: recordStamp, replaceOlder: false)
        }
        return candidates
    }

    /// Whether `new` differs from `old` only by a change no person made, so its row is dated just after the
    /// known row's and never counts as a newer edit:
    /// - a recipe whose own `updatedAt` did not move forward (a rewrite such as a deleted sub-recipe's
    ///   steps copied in);
    /// - a recipe food (`FoodItem.isRecipeFood`), which the app rebuilds from its recipe after every
    ///   change and every sync, or one turned into a fixed food because its recipe was deleted.
    /// `old` may be any bytes (empty for a key with no known row); an unreadable payload is never a
    /// background change, except that a recipe food in `new` is one whatever `old` holds.
    static func isBackgroundChange(key: String, old: Data, new: Data) -> Bool {
        switch kind(of: key) {
        case .recipe?:
            guard case .value(let before) = decode(RecipeDefinition.self, from: old),
                  case .value(let after) = decode(RecipeDefinition.self, from: new) else { return false }
            return after.updatedAt <= before.updatedAt
        case .food?:
            if case .value(let after) = decode(FoodItem.self, from: new), after.isRecipeFood { return true }
            if case .value(let before) = decode(FoodItem.self, from: old), before.isRecipeFood { return true }
            return false
        default:
            return false
        }
    }
}

// MARK: - The settings keys

/// Every top-level key `FernletSettings`' decoder reads, found by running that decoder over a probe that
/// answers "absent" to every key and writes down each key it is asked about.
///
/// Its `CodingKeys` are private, and a settings key that is absent from a value's JSON (an unset optional,
/// a value written only when it differs from its default) must still be an item, so that going back to the
/// default changes it. The decoder asks about every key it knows with `decodeIfPresent`, so the probe sees
/// each one, a key added later included. If the decoder ever stopped early (a strict `decode`), the probe
/// would miss the keys after it: `finished` says so, and `BookItemCodecTests` checks it, and that the probe
/// finds every key a full encode writes.
nonisolated enum SettingsKeyProbe {
    /// The keys `FernletSettings(from:)` asks about, and whether it ran to the end (with every key absent it
    /// gives a fresh install's settings, unless a strict read stops it).
    static func probe() -> (keys: Set<String>, finished: Bool) {
        let asked = AskedKeys()
        let finished = (try? FernletSettings(from: ProbeDecoder(asked: asked))) != nil
        return (asked.names, finished)
    }

    /// The keys asked about so far. Used on one thread, inside ``probe()``.
    nonisolated final class AskedKeys {
        var names: Set<String> = []
    }

    /// A decoder with no values: every keyed container it gives is a ``ProbeContainer``.
    nonisolated struct ProbeDecoder: Decoder {
        let asked: AskedKeys
        var codingPath: [any CodingKey] { [] }
        var userInfo: [CodingUserInfoKey: Any] { [:] }

        func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
            KeyedDecodingContainer(ProbeContainer<Key>(asked: asked))
        }

        func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "settings key probe"))
        }

        func singleValueContainer() throws -> any SingleValueDecodingContainer {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "settings key probe"))
        }
    }

    /// A keyed container that holds no key, and writes down every key it is asked about.
    nonisolated struct ProbeContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
        let asked: AskedKeys
        var codingPath: [any CodingKey] { [] }
        var allKeys: [Key] { [] }

        func contains(_ key: Key) -> Bool {
            asked.names.insert(key.stringValue)
            return false
        }

        func decodeNil(forKey key: Key) throws -> Bool {
            asked.names.insert(key.stringValue)
            return true
        }

        /// Every strict read: the key is written down, then reported absent.
        private func absent<T>(_ key: Key) throws -> T {
            asked.names.insert(key.stringValue)
            throw DecodingError.keyNotFound(key, .init(codingPath: [], debugDescription: "settings key probe"))
        }

        func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool { try absent(key) }
        func decode(_ type: String.Type, forKey key: Key) throws -> String { try absent(key) }
        func decode(_ type: Double.Type, forKey key: Key) throws -> Double { try absent(key) }
        func decode(_ type: Float.Type, forKey key: Key) throws -> Float { try absent(key) }
        func decode(_ type: Int.Type, forKey key: Key) throws -> Int { try absent(key) }
        func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 { try absent(key) }
        func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 { try absent(key) }
        func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 { try absent(key) }
        func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 { try absent(key) }
        func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt { try absent(key) }
        func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 { try absent(key) }
        func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 { try absent(key) }
        func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 { try absent(key) }
        func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 { try absent(key) }
        func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T { try absent(key) }

        func nestedContainer<NestedKey: CodingKey>(
            keyedBy type: NestedKey.Type, forKey key: Key
        ) throws -> KeyedDecodingContainer<NestedKey> {
            try absent(key)
        }

        func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer { try absent(key) }
        func superDecoder() throws -> any Decoder { ProbeDecoder(asked: asked) }
        func superDecoder(forKey key: Key) throws -> any Decoder { try absent(key) }
    }
}
