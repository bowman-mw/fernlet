import Foundation
import WorldMapStore

// What the atlas says, as the fog's own terrain sets (World-Exploration-Spec §1). Apart from `TerrainSet.swift`, which the
// Apple Watch compiles too: the watch has no atlas (watch plan step 10b).

nonisolated extension TerrainSet {
    /// The set for the atlas's terrain class `terrain`; `urban` (a land hex inside an urban boundary) wins on land.
    init(_ terrain: AtlasTerrain, urban: Bool) {
        guard terrain == .water || !urban else {
            self = .urban
            return
        }
        self = switch terrain {
        case .water: .water
        case .ice: .ice
        case .tundra: .tundra
        case .mountain: .mountain
        case .borealForest: .boreal
        case .temperateForest: .forest
        case .tropicalForest: .tropical
        case .grassland, .savanna, .shrubland: .meadow
        case .desert: .desert
        }
    }
}

nonisolated extension TerrainFlora {
    /// The pieces `plants` allow.
    init(_ plants: [AtlasFlora]) {
        var flora: TerrainFlora = []
        for plant in plants {
            switch plant {
            case .palms: flora.insert(.palms)
            case .conifers: flora.insert(.conifers)
            case .broadleaf, .jungle, .birches, .olives: flora.insert(.broad)
            case .cacti: flora.insert(.cacti)
            case .wildflowers: flora.insert(.flowers)
            case .succulents, .dryScrub, .grasses, .heather, .mossLichen, .ice: break
            }
        }
        self = flora
    }
}

nonisolated extension TerrainHex {
    /// The hex for the atlas's answers: `terrain` and `plants` under it, whether it is `urban`, its `latitude`
    /// and the `season` there today (the drawn season is summer where the set or the latitude has none, unless
    /// `forced`, the DEBUG screenshot override).
    static func classify(terrain: AtlasTerrain, urban: Bool, plants: [AtlasFlora], latitude: Double,
                         season: AtlasSeason, forced: Bool = false) -> TerrainHex {
        let set = TerrainSet(terrain, urban: urban)
        let seasonal = set.hasSeasons && (forced || AtlasSeason.hasFourSeasons(latitude: latitude))
        let picks = !set.isApproved || terrain == .savanna || terrain == .shrubland
        return TerrainHex(set: set, season: seasonal ? season : .summer, flora: TerrainFlora(plants), floraPicks: picks)
    }
}
