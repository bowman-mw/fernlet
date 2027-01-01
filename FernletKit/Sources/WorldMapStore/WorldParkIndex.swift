import Foundation

/// The parks of the downloaded land files, ready to be asked about: a box round each, so a map skips the ones it does not
/// see. The parks themselves stay in the ``WorldLandRegion``s, which it holds.
///
/// Two questions: which hexes of a screen lie in any park (``rows(latitudes:west:east:)``), and which named park a place
/// is in (``namedPark(at:)``). A value, safe from any actor. Making one reads every outline once, so make it off the main
/// actor.
public nonisolated struct WorldParkIndex: Sendable {
    /// One park with the box round it, in its region's steps.
    fileprivate struct Entry: Sendable {
        let region: Int, park: Int
        let west: Int32, east: Int32, south: Int32, north: Int32
    }

    /// The land files.
    public let regions: [WorldLandRegion]
    /// Every park asked for, region by region, each region's largest first.
    private let entries: [Entry]

    /// The index of `regions`' parks, or only of those `isWanted` keeps. Bounded: the files' own limits,
    /// ``WorldLandRegion/maxPoints`` points each.
    public init(regions: [WorldLandRegion], isWanted: (WorldLandRegion.Park) -> Bool = { _ in true }) {
        self.regions = regions
        var entries: [Entry] = []
        for (number, region) in regions.enumerated() {
            for (index, park) in region.parks.enumerated() where isWanted(park) {
                var box: (west: Int32, east: Int32, south: Int32, north: Int32) = (.max, .min, .max, .min)
                for ring in park.rings {
                    for place in ring {
                        box = (min(box.west, place.east), max(box.east, place.east), min(box.south, place.north), max(box.north, place.north))
                    }
                }
                guard box.west <= box.east else { continue }
                entries.append(Entry(region: number, park: index, west: box.west, east: box.east, south: box.south, north: box.north))
            }
        }
        self.entries = entries
    }

    /// Whether there is no park at all.
    public var isEmpty: Bool { entries.isEmpty }

    /// Whether `point` is in any park, named or not. Bounded: every park once, and the points of those whose box holds
    /// the place.
    public func contains(_ point: GeoPoint) -> Bool {
        for entry in entries {
            let region = regions[entry.region]
            guard let place = region.place(of: point), (entry.west...entry.east).contains(place.east),
                  (entry.south...entry.north).contains(place.north) else { continue }
            if region.parks[entry.park].contains(place) { return true }
        }
        return false
    }

    /// The named park to call the ground at `point` by: a national park before any other, else the smallest; nil outside
    /// every named park, and in one smaller than `minimumArea` (thousands of square metres). A wilderness that fills a
    /// national park never takes its name. Bounded: every park once, and the points of those whose box holds the place.
    public func namedPark(at point: GeoPoint, minimumArea: Int = 0) -> (region: WorldLandRegion, park: WorldLandRegion.Park)? {
        var best: (region: WorldLandRegion, park: WorldLandRegion.Park)?
        for entry in entries {
            let region = regions[entry.region]
            guard let place = region.place(of: point), (entry.west...entry.east).contains(place.east),
                  (entry.south...entry.north).contains(place.north) else { continue }
            let park = region.parks[entry.park]
            guard park.area >= minimumArea, !park.name.local.isEmpty, park.contains(place) else { continue }
            guard let held = best?.park else { best = (region, park); continue }
            let isNational = park.kind == .national
            if isNational == (held.kind == .national) ? park.area < held.area : isNational { best = (region, park) }
        }
        return best
    }

    /// Where the parks lie along each of `latitudes`, which run from north to south, between the longitudes `west` and
    /// `east` (either may run past 180 degrees): what a map asks once a drawing, then reads per hex. Bounded: at most
    /// ``WorldParkRows/maxRows`` rows, and the points of the parks in view.
    public func rows(latitudes: [Double], west: Double, east: Double) -> WorldParkRows {
        let latitudes = Array(latitudes.prefix(WorldParkRows.maxRows))
        var rows = [[WorldParkRows.Span]](repeating: [], count: latitudes.count)
        guard let top = latitudes.first, let bottom = latitudes.last, west <= east else { return WorldParkRows(rows: rows) }
        var norths: [Double] = [], shown = -1
        for entry in entries {
            let region = regions[entry.region], edge = Double(region.west)
            if entry.region != shown {
                shown = entry.region
                norths = latitudes.map { ($0 - Double(region.south)) * WorldLandRegion.Place.perDegree }
            }
            let scale = WorldLandRegion.Place.perDegree
            guard Double(region.south) + Double(entry.south) / scale <= top, Double(region.south) + Double(entry.north) / scale >= bottom,
                  Self.overlaps(edge + Double(entry.west) / scale, edge + Double(entry.east) / scale, west, east) else { continue }
            for crossing in Self.spans(of: region.parks[entry.park], norths: norths) {
                rows[crossing.row].append(WorldParkRows.Span(west: edge + crossing.from / scale, east: edge + crossing.to / scale))
            }
        }
        return WorldParkRows(rows: rows.map(WorldParkRows.merged))
    }

    /// Whether the longitudes `first` to `last` meet `west` to `east`, whatever turn round the world the second pair is on.
    private static func overlaps(_ first: Double, _ last: Double, _ west: Double, _ east: Double) -> Bool {
        [-360.0, 0, 360].contains { first + $0 <= east && last + $0 >= west }
    }

    /// Where `park` lies along each row of `norths` (steps north of its region's south edge, falling), in steps east: the
    /// same even-odd rule as ``WorldLandRegion/Park/contains(_:)``. Bounded: the park's points, and the rows each edge
    /// crosses.
    private static func spans(of park: WorldLandRegion.Park, norths: [Double]) -> [(row: Int, from: Double, to: Double)] {
        var crossings: [(row: Int, east: Double)] = []
        for ring in park.rings {
            guard var from = ring.last else { continue }
            for to in ring {
                defer { from = to }
                let low = Double(min(from.north, to.north)), high = Double(max(from.north, to.north))
                guard low < high else { continue }
                // The rows at `low` or above and below `high`.
                let first = firstRow(below: high, in: norths), last = firstRow(below: low, in: norths)
                guard first < last else { continue }
                let slope = Double(to.east - from.east) / Double(to.north - from.north)
                for row in first..<last {
                    crossings.append((row, Double(from.east) + (norths[row] - Double(from.north)) * slope))
                }
            }
        }
        crossings.sort { ($0.row, $0.east) < ($1.row, $1.east) }
        return stride(from: 0, to: crossings.count - 1, by: 2).map { (crossings[$0].row, crossings[$0].east, crossings[$0 + 1].east) }
    }

    /// The first row of `norths`, which fall, that is below `limit`; the count when none is. Bounded: halves the rows each
    /// time round.
    private static func firstRow(below limit: Double, in norths: [Double]) -> Int {
        var low = 0, high = norths.count
        while low < high {
            let middle = (low + high) / 2
            if norths[middle] < limit { high = middle } else { low = middle + 1 }
        }
        return low
    }
}

