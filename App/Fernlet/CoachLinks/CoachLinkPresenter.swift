import FernletCoachLink
import FernletDomainModel
import Foundation
import Observation

/// Why a link opened nothing. One page each, all in one look.
enum CoachLinkRefusal: Equatable {
    /// Links are off here, or this is a decoy.
    case off
    /// Part of the link is missing.
    case broken
    /// A newer Fernlet made it.
    case needsUpdate(isRecipe: Bool)
    /// A newer Fernlet made it, and it is a link with a coach's new key.
    case keyNeedsUpdate
    /// It is too old.
    case expired
    /// Fernlet could not read or write its own files.
    case notSaved
}

/// What the sheet over the shell shows.
enum CoachLinkSheetContent {
    case refusal(CoachLinkRefusal)
    case receivingOff(coachID: UUID, coachName: String, url: URL)
    /// `coachName` is given only for a coach the person is paired with.
    case alreadyHave(CoachLinkReceipt, coachName: String?)
    /// A plan from somebody who did not make it for this person: keep it or not.
    case reviewPlan(CoachLinkDecision)
    /// The questions about a plan.
    case decide(CoachLinkDecision)
    /// A recipe from somebody who did not pick it for this person.
    case reviewRecipe(CoachLink, CoachLinkStanding, url: URL)
}

/// One opened link's sheet. The content changes as the person goes on; the id does not, so the sheet stays up.
struct CoachLinkSheet: Identifiable {
    let id = UUID()
    var content: CoachLinkSheetContent
}

/// What fills the screen once something is saved.
enum CoachLinkPage: Identifiable {
    /// A plan just saved, with its Undo.
    case savedPlan(CoachLinkSavedPlan)
    /// A recipe just saved, with its Undo.
    case savedRecipe(CoachLinkSavedRecipe)
    /// A plan saved before.
    case plan(CoachLinkReceipt)
    /// A recipe saved before.
    case recipe(UUID)
    /// A coach's new key for check-ins.
    case newKey(CoachLinkNewKey)

    var id: String {
        switch self {
        case .savedPlan(let saved): "savedPlan/\(saved.id)"
        case .savedRecipe(let saved): "savedRecipe/\(saved.id)"
        case .plan(let receipt): "plan/\(receipt.digest)"
        case .recipe(let id): "recipe/\(id)"
        case .newKey(let key): "newKey/\(key.id)"
        }
    }
}

/// Where an opened link goes.
enum CoachLinkDestination {
    case sheet(CoachLinkSheetContent)
    case page(CoachLinkPage)
}

/// The coach link pages over the app's shell: what is up, what comes next, and what a lock takes away.
///
/// Nothing here saves or drops a link by itself. Closing a sheet, by a swipe or a lock, leaves everything as it
/// was: the link in the message still works, and a plan that was waiting still waits.
@MainActor
@Observable
final class CoachLinkPresenter {
    /// The sheet that is up.
    var sheet: CoachLinkSheet?
    /// The full page that is up.
    var page: CoachLinkPage?
    /// Whether a tapped link waits for a tab's own full-screen view to close.
    var isWaitingForCover = false
    /// The page that opens once the sheet has gone.
    private(set) var next: CoachLinkPage?
    /// Whether the person said no to what was last shown, and didn't only close it.
    @ObservationIgnored private(set) var saidNo = false
    /// Whether a link was tapped and has not been asked for since.
    @ObservationIgnored private var hasNewRequest = false
    /// Where a tapped link waits.
    @ObservationIgnored private let request: CoachLinkRequest

    /// - Parameter request: The slot a tapped link waits in; the app's own unless a test brings one.
    init(request: CoachLinkRequest? = nil) {
        self.request = request ?? .shared
    }

    /// Whether anything of a coach link is on screen or about to be. The other pending sheets wait for it.
    var isUp: Bool { sheet != nil || page != nil || next != nil }

    /// Opens the tapped link that waits, if there is one and `gate` lets it. Anything else leaves it waiting.
    ///
    /// - Parameter isNewRequest: Whether a link was tapped just now, which is worth re-checking for while a
    ///   full-screen view covers the tabs.
    func openWaiting(store: FernletStore, isDecoy: Bool, gate: SharedRecipeReviewGate.Decision, isNewRequest: Bool = false) {
        hasNewRequest = hasNewRequest || isNewRequest
        isWaitingForCover = hasNewRequest && gate == .waitForCover
        guard gate == .present, !isUp else { return }
        hasNewRequest = false
        guard let url = request.consume() else { return }
        guard !CoachKeyLink.isKeyLink(url) else {
            show(CoachLinkReceiver.openKey(url, store: store, isDecoy: isDecoy))
            return
        }
        show(CoachLinkReceiver.open(url, store: store, isDecoy: isDecoy), url: url, store: store)
    }

