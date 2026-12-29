import FernletExchange
import Foundation

/// Bytes to the text after `v1.` and back: unpadded base64url with a "_" put in after every
/// ``CoachLinkLimits/charactersBetweenSeparators`` characters, never after the last ones.
///
/// "_" is also one of base64url's own characters, so a separator is known by its PLACE (64, 129, 194, …),
/// never by what it is. A text with anything else at one of those places has lost or gained a character.
nonisolated enum CoachLinkPacking {
    private static let separator = UInt8(ascii: "_")
    /// One run of characters and the separator after it.
    private static let stride = CoachLinkLimits.charactersBetweenSeparators + 1

    /// `data` as a link writes it.
    static func text(for data: Data) -> String {
        separated(ExchangeMessageWireV2.base64URLEncoded(data))
    }

    /// The bytes of `text`, or nil when it is not exactly what ``text(for:)`` writes: a wrong separator, a
    /// character outside the alphabet, or a second spelling of the same bytes.
    static func data(from text: String) -> Data? {
        guard let plain = unseparated(text) else { return nil }
        do {
            let data = try ExchangeMessageWireV2.base64URLDecoded(plain)
            return ExchangeMessageWireV2.base64URLEncoded(data) == plain ? data : nil
        } catch {
            return nil
        }
    }

    /// `plain` with its separators put in.
    static func separated(_ plain: String) -> String {
        var out: [UInt8] = []
        for (place, byte) in plain.utf8.enumerated() {
            if place > 0, place.isMultiple(of: CoachLinkLimits.charactersBetweenSeparators) { out.append(separator) }
            out.append(byte)
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// `text` without its separators, or nil when one is missing, wrong or left at the end.
    static func unseparated(_ text: String) -> String? {
        let bytes = Array(text.utf8.prefix(CoachLinkLimits.maxReadablePackedCharacters + 1))
        guard !bytes.isEmpty, bytes.count <= CoachLinkLimits.maxReadablePackedCharacters,
              !bytes.count.isMultiple(of: stride) else { return nil }
        var out: [UInt8] = []
        for (place, byte) in bytes.enumerated() {
            if place % stride == stride - 1 {
                guard byte == separator else { return nil }
            } else {
                out.append(byte)
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}
