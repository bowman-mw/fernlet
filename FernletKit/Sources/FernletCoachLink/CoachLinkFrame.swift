import CryptoKit
import FernletExchange
import Foundation

/// The bytes a link's packed text decodes to:
///
///     [0x43 "C"] [frame version 0x01] [kind: 0x50 plan, 0x52 recipe] [document length: UInt16, big-endian]
///     [first 4 bytes of the document's SHA-256] [raw DEFLATE of the document]
///
/// The checksum catches a link that was cut or changed on the way. It proves nothing about who made it.
/// It is over the document, so the few spare bits at the end of the DEFLATE stream can differ and the same
/// document still opens: compare links by ``CoachLink/id`` as well as by ``CoachLinkReader/digest(_:)``.
///
/// The inflate is bounded as `ExchangeMessageWireV2` bounds it, with the same code: the declared length is
/// held to ``CoachLinkLimits/maxDocumentBytes`` before a byte is inflated, is then the inflater's ceiling,
/// and has to be met exactly.
nonisolated enum CoachLinkFrame {
    static let magic: UInt8 = 0x43
    static let version: UInt8 = 1
    static let headerByteCount = 9
    private static let checksumByteCount = 4

    /// `document` framed. The caller has checked that its length fits ``CoachLinkLimits/maxDocumentBytes``
    /// or refuses the result.
    static func bytes(document: Data, kind: CoachLinkKind) throws -> Data {
        let body = try ExchangeMessageWireV2.deflate(document)
        var frame = Data(capacity: headerByteCount + body.count)
        frame.append(contentsOf: [
            magic, version, kind.frameByte,
            UInt8(truncatingIfNeeded: document.count >> 8), UInt8(truncatingIfNeeded: document.count)
        ])
        frame.append(contentsOf: checksum(document))
        frame.append(body)
        return frame
    }

    /// The document in `frame`, which has to be of `kind`, the kind its address names.
    static func document(in frame: Data, kind: CoachLinkKind) throws(CoachLinkReadFailure) -> Data {
        let bytes = [UInt8](frame)
        guard bytes.count >= 2, bytes[0] == magic, bytes[1] >= version else { throw .incomplete }
        guard bytes[1] == version else { throw .needsUpdate }
        guard bytes.count > headerByteCount, bytes[2] == kind.frameByte else { throw .incomplete }
        let declared = Int(bytes[3]) << 8 | Int(bytes[4])
        guard declared > 0, declared <= CoachLinkLimits.maxDocumentBytes else { throw .incomplete }
        let document: Data
        do {
            document = try ExchangeMessageWireV2.inflate(Data(bytes[headerByteCount...]), limit: declared)
        } catch {
            throw .incomplete
        }
        guard document.count == declared,
              checksum(document) == Array(bytes[(headerByteCount - checksumByteCount)..<headerByteCount]) else {
            throw .incomplete
        }
        return document
    }

    /// The first four bytes of the document's SHA-256.
    private static func checksum(_ document: Data) -> [UInt8] {
        Array(SHA256.hash(data: document).prefix(checksumByteCount))
    }
}