    /// "Turn on and open it".
    func turnOn(coachID: UUID, url: URL, store: FernletStore, isDecoy: Bool) {
        show(CoachLinkReceiver.turnOnAndOpen(url, coachID: coachID, store: store, isDecoy: isDecoy), url: url, store: store)
    }

    /// Shows what opening a link came to, in the sheet that is up or a new one.
    func show(_ arrival: CoachLinkArrival, url: URL, store: FernletStore) {
        show(Self.destination(of: arrival, url: url, store: store))
    }

    /// Shows `destination`, whatever was asked before it.
    private func show(_ destination: CoachLinkDestination) {
        saidNo = false
        switch destination {
        case .sheet(let content): show(content)
        case .page(let page): show(page)
        }
    }

    /// Goes on to `content` in the same sheet, or opens one.
    func show(_ content: CoachLinkSheetContent) {
        guard sheet != nil else {
            sheet = CoachLinkSheet(content: content)
            return
        }
        sheet?.content = content
    }

    /// Opens `page`: at once, or after the sheet that is up has gone.
    func show(_ page: CoachLinkPage) {
        guard sheet != nil else {
            self.page = page
            return
        }
        next = page
        sheet = nil
    }

    /// Opens a plan that waits, from the Move page's card: straight to its questions, since the person has seen
    /// who it is from. One handed over opens as it would have then.
    func open(_ waiting: CoachLinkWaiting, store: FernletStore, isDecoy: Bool) {
        let arrival = CoachLinkReceiver.open(waiting, store: store, isDecoy: isDecoy)
        guard waiting.document == nil, case .plan(let link, let standing, let url) = arrival else {
            show(arrival, url: waiting.url, store: store)
            return
        }
        show(.decide(CoachLinkDecision(link: link, standing: standing, url: url, store: store)))
    }

    /// The person swiped the sheet away. A plan that was already waiting keeps the answers just given; anything
    /// else is as it was, and its link still works.
    func sheetSwiped(store: FernletStore) {
        if case .decide(let decision) = sheet?.content,
           store.coachLinkInbox.waitingPlans(isDecoy: store.duressSessionActive).contains(where: { $0.url == decision.url }) {
            decision.decideLater()
        }
        sheet = nil
    }

    /// "Don't keep it".
    func sayNo() {
        saidNo = true
        sheet = nil
    }

    /// The sheet has gone: opens the page that comes after it. False when nothing does.
    @discardableResult func sheetClosed() -> Bool {
        guard let next else { return false }
        self.next = nil
        page = next
        return true
    }

    /// A lock or a decoy began, or a decoy ended: everything goes, and nothing is saved or lost by it.
    func dismissAll() {
        next = nil
        sheet = nil
        page = nil
    }

    /// Which page `arrival` opens. A plan from the person's own coach goes straight to its questions; anybody
    /// else's is asked about first.
    static func destination(of arrival: CoachLinkArrival, url: URL, store: FernletStore) -> CoachLinkDestination {
        switch arrival {
        case .off: return .sheet(.refusal(.off))
        case .broken: return .sheet(.refusal(.broken))
        case .needsUpdate: return .sheet(.refusal(.needsUpdate(isRecipe: isRecipe(url))))
        case .expired: return .sheet(.refusal(.expired))
        case .notSaved: return .sheet(.refusal(.notSaved))
        case .receivingOff(let coachID, let name, let url):
            return .sheet(.receivingOff(coachID: coachID, coachName: name, url: url))
        case .alreadyHave(let receipt):
            let coachID = receipt.isFromPairedCoach == true ? receipt.coachID : nil
            return .sheet(.alreadyHave(receipt, coachName: coachID.flatMap { CoachLinkReceiver.savedName(ofCoach: $0, in: store) }))
        case .plan(let link, let standing, let url):
            let decision = CoachLinkDecision(link: link, standing: standing, url: url, store: store)
            if case .yourCoach = standing { return .sheet(.decide(decision)) }
            return .sheet(.reviewPlan(decision))
        case .recipe(let link, let standing, let url): return .sheet(.reviewRecipe(link, standing, url: url))
        case .saved(let saved): return .page(.savedPlan(saved))
        case .savedRecipe(let saved): return .page(.savedRecipe(saved))
        }
    }

    /// Whether `url`'s address says recipe: `/recipe/`, or `fernlet://recipe/`.
    static func isRecipe(_ url: URL) -> Bool {
        url.path().hasPrefix("/recipe") || url.host() == "recipe"
    }
}
