// HouseholdTodayKeys.swift
// FernletHousehold
//
// Which roster statements and key wraps a catch-up passes on (household step 3a). Somebody without iCloud
// has no other way to learn who is in, or to get a key.
//
// SOMEBODY WHO IS OUT learns that they are, and nothing else. How a shelf is reached is for those who are in, and
// for nobody who has gone (`HouseholdReplica.sealingKey(for:)`), and who came since is nobody's business of theirs:
// an `added` carries a newcomer's keys and their way in. So a device that is out is handed the endings of its own
// person's times in the household, and who signed them where it has never heard of them. Somebody who leaves goes on
// telling those who are in everything: those may know it all.
//
// THE KEYS. Both sides work out the wraps by the same rule from what they hold: for each device that is in, those
// of the key this phone writes with and of the newest other one it holds. So after one swap both lists are the same,
// and nothing is sent twice. Of a key this phone cannot open itself it does not know that it is one, whatever number
// its certificate has, so nobody can crowd the real one out with rubbish.

import Foundation

extension HouseholdReplica {
    // MARK: - The roster

    /// The roster statements this device tells `partner` it holds. One that is out is not told how much happened since.
    func statementsToName(to partner: Data) -> [HouseholdItemID] {
        guard let went = whenItWent(partner) else { return roster.statements.keys.sorted() }
        return roster.statements.values.filter { $0.stamp <= went }.map(\.id).sorted()
    }

    /// When the device `partner` went, if it was in and no longer is.
    private func whenItWent(_ partner: Data) -> HouseholdStamp? {
        let theirs = roster.view.memberships.filter { $0.keys.signing == partner }
        return theirs.contains { $0.endedAt == nil } ? nil : theirs.compactMap(\.endedAt).max()
    }

    /// The roster statements to hand `partner`, which holds `ids`, as signed, the ones that end something first, so that
    /// what did not fit can only make somebody look out who is in, never the other way round; and whether any did not
    /// fit. One that is out gets only what says so.
    func statementsLacked(by ids: [HouseholdItemID], partner: Data) -> (rows: [Data], more: Bool) {
        let held = Set(ids)
        // A phone with a full roster can only make room for what counts.
        let onlyWhatCounts = held.count >= HouseholdBounds.maxRosterStatements
        let all = whenItWent(partner) == nil ? Array(roster.statements.values) : endings(of: partner, holding: held)
        let lacked = all
            .filter { !held.contains($0.id) && (!onlyWhatCounts || roster.view.validStatements.contains($0.id)) }
            .sorted { ($0.ending == nil ? 1 : 0, $0.id) < ($1.ending == nil ? 1 : 0, $1.id) }
        var rows: [Data] = []
        var bytes = 0
        for statement in lacked {
            bytes += statement.row.bytes.count
            guard bytes <= HouseholdTodayBounds.maxStatementBytes else { return (rows, true) }
            rows.append(statement.row.bytes)
        }
        return (rows, false)
    }

    /// What tells the person of the device `partner`, which is out and holds `held`, that they are: for each time they
    /// were in that it knows of, the endings by phones it knows. Where it knows none of those phones, one ending and the
    /// fewest `added` that show its signer was in; those were in while the person was.
    private func endings(of partner: Data, holding held: Set<HouseholdItemID>) -> [HouseholdStatement] {
        let view = roster.view
        let people = Set(view.memberships.filter { $0.keys.signing == partner }.map(\.member))
        let byID = Dictionary(view.memberships.map { ($0.addID, $0) }, uniquingKeysWith: { first, _ in first })
        var tell: [HouseholdItemID: HouseholdStatement] = [:]
        // R2: bounded by the roster's statements (HouseholdBounds.maxRosterStatements).
        for time in view.memberships where people.contains(time.member) && held.contains(time.addID) {
            let endings = time.endings.compactMap { roster.statements[$0] }
                .map { (ending: $0, needs: Self.additions(of: $0, notIn: held, view, byID)) }
            let plain = endings.filter { $0.needs?.isEmpty == true }
            for one in plain { tell[one.ending.id] = one.ending }
            guard plain.isEmpty, let least = endings.filter({ $0.needs != nil }).min(by: {
                ($0.needs?.count ?? 0, $0.ending.stamp) < ($1.needs?.count ?? 0, $1.ending.stamp)
            }) else { continue }
            tell[least.ending.id] = least.ending
            for id in least.needs ?? [] { tell[id] = roster.statements[id] }
        }
        return Array(tell.values)
    }

