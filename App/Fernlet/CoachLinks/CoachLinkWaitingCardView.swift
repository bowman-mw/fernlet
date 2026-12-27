import FernletLook
import FernletUI
import SwiftUI

/// The plans the person put aside, at the top of the Move page. Nothing while what brought them is off, in a
/// decoy, or while none waits.
struct CoachLinkWaitingSlot: View {
    let store: FernletStore
    @Environment(CoachLinkPresenter.self) private var presenter: CoachLinkPresenter?

    var body: some View {
        ForEach(store.coachLinkInbox.waitingPlans(isDecoy: store.duressSessionActive)) { waiting in
            CoachLinkWaitingCard(waiting: waiting) {
                presenter?.open(waiting, store: store, isDecoy: store.duressSessionActive)
            }
        }
    }
}

/// "A plan from Sam is waiting": not saved yet, and how much there is left to choose.
struct CoachLinkWaitingCard: View {
    let waiting: CoachLinkWaiting
    let onOpen: () -> Void

    var body: some View {
        CoachLinkCard(fill: CoachLinkPalette.yellow) {
            HStack(spacing: 15) {
                CoachLinkHexagon(height: 58, fill: WorldPalette.paperLight) {
                    CoachLinkMark(text: String(waiting.coachName.prefix(1)).uppercased(), size: 21)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: CoachLinkCopy.waiting(waiting.coachName))
                        .font(FernletFramedFont.rowTitleBold).fernletWrappingText().accessibilityAddTraits(.isHeader)
                    Text(verbatim: CoachLinkCopy.waitingDetail(waiting.title)).font(FernletFramedFont.notice).fernletWrappingText()
                }
                .foregroundStyle(WorldPalette.bark)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            CoachLinkButton(title: waiting.unansweredCount > 0 ? CoachLinkCopy.chooseThings(waiting.unansweredCount) : CoachLinkAgainView.openPlan,
                            identifier: "coachLink.waiting.open", action: onOpen)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachLink.waiting")
    }
}
