@testable import Fernlet
import FernletCoachPairing
import Foundation
import Testing

/// Which page each stage and each ending has. Every case is walked, so a new one without a page is noticed.
struct CoachMeetingPageTests {
    @Test("Every ending of a pairing has its page, whichever device ended it")
    func pairingEndings() {
        let stopped = CoachMeetingPage.pairingStopped(mayComeBack: false)
        let pages: [PairingEnding: CoachMeetingPage] = [
            .declined: .declined, .codeExpired: .codeExpired(canScanAgain: false),
            .saidDifferent: .mismatch, .notGenuine: .mismatch, .wrongProof: .mismatch, .otherVersion: .oldCoach,
            .cancelled: stopped, .noAnswer: stopped, .tooManyTries: stopped, .outOfTurn: stopped, .couldNotSign: stopped, .couldNotSave: stopped,
        ]
        #expect(Set(pages.keys) == Set(PairingEnding.allCases))
        for (ending, page) in pages {
            for side in [PairingSide.thisDevice, .theOther] {
                // The radio's end follows from it and changes nothing.
                for end in [nil] + CoachRadioEnd.allCases.map(Optional.some) {
                    let isHere = ending == .couldNotSave && side == .thisDevice
                    #expect(CoachMeetingFacts(pairing: .ended(ending, by: side), radioEnd: end).page == (isHere ? .notSaved : page))
                }
            }
        }
    }

    @Test("Every ending of a hand-over has its page")
    func handOverEndings() {
        let pages: [HandOverEnding: CoachMeetingPage] = [
            .cancelled: .cutOff(mayComeBack: false), .thisIsTooOld: .oldSelf, .otherIsTooOld: .oldCoach,
            .noAnswer: .unreached, .notGenuine: .unreached, .unknownPhone: .notExpected, .removedDevice: .removedDevice,
            .outOfTurn: .unreached, .couldNotSign: .unreached, .notKept: .unreached,
        ]
        #expect(Set(pages.keys) == Set(HandOverEnding.allCases))
        for (ending, page) in pages {
            for end in [nil] + CoachRadioEnd.allCases.map(Optional.some) {
                #expect(CoachMeetingFacts(handOver: .ended(ending, by: .thisDevice), radioEnd: end, hasMet: true).page == page)
            }
        }
        // Said by the coach's device, "this" is the coach's app.
        #expect(CoachMeetingFacts(handOver: .ended(.thisIsTooOld, by: .theOther)).page == .oldCoach)
        #expect(CoachMeetingFacts(handOver: .ended(.otherIsTooOld, by: .theOther)).page == .oldSelf)
        #expect(CoachMeetingFacts(handOver: .ended(.cancelled, by: .theOther), hasMet: true).page == .cutOff(mayComeBack: false))
    }

    @Test("The radio's end counts where the rules have none")
    func radioEnds() {
        for end in CoachRadioEnd.allCases {
            for stage in [PhoneStage.connecting, .waitingForCoach, .scanning(nil), .checking, .lost] {
                #expect(CoachMeetingFacts(pairing: stage, radioEnd: end).page == (end == .refused ? .declined : .pairingStopped(mayComeBack: false)))
            }
            #expect(CoachMeetingFacts(handOver: .connecting, radioEnd: end).page == .unreached)
            #expect(CoachMeetingFacts(handOver: .lost, radioEnd: end).page == .unreached)
            #expect(CoachMeetingFacts(handOver: .lost, radioEnd: end, hasMet: true).page == .cutOff(mayComeBack: false))
            #expect(CoachMeetingFacts(handOver: .finished, radioEnd: end, hasMet: true).page == .arrived)
        }
    }

    @Test("A question that is open, answered yes, or never answered")
    func question() {
        let asked = CoachMeetingQuestion(coachName: "Sam", pairedAt: .distantPast, deviceName: "Sam B.")
        #expect(CoachMeetingFacts(pairing: .finishing, handOver: .asking(UUID()), question: asked).page == .sameCoach(asked))
        #expect(CoachMeetingFacts(handOver: .asking(UUID()), radioEnd: .lostForGood, question: asked).page == .notSame(coach: "Sam"))
        for ending in HandOverEnding.allCases {
            #expect(CoachMeetingFacts(handOver: .ended(ending, by: .theOther), question: asked).page == .notSame(coach: "Sam"))
        }
        #expect(CoachMeetingFacts(handOver: .connected(everythingIsHere: true), hasMet: true, question: asked, isSameAgain: true).page == .pairedAgain)
        #expect(CoachMeetingFacts(handOver: .connected(everythingIsHere: true), hasMet: true, hasItems: true, question: asked, isSameAgain: true).page == .arrived)
        #expect(CoachMeetingFacts(handOver: .ended(.removedDevice, by: .thisDevice), hasMet: true, question: asked, isSameAgain: true).page == .removedDevice)
    }

    @Test("The stages of a pairing")
    func pairingStages() {
        #expect(CoachMeetingFacts().page == nil)
        #expect(CoachMeetingFacts(pairing: .connecting).page == .waitingForCoach)
        #expect(CoachMeetingFacts(pairing: .waitingForCoach).page == .waitingForCoach)
        #expect(CoachMeetingFacts(pairing: .scanning(nil)).page == .scan(isChecking: false))
        #expect(CoachMeetingFacts(pairing: .scanning(.notACoachCode)).page == .scan(isChecking: false))
        #expect(CoachMeetingFacts(pairing: .scanning(.codeRanOut)).page == .codeExpired(canScanAgain: true))
        #expect(CoachMeetingFacts(pairing: .scanning(.codeRanOut), isScanningAgain: true).page == .scan(isChecking: false))
        #expect(CoachMeetingFacts(pairing: .scanning(nil), isCameraOff: true).page == .cameraOff)
        #expect(CoachMeetingFacts(pairing: .checking).page == .scan(isChecking: true))
        #expect(CoachMeetingFacts(pairing: .lost).page == .pairingStopped(mayComeBack: true))
    }

    @Test("The stages of a hand-over, alone and straight after a pairing")
    func handOverStages() {
        #expect(CoachMeetingFacts(handOver: .connecting).page == nil, "the list stays, with its row")
        #expect(CoachMeetingFacts(handOver: .connecting, hasMet: true).page == .working)
        #expect(CoachMeetingFacts(handOver: .connected(everythingIsHere: false), hasMet: true).page == .working)
        #expect(CoachMeetingFacts(handOver: .connected(everythingIsHere: true), hasMet: true).page == .arrived)
        #expect(CoachMeetingFacts(handOver: .connected(everythingIsHere: false), hasMet: true, hasItems: true, needsUpdate: true).page == .working)
        #expect(CoachMeetingFacts(handOver: .connected(everythingIsHere: true), hasMet: true, hasItems: true, needsUpdate: true).page == .oldSelf)
        #expect(CoachMeetingFacts(handOver: .finished, hasMet: true, hasItems: true, needsUpdate: true).page == .oldSelf)
        #expect(CoachMeetingFacts(handOver: .lost, hasMet: true).page == .cutOff(mayComeBack: true))
    }
}
