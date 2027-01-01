import BackgroundAssets
import FernletFoundation
import Foundation
import System
import WorldMapStore

/// Where the full shore pack comes from (N115, owner 2026-12-27): the 30 MB land and water file that used to ship in
/// the app. The app uses ``AppleHostedShorePack``, `WorldShorePackTests` a double, since a real pack needs App Store
/// Connect behind it.
nonisolated protocol FullShoreSource: Sendable {
    /// The full pack's file when it is on this iPhone, else nil. Asked again each time and never stored: the system
    /// may move the file. Never call it on the main thread.
    func localFile() -> URL?
    /// Has Apple bring the pack here, and returns once it is (at once when it already is). Throws when it can't:
    /// offline, no such pack, no space.
    func requestNewest() async throws
}

/// The full shore pack as an Apple-hosted Background Assets pack (`ShorePack/README.md`).
///
/// One file, the same for everyone, so asking for it says nothing about the person or a place. It comes from Apple
/// and from no other host. The pack is on demand: ``WorldShorePackRequest`` asks while Fernlet is open. The only file
/// that talks to `AssetPackManager` for this pack (`BrandedFoodPackTests` pins the files that may).
nonisolated struct AppleHostedShorePack: FullShoreSource {
    /// The pack's id in App Store Connect and in `ShorePack/Manifest.json`. Permanent once the pack exists there:
    /// never used for anything else, never archived.
    static let packID = "world-shore"
    /// The pack's folder. Its own: iOS shows an app all its packs as one tree.
    static let folderPath = "Shore"
    /// The file. Never renamed: apps already out ask for it.
    static let fileName = "WorldShore.pack"

    func localFile() -> URL? {
        let folder: URL
        do {
            folder = try AssetPackManager.shared.url(for: FilePath(Self.folderPath))
        } catch {
            return nil
        }
        // Apple returns a URL whether or not a pack holds the folder, so the file itself is the answer.
        let file = folder.appending(path: Self.fileName, directoryHint: .notDirectory)
        return FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) ? file : nil
    }

    func requestNewest() async throws {
        try await AppleHostedMapEdition.requestNewest(packID: Self.packID)
    }
}

/// A full shore pack at a fixed place on disk: the simulator's stand-in for the Apple pack, which only App Store
/// Connect can deliver (`UITestSupport.fullShorePath`), and the tests' double.
nonisolated struct FullShoreFile: FullShoreSource {
    /// The file.
    let url: URL

    func localFile() -> URL? {
        FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    func requestNewest() async throws {
        guard localFile() != nil else { throw CocoaError(.fileNoSuchFile) }
    }
}

/// Opens the full shore pack a ``FullShoreSource`` has on this iPhone.
nonisolated enum WorldShorePackFile {
    /// The full pack `source` holds, opened, or nil when it has none or the file is not the full pack.
    ///
    /// The file is mapped, so opening reads its table and overview and no tile. It must have the full pack's exact
    /// length and detail and pass the reader's checks. No checksum is taken: that would read all 30 MB at every
    /// launch, Apple's delivery already checks the pack, and a damaged tile never traps (`WorldShoreMask`). Call it
    /// off the main thread.
    static func open(_ source: any FullShoreSource) -> WorldShoreMask? {
        guard let url = source.localFile() else { return nil }
        do {
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            guard data.count == WorldShoreMask.expectedByteCount else {
                FernletAuditLog.log("worldMap.shore.fullRefused", context: ["reason": "length"])
                return nil
            }
            let mask = try WorldShoreMask(data: data)
            guard mask.isFull else {
                FernletAuditLog.log("worldMap.shore.fullRefused", context: ["reason": "detail"])
                return nil
            }
            return mask
        } catch {
            FernletAuditLog.log("worldMap.shore.fullRefused", context: ["reason": "unreadable"])
            return nil
        }
    }

    /// The opener `WorldAtlasKeeper` runs with the atlas's, off the main actor, so a pack already here is drawn from
    /// Home's first frame.
    static func opener(for source: any FullShoreSource) -> @Sendable () -> WorldShoreMask? {
        { open(source) }
    }

    /// The app's source: Apple's pack, or under a UI test the file it names, or none under any other test harness
    /// (a test never asks Apple for anything).
    @MainActor
    static func appSource() -> (any FullShoreSource)? {
        if let path = UITestSupport.fullShorePath { return FullShoreFile(url: URL(fileURLWithPath: path)) }
        return UITestSupport.isTestHarnessActive ? nil : AppleHostedShorePack()
    }
}

/// Asks for the full shore pack while Fernlet is open, and swaps it in when it arrives, with no restart.
///
/// Who is asked for: people on standard maps, and people who have not answered yet, who count as standard
/// (`MapsChoice`). People who chose "Download maps" are never asked for: their regions carry coast and water. A pack
/// already on the iPhone is used whatever the choice. A decoy asks and draws like any session: the pack is public
/// data, the same file for everyone, as the map in the app always was.
///
/// iOS can drop or delay the download (offline, Low Power Mode), so every return to the app asks again until the pack
/// is open. Until then the maps draw the basic pack. A failure leaves one audit line and nothing on screen.
@MainActor
final class WorldShorePackRequest {
    private let source: (any FullShoreSource)?
    private let choice: @MainActor () -> MapsChoice
    private let hasFull: @MainActor () -> Bool
    private let adopt: @MainActor (WorldShoreMask) -> Void
    /// True while a request runs.
    private var isAsking = false

    /// A request over `source` (nil: never asks). `choice` is the person's maps choice now, `hasFull` whether the full
    /// pack is already open, and `adopt` takes it once it is.
    init(source: (any FullShoreSource)?, choice: @escaping @MainActor () -> MapsChoice,
         hasFull: @escaping @MainActor () -> Bool, adopt: @escaping @MainActor (WorldShoreMask) -> Void) {
        self.source = source
        self.choice = choice
        self.hasFull = hasFull
        self.adopt = adopt
    }

    /// Call when the app comes to the front, and when the person picks standard maps. Returns at once when the full
    /// pack is open, a request is running, or the person chose downloads and has no pack here.
    func askIfNeeded() async {
        guard let source, !hasFull(), !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        // The system may have finished a download since the launch looked.
        if await open(source) { return }
        guard choice() != .download else { return }
        do {
            try await source.requestNewest()
        } catch {
            FernletAuditLog.log("worldMap.shore.request.failed", context: ["error": error.localizedDescription])
            return
        }
        if await open(source) {
            FernletAuditLog.log("worldMap.shore.request.ready")
        } else {
            FernletAuditLog.log("worldMap.shore.request.noFile")
        }
    }

    /// Opens what `source` holds off the main actor and hands it over; whether there was a pack.
    private func open(_ source: any FullShoreSource) async -> Bool {
        let mask = await Task.detached(priority: .utility) { WorldShorePackFile.open(source) }.value
        guard let mask else { return false }
        if !hasFull() { adopt(mask) }
        return true
    }
}
