import Foundation
import Observation
import WorldMapStore

/// The hiking trails round Home's view (heights build plan, step 12), read off the main actor from the topographic
/// squares already on the iPhone and kept only while the view stays over them.
///
/// **It never asks for a square.** It opens what ``MapStoreTopoKeeper`` holds, so a phone without one shows no trail,
/// and a decoy shows none (the keeper opens none there). With ``WorldTrailsFeature`` off nothing is opened.
///
/// One read runs at a time; a view that moved on while one ran is read next, only the newest kept. A cell whose
/// square is not here is asked about again the next time the view's cells change.
@MainActor
@Observable
final class WorldTrailsModel {
    /// How far past the view's edge trails are read, in metres.
    nonisolated static let marginMetres = 1_500.0
    /// The most reads one run makes before it waits for the view to move again.
    nonisolated static let maxRounds = 4

    /// The trails round the view, and which reading of them this is.
    private(set) var trails = WornTrailsRequest.none

    @ObservationIgnored private var held: Set<WorldTrailNet.Cell> = []
    @ObservationIgnored private var wanted: Set<WorldTrailNet.Cell>?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// A read still running ends with the model (the memory wall's ML1).
    isolated deinit {
        task?.cancel()
    }

    /// The cells `viewport` and ``marginMetres`` round it touch, the nearest its middle first when there are more
    /// than ``WorldTrailNet/maxCells``. Bounded: at most 41 cells each way.
    nonisolated static func cells(in viewport: MapViewport) -> Set<WorldTrailNet.Cell> {
        guard viewport.isUsable else { return [] }
        let northWest = WebMercator.geo(x: viewport.minX, y: viewport.minY)
        let southEast = WebMercator.geo(x: viewport.minX + viewport.width, y: viewport.minY + viewport.height)
        let low = WorldTrailNet.Cell(containing: southEast.offset(east: marginMetres, north: -marginMetres))
        let high = WorldTrailNet.Cell(containing: northWest.offset(east: -marginMetres, north: marginMetres))
        let middle = WorldTrailNet.Cell(containing: WebMercator.geo(x: viewport.minX + viewport.width / 2,
                                                                    y: viewport.minY + viewport.height / 2))
        let south = min(max(low.south, middle.south - 20), middle.south), north = max(min(high.south, middle.south + 20), middle.south)
        let west = min(max(high.west, middle.west - 20), middle.west), east = max(min(low.west, middle.west + 20), middle.west)
        var cells: [WorldTrailNet.Cell] = []
        for row in south...north {
            for column in west...east { cells.append(WorldTrailNet.Cell(south: row, west: column)) }
        }
        guard cells.count > WorldTrailNet.maxCells else { return Set(cells) }
        let nearest = cells.sorted {
            abs($0.south - middle.south) + abs($0.west - middle.west) < abs($1.south - middle.south) + abs($1.west - middle.west)
        }
        return Set(nearest.prefix(WorldTrailNet.maxCells))
    }

    /// Reads the trails of `cells` from `topo` unless they are held already; none with the switch off, in a decoy,
    /// or for no cells.
    func show(_ cells: Set<WorldTrailNet.Cell>, topo: MapStoreTopoKeeper, isDecoy: Bool) {
        guard WorldTrailsFeature.isOn, !isDecoy, !cells.isEmpty else { return clear() }
        guard !cells.isSubset(of: held) else { return }
        wanted = cells
        guard task == nil else { return }
        task = Task { [weak self] in
            await self?.read(from: topo)
            guard !Task.isCancelled else { return }
            self?.task = nil
        }
    }

    /// Lets every trail go.
    private func clear() {
        task?.cancel()
        task = nil
        wanted = nil
        held = []
        guard !trails.net.isEmpty else { return }
        trails = WornTrailsRequest(stamp: trails.stamp &+ 1)
    }

    /// Reads the wanted cells, then the newest that were asked for meanwhile. Bounded: ``maxRounds``.
    private func read(from topo: MapStoreTopoKeeper) async {
        for _ in 0..<Self.maxRounds {
            guard let cells = wanted, !Task.isCancelled else { return }
            wanted = nil
            var squares: [MapStoreSquare: WorldTopoSquare] = [:], asked: Set<MapStoreSquare> = []
            // Bounded: at most WorldTrailNet.maxCells cells, so as many squares.
            for cell in cells {
                let corner = cell.square, square = MapStoreSquare.topo(south: corner.south, west: corner.west)
                guard asked.insert(square).inserted else { continue }
                squares[square] = await Self.opened(square, from: topo)
                guard !Task.isCancelled else { return }
            }
            let found = cells.compactMap { cell -> (cell: WorldTrailNet.Cell, square: WorldTopoSquare)? in
                let corner = cell.square
                return squares[MapStoreSquare.topo(south: corner.south, west: corner.west)].map { (cell, $0) }
            }
            let net = await Task.detached(priority: .utility) {
                WorldTrailNet(cells: found.compactMap { entry in
                    entry.square.mapLines(inCell: entry.cell.number).map { (entry.cell, $0) }
                })
            }.value
            guard !Task.isCancelled else { return }
            held = Set(found.map(\.cell))
            guard !(net.isEmpty && trails.net.isEmpty) else { continue }
            trails = WornTrailsRequest(net: net, stamp: trails.stamp &+ 1)
        }
    }

    /// The square kept for `square`; in a debug build, the screenshot hook's own first.
    private static func opened(_ square: MapStoreSquare, from topo: MapStoreTopoKeeper) async -> WorldTopoSquare? {
        #if DEBUG
        if let staged = WorldTrailTestScenes.square(square) { return staged }
        #endif
        return await topo.square(square)
    }
}
