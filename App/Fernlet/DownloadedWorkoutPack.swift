import BackgroundAssets
import FernletDomainModel
import FernletFoundation
import Foundation
import System

/// Where a downloaded workout pack comes from: the folder the system unpacked it in.
///
/// `WorkoutPack` (FernletDomainModel) decides whether that pack is used; this only finds it. The app uses
/// ``AppleHostedWorkoutPack``, and `DownloadedWorkoutPackTests` a double, since a real pack needs App Store
/// Connect behind it.
nonisolated protocol DownloadedWorkoutPack: Sendable {
    /// The unpacked `Workouts` folder when the pack is on this device, else nil. Asked once per launch and
    /// never stored: the system may move the files when it updates the pack. Never call it on the main thread.
    func localFolder() -> URL?
    /// Has the system bring the newest pack to this device, and returns once it is here (at once when it
    /// already is). Throws when it cannot: offline, no such pack, no space.
    func requestNewest() async throws
}

nonisolated extension DownloadedWorkoutPack {
    /// Offers this launch's pack to `WorkoutPack`, which picks the copy the app serves. Call it before anything reads the exercise
    /// catalog; false when it came too late, and the running app keeps the copy it has.
    ///
    /// ``localFolder()`` runs on a background queue, not on the caller's thread: the caller is the app's launch
    /// on the main thread, and iOS warns that asking where a pack is can hang there. The first read of the
    /// catalog waits for the answer.
    @discardableResult
    func offerToCatalog() -> Bool {
        WorkoutPack.offerDownloaded(lookingUp: { localFolder() })
    }
}

/// The workout pack as an Apple-hosted Background Assets pack (`WorkoutPack/README.md`).
///
/// The only file that talks to `AssetPackManager` for this pack (`BrandedFoodPackTests` pins the two files
/// that may). The manifest's `prefetch` policy has the system fetch the pack with the install and keep it up
/// to date, through the downloader extension both packs share. iOS drops that background download when
/// Background App Refresh is off or Low Power Mode is on (seen on a phone, 2026-12-22), so the app also
/// asks for the pack while it is open (``WorkoutPackRequest``). A pack that arrives while the app runs is
/// taken at the next launch.
nonisolated struct AppleHostedWorkoutPack: DownloadedWorkoutPack {
    /// The pack's id in App Store Connect and in `WorkoutPack/Manifest.json`.
    static let packID = "workout-exercises"
    /// The pack's folder, asked for whole. iOS hands the app a staging folder holding only the items it asked
    /// for, so asking for one file gives a folder with that file and nothing beside it (seen on a phone,
    /// 2026-12-22: the manifest alone, and the pack was refused at every launch).
    static let folderPath = "Workouts"
    /// This build's manifest in that folder. The schema is in its name.
    static let manifestFile = "Manifest-v1.json"

    func localFolder() -> URL? {
        let folder: URL
        do {
            folder = try AssetPackManager.shared.url(for: FilePath(Self.folderPath))
        } catch {
            FernletAuditLog.log("workout.pack.download.noURL", context: ["error": error.localizedDescription])
            return nil
        }
        // Apple returns a URL whether or not a pack holds the folder, so a file in it is the answer.
        let manifest = folder.appending(path: Self.manifestFile, directoryHint: .notDirectory)
        guard FileManager.default.fileExists(atPath: manifest.path(percentEncoded: false)) else { return nil }
        return folder
    }

    func requestNewest() async throws {
        let manager = AssetPackManager.shared
        guard let pack = try await manager.manifest.assetPack(withID: Self.packID) else {
            throw CocoaError(.fileNoSuchFile)
        }
        try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: true)
    }
}

/// Asks for the newest workout pack while Fernlet is open: once per launch, and again at a later return to
/// the app when the request failed (offline, say).
///
/// It changes nothing in the running app, which has chosen its copy of the pack by then: what arrives is
/// offered at the next launch. A failure leaves one audit line and nothing on screen.
@MainActor
final class WorkoutPackRequest {
    /// The app's one request. Not used under a test harness (`FernletApp`).
    static let shared = WorkoutPackRequest(pack: AppleHostedWorkoutPack())

    private let pack: any DownloadedWorkoutPack
    /// True while a request runs and after one has succeeded.
    private var isSettled = false

    init(pack: any DownloadedWorkoutPack) {
        self.pack = pack
    }

    /// Call when the app comes to the front. Returns at once when a request is running or has succeeded.
    func askIfNeeded() async {
        guard !isSettled else { return }
        isSettled = true
        do {
            try await pack.requestNewest()
            FernletAuditLog.log("workout.pack.request.ready")
        } catch {
            isSettled = false
            FernletAuditLog.log("workout.pack.request.failed", context: ["error": error.localizedDescription])
        }
    }
}
