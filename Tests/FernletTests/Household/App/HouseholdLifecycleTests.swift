import CloudKitSync
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// The household's lifecycle on the store (household step 2c): the one gate's three inputs, the account's
/// switch, the screens' model, and Delete Everything's order with a household open (2b's note: stop the
/// refresher, empty the open store and turn the account's switch off, all before `HouseholdWipe.run`).
///
/// Serialized: each test stands up a real `FernletStore`, and the wipe test runs `deleteAllData`.
@MainActor
@Suite(.serialized)
struct HouseholdLifecycleTests {
    /// A founded household open in memory: its runtime, its store and its gate.
    private struct Open {
        let runtime: HouseholdRuntime
        let store: HouseholdLocalStore
        let gate: HouseholdRunGate
    }

    /// Founds a household on a test identity, writes it to an in-memory store, and puts the parts together
    /// over the core's fake cloud. Nothing in it touches iCloud, the keychain or the disk.
    private func openHousehold() async throws -> Open {
        let identity = TestHouseholdIdentity()
        let draft = try HouseholdFoundingDraft(keys: identity.keys, access: Data("mike".utf8), now: Date())
        var replica = try await identity.found(draft)
        let store = try HouseholdLocalStore(inMemory: true)
        try store.apply(replica.drainChanges())
        #expect(try store.load() != nil, "precondition: the store holds the household")
        let gate = HouseholdRunGate()
        let transport = HouseholdFakeTransport(cloud: HouseholdFakeCloud(), member: draft.member.bytes, client: "mike")
        let runtime = HouseholdRuntime(replica: replica, identity: identity, transport: transport, carrier: .quiet,
                                       store: store, place: nil, account: nil, gate: gate)
        return Open(runtime: runtime, store: store, gate: gate)
    }

    /// A test store with its own account switch, so no test moves the process's.
    private func makeStore() -> FernletStore {
        let store = makeTestStore()
        store.householdAccountSwitch = HouseholdCloudSwitch()
        return store
    }

