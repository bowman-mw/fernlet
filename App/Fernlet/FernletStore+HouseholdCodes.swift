// FernletStore+HouseholdCodes.swift
// Fernlet
//
// Adding one's own device by four codes, the store's side (household step 2c; plan section 18): the device
// that is in (the host) and the new device each run their half through the core (`HouseholdDeviceCode*`), and
// the screens show and scan the codes (`c1a` … `c5`, `devices`, `o_keys`).
//
// - THE HOST reads every shelf for everything first, then may add only once it is ready
//   (`isReadyToAddOwnDevice`). It reads code 1 and shows code 2; after Face ID or the passcode (the screen's) it
//   reads code 3 and shows code 4, the household's keys sealed to the new device alone. From Your devices it can
//   also show the `again` code to a device of the person's that is in and lost its keys.
// - THE NEW DEVICE shows code 1, reads code 2 and asks its person, shows code 3 after the yes, and reads code 4,
//   which opens the household here. A device in `o_keys` reads the `again` code instead.
// - Both sides compare accounts by the record id Apple made for the person in this app; a code is refused
//   with the reason the screen names (`HouseholdDeviceCodeError`). Codes are shown as the numbered pieces of a
//   moving code and read back whole.
// - Code 2 carries what the new device's question says: the household's name and the person's, as JSON
//   (`HouseholdOwnDeviceQuestion`), within the core's bound.

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletSocial
import Foundation

extension FernletStore {
    /// Wires the code steps of both sides into the screens' actions.
    func wireHouseholdCodeActions(_ actions: inout HouseholdActions) {
        let refused: HouseholdCodeShown = .failure(.refused(.notIn))
        actions.hostBegin = { [weak self] in await self?.beginAddingOwnDevice() ?? false }
        actions.hostReadCode1 = { [weak self] code in await self?.readNewDeviceCode1(code) ?? refused }
        actions.hostShowCode4 = { [weak self] code3 in await self?.showOwnDeviceCode4(code3) ?? refused }
        actions.hostShowAgainCode = { [weak self] device in await self?.showAgainCode(for: device) ?? refused }
        actions.hostCancel = { [weak self] in self?.household.flows.hostRun = nil }
        actions.newDeviceBegin = { [weak self] in await self?.beginAsNewDevice() ?? refused }
        actions.newDeviceReadCode2 = { [weak self] code in await self?.readOwnDeviceCode2(code) ?? .failure(.refused(.notIn)) }
        actions.newDeviceConsent = { [weak self] in await self?.consentAsNewDevice() ?? refused }
        actions.newDeviceReadCode4 = { [weak self] code in await self?.readOwnDeviceCode4(code) ?? .failure(.refused(.notIn)) }
        actions.readAgainCode = { [weak self] code in await self?.readAgainCode(code) ?? .failure(.refused(.notIn)) }
        actions.newDeviceCancel = { [weak self] in self?.household.flows.newDeviceRun = nil }
    }

    // MARK: - The device that is in

    /// Begins adding one's own device (`c1a`): every shelf is read for everything first. Whether this device
    /// can add one now: it is in and running, read its shelf whole, its roster statements are up there, and
    /// the person has a shelf.
    func beginAddingOwnDevice() async -> Bool {
        guard householdJoiningIsOn, let runtime = householdRuntime else { return false }
        household.flows.hostRun = nil
        await runtime.refresher.pulledDown()
        _ = await runtime.session.refresh(now: Date(), sending: .everything)
        refreshHouseholdSnapshot()
        return await runtime.session.replica.isReadyToAddOwnDevice
    }

    /// Reads the new device's code 1 and shows code 2: the add request, sealed to that device.
    func readNewDeviceCode1(_ code: Data) async -> HouseholdCodeShown {
        guard householdJoiningIsOn, let runtime = householdRuntime else { return .failure(.refused(.notIn)) }
        guard let account = await householdRuntimeMaker.accountRecord() else { return .failure(.notReady) }
        let display = householdCodeDisplay()
        do throws(HouseholdDeviceCodeError) {
            let offer = try HouseholdDeviceOffer.read(code1: code, account: account, now: Date())
            let made = try await runtime.session.ownDeviceCode2(for: offer, display: display, account: account, now: Date())
            household.flows.hostRun = made.run
            return .success(HouseholdDeviceCodePieces.split(made.code))
        } catch {
            return .failure(error)
        }
    }

    /// Reads code 3, after Face ID or the passcode, and shows code 4: the new device's `added`, signed, and the
    /// household's keys, sealed to it alone.
    func showOwnDeviceCode4(_ code3: Data) async -> HouseholdCodeShown {
        guard householdJoiningIsOn, let runtime = householdRuntime, let run = household.flows.hostRun else {
            return .failure(.notThisStep)
        }
        do throws(HouseholdDeviceCodeError) {
            let code = try await runtime.session.ownDeviceCode4(run, code3: code3, now: Date())
            household.flows.hostRun = nil
            householdDidEdit()
            FernletAuditLog.log("household.ownDevice.added")
            return .success(HouseholdDeviceCodePieces.split(code))
        } catch {
            return .failure(error)
        }
    }

