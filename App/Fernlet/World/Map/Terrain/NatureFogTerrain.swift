import Foundation
import Synchronization
import WorldMapStore

/// The land under the fog (World-Exploration-Spec §1): which terrain set each fog hex draws, read from the
/// bundled shore mask (`WorldShoreMask`, or the atlas's coastline mask without it), the atlas's climate bands and
/// urban boundaries, and the season it shows today in its own hemisphere (`AtlasSeason`).
///
/// An immutable, `Sendable` snapshot made on the main actor (``home(_:shore:)``) and read anywhere after: classifying a
/// hex is a pure function of the snapshot, so tile drawing may run off the main actor. The atlas is public data
/// that ships in the app, so a decoy draws the same terrain; nothing here reads the person's passport or history.
/// With no atlas (the pack missing or unreadable) there is no snapshot and the fog is today's nature fog. The
/// season is read from ``date`` in ``calendar``, both fixed when the snapshot is made (Home makes it once a
/// launch), unless the DEBUG screenshot override names one. ``generation`` tells two snapshots apart.
///
/// **Heights** (heights build plan, step 8): with ``heights`` high ground is rock or snow whatever its climate, a slope is
/// lit or shaded, and inside a downloaded park no hex is town. Nil, as in every shipping build, and nothing is read.
///
/// **Water** (owner, 2026-12-30): a hex is water by ``NatureFogWater``: the shore's lakes with their corners rounded, and
/// with ``rivers`` a river as one unbroken line of hexes.
///
/// Decoration only: nothing here is shown to VoiceOver, and it never changes which hexes are clear.
nonisolated struct NatureFogTerrain: Sendable, Equatable {
    let atlas: WorldAtlas
    let classifier: AtlasTerrainClassifier
    /// The fine land and water (`WorldDrawnShore`); nil (the pack missing or unreadable) reads the atlas's `LAND`.
    /// The climate and the urban boundaries always come from the atlas.
    let shore: (any WorldShoreReading)?
    /// The downloaded regions' rivers; nil draws only the water in ``shore``.
    let rivers: WorldDrawnRivers?
    /// The ground's height and the downloaded parks; nil draws the land by its climate alone.
    let heights: NatureFogHeights?
    /// The day whose season the map shows.
    let date: Date
    let calendar: Calendar
    /// A season every seasonal hex shows instead (DEBUG screenshots only; nil in a shipping build).
    let seasonOverride: AtlasSeason?
    /// Which snapshot this is: a new one is a new generation, and the fog's tiles redraw.
    let generation: Int

    /// Terrain from `atlas` (its land and water from `shore` when there is one) showing `date`'s season (read in
    /// `calendar`), or `seasonOverride` everywhere.
    init(atlas: WorldAtlas, shore: (any WorldShoreReading)? = nil, rivers: WorldDrawnRivers? = nil, heights: NatureFogHeights? = nil,
         date: Date = Date(), calendar: Calendar = .current, seasonOverride: AtlasSeason? = nil, generation: Int = 1) {
        self.atlas = atlas
        self.shore = shore
        self.rivers = rivers
        self.heights = heights
        classifier = AtlasTerrainClassifier(atlas: atlas)
        self.date = date
        self.calendar = calendar
        self.seasonOverride = seasonOverride
        self.generation = generation
    }

    /// Home's terrain from the opened atlas and shore mask (which open together), or nil with no atlas (the fog stays
    /// today's nature fog). Only Home passes `heights`: the watch's map has none. The DEBUG season hook (`FERNLET_UI_TEST_TERRAIN_SEASON`) fixes the season for screenshots.
    @MainActor
    static func home(_ atlas: WorldAtlas?, shore: (any WorldShoreReading)? = nil, rivers: WorldDrawnRivers? = nil,
                     heights: NatureFogHeights? = nil) -> NatureFogTerrain? {
        atlas.map { NatureFogTerrain(atlas: $0, shore: shore, rivers: rivers, heights: heights, seasonOverride: UITestSupport.terrainSeasonOverride) }
    }

    /// Two snapshots are the same terrain when they are the same generation over the same shore mask, rivers and heights, showing
    /// the same season.
    static func == (lhs: NatureFogTerrain, rhs: NatureFogTerrain) -> Bool {
        lhs.generation == rhs.generation && lhs.shore === rhs.shore && lhs.rivers === rhs.rivers && lhs.heights == rhs.heights && lhs.date == rhs.date
            && lhs.calendar == rhs.calendar && lhs.seasonOverride == rhs.seasonOverride
    }

    /// The hex for fog cell `cell`, read now; `urban` says whether its centre is in an urban boundary (the memo
    /// answers that from its own short list), and `reader` reads ``heights`` for it (nil: by climate alone).
    func classify(_ cell: HexCell, reader: NatureFogHeightReader? = nil, urban: (GeoPoint) -> Bool) -> TerrainHex {
        let point = MercatorHexGrid.centreGeo(of: cell)
        var ground = ground(at: point)
        let land = ground.terrain != .water, height = land ? reader?.ground(cell, at: point) : nil
        // Heights only add rock and snow: an ice sheet stays ice.
        if let kind = height?.kind, kind != .asClimate, ground.terrain != .ice { ground.terrain = kind == .snow ? .ice : .mountain }
        // The park is asked about only where a town would be drawn: it changes nothing anywhere else.
        let town = land && urban(point) && reader?.isPark(cell, at: point) != true
        let season = seasonOverride ?? AtlasSeason.season(at: point.latitude, on: date, calendar: calendar)
        let plants = land ? AtlasTerrainClassifier.flora(for: ground.terrain, climateCode: ground.climate, at: point) : []
        var hex = TerrainHex.classify(terrain: ground.terrain, urban: town, plants: plants,
                                      latitude: point.latitude, season: season, forced: seasonOverride != nil)
        hex.shade = height?.shade ?? 0
        return hex
    }

    /// What lies under `point`: with a shore mask, it alone says land or water, and land where the atlas has water
    /// takes its climate from the nearest atlas cell that has one; with none, the atlas as ever.
    private func ground(at point: GeoPoint) -> (terrain: AtlasTerrain, climate: UInt8) {
        guard let shore else { return (classifier.terrain(at: point), atlas.climateCode(at: point)) }
        guard !NatureFogWater.isWater(point, shore: shore, rivers: rivers) else { return (.water, 0) }
        let climate = classifier.nearbyClimateCode(at: point)
        return (AtlasTerrainClassifier.terrain(climateCode: climate, latitude: point.latitude), climate)
    }

    /// Whether the hex centred at `point` is water, as ``classify(_:reader:urban:)`` says it.
    func isWater(at point: GeoPoint) -> Bool {
        shore.map { NatureFogWater.isWater(point, shore: $0, rivers: rivers) } ?? (classifier.terrain(at: point) == .water)
    }

    /// Whether a tile's placeholder should read as water at `point`. Asked on the main actor while tiles wait to be
    /// painted, so with a shore mask it reads the half-degree overview and never opens a tile.
    func placeholderIsWater(at point: GeoPoint) -> Bool {
        guard let shore else { return classifier.terrain(at: point) == .water }
        return shore.landShare(at: point) < WorldShoreMask.landShareThreshold
    }
}

