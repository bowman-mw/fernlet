import AVFoundation
import FernletFoundation
import FernletUI
import Foundation

/// One coach's video being shown: its first picture, and its player.
@MainActor @Observable
final class CoachVideoPlayback {
    /// Plays here and nowhere else: not on another screen, and not once the app has left the front.
    let player: AVPlayer
    /// The first picture, made in memory.
    private(set) var still: CGImage?
    private(set) var isPlaying = false
    /// It was started once, so the player's own picture stands in the still's place.
    private(set) var hasBegun = false

    private let asset: AVURLAsset
    private let source: CoachVideoSource
    /// Puts the audio session on the app's one category. A test gives its own.
    private let readySound: () throws -> Void
    /// The longest side of the first picture, in pixels.
    private nonisolated static let mostPixels = 1_280

    /// Nil when there is no way to the file's bytes.
    init?(entry: CoachKeptFile, vault: CoachFileVault, readySound: (() throws -> Void)? = nil) {
        source = CoachVideoSource(entry: entry, vault: vault)
        guard let asset = source.asset() else { return nil }
        self.asset = asset
        self.readySound = readySound ?? Self.useAmbientSound
        player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        player.allowsExternalPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .pauses
        player.actionAtItemEnd = .pause
    }

    /// Fernlet's sound mixes with the person's music, and goes quiet with the ringer.
    private static func useAmbientSound() throws {
        try AVAudioSession.sharedInstance().setCategory(FernletSpeechAudioPolicy.category, mode: FernletSpeechAudioPolicy.mode,
                                                        options: FernletSpeechAudioPolicy.options)
    }

    /// Makes the first picture. False when the video can't be read.
    func prepare() async -> Bool {
        guard still == nil else { return true }
        do {
            still = try await Self.firstPicture(of: asset)
            return true
        } catch is CancellationError {
            return true
        } catch {
            FernletAuditLog.log("coach.video.noPicture")
            return Task.isCancelled
        }
    }

    private nonisolated static func firstPicture(of asset: AVURLAsset) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: mostPixels, height: mostPixels)
        return try await generator.image(at: .zero).image
    }

    /// Plays, or stops where it is. Only ever a tap's doing: nothing plays by itself.
    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    private func play() {
        do {
            // Without this the player would silence the person's music.
            try readySound()
        } catch {
            FernletAuditLog.log("coach.video.soundRefused")
            return
        }
        if let item = player.currentItem, item.duration.isNumeric, item.currentTime() >= item.duration { player.seek(to: .zero) }
        hasBegun = true
        isPlaying = true
        player.play()
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    /// The player changed its speed by itself: it came to the end, or a call took the sound.
    func rateChanged() { isPlaying = player.rate != 0 }

    /// Stops for good and lets go of everything that was opened.
    func close() {
        pause()
        player.replaceCurrentItem(with: nil)
        asset.cancelLoading()
        source.close()
    }
}
