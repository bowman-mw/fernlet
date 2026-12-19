// FernletStore+Household.swift
// Fernlet
//
// The household's lifecycle on this device (household step 2c, with 2b's API: the shared note
// household-cloudkit-2b.md, "For 2c"). Households are switched on since 2026-12-17 (`HouseholdBuild.isSwitchedOn`).
// Nothing runs unless a household is already on this device, and nothing here makes one: it begins in
// `FernletStore+HouseholdJoining.swift` and `FernletStore+HouseholdCodes.swift`.
//
// - ONE GATE. `HouseholdRunGate` is closed by Delete Everything while it runs, the duress decoy, and the age
//   pause (`ProximityRunPolicy.belowMinimumAge`, as the radios), through `HouseholdRefresher.stop(_:)`, which
//   closes the gate first and cancels second; `resume()` opens it again. The account's switch
//   (`HouseholdCloud.accountSwitch`) is off for the same three and while the carrier finds another Apple
//   Account signed in.
// - THE FRONT. Coming to the front opens the store (once) and tells the refresher; leaving it sends what may
//   still go. Screens report opening, closing, edits and pulling down (``householdScreenOpened()`` …).
// - THE SCREENS read `household.model`, rebuilt after every refresh and edit, never waiting on the session.
// - DELETE EVERYTHING stops the refresher for good, turns the account's switch off and empties the open store
//   before `HouseholdWipe.run` removes the household's places (``closeHouseholdForWipe()``).

import CloudKitSync
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation

extension FernletStore {
    // MARK: - The gate

    /// What stops the household now.
    /// A decoy counts from whichever says it first, the store's own flag or the edge the radios are stopped on, so the
    /// gate is closed before any radio of the household's stops.
    var householdGateInputs: HouseholdGateInputs {
        HouseholdGateInputs(deletingEverything: deleteAllInProgress,
                            decoy: duressSessionActive || proximityEdgeFacts?.duressSessionActive == true,
                            agePause: HouseholdAgePause(ageAssurance.record) ?? (householdIsPausedByBuild ? .switchedOff : nil))
    }

    /// Whether this build has households switched off, so one already here stands still.
    private var householdIsPausedByBuild: Bool {
        #if DEBUG
        if household.isPausedForTesting { return true }
        #endif
        return HouseholdBuild.isPaused
    }

    /// Whether Settings and its search list the household's page: where this build does, and wherever a household is on
    /// this device, so one can always be left. Never in a decoy.
    var listsHouseholdInSettings: Bool {
        !duressSessionActive && (HouseholdBuild.isInSettings || household.model.standing != .noHousehold)
    }

    /// Follows the gate's inputs: stops or resumes the household, sets the account's switch, and in a decoy
    /// forgets what the screens held. Does nothing when the inputs are what they were, unless `force`.
    func applyHouseholdGate(force: Bool = false) {
        let inputs = householdGateInputs
        guard force || household.appliedGate != inputs else { return }
        if inputs.decoy {
            household.forget()
            decoyFindsHouseholdCook()
        }
        household.appliedGate = inputs
        publishHouseholdFoods()
        refreshHouseholdRecipeBoard()
        householdGymWasRead()
        householdAccountSwitch.set(inputs.accountSwitchIsOn(anotherAccount: household.carrierSaysAnotherAccount))
        // The gate says whether there is a table, and a house.
        defer {
            refreshHouseholdTableBoard()
            refreshHouseholdHouseBoard()
            householdWalksFollowGate()
        }
        guard let runtime = householdRuntime else { return }
        if let reason = inputs.stopReason {
            runtime.refresher.stop(reason)
        } else {
            runtime.refresher.resume()
        }
        // What may be changed on the grocery list follows the gate.
        householdGroceries?.householdChanged()
        householdCatchUpFollowsGate()
        // What may be changed in the home gym follows the gate.
        runtime.gym?.householdChanged()
        if !inputs.decoy, !inputs.deletingEverything { refreshHouseholdSnapshot() }
    }

    // MARK: - The front

    /// Fernlet came to the front (and at launch, with it in front): opens a household store that exists here,
    /// once, and tells the refresher. In a decoy, nothing.
    func householdCameToFront() {
        #if DEBUG
        if stageHouseholdTestScene() { return }
        #endif
        householdTableKeeping.isInFront = true
        householdTableKeeping.lookedAt = []
        guard !duressSessionActive else { return }
        if householdRuntime == nil { openHouseholdIfPresent() }
        applyHouseholdGate()
        defer {
            householdGymCameToFront()
            readHouseholdHouse()
            readHouseholdPets()
            readHouseholdWalks()
            // A drink and a walk are of a day: past midnight the plants and pets are read again.
            householdRuntime?.pets?.householdChanged()
            letGoOfOverdueCookWithoutAHousehold()
        }
        guard let runtime = householdRuntime else {
            let kind = HouseholdDeviceKind.current
            if household.model.standing != .needsKeys {
                household.showNone(device: kind, canMeetPeople: householdCanMeetPeople)
            }
            // The copies a leaver kept have their group in the book with no household here.
            refreshHouseholdRecipeBoard()
            return
        }
        // A store that could not be read when the household opened may be read now.
        openHouseholdCatchUp(for: runtime)
        householdCatchUp?.tend()
        refreshHouseholdTableBoard()
        // Read, put, send: what was done here goes up only after a refresh of this opening.
        runtime.desksCameToFront()
        runtime.setSync(isOn: StoragePreferencesStore.currentPreferences().iCloudSyncEnabled)
        runtime.refresher.cameToFront()
    }

