//
//  WatchTopoCut.swift
//  Fernlet
//
//  The ground round a workout for the Apple Watch's offline topographic map (watch plan step 10c, build step 7,
//  2026-12-30): heights, trails with their names, hiking routes, park edges, water, woods and peaks, cut on the iPhone from
//  the squares it downloaded and drawn on the watch (step 8). `WatchTopoCut+Bytes.swift` writes and reads its bytes.
//
//  Compiled into the iPhone app, which cuts it, and the watch app, which draws from it. Pure values: no clock, no store.
//

import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// The ground a cut covers: whole blocks of a hundredth of a degree, about 1.1 km from north to south.
nonisolated struct WatchTopoBox: Hashable, Sendable {
    /// The south-west corner, in hundredths of a degree; ``west`` is -18,000 to 17,999.
    let south: Int
    let west: Int
    /// Blocks from south to north, and from west to east. The east edge may lie past 180 degrees.
    let rows: Int
    let columns: Int

    /// Places are counted in steps of 0.00001 degree, the squares' own.
    static let stepsPerBlock = 1_000
    static let stepsPerDegree = 100_000.0
    /// Blocks along one side of a cell of 0.1 degree.
    static let blocksPerCell = 10
    /// The most blocks a side: 22 km from north to south, and a degree from west to east.
    static let maxRows = 20
    static let maxColumns = 100

    /// Nil for a box off the globe or larger than a cut may be.
    init?(south: Int, west: Int, rows: Int, columns: Int) {
        guard (1...Self.maxRows).contains(rows), (1...Self.maxColumns).contains(columns), (-18_000..<18_000).contains(west),
              south >= -9_000, south <= 9_000 - rows else { return nil }
        (self.south, self.west, self.rows, self.columns) = (south, west, rows, columns)
    }

    /// Steps from the west edge to the east one, and from the south edge to the north one.
    var width: Int { columns * Self.stepsPerBlock }
    var height: Int { rows * Self.stepsPerBlock }

    /// The cells of 0.1 degree the box touches, by the south-west corner of each in tenths of a degree: row by row from the
    /// north-west. Bounded: ``maxRows`` and ``maxColumns``.
    var cells: [(south: Int, west: Int)] {
        let tenth = { (value: Int) in Int((Double(value) / Double(Self.blocksPerCell)).rounded(.down)) }
        let across = tenth(west)...tenth(west + columns - 1)
        return (tenth(south)...tenth(south + rows - 1)).reversed().flatMap { row in across.map { (row, $0) } }
    }

    /// Where the south-west corner of a cell lies, in steps from the box's own: negative for a cell that starts outside.
    func origin(ofCell cell: (south: Int, west: Int)) -> (east: Int, north: Int) {
        ((cell.west * Self.blocksPerCell - west) * Self.stepsPerBlock, (cell.south * Self.blocksPerCell - south) * Self.stepsPerBlock)
    }

    /// The part of a cell inside the box.
    func frame(ofCell cell: (south: Int, west: Int)) -> WatchTopoFrame {
        let origin = origin(ofCell: cell), side = Self.blocksPerCell * Self.stepsPerBlock
        return WatchTopoFrame(west: max(origin.east, 0), south: max(origin.north, 0),
                              east: min(origin.east + side, width), north: min(origin.north + side, height))
    }
}

/// A rectangle in a cut, in steps of 0.00001 degree from the cut's south-west corner.
nonisolated struct WatchTopoFrame: Hashable, Sendable {
    let west: Int
    let south: Int
    let east: Int
    let north: Int
}

/// A place in a cut, in steps of 0.00001 degree (about 1.1 m) east and north of its south-west corner.
nonisolated struct WatchTopoPoint: Hashable, Sendable {
    let east: Int
    let north: Int
}

