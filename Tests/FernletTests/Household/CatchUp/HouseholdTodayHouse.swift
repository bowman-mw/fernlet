import Foundation
@testable import FernletHousehold

/// A household for the board's and the talk's tests: me with a phone and an iPad, Sam and Rae with a phone
/// each, and a stranger nobody put in. Everything is signed for real; nothing is refreshed.
struct HouseholdTodayHouse {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let day: TimeInterval = 86_400

    var me: HouseholdUnitFounder
    let ipad: HouseholdUnitPerson
    let sam = HouseholdUnitPerson()
    let rae = HouseholdUnitPerson()
    let stranger = HouseholdUnitPerson()

    init() async throws {
        me = try await HouseholdUnitFounder(now: Self.start)
        ipad = HouseholdUnitPerson(member: me.person.member)
        try addOwn(ipad, at: Self.start + 1)
        try me.add(sam, now: Self.start + 2)
        try me.add(rae, now: Self.start + 3)
    }

    var household: HouseholdID { me.replica.household }
    var view: HouseholdRosterView { me.replica.roster.view }
    /// This person's phone, as a signer.
    var mine: HouseholdUnitPerson { me.person }

    /// The roster's statements, as signed.
    var statements: [Data] { me.replica.roster.statements.values.map(\.row.bytes) }

    mutating func takeOut(_ person: HouseholdUnitPerson, at: Date = start + 60) throws {
        try me.takeOut(person.member, now: at)
    }

    /// Adds a further device of mine, with the way to my shelf that I have.
    mutating func addOwn(_ device: HouseholdUnitPerson, at: Date = start + 10) throws {
        let request = try me.replica.makeAddRequest(member: device.member, keys: device.keys, access: nil, now: at)
        let consent = try device.signature(over: request.consentTranscript)
        try me.replica.commit(try mine.sign(try me.replica.draftAdd(request, consent: consent)))
    }

    mutating func add(_ person: HouseholdUnitPerson, at: Date = start + 30) throws {
        try me.add(person, now: at)
    }

    /// An `added` as a housemate with a changed app writes it: no bound asked, dated as they like, for a phone they made up.
    func letIn(_ newcomer: HouseholdUnitPerson, by host: HouseholdUnitPerson, at: Date) throws -> Data {
        let stamp = HouseholdStamp(milliseconds: UInt64(at.timeIntervalSince1970 * 1000), counter: 0, tieBreak: 9)
        let own = view.memberships.filter { $0.keys.signing == host.device && $0.member == host.member }.map(\.addID)
        let request = HouseholdAddRequest(household: household, host: host.device, member: newcomer.member, keys: newcomer.keys, access: nil,
                                          stamp: stamp, after: newcomer.member == host.member ? own : [])
        let body = HouseholdStatementBody.added(request, consent: try newcomer.signature(over: request.consentTranscript))
        return try host.sign(try HouseholdStatement.draft(body: body, household: household, author: host.member, device: host.device, stamp: stamp)).bytes
    }

    /// An empty board of my phone.
    func board() -> HouseholdTodayBoard {
        HouseholdTodayBoard(household: household, me: mine.member, device: mine.device)
    }

    /// An empty board of somebody's phone.
    func board(of person: HouseholdUnitPerson) -> HouseholdTodayBoard {
        HouseholdTodayBoard(household: household, me: person.member, device: person.device)
    }

    /// A signed row, with whatever a changed app could put in it that is still a row.
    func row(_ kind: String = "dish", by author: HouseholdUnitPerson, owner: HouseholdMemberID? = nil, item: HouseholdItemID,
             at: Date = start + 100, counter: UInt32 = 0, tieBreak: UInt64 = 7, keepDays: Double = 4, rank: UInt8 = 0,
             value: UInt8 = 0, passing: HouseholdTodayPassing = .anyone, body: Data = Data(), milliseconds: UInt64? = nil,
             keepUntil: UInt64? = nil) throws -> HouseholdTodayRow {
        let stamp = HouseholdStamp(milliseconds: milliseconds ?? UInt64(at.timeIntervalSince1970 * 1000), counter: counter, tieBreak: tieBreak)
        guard let token = HouseholdRowKind(token: kind) else { throw HouseholdDecodingError.malformed }
        let header = HouseholdTodayHeader(household: household, kind: token, owner: owner ?? author.member, item: item, stamp: stamp,
                                          keepUntil: keepUntil ?? (stamp.milliseconds &+ UInt64(keepDays * 86_400_000)), rank: rank,
                                          value: value, passing: passing)
        let draft = try HouseholdTodayDraft(header: header, author: author.member, device: author.device, body: body)
        return try draft.signed(with: try author.signature(over: draft.transcript))
    }

    /// What became of a dish, as `author` says it.
    func state(_ value: HouseholdTodayDishState, of dish: HouseholdTodayRow, by author: HouseholdUnitPerson, at: Date,
               keepDays: Double = 5, passing: HouseholdTodayPassing = .anyone) throws -> HouseholdTodayRow {
        try row("dish-state", by: author, owner: dish.header.owner, item: dish.header.item, at: at, keepDays: keepDays,
                value: value.rawValue, passing: passing)
    }
}

extension HouseholdTodayBoard {
    /// Every row held, by its bytes.
    var heldBytes: Set<Data> { Set(held.values.map(\.row.bytes)) }

    func holds(_ row: HouseholdTodayRow) -> Bool { heldBytes.contains(row.bytes) }
}
