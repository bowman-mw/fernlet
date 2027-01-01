//
//  WatchTopoWords.swift
//  Fernlet
//
//  The names and numbers on the Apple Watch's topographic map (watch plan step 10c, build step 8), and where they go: each
//  once, clear of Sprout, the buttons, the plates and each other, and never on ground without a map. As in the drawings the
//  owner approved on 2026-12-29 (step 6, picks 3, 5, 6, 9, 11 and 12).
//
//  Compiled into the watch app, which writes them, and the iPhone app, whose tests run it. Pure values: how wide words are
//  is the caller's to measure.
//

import CoreGraphics
import Foundation

/// What may be written on a picture, in points from its top left corner.
nonisolated struct WatchTopoWords: Sendable {
    /// A kind of words, the first to be placed first.
    enum Kind: Int, Sendable, CaseIterable {
        /// A route's sign on its plum plate, and the name of one without a sign.
        case sign, route
        case trail, park
        /// A contour's height.
        case height
    }

    /// Words, and the lines they may stand along.
    struct Name: Sendable {
        let text: String
        let kind: Kind
        /// The higher goes first among its kind.
        var rank: Int
        var runs: [[CGPoint]]
        /// How long the runs are in all, in points.
        var length: Double
    }

    /// A peak, and what is written beside it; nil for one without a name.
    struct Peak: Sendable {
        let spot: CGPoint
        let metres: Int
        let text: String?
    }

    private(set) var names: [Name] = []
    var peaks: [Peak] = []
    /// Where each name is in ``names``, by its kind and words.
    private var places: [String: Int] = [:]

    /// The most names of a kind tried in one picture, and peaks.
    static let mostTried = 40

    /// Adds words along `runs`. Words there already get more line to stand on, so a name shows once.
    mutating func add(_ text: String, _ kind: Kind, along runs: [[CGPoint]], rank: Int = 0) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines), length = runs.reduce(0) { $0 + Self.length(of: $1) }
        guard !text.isEmpty, length > 0 else { return }
        let key = "\(kind.rawValue)\(text)"
        if let at = places[key] {
            names[at].runs += runs
            names[at].length += length
            names[at].rank = max(names[at].rank, rank)
        } else {
            places[key] = names.count
            names.append(Name(text: text, kind: kind, rank: rank, runs: runs, length: length))
        }
    }

    /// Puts the names in the order they are placed, the longest line first within a rank, and the highest peak first.
    /// Nothing is added after it.
    mutating func sort(at zoom: WatchMapZoom) {
        let ordered = names.enumerated().sorted { one, other in
            let (a, b) = (one.element, other.element)
            if a.kind != b.kind { return a.kind.rawValue < b.kind.rawValue }
            if a.rank != b.rank { return a.rank > b.rank }
            return a.length == b.length ? one.offset < other.offset : a.length > b.length
        }.map(\.element)
        names = Kind.allCases.flatMap { kind in ordered.filter { $0.kind == kind }.prefix(Self.mostTried) }
        for index in names.indices { names[index].runs.sort { Self.length(of: $0) > Self.length(of: $1) } }
        places = [:]
        peaks = Array(peaks.sorted { $0.metres > $1.metres }.prefix(Self.mostTried))
    }

    static func length(of run: [CGPoint]) -> Double {
        zip(run, run.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
    }
}

nonisolated extension WatchTopoWords.Kind {
    /// The size of its letters before the person's text size, in points.
    var size: Double {
        switch self {
        case .sign, .trail: 9.5
        case .route: 10
        case .park, .height: 8.5
        }
    }

    /// How far beside its line it stands, in points. A sign and a height stand on theirs.
    var beside: Double {
        switch self {
        case .sign, .height: 0
        case .route: 11
        case .trail: 9
        case .park: 12
        }
    }

    /// The most of them on the screen at once.
    var most: Int {
        switch self {
        case .sign, .route: 6
        case .trail, .park: 4
        case .height: 3
        }
    }
}