/// What a feature is. The raw values are the squares' own (`Scripts/map-store/FWT1-Format.md`, `WorldTopoMapLines.Kind`).
nonisolated enum WatchTopoKind: UInt8, Sendable, CaseIterable {
    /// A path, a bridleway, steps or a via ferrata.
    case trail = 1
    /// A farm or forest road.
    case track = 2
    /// A footway or cycleway.
    case footway = 3
    /// A motorway, trunk, primary or secondary road.
    case mainRoad = 4
    /// A tertiary or unclassified road.
    case minorRoad = 5
    /// A residential, service or pedestrian street, a sidewalk or a crossing.
    case townStreet = 6
    /// A stream.
    case stream = 7
    /// A river or canal.
    case river = 8
    /// The edge of a national park.
    case nationalParkEdge = 9
    /// The edge of another protected area or nature reserve. Land that is only a landowner's is not in the squares.
    case parkEdge = 10
    /// Woods.
    case woods = 11
    /// A lake, a reservoir or a wide river.
    case water = 12
    /// A peak.
    case peak = 13
}

/// One cell of 0.1 degree, as far as it lies in a cut.
///
/// Its heights are the square's own, in whole metres above sea level, row by row from the north-west: every arc-second (30 m)
/// in ``Ground/full``, every third (90 m) in ``Ground/small``. Where one lies: ``place(row:column:)``. The south and east
/// edges are not in a patch; they are the first row and column of the patches beyond, so a contour that crosses from one
/// patch to the next needs both.
nonisolated struct WatchTopoPatch: Hashable, Sendable {
    /// What is known of a patch's ground. The raw values are the format's.
    enum Ground: UInt8, Sendable, CaseIterable {
        /// There is no topographic map here: no square, or a part of one without trails. Draw the edge of the map.
        case noMap = 0
        /// Heights every 90 m, and no town streets but those a hiking route follows.
        case small = 1
        /// Heights every 30 m.
        case full = 2
        /// There is a map, and the iPhone hadn't downloaded it yet. Draw the edge of the map; a cut with it may follow.
        case notHere = 3

        /// Heights in one block of a hundredth of a degree, along one side; none where there is no map.
        var heightsPerBlock: Int {
            switch self {
            case .noMap, .notHere: 0
            case .small: 12
            case .full: 36
            }
        }

        /// Whether there is ground to draw.
        var hasMap: Bool { heightsPerBlock > 0 }
    }

    let ground: Ground
    /// Where the patch lies.
    let frame: WatchTopoFrame
    /// Heights from north to south, and from west to east.
    let rows: Int
    let columns: Int
    /// Every height, row by row from the north-west: ``rows`` times ``columns`` of them.
    let metres: [Int16]

    /// The lowest and highest height the squares allow.
    static let range = -1_000...9_000

    /// A patch of `ground` over `frame`, whose heights are `metres`; nil when they aren't as many as it takes.
    init?(ground: Ground, frame: WatchTopoFrame, metres: [Int16]) {
        self.ground = ground
        self.frame = frame
        (rows, columns) = Self.size(of: ground, over: frame)
        guard metres.count == rows * columns else { return nil }
        self.metres = metres
    }

    /// How many heights a patch of `ground` over `frame` has each way.
    static func size(of ground: Ground, over frame: WatchTopoFrame) -> (rows: Int, columns: Int) {
        let perBlock = ground.heightsPerBlock
        return ((frame.north - frame.south) / WatchTopoBox.stepsPerBlock * perBlock,
                (frame.east - frame.west) / WatchTopoBox.stepsPerBlock * perBlock)
    }

    /// The height at `row`, `column`, or nil outside the patch.
    func metres(row: Int, column: Int) -> Int? {
        guard (0..<rows).contains(row), (0..<columns).contains(column) else { return nil }
        return Int(metres[row * columns + column])
    }

    /// Where the height at `row`, `column` was measured, in steps from the cut's south-west corner. A 90 m height is the mean
    /// of nine 30 m ones, so it sits at the middle of the nine, one arc-second in.
    func place(row: Int, column: Int) -> (east: Double, north: Double) {
        guard ground.hasMap else { return (Double(frame.west), Double(frame.north)) }
        let pitch = Double(WatchTopoBox.stepsPerBlock) / Double(ground.heightsPerBlock), inset = ground == .small ? 1.0 / 3 : 0
        return (Double(frame.west) + (Double(column) + inset) * pitch, Double(frame.north) - (Double(row) + inset) * pitch)
    }
}

