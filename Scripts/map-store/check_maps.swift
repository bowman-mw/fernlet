// Opens map files with the app's own readers, on the build machine. check-maps.sh compiles it with those sources.
//
//   check regions FILE.pack ...                       reads each region as a phone does, and decodes every land tile
//   check edition EDITION.bin PUBLIC PACKS [EVERY]    opens every EVERYth square's files and compares them with the packs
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
    static func square(named file: String) -> MapStoreSquare? {
        guard let m = file.wholeMatch(of: /([ns])(\d{3})([ew])(\d{3})-(\d{2})\.pack/),
              let south = Int(m.2), let west = Int(m.4), let side = Int(m.5) else { return nil }
        return MapStoreSquare(layer: .world, south: m.1 == "n" ? south : -south, west: m.3 == "e" ? west : -west, side: side)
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

    static func edition(_ list: String, _ files: String, _ packs: String, every: Int) throws {
        let edition = try MapStoreEdition(data: Data(contentsOf: URL(fileURLWithPath: list)))
        let folder = URL(fileURLWithPath: files).appendingPathComponent(edition.folder)
        let there = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let listed = edition.squares.sorted { ($0.key.south, $0.key.west) < ($1.key.south, $1.key.west) }
        let names = Set(listed.flatMap { square, entry in
            (0..<edition.parts(of: entry)).map { edition.fileName(of: square, part: $0) }
        })
        guard Set(there) == names else { fail("the folder's files are not the ones the edition lists") }
        for name in there {
            let size = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.size] as? Int
            guard size == edition.fileBytes else { fail("a file has another size") }
        }
        let made = try FileManager.default.contentsOfDirectory(atPath: packs).filter { $0.hasSuffix(".pack") }
        guard Set(made.compactMap(square(named:))) == Set(edition.squares.keys), made.count == listed.count else {
            fail("the edition does not list exactly the packs")
        }
        var opened = 0
        for (square, entry) in stride(from: 0, to: listed.count, by: every).map({ listed[$0] }) {
            let parts = edition.parts(of: entry)
            var whole = Data()
            for part in 0..<parts {
                let sealed = try Data(contentsOf: folder.appendingPathComponent(edition.fileName(of: square, part: part)))
                whole += try edition.open(sealed, as: square, part: part, of: parts)
            }
            whole = Data(whole.prefix(entry.length))
            guard Data(SHA256.hash(data: whole)).prefix(16) == entry.checksum else { fail("a square's checksum is wrong") }
            if let why = problem(whole, square) { fail("\(square.south) \(square.west): \(why)") }
            opened += 1
        }
        print("edition \(edition.number): \(listed.count) squares, \(there.count) files of \(edition.fileBytes) bytes; \(opened) squares opened, all good")
    }

    static func main() throws {
        let a = Array(CommandLine.arguments.dropFirst())
        if a.first == "regions", a.count > 1 { regions(Array(a.dropFirst())) }
        else if a.first == "edition", a.count >= 4 { try edition(a[1], a[2], a[3], every: a.count > 4 ? max(1, Int(a[4]) ?? 1) : 1) }
        else { fail("usage: check regions FILE... | check edition EDITION.bin PUBLIC PACKS [EVERY]") }
    }
}