    /// After a refresh: the recipes' acts go up and the book is looked at, once this person's own shelf was read
    /// (never offline), then the products' and foods'; and a person who is out on every device gets their copies.
    private func householdRecipesAfterRefresh(_ report: HouseholdRefreshReport) {
        guard let desk = householdRecipes, report.ran else { return }
        householdRuntime?.desksRefreshed(ownShelfWasRead: report.ownShelfWasRead)
        guard report.personIsOut else { return }
        Task { [weak self] in
            await desk.settled()
            await self?.makeHouseholdCopiesIfOut()
        }
    }

    /// Fernlet left the front: what may still go is sent, then the household stops until it is back.
    func householdLeftFront() {
        householdTableKeeping.isInFront = false
        // Asked afresh when Fernlet is back: who is here, and what the other devices know, may be something else by then.
        refreshHouseholdTableBoard()
        householdCatchUp?.leftFront()
        householdRuntime?.leftFront()
    }

    /// Opens the household store in its ordinary place, if one exists (or, where households are switched on,
    /// the keychain still holds the household's item: Fernlet deleted and put back) and this device's identity
    /// can be made. A store that holds nothing begins again from the kept secrets; with none it can use, the
    /// screens show "This device needs the household's keys" (`o_keys`). Returns whether a household is open now.
    @discardableResult
    func openHouseholdIfPresent() -> Bool {
        guard householdRuntime == nil else { return true }
        guard !duressSessionActive, !deleteAllInProgress, let place = HouseholdPlace.standard,
              place.storeExists || household.keychainMayHoldKeys(probe: HouseholdBuild.isSwitchedOn),
              let identity = householdIdentityFactory?() else { return false }
        do {
            switch try HouseholdRuntime.opening(identity: identity, place: place) {
            case .opened(let runtime):
                installHouseholdRuntime(runtime)
                return true
            case .needsKeys:
                let kind = HouseholdDeviceKind.current
                household.showNeedsKeys(device: kind, canMeetPeople: householdCanMeetPeople)
                return false
            case .nothing:
                return false
            }
        } catch {
            householdCouldNotOpen(error)
            return false
        }
    }

    /// A household is here and could not be opened: never "No household yet", from which another could be written over it.
    /// Where only the keychain could not be read just now, the next opening tries again and the screens stay as they are;
    /// else they show the keys page (`o_keys`): another device's code, or Leave, which empties this device. A store that
    /// opens after all takes its place.
    func householdCouldNotOpen(_ error: any Error) {
        FernletAuditLog.log("household.open.failed", context: ["errorType": "\(type(of: error))"])
        household.couldNotOpen = true
        if error as? HouseholdLocalStoreError == .secretsUnavailable || error as? HouseholdOpeningError == .noCarrier { return }
        household.showNeedsKeys(device: HouseholdDeviceKind.current, canMeetPeople: householdCanMeetPeople)
    }

    /// Makes `runtime` this device's household: its refreshes rebuild the screens' model, and the gate
    /// follows what stops the household now.
    func installHouseholdRuntime(_ runtime: HouseholdRuntime) {
        householdRuntime = runtime
        household.couldNotOpen = false
        openHouseholdGym(at: runtime.place)
        openHouseholdHouse(at: runtime.place)
        openHouseholdPets(at: runtime.place)
        openHouseholdWalks(at: runtime.place)
        runtime.openRecipes(of: self, syncIsOn: StoragePreferencesStore.currentPreferences().iCloudSyncEnabled)
        runtime.recipes?.onChanged = { [weak self] in
            self?.refreshHouseholdSnapshot()
            self?.publishHouseholdFoods()
            self?.refreshHouseholdRecipeBoard()
        }
        runtime.foods?.onChanged = { [weak self] in
            self?.publishHouseholdFoods()
            self?.refreshHouseholdFoodBoard()
        }
        runtime.groceries?.onChanged = { [weak self] in
            self?.refreshHouseholdGroceryBoard()
            // The house's Groceries tile counts them.
            self?.refreshHouseholdHouseBoard()
        }
        runtime.groceries?.alsoCalled = { [HouseholdGroceryWording.basic($0)] }
        runtime.gym?.onChanged = { [weak self] in
            self?.householdGymWasRead()
            // What waits to be sent is told by the model.
            self?.refreshHouseholdSnapshot()
        }
        runtime.house?.onChanged = { [weak self] in
            self?.refreshHouseholdHouseBoard()
            // What waits to be sent is told by the model.
            self?.refreshHouseholdSnapshot()
        }
        // The plants and pets are on the house's board, and have their own boards made with it (step 4b).
        runtime.pets?.onChanged = { [weak self] in
            self?.refreshHouseholdHouseBoard()
            self?.refreshHouseholdSnapshot()
        }
        runtime.refresher.onRefreshed = { [weak self] report in
            self?.refreshHouseholdSnapshot()
            self?.refreshHouseholdBlocks()
            self?.householdRecipesAfterRefresh(report)
            self?.refreshHouseholdRecipeBoard(afterARefresh: report.ran)
            self?.householdCatchUp?.tend()
        }
        applyHouseholdGate(force: true)
    }

