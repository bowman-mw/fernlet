import FernletCoachLink
import Foundation

/// Who a link is from, as far as Fernlet can tell.
nonisolated enum CoachLinkStanding: Equatable, Sendable {
    /// The coach the person is paired with, who made it for them.
    case yourCoach(name: String)
    /// The person's own coach, but made for somebody else.
    case someoneElse(coachName: String)
    /// The person's own coach, and it doesn't say that it was made for them, or this phone hasn't heard yet what the coach calls them.
    case cannotTellWhose(coachName: String)
    /// Nobody Fernlet can vouch for. `claimedName` is only what the link says; nil when it says nothing.
    case stranger(claimedName: String?)

    /// The name to draw, whatever it is worth; nil when there is none.
    var name: String? {
        switch self {
        case .yourCoach(let name), .someoneElse(let name), .cannotTellWhose(let name): name
        case .stranger(let name): name
        }
    }

    /// Whether this is somebody nothing vouches for.
    var isStranger: Bool {
        if case .stranger = self { true } else { false }
    }

    /// Somebody unknown, under whatever name `link` gives.
    static func stranger(of link: CoachLink) -> CoachLinkStanding {
        let name = link.coach?.name ?? ""
        return .stranger(claimedName: name.isEmpty ? nil : name)
    }
}

/// Whose a text link is.
extension CoachLinkReceiver {
    /// `link` as the coach's this phone is paired with, by its signature, and whom it was made for. A coach's link comes back under the name
    /// saved here: the one in a link is never drawn as theirs.
    ///
    /// Anything without a good signature by the key from the pairing is a stranger's, one with a key the coach had before among it.
    static func recognised(_ link: CoachLink, in store: FernletStore) throws -> (link: CoachLink, standing: CoachLinkStanding) {
        guard store.mayShowCoaches else { return (link, .stranger(of: link)) }
        let records = try store.coachBook.records()
        let origin = link.origin(among: records.compactMap { record in
            record.coachID.map { CoachLinkKnownCoach(id: $0, key: record.coachKey, myID: record.address) }
        })
        let standing: (String) -> CoachLinkStanding, coachID: UUID
        switch origin {
        case .yours(let coach): (standing, coachID) = ({ .yourCoach(name: $0) }, coach)
        case .someoneElses(let coach): (standing, coachID) = ({ .someoneElse(coachName: $0) }, coach)
        case .anyones(let coach), .cannotTellWhose(let coach): (standing, coachID) = ({ .cannotTellWhose(coachName: $0) }, coach)
        case .nobodyKnown: return (link, .stranger(of: link))
        }
        guard let record = records.first(where: { $0.coachID == coachID }) else { return (link, .stranger(of: link)) }
        let coach = CoachLinkGiver(id: coachID, name: record.name)
        return (link.named(for: coach), standing(coach.name))
    }
}

extension CoachLinkReceiver {
    /// The name this phone has for a coach it is paired with, as it stands in a sentence.
    static func savedName(ofCoach coachID: UUID, in store: FernletStore) -> String? {
        guard store.mayShowCoaches else { return nil }
        return store.coachBook.name(ofCoach: coachID).map(CoachMeetName.inSentence)
    }
}

extension CoachLink {
    /// The same link under the name this phone has for its coach.
    nonisolated func named(for coach: CoachLinkGiver) -> CoachLink {
        CoachLink(id: id, made: made, coach: CoachLinkCoach(id: coach.id, name: coach.name), addressee: addressee, newVideoCount: newVideoCount, content: content)
    }
}
