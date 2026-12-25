import FernletCoachLink
import Foundation

/// Who a link is from, as far as Fernlet can tell.
nonisolated enum CoachLinkStanding: Equatable, Sendable {
    /// The coach the person is paired with, who made it for them.
    case yourCoach(name: String)
    /// The person's own coach, but made for somebody else.
    case someoneElse(coachName: String)
    /// Nobody Fernlet can vouch for. `claimedName` is only what the link says; nil when it says nothing.
    case stranger(claimedName: String?)

    /// The name to draw, whatever it is worth; nil when there is none.
    var name: String? {
        switch self {
        case .yourCoach(let name), .someoneElse(let name): name
        case .stranger(let name): name
        }
    }

    /// Whether this is somebody nothing vouches for.
    var isStranger: Bool {
        if case .stranger = self { true } else { false }
    }

    /// Where `link` stands. ALWAYS a stranger today: there is no pairing to compare with and no signature to
    /// prove a coach, so a name or an id in a link is only text. The other two cases are built and tested by
    /// passing them in, and nothing in the app reaches them yet.
    static func standing(of link: CoachLink) -> CoachLinkStanding {
        let name = link.coach?.name ?? ""
        return .stranger(claimedName: name.isEmpty ? nil : name)
    }
}
