// HouseholdDrawerSealingTests.swift
// The drawer's record names and keys, frozen, and that a sealed row opens only as exactly what it is:
// in its household, for its person, in its zone, under its name.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdDrawerSealingTests {
    private typealias Fixed = HouseholdDrawerFixed

    private let row = HouseholdDrawerFixed.row(at: HouseholdDrawerFixed.start, body: "leeks")

    /// Worked out away from Swift (HMAC and HKDF from their RFCs).
    private enum Frozen {
        static let justYouName = "4bc7cb92084be226cd553377a98eaa4c1d858b9345e212e855c443aba51f0aa2"
        static let blockName = "1eed7428540f381e46619ae0cfe8bca6578436ec80a43327ddc4c689b975aa0c"
        static let drawerKey = "8be1fbf7098dfcaf0d8ee2875f57ee092ea42b0467b39ea9158d4d6182cce34c"
        static let blocksKey = "cb63c7f4a0c4dd5b7b9a6a8c820c9faee5d62bf3656ccb25a9db08b827529925"
    }

    private func key(_ zone: HouseholdDrawerZone, household: HouseholdID = Fixed.household,
                     member: HouseholdMemberID = Fixed.member, nameKey: Data = Fixed.nameKey) -> String {
        HouseholdHex.string(HouseholdDrawerSealer.derivedKey(nameKey: SymmetricKey(data: nameKey), household: household,
                                                             member: member, zone: zone).rawBytes)
    }

    @Test func theRecordNameIsFrozen() {
        #expect(Fixed.sealer(.drawer).name(kind: HouseholdDrawerKind(.justYou), item: Fixed.item) == Frozen.justYouName)
        #expect(Fixed.sealer(.blocks).name(kind: HouseholdDrawerKind(.block), item: Fixed.item) == Frozen.blockName)
    }

    @Test func theDerivedKeyIsFrozen() {
        #expect(key(.drawer) == Frozen.drawerKey)
        #expect(key(.blocks) == Frozen.blocksKey)
    }

    @Test func aNameSaysNothingButDiffersWithEveryThingItNames() throws {
        let kind = HouseholdDrawerKind(.justYou)
        let other = try #require(HouseholdRecordNamer(nameKey: HouseholdUnitBytes.run(0x01, 32)))
        var names: Set<String> = [
            Fixed.sealer().name(kind: kind, item: Fixed.item),
            Fixed.sealer(.blocks).name(kind: kind, item: Fixed.item),
            Fixed.sealer(member: Fixed.otherMember).name(kind: kind, item: Fixed.item),
            Fixed.sealer().name(kind: HouseholdDrawerKind(.answer), item: Fixed.item),
            Fixed.sealer().name(kind: kind, item: Fixed.item(1)),
            Fixed.sealer(nameKey: other.nameKey).name(kind: kind, item: Fixed.item),
        ]
        #expect(names.count == 6)
        // Nor is it ever a shelf's name for the same token and item.
        let namer = try #require(HouseholdRecordNamer(nameKey: Fixed.nameKey))
        for author in [nil, Fixed.member] {
            names.insert(namer.name(kind: try #require(HouseholdRowKind(token: "just-you")), author: author, item: Fixed.item))
        }
        #expect(names.count == 8)
    }

    @Test func theKeyDiffersWithTheZoneThePersonTheHouseholdAndTheNameKey() {
        let keys: Set<String> = [
            key(.drawer), key(.blocks), key(.drawer, member: Fixed.otherMember),
            key(.drawer, household: HouseholdID(unchecked: HouseholdUnitBytes.run(0x11, 16))),
            key(.drawer, nameKey: HouseholdUnitBytes.run(0x01, 32)),
        ]
        #expect(keys.count == 5)
    }

    @Test func aRowOpensAgainAndCarriesItsVersionMarkThrough() throws {
        let record = try Fixed.sealer().seal(row, changeTag: "mark")
        #expect(record.name == Frozen.justYouName && record.changeTag == "mark" && record.payload.first == 1)
        #expect(Fixed.sealer().open(record) == .row(row))
        #expect(try Fixed.sealer().seal(row).payload != record.payload, "each sealing has its own nonce")
    }

    @Test func everyPayloadIsOneOfTheShelfsSizes() throws {
        for count in [0, 1, 900, 1_100, 4_000, 20_000, HouseholdBounds.maxBodyBytes] {
            let row = Fixed.row(at: Fixed.start, body: String(repeating: "a", count: count))
            let payload = try Fixed.sealer().seal(row).payload
            #expect(payload.count == HouseholdSealer.bucket(for: row.bytes.count), "\(count)")
            #expect((0 ..< 9).map { 1024 << $0 }.contains(payload.count))
        }
        #expect(try Fixed.sealer().seal(Fixed.row(at: Fixed.start, body: "a")).payload.count
                == Fixed.sealer().seal(Fixed.row(at: Fixed.start, body: "aaaaaaaa")).payload.count)
    }

    @Test func theAuthenticatedDataIsExactlyPurposeHouseholdPersonZoneAndName() throws {
        // Opened by hand with the frozen key and the fields written out one by one: any field left out,
        // added or reordered would fail here.
        let record = try Fixed.sealer().seal(row)
        let frozenKey = SymmetricKey(data: HouseholdUnitBytes.hex(Frozen.drawerKey))
        func opens(_ authenticated: Data) -> Bool {
            // purpose: FernletCryptoPurpose.AEAD.householdDrawerRowV1 leads `authenticated`.
            guard let box = try? ChaChaPoly.SealedBox(combined: record.payload.dropFirst()),
                  let plain = try? ChaChaPoly.open(box, using: frozenKey, authenticating: authenticated) else { return false }
            return plain.prefix(4 + row.bytes.count).dropFirst(4) == row.bytes
        }
        #expect(opens(Fixed.authenticated(name: record.name)))
        #expect(!opens(Fixed.authenticated(purpose: FernletCryptoPurpose.AEAD.householdRowV1, name: record.name)))
        #expect(!opens(Fixed.authenticated(household: HouseholdID(unchecked: HouseholdUnitBytes.run(0x11, 16)), name: record.name)))
        #expect(!opens(Fixed.authenticated(member: Fixed.otherMember, name: record.name)))
        #expect(!opens(Fixed.authenticated(name: record.name, zone: .blocks)))
        #expect(!opens(Fixed.authenticated(name: String(record.name.dropLast()) + "0")))
        #expect(!opens(Data()))
    }

    @Test func aRecordMovedToAnotherNameZonePersonHouseholdOrNameKeyOpensAsNothing() throws {
        let record = try Fixed.sealer().seal(row)
        var renamed = record
        renamed.name = Fixed.sealer().name(kind: HouseholdDrawerKind(.justYou), item: Fixed.item(1))
        #expect(Fixed.sealer().open(renamed) == .refused)
        #expect(Fixed.sealer(.blocks).open(record) == .refused)
        #expect(Fixed.sealer(member: Fixed.otherMember).open(record) == .refused)
        #expect(Fixed.sealer(household: HouseholdID(unchecked: HouseholdUnitBytes.run(0x11, 16))).open(record) == .refused)
        #expect(Fixed.sealer(nameKey: HouseholdUnitBytes.run(0x01, 32)).open(record) == .refused)
    }

    @Test func changedBytesOpenAsNothingAndALaterVersionIsKnownAsOne() throws {
        let record = try Fixed.sealer().seal(row)
        for index in [1, 12, 13, 40, 500, record.payload.count - 1] {
            var changed = record
            changed.payload = HouseholdUnitBytes.flipped(record.payload, at: index)
            #expect(Fixed.sealer().open(changed) == .refused, "byte \(index)")
        }
        for payload in [Data(), Data([1]), Data([0]) + record.payload.dropFirst(), Data(record.payload.dropLast()),
                        record.payload + Data(count: HouseholdBounds.maxPayloadBytes)] {
            #expect(Fixed.sealer().open(HouseholdSealedDrawerRecord(name: record.name, payload: payload)) == .refused)
        }
        var later = record
        later.payload = Data([2]) + record.payload.dropFirst()
        #expect(Fixed.sealer().open(later) == .newer)
    }

    @Test func aRowInALayoutThisBuildDoesNotKnowIsALaterBuilds() throws {
        let record = try Fixed.sealedByHand(Data([2]) + row.bytes.dropFirst(), name: Frozen.justYouName)
        #expect(Fixed.sealer().open(record) == .newer)
        let trailing = try Fixed.sealedByHand(row.bytes + Data([0]), name: Frozen.justYouName)
        #expect(Fixed.sealer().open(trailing) == .refused)
    }

    @Test func aRowThatSaysAnotherPersonZoneHouseholdOrItemIsRefusedThoughItOpens() throws {
        // Sealed with the right key and the right authenticated data: only the row itself is wrong.
        let stamp = row.stamp
        let kind = HouseholdDrawerKind(.justYou)
        let wrong = [
            try HouseholdDrawerRow(household: Fixed.household, member: Fixed.otherMember, zone: .drawer, kind: kind,
                                   item: Fixed.item, stamp: stamp, body: Data()),
            try HouseholdDrawerRow(household: HouseholdID(unchecked: HouseholdUnitBytes.run(0x11, 16)), member: Fixed.member,
                                   zone: .drawer, kind: kind, item: Fixed.item, stamp: stamp, body: Data()),
            try HouseholdDrawerRow(household: Fixed.household, member: Fixed.member, zone: .blocks,
                                   kind: try #require(HouseholdDrawerKind(token: "later")), item: Fixed.item, stamp: stamp, body: Data()),
            Fixed.row(.justYou, Fixed.item(1), at: Fixed.start),
            Fixed.row(.answer, at: Fixed.start),
        ]
        for other in wrong {
            #expect(Fixed.sealer().open(try Fixed.sealedByHand(other.bytes, name: Frozen.justYouName)) == .refused)
            #expect((try? Fixed.sealer().seal(other)) == nil || Fixed.sealer().belongs(other))
        }
        #expect(Fixed.sealer().open(try Fixed.sealedByHand(row.bytes, name: Frozen.justYouName)) == .row(row))
    }

    @Test func aShelfsRecordIsNoDrawerRowAndADrawersIsNoShelfRow() throws {
        let person = HouseholdUnitPerson()
        let ringKey = try person.makeKey(number: 1, household: Fixed.household, madeAt: row.stamp)
        // One name, one person, one household, one row's bytes: only the two ways of sealing differ.
        let onShelf = try HouseholdSealer.seal(row.bytes, name: Frozen.justYouName, shelf: Fixed.member,
                                               household: Fixed.household, key: ringKey)
        #expect(Fixed.sealer().open(HouseholdSealedDrawerRecord(name: Frozen.justYouName, payload: onShelf)) == .refused)
        let inDrawer = try Fixed.sealer().seal(row)
        #expect(HouseholdSealer.keyID(ofPayload: inDrawer.payload) != ringKey.certificate.id)
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(inDrawer.payload, name: inDrawer.name, shelf: Fixed.member,
                                     household: Fixed.household, key: ringKey)
        }
        // Even under a ring key whose id is what the drawer's bytes would say.
        var disguised = Data([1]) + ringKey.certificate.id.bytes
        disguised.append(inDrawer.payload.dropFirst())
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(disguised, name: inDrawer.name, shelf: Fixed.member, household: Fixed.household, key: ringKey)
        }
    }
}
