import CloudKitSync
import FernletDomainModel
import FernletLock
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The household screens' actions on a real store (household step 2c, integration): the page's edits, leaving,
/// forgetting here, the guards (decoy, nothing open), and adding one's own device by the four codes, end to
/// end between two stores over one fake cloud.
@MainActor
@Suite(.serialized)
struct HouseholdActionsTests {
    /// Maple Street on the core's simulated house (Mike, Rae, Sam, each named), and Rae's phone as `app`.
    private func raesPhone() async throws -> (house: SimHouse, app: FernletStore, runtime: HouseholdRuntime) {
        let house = SimHouse()
        try await house.foundHousehold(["mike", "rae", "sam"])
        for (label, name) in [("mike", "Mike"), ("rae", "Rae"), ("sam", "Sam")] {
            try await house.put(label, .member, .random(), name)
        }
        try await house.putJoint("mike", .householdName, .random(), "Maple Street")
        await house.refreshAll(rounds: 3)
        let rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app)
        await runtime.refresher.pulledDown()
        await HouseholdAppRig.wait {
            app.household.model.standing == .active && app.household.model.people.count == 3
                && app.household.model.title == .named("Maple Street")
        }
        return (house, app, runtime)
    }

    /// The run of the codes `store` makes for `run`, with a camera that reads and an owner check that passes.
    private func codes(_ store: FernletStore, _ run: HouseholdCodeRun) -> HouseholdCodeCeremony? {
        store.householdCodeCeremony(run, camera: { .ready }, verifyOwner: { .verified })
    }

    /// The camera of `reader` sees every piece `shower` shows, twice round, as a moving code is read.
    private func show(_ shower: HouseholdCodeCeremony, to reader: HouseholdCodeCeremony) async {
        let payloads = shower.shown?.payloads ?? []
        // R2: bounded by the pieces one code splits into, twice.
        for payload in payloads + payloads {
            await reader.scanned(payload)
        }
    }

    @Test func theStoreHandsTheScreensItsActions() async {
        let app = makeTestStore()
        app.householdAccountSwitch = HouseholdCloudSwitch()
        #expect(await app.household.actions.leave() == false, "nothing is open")
        #expect(await app.household.actions.setName("Cedar House") == false)
        #expect(app.household.actions.peopleHereNow().isEmpty, "no way in before step 2e")
        #expect(await HouseholdActions.inert.start("Maple Street", .mostMeals, ["x"], false) == .notNow)
    }

    @Test func thePageEditsGoThroughTheHouseholdOpenHere() async throws {
        let (house, app, runtime) = try await raesPhone()
        let actions = app.household.actions
        #expect(await actions.setName("Cedar House"))
        #expect(await actions.setSharing(.basics))
        #expect(await actions.setPart(.recipes, false))
        let replica = await runtime.session.replica
        #expect(HouseholdRowReading.householdName(in: replica) == "Cedar House")
        #expect(HouseholdRowReading.sharing(in: replica)?.setting == .basics)
        #expect(replica.disabledParts == [.recipes])
        #expect(await actions.setName("   ") == false, "an empty name is no name")
        let sam = await house.phone("sam").member
        #expect(await actions.takeOut(sam))
        let members = await runtime.session.replica.roster.view.currentMembers
        #expect(!members.contains(sam))
        #expect(await actions.removeThisDevice() == false, "no other device of Rae's has opened the household")
    }

    @Test func aDecoyRefusesEveryEdit() async throws {
        let (_, app, runtime) = try await raesPhone()
        app.duressSessionActive = true
        #expect(await app.household.actions.setName("Cedar House") == false)
        #expect(await app.household.actions.leave() == false)
        app.duressSessionActive = false
        #expect(HouseholdRowReading.householdName(in: await runtime.session.replica) == "Maple Street")
    }

    @Test func leavingGoesAlsoWhilePausedByAge() async throws {
        let (_, app, runtime) = try await raesPhone()
        app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        app.applyHouseholdGate()
        #expect(!runtime.gate.isOpen)
        #expect(await app.household.actions.setName("Cedar House") == false, "paused: nothing else changes")
        #expect(await app.household.actions.leave(), "Leave stays available while paused")
        #expect(await runtime.session.replica.personIsOut)
    }

    @Test func forgetHereEmptiesTheHouseholdFromThisDeviceOnly() async throws {
        let (house, app, runtime) = try await raesPhone()
        #expect(await app.household.actions.forgetHere())
        #expect(app.householdRuntime == nil && app.household.model.standing == .noHousehold)
        #expect(!runtime.gate.isOpen)
        #expect(app.householdAccountSwitch.isOn, "the account's switch is back for whatever comes next")
        let rae = await house.phone("rae").member
        #expect(await house.phone("mike").replica.roster.view.currentMembers.contains(rae), "nothing was signed")
    }

    @Test func oneOwnDeviceIsAddedByTheFourCodes() async throws {
        let (house, app, runtime) = try await raesPhone()
        let rae = await house.phone("rae").member
        let ipad = TestHouseholdIdentity()
        let tablet = HouseholdAppRig.store(identity: ipad, cloud: house.cloud, client: "rae-ipad-app", member: rae)
        let phone = try #require(codes(app, .addAnotherDevice))
        let pad = try #require(codes(tablet, .addThisDevice))
        await pad.start()
        await phone.start()
        #expect(phone.screen == .readsOffer, "read whole, roster up there, a shelf: ready")
        await show(pad, to: phone)
        #expect(phone.screen == .asksAdd)
        await phone.answer(true)
        await show(phone, to: pad)
        #expect(pad.question == HouseholdCodeQuestion(household: "Maple Street", person: "Rae"))
        await pad.answer(true)
        await show(pad, to: phone)
        #expect(phone.screen == .showsKeys)
        await show(phone, to: pad)
        #expect(pad.screen == .joined)
        let opened = try #require(tablet.householdRuntime)
        let replica = await opened.session.replica
        #expect(replica.me == rae && replica.device == ipad.keys)
        #expect(await runtime.session.replica.roster.openMemberships(of: rae).count == 2)
        #expect(app.household.flows.codes === phone && tablet.household.flows.codes === pad)
    }

    @Test func codesRunOneAtATimeAndNeverInADecoy() async throws {
        let (_, app, _) = try await raesPhone()
        let first = try #require(codes(app, .addAnotherDevice))
        let second = try #require(codes(app, .addAnotherDevice))
        #expect(first.screen == .closed, "a new run ends the one before")
        app.duressSessionActive = true
        #expect(app.householdCodeCeremony(.addThisDevice) == nil)
        second.tick()
        #expect(second.screen == .closed, "a decoy ends the run under way")
    }
}
