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
/// are coloured and shaded from, the parks its hexes turn green in, and the peaks and park names that stand on it. None
/// while ``WorldHeightsFeature`` is off, in a decoy, and with no land file on the phone.
///
/// Public data about places anyone can look up; nothing here says where the person has been, and nothing is counted or
/// kept: a peak is not a landmark of the passport's.
nonisolated struct WorldViewLand: Sendable {
    /// The first hex detail coloured from the 460 m heights: the three closest grids. Farther out the overview's cells
    /// are nearer the hexes in size.
    static let firstFineHalfSteps = 7
    /// The first hex detail that shows parks and peaks: City, where the approved pictures begin.
    static let firstHalfSteps = 6

    /// The heights.
    let field: WorldHeightField
    /// The parks, and the land files they and the peaks are in.
    let parks: WorldParkIndex
    /// The peaks and park names, a plan for each quarter step of the zoom (``WorldViewLandPlan/step(of:)``).
    let plans: [Int: WorldViewLandPlan]
}

/// One mark on Your world from a land file: a peak, or a park's name.
nonisolated struct WorldViewLandMark: Identifiable, Hashable, Sendable {
    /// What a mark is.
    enum Kind: Hashable, Sendable {
        case peak, park
    }

    /// Its region, kind and place in the region's list: the same in every plan, so a mark keeps its identity as the map
    /// zooms. Never saved.
    let id: String
    /// What it is.
    let kind: Kind
    /// Its name, as ``WorldViewNames/pick(_:in:)`` chose it. Data, never a display string to translate.
    let name: String
    /// Its position in normalised Web Mercator.
    let x: Double, y: Double
    /// How far below that point its plate's top edge stands, in points: a park's plate moves to keep clear.
    var drop: Double
    /// Which of the drawn mountains a peak gets.
    let variant: Int
}

