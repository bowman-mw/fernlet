import FernletCoachLink
import FernletDomainModel
import FernletUI
import SwiftUI

/// The root's sheet and full page for coach links, over whatever tab is up. The page opens once the sheet has
/// closed; `onClosed` runs when both have gone, for what waited behind them.
struct CoachLinkHost: ViewModifier {
    let presenter: CoachLinkPresenter
    let store: FernletStore
    let onMealsLogged: MealLogReporter
    /// Asks again whether a waiting link may open.
    let onRecheck: () -> Void
    let onClosed: () -> Void

    func body(content: Content) -> some View {
        content
            .environment(presenter)
            .sheet(item: Binding(get: { presenter.sheet }, set: { if $0 == nil { presenter.sheetSwiped(store: store) } }),
                   onDismiss: { if !presenter.sheetClosed() { onClosed() } }) { sheet in
                CoachLinkSheetView(content: sheet.content, presenter: presenter, store: store)
                    .fernletSheet()
                    .worldDesignLanguage()
            }
            .fullScreenCover(item: Binding(get: { presenter.page }, set: { presenter.page = $0 }), onDismiss: onClosed) { page in
                CoachLinkPageView(page: page, store: store, onMealsLogged: onMealsLogged) { presenter.page = nil }
                    .worldDesignLanguage()
            }
            .task(id: presenter.isWaitingForCover) { await recheckWhileCovered() }
    }

    /// While a link waits on a tab's own full-screen view, checks now and then (bounded) whether it has closed.
    private func recheckWhileCovered() async {
        guard presenter.isWaitingForCover else { return }
        for _ in 0..<SharedRecipeReviewGate.coverRecheckLimit {
            do {
                try await Task.sleep(for: SharedRecipeReviewGate.coverRecheckInterval)
            } catch {
                return
            }
            guard !SharedRecipeReviewGate.somethingCoversTheTabs else { continue }
            onRecheck()
            guard presenter.isWaitingForCover else { return }
        }
        presenter.isWaitingForCover = false
    }
}

/// The page a coach link's sheet is on.
struct CoachLinkSheetView: View {
    let content: CoachLinkSheetContent
    let presenter: CoachLinkPresenter
    let store: FernletStore

    var body: some View {
        switch content {
        case .refusal(let refusal): CoachLinkRefusalView(refusal: refusal, onClose: close)
        case .receivingOff(let coachID, let name, let url):
            CoachLinkReceivingOffView(coachName: name, onTurnOn: {
                presenter.turnOn(coachID: coachID, url: url, store: store, isDecoy: store.duressSessionActive)
            }, onClose: close)
        case .alreadyHave(let receipt, let coachName): again(receipt, coachName: coachName)
        case .reviewPlan(let decision):
            CoachLinkPlanReviewView(decision: decision, onDontKeep: {
                decision.dontKeep()
                presenter.sayNo()
            }, onKeep: { presenter.show(.decide(decision)) })
        case .decide(let decision):
            CoachLinkDecideView(decision: decision, sex: store.effectiveUserProfile.sex,
                                onSaved: { presenter.show(.savedPlan($0)) }) {
                if case .yourCoach = decision.standing { close() } else { presenter.sayNo() }
            }
        case .reviewRecipe(let link, let standing, let url):
            if case .recipe(let payload) = link.content {
                CoachLinkRecipeReviewView(recipe: payload, standing: standing, onDontKeep: presenter.sayNo) {
                    guard let saved = CoachLinkSaver.saveRecipe(link, url: url, standing: standing, into: store) else {
                        presenter.show(.refusal(.notSaved))
                        return
                    }
                    FernletFeedback.system.play(.done)
                    presenter.show(.savedRecipe(saved))
                }
            }
        }
    }

    private func again(_ receipt: CoachLinkReceipt, coachName: String?) -> some View {
        let days = receipt.kind == .plan ? CoachLinkKeptPlan.days(of: receipt, in: store) : []
        let hasRecipe = receipt.kind == .recipe && store.recipeOnScreen(receipt.contentID, isSaved: false) != nil
        return CoachLinkAgainView(receipt: receipt, coachName: coachName, days: days, canOpen: hasRecipe || !days.isEmpty, onOpen: {
            presenter.show(receipt.kind == .plan ? .plan(receipt) : .recipe(receipt.contentID))
        }, onClose: close)
    }

    private func close() { presenter.sheet = nil }
}

/// The full page after something was saved, or opened again.
struct CoachLinkPageView: View {
    let page: CoachLinkPage
    let store: FernletStore
    let onMealsLogged: MealLogReporter
    let onClose: () -> Void

    var body: some View {
        switch page {
        case .savedPlan(let saved): CoachLinkPlanPage(store: store, receipt: saved.receipt, saved: saved, onClose: onClose)
        case .plan(let receipt): CoachLinkPlanPage(store: store, receipt: receipt, saved: nil, onClose: onClose)
        case .savedRecipe(let saved):
            CoachLinkRecipePage(store: store, recipeID: saved.recipe.id, saved: saved, onMealsLogged: onMealsLogged, onClose: onClose)
        case .newKey(let key): CoachLinkNewKeyPage(key: key, store: store, onClose: onClose)
        case .recipe(let id): CoachLinkRecipePage(store: store, recipeID: id, saved: nil, onMealsLogged: onMealsLogged, onClose: onClose)
        }
    }
}
