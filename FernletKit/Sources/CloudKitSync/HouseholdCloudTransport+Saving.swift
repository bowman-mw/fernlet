// HouseholdCloudTransport+Saving.swift
// CloudKitSync
//
// How the household's carrier writes: record by record, each only if iCloud's copy is the one the core
// last saw, in batches iCloud takes, stopping at the first thing that stops them all. And the person's
// private zones (the drawer), which are written the same way and shared with nobody.

import FernletDomainModel
import FernletFoundation
import Foundation

extension HouseholdCloudTransport {
    /// What every saved record becomes a child of, in the root-record shape.
    var parentName: String? { settings.shape == .rootRecord ? HouseholdCloudLimits.birthName : nil }

    /// Splits saves into requests iCloud takes.
    nonisolated static func batches(_ saves: [HouseholdCloudSave]) -> [[HouseholdCloudSave]] {
        var out: [[HouseholdCloudSave]] = []
        var batch: [HouseholdCloudSave] = []
        var bytes = 0
        for save in saves {
            let isFull = batch.count >= HouseholdCloudLimits.saveBatchCount || bytes + save.payload.count > HouseholdCloudLimits.saveBatchBytes
            if isFull, !batch.isEmpty {
                out.append(batch)
                batch = []
                bytes = 0
            }
            batch.append(save)
            bytes += save.payload.count
        }
        if !batch.isEmpty { out.append(batch) }
        return out
    }

