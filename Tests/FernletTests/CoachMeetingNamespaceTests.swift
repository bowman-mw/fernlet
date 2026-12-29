@testable import Fernlet
import FernletCoachPairing
import FernletConnections
import Foundation
import ProximityKit
import Testing

/// The names Fernlet meets a coach's device under. The Coach app reads the same ones, so a changed letter here is a meeting that never happens.
@MainActor struct CoachMeetingNamespaceTests {
    @Test("The hosted session's names are these, letter for letter")
    func goldens() throws {
        let hosted = try #require(ProximityNamespace.coachMeeting.family.hostedSession)
        #expect(hosted.radio.serviceType == "_fernlet-trainee._udp")
        #expect(hosted.radio.alpn == "fernlet-trainee-v1")
        #expect(hosted.joinCommitmentV1.data == Data("coach-trainee.hosted.join-commitment.v1".utf8))
        #expect(hosted.joinTranscriptV1.data == Data("coach-trainee.hosted.join-transcript.v1".utf8))
        #expect(hosted.sessionKeysV1.data == Data("coach-trainee.hosted.session-keys.v1".utf8))
        #expect(hosted.sealedFrameV1.data == Data("coach-trainee.hosted.sealed-frame.v1".utf8))
        #expect(CoachMeetingNames.longestName == 63)
    }

    @Test("The namespace is sound, and is Fernlet's in everything but the hosted session and the length of a name")
    func fernletsOwn() {
        let meeting = ProximityNamespace.coachMeeting, fernlet = ProximityNamespace.fernlet
        #expect(meeting.soundness == .sound)
        #expect(meeting.family.purposes == fernlet.family.purposes)
        #expect(meeting.family.radios == fernlet.family.radios)
        #expect(meeting.family.verifyQR == fernlet.family.verifyQR)
        #expect(meeting.family.vocabulary == fernlet.family.vocabulary)
        #expect(meeting.installation.keychain == fernlet.installation.keychain)
        #expect(meeting.installation.storage == fernlet.installation.storage)
        #expect(meeting.installation.logSubsystem == fernlet.installation.logSubsystem)
        #expect(meeting.installation.peerNames == ProximityNamespace.PeerNames(maxLength: 63, floor: "A friend"))
        #expect(fernlet.installation.peerNames.maxLength == 24)
    }

    @Test("Only this namespace has a hosted session: ProximityKit starts none for the others")
    func nobodyElse() {
        for other in [ProximityNamespace.fernlet, ProximityNamespace.fernlet.forHouseholdCatchUps(), ProximityNamespace.coachMeeting.forHouseholdCatchUps()] {
            #expect(other.family.hostedSession == nil)
            let guest = ProximityGuestSession(namespace: other, limits: ProximityCoachRadio.limits, patience: ProximityCoachRadio.patience)
            #expect(throws: ProximityHostedError.notDeclared) { try guest.startBrowsing() }
            #expect(!guest.isBrowsing)
        }
    }

    @Test("A long name is cut at 63 characters, and the rules take what is left")
    func names() throws {
        let long = String(repeating: "é", count: 80)
        let listed = ProximityDisplayName.peerDisplayName(long, in: .coachMeeting)
        #expect(listed.count == 63)
        #expect(ProximityDisplayName.peerDisplayName(listed, in: .coachMeeting) == listed)
        #expect(try #require(ShownName(listed)).text == listed)
    }

    @Test("The radio takes the longest message of a hand-over and no files")
    func limits() {
        #expect(ProximityCoachRadio.limits.messageBytes == HandOverWire.longestMessage)
        #expect(ProximityCoachRadio.limits.fileBytes == 0)
        #expect(ProximityCoachRadio.patience.dial == .seconds(30))
        #expect(ProximityCoachRadio.patience.answer == .seconds(6))
        #expect(ProximityCoachRadio.patience.extraDials == 2)
        #expect(ProximityCoachRadio.patience.return == .seconds(60))
    }

    @Test("The radio's reasons for an end, in Fernlet's words")
    func ends() {
        #expect(CoachRadioEnd(.left) == .left)
        #expect(CoachRadioEnd(.hostEnded) == .coachEnded)
        #expect(CoachRadioEnd(.refused) == .refused)
        #expect(CoachRadioEnd(.timedOut) == .notReached)
        #expect(CoachRadioEnd(.listingWithdrawn) == .notReached)
        #expect(CoachRadioEnd(.failed("anything")) == .notReached)
        #expect(CoachRadioEnd(.hostNotFound) == .lostForGood)
    }

    @Test("The real radio, never started: nobody is there, nothing can be sent, and it goes when it is let go of")
    func theRealOne() throws {
        var radio: ProximityCoachRadio? = ProximityCoachRadio()
        weak let gone = radio
        var events: [CoachRadioEvent] = []
        radio?.onEvent = { events.append($0) }
        #expect(throws: ProximityHostedError.listingGone) { try radio?.dial("anyone", as: "Alex") }
        #expect(throws: ProximityHostedError.notConnected) { try radio?.send(Data([1])) }
        radio?.leave()
        #expect(radio?.listings.isEmpty == true && events.isEmpty)
        radio = nil
        #expect(gone == nil)
    }

    @Test("The app's Info.plist names the service type, or nothing would ever be found")
    func plist() throws {
        #expect(try NoTrackingBoundaryTests.declaredBonjourServiceTypes().contains(CoachMeetingNames.serviceType))
    }
}
