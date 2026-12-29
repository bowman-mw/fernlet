//
//  WatchMapRules.swift
//  Fernlet
//
//  The rules of the map page on the Apple Watch (watch plan step 10b, picks B, D, E, F, H, K and L, 2026-12-21): whether
//  there is a map, when location is read for it, how far each zoom step reaches, where a place falls on the screen, how
//  long the scale bar is, which way the pointer looks, and which plates the first screen carries.
//
//  Compiled into the watch app, whose map draws by them, and the iPhone app, whose tests run them. Pure values: nothing here
//  reads a sensor, the clock or a file.
//

import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// What Fernlet on the watch may know of where the person is.
nonisolated enum WatchLocationAccess: Hashable, Sendable, CaseIterable {
    /// watchOS hasn't asked yet.
    case notAsked
    /// Location is off, for Fernlet or for the watch.
    case off
    /// Only approximate location is allowed: no reading would join a line.
    case approximate
    /// Precise location, while Fernlet is in use.
    case precise
}

/// When the watch shows the map, and when it reads location for it.
nonisolated enum WatchMapRules {
    /// Whether there is a map at all (pick L). With location off, Fernlet opens on today's page as built. With only an
    /// approximate location too: a map a few kilometres off would show the wrong streets with Sprout on them, the iPhone
    /// would cut the wrong piece of forest, and there is no approved line that says so. Before the question is answered
    /// there is nothing to show either.
    static func hasMap(_ access: WatchLocationAccess) -> Bool { access == .precise }

    /// The pages of a workout (pick B): the map is the one left of the workout, in a workout outdoors alone.
    static func hasMapPage(isOutdoors: Bool, access: WatchLocationAccess) -> Bool { isOutdoors && hasMap(access) }

    /// Whether location and the compass are read for the map: only while it is the page in front, with nothing opened over
    /// it and the wrist up. A workout being recorded reads location by its own rule, whatever this says.
    static func readsLocation(isPageInFront: Bool, isCovered: Bool, isWristDown: Bool) -> Bool {
        isPageInFront && !isCovered && !isWristDown
    }

    /// Where the pointer beside Sprout looks, in degrees clockwise from the top of the screen. North is always up (pick D),
    /// so a direction from north is already that. Going back it is the way back, never the way the person faces. Nil draws
    /// no pointer: nobody knows, or the compass isn't read because the wrist is down.
    static func pointer(heading: Double?, wayBack: Double?, isGoingBack: Bool, isWristDown: Bool) -> Double? {
        if isGoingBack { return wayBack }
        return isWristDown ? nil : heading
    }

    /// How long "No street map here. Your line still works." stands in place of the scale bar (pick H), in seconds.
    static let noStreetsSeconds = 4.0

    /// Whether that line is due: the streets are gone, on the map of a workout, and it wasn't said for this loss yet
    /// (`losses` counts them, `said` is the last one told). The first screen has no line to speak of.
    static func saysNoStreets(isConnected: Bool, isWorkout: Bool, losses: Int, said: Int) -> Bool {
        !isConnected && isWorkout && losses != said
    }

    /// OpenStreetMap's credit, for the water on the map: the iPhone's own (`WorldOpenStreetMapCredit.notice`), never
    /// localized. The watch can't open the page the iPhone's links, which is why Acknowledgments there names this map.
    static let credit = "© OpenStreetMap"

    /// How long it stands under the name, in seconds (owner, 2026-12-28, pick B): the least the OSMF's attribution guideline
    /// asks before a credit may go by itself.
    static let creditSeconds = 5.0

    /// Whether it stands there now: once the map draws the iPhone's piece where somebody sees it, until it has stood for
    /// ``creditSeconds`` in one go (`wasSeen`). A wrist that goes down sooner, or a swipe away, starts it over.
    static func showsCredit(drawsPiece: Bool, isInSight: Bool, wasSeen: Bool) -> Bool {
        drawsPiece && isInSight && !wasSeen
    }
}

/// The three steps the map zooms between (pick F): how far across the screen reaches.
nonisolated enum WatchMapZoom: Int, CaseIterable, Sendable {
    case near, middle, far

    /// Metres from the left edge of the screen to the right.
    var metres: Double {
        switch self {
        case .near: 300
        case .middle: 800
        case .far: 2_000
        }
    }

    /// One step closer, or nil at the closest.
    var closer: WatchMapZoom? { WatchMapZoom(rawValue: rawValue - 1) }
    /// One step farther, or nil at the farthest.
    var farther: WatchMapZoom? { WatchMapZoom(rawValue: rawValue + 1) }

    /// The step the Crown stands at: turned up zooms in, as in Apple Maps.
    init(crown: Double) {
        let last = Self.allCases.count - 1
        let turned = crown.isFinite ? min(max(Int(crown.rounded()), 0), last) : 0
        self = WatchMapZoom(rawValue: last - turned) ?? .near
    }

    /// Where the Crown stands at this step.
    var crown: Double { Double(Self.allCases.count - 1 - rawValue) }
}

