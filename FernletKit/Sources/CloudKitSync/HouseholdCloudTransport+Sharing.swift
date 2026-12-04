// HouseholdCloudTransport+Sharing.swift
// CloudKitSync
//
// Who may read this person's shelf, and the two ways in (plan section 3). By record id, people are added
// and taken off one by one. By link, anyone who holds it may read, so taking somebody off means moving the
// shelf: a zone of the next generation with a new link, everything copied as it is, and the old zone left
// frozen for those who were shut, until it is deleted 60 days on.

import FernletDomainModel
import FernletFoundation
import Foundation

extension HouseholdCloudTransport {
    /// Arranges who may read this person's shelf: exactly the people the plan lists.
    /// Returns whether nobody can read it who is not listed.
    func arrangeAlone(_ plan: HouseholdTransportPlan) async -> Bool {
        guard let zones = plan.ownZones, Self.areWellFormed(zones), state?.shelf == zones.shelf,
              let zone = state?.ownZone, await accountIsUsable(ownAccess: plan.ownAccess) else { return false }
        do throws(HouseholdCloudError) {
            switch settings.wayIn {
            case .byRecordID: return try await arrangeReaders(plan, zone: zone)
            case .byLink: return try await arrangeLink(plan, zones: zones, zone: zone)
            }
        } catch .zoneLost {
            // Told at the next reading, which is where a shelf's going is judged.
            lastArranged = nil
        } catch {
            lastArranged = nil
            note(error)
        }
        return false
    }

    // MARK: - By record id

    private func arrangeReaders(_ plan: HouseholdTransportPlan, zone: String) async throws(HouseholdCloudError) -> Bool {
        var wanted: Set<String> = []
        var unknown = 0
        // R2: bounded by a household's people and those who went lately.
        for reader in plan.readers.prefix(HouseholdCloudLimits.maxShelves) {
            if let owner = HouseholdCloudWayIn.owner(in: reader.access) {
                if owner != account { wanted.insert(owner) }
            } else if reader.access != nil {
                unknown += 1
            }
        }
        health.readersUnknown = unknown
        // Whoever is barred is not let in by a way in that somebody else signed and that names their account.
        wanted.subtract(plan.barred.compactMap { HouseholdCloudWayIn.owner(in: $0.access) })
        if let last = lastArranged, last.readers == wanted, (0 ..< Self.arrangeAgainAfter).contains(now().timeIntervalSince(last.at)) { return true }
        // R2: bounded by the tries one call makes.
        for _ in 0 ..< HouseholdCloudLimits.maxTries {
            guard gate.mayAsk else { return false }
            do throws(HouseholdCloudError) {
                let share = try await shareOrMake(on: zone)
                try await apply(wanted: wanted, to: share, zone: zone)
                lastArranged = (wanted, now())
                return true
            } catch .changedOnServer {
                // The person's other device arranged at the same moment: look again.
                continue
            }
        }
        FernletAuditLog.log("household.cloud.readersNotArranged", context: ["tries": "\(HouseholdCloudLimits.maxTries)"])
        return false
    }

    /// The share, made again when somebody ended it outside Fernlet (iOS lets its owner do that in
    /// Settings). It then has a new link, which the next reading tells the core.
    private func shareOrMake(on zone: String) async throws(HouseholdCloudError) -> HouseholdCloudShare {
        let share: HouseholdCloudShare
        if let existing = try await database.share(on: zone, shape: settings.shape) {
            share = existing
        } else {
            try await confirmAccount()
            share = try await database.makeShare(on: zone, shape: settings.shape, openToLink: settings.wayIn == .byLink)
            try await confirmAccount()
        }
        if state?.ownLink != share.link { commit { $0.ownLink = share.link } }
        return share
    }

    private func apply(wanted: Set<String>, to share: HouseholdCloudShare, zone: String) async throws(HouseholdCloudError) {
        guard gate.mayAsk else { throw .unreachable }
        var current = share
        if current.isOpenToLink {
            // People can be added or taken off only while the link is closed, and nobody is to come in by it.
            current = try await database.changeShare(on: zone, shape: settings.shape, HouseholdCloudShareChange(openToLink: false)).share
        }
        // Somebody who may do more than read is set back to reading by being added again.
        let adding = wanted.subtracting(current.readers).union(wanted.intersection(current.writers))
        // Also while somebody's way in cannot be read: the owner is the first field of every version of it,
        // so such a one names nobody, and must not keep anybody on.
        let removing = current.readers.subtracting(wanted)
        guard !adding.isEmpty || !removing.isEmpty else {
            health.readersNotFound = 0
            return
        }
        guard gate.mayAsk else { throw .unreachable }
        // Taking off first and by itself: somebody who cannot be found must not keep anybody else on.
        if !removing.isEmpty {
            _ = try await database.changeShare(on: zone, shape: settings.shape, HouseholdCloudShareChange(removing: removing))
        }
        guard !adding.isEmpty else { return }
        let result = try await database.changeShare(on: zone, shape: settings.shape, HouseholdCloudShareChange(adding: adding))
        health.readersNotFound = result.notFound.count
        if !result.notFound.isEmpty {
            FernletAuditLog.log("household.cloud.readersNotFound", context: ["count": "\(result.notFound.count)"])
        }
    }