/// The terrain answers of one snapshot (World-Exploration-Spec §1, "classify each hex once"): every hex is read
/// from the snapshot once and kept (at most ``memoLimit``, then forgotten). The urban test keeps, per 0.1° atlas
/// cell, the short list of urban boundaries whose box meets that cell (at most ``bucketLimit`` cells), instead of
/// passing over every boundary for every hex.
///
/// **Shared** (perf review 2026-10-31): a hex's land is a pure function of the snapshot and the hex — the hex grid
/// is the same at every fog scale — so the fog view hands one memo to every painter of every scale's book. A zoom
/// no longer reads every hex's land again (the urban point-in-polygon test was 73 % of the map's CPU in a pinch).
/// Both dictionaries sit behind one `Mutex`; a hex two painters miss together is classified twice
/// and kept once, which is harmless because both answers are the same.
nonisolated final class NatureTerrainMemo: Sendable {
    /// The most hexes kept before the memo starts again.
    static let memoLimit = 60_000
    /// The most atlas cells whose urban short list is kept.
    static let bucketLimit = 256

    /// The snapshot this memo answers for; nil for a test memo with a fixed answer.
    let terrain: NatureFogTerrain?
    private let classify: @Sendable (HexCell, NatureTerrainMemo) -> TerrainHex
    private let urbanAreas: [AtlasPolygon]
    private let grid: AtlasGrid?
    private let state = Mutex(Answers())
    /// Reads the terrain's heights and parks; nil with none.
    private let reader: NatureFogHeightReader?

    /// What the memo has read so far.
    private struct Answers {
        var hexes: [HexCell: TerrainHex] = [:]
        var buckets: [Int: [Int]] = [:]
    }

    /// A memo over `terrain`.
    init(terrain: NatureFogTerrain) {
        self.terrain = terrain
        urbanAreas = terrain.atlas.urbanAreas
        grid = terrain.atlas.grid
        reader = terrain.heights.map(NatureFogHeightReader.init)
        classify = { cell, memo in terrain.classify(cell, reader: memo.reader, urban: memo.isUrban) }
    }

    /// A memo answering `answer` for every hex (tests: a field of one set or season).
    init(answer: @escaping @Sendable (HexCell) -> TerrainHex) {
        terrain = nil
        urbanAreas = []
        grid = nil
        reader = nil
        classify = { cell, _ in answer(cell) }
    }

    /// How many hexes the memo holds (tests: proof two books read one memo).
    var knownHexCount: Int { state.withLock { $0.hexes.count } }

    /// Lets the unpacked height tiles and the sorted rivers go (a memory warning, the app leaving the front); the answers
    /// already read stay.
    func forgetTiles() {
        reader?.forgetTiles()
        terrain?.rivers?.forget()
    }

    /// The hex `cell` draws as.
    func hex(_ cell: HexCell) -> TerrainHex {
        if let known = state.withLock({ $0.hexes[cell] }) { return known }
        let found = classify(cell, self)
        state.withLock { answers in
            if answers.hexes.count >= Self.memoLimit { answers.hexes.removeAll(keepingCapacity: true) }
            answers.hexes[cell] = found
        }
        return found
    }

    /// Whether `point` lies inside an urban boundary, testing only the boundaries whose box meets its atlas cell.
    func isUrban(_ point: GeoPoint) -> Bool {
        guard let grid, point.isValid else { return false }
        let spot = grid.spot(of: point), index = grid.index(row: spot.row, col: spot.col)
        let candidates = state.withLock { $0.buckets[index] } ?? bucket(row: spot.row, col: spot.col, grid: grid, index: index)
        return candidates.contains { urbanAreas.indices.contains($0) && urbanAreas[$0].contains(point) }
    }

    /// The boundaries whose box meets atlas cell (`row`, `col`), kept under `index`. Bounded: one pass over the
    /// pack's boundaries (capped at decode).
    private func bucket(row: Int, col: Int, grid: AtlasGrid, index: Int) -> [Int] {
        let unit = AtlasPolygon.unitsPerDegree, step = grid.step
        let north = (90 - Double(row) * step) * unit, south = north - step * unit
        let west = (-180 + Double(col) * step) * unit, east = west + step * unit
        let found = urbanAreas.indices.filter { at in
            let area = urbanAreas[at]
            return Double(area.minLon) <= east && Double(area.maxLon) >= west && Double(area.minLat) <= north
                && Double(area.maxLat) >= south
        }
        state.withLock { answers in
            if answers.buckets.count >= Self.bucketLimit { answers.buckets.removeAll(keepingCapacity: true) }
            answers.buckets[index] = found
        }
        return found
    }
}
