//
//  WatchTopoContours.swift
//  Fernlet
//
//  Contours through the heights under the Apple Watch's topographic map (watch plan step 10c, build step 8), and how far
//  apart they are at each zoom step (picks 2 and 6 of the plan, owner, 2026-12-29).
//
//  Compiled into the watch app, which draws them, and the iPhone app, whose tests run it. Pure values.
//

import CoreGraphics
import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// How far apart contours are, in the unit distances are shown in: metres, or feet.
nonisolated struct WatchTopoInterval: Hashable, Sendable {
    /// From one line to the next.
    let step: Int
    /// From one bold line to the next: a multiple of ``step``.
    let bold: Int

    /// Every 20 m and bold every 100, or 50 and 250 at the widest step; in miles every 50 ft and bold every 250, or 200 and
    /// 1,000.
    init(zoom: WatchMapZoom, imperial: Bool) {
        switch (zoom, imperial) {
        case (.far, false): (step, bold) = (50, 250)
        case (.far, true): (step, bold) = (200, 1_000)
        case (_, false): (step, bold) = (20, 100)
        case (_, true): (step, bold) = (50, 250)
        }
    }

    /// Lines `step` apart, all of them bold.
    init(onlyBold step: Int) { (self.step, bold) = (step, step) }

    /// The unit of the heights, in metres.
    static func perMetre(imperial: Bool) -> Double { imperial ? 3.280_84 : 1 }
}

/// One contour on a picture.
nonisolated struct WatchTopoContour: Hashable, Sendable {
    /// Its height, in metres or feet.
    let level: Int
    let isBold: Bool
    /// In points on the picture. A closed one ends where it begins.
    let points: [CGPoint]
}

