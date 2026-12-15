// FernletStore+HouseholdActions.swift
// Fernlet
//
// The household screens' actions (household step 2c), made here once and handed to `household.actions`
// (`HouseholdActions`), so a screen calls a closure and never names the store, the session or the carrier.
//
// Every edit goes through the household open here while nothing stops it: the session writes it down, the
// refresher sends it (`didEdit`), and the screens' model is rebuilt. Leaving is the one thing that also goes
// while paused (age, another Apple Account with no other device of the person's in): the core keeps it on
// this device until the household runs again. In a decoy every action does nothing.
//
// The device codes are `FernletStore+HouseholdCodes.swift`'s; blocking and reporting are
// `FernletStore+HouseholdSafety.swift`'s.

import CloudKitSync
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletSocial
import Foundation

extension FernletStore {
    /// Makes the screens' actions and hands them to ``household`` (the store's common wiring calls it).
    func wireHouseholdActions() {
        household.actions = makeHouseholdActions()
        household.recipeActions = makeHouseholdRecipeActions()
        household.foodActions = makeHouseholdFoodActions()
        household.groceryActions = makeHouseholdGroceryActions()
        household.gymActions = makeHouseholdGymActions()
        household.houseActions = makeHouseholdHouseActions()
        household.petsActions = makeHouseholdPetsActions()
        household.tableActions = makeHouseholdTableActions()
        household.fridgeActions = makeHouseholdFridgeActions()
        wireHouseholdFoods()
    }

    /// The screens' actions over this store.
    func makeHouseholdActions() -> HouseholdActions {
        var actions = HouseholdActions.inert
        wireHouseholdJoiningActions(&actions)
        wireHouseholdPageActions(&actions)
        wireHouseholdStandingActions(&actions)
        wireHouseholdCodeActions(&actions)
        wireHouseholdSafetyActions(&actions)
        return actions
    }

    /// The hangout's: who could be asked, starting, asking more, a new device for someone, answering.
    private func wireHouseholdJoiningActions(_ actions: inout HouseholdActions) {
        actions.peopleHereNow = { [weak self] in self?.householdPeopleHereNow() ?? [] }
        actions.start = { [weak self] name, sharing, people, goOnAnyway in
            await self?.startHousehold(name: name, sharing: sharing, people: people, goOnAnyway: goOnAnyway) ?? .notNow
        }
        actions.askMore = { [weak self] people in self?.askIntoHousehold(people) ?? .notNow }
        actions.addNewDevice = { [weak self] person, fingerprint in
            self?.askForNewDevice(of: person, fingerprint: fingerprint) ?? .notNow
        }
        actions.stopAsking = { [weak self] in self?.stopHouseholdAsking() }
        actions.answerAsk = { [weak self] joins, goOnAnyway in
            await self?.answerHouseholdAsk(joins: joins, goOnAnyway: goOnAnyway) ?? .notSent
        }
        actions.dismissRefusal = { [weak self] in self?.household.noteRefusal(nil) }
        actions.dismissJoined = { [weak self] in self?.household.noteJustJoined(nil) }
    }

    /// The page's: the name, the setting, the parts, the lines, refreshing, the screens, taking someone out.
    private func wireHouseholdPageActions(_ actions: inout HouseholdActions) {
        actions.setName = { [weak self] name in await self?.setHouseholdName(name) ?? false }
        actions.setSharing = { [weak self] sharing in await self?.setHouseholdSharing(sharing) ?? false }
        actions.setPart = { [weak self] part, isOn in
            await self?.editHousehold("part") { session in try await session.edit { $0.setPart(part, on: isOn) } } ?? false
        }
        actions.setCatchUp = { [weak self] isOn in await self?.setHouseholdCatchUp(isOn: isOn) ?? false }
        actions.closeLine = { [weak self] id in self?.household.closeLine(id) }
        actions.markLinesSeen = { [weak self] ids in self?.household.markLinesSeen(ids) }
        actions.copyRecipes = { [weak self] in Task { await self?.copyOthersHouseholdRecipes() } }
        actions.pullToRefresh = { [weak self] in await self?.householdPulledDown() }
        actions.screenOpened = { [weak self] in self?.householdScreenOpened() }
        actions.screenClosed = { [weak self] in self?.householdScreenClosed() }
        actions.takeOut = { [weak self] member in
            await self?.editHousehold("takeOut") { session in try await session.takeOut(member, now: Date()) } ?? false
        }
    }

    /// Leaving, removing this device, and the answers where this device stands (`gone`, `every`, `acct2`).
    private func wireHouseholdStandingActions(_ actions: inout HouseholdActions) {
        actions.leave = { [weak self] in await self?.leaveHousehold() ?? false }
        actions.removeThisDevice = { [weak self] in
            guard let self, self.household.model.mayRemoveThisDevice else { return false }
            return await self.editHousehold("removeThisDevice") { session in try await session.removeThisDevice(now: Date()) }
        }
        actions.removeDevice = { [weak self] signingKey in await self?.removeOwnHouseholdDevice(signingKey) ?? false }
        actions.shareAgain = { [weak self] in
            guard let self, self.household.model.standing == .ownThingsGone else { return false }
            let shared = await self.editHousehold("shareAgain") { session in try await session.edit { $0.shareAgain() } }
            self.householdScreenOpened()
            return shared
        }
        actions.keepWaiting = { [weak self] in
            await self?.editHousehold("keepWaiting") { session in try await session.edit { $0.keepWaiting(now: Date()) } } ?? false
        }
        actions.carryOnAlone = { [weak self] in await self?.carryOnInHouseholdAlone() ?? false }
        actions.forgetHere = { [weak self] in await self?.forgetHouseholdHere() ?? false }
    }

