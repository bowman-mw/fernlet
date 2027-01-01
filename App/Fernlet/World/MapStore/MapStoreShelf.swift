import FernletFoundation
import Foundation
import Synchronization
import WorldMapStore

/// The downloaded map files on this iPhone, World regions, land files and the watch's topographic squares alike: one file
/// each, in a folder beside the map's vault.
///
/// Which regions are here says roughly where the person lives and goes, so a file's name is a random identifier and the
/// square it covers is written inside; files are protected until the first unlock and kept out of backups. Deleted by
/// the Settings switch's "Delete maps", Delete map history and Delete everything (``remove()``). Every region can be
/// downloaded again, so a file that is not one is simply removed.
///
/// One file is no region: the places the person added for the watch's trail maps (``placesName``, `OfflinePlaceBook`). It
/// is in the same folder, so it is protected, kept out of backups and deleted as the regions are: ``remove()`` takes the
/// list with the maps. No list of the regions (``regions(of:)``, ``isEmpty``, ``isFull(_:)``, ``sizes()``) counts it.
///
/// Safe from any actor: one lock orders the reads, writes and deletes, and a write carries the ``visit`` it was meant
/// for, so a download finishing after ``remove()`` or ``refuseLateWrites()`` leaves nothing behind.
nonisolated final class MapStoreShelf: Sendable {
    /// What the folder's name adds to the vault's (a frozen token): `WorldMap.regions` in Application Support.
    static let folderSuffix = ".regions"
    /// The first bytes of a kept region.
    static let magic: [UInt8] = Array("FMK1".utf8)
    /// The most regions kept of one layer: 5 x 5 degrees each, more than any person's travels (a topographic square is 1 x 1).
    /// A limit a layer, so land files and topographic squares never take a World region's place.
    static let maxRegions = 400
    /// The most files read: every layer full.
    static let maxFiles = maxRegions * MapStoreSquare.Layer.allCases.count
    /// The name of the file that holds the added places (a frozen token). Never a region's name: those are UUIDs.
    static let placesName = "places"
    /// The bytes of a kept file before the region's data: the mark, the layer, the side and the corner.
    static let headBytes = 10

    /// A kept region: its square and its data, as the edition's checksum covers it.
    struct Region: Sendable, Equatable {
        let square: MapStoreSquare
        let data: Data
    }

    /// The folder.
    let folder: URL
    /// Goes up whenever writes under way must be refused.
    private let visits = Mutex(0)

    /// A shelf in `folder`.
    init(folder: URL) {
        self.folder = folder
    }

    /// The shelf beside `vault`'s folder: the app's in Application Support, a test store's in its own temporary place.
    @MainActor static func beside(_ vault: WorldMapVault) -> MapStoreShelf {
        let name = vault.directory.lastPathComponent + folderSuffix
        return MapStoreShelf(folder: vault.directory.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true))
    }

    /// The mark a write started now carries.
    var visit: Int { visits.withLock { $0 } }

    /// Refuses the writes under way.
    func refuseLateWrites() {
        visits.withLock { $0 += 1 }
    }

    /// Whether any region is kept.
    var isEmpty: Bool { visits.withLock { _ in files().isEmpty } }

    /// Every region of `layers` that reads. A file that can't be read now is left alone; one that is no region is removed.
    /// Leave ``MapStoreSquare/Layer/topo`` out where those aren't wanted: they are megabytes each.
    func regions(of layers: Set<MapStoreSquare.Layer> = Set(MapStoreSquare.Layer.allCases)) -> [Region] {
        visits.withLock { _ in
            // Bounded: maxFiles.
            files().prefix(Self.maxFiles).compactMap { url in
                if let square = Self.square(at: url), !layers.contains(square.layer) { return nil }
                let bytes: Data
                do {
                    bytes = try Data(contentsOf: url)
                } catch {
                    return nil
                }
                guard let region = Self.region(bytes) else {
                    discard(url)
                    return nil
                }
                return region
            }
        }
    }

    /// The one region kept for `square`, or nil. Read outside the lock, so a large file keeps no one waiting.
    func region(for square: MapStoreSquare) -> Region? {
        places(of: [square])[square].flatMap(Self.region(at:))
    }

    /// The edition's checksums of what is kept for `squares`, read one file at a time and outside the lock.
    func checksums(of squares: Set<MapStoreSquare>) -> [MapStoreSquare: Data] {
        places(of: squares).compactMapValues { url in Self.region(at: url).map { MapStoreEdition.checksum(of: $0.data) } }
    }

    /// Whether `layer` holds all it may, so a new square of it would be refused.
    func isFull(_ layer: MapStoreSquare.Layer) -> Bool {
        visits.withLock { _ in files().filter { Self.square(at: $0)?.layer == layer }.count >= Self.maxRegions }
    }

    /// The bytes of every kept region's data by its square: the file's length less its ``headBytes``, so a topographic
    /// square counts what the edition says it is. Read from each file's attributes and head, never the whole file.
    func sizes() -> [MapStoreSquare: Int] {
        visits.withLock { _ in
            var sizes: [MapStoreSquare: Int] = [:]
            // Bounded: maxFiles.
            for url in files().prefix(Self.maxFiles) {
                guard let square = Self.square(at: url), let length = Self.length(at: url) else { continue }
                sizes[square] = max(length - Self.headBytes, 0)
            }
            return sizes
        }
    }

    /// The length of the file at `url` in bytes, or nil when it is gone or can't be read now.
    private static func length(at url: URL) -> Int? {
        do {
            return try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        } catch {
            return nil
        }
    }

    /// Where the files of `squares` are now. Bounded: ``maxFiles``.
    private func places(of squares: Set<MapStoreSquare>) -> [MapStoreSquare: URL] {
        visits.withLock { _ in
            var places: [MapStoreSquare: URL] = [:]
            for url in files().prefix(Self.maxFiles) {
                guard let square = Self.square(at: url), squares.contains(square) else { continue }
                places[square] = url
            }
            return places
        }
    }

    /// The region in the file at `url`, or nil when it is gone, can't be read now, or is none.
    private static func region(at url: URL) -> Region? {
        do {
            return region(try Data(contentsOf: url, options: .mappedIfSafe))
        } catch {
            return nil
        }
    }

    /// Keeps `region`, in place of the one kept for its square; whether it was written. Refused when `visit` is past, or
    /// with ``maxRegions`` others of its layer here.
    @discardableResult
    func keep(_ region: Region, visit: Int) -> Bool {
        visits.withLock { now in
            guard now == visit else { return false }
            let kept = files().map { (url: $0, square: Self.square(at: $0)) }
            let old = kept.filter { $0.square == region.square }.map(\.url)
            // One that can't be read now counts for every layer.
            let sameLayer = kept.filter { $0.square == nil || $0.square?.layer == region.square.layer }
            guard sameLayer.count - old.count < Self.maxRegions else { return false }
            do {
                try makeFolder()
                let new = folder.appendingPathComponent(UUID().uuidString, isDirectory: false)
                try Self.bytes(of: region).write(to: new, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                old.forEach(discard)
                return true
            } catch {
                FernletAuditLog.log("worldMap.mapStore.keepFailed")
                return false
            }
        }
    }

    /// Makes the folder if it is not there, and keeps it out of backups.
    private func makeFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var flagged = folder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try flagged.setResourceValues(values)
    }

    /// Deletes the files kept for `squares` and no other, as after an added place was deleted; whether all of them are
    /// gone. Writes under way are not refused: the keeper that asked for these squares forgets them itself.
    @discardableResult
    func remove(_ squares: Set<MapStoreSquare>) -> Bool {
        visits.withLock { _ in
            var isGone = true
            // Bounded: maxFiles.
            for url in files().prefix(Self.maxFiles) {
                guard let square = Self.square(at: url), squares.contains(square) else { continue }
                do {
                    try FileManager.default.removeItem(at: url)
                } catch {
                    FernletAuditLog.log("worldMap.mapStore.removeSquareFailed")
                    isGone = false
                }
            }
            return isGone
        }
    }

    // MARK: The added places

    /// Where the added places are kept.
    private var placesFile: URL { folder.appendingPathComponent(Self.placesName, isDirectory: false) }

    /// The added places as they were last kept (`OfflinePlaceBook` reads them), or nil when none were or the file can't
    /// be read now.
    func placesData() -> Data? {
        visits.withLock { _ in
            let file = placesFile
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            do {
                return try Data(contentsOf: file)
            } catch {
                FernletAuditLog.log("worldMap.mapStore.placesReadFailed")
                return nil
            }
        }
    }

    /// Keeps the added places in place of the ones kept before; whether they were written. Refused when `visit` is past.
    /// In the regions' folder, protected and out of backups as they are, and deleted with them by ``remove()``.
    @discardableResult
    func keepPlaces(_ data: Data, visit: Int) -> Bool {
        visits.withLock { now in
            guard now == visit else { return false }
            do {
                try makeFolder()
                try data.write(to: placesFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                return true
            } catch {
                FernletAuditLog.log("worldMap.mapStore.keepPlacesFailed")
                return false
            }
        }
    }

    /// Deletes every region and the added places, and refuses the writes under way; whether they are gone.
    @discardableResult
    func remove() -> Bool {
        visits.withLock { now in
            now += 1
            guard FileManager.default.fileExists(atPath: folder.path) else { return true }
            do {
                try FileManager.default.removeItem(at: folder)
                return true
            } catch {
                FernletAuditLog.log("worldMap.mapStore.removeFailed")
                return false
            }
        }
    }

    // MARK: Files

    /// Every file that may be a region: all in the folder but the added places' (``placesName``).
    private func files() -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        do {
            return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent != Self.placesName }
        } catch {
            FernletAuditLog.log("worldMap.mapStore.listFailed")
            return []
        }
    }

    private func discard(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            FernletAuditLog.log("worldMap.mapStore.discardFailed")
        }
    }

    /// `region` as a file: the mark, the square in six bytes, the data.
    static func bytes(of region: Region) -> Data {
        let square = region.square
        var bytes = Data(magic) + [square.layer.rawValue, UInt8(clamping: square.side)]
        for value in [square.south, square.west] {
            let low = UInt16(bitPattern: Int16(clamping: value))
            bytes += [UInt8(low & 0xFF), UInt8(low >> 8)]
        }
        return bytes + region.data
    }

    /// The region in a file's `bytes`, or nil when they are not one.
    static func region(_ bytes: Data) -> Region? {
        guard let square = square(inHead: bytes.prefix(headBytes)) else { return nil }
        return Region(square: square, data: Data(bytes.dropFirst(headBytes)))
    }

    private static func square(inHead bytes: Data) -> MapStoreSquare? {
        let head = [UInt8](bytes)
        guard head.count == 10, Array(head[0..<4]) == magic, let layer = MapStoreSquare.Layer(rawValue: head[4]) else { return nil }
        let number = { (at: Int) in Int(Int16(bitPattern: UInt16(head[at]) | UInt16(head[at + 1]) << 8)) }
        return MapStoreSquare(layer: layer, south: number(6), west: number(8), side: Int(head[5]))
    }

    private static func square(at url: URL) -> MapStoreSquare? {
        do {
            return square(inHead: try Data(contentsOf: url, options: .mappedIfSafe).prefix(10))
        } catch {
            return nil
        }
    }
}
