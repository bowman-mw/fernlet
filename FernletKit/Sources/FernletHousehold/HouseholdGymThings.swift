// HouseholdGymThings.swift
// FernletHousehold
//
// The things of the home gym one by one (household step 3d): the frozen token and the id of each, the order they are listed in,
// the bounds a list is read with, and what differs between two lists. Pure.
//
// THE TOKEN AND THE ID ARE FROZEN (`HouseholdGymIdentityTests`): a thing's item is a digest of its token, so the same bench ticked
// on two phones at once is one row, and one person unticking it unticks it for both.

import FernletCrypto
import FernletDomainModel
import Foundation

extension HouseholdGymThing {
    /// The longest token that is read.
    static let maxTokenBytes = 64

    /// What the thing is called in its row. FROZEN.
    var token: String {
        switch self {
        case .gear(let raw): "gear:\(raw)"
        case .dumbbells(let weight): "dumbbells:\(Self.token(weight))"
        case .kettlebell(let weight): "kettlebell:\(Self.token(weight))"
        case .bar: "bar"
        case .plates(let weight): "plates:\(Self.token(weight))"
        }
    }

    /// The thing a row's token names; `nil` for one this build doesn't know, and for one that isn't written as this build writes it.
    init?(token: String) {
        guard token.utf8.count <= Self.maxTokenBytes else { return nil }
        let parts = token.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        switch (parts.first, parts.count) {
        case ("bar", 1): self = .bar
        case ("gear", 2) where Self.isGear(parts[1]): self = .gear(parts[1])
        case ("dumbbells", 3): guard let weight = Self.weight(parts) else { return nil }; self = .dumbbells(weight)
        case ("kettlebell", 3): guard let weight = Self.weight(parts) else { return nil }; self = .kettlebell(weight)
        case ("plates", 3): guard let weight = Self.weight(parts) else { return nil }; self = .plates(weight)
        default: return nil
        }
        guard self.token == token else { return nil }
    }

    /// The item of its row: 16 bytes of the digest of the token, under a household id's label with a tag of its own (`0x02` there
    /// is a person's, `0x03` a device's row, `0x04` a basic's). FROZEN.
    var item: HouseholdItemID {
        HouseholdItemID(unchecked: HouseholdDigest.sixteen(FernletCryptoPurpose.Hash.householdIDV1, [Data([0x05]), Data(token.utf8)]))
    }

    /// Whether `raw` may be the token of a piece of equipment, this build's or a newer one's: ASCII letters and digits.
    static func isGear(_ raw: String) -> Bool {
        !raw.isEmpty && raw.utf8.count <= maxTokenBytes - 5 && raw.utf8.allSatisfy {
            (0x30 ... 0x39).contains($0) || (0x41 ... 0x5a).contains($0) || (0x61 ... 0x7a).contains($0)
        }
    }

    private static func token(_ weight: HouseholdGymWeight) -> String { "\(weight.unit.rawValue):\(weight.hundredths)" }

    private static func weight(_ parts: [String]) -> HouseholdGymWeight? {
        guard let unit = LoadUnit(rawValue: parts[1]), let hundredths = Int(parts[2]) else { return nil }
        return HouseholdGymWeight(hundredths: hundredths, unit: unit)
    }
}

extension HouseholdGymThing: Comparable {
    /// The order things are listed in everywhere: equipment as the equipment page has it, then dumbbells, kettlebells, the bar and
    /// plates, each lightest first. Equipment this build doesn't know comes last of the equipment.
    public static func < (one: HouseholdGymThing, other: HouseholdGymThing) -> Bool {
        let left = one.place, right = other.place
        if left.group != right.group { return left.group < right.group }
        if left.index != right.index { return left.index < right.index }
        if let light = left.weight, let heavy = right.weight, light != heavy { return light < heavy }
        return one.token < other.token
    }

    private var place: (group: Int, index: Int, weight: HouseholdGymWeight?) {
        switch self {
        case .gear(let raw): (0, GymEquipment.allCases.firstIndex { $0.rawValue == raw } ?? GymEquipment.allCases.count, nil)
        case .dumbbells(let weight): (1, 0, weight)
        case .kettlebell(let weight): (2, 0, weight)
        case .bar: (3, 0, nil)
        case .plates(let weight): (4, 0, weight)
        }
    }

    /// The equipment it is, where this build knows it.
    public var equipment: GymEquipment? {
        guard case .gear(let raw) = self else { return nil }
        return GymEquipment(rawValue: raw)
    }
}

/// What differs between two lists, each in the order things are listed in.
public nonisolated struct HouseholdGymChanges: Equatable, Sendable {
    /// What only the later list has.
    public internal(set) var added: [HouseholdGymThing] = []
    /// What only the earlier list had.
    public internal(set) var removed: [HouseholdGymThing] = []
    /// The bar with another weight, and plates with another number of pairs.
    public internal(set) var changed: [HouseholdGymThing] = []

    /// Whether the lists are the same.
    public var isEmpty: Bool { added.isEmpty && removed.isEmpty && changed.isEmpty }
}

/// What a list says of one of its things.
nonisolated enum HouseholdGymEntry: Equatable, Sendable {
    /// It's there.
    case there
    /// The bar, of this weight.
    case bar(HouseholdGymWeight)
    /// So many pairs of plates.
    case pairs(Int)
}

extension HouseholdGymList {
    /// The most equipment tokens a list is read with, those of newer Fernlets too.
    static let maxGear = 200

