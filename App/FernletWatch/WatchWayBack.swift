//
//  WatchWayBack.swift
//  Fernlet
//
//  "Back to start" on the Apple Watch (watch plan step 10b, pick G, 2026-12-21): back along the person's own line, with no
//  connection and no iPhone.
//
//  - The line followed is the one recorded up to the tap. What the run records after it, the way back included, never joins.
//  - The way is the line walked backwards, but for the parts between two passes of the same place: someone who went out and
//    halfway back on one path is not sent out again, and a loop walked in between is left out (``WatchLineBack``).
//  - The place on the way moves along it with the person. Another pass that only runs beside it takes over once the person
//    is clearly on that one and not on theirs.
//  - Ground the watch did not record (a pause, no signal) is not the person's line: nobody is told they left it there.
//  - Nothing is decided on one reading. What it takes has to hold for three seconds, and the way back onto the line has a
//    margin, so readings that jump about 40 m or 30 m don't tap again and again.
//
//  Compiled into the watch app, whose keeper holds one, and the iPhone app, whose tests walk it. Pure: the time is the
//  readings', and the start time is the caller's.
//

import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// The line the map's top plate shows while going back.
nonisolated enum WatchWayBackPlate: Hashable, Sendable {
    /// "1.8 km back": the metres left along the way.
    case left(metres: Double)
    /// "Off your line".
    case offLine
    /// "Back at the start", for ``WatchWayBack/arrivedSeconds``.
    case arrived
}

