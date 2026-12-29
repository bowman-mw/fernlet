import FernletCoachPairing
import FernletLook
import FernletUI
import SwiftUI

/// "Waiting for Sam": the coach has to say yes on their screen.
struct CoachMeetWaitingPage: View {
    /// As the coach's device calls them.
    let name: String
    let number: String
    /// What the coach's screen calls the person.
    let ownName: String
    let onCancel: () -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachMeetPage {
            VStack(spacing: 0) {
                CoachMeetRings(name: name)
                CoachMeetHeading(title: CoachMeetCopy.waitingFor(coach), coach: coach)
                CoachLinkText(CoachMeetCopy.hasToSayYes(coach, number: number)).multilineTextAlignment(.center).padding(.top, 8)
            }
            .frame(maxWidth: .infinity)
            CoachMeetLines(lines: [.init(sprite: WorldSprites.lock, tint: nil, text: CoachMeetCopy.onlyTheName(ownName)), .check(CoachMeetCopy.keepOpen)])
        } footer: {
            CoachLinkButton(title: String(localized: "Cancel"), kind: .secondary, identifier: "coachMeet.cancel", action: onCancel)
        }
    }
}

/// The coach's letter inside dashed rings. Decoration.
struct CoachMeetRings: View {
    let name: String

    var body: some View {
        ZStack {
            ForEach([220, 172, 128] as [CGFloat], id: \.self) { height in
                WorldCornerHexShape().fill(WorldPalette.sage.opacity(0.5))
                    .overlay(WorldCornerHexShape().stroke(WorldPalette.moss, style: StrokeStyle(lineWidth: 2, dash: [2, 5])))
                    .frame(width: height * 0.9, height: height)
            }
            CoachMeetBadge(name: name, height: 84, fill: WorldPalette.paperLight)
        }
        .padding(.vertical, 12)
        .accessibilityHidden(true)
    }
}

/// "Is this Sam's safety code?": six digits on tiles, and what pairing means.
struct CoachMeetCheckPage: View {
    let name: String
    let code: SafetyCode
    /// The person has said that they match, and the coach hasn't yet.
    let isWaiting: Bool
    let onMatch: () -> Void
    let onDifferent: () -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachMeetPage {
            CoachMeetHead(title: CoachMeetCopy.isThis(coach), coach: coach, fill: WorldPalette.sage) { CoachLinkMark(text: CoachMeetName.letter(name), size: 40) }
            CoachMeetCodeTiles(digits: code.digits)
            CoachLinkText(CoachMeetCopy.lookAt(coach), isQuiet: true).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            CoachMeetLines(header: CoachMeetCopy.canDo(coach), lines: [
                .check(CoachMeetCopy.canSend), .init(sprite: WorldSprites.xx, tint: WorldPalette.iconInk, text: CoachMeetCopy.neverSees),
            ])
            CoachMeetFoot(text: CoachMeetCopy.onceOnly(coach))
        } footer: {
            Button(action: onMatch) {
                HStack(spacing: 8) {
                    if isWaiting { ProgressView().tint(WorldPalette.onAccent) } else { WorldSpriteView(sprite: WorldSprites.check, scale: 2, tint: WorldPalette.onAccent) }
                    Text(verbatim: CoachMeetCopy.match)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.primary))
            .disabled(isWaiting)
            .accessibilityIdentifier("coachMeet.match")
            CoachLinkButton(title: CoachMeetCopy.different, kind: .secondary, identifier: "coachMeet.different", action: onDifferent)
        }
    }
}

/// The safety code: a tile for each digit, three and three. VoiceOver hears "Safety code" and the digits one by one.
struct CoachMeetCodeTiles: View {
    let digits: String

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(digits.enumerated()), id: \.offset) { place, digit in
                Text(verbatim: String(digit))
                    .font(Font.custom(FernletFontName.frauncesSemiBold, size: 30, relativeTo: .title))
                    .monospacedDigit()
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                    .foregroundStyle(WorldPalette.bark)
                    .frame(maxWidth: 44, minHeight: 54)
                    .background(WorldPalette.sage, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WorldPalette.ink, lineWidth: 2.5))
                    .padding(.leading, place == digits.count / 2 ? 12 : 0)
            }
        }
        // The row is as wide as the phone lets it be.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: CoachMeetCopy.spokenCode(digits)))
        .accessibilityIdentifier("coachMeet.code")
    }
}

/// "You're paired with Sam".
struct CoachMeetPairedPage: View {
    let name: String
    let onDone: () -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachMeetPage {
            CoachMeetHead(sprite: WorldSprites.check, tint: CoachLinkPalette.icon, title: CoachMeetCopy.paired(coach), coach: coach,
                          sentence: CoachMeetCopy.pairedSentence(coach), fill: WorldPalette.sage)
            CoachMeetLines(lines: [.init(sprite: WorldSprites.flag, tint: nil, text: CoachMeetCopy.comesNow(coach)),
                                   .init(sprite: WorldSprites.gear, tint: nil, text: CoachMeetCopy.whereThePageIs(coach))])
        } footer: {
            CoachLinkButton(title: String(localized: "Done"), identifier: "coachMeet.done", action: onDone)
        }
    }
}
