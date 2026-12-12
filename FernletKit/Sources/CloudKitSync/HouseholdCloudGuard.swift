// HouseholdCloudGuard.swift
// CloudKitSync
//
// Stands in front of iCloud and is asked before every single request. A household that is stopped (a
// decoy session, a pause, a wipe) makes no further request, whatever it is in the middle of; nor does one
// that iCloud asked for a pause, or one whose account's tag has changed since the call began.

import Foundation
import Synchronization

/// Whether the next request may be made.
nonisolated final class HouseholdCloudGuard: Sendable {
    /// What is known of the call in hand.
    private struct Held {
        /// The account's tag when the call began.
        var tag: String?
        /// Until when iCloud asked to be left alone.
        var pausedUntil: Date?
        /// Set once the call was found to be under another account.
        var isElsewhere = false
    }

    private let held = Mutex(Held())
    private let now: @Sendable () -> Date
    private let accountTag: @Sendable () -> String?
    private let mayContinue: @Sendable () -> Bool

    /// Makes a guard.
    init(now: @escaping @Sendable () -> Date, accountTag: @escaping @Sendable () -> String?,
         mayContinue: @escaping @Sendable () -> Bool) {
        self.now = now
        self.accountTag = accountTag
        self.mayContinue = mayContinue
    }

    /// A call begins, under the account signed in now.
    func begin() {
        let tag = accountTag()
        held.withLock {
            $0.tag = tag
            $0.isElsewhere = false
            if let until = $0.pausedUntil, until <= now() { $0.pausedUntil = nil }
        }
    }

    /// The call was found to be under another account: nothing more is asked in it.
    func stop() {
        held.withLock { $0.isElsewhere = true }
    }

    /// iCloud asked for a pause.
    func pause(for seconds: Double) {
        let until = now().addingTimeInterval(min(max(seconds, 0), HouseholdCloudLimits.maxPause))
        held.withLock { $0.pausedUntil = max($0.pausedUntil ?? until, until) }
    }

    /// Until when iCloud asked to be left alone, if it still does.
    var pausedUntil: Date? {
        held.withLock { $0.pausedUntil }.flatMap { $0 > now() ? $0 : nil }
    }

    /// Whether nothing stops the household, whoever is signed in.
    var isRunning: Bool { mayContinue() }

    /// Whether the call in hand is still under the account it began under, as far as the tag tells.
    var isUnderOneAccount: Bool {
        let tag = accountTag()
        return held.withLock { !$0.isElsewhere && $0.tag == tag }
    }

    /// Whether the next request may be made.
    var mayAsk: Bool { mayContinue() && pausedUntil == nil && isUnderOneAccount }
}

/// iCloud behind the guard: a request that may not be made is not made, and reads as unreachable.
nonisolated struct HouseholdGuardedDatabase: HouseholdCloudDatabase {
    /// iCloud.
    let database: any HouseholdCloudDatabase
    /// The guard.
    let gate: HouseholdCloudGuard

    private func ask() throws(HouseholdCloudError) {
        guard gate.mayAsk else { throw .unreachable }
    }

    /// Whose account it is decides whether anything else may be asked, so only a stopped household does
    /// not ask this.
    func account() async -> HouseholdCloudAccount {
        guard gate.isRunning else { return .unknown }
        return await database.account()
    }

    func ownZoneNames() async throws(HouseholdCloudError) -> Set<String> {
        try ask()
        return try await database.ownZoneNames()
    }

    func makeOwnZone(_ name: String) async throws(HouseholdCloudError) {
        try ask()
        try await database.makeOwnZone(name)
    }

    func deleteOwnZone(_ name: String) async throws(HouseholdCloudError) {
        try ask()
        try await database.deleteOwnZone(name)
    }

    func page(of zone: HouseholdCloudZone, since position: Data?,
              namesOnly: Bool) async throws(HouseholdCloudError) -> HouseholdCloudPage {
        try ask()
        return try await database.page(of: zone, since: position, namesOnly: namesOnly)
    }

    func marks(of names: [String], in zone: HouseholdCloudZone) async throws(HouseholdCloudError) -> [HouseholdCloudRecord] {
        try ask()
        return try await database.marks(of: names, in: zone)
    }

    func save(_ records: [HouseholdCloudSave], removing names: [String], in ownZone: String,
              parent: String?) async throws(HouseholdCloudError) -> HouseholdCloudSaveResult {
        try ask()
        return try await database.save(records, removing: names, in: ownZone, parent: parent)
    }

    func share(on ownZone: String, shape: HouseholdShelfShape) async throws(HouseholdCloudError) -> HouseholdCloudShare? {
        try ask()
        return try await database.share(on: ownZone, shape: shape)
    }

    func makeShare(on ownZone: String, shape: HouseholdShelfShape,
                   openToLink: Bool) async throws(HouseholdCloudError) -> HouseholdCloudShare {
        try ask()
        return try await database.makeShare(on: ownZone, shape: shape, openToLink: openToLink)
    }

    func changeShare(on ownZone: String, shape: HouseholdShelfShape,
                     _ change: HouseholdCloudShareChange) async throws(HouseholdCloudError) -> HouseholdCloudShareResult {
        try ask()
        return try await database.changeShare(on: ownZone, shape: shape, change)
    }

    func join(link: String, expecting zone: HouseholdCloudZone) async throws(HouseholdCloudError) {
        try ask()
        try await database.join(link: link, expecting: zone)
    }

    func sharedZoneChanges(since position: Data?) async throws(HouseholdCloudError) -> HouseholdCloudZoneChanges {
        try ask()
        return try await database.sharedZoneChanges(since: position)
    }

    func sharedZones() async throws(HouseholdCloudError) -> Set<HouseholdCloudZone> {
        try ask()
        return try await database.sharedZones()
    }

    func leave(_ zone: HouseholdCloudZone, shape: HouseholdShelfShape) async throws(HouseholdCloudError) {
        try ask()
        try await database.leave(zone, shape: shape)
    }

    func saveSubscriptions(_ subscriptions: [HouseholdCloudSubscription]) async throws(HouseholdCloudError) {
        try ask()
        try await database.saveSubscriptions(subscriptions)
    }

    func removeSubscriptions(shared: [String], own: [String]) async throws(HouseholdCloudError) {
        try ask()
        try await database.removeSubscriptions(shared: shared, own: own)
    }
}
