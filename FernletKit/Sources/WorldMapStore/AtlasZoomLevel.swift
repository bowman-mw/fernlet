import CoreGraphics
import Foundation

// The world view's zoom ladder and its hexes (World-Exploration-Spec, "The world view", answers 9 and 13):
// World → Country → State → City, City the closest; country lines from Country, state and province lines
// from State, no county lines ever; the plate names the place from State in; the hexes stay the same size on
// screen at every level, and a hex is uncovered when any fog under it is lifted. Rules only: the screen
// draws them.

/// One of the world view's four zoom levels (a frozen token).
///
/// Each level's scale is ``pointsPerDegreeOfLatitude``, measured at ``referenceLatitude`` (45°, where the
/// fog grid has its reference size and the mockup's City view, Portland, sits). The two ends come from the
/// mockup (`World-Exploration-mockup.js`): **World** is `worldFull`'s `k = H / 176`, 874 pt for 176° of
/// latitude (86°N to the South Pole on an iPhone), about 4.97 pt a degree; **City** is `worldZoom`'s
/// `k = 360`, 360 pt a degree, about 270 km top to bottom. The mockup gives no scale for Country or State, so
/// they sit on a geometric ladder between the two: each level ``stepRatio`` (about 4.17) times the one
/// below, so Country is about 20.7 and State about 86.3 pt a degree.
public nonisolated enum AtlasZoomLevel: String, CaseIterable, Codable, Comparable, Sendable {
    case world, country, state, city

    /// The World level's scale: the mockup's 874 pt for 176° of latitude.
    public static let worldPointsPerDegree = 874.0 / 176.0
    /// The City level's scale: 360 pt a degree of latitude (owner, answer 13), the closest named level. The free
    /// zoom goes on past it to ``maxZoom``.
    public static let cityPointsPerDegree = 360.0
    /// The scale between neighbouring levels: the cube root of City over World.
    public static let stepRatio = pow(cityPointsPerDegree / worldPointsPerDegree, 1.0 / 3.0)
    /// The latitude where a level's points per degree of latitude hold exactly (the fog grid's
    /// ``MercatorHexGrid/referenceLatitude``). Mercator stretches latitude away from it, as every map does.
    public static let referenceLatitude = MercatorHexGrid.referenceLatitude

    /// The level's place on the ladder, 0 (World) to 3 (City).
    public var rank: Int {
        switch self {
        case .world: 0
        case .country: 1
        case .state: 2
        case .city: 3
        }
    }

    /// Levels compare by ``rank``: World is the farthest out.
    public static func < (lhs: AtlasZoomLevel, rhs: AtlasZoomLevel) -> Bool { lhs.rank < rhs.rank }

    /// Screen points a degree of latitude spans at ``referenceLatitude``: exactly 360 at City, each level
    /// out ``stepRatio`` times fewer.
    public var pointsPerDegreeOfLatitude: Double { Self.pointsPerDegreeOfLatitude(atZoom: Double(rank)) }

    /// Screen points a normalised Web Mercator unit spans at this level (the same everywhere on the map, so
    /// the hexes stay regular and the same size on screen).
    public var pointsPerMercatorUnit: Double { Self.pointsPerMercatorUnit(atZoom: Double(rank)) }

    /// The closest the view goes on the free zoom (owner, 2026-11-02: "25ish km"): top to bottom about 21 km on an
    /// iPhone 17 at 45° and about 27 km on a Pro Max at 31°. Held under 5, where a finer hex detail would start, so the
    /// reach costs no more lookups or drawing than 4.5 does and zooming stays quick.
    public static let maxZoom = 4.8

    /// Screen points a degree of latitude spans at `zoom`, a place on the ladder between 0 (World) and
    /// ``maxZoom`` that need not be a level.
    public static func pointsPerDegreeOfLatitude(atZoom zoom: Double) -> Double {
        cityPointsPerDegree / pow(stepRatio, Double(AtlasZoomLevel.city.rank) - zoom)
    }

    /// Screen points a normalised Web Mercator unit spans at `zoom` (see ``pointsPerDegreeOfLatitude(atZoom:)``).
    public static func pointsPerMercatorUnit(atZoom zoom: Double) -> Double {
        let unitsPerDegree = GeoPoint.metresPerDegree * WebMercator.unitsPerMetre(at: referenceLatitude)
        return pointsPerDegreeOfLatitude(atZoom: zoom) / unitsPerDegree
    }

    /// The next level in, or nil at City (the + control is dimmed there).
    public var zoomedIn: AtlasZoomLevel? { Self.allCases.first { $0.rank == rank + 1 } }
    /// The next level out, or nil at World (the − control is dimmed there).
    public var zoomedOut: AtlasZoomLevel? { Self.allCases.first { $0.rank == rank - 1 } }
    /// Whether + is available: everywhere but City.
    public var canZoomIn: Bool { zoomedIn != nil }
    /// Whether − is available: everywhere but World.
    public var canZoomOut: Bool { zoomedOut != nil }
    /// Whether the country lines show: from Country in.
    public var showsCountryLines: Bool { self >= .country }
    /// Whether the state and province lines show: from State in. There are no county lines at any level.
    public var showsAdmin1Lines: Bool { self >= .state }
    /// Whether the plate names the place ("Oregon · United States"): from State in.
    public var showsPlaceName: Bool { self >= .state }
    /// Whether the zoom control's VoiceOver words name the country under the view's centre: from Country in
    /// ("Country, United States").
    public var readsCountry: Bool { self >= .country }
    /// Whether they also name the plate group: from State in ("City, Oregon, United States").
    public var readsRegion: Bool { self >= .state }

    /// The world-view hex grid at this level.
    public var hexGrid: WorldViewHexGrid { WorldViewHexGrid(level: self) }

    /// The hex detail drawn exactly at this level.
    public var detail: AtlasZoomDetail { AtlasZoomDetail(halfSteps: rank * 2) }

    /// The viewport this level shows in a view of `size`, centred on `centre`.
    public func viewport(centredOn centre: GeoPoint, size: CGSize) -> MapViewport {
        let mid = WebMercator.unit(centre)
        let scale = pointsPerMercatorUnit
        let width = Double(max(size.width, 1)) / scale, height = Double(max(size.height, 1)) / scale
        return MapViewport(minX: mid.x - width / 2, minY: mid.y - height / 2, width: width, height: height)
    }
}