/// Going back to where the line began: the way still to follow, how far it is, where to point, and what to say.
nonisolated struct WatchWayBack: Sendable {
    /// A tap on the wrist a reading calls for. Stopping by hand calls for none.
    enum Tap: Hashable, Sendable {
        case strayed, rejoined, arrived
    }

    /// Farther than this from the line is off it, in metres (pick G).
    static let strayMetres = 40.0
    /// Back on it is nearer than this: 10 m less, about the error of a good reading, so one tap answers the other.
    static let rejoinMetres = 30.0
    /// The start is reached within this, in metres (pick G).
    static let startMetres = 30.0
    /// How long "Back at the start" shows, in seconds (pick G).
    static let arrivedSeconds: TimeInterval = 10
    /// What a change takes: at least two readings that say so, this many seconds apart, and none between that doesn't.
    static let settleSeconds: TimeInterval = 3
    /// Someone who never got farther than this from the start has not come back to it: they are at the start only within
    /// ``atStartMetres``.
    static let awayMetres = 40.0
    static let atStartMetres = 10.0
    /// At the start the way is nearly over too. A pass 25 m from the flag with the hill still to come is not the start.
    static let lastMetres = 60.0
    /// How far along the way the pointer looks, in metres, so it is steady and leads back onto it.
    static let lookAheadMetres = 25.0
    /// How far along the way, either side of the last place, the next one is looked for, in metres, with what the person
    /// moved in between, as far as anyone could in that time: one wild reading doesn't reach another part of the way.
    static let searchMetres = 60.0
    /// Another part of the line takes over when it is nearer by more than this, in metres, or by the reading's own error if
    /// that is more: two legs of a hairpin path 20 m apart don't swap when a reading is off by half of that.
    static let otherPassMetres = 15.0

    /// Where the person stands with the way.
    private enum Stage: Hashable {
        /// On it.
        case following
        /// More than ``strayMetres`` from the line.
        case off
        /// On ground the watch did not record, with the line's next part ahead.
        case crossing
        case arrived
    }

    /// Something that must hold a while before it counts.
    private struct Settling {
        private var since: Date?

        /// Notes whether it holds at `date`. Whether it has long enough.
        mutating func holds(_ holding: Bool, at date: Date) -> Bool {
            guard holding else {
                since = nil
                return false
            }
            guard let since else {
                self.since = date
                return false
            }
            return date.timeIntervalSince(since) >= WatchWayBack.settleSeconds
        }
    }

    private let line: WatchLineBack
    /// The way still to follow, from the place it was last worked out at to the start.
    private var way: WatchTrack
    /// The place on ``way``.
    private var place: WatchTrack.Foot
    private var stage = Stage.following
    private var straying = Settling()
    private var returning = Settling()
    private var changingPass = Settling()
    private var arriving = Settling()
    /// Whether the person was ever farther than ``awayMetres`` from the start.
    private var wasAway: Bool
    /// Whether the line had gone away and come back to the start by itself when the person asked: a round finished at its
    /// own door is at the start at once, not a whole round from it.
    private let cameRound: Bool
    /// The latest reading taken in, and where it was.
    private var latest: (at: Date, spot: WatchTrack.Spot)?
    private let begunAt: Date

    /// Which way to go, in degrees from north: along the way, or to the nearest part of the line while off it. Nil once
    /// arrived, and while standing on the very place.
    private(set) var direction: Double?

    /// Goes back along the first `count` of `points` (nil: all), from `here` (nil: where the line ends), at `date`. Nil for
    /// a line of fewer than two points, which leads nowhere.
    init?(points: [GeoPoint], count: Int? = nil, here: GeoPoint? = nil, at date: Date) {
        let walked = points.prefix(count ?? points.count)
        guard walked.count >= 2, let start = walked.first, start.isValid else { return nil }
        line = WatchLineBack(walked, from: start)
        way = line.way(from: line.end)
        place = WatchTrack.Foot(index: 0, spot: line.end.spot, along: 0, distance: 0)
        begunAt = date
        // Where the line ended, and what it recorded since when the app starts again in the middle.
        let since = points.suffix(from: walked.count - 1) + [here].compactMap(\.self)
        wasAway = since.contains { $0.distance(to: start) > Self.awayMetres }
        cameRound = (walked.last?.distance(to: start) ?? .infinity) <= Self.startMetres
            && walked.contains { $0.distance(to: start) > Self.awayMetres }
        point(from: here.map(line.track.spot) ?? line.end.spot)
    }

    /// Whether the person is still on the way back. False once arrived: "Back at the start" then stays a while.
    var isFollowing: Bool { stage != .arrived }

    /// Where the flag stands: where the line began.
    var start: GeoPoint { line.track.origin }

    /// The metres left along the way, straight only over ground the watch did not record.
    var metresLeft: Double {
        switch stage {
        case .arrived: return 0
        case .following, .off: return way.length - place.along
        case .crossing:
            guard let far = gapAhead, let here = latest?.spot else { return way.length - place.along }
            return here.distance(to: way.spots[far]) + way.length - way.lengths[far]
        }
    }

    /// What the top plate shows.
    var plate: WatchWayBackPlate {
        switch stage {
        case .following, .crossing: .left(metres: metresLeft)
        case .off: .offLine
        case .arrived: .arrived
        }
    }

    /// The way still to follow, from the person's place on it to the start: one list of points for each stretch the watch
    /// recorded, with nothing between two of them. Empty once arrived. Work it out once a drawing: it can be long.
    var trail: [[GeoPoint]] {
        guard stage != .arrived else { return [] }
        var stretches = [[way.point(of: place.spot)]]
        for index in way.spots.indices.dropFirst(place.index + 1) {
            if way.isUnseen[index] { stretches.append([]) }
            stretches[stretches.count - 1].append(way.point(of: way.spots[index]))
        }
        return stretches.filter { $0.count >= 2 }
    }

    /// Takes in where the person is. The tap it calls for, or nil. An approximate or poor reading (worse than one that may
    /// join a line), one from before going back, and one out of order say nothing: everything stays as it was.
    mutating func heard(_ reading: RouteReading) -> Tap? {
        guard stage != .arrived, reading.isPrecise, reading.point.isValid, reading.accuracy <= RouteLineRules.maxAccuracy,
              reading.at > latest?.at ?? begunAt else { return nil }
        let here = line.track.spot(of: reading.point)
        let moved = latest.map { before in
            min(1.5 * before.spot.distance(to: here), RouteLineRules.rideSpeedCap * reading.at.timeIntervalSince(before.at))
        } ?? 0
        latest = (reading.at, here)
        let onWay = way.nearest(to: here, within: Self.searchMetres + moved, of: place)
        // On the way for sure, no other part of the line needs a look, which is what a long line costs.
        let onLine = onWay.distance <= Self.otherPassMetres ? nil : line.track.nearest(to: here)
        if hasArrived(here, onWay: onWay, at: reading.at) {
            stage = .arrived
            direction = nil
            return .arrived
        }
        let tap = follow(here, onWay: onWay, onLine: onLine, reading)
        aim(from: here, onWay: onWay, onLine: onLine)
        return tap
    }

    /// Whether the person has come back to the start.
    private mutating func hasArrived(_ here: WatchTrack.Spot, onWay: WatchTrack.Foot, at date: Date) -> Bool {
        let metres = here.distance(to: line.track.spots[0])
        if metres > Self.awayMetres { wasAway = true }
        let left = way.length - (onWay.distance <= Self.strayMetres ? onWay : place).along
        // Off the line altogether, there is no other pass to mistake for the last one.
        let isLast = left <= Self.lastMetres || stage == .off
        let cameBack = cameRound || (wasAway && isLast)
        return arriving.holds(metres <= Self.atStartMetres || (metres <= Self.startMetres && cameBack), at: date)
    }

    /// Moves the place along with the person, and says when they left the line or came back to it.
    private mutating func follow(
        _ here: WatchTrack.Spot, onWay: WatchTrack.Foot, onLine: WatchTrack.Foot?, _ reading: RouteReading
    ) -> Tap? {
        let nearest = min(onWay.distance, onLine?.distance ?? .infinity)
        let margin = max(Self.otherPassMetres, reading.accuracy)
        // The other part of the line the person is on instead, if any.
        let other = onLine.flatMap { $0.distance + margin < onWay.distance ? $0 : nil }
        guard stage == .following else {
            guard returning.holds(nearest <= Self.rejoinMetres, at: reading.at) else { return nil }
            let wasOff = stage == .off
            enter(.following)
            move(to: other, or: onWay)
            return wasOff ? .rejoined : nil
        }
        if straying.holds(nearest > Self.strayMetres, at: reading.at) {
            let isGap = gapAhead != nil
            enter(isGap ? .crossing : .off)
            return isGap ? nil : .strayed
        }
        let changes = changingPass.holds(other != nil, at: reading.at)
        if changes {
            enter(.following)
            move(to: other, or: onWay)
        } else if other == nil, onWay.distance <= Self.strayMetres {
            place = onWay
        }
        return nil
    }

    /// Goes to `stage`, with nothing half decided left over.
    private mutating func enter(_ stage: Stage) {
        self.stage = stage
        straying = Settling()
        returning = Settling()
        changingPass = Settling()
    }

    /// Goes on from `other`, a place on another part of the line, or else from `onWay`.
    private mutating func move(to other: WatchTrack.Foot?, or onWay: WatchTrack.Foot) {
        guard let other else {
            place = onWay
            return
        }
        way = line.way(from: other)
        place = WatchTrack.Foot(index: 0, spot: other.spot, along: 0, distance: 0)
    }

    /// The far end of the unrecorded ground the way comes to within ``strayMetres`` of the place, by its place in ``way``.
    private var gapAhead: Int? {
        for index in way.spots.indices.dropFirst(place.index + 1) {
            guard way.lengths[index - 1] - place.along <= Self.strayMetres else { return nil }
            if way.isUnseen[index] { return index }
        }
        return nil
    }

    /// Points the way from `here`: along it, to the nearest part of the line, or over to where the line goes on.
    private mutating func aim(from here: WatchTrack.Spot, onWay: WatchTrack.Foot, onLine: WatchTrack.Foot?) {
        switch stage {
        case .arrived: direction = nil
        case .following: point(from: here)
        case .off:
            let nearest = onLine.flatMap { $0.distance < onWay.distance ? $0 : nil } ?? onWay
            direction = here.direction(to: nearest.spot) ?? direction
        case .crossing:
            guard let far = gapAhead else { return }
            direction = here.direction(to: way.spots[far]) ?? direction
        }
    }

    /// Points from `here` along the way, a little ahead.
    private mutating func point(from here: WatchTrack.Spot) {
        direction = here.direction(to: way.spot(at: place.along + Self.lookAheadMetres, after: place.index)) ?? direction
    }
}

