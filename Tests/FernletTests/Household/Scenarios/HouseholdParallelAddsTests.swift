import CryptoKit
import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold

/// Two adds under way at once on one host (2c review, finding 4). Each request passed the seat check when it was
/// made; the statement is signed only if the seats still hold when the consent comes, so the first to finish
/// takes the last seat or a person's third device, and the other is refused.
@Suite struct HouseholdParallelAddsTests {
    /// Sam has two devices in. Two runs of the codes at once on his phone each pass code 2's device count; only
    /// the first to reach code 4 adds a device, and the second is refused as a fourth.
    @Test func twoParallelRunsMakeNoFourthDevice() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae", "kim"])
        _ = try await house.addByCodes("ipad", host: "sam")
        #expect(await house.settle(["sam", "rae", "kim", "ipad"], limit: 12) != nil)
        let sam = await house.phone("sam")
        let account = SimHouse.account(of: sam.member)
        let now = await house.now
        var runs: [(HouseholdNewDeviceRun, HouseholdOwnDeviceHostRun, TestHouseholdIdentity)] = []
        // R2: bounded by two runs.
        for _ in 0 ..< 2 {
            let identity = TestHouseholdIdentity()
            var (run, code1) = try await HouseholdNewDeviceRun.begin(identity: identity, kind: .iPad, account: account,
                                                                    current: nil, now: now)
            let offer = try HouseholdDeviceOffer.read(code1: code1, account: account, now: now)
            let (hostRun, code2) = try await sam.session.ownDeviceCode2(for: offer, display: Data(), account: account, now: now)
            _ = try await run.read(code2: code2, identity: identity, account: account, now: now)
            runs.append((run, hostRun, identity))
        }
        let (first, firstHost, firstID) = runs[0]
        let (second, secondHost, secondID) = runs[1]
        _ = try await sam.session.ownDeviceCode4(firstHost, code3: try await first.consent(identity: firstID, now: now), now: now)
        let secondCode3 = try await second.consent(identity: secondID, now: now)
        await #expect(throws: HouseholdDeviceCodeError.refused(.tooManyDevices)) {
            _ = try await sam.session.ownDeviceCode4(secondHost, code3: secondCode3, now: now)
        }
        let view = await sam.replica.roster.view
        #expect(view.currentDevices(of: sam.member).count == HouseholdBounds.maxDevicesPerMember)
        #expect(!view.isCurrent(device: secondID.keys.signing))
    }

    /// Seven people are in and two newcomers say yes at once: both requests are made, the first consent takes the
    /// eighth seat, and the second is refused as a household that is full.
    @Test func twoNewcomersAtOnceDoNotMakeANinthPerson() async throws {
        let house = SimHouse()
        let seven = ["a", "b", "c", "d", "e", "f", "g"]
        try await house.foundHousehold(seven)
        let host = await house.phone("a")
        let now = await house.now
        let first = TestHouseholdIdentity(), second = TestHouseholdIdentity()
        var requests: [HouseholdAddRequest] = []
        // R2: bounded by two newcomers.
        for newcomer in [first, second] {
            let keys = newcomer.keys
            requests.append(try await host.session.edit { replica in
                try replica.makeAddRequest(member: HouseholdMemberID(firstPhone: keys.signing), keys: keys,
                                           access: Data("way".utf8), now: now)
            })
        }
        _ = try await host.session.completeAdd(requests[0], consent: try await first.consent(to: requests[0]))
        let late = try await second.consent(to: requests[1])
        await #expect(throws: HouseholdEditError.householdFull) {
            _ = try await host.session.completeAdd(requests[1], consent: late)
        }
        let view = await host.replica.roster.view
        #expect(view.currentMembers.count == HouseholdBounds.maxMembers)
        #expect(!view.isCurrent(device: second.keys.signing))
    }

    /// The same with signing that takes a while, as a real identity's does: both consents arrive and are signed
    /// at once, each checked before the other is kept. The seats are checked again after signing, so the second
    /// is still refused.
    @Test func twoConsentsSignedAtOnceDoNotBothTakeTheLastSeat() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b", "c", "d", "e", "f", "g"])
        let host = await house.phone("a")
        let session = HouseholdSession(replica: await host.replica, identity: SlowSigningIdentity(inner: host.identity),
                                       transport: HouseholdFakeTransport(cloud: house.cloud, member: host.member.bytes, client: "a.slow"))
        let now = await house.now
        let first = TestHouseholdIdentity(), second = TestHouseholdIdentity()
        var pairs: [(HouseholdAddRequest, Data)] = []
        // R2: bounded by two newcomers.
        for newcomer in [first, second] {
            let keys = newcomer.keys
            let request = try await session.edit { replica in
                try replica.makeAddRequest(member: HouseholdMemberID(firstPhone: keys.signing), keys: keys,
                                           access: Data("way".utf8), now: now)
            }
            pairs.append((request, try await newcomer.consent(to: request)))
        }
        let (firstRequest, firstConsent) = pairs[0]
        let (secondRequest, secondConsent) = pairs[1]
        async let one = try? session.completeAdd(firstRequest, consent: firstConsent)
        async let two = try? session.completeAdd(secondRequest, consent: secondConsent)
        let kept = [await one, await two].compactMap { $0 }
        #expect(kept.count == 1, "one of the two is kept")
        #expect(await session.replica.roster.view.currentMembers.count == HouseholdBounds.maxMembers)
    }

    /// The same request finished twice (a host showing code 4 again) asks nothing more the second time.
    @Test func theSameRequestFinishedTwiceIsNotRefused() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["sam", "rae"])
        let sam = await house.phone("sam")
        let now = await house.now
        let newcomer = TestHouseholdIdentity()
        let keys = newcomer.keys
        let request = try await sam.session.edit { replica in
            try replica.makeAddRequest(member: HouseholdMemberID(firstPhone: keys.signing), keys: keys,
                                       access: Data("way".utf8), now: now)
        }
        let consent = try await newcomer.consent(to: request)
        let once = try await sam.session.completeAdd(request, consent: consent)
        let twice = try await sam.session.completeAdd(request, consent: consent)
        #expect(once.header.item == twice.header.item)
    }
}

/// An identity whose signing takes a moment, as a real one's does: the session's actor runs other work meanwhile.
struct SlowSigningIdentity: HouseholdDeviceIdentity {
    let inner: TestHouseholdIdentity

    var keys: HouseholdDeviceKeys { inner.keys }

    func sign(_ transcript: Data, purpose: CryptographicPurpose) async throws -> Data {
        try await Task.sleep(nanoseconds: 20_000_000)
        return try await inner.sign(transcript, purpose: purpose)
    }

    func sharedSecret(withEphemeralPublicKey ephemeral: Data) async throws -> SharedSecret {
        try await inner.sharedSecret(withEphemeralPublicKey: ephemeral)
    }
}
