// HouseholdJoinTypes.swift
// FernletSocial/Household
//
// Household step 2c, part 2: the values the joining exchange hands the app and keeps for itself — who it can
// reach, what the person asking learns, why the host's phone could not add someone, an ask as the person asked
// sees it, and each side's progress through one ask.

import FernletHousehold
import Foundation

/// A person this phone is linked to directly in the hangout, as joining needs them: the verified fingerprint and
/// the two keys the link was verified with (the household device keys a newcomer joins with).
public nonisolated struct HouseholdJoinLink: Equatable, Sendable {
    /// The peer's verified fingerprint.
    public let fingerprint: String
    /// The peer's verified Ed25519 public key.
    public let signingKey: Data
    /// The peer's verified X25519 public key.
    public let agreementKey: Data

    /// A link.
    public init(fingerprint: String, signingKey: Data, agreementKey: Data) {
        self.fingerprint = fingerprint
        self.signingKey = signingKey
        self.agreementKey = agreementKey
    }

    /// The peer's keys as a household device's, when both are keys.
    public var keys: HouseholdDeviceKeys? { HouseholdDeviceKeys(signing: signingKey, agreement: agreementKey) }

    /// The key a person is remembered by: the fingerprint, lowercased.
    var key: String { fingerprint.lowercased() }
}

/// What the person asking sees of each person asked: Joined, or Not yet. A no is never shown, and neither is
/// being in another household.
public nonisolated enum HouseholdJoinStatus: Equatable, Sendable {
    /// Not joined (yet): asked, deciding, said not now, in another household, or out of reach.
    case notYet
    /// Joined: this phone signed their `added` statement and handed it to them.
    case joined
}

/// Why the host's phone could not add someone: for the host's own prompts ("Maple Street is full", "That's the
/// same iCloud account", "This device can't add anyone else"), never sent to the person asked, who sees the ask end.
public nonisolated enum HouseholdJoinRefusal: Error, Equatable, Sendable {
    /// Eight people are in.
    case householdFull
    /// The person's iCloud account is one somebody in the household already uses.
    case sameAccount
    /// This phone has signed as many roster statements as one phone may.
    case rosterFull
    /// The person already has as many devices in as a person may.
    case tooManyDevices
    /// That device is in already.
    case alreadyIn
    /// This phone may not add anyone now (it is out, or its own shelf is gone).
    case notIn
    /// The household's roster and keys alone would not fit one message.
    case tooLarge
    /// No household could be found or started, a signature failed, or the asked device's answer did not check out.
    case unavailable
}

/// An ask as the person asked sees it: which ask, who asked (their verified fingerprint), what they asked, and
/// whether this phone is already in a household (then it answered Not yet by itself, and only this person is told).
public nonisolated struct HouseholdJoinIncomingAsk: Equatable, Sendable {
    /// The ask.
    public let id: UUID
    /// The host's verified fingerprint.
    public let fingerprint: String
    /// What they asked.
    public let ask: HouseholdJoinAsk
    /// Whether this phone is in a household already ("You're in Cedar House").
    public let isInAnotherHousehold: Bool
}

/// One ask round on the host's phone: the ask, when it was sent, and each person asked.
struct HouseholdJoinRound {
    /// The ask round's id, on every message of it.
    let id: UUID
    /// What was asked.
    let ask: HouseholdJoinAsk
    /// When it was sent: it ends five minutes later.
    let startedAt: Date
    /// Each person asked, by lowercased fingerprint.
    var seats: [String: HouseholdJoinSeat]
}

/// One person asked, on the host's phone.
struct HouseholdJoinSeat {
    /// Their link, as it was verified when asked.
    let link: HouseholdJoinLink
    /// How far their join has come.
    var step: HouseholdJoinHostStep
    /// The household they are being added to, from their yes on.
    var session: HouseholdSession?
}

/// How far one person's join has come on the host's phone. Each message moves it one step; a message for any
/// other step is a replay and is dropped.
enum HouseholdJoinHostStep {
    /// Asked; waiting for their answer.
    case asked
    /// This phone is working (the hand-over, the request, the statement); nothing they send moves it.
    case busy
    /// Handed over, as this member; waiting for their way in.
    case handedOver(HouseholdMemberID)
    /// Asked to consent to this request; waiting for their consent. For a new device of someone who lives
    /// there, the take-outs of their devices that are in, signed and held, kept only with the consent.
    case requested(HouseholdAddRequest, replacing: HouseholdReplacingAdd?)
    /// In.
    case joined
    /// Not now, refused, or stopped.
    case ended

    /// Whether the person is still being asked or added.
    var isOpen: Bool {
        switch self {
        case .asked, .busy, .handedOver, .requested: return true
        case .joined, .ended: return false
        }
    }
}

/// An ask on the asked phone: who asked, what, when, and how far this phone has come.
struct HouseholdJoinGuest {
    /// The ask's id.
    let id: UUID
    /// The host, as verified when the ask came.
    let host: HouseholdJoinLink
    /// What was asked.
    let ask: HouseholdJoinAsk
    /// When it came: it ends five minutes later.
    let receivedAt: Date
    /// How far this phone has come.
    var step: HouseholdJoinGuestStep
}

/// How far an ask has come on the asked phone.
enum HouseholdJoinGuestStep {
    /// Shown; waiting for the person's answer.
    case asked
    /// Said yes; waiting for the hand-over.
    case answered
    /// This phone is working (the replica, the shelf, the signature).
    case busy
    /// The replica is made and the way in (the second value) sent; waiting for the request.
    case ready(HouseholdReplica, Data?)
    /// Consented; waiting for the signed statement.
    case consented(HouseholdReplica)
}
