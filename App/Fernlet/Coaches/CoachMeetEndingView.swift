import FernletLook
import FernletUI
import SwiftUI

/// Everything on a page that says why Fernlet and a coach's device aren't connected: an icon, a heading, a
/// sentence, what to do, and up to two buttons.
struct CoachMeetEnding {
    /// What a button does.
    enum Act { case tryAgain, lookAgain, scanAgain, pairAgain, seeCoaches, close }

    /// The icon; nil draws ``sign``.
    var sprite: WorldSprite?
    var sign = "≠"
    let title: String
    let sentence: String
    let lines: [CoachMeetLines.Line]
    /// The main button and the one under it.
    let acts: (Act, Act?)
    /// The radio still looks for that device.
    var mayComeBack = false

    /// Nil for a page that isn't one of these.
    @MainActor init?(_ page: CoachMeetingPage, coach: String) {
        typealias Copy = CoachMeetCopy
        switch page {
        case .declined:
            self.init(FriendsSprites.people, Copy.declined(coach), Copy.declinedSentence, [.check(Copy.areYouWith(coach)), .check(Copy.pickNumber(coach))], (.lookAgain, .close))
        case .pairingStopped(let mayComeBack):
            self.init(FriendsSprites.people, Copy.stopped, Copy.stoppedSentence(coach), [.check(Copy.standClose), .check(Copy.newNumber(coach))], (.tryAgain, .close))
            self.mayComeBack = mayComeBack
        case .notSaved:
            self.init(HouseholdPageSprites.phone, Copy.notSaved, Copy.notSavedSentence(coach), [.check(Copy.freeUpSpace), .check(Copy.thenPairAgain(coach))], (.tryAgain, .close))
        case .coachesFull(let isUntold):
            let most = CoachBook.maxCoaches.formatted()
            self.init(nil, Copy.full(most), Copy.fullSentence(coach), [.plans(Copy.stayWhenRemoved)] + (isUntold ? [.check(Copy.nothingShared)] : []), (.seeCoaches, .close))
            sign = most
        case .codeExpired:
            self.init(CoachMeetSprites.clock, Copy.ranOut, Copy.ranOutSentence, [.check(Copy.askNewCode(coach)), .check(Copy.scanThatOne)], (.scanAgain, .close))
        case .mismatch:
            self.init(nil, Copy.notPairedTitle, Copy.mismatchSentence(coach), [
                .check(Copy.startAgain(coach)), .check(Copy.pickNumberNow(coach)), .init(sprite: WorldSprites.xx, tint: WorldPalette.iconInk, text: Copy.somewhereElse),
            ], (.tryAgain, .close))
        case .unreached:
            self.init(FriendsSprites.people, Copy.noAnswer(coach), Copy.noAnswerSentence(coach), [.plans(Copy.plansStay(coach)), .check(Copy.aMinute)], (.tryAgain, .pairAgain))
        case .removedDevice:
            self.init(HouseholdPageSprites.phone, Copy.removedDevice(coach), Copy.removedDeviceSentence(coach),
                      [.check(Copy.anotherDevice(coach)), .plans(Copy.plansStay(coach))], (.lookAgain, .close))
        case .notExpected:
            self.init(FriendsSprites.people, Copy.notConnected(coach), Copy.notExpectedSentence(coach),
                      [.check(Copy.startFromPage(coach)), .check(Copy.ifAlready(coach)), .plans(Copy.plansStay(coach))], (.tryAgain, .pairAgain))
        case .notSame(let saved):
            let kept = CoachMeetName.inSentence(saved)
            self.init(FriendsSprites.people, Copy.notPairedTitle, Copy.notSameSentence, [.check(Copy.stillThere(kept)), .check(Copy.sayYesNextTime(kept))], (.close, nil))
        case .oldCoach:
            self.init(WorldSprites.flag, Copy.coachIsOld(coach), Copy.coachIsOldSentence(coach), [.check(Copy.stillWorks(coach)), .check(Copy.onceUpdated(coach))], (.lookAgain, .close))
        case .nobody, .list, .waitingForCoach, .scan, .cameraOff, .compare, .paired, .sameCoach, .pairedAgain, .working, .arrived, .cutOff, .noRoom, .oldSelf: return nil
        }
    }

    private init(_ sprite: WorldSprite?, _ title: String, _ sentence: String, _ lines: [CoachMeetLines.Line], _ acts: (Act, Act?)) {
        (self.sprite, self.title, self.sentence, self.lines, self.acts) = (sprite, title, sentence, lines, acts)
    }
}

/// The page of a ``CoachMeetEnding``.
struct CoachMeetEndingPage: View {
    let ending: CoachMeetEnding
    /// The coach's name in its words.
    let coach: String
    let onAct: (CoachMeetEnding.Act) -> Void

    var body: some View {
        CoachMeetPage {
            CoachMeetHead(title: ending.title, coach: coach, sentence: ending.sentence) {
                if let sprite = ending.sprite { WorldSpriteView(sprite: sprite, scale: 5) } else { CoachLinkMark(text: ending.sign, size: ending.sign.count > 1 ? 34 : 46) }
            }
            if ending.mayComeBack { ProgressView().tint(WorldPalette.mossInk).frame(maxWidth: .infinity) }
            CoachMeetLines(lines: ending.lines)
        } footer: {
            button(ending.acts.0, kind: .primary)
            if let second = ending.acts.1 { button(second, kind: .secondary) }
        }
    }

    private func button(_ act: CoachMeetEnding.Act, kind: FernletActionPillKind) -> some View {
        let (title, identifier) = switch act {
        case .tryAgain: (String(localized: "Try again"), "coachMeet.tryAgain")
        case .lookAgain: (CoachMeetCopy.lookAgain, "coachMeet.lookAgain")
        case .scanAgain: (CoachMeetCopy.scanAgain, "coachMeet.scanAgain")
        case .pairAgain: (CoachMeetCopy.pairAgain, "coachMeet.pairAgain")
        case .seeCoaches: (CoachMeetCopy.seeYourCoaches, "coachMeet.seeCoaches")
        case .close: (String(localized: "Close"), "coachMeet.close")
        }
        return CoachLinkButton(title: title, kind: kind, identifier: identifier) { onAct(act) }
    }
}
