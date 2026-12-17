// HouseholdCloudTransport+Reading.swift
// CloudKitSync
//
// How the household's carrier reads: pages of one zone, this person's own shelf, and the shelves others
// share. A reading is handed over in parts when it is long, and its positions move on only once the
// core has written down what it was handed (`settle()`).

import FernletDomainModel
import FernletFoundation
import Foundation

extension HouseholdCloudTransport {
    /// What reading one zone found.
    struct ZoneReading {
        var changed: [HouseholdCloudRecord] = []
        var removed: Set<String> = []
        var isComplete = false
        var moreComing = false
        var namesInEarlierParts: [String] = []
        /// Whether a complete reading came in this one part.
        var isInOnePart = false
        /// The birth record, when this reading met it.
        var birth: HouseholdCloudRecord?
        /// Whether a whole reading reached its end without meeting a birth record.
        var lacksBirth = false
    }

    /// What one fetch reads of other people's shelves, in bytes, over all of them: each has its share.
    static let maxBytesPerFetch = 48 * 1024 * 1024
    /// What a record costs at least, whatever is in it.
    static let smallestCharge = 1024
    /// Pages of one shelf followed in one reading: a shelf of records that are no good costs a bounded
    /// number of requests a refresh.
    static let maxPagesPerReading = 32
    /// Readings in a row that may end with more to come before one shelf stops holding up the rest.
    static let maxPartialReadings = 64

    // MARK: - One zone

    /// Reads a zone from where `position` left off, or from the start. Moves `working` on only through
    /// the position it returns.
    func readZone(_ zone: HouseholdCloudZone, key: HouseholdCloudReadingKey, position: Data?, whole: Bool,
                  budget: Int) async throws(HouseholdCloudError) -> (reading: ZoneReading, position: Data?) {
        var session = workingWhole[key]
        if session == nil, whole || position == nil { session = HouseholdCloudWholeReading() }
        do throws(HouseholdCloudError) {
            return try await readPages(zone, key: key, from: position, session: session, budget: budget)
        } catch .positionExpired {
            // Too old a position, or a zone made again: from the start, as a whole reading.
            return try await readPages(zone, key: key, from: nil, session: HouseholdCloudWholeReading(), budget: budget)
        }
    }

    private func readPages(_ zone: HouseholdCloudZone, key: HouseholdCloudReadingKey, from position: Data?,
                           session given: HouseholdCloudWholeReading?,
                           budget: Int) async throws(HouseholdCloudError) -> (reading: ZoneReading, position: Data?) {
        var session = given
        var reading = ZoneReading()
        var at = session.map { $0.reachedEnd ? position : $0.position } ?? position
        let before = session?.names ?? []
        var bytes = 0
        reading.moreComing = true
        // R2: bounded by the pages of one reading.
        for _ in 0 ..< Self.maxPagesPerReading {
            guard gate.mayAsk else { throw .unreachable }
            let page = try await database.page(of: zone, since: at, namesOnly: false)
            at = page.position
            take(page, into: &reading, session: &session, bytes: &bytes)
            reading.moreComing = page.moreComing
            guard page.moreComing, bytes < budget else { break }
        }
        if var done = session {
            done.position = at
            done.reachedEnd = done.reachedEnd || !reading.moreComing
            workingWhole[key] = done
            reading.isComplete = done.reachedEnd && !reading.moreComing
            let handedOver = Set(reading.changed.map(\.name))
            // A name whose content was too large to take is there all the same.
            if reading.isComplete { reading.namesInEarlierParts = done.names.subtracting(handedOver).sorted() }
            reading.isInOnePart = reading.isComplete && before.isEmpty
            reading.lacksBirth = reading.isComplete && !done.metBirth
            // A whole reading under way keeps its own place, which a restart forgets: what is written
            // down stays where it was, so the next process begins the whole of it again.
            if !done.reachedEnd { return (reading, position) }
        }
        return (reading, at)
    }

    private func take(_ page: HouseholdCloudPage, into reading: inout ZoneReading,
                      session: inout HouseholdCloudWholeReading?, bytes: inout Int) {
        for name in page.removed where !HouseholdCloudLimits.isCarriersOwn(name) {
            reading.changed.removeAll { $0.name == name }
            bytes += Self.smallestCharge
            if reading.removed.count < HouseholdCloudLimits.maxRecordsPerShelf { reading.removed.insert(name) }
            session?.names.remove(name)
        }
        // R2: bounded by one page, which the conformer holds to its size.
        for record in page.records {
            if record.name == HouseholdCloudLimits.birthName {
                reading.birth = record
                session?.metBirth = true
                continue
            }
            // Every record costs something, what is left out of it too: a shelf full of empty ones must
            // not be read for nothing without end.
            bytes += max(Self.smallestCharge, record.payload.count + (record.photo?.count ?? 0))
            guard !HouseholdCloudLimits.isCarriersOwn(record.name) else { continue }
            let known = (session?.names.count ?? 0) < HouseholdCloudLimits.maxRecordsPerShelf
            if known { session?.names.insert(record.name) }
            guard known, reading.changed.count < 2 * HouseholdCloudLimits.maxRecordsPerShelf, !record.payload.isEmpty,
                  record.payload.count <= HouseholdCloudLimits.maxPayloadBytes else { continue }
            reading.removed.remove(record.name)
            reading.changed.append(record)
        }
    }

