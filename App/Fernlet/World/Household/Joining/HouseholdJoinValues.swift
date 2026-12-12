// HouseholdJoinValues.swift
// Fernlet
//
// The small values the joining screens draw (household spec section 15, `menu1 start share asked ask joined add1
// new1 new2 new3`). Each screen takes its data as these values and its actions as closures; none of them reads
// the store. The integration (`HouseholdActions`, the hangout's button) builds them from the screen model, the
// hangout's people and the joining exchange's asks.

import FernletDomainModel
import FernletHousehold
import FernletSocial
import Foundation
import SwiftUI

/// A person as a joining screen draws them: their first name and their companion's look (Sprout's own look when
/// it is not known).
nonisolated struct HouseholdJoinFace: Equatable, Sendable {
    /// Their first name.
    let name: String
    /// Their companion's look, or `nil` for Sprout's own.
    let look: CompanionAppearance?

    /// A face.
    init(name: String, look: CompanionAppearance? = nil) {
        self.name = name
        self.look = look
    }

    /// A person as an ask carries them: the look decodes from its bytes, or is Sprout's own.
    init(_ person: HouseholdJoinPerson) {
        self.init(name: person.name, look: person.look.flatMap(Self.appearance(from:)))
    }

    /// The look in `bytes` (a companion look as the app writes it), or `nil` when it does not decode.
    static func appearance(from bytes: Data) -> CompanionAppearance? {
        guard !bytes.isEmpty, bytes.count <= HouseholdJoinPerson.maxLookBytes else { return nil }
        return try? JSONDecoder().decode(CompanionAppearance.self, from: bytes)
    }
}

/// How someone in the hangout stands to this device and the household: the line under their name.
nonisolated enum HouseholdJoinRelation: Equatable, Sendable {
    /// A kept friend ("Friend").
    case friend
    /// Someone this device has not met before ("New to this device").
    case newToThisDevice
    /// Someone already in the household ("Lives here"): drawn, never asked.
    case livesHere
    /// Linked in the hangout, nothing more to say: no second line.
    case linked
}

/// Someone here with you now (`start`, `add1`, `new1`): a person in the hangout whose phone is linked to this one.
nonisolated struct HouseholdJoinCandidate: Equatable, Identifiable, Sendable {
    /// Their verified fingerprint, the key an ask is sent to.
    let id: String
    /// Their name and companion.
    let face: HouseholdJoinFace
    /// How they stand to this device and the household.
    let relation: HouseholdJoinRelation

    /// Whether they can be ticked and asked: everyone but those who live here already.
    var canBeAsked: Bool { relation != .livesHere }
}

/// The hangout menu's household row (`menu1`): Start a household, or Add to Maple Street once in one. The menu
/// draws no row while this is `nil` (no household switched on, a decoy, paused by age, an iPad).
struct HouseholdMenuRow {
    /// What the row says.
    enum Kind: Equatable {
        /// "Start a household" / "For people who live together".
        case start
        /// "Add to Maple Street": the household's name as this device shows it.
        case add(household: String)
    }

    /// What the row says.
    let kind: Kind
    /// Opens the start or add sheet.
    let action: () -> Void
}

extension HouseholdMenuRow.Kind {
    /// The row's name: "Start a household", or "Add to Maple Street".
    var title: Text {
        switch self {
        case .start: Text(HouseholdJoinCopy.startRow)
        case .add(let household): Text(HouseholdJoinCopy.addTo(household))
        }
    }

    /// The row's second line: "For people who live together" under Start a household; none under Add to.
    var detail: Text? {
        switch self {
        case .start: Text(HouseholdJoinCopy.startRowDetail)
        case .add: nil
        }
    }
}

/// One person asked (`asked`): Joined, or Not yet. A no is never shown.
nonisolated struct HouseholdAskedSeat: Equatable, Identifiable, Sendable {
    /// Their fingerprint.
    let id: String
    /// Their name and companion.
    let face: HouseholdJoinFace
    /// Joined, or Not yet.
    let status: HouseholdJoinStatus
}

/// Someone who lives in the household, as the new-device choice lists them (`new1`).
nonisolated struct HouseholdJoinResident: Equatable, Identifiable, Sendable {
    /// The person.
    let member: HouseholdMemberID
    /// Their name and companion.
    let face: HouseholdJoinFace

    /// The person's id, as hex.
    var id: String { member.hex }
}

/// Who the person being added is (`add1`, `new1`).
nonisolated enum HouseholdAddChoice: Equatable, Sendable {
    /// Someone new here: they get a place in the household.
    case someoneNew
    /// A person who lives here, on a new device: the resident picked, or `nil` until one is.
    case newDevice(HouseholdMemberID?)
}

/// An ask as the asked device draws it (`ask`, and `new3` when it names who the device joins as).
nonisolated struct HouseholdAskCard: Equatable, Sendable {
    /// The household's name ("Maple Street").
    let householdName: String
    /// Who asked.
    let host: HouseholdJoinFace
    /// Who lives there now, the host among them.
    let residents: [HouseholdJoinFace]
    /// The first names of the others asked at the same time.
    let alsoAsked: [String]
    /// How the household shares food.
    let sharing: HouseholdSharing
    /// For a new device of someone who lives there: their name ("Back to Maple Street?"); `nil` for someone new.
    let joinsAs: String?

    /// A card.
    init(householdName: String, host: HouseholdJoinFace, residents: [HouseholdJoinFace], alsoAsked: [String],
         sharing: HouseholdSharing, joinsAs: String? = nil) {
        self.householdName = householdName
        self.host = host
        self.residents = residents
        self.alsoAsked = alsoAsked
        self.sharing = sharing
        self.joinsAs = joinsAs
    }

    /// The card for an ask the joining exchange handed over.
    init(_ ask: HouseholdJoinAsk) {
        self.init(householdName: ask.householdName, host: HouseholdJoinFace(ask.host),
                  residents: ask.residents.map { HouseholdJoinFace($0) }, alsoAsked: ask.alsoAsked,
                  sharing: ask.sharing == .basics ? .basics : .mostMeals, joinsAs: ask.asMember?.name)
    }
}

nonisolated extension HouseholdTitle {
    /// The household's name as plain text for a sentence: the chosen name, or "Household".
    var sentenceName: String {
        switch self {
        case .named(let name): name
        case .household: HouseholdJoinCopy.plain(HouseholdCopy.title)
        }
    }
}