/// Where the peaks and the park names stand at one zoom (pure, so the tests drive it), worked out once off the main actor
/// for the whole of every land file, so a mark never comes or goes as the map pans. Zooming in thins them less.
///
/// - **Peaks**, highest first: a peak is left out when a higher one stands within ``nameSpacing`` of it (``markSpacing``
///   before names show), or when its mountain and plate would touch a city's square or label, an airport's mark, a park's
///   name or a higher peak's. The named spacing is the approved pictures' own.
/// - **Park names**: a park with a name whose main label is in the file and that covers ``minParkHexes`` hexes, national
///   parks first, then the largest. They stand far apart (``parkSpacing``), so a screen has about one, as drawn, and move
///   up or down a little rather than cover a city.
nonisolated struct WorldViewLandPlan: Sendable {
    /// The zoom from which a peak shows its name; before it, the mountain alone.
    static let namesFrom = 3.5
    /// How near two named peaks may stand, across and down, in points.
    static let nameSpacing = CGSize(width: 120, height: 84)
    /// How near two mountains without names may stand: about ten to a phone's screen over a range (the owner, 2026-12-29:
    /// more than that only where the map shows trails, which it does not yet).
    static let markSpacing = CGSize(width: 96, height: 84)
    /// How near two park names may stand.
    static let parkSpacing = CGSize(width: 240, height: 300)
    /// How many hexes a park covers before the map names it.
    static let minParkHexes = 8.0
    /// The most marks of a kind one screen draws: more than the spacings let onto the largest iPad.
    static let maxOnScreen = 400
    /// How far down (or, below 0, up) a park's name moves to keep clear, nearest first.
    static let parkDrops = [0.0, 26, -26, 52, -52]
    /// The side of a square of the plan's index, in points at its own zoom.
    private static let bucket = 256.0

    /// The quarter step it is for.
    let step: Int
    /// The marks, by the square of the index they stand in.
    private let buckets: [WorldViewTakenGround.Square: [WorldViewLandMark]]
    /// Points a Mercator unit spans at this step.
    private let scale: Double

    /// The quarter step whose plan draws `zoom`: the last one not past it, so marks only ever have more room than planned.
    static func step(of zoom: Double) -> Int { Int((zoom * 4).rounded(.down)) }

    /// Every step that has a plan.
    static let steps = step(of: Double(WorldViewLand.firstHalfSteps) / 2)...step(of: AtlasZoomLevel.maxZoom)

    /// Whether peaks show their names at `step`.
    static func showsNames(at step: Int) -> Bool { Double(step) / 4 >= namesFrom }

    /// The plans of every step. Bounded: ``steps``, and each file's own limits of peaks and parks.
    static func all(regions: [WorldLandRegion], cities: [AtlasZoomDetail: WorldViewMarkerPlan], flights: WorldFlightMap,
                    language: FernletLanguage = WorldViewNames.language) -> [Int: WorldViewLandPlan] {
        let peaks = WorldViewLandMarks.peaks(of: regions, language: language), parks = WorldViewLandMarks.parks(of: regions, language: language)
        guard !peaks.isEmpty || !parks.isEmpty else { return [:] }
        return Dictionary(uniqueKeysWithValues: steps.map { step in
            let detail = AtlasZoomDetail(zoom: Double(step) / 4)
            return (step, WorldViewLandPlan(step: step, peaks: peaks, parks: parks, cities: cities[detail], flights: flights))
        })
    }

    /// The plan of `step`, from the peaks (highest first) and the parks (first to be named first).
    init(step: Int, peaks: [WorldViewLandMark], parks: [WorldViewLandMarks.Park], cities: WorldViewMarkerPlan?, flights: WorldFlightMap) {
        let zoom = Double(step) / 4, scale = AtlasZoomLevel.pointsPerMercatorUnit(atZoom: zoom)
        self.step = step
        self.scale = scale
        let detail = AtlasZoomDetail(zoom: zoom)
        var taken = WorldViewTakenGround()
        for rect in WorldViewLandMarks.cityGround(cities, detail: detail, scale: scale)
            + WorldViewLabelPlacement.markRects(flights, scale: scale, named: true) { taken.take(rect) }
        var kept: [WorldViewLandMark] = [], near = WorldViewTakenGround()
        for park in parks where park.squareMetres >= Self.minParkHexes * Self.hexArea(of: detail, at: park.mark.y) {
            let point = CGPoint(x: park.mark.x * scale, y: park.mark.y * scale), space = Self.space(round: point, Self.parkSpacing)
            guard !near.meets(space) else { continue }
            guard let drop = Self.parkDrops.first(where: { !taken.meets(WorldViewLandMarks.parkRect(park.mark.name, at: point, drop: $0)) }) else { continue }
            var mark = park.mark
            mark.drop = drop
            near.take(space)
            taken.take(WorldViewLandMarks.parkRect(mark.name, at: point, drop: drop))
            kept.append(mark)
        }
        let named = Self.showsNames(at: step)
        near = WorldViewTakenGround()
        for peak in peaks {
            let point = CGPoint(x: peak.x * scale, y: peak.y * scale)
            let space = Self.space(round: point, named ? Self.nameSpacing : Self.markSpacing)
            let rect = WorldViewLandMarks.peakRect(peak.name, at: point, named: named)
            guard !near.meets(space), !taken.meets(rect) else { continue }
            near.take(space)
            taken.take(rect)
            kept.append(peak)
        }
        buckets = Dictionary(grouping: kept) { WorldViewTakenGround.square(of: CGPoint(x: $0.x * scale, y: $0.y * scale), side: Self.bucket) }
    }

    /// Every mark, in no order (the tests').
    var marks: [WorldViewLandMark] { buckets.values.flatMap { $0 } }

    /// The marks that may show on a screen `camera` sees, park names first. Bounded: the squares the screen and a margin
    /// for the plates cover, and ``maxOnScreen`` of each kind.
    func marks(on camera: WorldViewCamera) -> [WorldViewLandMark] {
        let view = camera.viewport, margin = 130 / camera.scale
        guard scale > 0, camera.scale >= scale * 0.5 else { return [] }
        let low = WorldViewTakenGround.square(of: CGPoint(x: (view.minX - margin) * scale, y: (view.minY - margin) * scale), side: Self.bucket)
        let high = WorldViewTakenGround.square(of: CGPoint(x: (view.minX + view.width + margin) * scale, y: (view.minY + view.height + margin) * scale), side: Self.bucket)
        let round = Int((scale / Self.bucket).rounded(.up))
        var parks: [WorldViewLandMark] = [], peaks: [WorldViewLandMark] = []
        // Measured on screen, so a mark filed in a square the screen only touches never takes the place of one in view.
        let ground = CGRect(origin: .zero, size: camera.size).insetBy(dx: -130, dy: -130)
        for row in low.row...max(low.row, high.row) {
            for column in (low.column - 1)...(max(low.column, high.column) + 1) {
                // A screen past the antimeridian sees the squares of the other side; one more each way, for the part square there.
                let square = WorldViewTakenGround.Square(column: ((column % round) + round) % round, row: row)
                for mark in buckets[square] ?? [] where ground.contains(camera.screenPoint(x: mark.x, y: mark.y)) {
                    if mark.kind == .park { parks.append(mark) } else { peaks.append(mark) }
                }
            }
        }
        return Array(parks.prefix(Self.maxOnScreen)) + Array(peaks.prefix(Self.maxOnScreen))
    }

    /// The ground a mark keeps to itself: two marks nearer than `spacing` both across and down have grounds that meet.
    private static func space(round point: CGPoint, _ spacing: CGSize) -> CGRect {
        CGRect(x: point.x - spacing.width / 2, y: point.y - spacing.height / 2, width: spacing.width, height: spacing.height)
    }

    /// A hex's area on the ground in square metres, at `detail` and the Mercator height `y`.
    static func hexArea(of detail: AtlasZoomDetail, at y: Double) -> Double {
        let across = 3.0.squareRoot() * detail.hexGrid.radius / WebMercator.unitsPerMetre(at: WebMercator.geo(x: 0.5, y: y).latitude)
        return across * across * 3.0.squareRoot() / 2
    }
}

