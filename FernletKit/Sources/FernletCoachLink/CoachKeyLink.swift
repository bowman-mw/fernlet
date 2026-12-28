import FernletCoachPairing
import Foundation

/// The address a `NewKeyNotice` goes by: `https://fernlet.com/coach-key/#v1.…`, or the same after Fernlet's own scheme. It is packed as a coach link is, and
/// everything is after the "#" here too.
///
/// It isn't a ``CoachLink``: a Fernlet from before it doesn't open it, and ``CoachLinkReader`` says that it is none.
public nonisolated enum CoachKeyLink {
    /// Its path segment on the website, and its host under the app's own scheme. FROZEN.
    static let pathName = "coach-key"

    /// Nil only if it wouldn't be found whole in a message.
    public static func url(for notice: NewKeyNotice) -> URL? {
        guard let url = CoachLinkAddress.url(path: pathName, packed: CoachLinkPacking.text(for: notice.bytes)), url.absoluteString.count <= CoachLinkLimits.maxAddressCharacters,
              CoachLinkMessageCheck.findsWhole(url.absoluteString) else { return nil }
        return url
    }

    /// Whether `url` has such an address. It looks at nothing after the "#".
    public static func isKeyLink(_ url: URL) -> Bool { CoachLinkAddress.has(url, path: pathName) }

    /// The notice at `url`. It proves nothing yet: `NewKeyNotice.answer(for:accepted:)` says whom it is from.
    public static func read(_ url: URL) throws(CoachLinkReadFailure) -> NewKeyNotice {
        guard isKeyLink(url) else { throw .notACoachLink }
        guard let bytes = CoachLinkPacking.data(from: try CoachLinkAddress.packedText(inFragment: CoachLinkAddress.fragment(of: url))) else { throw .incomplete }
        do throws(NewKeyNotice.Unreadable) { return try NewKeyNotice(bytes) } catch { throw error == .needsUpdate ? .needsUpdate : .incomplete }
    }
}
