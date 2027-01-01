import Foundation
import WorldMapStore

// The height look's DEBUG screenshot hook (heights build plan, step 4), on top of the world view's own
// (`FERNLET_UI_TEST_WORLD_VIEW`, under the demo seed): `FERNLET_UI_TEST_WORLD_AT=<latitude>,<longitude>` opens the
// hooked world view over that place and `FERNLET_UI_TEST_WORLD_LEVEL=<world|country|state|city>` at that level, with
// demo fog lifted round the place and round the towns and along the trips the approved pictures drew, so found and
// fogged land sit side by side.
// `FERNLET_UI_TEST_WORLD_ZOOM=<0 to 4.8>` goes to that place on the free zoom instead of a level, and
// `FERNLET_UI_TEST_WORLD_FOUND=<metres>` lifts the fog that far round it.
// `FERNLET_UI_TEST_WORLD_LAND=<folder>` hands the map every land file (`*.pack`, FWL1) in a folder of this Mac, or on a
// phone in a folder of the app's own (no leading slash, such as `tmp/land`), as if the phone had downloaded them (step 7).
// Home's map reads the same files (step 8), and with no `FERNLET_UI_TEST_WORLD_VIEW` it is Home that `..._WORLD_AT` moves:
// its map goes to that place and stays, wherever the phone is (`FERNLET_UI_TEST_EXPLORE_DISTANCE` sets how far out).
// `FERNLET_UI_TEST_WORLD_ALTITUDE=<metres>` with it is how high the person stands there, for the farther zoom from high ground.
// Nothing is fetched. The launch argument `-worldHeightsOn` turns the look itself on, and `-worldPeaksOn` Home's
// peaks and park names (step 9). In memory only, never written.
// Absent in Release.

extension UITestSupport {
    #if DEBUG
    /// Where Home's map goes and stays (`FERNLET_UI_TEST_WORLD_AT` with no hooked world view); nil to follow the person.
    static var homeMapPlace: GeoPoint? { worldViewScreen == nil ? worldViewPlace : nil }
    /// How high the person stands there, in metres above the sea (`FERNLET_UI_TEST_WORLD_ALTITUDE`), for Home's zoom from
    /// high ground; nil for the phone's own reading.
    static var homeAltitude: Double? { ProcessInfo.processInfo.environment["FERNLET_UI_TEST_WORLD_ALTITUDE"].flatMap { Double($0) } }
    #else
    static var homeMapPlace: GeoPoint? { nil }
    static var homeAltitude: Double? { nil }
    #endif
}

#if DEBUG
extension UITestSupport {
    /// Where the hooked world view opens (`FERNLET_UI_TEST_WORLD_AT`), or nil for the hooked screen's own place.
    static var worldViewPlace: GeoPoint? {
        guard let raw = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_WORLD_AT"] else { return nil }
        let parts = raw.split(separator: ",").compactMap { Double($0) }
        guard parts.count == 2 else { return nil }
        let point = GeoPoint(parts[0], parts[1])
        return point.isValid ? point : nil
    }

    /// The level the hooked world view opens at (`FERNLET_UI_TEST_WORLD_LEVEL`), or nil for the hooked screen's own.
    static var worldViewLevel: AtlasZoomLevel? {
        ProcessInfo.processInfo.environment["FERNLET_UI_TEST_WORLD_LEVEL"].flatMap { AtlasZoomLevel(rawValue: $0) }
    }

    /// Where on the free zoom the hooked world view opens (`FERNLET_UI_TEST_WORLD_ZOOM`), or nil for its level's own.
    static var worldViewZoom: Double? {
        ProcessInfo.processInfo.environment["FERNLET_UI_TEST_WORLD_ZOOM"].flatMap { Double($0) }
    }

    /// How far round its place the hooked world view's fog is lifted, in metres (`FERNLET_UI_TEST_WORLD_FOUND`, at most
    /// 13 km, which it is without it).
    static var worldViewFoundRadius: Double {
        let asked = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_WORLD_FOUND"].flatMap { Double($0) }
        return min(max(asked ?? 13_000, 0), 13_000)
    }

