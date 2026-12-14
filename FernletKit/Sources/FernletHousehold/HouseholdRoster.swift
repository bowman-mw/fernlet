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
//      apart from one answering later. Both stand and both are out; anyone left can add either
//      again. Letting either cancel the other would let a person who was taken out put themselves
//      back by signing one more statement, the one outcome that must not happen. Each keeps the
//      list it was written with, so what neither honours does not count: that can put out people
//      one of them added, which is mended by adding them again, and can never let anyone in.
//      Every other phone countersigns a going at once. From then on an answer by the phone that went
//      does not count: either an undisputed countersign already has it out, or, if it answers
//      everyone who signed, it is a lone answer against two or more people. Where there is no third
//      phone (a household of two), or several people who are out act together, an answer cannot be
//      told from an honest dispute, and everyone named in it stays out.
//   4. An ending that would cancel the `added` of its own signer defeats itself and does not count.
//   5. A person's id is a digest of the first phone they joined with. Any phone under that id
//      counts only if one of the person's own phones hosted it (its `added` then names the `added`
//      of the hosting phone), or its `added` names an ending of every other phone of theirs that
//      counts, the same phone's earlier time included. An id of a statement is a digest of it, so only
//      endings that already existed can be named: no stamp is trusted to say the person had gone
//      first. Anyone may add a person who has gone again under their old id (a new phone, coming
//      back); that is the plan's rule, and it means a member id is not proof of who holds the phone
//      once its owner has been taken out. The digest decides one thing only: next to a bare claim
//      to the same id by another phone, the phone the id was made from holds. Two phones that each
//      fail to show they came after the other both give way, which a member can bring about for a
//      person who is back on a phone that somebody else's phone hosted; it puts that person out
//      (they can be added again) and never lets the other phone in.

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
    /// The ids of the valid statements that ended it, in id order.
    public let endings: [HouseholdItemID]
    /// The other members whose phones have validly ended it. The person's own phones do not count,
    /// this one or another of theirs. Until two other members have, a later statement by the ended
    /// phone could still pass for one written at the same moment, so another member's phone
    /// countersigns.
    public let endedBy: Set<HouseholdMemberID>
    /// The valid `added` statements that had put in the phone which signed this one, in id order: who let this
    /// phone in. `nil` for the founder's first phone, which nobody did.
    let hostedBy: [HouseholdItemID]?
}

/// A member's newest valid `link` statement.
nonisolated struct HouseholdLink: Equatable, Sendable {
    /// When it was signed.
    let stamp: HouseholdStamp
    /// How to reach the member's shelf.
    let access: Data
    /// The phone that signed it.
    let signer: Data
}

