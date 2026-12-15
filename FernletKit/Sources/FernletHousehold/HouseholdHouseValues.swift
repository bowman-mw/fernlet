// HouseholdHouseValues.swift
// FernletHousehold
//
// What the household's house holds (household step 4a): the things standing in its one room, each on a spot of a fixed grid. Plain
// values the screens and the rows share. Nothing here says who put a thing in or moved it: a joint row keeps no author. Nothing here
// knows where anybody's home is: the house is the same room wherever each person's own home stands.
//
// THE THINGS' TOKENS NEVER LOCALIZE AND NEVER CHANGE: they are inside the rows on every device of the household.

import Foundation

/// What a thing in the room is, by its frozen token.
public nonisolated enum HouseholdHouseThing: String, CaseIterable, Codable, Sendable {
    /// A sofa.
    case sofa
    /// A bench.
    case bench
    /// A floor lamp.
    case lamp
    /// A rug.
    case rug
    /// A picture on the wall.
    case picture
    /// A shelf on the wall.
    case shelf
    /// A pot of basil.
    case basil
    /// A monstera.
    case monstera
    /// A cactus.
    case cactus
    /// A daisy.
    case daisy
    /// A sprig, the smallest plant.
    case sprig

    /// The list's chip it shows under, besides All.
    public var category: HouseholdHouseCategory {
        switch self {
        case .sofa, .bench: .seats
        case .lamp: .lights
        case .picture, .shelf: .walls
        case .basil, .monstera, .cactus, .daisy, .sprig: .plants
        case .rug: .other
        }
    }

    /// Whether it hangs on the wall: then only the wall's spots take it, and the floor's never do.
    public var hangsOnWall: Bool { category == .walls }

    /// Whether it is a plant: step 4b gives plants their drinks, by the thing's item.
    public var isPlant: Bool { category == .plants }
}

/// The chips of Decorate's list, after All.
public nonisolated enum HouseholdHouseCategory: CaseIterable, Sendable {
    /// Seats.
    case seats
    /// Lights.
    case lights
    /// Walls.
    case walls
    /// Plants.
    case plants
    /// Only under All.
    case other
}

/// One spot of the room's grid: eight columns, left to right; row 0 is the wall, rows 1 to 3 the floor from the back to the front.
public nonisolated struct HouseholdHouseSpot: Hashable, Codable, Sendable {
    /// How many columns the room has.
    public static let columns = 8
    /// How many rows: the wall and three of floor.
    public static let rows = 4
    /// Every spot, the wall's first, then the floor's from the back, each row left to right.
    public static let all: [HouseholdHouseSpot] = (0 ..< rows).flatMap { row in
        (0 ..< columns).map { HouseholdHouseSpot(unchecked: $0, row: row) }
    }

    /// The column, 0 on the left.
    public let col: Int
    /// The row: 0 the wall, 3 the front of the floor.
    public let row: Int

    /// A spot inside the grid, or `nil`.
    public init?(col: Int, row: Int) {
        guard (0 ..< Self.columns).contains(col), (0 ..< Self.rows).contains(row) else { return nil }
        self.col = col
        self.row = row
    }

    private init(unchecked col: Int, row: Int) {
        self.col = col
        self.row = row
    }

    /// Whether this is one of the wall's spots.
    public var isWall: Bool { row == 0 }

    /// The wall's columns between the two windows: two spots, so a picture or a shelf never hangs over a window or over another.
    public static let wallColumns = 3 ... 4

    /// Whether `thing` may stand here: wall things on the wall between the windows, everything else on the floor.
    public func takes(_ thing: HouseholdHouseThing) -> Bool {
        guard isWall else { return !thing.hangsOnWall }
        return thing.hangsOnWall && Self.wallColumns.contains(col)
    }

    /// How far apart two spots are, in steps along the grid.
    func steps(to other: HouseholdHouseSpot) -> Int { abs(col - other.col) + abs(row - other.row) }
}

/// One thing standing in the room.
public nonisolated struct HouseholdHousePiece: Hashable, Identifiable, Sendable {
    /// Its row's item: made at random when it was put in, so two sofas are two things.
    public let id: HouseholdItemID
    /// What it is.
    public let thing: HouseholdHouseThing
    /// Where it stands.
    public var spot: HouseholdHouseSpot

    /// A thing on a spot.
    public init(id: HouseholdItemID, thing: HouseholdHouseThing, spot: HouseholdHouseSpot) {
        self.id = id
        self.thing = thing
        self.spot = spot
    }
}