/// Spots joined in order, on a flat map in metres round an origin, with how far along each one is.
nonisolated struct WatchTrack: Sendable {
    /// A place in metres east and north of the origin.
    struct Spot: Hashable, Sendable {
        let x: Double
        let y: Double

        func distance(to other: Spot) -> Double {
            let east = other.x - x, north = other.y - y
            return (east * east + north * north).squareRoot()
        }

        /// The way to `other` in degrees from north, 0 to 360; nil when they are the same place, within a metre.
        func direction(to other: Spot) -> Double? {
            guard distance(to: other) >= 1 else { return nil }
            let degrees = atan2(other.x - x, other.y - y) * 180 / .pi
            return degrees < 0 ? degrees + 360 : degrees
        }
    }

    /// The nearest place on a track: on the piece that starts at `index`, `along` metres from the track's first spot.
    struct Foot: Sendable {
        let index: Int
        let spot: Spot
        let along: Double
        /// How far the person is from it, in metres.
        let distance: Double
    }

    /// The place on Earth the metres are counted from.
    let origin: GeoPoint
    private(set) var spots: [Spot] = []
    /// How far along each spot is, in metres.
    private(set) var lengths: [Double] = []
    /// Whether the piece that ends at each spot was not recorded.
    private(set) var isUnseen: [Bool] = []

    init(origin: GeoPoint) { self.origin = origin }

    /// All of it, in metres.
    var length: Double { lengths.last ?? 0 }

    func spot(of point: GeoPoint) -> Spot {
        let metres = point.metres(from: origin)
        return Spot(x: metres.east, y: metres.north)
    }

    func point(of spot: Spot) -> GeoPoint { origin.offset(east: spot.x, north: spot.y) }

    /// Goes on to `spot`, over ground not recorded when `unseen`.
    mutating func append(_ spot: Spot, unseen: Bool = false) {
        lengths.append(length + (spots.last?.distance(to: spot) ?? 0))
        spots.append(spot)
        isUnseen.append(unseen && spots.count > 1)
    }

    /// The nearest recorded place to `here`, on the whole track.
    func nearest(to here: Spot) -> Foot { nearest(to: here, on: spots.indices) }

    /// The nearest recorded place to `here` within `metres` along the track of `place`.
    func nearest(to here: Spot, within metres: Double, of place: Foot) -> Foot {
        var first = place.index, last = place.index
        for index in stride(from: place.index - 1, through: 0, by: -1) {
            guard place.along - lengths[index + 1] <= metres else { break }
            first = index
        }
        for index in spots.indices.dropFirst(place.index + 1) {
            guard lengths[index] - place.along <= metres else { break }
            last = index
        }
        return nearest(to: here, on: first..<(last + 1))
    }

    /// The nearest place to `here` on the pieces that start in `range`. A piece not recorded has only its two ends.
    private func nearest(to here: Spot, on range: Range<Int>) -> Foot {
        var best = (index: range.lowerBound, share: 0.0, squared: Double.infinity)
        for index in range {
            let from = spots[index]
            var share = 0.0, x = from.x, y = from.y
            if index + 1 < spots.count, !isUnseen[index + 1] {
                let east = spots[index + 1].x - from.x, north = spots[index + 1].y - from.y
                let squared = east * east + north * north
                if squared > 0 { share = min(1, max(0, ((here.x - x) * east + (here.y - y) * north) / squared)) }
                x += share * east
                y += share * north
            }
            let squared = (here.x - x) * (here.x - x) + (here.y - y) * (here.y - y)
            if squared < best.squared { best = (index, share, squared) }
        }
        return foot(on: best.index, share: best.share, distance: best.squared.squareRoot())
    }

    private func foot(on index: Int, share: Double, distance: Double) -> Foot {
        guard share > 0 else { return Foot(index: index, spot: spots[index], along: lengths[index], distance: distance) }
        let from = spots[index], to = spots[index + 1]
        return Foot(index: index, spot: Spot(x: from.x + share * (to.x - from.x), y: from.y + share * (to.y - from.y)),
                    along: lengths[index] + share * (lengths[index + 1] - lengths[index]), distance: distance)
    }

    /// The place `along` metres on, looked for from the piece that starts at `index`; the last spot past the end.
    func spot(at along: Double, after index: Int) -> Spot {
        for next in spots.indices.dropFirst(index + 1) where lengths[next] >= along {
            let step = lengths[next] - lengths[next - 1], from = spots[next - 1], to = spots[next]
            guard step > 0 else { return to }
            let share = max(0, (along - lengths[next - 1]) / step)
            return Spot(x: from.x + share * (to.x - from.x), y: from.y + share * (to.y - from.y))
        }
        return spots[spots.count - 1]
    }
}

