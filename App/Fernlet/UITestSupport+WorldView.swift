import SwiftUI
import WorldMapStore

// The world view's DEBUG hook (round 7, lane explore-ui): `FERNLET_UI_TEST_WORLD_VIEW=world` or `=city` opens
// the full-screen world view, `=preview` the passport's small world map on a page, for screenshots. It is the
// only way in until the passport's page 2 wires the preview. Under the demo seed
// (`FERNLET_UI_TEST_SEED_DEMO=1`) it shows an in-memory demo passport and fog (home Portland, four cities,
// three countries), never written anywhere; without it, the person's own. Absent in Release.

extension UITestSupport {
    #if DEBUG
    /// The world view screen to open at launch (`FERNLET_UI_TEST_WORLD_VIEW`: `world`, `city` or `preview`), or nil.
    static var worldViewScreen: String? { ProcessInfo.processInfo.environment["FERNLET_UI_TEST_WORLD_VIEW"] }

    /// `FERNLET_UI_TEST_WORLD_RIVERS=<path>`: a region file `Scripts/map-store/build_world_region.py` made, under the name
    /// it gave it (n080w250-10.pack), drawn on Home and the demo world view as if downloaded.
    static var worldViewRivers: [WorldMapRegion] {
        guard let path = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_WORLD_RIVERS"],
              let data = FileManager.default.contents(atPath: path),
              let name = path.split(separator: "/").last?.wholeMatch(of: /([ns])(\d{3})([ew])(\d{3})-10\.pack/),
              let south = Int(name.2), let west = Int(name.4) else { return [] }
        let square = MapStoreSquare(layer: .world, south: name.1 == "n" ? south : -south, west: name.3 == "e" ? west : -west, side: 10)
        return WorldMapRegion(data: data, square: square).map { [$0] } ?? []
    }
    #else
    static var worldViewScreen: String? { nil }
    #endif
}

#if DEBUG
extension View {
    /// Opens the world map the DEBUG hook asks for, once the root appears.
    func worldAtlasMapHook(store: FernletStore) -> some View {
        modifier(WorldAtlasMapHook(store: store))
    }
}

/// The screens the hook opens (test tokens).
enum WorldAtlasMapDebugScreen: String, Identifiable {
    /// World, on home (Portland in the demo): `ex-world`.
    case world
    /// City over Oregon ("Oregon · United States"): `ex-world-zoom`.
    case city
    /// State over Portland, with the demo walks' crossed roads: the world view's road shot.
    case state
    /// The passport's small world map (`ps-world`), which opens the world view.
    case preview
    /// State, City and closer over the Willamette Valley, for the river tiles.
    case riversState, riversCity, riversClose
    /// State and City over the demo walk (`FERNLET_UI_TEST_ROADS`), for the crossed roads.
    case roadsState, roadsCity
    /// Country over the south-east US, with flights: the world view's flight marks and labels (demo seed only).
    case flights

    var id: String { rawValue }

    /// The level it opens at.
    var level: AtlasZoomLevel {
        switch self {
        case .city: .city
        case .state, .riversState, .roadsState: .state
        case .riversCity, .riversClose, .roadsCity: .city
        case .flights: .country
        case .world, .preview: .world
        }
    }
    /// Where it opens: the mockup's closest-zoom view south of the Columbia, Portland, or home.
    var centre: GeoPoint? {
        switch self {
        case .city: GeoPoint(45.42, -122.63)
        case .state: GeoPoint(45.6, -122.6)
        case .flights: GeoPoint(34.5, -82)
        case .riversState, .riversCity: GeoPoint(44.6, -123.1)
        case .riversClose: GeoPoint(44.63, -123.1)
        case .roadsState, .roadsCity: WorldRoadTestScenes.corners[1]
        case .world, .preview: nil
        }
    }
}

/// Presents the requested world map over the root, after the launch settles.
private struct WorldAtlasMapHook: ViewModifier {
    let store: FernletStore
    @State private var screen: WorldAtlasMapDebugScreen?

