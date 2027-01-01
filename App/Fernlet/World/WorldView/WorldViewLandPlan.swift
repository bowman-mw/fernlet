import CoreGraphics
import FernletDomainModel
import Foundation
import WorldMapStore

/// The downloaded land files as the page is handed them: cheap to make, so the work on them waits for a background task
/// (``WorldViewModel/prepareLand()``).
nonisolated struct WorldViewLandFiles: Sendable {
    /// The files.
    let regions: [WorldLandRegion]
    /// Their heights.
    let field: WorldHeightField

    /// The files `atlas` holds; nil with none (always so in a decoy) and with ``WorldHeightsFeature`` off, when nothing
    /// is asked of it.
    @MainActor
    static func live(_ atlas: WorldAtlasKeeper) -> WorldViewLandFiles? {
        guard WorldHeightsFeature.isOn, !atlas.mapLand.isEmpty else { return nil }
        return atlas.heightField.map { WorldViewLandFiles(regions: atlas.mapLand, field: $0) }
    }
}

/// What Your world draws from the downloaded land files (heights build plan, step 7): the 460 m heights its closest hexes
/// are coloured and shaded from, and the parks its hexes turn green in. None while ``WorldHeightsFeature`` is off, in a
/// decoy, and with no land file on the phone. The files' many peaks and the parks' names are Home's to show, never this
/// page's (the owner, 2026-12-31); its few peaks are ``WorldViewLandPlan``'s.
///
/// Public data about places anyone can look up; nothing here says where the person has been, and nothing is counted or kept.
nonisolated struct WorldViewLand: Sendable {
    /// The first hex detail coloured from the 460 m heights: the three closest grids. Farther out the overview's cells
    /// are nearer the hexes in size.
    static let firstFineHalfSteps = 7
    /// The first hex detail that shows park ground: City, where the approved pictures begin.
    static let firstHalfSteps = 6

    /// The heights.
    let field: WorldHeightField
    /// The parks.
    let parks: WorldParkIndex
}

/// One mark on Your world: the highest peak of a state or province.
nonisolated struct WorldViewLandMark: Identifiable, Hashable, Sendable {
    /// The state's token: the same in every plan, so a mark keeps its identity as the map zooms. Never saved.
    let id: String
    /// The peak's name, as ``WorldViewNames/pick(_:in:)`` chose it. Data, never a display string to translate.
    let name: String
    /// Its position in normalised Web Mercator.
    let x: Double, y: Double
    /// Which of the drawn mountains it gets.
    let variant: Int
}

