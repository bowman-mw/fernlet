import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 18, "The device and the person": each device writes one row of its own at its first
/// whole reading of its person's shelf, saying only what it is. It tells a person's devices apart, it is
/// the sign that the device has opened the shelf, and nobody but the device itself can write or replace it.
@Suite struct HouseholdDeviceRowTests {
    /// Sam's phone, Sam's iPad hosted by it, and Rae: all settled.
    private func house() async throws -> SimHouse {
        let house = SimHouse()
        await house.setKind("sam", .iPhone)
        await house.setKind("ipad", .iPad)
        await house.setKind("rae", .iPhone)
        try await house.foundHousehold(["sam", "rae"])
        let sam = await house.phone("sam")
        try await house.join("ipad", host: "sam", as: sam.member)
        await house.refresh(["sam", "ipad", "rae"], rounds: 3)
        return house
    }

    @Test func eachDeviceSaysWhatItIsAndThatItOpenedTheShelf() async throws {
        let house = try await house()
        let sam = await house.phone("sam")
        let ipad = await house.phone("ipad")
        for label in ["sam", "ipad"] {
            let replica = await house.phone(label).replica
            let devices = replica.devices(of: sam.member)
            #expect(devices.map(\.keys) == [sam.identity.keys, ipad.identity.keys], "\(label) lists the phone, then the iPad")
            #expect(devices.map(\.kind) == [.iPhone, .iPad])
            #expect(devices.allSatisfy { $0.hasOpened })
            #expect(devices.filter(\.isThisDevice).map(\.keys) == [replica.device])
            #expect(replica.anotherDeviceHasOpened)
        }
        // The row says only what the device is: one byte, never a name.
        let replica = await ipad.replica
        let own = try #require(replica.visibleRows(of: .device).first { $0.row.header.item == HouseholdDeviceRow.item(for: ipad.identity.keys.signing) })
        #expect(own.row.body == Data([HouseholdDeviceKind.iPad.rawValue]))
        #expect(own.row.header.photoDigest == nil)
    }

