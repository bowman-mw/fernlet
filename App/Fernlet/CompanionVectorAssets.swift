// Artwork in this file: Sprout as a vector figure, its outfits and its colours.
// The drawing is reserved under ARTWORK-LICENSE.md; the code is under the Mozilla Public License 2.0 (LICENSE).

import SwiftUI
import FernletDomainModel
import FernletUI

/// The companion creature itself: the app-wide, fully vector-drawn avatar that reflects the
/// user's wellbeing.
///
/// Renders the breathing body blob (``CompanionBlobShape`` in the appearance's style and
/// state-resolved colors), eyes/mouth, the built-in accessory/clothing/side-item layers, and any
/// equipped user-designed items (``CompanionCustomItemLayer``, stacked by
/// ``CompanionView/itemPaintOrder(_:)``). Animation is one clock-driven `TimelineView(.animation)`
/// — breath tempo and amplitude come from the `CompanionState` (shaded by the emotion), and
/// `interactionLevel` toggling parity produces the pet bounce. The `emotion` and `settled` inputs
/// are presentation-only layers (never persisted, never `CompanionState` cases — new raw values
/// would fail decode on older builds): the emotion picks the face and one small motif
/// (``CompanionExpression``, ``CompanionEmotionMotif``), and `settled` is the pet-cooldown pose.
/// Used everywhere a companion appears: Home, activity rosters (friends' cached appearances),
/// the studio preview, and more.
///
/// **It carries no accessibility label, deliberately** (accessibility review T1-10). It used to
/// carry `"Fernlet companion, \(state.rawValue)"` — which was wrong twice over: `rawValue` is a
/// FROZEN persistence token that is byte-mirrored into the widget process and is a field of the
/// Coach export schema, so speaking it aloud spoke an untranslatable identifier; and the label was
/// discarded anyway wherever a caller applied its own. The drawing is made of `Shape`s and
/// `Image(decorative:)`s, none of which is an accessibility element, so a bare render is silent.
///
/// Nine call sites, three treatments:
///
/// - **One interactive** — Home's `companionSection` — supplies its own label, its state as an
///   `.accessibilityValue` via the localized `CompanionState.displayName` fork, the `.isButton`
///   trait, and a custom action for the long-press edit path (which VoiceOver cannot perform).
/// - **Seven decorative** — the launch illustration, both Home wardrobe previews, the studio's
///   design preview, both onboarding illustrations, and the activity roster's friend avatars —
///   say so with `.accessibilityHidden(true)`. The roster one matters most: the shared label used
///   to make someone else's companion announce as your own, fuzzed state and all.
/// - **One labelled but not interactive** — the studio's confirmation preview, which is the first
///   thing on a screen with no header, so silence there would read as "the drawing is gone".
///
/// Any new interactive render must carry the full set; a new decorative one must say it is
/// decorative. Silence by accident and silence on purpose look identical six months later.
struct CompanionView: View {
    var state: CompanionState
    var appearance: CompanionAppearance = .standard
    var size: CGFloat
    var interactionLevel: Int = 0
    /// User-designed items currently equipped (one per occupied slot). Drawn as the topmost layer so
    /// they always read clearly over the base avatar.
    var equippedItems: [CustomizationItem] = []
    /// How the companion feels right now (owner decision 2026-09-24), or nil for the plain state
    /// face. A pure render input — derived by `CompanionEmotionEngine`, never persisted, never a
    /// `CompanionState` case. It picks the face (``CompanionExpression``) and one small motif
    /// (``CompanionEmotionMotif``) and shades the breath.
    ///
    /// The two body-signal looks that used to be separate flags are emotions now: `.frazzled` draws
    /// the sliding sweat bead, faint steam and soft brow furrow (warm-neutral — no red, shake or
    /// flash), and `.calm` the happy-arc eyes, blush and drifting motes. The engine only derives them
    /// on a thriving or okay day, as the flags only ever showed there. Only Home passes one; every
    /// decorative render (launch, previews, friends' avatars) leaves it nil.
    var emotion: CompanionEmotion? = nil
    /// Whether today is a gentle day — tagged hard or tired, or a mood trend that needs gentleness
    /// (`CompanionEmotionInputs.isGentleDay`). Only the settled pose reads it: on a gentle or unwell
    /// day the pose softens to soothed, closed eyes instead of its droopy-happy grin.
    var gentleDay: Bool = false
    /// Presentation-only "settled" pet-cooldown pose: a droopy-happy slump (wider than tall),
    /// happy-arc eyes, a wide soft smile, a warm blush, and a drifting "z". Driven from the
    /// pet-interaction cooldown window — not a mood, never persisted.
    var settled: Bool = false
    /// Retained root tabs keep their view trees alive. Pausing holds the last frame while this
    /// companion is offscreen so an invisible animation cannot keep allocating render work.
    var pausesAnimation: Bool = false
    /// A fixed instant to draw instead of running the animation clock — for previews and the
    /// emotion gallery, whose PNGs must show every motif mid-loop rather than at whatever phase the
    /// wall clock happened to be in. Nil (every shipping call site) runs the clock as always.
    var renderClock: Date? = nil

    private var showsStressAccent: Bool {
        emotion == .frazzled && !settled
    }

    /// Whether the emotion hides how the day went (``CompanionEmotion/hidesTheDay`` — asleep).
    private var hidesTheDay: Bool {
        emotion?.hidesTheDay == true
    }