/// Where the peaks stand at one zoom: the highest of each state or province (`WorldHighPoints`), and no other (the owner,
/// 2026-12-31). Pure, so the tests drive it, and worked out once off the main actor for the whole world, so a mark never
/// comes or goes as the map pans.
///
/// Highest first, a peak is left out at a zoom where its mountain and plate would touch a higher one's, a city's square or
/// label, or an airport's mark. Zooming in brings it back. So a summit that is the
/// highest of two states has one mark, and a country of many tiny divisions does not fill with plates.
nonisolated struct WorldViewLandPlan: Sendable {
    /// The zoom from which the peaks show: State, where the state lines begin, so a peak and its state are seen together.
    static let firstZoom = 2.0
    /// The clear ground kept round a peak's mountain and plate, in points.
    static let clearance = 4.0
    /// The most marks one screen draws: more than fit on the largest iPad.
    static let maxOnScreen = 400
    /// The side of a square of the plan's index, in points at its own zoom.
    private static let bucket = 256.0
    /// How far off the screen a mark's place may be with its plate still on it, in points.
    private static let edge = 130.0

    /// The quarter step it is for.
    let step: Int
    /// The marks, by the square of the index they stand in.
    private let buckets: [WorldViewTakenGround.Square: [WorldViewLandMark]]
    /// Points a Mercator unit spans at this step.
    private let scale: Double

    /// The quarter step whose plan draws `zoom`: the last one not past it, so marks only ever have more room than planned.
    static func step(of zoom: Double) -> Int { Int((zoom * 4).rounded(.down)) }

    /// Every step that has a plan.
    static let steps = step(of: firstZoom)...step(of: AtlasZoomLevel.maxZoom)

    /// The plans of every step; none with no peaks. Bounded: ``steps``, and `WorldHighPoints/maxEntries` peaks.
    static func all(highPoints: WorldHighPoints?, cities: [AtlasZoomDetail: WorldViewMarkerPlan], flights: WorldFlightMap,
                    language: FernletLanguage = WorldViewNames.language) -> [Int: WorldViewLandPlan] {
        guard let highPoints, !highPoints.entries.isEmpty else { return [:] }
        let peaks = WorldViewLandMarks.peaks(of: highPoints, language: language)
        return Dictionary(uniqueKeysWithValues: steps.map { step in
            (step, WorldViewLandPlan(step: step, peaks: peaks, cities: cities[AtlasZoomDetail(zoom: Double(step) / 4)], flights: flights))
        })
    }

    /// The plan of `step`, from the peaks, highest first.
    init(step: Int, peaks: [WorldViewLandMark], cities: WorldViewMarkerPlan?, flights: WorldFlightMap) {
        let zoom = Double(step) / 4, scale = AtlasZoomLevel.pointsPerMercatorUnit(atZoom: zoom)
        self.step = step
        self.scale = scale
        var taken = WorldViewTakenGround(), kept: [WorldViewLandMark] = []
        for rect in WorldViewLandMarks.cityGround(cities, detail: AtlasZoomDetail(zoom: zoom), scale: scale)
            + WorldViewLabelPlacement.markRects(flights, scale: scale, named: true) { taken.take(rect) }
        for peak in peaks {
            let point = CGPoint(x: peak.x * scale, y: peak.y * scale)
            let rect = WorldViewLandMarks.peakRect(peak.name, at: point)
            guard !taken.meets(rect.insetBy(dx: -Self.clearance, dy: -Self.clearance)) else { continue }
            taken.take(rect)
            kept.append(peak)
        }
        buckets = Dictionary(grouping: kept) { WorldViewTakenGround.square(of: CGPoint(x: $0.x * scale, y: $0.y * scale), side: Self.bucket) }
    }

    /// Every mark, in no order (the tests').
    var marks: [WorldViewLandMark] { buckets.values.flatMap { $0 } }

    /// One mark with where its place is on screen.
    struct Placed: Identifiable {
        let mark: WorldViewLandMark
        let point: CGPoint

        /// The mark's own.
        var id: String { mark.id }
    }

    /// The marks a screen `camera` sees, mountain or plate. Bounded: the squares the screen and a margin for the plates cover,
    /// and ``maxOnScreen``.
    func shown(on camera: WorldViewCamera) -> [Placed] {
        let view = camera.viewport, margin = Self.edge / camera.scale
        guard scale > 0, camera.scale >= scale * 0.5 else { return [] }
        let low = WorldViewTakenGround.square(of: CGPoint(x: (view.minX - margin) * scale, y: (view.minY - margin) * scale), side: Self.bucket)
        let high = WorldViewTakenGround.square(of: CGPoint(x: (view.minX + view.width + margin) * scale, y: (view.minY + view.height + margin) * scale), side: Self.bucket)
        let round = max(1, Int((scale / Self.bucket).rounded(.up))), screen = CGRect(origin: .zero, size: camera.size)
        var placed: [Placed] = []
        for row in low.row...max(low.row, high.row) {
            // A screen past the antimeridian sees the squares of the other side; one more each way, for the part square there.
            // Each square once, however far out the map is.
            for column in Set(((low.column - 1)...(max(low.column, high.column) + 1)).map { (($0 % round) + round) % round }).sorted() {
                for mark in buckets[WorldViewTakenGround.Square(column: column, row: row)] ?? [] {
                    let point = camera.screenPoint(x: mark.x, y: mark.y)
                    if WorldViewLandMarks.peakRect(mark.name, at: point).intersects(screen) { placed.append(Placed(mark: mark, point: point)) }
                }
            }
        }
        return Array(placed.prefix(Self.maxOnScreen))
    }
}