    /// Writes to this person's shelf.
    func saveAlone(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome {
        guard await accountIsUsable(ownAccess: nil) else { return HouseholdSaveOutcome(failure: failureNow) }
        guard let zone = state?.ownZone else {
            return HouseholdSaveOutcome(failure: state?.hasSeenShelf == true ? .shelfGone : .unreachable)
        }
        let saves = records.filter { Self.isRecordName($0.name) }.map {
            HouseholdCloudSave(name: $0.name, payload: $0.payload, photo: $0.photo, expectedTag: $0.changeTag)
        }
        var result = await write(saves, removing: names.filter(Self.isRecordName), zone: zone, parent: parentName)
        if case .zoneLost = result.failure, await !isStillTheSameAccount() {
            // Under another account the zone is not there either. Nothing is concluded from it.
            result.failure = .unreachable
        }
        var outcome = HouseholdSaveOutcome()
        let sent = Dictionary(records.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        outcome.saved = result.saved.compactMap { saved in
            sent[saved.name].map { HouseholdSealedRecord(name: saved.name, payload: $0.payload, photo: $0.photo, changeTag: saved.changeTag) }
        }
        outcome.conflicts = result.conflicts.filter { !$0.payload.isEmpty }.map {
            HouseholdSealedRecord(name: $0.name, payload: $0.payload, photo: $0.photo, changeTag: $0.changeTag)
        }
        outcome.removedNames = result.removed
        outcome.newestDate = Self.newestDate(of: result.saved)
        if let failure = result.failure { outcome.failure = outcomeFailure(failure) }
        if outcome.failure == .shelfGone { forgetLostShelf() }
        await showTheWay(records.filter { record in outcome.saved.contains { $0.name == record.name } })
        return outcome
    }

    /// Sends saves and removals in batches. Removals go up even when the storage is full.
    private func write(_ saves: [HouseholdCloudSave], removing names: [String], zone: String,
                       parent: String?) async -> HouseholdCloudSaveResult {
        var all = HouseholdCloudSaveResult()
        // Halves are put back in front, so this is bounded by twice the records of one call.
        var waiting = Self.batches(saves)
        // R2: bounded as above.
        for _ in 0 ..< max(1, 2 * saves.count) {
            guard let batch = waiting.first, all.failure == nil else { break }
            waiting.removeFirst()
            guard gate.mayAsk else {
                all.failure = .unreachable
                break
            }
            do throws(HouseholdCloudError) {
                all.add(try await database.save(batch, removing: [], in: zone, parent: parent))
            } catch .tooLarge where batch.count > 1 {
                let half = batch.count / 2
                waiting.insert(contentsOf: [Array(batch.prefix(half)), Array(batch.dropFirst(half))], at: 0)
            } catch {
                all.failure = error
            }
        }
        guard !names.isEmpty, all.failure == nil || all.failure == .storageFull else { return all }
        guard gate.mayAsk else {
            all.failure = all.failure ?? .unreachable
            return all
        }
        for start in stride(from: 0, to: names.count, by: HouseholdCloudLimits.saveBatchCount) {
            let batch = Array(names[start ..< min(start + HouseholdCloudLimits.saveBatchCount, names.count)])
            do throws(HouseholdCloudError) {
                all.add(try await database.save([], removing: batch, in: zone, parent: nil))
            } catch {
                all.failure = all.failure ?? error
                return all
            }
        }
        return all
    }

    /// After a shelf was moved, the records that say who is in and how to go on reading are written to
    /// the zone it left as well (plan section 3). Best effort: a zone left frozen is still the same shelf.
    private func showTheWay(_ records: [HouseholdSealedRecord]) async {
        let way = records.filter(\.showsTheWay)
        guard settings.wayIn == .byLink, !way.isEmpty else { return }
        for zone in (state?.formerShelves ?? [:]).keys.sorted() {
            guard gate.mayAsk else { return }
            do throws(HouseholdCloudError) {
                let marks = try await database.marks(of: way.map(\.name), in: HouseholdCloudZone(name: zone))
                let tags = Dictionary(marks.map { ($0.name, $0.changeTag) }, uniquingKeysWith: { first, _ in first })
                let saves = way.map { HouseholdCloudSave(name: $0.name, payload: $0.payload, expectedTag: tags[$0.name]) }
                for batch in Self.batches(saves) {
                    _ = try await database.save(batch, removing: [], in: zone, parent: parentName)
                }
            } catch {
                FernletAuditLog.log("household.cloud.wayNotShown", context: ["errorType": "HouseholdCloudError"])
            }
        }
    }

    /// A save found the shelf gone. The next reading says so too, and begins from nothing.
    private func forgetLostShelf() {
        health.waiting = .shelfGone
        commit {
            $0.ownZone = nil
            $0.ownLink = nil
            $0.ownPosition = nil
            $0.birthTag = nil
            $0.birthMadeAt = nil
            $0.saysGoneOnce = true
        }
        wholeReadings[.own] = nil
        workingWhole[.own] = nil
        lastArranged = nil
    }

    private func outcomeFailure(_ error: HouseholdCloudError) -> HouseholdSaveFailure {
        note(error)
        switch error {
        case .zoneLost: return .shelfGone
        case .storageFull: return .storageFull
        case .pause(let seconds): return .retryAfter(seconds: min(max(seconds, 0), HouseholdCloudLimits.maxPause))
        case .unreachable, .noAccount, .restricted, .notFound, .positionExpired, .tooLarge, .changedOnServer, .refused:
            return .unreachable
        }
    }

    private var failureNow: HouseholdSaveFailure {
        guard let pausedUntil = gate.pausedUntil else { return .unreachable }
        return .retryAfter(seconds: pausedUntil.timeIntervalSince(now()))
    }

    /// A record the core names: hex, and neither of the carrier's own.
    nonisolated static func isRecordName(_ name: String) -> Bool {
        name.utf8.count == 64 && name.utf8.allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
    }
}

nonisolated extension HouseholdCloudSaveResult {
    /// Adds what another request did.
    mutating func add(_ other: HouseholdCloudSaveResult) {
        saved += other.saved
        conflicts += other.conflicts
        missing += other.missing
        removed += other.removed
        failure = failure ?? other.failure
    }
}

// MARK: - The drawer

extension HouseholdCloudTransport: HouseholdDrawerCarrying {
    /// Reads one of the person's private zones.
    public func fetchDrawer(_ zone: HouseholdDrawerZone, plan: HouseholdDrawerPlan) async -> HouseholdDrawerChanges {
        await exclusively { await fetchDrawerAlone(zone, plan: plan) }
    }

    /// What the last reading of the zone handed over has been written down.
    public func settleDrawer(_ zone: HouseholdDrawerZone) async {
        await exclusively {
            guard let position = working?.drawers[zone.rawValue]?.position else { return }
            let isWhole = workingWhole[.drawer(zone)]?.reachedEnd != false
            wholeReadings[.drawer(zone)] = isWhole ? nil : workingWhole[.drawer(zone)]
            workingWhole[.drawer(zone)] = wholeReadings[.drawer(zone)]
            commit { $0.drawers[zone.rawValue]?.position = position }
        }
    }

    /// Writes to one of the person's private zones, making it with the first record that goes in.
    public func saveDrawer(_ records: [HouseholdSealedDrawerRecord], removing names: [String], zone: HouseholdDrawerZone,
                           plan: HouseholdDrawerPlan) async -> HouseholdDrawerSaveOutcome {
        await exclusively { await saveDrawerAlone(records, removing: names, zone: zone, plan: plan) }
    }

    private func name(of zone: HouseholdDrawerZone, in zones: HouseholdOwnZoneNames) -> String {
        switch zone {
        case .drawer: return zones.drawer
        case .blocks: return zones.blocks
        }
    }

    private func fetchDrawerAlone(_ zone: HouseholdDrawerZone, plan: HouseholdDrawerPlan) async -> HouseholdDrawerChanges {
        guard Self.areWellFormed(plan.ownZones) else { return HouseholdDrawerChanges(state: .unreachable) }
        prepareDrawerState(for: plan)
        guard await accountIsUsable(ownAccess: plan.ownAccess) else { return HouseholdDrawerChanges(state: .unreachable) }
        let known = state?.drawers[zone.rawValue] ?? HouseholdCloudDrawerState()
        let name = name(of: zone, in: plan.ownZones)
        do throws(HouseholdCloudError) {
            if !known.hasBeenSeen, try await !database.ownZoneNames().contains(name) {
                try await confirmAccount()
                return HouseholdDrawerChanges(state: .absent)
            }
            let (reading, position) = try await readZone(HouseholdCloudZone(name: name), key: .drawer(zone),
                                                         position: working?.drawers[zone.rawValue]?.position,
                                                         whole: plan.needsEverything, budget: HouseholdCloudLimits.maxDrawerBytesPerReading)
            try await confirmAccount()
            commit { $0.drawers[zone.rawValue, default: HouseholdCloudDrawerState()].hasBeenSeen = true }
            working?.drawers[zone.rawValue]?.position = position
            let changed = reading.changed.map { HouseholdSealedDrawerRecord(name: $0.name, payload: $0.payload, changeTag: $0.changeTag) }
            return HouseholdDrawerChanges(state: .readable, isComplete: reading.isInOnePart,
                                          changed: changed, removedNames: reading.removed.sorted(),
                                          newestDate: Self.newestDate(of: reading.changed))
        } catch .zoneLost {
            guard await isStillTheSameAccount() else { return HouseholdDrawerChanges(state: .unreachable) }
            commit { $0.drawers[zone.rawValue]?.position = nil }
            workingWhole[.drawer(zone)] = nil
            wholeReadings[.drawer(zone)] = nil
            return HouseholdDrawerChanges(state: .gone)
        } catch {
            note(error)
            return HouseholdDrawerChanges(state: .unreachable)
        }
    }

    /// As ``prepareState(for:)``, without dropping what a shelf's reading has not settled yet.
    private func prepareDrawerState(for plan: HouseholdDrawerPlan) {
        let zones = plan.ownZones
        if state?.shelf != zones.shelf || working == nil { prepareState(for: zones, hadAShelf: Self.saysShared(plan.ownAccess)) }
        for zone in HouseholdDrawerZone.allCases {
            workingWhole[.drawer(zone)] = wholeReadings[.drawer(zone)]
            working?.drawers[zone.rawValue] = state?.drawers[zone.rawValue]
        }
    }

    private func saveDrawerAlone(_ records: [HouseholdSealedDrawerRecord], removing names: [String], zone: HouseholdDrawerZone,
                                 plan: HouseholdDrawerPlan) async -> HouseholdDrawerSaveOutcome {
        guard Self.areWellFormed(plan.ownZones) else { return HouseholdDrawerSaveOutcome(failure: .unreachable) }
        prepareDrawerState(for: plan)
        guard await accountIsUsable(ownAccess: plan.ownAccess) else { return HouseholdDrawerSaveOutcome(failure: failureNow) }
        let known = state?.drawers[zone.rawValue] ?? HouseholdCloudDrawerState()
        let name = name(of: zone, in: plan.ownZones)
        if !records.isEmpty, !known.hasBeenSeen || plan.mayMakeAgain || !drawersWithBirth.contains(name) {
            do throws(HouseholdCloudError) {
                // A zone seen before is made again only when the person said so; its birth record, which
                // Delete Everything tells its age by, is written once in each process if it is missing.
                if !known.hasBeenSeen || plan.mayMakeAgain {
                    try await makeZone(name)
                } else {
                    try await makeBirthIfNeeded(in: name)
                }
                drawersWithBirth.insert(name)
                commit { $0.drawers[zone.rawValue, default: HouseholdCloudDrawerState()].hasBeenSeen = true }
            } catch {
                return HouseholdDrawerSaveOutcome(failure: outcomeFailure(error))
            }
        }
        let saves = records.filter { Self.isRecordName($0.name) }.map {
            HouseholdCloudSave(name: $0.name, payload: $0.payload, expectedTag: $0.changeTag)
        }
        var result = await write(saves, removing: names.filter(Self.isRecordName), zone: name, parent: nil)
        if case .zoneLost = result.failure, await !isStillTheSameAccount() { result.failure = .unreachable }
        let sent = Dictionary(records.map { ($0.name, $0.payload) }, uniquingKeysWith: { first, _ in first })
        var outcome = HouseholdDrawerSaveOutcome(removedNames: result.removed, newestDate: Self.newestDate(of: result.saved))
        outcome.saved = result.saved.compactMap { saved in
            sent[saved.name].map { HouseholdSealedDrawerRecord(name: saved.name, payload: $0, changeTag: saved.changeTag) }
        }
        outcome.conflicts = result.conflicts.filter { !$0.payload.isEmpty }.map {
            HouseholdSealedDrawerRecord(name: $0.name, payload: $0.payload, changeTag: $0.changeTag)
        }
        if let failure = result.failure { outcome.failure = outcomeFailure(failure) }
        return outcome
    }
}
