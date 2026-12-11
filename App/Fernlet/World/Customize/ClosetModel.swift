import Foundation
import FernletDomainModel

// The Wardrobe as Sprout's inventory (game feel item 4, approved 2026-12-02): tabs per wearable type with
// counts, All grouped by type under folding signs, a separate sort, and search inside the tab. Everything
// here is pure, so the closet's order is unit-tested without a view.

/// One of the closet's tabs: everything, or one wearable type.
nonisolated enum ClosetTab: String, CaseIterable, Identifiable, Sendable {
    case all
    case hats
    case face
    case outfits
    case held

    var id: String { rawValue }

    /// The wearable type the tab shows, or nil for All.
    var slot: ItemSlot? {
        switch self {
        case .all: nil
        case .hats: .hat
        case .face: .face
        case .outfits: .body
        case .held: .heldItem
        }
    }

    /// The tab for one wearable type (a slot beside Sprout opens its own tab).
    init(slot: ItemSlot) {
        switch slot {
        case .hat: self = .hats
        case .face: self = .face
        case .body: self = .outfits
        case .heldItem: self = .held
        }
    }
}

/// How the closet orders its pieces. "By type" is offered on All only; a type tab treats it as Newest.
nonisolated enum ClosetSort: String, CaseIterable, Identifiable, Sendable {
    case byType
    case newest
    case name
    case wornLately

    var id: String { rawValue }

    /// The sorts a tab offers: By type only where there is more than one type to group.
    static func choices(for tab: ClosetTab) -> [ClosetSort] {
        tab == .all ? allCases : [.newest, .name, .wornLately]
    }

    /// The sort a tab actually uses for a remembered choice.
    func effective(on tab: ClosetTab) -> ClosetSort {
        (self == .byType && tab != .all) ? .newest : self
    }
}

/// A piece that came with Sprout: today's built-in accessory, clothing and side item choices, shown in the
/// closet's tabs beside the person's own items (owner's pick Q1 A). Wearing rules are today's: each lives
/// in its own appearance field, so the leaf can stay on under a hat of the person's own.
nonisolated enum ClosetStarter: String, CaseIterable, Identifiable, Sendable {
    case sproutLeaf
    case flower
    case glasses
    case scarf
    case sleepCap
    case mug
    case book
    case dumbbell
    case waterBottle

    var id: String { rawValue }

    /// The tab a starter piece sits in.
    var slot: ItemSlot {
        switch self {
        case .sproutLeaf, .flower: .hat
        case .glasses: .face
        case .scarf, .sleepCap: .body
        case .mug, .book, .dumbbell, .waterBottle: .heldItem
        }
    }

    /// The key its worn date is kept under in ``FernletSettings/lastWornAtByItemID``.
    var wornKey: String { "starter." + rawValue }

    /// The piece's name: today's built-in label, so no new string.
    var name: String {
        switch self {
        case .sproutLeaf: CompanionAccessory.sprout.label
        case .flower: CompanionAccessory.flower.label
        case .glasses: CompanionAccessory.glasses.label
        case .scarf: CompanionClothing.scarf.label
        case .sleepCap: CompanionClothing.sleepCap.label
        case .mug: CompanionSideItem.mug.label
        case .book: CompanionSideItem.book.label
        case .dumbbell: CompanionSideItem.dumbbell.label
        case .waterBottle: CompanionSideItem.waterBottle.label
        }
    }

    /// Whether `appearance` wears this piece now.
    func isWorn(in appearance: CompanionAppearance) -> Bool {
        matches(appearance)
    }

    private func matches(_ look: CompanionAppearance) -> Bool {
        switch self {
        case .sproutLeaf: look.accessory == .sprout
        case .flower: look.accessory == .flower
        case .glasses: look.faceAccessory == .glasses
        case .scarf: look.clothing == .scarf
        case .sleepCap: look.clothing == .sleepCap
        case .mug: look.sideItem == .mug
        case .book: look.sideItem == .book
        case .dumbbell: look.sideItem == .dumbbell
        case .waterBottle: look.sideItem == .waterBottle
        }
    }

    /// `appearance` with this piece put on (it replaces whatever shared its field).
    func worn(in appearance: CompanionAppearance) -> CompanionAppearance {
        var look = appearance
        switch self {
        case .sproutLeaf: look.accessory = .sprout
        case .flower: look.accessory = .flower
        case .glasses: look.faceAccessory = .glasses
        case .scarf: look.clothing = .scarf
        case .sleepCap: look.clothing = .sleepCap
        case .mug: look.sideItem = .mug
        case .book: look.sideItem = .book
        case .dumbbell: look.sideItem = .dumbbell
        case .waterBottle: look.sideItem = .waterBottle
        }
        return look
    }

    /// `appearance` with this piece taken off (its field back to None).
    func takenOff(from appearance: CompanionAppearance) -> CompanionAppearance {
        guard matches(appearance) else { return appearance }
        var look = appearance
        switch slot {
        case .hat: look.accessory = .none
        case .face: look.faceAccessory = .none
        case .body: look.clothing = .none
        case .heldItem: look.sideItem = .none
        }
        return look
    }
}

/// What a closet tile stands for: one of the person's own items, or a starter piece.
nonisolated enum ClosetPieceID: Hashable, Sendable {
    case custom(UUID)
    case starter(ClosetStarter)
}