/// How fine the world view's hexes are at a place on the free zoom: one of the ladder's half steps, from World to
/// ``AtlasZoomLevel/maxZoom``. A detail's hexes are ``WorldViewHexGrid/hexAcrossPoints`` across at its own scale and grow with the
/// zoom until the next detail takes over, at about twice that, so a screen never holds more hexes than it
/// does at a level. The named ``level`` (lines, plate, zoom control) changes halfway between two levels, and stays
/// City past City. The finest hexes are about 360 m across at 45°.
public nonisolated struct AtlasZoomDetail: Hashable, Comparable, Sendable {
    /// The finest detail's half steps: the last whole half step on the free zoom.
    public static let maxHalfSteps = Int((AtlasZoomLevel.maxZoom * 2).rounded(.down))
    /// Every detail, the farthest out first.
    public static let all = (0...maxHalfSteps).map { AtlasZoomDetail(halfSteps: $0) }

    /// Half steps up the ladder from World.
    public let halfSteps: Int

    /// The detail `halfSteps` up the ladder, held to the ladder.
    public init(halfSteps: Int) {
        self.halfSteps = min(max(halfSteps, 0), Self.maxHalfSteps)
    }

    /// The detail that draws `zoom`.
    public init(zoom: Double) {
        self.init(halfSteps: zoom.isFinite ? Int((zoom * 2).rounded(.down)) : 0)
    }

    /// Details compare by ``halfSteps``: the farthest out is the least.
    public static func < (lhs: AtlasZoomDetail, rhs: AtlasZoomDetail) -> Bool { lhs.halfSteps < rhs.halfSteps }

    /// Where this detail starts on the free zoom.
    public var zoom: Double { Double(halfSteps) / 2 }

    /// The named level this detail belongs to: the nearest on the ladder, halves rounding in.
    public var level: AtlasZoomLevel {
        let rank = (halfSteps + 1) / 2
        return AtlasZoomLevel.allCases.first { $0.rank == rank } ?? .city
    }

    /// Screen points a Mercator unit spans where this detail starts.
    public var pointsPerMercatorUnit: Double { AtlasZoomLevel.pointsPerMercatorUnit(atZoom: zoom) }

    /// The detail's hex grid.
    public var hexGrid: WorldViewHexGrid { WorldViewHexGrid(detail: self) }
}

