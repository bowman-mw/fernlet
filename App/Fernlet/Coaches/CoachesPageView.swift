import FernletDomainModel
import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI

/// Settings › Your coach: the coach's own page, or the list when there are two or more. It closes when there is
/// none, or when nothing about a coach may be shown.
struct CoachesPage: View {
    let store: FernletStore
    /// A copy to open above this page, for whoever met the coach before it was up.
    var copyToShow: Binding<CoachCopyPlace?> = .constant(nil)
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let coaches = store.coachesInSettings
        Group {
            if coaches.count > 1 {
                CoachListPage(store: store, coaches: coaches)
            } else if let only = coaches.first {
                CoachPage(store: store, coach: only)
            } else {
                Color.clear
            }
        }
        .fernletPageBackground()
        .fernletPushedPage(verbatim: coaches.count > 1 ? CoachMeetCopy.yourCoaches : CoachMeetCopy.yourCoach)
        .modifier(CoachCopyDestination(store: store, place: copyToShow))
        .onAppear {
            if store.mayShowCoaches { store.coachBook.refresh() }
            if store.coachesInSettings.isEmpty { dismiss() }
        }
        .onChange(of: coaches.isEmpty) { _, isEmpty in if isEmpty { dismiss() } }
    }
}

/// One of several coaches, opened from the list. It closes once that coach is gone.
struct CoachOfListPage: View {
    let store: FernletStore
    let id: CoachRecord.ID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let coach = store.coachesInSettings.first { $0.id == id }
        Group {
            if let coach { CoachPage(store: store, coach: coach) } else { Color.clear }
        }
        .fernletPageBackground()
        .fernletPushedPage(verbatim: CoachMeetCopy.yourCoach)
        .onChange(of: coach == nil) { _, isGone in if isGone { dismiss() } }
    }
}

/// "Your coaches": two or more.
struct CoachListPage: View {
    let store: FernletStore
    let coaches: [CoachRecord]
    @State private var isConnecting = false
    @State private var shownCopy: CoachCopyPlace?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                FernletFramedSection(header: nil) {
                    ForEach(Array(coaches.enumerated()), id: \.element.id) { place, coach in
                        NavigationLink { CoachOfListPage(store: store, id: coach.id) } label: {
                            CoachListRow(coach: coach, counts: CoachPageFacts.counts(of: coach, in: store), fill: CoachMeetBadge.fill(at: place))
                        }
                        .buttonStyle(FernletRowButtonStyle())
                        .accessibilityIdentifier("coaches.row")
                    }
                }
                CoachMeetLines(lines: [.init(sprite: WorldSprites.lock, tint: nil, text: CoachMeetCopy.neitherSees), .plans(CoachMeetCopy.sameDay)])
                CoachConnectButton(title: CoachMeetCopy.connectAnother, isConnecting: $isConnecting)
            }
            .padding(18)
        }
        .modifier(CoachConnectCover(isOpen: $isConnecting, store: store, onSeeCopy: { shownCopy = $0 }))
        .modifier(CoachCopyDestination(store: store, place: $shownCopy))
        .accessibilityIdentifier("coaches.list")
    }
}

/// One coach of the list, and how much came from them.
struct CoachListRow: View {
    let coach: CoachRecord
    let counts: CoachReceivedCounts?
    let fill: Color

    var body: some View {
        HStack(spacing: 12) {
            CoachMeetBadge(name: coach.name, fill: fill)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: CoachLinkCopy.titled(CoachMeetName.inSentence(coach.name))).font(FernletFramedFont.rowTitleBold).fernletWrappingText()
                if let detail = counts.flatMap(CoachMeetCopy.counts) {
                    Text(verbatim: detail).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
            }
            .multilineTextAlignment(.leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Opens the pages that look for a coach near by.
struct CoachConnectButton: View {
    let title: String
    var kind: FernletActionPillKind = .secondary
    @Binding var isConnecting: Bool

    var body: some View {
        Button { isConnecting = true } label: {
            HStack(spacing: 8) {
                WorldSpriteView(sprite: FriendsSprites.people, scale: 2, tint: kind == .primary ? WorldPalette.onAccent : nil)
                Text(verbatim: title)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(kind))
        .accessibilityIdentifier("coaches.connect")
    }
}

/// ``CoachMeetView`` over the whole screen.
struct CoachConnectCover: ViewModifier {
    @Binding var isOpen: Bool
    let store: FernletStore
    /// Makes the meeting; a test scene brings its own radio.
    var make: @MainActor (FernletStore) -> CoachMeeting? = { CoachMeeting.make(store: $0) }
    /// Shows the list of the person's coaches, after "See your coaches". Nothing to do where it is what the cover closes to.
    var onSeeCoaches: () -> Void = {}
    /// Shows a copy that came, after "See the copy".
    let onSeeCopy: (CoachCopyPlace) -> Void
    @State private var wantsCoaches = false
    @State private var wantedCopy: CoachCopyPlace?

    func body(content: Content) -> some View {
        // Only once the cover is gone: a page pushed while it closes can be lost.
        content.fullScreenCover(isPresented: $isOpen, onDismiss: goOn) {
            CoachMeetView(store: store, make: { make($0) }, onSeeCoaches: { wantsCoaches = true },
                          onSeeCopy: { wantedCopy = CoachCopyPlace(coachID: $0, id: $1) }, onClose: { isOpen = false })
                .worldDesignLanguage()
        }
    }

    private func goOn() {
        let (coaches, copy) = (wantsCoaches, wantedCopy)
        (wantsCoaches, wantedCopy) = (false, nil)
        guard store.mayShowCoaches else { return }
        if let copy { onSeeCopy(copy) } else if coaches { onSeeCoaches() }
    }
}

/// What a coach's page reads from the book. Nil where it can't be read.
@MainActor enum CoachPageFacts {
    static func counts(of coach: CoachRecord, in store: FernletStore) -> CoachReceivedCounts? {
        do {
            return try store.coachBook.counts(for: coach.id, recipeIDs: Set(store.recipes.map(\.id)))
        } catch {
            FernletAuditLog.log("coachPage.counts.unreadable")
            return nil
        }
    }

    static func checkIns(of coach: CoachRecord, in store: FernletStore) -> CoachCheckInMemory? {
        guard store.mayShowCoaches else { return nil }
        do {
            return try store.coachBook.checkIns(for: coach.id)
        } catch {
            FernletAuditLog.log("coachPage.checkIns.unreadable")
            return nil
        }
    }

    static func phoneState(of coach: CoachRecord, in store: FernletStore) -> CoachPhoneState {
        do {
            return try store.coachBook.phoneState(for: coach.id)
        } catch {
            FernletAuditLog.log("coachPage.state.unreadable")
            return .cannotTell
        }
    }
}
