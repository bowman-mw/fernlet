import CryptoKit
import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold

/// The account check of the codes, against a device that cheats (2c review, finding 1). Code 1's digest is
/// bound to the new device's keys, so a photo of it lets no other keys past the check; code 2's is the other
/// device's own, worked out from the account it is signed in to under another tag, so handing code 1's back
/// proves nothing; and a run is answered once.
@Suite struct HouseholdDeviceCodeAccountTests {
    /// Where code 1 keeps the run's number and the account digest.
    static let numberRange = 2 ..< 18
    static let digestRange = (18 + 32 + 32 + 8) ..< (18 + 32 + 32 + 8 + 32)

    /// Code 1 forged with `identity`'s keys around a number and an account digest lifted from a photo.
    static func forgedCode1(number: Data, digest: Data, identity: TestHouseholdIdentity, now: Date) async throws -> Data {
        var fields = HouseholdByteWriter()
        fields.appendFixed(identity.keys.signing)
        fields.appendFixed(identity.keys.agreement)
        fields.appendUInt64(HouseholdDeviceCode.milliseconds(now))
        fields.appendFixed(digest)
        fields.appendByte(HouseholdDeviceKind.iPad.rawValue)
        let head = HouseholdDeviceCode.head(.offer, number: number)
        let signature = try await identity.sign(HouseholdDeviceCode.transcript(head, fields.bytes),
                                                purpose: FernletCryptoPurpose.Signature.householdDeviceCodeV1)
        var code = HouseholdByteWriter()
        code.appendFixed(head + fields.bytes)
        code.appendUInt16(UInt16(signature.count))
        code.appendFixed(signature)
        return code.bytes
    }

    private func household() async throws -> (SimHouse, SimPhone) {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae", "kim"])
        await house.refresh(["sam", "rae", "kim"], rounds: 2)
        return (house, await house.phone("sam"))
    }

    /// Sam's real iPad shows code 1 once and someone photographs it. Days later a stranger shows its own
    /// code 1 around the photographed number and digest: Sam's phone finds it on another account.
    @Test func aPhotoOfCode1GivesAStrangerNoWayPastTheAccountCheck() async throws {
        let (house, sam) = try await household()
        let account = SimHouse.account(of: sam.member)
        let ipad = TestHouseholdIdentity()
        let (_, photo) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: account,
                                                              current: nil, now: await house.now)
        let number = photo.subdata(in: Self.numberRange)
        let digest = photo.subdata(in: Self.digestRange)

