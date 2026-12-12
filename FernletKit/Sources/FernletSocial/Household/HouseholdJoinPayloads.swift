// HouseholdJoinPayloads.swift
// FernletSocial/Household
//
// Household step 2c, part 2: the wire types of the one household joining token (`PayloadType.householdJoin`),
// sealed and sent over the direct, phone-to-phone feature send in a hangout, never as a routed row. Eight kinds
// share it, told apart by `kind`, in the order a join runs (plan section 4, "Joining, in a hangout"):
//
//   host → asked   ask        the household's name, who lives there, how it shares food; no key, row or link
//   asked → host   answer     yes (the name and look they join with, and an account mark) or not yet
//   host → asked   handover   the household's id and keys, its roster and its newest text rows, bounded
//   asked → host   ready      how to reach the newcomer's shelf, made after the hand-over (its name needs the keys)
//   host → asked   request    the stamp and endings of the `added` statement the newcomer is asked to consent to
//   asked → host   consent    the newcomer's signature over exactly that
//   host → asked   added      the signed `added` statement, with every roster statement the host holds
//   host → asked   withdraw   the ask ended on the host (stopped, refused, or the household could not take them)
//
// Every list is bounded and every field checked before a value is used: a payload that breaks one rule is refused
// whole. Field names and kind raw values are frozen wire bytes, never localized.

import FernletHousehold
import Foundation

// MARK: - The pieces

/// A person as an ask or a yes carries them: their first name and their companion's look (opaque bytes the app
/// writes and reads). Frozen: `name` and `look` are field names.
public nonisolated struct HouseholdJoinPerson: Codable, Equatable, Sendable {
    /// The longest name carried.
    public static let maxNameLength = 40
    /// The most bytes a look may have.
    public static let maxLookBytes = 4_096

    /// Their first name.
    public let name: String
    /// Their companion's look, as the app encodes it; nil for the default.
    public let look: Data?

    /// A person.
    public init(name: String, look: Data?) {
        self.name = name
        self.look = look
    }

    /// Whether the name is present and both fields are within their bounds.
    public var isWellFormed: Bool {
        !name.isEmpty && name.count <= Self.maxNameLength && (look?.count ?? 0) <= Self.maxLookBytes
    }
}

/// How a household shares food, as an ask says it. Frozen raw values.
public nonisolated enum HouseholdJoinSharing: String, Codable, Sendable {
    /// "We share most meals."
    case mostMeals
    /// "We share the basics."
    case basics
}

/// A person who lives in the household, named in an ask for a new device of theirs: the newcomer joins as them.
/// Frozen: `member` and `name` are field names.
public nonisolated struct HouseholdJoinMember: Codable, Equatable, Sendable {
    /// The member's id (16 bytes).
    public let member: Data
    /// Their name, as the host's phone shows it.
    public let name: String

    /// A member.
    public init(member: HouseholdMemberID, name: String) {
        self.member = member.bytes
        self.name = name
    }

    /// The member's id, when it is one.
    public var memberID: HouseholdMemberID? { HouseholdMemberID(member) }

    /// Whether the id is 16 bytes and the name within its bounds.
    public var isWellFormed: Bool {
        memberID != nil && !name.isEmpty && name.count <= HouseholdJoinPerson.maxNameLength
    }
}

// MARK: - The kinds

