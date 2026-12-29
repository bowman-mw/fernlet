import FernletLook
import FernletUI
import SwiftUI

/// "Check-ins" on a coach's page: the last one, the way to a new one, and what was sent.
struct CoachCheckInCard: View {
    let store: FernletStore
    let coach: CoachRecord
    let memory: CoachCheckInMemory
    let onMake: () -> Void

    var body: some View {
        FernletFramedSection(header: nil) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    CoachMeetIcon(sprite: CoachCheckInSprites.bubble, tint: CoachLinkPalette.icon)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: CoachCheckInCopy.checkIns).font(FernletFramedFont.rowTitle).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                        if let last = memory.sent.first {
                            Text(verbatim: CoachCheckInCopy.lastSent(last.at)).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                CoachLinkButton(title: CoachCheckInCopy.make, sprite: WorldSprites.penInk, identifier: "coachCheckIn.make", action: onMake)
            }
            .padding(.vertical, 13)
            if !memory.sent.isEmpty {
                NavigationLink { CoachCheckInsSentPage(store: store, coach: coach) } label: {
                    CoachCountRow(sprite: WorldSprites.diary, title: CoachCheckInCopy.whatYouSent, count: memory.sent.count, isInButton: true)
                }
                .buttonStyle(FernletRowButtonStyle())
                .accessibilityIdentifier("coachCheckIn.sent")
            }
        }
    }
}

/// "What you’ve sent": when, and which kinds of things. It closes when nothing about a coach may be shown.
struct CoachCheckInsSentPage: View {
    let store: FernletStore
    let coach: CoachRecord
    @State private var sent: [CoachCheckInMemory.Sent] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if store.mayShowCoaches, !sent.isEmpty {
                    FernletFramedSection(header: nil) { ForEach(sent) { row($0) } }
                    CoachMeetFoot(text: CoachCheckInCopy.keepsList(CoachMeetName.inSentence(coach.name)))
                }
            }
            .padding(18)
        }
        .fernletPageBackground()
        .fernletPushedPage(verbatim: CoachCheckInCopy.whatYouSent)
        .onAppear {
            sent = CoachPageFacts.checkIns(of: coach, in: store)?.sent ?? []
            if sent.isEmpty { dismiss() }
        }
        .onChange(of: store.mayShowCoaches) { _, mayShow in if !mayShow { dismiss() } }
        .accessibilityIdentifier("coachCheckIn.sentPage")
    }

    private func row(_ one: CoachCheckInMemory.Sent) -> some View {
        HStack(spacing: 14) {
            CoachMeetIcon(sprite: CoachCheckInSprites.bubble, tint: CoachLinkPalette.icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: CoachLinkCopy.day(one.at)).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                Text(verbatim: CoachCheckInCopy.contents(one.parts)).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}
