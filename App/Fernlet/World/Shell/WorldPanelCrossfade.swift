import UIKit

/// The short cross-fade every World panel opens and closes with (owner, 2026-12-01: "fade in app").
///
/// **Why the app draws it.** Food, Move, Album and Private are pages of the root `TabView`. Built with the
/// iOS 26 SDK, iOS cross-fades a tab switch by itself, and that fade was the panels' only animation. iOS
/// 27 switches tabs instantly, and an app built with the iOS 27 SDK gets that too (TestFlight build 578,
/// Build SDK 24B8118), so the panels lost their fade with no change in Fernlet's code. Log, Today and
/// Settings are an overlay that never faded at all.
///
/// **How.** Just before the panel state changes, a snapshot of what is on screen is laid over the key
/// window; the change then lands underneath it, and the snapshot fades out. That is a true
/// map-to-page cross-fade whatever the SDK does to the tab switch, and the overlay panels get it too.
/// The snapshot is a picture: it takes no touches and VoiceOver never sees it, so a tap during the fade
/// already lands on the new page. Built with the iOS 26 SDK the system's own tab fade runs beneath it;
/// the two end on the same page, so they read as one fade.
///
/// A dissolve is the motion Reduce Motion keeps (Apple's substitute for slides and zooms), so it runs
/// with Reduce Motion on too.
@MainActor
enum WorldPanelCrossfade {
    /// How long the old picture takes to fade out: iOS 26's own tab fade measured 0.15–0.2 s.
    static let duration: TimeInterval = 0.2

    /// Runs `change` (the panel state change) under a fading picture of the screen as it was. With no
    /// key window to draw over (launch, tests) it just runs `change`.
    static func perform(_ change: () -> Void) {
        guard let window = keyWindow, let picture = window.snapshotView(afterScreenUpdates: false) else {
            change()
            return
        }
        picture.frame = window.bounds
        picture.isUserInteractionEnabled = false
        picture.accessibilityElementsHidden = true
        window.addSubview(picture)
        change()
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            picture.alpha = 0
        } completion: { _ in
            picture.removeFromSuperview()
        }
    }

    /// The window the person is looking at: the key window of the foreground scene.
    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
    }
}
