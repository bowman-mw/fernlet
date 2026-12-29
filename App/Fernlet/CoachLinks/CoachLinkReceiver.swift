import FernletCoachLink
import FernletDomainModel
import FernletFoundation
import Foundation

/// What opening a coach link came to. One page each.
enum CoachLinkArrival: Identifiable {
    /// Links are off, or this is a decoy. The link was not read and nothing was kept.
    case off
    /// Part of the link is missing, or it is no coach link.
    case broken
    /// A newer Fernlet made it.
    case needsUpdate
    /// It is too old to open.
    case expired(CoachLinkKind)
    /// The person switched this coach's links off. `url` is for ``CoachLinkReceiver/turnOnAndOpen(_:coachID:store:isDecoy:)``.
    case receivingOff(coachID: UUID, coachName: String, url: URL)
    /// It was saved before. Nothing changed.
    case alreadyHave(CoachLinkReceipt)
    /// A plan to decide about: ``CoachLinkDecision`` takes all three.
    case plan(CoachLink, CoachLinkStanding, url: URL)
    /// A recipe to decide about: ``CoachLinkSaver/saveRecipe(_:url:standing:into:)`` takes all three.
    case recipe(CoachLink, CoachLinkStanding, url: URL)
    /// A plan that saved by itself, or was just saved.
    case saved(CoachLinkSavedPlan)
    /// A recipe that saved by itself, or was just saved.
    case savedRecipe(CoachLinkSavedRecipe)
    /// Fernlet could not read or write its own files. Nothing changed, and the link still works.
    case notSaved

    /// Tells one page from the next.
    var id: String {
        switch self {
        case .off: "off"
        case .broken: "broken"
        case .needsUpdate: "needsUpdate"
        case .expired: "expired"
        case .receivingOff(let coachID, _, _): "receivingOff/\(coachID)"
        case .alreadyHave(let receipt): "alreadyHave/\(receipt.digest)"
        case .plan(let link, _, _): "plan/\(link.id)"
        case .recipe(let link, _, _): "recipe/\(link.id)"
        case .saved(let saved): "saved/\(saved.id)"
        case .savedRecipe(let saved): "savedRecipe/\(saved.id)"
        case .notSaved: "notSaved"
        }
    }
}

/// Opens coach links.
@MainActor
enum CoachLinkReceiver {
    /// Opens `url`: from a message, or from the waiting list.
    ///
    /// The switch and the decoy are looked at before anything else, so off, the link is not read, nothing is
    /// stored and nothing is logged. A link saved before answers ``CoachLinkArrival/alreadyHave(_:)`` however
    /// old it is, unless its recipe has been deleted. One that is waiting opens as it was left. Only a plan
    /// from the person's own coach, made for them and with nothing to ask, saves by itself; so does such a recipe.
    ///
    /// - Parameter standing: Who it is from. Nil asks ``recognised(_:in:)``, as the app always does.
    static func open(_ url: URL, store: FernletStore, isDecoy: Bool, standing: CoachLinkStanding? = nil,
                     now: Date = Date()) -> CoachLinkArrival {
        guard CoachLinksFeature.isOn, !isDecoy else { return .off }
        let digest = CoachLinkReader.digest(url)
        guard let kept = contents(of: store) else { return .notSaved }
        if let receipt = kept.receipts.first(where: { $0.digest == digest }), isStillHere(receipt, in: store) {
            return .alreadyHave(receipt)
        }
        let link: CoachLink
        do {
            // Read without its age first: the same link can come in a second text, and one that was saved or
            // is waiting is known by its id however old it is.
            let known = try CoachLinkReader.read(url, now: .distantPast)
            if let receipt = kept.receipts.first(where: { $0.linkID == known.id }), isStillHere(receipt, in: store) {
                return .alreadyHave(receipt)
            }
            let waitingSince = kept.waiting.first { $0.isOf(digest: digest, linkID: known.id) }?.keptAt
            link = try CoachLinkReader.read(url, now: min(waitingSince ?? now, now))
        } catch {
            return refusal(for: error)
        }
        if let coach = link.coach, let coachID = coach.id, kept.receivingOff.contains(coachID) {
            return .receivingOff(coachID: coachID, coachName: savedName(ofCoach: coachID, in: store) ?? coach.name, url: url)
        }
        do {
            let found = try standing.map { (link: link, standing: $0) } ?? recognised(link, in: store)
            return arrival(of: found.link, from: found.standing, url: url, store: store)
        } catch {
            FernletAuditLog.log("coachLink.coaches.unreadable")
            return .notSaved
        }
    }

    /// "Turn on and open it": switches the coach's links on, then opens this one.
    static func turnOnAndOpen(_ url: URL, coachID: UUID, store: FernletStore, isDecoy: Bool,
                              standing: CoachLinkStanding? = nil, now: Date = Date()) -> CoachLinkArrival {
        guard CoachLinksFeature.isOn, !isDecoy else { return .off }
        do {
            try CoachLinkReceivingChoices(inbox: store.coachLinkInbox).setReceiving(true, from: coachID)
        } catch {
            FernletAuditLog.log("coachLink.inbox.writeFailed")
            return .notSaved
        }
        return open(url, store: store, isDecoy: isDecoy, standing: standing, now: now)
    }

    /// What the inbox holds, or nil when it can't be read.
    static func contents(of store: FernletStore) -> CoachLinkInboxContents? {
        do {
            return try store.coachLinkInbox.contents()
        } catch {
            FernletAuditLog.log("coachLink.inbox.unreadable")
            return nil
        }
    }

    /// Saves what the person's own coach sent with nothing to ask, and gives back anything else to be decided.
    static func arrival(of link: CoachLink, from standing: CoachLinkStanding, url: URL, store: FernletStore) -> CoachLinkArrival {
        var savesByItself = false
        if case .yourCoach = standing { savesByItself = true }
        switch link.kind {
        case .recipe:
            guard savesByItself else { return .recipe(link, standing, url: url) }
            return CoachLinkSaver.saveRecipe(link, url: url, standing: standing, into: store).map(CoachLinkArrival.savedRecipe) ?? .notSaved
        case .plan:
            guard savesByItself else { return .plan(link, standing, url: url) }
            let decision = CoachLinkDecision(link: link, standing: standing, url: url, store: store)
            guard decision.canSave else { return .plan(link, standing, url: url) }
            return decision.save().map(CoachLinkArrival.saved) ?? .notSaved
        }
    }

    /// The page for a link or a document that can't be read.
    static func refusal(for failure: CoachLinkReadFailure) -> CoachLinkArrival {
        switch failure {
        case .notACoachLink, .incomplete:
            FernletAuditLog.log("coachLink.open.refused", context: ["reason": "incomplete"])
            return .broken
        case .needsUpdate:
            FernletAuditLog.log("coachLink.open.refused", context: ["reason": "needsUpdate"])
            return .needsUpdate
        case .expired(let kind):
            FernletAuditLog.log("coachLink.open.refused", context: ["reason": "expired"])
            return .expired(kind)
        }
    }

    /// A recipe the person deleted can be saved again. A plan's receipt always stands: its days go by.
    static func isStillHere(_ receipt: CoachLinkReceipt, in store: FernletStore) -> Bool {
        receipt.kind == .plan || (store.recipes + store.savedRecipes).contains { $0.id == receipt.contentID }
    }
}
