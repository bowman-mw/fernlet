//
//  ExerciseDemonstrationView.swift
//  Fernlet
//
//  Draws the how-to sheet's demonstration (comparison report idea 8) when the exercise has no approved
//  animation (a custom exercise): a bundled GIF played a frame at a time with ImageIO, a still
//  illustration or frozen first frame, or the placeholder tile. Frames are decoded downsampled to the
//  drawn size, one at a time, so a long GIF never sits in memory whole. Playback stops when the tile
//  scrolls out of view, the app leaves the foreground or the sheet closes, and a tap pauses a loop on
//  the frame it shows (WCAG 2.2.2; tracker row C1), with a small pause or play mark in the corner so
//  the tap is discoverable. The owner's approved animations (r12) draw in `ExerciseAnimationTile.swift`,
//  which shares this file's layout,
//  spoken name, pause words, pause access and corner mark from `FernletExerciseArt`
//  (`ExerciseDemonstrationChrome.swift`).
//

import SwiftUI
import ImageIO
import FernletDomainModel
import FernletExerciseArt
import FernletUI

/// One bundled demonstration file drawn as a square tile: a looping animation or a still.
///
/// VoiceOver reads it as one image, "Demonstration of <display name>"; the numbered cues below it
/// are the description an animation cannot give. It ignores Smart Invert, like a photo. The loop
/// runs only while the tile is on screen, the app is in the foreground and the person has not paused
/// it: `.task` is cancelled when the sheet closes, and the playback key changes (ending the loop)
/// when the tile scrolls out of view, the scene leaves `.active` or a tap pauses it.
///
/// **Pausing (WCAG 2.2.2, tracker row C1).** A tap on a looping tile pauses it on the frame it
/// shows and a second tap carries on from that frame; a small pause or play mark in the corner
/// (`ExerciseDemonstrationPauseBadge`) says the tap is there. VoiceOver keeps the one image
/// element and gains a value ("Playing" or "Paused") and an action ("Pause" or "Play"), which a
/// double-tap also performs; Voice Control answers to "Pause" or "Play" and "Demonstration" (rule
/// A9). A still, the Reduce Motion picture or the placeholder has nothing to pause and shows none
/// of it.
struct ExerciseDemonstrationMedia: View {
    let fileName: String
    let animates: Bool
    /// The frozen catalog name; the spoken label draws its display name.
    let exerciseName: String
    /// The tile's side, from `ExerciseDemonstrationLayout/side(forVisibleHeight:)`.
    let side: CGFloat

    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    /// The frame on screen; nil until the first decode.
    @State private var currentFrame: CGImage?
    /// Which frame ``currentFrame`` is, so a pause, a scroll away or a trip to the background holds
    /// it and the next playback carries on from it.
    @State private var frameIndex = 0
    @State private var isOnScreen = true
    /// The person paused the loop: a tap on the tile, or the Pause action.
    @State private var isPaused = false

    /// "Demonstration of Bulgarian split squat": three spoken words around the drawn name.
    private var spokenName: Text {
        ExerciseDemonstrationSpokenName.text(for: exerciseName)
    }

    private var playback: ExerciseDemonstrationPlayback {
        ExerciseDemonstrationPlayback(
            fileName: fileName,
            loops: ExerciseDemonstrationPlayback.loops(
                animates: animates, isOnScreen: isOnScreen, isActive: scenePhase == .active, isPaused: isPaused),
            maxPixelSize: Int((ExerciseDemonstrationLayout.maxSide * displayScale).rounded(.up))
        )
    }