/// Finds the contours of a grid of heights: where each level crosses the sides between neighbouring heights, joined from
/// square to square into lines.
nonisolated enum WatchTopoContours {
    /// The most pieces the lines may have. Steeper ground than that keeps its bold lines alone, or none: a mountain side at
    /// the widest zoom takes about 20,000.
    static let maxPieces = 80_000

    /// The contours of `grid` on `plane`, lowest first.
    static func lines(of grid: WatchTopoGrid, on plane: WatchTopoPlane, every interval: WatchTopoInterval) -> [WatchTopoContour] {
        guard let interval = affordable(interval, on: grid) else { return [] }
        return pieces(of: grid, every: interval.step).sorted { $0.key < $1.key }.flatMap { level, pieces in
            joined(pieces).map { sides in
                WatchTopoContour(level: level, isBold: level.isMultiple(of: interval.bold), points: sides.map { side in
                    let at = crossing(of: Float(level), side: side, on: grid), place = grid.place(row: at.row, column: at.column)
                    return plane.spot(east: place.east, north: place.north)
                })
            }
        }
    }

    /// `interval` when its lines stay within ``maxPieces``, else its bold ones when they do, else nil.
    private static func affordable(_ interval: WatchTopoInterval, on grid: WatchTopoGrid) -> WatchTopoInterval? {
        [interval, WatchTopoInterval(onlyBold: interval.bold)].first { interval in
            var count = 0
            for row in 0..<(grid.rows - 1) {
                for column in 0..<(grid.columns - 1) {
                    if let square = Square(grid, row, column) { count += square.levelCount(every: interval.step) }
                }
                if count > maxPieces { return false }
            }
            return true
        }
    }

    // MARK: Pieces

    /// A side between two neighbouring heights: two for each height, to the one east of it and to the one south of it.
    private typealias Side = Int
    /// A straight piece of a contour across one square, from side to side.
    private typealias Piece = (from: Side, to: Side)

    /// Four neighbouring heights.
    private struct Square {
        let topLeft: Float
        let topRight: Float
        let bottomLeft: Float
        let bottomRight: Float

        /// Nil where one of them isn't known.
        init?(_ grid: WatchTopoGrid, _ row: Int, _ column: Int) {
            topLeft = grid.height(row, column)
            topRight = grid.height(row, column + 1)
            bottomLeft = grid.height(row + 1, column)
            bottomRight = grid.height(row + 1, column + 1)
            guard (topLeft + topRight + bottomLeft + bottomRight).isFinite else { return nil }
        }

        /// The levels that cross it: above its lowest height, up to its highest. A height on a level counts as above it.
        func levels(every step: Int) -> StrideThrough<Int> {
            stride(from: (below(step) + 1) * step, through: Int(highest.rounded(.down)), by: step)
        }

        /// How many of them.
        func levelCount(every step: Int) -> Int { Int((highest / Float(step)).rounded(.down)) - below(step) }

        private var highest: Float { max(topLeft, topRight, bottomLeft, bottomRight) }

        /// The last level at or under the lowest height, counted in steps.
        private func below(_ step: Int) -> Int { Int((min(topLeft, topRight, bottomLeft, bottomRight) / Float(step)).rounded(.down)) }

        /// The one piece of `level` across it, or two over a saddle, joined as its middle says.
        func pieces(of level: Float, top: Side, right: Side, bottom: Side, left: Side) -> [Piece] {
            let isAbove = (topLeft >= level, topRight >= level, bottomRight >= level, bottomLeft >= level)
            let crossed = [(isAbove.0 != isAbove.1, top), (isAbove.1 != isAbove.2, right),
                           (isAbove.2 != isAbove.3, bottom), (isAbove.3 != isAbove.0, left)].filter(\.0).map(\.1)
            if crossed.count == 2 { return [(crossed[0], crossed[1])] }
            guard crossed.count == 4 else { return [] }
            let isMiddleAbove = (topLeft + topRight + bottomLeft + bottomRight) / 4 >= level
            return isMiddleAbove == isAbove.0 ? [(top, right), (bottom, left)] : [(top, left), (right, bottom)]
        }
    }

    /// Every piece of every level.
    private static func pieces(of grid: WatchTopoGrid, every step: Int) -> [Int: [Piece]] {
        var found: [Int: [Piece]] = [:]
        for row in 0..<(grid.rows - 1) {
            for column in 0..<(grid.columns - 1) {
                guard let square = Square(grid, row, column) else { continue }
                let at = row * grid.columns + column
                for level in square.levels(every: step) {
                    found[level, default: []] += square.pieces(of: Float(level), top: at * 2, right: (at + 1) * 2 + 1,
                                                               bottom: (at + grid.columns) * 2, left: at * 2 + 1)
                }
            }
        }
        return found
    }

    /// Where `level` crosses `side`, in rows and columns of the grid.
    private static func crossing(of level: Float, side: Side, on grid: WatchTopoGrid) -> (row: Double, column: Double) {
        let row = side / 2 / grid.columns, column = side / 2 % grid.columns, isDown = !side.isMultiple(of: 2)
        let from = grid.height(row, column), to = isDown ? grid.height(row + 1, column) : grid.height(row, column + 1)
        let part = from == to ? 0 : Double((level - from) / (to - from))
        return isDown ? (Double(row) + part, Double(column)) : (Double(row), Double(column) + part)
    }

    // MARK: Joining

    /// `pieces` of one level as lines from side to side: those with an end first, then the closed ones. A side has at most
    /// two pieces, one in the square to each hand.
    private static func joined(_ pieces: [Piece]) -> [[Side]] {
        var next: [Side: [Int]] = [:]
        for (index, piece) in pieces.enumerated() {
            next[piece.from, default: []].append(index)
            next[piece.to, default: []].append(index)
        }
        var isUsed = [Bool](repeating: false, count: pieces.count), lines: [[Side]] = []
        for isOpen in [true, false] {
            for (index, piece) in pieces.enumerated() where !isUsed[index] {
                let ends = [piece.from, piece.to]
                guard let start = isOpen ? ends.first(where: { next[$0]?.count == 1 }) : piece.from else { continue }
                lines.append(line(from: start, piece: index, pieces, next, &isUsed))
            }
        }
        return lines
    }

    /// The line that begins at `start` with `piece`, and marks what it takes. Bounded: each piece is taken once.
    private static func line(from start: Side, piece: Int, _ pieces: [Piece], _ next: [Side: [Int]], _ isUsed: inout [Bool]) -> [Side] {
        var line = [start], at: Int? = piece
        for _ in pieces.indices {
            guard let taken = at, let here = line.last else { break }
            isUsed[taken] = true
            let end = pieces[taken].from == here ? pieces[taken].to : pieces[taken].from
            line.append(end)
            at = next[end]?.first { !isUsed[$0] }
        }
        return line
    }
}
