import FernletFoundation
import Foundation
import WorldMapStore

/// Three land files (``WorldLandRegion``: heights, peaks and parks) for Georgia, USA, bundled in the app for the owner's
/// field trial of the height look on 2026-12-30, because no edition on the map host lists a land file yet.
///
/// They cover 30 to 40 N, 85 to 80 W, and 30 to 35 N, 90 to 85 W. ``MapStoreKeeper`` hands them to the maps with the
/// downloaded land files, so a decoy shows none. They are public map data, the same on every phone, and say nothing about
/// the person: nothing fetches them, deleting the downloaded maps leaves them, and the answer to "Download maps" does not
/// matter to them.
///
/// **They go when land downloads are live**, or when the trial is undone: delete this file, the three
/// `TrialLand-*.pack` files and what names them (`MapStoreKeeper.openTrialLand()`, its caller in ``ContentView``, the
/// argument in ``FernletStore``, and `WorldTrialLandTests`).
nonisolated enum WorldTrialLand {
    /// The bundled files' resource names, each after its region as the builder names it. Frozen file names.
    static let resources = ["TrialLand-n060w170-10", "TrialLand-n060w180-10", "TrialLand-n070w170-10"]

    /// The bundled land files, opened; none with ``WorldHeightsFeature`` off, when no file is read. One that is missing or
    /// refused is logged and left out. It reads 1.4 MB, so call it off the main actor. Bounded: ``resources``.
    static func bundled(in bundle: Bundle = .main) -> [WorldLandRegion] {
        guard WorldHeightsFeature.isOn else { return [] }
        return resources.compactMap { open($0, in: bundle) }
    }

    /// The land file `resource`, or nil when it is missing or refused.
    private static func open(_ resource: String, in bundle: Bundle) -> WorldLandRegion? {
        guard let url = bundle.url(forResource: resource, withExtension: "pack") else {
            FernletAuditLog.log("worldMap.trialLand.fileMissing", context: ["file": resource])
            return nil
        }
        do {
            return try WorldLandRegion(data: Data(contentsOf: url))
        } catch {
            FernletAuditLog.log("worldMap.trialLand.fileUnreadable", context: ["file": resource])
            return nil
        }
    }
}
