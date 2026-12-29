// HouseholdCloudAccountKeeper+Wipe.swift
// CloudKitSync
//
// Delete Everything's part in iCloud (plan sections 2, 5 and 18): the subscriptions, then the others'
// shares, then every household zone of the account. Written down before anything is tried, as when it was
// tapped and under which account and nothing else, and tried again until it is done, offline, from a
// device outside the household and inside a decoy session alike. In doubt it deletes: the person's other
// device keeps its copy and is asked again, while a wipe that silently deleted nothing cannot be mended.
//
// EACH STEP BY ITSELF. A share that iCloud will not let go of, or a subscription it will not remove, keeps
// nothing else: every step is tried, and the record stays only while something failed.

import FernletDomainModel
import FernletFoundation
import Foundation

extension HouseholdCloudAccountKeeper {
    /// The throwaway record a try saves and removes to read iCloud's clock (a frozen token).
    static let wipeClockName = HouseholdCloudLimits.clockPrefix + "wipe"

    /// Writes down that everything is to be deleted: for the account signed in, and for the one the
    /// household's carrier last worked under where that is another. Nothing is asked of iCloud but whose
    /// account it is. Returns whether it was written down: `false` when no account can be told, so there
    /// is none to delete from, or when it could not be kept.
    ///
    /// - Parameter now: When the person asked for the deletion.
    /// - Parameter knownAccount: The record id the carrier last worked under.
    public func noteWipe(now: Date, knownAccount: String? = nil) async -> Bool {
        await exclusively {
            wipeGate.begin()
            let tag = accountTag()
            let here = await signedIn(through: wipeDatabase)
            let hereMark = here.map(HouseholdAccountMark.mark(ofAccount:))
            var noted: [HouseholdWipeRecord] = []
            if let mark = tag ?? hereMark {
                noted.append(HouseholdWipeRecord(tappedAt: now, account: mark, recordMark: hereMark))
            }
            if let knownAccount, knownAccount != here {
                let mark = HouseholdAccountMark.mark(ofAccount: knownAccount)
                noted.append(HouseholdWipeRecord(tappedAt: now, account: mark, recordMark: mark))
            }
            guard !noted.isEmpty else { return false }
            // A going is part of it.
            keepGoings([])
            return wipes.update { old in old.filter { kept in !noted.contains { $0.isSameAccount(as: kept) } } + noted }
        }
    }

    /// Writes down that everything is to be deleted without asking anything and without waiting for any
    /// other work of the keeper's, where whose account it is can be told here: by its tag, or by the record
    /// id the carrier last worked under. Returns whether it wrote anything down. Where it could not tell,
    /// ``noteWipe(now:knownAccount:)`` asks iCloud; Delete Everything does that without waiting for it.
    public nonisolated func noteWipeAtOnce(now: Date, knownAccount: String?) -> Bool {
        var noted: [HouseholdWipeRecord] = []
        if let tag = accountTag() { noted.append(HouseholdWipeRecord(tappedAt: now, account: tag, recordMark: nil)) }
        if let knownAccount {
            let mark = HouseholdAccountMark.mark(ofAccount: knownAccount)
            noted.append(HouseholdWipeRecord(tappedAt: now, account: mark, recordMark: mark))
        }
        guard !noted.isEmpty else { return false }
        return wipes.update { old in old.filter { kept in !noted.contains { $0.isSameAccount(as: kept) } } + noted }
    }

    /// The account listens for a household this device joined after a tap: what a Delete Everything still
    /// owes it keeps the subscription and the shares (plan section 2, "Joining supersedes the subscription
    /// part of an older pending record").
    func joiningSupersedesWipes(account recordName: String) {
        let tag = accountTag()
        guard wipes.load().contains(where: { $0.isFor(tag: tag, account: recordName) && !$0.keepsListening }) else { return }
        let isKept = wipes.update { records in
            records.map { record -> HouseholdWipeRecord in
                var kept = record
                if kept.isFor(tag: tag, account: recordName) { kept.keepsListening = true }
                return kept
            }
        }
        if !isKept { FernletAuditLog.log("household.wipe.recordNotKept", context: [:]) }
    }

    /// What was written down at once under a tag alone gets the mark of the record id as well, the first
    /// time the account is asked, and records of one account become one: the latest tap, which spares the
    /// least. A tag that cannot be read later then keeps nothing waiting.
    private func markWithRecordID(account recordName: String, tag: String?) {
        let mark = HouseholdAccountMark.mark(ofAccount: recordName)
        let before = wipes.load()
        guard before.contains(where: { $0.recordMark == nil && $0.account == tag })
            || before.filter({ $0.isFor(tag: tag, account: recordName) }).count > 1 else { return }
        let isKept = wipes.update { loaded in
            var records = loaded
            for index in records.indices where records[index].recordMark == nil && records[index].account == tag {
                records[index].recordMark = mark
            }
            let mine = records.filter { $0.isFor(tag: tag, account: recordName) }
            guard let latest = mine.max(by: { $0.tappedAt < $1.tappedAt }) else { return records }
            var merged = latest
            merged.recordMark = mark
            merged.keepsListening = mine.allSatisfy(\.keepsListening)
            return records.filter { !$0.isFor(tag: tag, account: recordName) } + [merged]
        }
        if !isKept { FernletAuditLog.log("household.wipe.recordNotKept", context: [:]) }
    }