    /// The land files in the folder `FERNLET_UI_TEST_WORLD_LAND` names, none without it. One that will not read is left
    /// out. Bounded: the folder's first 20 files.
    static var worldViewLand: [WorldLandRegion] {
        guard let asked = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_WORLD_LAND"], !asked.isEmpty else { return [] }
        let folder = asked.hasPrefix("/") ? asked : NSHomeDirectory() + "/" + asked
        guard let names = FileManager.default.enumerator(atPath: folder)?.allObjects as? [String] else { return [] }
        return names.filter { $0.hasSuffix(".pack") }.sorted().prefix(20).compactMap { name in
            guard let data = FileManager.default.contents(atPath: folder + "/" + name) else { return nil }
            do { return try WorldLandRegion(data: data) } catch { return nil }
        }
    }
}

/// The demo fog for the height look's screenshots.
enum WorldHeightsDemo {
    /// The towns the approved World and Country pictures show as found, with how far round them (metres).
    static let spots: [(GeoPoint, Double)] = [
        (GeoPoint(40.38, -105.52), 60_000), (GeoPoint(37.69, -97.34), 40_000), (GeoPoint(43.81, -91.25), 40_000),
        (GeoPoint(47.61, -122.33), 60_000), (GeoPoint(41.88, -87.63), 50_000), (GeoPoint(19.43, -99.13), 60_000),
        (GeoPoint(-33.45, -70.65), 80_000), (GeoPoint(-12.05, -77.04), 80_000), (GeoPoint(47.37, 8.54), 40_000),
        (GeoPoint(48.86, 2.35), 40_000), (GeoPoint(41.9, 12.5), 40_000), (GeoPoint(40.42, -3.7), 40_000),
        (GeoPoint(59.91, 10.75), 40_000), (GeoPoint(27.7, 85.32), 90_000), (GeoPoint(35.7, 139.7), 80_000),
        (GeoPoint(-3.07, 37.35), 80_000)
    ]
    /// The trips the approved pictures show as found lines.
    static let trips: [[GeoPoint]] = [
        [GeoPoint(40.38, -105.52), GeoPoint(39.74, -104.99), GeoPoint(39.3, -101.0), GeoPoint(37.69, -97.34),
         GeoPoint(39.1, -94.58), GeoPoint(41.6, -93.6), GeoPoint(43.81, -91.25)],
        [GeoPoint(39.74, -104.99), GeoPoint(39.6, -106.4), GeoPoint(39.07, -108.55), GeoPoint(40.76, -111.89)],
        [GeoPoint(39.74, -104.99), GeoPoint(35.69, -105.94)],
        [GeoPoint(47.37, 8.54), GeoPoint(46.69, 7.86), GeoPoint(46.02, 7.75)],
        [GeoPoint(47.37, 8.54), GeoPoint(47.27, 11.39), GeoPoint(41.9, 12.5)], [GeoPoint(48.86, 2.35), GeoPoint(47.37, 8.54)]
    ]

    /// The lifted cells: every kilometre along each trip; round `place` every 300 m out to 13 km or
    /// ``UITestSupport/worldViewFoundRadius`` (finer than the closest hexes); and, when the view opens at World or Country, every 5 km over each spot (from State in
    /// that spacing would show as a dotted patch). Bounded: fixed lists, 2,000 points a leg.
    static func fogCells(around place: GeoPoint?) -> [HexCell] {
        var cells = Set<HexCell>()
        let near = place.map { [($0, UITestSupport.worldViewFoundRadius, 300.0)] } ?? []
        let far = (UITestSupport.worldViewLevel ?? .city) <= .country ? spots.map { ($0.0, $0.1, 5_000.0) } : []
        for (centre, radius, step) in far + near {
            let steps = Int(radius / step)
            for north in -steps...steps {
                for east in -steps...steps where Double(north * north + east * east) * step * step <= radius * radius {
                    cells.insert(MercatorHexGrid.cell(containing: centre.offset(east: Double(east) * step, north: Double(north) * step)))
                }
            }
        }
        for trip in trips {
            for (from, to) in zip(trip, trip.dropFirst()) {
                let pieces = min(max(Int(from.distance(to: to) / 1_000), 1), 2_000)
                for piece in 0...pieces {
                    let along = Double(piece) / Double(pieces)
                    cells.insert(MercatorHexGrid.cell(containing: GeoPoint(from.latitude + (to.latitude - from.latitude) * along,
                                                                           from.longitude + (to.longitude - from.longitude) * along)))
                }
            }
        }
        return Array(cells)
    }
}
#endif
