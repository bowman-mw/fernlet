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
    /// never stored: the system may move the files when it updates the pack.
    func localFolder() -> URL?
}

nonisolated extension DownloadedWorkoutPack {
    /// Offers this launch's pack to `WorkoutPack`, which picks the copy the app serves. Call it before anything reads the exercise
    /// catalog; false when it came too late, and the running app keeps the copy it has.
    @discardableResult
    func offerToCatalog() -> Bool {
        WorkoutPack.offerDownloaded(localFolder())
    }
}

/// The workout pack as an Apple-hosted Background Assets pack (`WorkoutPack/README.md`).
///
/// The only file that talks to `AssetPackManager` for this pack (`BrandedFoodPackTests` pins the two files
/// that may). It never asks for a download: the manifest's `prefetch` policy has the system fetch the pack
/// with the install and keep it up to date, through the downloader extension both packs share. An update
/// that arrives while the app runs is taken at the next launch.
nonisolated struct AppleHostedWorkoutPack: DownloadedWorkoutPack {
    /// The pack's id in App Store Connect and in `WorkoutPack/Manifest.json`.
    static let packID = "workout-exercises"
    /// This build's manifest inside the pack; the pack's other files are beside it. The schema is in its name.
    static let manifestPath = "Workouts/Manifest-v1.json"

    func localFolder() -> URL? {
        let manifest: URL
        do {
            manifest = try AssetPackManager.shared.url(for: FilePath(Self.manifestPath))
        } catch {
            FernletAuditLog.log("workout.pack.download.noURL", context: ["error": error.localizedDescription])
            return nil
        }
        // Apple returns a URL whether or not a pack holds the file, so the file itself is the answer.
        guard FileManager.default.fileExists(atPath: manifest.path(percentEncoded: false)) else { return nil }
        return manifest.deletingLastPathComponent()
    }
}
