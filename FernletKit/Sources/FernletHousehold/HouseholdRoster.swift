// HouseholdRoster.swift
// FernletHousehold
//
// Who is in a household: a set of signed statements and one way to read it that gives every phone
// the same answer whatever order the statements arrived in (the household plan, section 2, "Roster":
// "Each `added` has its own id; `left` and `takenOut` end one `added`. A person is in while any of
// their `added` is not ended, so coming back is a new `added` with the same member id").
//
// WHICH STATEMENTS COUNT. Stamps are the writer's own claim, and a phone that is out still holds its
// signing key and can write any stamp. So nothing here trusts a stamp to say what came first:
//
//   1. A statement counts when the phone that signed it was validly added, and either that `added`
//      has not been ended, or an ending of it names the statement as honoured.
//   2. A phone may always end its own `added` (`left`). Its own list of what stays honoured is used
//      only until another phone has ended the same `added` too. From then on only other phones'
//      lists decide, so a phone that left cannot sign a second `left` that honours something new.
//      A phone that learns of a `left` therefore countersigns it with a `takenOut` of its own.
//   3. Two people who take each other out, each before seeing the other's statement, cannot be told
//      apart from one retaliating later. Both stand and both are out; anyone left can add either
//      again. Letting either cancel the other would let a person who was taken out put themselves
//      back by signing one more statement, the one outcome that must not happen. Each keeps the
//      list it was written with, so what neither honours does not count: that can put out people
//      one of them added, which is mended by adding them again, and can never let anyone in.
//      Once a third phone has countersigned a removal, a later statement by the removed phone no
//      longer blocks anything: it simply does not count. Every phone countersigns at once.
//   4. An ending that would cancel the `added` of its own signer defeats itself and does not count.
//   5. A person's id is a digest of the first phone they joined with, so that phone may always be
//      put in under it. Any other phone under that id counts only if one of the person's own phones
//      hosted it, or its `added` names an ending of every other phone of theirs that counts. An id
//      of a statement is a digest of it, so only endings that already existed can be named: no
//      stamp is trusted to say the person had gone first. Anyone may add a person who has gone
//      again under their old id (a new phone, coming back); that is the plan's rule, and it means
//      a member id is not proof of who holds the phone once its owner has been taken out.

import FernletCrypto
import Foundation

/// One valid `added` (or the founding), and when it ended if it has.
public nonisolated struct HouseholdMembership: Hashable, Sendable {
    /// The id of the statement that put the phone in.
    public let addID: HouseholdItemID
    /// The person.
    public let member: HouseholdMemberID
    /// The phone.
    public let keys: HouseholdDeviceKeys
    /// How to reach the person's shelf, as that statement gave it.
    public let access: Data?
    /// When the phone was put in.
    public let addedAt: HouseholdStamp
    /// The earliest valid statement that ended it, or `nil` while the phone is in.
    public let endedAt: HouseholdStamp?
    /// The latest valid statement that ended it.
    public let lastEndedAt: HouseholdStamp?
    /// The ids of the valid statements that ended it, in id order.
    public let endings: [HouseholdItemID]
    /// The members, other than the phone's own, whose phones have validly ended it. Until two have,
    /// a later statement by the ended phone could still pass for one written at the same moment,
    /// so another member's phone countersigns.
    public let endedBy: Set<HouseholdMemberID>
}

/// A member's newest valid `link` statement.
nonisolated struct HouseholdLink: Equatable, Sendable {
    /// When it was signed.
    let stamp: HouseholdStamp
    /// How to reach the member's shelf.
    let access: Data
}

