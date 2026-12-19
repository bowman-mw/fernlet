// FernletStore+HouseholdCodes.swift
// Fernlet
//
// Adding one's own device by four codes, the store's side (household step 2c; plan section 18): the store makes
// the one `HouseholdCodeCeremony` a screen asks for (`HouseholdActions.codes`) and gives it what it needs from
// here. The ceremony itself drives the core's code types on either side (`c1a` … `c5`, `devices`, `o_keys`).
//
// - THE DEVICE THAT IS IN reads every shelf for everything first, then may add only once it is ready
//   (`isReadyToAddOwnDevice`). Code 2 carries the household's name, the person's and what this device is
//   (`HouseholdCodeDisplay`); Face ID or the passcode comes before code 4, and no passcode is refused. "Show the
//   code" on Your devices hands a device of the person's that is in the same keys again.
// - THE NEW DEVICE shows code 1 with what it is, reads code 2, asks its person, shows code 3 and reads code 4,
//   which opens the household here; every new-device line already there counts as seen. A device in `o_keys`
//   reads the keys shown again instead.
// - Both sides compare accounts by the record id Apple made for the person in this app.
// - Codes are part of joining: nothing where households are switched off (but in DEBUG, the `join` test scene), never
//   in a decoy, while paused by age or during Delete Everything (`householdJoiningIsOn`). One run at a time: a new
//   one ends the one before, and a decoy and every wipe end it (`HouseholdFlows.forget()`).

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletLock
import FernletSocial
import Foundation

extension FernletStore {
    /// Wires the code runs into the screens' actions.
    func wireHouseholdCodeActions(_ actions: inout HouseholdActions) {
        actions.codes = { [weak self] run in self?.householdCodeCeremony(run) }
    }

    /// The run of the codes `run` asks for, or `nil` while codes may not run here. A run already under way ends.
    ///
    /// - Parameters:
    ///   - run: Which side, and how it begins.
    ///   - camera: Whether the camera can read codes (tests hand their own).
    ///   - verifyOwner: The owner check before a code that hands over the keys (tests hand their own).
    func householdCodeCeremony(
        _ run: HouseholdCodeRun,
        camera: @escaping @MainActor () async -> HouseholdCameraReadiness = { await HouseholdCodeCamera.readiness() },
        verifyOwner: @escaping @MainActor () async -> DeviceOwnerVerification = { await HouseholdCodeHostNeeds.checkDeviceOwner() }
    ) -> HouseholdCodeCeremony? {
        guard householdJoiningIsOn else { return nil }
        let shared = HouseholdCodeShared(thisKind: .current,
                                         account: { [weak self] in await self?.householdRuntimeMaker.accountRecord() },
                                         mayRun: { [weak self] in self?.householdJoiningIsOn ?? false }, camera: camera)
        let ceremony: HouseholdCodeCeremony
        switch run {
        case .addThisDevice:
            ceremony = HouseholdCodeCeremony(side: .newDevice(householdCodeNewDeviceNeeds()), shared: shared)
        case .scanAgain:
            ceremony = HouseholdCodeCeremony(side: .newDevice(householdCodeNewDeviceNeeds()), shared: shared, beginning: .readAgain)
        case .addAnotherDevice:
            ceremony = HouseholdCodeCeremony(side: .host(householdCodeHostNeeds(verifyOwner)), shared: shared)
        case .showAgain(let signingKey, let kind):
            ceremony = HouseholdCodeCeremony(side: .host(householdCodeHostNeeds(verifyOwner)), shared: shared,
                                             beginning: .showAgain(signingKey: signingKey, kind: kind))
        }
        household.flows.codes?.close()
        household.flows.codes = ceremony
        return ceremony
    }

    // MARK: - The device that is in

    /// What the device that is in needs from here.
    private func householdCodeHostNeeds(_ verifyOwner: @escaping @MainActor () async -> DeviceOwnerVerification)
        -> HouseholdCodeHostNeeds {
        HouseholdCodeHostNeeds(
            session: { [weak self] in self?.householdRuntime?.session },
            readWhole: { [weak self] in await self?.readHouseholdWholeForCodes() },
            display: { [weak self] in self?.householdCodeDisplay() ?? HouseholdCodeDisplay(household: "", person: "", kind: .current) },
            deviceNames: { [weak self] in self?.householdDeviceNames() ?? [] },
            verifyOwner: verifyOwner,
            added: { [weak self] in
                self?.householdDidEdit()
                FernletAuditLog.log("household.ownDevice.added")
            })
    }

    /// Reads every shelf for everything, so this device may add one of its person's devices: the core adds only
    /// once it has read the household whole and its roster statements are up there.
    func readHouseholdWholeForCodes() async {
        guard householdJoiningIsOn, let runtime = householdRuntime else { return }
        await runtime.refresher.pulledDown()
        _ = await runtime.session.refresh(now: Date(), sending: .everything)
        refreshHouseholdSnapshot()
    }

    /// What code 2 carries for the new device's question: the household's name and the person's, as this device
    /// shows them, and what this device is.
    func householdCodeDisplay() -> HouseholdCodeDisplay {
        let model = household.model
        let person = model.people.first(where: \.isMe)?.name ?? householdMyself.name
        return HouseholdCodeDisplay(household: model.householdWord, person: person, kind: .current)
    }

    /// The person's devices in, as `f_three` lists them ("iPhone", "iPad", "iPhone added 4 November").
    func householdDeviceNames() -> [String] {
        let devices = household.model.myDevices
        return devices.map { HouseholdPageFormat.deviceName($0, among: devices) }
    }

    // MARK: - The new device

    /// What the new device needs from here.
    private func householdCodeNewDeviceNeeds() -> HouseholdCodeNewDeviceNeeds {
        HouseholdCodeNewDeviceNeeds(
            identity: { [weak self] in self?.householdIdentityFactory?() },
            current: { [weak self] in await self?.householdRuntime?.session.replica },
            currentName: { [weak self] in
                guard let model = self?.household.model, model.standing.isIn else { return nil }
                return model.householdWord
            },
            keep: { [weak self] replica in await self?.keepHandedOverHousehold(replica) ?? false },
            syncIsOn: { StoragePreferencesStore.currentPreferences().iCloudSyncEnabled },
            housePeople: { [weak self] in self?.household.model.others.compactMap(\.name) ?? [] })
    }

    /// Opens a household handed over by code 4 or by the keys shown again: it reads its person's shelf whole first
    /// (the core's joining plan), and every new-device line already there counts as seen here. Whether it is open.
    func keepHandedOverHousehold(_ replica: HouseholdReplica) async -> Bool {
        guard householdJoiningIsOn, let identity = householdIdentityFactory?(), identity.keys == replica.device,
              let carrier = householdRuntimeMaker.carrier() else { return false }
        // Whoever was asked to start another household here is not added to this one by a late yes.
        stopHouseholdAsking()
        do {
            let runtime = try await beginHouseholdHere(replica, identity: identity, carrier: carrier)
            household.markLinesSeen(HouseholdScreenModel.newDeviceLineIDs(in: replica), at: runtime.place)
            FernletAuditLog.log("household.ownDevice.opened")
            return true
        } catch {
            FernletAuditLog.log("household.ownDevice.openFailed", context: ["errorType": "\(type(of: error))"])
            return false
        }
    }
}
