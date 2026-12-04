import CryptoKit
import Foundation
import Testing
@testable import FernletHousehold

/// Adding one's own device by code (plan section 18): four codes between two devices of one person on one
/// Apple Account, the whole key ring handed over, the rest read from the person's own shelf.
@Suite struct HouseholdDeviceCodeTests {
    static let people = ["sam", "rae", "mia", "leo", "kim"]

    /// A household of five that has seen `goings` people leave, each going a key change, with rows sealed
    /// under each key.
    private func house(goings: Int) async throws -> SimHouse {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        try await house.put("sam", .recipe, .random(), "bread")
        try await house.put("rae", .recipe, .random(), "soup")
        try await house.putJoint("kim", .grocery, .random(), "milk")
        await house.refresh(Self.people, rounds: 2)
        let leavers = ["rae", "mia", "leo"]
        // R2: bounded by the three leavers.
        for index in 0 ..< goings {
            try await house.leave(leavers[index])
            let staying = Self.people.filter { !leavers.prefix(index + 1).contains($0) }
            #expect(await house.settle(staying, limit: 10) != nil)
            try await house.put("kim", .recipe, .random(), "stew \(index)")
            try await house.putJoint("sam", .grocery, .random(), "eggs \(index)")
            await house.refresh(staying, rounds: 2)
        }
        return house
    }

    private func staying(after goings: Int) -> [String] {
        Self.people.filter { !["rae", "mia", "leo"].prefix(goings).contains($0) }
    }

    @Test(arguments: [0, 1, 3])
    func aPhoneAddsItsIPadAndBothEndWithEveryRowAndKey(goings: Int) async throws {
        let house = try await house(goings: goings)
        let sam = await house.phone("sam")
        #expect(await house.keyIDs("sam").count == goings + 1)
        let ipad = try await house.addByCodes("ipad", host: "sam")
        #expect(ipad.member == sam.member)

        // Before the iPad has read anything, the phone lists it as an iPad that has not opened the shelf.
        await house.refresh(["sam"])
        let listed = await sam.replica.devices(of: sam.member)
        #expect(listed.map(\.kind) == [.unknown, .iPad])
        #expect(listed.map(\.hasOpened) == [true, false])

        let everyone = staying(after: goings) + ["ipad"]
        #expect(await house.settle(everyone, limit: 12) != nil)
        #expect(await ipad.replica.deviceStanding == .isIn)
        #expect(await house.keyIDs("ipad") == house.keyIDs("sam"), "every key, the old ones too")
        #expect(await house.agree(everyone), "every row")
        #expect(await house.texts("ipad", .recipe).contains("bread"))
        #expect(await sam.replica.devices(of: sam.member).map(\.hasOpened) == [true, true])
        // Everyone can see that a device was added for Sam, signed by Sam's own phone.
        let kim = await house.phone("kim").replica
        let added = kim.roster.statements.values.filter { $0.addition?.keys == ipad.identity.keys }
        #expect(added.map(\.signerMember) == [sam.member])
    }

    /// What the iPad said it was is remembered on the phone that added it, across a restart, until the
    /// iPad says so itself.
    @Test func theKindOfADeviceNotOpenedYetIsWrittenDown() async throws {
        let house = try await house(goings: 0)
        let sam = await house.phone("sam")
        try await house.addByCodes("ipad", host: "sam")
        let restored = try HouseholdReplica(restoring: await sam.replica.persistedState)
        #expect(restored.devices(of: sam.member).map(\.kind) == [.unknown, .iPad])
        #expect(restored.devices(of: sam.member).map(\.hasOpened) == [true, false])
    }

    @Test func aPhotoOfCode4OpensNothingOnAnotherDevice() async throws {
        let house = try await house(goings: 0)
        let sam = await house.phone("sam")
        let account = SimHouse.account(of: sam.member)
        let ipad = TestHouseholdIdentity()
        var (run, code1) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: account, current: nil, now: await house.now)
        let offer = try HouseholdDeviceOffer.read(code1: code1, account: account, now: await house.now)
        let (hostRun, code2) = try await sam.session.ownDeviceCode2(for: offer, display: Data(), account: account, now: await house.now)
        _ = try await run.read(code2: code2, identity: ipad, account: account, now: await house.now)
        let code4 = try await sam.session.ownDeviceCode4(hostRun, code3: try await run.consent(identity: ipad, now: await house.now),
                                                         now: await house.now)