        await house.advance(days: 3)
        let stranger = TestHouseholdIdentity()
        // Freshly signed by the stranger, so only the digest can refuse it: it names the iPad's keys.
        let now = await house.now
        let forged = try await Self.forgedCode1(number: number, digest: digest, identity: stranger, now: now)
        #expect(throws: HouseholdDeviceCodeError.anotherAccount) {
            _ = try HouseholdDeviceOffer.read(code1: forged, account: account, now: now)
        }
        #expect(await sam.replica.roster.view.currentDevices(of: sam.member).count == 1)
    }

    /// The device that is in answers a run once: the same code 1 shown again (a photo, or the screen read
    /// twice) gets no second code 2.
    @Test func aRunIsAnsweredOnce() async throws {
        let (house, sam) = try await household()
        let account = SimHouse.account(of: sam.member)
        let ipad = TestHouseholdIdentity()
        let (_, code1) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: account,
                                                              current: nil, now: await house.now)
        let offer = try HouseholdDeviceOffer.read(code1: code1, account: account, now: await house.now)
        _ = try await sam.session.ownDeviceCode2(for: offer, display: Data(), account: account, now: await house.now)
        let again = try HouseholdDeviceOffer.read(code1: code1, account: account, now: await house.now)
        await #expect(throws: HouseholdDeviceCodeError.anotherRun) {
            _ = try await sam.session.ownDeviceCode2(for: again, display: Data(), account: account, now: await house.now)
        }
    }

    /// A code 2 that is refused answers nothing (second 2c review, finding 4): Sam has three devices in, so his
    /// phone refuses the fourth's code 1; once he takes one out, the same code 1 read again gets its code 2.
    @Test func aRefusedCode2LeavesTheRunUnanswered() async throws {
        let (house, sam) = try await household()
        _ = try await house.addByCodes("ipad", host: "sam")
        await house.refresh(["sam"])
        _ = try await house.addByCodes("ipad2", host: "sam")
        #expect(await house.settle(["sam", "rae", "kim", "ipad", "ipad2"], limit: 12) != nil)
        let account = SimHouse.account(of: sam.member)
        let fourth = TestHouseholdIdentity()
        let (_, code1) = try await HouseholdNewDeviceRun.begin(identity: fourth, kind: .iPad, account: account,
                                                              current: nil, now: await house.now)
        let offer = try HouseholdDeviceOffer.read(code1: code1, account: account, now: await house.now)
        await #expect(throws: HouseholdDeviceCodeError.refused(.tooManyDevices)) {
            _ = try await sam.session.ownDeviceCode2(for: offer, display: Data(), account: account, now: await house.now)
        }
        let ipad2 = await house.phone("ipad2")
        try await sam.session.takeOut(phone: ipad2.identity.keys.signing, now: await house.now)
        await house.refresh(["sam"], rounds: 2)
        let again = try HouseholdDeviceOffer.read(code1: code1, account: account, now: await house.now)
        let made = try await sam.session.ownDeviceCode2(for: again, display: Data(), account: account, now: await house.now)
        #expect(made.run.offer.keys == fourth.keys, "the same run, answered now")
    }

    /// Sam's new iPad shows code 1 on Sam's account. Rae's modified phone scans it, skips its own check, and
    /// answers on her account: the iPad finds code 2 on another account and asks nothing.
    @Test func aHostOnAnotherAccountCannotPassTheNewDevicesCheck() async throws {
        let (house, sam) = try await household()
        let rae = await house.phone("rae")
        let samAccount = SimHouse.account(of: sam.member)
        let raeAccount = SimHouse.account(of: rae.member)
        let ipad = TestHouseholdIdentity()
        let now = await house.now
        var (run, code1) = try await HouseholdNewDeviceRun.begin(identity: ipad, kind: .iPad, account: samAccount,
                                                                current: nil, now: now)
        #expect(throws: HouseholdDeviceCodeError.anotherAccount) {
            _ = try HouseholdDeviceOffer.read(code1: code1, account: raeAccount, now: now)
        }
        let offer = HouseholdDeviceOffer(keys: ipad.keys, kind: .iPad, number: code1.subdata(in: Self.numberRange),
                                         madeAt: now, readAt: now)
        let (_, code2) = try await rae.session.ownDeviceCode2(for: offer, display: Data("Maple Street, Sam".utf8),
                                                              account: raeAccount, now: now)
        await #expect(throws: HouseholdDeviceCodeError.anotherAccount) {
            _ = try await run.read(code2: code2, identity: ipad, account: samAccount, now: now)
        }
        #expect(run.ask == nil && run.request == nil)
    }

    /// Code 1's digest handed back is not code 2's: the two are made under different tags, from different
    /// parts, so neither can be made from the other.
    @Test func code1sDigestHandedBackIsNotCode2s() {
        let number = Data(repeating: 0x22, count: 16)
        let keys = TestHouseholdIdentity().keys
        let offer = HouseholdDeviceCode.offerDigest(number: number, account: "_acc-sam", keys: keys)
        let request = HouseholdDeviceCode.requestDigest(number: number, account: "_acc-sam", newDevice: keys.signing)
        #expect(offer != request)
        #expect(offer != HouseholdDeviceCode.offerDigest(number: number, account: "_acc-sam", keys: TestHouseholdIdentity().keys))
        #expect(request != HouseholdDeviceCode.requestDigest(number: number, account: "_acc-rae", newDevice: keys.signing))
    }
}