    /// The band the body is posed in: the state's own, or — while the emotion hides the day — the
    /// steady middle band, so the slump, the breath's depth and the resting dip say nothing about
    /// how the day went. Only the pose reads it; the colour goes neutral separately (`colorState`).
    private var posedState: CompanionState {
        hidesTheDay ? .okay : state
    }

    /// The state every `.state` colour slot follows, or nil while the emotion hides the day — a nil
    /// state resolves those slots to a neutral night taupe instead.
    private var colorState: CompanionState? {
        hidesTheDay ? nil : state
    }

    private var showsCalmAccent: Bool {
        emotion == .calm && !settled
    }

    /// The face this frame draws — the one place state, emotion and the settled pose meet.
    private var face: CompanionExpression {
        CompanionExpression.resolve(state: state, emotion: emotion, settled: settled, gentleDay: gentleDay)
    }

    /// T1-6: Reduce Motion pauses the breathing clock rather than hiding the companion — `paused:`
    /// freezes `TimelineView` on its current frame, so the figure keeps rendering (last breath
    /// phase held) with no perpetual motion. `DisposableCameraView.swift`'s LED breathe is the
    /// same idiom; a shared schedule helper doesn't work here because `.animation`/`.periodic` are
    /// different concrete `TimelineSchedule` types.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let renderClock {
            frame(at: renderClock)
        } else {
            TimelineView(.animation(paused: reduceMotion || pausesAnimation)) { timeline in
                frame(at: timeline.date)
            }
        }
    }

    /// One animation frame at `date`: the breath, the pet bounce, and the layered figure.
    @ViewBuilder
    private func frame(at date: Date) -> some View {
        let elapsed = date.timeIntervalSinceReferenceDate
        // Breath tempo: the emotion shades the state's own (frazzled quickens it, sleepy and
        // calm slow it — see `CompanionEmotion.breathTempo`), and the settled pose slows it into
        // a longer, softer cycle (~6.6s). The sine period is 2·tempo.
        let tempo: Double = if settled {
            max(posedState.animationTempo, 3.3)
        } else if let emotion {
            emotion.breathTempo(from: posedState.animationTempo)
        } else {
            state.animationTempo
        }
        let breath = (sin(elapsed * .pi / tempo) + 1) / 2
        let petBounce = interactionLevel.isMultiple(of: 2) ? 0.0 : -size * 0.060
        let bodyColor = appearance.resolvedBodyColor(for: colorState)
        figure(elapsed: elapsed, breath: breath, petBounce: petBounce, bodyColor: bodyColor)
    }

    /// The layered figure itself — extracted so ``body`` stays under the Power-of-10 line ceiling
    /// once the Reduce Motion environment read and the extra doc comment landed on top of it.
    @ViewBuilder
    private func figure(elapsed: Double, breath: Double, petBounce: CGFloat, bodyColor: Color) -> some View {
        ZStack {
            CompanionBaseLayers(
                appearance: appearance,
                accessory: appearance.accessory.isWorn(state: state, emotion: emotion) ? appearance.accessory : .none,
                face: appearance.faceAccessory.isWorn(state: state, emotion: emotion) ? appearance.faceAccessory : .none,
                state: posedState,
                colorState: colorState,
                size: size,
                breath: breath,
                petBounce: petBounce,
                bodyColor: bodyColor,
                settled: settled
            )

            CompanionFaceLayers(
                face: face,
                state: posedState,
                size: size,
                facePetBounce: settled ? size * 0.05 : petBounce
            )

            ForEach(equippedItems) { item in
                CompanionCustomItemLayer(item: item, size: size)
                    .offset(y: petBounce)
                    .zIndex(Self.itemPaintOrder(item.slot))
            }

            // The accents used to be flat siblings carrying zIndex 5/6, i.e. above every equipped
            // custom item (paint order 1...4). Grouping them into one child would have dropped
            // them to the container's implicit 0 — this keeps the original stacking.
            CompanionAccentLayers(
                size: size,
                elapsed: elapsed,
                petBounce: petBounce,
                showsStressAccent: showsStressAccent,
                showsCalmAccent: showsCalmAccent,
                settled: settled,
                motif: settled ? nil : emotion
            )
            .zIndex(5)
        }
        .animation(.easeInOut(duration: 0.44), value: interactionLevel)
        .animation(.easeInOut(duration: 0.5), value: settled)
        .animation(.easeInOut(duration: 0.5), value: emotion)
    }

    /// Back-to-front paint order for equipped custom items so layers stack naturally (the outfit sits
    /// behind a held item, the face piece, and the hat — never on top of them). All values are >= 1 so
    /// every custom item draws above the base avatar (eyes/mouth at the default zIndex 0).
    static func itemPaintOrder(_ slot: ItemSlot) -> Double {
        switch slot {
        case .body: 1
        case .heldItem: 2
        case .face: 3
        case .hat: 4
        }
    }
}

