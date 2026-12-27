import AVKit
import SwiftUI

/// What the iPhone's own buttons (either volume button, the Camera Control, the Action button) do while the
/// disposable camera is on screen (owner, 2026-12-27: they take the photo, as in Apple's Camera).
///
/// iOS hands the buttons over only while they are listened for, and a button that is listened for no longer
/// changes the volume. So Fernlet listens only while a press can do something: take the photo, or say that
/// the film has to be wound first. The rest of the time the buttons are iOS's own.
nonisolated enum DisposableCameraButtons {
    /// What one press does.
    enum Press: Equatable, Sendable {
        /// Takes the photo, exactly as the shutter on screen does.
        case shoot
        /// Takes nothing and points at the film wind.
        case windFirst
    }

    /// Whether the camera listens for the buttons now.
    /// - Parameters:
    ///   - isInFront: The scene is active: not locked, not in the app switcher, nothing of iOS's over it.
    ///   - isCovered: Something of Fernlet's is over the camera.
    ///   - canShoot: The camera is running and a shot can be kept here.
    ///   - filmLeft: The photos left on the film the camera shoots onto.
    static func listens(isInFront: Bool, isCovered: Bool, canShoot: Bool, filmLeft: Int) -> Bool {
        isInFront && !isCovered && canShoot && filmLeft > 0
    }

    /// What a press does while the camera listens: winding stays the gate it is for the shutter on screen.
    static func press(isArmed: Bool) -> Press {
        isArmed ? .shoot : .windFirst
    }
}

extension View {
    /// Calls `onPress` once for each press of a volume button, the Camera Control or the Action button, as it is
    /// let go, while `isEnabled`. A press iOS cancels calls nothing. iOS sends presses only while a capture
    /// session runs, so never in the simulator.
    func disposableCameraButtons(isEnabled: Bool, onPress: @escaping () -> Void) -> some View {
        onCameraCaptureEvent(isEnabled: isEnabled) { event in
            if event.phase == .ended { onPress() }
        }
    }

    /// Dips the film wind and lights its edge gold each time `count` goes up: the press that needed winding
    /// first. With Reduce Motion the edge lights and nothing moves.
    func windFirstNudge(count: Int, glow: Color, reduceMotion: Bool) -> some View {
        keyframeAnimator(initialValue: 0.0, trigger: count) { wheel, amount in
            wheel
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(glow, lineWidth: 3)
                        .opacity(amount)
                }
                .offset(y: reduceMotion ? 0 : amount * 6)
        } keyframes: { _ in
            CubicKeyframe(1, duration: 0.14)
            CubicKeyframe(0.2, duration: 0.16)
            CubicKeyframe(1, duration: 0.14)
            CubicKeyframe(0, duration: 0.4)
        }
    }
}