    // MARK: - Screens

    /// A household screen opened: one refresh.
    func householdScreenOpened() {
        householdRuntime?.refresher.screenOpened()
    }

    /// A household screen closed: waiting edits go up at once.
    func householdScreenClosed() {
        householdRuntime?.refresher.screenClosed()
    }

    /// The person changed something in the household on this device, and it is written down.
    func householdDidEdit() {
        householdRuntime?.refresher.didEdit()
        if householdRecipes != nil { householdRuntime?.desksHouseholdChanged() }
        householdCatchUp?.tend()
        refreshHouseholdSnapshot()
    }

    /// The network came back. NOT FED YET: the app has no network monitor (a later step adds one).
    func householdNetworkCameBack() {
        householdRuntime?.refresher.networkCameBack()
    }

    /// The person pulled down on a household screen. Returns when the refresh that answers it is over.
    func householdPulledDown() async {
        await householdRuntime?.refresher.pulledDown()
    }

    /// Rebuilds the screens' model from the open household. Not in a decoy, not over a test scene.
    func refreshHouseholdSnapshot() {
        guard let runtime = householdRuntime, !duressSessionActive else { return }
        household.rebuild(from: runtime, local: householdLocalFacts()) { [weak self] health in
            guard let self else { return }
            let anotherAccount = health.waiting == .anotherAccount
            // The names, the wait and the household's own name come from the model.
            self.refreshHouseholdRecipeBoard()
            self.refreshHouseholdGroceryBoard()
            self.refreshHouseholdGymBoard()
            self.refreshHouseholdTableBoard()
            self.refreshHouseholdHouseBoard()
            // Who lives there, and who is blocked, decide the walks' switch and names (step 4c).
            self.publishHouseholdWalks()
            self.householdAccountSwitch.set(self.householdGateInputs.accountSwitchIsOn(anotherAccount: anotherAccount))
            self.householdCatchUp?.heard(anotherAccount: anotherAccount)
            self.shareHouseholdLook()
        }
    }

    /// What this device knows that the replica does not, read now.
    func householdLocalFacts() -> HouseholdLocalFacts {
        let kind = HouseholdDeviceKind.current
        return HouseholdLocalFacts(deviceKind: kind, canMeetPeople: householdCanMeetPeople,
                                   agePause: householdGateInputs.agePause,
                                   iCloudSyncIsOn: StoragePreferencesStore.currentPreferences().iCloudSyncEnabled,
                                   myLook: settings.companionAppearance.forFriends, looks: householdFriendLooks,
                                   catchUpIsOn: householdCatchUp?.switchIsOn)
    }

    // MARK: - Delete Everything

    /// Delete Everything's first household step, before `HouseholdWipe.run` (2b's note: that removes the
    /// household's places and assumes no store is open). The screens forget, the refresher stops for good (the
    /// gate closes first), the account's switch goes off, and the open store, the carrier's memory and the
    /// line marks are emptied; the household is no longer open here. The silent wipe comes through the same
    /// `deleteAllData`. Returns whether everything of the open household is gone; `true` with none open.
    func closeHouseholdForWipe() async -> Bool {
        household.forget()
        household.couldNotOpen = false
        forgetHouseholdGymForWipe()
        forgetHouseholdHouseForWipe()
        forgetHouseholdPetsForWipe()
        forgetHouseholdWalksForWipe()
        householdAccountSwitch.set(false)
        guard let runtime = householdRuntime else { return true }
        householdRuntime = nil
        publishHouseholdFoods()
        await closeHouseholdCatchUp(of: runtime)
        return await runtime.stopForWipe(accountSwitch: householdAccountSwitch)
    }

    // MARK: - Test scenes

    #if DEBUG
    /// Stages the DEBUG test scene `FERNLET_UI_TEST_HOUSEHOLD` asks for (``HouseholdTestScenes``), once. Never
    /// in a decoy. Returns whether a scene is on the screens.
    func stageHouseholdTestScene() -> Bool {
        guard !duressSessionActive, let name = HouseholdTestScenes.requested else { return false }
        if household.isStaged { return true }
        guard let fixture = HouseholdTestScenes.fixture(named: name) else { return false }
        // The table's scene has the fridge too (step 4d), so Food shows both rows.
        household.stage(fixture, table: name == "table" ? HouseholdTableFixtures.asking() : HouseholdTableBoard(),
                        fridge: name == "table" ? HouseholdFridgeFixtures.board(HouseholdFridgeFixtures.four) : HouseholdFridgeBoard())
        if name == "table" { household.tableActions = HouseholdTableSceneKitchen(household, board: household.table).actions() }
        return true
    }
    #endif
}