    /// Waits for the screens' model to say `standing`, a bounded number of times.
    private func waitForStanding(_ standing: HouseholdStanding, in store: FernletStore) async {
        // R2: bounded at 200 polls of 10 ms.
        for _ in 0 ..< 200 where store.household.model.standing != standing {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: - The gate's inputs

    @Test func theStopIsTheMostFinalOfTheThreeInputs() {
        #expect(HouseholdGateInputs().stopReason == nil)
        #expect(HouseholdGateInputs().mayRun)
        #expect(HouseholdGateInputs(agePause: .belowMinimumAge).stopReason == .agePause)
        #expect(HouseholdGateInputs(decoy: true, agePause: .belowMinimumAge).stopReason == .decoy)
        #expect(HouseholdGateInputs(deletingEverything: true, decoy: true, agePause: .communicationLimits).stopReason == .wipe)
        #expect(HouseholdGateInputs().accountSwitchIsOn(anotherAccount: false))
        #expect(!HouseholdGateInputs().accountSwitchIsOn(anotherAccount: true))
        #expect(!HouseholdGateInputs(decoy: true).accountSwitchIsOn(anotherAccount: false))
    }

    @Test func theAgePauseIsTheRadiosRule() {
        #expect(HouseholdAgePause(AgeAssuranceRecord()) == nil, "undetermined keeps the household, as it keeps the radios")
        #expect(HouseholdAgePause(AgeAssuranceRecord(hasCommunicationLimits: true)) == .communicationLimits)
        let below = AgeAssuranceRecord(lowerBound: 9, upperBound: 13, provenance: .guardianDeclared)
        #expect(ProximityRunPolicy.belowMinimumAge(below))
        #expect(HouseholdAgePause(below) == .belowMinimumAge)
    }

    // MARK: - On the store

    @Test func installingOpensTheGateAndRebuildsTheModel() async throws {
        let app = makeStore()
        let open = try await openHousehold()
        #expect(!open.gate.isOpen, "the gate starts closed")
        app.installHouseholdRuntime(open.runtime)
        #expect(open.gate.isOpen)
        #expect(app.householdAccountSwitch.isOn)
        await waitForStanding(.active, in: app)
        #expect(app.household.model.standing == .active)
        #expect(app.household.model.people.count == 1 && app.household.model.isAlone)
    }

    @Test func aDecoyClosesTheGateForgetsTheModelAndItsEndOpensThemAgain() async throws {
        let app = makeStore()
        let open = try await openHousehold()
        app.installHouseholdRuntime(open.runtime)
        await waitForStanding(.active, in: app)
        app.duressSessionActive = true
        #expect(!open.gate.isOpen)
        #expect(!app.householdAccountSwitch.isOn)
        #expect(app.household.model.standing == .noHousehold, "a decoy shows no household at all")
        app.householdCameToFront()
        #expect(!open.gate.isOpen && app.household.model.standing == .noHousehold, "nothing runs or shows in a decoy")
        app.duressSessionActive = false
        #expect(open.gate.isOpen)
        #expect(app.householdAccountSwitch.isOn)
        await waitForStanding(.active, in: app)
        #expect(app.household.model.standing == .active)
    }

    @Test func theAgePauseClosesTheGateAndThePageSaysWhy() async throws {
        let app = makeStore()
        let open = try await openHousehold()
        app.installHouseholdRuntime(open.runtime)
        app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        app.applyHouseholdGate()
        #expect(!open.gate.isOpen)
        #expect(!app.householdAccountSwitch.isOn)
        await waitForStanding(.pausedByAge(.communicationLimits), in: app)
        #expect(app.household.model.standing == .pausedByAge(.communicationLimits), "paused, and nothing deleted")
    }

    @Test func anUnchangedEdgeDoesNothing() async throws {
        let app = makeStore()
        let open = try await openHousehold()
        app.installHouseholdRuntime(open.runtime)
        open.gate.close()
        app.applyHouseholdGate()
        #expect(!open.gate.isOpen, "the same inputs again move nothing")
        app.applyHouseholdGate(force: true)
        #expect(open.gate.isOpen)
    }

    // MARK: - Delete Everything

    @Test func deleteEverythingStopsTheOpenHouseholdBeforeHouseholdWipeRuns() async throws {
        let app = makeStore()
        let open = try await openHousehold()
        app.installHouseholdRuntime(open.runtime)
        await waitForStanding(.active, in: app)
        #expect(open.gate.isOpen && app.householdAccountSwitch.isOn)
        var seen: (gateOpen: Bool, switchOn: Bool, storeHolds: Bool, stillOpen: Bool, standing: HouseholdStanding)?
        app.householdWipeHook = { [weak app] in
            seen = (open.gate.isOpen, app?.householdAccountSwitch.isOn ?? true, (try? open.store.load()) != nil,
                    app?.householdRuntime != nil, app?.household.model.standing ?? .active)
            return true
        }
        let outcome = await app.deleteAllData(includingHealthKitSamples: false)
        #expect(seen != nil, "the household leg ran")
        #expect(seen?.gateOpen == false, "the refresher stopped (its gate closed) before HouseholdWipe.run")
        #expect(seen?.switchOn == false, "the account's switch was off before HouseholdWipe.run")
        #expect(seen?.storeHolds == false, "the open store was emptied before HouseholdWipe.run")
        #expect(seen?.stillOpen == false && seen?.standing == HouseholdStanding.noHousehold)
        #expect(!outcome.incompleteStores.contains("leftover traces in your local records"))
        // A wipe is final for that refresher; the switch is back for whatever comes next.
        open.runtime.refresher.resume()
        #expect(!open.gate.isOpen, "a wiped household never runs again")
        #expect(app.householdAccountSwitch.isOn)
        #expect(app.householdRuntime == nil)
    }

    @Test func deleteEverythingWithNoHouseholdOpenStillRunsTheWipe() async {
        let app = makeStore()
        var ran = false
        app.householdWipeHook = {
            ran = true
            return true
        }
        #expect(await app.closeHouseholdForWipe())
        _ = await app.deleteAllData(includingHealthKitSamples: false)
        #expect(ran)
    }
}
