// HouseholdTodayRoster.swift
// FernletHousehold
//
// What the roster says to a board: who may write, who may hand a row to whom, and who comes first where not
// everybody fits. The first two questions are the roster's own (`HouseholdRosterView`); this only looks each
// device up once.
//
// WHO COMES FIRST. The roster counts however many people and devices were let in: the household's limits are
// asked of an honest host only. What passes in person has room for so many, so it has to cut, and it must not
// cut in an order somebody can choose (an id and a key can be made until they sort first). So people come in
// the order they came in, and nobody counts as having come before whoever let them in: the date of an `added`
// is its host's word. Whoever was in before a housemate is therefore never pushed out by people that housemate
// makes up; somebody who came after that housemate can be, and the made-up people are on the household page for
// everybody to see. Every phone with the same roster has the same order, whoever it is and whoever asks.

import Foundation

/// Where the device that signed a row stands.
nonisolated enum HouseholdTodayStanding: Int, Sendable {
    /// The roster knows the device as somebody else's: the row is nobody's.
    case somebodyElses
    /// The roster never knew the device: the row waits.
    case unknown
    /// The device was its person's and is out: its row is taken only where nothing is held.
    case out
    /// The device is in, as the person who signed.
    case current
}

/// The roster, looked up by device.
nonisolated struct HouseholdTodayRoster {
    /// Where a person or a device stands in the order they came in. One whose host cannot be found comes last.
    struct Entry: Comparable {
        let stamp: HouseholdStamp?
        /// An id or a key, for two of one moment.
        let bytes: Data

        static func < (lhs: Entry, rhs: Entry) -> Bool {
            switch (lhs.stamp, rhs.stamp) {
            case (let one?, let other?) where one != other: return one < other
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.bytes.lexicographicallyPrecedes(rhs.bytes)
            }
        }
    }

    private var currentOwner: [Data: Set<HouseholdMemberID>] = [:]
    private var everOwner: [Data: Set<HouseholdMemberID>] = [:]
    /// When each person first came in, whoever is in now and whoever was.
    private var entries: [HouseholdMemberID: Entry] = [:]
    /// The people who are in, in the order they came in.
    let members: [HouseholdMemberID]
    /// The devices that are in. First as many of each person's as a person may have, person after person in the
    /// order of ``members``, then whatever anybody has beyond that: one person's devices push out only their own.
    let devices: [HouseholdDeviceKeys]

    init(_ view: HouseholdRosterView) {
        let cameIn = Self.cameIn(view.memberships)
        var entries: [HouseholdMemberID: Entry] = [:]
        var theirs: [HouseholdMemberID: [HouseholdDeviceKeys: Entry]] = [:]
        // R2: bounded by the roster's statements (HouseholdBounds.maxRosterStatements).
        for (membership, stamp) in zip(view.memberships, cameIn) {
            everOwner[membership.keys.signing, default: []].insert(membership.member)
            let entry = Entry(stamp: stamp, bytes: membership.member.bytes)
            entries[membership.member] = min(entries[membership.member] ?? entry, entry)
            guard membership.endedAt == nil else { continue }
            currentOwner[membership.keys.signing, default: []].insert(membership.member)
            let device = Entry(stamp: stamp, bytes: membership.keys.signing)
            let known = theirs[membership.member]?[membership.keys]
            theirs[membership.member, default: [:]][membership.keys] = min(known ?? device, device)
        }
        self.entries = entries
        members = Self.inOrder(theirs.keys, entries)
        var first: [HouseholdDeviceKeys] = []
        var rest: [HouseholdDeviceKeys] = []
        for member in members {
            let devices = (theirs[member] ?? [:]).sorted { $0.value < $1.value }.map(\.key)
            first += devices.prefix(HouseholdBounds.maxDevicesPerMember)
            rest += devices.dropFirst(HouseholdBounds.maxDevicesPerMember)
        }
        self.devices = first + rest
    }

    /// When each membership began, as far as it can be believed: the date its host wrote, or the host's own
    /// beginning where that is later. `nil` where no line of hosts leads back to the founder.
    ///
    /// Worked out from the founder outwards. A phone that was put in more than once has the earliest of its
    /// beginnings; since nobody's is earlier than their host's, a ring of people who let each other in gains
    /// nothing, and the work ends once nothing becomes earlier.
    private static func cameIn(_ memberships: [HouseholdMembership]) -> [HouseholdStamp?] {
        let indexes = Dictionary(memberships.enumerated().map { ($1.addID, $0) }, uniquingKeysWith: { first, _ in first })
        let hosts = memberships.map { $0.hostedBy?.compactMap { indexes[$0] } }
        var began: [HouseholdStamp?] = memberships.map { $0.hostedBy == nil ? $0.addedAt : nil }
        // R2: every pass but the last makes at least one more beginning final, so as many as there are will do.
        for _ in 0 ..< memberships.count {
            var changed = false
            for (index, membership) in memberships.enumerated() {
                guard let hosts = hosts[index], let host = hosts.compactMap({ began[$0] }).min() else { continue }
                let stamp = max(membership.addedAt, host)
                if let known = began[index], known <= stamp { continue }
                began[index] = stamp
                changed = true
            }
            guard changed else { break }
        }
        return began
    }

    private static func inOrder(_ people: some Sequence<HouseholdMemberID>, _ entries: [HouseholdMemberID: Entry]) -> [HouseholdMemberID] {
        people.sorted { (entries[$0] ?? Entry(stamp: nil, bytes: $0.bytes)) < (entries[$1] ?? Entry(stamp: nil, bytes: $1.bytes)) }
    }

    /// `people` in the order they came in.
    func inOrder(_ people: Set<HouseholdMemberID>) -> [HouseholdMemberID] { Self.inOrder(people, entries) }

    func standing(of device: Data, as member: HouseholdMemberID) -> HouseholdTodayStanding {
        if currentOwner[device]?.contains(member) == true { return .current }
        guard let ever = everOwner[device] else { return .unknown }
        return ever.contains(member) ? .out : .somebodyElses
    }

    func isCurrent(_ device: Data) -> Bool { currentOwner[device] != nil }

    func isCurrent(_ device: Data, of member: HouseholdMemberID) -> Bool { currentOwner[device]?.contains(member) == true }

    /// Whether the device `from` may hand this row to the device `to`. The sender asks it, and the receiver
    /// asks it again, since it knows for certain who is at the other end.
    func mayPass(_ row: HouseholdTodayRow, from: Data, to: Data) -> Bool {
        guard isCurrent(from), isCurrent(to), kindLets(row, from: from, to: to) else { return false }
        switch row.header.passing {
        case .anyone: return true
        case .ownersDevices: return isCurrent(from, of: row.header.owner) || isCurrent(to, of: row.header.owner)
        case .writerOnly: return from == row.device
        }
    }

    /// What a kind adds to the row's own passing (household step 4c), whatever its passing byte says. A walk never goes to,
    /// or comes from, a device of the walker's other than the one that wrote it: nobody is asked to join their own walk. That
    /// somebody joined goes only from the device that wrote it, and only to a device of the walker's.
    private func kindLets(_ row: HouseholdTodayRow, from: Data, to: Data) -> Bool {
        switch row.header.kind.today {
        case .walk:
            let owner = row.header.owner
            return !(isCurrent(to, of: owner) && to != row.device) && !(isCurrent(from, of: owner) && from != row.device)
        case .walkJoin: return from == row.device && isCurrent(to, of: row.header.owner)
        case .dish, .dishState, nil: return true
        }
    }
}
