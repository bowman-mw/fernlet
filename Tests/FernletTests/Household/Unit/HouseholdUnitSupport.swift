// HouseholdUnitSupport.swift
// Helpers for the household core's unit, golden and wall tests. Every name here starts with
// `HouseholdUnit` so the file can sit beside the other Household test files in one target.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
@testable import FernletHousehold

/// Finds the repository on disk, for tests that read source text.
enum HouseholdUnitRepoRoot {
    /// The folder that holds `FernletKit/Package.swift`, found by walking up from this file. The
    /// scratch harness reaches this file through a symlink, so the path is resolved first.
    static func url(from file: String = #filePath) -> URL? {
        var folder = URL(fileURLWithPath: file).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0 ..< 24 {
            let marker = folder.appendingPathComponent("FernletKit/Package.swift")
            if FileManager.default.fileExists(atPath: marker.path) { return folder }
            let parent = folder.deletingLastPathComponent()
            if parent.path == folder.path { return nil }
            folder = parent
        }
        return nil
    }

    /// The text of every `.swift` file under a folder given relative to the repository root, by path.
    static func swiftSources(under relative: String) -> [String: String] {
        guard let root = url() else { return [:] }
        let folder = root.appendingPathComponent(relative)
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return [:] }
        var out: [String: String] = [:]
        for case let file as URL in walker where file.pathExtension == "swift" {
            if let text = try? String(contentsOf: file, encoding: .utf8) { out[file.path] = text }
        }
        return out
    }

    /// The text of one file given relative to the repository root.
    static func source(_ relative: String) -> String? {
        guard let root = url() else { return nil }
        return try? String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }
}

/// Fixed bytes and hex, so golden inputs read plainly.
enum HouseholdUnitBytes {
    /// `count` bytes counting up from `start`, wrapping at 255.
    static func run(_ start: UInt8, _ count: Int) -> Data {
        Data((0 ..< count).map { UInt8(truncatingIfNeeded: Int(start) + $0) })
    }

    /// Bytes from lower-case hex. Anything that is not a hex digit is skipped, so a constant may be
    /// split over lines.
    static func hex(_ text: String) -> Data {
        var out = Data()
        var high: UInt8?
        for scalar in text.unicodeScalars {
            guard let digit = UInt8(String(scalar), radix: 16) else { continue }
            if let first = high {
                out.append(first << 4 | digit)
                high = nil
            } else {
                high = digit
            }
        }
        return out
    }

    /// Lower-case hex of bytes.
    static func hex(_ data: Data) -> String { HouseholdHex.string(data) }

    /// `data` with one bit pattern flipped at `index`.
    static func flipped(_ data: Data, at index: Int, mask: UInt8 = 0x01) -> Data {
        var copy = Data(data)
        copy[copy.startIndex + index] ^= mask
        return copy
    }

    static func stamp(_ milliseconds: UInt64, _ counter: UInt32 = 0, _ tieBreak: UInt64 = 7) -> HouseholdStamp {
        HouseholdStamp(milliseconds: milliseconds, counter: counter, tieBreak: tieBreak)
    }
}

/// One simulated person with one phone, signing without any actor hop.
struct HouseholdUnitPerson {
    let identity: TestHouseholdIdentity
    let member: HouseholdMemberID

    /// A person with their first phone: their member id is the digest of that phone's signing key.
    init() {
        identity = TestHouseholdIdentity()
        member = HouseholdMemberID(firstPhone: identity.keys.signing)
    }

    /// Another phone under an existing member id: a person's second phone, a new phone after the old
    /// one went, or somebody else's phone borrowing the id.
    init(member: HouseholdMemberID) {
        identity = TestHouseholdIdentity()
        self.member = member
    }

    var keys: HouseholdDeviceKeys { identity.keys }
    var device: Data { identity.keys.signing }

    /// This phone's raw signature over a transcript.
    func signature(over transcript: Data) throws -> Data {
        try identity.signingKey.signature(for: transcript)
    }

    /// Signs a drafted row.
    func sign(_ draft: HouseholdAuthoredDraft) throws -> HouseholdAuthoredRow {
        try draft.signed(with: try signature(over: draft.transcript))
    }

    /// Signs a drafted key.
    func sign(_ draft: HouseholdKeyDraft) throws -> HouseholdKey {
        try draft.signed(with: try signature(over: draft.transcript))
    }

    /// A fresh key this phone made. `ended` is the roster's digest of who had gone; by default nobody.
    func makeKey(number: UInt32, household: HouseholdID, madeAt: HouseholdStamp,
                 ended: Data = HouseholdRosterView.empty.endedDigest) throws -> HouseholdKey {
        try sign(HouseholdKeyDraft(number: number, household: household, makerMember: member,
                                   maker: device, madeAt: madeAt, ended: ended))
    }