/// The roster as every phone reads it from the statements it holds.
public nonisolated struct HouseholdRosterView: Equatable, Sendable {
    /// Every valid `added`, current or ended.
    public let memberships: [HouseholdMembership]
    /// The ids of the statements that count.
    public let validStatements: Set<HouseholdItemID>
    /// The valid `link` statements of each member.
    let links: [HouseholdMemberID: [HouseholdLink]]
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

    /// Whether `device` is, or ever validly was, a phone of `member`. A row it signed is this
    /// person's own. No stamp is asked here: a going hides nothing a phone already holds. What a
    /// phone that is out may still bring is decided when a row arrives (`HouseholdReplica`: it
    /// never replaces a row that is held).
    public func accepts(device: Data, member: HouseholdMemberID) -> Bool {
        memberships.contains { $0.keys.signing == device && $0.member == member }
    }

    /// How to reach the member's shelf: whichever is newest of their valid `link` statements and
    /// the `added` statements that gave one. While the person is in, only their present phones'
    /// statements are asked: a phone of theirs that is out (a lost one, or one somebody else added
    /// under their name) cannot point everyone at another shelf with a statement dated far ahead.
    /// Where no present phone of theirs has said anything (a new phone whose `added` gave no way
    /// in, before its `link` has arrived), and for someone who has gone, whose shelf is read once
    /// more, all of them are asked: it is the same shelf.
    public func access(for member: HouseholdMemberID) -> Data? {
        let theirs = memberships.filter { $0.member == member }
        let present = Set(theirs.filter { $0.endedAt == nil }.map(\.keys.signing))
        var adds = theirs.filter { $0.access != nil && $0.endedAt == nil }
        var said = (links[member] ?? []).filter { present.contains($0.signer) }
        if adds.isEmpty, said.isEmpty {
            adds = theirs.filter { $0.access != nil }
            said = links[member] ?? []
        }
        let newestAdd = adds.max { $0.addedAt < $1.addedAt }
        guard let link = said.max(by: { $0.stamp < $1.stamp }) else { return newestAdd?.access }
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
///
/// The reading goes in layers, so that a statement somebody disputes can never change the standing
/// of one nobody disputes:
///
/// 1. Endings that are *answered* (the phone they end has itself signed, or been ended by, an ending
///    the other does not honour) are set aside.
/// 2. Everything else is decided as if those did not exist.
/// 3. Each set-aside ending is then looked at against that result: one that defeats its own signer,
///    one whose signer is already out by an undisputed ending that does not honour it, and one that
///    is a lone answer (rule 3) do not count.
/// 4. Whatever is still set aside stands, with the list it was written with, and everything else is
///    decided once more with those in place.
///
/// Before any of that, statements by phones that were never put in are dropped. In a ring an ending
/// may stand although the `added` of its own signer ends up not counting: everyone named in a ring
/// stays out.
nonisolated struct HouseholdRosterEvaluator {
    /// Where a statement stands while the roster is being read.
    private enum Standing {
        case open
        case counts
        case cancelled
        /// An answered ending, set aside until the rest is decided. Treated as absent meanwhile.
        case setAside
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
        work.read()
        return work.makeView()
    }

    private mutating func read() {
        cancelUnfounded()
        for index in ordered.indices where standing[index] == .open && isAnswered(index) {
            standing[index] = .setAside
        }
        // R2: each pass fixes at least one set-aside ending for good, or returns.
        for _ in 0 ..< ordered.count + 2 {
            settle()
            // R2: each pass cancels at least one set-aside ending, or stops.
            for _ in 0 ..< ordered.count + 2 {
                guard judgeSetAside() else { break }
            }
            let aside = ordered.indices.filter { standing[$0] == .setAside }
            guard !aside.isEmpty else { return }
            // Endings that keep each other from counting stand together. One that is merely not
            // honoured by an ending that now stands is looked at again in the next pass, and falls.
            for index in nextToStand(among: aside) {
                standing[index] = .counts
                fixed.insert(index)
            }
            for index in ordered.indices where !fixed.contains(index) && standing[index] != .setAside {
                standing[index] = .open
            }
        }
        settle()
    }

    /// Which set-aside endings stand next: those in a ring; failing that, those no other set-aside
    /// ending keeps from counting (what they answered has been cancelled); failing that, all of
    /// them (endings that wait on each other through the people who added their signers). The rest
    /// are judged again with these in place.
    private func nextToStand(among aside: [Int]) -> [Int] {
        let ringed = aside.filter { isInRing($0, among: aside) }
        if !ringed.isEmpty { return ringed }
        var blocked = Set<Int>()
        for blocker in aside {
            blocked.formUnion(self.blocked(by: blocker, among: aside))
        }
        let free = aside.filter { !blocked.contains($0) }
        return free.isEmpty ? aside : free
    }

    /// Statements decided for good: later passes leave them as they are.
    private var fixed: Set<Int> = []

    /// Cancels, before anything else, every statement signed by a phone that no chain of `added`
    /// statements leads back to the founding: an outsider, a phone that added itself, two that added
    /// each other. Endings are not looked at here: this only asks whether the phone was ever put in.
    private mutating func cancelUnfounded() {
        var founded = Set<Int>()
        for index in ordered.indices {
            if case .founded = ordered[index].content { founded.insert(index) }
        }
        // R2: each pass reaches at least one more `added`, or stops.
        for _ in 0 ..< ordered.count {
            let next = ordered.indices.filter { index in
                guard !founded.contains(index), case .added = ordered[index].content else { return false }
                return ownAdditions(of: ordered[index]).contains { founded.contains($0) }
            }
            guard !next.isEmpty else { break }
            founded.formUnion(next)
        }
        for index in ordered.indices where !founded.contains(index) {
            guard !ownAdditions(of: ordered[index]).contains(where: { founded.contains($0) }) else { continue }
            standing[index] = .cancelled
            fixed.insert(index)
        }
    }

    /// Decides every open statement. Each round either decides at least one statement or ends, so
    /// the rounds are bounded by the number of statements.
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
        let bySigner = decideBySigner(index)
        return bySigner == .counts ? consent : bySigner
    }

    /// Whether the phone that signed the statement was in a position to: rule 1.
    private func decideBySigner(_ index: Int) -> Standing {
        let statement = ordered[index]
        let own = ownAdditions(of: statement)
        guard !own.isEmpty else { return .cancelled }
        if own.contains(where: { supports($0, statement.id) }) { return .counts }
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

    /// The endings of an `added` that are in play: those its own phone signed (which count when it
    /// does), and those by other phones that are neither cancelled nor set aside.
    private func endings(of addition: Int) -> (own: [Int], others: [Int]) {
        var own: [Int] = []
        var others: [Int] = []
        let member = ordered[addition].addition?.member
        for ending in endingsByTarget[ordered[addition].id] ?? [] {
            if isOwnEnding(ending, of: addition) {
                own.append(ending)
            } else if ordered[ending].signerMember == member, standing[ending] == .counts {
                // The person's other phone: its list is the person's own word, like a `left`, and
                // stops deciding once another member's phone has ended this one.
                own.append(ending)
            } else if standing[ending] == .open || standing[ending] == .counts {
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
        // Rule 2: once another phone has ended this `added`, the phone's own list no longer
        // decides. If every other phone's ending in play honours the statement, it counts however
        // those turn out: a late `left` with a short list cannot cancel what the others honour.
        return others.contains { standing[$0] == .counts && honors($0, id) } || others.allSatisfy { honors($0, id) }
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

    // MARK: - Rule 5: whose phone

    /// Whether an `added` may put a phone in under this member id.
    ///
    /// One hosted by the person's own phone may, and names (in `after`) the `added` that put that
    /// hosting phone in, so it is plain which time of that phone it belongs to. Any other must show
    /// it came after every other phone of theirs that counts, by naming an ending of it. Not asked
    /// for: phones hosted from this very `added`, and phones that name an ending of this one (they
    /// came after it). There is deliberately no weighing of one claim against another: whatever
    /// could be weighed, a member could forge more of. Two phones that each fail to show they came
    /// after the other both give way.
    private func memberConsent(_ index: Int) -> Standing {
        let statement = ordered[index]
        guard case .added(let member, let keys, _, let after) = statement.content else { return .counts }
        if statement.signerMember == member {
            return ownAdditions(of: statement).contains { after.contains(ordered[$0].id) } ? .counts : .cancelled
        }
        let descendants = phonesHosted(from: index, member: member)
        var result = Standing.counts
        for other in additionsByMember[member] ?? [] where other != index && !descendants.contains(other) {
            if standing[other] == .cancelled { continue }
            let mine = names(index, anEndingOf: other)
            if mine == .counts || names(other, anEndingOf: index) != .cancelled { continue }
            if mine == .cancelled, ordered[other].addition?.keys.signing == keys.signing {
                // The same phone put in twice. A time of it that has ended must be named; one that
                // has not ended is the later of the two, or simply the phone being in twice, and
                // asks nothing of this one.
                switch hasEnded(other) {
                case .cancelled: continue
                case .counts: break
                case .open, .setAside:
                    result = .open
                    continue
                }
            }
            if mine == .cancelled, isFirstPhone(index, member: member), isUnrelatedClaim(other, toPhone: keys.signing, member: member) { continue }
            if mine == .cancelled, standing[other] == .counts { return .cancelled }
            result = .open
        }
        return result
    }

    /// Whether another `added` under a person's id is a bare claim next to their first phone: put
    /// in by somebody else's phone, and naming no ending of any time the first phone was in. The id
    /// is a digest of the first phone, so against such a claim the first phone is not asked for
    /// anything. This is the one thing the digest decides.
    private func isUnrelatedClaim(_ other: Int, toPhone signingKey: Data, member: HouseholdMemberID) -> Bool {
        guard ordered[other].signerMember != member, ordered[other].addition?.keys.signing != signingKey else { return false }
        for mine in additionsByDevice[signingKey] ?? [] where ordered[mine].addition?.member == member {
            if names(other, anEndingOf: mine) != .cancelled { return false }
        }
        return true
    }

    /// Whether an `added` has an ending that counts (`.counts`), none in play (`.cancelled`), or one
    /// still undecided (`.open`). A phone's own `left` counts whenever the phone does.
    private func hasEnded(_ addition: Int) -> Standing {
        var result = Standing.cancelled
        for ending in endingsByTarget[ordered[addition].id] ?? [] {
            if standing[ending] == .counts || isOwnEnding(ending, of: addition) { return .counts }
            if standing[ending] == .open || standing[ending] == .setAside { result = .open }
        }
        return result
    }

    /// Whether the `added` at `index` names an ending of the `added` at `other`: `.counts` when it
    /// names one that counts (the phone's own `left` counts whenever the phone does), `.open` when
    /// one it names is undecided, `.cancelled` when it names none in play.
    private func names(_ index: Int, anEndingOf other: Int) -> Standing {
        guard case .added(_, _, _, let after) = ordered[index].content else { return .cancelled }
        var result = Standing.cancelled
        for ending in endingsByTarget[ordered[other].id] ?? [] where after.contains(ordered[ending].id) {
            if standing[ending] == .counts || isOwnEnding(ending, of: other) { return .counts }
            if standing[ending] == .open || standing[ending] == .setAside { result = .open }
        }
        return result
    }

    private func isFirstPhone(_ index: Int, member: HouseholdMemberID) -> Bool {
        guard let addition = ordered[index].addition else { return false }
        return member == HouseholdMemberID(firstPhone: addition.keys.signing)
    }

    /// The person's phones that were hosted from the `added` at `index`, or from phones hosted from
    /// it: each names the `added` it was hosted from. They stand or fall with it, so it does not
    /// wait for them.
    private func phonesHosted(from index: Int, member: HouseholdMemberID) -> Set<Int> {
        var from: Set<HouseholdItemID> = [ordered[index].id]
        var found = Set<Int>()
        let candidates = (additionsByMember[member] ?? []).filter { $0 != index && ordered[$0].signerMember == member }
        // R2: each pass finds at least one more phone or stops; bounded by the candidates.
        for _ in 0 ..< candidates.count {
            let next = candidates.filter { candidate in
                guard !found.contains(candidate), case .added(_, _, _, let after) = ordered[candidate].content else { return false }
                return after.contains { from.contains($0) }
            }
            guard !next.isEmpty else { break }
            for candidate in next {
                found.insert(candidate)
                from.insert(ordered[candidate].id)
            }
        }
        return found
    }

    // MARK: - Rules 3 and 4: answered endings

    /// The endings by other phones against the phone(s) that signed the statement at `index`, that
    /// are still in play and do not honour it.
    private func answers(to index: Int) -> [Int] {
        let statement = ordered[index]
        var out: [Int] = []
        for addition in ownAdditions(of: statement) {
            for ending in endingsByTarget[ordered[addition].id] ?? [] where ending != index {
                guard standing[ending] != .cancelled, !isOwnEnding(ending, of: addition),
                      !honors(ending, statement.id) else { continue }
                out.append(ending)
            }
        }
        return out
    }

    /// Whether the statement is an ending of another phone that something answers.
    private func isAnswered(_ index: Int) -> Bool {
        guard let target = targetAddition(of: index), !isOwnEnding(index, of: target) else { return false }
        return !answers(to: index).isEmpty
    }

    /// Looks at each set-aside ending against what has been decided, as if the others set aside
    /// were absent. One that defeats its own signer, one whose signer is out by an ending in play
    /// that does not honour it, and a lone answer are cancelled for good. Returns whether any was.
    private mutating func judgeSetAside() -> Bool {
        var cancel: [Int] = []
        for index in ordered.indices where standing[index] == .setAside {
            if defeatsItsSigner(index) || decideBySigner(index) == .cancelled || isLoneAnswer(index) {
                cancel.append(index)
            }
        }
        for index in cancel {
            standing[index] = .cancelled
            fixed.insert(index)
        }
        return !cancel.isEmpty
    }

    /// Rule 3's last part: an ending is a lone answer when two or more other members' phones have
    /// ended its signer, the person it ends is one of them, and nobody but its signer's member has
    /// ended that person. One person who was taken out cannot undo it by answering; two or more
    /// acting together are not told apart from an honest dispute, and then everyone named stays out.
    private func isLoneAnswer(_ index: Int) -> Bool {
        guard let target = targetAddition(of: index), let ended = ordered[target].addition else { return false }
        let signerMember = ordered[index].signerMember
        var againstSigner = Set<HouseholdMemberID>()
        for addition in ownAdditions(of: ordered[index]) {
            againstSigner.formUnion(membersEnding(addition, except: signerMember))
        }
        guard againstSigner.count >= 2, againstSigner.contains(ended.member) else { return false }
        var againstTarget = Set<HouseholdMemberID>()
        for addition in additionsByMember[ended.member] ?? [] {
            againstTarget.formUnion(membersEnding(addition, except: ended.member))
        }
        return againstTarget.isSubset(of: [signerMember])
    }

    /// The members, other than `own`, whose phones have endings in play against an `added`.
    private func membersEnding(_ addition: Int, except own: HouseholdMemberID) -> Set<HouseholdMemberID> {
        var members = Set<HouseholdMemberID>()
        for ending in endingsByTarget[ordered[addition].id] ?? [] where standing[ending] != .cancelled {
            if ordered[ending].signerMember != own { members.insert(ordered[ending].signerMember) }
        }
        return members
    }

    /// The endings among `candidates` that `blocker` keeps from counting: those signed by the phone
    /// `blocker` ends, and not honoured by it.
    private func blocked(by blocker: Int, among candidates: [Int]) -> [Int] {
        guard let target = targetAddition(of: blocker), let addition = ordered[target].addition else { return [] }
        return candidates.filter { candidate in
            candidate != blocker && ordered[candidate].signer == addition.keys.signing
                && ordered[candidate].signerMember == addition.member && !honors(blocker, ordered[candidate].id)
        }
    }

    /// Whether following "keeps from counting" from `start` leads back to `start`.
    private func isInRing(_ start: Int, among candidates: [Int]) -> Bool {
        var queue = blocked(by: start, among: candidates)
        var seen = Set(queue)
        // R2: every candidate enters the queue at most once.
        for cursor in 0 ..< candidates.count {
            guard cursor < queue.count else { return false }
            for next in blocked(by: queue[cursor], among: candidates) {
                if next == start { return true }
                if seen.insert(next).inserted { queue.append(next) }
            }
        }
        return false
    }

    /// Nothing more can be decided one statement at a time. Endings that defeat their own signer are
    /// cancelled. Otherwise the endings still open are waiting on each other through the people who
    /// added their signers: they are set aside like answered endings, so that nobody else's standing
    /// hangs on them. Only when no ending is open is what is left (phones of one person that cannot
    /// be told apart) cancelled.
    private mutating func resolveStall() {
        let openEndings = ordered.indices.filter { index in
            guard standing[index] == .open, let target = targetAddition(of: index) else { return false }
            return !isOwnEnding(index, of: target)
        }
        let defeated = openEndings.filter { defeatsItsSigner($0) }
        if !defeated.isEmpty {
            for index in defeated {
                standing[index] = .cancelled
            }
        } else if !openEndings.isEmpty {
            for index in openEndings {
                standing[index] = .setAside
            }
        } else {
            for index in ordered.indices where standing[index] == .open {
                standing[index] = .cancelled
            }
        }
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
        var links: [HouseholdMemberID: [HouseholdLink]] = [:]
        var ended: [HouseholdItemID] = []
        for (index, statement) in ordered.enumerated() where standing[index] == .counts {
            if let addition = statement.addition {
                let ends = (endingsByTarget[statement.id] ?? []).filter { standing[$0] == .counts }
                let stamps = ends.map { ordered[$0].stamp }
                var hosts: [HouseholdItemID]?
                if case .added = statement.content {
                    hosts = ownAdditions(of: statement).filter { standing[$0] == .counts }.map { ordered[$0].id }
                }
                if !ends.isEmpty { ended.append(statement.id) }
                memberships.append(HouseholdMembership(
                    addID: statement.id, member: addition.member, keys: addition.keys, access: addition.access,
                    addedAt: statement.stamp, endedAt: stamps.min(),
                    endings: ends.map { ordered[$0].id }.sorted(),
                    endedBy: Set(ends.map { ordered[$0].signerMember }.filter { $0 != addition.member }), hostedBy: hosts))
            }
            if case .link(let access) = statement.content {
                links[statement.signerMember, default: []].append(
                    HouseholdLink(stamp: statement.stamp, access: access, signer: statement.signer))
            }
        }
        let valid = Set(ordered.indices.filter { standing[$0] == .counts }.map { ordered[$0].id })
        return HouseholdRosterView(memberships: memberships, validStatements: valid, links: links,
                                   endedDigest: HouseholdRosterView.digest(ofEnded: ended))
    }
}