/// The peaks and parks of the land files as marks, and the room each takes on the map.
nonisolated enum WorldViewLandMarks {
    /// A park that may be named, with the size that decides it.
    struct Park: Sendable {
        let mark: WorldViewLandMark
        /// The whole park's area.
        let squareMetres: Double
    }

    /// How many different mountains there are.
    static let variants = 4
    /// The drawn mountain's size in points, its pale rim included; its bottom edge stands 4 points below the peak's place.
    static let mountain = CGSize(width: 30, height: 20)
    /// How far below the peak's place its plate starts.
    static let peakPlateDrop = 8.0
    /// The most letters of a park's name on one line, and of a peak's.
    static let maxLetters = (park: 20, peak: 30)
    /// The most lines a park's name takes.
    static let maxParkLines = 4

    /// Every peak of `regions`, highest first (the west and south one first of two as high), named in `language`.
    static func peaks(of regions: [WorldLandRegion], language: FernletLanguage) -> [WorldViewLandMark] {
        let ranked = regions.flatMap { region in
            region.peaks.enumerated().map { number, peak in
                (metres: peak.metres, mark: mark(.peak, number, peak.name, at: peak.place, in: region, variant: peak.metres % variants, language))
            }
        }
        return ranked.sorted { ($0.metres, $1.mark.x, $1.mark.y) > ($1.metres, $0.mark.x, $0.mark.y) }.map(\.mark)
    }

    /// The parks of `regions` that may be named: those with a name and with their main label here, national parks first and
    /// the largest first of each.
    static func parks(of regions: [WorldLandRegion], language: FernletLanguage) -> [Park] {
        let ranked = regions.flatMap { region in
            region.parks.enumerated().compactMap { number, park -> (national: Int, park: Park)? in
                guard park.holdsLabel, !park.name.local.isEmpty else { return nil }
                let mark = mark(.park, number, park.name, at: park.label, in: region, variant: 0, language)
                return (park.kind == .national ? 1 : 0, Park(mark: mark, squareMetres: Double(park.area) * 1_000))
            }
        }
        return ranked.sorted { ($0.national, $0.park.squareMetres, $1.park.mark.x) > ($1.national, $1.park.squareMetres, $0.park.mark.x) }.map(\.park)
    }

    /// One mark, its name shortened only when it is longer than any plate could hold.
    static func mark(_ kind: WorldViewLandMark.Kind, _ number: Int, _ name: WorldLandRegion.Name, at place: WorldLandRegion.Place,
                     in region: WorldLandRegion, variant: Int, _ language: FernletLanguage) -> WorldViewLandMark {
        let unit = WebMercator.unit(region.point(of: place))
        return WorldViewLandMark(id: "\(region.south).\(region.west).\(kind).\(number)", kind: kind, name: WorldViewNames.pick(name, in: language),
                                 x: WorldViewCamera.wrap(unit.x), y: unit.y, drop: 0, variant: variant)
    }

    /// A park's name on its plate, whole: one line, or as few as hold it at ``maxLetters`` a line, split as evenly as its
    /// words allow (the owner's pick 9 of 2026-12-28, and "multiple lines" of 2026-12-29). Only a name too long for
    /// ``maxParkLines``, or a word too long for a line, is cut with three dots. Bounded: the lines, and the letters of one.
    static func parkLines(_ name: String) -> [String] {
        guard name.count > maxLetters.park else { return [name] }
        let words = name.split(separator: " ").map(String.init)
        for count in 2...maxParkLines {
            for letters in (name.count / count)...max(maxLetters.park, name.count / count) {
                let lines = wrapped(words, at: letters)
                if lines.count <= count, lines.allSatisfy({ $0.count <= maxLetters.park }) { return lines }
            }
        }
        let lines = wrapped(words, at: maxLetters.park)
        let last = lines.dropFirst(maxParkLines - 1).joined(separator: " ")
        return (lines.prefix(maxParkLines - 1) + (last.isEmpty ? [] : [last])).map { cut($0, to: maxLetters.park + 6) }
    }

    /// `words` in lines of at most `letters`, each line filled before the next; a longer word has a line to itself.
    private static func wrapped(_ words: [String], at letters: Int) -> [String] {
        words.reduce(into: [String]()) { lines, word in
            if let line = lines.last, line.count + 1 + word.count <= letters {
                lines[lines.count - 1] = line + " " + word
            } else {
                lines.append(word)
            }
        }
    }

    /// `text`, cut to `letters` with three dots when it is longer.
    static func cut(_ text: String, to letters: Int) -> String {
        text.count > letters ? text.prefix(letters - 1).trimmingCharacters(in: .whitespaces) + "…" : text
    }

    /// The room a peak at `point` takes: its mountain, and its plate when `named`.
    static func peakRect(_ name: String, at point: CGPoint, named: Bool) -> CGRect {
        let mountain = CGRect(x: point.x - mountain.width / 2, y: point.y + 4 - mountain.height, width: mountain.width, height: mountain.height)
        guard named else { return mountain }
        let width = Double(min(name.count, maxLetters.peak)) * 6.9 + 14
        return mountain.union(CGRect(x: point.x - width / 2, y: point.y + peakPlateDrop, width: width, height: WorldViewLabelPlacement.plateHeight))
    }

    /// The room a park's plate takes, its middle `drop` points below `point`.
    static func parkRect(_ name: String, at point: CGPoint, drop: Double) -> CGRect {
        let lines = parkLines(name), width = Double(lines.map(\.count).max() ?? 0) * 9.8 + 16
        let height = WorldViewLabelPlacement.plateHeight + Double(lines.count - 1) * 16
        return CGRect(x: point.x - width / 2, y: point.y + drop - height / 2, width: width, height: height)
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