/// The world view's hexes at one detail: regular pointy-top hexagons over Web Mercator, the same
/// axial layout and rounding as the fog's ``MercatorHexGrid``, sized so a hex is ``hexAcrossPoints`` across
/// (flat side to flat side) on screen where its detail starts. At City that is about 3.1 km at 45°.
///
/// The fog's own cells are about 35 m across, so a fog cell lies under the hex holding its centre; a hex is
/// uncovered when any lifted fog cell's centre lies in it (``uncovered(by:)``). The IDs are ``HexCell``s of
/// this grid, not of the fog's, and a detail's grid never changes.
public nonisolated struct WorldViewHexGrid: Hashable, Sendable {
    /// A hex's width on screen, flat side to flat side, in points (the mockup's ~10 pt).
    public static let hexAcrossPoints = 10.0
    /// The most fog cells one aggregation reads: ``FogCellStore/maxCells`` (a test pins the two equal).
    public static let maxLiftedCells = 250_000

    /// The detail whose scale sizes the grid.
    public let detail: AtlasZoomDetail

    /// The grid of `detail`.
    public init(detail: AtlasZoomDetail) {
        self.detail = detail
    }

    /// The grid at `level`.
    public init(level: AtlasZoomLevel) {
        self.init(detail: level.detail)
    }

    /// The centre-to-corner radius in Mercator units: ``hexAcrossPoints`` across is √3 radii.
    public var radius: Double { Self.hexAcrossPoints / (3.0.squareRoot() * detail.pointsPerMercatorUnit) }

    /// A hex's width on the ground near `latitude`, flat side to flat side, in metres.
    public func groundAcrossMetres(at latitude: Double) -> Double {
        3.0.squareRoot() * radius / WebMercator.unitsPerMetre(at: latitude)
    }

    /// The hex that contains the Mercator position (`x`, `y`).
    public func cell(x: Double, y: Double) -> HexCell {
        let q = (3.0.squareRoot() / 3 * x - y / 3) / radius
        let r = (2.0 / 3 * y) / radius
        return MercatorHexGrid.round(q: q, r: r)
    }

    /// The hex that contains `point`.
    public func cell(containing point: GeoPoint) -> HexCell {
        let unit = WebMercator.unit(point)
        return cell(x: unit.x, y: unit.y)
    }

    /// The Mercator centre of `hex`.
    public func centre(of hex: HexCell) -> (x: Double, y: Double) {
        let q = Double(hex.q), r = Double(hex.r)
        return (radius * 3.0.squareRoot() * (q + r / 2), radius * 1.5 * r)
    }

    /// The six corners of a hex, as Mercator offsets from its centre (pointy-top, as the fog's).
    public var cornerOffsets: [(x: Double, y: Double)] {
        let radius = radius
        return (0..<6).map { index in
            let angle = (60 * Double(index) + 30) * .pi / 180
            return (radius * cos(angle), radius * sin(angle))
        }
    }

    /// The world-view hexes uncovered by the lifted fog `cells`: each fog cell uncovers the hex holding its
    /// centre, so one cell uncovers exactly one hex and the same store drives every level. Within a hex's width of
    /// the 180-degree line it also uncovers that ground's other numbers (``numbersByTheLine(x:y:)``). Bounded: reads at
    /// most ``maxLiftedCells`` cells, so the result has at most that many hexes, and four each for those by the line.
    public func uncovered(by cells: some Collection<HexCell>) -> Set<HexCell> {
        var hexes = Set<HexCell>()
        hexes.reserveCapacity(min(cells.count, Self.maxLiftedCells))
        let across = 3.0.squareRoot() * radius
        // Bounded: prefix(maxLiftedCells).
        for fogCell in cells.prefix(Self.maxLiftedCells) {
            let centre = MercatorHexGrid.centre(of: fogCell)
            // A fog cell on the line can have its centre just past either end of the world: read it a turn back.
            let x = centre.x >= 0 && centre.x < 1 ? centre.x : centre.x - centre.x.rounded(.down)
            hexes.insert(cell(x: x, y: centre.y))
            if x < across || x > 1 - across { hexes.formUnion(numbersByTheLine(x: x, y: centre.y)) }
        }
        return hexes
    }

    /// The numbers the world view can give the hex it draws over the Mercator point (`x`, `y`), for a point by the
    /// 180-degree line.
    ///
    /// The hexes do not go round the world a whole number of times, so the hexes drawn on from the west of the line and
    /// those drawn on from the east lie up to half a hex apart, and the view numbers a drawn hex by the copy of its
    /// centre inside `0..<1`. A point by the line is therefore under a different number from each side; ground
    /// uncovered there must answer to each, or it draws as fog from one of them. Bounded: three copies.
    func numbersByTheLine(x: Double, y: Double) -> [HexCell] {
        // The point as drawn a turn west, in place, and a turn east.
        [-1.0, 0, 1].map { turn in
            let drawn = centre(of: cell(x: x + turn, y: y))
            return cell(x: drawn.x - drawn.x.rounded(.down), y: drawn.y)
        }
    }
}

/// The parts of the zoom control's VoiceOver words (spec: one adjustable element that reads the level and the
/// place). At World just the level ("World"); at Country the country alone ("Country, United States"); from
/// State the plate group and the country ("City, Oregon, United States"). Tokens and data only: the screen
/// formats them, naming the level from its token and the country from its code.
public nonisolated struct AtlasZoomDescription: Hashable, Sendable {
    /// The level.
    public let level: AtlasZoomLevel
    /// The place at the view's centre: nil at World or at sea; the country alone (no region) at Country;
    /// the plate group and the country from State in.
    public let place: AtlasPlaceName?

    /// A description with every field given.
    public init(level: AtlasZoomLevel, place: AtlasPlaceName?) {
        self.level = level
        self.place = place
    }
}

extension WorldAtlas {
    /// The zoom control's VoiceOver parts at `level` for a view centred on `centre`: the level; at Country
    /// the country there; from State the place the plate names (``placeName(at:)``).
    public func zoomDescription(level: AtlasZoomLevel, centre: GeoPoint) -> AtlasZoomDescription {
        guard level.readsCountry, centre.isValid else { return AtlasZoomDescription(level: level, place: nil) }
        guard level.readsRegion else {
            let country = country(at: centre)?.code ?? admin1(at: centre, inCountry: nil)?.countryCode
            return AtlasZoomDescription(level: level, place: country.map { AtlasPlaceName(countryCode: $0) })
        }
        return AtlasZoomDescription(level: level, place: placeName(at: centre))
    }
}
