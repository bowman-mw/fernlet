import CoreGraphics
import FernletDomainModel
import Foundation
import WorldMapStore

/// Whether Home's map shows mountain peaks and park names (heights build plan, step 9; ``WorldPeakLayer``).
///
/// Off, Home asks for no peak and no park and draws exactly what it always has. It needs ``WorldHeightsFeature`` as well.
/// On in shipping builds since 2027-01-01 (the owner's word), ahead of the speed check on a phone.
nonisolated enum WorldPeaksFeature {
    /// What every shipping build does. This constant is the whole Release answer.
    static let isOnInShippingBuilds = true

    #if DEBUG
    /// The launch argument that turned them on in a debug build while the switch was off; it changes nothing now.
    static let launchArgument = "-worldPeaksOn"

    /// A test's own answer, for the task it is set in and no other.
    @TaskLocal static var testOverride: Bool?

    /// Whether Home shows peaks and park names here.
    static var isOn: Bool {
        testOverride ?? (isOnInShippingBuilds || ProcessInfo.processInfo.arguments.contains(launchArgument))
    }
    #else
    /// Whether Home shows peaks and park names here.
    static var isOn: Bool { isOnInShippingBuilds }
    #endif
}

/// When Home shows mountain peaks and the park's name: only while a walk or hike is under way (owner, 2026-12-31: "only when
/// the user is in a walk/hike", and the park's name the same).
enum WorldPeakOuting {
    /// Whether the person is out on foot by their own word: `mapWalk`, the map's walk or run recording, or a `guided` run or
    /// walk outdoors (a planned hike is one) on a part done on foot, pauses included, whichever of the iPhone and the watch
    /// carries it. Never a ride, a workout indoors, or a walk nobody started.
    static func isUnderWay(mapWalk: Bool, guided: GuidedWorkoutRunState?) -> Bool {
        if mapWalk { return true }
        guard let guided, let activity = guided.outdoor, activity != .ride else { return false }
        return GuidedOutdoorGate.isOnMeasuredPart(guided)
    }
}

/// The downloaded land files Home's peaks and park names are read from.
nonisolated struct WorldPeakSource: Sendable {
    /// The files.
    let regions: [WorldLandRegion]
    /// The atlas's count of their changes: the same number is the same files.
    let change: Int

    /// What `atlas` holds; nil with either switch off, in a decoy, and with no land file on the phone.
    @MainActor
    static func live(_ atlas: WorldAtlasKeeper) -> WorldPeakSource? {
        guard WorldPeaksFeature.isOn, WorldHeightsFeature.isOn, !atlas.isDecoy, !atlas.mapLand.isEmpty else { return nil }
        return WorldPeakSource(regions: atlas.mapLand, change: atlas.mapLandChange)
    }
}

/// Which ground to read, in steps so a pan asks a few times a screen and not every frame: the view's centre, to a
/// thirty-second of ``span``, and a box reaching ``span`` each way from it, always more than the screen and its plates.
nonisolated struct WorldPeakAsk: Hashable, Sendable {
    /// Steps of the centre to a ``span``.
    private static let steps = 32.0

    /// How far the box reaches from the centre, in Mercator units: the first power of two past the view's longer side.
    let span: Double
    /// The centre, in steps.
    private let column: Int, row: Int

    /// The ground `viewport` needs; nil for one that cannot be drawn.
    init?(_ viewport: MapViewport) {
        guard viewport.isUsable, max(viewport.width, viewport.height) <= 1 else { return nil }
        span = exp2(log2(max(viewport.width, viewport.height)).rounded(.up))
        guard span > 0, span.isFinite else { return nil }
        column = Int(((viewport.minX + viewport.width / 2) / span * Self.steps).rounded())
        row = Int(((viewport.minY + viewport.height / 2) / span * Self.steps).rounded())
    }

    /// The centre, in Mercator units; its x may be past either edge of the world.
    var centre: (x: Double, y: Double) { (Double(column) * span / Self.steps, Double(row) * span / Self.steps) }
}