/// The companion's base stack, back to front: the side-item badge, the breathing body blob, the
/// specular highlight, and the built-in accessory + clothing layers.
///
/// A pure function of the values ``CompanionView`` computed for this animation frame — it owns no
/// state and no clock — so the hero body stays one readable unit.
private struct CompanionBaseLayers: View {
    let appearance: CompanionAppearance
    /// The accessory drawn this frame: the appearance's own, or `.none` while it is taken off
    /// (glasses come off when tired, sick, sleepy or asleep — `CompanionAccessory.isWorn`).
    let accessory: CompanionAccessory
    /// The face piece drawn this frame: the appearance's own, or `.none` while it is taken off (glasses
    /// come off when tired, sick, sleepy or asleep — `CompanionFaceAccessory.isWorn`).
    let face: CompanionFaceAccessory
    /// The band the body is posed in (``CompanionView``'s `posedState`).
    let state: CompanionState
    /// The state the `.state` colour slots follow; nil wears the neutral night colour.
    let colorState: CompanionState?
    let size: CGFloat
    let breath: Double
    let petBounce: CGFloat
    let bodyColor: Color
    let settled: Bool

    var body: some View {
        ZStack {
            if appearance.sideItem != .none {
                CompanionSideItemView(
                    item: appearance.sideItem,
                    color: appearance.resolvedSideItemColor(for: colorState),
                    size: size
                )
                .offset(x: size * 0.58, y: size * 0.28)
            }

            CompanionBlobShape(style: appearance.bodyStyle, state: state, breath: breath)
                .fill(bodyColor)
                .frame(width: size, height: size)
                // Settled reads as a low relaxed slump — a touch wider than tall.
                .scaleEffect(
                    x: (settled ? 1.06 : 1) + breath * state.horizontalBreath,
                    y: (settled ? 0.94 : 1) + breath * state.verticalBreath
                )
                .offset(y: settled ? size * 0.05 : (state == .resting ? size * 0.04 : petBounce))
                .shadow(color: bodyColor.opacity(0.20), radius: size * 0.08, x: 0, y: size * 0.04)

            Ellipse()
                .fill(.white.opacity(0.16))
                .frame(width: size * 0.34, height: size * 0.22)
                .offset(x: -size * 0.12, y: -size * 0.20 + petBounce)

            CompanionAccessoryView(
                accessory: accessory,
                color: appearance.resolvedAccessoryColor(for: colorState),
                size: size
            )
            .offset(y: petBounce)

            switch face {
            case .none:
                EmptyView()
            case .glasses:
                CompanionAccessoryView(
                    accessory: .glasses,
                    color: appearance.resolvedFaceAccessoryColor(for: colorState),
                    size: size
                )
                .offset(y: petBounce)
            }

            CompanionClothingView(
                clothing: appearance.clothing,
                color: appearance.resolvedClothingColor(for: colorState),
                size: size
            )
            .offset(y: petBounce)
        }
    }
}

/// The companion's face: the optional warm blush, sympathetic brows, the eyes, and the mouth — all
/// as the resolved ``CompanionExpression`` says.
///
/// `facePetBounce` is the already-resolved vertical offset for the face (the settled pose sits
/// lower than the pet bounce), so this view never re-derives the pose.
private struct CompanionFaceLayers: View {
    let face: CompanionExpression
    let state: CompanionState
    let size: CGFloat
    let facePetBounce: CGFloat

    var body: some View {
        ZStack {
            if face.blush > 0 {
                // Warm blush cheeks. The settled pose's is a touch wider than the rest.
                let blushWidth = face.mouth == .settledLens ? size * 0.15 : size * 0.135
                HStack(spacing: size * 0.17) {
                    Ellipse()
                        .fill(Color.dustyRose.opacity(face.blush))
                        .frame(width: blushWidth, height: size * 0.072)
                    Ellipse()
                        .fill(Color.dustyRose.opacity(face.blush))
                        .frame(width: blushWidth, height: size * 0.072)
                }
                .offset(y: size * 0.02 + facePetBounce)
            }

            if face.sympatheticBrows {
                CompanionSympatheticBrows(size: size)
                    .offset(y: -size * 0.19 + facePetBounce)
            }

            HStack(spacing: size * 0.18) {
                CompanionEyeView(style: face.leftEye, size: size)
                CompanionEyeView(style: face.rightEye, size: size)
            }
            .offset(y: -size * 0.08 + facePetBounce)

            CompanionMouthView(style: face.mouth, state: state, size: size)
                .offset(y: size * 0.14 + facePetBounce)
        }
    }
}

/// The presentation-only accent layers above the companion: the frazzled set (brow furrow, steam,
/// sweat bead), the calm motes, the settled drifting "z", and every other emotion's motif.
///
/// The groups are mutually exclusive by construction — the frazzled and calm sets each require
/// their own emotion and `!settled`, and `motif` is nil while settled — so at most one renders.
private struct CompanionAccentLayers: View {
    let size: CGFloat
    let elapsed: Double
    let petBounce: CGFloat
    let showsStressAccent: Bool
    let showsCalmAccent: Bool
    let settled: Bool
    /// The emotion whose motif to draw; nil draws none.
    let motif: CompanionEmotion?

