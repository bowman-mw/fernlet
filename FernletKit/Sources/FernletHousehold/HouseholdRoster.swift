// HouseholdRoster.swift
// FernletHousehold
//
// Who is in a household: a set of signed statements and one way to read it that gives every phone
// the same answer whatever order the statements arrived in (plan section 2, "Roster": "Each `added`
// has its own id; `left` and `takenOut` end one `added`. A person is in while any of their `added`
// is not ended, so coming back is a new `added` with the same member id").
//
// WHICH STATEMENTS COUNT. A statement counts when the phone that signed it was validly added, and
// either that `added` has not been ended, or a `left` or `takenOut` that ended it names the
// statement as honoured. So nothing a phone signs after it is out can count, whatever stamp it
// carries: stamps are the writer's own claim, and an old key can write any stamp. A phone may always
// end its own `added`.
//
// Two people who take each other out at the same moment each sign a statement the other's does not
// honour. Neither can be shown to have come first, so both stand and both are out; anyone left can
// add either again. Letting either cancel the other would let a person who was taken out put
// themselves back by signing one more statement, which is the one outcome that must not happen. The
// same holds for a longer ring of people taking each other out.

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
}

/// The roster as every phone reads it from the statements it holds.
public nonisolated struct HouseholdRosterView: Equatable, Sendable {
    /// Every valid `added`, current or ended.
    public let memberships: [HouseholdMembership]
    /// The ids of the statements that count.
    public let validStatements: Set<HouseholdItemID>
    /// The newest valid `link` of each member.
    let links: [HouseholdMemberID: Data]
    /// The stamp of the newest valid `left` or `takenOut`, if anyone has ever gone.
    public let latestEnd: HouseholdStamp?

    /// A roster nobody is in.
    public static let empty = HouseholdRosterView(memberships: [], validStatements: [], links: [:], latestEnd: nil)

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

    /// How to reach the member's shelf: their newest `link`, else the newest `added` that gave one.
    public func access(for member: HouseholdMemberID) -> Data? {
        if let link = links[member] { return link }
        let withAccess = memberships.filter { $0.member == member && $0.access != nil }
        return withAccess.max { $0.addedAt < $1.addedAt }?.access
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
    /// another household, or past the roster's bound, is left out.
    @discardableResult
    public mutating func insert(_ incoming: [HouseholdStatement]) -> Int {
        var added = 0
        for statement in incoming {
            guard statement.row.header.household == household, statements[statement.id] == nil,
                  statements.count < HouseholdBounds.maxRosterStatements else { continue }
            statements[statement.id] = statement
            added += 1
        }
        if added > 0 {
            view = HouseholdRosterEvaluator(statements: statements).view()
        }
        return added
    }

    /// The valid statements a phone signed, in id order: what a `left` or `takenOut` of that phone
    /// names as honoured.
    public func honoredStatements(signedBy device: Data) -> [HouseholdItemID] {
        statements.values.filter { $0.signer == device && view.validStatements.contains($0.id) }
            .map(\.id).sorted()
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
    private var endingsByTarget: [HouseholdItemID: [Int]] = [:]
    private var indexByID: [HouseholdItemID: Int] = [:]

    init(statements: [HouseholdItemID: HouseholdStatement]) {
        ordered = statements.values.sorted { $0.id < $1.id }
        standing = Array(repeating: .open, count: ordered.count)
        for (index, statement) in ordered.enumerated() {
            indexByID[statement.id] = index
            if let addition = statement.addition {
                additionsByDevice[addition.keys.signing, default: []].append(index)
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
        if let ending = statement.ending, let target = indexByID[ending.target],
           let addition = ordered[target].addition {
            if case .left = statement.content, addition.member != statement.signerMember { return .cancelled }
            if addition.keys.signing == statement.signer, addition.member == statement.signerMember {
                return standing[target]
            }
        }
        let own = (additionsByDevice[statement.signer] ?? []).filter {
            ordered[$0].addition?.member == statement.signerMember
        }
        guard !own.isEmpty else { return .cancelled }
        if own.contains(where: { supports($0, statement.id) }) { return .counts }
        if own.allSatisfy({ rulesOut($0, statement.id) }) { return .cancelled }
        return .open
    }

    /// Whether the signer's `added` at `addition` lets the statement count: it counts itself, and
    /// either nothing has ended it or something that ended it honours the statement.
    private func supports(_ addition: Int, _ id: HouseholdItemID) -> Bool {
        guard standing[addition] == .counts else { return false }
        let endings = endingsByTarget[ordered[addition].id] ?? []
        if endings.allSatisfy({ standing[$0] == .cancelled }) { return true }
        return endings.contains { standing[$0] == .counts && honors($0, id) }
    }

    /// Whether the signer's `added` at `addition` can no longer let the statement count.
    private func rulesOut(_ addition: Int, _ id: HouseholdItemID) -> Bool {
        if standing[addition] == .cancelled { return true }
        let endings = endingsByTarget[ordered[addition].id] ?? []
        guard endings.contains(where: { standing[$0] == .counts }) else { return false }
        return endings.allSatisfy { standing[$0] == .cancelled || !honors($0, id) }
    }

    private func honors(_ ending: Int, _ id: HouseholdItemID) -> Bool {
        ordered[ending].ending?.honored.contains(id) ?? false
    }

    /// Nothing more can be decided one statement at a time. Endings that block each other in a ring
    /// (two people taking each other out) all stand. If there is no ring, what is left cannot count.
    private mutating func resolveStall() {
        let openEndings = ordered.indices.filter { standing[$0] == .open && ordered[$0].ending != nil }
        let ringed = openEndings.filter { isInRing($0, among: openEndings) }
        if ringed.isEmpty {
            for index in standing.indices where standing[index] == .open {
                standing[index] = .cancelled
            }
            return
        }
        for index in ringed {
            standing[index] = .counts
        }
    }

    /// The open endings that `blocker` keeps from counting: those signed by the phone `blocker`
    /// ends, and not honoured by it.
    private func blocked(by blocker: Int, among openEndings: [Int]) -> [Int] {
        guard let ending = ordered[blocker].ending, let target = indexByID[ending.target],
              let addition = ordered[target].addition else { return [] }
        return openEndings.filter { candidate in
            candidate != blocker && ordered[candidate].signer == addition.keys.signing
                && !ending.honored.contains(ordered[candidate].id)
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

    private func makeView() -> HouseholdRosterView {
        var memberships: [HouseholdMembership] = []
        var links: [HouseholdMemberID: (HouseholdStamp, Data)] = [:]
        var latestEnd: HouseholdStamp?
        for (index, statement) in ordered.enumerated() where standing[index] == .counts {
            if let addition = statement.addition {
                let ends = (endingsByTarget[statement.id] ?? []).filter { standing[$0] == .counts }
                memberships.append(HouseholdMembership(addID: statement.id, member: addition.member,
                                                       keys: addition.keys, access: addition.access,
                                                       addedAt: statement.stamp,
                                                       endedAt: ends.map { ordered[$0].stamp }.min()))
            }
            if statement.ending != nil, indexByID[statement.ending?.target ?? statement.id] != nil {
                latestEnd = max(latestEnd ?? statement.stamp, statement.stamp)
            }
            if case .link(let access) = statement.content {
                if let held = links[statement.signerMember], held.0 > statement.stamp { continue }
                links[statement.signerMember] = (statement.stamp, access)
            }
        }
        let valid = Set(ordered.indices.filter { standing[$0] == .counts }.map { ordered[$0].id })
        return HouseholdRosterView(memberships: memberships, validStatements: valid,
                                   links: links.mapValues(\.1), latestEnd: latestEnd)
    }
}
