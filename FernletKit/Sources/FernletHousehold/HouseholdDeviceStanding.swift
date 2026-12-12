// HouseholdDeviceStanding.swift
// FernletHousehold
//
// How this device stands, and, once it is out, how it came to be out: what a screen needs to choose its
// words (household step 2c: "You left Maple Street on your iPad", "Maple Street is on your iPhone",
// "You were taken out of Maple Street"). Read from the roster alone and never from a stamp: who signed
// the endings of this device's `added`, and whether the roster shows the person out on every device.
//
// WHO DID IT IS NOT SAID. A screen learns whether the person did it themself (on this device or another
// of theirs) or somebody else did; the approved words never say who, and nothing here names a member.
// The person's own word goes first: every other member countersigns a going at once, so an ending by
// somebody else beside one of the person's own is a countersign.
//
// ONE DEVICE OUT IS NOT THE PERSON OUT. The endings split first by whether the roster shows the person
// out on every device: only then is it the person's leaving or being taken out; otherwise only this device
// was removed, and the household goes on on the person's other device.

import Foundation

/// How this device ended, as a screen may tell it: never by whom.
public nonisolated enum HouseholdDeviceEnding: Equatable, Sendable {
    /// The person left, on this device.
    case leftHere
    /// The person left on another device of theirs, which ended this one too (or had removed it).
    case leftOnAnotherDevice
    /// Somebody else took the person out.
    case takenOut
    /// This device took only itself out; the person is still in on another device.
    case removedHere
    /// Another device of the person took this one out; the person is still in.
    case removedOnAnotherDevice
    /// Somebody else took this device out (a lost phone replaced, say); the person is still in on another
    /// device of theirs.
    case removedBySomeoneElse

    /// Whether the person is out on every device: only then is anything done for the whole account.
    public var personIsOut: Bool {
        switch self {
        case .leftHere, .leftOnAnotherDevice, .takenOut: return true
        case .removedHere, .removedOnAnotherDevice, .removedBySomeoneElse: return false
        }
    }
}

/// Where this device stands by its own roster.
public nonisolated enum HouseholdDeviceStanding: Equatable, Sendable {
    /// Not in yet: the `added` that puts it in has not reached it (it is still joining).
    case joining
    /// In.
    case isIn
    /// Out, and how.
    case out(HouseholdDeviceEnding)
}

extension HouseholdReplica {
    /// Where this device stands, and how it ended if it is out. Derived from the roster alone: which
    /// phones signed the endings of this device's `added`, and whether the person is in on another
    /// device. No stamp is asked.
    public var deviceStanding: HouseholdDeviceStanding {
        let view = roster.view
        let mine = view.memberships.filter { $0.member == me && $0.keys.signing == device.signing }
        guard !mine.isEmpty else { return .joining }
        guard mine.allSatisfy({ $0.endedAt != nil }) else { return .isIn }
        let signers = latest(of: mine).flatMap { membership in
            membership.endings.compactMap { roster.statements[$0] }.map { (member: $0.signerMember, device: $0.signer) }
        }
        let byThisDevice = signers.contains { $0.device == device.signing }
        let byThePerson = signers.contains { $0.member == me }
        if view.isCurrent(me) {
            return .out(byThisDevice ? .removedHere : byThePerson ? .removedOnAnotherDevice : .removedBySomeoneElse)
        }
        return .out(byThisDevice ? .leftHere : byThePerson ? .leftOnAnotherDevice : .takenOut)
    }

    /// Of this device's memberships (a device put in again after it went has two), those no other of
    /// them came after: an `added` that names an ending of another (rule 5's `after`) was put in after
    /// that one went. No stamp is asked; where none can be told apart, all of them.
    private func latest(of memberships: [HouseholdMembership]) -> [HouseholdMembership] {
        let after = memberships.map { membership -> Set<HouseholdItemID> in
            guard case .added(_, _, _, let named) = roster.statements[membership.addID]?.content else { return [] }
            return Set(named)
        }
        let latest = memberships.filter { earlier in
            !after.contains { !$0.isDisjoint(with: earlier.endings) }
        }
        return latest.isEmpty ? memberships : latest
    }
}
