import FernletCoachLink
import Foundation

/// A coach link someone tapped, held until the launch shell can open it.
///
/// In memory only: a link that launches the app arrives in the process that will open it, so nothing has to
/// touch the disk, on or off. It holds one link, the newest. ``consume()`` hands it over once.
@MainActor
final class CoachLinkRequest {
    /// The app's one slot.
    static let shared = CoachLinkRequest()

    /// Posted when a link is waiting, for a shell that is already on screen.
    nonisolated static let requestNotification = Notification.Name("fernlet.coachLink.openRequest")

    private var pending: URL?

    /// An empty slot.
    init() {}

    /// Takes `url` when it has a coach link's address, looking at nothing after the "#"; false leaves it to
    /// the next router.
    func request(from url: URL) -> Bool {
        guard CoachLinkReader.isCoachLink(url) || CoachKeyLink.isKeyLink(url) else { return false }
        pending = url
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: Self.requestNotification, object: nil)
        }
        return true
    }

    /// The waiting link, or nil. Empties the slot.
    func consume() -> URL? {
        defer { pending = nil }
        return pending
    }

    /// Drops a waiting link, for the delete-everything funnel.
    func clearPendingRequest() {
        pending = nil
    }
}