/// The peaks as marks, and the room each takes on the map. Home's peaks share the drawn mountains and the longest name.
nonisolated enum WorldViewLandMarks {
    /// How many different mountains there are.
    static let variants = 4
    /// The drawn mountain's size in points, its pale rim included; its bottom edge stands 4 points below the peak's place.
    static let mountain = CGSize(width: 30, height: 20)
    /// How far below the peak's place its plate starts.
    static let peakPlateDrop = 8.0
    /// The most letters of a peak's name.
    static let maxLetters = 30

    /// Every state's peak, highest first, named in `language`.
    static func peaks(of highPoints: WorldHighPoints, language: FernletLanguage) -> [WorldViewLandMark] {
        highPoints.entries.map { entry in
            let unit = WebMercator.unit(entry.point)
            return WorldViewLandMark(id: entry.state, name: WorldViewNames.pick(entry.name, in: language), x: WorldViewCamera.wrap(unit.x), y: unit.y,
                                     variant: abs(entry.metres) % variants)
        }
    }

    /// `text`, cut to `letters` with three dots when it is longer.
    static func cut(_ text: String, to letters: Int) -> String {
        text.count > letters ? text.prefix(letters - 1).trimmingCharacters(in: .whitespaces) + "…" : text
    }

    /// The room a peak at `point` takes: its mountain and its plate.
    static func peakRect(_ name: String, at point: CGPoint) -> CGRect {
        let mountain = CGRect(x: point.x - mountain.width / 2, y: point.y + 4 - mountain.height, width: mountain.width, height: mountain.height)
        let width = Double(min(name.count, maxLetters)) * 6.9 + 14
        return mountain.union(CGRect(x: point.x - width / 2, y: point.y + peakPlateDrop, width: width, height: WorldViewLabelPlacement.plateHeight))
    }

    /// The room the cities' squares and labels take at `scale`, a zoom of `detail`: a label's offset grows with the zoom
    /// (``WorldAtlasMarkers``), so it is measured there. Bounded: the plan's markers.
    static func cityGround(_ plan: WorldViewMarkerPlan?, detail: AtlasZoomDetail, scale: Double) -> [CGRect] {
        guard let plan else { return [] }
        let skyline = detail.level >= .state, grown = scale / detail.pointsPerMercatorUnit
        return plan.clusters.flatMap { cluster -> [CGRect] in
            let city = CGPoint(x: cluster.anchor.x * scale, y: cluster.anchor.y * scale)
            let spot = plan.spots[cluster.anchor.token] ?? .fallback(skyline: skyline)
            let touches = CGPoint(x: city.x + spot.dx * grown, y: city.y + spot.dy * grown)
            return [CGRect(x: city.x - 7, y: city.y - 7, width: 14, height: 14),
                    WorldViewLabelPlacement.rect(side: spot.side, touching: touches, size: WorldViewLabelPlacement.labelSize(cluster, skyline: skyline))]
        }
    }
}

nonisolated extension WorldViewNames {
    /// A peak's or park's name in `language`: the English or Spanish one where OpenStreetMap has it, else the local one
    /// (the owner's pick 11 of 2026-12-28).
    static func pick(_ name: WorldLandRegion.Name, in language: FernletLanguage) -> String {
        switch language {
        case .spanish: name.spanish ?? name.local
        // The file carries no Chinese name: the place's own is the one its signs show.
        case .chinese: name.local
        case .english: name.english ?? name.local
        // The file carries no German name: the place's own is the one its signs show.
        case .german: name.local
        // No French name in the file either.
        case .french: name.local
        // The file carries no Vietnamese name: the place's own is the one its signs show.
        case .vietnamese: name.local
        // No Portuguese name in the file either.
        case .portuguese: name.local
        }
    }
}

/// Rectangles already spoken for, sorted into squares so asking about one looks at its neighbours alone.
nonisolated struct WorldViewTakenGround: Sendable {
    /// One square of the index.
    struct Square: Hashable, Sendable {
        let column: Int, row: Int
    }

    /// A square's side, in points.
    private static let side = 256.0
    /// The most squares a side one rectangle is filed under.
    private static let maxAcross = 16
    private var rects: [Square: [CGRect]] = [:]

    /// The square of `side` points a point is in.
    static func square(of point: CGPoint, side: Double) -> Square {
        Square(column: Int((Double(point.x) / side).rounded(.down)), row: Int((Double(point.y) / side).rounded(.down)))
    }

    /// Takes `rect`.
    mutating func take(_ rect: CGRect) {
        for square in Self.squares(under: rect) { rects[square, default: []].append(rect) }
    }

    /// Whether `rect` meets one already taken.
    func meets(_ rect: CGRect) -> Bool {
        Self.squares(under: rect).contains { rects[$0]?.contains { $0.intersects(rect) } ?? false }
    }

    /// The squares `rect` lies on. Bounded: ``maxAcross`` each way.
    private static func squares(under rect: CGRect) -> [Square] {
        let low = square(of: CGPoint(x: rect.minX, y: rect.minY), side: side), high = square(of: CGPoint(x: rect.maxX, y: rect.maxY), side: side)
        return (low.row...min(max(low.row, high.row), low.row + maxAcross)).flatMap { row in
            (low.column...min(max(low.column, high.column), low.column + maxAcross)).map { Square(column: $0, row: row) }
        }
    }
}