/// The ask (`ask`): what the person asked sees before they say anything. No key, no row, no link. Frozen:
/// `householdName`, `host`, `residents`, `alsoAsked`, `sharing` and `asMember` are field names.
public nonisolated struct HouseholdJoinAsk: Codable, Equatable, Sendable {
    /// The longest household name carried.
    public static let maxNameLength = 60

    /// The household's name ("Maple Street").
    public let householdName: String
    /// Who is asking.
    public let host: HouseholdJoinPerson
    /// Who lives there now, the host among them: one to eight.
    public let residents: [HouseholdJoinPerson]
    /// The first names of the others asked in the same round ("Mike asked you and Sam").
    public let alsoAsked: [String]
    /// How the household shares food.
    public let sharing: HouseholdJoinSharing
    /// For a new device of someone who lives there: who the newcomer joins as. Nil for someone new.
    public let asMember: HouseholdJoinMember?

    /// An ask.
    public init(householdName: String, host: HouseholdJoinPerson, residents: [HouseholdJoinPerson],
                alsoAsked: [String], sharing: HouseholdJoinSharing, asMember: HouseholdJoinMember?) {
        self.householdName = householdName
        self.host = host
        self.residents = residents
        self.alsoAsked = alsoAsked
        self.sharing = sharing
        self.asMember = asMember
    }

    /// Whether every field is present and within its bounds.
    public var isWellFormed: Bool {
        guard !householdName.isEmpty, householdName.count <= Self.maxNameLength, host.isWellFormed,
              (1...HouseholdBounds.maxMembers).contains(residents.count), residents.allSatisfy(\.isWellFormed),
              alsoAsked.count < HouseholdBounds.maxMembers else { return false }
        guard alsoAsked.allSatisfy({ !$0.isEmpty && $0.count <= HouseholdJoinPerson.maxNameLength }) else { return false }
        return asMember?.isWellFormed ?? true
    }
}

/// The answer (`answer`): yes, with the name and look the person joins with and a mark of their iCloud account, or
/// not yet. A phone already in a household sends no answer at all, so the asker cannot tell it from one that did not
/// answer. Frozen: `joins`, `person` and `account` are field names.
public nonisolated struct HouseholdJoinAnswer: Codable, Equatable, Sendable {
    /// Yes (true) or not yet (false).
    public let joins: Bool
    /// With a yes: who joins.
    public let person: HouseholdJoinPerson?
    /// With a yes, when the app has one: bytes naming the person's iCloud account, which the host compares with
    /// every member's way in (one account is never let in twice). Opaque here.
    public let account: Data?

    /// A yes.
    public static func yes(_ person: HouseholdJoinPerson, account: Data?) -> HouseholdJoinAnswer {
        HouseholdJoinAnswer(joins: true, person: person, account: account)
    }

    /// Not yet.
    public static let notYet = HouseholdJoinAnswer(joins: false, person: nil, account: nil)

    private init(joins: Bool, person: HouseholdJoinPerson?, account: Data?) {
        self.joins = joins
        self.person = person
        self.account = account
    }

    /// Whether a yes carries a well-formed person and a bounded mark, and a not yet carries neither.
    public var isWellFormed: Bool {
        guard joins else { return person == nil && account == nil }
        return person?.isWellFormed == true && (account?.count ?? 0) <= HouseholdBounds.maxAccessBytes
    }
}

/// The hand-over (`handover`), after a yes: the household's id, who the newcomer joins as, the key that names
/// records, the key ring, and rows exactly as their authors wrote them (every roster statement, then the newest
/// text rows; never photos, never key wraps). Frozen: `household`, `member`, `nameKey`, `ring` and `rows` are
/// field names.
public nonisolated struct HouseholdJoinHandover: Codable, Equatable, Sendable {
    /// The most bytes an encoded key ring may have.
    public static let maxRingBytes = 512 * 1_024

    /// The household's id (16 bytes).
    public let household: Data
    /// The member id the newcomer joins as (16 bytes).
    public let member: Data
    /// The key that names records (32 bytes).
    public let nameKey: Data
    /// The key ring, as the core encodes it.
    public let ring: Data
    /// Rows, exactly as written.
    public let rows: [Data]

    /// A hand-over.
    public init(household: Data, member: Data, nameKey: Data, ring: Data, rows: [Data]) {
        self.household = household
        self.member = member
        self.nameKey = nameKey
        self.ring = ring
        self.rows = rows
    }

    /// Whether the ids and keys have their lengths and the ring and rows are within their bounds.
    public var isWellFormed: Bool {
        HouseholdID(household) != nil && HouseholdMemberID(member) != nil
            && nameKey.count == HouseholdRecordNamer.keyByteCount && !ring.isEmpty && ring.count <= Self.maxRingBytes
            && rows.count <= HouseholdBounds.maxRowsPerPhone && !rows.contains(where: \.isEmpty)
    }
}

