import CryptoKit
import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold

/// Leaving while the household is stopped (spec section 15, "Leave stays available" while paused by age;
/// plan section 18, Leave under another Apple Account with no other device in). The leaving is signed and
/// written down on this device and reaches no shelf until the household may run again; in a decoy and
/// during a wipe nothing is signed at all.
@Suite struct HouseholdLeavingWhileStoppedTests {
    static let people = ["sam", "rae", "mia"]

    /// Sam's phone with a gate and a store of its own, in a settled household of three.
    private struct Gated {
        let house: SimHouse
        let sam: SimPhone
        let gate: HouseholdRunGate
        let store: HouseholdMemoryStore
        let session: HouseholdSession
    }

    private func gated(identity: (any HouseholdDeviceIdentity)? = nil, withIPad: Bool = false) async throws -> Gated {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        let sam = await house.phone("sam")
        if withIPad {
            try await house.join("ipad", host: "sam", as: sam.member)
            await house.refresh(["ipad", "sam"], rounds: 2)
        }
        let gate = HouseholdRunGate()
        gate.open()
        let store = HouseholdMemoryStore()
        let transport = HouseholdFakeTransport(cloud: house.cloud, member: sam.member.bytes, client: "sam.gated")
        let session = HouseholdSession(replica: await sam.replica, identity: identity ?? sam.identity, transport: transport,
                                       store: store, gate: gate)
        _ = await session.refresh(now: await house.now)
        return Gated(house: house, sam: sam, gate: gate, store: store, session: session)
    }

    @Test(arguments: [HouseholdStopReason.agePause, .anotherAccount])
    func aLeavingWhileStoppedIsWrittenDownHereAndGoesUpOnceTheHouseholdMayRun(reason: HouseholdStopReason) async throws {
        let setup = try await gated()
        let shelf = setup.sam.member.bytes
        let before = await setup.house.cloud.recordNames(on: shelf)
        let writes = await setup.house.cloud.writeCount(shelf)
        setup.gate.close(because: reason)

        try await setup.session.leave(now: await setup.house.now)
        #expect(await setup.session.replica.status == .leaving)
        #expect(await setup.session.replica.deviceStanding == .out(.leftHere))
        let kept = try HouseholdReplica(restoring: try #require(try setup.store.load()))
        #expect(kept.status == .leaving, "written down on this device")
        #expect(kept.personIsOut)

        // Nothing reaches any shelf while it is stopped.
        let stopped = await setup.session.refresh(now: await setup.house.now)
        #expect(stopped.ran == false)
        #expect(await setup.house.cloud.recordNames(on: shelf) == before)
        #expect(await setup.house.cloud.writeCount(shelf) == writes)

        // Back under the person's own account, or the pause lifted: the leaving goes up, and the others read it.
        setup.gate.open()
        let report = await setup.session.refresh(now: await setup.house.now)
        #expect(report.recordsSaved > 0)
        if case .left = report.status {} else { Issue.record("still \(report.status)") }
        await setup.house.refresh(["rae", "mia"], rounds: 2)
        #expect(await setup.house.members("rae").count == 2)
    }

    @Test func underAnotherAccountWithAnotherDeviceInLeavingIsRefused() async throws {
        let setup = try await gated(withIPad: true)
        let statements = await setup.session.replica.roster.statements.count
        setup.gate.close(because: .anotherAccount)
        await #expect(throws: HouseholdEditError.notAllowed) { try await setup.session.leave(now: await setup.house.now) }
        #expect(await setup.session.replica.roster.statements.count == statements, "nothing was signed")
        #expect(await setup.session.replica.status == .active)
        // Paused by age instead, the same person may leave: the pause is the person's, on every device.
        setup.gate.close(because: .agePause)
        try await setup.session.leave(now: await setup.house.now)
        #expect(await setup.session.replica.status == .leaving)
    }

    /// The gate may not know of another account; the carrier does (2c review, finding 6). With the gate open
    /// and the carrier waiting for another account, a person with another device in is refused just the same,
    /// and nothing is signed; with no other device in, the leaving is signed and waits.
    @Test func underAnotherAccountTheCarrierFoundLeavingIsRefusedWithTheGateOpen() async throws {
        let setup = try await gated(withIPad: true)
        let statements = await setup.session.replica.roster.statements.count
        #expect(setup.gate.isOpen)
        await #expect(throws: HouseholdEditError.notAllowed) {
            try await setup.session.leave(now: await setup.house.now, carrierSaysAnotherAccount: true)
        }
        #expect(await setup.session.replica.roster.statements.count == statements, "nothing was signed")
        #expect(await setup.session.replica.status == .active)
        #expect(await setup.session.replica.roster.openMemberships(of: setup.sam.member).count == 2, "the iPad is still in")

        let alone = try await gated()
        try await alone.session.leave(now: await alone.house.now, carrierSaysAnotherAccount: true)
        #expect(await alone.session.replica.status == .leaving)
    }

