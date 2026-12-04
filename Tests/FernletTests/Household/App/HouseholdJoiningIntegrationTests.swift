import CloudKitSync
import FernletDomainModel
import FernletSocial
import Foundation
import ProximityKit
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// Joining wired to the store (household step 2c, integration): the exchange's gate and sinks, the identity it
/// signs with, the household founded at the first yes, a joined phone's household opening here, and an old
/// household giving way to a new one.
@MainActor
@Suite(.serialized)
struct HouseholdJoiningIntegrationTests {
    @Test func theExchangeIsWiredAndOffUntilHouseholdsAreSwitchedOn() {
        let app = makeTestStore()
        app.householdAccountSwitch = HouseholdCloudSwitch()
        let exchange = app.meshFeatures.household
        #expect(exchange.isEnabledProvider?() == false, "no way in before step 2e")
        #expect(exchange.sessionForYes != nil && exchange.accountsMatch != nil && exchange.prepareShelf != nil)
        #expect(exchange.onJoined != nil && exchange.onAsked != nil && exchange.onAskEnded != nil && exchange.onRefused != nil)
        #expect(exchange.isInAHouseholdProvider?() == false)
        app.householdJoiningForTesting = true
        #expect(exchange.isEnabledProvider?() == true)
        app.duressSessionActive = true
        #expect(exchange.isEnabledProvider?() == false, "never in a decoy")
        app.duressSessionActive = false
        #expect(exchange.accountsMatch?(nil, nil) == false, "an account that cannot be told is never let in twice")
    }

    @Test func theHouseholdSignsWithTheMeshsOwnIdentity() throws {
        let app = makeTestStore()
        let identity = try #require(app.householdIdentityFactory?())
        #expect(IdentityService.fingerprintsMatch(IdentityService.fingerprint(of: identity.keys.signing),
                                                  app.meshNetworkManager.localFingerprint))
        #expect(app.meshFeatures.household.deviceIdentity()?.keys == identity.keys)
    }

    @Test func theFirstYesFoundsOneHouseholdForEveryYes() async throws {
        let cloud = HouseholdFakeCloud()
        let identity = TestHouseholdIdentity()
        let app = HouseholdAppRig.store(identity: identity, cloud: cloud, client: "mike")
        let me = HouseholdMemberID(firstPhone: identity.keys.signing)
        let round = UUID()
        app.household.flows.plan = HouseholdFoundingPlan(
            name: "Maple Street", sharing: .basics, round: round,
            carrier: HouseholdAppRig.carrier(cloud: cloud, member: me, client: "mike"))
        #expect(await app.householdSessionForYes(round: UUID()) == nil, "a yes in another round founds nothing")
        async let first = app.householdSessionForYes(round: round)
        async let second = app.householdSessionForYes(round: round)
        let one = try #require(await first)
        let other = try #require(await second)
        #expect(one === other, "two yeses at once get the same household")
        let replica = await one.replica
        #expect(replica.me == me && replica.status == .active)
        #expect(HouseholdRowReading.householdName(in: replica) == "Maple Street")
        #expect(HouseholdRowReading.sharing(in: replica)?.setting == .basics)
        #expect(HouseholdRowReading.memberNames(in: replica)[me] == app.householdMyself.name)
        #expect(app.household.flows.plan == nil && app.householdRuntime != nil)
        #expect(await app.householdSessionForYes(round: UUID()) === one, "later yeses join the household open here")
    }

    @Test func aJoinedPhoneOpensTheHouseholdWritesItsNameAndSaysSo() async throws {
        let house = SimHouse()
        try await house.found("mike")
        let rae = try await house.join("rae", host: "mike")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app")
        let ask = UUID()
        app.household.flows.noteAnswer(HouseholdJoinAnswerMemory(name: "Rae", householdName: "Maple Street",
                                                                 isForANewDevice: false, at: Date()), for: ask)
        app.householdJoined(await rae.replica, ask: ask)
        #expect(await HouseholdAppRig.wait { app.household.justJoined == "Maple Street" })
        let runtime = try #require(app.householdRuntime)
        #expect(HouseholdRowReading.memberNames(in: await runtime.session.replica)[rae.member] == "Rae")
        #expect(app.householdIsInAHousehold, "an ask now answers Not yet by itself")
        #expect(app.household.flows.takeAnswer(for: ask) == nil, "the answer is used once")
    }

    @Test func aJoinedPhoneWithAnotherIdentityOpensNothing() async throws {
        let house = SimHouse()
        try await house.found("mike")
        let rae = try await house.join("rae", host: "mike")
        let app = HouseholdAppRig.store(identity: TestHouseholdIdentity(), cloud: house.cloud, client: "rae-app")
        app.householdJoined(await rae.replica, ask: UUID())
        #expect(app.householdRuntime == nil)
    }

    @Test func aHouseholdThatIsOutGivesWayToTheNewOne() async throws {
        let cloud = HouseholdFakeCloud()
        let identity = TestHouseholdIdentity()
        let app = HouseholdAppRig.store(identity: identity, cloud: cloud, client: "mike")
        let me = HouseholdMemberID(firstPhone: identity.keys.signing)
        let old = try await identity.found(try HouseholdFoundingDraft(keys: identity.keys, access: nil, now: Date()))
        let first = try await app.beginHouseholdHere(old, identity: identity,
                                                    carrier: HouseholdAppRig.carrier(cloud: cloud, member: me, client: "mike"))
        let fresh = try await identity.found(try HouseholdFoundingDraft(keys: identity.keys, access: nil, now: Date()))
        let second = try await app.beginHouseholdHere(fresh, identity: identity,
                                                     carrier: HouseholdAppRig.carrier(cloud: cloud, member: me, client: "mike"))
        #expect(first !== second && app.householdRuntime === second)
        #expect(!first.gate.isOpen, "the old household stopped for good")
        #expect(await second.session.replica.household == fresh.household)
        #expect(second.gate.isOpen && app.householdAccountSwitch.isOn)
    }
}
