import Foundation
import WorldMapStore

/// Whether Home draws hiking trails (heights build plan, step 12): stitches where a trail is not walked yet, worn
/// dirt where it is.
///
/// Off, no topographic square is opened for the map, no walk is matched to a trail and Home draws what it drew before.
/// On, trails still show only where a topographic square is already on the iPhone (``MapStoreTopoKeeper``, which has
/// its own switch, ``WatchTopoFeature``): this never asks for one, so an iPhone with no Fernlet watch app paired has
/// no square and shows no trail. On in shipping builds since 2027-01-01 (the owner's word), ahead of its phone check.
nonisolated enum WorldTrailsFeature {
    /// What every shipping build does. This constant is the whole Release answer.
    static let isOnInShippingBuilds = true

    #if DEBUG
    /// The launch argument that turns trails on in a debug build.
    static let launchArgument = "-worldTrailsOn"

    /// A test's own answer, for the task it is set in and no other.
    @TaskLocal static var testOverride: Bool?

    /// Whether Home draws trails here.
    static var isOn: Bool {
        testOverride ?? (isOnInShippingBuilds || ProcessInfo.processInfo.arguments.contains(launchArgument))
    }
    #else
    /// Whether Home draws trails here.
    static var isOn: Bool { isOnInShippingBuilds }
    #endif
}

/// The trails a worn-ways update works from: the pieces round Home's view and the land files whose parks decide
/// which of them show over the fog.
nonisolated struct WornTrailsRequest: Sendable {
    /// The trails round the view.
    var net = WorldTrailNet.none
    /// The downloaded land files, for their parks; none in a decoy.
    var land: [WorldLandRegion] = []
    /// Which reading of the trails this is (``WorldTrailsModel/stamp``).
    var stamp = 0

    /// No trails.
    static let none = WornTrailsRequest()
}

/// What Home draws of the hiking trails (heights build plan, section 6b). Walked pieces are worn dirt along the trail's
/// real line, under the fog. Pieces not walked yet are stitches: over the fog inside a park, under it elsewhere, so
/// outside a park they show on cleared ground only. Zoomed out a step, only long trails keep their stitches.
nonisolated struct WornHikingTrails: Sendable {
    /// The walked stretches by level (`WornLevel/rawValue`).
    var walkedByLevel: [[WorldRoadPiece]] = Array(repeating: [], count: WornLevel.allCases.count)
    /// The stretches not walked yet inside a park, drawn over the fog; and those of long trails alone.
    var parkStitches: [WorldRoadPiece] = []
    var longParkStitches: [WorldRoadPiece] = []
    /// The stretches not walked yet outside every park, drawn under the fog; and those of long trails alone.
    var groundStitches: [WorldRoadPiece] = []
    var longGroundStitches: [WorldRoadPiece] = []
    /// The cells a walked stretch runs through, and the cells beside them: there the person's own line is not worn in
    /// as a footpath and a saved line is not drawn, since the trail shows the walk.
    var walkedCells: Set<HexCell> = []
    /// A hash of the walked stretches, for the map widget's stamp.
    var contentHash = 0

    /// No trails.
    static let none = WornHikingTrails()

    /// Whether nothing of a trail draws.
    var isEmpty: Bool {
        parkStitches.isEmpty && groundStitches.isEmpty && walkedByLevel.allSatisfy(\.isEmpty)
    }
}

/// Works out ``WornHikingTrails`` (off the main actor; pure, so the rules are tested directly).
nonisolated enum WornHikingTrailsBuilder {
    /// One stretch of one trail line: pieces that follow each other and draw alike.
    private struct Run {
        var way: Int
        /// The worn level; nil for a stretch not walked yet.
        var level: WornLevel?
        var isLong: Bool
        var isInPark: Bool
        var points: [GeoPoint]
        /// Whether the stretch before it, or after it, on the same trail line is walked.
        var followsWalked = false, precedesWalked = false
    }

    /// The trails of `request` as `steps` wore them. Bounded: the net's pieces (``WorldTrailNet/maxPieces``).
    static func make(_ request: WornTrailsRequest, steps: WorldTrailSteps) -> WornHikingTrails {
        guard !request.net.isEmpty else { return .none }
        let parks = WorldParkIndex(regions: request.land)
        let walks = WorldTrailWear.walks(along: request.net, in: steps)
        var runs: [Run] = []
        for (piece, count) in zip(request.net.pieces, walks) {
            let level = WorldTrailWear.level(forWalks: count)
            let isInPark = !parks.isEmpty && parks.contains(piece.points[piece.points.count / 2])
            if var last = runs.last, last.way == piece.way, last.level == level, last.isInPark == isInPark {
                last.points += piece.points.dropFirst()
                runs[runs.count - 1] = last
                continue
            }
            var run = Run(way: piece.way, level: level, isLong: piece.isLong, isInPark: isInPark, points: piece.points)
            if let last = runs.last, last.way == piece.way {
                run.followsWalked = last.level != nil
                runs[runs.count - 1].precedesWalked = level != nil
            }
            runs.append(run)
        }
        return drawing(of: runs)
    }

    /// The drawing of `runs`. Bounded: the runs.
    private static func drawing(of runs: [Run]) -> WornHikingTrails {
        var trails = WornHikingTrails()
        for run in runs {
            if let level = run.level {
                trails.walkedByLevel[level.rawValue] += pieces(run.points)
                let cells = WornFootpaths.cells(along: run.points)
                trails.walkedCells.formUnion(cells)
                for cell in cells { trails.walkedCells.formUnion(MercatorHexGrid.neighbours(of: cell)) }
                trails.contentHash = trails.contentHash &+ cells.count &* (level.rawValue + 1)
                continue
            }
            let stitched = pieces(stitches(of: run))
            if run.isInPark {
                trails.parkStitches += stitched
                if run.isLong { trails.longParkStitches += stitched }
            } else {
                trails.groundStitches += stitched
                if run.isLong { trails.longGroundStitches += stitched }
            }
        }
        return trails
    }

    /// `run`'s line, with the join's gap left where it meets a walked stretch (round 2 pick 19).
    private static func stitches(of run: Run) -> [GeoPoint] {
        var points = run.points
        if run.followsWalked {
            points = WorldTrailWear.trimmed(points, fromStart: WorldTrailWear.joinGapMetres) ?? []
        }
        if run.precedesWalked {
            points = (WorldTrailWear.trimmed(points.reversed(), fromStart: WorldTrailWear.joinGapMetres) ?? []).reversed()
        }
        return points
    }

    /// The line through `points` as drawn pieces of at most ``WornWaysDrawing/maxPiecePoints`` that share their ends.
    private static func pieces(_ points: [GeoPoint]) -> [WorldRoadPiece] {
        let units = points.map { WebMercator.unit($0) }
        return WornWaysBuilder.chunks(units.map { (x: $0.x, y: $0.y) }, level: .one).map(\.line)
    }
}
