import FernletLook
import FernletUI
import SwiftUI

/// "Is this your coach Sam?": the device says it is a coach the person has, and Fernlet knows that coach under another key.
struct CoachMeetSamePage: View {
    let question: CoachMeetingQuestion
    /// Whether it is that coach.
    let onAnswer: (Bool) -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(question.coachName)
        CoachMeetPage {
            CoachMeetTwoBadges(question: question)
            VStack(spacing: 10) {
                CoachMeetHeading(title: CoachMeetCopy.isThisYourCoach(coach), coach: coach)
                CoachLinkText(CoachMeetCopy.isThisYourCoachSentence).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            CoachMeetLines(lines: [.check(CoachMeetCopy.takesThePlace(question.pairedAt)), .plans(CoachMeetCopy.staysEitherWay(coach)),
                                   .init(sprite: FriendsSprites.info, tint: nil, text: CoachMeetCopy.notSure)])
        } footer: {
            CoachLinkButton(title: CoachMeetCopy.yesItIs(coach), identifier: "coachMeet.same.yes") { onAnswer(true) }
            CoachLinkButton(title: CoachMeetCopy.noItIsnt, kind: .secondary, identifier: "coachMeet.same.no") { onAnswer(false) }
        }
    }
}

/// The saved coach and the device beside each other, under each other at accessibility text sizes. The names may differ.
struct CoachMeetTwoBadges: View {
    let question: CoachMeetingQuestion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        FernletFramedSection(header: nil) {
            layout {
                badge(question.coachName, CoachMeetCopy.pairedOn(question.pairedAt), fill: WorldPalette.sage)
                if !isStacked {
                    HStack(spacing: 5) {
                        ForEach(0..<5, id: \.self) { _ in Rectangle().fill(WorldPalette.moss).frame(width: 3, height: 3) }
                    }
                    .padding(.top, 32)
                    .accessibilityHidden(true)
                }
                badge(question.deviceName, CoachMeetCopy.thisDevice, fill: WorldPalette.paperLight)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
        }
    }

    private func badge(_ name: String, _ label: String, fill: Color) -> some View {
        VStack(spacing: 6) {
            CoachMeetBadge(name: name, height: 68, fill: fill).accessibilityHidden(true)
            Text(verbatim: label).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
            Text(verbatim: name).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// "You're paired with Sam again".
struct CoachMeetPairedAgainPage: View {
    let name: String
    let onDone: () -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachMeetPage {
            CoachMeetHead(sprite: WorldSprites.check, tint: CoachLinkPalette.icon, title: CoachMeetCopy.pairedAgain(coach), coach: coach,
                          sentence: CoachMeetCopy.justPickNumber(coach), fill: WorldPalette.sage)
            CoachMeetLines(lines: [.init(sprite: WorldSprites.flag, tint: nil, text: CoachMeetCopy.comesNow(coach)), .plans(CoachMeetCopy.stillOnPhone(coach)),
                                   .init(sprite: WorldSprites.gear, tint: nil, text: CoachMeetCopy.whereThePageIs(coach))])
        } footer: {
            CoachLinkButton(title: String(localized: "Done"), identifier: "coachMeet.done", action: onDone)
        }
    }
}
