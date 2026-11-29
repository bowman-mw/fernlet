import Foundation
import FernletFoundation

/// The third witness that onboarding finished: an empty file in the app's own Application Support.
///
/// **Why a file (owner, 2026-11-29: "make sure that screen only shows up during onboarding, not
/// randomly throughout").** The first two witnesses can both read "not finished" for someone who
/// finished long ago. `UserDefaults.standard` reads as empty in a process iOS started before the
/// first unlock after a restart, and can stay that way for the life of the process; the store's
/// `settings.hasCompletedOnboarding` is only as good as the store that loaded. A file's existence
/// is file-system metadata, not protected content, so ``isPresent`` answers truthfully even before
/// the first unlock, and nothing but this type writes or removes it.
///
/// **Lifetime.** It lives in the app container, so deleting Fernlet deletes it and a reinstall
/// onboards again (unlike the keychain, which outlives an uninstall). It is written at every
/// onboarding finish and healed from the other witnesses (``OnboardingLaunchGate``); it is removed
/// only by an explicit start-over (the Review demo's Leave, the DEBUG `-resetOnboarding` flag).
/// It holds no content: its name says only that setup is done.
nonisolated struct OnboardingCompletionMarker: Equatable {
    /// Where the marker file sits.
    let url: URL

    /// The marker's file name inside Application Support. A token: never localize or rename it, or
    /// every finished install reads as unfinished on this witness.
    static let fileName = "fernlet.onboarding-finished"

    /// The production marker, in this app's Application Support directory.
    static var standard: OnboardingCompletionMarker {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return OnboardingCompletionMarker(url: base.appendingPathComponent(fileName, isDirectory: false))
    }

    /// Whether the marker exists. Readable before the first unlock.
    var isPresent: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Writes the marker (a no-op when it already exists). A failed write is audited and leaves
    /// the other two witnesses to carry the fact; the next launch edge heals it.
    func write() {
        guard !isPresent else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            FernletAuditLog.log("onboarding.marker.writeFailed", context: ["errorType": "\(type(of: error))"])
        }
    }

    /// Removes the marker — an explicit start-over only.
    func remove() {
        guard isPresent else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            FernletAuditLog.log("onboarding.marker.removeFailed", context: ["errorType": "\(type(of: error))"])
        }
    }
}