/// A hiking route some way in a cut carries. It has no line of its own.
nonisolated struct WatchTopoRoute: Hashable, Sendable {
    /// How far a route's network reaches, least first. The raw values are the squares' own.
    enum Network: UInt8, Sendable, CaseIterable {
        case unknown = 0, local, regional, national, international
    }

    /// Its name; empty when it has none.
    let name: String
    /// Its short sign, such as "GR 11"; empty when it has none.
    let sign: String
    let network: Network
}

/// A trail, a road or a street.
nonisolated struct WatchTopoWay: Hashable, Sendable {
    let kind: WatchTopoKind
    let name: String?
    /// The hiking routes that follow it: places in ``WatchTopoCut/routes``, rising.
    let routes: [Int]
    /// Two points or more.
    let points: [WatchTopoPoint]
}

/// A stream, a river or the edge of a park, with the park's name.
nonisolated struct WatchTopoLine: Hashable, Sendable {
    let kind: WatchTopoKind
    let name: String?
    /// Two points or more.
    let points: [WatchTopoPoint]
}

/// Woods or water, for filling: cut at a patch's edge it runs along that edge, so don't draw round it.
nonisolated struct WatchTopoArea: Hashable, Sendable {
    let kind: WatchTopoKind
    let name: String?
    /// The outline, then any holes: three points or more each, the last joining the first. Fill by the even-odd rule.
    let rings: [[WatchTopoPoint]]
}

/// A peak.
nonisolated struct WatchTopoPeak: Hashable, Sendable {
    let name: String?
    /// Its height in metres as OpenStreetMap gives it, or nil when it doesn't.
    let metres: Int?
    let place: WatchTopoPoint
}

/// Where a cut's heights come from, for the credit. The raw values are the squares' own.
nonisolated enum WatchTopoHeightSource: UInt8, Sendable, CaseIterable {
    case copernicus30 = 1
    case usgs3DEP = 2
    case copernicus90 = 3
}

/// What was left out of a cut that would have been too large (``WatchTopoCut/maxBytes``), least missed first. Each step leaves
/// out what those before it did too. Heights, trails, tracks, hiking routes, main roads, parks, water and peaks always go.
nonisolated enum WatchTopoOmission: UInt8, Sendable, CaseIterable {
    /// Everything went.
    case nothing = 0
    /// Town streets no hiking route follows.
    case townStreets = 1
    /// Also footways, cycleways and minor roads no hiking route follows.
    case smallRoads = 2
    /// Also woods. After this the cut gets smaller instead (``WatchTopoCut/reach``).
    case woods = 3

    /// Whether a feature of `kind` goes; `isRoute` when a hiking route follows it.
    func keeps(_ kind: WatchTopoKind, isRoute: Bool) -> Bool {
        switch kind {
        case .townStreet: isRoute || rawValue < Self.townStreets.rawValue
        case .footway, .minorRoad: isRoute || rawValue < Self.smallRoads.rawValue
        case .woods: rawValue < Self.woods.rawValue
        default: true
        }
    }
}

/// What a cut holds, before it is bytes and after they were read.
nonisolated struct WatchTopoContents: Hashable, Sendable {
    let box: WatchTopoBox
    /// The place it was cut round, in steps from the south-west corner.
    let middle: WatchTopoPoint
    /// How far it reaches from there to each side, in metres, less at most one block.
    let reach: Int
    let omission: WatchTopoOmission
    let sources: Set<WatchTopoHeightSource>
    /// The south-west corners, in whole degrees, of the squares the iPhone was still to download.
    let lacks: [WatchTopoCorner]
    /// The ground, one patch for each of ``WatchTopoBox/cells``, in that order.
    let patches: [WatchTopoPatch]
    let routes: [WatchTopoRoute]
    /// Trails, roads and streets.
    let ways: [WatchTopoWay]
    /// Streams, rivers and the edges of parks.
    let lines: [WatchTopoLine]
    /// Woods and water.
    let areas: [WatchTopoArea]
    let peaks: [WatchTopoPeak]
}

