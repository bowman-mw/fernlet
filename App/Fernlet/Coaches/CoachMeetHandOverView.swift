import FernletCoachLink
import FernletCoachPairing
import FernletLook
import FernletUI
import SwiftUI

/// "Connected to Sam", at the top of a hand-over.
struct CoachMeetConnectedCard: View {
    let name: String
    var detail: String?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        CoachLinkCard(fill: CoachLinkPalette.green) {
            layout {
                CoachMeetBadge(name: name, height: 50, fill: WorldPalette.paperLight)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: CoachMeetCopy.connected(CoachMeetName.inSentence(name)))
                        .font(FernletFramedFont.cardTitle).fernletWrappingText().accessibilityAddTraits(.isHeader)
                    if let detail { Text(verbatim: detail).font(FernletFramedFont.note).fernletWrappingText() }
                }
                .foregroundStyle(WorldPalette.bark)
                .frame(maxWidth: .infinity, alignment: .leading)
                CoachMeetIcon(sprite: WorldSprites.lock)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Things are coming over.
struct CoachMeetWorkingPage: View {
    let name: String
    let things: CoachMeetThings
    let onStop: () -> Void

    var body: some View {
        CoachMeetPage {
            CoachMeetConnectedCard(name: name, detail: CoachMeetCopy.keepClose)
            CoachMeetItemsSection(things: things, coach: CoachMeetName.inSentence(name), moment: .comingOver)
            if things.videos.contains(where: { $0.reply == nil }) { CoachMeetFoot(text: CoachMeetCopy.carryOn) }
        } footer: {
            CoachLinkButton(title: String(localized: "Stop"), kind: .secondary, identifier: "coachMeet.stop", action: onStop)
        }
    }
}

/// Everything is here, and what is left to choose.
struct CoachMeetArrivedPage: View {
    let name: String
    let things: CoachMeetThings
    /// The coach's device gave all it had.
    let hasAll: Bool
    let question: CoachMeetQuestion?
    let onChoose: (CoachMeetQuestion) -> Void
    /// Opens the copy with this id. Nil where nobody can show it.
    var onSeeCopy: ((UUID) -> Void)?
    let onDone: () -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachMeetPage {
            CoachMeetConnectedCard(name: name, detail: hasAll && things.isAllHere ? CoachMeetCopy.everythingIsHere(coach) : nil)
            CoachMeetItemsSection(things: things, coach: coach, moment: .over, changed: question)
            if things.copyToSee != nil { CoachMeetFoot(text: CoachMeetCopy.whereCopyIs(coach)) }
        } footer: {
            if let question {
                CoachLinkButton(title: question.button, identifier: "coachMeet.choose") { onChoose(question) }
            }
            if let copy = things.copyToSee, let onSeeCopy {
                CoachLinkButton(title: CoachMeetCopy.seeCopy, kind: question == nil ? .primary : .secondary, identifier: "coachMeet.seeCopy") { onSeeCopy(copy) }
            }
            CoachLinkButton(title: String(localized: "Done"), kind: question == nil && !(things.copyToSee != nil && onSeeCopy != nil) ? .primary : .secondary, identifier: "coachMeet.done", action: onDone)
        }
    }
}

/// "Lost the connection to Sam", with what had come.
struct CoachMeetCutOffPage: View {
    let name: String
    let things: CoachMeetThings
    /// The radio still looks for that device.
    let mayComeBack: Bool
    let onAgain: () -> Void
    let onClose: () -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(name)
        CoachMeetPage {
            CoachMeetHead(sprite: FriendsSprites.people, title: CoachMeetCopy.lost(coach), coach: coach, sentence: CoachMeetCopy.standCloser)
            if mayComeBack { ProgressView().tint(WorldPalette.mossInk).frame(maxWidth: .infinity) }
            CoachMeetItemsSection(things: things, coach: coach, moment: .cutOff)
            if let exercise = things.exerciseWithoutVideo { CoachMeetFoot(text: CoachMeetCopy.ownVersion(of: exercise)) }
        } footer: {
            CoachLinkButton(title: CoachMeetCopy.connectAgain, identifier: "coachMeet.connectAgain", action: onAgain)
            CoachLinkButton(title: CoachMeetCopy.fineForNow, kind: .secondary, identifier: "coachMeet.close", action: onClose)
        }
    }
}

/// "Not enough room for 2 videos". What else came is saved.
struct CoachMeetNoRoomPage: View {
    let name: String
    let things: CoachMeetThings
    let onAgain: () -> Void
    let onClose: () -> Void

    var body: some View {
        let coach = CoachMeetName.inSentence(name), videos = things.withoutRoom
        let missing = videos.reduce(0) { $0 + $1.file.bytes - $1.here }
        CoachMeetPage {
            CoachMeetHead(sprite: WorldSprites.disposableCamera, title: CoachMeetCopy.noRoom(videos.count),
                          sentence: CoachMeetCopy.noRoomSentence(CoachMeetCopy.size(missing), isOne: videos.count == 1))
            CoachMeetItemsSection(things: things, coach: coach, moment: .over)
            CoachLinkText(CoachMeetCopy.freeUpThenAgain(coach, isOne: videos.count == 1))
        } footer: {
            CoachLinkButton(title: String(localized: "Try again"), identifier: "coachMeet.tryAgain", action: onAgain)
            CoachLinkButton(title: CoachMeetCopy.nextTime, kind: .secondary, identifier: "coachMeet.close", action: onClose)
        }
    }
}

/// Something needs a newer Fernlet. What else came is saved.
struct CoachMeetUpdatePage: View {
    let name: String
    let things: CoachMeetThings
    let onClose: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        CoachMeetPage {
            CoachMeetHead(sprite: HouseholdPageSprites.phone, title: title, sentence: sentence)
            CoachMeetItemsSection(things: things, coach: CoachMeetName.inSentence(name), moment: .over)
            CoachMeetFoot(text: CoachMeetCopy.updateNow)
        } footer: {
            CoachLinkButton(title: CoachLinkRefusalView.openStore, identifier: "coachMeet.appStore") {
                if let store = CoachLinkRefusalView.appStore { openURL(store) }
            }
            CoachLinkButton(title: CoachMeetCopy.nextTime, kind: .secondary, identifier: "coachMeet.close", action: onClose)
        }
    }

    /// "…to get this plan" only where a plan is what can't be read.
    private var title: String {
        things.items.contains { $0.reply == .needsUpdate && $0.kind == .plan } ? CoachMeetCopy.updateForPlan : CoachLinkRefusalView.updateWords(isRecipe: false).title
    }

    /// Says that nothing was saved, so only where that is so.
    private var sentence: String? {
        guard things.items.count == 1, things.files.isEmpty, let only = things.items.first, only.kind != .copy else { return nil }
        return CoachLinkRefusalView.updateWords(isRecipe: only.kind == .recipe).sentence
    }
}