    func body(content: Content) -> some View {
        content
            .task {
                let regions = UITestSupport.worldViewRivers
                if !regions.isEmpty { store.worldFog.atlas.mapRegions = regions }
                let land = UITestSupport.worldViewLand
                if !land.isEmpty { store.worldFog.atlas.mapLand = land }
                guard screen == nil, let raw = UITestSupport.worldViewScreen,
                      let wanted = WorldAtlasMapDebugScreen(rawValue: raw) else { return }
                do {
                    try await Task.sleep(for: .seconds(1.5))
                    store.worldFog.atlas.beginOpening()
                    // Bounded: ten seconds at most.
                    for _ in 0..<40 where store.worldFog.atlas.isOpeningAtlas {
                        try await Task.sleep(for: .seconds(0.25))
                    }
                } catch {
                    return
                }
                // Again: the phone's own shelf may have answered since.
                if !land.isEmpty { store.worldFog.atlas.mapLand = land }
                screen = wanted
            }
            .fullScreenCover(item: $screen) { wanted in
                let shore = store.worldFog.atlas.layeredShore.map { WorldDrawnShore(base: $0, regions: UITestSupport.worldViewRivers) }
                let source: WorldAtlasMapView.Source = UITestSupport.shouldSeedDemoContent
                    ? .content(wanted == .flights ? WorldAtlasMapDemo.flightContent(atlas: store.worldFog.atlas.openedAtlas,
                                                                                    airports: store.worldLocation.flights.airportsShelf.pack(),
                                                                                    shore: shore)
                        : WorldAtlasMapDemo.content(atlas: store.worldFog.atlas.openedAtlas, shore: shore,
                                                    heights: WorldHeightsFeature.isOn ? store.worldFog.atlas.openedHeights : nil,
                                                    land: WorldViewLandFiles.live(store.worldFog.atlas)))
                    : .store(store)
                WorldAtlasMapDebugHost(source: source, screen: wanted) { screen = nil }
            }
    }
}

/// The hook's host: the world view itself, or the passport's small world map on a page, whose tap opens it.
struct WorldAtlasMapDebugHost: View {
    let source: WorldAtlasMapView.Source
    let screen: WorldAtlasMapDebugScreen
    let onClose: () -> Void
    @State private var opened = false

    var body: some View {
        if screen == .preview && !opened {
            WorldAtlasPreview(source: source) { opened = true }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(WorldPageBackground().ignoresSafeArea())
        } else {
            WorldYourWorldPage(source: source, initialLevel: UITestSupport.worldViewLevel ?? screen.level,
                               initialZoom: UITestSupport.worldViewZoom,
                               initialCentre: UITestSupport.worldViewPlace ?? screen.centre,
                               onBack: { if screen == .preview { opened = false } else { onClose() } }, onClose: onClose)
        }
    }
}

/// The demo passport and fog for the world map's screenshots, in memory only: Portland (home), Seattle,
/// Vancouver and Tokyo found, with walks and patches around Portland and small patches in the others.
enum WorldAtlasMapDemo {
    /// The four demo cities' points.
    static let cityPoints = [GeoPoint(45.5152, -122.6784), GeoPoint(47.6062, -122.3321), GeoPoint(49.2827, -123.1207),
                             GeoPoint(35.6762, 139.6503)]
    /// Patches: centre and radius in metres (two in Portland, as the closest-zoom drawing's).
    static let patches: [(GeoPoint, Double)] = [
        (GeoPoint(45.515, -122.625), 9_000), (GeoPoint(45.525, -122.68), 5_500), (GeoPoint(47.61, -122.33), 4_000),
        (GeoPoint(49.28, -123.12), 4_000), (GeoPoint(35.68, 139.65), 5_000), (GeoPoint(44.6, -123.2), 16_000)
    ]
    /// Walks out of Portland (the drawing's trails).
    static let trails: [[GeoPoint]] = [
        [GeoPoint(45.535, -122.71), GeoPoint(45.56, -122.75), GeoPoint(45.59, -122.79), GeoPoint(45.62, -122.82)],
        [GeoPoint(45.545, -122.55), GeoPoint(45.54, -122.4), GeoPoint(45.545, -122.25), GeoPoint(45.576, -122.116)],
        [GeoPoint(45.51, -122.715), GeoPoint(45.525, -122.68), GeoPoint(45.515, -122.625)]
    ]

    /// The demo content over `atlas` (nil: the sea alone), its hexes drawn from `shore`.
    /// With a place to open over (`FERNLET_UI_TEST_WORLD_AT`), the height look's demo fog is lifted too.
    static func content(atlas: WorldAtlas?, shore: (any WorldShoreReading)? = nil,
                        heights: WorldHeightOverview? = nil, land: WorldViewLandFiles? = nil) -> WorldViewContent {
        let cities = cityPoints.compactMap { atlas?.city(at: $0) }
        let pins = cities.map { WorldViewCityPin(city: $0, name: WorldViewNames.city($0)) }
        let place = UITestSupport.worldViewPlace
        let cells = place == nil ? fogCells() : fogCells() + WorldHeightsDemo.fogCells(around: place)
        return WorldViewContent(atlas: atlas, pins: pins, cityCount: pins.count,
                                countryCount: Set(cities.map(\.countryCode)).count, liftedCells: cells,
                                start: cityPoints.first, shore: shore, rivers: UITestSupport.worldViewRivers,
                                roads: atlas.map { WorldDrawnRoads(atlas: $0, regions: UITestSupport.worldViewRivers) },
                                heights: heights, land: land, highPoints: { WorldHeightShelf.highPoints() })
    }

