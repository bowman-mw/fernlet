import Foundation
import WorldMapStore

// The hiking trails' DEBUG screenshot hooks (heights build plan, step 12), beside the height look's own
// (`UITestSupport+WorldHeights.swift`). `FERNLET_UI_TEST_WORLD_TOPO=<folder>` hands Home every topographic square
// (`*.fwt`, FWT1) in a folder of this Mac, or on a phone in a folder of the app's own (no leading slash), as if the
// phone had downloaded them. `FERNLET_UI_TEST_WORLD_HOME=trails` then walks the long trails round the map's middle:
// often near it, a few times farther out, once beyond, with that ground drawn clear. The launch argument
// `-worldTrailsOn` turns trails themselves on. Nothing is fetched, in memory only, never written. Absent in Release.

/// DEBUG screenshots of hiking trails: staged squares, and staged walks along the trails round a place.
enum WorldTrailTestScenes {
    /// How far from the middle a trail is walked 16 times, 6 times and once, in metres.
    static let rings: [(metres: Double, passes: Int)] = [(700, 16), (1_400, 6), (2_200, 1)]

    /// Whether the staged walks show (asked for, and not a decoy).
    static func isOn(decoy: Bool) -> Bool { UITestSupport.worldHomeScenes.contains("trails") && !decoy }

    #if DEBUG
    /// The squares in the folder `FERNLET_UI_TEST_WORLD_TOPO` names, read once. Bounded: the folder's first 8 files.
    private static let staged: [MapStoreSquare: WorldTopoSquare] = {
        guard let asked = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_WORLD_TOPO"], !asked.isEmpty else { return [:] }
        let folder = asked.hasPrefix("/") ? asked : NSHomeDirectory() + "/" + asked
        guard let names = FileManager.default.enumerator(atPath: folder)?.allObjects as? [String] else { return [:] }
        var squares: [MapStoreSquare: WorldTopoSquare] = [:]
        for name in names.filter({ $0.hasSuffix(".fwt") }).sorted().prefix(8) {
            guard let data = FileManager.default.contents(atPath: folder + "/" + name) else { continue }
            do {
                let square = try WorldTopoSquare(data: data)
                squares[MapStoreSquare.topo(south: square.south, west: square.west)] = square
            } catch {
                continue
            }
        }
        return squares
    }()

    /// The staged square for `square`, or nil.
    static func square(_ square: MapStoreSquare) -> WorldTopoSquare? { staged[square] }
    #endif

    /// The worn ways of `trails` with the long trails round `here` walked as ``rings`` say, and the cells to draw
    /// clear; nil when the scene is off or there is no trail. Bounded: the net's pieces, at most 16 passes each.
    static func scene(_ trails: WornTrailsRequest, around here: GeoPoint, today: UInt16,
                      decoy: Bool) -> (drawing: WornWaysDrawing, cleared: Set<HexCell>)? {
        guard isOn(decoy: decoy), !trails.net.isEmpty else { return nil }
        var index = WornFootpathIndex(keepsSteps: true)
        var cleared = Set<HexCell>()
        for piece in trails.net.pieces where piece.isLong {
            let away = piece.points[piece.points.count / 2].distance(to: here)
            guard let ring = rings.first(where: { away <= $0.metres }) else { continue }
            for pass in 0..<ring.passes { index.add(UUID(), day: today &- UInt16(ring.passes - pass), line: piece.points) }
            cleared.formUnion(WornFootpaths.cells(along: piece.points))
        }
        let drawing = WornWaysBuilder.make(index: index, ways: [:], today: today, trails: [], trailStamp: -3,
                                           generation: 1_000 &+ trails.stamp, hiking: trails)
        return (drawing, Set(cleared.flatMap { [$0] + MercatorHexGrid.neighbours(of: $0) }))
    }
}