/// One tile in the closet, with everything the order and the tile's look need.
nonisolated struct ClosetPiece: Identifiable, Equatable, Sendable {
    let id: ClosetPieceID
    let slot: ItemSlot
    /// The name shown and searched: the item's own name, else its type's name.
    let name: String
    /// When the item was made; nil for a starter piece, which counts as oldest.
    let createdAt: Date?
    let isWorn: Bool
    let isListed: Bool
    /// When it was last put on (``FernletSettings/lastWornAtByItemID``), if ever since that was recorded.
    let lastWornAt: Date?

    /// The key its worn date is kept under.
    var wornKey: String {
        switch id {
        case .custom(let uuid): uuid.uuidString
        case .starter(let starter): starter.wornKey
        }
    }
}

/// One run of tiles under a sign (By type on All) or the whole flat grid (every other case).
nonisolated struct ClosetSection: Identifiable, Equatable, Sendable {
    /// The type under the sign, or nil for a flat grid with no sign.
    let slot: ItemSlot?
    let pieces: [ClosetPiece]
    let isFolded: Bool

    var id: String { slot?.rawValue ?? "flat" }
}

/// Builds the closet's pieces and orders them: pure, so the order is tested without a view.
nonisolated enum ClosetLayout {
    /// Every piece the closet shows: the person's own items, then the starter pieces.
    static func pieces(items: [CustomizationItem], wornIDs: Set<UUID>, appearance: CompanionAppearance,
                       lastWorn: [String: Date]) -> [ClosetPiece] {
        let own = items.map { item in
            ClosetPiece(id: .custom(item.id), slot: item.slot, name: item.name.isEmpty ? item.slot.label : item.name,
                        createdAt: item.createdAt, isWorn: wornIDs.contains(item.id), isListed: item.isShareable,
                        lastWornAt: lastWorn[item.id.uuidString])
        }
        let starters = ClosetStarter.allCases.map { starter in
            ClosetPiece(id: .starter(starter), slot: starter.slot, name: starter.name, createdAt: nil,
                        isWorn: starter.isWorn(in: appearance), isListed: false, lastWornAt: lastWorn[starter.wornKey])
        }
        return own + starters
    }

    /// How many pieces each tab holds (the counts on the tabs).
    static func counts(_ pieces: [ClosetPiece]) -> [ClosetTab: Int] {
        var counts: [ClosetTab: Int] = [.all: pieces.count]
        for tab in ClosetTab.allCases where tab != .all {
            counts[tab] = pieces.filter { $0.slot == tab.slot }.count
        }
        return counts
    }

    /// The sections to draw for a tab, sort, search text and set of folded types.
    static func sections(_ pieces: [ClosetPiece], tab: ClosetTab, sort: ClosetSort, query: String,
                         folded: Set<ItemSlot>) -> [ClosetSection] {
        let inTab = pieces.filter { tab.slot == nil || $0.slot == tab.slot }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = trimmed.isEmpty ? inTab : inTab.filter { $0.name.localizedStandardContains(trimmed) }
        let order = sort.effective(on: tab)
        guard order == .byType else {
            return [ClosetSection(slot: nil, pieces: ordered(found, by: order), isFolded: false)]
        }
        return ItemSlot.allCases.compactMap { slot in
            let group = found.filter { $0.slot == slot }
            guard !group.isEmpty else { return nil }
            // A search opens every group it found something in, so a hit is never hidden behind a sign.
            let isFolded = trimmed.isEmpty && folded.contains(slot)
            return ClosetSection(slot: slot, pieces: ordered(group, by: .newest), isFolded: isFolded)
        }
    }

    /// `pieces` in `sort` order. By type orders within a group as Newest.
    static func ordered(_ pieces: [ClosetPiece], by sort: ClosetSort) -> [ClosetPiece] {
        switch sort {
        case .byType, .newest: pieces.sorted(by: newestFirst)
        case .name: pieces.sorted(by: byName)
        case .wornLately: pieces.sorted(by: wornLatelyFirst)
        }
    }

    /// Newest first; starter pieces (no date) after every item, in their fixed order.
    static func newestFirst(_ lhs: ClosetPiece, _ rhs: ClosetPiece) -> Bool {
        switch (lhs.createdAt, rhs.createdAt) {
        case let (left?, right?): left != right ? left > right : lhs.name < rhs.name
        case (.some, nil): true
        case (nil, .some): false
        case (nil, nil): starterIndex(lhs) < starterIndex(rhs)
        }
    }

    private static func byName(_ lhs: ClosetPiece, _ rhs: ClosetPiece) -> Bool {
        let result = lhs.name.localizedStandardCompare(rhs.name)
        return result == .orderedSame ? newestFirst(lhs, rhs) : result == .orderedAscending
    }

    /// What's on now first, then by the last time each was put on, then Newest for pieces never recorded
    /// (on day one nothing has a date, so the sort starts as "what's on, then newest").
    private static func wornLatelyFirst(_ lhs: ClosetPiece, _ rhs: ClosetPiece) -> Bool {
        if lhs.isWorn != rhs.isWorn { return lhs.isWorn }
        switch (lhs.lastWornAt, rhs.lastWornAt) {
        case let (left?, right?) where left != right: return left > right
        case (.some, nil): return true
        case (nil, .some): return false
        default: return newestFirst(lhs, rhs)
        }
    }

    private static func starterIndex(_ piece: ClosetPiece) -> Int {
        guard case .starter(let starter) = piece.id else { return -1 }
        return ClosetStarter.allCases.firstIndex(of: starter) ?? 0
    }
}
