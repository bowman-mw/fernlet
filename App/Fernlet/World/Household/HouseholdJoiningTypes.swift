// HouseholdJoiningTypes.swift
// Fernlet
//
// The values the hangout's household screens read (household step 2c): who could be asked now, the ask this
// phone sent and how each person stands in it, and what starting, asking and answering came to. The store's
// side is `FernletStore+HouseholdJoining.swift`; the screens hold them through `HouseholdState`.

import FernletHousehold
import Foundation

/// Someone in the hangout this phone is linked to directly, who could be asked (`start`, `add1`, `new1`).
nonisolated struct HouseholdPersonHere: Equatable, Identifiable, Sendable {
    /// Their phone's verified fingerprint: whom an ask goes to.
    let fingerprint: String
    /// Their first name as this phone shows it.
    let name: String
    /// Whether they are a kept friend ("Friend").
    let isFriend: Bool
    /// Whether this device has met them before, friend or not; "New to this device" when it has not.
    var hasMetBefore = true
    /// Whether their own things ever arrived here (their name row). Not yet for somebody who was added and whose phone never
    /// heard of it: they can be asked again.
    var hasFinishedJoining = true
    /// The person they are in the household open here, when this phone is one of theirs that is in
    /// ("Lives here"); `nil` for someone new, or a device of someone who lives here that is not in yet.
    let member: HouseholdMemberID?

    /// The fingerprint.
    var id: String { fingerprint }
}

/// One person asked in a round, as the asker's screen shows them (`asked`): Joined, or Not yet.
nonisolated struct HouseholdAskedPerson: Equatable, Identifiable, Sendable {
    /// Their phone's fingerprint.
    let fingerprint: String
    /// Their first name.
    let name: String
    /// Whether they joined. Never a no, and never "in another household".
    var hasJoined: Bool

    /// The fingerprint.
    var id: String { fingerprint }
}

/// The ask this phone sent and is still waiting on (`asked`).
nonisolated struct HouseholdAskRound: Equatable, Sendable {
    /// The round.
    let id: UUID
    /// Who was asked, in the order they were picked.
    var people: [HouseholdAskedPerson]
}

/// What starting a household, or asking more people in, came to.
nonisolated enum HouseholdAskOutcome: Equatable, Sendable {
    /// The ask went out (`asked`).
    case asked
    /// The iCloud account holds a household already (`e_has`): ask again with `goOnAnyway` to go on.
    case mayAlreadyBeInOne
    /// Nobody picked is linked to this phone now, or the ask was not well formed.
    case nobodyToAsk
    /// Not now: households are off, a decoy, the age pause, or this phone's household cannot add anyone.
    case notNow
}

/// What answering an ask came to.
nonisolated enum HouseholdAnswerOutcome: Equatable, Sendable {
    /// The answer went to the asker.
    case sent
    /// Join was asked for while the iCloud account holds a household already (`e_has`).
    case mayAlreadyBeInOne
    /// The ask is gone, or nothing could be sent.
    case notSent
}