/// The newcomer's way in (`ready`): how their new shelf is reached, made once the hand-over named it; nil with no
/// iCloud or no network (the way in then follows as a `link` statement). Frozen: `access` is a field name.
public nonisolated struct HouseholdJoinReady: Codable, Equatable, Sendable {
    /// The way in, opaque here.
    public let access: Data?

    /// A way in.
    public init(access: Data?) {
        self.access = access
    }

    /// Whether the way in is within its bound.
    public var isWellFormed: Bool { (access?.count ?? 0) <= HouseholdBounds.maxAccessBytes }
}

/// The request (`request`): the stamp the host's `added` statement will carry and the endings it relies on, the two
/// parts of what the newcomer consents to that only the host's phone can say. Frozen: `stamp` and `after` are
/// field names.
public nonisolated struct HouseholdJoinRequest: Codable, Equatable, Sendable {
    /// The most endings one `added` may name (the core's own cap).
    public static let maxAfter = 24

    /// The stamp, as ``HouseholdJoinStamp`` writes it (20 bytes).
    public let stamp: Data
    /// The statements relied on (16 bytes each).
    public let after: [Data]

    /// A request.
    public init(stamp: HouseholdStamp, after: [HouseholdItemID]) {
        self.stamp = HouseholdJoinStamp.bytes(stamp)
        self.after = after.map(\.bytes)
    }

    /// The stamp, when it is one.
    public var householdStamp: HouseholdStamp? { HouseholdJoinStamp.stamp(stamp) }

    /// The endings, when every one is an id.
    public var afterIDs: [HouseholdItemID]? {
        let ids = after.prefix(Self.maxAfter).compactMap { HouseholdItemID($0) }
        return ids.count == after.count ? ids : nil
    }

    /// Whether the stamp and every id have their lengths and the endings are within their cap.
    public var isWellFormed: Bool {
        householdStamp != nil && after.count <= Self.maxAfter && afterIDs != nil
    }
}

/// The consent (`consent`): the newcomer's Ed25519 signature over the request. Frozen: `signature` is a field name.
public nonisolated struct HouseholdJoinConsent: Codable, Equatable, Sendable {
    /// An Ed25519 signature's length.
    public static let signatureByteCount = 64

    /// The signature.
    public let signature: Data

    /// A consent.
    public init(signature: Data) {
        self.signature = signature
    }

    /// Whether it is a signature's length.
    public var isWellFormed: Bool { signature.count == Self.signatureByteCount }
}

/// The signed statement (`added`): the host's `added` for the newcomer's phone, with every roster statement the host
/// holds (an ending a new device's `added` relies on among them). Frozen: `rows` is a field name.
public nonisolated struct HouseholdJoinAdded: Codable, Equatable, Sendable {
    /// The most statements carried: twice the most one household may hold.
    public static let maxRows = 2 * HouseholdBounds.maxRosterStatements

    /// Roster statements, exactly as written.
    public let rows: [Data]

    /// The statements.
    public init(rows: [Data]) {
        self.rows = rows
    }

    /// Whether there is at least one and at most ``maxRows``, none empty.
    public var isWellFormed: Bool { !rows.isEmpty && rows.count <= Self.maxRows && !rows.contains(where: \.isEmpty) }
}

// MARK: - The envelope body