/// The roster as every phone reads it from the statements it holds.
public nonisolated struct HouseholdRosterView: Equatable, Sendable {
    /// Every valid `added`, current or ended.
    public let memberships: [HouseholdMembership]
    /// The ids of the statements that count.
    public let validStatements: Set<HouseholdItemID>
    /// The newest valid `link` of each member, and when it was signed.
    let links: [HouseholdMemberID: HouseholdLink]
    /// A digest of the ids of every `added` that has ended. A key's certificate carries the one its
    /// maker saw; the two match only while nobody has gone since the key was made.
    public let endedDigest: Data

    /// A roster nobody is in.
    public static let empty = HouseholdRosterView(memberships: [], validStatements: [], links: [:],
                                                  endedDigest: HouseholdRosterView.digest(ofEnded: []))

    /// The digest of a set of ended `added` ids.
    static func digest(ofEnded ids: [HouseholdItemID]) -> Data {
        let purpose = FernletCryptoPurpose.Hash.householdKeyCommitmentV1
        return HouseholdDigest.full(purpose, [Data([0x03])] + ids.sorted().map(\.bytes))
    }

    /// The people who are in, in id order.
    public var currentMembers: [HouseholdMemberID] {
        Set(memberships.filter { $0.endedAt == nil }.map(\.member)).sorted()
    }

    /// The phones that are in, in key order.
    public var currentDevices: [HouseholdDeviceKeys] {
        memberships.filter { $0.endedAt == nil }.map(\.keys)
            .sorted { $0.signing.lexicographicallyPrecedes($1.signing) }
    }

    /// Everyone who has ever been in, in id order.
    public var everMembers: [HouseholdMemberID] {
        Set(memberships.map(\.member)).sorted()
    }

    /// Whether the person is in.
    public func isCurrent(_ member: HouseholdMemberID) -> Bool {
        memberships.contains { $0.member == member && $0.endedAt == nil }
    }

    /// Whether the phone is in.
    public func isCurrent(device: Data) -> Bool {
        memberships.contains { $0.keys.signing == device && $0.endedAt == nil }
    }

    /// Whether the phone is in as this person's phone.
    public func isCurrent(device: Data, of member: HouseholdMemberID) -> Bool {
        memberships.contains { $0.keys.signing == device && $0.member == member && $0.endedAt == nil }
    }

    /// The member's phones that are in.
    public func currentDevices(of member: HouseholdMemberID) -> [HouseholdDeviceKeys] {
        memberships.filter { $0.member == member && $0.endedAt == nil }.map(\.keys)
    }

    /// Whether a row signed by `device` for `member` at `stamp` falls inside a time that phone was
    /// in: any time while it is in, and up to the stamp of the statement that ended it otherwise.
    public func accepts(device: Data, member: HouseholdMemberID, stamp: HouseholdStamp) -> Bool {
        memberships.contains { membership in
            guard membership.keys.signing == device, membership.member == member else { return false }
            guard let endedAt = membership.endedAt else { return true }
            return stamp <= endedAt
        }
    }

    /// When the person went, if they are out: the latest statement that ended any phone of theirs.
    public func lastEnd(of member: HouseholdMemberID) -> HouseholdStamp? {
        guard !isCurrent(member) else { return nil }
        return memberships.filter { $0.member == member }.compactMap(\.lastEndedAt).max()
    }

    /// How to reach the member's shelf: whichever is newest of their valid `link` statements and
    /// the `added` statements that gave one.
    public func access(for member: HouseholdMemberID) -> Data? {
        let withAccess = memberships.filter { $0.member == member && $0.access != nil }
        let newestAdd = withAccess.max { $0.addedAt < $1.addedAt }
        guard let link = links[member] else { return newestAdd?.access }
        guard let newestAdd, newestAdd.addedAt > link.stamp else { return link.access }
        return newestAdd.access
    }
}

