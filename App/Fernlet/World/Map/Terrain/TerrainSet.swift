import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// The fog's tile sets (World-Exploration-Spec §1 "Terrain sets", `ex-biomes`; the mockup's `BIO` in
/// `World-Exploration-terrain.js`): one per kind of land, each with its own three-shade ground and pieces.
///
/// Grassland (`meadow`) and temperate forest (`forest`) are exactly the approved nature fog. Which set a hex
/// takes comes from the atlas (``init(_:urban:)``, the lane's mapping): savanna and shrubland draw the meadow
/// ground with the classifier's own flora, and cropland has no source in the pack, so nothing selects `crops`
/// yet (its art exists for when one does).
nonisolated enum TerrainSet: String, CaseIterable, Hashable {
    case water, desert, mountain, forest, tropical, boreal, meadow, crops, urban, tundra, ice

    /// Grassland and temperate forest: the approved nature fog's ground, kinds and trees.
    var isApproved: Bool { self == .meadow || self == .forest }
    /// The sets the seasons change (spec "Seasons": grassland, temperate forest and cropland only).
    var hasSeasons: Bool { isApproved || self == .crops }
    /// The season this set draws when it is `season` there. High rock knows only winter, when its ground is white too (the
    /// owner, 2026-12-30); a set with no seasons stays in summer.
    func drawn(in season: AtlasSeason) -> AtlasSeason {
        hasSeasons || (self == .mountain && season == .winter) ? season : .summer
    }
    /// The sea: no seams, wave marks, a sand line where it meets land, nothing standing on it.
    var isWater: Bool { self == .water }
    /// The set whose candidates a stand is weighed against: meadow and forest are one wild, as approved.
    var standFamily: TerrainSet { isApproved ? .meadow : self }
}

/// The plants the climate band lets grow (spec "Flora", `ex-flora`), from the classifier's `flora(of:)`.
nonisolated struct TerrainFlora: OptionSet, Hashable {
    let rawValue: UInt8

    /// Palms (the tropics only, and the classifier's warm temperate coasts).
    static let palms = TerrainFlora(rawValue: 1)
    /// Pines (the cold north and high ground).
    static let conifers = TerrainFlora(rawValue: 2)
    /// Round trees: broadleaf, jungle, birch and olive.
    static let broad = TerrainFlora(rawValue: 4)
    /// Cacti (the Americas' dry bands).
    static let cacti = TerrainFlora(rawValue: 8)
    /// Wildflower mixes (temperate grass).
    static let flowers = TerrainFlora(rawValue: 16)
    /// Everything: the approved fog grows all of it.
    static let everything: TerrainFlora = [.palms, .conifers, .broad, .cacti, .flowers]

    init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// The palette one hex paints with: its set (forest shares the meadow's) and the season it shows.
nonisolated struct TerrainLook: Hashable {
    let set: TerrainSet
    let season: AtlasSeason

    /// The approved nature fog's look: the meadow in summer.
    static let approved = TerrainLook(set: .meadow, season: .summer)
}

/// What one fog hex is drawn as: its set, the season it shows, and the plants its climate allows.
nonisolated struct TerrainHex: Hashable {
    let set: TerrainSet
    /// The season drawn (``TerrainSet/drawn(in:)``): summer for a set the seasons never change, and in the tropics.
    let season: AtlasSeason
    let flora: TerrainFlora
    /// Whether the flora picks the pieces: every set but grassland and temperate forest, and the savanna and
    /// shrubland that draw the meadow's ground.
    let floraPicks: Bool
    /// How lit or shaded its slope is, -2 to +2 (``NatureFogShade``); 0 on level ground and wherever no downloaded land file
    /// gives the height. No part of the ``look``: every look has its own sprites, and the sprites are never shaded.
    var shade = 0

    /// Today's nature fog: what every hex is with no atlas.
    static let approved = TerrainHex(set: .meadow, season: .summer, flora: .everything, floraPicks: false)

    /// The palette key.
    var look: TerrainLook { TerrainLook(set: set.isApproved ? .meadow : set, season: season) }

    /// Whether this hex grows exactly the approved fog's pieces (its season aside).
    var followsApproved: Bool { self.set.isApproved && !floraPicks }
}
