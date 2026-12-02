import CloudKitSync
import Foundation

/// Which iCloud account the own-photo backup's bookkeeping belongs to, and whether uploads are held
/// until the person says to back up to the account signed in now (state-map risk `own-photo-backup#2`,
/// owner pick 2026-12-01: "hold and ask").
///
/// **Why.** The upload, repair and commit ledgers, the photo generation marks and the format latch are
/// kept per phone. After a switch to another Apple ID the phone would believe it had already uploaded,
/// so the new account's photo set was never restored, and the old account's generation marks could make
/// the new account's own first backup look like a rollback. Now the account's tag (``ICloudAccountTag``)
/// is written beside those ledgers at every manifest commit, and every pass compares it first
/// (`OwnPhotoBackupCoordinator.reconcileAccount()`): under a different account the bookkeeping is reset —
/// nothing is deleted in either account — and uploads are held until "Back up".
///
/// Two device-local `UserDefaults` keys, no content: `fernlet.sealedPhoto.accountTag` (the tag) and
/// `fernlet.sealedPhoto.accountHold` (one bit). Both go with the route's teardown, and so with Delete
/// everything (Docs/PrivacyWipeCoverage.md).
@MainActor
struct OwnPhotoAccountBinding {
    /// The account tag's FROZEN key.
    static let accountTagKey = "fernlet.sealedPhoto.accountTag"
    /// The upload hold's FROZEN key.
    static let accountHoldKey = "fernlet.sealedPhoto.accountHold"

    /// Where the two keys live (`.standard` in the app; tests inject an isolated suite).
    let defaults: UserDefaults

    /// Creates the binding over `defaults`.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The tag of the account the bookkeeping was last kept under, or nil when none is recorded.
    var storedTag: String? {
        defaults.string(forKey: Self.accountTagKey)
    }

    /// Whether uploads are held for the person's answer to "Back up your photos to this account?".
    var isHeld: Bool {
        defaults.bool(forKey: Self.accountHoldKey)
    }

    /// Records `tag` as the account the bookkeeping belongs to (a manifest commit, or a first pass).
    /// A nil tag (signed out) records nothing.
    func record(_ tag: String?) {
        guard let tag else { return }
        defaults.set(tag, forKey: Self.accountTagKey)
    }

    /// The bookkeeping was just reset for a different account: record that account and hold uploads.
    func hold(for tag: String) {
        defaults.set(tag, forKey: Self.accountTagKey)
        defaults.set(true, forKey: Self.accountHoldKey)
    }

    /// "Back up": uploads may go to the account recorded.
    func releaseHold() {
        defaults.removeObject(forKey: Self.accountHoldKey)
    }

    /// The route's teardown: the tag and the hold go with the ledgers they describe.
    func reset() {
        defaults.removeObject(forKey: Self.accountTagKey)
        defaults.removeObject(forKey: Self.accountHoldKey)
    }
}