/// A household's roster statements, and the view they give.
public nonisolated struct HouseholdRoster: Equatable, Sendable {
    /// The household.
    public let household: HouseholdID
    /// Every well-formed statement held, by id.
    public private(set) var statements: [HouseholdItemID: HouseholdStatement] = [:]
    /// The roster as read from ``statements``.
    public private(set) var view: HouseholdRosterView = .empty

    /// An empty roster for a household.
    public init(household: HouseholdID) {
        self.household = household
    }

    /// Adds statements and reads the roster again. Returns how many were new. A statement for
    /// another household is left out. When the roster is full, statements that do not count are
    /// dropped to make room, so junk cannot keep a real statement out.
    @discardableResult
    public mutating func insert(_ incoming: [HouseholdStatement]) -> Int {
        var added = 0
        for statement in incoming.prefix(HouseholdBounds.maxRosterStatements) {
            guard statement.row.header.household == household, statements[statement.id] == nil else { continue }
            if statements.count >= HouseholdBounds.maxRosterStatements { dropWhatDoesNotCount() }
            guard statements.count < HouseholdBounds.maxRosterStatements else { continue }
            statements[statement.id] = statement
            added += 1
        }
        if added > 0 {
            view = HouseholdRosterEvaluator(statements: statements).view()
        }
        return added
    }

    private mutating func dropWhatDoesNotCount() {
        let counting = HouseholdRosterEvaluator(statements: statements).view().validStatements
        statements = statements.filter { counting.contains($0.key) }
    }

    /// What a `left` or `takenOut` of a phone names as honoured: the valid statements that phone
    /// signed. Statements that put people in or out come first, then the newest `link` (older links
    /// say nothing any more), so the list never fails for length on what matters.
    public func honoredStatements(signedBy device: Data, alsoHonoring extra: [HouseholdItemID] = []) -> [HouseholdItemID] {
        let valid = statements.values.filter { $0.signer == device && view.validStatements.contains($0.id) }
        var links: [HouseholdStatement] = []
        var others: [HouseholdItemID] = extra
        for statement in valid {
            if case .link = statement.content { links.append(statement) } else { others.append(statement.id) }
        }
        var out = Array(others.sorted().prefix(HouseholdBounds.maxHonoredStatements - 1))
        if let newest = links.max(by: { $0.stamp < $1.stamp }) { out.append(newest.id) }
        return out
    }

    /// The memberships of a person that have not ended.
    public func openMemberships(of member: HouseholdMemberID) -> [HouseholdMembership] {
        view.memberships.filter { $0.member == member && $0.endedAt == nil }
    }
}

