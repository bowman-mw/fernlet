import CloudKitSync
import FernletDomainModel
import Foundation
import ProximityKit
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// What connecting step 2c adds on the store: the review fixes' app half (every session compares accounts,
/// leaving asks the carrier about the account), the readers held until the blocks zone is read, "Last caught up"
/// from this device's own hangout links, and the small values the hosts hand the screens.
@MainActor
@Suite(.serialized)
struct HouseholdConnectTests {
    /// A carrier that says this person's shelf is reached by `ownAccess`.
    struct OwnAccessTransport: HouseholdTransporting {
        let inner: HouseholdFakeTransport
        let ownAccess: Data

        func fetch(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
            var result = await inner.fetch(plan)
            result.ownAccess = ownAccess
            return result
        }

        func arrange(_ plan: HouseholdTransportPlan) async -> Bool { await inner.arrange(plan) }

        func save(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome {
            await inner.save(records, removing: names)
        }
    }

    /// A carrier that counts how often it is asked to arrange the readers, and reaches nothing else.
    actor ArrangeCounter: HouseholdTransporting {
        private(set) var arranged = 0

        func fetch(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
            HouseholdFetchResult(own: HouseholdShelfChanges(member: plan.ownMember, state: .unreachable), others: [])
        }

        func arrange(_ plan: HouseholdTransportPlan) async -> Bool {
            arranged += 1
            return true
        }

        func save(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome {
            HouseholdSaveOutcome()
        }
    }

    /// A way in on the account `owner`, to a shelf zone ending in `digit`.
    private func wayIn(_ owner: String, zone digit: Character) throws -> Data {
        try #require(HouseholdCloudWayIn(owner: owner, zone: "hh-" + String(repeating: digit, count: 32), link: "")).bytes
    }

    // MARK: - The review fixes, on the app's side

    /// Kim joined with no iCloud and later signed in to Sam's account: the session the app makes for her compares
    /// the way in with Sam's (`HouseholdCloudWayIn.isSameAccount`), announces nothing, and stops (review fix 7, and
    /// the second review's finding 3).
    @Test func theRuntimesSessionComparesAccounts() async throws {
        let cloud = HouseholdFakeCloud()
        let now = Date()
        let sam = TestHouseholdIdentity()
        let draft = try HouseholdFoundingDraft(keys: sam.keys, access: try wayIn("_acc-sam", zone: "a"), now: now)
        let samSession = HouseholdSession(replica: try await sam.found(draft), identity: sam,
                                          transport: HouseholdFakeTransport(cloud: cloud, member: draft.member.bytes, client: "sam"))
        let kim = TestHouseholdIdentity()
        let member = HouseholdMemberID(firstPhone: kim.keys.signing)
        var replica = try HouseholdReplica(joining: await samSession.replica.handover(), me: member, device: kim.keys, now: now)
        let keys = kim.keys
        let request = try await samSession.edit { try $0.makeAddRequest(member: member, keys: keys, access: nil, now: now) }
        let statement = try await samSession.completeAdd(request, consent: try await kim.consent(to: request))
        replica.take(handedOver: [statement.bytes], now: now)

        let onSams = OwnAccessTransport(inner: HouseholdFakeTransport(cloud: cloud, member: member.bytes, client: "kim"),
                                        ownAccess: try wayIn("_acc-sam", zone: "b"))
        let gate = HouseholdRunGate()
        let runtime = HouseholdRuntime(replica: replica, identity: kim, transport: onSams, carrier: .quiet, store: nil,
                                       place: nil, account: nil, gate: gate)
        gate.open()
        _ = await runtime.session.refresh(now: now)
        #expect(await runtime.session.replica.roster.view.access(for: member) == nil, "nothing announced on Sam's account")
        let stopped = await runtime.session.sharesAnotherMembersAccount
        #expect(stopped)
    }

    /// Rae's iPad is in, and the carrier says another Apple Account is signed in on her phone: Leave would end the
    /// iPad too, so it is refused and nothing is signed (review fix 6).
    @Test func leavingAsksTheCarrierAboutTheAccount() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["rae", "sam"])
        await house.refresh(["rae", "sam"], rounds: 2)
        _ = try await house.addByCodes("ipad", host: "rae")
        #expect(await house.settle(["rae", "sam", "ipad"], limit: 12) != nil)
        let rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        let fresh = HouseholdAppRig.carrier(cloud: house.cloud, member: rae.member, client: "rae-app")
        let anotherAccount = HouseholdCarrierHandle(health: {
            var health = HouseholdCloudHealth()
            health.waiting = .anotherAccount
            return health
        }, wipe: { true })
        let carrier = HouseholdFreshCarrier(gate: fresh.gate, transport: fresh.transport, handle: anotherAccount)
        let runtime = try await app.beginHouseholdHere(await rae.replica, identity: rae.identity, carrier: carrier)
        #expect(await app.household.actions.leave() == false, "the carrier says another account, and the iPad is in")
        #expect(await !runtime.session.replica.personIsOut)
    }

    // MARK: - Readers wait for the blocks zone

