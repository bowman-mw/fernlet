import AVFoundation
import Combine
import FernletExerciseArt
import FernletLook
import FernletUI
import SwiftUI

/// A coach's video or a clip, framed, with its first picture until it is started and a play button on it.
///
/// It never starts by itself. It stops when it leaves the screen and when the app leaves the front; a page that may not show it any
/// more takes it away, which stops it too. There is no way on from here: no share, no save, no other screen, no picture in picture.
struct CoachVideoPlayerView: View {
    let entry: CoachKeptFile
    let vault: CoachFileVault
    /// What VoiceOver calls it.
    let label: String
    /// The video can't be read, so the page shows something else.
    var onUnreadable: () -> Void = {}
    @State private var playback: CoachVideoPlayback?
    @Environment(\.scenePhase) private var scenePhase

    /// Its shape until the first picture says better.
    private static let usualShape: CGFloat = 4 / 3
    /// The tallest it gets, so that a film shot upright leaves room for the page.
    private static let mostHeight: CGFloat = 420

    private var shape: CGFloat {
        guard let still = playback?.still, still.height > 0 else { return Self.usualShape }
        return CGFloat(still.width) / CGFloat(still.height)
    }

    var body: some View {
        let isPlaying = playback?.isPlaying ?? false
        CoachVideoPicture(playback: playback)
            .aspectRatio(shape, contentMode: .fit)
            .frame(maxHeight: Self.mostHeight)
            .overlay(alignment: .bottomLeading) { CoachVideoButtonMark(isPlaying: isPlaying).padding(12) }
            .modifier(CoachVideoFrame())
            .contentShape(Rectangle())
            .onTapGesture { playback?.toggle() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: label))
            .accessibilityAddTraits(.startsMediaSession)
            .modifier(ExerciseDemonstrationPauseAccess(pausable: true, isPaused: !isPlaying) { playback?.toggle() })
            .accessibilityIdentifier("coach.video")
            .frame(maxWidth: .infinity)
            .task(id: entry) { await open() }
            .onDisappear { close() }
            .onChange(of: scenePhase) { _, phase in if phase != .active { playback?.pause() } }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayer.rateDidChangeNotification).receive(on: DispatchQueue.main)) { note in
                guard let player = note.object as? AVPlayer, player === playback?.player else { return }
                playback?.rateChanged()
            }
    }

    private func open() async {
        close()
        guard let made = CoachVideoPlayback(entry: entry, vault: vault) else { return onUnreadable() }
        playback = made
        if await !made.prepare() { onUnreadable() }
    }

    private func close() {
        playback?.close()
        playback = nil
    }
}

/// The video's first picture, then the video.
private struct CoachVideoPicture: View {
    let playback: CoachVideoPlayback?

    var body: some View {
        ZStack {
            WorldPalette.paperShade
            if let playback, playback.hasBegun {
                CoachVideoLayer(player: playback.player)
            } else if let still = playback?.still {
                Image(decorative: still, scale: 1).resizable().scaledToFit()
            }
        }
    }
}

/// The square button drawn on a video: a triangle, or two bars while it plays. The whole picture is what one taps.
private struct CoachVideoButtonMark: View {
    let isPlaying: Bool

    var body: some View {
        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(WorldPalette.bark)
            .frame(width: 44, height: 44)
            .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
    }
}

/// The ink frame around a coach's video, or the drawing in its place.
struct CoachVideoFrame: ViewModifier {
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        content.clipShape(shape).overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
    }
}

/// A player's picture and nothing else: the system's own player view would bring AirPlay and picture in picture.
private struct CoachVideoLayer: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> Canvas {
        let view = Canvas()
        view.playerLayer?.videoGravity = .resizeAspect
        view.playerLayer?.player = player
        return view
    }

    func updateUIView(_ view: Canvas, context: Context) { view.playerLayer?.player = player }

    static func dismantleUIView(_ view: Canvas, coordinator: ()) { view.playerLayer?.player = nil }

    /// A view whose layer is the player's.
    final class Canvas: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
    }
}
