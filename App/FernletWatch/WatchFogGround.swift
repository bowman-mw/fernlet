import Foundation

// The two things the iPhone's forest asks its map about, as the watch answers them (watch plan step 10b). The watch compiles
// the forest's own drawing (`NatureFogGrower`, `NatureFogDrawer`, `NatureFogAtlas` and their art), so both devices grow the
// same trees on the same hexes. On the iPhone these two types read the airports it knows and the atlas of the world
// (`NatureFogVeils.swift`, `NatureFogTerrain.swift`); the watch has neither, only the hexes the iPhone sent.

/// The hexes a piece of the map marks as veiled: a found airport's ground, not walked.
nonisolated struct NatureFogVeils: Equatable, Sendable {
    /// No veiled hex.
    static let none = NatureFogVeils([])
    private let cells: Set<HexCell>

    /// The veils over `cells`.
    init(_ cells: Set<HexCell>) { self.cells = cells }

    /// Whether there is none.
    var isEmpty: Bool { cells.isEmpty }
    /// Whether `cell` is one: nothing grows there.
    func covers(_ cell: HexCell) -> Bool { cells.contains(cell) }
    /// Whether `cell` draws translucent forest: every one of them does.
    func thins(_ cell: HexCell) -> Bool { cells.contains(cell) }
}

/// The land under the forest: water where the piece says so, and the approved meadow in summer everywhere else, since
/// nothing else about the land is sent.
nonisolated struct NatureTerrainMemo: Sendable {
    private static let water = TerrainHex(set: .water, season: .summer, flora: [], floraPicks: true)
    private let area: WatchMapArea

    /// The land of `area`.
    init(_ area: WatchMapArea) { self.area = area }

    /// What `cell` draws as.
    func hex(_ cell: HexCell) -> TerrainHex { area.ground(at: cell)?.isWater == true ? Self.water : .approved }
}