    var body: some View {
        ZStack {
            Color.cream
            if let currentFrame {
                Image(decorative: currentFrame, scale: displayScale)
                    .resizable()
                    .scaledToFit()
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .overlay(alignment: .bottomTrailing) {
            if animates {
                ExerciseDemonstrationPauseBadge(isPaused: isPaused)
            }
        }
        .frame(maxWidth: side)
        .clipShape(RoundedRectangle(cornerRadius: ExerciseDemonstrationLayout.cornerRadius))
        .contentShape(RoundedRectangle(cornerRadius: ExerciseDemonstrationLayout.cornerRadius))
        .onTapGesture { togglePause() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenName)
        .accessibilityAddTraits(.isImage)
        .modifier(ExerciseDemonstrationPauseAccess(pausable: animates, isPaused: isPaused, toggle: togglePause))
        .accessibilityIgnoresInvertColors()
        .frame(maxWidth: .infinity)
        .onScrollVisibilityChange(threshold: 0.1) { isOnScreen = $0 }
        .task(id: playback) { await play(playback) }
    }

    /// Pauses a looping demonstration, or plays it again. A still has nothing to pause.
    private func togglePause() {
        guard animates else { return }
        isPaused.toggle()
    }

    /// Draws the frame the last playback stopped on (the first, for a still), then, for a looping
    /// playback, each next frame after the current one's delay until the task is cancelled or
    /// ``ExerciseDemonstrationFrames/maxTicks`` frames have shown.
    private func play(_ playback: ExerciseDemonstrationPlayback) async {
        guard let url = ExerciseDemonstrationLibrary.url(for: playback.fileName),
              let frames = ExerciseDemonstrationFrames(url: url, maxPixelSize: playback.maxPixelSize) else {
            currentFrame = nil
            return
        }
        var index = ExerciseDemonstrationPlayback.startFrame(saved: frameIndex, count: frames.count, animates: animates)
        show(frames, at: index)
        guard playback.loops, frames.count > 1 else { return }
        // Bounded by maxTicks (Power of 10 rule 2); cancellation ends it far sooner in practice.
        for _ in 1...ExerciseDemonstrationFrames.maxTicks {
            do {
                try await Task.sleep(for: .seconds(frames.delay(at: index)))
            } catch {
                // Cancelled: the sheet closed, the tile left the screen, it was paused, or the
                // playback changed. The frame on screen stays, and so does its index.
                return
            }
            index = (index + 1) % frames.count
            show(frames, at: index)
        }
    }

    /// Puts frame `index` on screen and remembers which it is.
    private func show(_ frames: ExerciseDemonstrationFrames, at index: Int) {
        currentFrame = frames.image(at: index)
        frameIndex = index
    }
}

/// What a demonstration tile is playing, as its `.task` identity: a change restarts playback.
struct ExerciseDemonstrationPlayback: Equatable {
    let fileName: String
    /// Animate in a loop; false holds one frame (a still, Reduce Motion, off screen, in the
    /// background, or paused).
    let loops: Bool
    /// The longest side, in pixels, frames are decoded at.
    let maxPixelSize: Int

    /// Whether a tile loops: an animation that is on screen, in an active scene, and not paused by
    /// the person. Anything else holds the frame on screen.
    static func loops(animates: Bool, isOnScreen: Bool, isActive: Bool, isPaused: Bool) -> Bool {
        animates && isOnScreen && isActive && !isPaused
    }

    /// The frame a playback starts on: for an animation, the one the last playback stopped on
    /// (`saved`), wrapped into this file's `count` frames, so a pause holds its frame and play carries
    /// on from it; for a still (Reduce Motion's frozen first frame included), always the first.
    static func startFrame(saved: Int, count: Int, animates: Bool) -> Int {
        guard animates, count > 0, saved > 0 else { return 0 }
        return saved % count
    }
}

/// One bundled image file, decoded a frame at a time at a bounded pixel size with ImageIO.
///
/// A thumbnail decode per frame keeps memory to one display-sized bitmap however long the GIF is;
/// ImageIO composites each GIF frame over its predecessors itself. Frame delays follow the GIF's own
/// timing, with the browsers' rule for a near-zero delay.
struct ExerciseDemonstrationFrames {
    /// Frames played per file; a longer GIF loops its first `maxFrames`.
    static let maxFrames = 600
    /// Frames shown per playback before it rests on the current one (about half an hour at the
    /// GIFs' usual 10 to 20 frames a second).
    static let maxTicks = 36_000
    /// A frame's delay when the file gives none, or one under 11 ms (drawn at 100 ms, as browsers do).
    static let defaultDelay = 0.1
    /// The longest a single frame is held.
    static let maxDelay = 5.0

    let count: Int
    private let source: CGImageSource
    private let maxPixelSize: Int
    private let delays: [Double]

    init?(url: URL, maxPixelSize: Int) {
        guard maxPixelSize > 0,
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let frameCount = min(CGImageSourceGetCount(source), Self.maxFrames)
        guard frameCount > 0 else { return nil }
        self.source = source
        self.count = frameCount
        self.maxPixelSize = maxPixelSize
        self.delays = (0..<frameCount).map { Self.frameDelay(source, at: $0) }
    }

    /// Frame `index`, decoded with its longest side at most `maxPixelSize` pixels.
    func image(at index: Int) -> CGImage? {
        guard (0..<count).contains(index) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
    }

    /// How long frame `index` shows, in seconds.
    func delay(at index: Int) -> Double {
        guard delays.indices.contains(index) else { return Self.defaultDelay }
        return delays[index]
    }

    /// The GIF delay ImageIO reports for frame `index`, clamped; a non-GIF frame gets the default.
    private static func frameDelay(_ source: CGImageSource, at index: Int) -> Double {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
              let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any] else {
            return defaultDelay
        }
        let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double
        return clampedDelay(unclamped ?? (gif[kCGImagePropertyGIFDelayTime] as? Double) ?? defaultDelay)
    }

    /// `seconds` held between 11 ms (anything shorter is drawn at ``defaultDelay``) and ``maxDelay``.
    static func clampedDelay(_ seconds: Double) -> Double {
        guard seconds.isFinite, seconds >= 0.011 else { return defaultDelay }
        return min(seconds, maxDelay)
    }
}

/// The tile shown when this build carries no demonstration for the exercise: a stand-in picture the
/// size and shape of the real one. It's a blank cream square with the equipment glyph, small and muted,
/// over a framed text box holding the exercise's drawn name, in light and dark. A bundled
/// fallback file would replace it; no build carries one.
///
/// Decorative, so VoiceOver skips it: the heading above already names the exercise and the facts below
/// name the equipment. It says nothing about media to come. Its name is the heading's copy, so its type
/// stops growing at the first accessibility size and shrinks to fit rather than overflow the square.
/// The heading grows without limit.
struct ExerciseDemonstrationPlaceholder: View {
    /// The frozen catalog name; the box draws its display name.
    let exerciseName: String
    let target: ExerciseTarget?
    /// The tile's side, from `ExerciseDemonstrationLayout/side(forVisibleHeight:)`.
    let side: CGFloat