/// Where the parks lie along a drawing's rows of hexes (``WorldParkIndex/rows(latitudes:west:east:)``), so asking about
/// one hex is a short search, not a walk round every park.
public nonisolated struct WorldParkRows: Sendable {
    /// The most rows one drawing asks for.
    public static let maxRows = 4_000

    /// A stretch of parkland along a row, in degrees of longitude.
    struct Span: Equatable, Sendable {
        var west: Double
        var east: Double
    }

    /// Each row's stretches, west to east, none touching the next.
    let rows: [[Span]]

    /// Whether any row has a park.
    public var isEmpty: Bool { rows.allSatisfy(\.isEmpty) }

    /// Whether the place at `longitude` on row `row` is in a park. Bounded: halves the row's stretches each time round.
    public func contains(row: Int, longitude: Double) -> Bool {
        guard rows.indices.contains(row), longitude.isFinite, !rows[row].isEmpty else { return false }
        let spans = rows[row], longitude = AtlasGrid.normalised(longitude)
        var low = 0, high = spans.count
        while low < high {
            let middle = (low + high) / 2
            if spans[middle].west <= longitude { low = middle + 1 } else { high = middle }
        }
        return low > 0 && longitude < spans[low - 1].east
    }

    /// `spans` in order, those that meet joined.
    static func merged(_ spans: [Span]) -> [Span] {
        var out: [Span] = []
        for span in spans.sorted(by: { $0.west < $1.west }) {
            guard let last = out.last, span.west <= last.east else { out.append(span); continue }
            out[out.count - 1].east = max(last.east, span.east)
        }
        return out
    }
}