    var body: some View {
        ZStack {
            if let motif {
                CompanionEmotionMotif(emotion: motif, size: size, elapsed: elapsed)
                    .offset(y: petBounce)
                    .zIndex(5)
                    .transition(.opacity)
            }

            if showsStressAccent {
                // Frazzled / tense: a soft brow furrow, faint rising steam, and one cool
                // sweat bead that slides down and fades. Warm-neutral, never alarming.
                CompanionBrowFurrow(size: size)
                    .offset(y: -size * 0.20 + petBounce)
                    .zIndex(5)
                    .transition(.opacity)

                CompanionSteam(size: size, elapsed: elapsed)
                    .offset(x: -size * 0.02, y: -size * 0.52 + petBounce)
                    .zIndex(5)
                    .transition(.opacity)

                CompanionSweatBead(size: size, elapsed: elapsed)
                    .offset(x: size * 0.30, y: -size * 0.24 + petBounce)
                    .zIndex(6)
                    .transition(.opacity)
            }

            if showsCalmAccent {
                // Calm / settled: two soft motes drifting up beside the companion.
                CompanionMotes(size: size, elapsed: elapsed)
                    .offset(x: size * 0.36, y: -size * 0.30 + petBounce)
                    .zIndex(5)
                    .transition(.opacity)
            }

            if settled {
                // A single drifting "z" — a content, sleepy-happy beat.
                CompanionDriftingZ(size: size, elapsed: elapsed)
                    .offset(x: size * 0.34, y: -size * 0.30)
                    .zIndex(6)
                    .transition(.opacity)
            }
        }
    }
}

/// The companion's body outline in one of the four `CompanionBodyStyle` silhouettes (circle,
/// soft blob, pear, puddle).
///
/// `breath` is the animatable input: it wobbles the control points so the outline itself
/// breathes, and the low-energy states (tired/resting/sick) add a small top slump. Filled with
/// the appearance's state-resolved body color by ``CompanionView``.
struct CompanionBlobShape: Shape {
    var style: CompanionBodyStyle
    var state: CompanionState
    var breath: Double

    var animatableData: Double {
        get { breath }
        set { breath = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let wobble = CGFloat(breath) * 0.035
        let slump = state == .tired || state == .resting || state == .sick ? CGFloat(0.04) : 0
        var path = Path()

        switch style {
        case .circle:
            path.addEllipse(in: rect)
        case .softBlob:
            path.move(to: point(0.50, 0.04 + slump, rect))
            path.addCurve(to: point(0.94, 0.35, rect), control1: point(0.76 + wobble, 0.02, rect), control2: point(0.96, 0.15, rect))
            path.addCurve(to: point(0.77, 0.91, rect), control1: point(0.94, 0.62, rect), control2: point(0.96, 0.83, rect))
            path.addCurve(to: point(0.22, 0.88, rect), control1: point(0.58, 1.00, rect), control2: point(0.34, 0.98, rect))
            path.addCurve(to: point(0.07, 0.34, rect), control1: point(0.03, 0.73, rect), control2: point(0.01, 0.48, rect))
            path.addCurve(to: point(0.50, 0.04 + slump, rect), control1: point(0.14, 0.14, rect), control2: point(0.26 - wobble, 0.04, rect))
        case .pear:
            path.move(to: point(0.50, 0.02 + slump, rect))
            path.addCurve(
                to: point(0.78 + wobble, 0.34, rect),
                control1: point(0.68, 0.02 + slump, rect),
                control2: point(0.80, 0.16 + slump, rect)
            )
            path.addCurve(
                to: point(0.88, 0.72, rect),
                control1: point(0.80, 0.48, rect),
                control2: point(0.91, 0.55, rect)
            )
            path.addCurve(
                to: point(0.69, 0.93, rect),
                control1: point(0.85, 0.86, rect),
                control2: point(0.79, 0.92, rect)
            )
            path.addCurve(
                to: point(0.31, 0.93, rect),
                control1: point(0.57, 0.97, rect),
                control2: point(0.43, 0.97, rect)
            )
            path.addCurve(
                to: point(0.12, 0.72, rect),
                control1: point(0.21, 0.92, rect),
                control2: point(0.15, 0.86, rect)
            )
            path.addCurve(
                to: point(0.22 - wobble, 0.34, rect),
                control1: point(0.09, 0.55, rect),
                control2: point(0.20, 0.48, rect)
            )
            path.addCurve(
                to: point(0.50, 0.02 + slump, rect),
                control1: point(0.20, 0.16 + slump, rect),
                control2: point(0.32, 0.02 + slump, rect)
            )
        case .puddle:
            path.move(to: point(0.48, 0.13 + slump, rect))
            path.addCurve(to: point(0.93, 0.43, rect), control1: point(0.74, 0.08, rect), control2: point(0.94, 0.20, rect))
            path.addCurve(to: point(0.84, 0.78, rect), control1: point(0.94, 0.58, rect), control2: point(0.98, 0.71, rect))
            path.addCurve(to: point(0.24, 0.87, rect), control1: point(0.64, 0.95, rect), control2: point(0.38, 0.93, rect))
            path.addCurve(to: point(0.06, 0.48, rect), control1: point(0.06, 0.80, rect), control2: point(0.00, 0.63, rect))
            path.addCurve(to: point(0.48, 0.13 + slump, rect), control1: point(0.09, 0.28, rect), control2: point(0.24 - wobble, 0.13, rect))
        }

        path.closeSubpath()
        return path
    }

    private func point(_ x: CGFloat, _ y: CGFloat, _ rect: CGRect) -> CGPoint {
        CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
    }
}

/// An upward-opening crescent — the calm/settled "happy arc" eye.
///
/// Drawn as a quadratic arc so it reads as a gentle smile-shaped squint rather than a full
/// closed lid; stroked (not filled) by ``CompanionEyeView`` for the `happyArc` style.
struct CompanionHappyArcEye: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.4)
        )
        return path
    }
}