        // The code carries nothing readable: not the name key, not a key's secret.
        let replica = await sam.replica
        #expect(code4.range(of: replica.namer.nameKey) == nil)
        for key in replica.ring.keys.values { #expect(code4.range(of: key.secret) == nil) }
        // Another device that photographs it (or one claiming the iPad's public keys) cannot open it.
        let stranger = TestHouseholdIdentity()
        let ephemeral = Data(code4.dropFirst(18).prefix(32))
        let box = Data(code4.dropFirst(18 + 32 + 4))
        let secret = try await stranger.sharedSecret(withEphemeralPublicKey: ephemeral)
        for recipient in [stranger.keys, ipad.keys] {
            #expect(throws: HouseholdDeviceCodeError.notForThisDevice) {
                _ = try HouseholdDeviceCode.open(box, secret: secret, step: .keys, number: run.number, ephemeral: ephemeral, recipient: recipient)
            }
        }
        // Nor is it the `again` code for anyone.
        await #expect(throws: HouseholdDeviceCodeError.notThisStep) {
            _ = try await HouseholdNewDeviceRun.read(againCode: code4, identity: stranger, now: await house.now)
        }
        // The iPad itself opens it.
        let made = try await run.read(code4: code4, identity: ipad, now: await house.now)
        #expect(made.household == replica.household)
    }

    @Test func twoAccountsAreRefusedOnEitherDevice() async throws {
        let house = try await house(goings: 0)
        let sam = await house.phone("sam")
        let account = SimHouse.account(of: sam.member)
        let ipad = TestHouseholdIdentity()
        var (run, code1) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: "_acc-somebody-else",
                                                                current: nil, now: await house.now)
        #expect(throws: HouseholdDeviceCodeError.anotherAccount) {
            _ = try HouseholdDeviceOffer.read(code1: code1, account: account, now: Date(timeIntervalSince1970: 1_800_000_000))
        }
        // The same account at code 1, another by the time code 2 is read on the new device.
        (run, code1) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: account, current: nil, now: await house.now)
        let offer = try HouseholdDeviceOffer.read(code1: code1, account: account, now: await house.now)
        let (_, code2) = try await sam.session.ownDeviceCode2(for: offer, display: Data(), account: account, now: await house.now)
        await #expect(throws: HouseholdDeviceCodeError.anotherAccount) {
            _ = try await run.read(code2: code2, identity: ipad, account: "_acc-somebody-else", now: await house.now)
        }
        #expect(run.request == nil)
    }

    @Test func codesRunOutAfterFiveMinutes() async throws {
        let house = try await house(goings: 0)
        let sam = await house.phone("sam")
        let account = SimHouse.account(of: sam.member)
        let ipad = TestHouseholdIdentity()
        let start = await house.now
        var (run, code1) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: account, current: nil, now: start)
        #expect(throws: HouseholdDeviceCodeError.expired) {
            _ = try HouseholdDeviceOffer.read(code1: code1, account: account, now: start + 301)
        }
        let offer = try HouseholdDeviceOffer.read(code1: code1, account: account, now: start + 60)
        let (hostRun, code2) = try await sam.session.ownDeviceCode2(for: offer, display: Data(), account: account, now: start + 60)
        await #expect(throws: HouseholdDeviceCodeError.expired) {
            var late = run
            _ = try await late.read(code2: code2, identity: ipad, account: account, now: start + 301)
        }
        _ = try await run.read(code2: code2, identity: ipad, account: account, now: start + 120)
        let code3 = try await run.consent(identity: ipad, now: start + 120)
        await #expect(throws: HouseholdDeviceCodeError.expired) {
            _ = try await sam.session.ownDeviceCode4(hostRun, code3: code3, now: start + 60 + 301)
        }
        await #expect(throws: HouseholdDeviceCodeError.expired) { _ = try await run.consent(identity: ipad, now: start + 301) }
        #expect(run.hasExpired(now: start + 301) && !run.hasExpired(now: start + 300))
    }

    @Test func aCodeOfAnotherRunOrWithAnotherNumberIsNotTheOneWaitedFor() async throws {
        let house = try await house(goings: 0)
        let sam = await house.phone("sam")
        let account = SimHouse.account(of: sam.member)
        let ipad = TestHouseholdIdentity()
        let at = await house.now
        var (first, firstCode1) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: account, current: nil, now: at)
        var (second, secondCode1) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: account, current: nil, now: at)
        let firstOffer = try HouseholdDeviceOffer.read(code1: firstCode1, account: account, now: at)
        let secondOffer = try HouseholdDeviceOffer.read(code1: secondCode1, account: account, now: at)
        let (firstHostRun, firstCode2) = try await sam.session.ownDeviceCode2(for: firstOffer, display: Data(), account: account, now: at)
        let (secondHostRun, secondCode2) = try await sam.session.ownDeviceCode2(for: secondOffer, display: Data(), account: account, now: at)
        // The new device's second run is shown the first run's code 2.
        await #expect(throws: HouseholdDeviceCodeError.anotherRun) {
            _ = try await second.read(code2: firstCode2, identity: ipad, account: account, now: at)
        }
        _ = try await first.read(code2: firstCode2, identity: ipad, account: account, now: at)
        _ = try await second.read(code2: secondCode2, identity: ipad, account: account, now: at)
        // The device that is in reads code 3 of the other run: another number.
        let secondCode3 = try await second.consent(identity: ipad, now: at)
        await #expect(throws: HouseholdDeviceCodeError.anotherRun) {
            _ = try await sam.session.ownDeviceCode4(firstHostRun, code3: secondCode3, now: at)
        }
        // A code of another step is not the one waited for either.
        await #expect(throws: HouseholdDeviceCodeError.notThisStep) {
            _ = try await sam.session.ownDeviceCode4(secondHostRun, code3: secondCode2, now: at)
        }
        #expect(throws: HouseholdDeviceCodeError.malformed) {
            _ = try HouseholdDeviceOffer.read(code1: Data("https://example.com".utf8), account: account, now: at)
        }
    }

    @Test func theIPadAddsThePhonesReplacement() async throws {
        let house = try await house(goings: 0)
        let sam = await house.phone("sam")
        let ipad = try await house.addByCodes("ipad", host: "sam")
        #expect(await house.settle(Self.people + ["ipad"], limit: 12) != nil)
        // The phone is lost. The iPad adds the new phone, then takes the lost one out.
        let phone2 = try await house.addByCodes("phone2", host: "ipad", kind: .iPhone)
        try await ipad.session.takeOut(phone: sam.identity.keys.signing, now: await house.now)
        let everyone = ["ipad", "phone2", "rae", "mia", "leo", "kim"]
        #expect(await house.settle(everyone, limit: 12) != nil)
        #expect(await phone2.replica.deviceStanding == .isIn)
        #expect(await house.keyIDs("phone2") == house.keyIDs("ipad"))
        #expect(await house.agree(everyone))
        #expect(await house.texts("phone2", .recipe).contains("bread"), "the person's own recipe, from the lost phone")
        let devices = await house.phone("rae").replica.roster.view.currentDevices(of: sam.member)
        #expect(Set(devices) == [ipad.identity.keys, phone2.identity.keys])
        #expect(await phone2.replica.devices(of: sam.member).map(\.kind) == [.iPad, .iPhone])
    }

    @Test func aFourthDeviceIsRefused() async throws {
        let house = try await house(goings: 0)
        try await house.addByCodes("ipad", host: "sam")
        // Not before the iPad's `added` is on the shelf, where the next device reads the roster.
        let sam0 = await house.phone("sam")
        await #expect(throws: HouseholdDeviceCodeError.notReady) { try await house.addByCodes("early", host: "sam") }
        #expect(await sam0.replica.isReadyToAddOwnDevice == false)
        await house.refresh(["sam"])
        try await house.addByCodes("phone2", host: "sam", kind: .iPhone)
        #expect(await house.settle(Self.people + ["ipad", "phone2"], limit: 12) != nil)
        let sam = await house.phone("sam")
        let account = SimHouse.account(of: sam.member)
        let fourth = TestHouseholdIdentity()
        let (_, code1) = try await HouseholdNewDeviceRun.begin(identity: fourth, kind: .iPad, account: account, current: nil, now: await house.now)
        let offer = try HouseholdDeviceOffer.read(code1: code1, account: account, now: await house.now)
        await #expect(throws: HouseholdDeviceCodeError.refused(.tooManyDevices)) {
            _ = try await sam.session.ownDeviceCode2(for: offer, display: Data(), account: account, now: await house.now)
        }
        #expect(await sam.replica.roster.view.currentDevices(of: sam.member).count == 3)
    }

    @Test func aDeviceInAHouseholdCannotBeginAndOneThatHasNotReadCannotHost() async throws {
        let house = try await house(goings: 0)
        let rae = await house.phone("rae")
        await #expect(throws: HouseholdDeviceCodeError.alreadyInAHousehold) {
            _ = try await HouseholdNewDeviceRun.begin(identity: rae.identity, kind: .iPhone, account: "_acc",
                                                      current: await rae.replica, now: await house.now)
        }
        try await house.leave("rae")
        _ = try await HouseholdNewDeviceRun.begin(identity: rae.identity, kind: .iPhone, account: "_acc",
                                                  current: await rae.replica, now: await house.now)
        // A device that has not read its person's shelf whole cannot hand anything over.
        let mia = await house.phone("mia")
        try await house.join("mia2", host: "mia", as: mia.member)
        let fresh = await house.phone("mia2")
        #expect(await fresh.replica.isReadyToAddOwnDevice == false)
        let account = SimHouse.account(of: mia.member)
        let (_, code1) = try await HouseholdNewDeviceRun.begin(identity: TestHouseholdIdentity(), kind: .iPad, account: account,
                                                              current: nil, now: await house.now)
        let offer = try HouseholdDeviceOffer.read(code1: code1, account: account, now: await house.now)
        await #expect(throws: HouseholdDeviceCodeError.notReady) {
            _ = try await fresh.session.ownDeviceCode2(for: offer, display: Data(), account: account, now: await house.now)
        }
    }

    /// Fernlet deleted and put back on the iPad: the same device, still in, with an empty store. The phone
    /// shows the `again` code; no statement, no key change, and the iPad reads its shelf again.
    @Test func aReinstalledDeviceIsHandedItsKeysAgainAndReadsItsShelf() async throws {
        let house = try await house(goings: 1)
        let sam = await house.phone("sam")
        let ipad = try await house.addByCodes("ipad", host: "sam")
        let everyone = staying(after: 1) + ["ipad"]
        #expect(await house.settle(everyone, limit: 12) != nil)
        let statements = await sam.replica.roster.statements.count
        let keys = await house.keyIDs("sam")

        let code = try await sam.session.ownDeviceCodeAgain(for: ipad.identity.keys.signing, now: await house.now)
        // Only the iPad opens it.
        await #expect(throws: HouseholdDeviceCodeError.notForThisDevice) {
            _ = try await HouseholdNewDeviceRun.read(againCode: code, identity: TestHouseholdIdentity(), now: await house.now)
        }
        let fresh = try await HouseholdNewDeviceRun.read(againCode: try relay(code), identity: ipad.identity, now: await house.now)
        #expect(fresh.rows.count <= 2 * HouseholdBounds.maxDevicesPerMember, "only roster rows were handed over")
        // Put back, Fernlet has a fresh carrier too (the app's files went with it): a new client of the fake cloud.
        let again = await house.register("ipad-again", member: fresh.me, identity: ipad.identity, replica: fresh)
        let afterwards = staying(after: 1) + ["ipad-again"]
        // Its first reading is of its own shelf alone (the roster it was handed names nobody else yet), and
        // writes nothing: read once more before settling.
        await house.refresh(["ipad-again"], rounds: 2)
        #expect(await house.settle(afterwards, limit: 12) != nil)
        #expect(await again.replica.deviceStanding == .isIn)
        #expect(await again.replica.hasOwnDeviceRow, "its own row, read back from the shelf")
        #expect(await house.keyIDs("ipad-again") == keys)
        #expect(await house.agree(afterwards))
        #expect(await sam.replica.roster.statements.count == statements, "no new statement")
        #expect(await house.keyIDs("sam") == keys, "no key change")
    }

    /// Code 4 never scanned: the `added` is signed, the iPad has nothing. The list offers Show again.
    @Test func anIPadThatMissedCode4IsShownTheCodeAgain() async throws {
        let house = try await house(goings: 0)
        let sam = await house.phone("sam")
        let account = SimHouse.account(of: sam.member)
        let ipad = TestHouseholdIdentity()
        var (run, code1) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: account, current: nil, now: await house.now)
        let offer = try HouseholdDeviceOffer.read(code1: code1, account: account, now: await house.now)
        let (hostRun, code2) = try await sam.session.ownDeviceCode2(for: offer, display: Data(), account: account, now: await house.now)
        _ = try await run.read(code2: code2, identity: ipad, account: account, now: await house.now)
        _ = try await sam.session.ownDeviceCode4(hostRun, code3: try await run.consent(identity: ipad, now: await house.now),
                                                 now: await house.now)
        await house.refresh(["sam"])
        #expect(await sam.replica.devices(of: sam.member).map(\.hasOpened) == [true, false])
        await house.advance(3_600)
        let code = try await sam.session.ownDeviceCodeAgain(for: ipad.keys.signing, now: await house.now)
        let replica = try await HouseholdNewDeviceRun.read(againCode: code, identity: ipad, now: await house.now)
        await house.setKind("ipad", .iPad)
        _ = await house.register("ipad", member: replica.me, identity: ipad, replica: replica)
        #expect(await house.settle(Self.people + ["ipad"], limit: 12) != nil)
        #expect(await sam.replica.devices(of: sam.member).map(\.hasOpened) == [true, true])
        // `again` is only for a device of the person that is in, never for this device or anyone else's.
        let rae = await house.phone("rae")
        for key in [rae.identity.keys.signing, sam.identity.keys.signing] {
            await #expect(throws: HouseholdDeviceCodeError.refused(.notFound)) {
                _ = try await sam.session.ownDeviceCodeAgain(for: key, now: await house.now)
            }
        }
    }
}
