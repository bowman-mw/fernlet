import FernletDomainModel
import Foundation
import WorldMapStore

/// What the world view draws, read once when it opens: the bundled atlas and shore mask, the person's discovered cities
/// and counts from the sealed passport, the lifted fog, and where to open.
///
/// Everything comes from the passport (`store.worldFog.atlas.book`) and the fog history; a decoy shows an
/// empty book and no lifted fog, so its world view has no cities and no uncovered hexes (the atlas's land and
/// sea are public data that ships in the app). Nothing here is written anywhere.
nonisolated struct WorldViewContent: Sendable {
    /// The bundled atlas, or nil when the pack is missing (the view then shows only the sea).
    var atlas: WorldAtlas?
    /// The discovered cities.
    var pins: [WorldViewCityPin]
    /// How many cities the passport keeps.
    var cityCount: Int
    /// How many countries the passport keeps.
    var countryCount: Int
    /// The lifted fog cells (none in a decoy).
    var liftedCells: [HexCell]
    /// Where the view opens: the person's first home, else their latest fix, else nil (0°, 0°).
    var start: GeoPoint?
    /// The flights' arcs, the airports' marks and the plate's counts (World-Airports-Spec §8; none in a decoy,
    /// and none in fixed demo content unless it carries flights).
    var flights = WorldFlightMap.none
    /// The fine land and water its hexes draw (`WorldDrawnShore`), or nil to draw the atlas's land.
    var shore: (any WorldShoreReading)?
    /// The frequent-road counter (owner 2026-11-15, call 4: long roads show on Your world), and today's `WornDay`
    /// for fading; empty in a decoy and while "Show worn paths" is off.
    var wornWays: [WornWayKey: WornTally] = [:]
    var wornToday: UInt16 = 0

    /// The downloaded regions' rivers and small lakes (owner 2026-12-27), none until the person chose "Download maps".
    /// Only the picture reads them: the passport and the lines keep to the bundled map.
    var rivers: [WorldMapRegion] = []
    /// The major roads it may draw (`WorldDrawnRoads`), or nil for the atlas's own.
    var roads: WorldDrawnRoads?
    /// The bundled heights overview its land is coloured and shaded from, or nil to draw the land as it always was
    /// (``WorldHeightsFeature`` off, or no pack). Public data that ships in the app, so a decoy draws from it too.
    var heights: WorldHeightOverview?
    /// The downloaded land files with the heights read from them, for the closest zooms' slopes and the parks;
    /// nil with none on the phone, in a decoy, and with ``WorldHeightsFeature`` off. Only the picture reads them.
    var land: WorldViewLandFiles?
    /// Reads the list of each state's highest peak, off the main actor; nil with ``WorldHeightsFeature`` off, or no list.
    /// Public data that ships in the app, so a decoy shows the same peaks.
    var highPoints: @Sendable () -> WorldHighPoints? = { nil }

    /// Nothing at all: no atlas, no cities, no fog.
    static let empty = WorldViewContent(atlas: nil, pins: [], cityCount: 0, countryCount: 0, liftedCells: [], start: nil)

    /// The content for `book` and `cells` over `atlas`: each city the book keeps that the atlas knows, named
    /// in the app's language, and the book's flights drawn between `airports`' points (``WorldFlightMap/live(book:airports:)``).
    /// Bounded: at most the book's own cap on cities.
    static func make(atlas: WorldAtlas?, book: PassportBook, cells: [HexCell], start: GeoPoint?,
                     airports: WorldAirports? = nil) -> WorldViewContent {
        let tokens = book.visits(of: .city).keys.sorted().prefix(WorldViewCluster.maxPins)
        let pins = tokens.compactMap { token in
            atlas?.city(token: token).map { WorldViewCityPin(city: $0, name: WorldViewNames.city($0)) }
        }
        return WorldViewContent(atlas: atlas, pins: pins, cityCount: book.count(of: .city),
                                countryCount: book.count(of: .country),
                                liftedCells: Array(cells.prefix(WorldViewHexGrid.maxLiftedCells)), start: start,
                                flights: WorldFlightMap.live(book: book, airports: airports))
    }
}

extension WorldViewContent {
    /// The person's world view from the store: the passport the screens show (empty in a decoy), the lifted
    /// fog (none in a decoy), and their first home (the latest fix in a decoy or with no home). The bundled airport
    /// list is opened only when the book holds a flight or an airport (a decoy's empty book never opens it).
    @MainActor
    static func live(store: FernletStore) -> WorldViewContent {
        let fog = store.worldFog
        let decoy = fog.isDecoy
        let home = decoy ? nil : store.worldHomes.homes.first { $0.kind == .home }?.point
        let book = fog.atlas.book
        let flown = !book.flights.isEmpty || book.count(of: .airport) > 0
        var content = make(atlas: fog.atlas.openedAtlas, book: book, cells: decoy ? [] : Array(fog.visibleCells),
                           start: home ?? store.worldLocation.latest?.point,
                           airports: flown ? store.worldLocation.flights.airportsShelf.pack() : nil)
        content.shore = fog.atlas.drawnShore
        content.rivers = fog.atlas.mapRegions
        content.roads = fog.atlas.drawnRoads
        content.heights = WorldHeightsFeature.isOn ? fog.atlas.openedHeights : nil
        content.land = WorldViewLandFiles.live(fog.atlas)
        content.highPoints = { WorldHeightShelf.highPoints() }
        content.wornWays = decoy ? [:] : store.wornYourWorldTallies()
        content.wornToday = WornDay.number(for: Date())
        return content
    }
}

/// The world view's display names from the atlas's data: a city's and a region's names in the app's language
/// (the pack carries English and Spanish), and a country's name from the system's own region names.
nonisolated enum WorldViewNames {
    /// The app's language.
    static var language: FernletLanguage { FernletLanguage.app }

    /// `names` in the app's language, English where the source has no translation.
    static func pick(_ names: AtlasCityNames, in language: FernletLanguage = language) -> String {
        switch language {
        case .spanish: names.spanish.isEmpty ? names.english : names.spanish
        case .french: names.french.isEmpty ? names.english : names.french
        case .english, .german, .chinese, .vietnamese, .portuguese: names.english
        }
    }

    /// A city's name in the app's language.
    static func city(_ city: AtlasCity) -> String { pick(city.names) }

    /// The country named by alpha-2 `code`, in the app's language ("United States", "Estados Unidos"); the
    /// code itself when the system has no name for it.
    static func country(_ code: String, in language: FernletLanguage = language) -> String {
        Locale(identifier: language.rawValue).localizedString(forRegionCode: code) ?? code
    }
}