/// What the screen shows of the world: a middle in Mercator units, and how many points a unit takes. The one measure the
/// streets, the forest, the line and Sprout are all placed by, so they stay together.
nonisolated struct WatchMapCamera: Hashable, Sendable {
    /// The middle of the screen.
    let x: Double
    let y: Double
    /// Points per Mercator unit.
    let perUnit: Double
    /// The screen, in points.
    let width: Double
    let height: Double

    /// The camera over `centre` at `zoom`, on a screen of `width` by `height`.
    init(centre: GeoPoint, zoom: WatchMapZoom, width: Double, height: Double) {
        let middle = WebMercator.unit(centre)
        x = middle.x
        y = middle.y
        self.width = width
        self.height = height
        perUnit = width / (zoom.metres * WebMercator.unitsPerMetre(at: Self.steady(centre.latitude)))
    }

    /// A latitude in tenths of a degree: the scale is the same for miles around, so the forest's picture keeps its size
    /// while the person moves. A step reaches at most 0.3 % too far or too near for it, at 60° north.
    private static func steady(_ latitude: Double) -> Double { (latitude * 10).rounded() / 10 }

    /// The screen's top left corner, in Mercator units.
    var minX: Double { x - width / 2 / perUnit }
    var minY: Double { y - height / 2 / perUnit }

    /// Points per metre on the ground at `latitude`.
    func pointsPerMetre(at latitude: Double) -> Double { perUnit * WebMercator.unitsPerMetre(at: latitude) }

    /// Where a Mercator position falls on the screen, in points from its top left.
    func spot(x: Double, y: Double) -> CGPoint {
        CGPoint(x: (x - self.x) * perUnit + width / 2, y: (y - self.y) * perUnit + height / 2)
    }

    /// Where `point` falls on the screen.
    func spot(of point: GeoPoint) -> CGPoint {
        let unit = WebMercator.unit(point)
        return spot(x: unit.x, y: unit.y)
    }

    /// Points nearer together than this, in screen points, draw as one.
    static let finest = 1.5
    /// How far past the edge a line is still drawn, in points: more than it is wide.
    static let margin = 12.0

    /// The parts of `line` that cross the screen, ready to draw. A line can hold 50,000 points: those that would fall on
    /// one another are passed over before any is worked out, and the parts off the screen are left out.
    func visible(_ line: some Collection<GeoPoint>) -> [[CGPoint]] {
        guard let first = line.first else { return [] }
        let eastward = perUnit / 360, northward = eastward / max(cos(first.latitude * .pi / 180), 0.01)
        var parts: [[CGPoint]] = [], part: [CGPoint] = [], kept = first, spot = spot(of: first)
        for (index, point) in line.enumerated().dropFirst() {
            let isLast = index == line.count - 1
            let east = (point.longitude - kept.longitude) * eastward, north = (point.latitude - kept.latitude) * northward
            guard isLast || abs(east) + abs(north) >= Self.finest else { continue }
            let next = self.spot(of: point)
            if crosses(from: spot, to: next) {
                part.append(contentsOf: part.isEmpty ? [spot, next] : [next])
            } else if !part.isEmpty {
                parts.append(part)
                part = []
            }
            kept = point
            spot = next
        }
        return part.isEmpty ? parts : parts + [part]
    }

    /// Whether the step from `a` to `b` may be seen: not when both ends lie past the same edge.
    private func crosses(from a: CGPoint, to b: CGPoint) -> Bool {
        let low = -Self.margin, right = width + Self.margin, bottom = height + Self.margin
        return !(a.x < low && b.x < low) && !(a.y < low && b.y < low) && !(a.x > right && b.x > right) && !(a.y > bottom && b.y > bottom)
    }
}

/// The ground a picture of the forest covers, in Mercator units: the screen with some to spare, so the person can walk a
/// good while before another is drawn.
nonisolated struct WatchForestFrame: Hashable, Sendable {
    let minX: Double
    let minY: Double
    /// Points per Mercator unit, the camera's.
    let perUnit: Double
    /// Its size in points.
    let width: Double
    let height: Double

    /// How far a picture reaches past the screen on each side, as a share of the screen's width.
    static let spare = 0.3
    /// With less than this left, the next picture is drawn, so it is there in time.
    static let least = 0.08

    /// The picture round what `camera` shows.
    init(round camera: WatchMapCamera) {
        let more = (camera.width * Self.spare).rounded()
        perUnit = camera.perUnit
        width = camera.width + 2 * more
        height = camera.height + 2 * more
        minX = camera.minX - more / camera.perUnit
        minY = camera.minY - more / camera.perUnit
    }

    /// Whether the picture still does for `camera`: the same scale and screen, and enough of it left on every side.
    func covers(_ camera: WatchMapCamera) -> Bool {
        let more = (camera.width * Self.spare).rounded()
        guard perUnit == camera.perUnit, width == camera.width + 2 * more, height == camera.height + 2 * more else { return false }
        let left = (camera.minX - minX) * perUnit, top = (camera.minY - minY) * perUnit, least = camera.width * Self.least
        return min(left, top, 2 * more - left, 2 * more - top) >= least
    }

    /// Where the picture's top left corner goes on `camera`'s screen, in points.
    func corner(on camera: WatchMapCamera) -> CGPoint { camera.spot(x: minX, y: minY) }
}

