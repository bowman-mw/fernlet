// HouseholdCloud.swift
// CloudKitSync
//
// The household's carrier and account keeper as the app makes them, in their ordinary places. Making
// them asks nothing of iCloud. The app makes a carrier where a household is open or begins; the keeper is
// also what Delete Everything uses. Households are switched on since 2026-12-17.
//
// ONE KEEPER. What is done for the account goes through one queue, so the process has one keeper: a Delete
// Everything and the retry at an opening must never run side by side. Its listening and goings stop while
// the app's switch is off (a decoy, an age pause, another account, a wipe); Delete Everything never does.

import FernletDomainModel
import Foundation
import Synchronization

/// Whether the household may ask iCloud anything for the account but Delete Everything. The app owns it.
public nonisolated final class HouseholdCloudSwitch: Sendable {
    private let held = Mutex(true)

    /// Makes a switch that is on.
    public init() {}

    /// Whether it is on.
    public var isOn: Bool { held.withLock { $0 } }

    /// Turns it on or off.
    public func set(_ isOn: Bool) { held.withLock { $0 = isOn } }
}

/// Makes the household's carrier and account keeper.
public nonisolated enum HouseholdCloud {
    /// The settings the two-account test decides (plan section 13): the plan's first choices until then.
    public static let settings = HouseholdCloudSettings()

    /// Off while a decoy session, an age pause, another Apple Account or a wipe stops the household.
    public static let accountSwitch = HouseholdCloudSwitch()

    /// The process's one keeper of what is done for the account, or `nil` when the phone has no place for
    /// its files. Its listening and goings ask ``accountSwitch`` before every request.
    public static let accountKeeper: HouseholdCloudAccountKeeper? = {
        guard let goings = HouseholdGoingFile.standard() else { return nil }
        let gate = accountSwitch
        return HouseholdCloudAccountKeeper(database: HouseholdCloudKitDatabase(), settings: settings, goings: goings,
                                           wipes: HouseholdWipeDefaults(suiteName: nil), now: { Date() },
                                           accountTag: { ICloudAccountTag.current() }, mayContinue: { gate.isOn })
    }()

    /// The carrier, or `nil` when the phone has no place for its files. The shelf is deleted after a going
    /// only as ``accountKeeper`` judges.
    ///
    /// - Parameter mayContinue: Asked before every request.
    public static func transport(mayContinue: @escaping @Sendable () -> Bool) -> HouseholdCloudTransport? {
        guard let file = HouseholdCloudStateFile.standard(), let keeper = accountKeeper else { return nil }
        return HouseholdCloudTransport(database: HouseholdCloudKitDatabase(), settings: settings, keeper: file,
                                       shelfDeleter: keeper, now: { Date() }, accountTag: { ICloudAccountTag.current() },
                                       mayContinue: mayContinue)
    }

    /// Whether this device has anything to do with a household's iCloud: households are switched on, or a carrier worked
    /// here before they were switched off.
    public static var isNeededHere: Bool { HouseholdBuild.isSwitchedOn || knownAccount != nil }

    /// Whether a Delete Everything still owes some account its household. Reads the note alone: no keeper and no
    /// container are made to ask.
    public static var wipeIsPending: Bool { !HouseholdWipeDefaults(suiteName: nil).load().isEmpty }

    /// The record id the carrier last worked under on this device, if it ever did.
    public static var knownAccount: String? { HouseholdCloudStateFile.standard()?.load()?.account }

    /// Removes the carrier's files and the goings from this device, as Delete Everything does. Nothing of
    /// iCloud's is touched, and a Delete Everything that still has to reach it stays written down. Returns
    /// whether they are gone.
    public static func wipeFiles() -> Bool {
        // Sealed photos a save left behind because the process ended in the middle of it.
        let photosGone = HouseholdPhotoFolder.removeAll()
        let goingsGone = HouseholdGoingFile.standard()?.wipe() ?? true
        return (HouseholdCloudStateFile.standard()?.wipe() ?? true) && photosGone && goingsGone
    }
}