    /// An authored row by this person.
    func row(_ kind: HouseholdRowKind, household: HouseholdID, item: HouseholdItemID, stamp: HouseholdStamp,
             body: Data, state: HouseholdRowState = .live, photoDigest: Data? = nil,
             minReader: UInt16 = HouseholdFormat.reader) throws -> HouseholdAuthoredRow {
        let header = HouseholdRowHeader(minReader: minReader, household: household, kind: kind, item: item,
                                        stamp: stamp, state: state, photoDigest: photoDigest)
        return try sign(HouseholdAuthoredDraft(header: header, author: member, device: device, body: body))
    }
}

/// Builds signed roster statements by hand, so the evaluator can be given any set in any order,
/// including sets no honest phone would write.
struct HouseholdUnitRosterKit {
    let household: HouseholdID
    let founder: HouseholdUnitPerson
    let nonce: Data
    let foundedAt: HouseholdStamp
    let foundingAccess: Data?

    /// A household founded by `founder` at `foundedAt`. Its id is the digest of that one founding statement.
    init(founder: HouseholdUnitPerson = HouseholdUnitPerson(),
         foundedAt: HouseholdStamp = HouseholdStamp(milliseconds: 1_800_000_001_000, counter: 0, tieBreak: 1),
         access: Data? = nil) {
        self.founder = founder
        self.foundedAt = foundedAt
        foundingAccess = access
        nonce = HouseholdUnitBytes.run(0x40, HouseholdStatementBody.nonceByteCount)
        let body = HouseholdStatementBody.founded(nonce: nonce, agreement: founder.keys.agreement, access: access)
        household = HouseholdStatement.householdID(founder: founder.device, member: founder.member, stamp: foundedAt, body: body)
    }

    /// Signs a statement body as a roster row and reads it back as a statement.
    func statement(_ body: Data, by signer: HouseholdUnitPerson, at stamp: HouseholdStamp,
                   household other: HouseholdID? = nil) throws -> HouseholdStatement? {
        let draft = try HouseholdStatement.draft(body: body, household: other ?? household, author: signer.member,
                                                 device: signer.device, stamp: stamp)
        return HouseholdStatement(row: try signer.sign(draft))
    }

    /// The founding statement. Every argument changes one thing about it, for tests of what a
    /// founding statement may not be.
    func founded(at stamp: HouseholdStamp? = nil, access: Data?? = nil, by signer: HouseholdUnitPerson? = nil,
                 nonce other: Data? = nil) throws -> HouseholdStatement? {
        let who = signer ?? founder
        let body = HouseholdStatementBody.founded(nonce: other ?? nonce, agreement: who.keys.agreement,
                                                  access: access ?? foundingAccess)
        return try statement(body, by: who, at: stamp ?? foundedAt)
    }

    /// `host` adds `newcomer`, who consents. `consentBy` lets a test have somebody else sign the consent.
    /// `after` names the endings of the person's earlier phones that the host relies on.
    func added(_ newcomer: HouseholdUnitPerson, host: HouseholdUnitPerson, at stamp: HouseholdStamp,
               access: Data? = nil, after: [HouseholdItemID] = [], consentBy: HouseholdUnitPerson? = nil,
               consentStamp: HouseholdStamp? = nil, consentAfter: [HouseholdItemID]? = nil) throws -> HouseholdStatement? {
        let request = HouseholdAddRequest(household: household, host: host.device, member: newcomer.member,
                                          keys: newcomer.keys, access: access, stamp: stamp, after: after)
        let consented = HouseholdAddRequest(household: household, host: host.device, member: newcomer.member,
                                            keys: newcomer.keys, access: access, stamp: consentStamp ?? stamp,
                                            after: consentAfter ?? after)
        let consent = try (consentBy ?? newcomer).signature(over: consented.consentTranscript)
        return try statement(HouseholdStatementBody.added(request, consent: consent), by: host, at: stamp)
    }

    func left(_ target: HouseholdItemID, by signer: HouseholdUnitPerson, at stamp: HouseholdStamp,
              honoring: [HouseholdItemID] = []) throws -> HouseholdStatement? {
        try statement(HouseholdStatementBody.ending(takenOut: false, target: target, honored: honoring),
                      by: signer, at: stamp)
    }

    func takenOut(_ target: HouseholdItemID, by signer: HouseholdUnitPerson, at stamp: HouseholdStamp,
                  honoring: [HouseholdItemID] = []) throws -> HouseholdStatement? {
        try statement(HouseholdStatementBody.ending(takenOut: true, target: target, honored: honoring),
                      by: signer, at: stamp)
    }

    func link(_ access: Data, by signer: HouseholdUnitPerson, at stamp: HouseholdStamp) throws -> HouseholdStatement? {
        try statement(HouseholdStatementBody.link(access: access), by: signer, at: stamp)
    }

    /// A roster holding the given statements.
    func roster(_ statements: [HouseholdStatement]) -> HouseholdRoster {
        var roster = HouseholdRoster(household: household)
        roster.insert(statements)
        return roster
    }
}

