//
//  ExerciseDemonstrationChrome.swift
//  FernletExerciseArt
//
//  What every demonstration tile shares, the approved animation tile (``ExerciseAnimationTile``) and
//  the app's fallback media (`ExerciseDemonstrationView.swift`) alike: the tile's geometry, the spoken
//  name, the pause words, the pause access, the corner mark and the loop's pace.
//

import SwiftUI
import FernletDomainModel
import FernletUI

/// The demonstration tile's geometry. The media is a picture, not text, so it does not grow with
/// Dynamic Type; the sheet scrolls instead.
///
/// The tile is square (the approved animation tile, ``ExerciseAnimationTile``, is 4:3 at the same
/// width), and its side follows the height the sheet shows. At the medium detent it is about half of
/// what is visible, so the first cues still show under it. At the large detent it is the full
/// ``maxSide``.
public enum ExerciseDemonstrationLayout {
    /// The longest side a demonstration is drawn at, in points (square, centred, narrower on a
    /// narrow sheet). Frames are decoded at this size times the display scale.
    public static let maxSide: CGFloat = 320
    /// The smallest side, however short the sheet.
    static let minSide: CGFloat = 160
    /// The share of the sheet's visible height the tile takes before it reaches ``maxSide``.
    static let visibleShare: CGFloat = 0.5
    public static let glyphSize: CGFloat = 40
    public static let cornerRadius: CGFloat = 16

    /// The tile's side for a sheet showing `visibleHeight` points of content: half of it, held between
    /// ``minSide`` and ``maxSide``. Zero (not yet measured) or anything unusable gives ``maxSide``.
    public static func side(forVisibleHeight visibleHeight: CGFloat) -> CGFloat {
        guard visibleHeight.isFinite, visibleHeight > 0 else { return maxSide }
        return min(max(visibleHeight * visibleShare, minSide), maxSide)
    }
}

/// The words a pausable demonstration speaks and answers to, written once so each catalog key
/// carries one comment.
enum ExerciseDemonstrationPauseWords {
    /// The action that stops the loop, and its Voice Control name while it plays.
    static var pause: Text {
        Text("Pause", bundle: .module, comment: "Exercise how-to sheet: the action that pauses the looping demonstration; also its Voice Control name while it plays")
    }
    /// The action that starts the loop again, and its Voice Control name while it is paused.
    static var play: Text {
        Text("Play", bundle: .module, comment: "Exercise how-to sheet: the action that plays a paused demonstration again; also its Voice Control name while paused")
    }
    /// The spoken value while the loop is paused.
    static var paused: Text {
        Text("Paused", bundle: .module, comment: "Exercise how-to sheet: VoiceOver value of the demonstration while its loop is paused")
    }
    /// The spoken value while the loop plays.
    static var playing: Text {
        Text("Playing", bundle: .module, comment: "Exercise how-to sheet: VoiceOver value of the demonstration while its loop plays")
    }
    /// The demonstration's short Voice Control name, whatever its state.
    static var demonstration: Text {
        Text("Demonstration", bundle: .module, comment: "Exercise how-to sheet: short Voice Control name of the demonstration picture")
    }
}

/// The spoken name every demonstration tile shares, written once so its catalog key carries one
/// comment: the app's `ExerciseDemonstrationMedia` and the approved animation tile (``ExerciseAnimationTile``)
/// both read "Demonstration of <display name>".
public enum ExerciseDemonstrationSpokenName {
    /// "Demonstration of Bulgarian split squat": three spoken words around the drawn name of the
    /// frozen catalog name `exerciseName`.
    public static func text(for exerciseName: String) -> Text {
        Text("Demonstration of \(ExerciseHowToCatalog.displayName(for: exerciseName))",
             bundle: .module,
             comment: "VoiceOver label for the exercise demonstration animation or picture in the how-to sheet. %@ is the exercise name.")
    }
}

/// The pause controls a moving demonstration adds to its one image element, and nothing for a
/// still: the value ("Playing" or "Paused"), the named action ("Pause" or "Play"), the same toggle
/// on activation (a VoiceOver double-tap, Voice Control's "Tap Pause"), short input labels (rule A9)
/// and the flag that makes Voice Control offer the element at all. Shared by the looping
/// demonstration (the app's `ExerciseDemonstrationMedia`) and the approved animation tile
/// (``ExerciseAnimationTile``).
public struct ExerciseDemonstrationPauseAccess: ViewModifier {
    /// The tile animates, so there is a loop to pause.
    let pausable: Bool
    let isPaused: Bool
    let toggle: () -> Void

    /// The pause access for a tile: `pausable` false adds nothing.
    public init(pausable: Bool, isPaused: Bool, toggle: @escaping () -> Void) {
        self.pausable = pausable
        self.isPaused = isPaused
        self.toggle = toggle
    }

    public func body(content: Content) -> some View {
        if pausable {
            content
                .accessibilityValue(isPaused ? ExerciseDemonstrationPauseWords.paused : ExerciseDemonstrationPauseWords.playing)
                .accessibilityAction(named: isPaused ? ExerciseDemonstrationPauseWords.play : ExerciseDemonstrationPauseWords.pause) { toggle() }
                .accessibilityAction(.default) { toggle() }
                .accessibilityInputLabels([
                    isPaused ? ExerciseDemonstrationPauseWords.play : ExerciseDemonstrationPauseWords.pause,
                    ExerciseDemonstrationPauseWords.demonstration,
                ])
                .accessibilityRespondsToUserInteraction(true)
        } else {
            content
        }
    }
}

/// The small mark in a moving demonstration's bottom-trailing corner (a looping GIF or an approved
/// animation): a pause glyph while it plays and a play glyph while it is paused, so a sighted person
/// knows a tap pauses it.
///
/// Drawn in theme tokens so it holds its contrast in light, dark, Increase Contrast and a custom
/// theme alike: a `bark` glyph on a `parchment` disc (the theme's own body-text pair), ringed in
/// full-strength `slate`, which the theme keeps at 4.5:1 or more against `parchment`, so the disc
/// stands apart from a white frame and a dark one. The glyph's shape, not its colour, carries the
/// state. Decorative to assistive technologies: the tile's own value and action say the same.
/// The tile is the tap target; the mark only shows it. Its glyph grows with Dynamic Type up to
/// extra large, inside a disc that stays small so it never covers the demonstration.
public struct ExerciseDemonstrationPauseBadge: View {
    let isPaused: Bool
    /// The disc's diameter, in points.
    static let diameter: CGFloat = 34

    /// The mark for a loop that is paused (a play glyph) or playing (a pause glyph).
    public init(isPaused: Bool) {
        self.isPaused = isPaused
    }

    public var body: some View {
        Image(systemName: isPaused ? "play.fill" : "pause.fill")
            .font(.callout.weight(.bold))
            .foregroundStyle(Color.bark)
            .frame(width: Self.diameter, height: Self.diameter)
            .background(Color.parchment, in: Circle())
            .overlay(Circle().strokeBorder(Color.slate, lineWidth: 1.5))
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .padding(10)
            .accessibilityHidden(true)
    }
}

public extension EnvironmentValues {
    /// How fast an exercise's animation loops: 1 as approved, 0.5 for the open iPhone Duo's Slow.
    @Entry var exerciseAnimationPace: Double = 1
}
