import FernletCoachLink
import FernletCoachPairing
import FernletFoundation
import Foundation
import Observation

/// A coach's new receiving key that came by a link, while its page is up.
///
/// The link is signed by the coach, and still changes nothing until the person has typed the six digits the coach tells them.
@MainActor
@Observable
final class CoachLinkNewKey: Identifiable {
    /// Which of the three pages is up.
    enum Step {
        case ask, matches, wrong
    }

    /// The coach's name in this phone's own record, as it stands in a sentence.
    let coachName: String
    /// Whether check-ins are locked for an older key until then.
    let replacesKey: Bool
    private(set) var step: Step
    @ObservationIgnored private let notice: NewKeyNotice
    /// The coach's record in ``CoachBook``.
    @ObservationIgnored private let recordID: UUID

    init(_ notice: NewKeyNotice, from coach: CoachRecord, step: Step = .ask) {
        (self.notice, recordID, self.step) = (notice, coach.id, step)
        coachName = CoachMeetName.inSentence(coach.name)
        replacesKey = coach.standing.flatMap {
            AcceptedKey.current(for: KnownCoach(key: coach.coachKey, standing: $0.value, otherCoaches: []), coach.acceptedKey?.value)
        } != nil
    }

    /// Compares `typed` with the number of the key and saves the key when it is right. Everything is looked at anew: the coach may have been
    /// met, or removed, since the page came up.
    ///
    /// - Returns: The page to show instead when this came to nothing.
    func check(_ typed: String, in store: FernletStore) -> CoachLinkRefusal? {
        guard CoachLinksFeature.isOn, store.mayShowCoaches else { return .off }
        do {
            let known = try store.coachBook.known(recordID), accepted = try store.coachBook.acceptedKey(for: recordID)
            switch notice.answer(for: known, accepted: accepted) {
            case .askForNumber:
                guard let key = notice.accept(typed: typed, for: known, accepted: accepted) else {
                    step = .wrong
                    return nil
                }
                try store.coachBook.keep(key, for: recordID)
                step = .matches
            case .alreadyHas: step = .matches
            case .isOld, .notFromThisCoach: return .off
            }
            return nil
        } catch CoachBookProblem.unknownCoach {
            return .off
        } catch {
            FernletAuditLog.log("coachLink.key.refused", context: ["reason": "notSaved"])
            return .notSaved
        }
    }

    /// "Type it again".
    func askAgain() { step = .ask }
}

/// Links with a coach's new receiving key.
extension CoachLinkReceiver {
    /// Opens a key link. Only one signed by a coach this phone is paired with, with something new in it, comes to a question; anything else
    /// changes nothing.
    ///
    /// A key this phone has already asks nothing. The coach may only have said it again with a higher edition, which is kept.
    static func openKey(_ url: URL, store: FernletStore, isDecoy: Bool) -> CoachLinkDestination {
        guard CoachLinksFeature.isOn, !isDecoy else { return .sheet(.refusal(.off)) }
        let notice: NewKeyNotice
        do {
            notice = try CoachKeyLink.read(url)
        } catch {
            return refusedKey(error == .needsUpdate ? .keyNeedsUpdate : .broken, reason: error == .needsUpdate ? "needsUpdate" : "incomplete")
        }
        guard store.mayShowCoaches else { return refusedKey(.off, reason: "notFromThisCoach") }
        do {
            let book = store.coachBook
            guard let coach = try book.records().first(where: { $0.coachID == notice.coach }) else { return refusedKey(.off, reason: "notFromThisCoach") }
            switch notice.answer(for: try book.known(coach.id), accepted: try book.acceptedKey(for: coach.id)) {
            case .askForNumber: return .page(.newKey(CoachLinkNewKey(notice, from: coach)))
            case .alreadyHas(let save):
                if let save { try book.keep(save, for: coach.id) }
                return .page(.newKey(CoachLinkNewKey(notice, from: coach, step: .matches)))
            case .isOld: return refusedKey(.off, reason: "isOld")
            case .notFromThisCoach: return refusedKey(.off, reason: "notFromThisCoach")
            }
        } catch {
            return refusedKey(.notSaved, reason: "notSaved")
        }
    }

    private static func refusedKey(_ refusal: CoachLinkRefusal, reason: String) -> CoachLinkDestination {
        FernletAuditLog.log("coachLink.key.refused", context: ["reason": reason])
        return .sheet(.refusal(refusal))
    }
}
