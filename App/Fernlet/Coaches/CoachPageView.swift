import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI

/// One coach: what came from them, whether more may come, and the way to remove them.
struct CoachPage: View {
    let store: FernletStore
    let coach: CoachRecord
    @State private var counts: CoachReceivedCounts?
    @State private var phoneState: CoachPhoneState?
    /// "Later" on the page that asks to pair again.
    @State private var isLater = false
    @State private var isConnecting = false
    @State private var isRemoving = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if phoneState == .needsPairingAgain, !isLater {
                CoachNewPhonePage(name: coach.name, isConnecting: $isConnecting) { isLater = true }
            } else {
                ScrollView { VStack(alignment: .leading, spacing: 18) { page }.padding(18) }
            }
        }
        .onAppear(perform: look)
        .onChange(of: coach) { _, _ in look() }
        .onChange(of: isConnecting) { _, isOpen in if !isOpen { look() } }
        .onChange(of: store.mayShowCoaches) { _, mayShow in if !mayShow { isRemoving = false } }
        .modifier(CoachConnectCover(isOpen: $isConnecting, store: store, onSeeCoaches: { dismiss() }))
        .sheet(isPresented: $isRemoving) {
            CoachRemoveSheet(name: coach.name, remove: { try store.coachBook.remove(coach.id) }, onClose: { isRemoving = false })
                .fernletSheet()
                .worldDesignLanguage()
        }
        .accessibilityIdentifier("coach.page")
    }

    private func look() {
        guard store.mayShowCoaches else { return }
        counts = CoachPageFacts.counts(of: coach, in: store)
        phoneState = CoachPageFacts.phoneState(of: coach, in: store)
    }

    @ViewBuilder private var page: some View {
        let name = CoachMeetName.inSentence(coach.name)
        CoachPageHeader(coach: coach)
        if phoneState == .isOnNewPhone { stillYourCoach(name) }
        if let counts {
            FernletFramedSection(header: Text(verbatim: CoachMeetCopy.from(name))) {
                CoachCountRow(sprite: WorldSprites.calendar, title: CoachMeetCopy.plans, count: counts.plans)
                CoachCountRow(sprite: WorldSprites.bowl, tint: CoachLinkPalette.icon, title: String(localized: "Recipes"), count: counts.recipes)
            }
        }
        FernletFramedSection(header: nil) {
            CoachLinkReceivingRow(coachName: name, read: { try store.coachBook.isReceiving(from: coach.id) },
                                  write: { try store.coachBook.setReceiving($0, from: coach.id) })
        }
        CoachLinkNote(CoachMeetCopy.neverSees(name))
        CoachConnectButton(title: CoachMeetCopy.connect, isConnecting: $isConnecting)
        Button { isRemoving = true } label: {
            Text(verbatim: CoachMeetCopy.remove(name))
                .font(FernletFramedFont.button).foregroundStyle(Color.terracottaInk).multilineTextAlignment(.center).fernletWrappingText()
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("coach.remove")
    }

    /// On a phone the coach hasn't met yet, with the key that came along.
    private func stillYourCoach(_ name: String) -> some View {
        CoachLinkCard(fill: CoachLinkPalette.green) {
            HStack(spacing: 14) {
                WorldSpriteView(sprite: WorldSprites.check, scale: 3, tint: CoachLinkPalette.icon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: CoachMeetCopy.stillYourCoach(name)).font(FernletFramedFont.bodyBold).fernletWrappingText()
                    Text(verbatim: CoachMeetCopy.noPairing).font(FernletFramedFont.body).fernletWrappingText()
                }
                .foregroundStyle(WorldPalette.bark)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The coach's letter and name, and since when.
struct CoachPageHeader: View {
    let coach: CoachRecord
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            CoachMeetBadge(name: coach.name, height: 66)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: CoachLinkCopy.titled(CoachMeetName.inSentence(coach.name)))
                    .font(CoachMeetFont.heading).foregroundStyle(WorldPalette.bark).fernletWrappingText().accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    CoachMeetIcon(sprite: WorldSprites.lock)
                    Text(verbatim: CoachMeetCopy.pairedInPerson(coach.pairedAt))
                        .font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// "Plans, 2". It opens nothing.
struct CoachCountRow: View {
    let sprite: WorldSprite
    var tint: Color?
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 14) {
            CoachMeetIcon(sprite: sprite, tint: tint)
            Text(verbatim: title).font(FernletFramedFont.rowTitle).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: count.formatted()).font(FernletFramedFont.rowValue).foregroundStyle(WorldPalette.dim)
        }
        .padding(.vertical, 13)
        .accessibilityElement(children: .combine)
    }
}

/// "Pair with Sam again": this phone has the coach's name and not the key.
struct CoachNewPhonePage: View {
    let name: String
    @Binding var isConnecting: Bool
    let onLater: () -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachMeetPage {
            CoachMeetHead(sprite: HouseholdPageSprites.phone, title: CoachMeetCopy.pairWithAgain(coach), coach: coach, sentence: CoachMeetCopy.newPhoneSentence(coach))
            CoachMeetLines(lines: [.plans(CoachMeetCopy.stillWork)])
        } footer: {
            CoachConnectButton(title: CoachMeetCopy.connect, kind: .primary, isConnecting: $isConnecting)
            CoachLinkButton(title: CoachMeetCopy.later, kind: .secondary, identifier: "coach.later", action: onLater)
        }
    }
}

/// "Remove Sam?": what stays, and what it takes to connect again.
struct CoachRemoveSheet: View {
    let name: String
    /// Throws, with everything as it was, when it can't be done.
    let remove: () throws -> Void
    let onClose: () -> Void
    @State private var hasFailed = false

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachLinkSheetPage(title: CoachMeetCopy.removeQuestion(coach)) {
            CoachMeetLines(lines: [.plans(CoachMeetCopy.plansAreYours),
                                   .init(sprite: FriendsSprites.people, tint: nil, text: CoachMeetCopy.doesNotTell(coach))])
        } footer: {
            if hasFailed { CoachLinkNote(CoachLinkCopy.notWritten, fill: CoachLinkPalette.yellow) }
            CoachLinkButton(title: CoachMeetCopy.remove(coach), kind: .destructive, identifier: "coach.remove.confirm", action: confirm)
            CoachLinkButton(title: CoachMeetCopy.keep(coach), kind: .secondary, identifier: "coach.remove.keep", action: onClose)
        }
        .accessibilityIdentifier("coach.removeSheet")
    }

    private func confirm() {
        do {
            try remove()
            FernletAuditLog.log("coachPage.removed")
            onClose()
        } catch {
            hasFailed = true
        }
    }
}