/// The settled pose's wide soft smile — a downward-opening lens (flat top, rounded bottom).
///
/// The settled pose's mouth (``CompanionMouthStyle/settledLens``) and, smaller, the playful grin —
/// completing the droopy-happy "completely content" read of the pet cooldown.
struct CompanionSettledMouth: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY + rect.height * 0.6)
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - Frazzled / tense accent parts (presentation-only)

/// The soft brow furrow: two short bars tipped up at their inner ends.
///
/// Part of the stress-tint accent set ``CompanionView`` overlays while frazzled — warm-neutral
/// ink, never harsh, so it reads as a set brow rather than a scowl.
struct CompanionBrowFurrow: View {
    var size: CGFloat

    var body: some View {
        // Two short bars tipped up at their inner ends. Matches the mockup furrow ratio
        // (~15×3 on a 116 body) and its softly-set ink (bark @ ~0.55) — a set brow, not a scowl.
        HStack(spacing: size * 0.17) {
            Capsule()
                .fill(Color.bark.opacity(0.55))
                .frame(width: size * 0.13, height: max(2, size * 0.024))
                .rotationEffect(.degrees(11))
            Capsule()
                .fill(Color.bark.opacity(0.55))
                .frame(width: size * 0.13, height: max(2, size * 0.024))
                .rotationEffect(.degrees(-11))
        }
    }
}

/// Faint rising steam: low-opacity squiggle wisps that drift up and fade on a slow loop.
///
/// A stress-tint accent driven directly off the parent's `elapsed` clock (no animation of its
/// own), so it stays in phase with the rest of the frazzle set and pauses with the timeline.
struct CompanionSteam: View {
    var size: CGFloat
    var elapsed: TimeInterval

    var body: some View {
        // A ~2.6s loop: rise a little and fade in/out. Three wisps of soft, warm-neutral steam —
        // the middle one taller — kept low-opacity (the mockup tops out around 0.55) so it reads
        // as a faint warmth off the body, never a plume.
        let t = (elapsed.truncatingRemainder(dividingBy: 2.6)) / 2.6
        let rise = -size * 0.10 * CGFloat(t)
        let fade = sin(t * .pi) * 0.55
        let line = StrokeStyle(lineWidth: max(1.4, size * 0.015), lineCap: .round)
        HStack(alignment: .bottom, spacing: size * 0.045) {
            CompanionSquiggle()
                .stroke(Color.softTaupe.opacity(0.7), style: line)
                .frame(width: size * 0.06, height: size * 0.13)
            CompanionSquiggle()
                .stroke(Color.softTaupe.opacity(0.7), style: line)
                .frame(width: size * 0.07, height: size * 0.16)
            CompanionSquiggle()
                .stroke(Color.softTaupe.opacity(0.7), style: line)
                .frame(width: size * 0.055, height: size * 0.11)
        }
        .opacity(fade)
        .offset(y: rise)
    }
}

/// One vertical S-squiggle used for the steam wisps.
///
/// A two-curve path ``CompanionSteam`` strokes at three slightly different sizes to build its
/// little cluster of rising warmth.
struct CompanionSquiggle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.midY),
            control1: CGPoint(x: rect.maxX, y: rect.maxY - rect.height * 0.18),
            control2: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.10)
        )
        path.addCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control1: CGPoint(x: rect.maxX, y: rect.midY - rect.height * 0.10),
            control2: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.18)
        )
        return path
    }
}

/// One cool sweat bead that slides down and fades on a slow loop.
///
/// The third stress-tint accent: a blue-grey ``CompanionTeardrop`` with a glint, deliberately
/// cool and dewy against the warm body — never a red-alert mark.
struct CompanionSweatBead: View {
    var size: CGFloat
    var elapsed: TimeInterval

    // A soft blue-grey teardrop, cool against the warm body — never red.
    private let beadColor = Color(red: 0.80, green: 0.87, blue: 0.88)

    var body: some View {
        let t = (elapsed.truncatingRemainder(dividingBy: 2.8)) / 2.8
        // Fade in quickly, hold, fade out as it reaches the bottom of the slide.
        let fade: Double = t < 0.18 ? t / 0.18 : (t > 0.72 ? max(0, (1 - t) / 0.28) : 1)
        let slide = size * 0.12 * CGFloat(t)
        // A cool droplet with a soft top-left glint so it reads as water catching the light —
        // gentle and dewy, never an alarm.
        CompanionTeardrop()
            .fill(beadColor)
            .frame(width: size * 0.08, height: size * 0.10)
            .overlay(alignment: .topLeading) {
                Circle()
                    .fill(.white.opacity(0.9))
                    .frame(width: size * 0.02, height: size * 0.02)
                    .offset(x: size * 0.015, y: size * 0.02)
            }
            .opacity(fade * 0.95)
            .offset(y: slide)
    }
}

/// A teardrop: a rounded droplet with a pointed top (hanging point-up like sweat).
///
/// The fill shape behind ``CompanionSweatBead``; built from two quad curves and a bottom arc so
/// it reads as water rather than a plain circle.
struct CompanionTeardrop: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + h * 0.68),
            control: CGPoint(x: rect.maxX, y: rect.minY + h * 0.32)
        )
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.minY + h * 0.68),
            radius: w * 0.5,
            startAngle: .degrees(0),
            endAngle: .degrees(180),
            clockwise: false
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY + h * 0.32)
        )
        path.closeSubpath()
        return path
    }
}

