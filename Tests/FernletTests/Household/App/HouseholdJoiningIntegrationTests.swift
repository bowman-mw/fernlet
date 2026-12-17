import CloudKitSync
import FernletDomainModel
@testable import FernletSocial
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

    // MARK: - An old ask and a new household

    /// An ask Rae's phone was shown before her own household began.
    private func oldAsk(_ name: String = "Cedar House") -> HouseholdJoinIncomingAsk {
        let host = HouseholdJoinPerson(name: "Mike", look: nil)
        return HouseholdJoinIncomingAsk(
            id: UUID(), fingerprint: "aa", ask: HouseholdJoinAsk(householdName: name, host: host, residents: [host], alsoAsked: [],
                                                                 sharing: .mostMeals, asMember: nil),
            isInAnotherHousehold: false)
    }

    @Test func anOldAskNeverReplacesAHouseholdThatBeganSince() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["mike", "rae"])
        let rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        let incoming = oldAsk()
        app.household.offer(incoming)
        let mine = try await HouseholdAppRig.open("rae", of: house, in: app)
        #expect(await HouseholdAppRig.wait { app.household.model.standing == .active })
        #expect(await app.answerHouseholdAsk(joins: true, goOnAnyway: true) == .notSent)
        #expect(app.household.incomingAsk == nil && app.household.flows.answerCarrier == nil, "the ask closes")
        // The statement of one that was under way comes all the same: the household here stays.
        let other = try await rae.identity.found(try HouseholdFoundingDraft(keys: rae.identity.keys, access: nil, now: Date()))
        app.householdJoined(other, ask: incoming.id)
        #expect(!app.household.flows.isOpeningJoined && app.householdRuntime === mine && mine.gate.isOpen)
    }

    @Test func whileAHouseholdOpensHereNoOtherBegins() async throws {
        let app = HouseholdAppRig.store(identity: TestHouseholdIdentity(), cloud: HouseholdFakeCloud(), client: "a")
        app.household.flows.isOpeningJoined = true
        #expect(app.meshFeatures.household.isInAHouseholdProvider?() == true)
        app.household.offer(oldAsk())
        #expect(await app.answerHouseholdAsk(joins: true, goOnAnyway: true) == .notSent)
        #expect(await app.startHousehold(name: "New", sharing: .basics, people: [], goOnAnyway: true) == .notNow)
        app.household.flows.isOpeningJoined = false
        #expect(app.meshFeatures.household.isInAHouseholdProvider?() == false)
    }

    // MARK: - The founder's own link

    @Test func theFirstStatementWaitsUntilTheFoundersShelfIsLinked() async throws {
        let cloud = HouseholdFakeCloud()
        let identity = TestHouseholdIdentity()
        let app = HouseholdAppRig.store(identity: identity, cloud: cloud, client: "mike")
        let me = HouseholdMemberID(firstPhone: identity.keys.signing), round = UUID()
        #expect(app.meshFeatures.household.untilOwnShelfIsLinked != nil)
        await cloud.setAccess(me.bytes, Data("mike-shelf".utf8))
        app.household.flows.plan = HouseholdFoundingPlan(name: "Maple Street", sharing: .basics, round: round,
                                                         carrier: HouseholdAppRig.carrier(cloud: cloud, member: me, client: "mike"))
        let session = try #require(await app.householdSessionForYes(round: round))
        // Fernlet is in front, as it is for whoever is asking somebody in person.
        await app.waitForHouseholdLink()
        #expect(await session.replica.roster.view.access(for: me) == Data("mike-shelf".utf8))
    }

    @Test func withNoWayToTheShelfTheWaitEnds() async throws {
        let cloud = HouseholdFakeCloud()
        let identity = TestHouseholdIdentity()
        let app = HouseholdAppRig.store(identity: identity, cloud: cloud, client: "mike")
        await app.waitForHouseholdLink()
        let me = HouseholdMemberID(firstPhone: identity.keys.signing)
        await cloud.setOffline("mike", true)
        let replica = try await identity.found(try HouseholdFoundingDraft(keys: identity.keys, access: nil, now: Date()))
        _ = try await app.beginHouseholdHere(replica, identity: identity,
                                             carrier: HouseholdAppRig.carrier(cloud: cloud, member: me, client: "mike"))
        let began = ContinuousClock.now
        await app.waitForHouseholdLink()
        #expect(ContinuousClock.now - began < .seconds(8), "offline, joining goes on without it")
    }
}