/// The screen as names see it: how large it is, and what stands on it.
nonisolated struct WatchTopoRoom: Hashable, Sendable {
    let width: Double
    let height: Double
    /// Names stay below this: under the name and the clock.
    let top: Double
    /// What names keep clear of.
    let taken: [CGRect]

    /// The map's own controls, as ``WatchMapPlaces`` puts them.
    private static let buttonAcross = 44.0
    private static let buttonApart = 40.0
    private static let foot = 9.0
    private static let scaleBar = CGSize(width: 84, height: 31)
    private static let sprout = CGSize(width: 44, height: 40)

    /// A screen with `left` and `right` round buttons on its edges, a plate under the clock and one along the bottom, each as
    /// tall as said (0 for none), Sprout in its middle and the scale bar over the bottom plate.
    init(width: Double, height: Double, top: Double, topPlate: Double, bottomPlate: Double, left: Int, right: Int) {
        (self.width, self.height, self.top) = (width, height, top)
        let middle = height / 2
        var taken = [CGRect(x: (width - Self.sprout.width) / 2, y: middle - Self.sprout.height / 2, width: Self.sprout.width, height: Self.sprout.height)]
        if topPlate > 0 { taken.append(CGRect(x: 0, y: top, width: width, height: topPlate)) }
        if bottomPlate > 0 { taken.append(CGRect(x: 0, y: height - Self.foot - bottomPlate, width: width, height: bottomPlate + Self.foot)) }
        taken.append(CGRect(x: (width - Self.scaleBar.width) / 2, y: height - Self.foot - bottomPlate - Self.scaleBar.height,
                            width: Self.scaleBar.width, height: Self.scaleBar.height + Self.foot))
        for (count, x) in [(left, 0), (right, width - Self.buttonAcross)] {
            for index in 0..<max(0, min(count, 4)) {
                let y = middle + (Double(index) - Double(count - 1) / 2) * Self.buttonApart
                taken.append(CGRect(x: x, y: y - Self.buttonApart / 2, width: Self.buttonAcross, height: Self.buttonApart))
            }
        }
        self.taken = taken
    }
}

/// Words with their place on the picture.
nonisolated struct WatchTopoPlaced: Hashable, Sendable {
    /// What is written.
    enum Look: Hashable, Sendable {
        case name(WatchTopoWords.Kind)
        /// Beside a peak.
        case peak
    }

    let look: Look
    /// One line, or two.
    let lines: [String]
    /// The size of the letters, in points.
    let size: Double
    /// Where it stands with the room round it, in points from the picture's top left corner.
    let box: CGRect
}