/// A key certificate written field by field, so a test can fix every byte but the signature.
enum HouseholdUnitCertificate {
    /// The certificate's bytes before its signature, as the file's layout comment and
    /// `HouseholdKeyDraft` give them.
    static func unsigned(number: UInt32, id: HouseholdKeyID, household: HouseholdID, makerMember: HouseholdMemberID,
                         maker: Data, madeAt: HouseholdStamp, secret: Data,
                         ended: Data = HouseholdRosterView.empty.endedDigest) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(1)
        writer.appendUInt32(number)
        writer.appendFixed(id.bytes)
        writer.appendFixed(household.bytes)
        writer.appendFixed(makerMember.bytes)
        writer.appendFixed(maker)
        madeAt.write(to: &writer)
        writer.appendFixed(HouseholdKey.commitment(to: secret))
        writer.appendFixed(ended)
        return writer.bytes
    }

    /// A key with a chosen number, id and secret, signed by `maker`.
    static func key(number: UInt32, id: HouseholdKeyID, household: HouseholdID, maker: HouseholdUnitPerson,
                    madeAt: HouseholdStamp, secret: Data,
                    ended: Data = HouseholdRosterView.empty.endedDigest) throws -> HouseholdKey? {
        let fields = unsigned(number: number, id: id, household: household, makerMember: maker.member,
                              maker: maker.device, madeAt: madeAt, secret: secret, ended: ended)
        let signature = try maker.signature(over: HouseholdKeyDraft.transcript(unsigned: fields))
        var writer = HouseholdByteWriter()
        writer.appendFixed(fields)
        writer.appendUInt16(UInt16(signature.count))
        writer.appendFixed(signature)
        return HouseholdKey(certificate: try HouseholdKeyCertificate.decode(writer.bytes), secret: secret)
    }
}

/// A founder's replica and the person behind it.
struct HouseholdUnitFounder {
    let person: HouseholdUnitPerson
    var replica: HouseholdReplica
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    init(now: Date = HouseholdUnitFounder.start) async throws {
        person = HouseholdUnitPerson()
        let draft = try HouseholdFoundingDraft(keys: person.keys, access: Data("founder-shelf".utf8), now: now)
        replica = try await person.identity.found(draft)
    }

    /// Writes a row this person owns.
    @discardableResult
    mutating func put(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data, photo: Data? = nil,
                      now: Date) throws -> HouseholdAuthoredRow {
        let row = try person.sign(try replica.draftAuthored(kind, item: item, body: body, photo: photo, now: now))
        try replica.commit(row)
        return row
    }

    /// Adds another person's phone, with their consent.
    @discardableResult
    mutating func add(_ newcomer: HouseholdUnitPerson, now: Date) throws -> HouseholdAuthoredRow {
        let request = try replica.makeAddRequest(member: newcomer.member, keys: newcomer.keys,
                                                 access: Data("newcomer-shelf".utf8), now: now)
        let consent = try newcomer.signature(over: request.consentTranscript)
        let row = try person.sign(try replica.draftAdd(request, consent: consent))
        try replica.commit(row)
        return row
    }

    /// Takes a person out.
    mutating func takeOut(_ member: HouseholdMemberID, now: Date) throws {
        for draft in try replica.draftTakeOut(member, now: now) {
            try replica.commit(try person.sign(draft))
        }
    }

    /// Makes a new key and takes it into the ring.
    @discardableResult
    mutating func makeKey(now: Date) throws -> HouseholdKey {
        let key = try person.sign(replica.draftKey(now: now))
        replica.accept(key)
        return key
    }

    /// Stands in for a carrier that saves everything asked of it: seals the outbox, and tells the
    /// replica each record is on the shelf under a fresh version mark. Returns what was sent.
    @discardableResult
    mutating func upload(now: Date, photos: [Data: Data] = [:]) throws -> HouseholdOutbox {
        let outbox = replica.outbox(now: now)
        var saved: [HouseholdSealedRecord] = []
        for item in outbox.items {
            var record = try replica.seal(item, photo: item.row.header.photoDigest.flatMap { photos[$0] })
            record.changeTag = "saved-\(HouseholdUnitBytes.hex(Data(item.row.digest.prefix(4))))"
            saved.append(record)
        }
        replica.apply(HouseholdSaveOutcome(saved: saved, removedNames: outbox.removals), sent: outbox, now: now)
        return outbox
    }
}

/// A stand-in for the local store: applies drained changes to a stored state the way a store would.
enum HouseholdUnitStore {
    static func apply(_ changes: HouseholdStoreChanges, to state: inout HouseholdPersistedState) {
        if let meta = changes.meta { state.meta = meta }
        if let secrets = changes.secrets { state.secrets = secrets }
        for (name, bytes) in changes.rows {
            state.rows[name] = bytes
        }
        for (key, holding) in changes.holdings {
            state.holdings[key] = holding
        }
    }
}

/// A small fixed-seed generator, so a shuffle that fails can be run again.
struct HouseholdUnitSeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed &+ 0x9e37_79b9_7f4a_7c15 }

    mutating func next() -> UInt64 {
        // SplitMix64.
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}
