// Opens map files with the app's own readers, on the build machine. check-maps.sh compiles it with those sources.
//
//   check regions FILE.pack ...                       reads each region as a phone does, and decodes every land tile
//   check edition OUT PACKS [EVERY]                   OUT and PACKS as build_edition.py had them: holds the two edition files to
//                                                      each other, opens every EVERYth square's files and compares them with the packs
//   check topo-edition OUT PACKS                      the same for a run with --topo: fetches every square by the files it lies in
//                                                      alone, compares it with its group's pack and decodes all of it
//   check heights WorldHeights.pack [EVERY]            opens the heights overview, decodes every tile (or every EVERYth of
//                                                      the finest level), prints what it read
//   check topo FILE ...                               opens topographic squares (.fwt) and groups of them (.pack), decodes
//                                                      every cell, prints each square's "decoded sha256": the line
//                                                      read_topo_square.py prints for the same square
//
//   check land FILE.pack ...                          opens land files, unpacks everything, prints each one's "decoded sha256":
//                                                      the line build_land_region.py --check prints for the same file
//
//   check high-points WorldAtlas.pack KNOWN.tsv FILE.pack ...
//                                                      what build_high_points.py works from: each state's highest named peak, and
//                                                      the peaks near each known high point
//
// It never prints the edition's key, folder or file names.
import CryptoKit
import Foundation

@main struct CheckMaps {
    static func fail(_ why: String) -> Never {
        FileHandle.standardError.write(Data((why + "\n").utf8))
        exit(1)
    }

    /// The square a pack's file name stands for, such as n080w250-10.pack.
    static func square(named file: String, layer: MapStoreSquare.Layer = .world) -> MapStoreSquare? {
        guard let m = file.wholeMatch(of: /([ns])(\d{3})([ew])(\d{3})-(\d{2})\.pack/),
              let south = Int(m.2), let west = Int(m.4), let side = Int(m.5) else { return nil }
        return MapStoreSquare(layer: layer, south: m.1 == "n" ? south : -south, west: m.3 == "e" ? west : -west, side: side)
    }

    /// What is wrong with `data` as the region of `square`, or nil.
    static func problem(_ data: Data, _ square: MapStoreSquare) -> String? {
        guard let region = WorldMapRegion(data: data, square: square) else { return "the reader refuses it" }
        for tile in 0..<WorldRegionShore.tileCount {
            if region.shore.coastKinds[tile] == 2, region.shore.decode(tile, water: false) == nil { return "coast tile \(tile) does not decode" }
            if region.shore.waterCodes[tile] != 0, region.shore.decode(tile, water: true) == nil { return "water tile \(tile) does not decode" }
        }
        return nil
    }

    static func regions(_ paths: [String]) {
        var bad = 0
        for path in paths {
            let url = URL(fileURLWithPath: path)
            guard let square = square(named: url.lastPathComponent), let data = try? Data(contentsOf: url) else {
                print("\(url.lastPathComponent): cannot be read"); bad += 1; continue
            }
            if let why = problem(data, square) { print("\(url.lastPathComponent): \(why)"); bad += 1 }
        }
        if bad > 0 { fail("\(bad) of \(paths.count) regions are bad") }
        print("\(paths.count) regions good")
    }

    /// What is wrong with `data` as the land file of `square`, or nil. Unpacks every tile.
    static func landProblem(_ data: Data, _ square: MapStoreSquare) -> String? {
        guard let region = WorldLandRegion(data: data, square: square) else { return "the reader refuses it" }
        for tile in 0..<WorldLandRegion.tileCount where region.tileKind(tile) != 0 && region.heightTile(tile) == nil {
            return "height tile \(tile) does not decode"
        }
        return nil
    }

    /// Opens land files as the app does, unpacks everything and prints what came out: the same digest
    /// `build_land_region.py --check` prints.
    static func land(_ paths: [String]) {
        for path in paths {
            let url = URL(fileURLWithPath: path), name = url.lastPathComponent
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { fail("\(name): cannot be read") }
            do {
                let region = try WorldLandRegion(data: data)
                guard let digest = WorldLandRegionDigest.of(region) else { fail("\(name): a tile does not decode") }
                let tiles = (0..<WorldLandRegion.tileCount).filter { region.tileKind($0) != 0 }.count
                print("\(name): \(region.south) N \(region.west) E, \(data.count) bytes: \(tiles) tiles, \(region.peaks.count) peaks, \(region.parks.count) parks")
                print("decoded sha256", digest)
            } catch {
                fail("\(name): refused: \(error)")
            }
        }
    }

