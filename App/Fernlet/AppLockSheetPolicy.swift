//
//  AppLockSheetPolicy.swift
//  Fernlet
//
//  When the credential sheets on Settings → App lock let go of what they hold (state-map gap 5,
//  2026-11-30). Change passcode and the duress-code entry both keep the passcode the person just
//  verified in `@State` until they commit; before this rule a sheet survived the background
//  re-lock of the page beneath it, so whoever picked the phone up next could finish the change
//  with that held passcode without knowing it.
//

import SwiftUI

/// The two rules the App lock page's credential sheets follow.
///
/// Two layers, because a mistype is a re-lock too: every failed passcode on the counted door puts
/// the lock back to `.locked`, so "close on any re-lock" would close the sheet on a typo. The page
/// closes its sheets only when the app leaves the screen, and each sheet refuses to commit — going
/// back to its passcode step with the secrets cleared — whenever the page is not unlocked.
enum AppLockSheetPolicy {
    /// Whether the App lock page closes its credential sheets on entering `phase`. Only
    /// `.background`: that is when the scene re-locks the page. `.inactive` is not, because Face ID
    /// and Control Center pass through it without leaving the app.
    ///
    /// - Parameter phase: The scene phase just entered.
    /// - Returns: `true` when the sheets must close.
    static func closesSheets(on phase: ScenePhase) -> Bool {
        phase == .background
    }

    /// Whether a sheet past its passcode step may commit: only while the App lock page it was
    /// opened from is still unlocked, so a passcode verified before a re-lock is never spent after it.
    ///
    /// - Parameter pageUnlocked: `FernletLockService.isUnlocked(for: .appLockSettings)`, read at commit.
    /// - Returns: `true` when the commit may go ahead.
    static func mayCommit(pageUnlocked: Bool) -> Bool {
        pageUnlocked
    }
}
