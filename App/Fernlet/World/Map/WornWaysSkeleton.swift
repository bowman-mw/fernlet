import Foundation
import WorldMapStore

/// The middle line of a band of worn cells, loops and junctions kept (owner 2026-12-27: grey roads broke where they
/// meet, at roundabouts, at back-to-back turns, and where a road's two directions run apart). It replaces a spanning
/// tree, which can hold no loop and doubled back in a wide band.
///
/// - The band is laid on a lattice twice as fine as the hexes (each cell's centre and the middle of each side two
///   cells share), which is again a hex lattice, so "still in one piece" is a test on a point's six neighbours.
/// - Each point's density is its nearby cells' trips. Points come off from the faintest and outermost in, never one that
///   would cut the band, so what stays is its ridge.
/// - First the band opens where the density dips between two roads. Once thinned, stray links between two roads go; a loop
///   narrow all along (a roundabout, or two directions under about 60 m apart, too close for the counter to tell apart)
///   closes to its middle; short spurs go; and junctions a few points apart become one shared point, or two with a short
///   run between where two side roads leave a road on opposite sides a little apart.
///
/// Pure and bounded by the band's cells; the counter alone goes in, so it works for all history.
nonisolated struct WornWaysSkeleton {
    /// A point in Mercator units.
    typealias Point = WornWaysSmoothing.Point

    /// One stretch between two ends or junctions: its points, and each one's level.
    struct Chain {
        var points: [Point]
        var levels: [WornLevel]
        /// Whether it is a loop with no junction on it (its first and last points are the same).
        var isLoop: Bool
    }

    /// The density's spread, in metres.
    static let spread = 15.0
    /// The spread a point's place is worked out over, in metres at the grid's reference latitude, as ``spread``.
    static let placeSpread = 18.0
    /// How much each step in from the band's edge counts beside the density, so a wide band (two roads in one) thins to its middle.
    static let depthShare = 0.15
    /// How far in the middle of one road's own band may lie, in steps: a spur off a wider band may be that much longer.
    static let narrowSpur = 2
    /// The band opens where the density is under this share of the ridge on both sides, and on along the dip while it
    /// stays under the second.
    static let valleyShare = 0.6
    static let valleyCarryShare = 0.95
    /// How far a road's middle stands above its sides.
    static let ridgeShare = 1.1
    /// A long loop closes to its middle when no point inside is this far from its line, in metres at the reference
    /// latitude: two roads under about 60 m apart at 45 degrees north, 70 m at 33 (the counter's cells are wider there).
    /// A short one (at most ``compactLoop`` lattice steps from end to end inside) closes only under ``tinyReach``, a
    /// roundabout, so a downtown block of 80 m stays open.
    static let narrowReach = 30.0
    static let tinyReach = 26.0
    static let compactLoop = 6
    /// The most points of a loop looked at.
    static let maxNarrowLoop = 4_000
    /// A link between two roads that both carry on past it is stray readings, not a street, when it runs over a cell with
    /// fewer trips than make a road, and is fainter there than this share of the busier road.
    static let roadTrips = 3.0
    static let strayShare = 0.55
    /// The longest link looked at, in lattice steps.
    static let maxStraySteps = 9
    /// How far both roads must carry on past such a link each way, in lattice steps: past a stub, the link is the road.
    static let carriesOn = 5
    /// The longest spur taken off, and the longest link between two junctions drawn as one, in lattice steps (about 15 m).
    static let maxSpurSteps = 3
    static let maxLinkSteps = 3
    /// How far from a junction its arms are read, in metres, and the most the junction moves to meet them.
    static let armReach = 30.0...100.0
    static let maxJunctionMove = 25.0
    /// How far from a junction its arms are read to tell two turns from one crossing: past the corners the drives cut.
    static let sideReach = 50.0...130.0
    /// How far apart two side roads on opposite sides of a road leave it to be drawn as two turns with a run between, in
    /// metres (nearer is one crossing), and how nearly opposite they are (the cosine).
    static let sideGap = 25.0...80.0
    static let opposite = 0.85
    /// How near square they leave the road (the sine): at a sharper angle a small error moves the point far along it.
    static let square = 0.8

    private var nodes: [HexCell] = []
    private var index: [HexCell: Int] = [:]
    /// Six neighbours a node (-1: none).
    private var near: [Int] = []
    private var kept: [Bool] = []
    /// The fewest trips of the cells each point lies in.
    private var trips: [Double] = []
    private var density: [Double] = []
    private var score: [Double] = []
    /// How many steps in from the band's edge each point is.
    private var depth: [Int] = []
    private var places: [Point] = []
    private var levels: [WornLevel] = []

    /// The middle lines of the band `levels`, its cells weighted by `weights` (their trips; 1 for a cell missing).
    static func chains(_ levels: [HexCell: WornLevel], weights: [HexCell: Double]) -> [Chain] {
        guard levels.count > 1 else { return [] }
        var skeleton = WornWaysSkeleton(levels, weights: weights)
        skeleton.openValleys()
        skeleton.thin()
        skeleton.dropStrayLinks()
        skeleton.closeNarrowLoops()
        skeleton.pruneSpurs()
        return skeleton.joined()
    }

    // MARK: The lattice

    private static let steps = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)]

    private init(_ cells: [HexCell: WornLevel], weights: [HexCell: Double]) {
        for cell in cells.keys.sorted().prefix(WornWayRuns.maxCells) {
            guard let own = cells[cell] else { continue }
            add(HexCell(q: 2 * cell.q, r: 2 * cell.r), level: own)
            trips.append(weights[cell] ?? Self.roadTrips)
            for step in Self.steps.prefix(3) {
                let beside = HexCell(q: cell.q + step.0, r: cell.r + step.1)
                guard let other = cells[beside] else { continue }
                trips.append(min(weights[cell] ?? Self.roadTrips, weights[beside] ?? Self.roadTrips))
                add(HexCell(q: 2 * cell.q + step.0, r: 2 * cell.r + step.1), level: min(own, other))
            }
        }
        kept = Array(repeating: true, count: nodes.count)
        link()
        weigh(cells, weights: weights)
    }

    private mutating func add(_ node: HexCell, level: WornLevel) {
        index[node] = nodes.count
        nodes.append(node)
        levels.append(level)
    }

    private mutating func link() {
        near = []
        near.reserveCapacity(6 * nodes.count)
        for node in nodes { for step in Self.steps { near.append(index[HexCell(q: node.q + step.0, r: node.r + step.1)] ?? -1) } }
    }

    /// Each node's density and place from the cells near it.
    private mutating func weigh(_ cells: [HexCell: WornLevel], weights: [HexCell: Double]) {
        let count = nodes.count
        var density = Array(repeating: 0.0, count: count), total = density, x = density, y = density
        // A cell is one size in Mercator units everywhere, so the spreads are too.
        let unit = WebMercator.unitsPerMetre(at: MercatorHexGrid.referenceLatitude)
        var taps: [(q: Int, r: Int, near: Double, wide: Double)] = []
        for q in -4...4 {
            for r in max(-4, -q - 4)...min(4, -q + 4) {
                let p = Self.point(HexCell(q: q, r: r)), square = (p.x * p.x + p.y * p.y) / (unit * unit)
                taps.append((q, r, exp(-square / (2 * Self.spread * Self.spread)), exp(-square / (2 * Self.placeSpread * Self.placeSpread))))
            }
        }
        func spread(_ cell: HexCell, _ weight: Double) {
            let centre = HexCell(q: 2 * cell.q, r: 2 * cell.r), place = Self.point(centre)
            for tap in taps {
                guard let node = index[HexCell(q: centre.q + tap.q, r: centre.r + tap.r)] else { continue }
                density[node] += weight * tap.near
                total[node] += weight * tap.wide
                x[node] += weight * tap.wide * place.x
                y[node] += weight * tap.wide * place.y
            }
        }
        // In the cells' own order, so the same counts always draw the same line.
        for cell in Set(cells.keys).union(weights.keys).sorted() {
            let weight = weights[cell] ?? 1
            if weight > 0 { spread(cell, weight) }
        }
        places = nodes.indices.map { total[$0] > 0 ? (x[$0] / total[$0], y[$0] / total[$0]) : Self.point(nodes[$0]) }
        self.density = density
        depth = depths()
        score = Self.relative(density, near: near)
        for node in nodes.indices { score[node] += Self.depthShare * Double(depth[node]) }
    }

    /// How many steps each node is in from the band's edge (0 at the edge).
    private func depths() -> [Int] {
        var depth = Array(repeating: -1, count: nodes.count)
        var edge = nodes.indices.filter { node in (0..<6).contains { near[6 * node + $0] < 0 } }
        for node in edge { depth[node] = 0 }
        for step in 1...max(1, nodes.count) {
            var next: [Int] = []
            for node in edge {
                for direction in 0..<6 {
                    let beside = near[6 * node + direction]
                    if beside >= 0, depth[beside] < 0 { depth[beside] = step; next.append(beside) }
                }
            }
            if next.isEmpty { break }
            edge = next
        }
        return depth
    }

    private static func point(_ node: HexCell) -> Point {
        let centre = MercatorHexGrid.centre(of: node)
        return (centre.x / 2, centre.y / 2)
    }

    // MARK: Thinning

    /// Each point's density against the strongest near it, so a quiet road's ridge counts like a busy one's.
    private static func relative(_ density: [Double], near: [Int]) -> [Double] {
        density.indices.map { node in
            var best = density[node]
            for direction in 0..<6 {
                let one = near[6 * node + direction]
                guard one >= 0 else { continue }
                best = max(best, density[one])
                for turn in 0..<2 {
                    let two = near[6 * one + (direction + turn) % 6]
                    if two >= 0 { best = max(best, density[two]) }
                }
            }
            return best > 0 ? density[node] / best : 0
        }
    }

    /// Whether `node` stands above both its sides, two steps out, in some direction: a road runs through it, however
    /// quiet a stretch of it.
    private func isRidge(_ node: Int) -> Bool {
        func beside(_ direction: Int) -> Double {
            let one = near[6 * node + direction]
            guard one >= 0 else { return 0 }
            let two = near[6 * one + direction]
            return two >= 0 ? density[two] : 0
        }
        return (0..<3).contains { max(beside($0), beside($0 + 3)) * Self.ridgeShare < density[node] }
    }

    /// Opens the band where the density dips between two roads, or over a block's middle: stray readings fill a gap there
    /// that no road runs through.
    private mutating func openValleys() {
        var dip = Array(repeating: 1.0, count: nodes.count)
        for node in nodes.indices where depth[node] > 0 && !isRidge(node) {
            let highest = (0..<6).map { direction -> Double in
                var best = 0.0, tip = node
                for _ in 0..<4 {
                    tip = near[6 * tip + direction]
                    guard tip >= 0 else { break }
                    best = max(best, density[tip])
                }
                return best
            }
            let ridge = (0..<3).map { min(highest[$0], highest[$0 + 3]) }.max() ?? 0
            if ridge > density[node] { dip[node] = density[node] / ridge }
        }
        var valley = nodes.indices.filter { dip[$0] < Self.valleyShare }
        for node in valley { kept[node] = false }
        while let node = valley.popLast() {
            for beside in around(node) where dip[beside] < Self.valleyCarryShare {
                kept[beside] = false
                valley.append(beside)
            }
        }
    }

    /// Takes points off, faintest first, while the band stays in the same pieces with the same holes; an end stays.
    private mutating func thin() {
        var order = nodes.indices.filter { kept[$0] }.sorted { (score[$0], $0) < (score[$1], $1) }
        for _ in 0..<64 {
            let before = order.count
            order = order.filter { node in
                if isLoose(node) { kept[node] = false }
                return kept[node]
            }
            if order.count == before { break }
        }
    }

    /// Whether `node` can go: its kept neighbours are one unbroken run of two to five.
    private func isLoose(_ node: Int) -> Bool {
        var count = 0, runs = 0
        var last = has(near[6 * node + 5])
        for direction in 0..<6 {
            let here = has(near[6 * node + direction])
            if here { count += 1 }
            if here && !last { runs += 1 }
            last = here
        }
        return runs == 1 && count >= 2
    }

    private func has(_ node: Int) -> Bool { node >= 0 && kept[node] }

    private func around(_ node: Int) -> [Int] { (0..<6).map { near[6 * node + $0] }.filter(has) }

    /// Closes to its middle each loop that is narrow all along (``narrowReach``) or tiny (``tinyReach``).
    private mutating func closeNarrowLoops() {
        var seen = Set<HexCell>()
        var holes: [[HexCell]] = []
        let starts = nodes.indices.filter { kept[$0] }
        for start in starts {
            for step in Self.steps {
                let first = HexCell(q: nodes[start].q + step.0, r: nodes[start].r + step.1)
                guard !isKept(first), !seen.contains(first) else { continue }
                var hole = [first], own: Set<HexCell> = [first], next = 0, open = false
                while next < hole.count, !open {
                    let cell = hole[next]
                    next += 1
                    if !isNear(cell, reach: Self.narrowReach) { open = true; break }
                    for step in Self.steps {
                        let beside = HexCell(q: cell.q + step.0, r: cell.r + step.1)
                        guard !isKept(beside), !own.contains(beside) else { continue }
                        if seen.contains(beside) || hole.count >= Self.maxNarrowLoop { open = true; break }
                        own.insert(beside)
                        hole.append(beside)
                    }
                }
                seen.formUnion(own)
                if !open, Self.stretch(hole) > Self.compactLoop || hole.allSatisfy({ isNear($0, reach: Self.tinyReach) }) { holes.append(hole) }
            }
        }
        guard !holes.isEmpty else { return }
        for hole in holes { fill(hole) }
        link()
        thin()
    }

    /// How many lattice steps `hole` is from end to end.
    private static func stretch(_ hole: [HexCell]) -> Int {
        [\HexCell.q, \HexCell.r].map { side in span(hole.map { Int($0[keyPath: side]) }) }.reduce(span(hole.map { Int($0.q) + Int($0.r) }), max)
    }

    private static func span(_ values: [Int]) -> Int { (values.max() ?? 0) - (values.min() ?? 0) }

    /// Whether a point inside a loop has the loop's line within `metres` (at the reference latitude).
    private func isNear(_ node: HexCell, reach metres: Double) -> Bool {
        let own = Self.point(node), reach = metres * WebMercator.unitsPerMetre(at: MercatorHexGrid.referenceLatitude)
        for q in -3...3 {
            for r in max(-3, -q - 3)...min(3, -q + 3) {
                guard let beside = index[HexCell(q: node.q + q, r: node.r + r)], kept[beside] else { continue }
                if hypot(places[beside].x - own.x, places[beside].y - own.y) < reach { return true }
            }
        }
        return false
    }

    /// Takes off the links stray readings leave between two roads side by side: a short link from one junction to another,
    /// over a cell that is no road of its own (``roadTrips``). Both roads run on past it, so neither breaks.
    private mutating func dropStrayLinks() {
        let isJunction = nodes.indices.map { kept[$0] && around($0).count >= 3 }
        for node in nodes.indices where isJunction[node] {
            for first in around(node) where !isJunction[first] {
                var path = [node, first]
                while path.count <= Self.maxStraySteps, let tip = path.last, !isJunction[tip],
                      let step = around(tip).first(where: { $0 != path[path.count - 2] }) { path.append(step) }
                guard let end = path.last, isJunction[end], node != end, around(node).count >= 3, around(end).count >= 3 else { continue }
                let link = path[1..<(path.count - 1)]
                let busiest = max(density[node], density[end])
                guard link.contains(where: { trips[$0] < Self.roadTrips && density[$0] < Self.strayShare * busiest }) else { continue }
                guard doesCarryOn(past: node, without: link), doesCarryOn(past: end, without: link) else { continue }
                for own in link { kept[own] = false }
            }
        }
        thin()
    }

    /// Whether every line out of `junction` but `link` runs at least ``carriesOn`` steps.
    private func doesCarryOn(past junction: Int, without link: ArraySlice<Int>) -> Bool {
        around(junction).filter { !link.contains($0) }.allSatisfy { arm in
            var seen = Set(link).union([junction, arm]), edge = [arm]
            for _ in 1..<Self.carriesOn {
                edge = edge.flatMap(around).filter { seen.insert($0).inserted }
            }
            return !edge.isEmpty
        }
    }

    private func isKept(_ node: HexCell) -> Bool { index[node].map { kept[$0] } ?? false }

    private mutating func fill(_ hole: [HexCell]) {
        let middles = hole.map(Self.point)
        let middle = (x: middles.reduce(0) { $0 + $1.x } / Double(hole.count), y: middles.reduce(0) { $0 + $1.y } / Double(hole.count))
        var rim = Set<HexCell>()
        for cell in hole { for step in Self.steps { rim.insert(HexCell(q: cell.q + step.0, r: cell.r + step.1)) } }
        rim.subtract(hole)
        let level = rim.compactMap { index[$0].map { levels[$0] } }.max() ?? .one
        for cell in hole {
            if index[cell] == nil {
                add(cell, level: level)
                kept.append(true)
                score.append(0)
                density.append(0)
                trips.append(Self.roadTrips)
                depth.append(0)
                places.append(Self.point(cell))
            }
            guard let node = index[cell] else { continue }
            kept[node] = true
            levels[node] = max(levels[node], level)
        }
        // The middle stays: the points furthest in, then the nearest to the loop's middle.
        var deep: [HexCell: Int] = [:]
        var edge = Array(rim)
        for cell in rim { deep[cell] = 0 }
        let inside = Set(hole)
        for step in 1...hole.count {
            var next: [HexCell] = []
            for cell in edge {
                for side in Self.steps {
                    let beside = HexCell(q: cell.q + side.0, r: cell.r + side.1)
                    if inside.contains(beside), deep[beside] == nil { deep[beside] = step; next.append(beside) }
                }
            }
            if next.isEmpty { break }
            edge = next
        }
        for (cell, steps) in deep {
            guard let node = index[cell] else { continue }
            let p = Self.point(cell)
            score[node] = 10 + Double(steps) - hypot(p.x - middle.x, p.y - middle.y) / (MercatorHexGrid.radius * 1_000)
            places[node] = p
        }
    }

    /// Takes off the spurs (an end to a junction) of at most ``maxSpurSteps`` past the band's own edge there,
    /// the longest left where all of a junction's arms are spurs.
    private mutating func pruneSpurs() {
        let longest = Self.maxSpurSteps + (depth.max() ?? 0)
        for _ in 0..<3 {
            var spurs: [Int: [[Int]]] = [:]
            for leaf in nodes.indices where kept[leaf] && around(leaf).count == 1 {
                var path = [leaf], tip = around(leaf)[0]
                while path.count <= longest, around(tip).count == 2, let step = around(tip).first(where: { !path.contains($0) }) {
                    path.append(tip)
                    tip = step
                }
                guard path.count <= Self.maxSpurSteps + max(0, depth[tip] - Self.narrowSpur), around(tip).count >= 3 else { continue }
                spurs[tip, default: []].append(path)
            }
            guard !spurs.isEmpty else { return }
            for (junction, branches) in spurs.sorted(by: { $0.key < $1.key }) {
                var sorted = branches.sorted { ($0.count, $0[0]) < ($1.count, $1[0]) }
                if around(junction).count - sorted.count <= 1 { sorted.removeLast() }
                for node in sorted.joined() { kept[node] = false }
            }
            thin()
        }
    }

    // MARK: Junctions and chains

    /// The kept points walked into chains, junctions a few steps apart drawn as one shared point.
    private func joined() -> [Chain] {
        var group = Array(nodes.indices)
        func root(_ node: Int) -> Int {
            var tip = node
            while group[tip] != tip { group[tip] = group[group[tip]]; tip = group[tip] }
            return tip
        }
        let isJunction = nodes.indices.map { kept[$0] && around($0).count >= 3 }
        var walked: [[Int]] = []
        var used = Set<Int>()
        for node in nodes.indices where kept[node] && (isJunction[node] || around(node).count == 1) {
            for first in around(node) {
                if isJunction[first] {
                    if isJunction[node] { group[root(node)] = root(first) }
                    if isJunction[node] || used.contains(node) { continue }
                }
                guard !used.contains(first) || isJunction[first] else { continue }
                var path = [node, first]
                while let tip = path.last, !isJunction[tip], let step = around(tip).first(where: { $0 != path[path.count - 2] }) {
                    used.insert(tip)
                    path.append(step)
                }
                if let end = path.last, !isJunction[end] { used.insert(end) }
                if !isJunction[node] { used.insert(node) }
                walked.append(path)
            }
        }
        // Shortest first, each junction joined to one other at most, so a row of them never folds into one point.
        var joinedOnce = Set<Int>()
        let links = walked.filter { $0.count - 1 <= Self.maxLinkSteps && isJunction[$0[0]] && isJunction[$0[$0.count - 1]] }
        for path in links.sorted(by: { ($0.count, $0[0], $0[1]) < ($1.count, $1[0], $1[1]) }) {
            let one = root(path[0]), other = root(path[path.count - 1])
            guard one != other, !joinedOnce.contains(one), !joinedOnce.contains(other) else { continue }
            group[one] = other
            joinedOnce.insert(other)
        }
        walked.removeAll { path in
            path.count - 1 <= 2 * Self.maxLinkSteps && isJunction[path[0]] && isJunction[path[path.count - 1]]
                && root(path[0]) == root(path[path.count - 1])
        }
        let arms = arms(of: walked, isJunction: isJunction, root: root)
        var members: [Int: [Int]] = [:]
        for node in nodes.indices where isJunction[node] { members[root(node), default: []].append(node) }
        var starts: [Int: End] = [:], ends: [Int: End] = [:], runs: [Chain] = []
        for (group, own) in members.sorted(by: { $0.key < $1.key }) {
            let meeting = Meeting(own.map { places[$0] }, arms: arms[group] ?? [])
            let clear = meeting.run == nil ? Self.armReach.lowerBound : Self.sideReach.lowerBound
            for (arm, place) in zip(arms[group] ?? [], meeting.places) {
                if arm.isStart { starts[arm.path] = (place, clear) } else { ends[arm.path] = (place, clear) }
            }
            if let run = meeting.run {
                let level = own.map { levels[$0] }.max() ?? .one
                runs.append(Chain(points: [run.0, run.1], levels: [level, level], isLoop: false))
            }
        }
        let chains = walked.enumerated().map { number, path in chain(path, from: starts[number], to: ends[number]) } + runs
        return chains + loops(isJunction: isJunction, used: used)
    }

    /// The arms of each junction, under its shared point (`root`).
    private func arms(of walked: [[Int]], isJunction: [Bool], root: (Int) -> Int) -> [Int: [Arm]] {
        var arms: [Int: [Arm]] = [:]
        for (number, path) in walked.enumerated() {
            let points = path.map { places[$0] }, end = path[path.count - 1]
            if isJunction[path[0]] { arms[root(path[0]), default: []].append(Arm(path: number, isStart: true, points: points)) }
            if isJunction[end] { arms[root(end), default: []].append(Arm(path: number, isStart: false, points: points.reversed())) }
        }
        return arms
    }

    /// The loops with no junction on them: the kept points no other chain `used`.
    private func loops(isJunction: [Bool], used: Set<Int>) -> [Chain] {
        var used = used, loops: [Chain] = []
        for node in nodes.indices where kept[node] && !isJunction[node] && !used.contains(node) && around(node).count == 2 {
            var path = [node, around(node)[0]]
            used.insert(node)
            while let tip = path.last, tip != node, let step = around(tip).first(where: { $0 != path[path.count - 2] }) {
                used.insert(tip)
                path.append(step)
            }
            loops.append(Chain(points: path.map { places[$0] }, levels: path.map { levels[$0] }, isLoop: true))
        }
        return loops
    }

    /// A chain's end at a junction: the meeting point, and how near it the chain's own points are dropped, in metres.
    private typealias End = (place: Point, clear: Double)

    /// `path` as a chain that starts and ends at the given meeting points, its own points right beside them dropped.
    private func chain(_ path: [Int], from start: End?, to end: End?) -> Chain {
        var points = path.map { places[$0] }, own = path.map { levels[$0] }
        if let (from, near) = start {
            let clear = WornWaysSmoothing.metres(near, near: from)
            while points.count > 2, hypot(points[1].x - from.x, points[1].y - from.y) < clear { points.remove(at: 1); own.remove(at: 1) }
            points[0] = from
        }
        if let (to, near) = end {
            let clear = WornWaysSmoothing.metres(near, near: to)
            while points.count > 2, hypot(points[points.count - 2].x - to.x, points[points.count - 2].y - to.y) < clear {
                points.remove(at: points.count - 2)
                own.remove(at: own.count - 2)
            }
            points[points.count - 1] = to
        }
        return Chain(points: points, levels: own, isLoop: false)
    }

    /// One road's end at a junction: which walked path, which end of it, and its points from the junction out.
    private struct Arm {
        let path: Int
        let isStart: Bool
        let points: [Point]
    }

    /// Where a junction's arms meet: one point, or two with a short run between them where two side roads leave the same
    /// road on opposite sides a little apart (a right turn, a short run, then a left).
    private struct Meeting {
        /// Each arm's own meeting point, in the arms' order.
        private(set) var places: [Point] = []
        /// The ends of the short run between two points, if there are two.
        private(set) var run: (Point, Point)?

        /// The line an arm runs along over a stretch of its way out, in metres from its middle.
        private struct Line {
            /// The middle of the points read, and the way out from the junction.
            let x, y, east, north: Double

            /// How far along `other` this line crosses it, from `other`'s own middle (nil: not near square).
            func crossing(_ other: Line) -> Double? {
                let turn = other.east * north - other.north * east
                guard abs(turn) > square else { return nil }
                return ((x - other.x) * north - (y - other.y) * east) / turn
            }

            func dot(_ other: Line) -> Double { east * other.east + north * other.north }
        }

        init(_ own: [Point], arms: [Arm]) {
            let count = Double(own.count)
            let middle = (x: own.reduce(0) { $0 + $1.x } / count, y: own.reduce(0) { $0 + $1.y } / count)
            let unit = WornWaysSmoothing.metres(1, near: middle)
            let lines = arms.map { Self.line($0.points, from: middle, unit: unit, over: armReach) }
            let one = Self.nearest(lines.compactMap { $0 })
            places = arms.map { _ in (middle.x + one.x * unit, middle.y + one.y * unit) }
            guard let split = Self.split(arms.map { Self.line($0.points, from: middle, unit: unit, over: sideReach) }) else { return }
            let ends = split.ends.map { (x: middle.x + $0.x * unit, y: middle.y + $0.y * unit) }
            places = split.sides.map { ends[$0] }
            run = (ends[0], ends[1])
        }

        /// The line through an arm's points, or nil with too few to tell.
        private static func line(_ arm: [Point], from middle: Point, unit: Double, over span: ClosedRange<Double>) -> Line? {
            let reach = arm.map { hypot($0.x - middle.x, $0.y - middle.y) / unit }
            let end = reach.firstIndex { $0 > span.upperBound } ?? arm.count
            let read = (0..<end).filter { reach[$0] >= span.lowerBound }.map { (x: (arm[$0].x - middle.x) / unit, y: (arm[$0].y - middle.y) / unit) }
            guard read.count >= 3 else { return nil }
            let mx = read.reduce(0) { $0 + $1.x } / Double(read.count), my = read.reduce(0) { $0 + $1.y } / Double(read.count)
            var xx = 0.0, xy = 0.0, yy = 0.0
            for p in read { xx += (p.x - mx) * (p.x - mx); xy += (p.x - mx) * (p.y - my); yy += (p.y - my) * (p.y - my) }
            let angle = atan2(2 * xy, xx - yy) / 2, out = cos(angle) * mx + sin(angle) * my < 0 ? -1.0 : 1
            return Line(x: mx, y: my, east: out * cos(angle), north: out * sin(angle))
        }

        /// The point nearest all the lines, in metres from the middle and never far from it.
        private static func nearest(_ lines: [Line]) -> Point {
            var a = 0.15, b = 0.0, c = 0.15, u = 0.0, v = 0.0
            for line in lines {
                let nx = -line.north, ny = line.east, along = nx * line.x + ny * line.y
                a += nx * nx; b += nx * ny; c += ny * ny
                u += nx * along; v += ny * along
            }
            let determinant = a * c - b * b
            guard determinant > 0 else { return (0, 0) }
            let x = (c * u - b * v) / determinant, y = (a * v - b * u) / determinant, far = max(1, hypot(x, y) / maxJunctionMove)
            return (x / far, y / far)
        }

        /// The two points of a road (one arm, or two in line) that two opposite side roads leave ``sideGap`` metres apart,
        /// and which of them each arm goes to; nil where the arms meet at one.
        private static func split(_ found: [Line?]) -> (ends: [Point], sides: [Int])? {
            let lines = found.compactMap { $0 }
            guard lines.count == found.count, (3...4).contains(lines.count) else { return nil }
            var best: (gap: Double, ends: [Point], sides: [Int])?
            for one in lines.indices {
                for other in lines.indices where other > one && lines[one].dot(lines[other]) < -opposite {
                    let stems = lines.indices.filter { $0 != one && $0 != other }
                    let road = lines[stems[0]]
                    guard stems.count == 1 || road.dot(lines[stems[1]]) < -opposite,
                          let first = lines[one].crossing(road), let second = lines[other].crossing(road) else { continue }
                    let gap = abs(first - second)
                    guard sideGap.contains(gap), gap > best?.gap ?? 0 else { continue }
                    let ends = [first, second].map { (x: road.x + $0 * road.east, y: road.y + $0 * road.north) }
                    var sides = lines.indices.map { $0 == other ? 1 : 0 }
                    // The road leaves from the side road nearer it; a second stretch of it leaves from the other.
                    sides[stems[0]] = first > second ? 0 : 1
                    if stems.count == 2 { sides[stems[1]] = 1 - sides[stems[0]] }
                    best = (gap, ends, sides)
                }
            }
            return best.map { ($0.ends, $0.sides) }
        }
    }
}