/// The peaks and the park near the view, as read from the land files. Public data about places anyone can look up: it says
/// nothing of where the person has been, and nothing here is counted or kept.
nonisolated struct WorldPeakGround: Equatable, Sendable {
    /// One named mountain top.
    struct Peak: Identifiable, Equatable, Sendable {
        /// Its file and its place in that file's list. Never saved.
        let id: String
        /// Its name, as ``WorldViewNames/pick(_:in:)`` chose it. Data, never a display string to translate.
        let name: String
        /// Its height, which ranks it and is never shown.
        let metres: Int
        /// Its position in Mercator units, on the view's own turn round the world.
        let x: Double, y: Double
        /// Which of the drawn mountains it gets.
        let variant: Int
    }

    /// The park the middle of the view is in.
    struct Park: Equatable, Sendable {
        /// Its name, as a peak's.
        let name: String
        /// Its label's position in Mercator units; nil when the label is in a file that is not here.
        let label: CGPoint?
    }

    /// The most peaks kept round one view.
    static let maxPeaks = 200
    /// Nothing near.
    static let none = WorldPeakGround(peaks: [], park: nil)

    /// The peaks, highest first.
    let peaks: [Peak]
    /// The park.
    let park: Park?

    /// Whether there is nothing to draw.
    var isEmpty: Bool { peaks.isEmpty && park == nil }

    /// Reads `regions` round `ask`, naming in `language`. Call it off the main actor. Bounded: each file's peaks once, and
    /// what ``WorldParkIndex/namedPark(at:minimumArea:)`` reads.
    static func read(_ regions: [WorldLandRegion], parks: WorldParkIndex, round ask: WorldPeakAsk, language: FernletLanguage) -> WorldPeakGround {
        let found = regions.flatMap { peaks(of: $0, round: ask, language: language) }
        let ranked = found.sorted { ($0.metres, $1.x, $1.y, $1.id) > ($1.metres, $0.x, $0.y, $0.id) }
        return WorldPeakGround(peaks: Array(ranked.prefix(maxPeaks)), park: park(in: parks, round: ask, language: language))
    }

    /// The highest ``maxPeaks`` of one file inside the box. The box is turned into the file's own steps first, so passing
    /// over a far peak is four comparisons.
    private static func peaks(of region: WorldLandRegion, round ask: WorldPeakAsk, language: FernletLanguage) -> [Peak] {
        let centre = ask.centre, degrees = ask.span * 360
        guard (0...1).contains(centre.y) else { return [] }
        let middle = near((Double(region.west) + 182.5) / 360, to: centre.x) * 360 - 2.5
        let west = (centre.x * 360 - degrees - middle) * WorldLandRegion.Place.perDegree
        let east = west + 2 * degrees * WorldLandRegion.Place.perDegree
        let north = (WebMercator.geo(x: 0.5, y: max(centre.y - ask.span, 0)).latitude - Double(region.south)) * WorldLandRegion.Place.perDegree
        let south = (WebMercator.geo(x: 0.5, y: min(centre.y + ask.span, 1)).latitude - Double(region.south)) * WorldLandRegion.Place.perDegree
        let steps = 0...Double(WorldLandRegion.Place.steps)
        guard west <= steps.upperBound, east >= 0, south <= steps.upperBound, north >= 0 else { return [] }
        let inside = region.peaks.enumerated().lazy.filter { _, peak in
            Double(peak.place.east) >= west && Double(peak.place.east) <= east
                && Double(peak.place.north) >= south && Double(peak.place.north) <= north
        }
        return inside.prefix(maxPeaks).map { number, peak in
            let unit = WebMercator.unit(region.point(of: peak.place))
            return Peak(id: "\(region.south).\(region.west).\(number)", name: WorldViewNames.pick(peak.name, in: language), metres: peak.metres,
                        x: near(unit.x, to: centre.x), y: unit.y, variant: abs(peak.metres % WorldViewLandMarks.variants))
        }
    }

    /// The named park round the middle of the view.
    private static func park(in parks: WorldParkIndex, round ask: WorldPeakAsk, language: FernletLanguage) -> Park? {
        let centre = ask.centre
        let point = WebMercator.geo(x: centre.x - centre.x.rounded(.down), y: centre.y)
        guard let found = parks.namedPark(at: point) else { return nil }
        let unit = WebMercator.unit(found.region.point(of: found.park.label))
        return Park(name: WorldViewNames.pick(found.park.name, in: language),
                    label: found.park.holdsLabel ? CGPoint(x: near(unit.x, to: centre.x), y: unit.y) : nil)
    }

    /// `x` on the turn round the world nearest to `centre`.
    private static func near(_ x: Double, to centre: Double) -> Double { x + (centre - x).rounded() }
}

/// What already stands on Home's screen, which a peak or a park's name keeps clear of.
nonisolated struct WorldPeakStanding {
    /// Buildings, tags, landmarks and Home's buttons.
    var taken: [CGRect] = []
    /// Where Sprout's feet stand, when on the map.
    var feet: CGPoint?
    /// Where a park's name goes when its own spot will not do: the middle of its top edge, under the photo prints.
    var pin = CGPoint.zero
    /// The widest a park's name may be.
    var width: CGFloat = 0
    /// The open iPhone Duo's fold with its margins, from left to right: no name lies across it. Nil on any other screen.
    var fold: ClosedRange<CGFloat>?
}