    /// World build (`b3-howto`): a framed tile, the equipment glyph in ink, the name in a framed box.
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        ZStack {
            look?.raised ?? Color.cream
            VStack(spacing: 14) {
                EquipmentGlyph(item: Self.glyph(for: target), size: ExerciseDemonstrationLayout.glyphSize)
                    .foregroundStyle(look?.text ?? Color.softTaupe)
                Text(verbatim: ExerciseHowToCatalog.displayName(for: exerciseName))
                    .font(look == nil ? .fernlet(.headerMedium) : MoveFont.rowTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(look?.paper ?? Color.parchment, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(look?.ink ?? Color.softTaupe, lineWidth: look == nil ? 1 : FernletFramedLook.frameWidth))
            }
            .padding(20)
        }
        .modifier(ExerciseDemonstrationPlaceholderShape(isFramed: look != nil, side: side))
        .overlay {
            if let look {
                RoundedRectangle(cornerRadius: ExerciseDemonstrationLayout.cornerRadius)
                    .strokeBorder(look.ink, lineWidth: 3)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: ExerciseDemonstrationLayout.cornerRadius))
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    /// The glyph for an exercise: the tool it is done with, or for a bodyweight move the one piece of
    /// gear it needs (a pull-up bar), else a mat. A machine draws its own glyph when one is drawn
    /// (the leg press, the Smith machine), else the seated-machine glyph.
    static func glyph(for target: ExerciseTarget?) -> GymEquipment {
        guard let target else { return .yogaMat }
        switch target.equipment {
        case .barbell: return .barbell
        case .dumbbell: return .dumbbells
        case .kettlebell: return .kettlebells
        case .band: return .resistanceBands
        case .bench: return .weightBench
        case .cable: return .cableMachine
        case .machine: return drawnGear(target) ?? .chestPress
        case .cardio: return drawnGear(target) ?? .treadmill
        case .bodyweight, .none: return drawnGear(target) ?? .yogaMat
        }
    }

    /// The first piece of gear the exercise names that has a drawn glyph.
    private static func drawnGear(_ target: ExerciseTarget) -> GymEquipment? {
        target.requiredGear.first { EquipmentIconLibrary.equipment[$0] != nil }
    }
}

/// The placeholder tile's shape: today's square the size of a real demonstration, or under the World look
/// (`b3-howto` draft 2) a full-width card no taller than the kit's, so the steps and the run's footer
/// stay in view. A real demonstration keeps its square either way.
private struct ExerciseDemonstrationPlaceholderShape: ViewModifier {
    let isFramed: Bool
    let side: CGFloat
    /// The kit's card height in points.
    private static let framedHeight: CGFloat = 168

    func body(content: Content) -> some View {
        if isFramed {
            content
                .frame(maxWidth: .infinity)
                .frame(height: min(side, Self.framedHeight))
        } else {
            content
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: side)
        }
    }
}