    /// The airports of the demo flights: found ones first, then the ones only flown through.
    static let flightAirports: [(code: String, point: GeoPoint, found: Bool)] = [
        ("ATL", GeoPoint(33.6407, -84.4277), true), ("PNS", GeoPoint(30.4734, -87.1866), true),
        ("TUL", GeoPoint(36.1984, -95.8881), false), ("PIT", GeoPoint(40.4915, -80.2329), false),
        ("ALB", GeoPoint(42.7483, -73.8017), false), ("FAY", GeoPoint(34.9912, -78.8803), false),
        ("JAX", GeoPoint(30.4941, -81.6879), false), ("BOS", GeoPoint(42.3656, -71.0096), false)
    ]

    /// Atlanta and Pensacola found, with their airports, and a flight from Atlanta to each airport: the owner's
    /// 2026-11-02 view of the map. The last two (Jacksonville, Boston) are still to come, so they draw as planned
    /// and stay out of the plate's count. Bounded: fixed lists.
    static func flightContent(atlas: WorldAtlas?, airports: WorldAirports?, shore: (any WorldShoreReading)? = nil) -> WorldViewContent {
        let places = [GeoPoint(33.749, -84.388), GeoPoint(30.4213, -87.2169)]
        let cities = places.compactMap { atlas?.city(at: $0) }
        let cells = places.flatMap { MercatorHexGrid.cells(around: $0, within: 4_000) }
        let marks = flightAirports.map { airport -> WorldFlightAirportMark in
            let unit = WebMercator.unit(airport.point)
            return WorldFlightAirportMark(code: airport.code, name: airport.code, mercator: CGPoint(x: unit.x, y: unit.y))
        }
        let planned: Set<String> = ["JAX", "BOS"]
        let arcs = flightAirports.dropFirst().map { airport -> WorldFlightArc in
            WorldFlightArc(route: WorldFlightRoute("ATL", airport.code), from: "ATL", to: airport.code, fromName: "ATL",
                           toName: airport.code, flights: 1, allImported: false, kilometres: 0,
                           path: WorldFlightArcs.mercatorPath(from: flightAirports[0].point, to: airport.point),
                           isPlanned: planned.contains(airport.code))
        }
        let found = zip(flightAirports, marks).filter { $0.0.found }.map(\.1)
        let rings = zip(flightAirports, marks).filter { !$0.0.found }.map(\.1)
        let grounds = found.compactMap { airports?.airport(code: $0.code) }
        let flights = WorldFlightMap(arcs: arcs, rings: rings, found: found, airportCount: found.count,
                                     flightCount: arcs.filter { !$0.isPlanned }.count,
                                     grounds: grounds)
        return WorldViewContent(atlas: atlas, pins: cities.map { WorldViewCityPin(city: $0, name: WorldViewNames.city($0)) },
                                cityCount: cities.count, countryCount: 1, liftedCells: cells, start: places.first, flights: flights,
                                shore: shore)
    }

    /// One fog cell every 1.2 km over each patch, and along each walk the cells a walk lifts (50 m round a point
    /// every 25 m, so the walks cross the major roads they meet). Bounded: fixed lists.
    static func fogCells() -> [HexCell] {
        var cells = Set<HexCell>()
        let walk = UITestSupport.roadsDemo ? WorldRoadTestScenes.corners : []
        for (centre, radius) in patches + walk.prefix(1).map({ _ in (walk[1], 16_000) }) {
            let steps = Int(radius / 1_200)
            for north in -steps...steps {
                for east in -steps...steps where Double(north * north + east * east) * 1_440_000 <= radius * radius {
                    cells.insert(MercatorHexGrid.cell(containing: centre.offset(east: Double(east) * 1_200,
                                                                                north: Double(north) * 1_200)))
                }
            }
        }
        for trail in trails + [walk] {
            for (from, to) in zip(trail, trail.dropFirst()) {
                let pieces = min(max(Int(from.distance(to: to) / 25), 1), 2_000)
                for piece in 0...pieces {
                    let t = Double(piece) / Double(pieces)
                    let point = GeoPoint(from.latitude + (to.latitude - from.latitude) * t,
                                         from.longitude + (to.longitude - from.longitude) * t)
                    cells.formUnion(MercatorHexGrid.cells(around: point, within: WorldFogKeeper.liftRadius))
                }
            }
        }
        return Array(cells)
    }
}
#else
extension View {
    /// The world map's DEBUG hook: nothing in Release.
    func worldAtlasMapHook(store: FernletStore) -> some View { self }
}
#endif