    @Test func itIsWrittenOnceAndOnlyAfterAWholeReading() async throws {
        let house = SimHouse()
        await house.setKind("sam", .iPhone)
        await house.setKind("ipad", .iPad)
        try await house.found("sam")
        await house.refresh(["sam"])
        let sam = await house.phone("sam")
        #expect(await sam.replica.hasOwnDeviceRow, "the founder opened its shelf at its first reading")
        try await house.join("ipad", host: "sam", as: sam.member)
        let ipad = await house.phone("ipad")
        // Added, not opened: the iPad has read nothing yet.
        await house.refresh(["sam"])
        var listed = await sam.replica.devices(of: sam.member)
        #expect(listed.map(\.hasOpened) == [true, false])
        #expect(listed.map(\.kind) == [.iPhone, .unknown])
        #expect(await ipad.replica.hasOwnDeviceRow == false)

        await house.refresh(["ipad", "sam"])
        listed = await sam.replica.devices(of: sam.member)
        #expect(listed.map(\.hasOpened) == [true, true])
        #expect(listed.map(\.kind) == [.iPhone, .iPad])
        let name = await ipad.replica.deviceRowName(member: sam.member, device: ipad.identity.keys.signing)
        let first = try #require(await ipad.replica.rows[name])

        // Later readings write nothing new.
        await house.advance(3_600)
        await house.refresh(["ipad", "sam"], rounds: 3)
        #expect(await ipad.replica.rows[name] == first)
        #expect(await house.settle(["sam", "ipad"]) != nil)
        await #expect(throws: HouseholdEditError.notAllowed) {
            try await ipad.session.edit { replica in _ = try replica.draftDeviceRow(kind: .iPhone, now: Date()) }
        }
    }

    @Test func noOtherDeviceOrPersonCanWriteIt() async throws {
        let house = try await house()
        let sam = await house.phone("sam")
        let ipad = await house.phone("ipad")
        let replica = await sam.replica
        let iPadItem = HouseholdDeviceRow.item(for: ipad.identity.keys.signing)

        // The ordinary door refuses the kind.
        await #expect(throws: HouseholdEditError.notAllowed) {
            try await sam.session.put(.device, item: iPadItem, body: Data([HouseholdDeviceKind.iPhone.rawValue]), now: Date())
        }
        // A row the phone signs about the iPad is not a row at all.
        let header = HouseholdRowHeader(household: replica.household, kind: HouseholdRowKind(.device), item: iPadItem,
                                        stamp: HouseholdStamp(milliseconds: 1_900_000_000_000, counter: 0, tieBreak: 1))
        let draft = try HouseholdAuthoredDraft(header: header, author: sam.member, device: sam.identity.keys.signing,
                                               body: Data([HouseholdDeviceKind.iPhone.rawValue]))
        let signature = try await sam.identity.sign(draft.transcript, purpose: FernletCryptoPurpose.Signature.householdRowV1)
        #expect(throws: HouseholdDecodingError.malformed) { _ = try draft.signed(with: signature) }

        // Planted on Sam's shelf anyway, under the iPad's row's name, it is refused, and the iPad's own stays.
        var forged = draft.transcript.dropFirst(8 + FernletCryptoPurpose.Signature.householdRowV1.data.count)
        forged.append(contentsOf: [UInt8(signature.count >> 8), UInt8(signature.count & 0xff)])
        forged.append(signature)
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(Data(forged)) }
        let name = replica.deviceRowName(member: sam.member, device: ipad.identity.keys.signing)
        let key = try #require(replica.writeKey)
        try await house.plant(Data(forged), named: name, on: sam.member, key: key, household: replica.household)
        await house.refresh(["sam", "ipad"], rounds: 2)
        for label in ["sam", "ipad"] {
            let devices = await house.phone(label).replica.devices(of: sam.member)
            #expect(devices.map(\.kind) == [.iPhone, .iPad], "\(label)")
        }
    }

    @Test func somebodyElsesDevicesAreNothingToThisPhone() async throws {
        let house = try await house()
        let sam = await house.phone("sam")
        let rae = await house.phone("rae")
        let raeReplica = await rae.replica
        #expect(raeReplica.rows.values.allSatisfy { $0.header.kind.known != .device || $0.author == rae.member })
        #expect(raeReplica.devices(of: sam.member).allSatisfy { $0.kind == .unknown })
        // Rae's shelf carries her own device row and nobody else's.
        let onRaes = await house.rows(onShelfOf: rae.member, reader: "rae")
        let deviceRows = onRaes.values.filter { $0.header.kind.known == .device }
        #expect(deviceRows.count == 1)
        #expect(deviceRows.allSatisfy { $0.author == rae.member })
        // A hand-over carries Sam's rows of what his devices are; a newcomer hosted by Sam takes none of them.
        try await house.join("mia", host: "sam")
        let mia = await house.phone("mia")
        let miaReplica = await mia.replica
        #expect(miaReplica.rows.values.allSatisfy { $0.header.kind.known != .device })
    }

    @Test func afterShareAgainEachDevicePutsBackOnlyItsOwn() async throws {
        let house = try await house()
        let sam = await house.phone("sam")
        let ipad = await house.phone("ipad")
        let phoneRow = await sam.replica.deviceRowName(member: sam.member, device: sam.identity.keys.signing)
        let iPadRow = await sam.replica.deviceRowName(member: sam.member, device: ipad.identity.keys.signing)

        // The shelf goes (Delete Everything on a third device, or in iCloud's settings); both devices see it gone.
        await house.cloud.deleteShelf(sam.member.bytes)
        await house.refresh(["sam", "ipad"])
        #expect(await sam.replica.status == .ownShelfGone)
        #expect(await ipad.replica.status == .ownShelfGone)
        try await sam.session.edit { $0.shareAgain() }
        await house.refresh(["sam"], rounds: 3)
        var onShelf = await house.cloud.recordNames(on: sam.member.bytes)
        #expect(onShelf.contains(phoneRow))
        #expect(!onShelf.contains(iPadRow), "the phone never puts the iPad's own row back")
        await house.refresh(["sam"])
        #expect(await sam.replica.devices(of: sam.member).map(\.hasOpened) == [true, false])
        #expect(await sam.replica.anotherDeviceHasOpened == false)

        // The iPad opens the shelf made again and puts back its own.
        await house.refresh(["ipad"], rounds: 2)
        await house.refresh(["sam"])
        onShelf = await house.cloud.recordNames(on: sam.member.bytes)
        #expect(onShelf.contains(iPadRow))
        #expect(await sam.replica.devices(of: sam.member).map(\.hasOpened) == [true, true])
    }

    @Test func removingThisDeviceWaitsUntilAnotherHasOpenedTheShelf() async throws {
        let house = SimHouse()
        try await house.found("sam")
        await house.refresh(["sam"])
        let sam = await house.phone("sam")
        try await house.join("ipad", host: "sam", as: sam.member)
        // The iPad never opened the shelf: it has no keys of its own reading, and would be the only one left.
        await #expect(throws: HouseholdEditError.notAllowed) { try await sam.session.removeThisDevice(now: await house.now) }
        await house.refresh(["ipad", "sam"])
        try await sam.session.removeThisDevice(now: await house.now)
        await house.refresh(["sam", "ipad"], rounds: 2)
        let devices = await house.phone("ipad").replica.devices(of: sam.member)
        #expect(devices.map(\.isThisDevice) == [true])
    }

    @Test func itComesBackAfterARestartAndIsNotWrittenAgain() async throws {
        let house = try await house()
        let ipad = await house.phone("ipad")
        let replica = await ipad.replica
        let restored = try HouseholdReplica(restoring: replica.persistedState)
        #expect(restored.hasOwnDeviceRow)
        #expect(restored.devices(of: replica.me) == replica.devices(of: replica.me))
    }
}
