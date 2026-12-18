// HouseholdWalksBoard.swift
// Fernlet
//
// Walks together as the screens read it (household step 4c): the switch "Let people join", the walks close by to join, and who
// walks with the person now. Plain values, kept in `HouseholdState.walks` and rebuilt by `FernletStore+HouseholdWalks.swift`;
// nothing here is written anywhere. What is only bookkeeping (this phone's open walk, who was counted) is
// ``HouseholdWalksLive``, kept beside it and never drawn.

import FernletDomainModel
import FernletHousehold
import FernletSocial
import Foundation

/// Who can find this person's walk, as the switch's line says it.
nonisolated enum HouseholdWalksReach: Hashable, Sendable {
    /// "Maple Street, and friends in your hangout".
    case householdAndHangout(String)
    /// "Friends in your hangout. Catch up in person is off, so Maple Street can't see it." (m2).
    case hangoutOnly(String)
}

/// The switch "Let people join" as the card draws it.
nonisolated struct HouseholdWalksSwitch: Hashable, Sendable {
    /// This device's switch.
    var isOn: Bool
    /// Who can find the walk.
    var reach: HouseholdWalksReach
}

/// A walk close by that this person may join, found over the household's radio, the hangout, or both (one row for one person).
nonisolated struct HouseholdWalkJoinable: Equatable, Sendable, Identifiable {
    /// The walker's device signing key, as hex: one row per walker's device, however it was found.
    let id: String
    /// The walker's first name as the household (else the hangout) shows it.
    let name: String
    /// Their companion's look, when the household knows it; Sprout's own is drawn otherwise.
    let look: CompanionAppearance?
    /// When the walk began.
    let started: Date
    /// The walker, when they are somebody in the household.
    var member: HouseholdMemberID?
    /// The walk as the household's radio offers it, if it does.
    var radio: HouseholdWalkOffer?
    /// The walk as the hangout offers it, if it does.
    var hangout: HouseholdWalkHangoutOffer?
}

/// "Rae came too!": who joined, and when, for the bar's 30 seconds.
nonisolated struct HouseholdWalkCameToo: Equatable, Sendable {
    /// Their name.
    let name: String
    /// When they joined.
    let at: Date

    /// How long the line stands before it is "With Rae".
    static let shown: TimeInterval = 30

    /// Whether the line still stands at `now`.
    func stands(at now: Date) -> Bool { now.timeIntervalSince(at) < Self.shown && now >= at }
}

/// What walks together shows now.
nonisolated struct HouseholdWalksBoard: Equatable, Sendable {
    /// The switch "Let people join" as a walk's start asks it; `nil` where it isn't asked (no hangout going and no household phone
    /// close by, a decoy, the age pause, the gate shut, a build without it).
    var letJoin: HouseholdWalksSwitch?
    /// Whether the walk recording now is open to others; `nil` with no walk, or one that can't be opened.
    var ownWalk: HouseholdWalksSwitch?
    /// The walks close by to join, oldest first, one per walker.
    var offers: [HouseholdWalkJoinable] = []
    /// Who walks with the person on the walk recording now: the joined walker and whoever joined, by name.
    var walkedWith: [String] = []
    /// The latest "Rae came too!", while it stands.
    var cameToo: HouseholdWalkCameToo?
    /// Whose walk this one joined, for "Ending yours doesn't end Mike's."; `nil` for one's own walk.
    var joined: String?

    /// Nothing to show.
    init() {}
}

/// This phone's own walk as walks together keeps it: never drawn, memory only.
nonisolated struct HouseholdWalksOwnWalk: Equatable, Sendable {
    /// The walk's offer item.
    let item: HouseholdItemID
    /// When it was last offered: its start, or when the person opened it on the way; others may join for 15 minutes from then.
    var offeredAt: Date
    /// Whether the person opened it on the way: it is offered again until they close it or it ends.
    var staysOpen = false
    /// Whether it was put on the household's radio.
    var onRadio = false
    /// Whether it was offered in the hangout.
    var inHangout = false
    /// Whether it was closed (over, or full).
    var isClosed = false
    /// Who has been counted as having joined it, by person (hex) or, for a friend only in the hangout, by signing key (hex).
    var counted: Set<String> = []

    /// How long after it was offered a walk that stays open is offered again: well inside the 15 minutes an offer lives.
    static let offeredAgainAfter: TimeInterval = 10 * 60

    /// Whether others may join at `now`.
    func isOpen(at now: Date) -> Bool {
        !isClosed && now.timeIntervalSince(offeredAt) < HouseholdWalkExchange.offerLifetime
    }
}

/// The bookkeeping behind the board: memory only, emptied by a decoy and a wipe.
nonisolated struct HouseholdWalksLive: Equatable, Sendable {
    /// This phone's walk, while one records.
    var own: HouseholdWalksOwnWalk?
    /// The walks the household's radio offers now (before the names are put to them).
    var radioOffers: [HouseholdWalkOffer] = []
    /// The people who joined this phone's walk over the radio, as last read.
    var radioJoiners: [HouseholdMemberID] = []
    /// Whose walk the walk recording now joined (its first), for "Ending yours doesn't end Mike's."; `nil` for one's own walk.
    var joined: String?
    /// Who the walk recording now joined, by walker: their device's key and, in the household, the person (hex), so their walk is
    /// not offered again whatever their name. At most ``Workout/maxWalkedWith`` walkers.
    var joinedIDs: Set<String> = []
    /// The latest "Rae came too!".
    var cameToo: HouseholdWalkCameToo?
    /// Each "came too" told on this walk (the sound and VoiceOver), by name, at most ``Workout/maxWalkedWith`` (the radio's seven).
    var told: [String] = []
}

/// A walk's offer item: 16 random bytes, as 32 lowercase hex characters.
nonisolated enum HouseholdWalkItem {
    /// A new one.
    static func make() -> String { HouseholdItemID.random().hex }

    /// The item written as `hex`; `nil` for anything but 32 hex characters.
    static func id(hex: String) -> HouseholdItemID? {
        let characters = Array(hex.lowercased().utf8)
        guard characters.count == 2 * HouseholdItemID.byteCount else { return nil }
        var bytes = Data()
        // R2: bounded by 16 pairs.
        for index in stride(from: 0, to: characters.count, by: 2) {
            guard let high = nibble(characters[index]), let low = nibble(characters[index + 1]) else { return nil }
            bytes.append(high << 4 | low)
        }
        return HouseholdItemID(bytes)
    }

    /// One hex digit's value.
    private static func nibble(_ character: UInt8) -> UInt8? {
        switch character {
        case UInt8(ascii: "0") ... UInt8(ascii: "9"): character - UInt8(ascii: "0")
        case UInt8(ascii: "a") ... UInt8(ascii: "f"): character - UInt8(ascii: "a") + 10
        default: nil
        }
    }
}