/// Reads a set of statements into a roster view. Pure, bounded, and the same on every phone.
nonisolated struct HouseholdRosterEvaluator {
    /// Where a statement stands while the roster is being read.
    private enum Standing {
        case open
        case counts
        case cancelled
    }

    private let ordered: [HouseholdStatement]
    private var standing: [Standing]
    private var additionsByDevice: [Data: [Int]] = [:]
    private var additionsByMember: [HouseholdMemberID: [Int]] = [:]
    private var endingsByTarget: [HouseholdItemID: [Int]] = [:]
    private var indexByID: [HouseholdItemID: Int] = [:]

    init(statements: [HouseholdItemID: HouseholdStatement]) {
        ordered = statements.values.sorted { $0.id < $1.id }
        standing = Array(repeating: .open, count: ordered.count)
        for (index, statement) in ordered.enumerated() {
            indexByID[statement.id] = index
            if let addition = statement.addition {
                additionsByDevice[addition.keys.signing, default: []].append(index)
                additionsByMember[addition.member, default: []].append(index)
            }
            if let ending = statement.ending {
                endingsByTarget[ending.target, default: []].append(index)
            }
        }
    }

    /// The roster these statements give.
    func view() -> HouseholdRosterView {
        var work = self
        work.settle()
        return work.makeView()
    }

    /// Decides every statement. Each round either decides at least one statement or ends, so the
    /// rounds are bounded by the number of statements.
    private mutating func settle() {
        // R2: bounded by two rounds a statement, with a named floor.
        for _ in 0 ..< ordered.count * 2 + 4 {
            if decideRound() { continue }
            guard standing.contains(.open) else { return }
            resolveStall()
        }
        for index in standing.indices where standing[index] == .open {
            standing[index] = .cancelled
        }
    }

    /// One pass over the open statements. Returns whether any was decided.
    private mutating func decideRound() -> Bool {
        var changed = false
        for index in ordered.indices where standing[index] == .open {
            let decided = decide(index)
            if decided != .open {
                standing[index] = decided
                changed = true
            }
        }
        return changed
    }

    private func decide(_ index: Int) -> Standing {
        let statement = ordered[index]
        if case .founded = statement.content { return .counts }
        if let target = targetAddition(of: index), let addition = ordered[target].addition {
            if case .left = statement.content, addition.member != statement.signerMember { return .cancelled }
            if isOwnEnding(index, of: target) { return standing[target] }
        }
        let consent = memberConsent(index)
        if consent == .cancelled { return .cancelled }
        let own = ownAdditions(of: statement)
        guard !own.isEmpty else { return .cancelled }
        if own.contains(where: { supports($0, statement.id) }) { return consent }
        if own.allSatisfy({ rulesOut($0, statement.id) }) { return .cancelled }
        return .open
    }

    /// The additions that put the statement's signer in, as the person it signs for.
    private func ownAdditions(of statement: HouseholdStatement) -> [Int] {
        (additionsByDevice[statement.signer] ?? []).filter { ordered[$0].addition?.member == statement.signerMember }
    }

    /// The `added` an ending ends, when this phone holds it.
    private func targetAddition(of index: Int) -> Int? {
        guard let ending = ordered[index].ending, let target = indexByID[ending.target],
              ordered[target].addition != nil else { return nil }
        return target
    }

    /// Whether the ending at `index` was signed by the very phone it ends.
    private func isOwnEnding(_ index: Int, of target: Int) -> Bool {
        guard let addition = ordered[target].addition else { return false }
        return addition.keys.signing == ordered[index].signer && addition.member == ordered[index].signerMember
    }

    /// The endings of an `added`: those its own phone signed (which count when it does), and those
    /// by other phones that have not been cancelled.
    private func endings(of addition: Int) -> (own: [Int], others: [Int]) {
        var own: [Int] = []
        var others: [Int] = []
        for ending in endingsByTarget[ordered[addition].id] ?? [] {
            if isOwnEnding(ending, of: addition) {
                own.append(ending)
            } else if standing[ending] != .cancelled {
                others.append(ending)
            }
        }
        return (own, others)
    }

    private func honors(_ ending: Int, _ id: HouseholdItemID) -> Bool {
        ordered[ending].ending?.honored.contains(id) ?? false
    }

    /// Whether the signer's `added` at `addition` lets the statement count, however the endings
    /// still open turn out.
    private func supports(_ addition: Int, _ id: HouseholdItemID) -> Bool {
        guard standing[addition] == .counts else { return false }
        let (own, others) = endings(of: addition)
        let ownAllow = own.isEmpty || own.contains { honors($0, id) }
        if others.isEmpty { return ownAllow }
        if others.contains(where: { standing[$0] == .counts && honors($0, id) }) { return true }
        return ownAllow && others.allSatisfy { honors($0, id) }
    }

    /// Whether the signer's `added` at `addition` can no longer let the statement count.
    private func rulesOut(_ addition: Int, _ id: HouseholdItemID) -> Bool {
        if standing[addition] == .cancelled { return true }
        guard standing[addition] == .counts else { return false }
        let (own, others) = endings(of: addition)
        let ownAllow = own.isEmpty || own.contains { honors($0, id) }
        if others.isEmpty { return !ownAllow }
        guard !others.contains(where: { honors($0, id) }) else { return false }
        return !ownAllow || others.contains { standing[$0] == .counts }
    }

    /// Rule 5: whether an `added` may put a phone in under this member id.
    private func memberConsent(_ index: Int) -> Standing {
        let statement = ordered[index]
        guard case .added(let member, let keys, _, let after) = statement.content else { return .counts }
        if statement.signerMember == member || member == HouseholdMemberID(firstPhone: keys.signing) { return .counts }
        let descendants = phonesHosted(from: index, member: member)
        var result = Standing.counts
        for other in additionsByMember[member] ?? [] where other != index && !descendants.contains(other) {
            if standing[other] == .cancelled { continue }
            let named = (endingsByTarget[ordered[other].id] ?? []).filter { after.contains(ordered[$0].id) }
            if standing[other] == .counts, named.contains(where: { standing[$0] == .counts }) { continue }
            if standing[other] == .open || named.contains(where: { standing[$0] == .open }) {
                result = .open
                continue
            }
            return .cancelled
        }
        return result
    }

    /// The person's phones that were put in by the phone the `added` at `index` adds, or by phones
    /// those put in: they stand or fall with it, so it does not wait for them.
    private func phonesHosted(from index: Int, member: HouseholdMemberID) -> Set<Int> {
        guard let root = ordered[index].addition else { return [] }
        var hosts: Set<Data> = [root.keys.signing]
        var found = Set<Int>()
        let candidates = (additionsByMember[member] ?? []).filter { $0 != index && ordered[$0].signerMember == member }
        // R2: each pass finds at least one more phone or stops; bounded by the candidates.
        for _ in 0 ..< candidates.count {
            let next = candidates.filter { !found.contains($0) && hosts.contains(ordered[$0].signer) }
            guard !next.isEmpty else { break }
            for candidate in next {
                found.insert(candidate)
                if let keys = ordered[candidate].addition?.keys { hosts.insert(keys.signing) }
            }
        }
        return found
    }

    /// Nothing more can be decided one statement at a time. Endings that block each other in a ring
    /// (two people taking each other out) all stand, each with the list it was written with: a
    /// statement neither list honours does not count, because failing towards "out" can be mended in
    /// person and failing towards "in" cannot be taken back. Otherwise endings that
    /// defeat their own signer are cancelled and reading goes on; if there are none, what is left
    /// cannot count.
    private mutating func resolveStall() {
        let openEndings = ordered.indices.filter { index in
            guard standing[index] == .open, let target = targetAddition(of: index) else { return false }
            return !isOwnEnding(index, of: target)
        }
        let ringed = openEndings.filter { isInRing($0, among: openEndings) }
        if !ringed.isEmpty {
            for index in ringed {
                standing[index] = .counts
            }
            return
        }
        let defeated = openEndings.filter { defeatsItsSigner($0) }
        let toCancel = defeated.isEmpty ? ordered.indices.filter { standing[$0] == .open } : defeated
        for index in toCancel {
            standing[index] = .cancelled
        }
    }

    /// The open endings that `blocker` keeps from counting: those signed by the phone `blocker`
    /// ends, and not honoured by it.
    private func blocked(by blocker: Int, among openEndings: [Int]) -> [Int] {
        guard let target = targetAddition(of: blocker), let addition = ordered[target].addition else { return [] }
        return openEndings.filter { candidate in
            candidate != blocker && ordered[candidate].signer == addition.keys.signing
                && ordered[candidate].signerMember == addition.member && !honors(blocker, ordered[candidate].id)
        }
    }

    /// Whether following "keeps from counting" from `start` leads back to `start`.
    private func isInRing(_ start: Int, among openEndings: [Int]) -> Bool {
        var queue = blocked(by: start, among: openEndings)
        var seen = Set(queue)
        // R2: every open ending enters the queue at most once.
        for cursor in 0 ..< openEndings.count {
            guard cursor < queue.count else { return false }
            for next in blocked(by: queue[cursor], among: openEndings) {
                if next == start { return true }
                if seen.insert(next).inserted { queue.append(next) }
            }
        }
        return false
    }

    /// Rule 4: whether an ending would cancel an `added` its own signer was put in by, directly or
    /// further up: it ends the phone that hosted one of them and does not honour that `added`.
    private func defeatsItsSigner(_ index: Int) -> Bool {
        guard let target = targetAddition(of: index), let ended = ordered[target].addition else { return false }
        var queue = ownAdditions(of: ordered[index])
        var seen = Set(queue)
        // R2: every addition enters the queue at most once.
        for cursor in 0 ..< ordered.count {
            guard cursor < queue.count else { return false }
            let link = ordered[queue[cursor]]
            guard case .added = link.content else { continue }
            if link.signer == ended.keys.signing, link.signerMember == ended.member, !honors(index, link.id) { return true }
            for host in ownAdditions(of: link) where seen.insert(host).inserted {
                queue.append(host)
            }
        }
        return false
    }

    private func makeView() -> HouseholdRosterView {
        var memberships: [HouseholdMembership] = []
        var links: [HouseholdMemberID: HouseholdLink] = [:]
        var ended: [HouseholdItemID] = []
        for (index, statement) in ordered.enumerated() where standing[index] == .counts {
            if let addition = statement.addition {
                let ends = (endingsByTarget[statement.id] ?? []).filter { standing[$0] == .counts }
                let stamps = ends.map { ordered[$0].stamp }
                if !ends.isEmpty { ended.append(statement.id) }
                memberships.append(HouseholdMembership(
                    addID: statement.id, member: addition.member, keys: addition.keys, access: addition.access,
                    addedAt: statement.stamp, endedAt: stamps.min(), lastEndedAt: stamps.max(),
                    endings: ends.map { ordered[$0].id }.sorted(),
                    endedBy: Set(ends.filter { !isOwnEnding($0, of: index) }.map { ordered[$0].signerMember })))
            }
            if case .link(let access) = statement.content {
                if let held = links[statement.signerMember], held.stamp > statement.stamp { continue }
                links[statement.signerMember] = HouseholdLink(stamp: statement.stamp, access: access)
            }
        }
        let valid = Set(ordered.indices.filter { standing[$0] == .counts }.map { ordered[$0].id })
        return HouseholdRosterView(memberships: memberships, validStatements: valid, links: links,
                                   endedDigest: HouseholdRosterView.digest(ofEnded: ended))
    }
}