/// The room: at most ``maxPieces`` things, never two on one spot, each on a spot that takes it.
public nonisolated struct HouseholdHouseRoom: Equatable, Sendable {
    /// How many things fit: the owner's pick, 2026-12-14.
    public static let maxPieces = 24

    /// The things, in the order they are drawn.
    public private(set) var pieces: [HouseholdHousePiece] = []

    /// An empty room.
    public init() {}

    /// Lays out things as rows wanted them, in the order given (the rows' items, so every device lays them out alike, and a move changes nobody's place in it):
    /// a thing whose spot is taken, or doesn't take it, stands on the nearest free spot that does; past ``maxPieces``, or with no
    /// such spot left, it isn't drawn. Nothing is written by this: the rows keep what they say.
    public init(arranging wanted: [HouseholdHousePiece]) {
        var taken = Set<HouseholdHouseSpot>(), placed: [HouseholdHousePiece] = []
        // R2: bounded by the rows read, and stops at maxPieces.
        for piece in wanted where placed.count < Self.maxPieces && !placed.contains(where: { $0.id == piece.id }) {
            guard let spot = Self.nearestFree(to: piece.spot, for: piece.thing, taken: taken) else { continue }
            var moved = piece
            moved.spot = spot
            taken.insert(spot)
            placed.append(moved)
        }
        pieces = placed
    }

    /// Whether no more things fit.
    public var isFull: Bool { pieces.count >= Self.maxPieces }

    /// The thing on `spot`, if any.
    public func piece(at spot: HouseholdHouseSpot) -> HouseholdHousePiece? { pieces.first { $0.spot == spot } }

    /// The thing with this item, if it is in the room.
    public func piece(_ id: HouseholdItemID) -> HouseholdHousePiece? { pieces.first { $0.id == id } }

    /// Whether `thing` may be put or moved onto `spot` now.
    public func isFree(_ spot: HouseholdHouseSpot, for thing: HouseholdHouseThing) -> Bool {
        spot.takes(thing) && piece(at: spot) == nil
    }

    /// The room with a new thing on `spot`; `nil` when the room is full or the spot isn't free for it.
    public func adding(_ thing: HouseholdHouseThing, at spot: HouseholdHouseSpot, id: HouseholdItemID) -> HouseholdHouseRoom? {
        guard !isFull, isFree(spot, for: thing), piece(id) == nil else { return nil }
        var room = self
        room.pieces.append(HouseholdHousePiece(id: id, thing: thing, spot: spot))
        return room
    }

    /// The room with a thing moved onto `spot`; `nil` when it isn't in the room or the spot isn't free for it.
    public func moving(_ id: HouseholdItemID, to spot: HouseholdHouseSpot) -> HouseholdHouseRoom? {
        guard let index = pieces.firstIndex(where: { $0.id == id }), isFree(spot, for: pieces[index].thing) else { return nil }
        var room = self
        room.pieces[index].spot = spot
        return room
    }

    /// The room without a thing. Taken out, it is free to use again from the list.
    public func removing(_ id: HouseholdItemID) -> HouseholdHouseRoom {
        var room = self
        room.pieces.removeAll { $0.id == id }
        return room
    }

    /// What differs between the room a person saw and the room they left, and nothing else: things new or on another spot are
    /// put, things gone are removed. A thing somebody else moved meanwhile and this person didn't touch is not in it.
    public static func changes(from: HouseholdHouseRoom, to: HouseholdHouseRoom) -> (put: [HouseholdHousePiece], removed: [HouseholdItemID]) {
        let before = Dictionary(from.pieces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Set(to.pieces.map(\.id))
        let put = to.pieces.filter { before[$0.id] != $0 }
        let removed = from.pieces.map(\.id).filter { !after.contains($0) }
        return (put, removed)
    }

    /// The free spot nearest `wanted` that takes `thing`: `wanted` itself when free, else the fewest steps away, the back and the left
    /// first among equals.
    static func nearestFree(to wanted: HouseholdHouseSpot, for thing: HouseholdHouseThing,
                            taken: Set<HouseholdHouseSpot>) -> HouseholdHouseSpot? {
        var best: HouseholdHouseSpot?
        // R2: bounded by the 32 spots.
        for spot in HouseholdHouseSpot.all where spot.takes(thing) && !taken.contains(spot) {
            guard let held = best else {
                best = spot
                continue
            }
            if spot.steps(to: wanted) < held.steps(to: wanted) { best = spot }
        }
        return best
    }
}
