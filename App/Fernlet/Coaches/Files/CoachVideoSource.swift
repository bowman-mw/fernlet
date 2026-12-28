import AVFoundation
import FernletCoachPairing
import FernletFoundation
import Foundation
import UniformTypeIdentifiers

/// Gives `AVFoundation` the bytes of a coach's sealed video, opened piece by piece in memory. The video is never a plain file on the disk.
///
/// An asset with a scheme of its own has no other way to its bytes, so the system asks here for the ranges it wants. Every request is
/// answered on ``queue``, one piece at a time, so one that is cancelled stops after the piece it is at.
///
/// `@unchecked Sendable`: `open`, `kept` and `isClosed` are only touched on ``queue``, which is where the system calls the delegate too.
nonisolated final class CoachVideoSource: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    /// No other app and no other loader knows this scheme.
    static let scheme = "fernlet-coach-video"

    private let entry: CoachKeptFile
    private let vault: CoachFileVault
    private let queue = DispatchQueue(label: "com.fernlet.coach-video", qos: .userInitiated)
    /// The requests still to be answered, each with the place its next byte is at.
    private var open: [ObjectIdentifier: (request: AVAssetResourceLoadingRequest, next: Int)] = [:]
    /// The piece opened last: the system asks for many small ranges beside each other.
    private var kept: (offset: Int, bytes: Data)?
    private var isClosed = false

    init(entry: CoachKeptFile, vault: CoachFileVault) {
        self.entry = entry
        self.vault = vault
    }

    /// An asset that reads through this source. It holds the source weakly, so whoever plays it keeps both. Nil when there is no such address.
    func asset() -> AVURLAsset? {
        var address = URLComponents()
        address.scheme = Self.scheme
        address.host = entry.blob.uuidString
        guard let url = address.url else { return nil }
        let asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    /// Ends every request and answers no other. What was opened is let go.
    func close() {
        queue.async { [self] in
            isClosed = true
            kept = nil
            for (request, _) in open.values { request.finishLoading(with: CoachFileProblem.gone) }
            open = [:]
        }
    }

    // MARK: The bytes

    /// The bytes from `offset` to the end of the piece it is in, or to `end` if that comes first. On ``queue`` only.
    private func bytes(from offset: Int, to end: Int) throws -> Data {
        let start = offset - offset % HandOverFile.pieceBytes
        if kept?.offset != start { kept = (start, try vault.piece(of: entry, at: start)) }
        guard let piece = kept?.bytes else { throw CoachFileProblem.damaged }
        let part = piece.dropFirst(offset - start).prefix(max(0, end - offset))
        guard !part.isEmpty else { throw CoachFileProblem.damaged }
        return Data(part)
    }

    /// The bytes in `range`, as far as the file goes. A request is answered piece by piece instead; this is how a test reads them.
    func read(_ range: Range<Int>) throws -> Data {
        try queue.sync {
            var all = Data()
            let end = min(range.upperBound, entry.bytes)
            repeat { all.append(try bytes(from: range.lowerBound + all.count, to: end)) } while range.lowerBound + all.count < end
            return all
        }
    }

    /// What kind of movie starts with `head`, by its `ftyp` brand: a QuickTime movie, or else MPEG-4.
    static func type(ofMovie head: Data) -> UTType {
        let isQuickTime = head.dropFirst(4).prefix(8).elementsEqual(Data("ftypqt  ".utf8))
        return isQuickTime ? .quickTimeMovie : .mpeg4Movie
    }

    private func describe(_ request: AVAssetResourceLoadingContentInformationRequest) throws {
        request.contentType = Self.type(ofMovie: try bytes(from: 0, to: min(12, entry.bytes))).identifier
        request.contentLength = Int64(entry.bytes)
        request.isByteRangeAccessSupported = true
    }

    /// Where a request for bytes ends: the length it names, or the end of the file.
    private func end(of data: AVAssetResourceLoadingDataRequest) -> Int {
        if data.requestsAllDataToEndOfResource { return entry.bytes }
        return min(entry.bytes, Int(data.requestedOffset) + data.requestedLength)
    }

    /// Answers one piece of a request, and comes back for the next until it is done or cancelled.
    private func goOn(with id: ObjectIdentifier) {
        guard let (request, next) = open[id] else { return }
        guard !request.isCancelled, let data = request.dataRequest, next < end(of: data) else {
            open[id] = nil
            if !request.isCancelled { request.finishLoading() }
            return
        }
        do {
            let part = try bytes(from: next, to: end(of: data))
            data.respond(with: part)
            open[id] = (request, next + part.count)
            queue.async { [self] in goOn(with: id) }
        } catch {
            open[id] = nil
            FernletAuditLog.log("coach.video.unreadable")
            request.finishLoading(with: error)
        }
    }

    // MARK: AVAssetResourceLoaderDelegate

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        guard !isClosed, loadingRequest.request.url?.scheme == Self.scheme else { return false }
        do {
            if let asked = loadingRequest.contentInformationRequest { try describe(asked) }
        } catch {
            FernletAuditLog.log("coach.video.unreadable")
            loadingRequest.finishLoading(with: error)
            return true
        }
        let id = ObjectIdentifier(loadingRequest)
        open[id] = (loadingRequest, Int(loadingRequest.dataRequest?.requestedOffset ?? 0))
        queue.async { [self] in goOn(with: id) }
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        open[ObjectIdentifier(loadingRequest)] = nil
    }
}
