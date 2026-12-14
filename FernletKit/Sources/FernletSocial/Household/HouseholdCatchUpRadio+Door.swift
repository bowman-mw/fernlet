// HouseholdCatchUpRadio+Door.swift
// FernletSocial/Household
//
// What the household's shared table (step 3b) reads of the radio beside who is here: which iPhones those people are here with, and
// with which device near catching up fails again and again. Read only. Nothing here changes who is dialled, or when.

import FernletConnections
import FernletHousehold
import Foundation
import ProximityKit

extension HouseholdCatchUpRadio {
    /// The devices behind ``here`` that are iPhones: of others, still in the household, near, and at the end of the last catch-up
    /// finished with them they said so themselves. By the rule of ``here``, so that a repeated code keeps none of them here for
    /// long. Kept in memory alone, and never passed on. A device that didn't say is not among them.
    public var iPhonesHere: Set<Data> {
        let epoch = IdentityService.presenceEpoch(at: nowProvider())
        let met = metInEpoch.filter { epoch <= $0.value + 1 }.keys
        return Set(met.filter { saidIPhone.contains($0) && partners[$0].map { $0.isIn && !$0.isOwn } ?? false })
    }

    /// A catch-up with `device` came to its end, and this is what it said it is.
    func noteKind(of device: Data, isIPhone: Bool) {
        guard isRunning else { return }
        if isIPhone { saidIPhone.insert(device) } else { saidIPhone.remove(device) }
    }

    /// How many catch-ups in a row failed with each device of somebody else's that is near now, after a connection to it was there.
    /// Why isn't known: two clocks far apart do it every time, and so does somebody walking off.
    public var failedTalks: [Data: Int] {
        failures.filter { device, _ in meetings[device] != nil && partners[device].map { $0.isIn && !$0.isOwn } ?? false }
    }

    /// A connection ends that hadn't done what it was for. One that never came up says nothing of the device (it may be a wall
    /// away), nor does one that this phone ends itself: the radio stopped, or that device is looked for no more.
    func noteFailure(of connection: Connection) {
        guard isRunning, isPartner(connection.device), connection.phase == .verifying || connection.phase == .talking else { return }
        failures[connection.device.signing, default: 0] += 1
        tellOfTrouble()
    }

    /// A catch-up with `device` was finished.
    func noteSuccess(with device: Data) {
        failures[device] = nil
        tellOfTrouble()
    }

    /// Tells the app when what it reads here is not what it was.
    func tellOfTrouble() {
        failures = failures.filter { partners[$0.key] != nil || !isRunning }
        // What a device said goes with the sighting it said it in.
        saidIPhone = saidIPhone.filter { meetings[$0] != nil }
        let now = failedTalks
        guard now != failuresTold else { return }
        failuresTold = now
        onTroubleChanged?()
    }
}