    /// The `again` code for `device`, a device of the person's that is in and lost its keys (`devices`).
    func showAgainCode(for device: Data) async -> HouseholdCodeShown {
        guard await beginAddingOwnDevice(), let runtime = householdRuntime else { return .failure(.notReady) }
        do throws(HouseholdDeviceCodeError) {
            return .success(HouseholdDeviceCodePieces.split(try await runtime.session.ownDeviceCodeAgain(for: device, now: Date())))
        } catch {
            return .failure(error)
        }
    }

    /// What code 2's question shows: the household's name and the person's, as this device shows them.
    func householdCodeDisplay() -> Data {
        let model = household.model
        let named: String
        switch model.title {
        case .named(let name): named = name
        case .household: named = String(localized: HouseholdCopy.title)
        }
        let person = model.people.first(where: \.isMe)?.name ?? householdMyself.name
        let question = HouseholdOwnDeviceQuestion(householdName: named, personName: person)
        guard let bytes = try? JSONEncoder().encode(question), bytes.count <= HouseholdDeviceCode.maxDisplayBytes else {
            return Data()
        }
        return bytes
    }

    // MARK: - The new device

    /// Begins on the new device (`c1b`): code 1, with what this device is.
    func beginAsNewDevice() async -> HouseholdCodeShown {
        guard householdJoiningIsOn, let identity = householdIdentityFactory?() else { return .failure(.refused(.notIn)) }
        guard let account = await householdRuntimeMaker.accountRecord() else { return .failure(.notReady) }
        let current = await householdRuntime?.session.replica
        do throws(HouseholdDeviceCodeError) {
            let begun = try await HouseholdNewDeviceRun.begin(identity: identity, kind: HouseholdDeviceKind.current.rowKind,
                                                             account: account, current: current, now: Date())
            household.flows.newDeviceRun = begun.run
            return .success(HouseholdDeviceCodePieces.split(begun.code))
        } catch {
            return .failure(error)
        }
    }

    /// Reads code 2 and returns what to ask the person (`c2b`).
    func readOwnDeviceCode2(_ code: Data) async -> Result<HouseholdOwnDeviceQuestion, HouseholdDeviceCodeError> {
        guard householdJoiningIsOn, let identity = householdIdentityFactory?(), var run = household.flows.newDeviceRun else {
            return .failure(.notThisStep)
        }
        guard let account = await householdRuntimeMaker.accountRecord() else { return .failure(.notReady) }
        do throws(HouseholdDeviceCodeError) {
            let ask = try await run.read(code2: code, identity: identity, account: account, now: Date())
            household.flows.newDeviceRun = run
            let question = try? JSONDecoder().decode(HouseholdOwnDeviceQuestion.self, from: ask.display)
            return .success(question ?? HouseholdOwnDeviceQuestion(householdName: String(localized: HouseholdCopy.title),
                                                                   personName: householdMyself.name))
        } catch {
            return .failure(error)
        }
    }

    /// The person said yes (`c3b`): code 3, this device's consent to exactly that request.
    func consentAsNewDevice() async -> HouseholdCodeShown {
        guard householdJoiningIsOn, let identity = householdIdentityFactory?(), let run = household.flows.newDeviceRun else {
            return .failure(.notThisStep)
        }
        do throws(HouseholdDeviceCodeError) {
            return .success(HouseholdDeviceCodePieces.split(try await run.consent(identity: identity, now: Date())))
        } catch {
            return .failure(error)
        }
    }

    /// Reads code 4 (`c4b`): the household opens on this device, and the line about it counts as seen here.
    func readOwnDeviceCode4(_ code: Data) async -> Result<Void, HouseholdDeviceCodeError> {
        guard householdJoiningIsOn, let identity = householdIdentityFactory?(), let run = household.flows.newDeviceRun else {
            return .failure(.notThisStep)
        }
        do throws(HouseholdDeviceCodeError) {
            let replica = try await run.read(code4: code, identity: identity, now: Date())
            household.flows.newDeviceRun = nil
            return await openHandedOverHousehold(replica, identity: identity)
        } catch {
            return .failure(error)
        }
    }

    /// Reads the `again` code (`o_keys`, Scan the code): the household opens here again, with no new statement.
    func readAgainCode(_ code: Data) async -> Result<Void, HouseholdDeviceCodeError> {
        guard householdJoiningIsOn, let identity = householdIdentityFactory?() else { return .failure(.refused(.notIn)) }
        do throws(HouseholdDeviceCodeError) {
            let replica = try await HouseholdNewDeviceRun.read(againCode: code, identity: identity, now: Date())
            return await openHandedOverHousehold(replica, identity: identity)
        } catch {
            return .failure(error)
        }
    }

    /// Opens a household handed over by code: it reads its person's shelf whole first (the core's joining
    /// plan), and every new-device line already there counts as seen here.
    private func openHandedOverHousehold(_ replica: HouseholdReplica,
                                         identity: any HouseholdDeviceIdentity) async -> Result<Void, HouseholdDeviceCodeError> {
        guard let carrier = householdRuntimeMaker.carrier() else { return .failure(.notReady) }
        do {
            let runtime = try await beginHouseholdHere(replica, identity: identity, carrier: carrier)
            household.markLinesSeen(HouseholdScreenModel.newDeviceLineIDs(in: replica), at: runtime.place)
            FernletAuditLog.log("household.ownDevice.opened")
            return .success(())
        } catch {
            FernletAuditLog.log("household.ownDevice.openFailed", context: ["errorType": "\(type(of: error))"])
            return .failure(.notReady)
        }
    }
}