    // MARK: - Edits

    /// Runs `edit` on the household open here while nothing stops it, then tells the refresher and the
    /// screens. Whether it went through; a refusal is written to the audit log with what was refused.
    func editHousehold(_ label: String, _ edit: (HouseholdSession) async throws -> Void) async -> Bool {
        guard let runtime = householdRuntime, householdGateInputs.mayRun else { return false }
        do {
            try await edit(runtime.session)
            householdDidEdit()
            return true
        } catch {
            FernletAuditLog.log("household.edit.refused", context: ["edit": label, "errorType": "\(type(of: error))"])
            return false
        }
    }

    /// Renames the household for everyone (`name`).
    func setHouseholdName(_ name: String) async -> Bool {
        guard let body = HouseholdRowReading.body(name: name) else { return false }
        return await editHousehold("name") { session in
            try await session.edit { try $0.putJoint(.householdName, item: HouseholdRowReading.householdNameItem, body: body, now: Date()) }
        }
    }

    /// Sets how the household shares food, for everyone (`share`).
    func setHouseholdSharing(_ sharing: HouseholdSharing) async -> Bool {
        let body = HouseholdRowReading.body(for: sharing)
        return await editHousehold("sharing") { session in
            try await session.edit { try $0.putJoint(.sharingSetting, item: HouseholdRowReading.sharingItem, body: body, now: Date()) }
        }
    }

    /// A new device for someone who lives here (`new1`, `new2`): the ask names them, and their other devices
    /// leave when the new one joins.
    func askForNewDevice(of person: HouseholdMemberID, fingerprint: String) -> HouseholdAskOutcome {
        guard let name = household.model.people.first(where: { $0.member == person && !$0.isMe })?.name else {
            return .notNow
        }
        return askIntoHousehold([fingerprint], asMember: HouseholdJoinMember(member: person, name: name))
    }

    // MARK: - Leaving and this device

    /// Leaves, on every device of the person's (`leave`). Also while paused by age or under another Apple
    /// Account with no other device in (the core keeps it here until the household runs again). From `o_keys`,
    /// with nothing to sign, this device forgets the household.
    func leaveHousehold() async -> Bool {
        guard !duressSessionActive, !deleteAllInProgress else { return false }
        guard let runtime = householdRuntime else {
            return household.model.standing == .needsKeys ? await forgetHouseholdHere() : false
        }
        do {
            // Under another Apple Account the core refuses a leaving that would end the person's other device too
            // (review fix 6); the carrier is what knows of the account, so it is asked now.
            // What was said of dishes is written before the household goes.
            await runtime.table?.settled()
            let anotherAccount = await runtime.health().waiting == .anotherAccount
            try await runtime.refresher.leave(carrierSaysAnotherAccount: anotherAccount)
            // Out on every device: from now on a scan finds the person's own foods alone.
            householdFoods?.householdChanged()
            householdGroceries?.householdChanged()
            // From now on the devices near hear of the leaving and of nothing else.
            householdCatchUp?.tend()
            // The place that used the household's list gets its own back at once: that needs nothing from iCloud.
            endHouseholdGym(leftByChoice: true)
            runtime.gym?.householdChanged()
            refreshHouseholdSnapshot()
            // The device the person left on makes the copies, at once: the household's own go after this.
            await makeHouseholdCopiesIfOut()
            FernletAuditLog.log("household.left")
            return true
        } catch {
            FernletAuditLog.log("household.leave.refused", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }

    /// Removes another of this person's devices from Your devices (`devices`: one that has not opened the
    /// household); the person stays in on their others. Never this device, which has its own door.
    func removeOwnHouseholdDevice(_ signingKey: Data) async -> Bool {
        let model = household.model
        guard model.myDevices.contains(where: { $0.signingKey == signingKey && !$0.isThisDevice }) else { return false }
        return await editHousehold("removeDevice") { session in try await session.takeOut(phone: signingKey, now: Date()) }
    }

    /// Carry on here on my own (`every`): everyone whose things can no longer be found is taken out, and the
    /// household goes on with this person.
    func carryOnInHouseholdAlone() async -> Bool {
        guard case .nobodyFound = household.model.standing else { return false }
        return await editHousehold("carryOnAlone") { session in
            let replica = await session.replica
            // R2: bounded by the members in (HouseholdBounds.maxMembers).
            for member in replica.roster.view.currentMembers where member != replica.me {
                try await session.takeOut(member, now: Date())
            }
        }
    }

    /// Forget here (`acct2`, and `o_keys`'s Leave): the household is emptied from this device and its places
    /// removed. Nothing is signed or sent, and the household goes on on the person's other device.
    func forgetHouseholdHere() async -> Bool {
        guard !duressSessionActive, !deleteAllInProgress else { return false }
        endHouseholdGym(leftByChoice: false)
        let note = household.gymKeeping.record
        let emptied = await closeHouseholdForWipe()
        // The note about the place outlives the household here, until Fernlet is opened again or the next one.
        household.gymKeeping.record = note
        let placesGone = householdRuntimeMaker.wipePlaces()
        applyHouseholdGate(force: true)
        let kind = HouseholdDeviceKind.current
        household.showNone(device: kind, canMeetPeople: householdCanMeetPeople)
        refreshHouseholdGymBoard()
        FernletAuditLog.log("household.forgotHere", context: ["emptied": emptied && placesGone ? "true" : "false"])
        return emptied && placesGone
    }
}