    /// Whether a Delete Everything still has to reach iCloud, under whatever account.
    public nonisolated var wipeIsPending: Bool { !wipes.load().isEmpty }

    /// Tries it. What it has done stays done.
    public func runWipe(now: Date) async -> HouseholdWipeOutcome {
        await exclusively { await finishWipe(now: now) }
    }

    /// Carries out what is written down for the account signed in, oldest tap first.
    func finishWipe(now: Date) async -> HouseholdWipeOutcome {
        let records = wipes.load()
        guard !records.isEmpty else { return .nothingPending }
        wipeGate.begin()
        guard let recordName = await signedIn(through: wipeDatabase) else { return .waiting }
        let tag = accountTag()
        markWithRecordID(account: recordName, tag: tag)
        // R2: bounded by the records kept.
        for record in wipes.load().filter({ $0.isFor(tag: tag, account: recordName) }).sorted(by: { $0.tappedAt < $1.tappedAt }) {
            do throws(HouseholdCloudError) {
                let ranBy = try await wipe(record, account: recordName)
                // Only the tap that was carried out: a later one may have been written down meanwhile.
                let isKept = wipes.update { records in
                    records.filter { kept in
                        kept != record && !(kept.isByCloudClock && kept.tappedAt == ranBy && kept.isSameAccount(as: record))
                    }
                }
                if !isKept { FernletAuditLog.log("household.wipe.recordNotKept", context: [:]) }
            } catch {
                FernletAuditLog.log("household.wipe.waiting", context: [:])
                return .waiting
            }
        }
        return wipes.load().isEmpty ? .done : .waiting
    }

    /// One try. Returns the tap it judged by; throws when anything is left to do.
    private func wipe(_ record: HouseholdWipeRecord, account recordName: String) async throws(HouseholdCloudError) -> Date {
        let zones = try await wipeDatabase.ownZoneNames().filter(HouseholdCloudLimits.isHouseholdZone)
        let tapped = try await correctTap(record, zones: zones, account: recordName)
        var failure: HouseholdCloudError?
        var spared: Set<String> = []
        var unjudged: Set<String> = []
        // R2: bounded by the zones of one account.
        for zone in zones.sorted() {
            do throws(HouseholdCloudError) {
                if try await wasBorn(zone, after: tapped) { spared.insert(zone) }
            } catch {
                failure = try wipeGoesOn(after: error, failure)
                unjudged.insert(zone)
            }
        }
        // The leaving and the subscription stay only for a shelf made since, or a household joined since.
        if !record.keepsListening, !spared.contains(where: { HouseholdCloudLimits.isZoneName($0, prefix: HouseholdCloudLimits.shelfPrefix) }) {
            failure = try await leaveEverything(zones, record, account: recordName, failure: failure)
        }
        // R2: bounded by the zones of one account.
        for zone in zones.sorted() where !spared.contains(zone) && !unjudged.contains(zone) {
            do throws(HouseholdCloudError) {
                try await stillSignedIn(record, account: recordName)
                // Asked again right before: the other device may have shared again a moment ago.
                guard try await !wasBorn(zone, after: tapped) else {
                    spared.insert(zone)
                    continue
                }
                try await stillSignedIn(record, account: recordName)
                try await wipeDatabase.deleteOwnZone(zone)
            } catch {
                failure = try wipeGoesOn(after: error, failure)
            }
        }
        failure = try await takeClockAway(fromAll: spared, record, account: recordName, failure: failure)
        try await stillSignedIn(record, account: recordName)
        if let failure { throw failure }
        FernletAuditLog.log("household.wipe.done", context: ["zones": "\(zones.count)", "spared": "\(spared.count)"])
        return tapped
    }

    /// The subscriptions, then every shelf others share with the account, each by itself.
    private func leaveEverything(_ zones: Set<String>, _ record: HouseholdWipeRecord, account recordName: String,
                                 failure given: HouseholdCloudError?) async throws(HouseholdCloudError) -> HouseholdCloudError? {
        var failure = given
        do throws(HouseholdCloudError) {
            try await stillSignedIn(record, account: recordName)
            try await removeSubscriptions(zones: zones, through: wipeDatabase)
        } catch {
            failure = try wipeGoesOn(after: error, failure)
        }
        do throws(HouseholdCloudError) {
            let shared = try await wipeDatabase.sharedZones().filter {
                HouseholdCloudLimits.isZoneName($0.name, prefix: HouseholdCloudLimits.shelfPrefix)
            }
            // R2: bounded by the shelves one person may read.
            for zone in shared.sorted(by: { ($0.owner ?? "", $0.name) < ($1.owner ?? "", $1.name) }).prefix(HouseholdCloudLimits.maxShelves) {
                do throws(HouseholdCloudError) {
                    try await stillSignedIn(record, account: recordName)
                    try await wipeDatabase.leave(zone, shape: settings.shape)
                } catch {
                    failure = try wipeGoesOn(after: error, failure)
                }
            }
        } catch {
            failure = try wipeGoesOn(after: error, failure)
        }
        return failure
    }