    /// The `added` statements somebody who holds `held` lacks to see that the signer of `ending` was in: the signer's own,
    /// its host's, and so on up to one they hold. Empty when they know the signer, `nil` when no line leads there.
    private static func additions(of ending: HouseholdStatement, notIn held: Set<HouseholdItemID>, _ view: HouseholdRosterView,
                                  _ byID: [HouseholdItemID: HouseholdMembership]) -> [HouseholdItemID]? {
        var next = view.memberships.filter { $0.keys.signing == ending.signer && $0.member == ending.signerMember }.map(\.addID)
        var needs: [HouseholdItemID] = []
        // R2: each pass goes one host further up, and no line is longer than the roster.
        for _ in 0 ... byID.count {
            if next.contains(where: held.contains) { return needs }
            guard let one = next.first(where: { !needs.contains($0) }), let time = byID[one] else { return nil }
            needs.append(one)
            guard let hosts = time.hostedBy else { return needs }
            next = hosts
        }
        return nil
    }

    // MARK: - The keys

    /// The key wraps to pass on, by the wrap's item: for each device that is in, in the order they came in and as far as
    /// a list goes, those of the key this phone writes with and of the newest other one it holds.
    func wrapsToPassOn() -> [HouseholdItemID: Data] {
        let keys = keysToPassOn()
        guard !keys.isEmpty else { return [:] }
        var wanted: [HouseholdItemID: HouseholdKey] = [:]
        let today = HouseholdTodayRoster(roster.view)
        // R2: bounded by maxWraps: as many devices as make that many wraps.
        for device in today.devices.prefix(HouseholdTodayBounds.maxWraps / HouseholdTodayBounds.maxWrapsPerDevice) {
            for key in keys { wanted[HouseholdKeyWrap.item(key: key.certificate.id, recipient: device.signing)] = key }
        }
        var found: [HouseholdItemID: HouseholdLastingRow] = [:]
        // R2: bounded by the rows held (HouseholdBounds.maxRowsPerPhone).
        for name in rows.keys.sorted() {
            guard let row = rows[name], row.header.kind.known == .keyWrap, let key = wanted[row.header.item],
                  row.header.state == .live, rank(row).standing == 2, row.bytes.count <= HouseholdTodayBounds.maxWrapRowBytes,
                  Self.isWrap(row, of: key) else { continue }
            if let other = found[row.header.item], trust(row, key) <= trust(other, key) { continue }
            found[row.header.item] = row
        }
        return found.mapValues(\.bytes)
    }

    /// The key new rows are sealed with, then the newest other key this phone holds: one made by somebody who saw the
    /// same people gone before any that was not.
    private func keysToPassOn() -> [HouseholdKey] {
        let write = writeKey
        let ended = roster.view.endedDigest
        let others = ring.keys.values.filter { $0.certificate.id != write?.certificate.id }.sorted { one, other in
            let mayOne = one.certificate.ended == ended, mayOther = other.certificate.ended == ended
            return mayOne != mayOther ? mayOne : one.certificate.isNewer(than: other.certificate)
        }
        return Array(((write.map { [$0] } ?? []) + others).prefix(HouseholdTodayBounds.maxWrapsPerDevice))
    }

    /// Whether a row holds this very key's certificate: the one this phone opened, so its signature need not be checked
    /// again.
    private static func isWrap(_ row: HouseholdLastingRow, of key: HouseholdKey) -> Bool {
        do {
            var reader = HouseholdByteReader(row.body)
            return try reader.readData(limit: 1024) == key.certificate.bytes
        } catch {
            return false
        }
    }

    /// Whose wrap of a key to pass on where there are several, since only the device a wrap is for can open it: this
    /// person's own first, then the key's maker's, then anybody's.
    private func trust(_ row: HouseholdLastingRow, _ key: HouseholdKey) -> Int {
        if row.author == me { return 2 }
        return row.author == key.certificate.makerMember ? 1 : 0
    }
}
