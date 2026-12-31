import Foundation
import Synchronization
import WorldMapStore

/// The heights and parks Home's fog is drawn from (heights build plan, step 8): the ground's height, from the downloaded
/// land files where there are any and the overview in the app elsewhere, and the land files' parks. Cheap to make: nothing is
/// unpacked until a painter asks, off the main actor.
///
/// Public data about places anyone can look up. It changes only how fog looks, never which hexes are clear.
nonisolated struct NatureFogHeights: Sendable, Equatable {
    /// The heights.
    let field: WorldHeightField
    /// The overview in the app, for ground no land file covers.
    let overview: WorldHeightOverview?
    /// The land files, for their parks; none in a decoy.
    let regions: [WorldLandRegion]

    /// What `atlas` holds; nil with ``WorldHeightsFeature`` off, when nothing is asked of it.
    @MainActor
    static func live(_ atlas: WorldAtlasKeeper) -> NatureFogHeights? {
        guard WorldHeightsFeature.isOn, let field = atlas.heightField else { return nil }
        return NatureFogHeights(field: field, overview: atlas.openedHeights, regions: atlas.mapLand)
    }

    /// The same field is the same files: the atlas makes a new one whenever they change.
    static func == (lhs: NatureFogHeights, rhs: NatureFogHeights) -> Bool { lhs.field === rhs.field }
}

/// Answers for one hex at a time what ``NatureFogHeights`` say about it. The terrain memo keeps the answers, so a hex is
/// read once however many tiles and zooms draw it.
///
/// Safe from both painters at once: the height readers sit behind one lock, held for one hex's few array reads, and the
/// parks behind another.
///
/// **Parks.** Every hex of a row has one latitude, so ``WorldParkIndex/rows(latitudes:west:east:)`` answers a block of
/// ``blockRows`` rows and ``blockWidth`` degrees in one pass, and a hex is then a short search. At most ``blockLimit``
/// blocks are kept, then forgotten. The index itself is made by the first painter that meets a town.
nonisolated final class NatureFogHeightReader: Sendable {
    /// Rows of hexes in one block of park answers: about 3 km.
    static let blockRows = 128
    /// Degrees of longitude in one block.
    static let blockWidth = 0.05
    /// The most blocks kept.
    static let blockLimit = 64

    /// A block's place: its rows, and its step of longitude.
    private struct Block: Hashable {
        let rows: Int, step: Int
    }

    /// The readers over the height tiles.
    private struct Samplers {
        var fine: WorldFineHeightSampler?
        var coarse: WorldHeightSampler?
    }

    /// What has been read of the parks.
    private struct Parks {
        var index: WorldParkIndex?
        var blocks: [Block: WorldParkRows] = [:]
    }

    /// A hex's width, flat side to flat side, in Mercator units.
    private static let across = MercatorHexGrid.radius * 3.0.squareRoot()

    private let heights: NatureFogHeights
    private let samplers: Mutex<Samplers>
    private let parks = Mutex(Parks())

    /// A reader of `heights`.
    init(_ heights: NatureFogHeights) {
        self.heights = heights
        samplers = Mutex(Self.samplers(heights))
    }

    private static func samplers(_ heights: NatureFogHeights) -> Samplers {
        let fine = heights.regions.isEmpty ? nil
            : WorldFineHeightSampler(field: heights.field, overview: heights.overview, hexAcross: across)
        return Samplers(fine: fine, coarse: heights.overview.flatMap { WorldHeightSampler(overview: $0, level: 0) })
    }

    /// What the height at `point`, the centre of `cell`, makes of it, and its shade step. From a land file both; from the
    /// overview rock alone and no shade (the owner's picks 12 and 6 of 2026-12-28); nil with neither.
    func ground(_ cell: HexCell, at point: GeoPoint) -> (kind: WorldHeightLook.FogGround, shade: Int)? {
        let centre = MercatorHexGrid.centre(of: cell)
        let read: (height: Double, shade: Double?)? = samplers.withLock { samplers in
            if let fine = samplers.fine?.ground(x: centre.x, y: centre.y, across: Self.across) { return (fine.height, fine.shade) }
            guard let coarse = samplers.coarse?.height(latitude: point.latitude, longitude: point.longitude) else { return nil }
            return (coarse, nil)
        }
        guard let read else { return nil }
        return (WorldHeightLook.fogGround(height: read.height, treeLine: WorldHeightLook.treeLine(at: point), isFine: read.shade != nil),
                read.shade.map(WorldHeightLook.fogShadeStep) ?? 0)
    }

    /// Whether `point`, the centre of `cell`, lies in a downloaded park that clears towns (``WorldLandRegion/Park/clearsTowns``).
    func isPark(_ cell: HexCell, at point: GeoPoint) -> Bool {
        guard !heights.regions.isEmpty, point.isValid else { return false }
        let block = Block(rows: Int((Double(cell.r) / Double(Self.blockRows)).rounded(.down)),
                          step: Int((point.longitude / Self.blockWidth).rounded(.down)))
        let first = block.rows * Self.blockRows
        let rows = parks.withLock { parks in
            if let known = parks.blocks[block] { return known }
            let index = parks.index ?? WorldParkIndex(regions: heights.regions, isWanted: \.clearsTowns)
            parks.index = index
            let west = Double(block.step) * Self.blockWidth
            let found = index.rows(latitudes: (0..<Self.blockRows).map { MercatorHexGrid.centreGeo(of: HexCell(q: cell.q, r: first + $0)).latitude },
                                   west: west, east: west + Self.blockWidth)
            if parks.blocks.count >= Self.blockLimit { parks.blocks.removeAll(keepingCapacity: true) }
            parks.blocks[block] = found
            return found
        }
        return rows.contains(row: cell.r - first, longitude: point.longitude)
    }

    /// How many blocks of park answers are held (the tests' proof of the bound).
    var parkBlockCount: Int { parks.withLock { $0.blocks.count } }

    /// Lets every unpacked height tile and park block go; the next hexes read what they need.
    func forgetTiles() {
        samplers.withLock { $0 = Self.samplers(heights) }
        parks.withLock { $0.blocks.removeAll() }
        heights.field.forgetTiles()
    }
}