    /// Checks one run of build_edition.py: both lists, the host's files, and every EVERYth square opened as a phone opens
    /// it and compared with its pack.
    static func edition(_ out: String, _ packs: String, every: Int) throws {
        let root = URL(fileURLWithPath: out)
        let read = { (name: String) in try MapStoreEdition(data: Data(contentsOf: root.appendingPathComponent(name))) }
        let first = try read("edition-v1.bin"), edition = try read("edition-v2.bin")
        guard first.number == edition.number, first.folder == edition.folder, first.partBytes == edition.partBytes,
              first.squares == edition.squares.filter({ $0.key.layer != .land }),
              first.squares.keys.allSatisfy({ first.fileName(of: $0, part: 0) == edition.fileName(of: $0, part: 0) }) else {
            fail("edition-v1.bin is not edition-v2.bin without the land files")
        }
        let folder = root.appendingPathComponent("public").appendingPathComponent(edition.folder)
        let there = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let order = { (square: MapStoreSquare) in (square.layer.rawValue, square.south, square.west) }
        let listed = edition.squares.sorted { order($0.key) < order($1.key) }
        let names = Set(listed.flatMap { square, entry in
            (0..<edition.parts(of: entry)).map { edition.fileName(of: square, part: $0) }
        })
        guard Set(there) == names else { fail("the folder's files are not the ones the edition lists") }
        for name in there {
            let size = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? Int
            guard size == edition.fileBytes else { fail("a file has another size") }
        }
        var made: [MapStoreSquare: URL] = [:]
        for (layer, code) in [("world", MapStoreSquare.Layer.world), ("land", .land)] {
            let folder = URL(fileURLWithPath: packs).appendingPathComponent(layer)
            guard FileManager.default.fileExists(atPath: folder.path) else { continue }
            for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "pack" {
                guard let square = square(named: file.lastPathComponent, layer: code) else { fail("a pack's name is no square") }
                made[square] = file
            }
        }
        guard Set(made.keys) == Set(edition.squares.keys) else { fail("the edition does not list exactly the packs") }
        var opened = 0
        for (square, entry) in stride(from: 0, to: listed.count, by: every).map({ listed[$0] }) {
            let parts = edition.parts(of: entry)
            let files = try (0..<parts).map { part in
                try edition.open(Data(contentsOf: folder.appendingPathComponent(edition.fileName(of: square, part: part))), as: square, part: part, of: parts)
            }
            let whole = try edition.assemble(files, entry: entry)
            guard let pack = made[square], try Data(contentsOf: pack) == whole else { fail("\(square.south) \(square.west): not the pack's bytes") }
            if let why = square.layer == .land ? landProblem(whole, square) : problem(whole, square) { fail("\(square.south) \(square.west): \(why)") }
            opened += 1
        }
        print("edition \(edition.number): \(listed.count) squares (\(first.squares.count) without the land files), \(there.count) files of "
              + "\(edition.fileBytes) bytes; \(opened) squares opened, all good")
    }