    /// A reading as the core is given it. Of iCloud's dates it is told only the newest.
    nonisolated static func report(_ reading: ZoneReading, member: Data) -> HouseholdShelfChanges {
        let changed = reading.changed.map {
            HouseholdSealedRecord(name: $0.name, payload: $0.payload, photo: $0.photo, changeTag: $0.changeTag)
        }
        return HouseholdShelfChanges(member: member, state: .readable, isComplete: reading.isComplete, changed: changed,
                                     removedNames: reading.removed.sorted(), moreComing: reading.moreComing,
                                     namesInEarlierParts: reading.namesInEarlierParts, newestDate: newestDate(of: reading.changed))
    }

    /// The newest date iCloud put on any of `records`; `nil` when none has one.
    nonisolated static func newestDate(of records: [HouseholdCloudRecord]) -> Date? {
        records.lazy.map(\.modifiedAt).filter { $0 > .distantPast }.max()
    }

    // MARK: - This person's own shelf

    /// Reads this person's own shelf, making it first when there has never been one, or when the person
    /// chose to share again.
    func readOwnShelf(_ plan: HouseholdTransportPlan, zones: HouseholdOwnZoneNames, mayMake: Bool) async -> HouseholdShelfChanges {
        let unreachable = HouseholdShelfChanges(member: plan.ownMember, state: .unreachable)
        // Said until the core has written down that it heard, and not again once the person has answered.
        if working?.saysGoneOnce == true, !plan.recreateOwnShelf { return gone(.deleted, member: plan.ownMember) }
        do throws(HouseholdCloudError) {
            guard let zone = try await ownZone(plan, zones: zones, mayMake: mayMake) else {
                try await confirmAccount()
                return gone(.missing, member: plan.ownMember)
            }
            try await makeShareIfNeeded(on: zone, said: plan.ownAccess)
            return try await readOwn(zone, plan: plan)
        } catch .zoneLost(let reason) {
            // Under another account the zone is not there either.
            guard await isStillTheSameAccount() else { return unreachable }
            return gone(reason, member: plan.ownMember)
        } catch {
            note(error)
            return unreachable
        }
    }

    private func gone(_ reason: HouseholdCloudLoss, member: Data) -> HouseholdShelfChanges {
        health.waiting = .shelfGone
        workingWhole[.own] = nil
        wholeReadings[.own] = nil
        // What was known of it says nothing about a zone made again under the same name.
        commit {
            $0.ownZone = nil
            $0.ownLink = nil
            $0.ownPosition = nil
            $0.birthTag = nil
            $0.birthMadeAt = nil
            $0.hasSeenShelf = true
            $0.saysGoneOnce = true
        }
        lastArranged = nil
        lastReadingSaidGone = true
        return HouseholdShelfChanges(member: member, state: .gone(reason: reason.rawValue))
    }

    /// The zone this person's shelf is in, made if it may be. `nil` when there is none and this device
    /// may not make one.
    private func ownZone(_ plan: HouseholdTransportPlan, zones: HouseholdOwnZoneNames,
                         mayMake: Bool) async throws(HouseholdCloudError) -> String? {
        if let zone = working?.ownZone { return zone }
        let names = settings.wayIn == .byLink ? [zones.shelf] + zones.movedShelves : [zones.shelf]
        let present = try await database.ownZoneNames()
        if let found = try await newestInUse(of: names, present: present) {
            // Another device of this person's made it, or this one did and forgot.
            try await confirmAccount()
            // Made again after it was gone: that device may have left every share of the household's when
            // it deleted everything, which says nothing about the others' shelves here either.
            if working?.hasSeenShelf == true, !plan.recreateOwnShelf { startGrace(anew: true) }
            commit {
                $0.ownZone = found
                $0.hasSeenShelf = true
            }
            return found
        }
        // A first shelf is made only where nobody has ever had one: this device has not seen one, and
        // the roster does not say how this person's is reached. Otherwise it is gone, and stays so
        // until the person chooses to share again.
        // A way in with no link says the shelf was never shared, and perhaps never made.
        let neverShared = plan.ownAccess == nil || HouseholdCloudWayIn(plan.ownAccess)?.link.isEmpty == true
        let isFirst = working?.hasSeenShelf != true && neverShared
        guard isFirst || plan.recreateOwnShelf, let name = names.last else { return nil }
        // Not yet: what happened to the others' shelves could not be followed, or this device is out.
        guard mayMake else { throw .unreachable }
        try await makeZone(name)
        commit {
            $0.ownZone = name
            $0.hasSeenShelf = true
            $0.saysGoneOnce = false
        }
        return name
    }

