import CryptoKit
import Foundation

/// Reads a coach link. It opens nothing, stores nothing and asks nothing of the network.
///
/// What comes back is still only what the link SAYS: whole and well formed. ``CoachLink/origin(among:)`` says whether it is from a coach the
/// phone knows, and for whom.
public nonisolated enum CoachLinkReader {
    /// Whether `url` has a coach link's address. It looks at nothing after the "#", so it is cheap, and a
    /// damaged link still counts.
    public static func isCoachLink(_ url: URL) -> Bool {
        CoachLinkAddress.kind(of: url) != nil
    }

    /// The link at `url`.
    ///
    /// - Parameter now: The time expiry is judged at. A link from the future opens: clocks differ.
    public static func read(_ url: URL, now: Date = Date()) throws(CoachLinkReadFailure) -> CoachLink {
        guard let kind = CoachLinkAddress.kind(of: url) else { throw .notACoachLink }
        let packed = try CoachLinkAddress.packedText(inFragment: CoachLinkAddress.fragment(of: url))
        guard let frame = CoachLinkPacking.data(from: packed) else { throw .incomplete }
        let document = try CoachLinkFrame.document(in: frame, kind: kind)
        let link = try CoachLinkDocument.link(from: document, kind: kind)
        guard now.timeIntervalSince(link.made) <= CoachLinkLimits.secondsBeforeExpiry else {
            throw .expired(kind: kind)
        }
        return link
    }

    /// A name for this exact link that says nothing of its content: the SHA-256, in lowercase hex, of its
    /// packed text without separators. The https and `fernlet://` forms of one link have the same one.
    ///
    /// A link that can't be unpacked is named by the text after its "#" as it stands.
    public static func digest(_ url: URL) -> String {
        let fragment = CoachLinkAddress.fragment(of: url)
        var named = fragment
        if fragment.hasPrefix(CoachLinkAddress.versionPrefix),
           let plain = CoachLinkPacking.unseparated(String(fragment.dropFirst(CoachLinkAddress.versionPrefix.count))) {
            named = plain
        }
        let digits = Array("0123456789abcdef")
        return String(SHA256.hash(data: Data(named.utf8)).flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] })
    }
}