/// The scale bar: a round length and how long it is on the screen (pick E), in the units the iPhone shows distances in.
nonisolated struct WatchScaleBar: Hashable, Sendable {
    /// The length it stands for, as said.
    let length: Measurement<UnitLength>
    /// Its length on the screen, in points.
    let points: Double

    /// The longest it may be, in points.
    static let longest = 72.0
    private static let metric = [10, 20, 50, 100, 200, 500, 1_000].map { Measurement(value: $0, unit: UnitLength.meters) }
    private static let imperial = [50, 100, 200, 500].map { Measurement(value: $0, unit: UnitLength.feet) }
        + [0.25, 0.5, 1].map { Measurement(value: $0, unit: UnitLength.miles) }

    /// The longest round length that fits at `pointsPerMetre`; the shortest there is when none does.
    init?(pointsPerMetre: Double, imperial: Bool) {
        let lengths = imperial ? Self.imperial : Self.metric
        guard pointsPerMetre.isFinite, pointsPerMetre > 0, let shortest = lengths.first else { return nil }
        length = lengths.last { $0.converted(to: .meters).value * pointsPerMetre <= Self.longest } ?? shortest
        points = min(length.converted(to: .meters).value * pointsPerMetre, Self.longest)
    }

    /// "200 m", "500 ft" or "0.25 mi", as `locale` writes it.
    func text(locale: Locale) -> String {
        length.formatted(.measurement(width: .abbreviated, usage: .asProvided,
                                      numberFormatStyle: .number.precision(.fractionLength(0...2))).locale(locale))
    }
}

/// The eight directions VoiceOver names.
nonisolated enum WatchCompassPoint: Int, CaseIterable, Sendable {
    case north, northEast, east, southEast, south, southWest, west, northWest

    /// The one nearest `degrees` from north; nil for none.
    init?(degrees: Double?) {
        guard let degrees, degrees.isFinite else { return nil }
        let turned = Int((degrees / 45).rounded(.toNearestOrAwayFromZero).truncatingRemainder(dividingBy: 8))
        self.init(rawValue: (turned + 8) % 8)
    }
}

/// The plates on the first screen (picks K and P): everything today's first page says, on the map.
struct WatchHomePlates: Hashable {
    /// The plate along the bottom.
    enum Bottom: Hashable {
        /// The workout on offer, with the place it goes with when the person just arrived there.
        case start(title: String, canStart: Bool, place: WatchContext.Arrival.Place?)
        /// "No workout ready".
        case none
        /// Nothing: the gold plate says it all.
        case nothing
    }

    /// Finished workouts on the watch before the page says so.
    static let nearlyFull = 3

    /// How many finished workouts wait here for the iPhone, and how many more fit.
    let waiting: Int
    let room: Int
    /// Whether the gold "Reconnect your iPhone soon" shows. Full by size too (1 MB, step 9's pick G), which can come before
    /// the count.
    let isNearlyFull: Bool
    let bottom: Bottom

    /// The plates for `carrier`, on arriving at `arrival` (nil: nowhere).
    init(_ carrier: WatchRunCarrier, arrival: WatchContext.Arrival.Place?) {
        waiting = carrier.waiting.count
        room = carrier.isFull ? 0 : max(0, WatchRunCarrier.maxWaiting - carrier.waiting.count)
        isNearlyFull = carrier.waiting.count >= Self.nearlyFull || carrier.isFull
        if let plan = carrier.plan {
            bottom = .start(title: plan.title, canStart: carrier.canStart, place: carrier.canStart ? arrival : nil)
        } else {
            bottom = isNearlyFull ? .nothing : .none
        }
    }
}

/// A worn path's look by its level (faded, trodden, worn, well worn): the iPhone's dirt (`WornWaysStyle.dirt`), under the
/// forest.
nonisolated enum WatchWornLook {
    static let dirt: [UInt32] = [0xC9A97C, 0xC49A66, 0xA9794A, 0x8C5D33]
    /// The well-worn path's darker edge, and every path's with Increase Contrast.
    static let edge: UInt32 = 0x5A3A1E

    /// How wide a path is at `zoom`, in points.
    static func width(at zoom: WatchMapZoom) -> Double {
        switch zoom {
        case .near: 4
        case .middle: 3
        case .far: 2
        }
    }
}
