//
//  WatchTopoPlane.swift
//  Fernlet
//
//  Where a cut of the topographic map falls on the Apple Watch's picture of it (watch plan step 10c, build step 8), and the
//  heights under that picture on one even grid. `WatchTopoContours.swift` draws the contours through the grid.
//
//  Compiled into the watch app, which draws by it, and the iPhone app, whose tests run it. Pure values.
//

import CoreGraphics
import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// The places of a cut on a picture: points from the picture's top left corner, y down.
///
/// Mercator stretches the north a little more than the south. Over the 4 km a picture reaches at most, that is less than a
/// tenth of a point up to 70 degrees from the equator, so a place is found by a straight line between the picture's top and bottom.
nonisolated struct WatchTopoPlane: Hashable, Sendable {
    /// Where the cut's south-west corner falls, in points.
    let zeroX: Double
    let zeroY: Double
    /// Points a step of 0.00001 degree east and north.
    let perEast: Double
    let perNorth: Double
    /// The picture, in points.
    let width: Double
    let height: Double

    /// Points nearer together than this, in points, draw as one.
    static let finest = 0.75
    /// How far past the picture's edge a line is still drawn, in points: more than the widest is wide.
    static let margin = 12.0

    /// The plane of a cut over `box`, on a picture over `frame`; nil for a frame with no size.
    init?(box: WatchTopoBox, frame: WatchForestFrame) {
        guard frame.perUnit > 0, frame.perUnit.isFinite, frame.width > 0, frame.height > 0 else { return nil }
        let west = Double(box.west) / 100, half = Double(box.width) / 2 / WatchTopoBox.stepsPerDegree
        let middle = (west + half + 180) / 360, seen = frame.minX + frame.width / 2 / frame.perUnit
        // A cut over 180 degrees runs on to the east of the world's edge, and the picture may lie on either side of it.
        let left = (west + 180) / 360 + (seen - middle).rounded()
        let top = WebMercator.geo(x: 0, y: frame.minY).latitude
        let bottom = WebMercator.geo(x: 0, y: frame.minY + frame.height / frame.perUnit).latitude
        guard top > bottom else { return nil }
        (width, height) = (frame.width, frame.height)
        perEast = frame.perUnit / 360 / WatchTopoBox.stepsPerDegree
        perNorth = frame.height / ((top - bottom) * WatchTopoBox.stepsPerDegree)
        zeroX = (left - frame.minX) * frame.perUnit
        zeroY = (top - Double(box.south) / 100) * WatchTopoBox.stepsPerDegree * perNorth
    }

    /// Where a place in steps falls.
    func spot(east: Double, north: Double) -> CGPoint { CGPoint(x: zeroX + east * perEast, y: zeroY - north * perNorth) }

    /// Where `place` falls.
    func spot(_ place: WatchTopoPoint) -> CGPoint { spot(east: Double(place.east), north: Double(place.north)) }

    /// The ground the picture shows with its ``margin``, in steps. It may reach past the cut.
    var reach: WatchTopoFrame {
        let limit = { (value: Double) in Int(min(max(value, -1e8), 1e8)) }
        return WatchTopoFrame(west: limit(((-Self.margin - zeroX) / perEast).rounded(.down)),
                              south: limit(((zeroY - height - Self.margin) / perNorth).rounded(.down)),
                              east: limit(((width + Self.margin - zeroX) / perEast).rounded(.up)),
                              north: limit(((zeroY + Self.margin) / perNorth).rounded(.up)))
    }

    /// The part of the picture `frame` covers, in points; nil when it covers none.
    func rect(of frame: WatchTopoFrame) -> CGRect? {
        let top = spot(east: Double(frame.west), north: Double(frame.north)), foot = spot(east: Double(frame.east), north: Double(frame.south))
        let part = CGRect(x: top.x, y: top.y, width: foot.x - top.x, height: foot.y - top.y)
            .intersection(CGRect(x: 0, y: 0, width: width, height: height))
        return part.isNull || part.isEmpty ? nil : part
    }

    /// The parts of a line that cross the picture. Points that would fall on one another are passed over.
    func runs(_ line: [WatchTopoPoint]) -> [[CGPoint]] {
        guard let first = line.first else { return [] }
        var runs: [[CGPoint]] = [], run: [CGPoint] = [], from = spot(first)
        // Bounded: the line's points.
        for index in line.indices.dropFirst() {
            let to = spot(line[index])
            guard index == line.count - 1 || abs(to.x - from.x) + abs(to.y - from.y) >= Self.finest else { continue }
            if mayCross(from, to) {
                run.append(contentsOf: run.isEmpty ? [from, to] : [to])
            } else if !run.isEmpty {
                runs.append(run)
                run = []
            }
            from = to
        }
        return run.isEmpty ? runs : runs + [run]
    }

    /// An outline for filling, whole, without the points that would fall on one another; nil for one with no area left.
    func ring(_ outline: [WatchTopoPoint]) -> [CGPoint]? {
        var ring: [CGPoint] = []
        for place in outline {
            let spot = spot(place)
            if let last = ring.last, abs(spot.x - last.x) + abs(spot.y - last.y) < Self.finest { continue }
            ring.append(spot)
        }
        return ring.count >= 3 ? ring : nil
    }

    /// Whether the step from `a` to `b` may be seen: not when both ends lie past the same edge.
    private func mayCross(_ a: CGPoint, _ b: CGPoint) -> Bool {
        let low = -Self.margin, right = width + Self.margin, bottom = height + Self.margin
        return !(a.x < low && b.x < low) && !(a.y < low && b.y < low) && !(a.x > right && b.x > right) && !(a.y > bottom && b.y > bottom)
    }
}

