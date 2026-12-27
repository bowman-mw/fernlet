import FernletCoachPairing

/// Which page is up while Fernlet meets a coach. Who it is about is in ``CoachMeeting/coachName`` and ``CoachMeeting/coachNumber``, and what
/// came in ``CoachMeeting/items``.
nonisolated enum CoachMeetingPage: Equatable, Sendable {
    /// Nobody is listed. Also when iOS doesn't let Fernlet use the local network: the radio doesn't say so.
    case nobody
    /// The list, also while a saved coach's device is dialled and proves who it is. `knowsSomeone`: a row has the name of a saved coach.
    case list(knowsSomeone: Bool)
    /// The coach has to say yes on their screen.
    case waitingForCoach
    /// The camera. `isChecking`: a code was read, and the coach's device looks at the proof.
    case scan(isChecking: Bool)
    case cameraOff
    /// `canScanAgain`: the pairing goes on with a new code. If not, it starts over from the list.
    case codeExpired(canScanAgain: Bool)
    /// The safety code to compare. `isWaiting`: this person has said that they match.
    case compare(SafetyCode, isWaiting: Bool)
    case declined
    case mismatch
    /// `mayComeBack`: the radio still looks for that device, and the page changes by itself when it is there again.
    case pairingStopped(mayComeBack: Bool)
    /// Paired just now, and nothing has come yet.
    case paired
    /// Things are coming over.
    case working
    case arrived
    /// `mayComeBack`: as for ``pairingStopped(mayComeBack:)``.
    case cutOff(mayComeBack: Bool)
    /// This Fernlet can't read what the coach has.
    case oldSelf
    /// The two apps have other versions of the rules, and as far as this phone can tell the coach's is older.
    case oldCoach
    /// The coach's device didn't answer, or it isn't one this phone is paired with.
    case unreached
    /// The coach has taken this device off their list.
    case removedDevice
    /// The coach's device answered, but doesn't know this phone.
    case notExpected

    /// Tells one page from the next, with nothing of what is on it.
    var id: String {
        switch self {
        case .nobody: "nobody"
        case .list: "list"
        case .waitingForCoach: "waitingForCoach"
        case .scan: "scan"
        case .cameraOff: "cameraOff"
        case .codeExpired: "codeExpired"
        case .compare: "compare"
        case .declined: "declined"
        case .mismatch: "mismatch"
        case .pairingStopped: "pairingStopped"
        case .paired: "paired"
        case .working: "working"
        case .arrived: "arrived"
        case .cutOff: "cutOff"
        case .oldSelf: "oldSelf"
        case .oldCoach: "oldCoach"
        case .unreached: "unreached"
        case .removedDevice: "removedDevice"
        case .notExpected: "notExpected"
        }
    }
}

extension CoachMeetingPage: CoachUnprinted {
    nonisolated var description: String { id }
}

/// Everything that decides which page an attempt shows: what the rules and the radio say, and the little that only this screen knows.
nonisolated struct CoachMeetingFacts {
    /// Nil in a hand-over with a saved coach.
    var pairing: PhoneStage?
    /// Nil until the hand-over starts.
    var handOver: HandOverPhoneStage?
    /// Nil while something may still come over the radio.
    var radioEnd: CoachRadioEnd?
    /// The coach's device proved who it is in this hand-over.
    var hasMet = false
    var hasItems = false
    /// Something came that this Fernlet is too old for.
    var needsUpdate = false
    var isCameraOff = false
    /// "Scan again" was tapped after a code ran out.
    var isScanningAgain = false
    /// The code on the screen, kept for the moment between both people's yes and the pairing being saved.
    var shownCode: SafetyCode?

    /// The page, or nil while the list stays up.
    var page: CoachMeetingPage? {
        if let handOver { return page(in: handOver) }
        return pairing.map { page(in: $0) }
    }

    private var mayComeBack: Bool { radioEnd == nil }

    // MARK: A pairing

    private func page(in stage: PhoneStage) -> CoachMeetingPage {
        switch stage {
        // The rules' own ending counts before the radio's, which only follows from it.
        case .ended(let ending, _): return Self.page(for: ending)
        case .paired: return .paired
        case .lost: return radioEnd == .refused ? .declined : .pairingStopped(mayComeBack: mayComeBack)
        case .connecting, .waitingForCoach, .scanning, .checking, .comparing, .finishing: break
        }
        if let radioEnd { return radioEnd == .refused ? .declined : .pairingStopped(mayComeBack: false) }
        switch stage {
        case .scanning(let note):
            if isCameraOff { return .cameraOff }
            return note == .codeRanOut && !isScanningAgain ? .codeExpired(canScanAgain: true) : .scan(isChecking: false)
        case .checking: return .scan(isChecking: true)
        case .comparing(let code, let saidSame): return .compare(code, isWaiting: saidSame)
        case .finishing: return shownCode.map { .compare($0, isWaiting: true) } ?? .scan(isChecking: true)
        case .connecting, .waitingForCoach, .lost, .paired, .ended: return .waitingForCoach
        }
    }

    /// The page for the end of a pairing, whichever device ended it.
    static func page(for ending: PairingEnding) -> CoachMeetingPage {
        switch ending {
        case .declined: .declined
        case .codeExpired: .codeExpired(canScanAgain: false)
        case .saidDifferent, .notGenuine, .wrongProof: .mismatch
        case .otherVersion: .oldCoach
        case .cancelled, .noAnswer, .tooManyTries, .outOfTurn, .couldNotSign, .couldNotSave: .pairingStopped(mayComeBack: false)
        }
    }

    // MARK: A hand-over

    private var isNewAndEmpty: Bool { pairing != nil && !hasItems }

    private func page(in stage: HandOverPhoneStage) -> CoachMeetingPage? {
        switch stage {
        case .connecting:
            if radioEnd != nil { return .unreached }
            if isNewAndEmpty { return .paired }
            // Back after a drop, it starts with the greeting again.
            return hasMet || pairing != nil ? .working : nil
        case .connected(let everythingIsHere):
            if isNewAndEmpty { return .paired }
            guard everythingIsHere else { return .working }
            return needsUpdate ? .oldSelf : .arrived
        case .asking: return .working
        case .finished:
            if needsUpdate { return .oldSelf }
            return isNewAndEmpty ? .paired : .arrived
        case .lost:
            // A device that never proved who it is has nothing to be cut off from.
            return hasMet || pairing != nil ? .cutOff(mayComeBack: mayComeBack) : .unreached
        case .ended(let ending, let side): return Self.page(for: ending, by: side)
        }
    }

    /// The page for the end of a hand-over. A device that says "this is too old" means itself.
    static func page(for ending: HandOverEnding, by side: PairingSide) -> CoachMeetingPage {
        switch ending {
        case .thisIsTooOld: side == .thisDevice ? .oldSelf : .oldCoach
        case .otherIsTooOld: side == .thisDevice ? .oldCoach : .oldSelf
        case .cancelled: .cutOff(mayComeBack: false)
        case .removedDevice: .removedDevice
        case .unknownPhone: .notExpected
        case .noAnswer, .notGenuine, .outOfTurn, .couldNotSign, .notKept: .unreached
        }
    }
}