// MARK: - Calm / settled accent parts (presentation-only)

/// Two soft motes drifting up and fading — the quiet, positive counterpart to the frazzle steam.
///
/// The calm-tint accent: moss and goldenrod dots on offset phases that twinkle in scale and
/// opacity as they rise, driven off the parent's shared `elapsed` clock.
struct CompanionMotes: View {
    var size: CGFloat
    var elapsed: TimeInterval

    var body: some View {
        ZStack {
            mote(period: 3.0, phase: 0.0, dx: 0, tint: Color.moss, diameter: size * 0.05)
            mote(period: 3.0, phase: 1.1, dx: size * 0.06, tint: Color.goldenrod, diameter: size * 0.035)
        }
    }

    private func mote(period: TimeInterval, phase: TimeInterval, dx: CGFloat, tint: Color, diameter: CGFloat) -> some View {
        let t = ((elapsed + phase).truncatingRemainder(dividingBy: period)) / period
        let rise = -size * 0.16 * CGFloat(t)
        // Twinkle both the opacity and the scale (per the mockup: 0.6→1) so each mote gently
        // swells into view and settles back — a soft sparkle, not a blinking dot.
        let pulse = sin(t * .pi)
        let twinkle = 0.15 + 0.7 * pulse
        let scale = 0.6 + 0.4 * pulse
        return Circle()
            .fill(tint)
            .frame(width: diameter, height: diameter)
            .scaleEffect(scale)
            .opacity(max(0, twinkle))
            .offset(x: dx, y: rise)
    }
}

/// A single drifting "z" — rises, drifts, and fades on a slow loop.
///
/// A serif glyph with a slight rotation drift. ``CompanionView`` overlays it for the pet-cooldown
/// `settled` pose (content and sleepy-happy), and ``CompanionEmotionMotif`` draws it as the asleep
/// emotion's motif.
struct CompanionDriftingZ: View {
    var size: CGFloat
    var elapsed: TimeInterval

    var body: some View {
        let t = (elapsed.truncatingRemainder(dividingBy: 3.4)) / 3.4
        let rise = -size * 0.22 * CGFloat(t)
        let fade = sin(t * .pi)
        // Drawn into a `Canvas`, not laid out as a `Text`: the glyph is art, sized to the companion
        // rather than to the user's text size, and as a `Text` it was the one element in the
        // drawing — the accessibility audit reported it as text that ignores Dynamic Type, even
        // when hidden. A canvas leaves nothing behind to report, and "a bare render is silent"
        // (see ``CompanionView``) holds again.
        Canvas { context, canvasSize in
            let glyph = context.resolve(
                Text("z")
                    .font(.system(size: size * 0.16, weight: .semibold, design: .serif))
                    .foregroundStyle(Color.moss.opacity(0.6))
            )
            context.draw(glyph, at: CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2))
        }
        .frame(width: size * 0.22, height: size * 0.22)
        .rotationEffect(.degrees(-5 + 12 * t))
        .opacity(fade)
        .offset(y: rise)
        .accessibilityHidden(true)
    }
}

/// The built-in accessory layer (sprout, flower, glasses) from `CompanionAppearance`.
///
/// Draws the selected `CompanionAccessory` as pure vector parts positioned relative to the
/// companion's frame; distinct from the user-designed ``CompanionCustomItemLayer`` items, which
/// stack above it.
struct CompanionAccessoryView: View {
    var accessory: CompanionAccessory
    var color: Color
    var size: CGFloat

    var body: some View {
        switch accessory {
        case .none:
            EmptyView()
        case .sprout:
            VStack(spacing: -size * 0.03) {
                Capsule()
                    .fill(color)
                    .frame(width: size * 0.035, height: size * 0.18)
                HStack(spacing: -size * 0.015) {
                    Ellipse()
                        .fill(color)
                        .frame(width: size * 0.18, height: size * 0.09)
                        .rotationEffect(.degrees(-26))
                    Ellipse()
                        .fill(color)
                        .frame(width: size * 0.18, height: size * 0.09)
                        .rotationEffect(.degrees(26))
                }
            }
            .offset(y: -size * 0.55)
        case .flower:
            ZStack {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(color)
                        .frame(width: size * 0.08, height: size * 0.16)
                        .offset(y: -size * 0.08)
                        .rotationEffect(.degrees(Double(index) * 72))
                }
                Circle()
                    .fill(Color.cream)
                    .frame(width: size * 0.08, height: size * 0.08)
            }
            .offset(x: size * 0.20, y: -size * 0.44)
        case .glasses:
            HStack(spacing: size * 0.08) {
                Circle()
                    .stroke(color.opacity(0.80), lineWidth: max(2, size * 0.018))
                    .frame(width: size * 0.22, height: size * 0.16)
                Circle()
                    .stroke(color.opacity(0.80), lineWidth: max(2, size * 0.018))
                    .frame(width: size * 0.22, height: size * 0.16)
            }
            .overlay(Rectangle().fill(color.opacity(0.80)).frame(width: size * 0.10, height: max(1, size * 0.012)))
            .offset(y: -size * 0.08)
        }
    }
}

