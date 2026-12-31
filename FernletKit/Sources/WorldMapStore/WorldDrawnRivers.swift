import Foundation
import Synchronization

/// The downloaded regions' rivers, for a map that draws them hex by hex (Home's fog and the watch's piece of it; owner,
/// 2026-12-30): how far a place is from the nearest river's true line, and how wide that river is.
///
/// The shore's water squares are about 150 m a side, so a river narrower than that falls between them. The regions carry
/// each river as a line with its width, which has no gaps.
///
/// Making one is cheap. A region's lines are sorted into squares by the first question asked inside it, so ask off the
/// main actor; another asking meanwhile waits for that. At most ``keptRegions`` are held sorted (about 2 MB for a region
/// with many rivers), the longest unread going first, and ``forget()`` lets them all go. Only the picture reads it: the
/// passport never does, so a download can't change a stamp.
public nonisolated final class WorldDrawnRivers: Sendable {
    /// The river nearest a place, in ``WebMercator``'s units.
    public struct Near: Sendable, Equatable {
        /// From the place to the river's middle line.
        public let distance: Double
        /// Half the river's typical width; 0 where only its line is mapped.
        public let halfWidth: Double

        /// From the place to the river's bank; negative on the river.
        public var toBank: Double { distance - halfWidth }
    }

    /// How far from a river's bank ``nearest(to:)`` is sure to find it, in metres.
    public static let sight = 120.0
    /// The most regions held sorted.
    static let keptRegions = 4
    /// Squares along the world's side: each is about 2 km at 34 degrees north.
    private static let across = 16_384.0
    /// The most squares one stretch is looked at in, a side: past any real stretch, which a region's edge cuts.
    private static let mostSquares = 1_024
    /// The most squares a lake reaches from its own, a side. A larger lake is plain on the shore's own squares.
    private static let lakeReach = 40

    /// One straight stretch of river, from its square's corner.
    private struct Stretch {
        let ax: Float, ay: Float, bx: Float, by: Float, halfWidth: Float
    }

    /// A lake as a circle of its area.
    private struct Pond {
        let x: Double, y: Double, radius: Double
    }

    /// One region's rivers and lakes, by the squares they reach.
    private struct Sorted {
        var stretches: [Int: [Stretch]] = [:]
        var ponds: [Int: [Pond]] = [:]
    }

    /// The sorted regions, the last read at the end.
    private struct Kept {
        var sorted: [Int: Sorted] = [:]
        var order: [Int] = []
    }

    /// The regions, by ``region(at:)``.
    private let regions: [Int: WorldMapRegion]
    private let kept = Mutex(Kept())

    /// The rivers of `regions`.
    public init(regions: [WorldMapRegion]) {
        var found: [Int: WorldMapRegion] = [:]
        for region in regions {
            found[Self.region(at: GeoPoint(Double(region.square.south) / 2 + 1, Double(region.square.west) / 2 + 1))] = region
        }
        self.regions = found
    }

    /// The river nearest `point` by its bank, among those whose bank is within ``sight``; it may name one farther off. Nil
    /// with none, and outside every region.
    public func nearest(to point: GeoPoint) -> Near? {
        guard point.isValid else { return nil }
        let place = WebMercator.unit(point), square = Self.square(place.x, place.y)
        guard let stretches = read(at: point, { $0.stretches[square.key] }) else { return nil }
        let x = Float(place.x - Double(square.column) / Self.across), y = Float(place.y - Double(square.row) / Self.across)
        var best: Near?
        for stretch in stretches {
            let near = Near(distance: Double(Self.distance(x, y, stretch)), halfWidth: Double(stretch.halfWidth))
            if near.toBank < best?.toBank ?? .infinity { best = near }
        }
        return best
    }

    /// Whether `point` lies in one of the regions' lakes, each taken as a circle of its area, or within `metres` of it.
    public func isByLake(_ point: GeoPoint, within metres: Double) -> Bool {
        guard point.isValid else { return false }
        let place = WebMercator.unit(point), square = Self.square(place.x, place.y)
        let margin = metres * WebMercator.unitsPerMetre(at: point.latitude)
        let ponds = read(at: point) { $0.ponds[square.key] }
        return ponds?.contains { hypot($0.x - place.x, $0.y - place.y) < $0.radius + margin } == true
    }

    /// Lets the sorted regions go; the next question sorts its own again.
    public func forget() {
        kept.withLock { $0 = Kept() }
    }

    /// How many regions are held sorted (tests).
    var sortedCount: Int { kept.withLock { $0.sorted.count } }

    // MARK: Sorting

    /// What `answer` reads from the region under `point`, sorted now if it isn't held; nil outside every region.
    private func read<Answer: Sendable>(at point: GeoPoint, _ answer: (Sorted) -> Answer?) -> Answer? {
        let key = Self.region(at: point)
        guard let region = regions[key] else { return nil }
        return kept.withLock { kept in
            if kept.order.last != key {
                kept.order.removeAll { $0 == key }
                kept.order.append(key)
            }
            if let known = kept.sorted[key] { return answer(known) }
            if kept.order.count > Self.keptRegions { kept.sorted[kept.order.removeFirst()] = nil }
            let made = Self.sort(region)
            kept.sorted[key] = made
            return answer(made)
        }
    }

    /// `region`'s rivers and lakes in their squares. Bounded: its points and lakes, capped at decode.
    private static func sort(_ region: WorldMapRegion) -> Sorted {
        var sorted = Sorted()
        for river in region.rivers {
            for (start, end) in zip(river.points, river.points.dropFirst()) {
                add(from: start, to: end, metresWide: river.metresWide, to: &sorted.stretches)
            }
        }
        for lake in region.lakes {
            let middle = WebMercator.unit(lake.centre), home = square(middle.x, middle.y)
            let metre = WebMercator.unitsPerMetre(at: lake.centre.latitude), radius = (lake.area / .pi).squareRoot() * metre
            let reach = Int(((radius + sight * metre) * across).rounded(.up))
            guard reach <= lakeReach else { continue }
            for row in -reach...reach {
                for column in -reach...reach {
                    sorted.ponds[key(home.column + column, home.row + row), default: []].append(Pond(x: middle.x, y: middle.y, radius: radius))
                }
            }
        }
        return sorted
    }

    /// Adds one stretch to every square it comes within ``sight`` of.
    private static func add(from start: GeoPoint, to end: GeoPoint, metresWide: Int, to stretches: inout [Int: [Stretch]]) {
        let a = WebMercator.unit(start), b = WebMercator.unit(end), metre = WebMercator.unitsPerMetre(at: start.latitude)
        let half = Double(metresWide) / 2 * metre, margin = half + sight * metre
        let low = square(min(a.x, b.x) - margin, min(a.y, b.y) - margin), high = square(max(a.x, b.x) + margin, max(a.y, b.y) + margin)
        guard high.column - low.column < mostSquares, high.row - low.row < mostSquares else { return }
        // A square's middle to its corner: past this and the margin, nothing in the square is near the stretch.
        let corner = 0.5.squareRoot() / across
        for row in low.row...high.row {
            for column in low.column...high.column {
                let x = Double(column) / across, y = Double(row) / across
                let stretch = Stretch(ax: Float(a.x - x), ay: Float(a.y - y), bx: Float(b.x - x), by: Float(b.y - y), halfWidth: Float(half))
                guard Double(distance(Float(0.5 / across), Float(0.5 / across), stretch)) <= corner + margin else { continue }
                stretches[key(column, row), default: []].append(stretch)
            }
        }
    }

    // MARK: Places

    /// From a place to a stretch, both from one square's corner.
    private static func distance(_ x: Float, _ y: Float, _ stretch: Stretch) -> Float {
        let dx = stretch.bx - stretch.ax, dy = stretch.by - stretch.ay, length = dx * dx + dy * dy
        let along = length > 0 ? min(max(((x - stretch.ax) * dx + (y - stretch.ay) * dy) / length, 0), 1) : 0
        let ex = x - stretch.ax - along * dx, ey = y - stretch.ay - along * dy
        return (ex * ex + ey * ey).squareRoot()
    }

    /// The square at (`x`, `y`), and its key.
    private static func square(_ x: Double, _ y: Double) -> (column: Int, row: Int, key: Int) {
        let column = Int((x * across).rounded(.down)), row = Int((y * across).rounded(.down))
        return (column, row, key(column, row))
    }

    private static func key(_ column: Int, _ row: Int) -> Int { (row << 20) + column }

    /// The five-degree square of the world a point is in, which is what a region covers.
    private static func region(at point: GeoPoint) -> Int {
        let side = Double(WorldRegionShore.side)
        return Int((point.latitude / side).rounded(.down)) * 1_000 + Int((AtlasGrid.normalised(point.longitude) / side).rounded(.down))
    }
}
