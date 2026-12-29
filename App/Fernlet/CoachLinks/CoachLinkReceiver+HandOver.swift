import FernletCoachLink
import FernletCoachPairing
import FernletFoundation
import Foundation

/// The coach something came from in person, as this phone has saved them.
nonisolated struct CoachLinkGiver: Equatable, Sendable {
    /// The coach's own id, proved at the hand-over.
    var id: UUID
    /// The name in this phone's own record, as it stands in a sentence. The one in a document is never drawn.
    let name: String

    init(id: UUID, name: String) { (self.id, self.name) = (id, CoachMeetName.inSentence(name)) }
}

/// Plans and recipes a coach hands over in person. They are the documents of text links and are saved the same way.
extension CoachLinkReceiver {
    /// The address that stands for something handed over, so that it has a digest like a link's. It opens nothing.
    static func inPersonURL(_ kind: CoachLinkKind, id: UUID) -> URL? {
        URL(string: "fernlet://\(kind == .plan ? "plan" : "recipe")/#in-person.\(id.uuidString)")
    }

    /// Takes a plan or a recipe from `coach`, who has proved to be the one handing it over.
    ///
    /// With nothing to ask it saves by itself. A plan with questions is on the waiting list before this returns,
    /// so a lock loses nothing. Nobody else's waiting plan is pushed out for it: with a full list it isn't taken.
    static func take(_ document: Data, kind: CoachLinkKind, id: UUID, from coach: CoachLinkGiver,
                     store: FernletStore, isDecoy: Bool) -> CoachLinkArrival {
        guard CoachMeetingFeature.isOn, !isDecoy else { return .off }
        guard let url = inPersonURL(kind, id: id) else { return .broken }
        guard let kept = contents(of: store) else { return .notSaved }
        let link: CoachLink
        do {
            link = try read(document, kind: kind, id: id, from: coach)
        } catch {
            return refusal(for: error)
        }
        if let receipt = receipt(of: link, in: kept, store: store) { return .alreadyHave(receipt) }
        if kept.receivingOff.contains(coach.id) { return .receivingOff(coachID: coach.id, coachName: coach.name, url: url) }
        let standing: CoachLinkStanding
        do {
            standing = try self.standing(of: link, from: coach, in: store)
        } catch {
            return .notSaved
        }
        if let waiting = kept.waiting.first(where: { $0.linkID == id }) {
            // Another coach's plan has this id: this one is not let in its place.
            guard kind == .plan, waiting.coachID == nil || waiting.coachID == coach.id else { return .broken }
            // Being decided already. It never saves by itself then, even with every answer given.
            if waiting.document != nil { return .plan(link, standing, url: waiting.url) }
        } else {
            let arrival = arrival(of: link, from: standing, url: url, store: store)
            guard case .plan = arrival else { return arrival }
        }
        let decision = CoachLinkDecision(link: link, standing: standing, url: url, store: store, document: document)
        // One that can't be saved at all would wait for ever.
        guard decision.blockers.isEmpty else { return .plan(link, standing, url: url) }
        let hasRoom = kept.waiting.count < CoachLinkInbox.maxWaiting || kept.waiting.contains { $0.linkID == id }
        guard hasRoom, decision.decideLater() else { return .notSaved }
        return .plan(link, standing, url: url)
    }

    /// Opens a plan from the waiting list: one handed over from its document, any other through its link.
    ///
    /// One handed over is only opened, never saved by it, and whether the coach has been switched off since
    /// doesn't matter: it is here already.
    static func open(_ waiting: CoachLinkWaiting, store: FernletStore, isDecoy: Bool) -> CoachLinkArrival {
        guard let document = waiting.document else { return open(waiting.url, store: store, isDecoy: isDecoy) }
        guard CoachMeetingFeature.isOn, !isDecoy else { return .off }
        guard let id = waiting.linkID, let coachID = waiting.coachID else { return .broken }
        guard let kept = contents(of: store) else { return .notSaved }
        let coach = CoachLinkGiver(id: coachID, name: store.coachBook.name(ofCoach: coachID) ?? waiting.coachName)
        do {
            let link = try read(document, kind: .plan, id: id, from: coach)
            if let receipt = receipt(of: link, in: kept, store: store) { return .alreadyHave(receipt) }
            return .plan(link, try standing(of: link, from: coach, in: store), url: waiting.url)
        } catch let failure as CoachLinkReadFailure {
            return refusal(for: failure)
        } catch {
            return .notSaved
        }
    }

    /// The link in `document`, under the name this phone has for the coach.
    private static func read(_ document: Data, kind: CoachLinkKind, id: UUID, from coach: CoachLinkGiver) throws(CoachLinkReadFailure) -> CoachLink {
        try CoachLinkDocuments.link(in: document, kind: kind, id: id, from: coach.id).named(for: coach)
    }

    private static func receipt(of link: CoachLink, in kept: CoachLinkInboxContents, store: FernletStore) -> CoachLinkReceipt? {
        kept.receipts.first { $0.linkID == link.id && isStillHere($0, in: store) }
    }

    /// Handed over here and addressed to nobody, it is for this person. Addressed, it has to be to what the coach calls them.
    private static func standing(of link: CoachLink, from coach: CoachLinkGiver, in store: FernletStore) throws -> CoachLinkStanding {
        guard let addressee = link.addressee else { return .yourCoach(name: coach.name) }
        let mine = try store.coachBook.records().first { $0.coachID == coach.id }?.address
        return addressee == mine ? .yourCoach(name: coach.name) : .someoneElse(coachName: coach.name)
    }
}

extension CoachLinkArrival {
    /// What the coach's device is told about something handed over.
    var handOverReply: HandOverReply {
        switch self {
        case .saved, .savedRecipe: .saved
        case .alreadyHave: .alreadyHad
        case .receivingOff: .receivingOff
        case .plan, .recipe: .waiting
        case .needsUpdate: .needsUpdate
        case .broken, .expired: .cannotRead
        // Off says no more than that it isn't here.
        case .notSaved, .off: .couldNotSave
        }
    }
}