/// Finds places for the words of a scene.
nonisolated struct WatchTopoWordPlacer {
    /// The words placed, and the peaks whose sign shows.
    private(set) var placed: [WatchTopoPlaced] = []
    private(set) var peaks: [CGPoint] = []

    /// The size of a peak's words, before the person's text size, and half the room its sign takes, in points.
    static let peakSize = 10.0
    static let peakReach = 6.0
    static let mostPeaks = 8
    /// From one line of letters to the next, as a share of their size.
    static let lineHeight = 1.12
    /// Wider than this words take two lines, and wider than the other they are left out, in points.
    static let oneLine = 88.0
    static let widest = 124.0
    /// How far apart the places tried along a line are, in points, and how many are tried.
    private static let every = 10.0
    private static let mostSpots = 400

    private let room: WatchTopoRoom
    /// The screen's top left corner on the picture.
    private let corner: CGPoint
    private let paper: [CGRect]
    private let grow: Double
    private let measure: (String, Double) -> Double
    private var taken: [CGRect]

    /// Places what `scene` holds on a screen whose top left corner lies at `corner` of the picture. `grow` is how much larger
    /// the person's text size makes names (``growth(_:)``), and `measure` how wide words are in letters of a size.
    init(_ scene: WatchTopoScene, room: WatchTopoRoom, corner: CGPoint, grow: Double, measure: @escaping (String, Double) -> Double) {
        (self.room, self.corner, self.grow, self.measure) = (room, corner, Self.growth(grow), measure)
        paper = scene.paper
        taken = room.taken
        for peak in scene.words.peaks where peaks.count < Self.mostPeaks { place(peak) }
        var counts: [WatchTopoWords.Kind: Int] = [:]
        for name in scene.words.names where counts[name.kind, default: 0] < name.kind.most {
            if place(name) { counts[name.kind, default: 0] += 1 }
        }
    }

    /// Names grow with the person's text size, up to 13 points from 10 (pick 12), and never get smaller than drawn.
    static func growth(_ scale: Double) -> Double { scale.isFinite ? min(max(scale, 1), 1.3) : 1 }

    private mutating func place(_ peak: WatchTopoWords.Peak) {
        let at = CGPoint(x: peak.spot.x - corner.x, y: peak.spot.y - corner.y), reach = Self.peakReach
        let sign = CGRect(x: at.x - reach, y: at.y - reach, width: 2 * reach, height: 2 * reach)
        guard isFree(sign) else { return }
        taken.append(sign)
        peaks.append(peak.spot)
        guard let text = peak.text else { return }
        let spots = [(0.0, 16.0), (0, -16), (45, 0), (-45, 0)].map { CGPoint(x: at.x + $0.0 * grow, y: at.y + $0.1 * grow) }
        _ = place(text, .peak, size: Self.peakSize, at: spots)
    }

    private mutating func place(_ name: WatchTopoWords.Name) -> Bool {
        // A height needs a stretch of its line to be read with.
        if name.kind == .height, name.length < 60 { return false }
        return place(name.text, .name(name.kind), size: name.kind.size, at: spots(along: name.runs, beside: name.kind.beside * grow))
    }

    /// Puts `text` at the first of `spots` with nothing else on it. Whether there was one.
    private mutating func place(_ text: String, _ look: WatchTopoPlaced.Look, size: Double, at spots: [CGPoint]) -> Bool {
        let size = size * grow, lines = broken(text, size: size), width = lines.map { measure($0, size) }.max() ?? 0
        guard width > 0, width <= Self.widest * grow else { return false }
        let half = CGSize(width: width / 2 + 3, height: size * Self.lineHeight * Double(lines.count) / 2 + 2)
        for spot in spots {
            let box = CGRect(x: spot.x - half.width, y: spot.y - half.height, width: 2 * half.width, height: 2 * half.height)
            guard isFree(box), isOnMap(box) else { continue }
            taken.append(box)
            placed.append(WatchTopoPlaced(look: look, lines: lines, size: size, box: box.offsetBy(dx: corner.x, dy: corner.y)))
            return true
        }
        return false
    }

    /// `text` on one line, or on two of about the same length when it is long and has a space.
    private func broken(_ text: String, size: Double) -> [String] {
        let words = text.split(separator: " ").map(String.init)
        guard words.count > 1, measure(text, size) > Self.oneLine else { return [text] }
        let cuts = (1..<words.count).map { (words[..<$0].joined(separator: " "), words[$0...].joined(separator: " ")) }
        return cuts.min { abs($0.0.count - $0.1.count) < abs($1.0.count - $1.1.count) }.map { [$0.0, $0.1] } ?? [text]
    }

    private func isFree(_ box: CGRect) -> Bool {
        box.minX >= 4 && box.maxX <= room.width - 4 && box.minY >= room.top && box.maxY <= room.height - 12
            && !taken.contains { $0.intersects(box) }
    }

    /// Whether all of `box` lies on ground with a map: never a name on the empty side of an edge.
    private func isOnMap(_ box: CGRect) -> Bool {
        [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY)]
            .allSatisfy { point in paper.contains { $0.contains(CGPoint(x: point.x + corner.x, y: point.y + corner.y)) } }
    }

    /// Places on the screen along `runs`, the longest run first and each from its middle out: over and under the line, or on
    /// it when `beside` is 0.
    private func spots(along runs: [[CGPoint]], beside: Double) -> [CGPoint] {
        var spots: [CGPoint] = []
        for run in runs {
            let marks = Self.marks(along: run), middle = Double(marks.count - 1) / 2
            for index in marks.indices.sorted(by: { abs(Double($0) - middle) < abs(Double($1) - middle) }) {
                let at = CGPoint(x: marks[index].x - corner.x, y: marks[index].y - corner.y)
                guard at.x > 0, at.x < room.width, at.y > 0, at.y < room.height else { continue }
                spots += beside == 0 ? [at] : [CGPoint(x: at.x, y: at.y - beside), CGPoint(x: at.x, y: at.y + beside)]
                if spots.count >= Self.mostSpots { return spots }
            }
        }
        return spots
    }

    /// Points a few apart along `run`. Bounded: the run is as long as the picture lets it be.
    static func marks(along run: [CGPoint]) -> [CGPoint] {
        guard let first = run.first else { return [] }
        var marks = [first], left = every
        for (from, to) in zip(run, run.dropFirst()) {
            let length = hypot(to.x - from.x, to.y - from.y)
            guard length > 0, length.isFinite else { continue }
            for at in stride(from: left, through: min(length, 20_000), by: every) {
                marks.append(CGPoint(x: from.x + (to.x - from.x) * at / length, y: from.y + (to.y - from.y) * at / length))
            }
            // What is left to walk to the next mark, from the end of this step.
            left += (length < left ? 0 : ((length - left) / every).rounded(.down) + 1) * every - length
        }
        return marks
    }
}
