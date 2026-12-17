import FernletDomainModel
import Foundation
@testable import FernletHousehold

/// An in-memory stand-in for whatever carries household records between phones: one shelf a member,
/// written only by its owner, read by whoever the owner last listed. It can be made to fail in the
/// ways nobody has yet proved or disproved about iCloud, so the core is tested against each:
/// a shelf that vanishes when a second person joins it, a shelf deleted outright, every share gone
/// at once, records delivered twice or late, shelves that cannot be reached, and full storage.
actor HouseholdFakeCloud {
    /// One member's shelf.
    private struct Shelf {
        var exists = true
        var everExisted = true
        var records: [String: HouseholdSealedRecord] = [:]
        var changedAt: [String: Int] = [:]
        var removedAt: [String: Int] = [:]
        var version = 0
        var tagCounter = 0
        var readers: Set<Data> = []
        var formerReaders: Set<Data> = []
        /// How the shelf is reached. `nil` means any way in works (a shelf never made again); a
        /// shelf that was made again is reached only by its new way in.
        var access: Data?
        /// Superseded copies, for late delivery.
        var history: [HouseholdSealedRecord] = []
    }

    private var shelves: [Data: Shelf] = [:]
    /// How far each client has read each shelf: client, then shelf owner.
    private var cursors: [String: [Data: Int]] = [:]

    // Failure switches.
    /// Shelves no client can reach (a network error: means nothing).
    var unreachable: Set<Data> = []
    /// Clients that cannot reach anything.
    var offlineClients: Set<String> = []
    /// Members whose storage is full.
    var fullStorage: Set<Data> = []
    /// When set, a shelf disappears from its owner the moment a second reader is listed.
    var vanishesOnSecondReader = false
    /// When set, every changed record is delivered twice.
    var deliversTwice = false
    /// When set, a superseded copy of each changed record is delivered after the current one.
    var deliversLate = false
    /// Record names never delivered to anyone but their owner (loss).
    var lostNames: Set<String> = []
    /// Fraction of changed records dropped from a delivery and delivered on a later reading instead.
    var dropEveryNth = 0
    private var deliveryCounter = 0
    /// Shelves one client cannot reach for a while (a share not accepted yet, one zone's error:
    /// means nothing), by client.
    var blocked: [String: Set<Data>] = [:]
    /// Record names held back from everyone but their owner until the set is cleared: they arrive
    /// on a later reading.
    var delayedNames: Set<String> = []
    /// Clients whose reading of their own shelf shows nothing new for a while, as when the person's
    /// other phone saves between this phone's reading and its save.
    var staleOwnClients: Set<String> = []
    /// Every record any save ever stored, in order, shelves that were later deleted included.
    private var log: [(shelf: Data, record: HouseholdSealedRecord)] = []
    /// How many saves stored or removed something, by shelf owner.
    private var writes: [Data: Int] = [:]

    /// Gives `member`'s shelf a way in, as iCloud does once it is shared.
    func setAccess(_ member: Data, _ access: Data) { shelves[member, default: Shelf()].access = access }
    func setUnreachable(_ members: Set<Data>) { unreachable = members }
    func setOffline(_ client: String, _ offline: Bool) {
        if offline { offlineClients.insert(client) } else { offlineClients.remove(client) }
    }
    func setFullStorage(_ member: Data, _ full: Bool) {
        if full { fullStorage.insert(member) } else { fullStorage.remove(member) }
    }
    func setVanishesOnSecondReader(_ value: Bool) { vanishesOnSecondReader = value }
    func setDeliversTwice(_ value: Bool) { deliversTwice = value }
    func setDeliversLate(_ value: Bool) { deliversLate = value }
    func setDropEveryNth(_ value: Int) { dropEveryNth = value }
    func setLost(_ names: Set<String>) { lostNames = names }
    func setBlocked(_ client: String, from members: Set<Data>) { blocked[client] = members }
    func setDelayed(_ names: Set<String>) { delayedNames = names }
    func setStaleOwnReads(_ client: String, _ stale: Bool) {
        if stale { staleOwnClients.insert(client) } else { staleOwnClients.remove(client) }
    }

    /// Takes one member off one shelf, until that shelf's owner next lists them again.
    func revoke(_ member: Data, from owner: Data) {
        if shelves[owner]?.readers.remove(member) != nil {
            shelves[owner]?.formerReaders.insert(member)
        }
    }

    /// Deletes a member's shelf outright, as a zone delete or a purge would.
    func deleteShelf(_ member: Data) {
        shelves[member]?.exists = false
        shelves[member]?.records = [:]
    }

    /// Takes one member off every shelf at once.
    func revokeEverywhere(_ member: Data) {
        for owner in shelves.keys where owner != member {
            if shelves[owner]?.readers.remove(member) != nil {
                shelves[owner]?.formerReaders.insert(member)
            }
        }
    }

    /// What a shelf holds, for assertions.
    func recordNames(on member: Data) -> Set<String> {
        Set((shelves[member]?.records ?? [:]).keys)
    }

    func shelfExists(_ member: Data) -> Bool { shelves[member]?.exists ?? false }

    func readers(of member: Data) -> Set<Data> { shelves[member]?.readers ?? [] }

    /// Every sealed payload the cloud has ever held, for "the carrier sees nothing" assertions.
    func everyPayload() -> [HouseholdSealedRecord] {
        shelves.values.flatMap { Array($0.records.values) + $0.history }
    }

    /// Every record any save ever stored, including on shelves that were deleted since.
    func everythingEverSaved() -> [HouseholdSealedRecord] { log.map(\.record) }

    /// The same, with the shelf each record was saved to.
    func everythingEverSavedByShelf() -> [(shelf: Data, record: HouseholdSealedRecord)] { log }

    /// The record a shelf holds under a name, for building tampered copies.
    func record(named name: String, on member: Data) -> HouseholdSealedRecord? {
        shelves[member]?.records[name]
    }

    /// Everything a shelf holds.
    func records(on member: Data) -> [HouseholdSealedRecord] {
        Array((shelves[member]?.records ?? [:]).values)
    }

    /// How many times a shelf has been written to (a save that stored or removed something).
    func writeCount(_ member: Data) -> Int { writes[member] ?? 0 }

    /// The shelf owners that hold a record under this name.
    func shelvesHolding(_ name: String) -> Set<Data> {
        Set(shelves.filter { $0.value.exists && $0.value.records[name] != nil }.keys)
    }

    // MARK: - The carrier's two calls

    func fetch(_ plan: HouseholdTransportPlan, client: String) -> HouseholdFetchResult {
        let me = plan.ownMember
        guard !offlineClients.contains(client) else {
            return HouseholdFetchResult(own: HouseholdShelfChanges(member: me, state: .unreachable),
                                        others: plan.shelves.map { HouseholdShelfChanges(member: $0.member, state: .unreachable) })
        }
        makeOrDeleteOwnShelf(plan)
        let own = read(shelf: me, by: me, client: client, everything: plan.needsEverything || plan.needsOwnShelfWhole)
        let cannotReach = blocked[client] ?? []
        let others = plan.shelves.map { peer in
            cannotReach.contains(peer.member)
                ? HouseholdShelfChanges(member: peer.member, state: .unreachable)
                : read(shelf: peer.member, by: me, client: client, everything: plan.needsEverything, access: peer.access)
        }
        return HouseholdFetchResult(own: own, others: others, ownAccess: shelves[me]?.access)
    }

    /// How often each client arranged the readers of its person's shelf, and with whom last.
    private(set) var arrangements: [String: [Set<Data>]] = [:]

    private func makeOrDeleteOwnShelf(_ plan: HouseholdTransportPlan) {
        let me = plan.ownMember
        if plan.deleteOwnShelf, shelves[me]?.exists == true {
            deleteShelf(me)
            return
        }
        if shelves[me] == nil {
            shelves[me] = Shelf()
        } else if shelves[me]?.exists == false, plan.recreateOwnShelf {
            var fresh = Shelf()
            fresh.version = (shelves[me]?.version ?? 0) + 1
            fresh.tagCounter = shelves[me]?.tagCounter ?? 0
            fresh.access = Data("remade-\(fresh.version)".utf8)
            shelves[me] = fresh
            for client in cursors.keys { cursors[client]?[me] = nil }
        }
    }

    @discardableResult
    func arrange(_ plan: HouseholdTransportPlan, client: String) -> Bool {
        let me = plan.ownMember
        guard !offlineClients.contains(client), var shelf = shelves[me], shelf.exists else { return false }
        let wanted = Set(plan.readers.map(\.member))
        arrangements[client, default: []].append(wanted)
        shelf.formerReaders.formUnion(shelf.readers.subtracting(wanted))
        let grewToTwo = wanted.count >= 2 && shelf.readers.count < 2
        shelf.readers = wanted
        shelf.formerReaders.subtract(wanted)
        shelves[me] = shelf
        if vanishesOnSecondReader, grewToTwo {
            deleteShelf(me)
        }
        return true
    }

    private func read(shelf owner: Data, by reader: Data, client: String, everything: Bool,
                      access: Data? = nil) -> HouseholdShelfChanges {
        guard !unreachable.contains(owner) else { return HouseholdShelfChanges(member: owner, state: .unreachable) }
        guard let shelf = shelves[owner] else { return HouseholdShelfChanges(member: owner, state: .unreachable) }
        guard shelf.exists else { return HouseholdShelfChanges(member: owner, state: .gone(reason: "zone")) }
        // A shelf made again is reached only by its new way in: the old one leads nowhere.
        if owner != reader, let current = shelf.access, current != access {
            return HouseholdShelfChanges(member: owner, state: .gone(reason: "old link"))
        }
        if owner != reader, !shelf.readers.contains(reader) {
            let state: HouseholdShelfState = shelf.formerReaders.contains(reader) ? .gone(reason: "share") : .unreachable
            return HouseholdShelfChanges(member: owner, state: state)
        }
        if owner == reader, staleOwnClients.contains(client) {
            return HouseholdShelfChanges(member: owner, state: .readable)
        }
        let since = everything ? -1 : (cursors[client]?[owner] ?? -1)
        var changed: [HouseholdSealedRecord] = []
        var held = false
        for name in shelf.records.keys.sorted() where (shelf.changedAt[name] ?? 0) > since {
            guard let record = shelf.records[name] else { continue }
            if owner != reader, lostNames.contains(name) { continue }
            if owner != reader, delayedNames.contains(name) {
                held = true
                continue
            }
            deliveryCounter += 1
            if dropEveryNth > 0, deliveryCounter % dropEveryNth == 0 {
                held = true
                continue
            }
            changed.append(record)
            if deliversTwice { changed.append(record) }
        }
        if deliversLate {
            changed.append(contentsOf: shelf.history.filter { shelf.records[$0.name] != nil })
        }
        let removed = shelf.removedAt.filter { $0.value > since }.map(\.key).sorted()
        if !held {
            cursors[client, default: [:]][owner] = shelf.version
        }
        return HouseholdShelfChanges(member: owner, state: .readable, isComplete: everything && !held,
                                     changed: changed, removedNames: everything ? [] : removed, moreComing: held)
    }

    func save(_ records: [HouseholdSealedRecord], removing names: [String], member: Data, client: String) -> HouseholdSaveOutcome {
        guard !offlineClients.contains(client), !unreachable.contains(member) else {
            return HouseholdSaveOutcome(failure: .unreachable)
        }
        guard var shelf = shelves[member], shelf.exists else { return HouseholdSaveOutcome(failure: .shelfGone) }
        var outcome = HouseholdSaveOutcome()
        if fullStorage.contains(member), !records.isEmpty {
            outcome.failure = .storageFull
        } else {
            for record in records {
                if let current = shelf.records[record.name], current.changeTag != record.changeTag {
                    outcome.conflicts.append(current)
                    continue
                }
                if shelf.records[record.name] == nil, record.changeTag != nil {
                    // The copy this save meant to replace is no longer there.
                    continue
                }
                if let old = shelf.records[record.name] { shelf.history.append(old) }
                shelf.version += 1
                shelf.tagCounter += 1
                var stored = record
                stored.changeTag = "t\(shelf.tagCounter)"
                shelf.records[record.name] = stored
                shelf.changedAt[record.name] = shelf.version
                shelf.removedAt[record.name] = nil
                outcome.saved.append(stored)
                log.append((member, stored))
            }
        }
        for name in names where shelf.records[name] != nil {
            shelf.version += 1
            shelf.records[name] = nil
            shelf.changedAt[name] = nil
            shelf.removedAt[name] = shelf.version
            outcome.removedNames.append(name)
        }
        shelves[member] = shelf
        if !outcome.saved.isEmpty || !outcome.removedNames.isEmpty { writes[member, default: 0] += 1 }
        return outcome
    }
}

/// One phone's connection to the fake cloud.
struct HouseholdFakeTransport: HouseholdTransporting {
    let cloud: HouseholdFakeCloud
    let member: Data
    /// Names this phone to the cloud, so two phones of one person keep separate reading positions.
    let client: String

    func fetch(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
        await cloud.fetch(plan, client: client)
    }

    func arrange(_ plan: HouseholdTransportPlan) async -> Bool {
        await cloud.arrange(plan, client: client)
    }

    func save(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome {
        await cloud.save(records, removing: names, member: member, client: client)
    }
}