    /// Through the refresher, the app's door: the carrier's word is asked for at every leaving.
    @MainActor
    @Test func theRefresherPassesTheCarriersWordOn() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        try await a.refresher.leave(carrierSaysAnotherAccount: true)
        await stage.settle()
        #expect(await a.replica.status != .active, "no other device of a's: the leaving goes on")
    }

    @Test(arguments: [HouseholdStopReason.decoy, .wipe])
    func inADecoyOrDuringAWipeNothingIsSigned(reason: HouseholdStopReason) async throws {
        let setup = try await gated()
        let statements = await setup.session.replica.roster.statements.count
        let saved = try #require(try setup.store.load())
        setup.gate.close(because: reason)
        await #expect(throws: HouseholdEditError.notIn) { try await setup.session.leave(now: await setup.house.now) }
        #expect(await setup.session.replica.roster.statements.count == statements)
        #expect(await setup.session.replica.status == .active)
        #expect(try setup.store.load() == saved, "nothing was written down")
    }

    @Test func aGateClosedWithoutAReasonOrNeverOpenedRefusesLeaving() async throws {
        let setup = try await gated()
        setup.gate.close()
        await #expect(throws: HouseholdEditError.notIn) { try await setup.session.leave(now: await setup.house.now) }
        let never = HouseholdRunGate()
        #expect(never.stopReason == nil)
        never.close(because: .wipe)
        never.close(because: .agePause)
        #expect(never.stopReason == .wipe, "a wipe stays a wipe")
        never.open()
        #expect(never.stopReason == nil)
    }

    /// A decoy that begins while the phone signs: what was signed is not kept.
    @Test func aDecoyThatBeginsWhileTheLeavingIsSignedKeepsNothing() async throws {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        let sam = await house.phone("sam")
        let gate = HouseholdRunGate()
        gate.open()
        let identity = GateClosingIdentity(inner: sam.identity, gate: gate, reason: .decoy)
        let store = HouseholdMemoryStore()
        let session = HouseholdSession(replica: await sam.replica, identity: identity,
                                       transport: HouseholdFakeTransport(cloud: house.cloud, member: sam.member.bytes, client: "sam.decoy"),
                                       store: store, gate: gate)
        let statements = await session.replica.roster.statements.count
        await #expect(throws: HouseholdEditError.notIn) { try await session.leave(now: await house.now) }
        #expect(await session.replica.roster.statements.count == statements)
        #expect(await session.replica.status == .active)
        #expect(try store.load() == nil)
    }

    /// Offline is not a stop: the leaving is signed at once and waits for the network like any edit.
    @Test func offlineTheLeavingWaitsForTheNetwork() async throws {
        let setup = try await gated()
        await setup.house.cloud.setOffline("sam.gated", true)
        try await setup.session.leave(now: await setup.house.now)
        let offline = await setup.session.refresh(now: await setup.house.now)
        #expect(offline.ran && offline.recordsSaved == 0)
        #expect(offline.status == .leaving)
        await setup.house.cloud.setOffline("sam.gated", false)
        let online = await setup.session.refresh(now: await setup.house.now)
        if case .left = online.status {} else { Issue.record("still \(online.status)") }
    }

    /// Through the refresher: stopped for an age pause, the person leaves; it goes up after `resume()`.
    @MainActor
    @Test func theRefresherLetsAPersonLeaveWhilePausedByAgeAndNotInADecoy() async throws {
        let stage = try await HouseholdRefresherStage(["a", "b", "c"])
        let a = await stage.device("a")
        a.refresher.cameToFront()
        await stage.settle()
        let saves = a.carrier.saveCount
        a.refresher.stop(.agePause)
        try await a.refresher.leave(carrierSaysAnotherAccount: false)
        await stage.settle()
        #expect(await a.replica.status == .leaving)
        #expect(a.carrier.saveCount == saves, "nothing went up while paused")
        a.refresher.resume()
        await stage.settle()
        if case .left = await a.replica.status {} else { Issue.record("still \(await a.replica.status)") }

        let b = await stage.device("b")
        b.refresher.cameToFront()
        await stage.settle()
        b.refresher.stop(.decoy)
        await #expect(throws: HouseholdEditError.notIn) { try await b.refresher.leave(carrierSaysAnotherAccount: false) }
        #expect(await b.replica.status == .active)
    }
}

/// An identity that closes the household's gate while it signs, as a decoy or a wipe beginning at that
/// moment would.
struct GateClosingIdentity: HouseholdDeviceIdentity {
    let inner: TestHouseholdIdentity
    let gate: HouseholdRunGate
    let reason: HouseholdStopReason

    var keys: HouseholdDeviceKeys { inner.keys }

    func sign(_ transcript: Data, purpose: CryptographicPurpose) async throws -> Data {
        gate.close(because: reason)
        return try await inner.sign(transcript, purpose: purpose)
    }

    func sharedSecret(withEphemeralPublicKey ephemeral: Data) async throws -> SharedSecret {
        try await inner.sharedSecret(withEphemeralPublicKey: ephemeral)
    }
}