nonisolated extension WatchTopoFrame {
    /// Whether any of a feature's `points` may lie inside: the box round them touches the frame.
    func touches(_ points: [WatchTopoPoint]) -> Bool {
        guard let first = points.first else { return false }
        var (low, high) = (first, first)
        for point in points.dropFirst() {
            low = WatchTopoPoint(east: min(low.east, point.east), north: min(low.north, point.north))
            high = WatchTopoPoint(east: max(high.east, point.east), north: max(high.north, point.north))
        }
        return low.east <= east && high.east >= west && low.north <= north && high.north >= south
    }
}

/// The heights under a picture, one every arc-second (30 m) whatever the patches hold, a little smoothed so contours run
/// round as in the approved drawings.
///
/// The grid lies over the whole cut, so it runs on from patch to patch: ground measured every 90 m is filled in between its
/// own heights and its neighbours'. Along the edge of the map the last heights are carried to the edge itself. Where there is
/// no map a height is not a number.
nonisolated struct WatchTopoGrid: Sendable {
    /// The grid's north-west corner, in heights from the cut's: rows to the south, columns to the east.
    let top: Int
    let left: Int
    let rows: Int
    let columns: Int
    /// Row by row from the north-west.
    private(set) var heights: [Float]
    /// The north edge of the cut, in steps.
    private let north: Double

    /// Steps between two heights.
    static let pitch = Double(WatchTopoBox.stepsPerBlock) / Double(perBlock)
    static let perBlock = 36
    /// The most heights of a grid: a picture needs about 20,000, and six times that near the poles.
    static let maxHeights = 400_000
    /// The smoothing: how far it reaches, in heights, and how wide it is.
    private static let radius = 4
    private static let weights: [Float] = (-radius...radius).map { Float(exp(-Double($0 * $0) / (2 * 1.2 * 1.2))) }

    /// The heights of `contents` under `reach`, times `scale`; nil where the cut doesn't reach, or for too many.
    init?(_ contents: WatchTopoContents, under reach: WatchTopoFrame, scale: Double) {
        let box = contents.box, spare = Double(Self.radius)
        let index = { (steps: Int, spare: Double) in Int((Double(steps) / Self.pitch + spare).rounded(spare < 0 ? .down : .up)) }
        let left = max(0, index(reach.west, -spare)), right = min(box.columns * Self.perBlock, index(reach.east, spare))
        let top = max(0, index(box.height - reach.north, -spare)), bottom = min(box.rows * Self.perBlock, index(box.height - reach.south, spare))
        guard right > left, bottom > top, (right - left + 1) * (bottom - top + 1) <= Self.maxHeights else { return nil }
        (self.top, self.left, rows, columns) = (top, left, bottom - top + 1, right - left + 1)
        north = Double(box.height)
        heights = [Float](repeating: .nan, count: rows * columns)
        let coarse = WatchTopoCoarseGrid(contents, rows: (top / 3 - 1)...(bottom / 3 + 1), columns: (left / 3 - 1)...(right / 3 + 1))
        for patch in contents.patches where patch.ground.hasMap { fill(patch, from: coarse) }
        smooth(scale: Float(scale))
    }

    /// The height at `row`, `column` of the grid.
    func height(_ row: Int, _ column: Int) -> Float { heights[row * columns + column] }

    /// Where a spot of the grid lies, in steps from the cut's south-west corner.
    func place(row: Double, column: Double) -> (east: Double, north: Double) {
        ((Double(left) + column) * Self.pitch, north - (Double(top) + row) * Self.pitch)
    }

    /// Writes the part of `patch` under the grid. Its south and east edges are the next patches', and are written only where
    /// those have no map.
    private mutating func fill(_ patch: WatchTopoPatch, from coarse: WatchTopoCoarseGrid) {
        let first = (row: Self.count(Int(north) - patch.frame.north), column: Self.count(patch.frame.west))
        let last = (row: Self.count(Int(north) - patch.frame.south), column: Self.count(patch.frame.east))
        let down = max(first.row, top)...max(max(first.row, top), min(last.row, top + rows - 1))
        let across = max(first.column, left)...max(max(first.column, left), min(last.column, left + columns - 1))
        guard last.row >= top, last.column >= left, first.row < top + rows, first.column < left + columns else { return }
        for row in down {
            for column in across {
                let at = (row - top) * columns + column - left
                if row == last.row || column == last.column, !heights[at].isNaN { continue }
                heights[at] = patch.ground == .full
                    ? Float(patch.metres(row: min(row - first.row, patch.rows - 1), column: min(column - first.column, patch.columns - 1)) ?? 0)
                    : coarse.height(row: Double(row - 1) / 3, column: Double(column - 1) / 3)
            }
        }
    }

    /// Heights along `steps`, which are whole blocks.
    private static func count(_ steps: Int) -> Int { steps / WatchTopoBox.stepsPerBlock * perBlock }

    /// Evens the heights out with their neighbours', those with no map left out of it.
    private mutating func smooth(scale: Float) {
        let known = heights.map { $0.isNaN ? Float(0) : 1 }, values = heights.map { $0.isNaN ? Float(0) : $0 }
        let sums = blurred(blurred(values, isAcross: true), isAcross: false), shares = blurred(blurred(known, isAcross: true), isAcross: false)
        // To a sixteenth of a metre: level ground, such as a lake, stays level, and no contour wanders over it.
        for at in heights.indices where !heights[at].isNaN { heights[at] = (sums[at] / shares[at] * 16).rounded() / 16 * scale }
    }

    /// `values` weighed with those beside them, or with those above and below.
    private func blurred(_ values: [Float], isAcross: Bool) -> [Float] {
        var out = [Float](repeating: 0, count: values.count)
        let step = isAcross ? 1 : columns
        for row in 0..<rows {
            for column in 0..<columns {
                let at = row * columns + column, here = isAcross ? column : row, end = isAcross ? columns : rows
                var sum: Float = 0
                for by in max(-Self.radius, -here)...min(Self.radius, end - 1 - here) { sum += values[at + by * step] * Self.weights[by + Self.radius] }
                out[at] = sum
            }
        }
        return out
    }
}