/// The household joining token's one body (`PayloadType.householdJoin`): a version, the kind, the ask it belongs
/// to, and exactly that kind's part (`withdraw` has none). Frozen: `version`, `kind`, `askID`, `ask`, `answer`,
/// `handover`, `ready`, `request`, `consent` and `added` are field names, and the kinds' raw values are wire tokens.
public nonisolated struct HouseholdJoinPayload: Codable, Equatable, Sendable {
    /// Which message this is. Frozen raw values.
    public nonisolated enum Kind: String, Codable, Sendable, CaseIterable {
        /// ``HouseholdJoinAsk``, host to asked.
        case ask
        /// ``HouseholdJoinAnswer``, asked to host.
        case answer
        /// ``HouseholdJoinHandover``, host to asked.
        case handover
        /// ``HouseholdJoinReady``, asked to host.
        case ready
        /// ``HouseholdJoinRequest``, host to asked.
        case request
        /// ``HouseholdJoinConsent``, asked to host.
        case consent
        /// ``HouseholdJoinAdded``, host to asked.
        case added
        /// No part: the ask ended on the host. Host to asked.
        case withdraw

        /// Whether the host sends this kind (else the person asked does).
        public var isFromHost: Bool {
            switch self {
            case .ask, .handover, .request, .added, .withdraw: return true
            case .answer, .ready, .consent: return false
            }
        }
    }

    /// The format this build writes and reads.
    public static let currentVersion = 1
    /// The most bytes a body may have before it is decoded: a hand-over's 4 MB of text rows, base64'd, beside the
    /// roster and keys (the road trip's bound).
    public static let maxPlaintextBytes = 6 * 1_024 * 1_024

    /// The format.
    public let version: Int
    /// The kind.
    public let kind: Kind
    /// The ask this message belongs to.
    public let askID: UUID
    /// The ask, for ``Kind/ask``.
    public let ask: HouseholdJoinAsk?
    /// The answer, for ``Kind/answer``.
    public let answer: HouseholdJoinAnswer?
    /// The hand-over, for ``Kind/handover``.
    public let handover: HouseholdJoinHandover?
    /// The way in, for ``Kind/ready``.
    public let ready: HouseholdJoinReady?
    /// The request, for ``Kind/request``.
    public let request: HouseholdJoinRequest?
    /// The consent, for ``Kind/consent``.
    public let consent: HouseholdJoinConsent?
    /// The statements, for ``Kind/added``.
    public let added: HouseholdJoinAdded?

    private init(kind: Kind, askID: UUID, ask: HouseholdJoinAsk? = nil, answer: HouseholdJoinAnswer? = nil,
                 handover: HouseholdJoinHandover? = nil, ready: HouseholdJoinReady? = nil,
                 request: HouseholdJoinRequest? = nil, consent: HouseholdJoinConsent? = nil,
                 added: HouseholdJoinAdded? = nil) {
        self.version = Self.currentVersion
        self.kind = kind
        self.askID = askID
        self.ask = ask
        self.answer = answer
        self.handover = handover
        self.ready = ready
        self.request = request
        self.consent = consent
        self.added = added
    }

    /// An ask's body.
    public static func ask(_ ask: HouseholdJoinAsk, id: UUID) -> HouseholdJoinPayload {
        HouseholdJoinPayload(kind: .ask, askID: id, ask: ask)
    }

    /// An answer's body.
    public static func answer(_ answer: HouseholdJoinAnswer, id: UUID) -> HouseholdJoinPayload {
        HouseholdJoinPayload(kind: .answer, askID: id, answer: answer)
    }

    /// A hand-over's body.
    public static func handover(_ handover: HouseholdJoinHandover, id: UUID) -> HouseholdJoinPayload {
        HouseholdJoinPayload(kind: .handover, askID: id, handover: handover)
    }

    /// A way in's body.
    public static func ready(_ ready: HouseholdJoinReady, id: UUID) -> HouseholdJoinPayload {
        HouseholdJoinPayload(kind: .ready, askID: id, ready: ready)
    }

    /// A request's body.
    public static func request(_ request: HouseholdJoinRequest, id: UUID) -> HouseholdJoinPayload {
        HouseholdJoinPayload(kind: .request, askID: id, request: request)
    }

    /// A consent's body.
    public static func consent(_ consent: HouseholdJoinConsent, id: UUID) -> HouseholdJoinPayload {
        HouseholdJoinPayload(kind: .consent, askID: id, consent: consent)
    }

    /// The signed statement's body.
    public static func added(_ added: HouseholdJoinAdded, id: UUID) -> HouseholdJoinPayload {
        HouseholdJoinPayload(kind: .added, askID: id, added: added)
    }

    /// A withdrawal's body.
    public static func withdraw(id: UUID) -> HouseholdJoinPayload {
        HouseholdJoinPayload(kind: .withdraw, askID: id)
    }

    /// How many parts it carries.
    private var partCount: Int {
        [ask != nil, answer != nil, handover != nil, ready != nil, request != nil, consent != nil, added != nil]
            .filter { $0 }.count
    }

    /// Whether it is this build's version and carries exactly its kind's part, well formed.
    public var isWellFormed: Bool {
        guard version == Self.currentVersion else { return false }
        guard kind != .withdraw else { return partCount == 0 }
        guard partCount == 1 else { return false }
        switch kind {
        case .ask: return ask?.isWellFormed ?? false
        case .answer: return answer?.isWellFormed ?? false
        case .handover: return handover?.isWellFormed ?? false
        case .ready: return ready?.isWellFormed ?? false
        case .request: return request?.isWellFormed ?? false
        case .consent: return consent?.isWellFormed ?? false
        case .added: return added?.isWellFormed ?? false
        case .withdraw: return false
        }
    }

    /// The body in `plaintext`, or nil when it is empty or larger than ``maxPlaintextBytes``, doesn't decode or
    /// isn't well formed (the receive door: nothing malformed reaches the exchange).
    public static func decoded(from plaintext: Data) -> HouseholdJoinPayload? {
        guard !plaintext.isEmpty, plaintext.count <= maxPlaintextBytes,
              let payload = try? JSONDecoder().decode(HouseholdJoinPayload.self, from: plaintext),
              payload.isWellFormed else { return nil }
        return payload
    }

    /// The body's bytes, or nil when it does not encode within ``maxPlaintextBytes`` (the send door).
    public func encoded() -> Data? {
        guard isWellFormed, let data = try? JSONEncoder().encode(self), data.count <= Self.maxPlaintextBytes else {
            return nil
        }
        return data
    }
}