    /// Each thing once, with what the list says of it.
    var entries: [HouseholdGymThing: HouseholdGymEntry] {
        var out: [HouseholdGymThing: HouseholdGymEntry] = [:]
        // R2: each bounded by the list itself.
        for token in gear { out[.gear(token)] = .there }
        for weight in dumbbells { out[.dumbbells(weight)] = .there }
        for weight in kettlebells { out[.kettlebell(weight)] = .there }
        for (weight, pairs) in plates where pairs > 0 { out[.plates(weight)] = .pairs(pairs) }
        if let bar { out[.bar] = .bar(bar) }
        return out
    }

    /// The list these make. Nothing is left out here: ``bounded()`` does that where rows are read.
    init(entries: [HouseholdGymThing: HouseholdGymEntry]) {
        self.init()
        // R2: bounded by the entries.
        for (thing, entry) in entries {
            switch (thing, entry) {
            case (.gear(let token), .there): gear.insert(token)
            case (.dumbbells(let weight), .there): dumbbells.insert(weight)
            case (.kettlebell(let weight), .there): kettlebells.insert(weight)
            case (.bar, .bar(let weight)): bar = weight
            case (.plates(let weight), .pairs(let pairs)) where pairs > 0: plates[weight] = pairs
            default: break
            }
        }
    }

    /// Everything on it, in the order things are listed in.
    public var things: [HouseholdGymThing] { entries.keys.sorted() }

    /// What has to be done to `from` to make `to` of it.
    public static func changes(from: HouseholdGymList, to: HouseholdGymList) -> HouseholdGymChanges {
        let before = from.entries, after = to.entries
        var changes = HouseholdGymChanges()
        changes.added = after.keys.filter { before[$0] == nil }.sorted()
        changes.removed = before.keys.filter { after[$0] == nil }.sorted()
        changes.changed = after.filter { before[$0.key] != nil && before[$0.key] != $0.value }.keys.sorted()
        return changes
    }

    /// The list within what a place's own list holds (`WorkoutWeightInventory`), the same on every device whoever wrote the rows:
    /// the equipment this build knows first, the lightest weights first. Plates need a bar, so where nobody set one it is the
    /// ordinary bar in the unit of the heaviest plate, as on a place's own list.
    public func bounded() -> HouseholdGymList {
        var out = HouseholdGymList()
        let known = Set(equipment.map(\.rawValue))
        out.gear = known.union(gear.subtracting(known).sorted().prefix(max(0, Self.maxGear - known.count)))
        out.dumbbells = Set(dumbbells.sorted().prefix(WorkoutWeightInventory.maxDumbbells))
        out.kettlebells = Set(kettlebells.sorted().prefix(WorkoutWeightInventory.maxKettlebells))
        var room = WorkoutWeightInventory.maxPlatePairs
        // R2: bounded by the plates of one list.
        for (weight, pairs) in plates.sorted(by: { $0.key < $1.key }) where pairs > 0 && room > 0 {
            out.plates[weight] = min(pairs, room)
            room -= min(pairs, room)
        }
        out.bar = bar ?? out.plates.keys.max().flatMap { HouseholdGymWeight(WorkoutWeightPresets.standardBar($0.unit), unit: $0.unit) }
        return out
    }

    // MARK: - Two lists

    /// What this list has that `other` doesn't: "Add 1 thing you have that it doesn't". A bar counts where `other` has none, and
    /// plates by their size.
    public func missing(from other: HouseholdGymList) -> HouseholdGymList {
        let theirs = other.entries
        return HouseholdGymList(entries: entries.filter { theirs[$0.key] == nil })
    }

    /// The list with what `other` has that it doesn't. Nothing it has changes.
    public func adding(_ other: HouseholdGymList) -> HouseholdGymList {
        HouseholdGymList(entries: entries.merging(other.entries) { mine, _ in mine })
    }

    /// `now` with what the person made of `base`: each thing they changed is as it is in `mine`, and everything else as it is in
    /// `now`.
    public static func merged(_ mine: HouseholdGymList, from base: HouseholdGymList, onto now: HouseholdGymList) -> HouseholdGymList {
        let made = mine.entries, before = base.entries, current = now.entries
        var out: [HouseholdGymThing: HouseholdGymEntry] = [:]
        // R2: bounded by the things of the two lists.
        for thing in Set(made.keys).union(current.keys) { out[thing] = made[thing] == before[thing] ? current[thing] : made[thing] }
        return HouseholdGymList(entries: out)
    }

    /// Of this list, what `list` still has, plates with no more pairs than it has: what stays "seen" of a list as things go.
    public func keeping(_ list: HouseholdGymList) -> HouseholdGymList {
        var out: [HouseholdGymThing: HouseholdGymEntry] = [:]
        let left = list.entries
        // R2: bounded by the things of one list.
        for (thing, entry) in entries {
            switch (entry, left[thing]) {
            case (_, nil): continue
            case (.pairs(let mine), .pairs(let theirs)?): out[thing] = .pairs(min(mine, theirs))
            default: out[thing] = entry
            }
        }
        return HouseholdGymList(entries: out)
    }

    /// What was put in since `earlier`: new things, more pairs of a plate and another bar, as far as this build can show them.
    public func putIn(since earlier: HouseholdGymList) -> [HouseholdGymThing] {
        let changes = Self.changes(from: earlier, to: self)
        let grown = changes.changed.filter { thing in
            guard case .plates(let weight) = thing else { return true }
            return (plates[weight] ?? 0) > (earlier.plates[weight] ?? 0)
        }
        return (changes.added + grown).filter(\.isShown).sorted()
    }
}

extension HouseholdGymThing {
    /// Whether this build can show it: all but equipment a newer Fernlet knows.
    var isShown: Bool {
        guard case .gear = self else { return true }
        return equipment != nil
    }
}