    @Test func readersWaitUntilTheBlocksZoneIsRead() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["mike", "rae"])
        let plan = await house.phone("mike").replica.transportPlan(now: await house.now)
        let counter = ArrangeCounter()
        let hold = HouseholdReadersHold(counter)
        #expect(await hold.arrange(plan), "no blocks zone: nothing to wait for")
        let blocks = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud(), zone: .blocks)
        hold.holdUntilRead(blocks.session)
        #expect(await !hold.arrange(plan), "not read yet: held, and the carrier is not asked")
        #expect(await counter.arranged == 1)
        _ = await blocks.session.refresh(now: Date())
        #expect(await blocks.session.hasRead)
        #expect(await hold.arrange(plan))
        #expect(await counter.arranged == 2)
    }

    // MARK: - Last caught up

    @Test func aHangoutLinkWithSomeoneWhoLivesHereIsTheirLastCaughtUp() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["mike", "rae"])
        await house.refresh(["mike", "rae"], rounds: 2)
        let mike = await house.phone("mike"), rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: mike.identity, cloud: house.cloud, client: "mike-app", member: mike.member)
        let runtime = try await HouseholdAppRig.open("mike", of: house, in: app)
        await runtime.refresher.pulledDown()
        await HouseholdAppRig.wait { app.household.model.people.count == 2 && !app.household.deviceOwners.isEmpty }
        let when = Date(timeIntervalSince1970: 1_900_000_000)
        app.noteHouseholdMeeting(fingerprint: IdentityService.fingerprint(of: mike.identity.keys.signing), at: when)
        #expect(app.household.caughtUp.byMember.isEmpty, "meeting oneself is nothing")
        app.noteHouseholdMeeting(fingerprint: IdentityService.fingerprint(of: rae.identity.keys.signing), at: when)
        await HouseholdAppRig.wait { app.household.model.people.first { $0.member == rae.member }?.lastCaughtUp == when }
        #expect(app.household.model.people.first { $0.member == rae.member }?.lastCaughtUp == when)
        app.household.forget()
        #expect(app.household.caughtUp.byMember.isEmpty, "gone from memory with the household's screens")
        app.duressSessionActive = true
        app.noteHouseholdMeeting(fingerprint: IdentityService.fingerprint(of: rae.identity.keys.signing), at: when + 60)
        #expect(app.household.caughtUp.byMember.isEmpty, "nothing is noted in a decoy")
    }

    @Test func theDatesAreKeptInTheHouseholdsFolderAndGoWithIt() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-caught-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let place = HouseholdPlace(folder: folder)
        var caughtUp = HouseholdCaughtUp()
        let rae = HouseholdMemberID(unchecked: Data(repeating: 2, count: HouseholdMemberID.byteCount))
        let when = Date(timeIntervalSince1970: 1_900_000_000)
        let noted = caughtUp.note(rae, at: when)
        let notedEarlier = caughtUp.note(rae, at: when - 60)
        #expect(noted)
        #expect(!notedEarlier, "an earlier meeting changes nothing")
        #expect(place.saveCaughtUp(caughtUp))
        #expect(place.loadCaughtUp().byMember == [rae: when])
        #expect(place.removeCaughtUp())
        #expect(place.loadCaughtUp().byMember.isEmpty)
    }

    // MARK: - Test scenes

    /// `FERNLET_UI_TEST_HOUSEHOLD` names a page fixture, `join`, or a code screen: the three never share a name, so
    /// the app knows which one is asked for.
    @Test func theHouseholdScenesShareOneLaunchKeyWithoutClashing() {
        let fixtures = Set(HouseholdTestScenes.names), codes = Set(HouseholdCodeTestScenes.names)
        #expect(fixtures.isDisjoint(with: codes))
        #expect(!fixtures.contains(HouseholdTestScenes.joiningScene) && !codes.contains(HouseholdTestScenes.joiningScene))
        #expect(HouseholdJoinTestScenes.names.allSatisfy { HouseholdJoinTestScenes.presentation(of: $0) != nil })
        #expect(HouseholdPageTestScenes.names.allSatisfy { HouseholdPageTestScenes.scene(named: $0) != nil })
    }

    // MARK: - What the hosts hand the screens

    @Test func onlyAWayInIsOfferedWithoutAHouseholdAndNothingInADecoy() async throws {
        let app = makeTestStore()
        app.householdAccountSwitch = HouseholdCloudSwitch()
        #expect(app.householdMenuRowKind == (app.householdCanMeetPeople ? .start : nil), "switched on in step 2e: Start a household")
        #expect(app.householdCodeCeremony(.addThisDevice) != nil, "a device not in one yet may be added by another of its person's")
        #expect(app.householdSafetyContext == nil && app.householdDeleteStays == nil, "no household here")
        let house = SimHouse()
        try await house.foundHousehold(["mike", "rae"])
        let mike = await house.phone("mike")
        let open = HouseholdAppRig.store(identity: mike.identity, cloud: house.cloud, client: "mike-app", member: mike.member)
        _ = try await HouseholdAppRig.open("mike", of: house, in: open)
        await HouseholdAppRig.wait { open.household.model.standing == .active }
        #expect(open.householdDeleteStays != nil && open.householdSafetyContext != nil)
        open.duressSessionActive = true
        open.applyHouseholdGate()
        #expect(open.householdMenuRowKind == nil && open.householdSafetyContext == nil && open.householdDeleteStays == nil)
    }
}