    // MARK: - By link

    /// Returns whether nobody can read it who is not listed: never, as long as somebody is barred, because
    /// nothing moves the shelf for a block (the plan's numbering counts goings only).
    private func arrangeLink(_ plan: HouseholdTransportPlan, zones: HouseholdOwnZoneNames,
                             zone: String) async throws(HouseholdCloudError) -> Bool {
        let share = try await shareOrMake(on: zone)
        if !share.isOpenToLink {
            _ = try await database.changeShare(on: zone, shape: settings.shape, HouseholdCloudShareChange(openToLink: true))
        }
        // Only ever forward: a device whose roster is older than the zone it is in has nowhere to move to.
        let names = [zones.shelf] + zones.movedShelves
        if plan.rotationIsDue, let next = names.last, let here = names.lastIndex(of: zone), here < names.count - 1 {
            try await move(zone, to: next)
        }
        try await deleteFormerShelves()
        return plan.barred.isEmpty
    }

    /// Moves the shelf to a zone with a link nobody who has gone holds. Every record is copied as it is:
    /// what seals it names the shelf's owner and the record, not the zone. Until all of it is across the
    /// old zone stays the one in use, and the next arranging goes on.
    private func move(_ old: String, to next: String) async throws(HouseholdCloudError) {
        let present = try await database.ownZoneNames()
        // Moved by the other device only when it got as far as sharing it: the share is made last, after
        // everything was copied. A zone without one is copied into again, over what it holds.
        let isShared = present.contains(next) ? try await database.share(on: next, shape: settings.shape) != nil : false
        let wasMovedElsewhere = isShared && state?.movingTo != next
        if !wasMovedElsewhere {
            commit { $0.movingTo = next }
            try await makeZone(next)
            try await copyShelf(from: old, to: next)
        }
        try await confirmAccount()
        let share: HouseholdCloudShare
        if let existing = try await database.share(on: next, shape: settings.shape) {
            share = existing
        } else {
            share = try await database.makeShare(on: next, shape: settings.shape, openToLink: true)
        }
        try await confirmAccount()
        let retired = now()
        commit {
            $0.ownZone = next
            $0.ownLink = share.link
            $0.ownPosition = nil
            $0.birthTag = nil
            $0.birthMadeAt = nil
            $0.movingTo = nil
            $0.saysGoneOnce = wasMovedElsewhere
            $0.formerShelves[old] = retired
        }
        wholeReadings[.own] = nil
        workingWhole[.own] = nil
        lastArranged = nil
    }

    private func copyShelf(from old: String, to next: String) async throws(HouseholdCloudError) {
        var position: Data?
        var copied: Set<String> = []
        // R2: bounded by the pages of one call; a shelf holds at most that many.
        for _ in 0 ..< HouseholdCloudLimits.maxPages {
            guard gate.mayAsk else { throw .unreachable }
            let page = try await database.page(of: HouseholdCloudZone(name: old), since: position, namesOnly: false)
            // A page may bring a record twice; one request may not name it twice.
            var newest: [String: HouseholdCloudRecord] = [:]
            for record in page.records where !HouseholdCloudLimits.isCarriersOwn(record.name) && !record.payload.isEmpty {
                newest[record.name] = record
            }
            let copies = newest.keys.sorted().compactMap { newest[$0] }
            // Copied over whatever an earlier try left there, and what was taken off since is taken off.
            let marks = try await database.marks(of: copies.map(\.name) + page.removed, in: HouseholdCloudZone(name: next))
            let tags = Dictionary(marks.map { ($0.name, $0.changeTag) }, uniquingKeysWith: { first, _ in first })
            let saves = copies.map { HouseholdCloudSave(name: $0.name, payload: $0.payload, photo: $0.photo, expectedTag: tags[$0.name]) }
            let gone = page.removed.filter { tags[$0] != nil }
            for batch in Self.batches(saves) {
                guard gate.mayAsk else { throw .unreachable }
                let result = try await database.save(batch, removing: [], in: next, parent: parentName)
                if let failure = result.failure { throw failure }
            }
            if !gone.isEmpty { _ = try await database.save([], removing: gone, in: next, parent: nil) }
            copied.formUnion(copies.map(\.name))
            position = page.position
            guard page.moreComing else {
                try await takeOffWhatIsNoLongerThere(in: next, keeping: copied)
                return
            }
        }
        throw .tooLarge
    }