/// Where the peaks and the park's name stand on one screen (pure, so the tests drive it; the owner's picks 7 to 16 of
/// 2026-12-28).
///
/// - **Peaks**, highest first, at most ``maxPeaks``: one shows when its mountain and its plate are clear of everything
///   standing, of Home's buttons and of every higher peak. One right behind Sprout shows its name alone, under Sprout's feet.
///   A plate across the open iPhone Duo's fold moves to its mountain's side of it.
/// - **The park's name**, one at a time: at its label, when the whole plate is on screen and clear of all of that, peaks
///   and the fold too; else at ``WorldPeakStanding/pin``, where it counts as a button and the peaks under it give way.
nonisolated struct WorldPeakLayout {
    /// One peak on screen.
    struct Peak: Identifiable {
        let peak: WorldPeakGround.Peak
        /// Where its mountain's foot stands; nil when the name shows alone.
        let foot: CGPoint?
        /// The middle of its plate's top edge.
        let plate: CGPoint

        /// The peak's own.
        var id: String { peak.id }
    }

    /// The park's name on screen.
    struct Park {
        /// The whole name, for VoiceOver.
        let name: String
        /// The name as its plate has it.
        let lines: [String]
        /// The middle of the plate's top edge.
        let plate: CGPoint
        /// Whether it is at the top, not at the park's label.
        let isPinned: Bool
    }

    /// The most peaks on one screen.
    static let maxPeaks = 12
    /// The most letters of a peak's name, and lines of a park's.
    static let maxLetters = 30, maxParkLines = 2
    /// The drawn mountain round its foot: half its width, its height, and what is below the foot.
    static let mountain = (half: CGFloat(24), up: CGFloat(35), down: CGFloat(1))
    /// How far below a peak its plate starts.
    static let plateDrop: CGFloat = 5
    /// How near the screen's sides a plate may come.
    static let edge: CGFloat = 4

    /// The peaks, highest first.
    let peaks: [Peak]
    /// The park's name.
    let park: Park?

    /// Lays `ground` out on a screen of `size` that shows `viewport`; `scale` is how much larger than usual the text is.
    init(_ ground: WorldPeakGround, viewport: MapViewport, size: CGSize, standing: WorldPeakStanding, scale: CGFloat = 1) {
        guard viewport.isUsable, size.width > 0, size.height > 0 else { (peaks, park) = ([], nil); return }
        let free = Self.peaks(ground.peaks, viewport: viewport, size: size, standing: standing, scale: scale)
        guard let park = ground.park, standing.width > 0 else { (peaks, self.park) = (free.shown, nil); return }
        let lines = Self.parkLines(park.name, width: standing.width, scale: scale), plate = Self.parkSize(lines, scale: scale)
        let sprout = standing.feet.map { [Self.sprout(at: $0)] } ?? []
        if let label = park.label {
            let point = viewport.screenPoint(x: label.x, y: label.y, in: size)
            let rect = CGRect(x: point.x - plate.width / 2, y: point.y - plate.height / 2, width: plate.width, height: plate.height)
            let screen = CGRect(origin: .zero, size: size).insetBy(dx: Self.edge, dy: Self.edge)
            if screen.contains(rect), !Self.crosses(rect, standing.fold), !Self.meets(rect, standing.taken + sprout + free.taken) {
                peaks = free.shown
                self.park = Park(name: park.name, lines: lines, plate: CGPoint(x: rect.midX, y: rect.minY), isPinned: false)
                return
            }
        }
        let rect = CGRect(x: standing.pin.x - plate.width / 2, y: standing.pin.y, width: plate.width, height: plate.height)
        // Large text and a tall notice can push the top spot down to Sprout: then no name.
        guard !Self.meets(rect, sprout), rect.maxY < size.height else { (peaks, self.park) = (free.shown, nil); return }
        var crowded = standing
        crowded.taken.append(rect)
        peaks = Self.peaks(ground.peaks, viewport: viewport, size: size, standing: crowded, scale: scale).shown
        self.park = Park(name: park.name, lines: lines, plate: standing.pin, isPinned: true)
    }

    /// The peaks that show, and the room they take. Bounded: ``WorldPeakGround/maxPeaks`` peaks, each against what stands
    /// and at most ``maxPeaks`` others.
    private static func peaks(_ peaks: [WorldPeakGround.Peak], viewport: MapViewport, size: CGSize, standing: WorldPeakStanding,
                              scale: CGFloat) -> (shown: [Peak], taken: [CGRect]) {
        let screen = CGRect(origin: .zero, size: size).insetBy(dx: 8, dy: 8), sprout = standing.feet.map(sprout(at:))
        var shown: [Peak] = [], taken: [CGRect] = []
        for peak in peaks where shown.count < maxPeaks {
            let point = viewport.screenPoint(x: peak.x, y: peak.y, in: size)
            guard screen.contains(point) else { continue }
            let plate = plateSize(peak.name, scale: scale)
            if let feet = standing.feet, let sprout, sprout.contains(point) {
                // On a summit: the name alone, just under Sprout's shadow, as a found landmark's.
                let top = feet.y + WorldLandmarkPlateRule.shadowDrop + WorldLandmarkPlateRule.gapBelow
                let rect = held(plate, middle: point.x, top: top, width: size.width, fold: standing.fold)
                guard !meets(rect, standing.taken + taken) else { continue }
                taken.append(rect)
                shown.append(Peak(peak: peak, foot: nil, plate: CGPoint(x: rect.midX, y: top)))
                continue
            }
            let art = CGRect(x: point.x - mountain.half, y: point.y - mountain.up, width: mountain.half * 2, height: mountain.up + mountain.down)
            let rect = held(plate, middle: point.x, top: point.y + plateDrop, width: size.width, fold: standing.fold)
            let others = standing.taken + taken + (sprout.map { [$0] } ?? [])
            guard !meets(art, others), !meets(rect, others) else { continue }
            taken += [art, rect]
            shown.append(Peak(peak: peak, foot: point, plate: CGPoint(x: rect.midX, y: rect.minY)))
        }
        return (shown, taken)
    }

    /// Sprout with its shadow, as drawn on the map.
    static func sprout(at feet: CGPoint) -> CGRect {
        CGRect(x: feet.x - 30, y: feet.y - 66, width: 60, height: 66 + WorldLandmarkPlateRule.shadowDrop)
    }

    /// A plate of `size` round `middle`, moved in from the screen's sides, and off the `fold` to the side `middle` is on.
    private static func held(_ size: CGSize, middle: CGFloat, top: CGFloat, width: CGFloat, fold: ClosedRange<CGFloat>?) -> CGRect {
        var rect = CGRect(x: max(min(middle - size.width / 2, width - edge - size.width), edge), y: top, width: size.width, height: size.height)
        if let fold, crosses(rect, fold) {
            rect.origin.x = middle < (fold.lowerBound + fold.upperBound) / 2 ? fold.lowerBound - size.width : fold.upperBound
        }
        return rect
    }

    /// Whether `rect` lies on the `fold` or its margins.
    private static func crosses(_ rect: CGRect, _ fold: ClosedRange<CGFloat>?) -> Bool {
        guard let fold else { return false }
        return rect.minX < fold.upperBound && rect.maxX > fold.lowerBound
    }

    /// Whether `rect` lies over any of `others` by more than ``WorldNameTagLayout/tolerance``.
    private static func meets(_ rect: CGRect, _ others: [CGRect]) -> Bool {
        let core = rect.insetBy(dx: WorldNameTagLayout.tolerance, dy: WorldNameTagLayout.tolerance)
        return others.contains { $0.intersects(core) }
    }

    // MARK: Plates

    /// The width of `text` in 12-pt DM Sans Bold at `letter` points a letter; a Chinese, Japanese or Korean one is as wide
    /// as it is high.
    private static func width(_ text: String, letter: CGFloat) -> CGFloat {
        text.reduce(0) { $0 + (($1.unicodeScalars.first?.value ?? 0) >= 0x1100 ? max(letter, 13) : letter) }
    }

    /// A peak's plate for `name`: 12-pt letters, 9 and 4 points of padding.
    static func plateSize(_ name: String, scale: CGFloat) -> CGSize {
        CGSize(width: width(WorldViewLandMarks.cut(name, to: maxLetters), letter: 6.9) * scale + 18, height: 16 * scale + 8)
    }

    /// A park's plate for `lines` of capitals with wide spacing: 11 and 4 points of padding.
    static func parkSize(_ lines: [String], scale: CGFloat) -> CGSize {
        let widest = lines.map { width($0, letter: 9.2) }.max() ?? 0
        return CGSize(width: widest * scale + 22, height: 16 * scale * CGFloat(lines.count) + 8)
    }

    /// A park's name on one line when that is no wider than `width`, else on two split as evenly as its words allow, each cut
    /// with three dots only when it is still too wide. Bounded: the name's words.
    static func parkLines(_ name: String, width: CGFloat, scale: CGFloat) -> [String] {
        let fits = { (text: String) in parkSize([text], scale: scale).width <= width }
        guard !fits(name) else { return [name] }
        let words = name.split(separator: " ").map(String.init)
        let splits = words.indices.dropFirst().map { [words[..<$0].joined(separator: " "), words[$0...].joined(separator: " ")] }
        let best = splits.min { parkSize($0, scale: scale).width < parkSize($1, scale: scale).width } ?? [name]
        return best.prefix(maxParkLines).map { line in
            guard !fits(line) else { return line }
            let letters = (2..<max(line.count, 3)).last { fits(WorldViewLandMarks.cut(line, to: $0)) }
            return WorldViewLandMarks.cut(line, to: letters ?? 2)
        }
    }
}