/// Heights every 90 m under a picture, from every patch: a patch measured every 30 m gives the mean of nine.
private nonisolated struct WatchTopoCoarseGrid {
    private let rows: ClosedRange<Int>
    private let columns: ClosedRange<Int>
    private var heights: [Float]

    init(_ contents: WatchTopoContents, rows: ClosedRange<Int>, columns: ClosedRange<Int>) {
        (self.rows, self.columns) = (rows, columns)
        heights = [Float](repeating: .nan, count: rows.count * columns.count)
        let perBlock = WatchTopoPatch.Ground.small.heightsPerBlock
        for patch in contents.patches where patch.ground.hasMap {
            let top = (contents.box.height - patch.frame.north) / WatchTopoBox.stepsPerBlock * perBlock
            let left = patch.frame.west / WatchTopoBox.stepsPerBlock * perBlock, each = patch.ground == .full ? 3 : 1
            let down = rows.clamped(to: top...(top + patch.rows / each - 1)), across = columns.clamped(to: left...(left + patch.columns / each - 1))
            for row in down where rows.contains(row) {
                for column in across where columns.contains(column) {
                    heights[(row - rows.lowerBound) * columns.count + column - columns.lowerBound]
                        = Self.mean(of: patch, row: (row - top) * each, column: (column - left) * each, each: each)
                }
            }
        }
    }

    private static func mean(of patch: WatchTopoPatch, row: Int, column: Int, each: Int) -> Float {
        var sum = 0
        for down in 0..<each { for across in 0..<each { sum += patch.metres(row: row + down, column: column + across) ?? 0 } }
        return Float(sum) / Float(each * each)
    }

    /// The height between the four round it, those with no map left out; not a number when none has one.
    func height(row: Double, column: Double) -> Float {
        let top = Int(row.rounded(.down)), left = Int(column.rounded(.down))
        let down = Float(row - Double(top)), across = Float(column - Double(left))
        var sum: Float = 0, share: Float = 0
        for (r, c, weight) in [(top, left, (1 - down) * (1 - across)), (top, left + 1, (1 - down) * across),
                               (top + 1, left, down * (1 - across)), (top + 1, left + 1, down * across)] where weight > 0 {
            guard rows.contains(r), columns.contains(c) else { continue }
            let height = heights[(r - rows.lowerBound) * columns.count + c - columns.lowerBound]
            guard !height.isNaN else { continue }
            sum += height * weight
            share += weight
        }
        return share > 0 ? sum / share : .nan
    }
}
