import FernletCoachPairing
import Foundation
import ProximityKit

nonisolated extension ProximityNamespace {

    /// What Fernlet meets a coach's device under: Fernlet's own namespace with the hosted session stated, whose names the
    /// Coach app reads from the same place (`CoachMeetingNames`).
    ///
    /// ``fernlet`` states no hosted session, so ProximityKit refuses to start one for any other part of the app. A guest of a hosted
    /// session keeps no key and writes no file, so of the installation only the log's name and the rule for names count here.
    public nonisolated static let coachMeeting = ProximityNamespace(
        family: Family(
            purposes: Family.fernlet.purposes,
            radios: Family.fernlet.radios,
            verifyQR: Family.fernlet.verifyQR,
            vocabulary: Family.fernlet.vocabulary,
            hostedSession: HostedSession(
                radio: Radio(serviceType: CoachMeetingNames.serviceType, alpn: CoachMeetingNames.alpn),
                joinCommitmentV1: CoachMeetingNames.joinCommitment,
                joinTranscriptV1: CoachMeetingNames.joinTranscript,
                sessionKeysV1: CoachMeetingNames.sessionKeys,
                sealedFrameV1: CoachMeetingNames.sealedFrame
            )
        ),
        installation: Installation(
            keychain: Installation.fernletApp.keychain,
            storage: Installation.fernletApp.storage,
            logSubsystem: Installation.fernletApp.logSubsystem,
            peerNames: PeerNames(maxLength: CoachMeetingNames.longestName, floor: PeerNames.fernlet.floor)
        )
    )
}