    /// What an earlier try copied that the shelf no longer holds is taken off the zone it moves to.
    private func takeOffWhatIsNoLongerThere(in next: String, keeping copied: Set<String>) async throws(HouseholdCloudError) {
        var position: Data?
        var extra: [String] = []
        // R2: bounded by the pages of one call.
        for _ in 0 ..< HouseholdCloudLimits.maxPages {
            let page = try await database.page(of: HouseholdCloudZone(name: next), since: position, namesOnly: true)
            extra += page.records.map(\.name).filter { !HouseholdCloudLimits.isCarriersOwn($0) && !copied.contains($0) }
            position = page.position
            guard page.moreComing else { break }
        }
        for start in stride(from: 0, to: extra.count, by: HouseholdCloudLimits.saveBatchCount) {
            let batch = Array(extra[start ..< min(start + HouseholdCloudLimits.saveBatchCount, extra.count)])
            _ = try await database.save([], removing: batch, in: next, parent: nil)
        }
    }

    /// Deletes the zones the shelf was moved out of 60 days ago or more.
    private func deleteFormerShelves() async throws(HouseholdCloudError) {
        let due = (state?.formerShelves ?? [:]).filter { now().timeIntervalSince($0.value) >= HouseholdCloudLimits.formerShelfKeep }
        for name in due.keys.sorted() where name != state?.ownZone {
            try await confirmAccount()
            try await database.deleteOwnZone(name)
            commit { $0.formerShelves[name] = nil }
        }
    }

    // MARK: - For joining

    /// Makes this person's shelf, empty and shared with nobody yet, and returns how it is reached, for the
    /// hand-over when they join (plan section 4, step 4). `nil` with no iCloud or no network: joining goes
    /// on without it, and the way in follows as a `link` statement once there is one.
    ///
    /// A shelf of the same name that is there already is used: it is the person's own, left for its 30
    /// days or made by their other device.
    public func prepareShelf(_ zones: HouseholdOwnZoneNames) async -> Data? {
        await exclusively {
            guard Self.areWellFormed(zones) else { return nil }
            health = HouseholdCloudHealth()
            prepareState(for: zones)
            guard await accountIsUsable(ownAccess: nil), let account else { return nil }
            let names = settings.wayIn == .byLink ? [zones.shelf] + zones.movedShelves : [zones.shelf]
            guard let name = names.last else { return nil }
            do throws(HouseholdCloudError) {
                return try await prepare(name, names: names, account: account)
            } catch {
                note(error)
                // Not shared yet, or not even made: the person is let into the others' shelves by their
                // record id all the same, and theirs is made and shared at a later refresh (plan section 4).
                guard await isStillTheSameAccount() else { return nil }
                return HouseholdCloudWayIn(owner: account, zone: name, link: "")?.bytes
            }
        }
    }

    /// Makes or takes up the shelf for joining, and shares it.
    private func prepare(_ name: String, names: [String], account: String) async throws(HouseholdCloudError) -> Data? {
        let present = try await database.ownZoneNames()
        // A shelf that is there already is this person's, left for its 30 days or made by their other
        // device: whoever decides on deleting it is told that the person is back.
        let older = names.dropLast().last(where: present.contains)
        let wasThere = present.contains(name) || older != nil
        if !present.contains(name), let older {
            // By link: what the person's earlier shelf holds goes to the newest one, as a move would take it.
            commit { $0.ownZone = older }
            try await move(older, to: name)
        } else {
            try await makeZone(name)
        }
        // The zone must be this device's own before the share on it is remembered.
        commit {
            $0.ownZone = name
            $0.hasSeenShelf = true
            $0.saysGoneOnce = false
        }
        var link = ""
        do throws(HouseholdCloudError) {
            link = try await shareOrMake(on: name).link
        } catch .storageFull {
            health.waiting = .noRoomToShare
        }
        if wasThere { await notePresence(in: name) }
        return HouseholdCloudWayIn(owner: account, zone: name, link: link)?.bytes
    }

    /// Whether the account holds a household zone already, asked only when somebody taps to found or to
    /// join one (plan section 18, U1 and U3). `nil` when it cannot be told.
    public func accountHoldsAShelf() async -> Bool? {
        await exclusively {
            gate.begin()
            guard gate.mayAsk, case .available = await database.account() else { return nil }
            do throws(HouseholdCloudError) {
                return try await database.ownZoneNames().contains {
                    HouseholdCloudLimits.isZoneName($0, prefix: HouseholdCloudLimits.shelfPrefix)
                }
            } catch {
                note(error)
                return nil
            }
        }
    }
}
