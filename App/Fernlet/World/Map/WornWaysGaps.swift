import Foundation
import WorldMapStore

/// Closes the breaks in a road driven only about three times (owner 2026-12-28). A few drives split between neighbouring
/// cells leave some cells short of a level, so the road drew in pieces.
///
/// From each loose end of what is drawn, it looks straight ahead for the road's next piece and joins the two over cells
/// that were driven too. It crosses only where the drives beside each other add up to about a road's fewest
/// (``support``), so a street driven once or twice between two roads stays undrawn. Pure and bounded: at most ``rounds``
/// rounds, each looking at most ``maxSteps`` cells ahead of each end.
nonisolated enum WornWaysGaps {
    /// The longest break closed, in cells (each about 30 m across).
    static let maxSteps = 8
    /// How many times it looks: a join makes a new end where the piece it met was a single cell.
    static let rounds = 4
    /// The fewest trips a joined cell and its six neighbours hold together, each counted up to three: a road's band is about
    /// three cells long there, so three drives hold about nine, however they split between neighbouring cells.
    static let support = 8.0
    /// How far round an end its piece is looked at, in cells, and how far aside the way ahead may lie (the cosine).
    static let endReach = 3
    static let ahead = 0.5
    /// How far ahead of an end its own piece may still reach, in cells (a road's band is not cut square).
    static let behind = 0.3

    private static let steps = [(1, 0), (0, 1), (-1, 1), (-1, 0), (0, -1), (1, -1)]

    /// `pooled` with the breaks between its worn cells joined, each at the lower level of the two ends. `trips` are the
    /// counted trips of every cell passed. An abandoned road is left as it is.
    static func closed(_ pooled: [HexCell: WornLevel], trips: [HexCell: Double]) -> [HexCell: WornLevel] {
        var levels = pooled
        // A road given up stays given up: its old trips never carry a join.
        let trips = trips.filter { pooled[$0.key] != .abandoned }
        for _ in 0..<rounds {
            var joins: [HexCell: WornLevel] = [:]
            for (cell, level) in levels where level >= .one {
                for way in waysOut(of: cell, levels) {
                    guard let join = join(from: cell, way: way, levels, trips: trips) else { continue }
                    for own in join.cells { joins[own] = max(joins[own] ?? .one, min(level, join.level)) }
                }
            }
            guard !joins.isEmpty else { return levels }
            levels.merge(joins) { max($0, $1) }
        }
        return levels
    }

    /// Where `cell` lies, in cells.
    private static func place(_ cell: HexCell) -> (x: Double, y: Double) {
        (Double(cell.q) + Double(cell.r) / 2, Double(cell.r) * 3.0.squareRoot() / 2)
    }

    /// The ways out of a loose end: the one away from its own piece where all of that near `cell` lies behind it, or six
    /// ways round from a cell on its own; none anywhere else.
    private static func waysOut(of cell: HexCell, _ levels: [HexCell: WornLevel]) -> [(x: Double, y: Double)] {
        let own = place(cell)
        var piece = Set([cell]), front = [cell]
        for _ in 0..<endReach {
            front = front.flatMap { tip in steps.map { HexCell(q: tip.q + $0.0, r: tip.r + $0.1) } }.filter { beside in
                (levels[beside] ?? .abandoned) >= .one && piece.insert(beside).inserted
            }
        }
        piece.remove(cell)
        guard !piece.isEmpty else { return steps.map { place(HexCell(q: $0.0, r: $0.1)) } }
        let near = piece.map(place).map { (x: $0.x - own.x, y: $0.y - own.y) }
        let x = near.reduce(0) { $0 - $1.x }, y = near.reduce(0) { $0 - $1.y }, length = hypot(x, y)
        guard length > 0 else { return [] }
        let way = (x: x / length, y: y / length)
        return near.allSatisfy { $0.x * way.x + $0.y * way.y < behind } ? [way] : []
    }

    /// The best driven way from the end `cell` ahead to the next worn cell: its cells and that cell's level.
    private static func join(from cell: HexCell, way: (x: Double, y: Double), _ levels: [HexCell: WornLevel],
                             trips: [HexCell: Double]) -> (cells: [HexCell], level: WornLevel)? {
        let own = place(cell)
        var paths: [HexCell: (cells: [HexCell], sum: Double)] = [cell: ([], 0)]
        var front = [cell]
        for _ in 0...maxSteps {
            var next: [HexCell: (cells: [HexCell], sum: Double)] = [:]
            var met: (cells: [HexCell], sum: Double, level: WornLevel)?
            for tip in front {
                guard let path = paths[tip] else { continue }
                for step in steps {
                    let beside = HexCell(q: tip.q + step.0, r: tip.r + step.1)
                    guard paths[beside] == nil else { continue }
                    let there = place(beside), x = there.x - own.x, y = there.y - own.y
                    guard x * way.x + y * way.y > ahead * hypot(x, y) else { continue }
                    if let level = levels[beside], level >= .one {
                        if !path.cells.isEmpty, path.sum > met?.sum ?? 0 { met = (path.cells, path.sum, level) }
                        continue
                    }
                    guard let count = trips[beside], count > 0 else { continue }
                    let held = holds(beside, trips: trips)
                    guard held >= support, path.sum + held > next[beside]?.sum ?? 0 else { continue }
                    next[beside] = (path.cells + [beside], path.sum + held)
                }
            }
            if let met { return (met.cells, met.level) }
            guard !next.isEmpty else { return nil }
            paths.merge(next) { old, _ in old }
            front = next.keys.sorted { ($0.q, $0.r) < ($1.q, $1.r) }
        }
        return nil
    }

    /// The trips `cell` and its six neighbours hold, each counted up to three.
    private static func holds(_ cell: HexCell, trips: [HexCell: Double]) -> Double {
        steps.reduce(min(3, trips[cell] ?? 0)) { sum, step in
            sum + min(3, trips[HexCell(q: cell.q + step.0, r: cell.r + step.1)] ?? 0)
        }
    }
}