/// A household stamp on the wire: 8 bytes of milliseconds, 4 of counter, 8 of tie-break, big-endian, the order the
/// core writes a stamp in. Bytes rather than JSON numbers, so a 64-bit tie-break never passes through a double.
public nonisolated enum HouseholdJoinStamp {
    /// A stamp's length.
    public static let byteCount = 20

    /// `stamp`'s bytes.
    public static func bytes(_ stamp: HouseholdStamp) -> Data {
        var out = Data()
        out.reserveCapacity(byteCount)
        appendBigEndian(stamp.milliseconds, byteCount: 8, to: &out)
        appendBigEndian(UInt64(stamp.counter), byteCount: 4, to: &out)
        appendBigEndian(stamp.tieBreak, byteCount: 8, to: &out)
        return out
    }

    /// The stamp in `bytes`, or nil when they are not ``byteCount`` long.
    public static func stamp(_ bytes: Data) -> HouseholdStamp? {
        guard bytes.count == byteCount else { return nil }
        let raw = [UInt8](bytes)
        return HouseholdStamp(milliseconds: integer(raw[0 ..< 8]), counter: UInt32(truncatingIfNeeded: integer(raw[8 ..< 12])),
                              tieBreak: integer(raw[12 ..< 20]))
    }

    /// Appends the low `byteCount` bytes of `value`, most significant first.
    static func appendBigEndian(_ value: UInt64, byteCount: Int, to out: inout Data) {
        // R2: bounded by `byteCount`, at most eight.
        for shift in stride(from: (byteCount - 1) * 8, through: 0, by: -8) {
            out.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    /// The big-endian integer in `bytes` (at most eight).
    private static func integer(_ bytes: ArraySlice<UInt8>) -> UInt64 {
        // R2: bounded by the slice, at most eight bytes.
        bytes.prefix(8).reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
    }
}
