import FernletLook
import FernletUI
import SwiftUI

/// Opens the pages that make a check-in over the whole screen.
struct CoachCheckInCover: ViewModifier {
    @Binding var isOpen: Bool
    let store: FernletStore
    let coach: CoachRecord

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isOpen) {
            CoachCheckInFlow(making: CoachCheckInMaking(for: coach, in: store), onClose: { isOpen = false }).worldDesignLanguage()
        }
    }
}

/// Making a check-in for a coach: the page before the first one, what goes in, the look-over, and handing it over.
///
/// It closes once the check-in was handed over, and when nothing about a coach may be shown.
struct CoachCheckInFlow: View {
    @State private var making: CoachCheckInMaking
    @State private var isHanding = false
    /// Makes the meeting; a test scene brings its own radio.
    private let make: @MainActor (FernletStore) -> CoachMeeting?
    private let onClose: () -> Void

    init(making: @autoclosure @escaping () -> CoachCheckInMaking, make: @escaping @MainActor (FernletStore) -> CoachMeeting? = { CoachMeeting.make(store: $0) },
         onClose: @escaping () -> Void) {
        _making = State(initialValue: making())
        (self.make, self.onClose) = (make, onClose)
    }

    var body: some View {
        let isClosed = making.isUnavailable || !making.store.mayShowCoaches, coach = CoachMeetName.inSentence(making.coach.name)
        WorldPanelFrame(panel: .settings, title: making.hasReadFirst ? CoachCheckInCopy.checkInFor(coach) : CoachCheckInCopy.checkInWith(coach), icon: WorldSprites.lock,
                        backTitle: making.hasReadFirst ? CoachMeetCopy.yourCoach : nil, onBack: making.hasReadFirst ? onClose : nil, onClose: onClose) {
            NavigationStack(path: $making.path) {
                Group { if !isClosed { root(coach) } }
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: CoachCheckInMaking.Place.self) { place in
                        if !isClosed { CoachCheckInPlace(place: place, making: making, coach: coach, onHand: { isHanding = true }) }
                    }
            }
        }
        .task { await making.load() }
        .onChange(of: isClosed, initial: true) { _, isClosed in
            guard isClosed else { return }
            isHanding = false
            onClose()
        }
        .fullScreenCover(isPresented: $isHanding, onDismiss: afterHanding) {
            CoachMeetView(store: making.store, make: { make($0) }, checkIn: making.handOver, onClose: { isHanding = false }).worldDesignLanguage()
        }
        .accessibilityIdentifier("coachCheckIn")
    }

    @ViewBuilder private func root(_ coach: String) -> some View {
        if making.hasReadFirst {
            CoachCheckInChoosePage(making: making, coach: coach)
        } else {
            CoachCheckInFirstPage(coach: coach, onGoOn: making.readFirst, onLater: onClose)
        }
    }

    /// Handed over, all of it closes. If not, the look-over still has the same check-in.
    private func afterHanding() {
        if making.handOver?.handedAt != nil { onClose() }
    }
}

/// A page above the one where the person chooses.
private struct CoachCheckInPlace: View {
    let place: CoachCheckInMaking.Place
    let making: CoachCheckInMaking
    let coach: String
    let onHand: () -> Void

    var body: some View {
        switch place {
        case .injuries: CoachCheckInInjuryPage(making: making, coach: coach)
        case .lookOver: CoachCheckInLookPage(making: making, coach: coach, onHand: onHand)
        case .workouts: if let draft = making.handOver?.draft { CoachCheckInWorkoutsPage(checkIn: draft.checkIn, coach: coach, fromHealth: draft.healthWorkouts) }
        case .food: if let draft = making.handOver?.draft { CoachCheckInFoodPage(draft: draft) }
        }
    }
}

/// What a check-in is, before somebody's first one.
struct CoachCheckInFirstPage: View {
    let coach: String
    let onGoOn: () -> Void
    let onLater: () -> Void

    var body: some View {
        CoachMeetPage {
            VStack(spacing: 10) {
                CoachMeetHeading(title: CoachCheckInCopy.beforeFirst)
                CoachLinkText(CoachCheckInCopy.whatItIs(coach)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
            CoachMeetLines(lines: [.check(CoachCheckInCopy.youChoose), .init(sprite: WorldSprites.lock, tint: nil, text: CoachCheckInCopy.onlyTheirs(coach)),
                                   .init(sprite: WorldSprites.xx, tint: WorldPalette.iconInk, text: CoachCheckInCopy.neverIn)])
            CoachLinkCard(fill: CoachLinkPalette.yellow, spacing: 4) {
                Text(verbatim: CoachCheckInCopy.couldKeep(coach)).font(FernletFramedFont.bodyBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
                CoachLinkText(CoachCheckInCopy.cannotTakeBack(coach))
            }
        } footer: {
            CoachLinkButton(title: CoachCheckInCopy.understood, identifier: "coachCheckIn.goOn", action: onGoOn)
            CoachLinkButton(title: String(localized: "Not now"), kind: .secondary, identifier: "coachCheckIn.notNow", action: onLater)
        }
        .accessibilityIdentifier("coachCheckIn.first")
    }
}