    /// One step that failed keeps no other. A pause, another account, or a guard that lets nothing more
    /// through end the try.
    private func wipeGoesOn(after error: HouseholdCloudError, _ failure: HouseholdCloudError?) throws(HouseholdCloudError) -> HouseholdCloudError {
        guard !stops(after: error, at: wipeGate) else { throw error }
        return failure ?? error
    }

    private func stillSignedIn(_ record: HouseholdWipeRecord, account recordName: String) async throws(HouseholdCloudError) {
        guard let now = await signedIn(through: wipeDatabase), now == recordName, record.isFor(tag: accountTag(), account: now) else {
            throw .noAccount
        }
    }

    /// When it was tapped, by iCloud's clock: this device's may be wrong, so one throwaway record is
    /// saved and removed, and the tap moved by the difference. Where iCloud is full and takes no record,
    /// the tap cannot be put on its clock: then all is in doubt, and nothing is spared. Where it only could
    /// not be asked just now, the try waits.
    private func correctTap(_ record: HouseholdWipeRecord, zones: Set<String>,
                            account recordName: String) async throws(HouseholdCloudError) -> Date {
        guard !record.isByCloudClock, !zones.isEmpty else { return record.tappedAt }
        // R2: bounded by the zones of one account.
        for zone in zones.sorted() {
            do throws(HouseholdCloudError) {
                return try await readCloudClock(record, in: zone, account: recordName)
            } catch .zoneLost {
                continue
            } catch .storageFull {
                return .distantFuture
            }
        }
        // Every zone went meanwhile: there is nothing left to judge.
        return record.tappedAt
    }

    private func readCloudClock(_ record: HouseholdWipeRecord, in zone: String,
                                account recordName: String) async throws(HouseholdCloudError) -> Date {
        _ = try await takeClockAway(fromAll: [zone], record, account: recordName, failure: nil)
        try await stillSignedIn(record, account: recordName)
        let result = try await wipeDatabase.save([HouseholdCloudSave(name: Self.wipeClockName, payload: Data())], removing: [],
                                                 in: zone, parent: nil)
        // This device's clock as close to iCloud's answer as can be.
        let after = now()
        guard let serverNow = result.saved.first?.modifiedAt else { throw result.failure ?? .unreachable }
        let corrected = record.tappedAt.addingTimeInterval(serverNow.timeIntervalSince(after))
        let isKept = wipes.update { records in
            records.map { kept in
                kept == record ? HouseholdWipeRecord(tappedAt: corrected, isByCloudClock: true, account: record.account,
                                                     recordMark: record.recordMark, keepsListening: record.keepsListening) : kept
            }
        }
        if !isKept { FernletAuditLog.log("household.wipe.recordNotKept", context: [:]) }
        do throws(HouseholdCloudError) {
            try await stillSignedIn(record, account: recordName)
            _ = try await wipeDatabase.save([], removing: [Self.wipeClockName], in: zone, parent: nil)
        } catch {
            // Taken away at the end of this try, or of a later one, if the zone is still there then.
            _ = try wipeGoesOn(after: error, nil)
        }
        return corrected
    }

    /// Takes the throwaway record out of zones that stay, where it was left.
    private func takeClockAway(fromAll zones: Set<String>, _ record: HouseholdWipeRecord, account recordName: String,
                               failure given: HouseholdCloudError?) async throws(HouseholdCloudError) -> HouseholdCloudError? {
        var failure = given
        // R2: bounded by the zones of one account.
        for zone in zones.sorted() {
            do throws(HouseholdCloudError) {
                let left = try await wipeDatabase.marks(of: [Self.wipeClockName], in: HouseholdCloudZone(name: zone))
                guard !left.isEmpty else { continue }
                try await stillSignedIn(record, account: recordName)
                _ = try await wipeDatabase.save([], removing: [Self.wipeClockName], in: zone, parent: nil)
            } catch .zoneLost {
                continue
            } catch {
                failure = try wipeGoesOn(after: error, failure)
            }
        }
        return failure
    }

    /// Whether iCloud says the zone was made after the tap. A zone with no birth record is in doubt, and
    /// a share older than the birth record shows that the record was written late.
    private func wasBorn(_ zone: String, after tapped: Date) async throws(HouseholdCloudError) -> Bool {
        do throws(HouseholdCloudError) {
            let marks = try await wipeDatabase.marks(of: [HouseholdCloudLimits.birthName], in: HouseholdCloudZone(name: zone))
            guard var born = marks.first?.createdAt else { return false }
            if HouseholdCloudLimits.isZoneName(zone, prefix: HouseholdCloudLimits.shelfPrefix),
               let share = try await wipeDatabase.share(on: zone, shape: settings.shape) {
                born = min(born, share.createdAt)
            }
            return born > tapped
        } catch .zoneLost {
            return false
        }
    }
}
