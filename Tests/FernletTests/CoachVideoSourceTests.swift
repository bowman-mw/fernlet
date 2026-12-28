import AVFoundation
@testable import FernletCoachPairing
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Fernlet

/// A sealed video, read by the system's own movie code through ``CoachVideoSource``.
@MainActor
@Suite(.serialized) struct CoachVideoSourceTests {
    private let bench = CoachFileBench()

    /// A real movie of several pieces, sealed, and its entry.
    private func kept(_ movie: Data) throws -> (entry: CoachKeptFile, vault: CoachFileVault) {
        let vault = bench.vault()
        try bench.save(movie, as: try CoachFileBench.file(movie), in: vault)
        return (try #require(try vault.files().first), vault)
    }

    @Test("The system reads the whole movie by ranges: its length, its size, and a picture from its end", arguments: [AVFileType.mp4, .mov])
    func ranges(_ type: AVFileType) async throws {
        let movie = try await CoachTestMovie.data(type: type)
        try #require(movie.count > 2 * HandOverFile.pieceBytes, "it has to need more than one piece: \(movie.count)")
        #expect(CoachVideoSource.type(ofMovie: movie) == (type == .mov ? .quickTimeMovie : .mpeg4Movie))
        let (entry, vault) = try kept(movie), source = CoachVideoSource(entry: entry, vault: vault), asset = try #require(source.asset())
        #expect(asset.url.scheme == CoachVideoSource.scheme)
        #expect(try await asset.load(.duration).seconds == 2)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(try await track.load(.naturalSize) == CGSize(width: 480, height: 480))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        #expect(try await generator.image(at: CMTime(value: 55, timescale: 30)).image.width == 480)
        #expect(try bench.stored().count == 2, "the sealed file and the list, and no plain movie")
        source.close()
    }

    @Test("Any range gives the movie's own bytes, also over the seam of two pieces and past the end")
    func bytes() throws {
        let content = CoachFileBench.bytes(2 * HandOverFile.pieceBytes + 500), (entry, vault) = try kept(content)
        let source = CoachVideoSource(entry: entry, vault: vault), seam = HandOverFile.pieceBytes
        for range in [0..<2, 5..<90, seam - 3..<seam + 4, 0..<content.count, content.count - 1..<content.count, content.count - 5..<content.count + 80] {
            #expect(try source.read(range) == content[range.clamped(to: 0..<content.count)])
        }
        #expect(throws: CoachFileProblem.damaged) { try source.read(content.count..<content.count + 1) }
    }

    @Test("A movie that was changed on the disk, or deleted, isn't shown")
    func damaged() async throws {
        let (entry, vault) = try kept(try await CoachTestMovie.data(frames: 5))
        try vault.reset()
        let playback = try #require(CoachVideoPlayback(entry: entry, vault: vault))
        #expect(await !playback.prepare() && playback.still == nil)
        playback.close()
    }

    @Test("Nothing plays by itself, the sound is set before the first sound, and it stays on this phone")
    func playback() async throws {
        let (entry, vault) = try kept(try await CoachTestMovie.data(frames: 30))
        var readied = 0
        let playback = try #require(CoachVideoPlayback(entry: entry, vault: vault) { readied += 1 })
        #expect(await playback.prepare() && playback.still?.width == 480)
        #expect(!playback.isPlaying && !playback.hasBegun && playback.player.rate == 0 && readied == 0)
        #expect(!playback.player.allowsExternalPlayback && playback.player.audiovisualBackgroundPlaybackPolicy == .pauses)
        playback.toggle()
        #expect(playback.isPlaying && playback.hasBegun && readied == 1 && playback.player.rate == 1)
        playback.toggle()
        #expect(!playback.isPlaying && playback.player.rate == 0)
        playback.close()
        #expect(playback.player.currentItem == nil)
        let refused = try #require(CoachVideoPlayback(entry: entry, vault: vault) { throw CoachFileProblem.unavailable })
        refused.toggle()
        #expect(!refused.isPlaying && refused.player.rate == 0, "better no video than the person's music stopped")
        refused.close()
    }

    @Test("Clips and videos have no way out of the app")
    func noWayOut() throws {
        for name in ["CoachVideoPlayerView", "CoachVideoPlayback", "CoachVideoSource"] {
            let source = try RepoRoot.source("App/Fernlet/Coaches/Files/\(name).swift")
            for word in ["AVPlayerViewController", "AVPictureInPicture", "AVRoutePicker", "ShareLink", "UIActivity", ".write(to", "import AVKit"] {
                #expect(!source.contains(word), "\(name) has \(word)")
            }
        }
    }
}
