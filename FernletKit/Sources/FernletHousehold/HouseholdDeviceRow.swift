// HouseholdDeviceRow.swift
// FernletHousehold
//
// What a device is, and whether it has opened its person's shelf (household step 2c, plan section 18,
// "The device and the person"). Each device writes one small row of its own (kind `device`) at its first
// whole reading of its person's shelf: an iPhone, an iPad, or unknown, never a name. It tells a person's
// devices apart in their list, and it is the sign that the device has opened the shelf.
//
// ONLY THE DEVICE ITSELF EVER WRITES IT. The row's item is a digest of the signing key of the device it
// describes, and a `device` row whose item is not its own signer's does not decode (`HouseholdRowLayout`),
// so no other device of the person, and nobody else, can write or replace it. A device puts only its own
// up (after Share again too), never another device's, or a wiped device would look opened; another
// device's row on the shelf is left alone. Someone else's devices are nobody's business here: a phone
// takes only its own person's `device` rows.
//
// Body: u8 what the device is (0 unknown, 1 iPhone, 2 iPad). Older builds keep the row and pass it on.

import FernletCrypto
import Foundation

/// What a device is, as its own row says: never its name.
public nonisolated enum HouseholdDeviceKind: UInt8, CaseIterable, Sendable {
    /// The device did not say, or said something this build does not know.
    case unknown = 0
    /// An iPhone.
    case iPhone = 1
    /// An iPad.
    case iPad = 2

    /// Reads a kind's byte, where an unknown value is ``unknown``.
    init(byte: UInt8) {
        self = HouseholdDeviceKind(rawValue: byte) ?? .unknown
    }
}

/// One of a person's devices that is in, as their list shows it.
public nonisolated struct HouseholdDeviceEntry: Equatable, Sendable {
    /// The device's keys.
    public let keys: HouseholdDeviceKeys
    /// The statement that put it in.
    public let addID: HouseholdItemID
    /// When it was put in, on the clock of the device that put it in. For the list's words only
    /// ("iPhone added 4 November"); nothing is decided by it.
    public let addedAt: HouseholdStamp
    /// Whether it is the device this replica is on.
    public let isThisDevice: Bool
    /// Whether it has opened the shelf: the person's shelf holds its own row.
    public let hasOpened: Bool
    /// What it is: from its own row once it has opened the shelf, before that from what its first code
    /// said if this device added it, otherwise ``HouseholdDeviceKind/unknown``.
    public let kind: HouseholdDeviceKind
}

/// The rules of a device's own row.
public nonisolated enum HouseholdDeviceRow {
    /// The item of the row a device writes about itself: 16 bytes of a digest of its signing key.
    public static func item(for signingKey: Data) -> HouseholdItemID {
        // Inner tag 0x03 under the household id purpose: 0x02 is a member id, a household id has none.
        let purpose = FernletCryptoPurpose.Hash.householdIDV1
        return HouseholdItemID(unchecked: HouseholdDigest.sixteen(purpose, [Data([0x03]), signingKey]))
    }

    /// The row's body.
    static func body(_ kind: HouseholdDeviceKind) -> Data {
        Data([kind.rawValue])
    }

    /// What a row's body says the device is.
    static func kind(of body: Data) -> HouseholdDeviceKind {
        guard body.count == 1, let byte = body.first else { return .unknown }
        return HouseholdDeviceKind(byte: byte)
    }

    /// Whether an authored row of kind `device` is well formed: its item is its own signer's, it has
    /// no photo, and its body is one byte. Checked wherever a row is read.
    static func isWellFormed(item: HouseholdItemID, device: Data, photoDigest: Data?, body: Data) -> Bool {
        item == self.item(for: device) && photoDigest == nil && body.count == 1
    }
}

extension HouseholdReplica {
    /// The record name of a device's own row.
    func deviceRowName(member: HouseholdMemberID, device signingKey: Data) -> String {
        namer.name(kind: HouseholdRowKind(.device), author: member, item: HouseholdDeviceRow.item(for: signingKey))
    }

    /// Whether this device holds its own row, live and signed by itself.
    public var hasOwnDeviceRow: Bool {
        guard case .authored(let row) = rows[deviceRowName(member: me, device: device.signing)] else { return false }
        return row.device == device.signing && row.header.state == .live
    }

    /// Drafts this device's own row, saying what it is. Only while this device is in, and only once: a
    /// device that holds its own row already is refused.
    public mutating func draftDeviceRow(kind: HouseholdDeviceKind, now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        guard roster.view.isCurrent(device: device.signing, of: me), status == .active else { throw .notIn }
        guard !hasOwnDeviceRow else { throw .notAllowed }
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.device),
                                        item: HouseholdDeviceRow.item(for: device.signing), stamp: clock.tick(now: now))
        do {
            return try HouseholdAuthoredDraft(header: header, author: me, device: device.signing,
                                              body: HouseholdDeviceRow.body(kind))
        } catch {
            throw .tooLarge
        }
    }

    /// Whether a device of `member` has opened the shelf: their shelf, as this device last saw it, holds
    /// that device's own row. Asked of the shelf and not of what this device holds, so a device whose
    /// row is gone from the shelf (the shelf was deleted and made again, and only the device itself puts
    /// its row back) does not look opened.
    public func hasOpened(device signingKey: Data, of member: HouseholdMemberID) -> Bool {
        let name = deviceRowName(member: member, device: signingKey)
        guard let holding = holdings[member]?[name], let digest = holding.digest else { return false }
        guard let row = rows[name] else { return true }
        return row.digest == digest && row.header.state == .live
    }

    /// The devices of `member` that are in, in the order they were put in, each with whether it has
    /// opened the shelf and what it is. A screen shows a person their own; others see nothing of a
    /// person's devices but the line that tells everyone one was added.
    public func devices(of member: HouseholdMemberID) -> [HouseholdDeviceEntry] {
        let open = roster.openMemberships(of: member).sorted { ($0.addedAt, $0.addID) < ($1.addedAt, $1.addID) }
        return open.map { membership in
            let signing = membership.keys.signing
            let opened = hasOpened(device: signing, of: member)
            var kind = addedDeviceKinds[signing] ?? .unknown
            if opened, case .authored(let row) = rows[deviceRowName(member: member, device: signing)] {
                kind = HouseholdDeviceRow.kind(of: row.body)
            }
            return HouseholdDeviceEntry(keys: membership.keys, addID: membership.addID, addedAt: membership.addedAt,
                                        isThisDevice: signing == device.signing && member == me,
                                        hasOpened: opened, kind: kind)
        }
    }

    /// Whether another device of this person is in and has opened the shelf: only then may this device
    /// take only itself out (`draftRemoveThisDevice`). A device that was added and never opened the
    /// shelf has no keys, and would be the only one left.
    public var anotherDeviceHasOpened: Bool {
        roster.openMemberships(of: me).contains { membership in
            membership.keys.signing != device.signing && hasOpened(device: membership.keys.signing, of: me)
        }
    }
}