/// The built-in clothing layer (scarf, sleep cap) from `CompanionAppearance`.
///
/// Simple vector garments in the appearance's state-resolved clothing color; user-designed body
/// items are a separate ``CompanionCustomItemLayer`` and do not replace this layer.
struct CompanionClothingView: View {
    var clothing: CompanionClothing
    var color: Color
    var size: CGFloat

    var body: some View {
        switch clothing {
        case .none:
            EmptyView()
        case .scarf:
            Capsule()
                .fill(color)
                .frame(width: size * 0.54, height: size * 0.12)
                .offset(y: size * 0.24)
        case .sleepCap:
            Capsule()
                .fill(color.opacity(0.78))
                .frame(width: size * 0.46, height: size * 0.20)
                .rotationEffect(.degrees(-10))
                .offset(x: -size * 0.08, y: -size * 0.43)
        }
    }
}

/// Draws one equipped user-designed item onto the companion.
///
/// The pixel grid is rendered once to a `CGImage` via ``ItemTextureRenderer`` (cached in
/// `@State`, regenerated only when the texture changes — never inside the per-frame breath loop)
/// and placed in a slot-specific region from ``CompanionCustomItemLayer/placement(for:size:texture:)``,
/// preserving the grid's aspect ratio.
struct CompanionCustomItemLayer: View {
    var item: CustomizationItem
    var size: CGFloat
    @State private var image: CGImage?

    var body: some View {
        let placement = Self.placement(for: item.slot, size: size, texture: item.texture)
        // The sized `Color.clear` is load-bearing, not padding: `image` starts nil, and a `Group`
        // whose only child is `if let image` is EMPTY on that first pass. `Group` distributes its
        // modifiers to its children, so with no children the `.onChange` had nothing to attach to
        // and never ran — `image` stayed nil forever and equipped items were never drawn on the
        // companion anywhere in the app. Hanging the modifier on a view that always exists is what
        // makes the first render happen at all.
        Color.clear
            .frame(width: placement.width, height: placement.height)
            .overlay {
                if let image {
                    // `.medium` rather than `.none`: nearest-neighbour was what made worn items read as
                    // hard blocks — a body item is ~48 cells across ~79pt, so every cell was a visible
                    // square. Safe on alpha because the renderer writes premultipliedLast with
                    // transparent cells left at (0,0,0,0), the correct premultiplied encoding, so
                    // filtering cannot bleed black halos in from outside the art.
                    Image(decorative: image, scale: 1)
                        .interpolation(.medium)
                        .resizable()
                }
            }
            .offset(x: placement.x, y: placement.y)
            .onChange(of: item.texture, initial: true) { _, texture in
                image = ItemTextureRenderer.image(for: texture)
            }
    }

    /// Slot placement on the `size`-square companion frame. `width` is a fraction of `size`; height
    /// preserves the texture aspect ratio; `(x, y)` is the offset of the region center from the frame
    /// center. Cosmetic — tune freely.
    static func placement(for slot: ItemSlot, size: CGFloat, texture: ItemGridTexture) -> (width: CGFloat, height: CGFloat, x: CGFloat, y: CGFloat) {
        let widthFraction: CGFloat
        let center: CGPoint
        switch slot {
        case .hat:
            widthFraction = 0.52
            center = CGPoint(x: 0, y: -0.40)
        case .face:
            widthFraction = 0.56
            center = CGPoint(x: 0, y: -0.06)
        case .body:
            widthFraction = 0.60
            center = CGPoint(x: 0, y: 0.22)
        case .heldItem:
            widthFraction = 0.30
            center = CGPoint(x: 0.54, y: 0.30)
        }
        let width = size * widthFraction
        let aspect = texture.rows > 0 ? CGFloat(texture.cols) / CGFloat(texture.rows) : 1
        let height = aspect > 0 ? width / aspect : width
        return (width, height, size * center.x, size * center.y)
    }
}