/// The south-west corner of a square degree.
nonisolated struct WatchTopoCorner: Codable, Hashable, Sendable {
    /// -90 to 89, and -180 to 179.
    let south: Int
    let west: Int
}

/// The body of a ``WatchLink/Kind/topo`` message.
nonisolated struct WatchTopoBody: Codable, Hashable, Sendable {
    /// A ``WatchTopoCut``'s bytes. Not opened yet: they may be damaged.
    let cut: Data
    /// Which map the iPhone had (``WatchContext/mapID``), so a cut goes with the map history as the forest does.
    var mapID: UUID?
}

/// A cut opened for drawing, made only from bytes that passed every check (`init?(data:)`).
///
/// **What it hands over.** ``contents`` holds the ground in ``WatchTopoContents/patches`` and the map's features in four
/// lists, each in rising order of kind. All places are steps from the cut's south-west corner; ``geo(_:)`` gives one as a
/// latitude and longitude for `WatchMapCamera`. Lines and areas come in pieces, cut at every patch's edge and at the cut's
/// own, both pieces holding the crossing, so they draw as one; a trail's name comes with each of its pieces, so a label needs
/// one of them. Names stand only where ``ground(at:)`` has a map.
///
/// Two cuts are equal when their bytes are.
nonisolated struct WatchTopoCut: Sendable {
    /// The bytes, as sent and as kept.
    let data: Data
    let contents: WatchTopoContents

    /// The most bytes one may take. In a message it grows by a third at most, which stays under 1 MB
    /// (``WatchLink/maxFileBytes``).
    static let maxBytes = 720_000

    /// Which cut this is: its head, which holds the checksum of all the rest. Quicker to compare than the whole.
    var mark: Data { Data(data.prefix(Self.headBytes)) }

    /// The middle of the cut.
    var middle: GeoPoint { geo(contents.middle) }

    /// Whether it still does at `point`: within half its reach of its middle, so the widest map (2 km) always fits, with
    /// kilometres left for a watch that has lost its iPhone.
    func does(at point: GeoPoint) -> Bool { middle.distance(to: point) <= Double(contents.reach) / 2 }

    /// `place` on the globe.
    func geo(_ place: WatchTopoPoint) -> GeoPoint {
        let box = contents.box
        let longitude = Double(box.west) / 100 + Double(place.east) / WatchTopoBox.stepsPerDegree
        return GeoPoint(Double(box.south) / 100 + Double(place.north) / WatchTopoBox.stepsPerDegree,
                        longitude >= 180 ? longitude - 360 : longitude)
    }

    /// The patch under `point`; nil outside the cut, where the map ends too. Bounded: the patches.
    func patch(at point: GeoPoint) -> WatchTopoPatch? {
        let box = contents.box, west = Double(box.west) / 100
        let turned = point.longitude < west ? point.longitude + 360 : point.longitude
        let east = (turned - west) * WatchTopoBox.stepsPerDegree
        let north = (point.latitude - Double(box.south) / 100) * WatchTopoBox.stepsPerDegree
        return contents.patches.first {
            east >= Double($0.frame.west) && east < Double($0.frame.east) && north > Double($0.frame.south) && north <= Double($0.frame.north)
        }
    }

    /// What is known of the ground under `point`. Outside the cut there is no map.
    func ground(at point: GeoPoint) -> WatchTopoPatch.Ground { patch(at: point)?.ground ?? .noMap }
}

nonisolated extension WatchTopoCut: Hashable {
    static func == (one: WatchTopoCut, other: WatchTopoCut) -> Bool { one.data == other.data }
    func hash(into hasher: inout Hasher) { hasher.combine(data) }
}