    /// The newest of a shelf's names that is there and in use. A moved shelf is in use only once it is
    /// shared, which is the last step of moving it: one still being copied into is passed over.
    private func newestInUse(of names: [String], present: Set<String>) async throws(HouseholdCloudError) -> String? {
        let there = names.filter(present.contains)
        guard settings.wayIn == .byLink, there.count > 1 else { return there.last }
        // R2: bounded by the shelf's names, at most HouseholdBounds' cap of them.
        for name in there.reversed() where name != there.first {
            if try await database.share(on: name, shape: settings.shape) != nil { return name }
        }
        return there.first
    }

    /// Makes a zone and its birth record, whose date from iCloud is the zone's age.
    func makeZone(_ name: String) async throws(HouseholdCloudError) {
        // Asked right before and once after: a zone made in somebody else's account must not be taken for
        // this person's, nor anything more be put in it.
        try await confirmAccount()
        try await database.makeOwnZone(name)
        try await confirmAccount()
        try await makeBirthIfNeeded(in: name)
        try await confirmAccount()
    }

    /// Writes the birth record if there is none. One that is there already is left as it is.
    func makeBirthIfNeeded(in zone: String) async throws(HouseholdCloudError) {
        guard gate.mayAsk else { throw .unreachable }
        let birth = HouseholdCloudSave(name: HouseholdCloudLimits.birthName, payload: Data())
        let result = try await database.save([birth], removing: [], in: zone, parent: nil)
        if result.saved.isEmpty, result.conflicts.isEmpty, let failure = result.failure { throw failure }
    }

    /// Shares the shelf if it is not shared, with nobody on it, and remembers how it is reached. Want of
    /// room for the share alone is noted and holds up nothing else: others are read as before.
    private func makeShareIfNeeded(on zone: String, said: Data?) async throws(HouseholdCloudError) {
        // Looked at again while the roster says another link than the one remembered: this person's other
        // device may have made the share again.
        let said = HouseholdCloudWayIn(said)
        let mayBeAnother = said.map { $0.zone == zone && $0.link != working?.ownLink } ?? false
        guard working?.ownLink == nil || mayBeAnother else { return }
        guard gate.mayAsk else { throw .unreachable }
        do throws(HouseholdCloudError) {
            let share: HouseholdCloudShare
            if let existing = try await database.share(on: zone, shape: settings.shape) {
                share = existing
            } else {
                // The birth record first: in the root-record shape it is what is shared.
                try await makeBirthIfNeeded(in: zone)
                try await confirmAccount()
                share = try await database.makeShare(on: zone, shape: settings.shape, openToLink: settings.wayIn == .byLink)
            }
            try await confirmAccount()
            commit { $0.ownLink = share.link }
        } catch .storageFull {
            health.waiting = .noRoomToShare
        }
    }

    /// Writes the record that says a device of this person's is using the shelf, when it takes up a zone
    /// that was there already. Whoever is deciding whether to delete the shelf after a going sees by its
    /// date that the person is back, before anything else of theirs could go up. Best effort: with a full
    /// iCloud it cannot be written, and nothing else can either.
    func notePresence(in zone: String) async {
        guard gate.mayAsk else { return }
        let presence = HouseholdCloudSave(name: HouseholdCloudLimits.presenceName, payload: Data())
        do throws(HouseholdCloudError) {
            let marks = try await database.marks(of: [presence.name], in: HouseholdCloudZone(name: zone))
            var save = presence
            save.expectedTag = marks.first?.changeTag
            _ = try await database.save([save], removing: [], in: zone, parent: parentName)
        } catch {
            note(error)
        }
    }

    private func readOwn(_ zone: String, plan: HouseholdTransportPlan) async throws(HouseholdCloudError) -> HouseholdShelfChanges {
        let whole = plan.needsEverything || plan.needsOwnShelfWhole
        let (reading, position) = try await readZone(HouseholdCloudZone(name: zone), key: .own, position: working?.ownPosition,
                                                     whole: whole, budget: HouseholdCloudLimits.maxBytesPerReading)
        if wasMadeAgain(reading) {
            // Another device of this person's deleted the shelf and shared again. This device says once
            // that the old one is gone, so the core puts everything of its own up again, and reads the
            // new one whole at the next refresh.
            try await confirmAccount()
            return gone(.deleted, member: plan.ownMember)
        }
        if let birth = reading.birth {
            commit {
                $0.birthTag = birth.changeTag
                $0.birthMadeAt = birth.createdAt
            }
        }
        working?.ownPosition = position
        return Self.report(reading, member: plan.ownMember)
    }

    /// Whether the zone this device knew has been replaced by another of the same name: its birth record
    /// is a different one, or a whole reading met none.
    private func wasMadeAgain(_ reading: ZoneReading) -> Bool {
        guard let tag = working?.birthTag, let madeAt = working?.birthMadeAt else { return false }
        guard let birth = reading.birth else { return reading.lacksBirth }
        // The date alone in the root-record shape: there, sharing again changes the record and its tag.
        return birth.createdAt != madeAt || (settings.shape == .wholeZone && birth.changeTag != tag)
    }
}
