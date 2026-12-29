import FernletLook
import FernletUI
import SwiftUI

/// The pages of ``CoachMeetView`` while a check-in is handed over, in place of the meeting's own.
struct CoachCheckInHandOverPage: View {
    let page: CoachCheckInHandOver.Page
    /// The coach's name.
    let name: String
    let onAgain: () -> Void
    let onDone: () -> Void
    let onClose: () -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        switch page {
        case .handing(let sent, let all): handing(sent: sent, of: all, coach: coach)
        case .handed(let date): handed(date, coach: coach)
        case .dropped: dropped(coach)
        case .noKey: notTaken(coach, hasNoKey: true)
        case .notTaken: notTaken(coach, hasNoKey: false)
        case .coachIsOld:
            if let ending = CoachMeetEnding(.oldCoach, coach: coach) {
                CoachMeetEndingPage(ending: ending, coach: coach) { if $0 == .tryAgain { onAgain() } else { onClose() } }
            }
        }
    }

    private func handing(sent: Int, of all: Int, coach: String) -> some View {
        CoachMeetPage {
            CoachMeetConnectedCard(name: name, detail: CoachMeetCopy.keepClose)
            FernletFramedSection(header: Text(verbatim: CoachCheckInCopy.goingTo(coach))) {
                VStack(alignment: .leading, spacing: 9) {
                    CoachCheckInRowWords(sprite: CoachCheckInSprites.bubble, title: CoachCheckInCopy.yourCheckIn, detail: CoachMeetCopy.amount(sent, of: all), isBold: true)
                    CoachMeetBar(part: all > 0 ? min(1, Double(sent) / Double(all)) : 0)
                }
                .padding(.vertical, 11)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier("coachCheckIn.handing")
            }
            CoachMeetFoot(text: CoachCheckInCopy.ifYouStop(coach))
        } footer: {
            CoachLinkButton(title: String(localized: "Stop"), kind: .secondary, identifier: "coachCheckIn.stop", action: onClose)
        }
    }

    private func handed(_ date: Date, coach: String) -> some View {
        CoachMeetPage {
            CoachMeetHead(sprite: WorldSprites.check, tint: CoachLinkPalette.icon, title: CoachCheckInCopy.hasIt(coach), coach: coach,
                          sentence: CoachCheckInCopy.handedOver(date), fill: CoachLinkPalette.green)
            CoachMeetLines(lines: [.init(sprite: WorldSprites.diary, tint: nil, text: CoachCheckInCopy.keepsOnlyList),
                                   .init(sprite: CoachCheckInSprites.bubble, text: CoachCheckInCopy.askToDelete(coach))])
        } footer: {
            CoachLinkButton(title: String(localized: "Done"), identifier: "coachCheckIn.done", action: onDone)
        }
    }

    private func dropped(_ coach: String) -> some View {
        CoachMeetPage {
            CoachMeetHead(sprite: FriendsSprites.people, title: CoachMeetCopy.lost(coach), coach: coach, sentence: CoachCheckInCopy.noneReached(coach))
            CoachMeetLines(lines: [.init(sprite: FriendsSprites.people, text: CoachMeetCopy.standCloser),
                                   .init(sprite: WorldSprites.diary, tint: nil, text: CoachCheckInCopy.stillReady)])
        } footer: {
            CoachLinkButton(title: CoachMeetCopy.connectAgain, identifier: "coachCheckIn.connectAgain", action: onAgain)
            notNow
        }
    }

    private func notTaken(_ coach: String, hasNoKey: Bool) -> some View {
        CoachMeetPage {
            CoachMeetHead(sprite: WorldSprites.lock, title: CoachCheckInCopy.cannotTakeYet(coach), coach: coach,
                          sentence: hasNoKey ? CoachCheckInCopy.noKeySentence : CoachCheckInCopy.didNotGo)
            if hasNoKey {
                CoachMeetLines(lines: [.init(sprite: CoachMeetSprites.clock, tint: nil, text: CoachCheckInCopy.fewMinutes),
                                       .init(sprite: HouseholdPageSprites.phone, tint: nil, text: CoachCheckInCopy.anotherDevice(coach))])
            }
        } footer: {
            CoachLinkButton(title: String(localized: "Try again"), identifier: "coachCheckIn.tryAgain", action: onAgain)
            notNow
        }
    }

    private var notNow: some View {
        CoachLinkButton(title: String(localized: "Not now"), kind: .secondary, identifier: "coachCheckIn.notNow", action: onClose)
    }
}

extension CoachCheckInHandOver.Page {
    /// Tells one page from the next, with nothing of how far it has come.
    var id: String {
        switch self {
        case .handing: "checkIn.handing"
        case .handed: "checkIn.handed"
        case .dropped: "checkIn.dropped"
        case .noKey: "checkIn.noKey"
        case .notTaken: "checkIn.notTaken"
        case .coachIsOld: "checkIn.coachIsOld"
        }
    }
}