/// The line walked so far, and the way back along it from any place on it.
///
/// The way goes backwards along the line. Where an earlier pass comes within ``meetingMetres`` of it, the way goes on from
/// the earliest such pass, so what lay between is left out: the walk out and back again, a loop, laps, an hour of standing
/// about. Passes that stay farther apart (two legs of a hairpin path, two banks of a stream) are not joined.
nonisolated struct WatchLineBack: Sendable {
    /// Two passes meet where they come this near, in metres. Two walks of one path do so again and again, even when the
    /// readings are some metres off; two legs of a path 20 m apart hardly ever.
    static let meetingMetres = 5.0
    /// The person's own place may be this far from the other pass, in metres: halfway back on the path they came out on,
    /// they are not sent out again first to where the two passes meet.
    static let ownPlaceMetres = 12.0
    /// Two places on the line are two passes only with more of it than this between them, in metres.
    static let passMetres = 30.0
    /// The longest step between two readings that still says where the person went, in metres. Over a longer one (a pause, no
    /// signal) the ground between is not known: twice ``WatchWayBack/strayMetres``, so no place on a shorter one is farther
    /// than that from both ends.
    static let longestStep = 80.0

    /// The line, with spots added so that none is farther than ``meetingMetres`` from the next but over ground not recorded.
    let track: WatchTrack
    /// The first spot in each square of ``meetingMetres``, and for each spot the next one in its square.
    private let firstIn: [Square: Int]
    private let nextIn: [Int]

    /// A square of the ground, ``meetingMetres`` wide.
    private struct Square: Hashable {
        let column: Int
        let row: Int

        init(_ spot: WatchTrack.Spot, east: Int = 0, north: Int = 0) {
            column = Int((spot.x / WatchLineBack.meetingMetres).rounded(.down)) + east
            row = Int((spot.y / WatchLineBack.meetingMetres).rounded(.down)) + north
        }
    }

    /// The line through `points`, in metres from `start`.
    init(_ points: ArraySlice<GeoPoint>, from start: GeoPoint) {
        var track = WatchTrack(origin: start)
        for point in points where point.isValid {
            let spot = track.spot(of: point)
            guard let last = track.spots.last else {
                track.append(spot)
                continue
            }
            let step = last.distance(to: spot), isUnseen = step > Self.longestStep
            let pieces = isUnseen ? 1 : max(1, Int((step / Self.meetingMetres).rounded(.up)))
            for piece in 1..<pieces {
                let share = Double(piece) / Double(pieces)
                track.append(WatchTrack.Spot(x: last.x + share * (spot.x - last.x), y: last.y + share * (spot.y - last.y)))
            }
            track.append(spot, unseen: isUnseen)
        }
        var first: [Square: Int] = [:], next = [Int](repeating: -1, count: track.spots.count)
        for index in track.spots.indices.reversed() {
            let square = Square(track.spots[index])
            next[index] = first[square] ?? -1
            first[square] = index
        }
        self.track = track
        firstIn = first
        nextIn = next
    }

    /// Where the line ends.
    var end: WatchTrack.Foot {
        let last = track.spots.count - 1
        return WatchTrack.Foot(index: last, spot: track.spots[last], along: track.length, distance: 0)
    }

    /// The way back to the start from `foot`, a place on the line.
    func way(from foot: WatchTrack.Foot) -> WatchTrack {
        var way = WatchTrack(origin: track.origin)
        way.append(foot.spot)
        var here = foot.spot, along = foot.along, next = foot.index
        // The spot at or before the place is on the same recorded piece.
        var isUnseen = false
        // Bounded: every turn goes at least one spot back.
        for _ in 0...foot.index {
            guard next >= 0 else { break }
            // From the person's own place the first look reaches farther.
            if let earlier = way.spots.count == 1 ? earliest(near: foot) : earliest(near: here, along: along, before: next) {
                next = earlier
                isUnseen = false
            }
            way.append(track.spots[next], unseen: isUnseen)
            here = track.spots[next]
            along = track.lengths[next]
            isUnseen = track.isUnseen[next]
            next -= 1
        }
        return way
    }

    /// The earliest spot that is another pass of `foot`, the person's own place; nil for none.
    private func earliest(near foot: WatchTrack.Foot) -> Int? {
        track.spots.indices.prefix(foot.index + 1).first {
            foot.along - track.lengths[$0] > Self.passMetres && track.spots[$0].distance(to: foot.spot) <= Self.ownPlaceMetres
        }
    }

    /// The earliest spot before `limit` that is another pass of the place `here`, `along` metres on; nil for none.
    private func earliest(near here: WatchTrack.Spot, along: Double, before limit: Int) -> Int? {
        var best = limit
        for east in -1...1 {
            for north in -1...1 {
                var index = firstIn[Square(here, east: east, north: north)] ?? -1
                // Spots of a square come in the line's order, so the first that is near is its earliest.
                while index >= 0, index < best, along - track.lengths[index] > Self.passMetres {
                    if track.spots[index].distance(to: here) <= Self.meetingMetres { best = index }
                    index = nextIn[index]
                }
            }
        }
        return best < limit ? best : nil
    }
}
