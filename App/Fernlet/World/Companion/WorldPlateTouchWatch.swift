import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Tells the plate's Sprout when a touch begins anywhere in its window, without taking the touch: the page
/// under its speech bubble scrolls and taps as if nothing watched. It is how a touch on the page fades the line
/// (Game feel item 1). Installed only while a line shows.
struct WorldPlateTouchWatch: UIViewRepresentable {
    /// Whether to watch now.
    let isWatching: Bool
    /// A touch began, at this point in the window.
    let onTouch: (CGPoint) -> Void

    func makeUIView(context: Context) -> WorldPlateTouchAnchor {
        WorldPlateTouchAnchor()
    }

    func updateUIView(_ anchor: WorldPlateTouchAnchor, context: Context) {
        anchor.watcher.onTouch = onTouch
        anchor.watcher.isEnabled = isWatching
    }
}

/// The invisible view that lends its window to ``WorldPlateTouchRecognizer``, and takes it back on leaving.
final class WorldPlateTouchAnchor: UIView {
    /// The watcher this anchor installs on whichever window it is in.
    let watcher = WorldPlateTouchRecognizer(target: nil, action: nil)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        watcher.view?.removeGestureRecognizer(watcher)
        window?.addGestureRecognizer(watcher)
    }
}

/// A recognizer that only looks: it reports each touch as it begins and then fails, so it never delays,
/// cancels or competes with any other gesture.
final class WorldPlateTouchRecognizer: UIGestureRecognizer {
    /// Called with the touch's point in the window.
    var onTouch: ((CGPoint) -> Void)?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { onTouch?(touch.location(in: nil)) }
        state = .failed
    }
}