/// The little badge circle beside the companion holding its chosen side item (mug, book,
/// dumbbell, water bottle — or a struck-through circle for none).
///
/// A cream disc with the item drawn in the appearance's side-item color, offset to the
/// companion's lower trailing side by ``CompanionView``.
struct CompanionSideItemView: View {
    var item: CompanionSideItem
    var color: Color
    var size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.cream)
            Circle()
                .stroke(Color.bark.opacity(0.08), lineWidth: 1)
            sideItemAsset
                .foregroundStyle(color.opacity(0.86))
        }
        .frame(width: size * 0.34, height: size * 0.34)
    }

    /// The badge's glyph size — every asset below is laid out as a fraction of it.
    private var assetSize: CGFloat { size * 0.34 }

    @ViewBuilder
    private var sideItemAsset: some View {
        switch item {
        case .none: noneGlyph
        case .mug: mugGlyph
        case .book: bookGlyph
        case .dumbbell: dumbbellGlyph
        case .waterBottle: waterBottleGlyph
        }
    }

    private var noneGlyph: some View {
        Circle()
            .stroke(color.opacity(0.72), lineWidth: max(2, size * 0.014))
            .frame(width: assetSize * 0.42, height: assetSize * 0.42)
            .overlay(
                Rectangle()
                    .fill(color.opacity(0.72))
                    .frame(width: assetSize * 0.52, height: max(2, size * 0.012))
                    .rotationEffect(.degrees(-45))
            )
    }

    private var mugGlyph: some View {
        ZStack(alignment: .trailing) {
            RoundedRectangle(cornerRadius: assetSize * 0.12, style: .continuous)
                .fill(color.opacity(0.86))
                .frame(width: assetSize * 0.42, height: assetSize * 0.44)
                .offset(x: -assetSize * 0.05)
            Circle()
                .stroke(color.opacity(0.86), lineWidth: max(2, size * 0.018))
                .frame(width: assetSize * 0.22, height: assetSize * 0.24)
                .offset(x: assetSize * 0.08)
        }
    }

    private var bookGlyph: some View {
        ZStack {
            RoundedRectangle(cornerRadius: assetSize * 0.08, style: .continuous)
                .fill(color.opacity(0.86))
                .frame(width: assetSize * 0.54, height: assetSize * 0.42)
                .rotationEffect(.degrees(-6))
            Rectangle()
                .fill(Color.cream.opacity(0.65))
                .frame(width: max(1, size * 0.010), height: assetSize * 0.32)
                .offset(x: -assetSize * 0.08)
                .rotationEffect(.degrees(-6))
        }
    }

    private var dumbbellGlyph: some View {
        HStack(spacing: assetSize * 0.05) {
            RoundedRectangle(cornerRadius: assetSize * 0.04, style: .continuous)
                .fill(color.opacity(0.86))
                .frame(width: assetSize * 0.16, height: assetSize * 0.36)
            Capsule()
                .fill(color.opacity(0.86))
                .frame(width: assetSize * 0.36, height: max(3, size * 0.030))
            RoundedRectangle(cornerRadius: assetSize * 0.04, style: .continuous)
                .fill(color.opacity(0.86))
                .frame(width: assetSize * 0.16, height: assetSize * 0.36)
        }
        .rotationEffect(.degrees(-12))
    }

    private var waterBottleGlyph: some View {
        VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: assetSize * 0.04, style: .continuous)
                .fill(color.opacity(0.86))
                .frame(width: assetSize * 0.20, height: assetSize * 0.10)
            RoundedRectangle(cornerRadius: assetSize * 0.11, style: .continuous)
                .fill(color.opacity(0.86))
                .frame(width: assetSize * 0.30, height: assetSize * 0.50)
                .overlay(
                    Capsule()
                        .fill(Color.cream.opacity(0.45))
                        .frame(width: assetSize * 0.16, height: assetSize * 0.24)
                )
        }
    }
}

/// Each colour slot resolved for a state, or for nil — the night, when the emotion hides the day
/// (``CompanionEmotion/hidesTheDay``) and a slot that follows the state wears a neutral taupe instead.
/// A custom hex or a fixed named colour is the person's own choice and says nothing about the day,
/// so those keep their colour through the night.
private extension CompanionAppearance {
    func resolvedBodyColor(for state: CompanionState?) -> Color {
        color(hex: bodyCustomColorHex, fallback: bodyColor, state: state)
    }

    func resolvedAccessoryColor(for state: CompanionState?) -> Color {
        color(hex: accessoryCustomColorHex, fallback: accessoryColor, state: state)
    }

    func resolvedFaceAccessoryColor(for state: CompanionState?) -> Color {
        color(hex: faceAccessoryCustomColorHex, fallback: faceAccessoryColor, state: state)
    }

    func resolvedClothingColor(for state: CompanionState?) -> Color {
        color(hex: clothingCustomColorHex, fallback: clothingColor, state: state)
    }

    func resolvedSideItemColor(for state: CompanionState?) -> Color {
        color(hex: sideItemCustomColorHex, fallback: sideItemColor, state: state)
    }

    private func color(hex: String?, fallback: CompanionAssetColor, state: CompanionState?) -> Color {
        if let hex, let color = Color(fernletHex: hex) {
            return color
        }
        guard let state else {
            // A fixed slot ignores the state it is handed; only `.state` needs a night colour.
            return fallback == .state ? .softTaupe : fallback.color(for: .okay)
        }
        return fallback.color(for: state)
    }
}

private extension Color {
    init?(fernletHex: String) {
        let cleaned = fernletHex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = Int(cleaned, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

/// The companion's render metrics per state: which bands droop, and the breath and mouth each one
/// draws. Internal (not private) so the emotion faces in `CompanionEmotionArt.swift` read the same
/// numbers the state face does.
extension CompanionState {
    var isLowEnergy: Bool {
        self == .tired || self == .resting || self == .sick
    }

    var animationTempo: Double {
        switch self {
        case .thriving: 1.25
        case .okay: 1.65
        case .tired: 2.35
        case .resting: 3.20
        case .sick: 2.80
        }
    }

    var horizontalBreath: CGFloat {
        switch self {
        case .thriving: 0.018
        case .okay: 0.012
        case .tired, .sick: 0.006
        case .resting: 0.003
        }
    }

    var verticalBreath: CGFloat {
        switch self {
        case .thriving: 0.026
        case .okay: 0.018
        case .tired, .sick: 0.010
        case .resting: 0.004
        }
    }

    func mouthHeight(for size: CGFloat) -> CGFloat {
        switch self {
        case .thriving: size * 0.07
        case .okay: size * 0.05
        case .tired, .sick: size * 0.025
        case .resting: size * 0.018
        }
    }
}