    /// Checks one run of `build_edition.py --topo`: the list, the host's files, and every square opened as a phone opens
    /// it, compared with its group's pack and decoded whole.
    static func topoEdition(_ out: String, _ packs: String) throws {
        let root = URL(fileURLWithPath: out), edition = try MapStoreTopoEdition(data: Data(contentsOf: root.appendingPathComponent("edition-topo-v1.bin")))
        let folder = root.appendingPathComponent("public").appendingPathComponent(edition.files.folder)
        let there = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let names = Set(edition.files.squares.flatMap { group, entry in
            (0..<edition.files.parts(of: entry)).map { edition.files.fileName(of: group, part: $0) }
        })
        guard Set(there) == names else { fail("the folder's files are not the ones the edition lists") }
        let made = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: packs).appendingPathComponent("topo"), includingPropertiesForKeys: nil)
        var groups = 0, squares = 0
        for file in made where file.pathExtension == "pack" {
            guard let named = square(named: file.lastPathComponent, layer: .topo), let listed = edition.files.squares[named] else {
                fail("\(file.lastPathComponent): not in the edition")
            }
            let pack = try Data(contentsOf: file, options: .mappedIfSafe), group = try WorldTopoGroup(data: pack)
            guard listed.length == pack.count, listed.checksum == MapStoreEdition.checksum(of: pack) else { fail("\(file.lastPathComponent): another file") }
            for entry in group.entries {
                guard let place = edition.place(south: entry.south, west: entry.west), place.group == named, place.range == entry.range else {
                    fail("\(entry.south) \(entry.west): the edition has it elsewhere")
                }
                let parts = try zip(place.parts, edition.fileNames(of: place)).map { part, name in
                    let sealed = try Data(contentsOf: folder.appendingPathComponent(name))
                    guard sealed.count == edition.files.fileBytes else { fail("a file has another size") }
                    return try edition.open(sealed, part: part, of: place)
                }
                let whole = try edition.assemble(parts, at: place)
                guard whole == Data(pack[entry.range]) else { fail("\(entry.south) \(entry.west): not the pack's bytes") }
                try printTopo(group.open(entry, from: whole), bytes: whole.count)
                squares += 1
            }
            groups += 1
        }
        guard groups == edition.files.squares.count, squares == edition.squareCount else { fail("the edition lists more than the packs") }
        print("topographic edition \(edition.files.number): \(groups) groups, \(squares) squares, \(there.count) files; all good")
    }

    /// Opens a heights overview as the app does, decodes every tile, and prints the SHA-256 of what came out: the same
    /// bytes `build_heights_overview.py --check` hashes, so the two lines must match.
    static func heights(_ path: String, every: Int) throws {
        let overview = try WorldHeightOverview(data: Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe))
        var digest = SHA256(), stored = 0
        for (level, copy) in overview.levels.enumerated() {
            for number in stride(from: 0, to: copy.tileCount, by: level == 0 ? every : 1) {
                guard let kind = overview.tileKind(number, level: level) else { fail("level \(level) has no tile \(number)") }
                digest.update(data: Data([UInt8(kind)]))
                guard kind != 0 else { continue }
                guard let tile = overview.tile(number, level: level) else { fail("level \(level), tile \(number) does not decode") }
                var bytes = [UInt8]()
                bytes.reserveCapacity(tile.steps.count * 3)
                for step in tile.steps { bytes.append(UInt8(truncatingIfNeeded: step)); bytes.append(UInt8(truncatingIfNeeded: step >> 8)) }
                for cell in 0..<tile.steps.count { bytes.append(tile.isLand(row: cell / tile.columns, column: cell % tile.columns) ? 1 : 0) }
                digest.update(data: Data(bytes))
                stored += 1
            }
        }
        print("\(stored) stored tiles decode; \(overview.levels.count) levels")
        print("decoded sha256", digest.finalize().map { String(format: "%02x", $0) }.joined())
    }

    /// Opens topographic squares, alone or in a group, as the app does, unpacks every cell and prints what came out.
    static func topo(_ paths: [String]) throws {
        for path in paths {
            let data = try Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
            guard data.starts(with: WorldTopoGroup.magic) else {
                try printTopo(WorldTopoSquare(data: data), bytes: data.count)
                continue
            }
            let group = try WorldTopoGroup(data: data)
            for entry in group.entries {
                try printTopo(group.open(entry, from: Data(data[entry.range])), bytes: entry.range.count)
            }
        }
    }

    static func printTopo(_ square: WorldTopoSquare, bytes: Int) {
        guard let digest = WorldTopoSquareDigest.of(square) else { fail("\(square.south) \(square.west): a part does not decode") }
        let count = { tier in square.tiers.filter { $0 == tier }.count }
        print("\(square.south) \(square.west)  cells: \(count(.small)) small, \(count(.full)) full  routes: \(square.routes()?.count ?? 0)  \(bytes) bytes")
        print("decoded sha256", digest)
    }

    /// How near a state's edge a peak may stand before the atlas's thinned outline can put it in the wrong state, in metres.
    static let edgeDoubt = 2_000.0
    /// How near a known high point's place its peak may stand: 3 km, or 15 km under the same name.
    static let nearKnown = (metres: 3_000.0, sameName: 15_000.0)

    /// One named peak with its place.
    struct NamedPeak {
        let peak: WorldLandRegion.Peak
        let point: GeoPoint

        var fields: [String] {
            [String(peak.metres), String(format: "%.5f", point.latitude), String(format: "%.5f", point.longitude), peak.name.local,
             peak.name.english ?? "", peak.name.spanish ?? ""]
        }
    }

    /// Prints, tab separated: "inside" and "touching" with a state's token and its highest peak (the first counts only peaks
    /// ``edgeDoubt`` inside it, the second every peak that near it), and "known" with a line of KNOWN.tsv and a peak near it.
    static func highPoints(_ paths: [String]) throws {
        let atlas = try WorldAtlas(data: Data(contentsOf: URL(fileURLWithPath: paths[0])))
        let known = try String(contentsOfFile: paths[1], encoding: .utf8).split(separator: "\n").compactMap { line -> (token: String, name: String, point: GeoPoint)? in
            let cells = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard cells.count == 5, let latitude = Double(cells[3]), let longitude = Double(cells[4]) else { return nil }
            return (cells[0], cells[1], GeoPoint(latitude, longitude))
        }
        var inside: [String: NamedPeak] = [:], touching: [String: NamedPeak] = [:]
        for path in paths.dropFirst(2) {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)), let region = try? WorldLandRegion(data: data) else { fail("\(path) cannot be read") }
            let square = known.filter { region.south - 1...region.south + 6 ~= Int($0.point.latitude) && region.west - 2...region.west + 7 ~= Int($0.point.longitude) }
            for peak in region.peaks {
                let one = NamedPeak(peak: peak, point: region.point(of: peak.place))
                var states = Set<String>()
                for turn in 0..<9 {
                    let angle = Double(turn) * .pi / 4, away = turn == 8 ? 0 : edgeDoubt
                    if let token = atlas.admin1Group(at: one.point.offset(east: cos(angle) * away, north: sin(angle) * away))?.token { states.insert(token) }
                }
                if states.count == 1, let only = states.first, peak.metres > inside[only]?.peak.metres ?? .min { inside[only] = one }
                for state in states where peak.metres > touching[state]?.peak.metres ?? .min { touching[state] = one }
                for entry in square {
                    let isNamed = [peak.name.local, peak.name.english].contains { $0?.lowercased() == entry.name.lowercased() }
                    guard one.point.distance(to: entry.point) <= (isNamed ? nearKnown.sameName : nearKnown.metres) else { continue }
                    print((["known", entry.token] + one.fields).joined(separator: "\t"))
                }
            }
        }
        for (label, found) in [("inside", inside), ("touching", touching)] {
            for (token, one) in found { print(([label, token] + one.fields).joined(separator: "\t")) }
        }
    }

    static func main() throws {
        let a = Array(CommandLine.arguments.dropFirst())
        if a.first == "regions", a.count > 1 { regions(Array(a.dropFirst())) }
        else if a.first == "edition", a.count >= 3 { try edition(a[1], a[2], every: a.count > 3 ? max(1, Int(a[3]) ?? 1) : 1) }
        else if a.first == "topo-edition", a.count >= 3 { try topoEdition(a[1], a[2]) }
        else if a.first == "heights", a.count >= 2 { try heights(a[1], every: a.count > 2 ? max(1, Int(a[2]) ?? 1) : 1) }
        else if a.first == "topo", a.count >= 2 { try topo(Array(a.dropFirst())) }
        else if a.first == "land", a.count >= 2 { land(Array(a.dropFirst())) }
        else if a.first == "high-points", a.count >= 4 { try highPoints(Array(a.dropFirst())) }
        else { fail("usage: check regions FILE... | check edition OUT PACKS [EVERY] | check topo-edition OUT PACKS | check heights WorldHeights.pack [EVERY] | check topo FILE... | check land FILE... | check high-points ATLAS KNOWN FILE...") }
    }
}
