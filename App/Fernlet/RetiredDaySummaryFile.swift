import Foundation
import FernletFoundation

/// The file an older build kept its AI-written day summaries in, so this build can delete it.
///
/// Since 2026-12-12 (owner's pick: "Plain text") the day review's line is worked out by the app's own
/// code each time it is shown (``DayReviewLine``) and nothing about it is stored. Builds from
/// 2026-10-15 until then wrote the model's summaries to `Application Support/FernletDeviceDaySummaries`,
/// on this device only and never in a backup. Nothing reads that folder any more. The launch pass
/// removes it (``LaunchPreparationService``), and "Delete everything" does too (`FernletStore.resetAll`),
/// for a phone on which the launch removal failed.
struct RetiredDaySummaryFile {
    /// The folder older builds wrote to. Used by the launch path only (`FernletStore.load`).
    static let production = RetiredDaySummaryFile(directory: defaultDirectory())

    /// The folder to remove. Tests pass a unique temporary one.
    let directory: URL

    /// `<Application Support>/FernletDeviceDaySummaries`, or the temporary directory's where
    /// Application Support cannot be resolved: the same rule the older builds wrote by.
    static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("FernletDeviceDaySummaries", isDirectory: true)
    }

    /// Deletes the folder and what it holds.
    ///
    /// - Returns: Whether nothing is left. `false` only when the removal failed, which is audited; the
    ///   next launch tries again.
    func remove() -> Bool {
        guard FileManager.default.fileExists(atPath: directory.path) else { return true }
        do {
            try FileManager.default.removeItem(at: directory)
            return true
        } catch {
            PersistenceFailureAudit.record("daySummaries.clear.failed", error: error)
            return false
        }
    }
}
