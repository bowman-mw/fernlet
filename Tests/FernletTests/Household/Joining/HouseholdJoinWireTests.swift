import CryptoKit
import FernletConnections
import FernletCrypto
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import FernletHousehold
@testable import FernletSocial

/// Household step 2c, the joining wire: every kind round-trips under the one token and breaks no bound; a body that
/// breaks one is refused whole, and so is one past 6 MiB; the stamp's bytes keep every bit; the consent the newcomer
/// writes is the core's own transcript, byte for byte; and the hand-over carries the roster and keys always, the
/// newest text rows up to 4 MB, never key wraps, in a body under the decode bound.
@Suite(.serialized)
struct HouseholdJoinWireTests {
    private static let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555") ?? UUID()

    private static let ask = HouseholdJoinAsk(
        householdName: "Maple Street", host: HouseholdJoinPerson(name: "Mike", look: Data([7])),
        residents: [HouseholdJoinPerson(name: "Mike", look: nil)], alsoAsked: ["Sam"], sharing: .basics, asMember: nil)

    /// One of each kind, well formed.
    private static var everyKind: [HouseholdJoinPayload] {
        [
            .ask(ask, id: id),
            .answer(.yes(HouseholdJoinPerson(name: "Rae", look: nil), account: Data("acct".utf8)), id: id),
            .answer(.notYet, id: id),
            .handover(HouseholdJoinHandover(household: Data(count: 16), member: Data(count: 16), nameKey: Data(count: 32),
                                            ring: Data([1]), rows: [Data([2])]), id: id),
            .ready(HouseholdJoinReady(access: nil), id: id),
            .request(HouseholdJoinRequest(stamp: HouseholdStamp(milliseconds: 1, counter: 2, tieBreak: 3),
                                          after: [.random()]), id: id),
            .consent(HouseholdJoinConsent(signature: Data(count: 64)), id: id),
            .added(HouseholdJoinAdded(rows: [Data([3])]), id: id),
            .withdraw(id: id)
        ]
    }

    @Test func everyKindRoundTripsWellFormed() throws {
        let kinds = Self.everyKind
        #expect(Set(kinds.map(\.kind)) == Set(HouseholdJoinPayload.Kind.allCases), "every kind is sampled")
        // R2: bounded by the samples.
        for payload in kinds {
            #expect(payload.isWellFormed, "\(payload.kind) is malformed")
            let bytes = try #require(payload.encoded())
            #expect(bytes.first == 0x7B, "\(payload.kind) is not a JSON object")
            #expect(HouseholdJoinPayload.decoded(from: bytes) == payload, "\(payload.kind) did not round-trip")
        }
    }

    /// The kinds' raw values and the version are frozen wire bytes, and each kind's direction is fixed.
    @Test func theKindsAreFrozen() {
        #expect(HouseholdJoinPayload.Kind.allCases.map(\.rawValue)
            == ["ask", "answer", "handover", "ready", "request", "consent", "added", "withdraw"])
        #expect(HouseholdJoinPayload.Kind.allCases.filter(\.isFromHost).map(\.rawValue)
            == ["ask", "handover", "request", "added", "withdraw"])
        #expect(HouseholdJoinPayload.currentVersion == 1 && HouseholdJoinPayload.maxPlaintextBytes == 6 * 1_024 * 1_024)
        #expect(PayloadType.householdJoin.rawValue == "fernlet.household.join.v1")
        #expect(ProximityCapability.household.rawValue == "household")
    }

    /// The ask carries no key, row or link: its encoded fields are exactly the ask's own.
    @Test func theAskCarriesNoKeyRowOrLink() throws {
        let bytes = try JSONEncoder().encode(Self.ask)
        let object = try #require(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        #expect(Set(object.keys) == ["householdName", "host", "residents", "alsoAsked", "sharing"])
    }

    /// A body that breaks one bound is refused whole.
    @Test func aBodyThatBreaksABoundIsRefused() throws {
        let long = String(repeating: "a", count: 61)
        let person = HouseholdJoinPerson(name: "Rae", look: nil)
        let bad: [HouseholdJoinPayload] = [
            .ask(HouseholdJoinAsk(householdName: long, host: person, residents: [person], alsoAsked: [], sharing: .basics,
                                  asMember: nil), id: Self.id),
            .ask(HouseholdJoinAsk(householdName: "M", host: person, residents: [], alsoAsked: [], sharing: .basics,
                                  asMember: nil), id: Self.id),
            .ask(HouseholdJoinAsk(householdName: "M", host: person, residents: Array(repeating: person, count: 9),
                                  alsoAsked: [], sharing: .basics, asMember: nil), id: Self.id),
            .answer(.yes(HouseholdJoinPerson(name: "", look: nil), account: nil), id: Self.id),
            .answer(.yes(HouseholdJoinPerson(name: "Rae", look: Data(count: 4_097)), account: nil), id: Self.id),
            .answer(.yes(person, account: Data(count: 1_025)), id: Self.id),
            .handover(HouseholdJoinHandover(household: Data(count: 15), member: Data(count: 16), nameKey: Data(count: 32),
                                            ring: Data([1]), rows: []), id: Self.id),
            .handover(HouseholdJoinHandover(household: Data(count: 16), member: Data(count: 16), nameKey: Data(count: 31),
                                            ring: Data([1]), rows: []), id: Self.id),
            .ready(HouseholdJoinReady(access: Data(count: 1_025)), id: Self.id),
            .request(HouseholdJoinRequest(stamp: HouseholdStamp(milliseconds: 1, counter: 0, tieBreak: 0),
                                          after: (0 ..< 25).map { _ in .random() }), id: Self.id),
            .consent(HouseholdJoinConsent(signature: Data(count: 63)), id: Self.id),
            .added(HouseholdJoinAdded(rows: []), id: Self.id)
        ]
        // R2: bounded by the samples.
        for payload in bad {
            #expect(!payload.isWellFormed && payload.encoded() == nil, "\(payload.kind) broke a bound and passed")
            let bytes = try JSONEncoder().encode(payload)
            #expect(HouseholdJoinPayload.decoded(from: bytes) == nil, "\(payload.kind) broke a bound and decoded")
        }
    }

    /// Two parts, a part of the wrong kind, another version, a stamp of the wrong length and a withdrawal with a
    /// part are refused at the door; so is a body past 6 MiB, before it is decoded.
    @Test func aMalformedEnvelopeIsRefusedAtTheDoor() throws {
        let ask = try JSONEncoder().encode(HouseholdJoinPayload.ask(Self.ask, id: Self.id))
        var object = try #require(try JSONSerialization.jsonObject(with: ask) as? [String: Any])
        let answer = try JSONSerialization.jsonObject(with: JSONEncoder().encode(HouseholdJoinAnswer.notYet))
        func refused(_ change: ([String: Any]) -> [String: Any]) throws -> Bool {
            let bytes = try JSONSerialization.data(withJSONObject: change(object))
            return HouseholdJoinPayload.decoded(from: bytes) == nil
        }
        #expect(try refused { var o = $0; o["answer"] = answer; return o }, "two parts")
        #expect(try refused { var o = $0; o["kind"] = "answer"; return o }, "a part of another kind")
        #expect(try refused { var o = $0; o["version"] = 2; return o }, "another version")
        #expect(try refused { var o = $0; o["kind"] = "withdraw"; return o }, "a withdrawal with a part")
        #expect(try refused { var o = $0; o["kind"] = "join"; return o }, "a kind this build has not")
        object["ask"] = nil
        object["kind"] = "request"
        object["request"] = ["stamp": Data(count: 19).base64EncodedString(), "after": [String]()]
        #expect(try refused { $0 }, "a stamp of 19 bytes")
        var big = Data("{\"version\":1,\"kind\":\"withdraw\",\"askID\":\"\(Self.id.uuidString)\",\"pad\":\"".utf8)
        big.append(Data(repeating: 0x61, count: HouseholdJoinPayload.maxPlaintextBytes))
        big.append(Data("\"}".utf8))
        #expect(HouseholdJoinPayload.decoded(from: big) == nil, "past the decode bound")
        #expect(HouseholdJoinPayload.decoded(from: Data()) == nil)
    }

    /// A stamp's 20 bytes keep every bit of the 64-bit tie-break, which a JSON number would not.
    @Test func theStampKeepsEveryBit() throws {
        let stamp = HouseholdStamp(milliseconds: 1_800_000_000_123, counter: .max, tieBreak: .max - 1)
        let bytes = HouseholdJoinStamp.bytes(stamp)
        #expect(bytes.count == 20 && HouseholdJoinStamp.stamp(bytes) == stamp)
        var writer = HouseholdByteWriter()
        stamp.write(to: &writer)
        #expect(writer.bytes == bytes, "the core's own layout")
        #expect(HouseholdJoinStamp.stamp(bytes.dropLast()) == nil)
        let request = HouseholdJoinRequest(stamp: stamp, after: [])
        let decoded = try JSONDecoder().decode(HouseholdJoinRequest.self, from: JSONEncoder().encode(request))
        #expect(decoded.householdStamp == stamp)
    }

    /// The consent the newcomer writes is the core's `consentTranscript`, byte for byte, for requests with and
    /// without a way in and with any number of endings up to the cap.
    @Test func theNewcomersConsentIsTheCoresTranscript() throws {
        // R2: bounded by twenty requests.
        for index in 0 ..< 20 {
            let host = TestHouseholdIdentity(), newcomer = TestHouseholdIdentity()
            let request = HouseholdAddRequest(
                household: .random(), host: host.keys.signing, member: .random(), keys: newcomer.keys,
                access: index.isMultiple(of: 3) ? nil : Data((0 ..< index * 7).map { UInt8(truncatingIfNeeded: $0) }),
                stamp: HouseholdStamp(milliseconds: UInt64.random(in: 0 ... .max), counter: .random(in: 0 ... .max),
                                      tieBreak: .random(in: 0 ... .max)),
                after: (0 ..< index % 25).map { _ in .random() })
            let mirrored = HouseholdJoinConsentTranscript.bytes(
                household: request.household, host: request.host, member: request.member, keys: request.keys,
                access: request.access, stamp: request.stamp, after: request.after)
            #expect(mirrored == request.consentTranscript, "request \(index) differs")
        }
    }

    /// A consent the newcomer signs over its own transcript, through its identity under the roster purpose, is one
    /// the core accepts in the `added` it signs.
    @Test func aConsentOverTheMirrorLandsInAnAddedTheCoreAccepts() async throws {
        let founder = TestHouseholdIdentity(), newcomer = TestHouseholdIdentity()
        let draft = try HouseholdFoundingDraft(keys: founder.keys, access: nil, now: Date())
        var replica = try await founder.found(draft)
        let member = HouseholdMemberID(firstPhone: newcomer.keys.signing)
        let request = try replica.makeAddRequest(member: member, keys: newcomer.keys, access: Data("w".utf8), now: Date())
        let transcript = HouseholdJoinConsentTranscript.bytes(
            household: replica.household, host: founder.keys.signing, member: member, keys: newcomer.keys,
            access: Data("w".utf8), stamp: request.stamp, after: request.after)
        let consent = try await newcomer.sign(transcript, purpose: FernletCryptoPurpose.Signature.householdRosterV1)
        let row = try await founder.sign(try replica.draftAdd(request, consent: consent))
        try replica.commit(row)
        #expect(replica.roster.view.isCurrent(device: newcomer.keys.signing, of: member))
    }
}

/// The bounded hand-over: the roster and keys always, member, name and sharing rows first, then the newest text rows
/// up to 4 MB, never key wraps, in a body under the decode bound; and a join of a household larger than that leaves
/// the newcomer with the newest.
@Suite(.serialized) @MainActor
struct HouseholdJoinHandoverBoundTests {
    private static let rowBody = 60_000

    /// A household of Mike's with eighty recipes of 60 KB each (4.8 MB), a name row and one key wrap.
    private func largeHousehold(_ rig: JoinRig) async throws -> HouseholdSession {
        let session = try await rig.found("mike", account: "acct-mike")
        let now = rig.clock
        try await session.edit { replica in
            try replica.putJoint(.householdName, item: .random(), body: Data("Maple Street".utf8), now: now)
        }
        // R2: bounded by eighty recipes.
        for index in 0 ..< 80 {
            let body = Data(repeating: UInt8(truncatingIfNeeded: index), count: Self.rowBody)
            try await session.put(.recipe, item: .random(), body: body, now: rig.clock.addingTimeInterval(Double(index)))
        }
        return session
    }

    @Test func aHandoverKeepsTheRosterAndTheNewestRowsWithinTheBounds() async throws {
        let rig = JoinRig()
        defer { rig.forget() }
        try rig.phone("mike")
        let session = try await largeHousehold(rig)
        _ = await session.refresh(now: rig.clock.addingTimeInterval(100))
        let replica = await session.replica
        let ring = replica.ring.encoded()
        let selection = try #require(HouseholdJoinHandoverBudget.select(from: replica, ring: ring))
        let rows = try selection.rows.map { try HouseholdLastingRow.decode($0) }
        let kinds = rows.map { $0.header.kind.known }
        let rosterCount = replica.rows.values.filter { $0.header.kind.known == .roster }.count
        #expect(kinds.filter { $0 == .roster }.count == rosterCount, "every roster statement")
        #expect(!kinds.contains(.keyWrap), "never a key wrap")
        #expect(kinds.contains(.householdName), "the name goes first among the rest")
        let recipes = rows.filter { $0.header.kind.known == .recipe }
        let recipeBytes = recipes.reduce(0) { $0 + $1.bytes.count }
        #expect(recipeBytes <= HouseholdJoinHandoverBudget.rowBytes && recipes.count < 80 && selection.leftOut > 0)
        let held = replica.rows.values.filter { $0.header.kind.known == .recipe }.map(\.header.stamp).sorted(by: >)
        #expect(recipes.map(\.header.stamp) == Array(held.prefix(recipes.count)), "the newest, newest first")
        let payload = HouseholdJoinPayload.handover(
            HouseholdJoinHandover(household: replica.household.bytes, member: Data(count: 16), nameKey: replica.namer.nameKey,
                                  ring: ring, rows: selection.rows), id: UUID())
        let bytes = try #require(payload.encoded(), "the body is under the decode bound")
        #expect(bytes.count <= HouseholdJoinPayload.maxPlaintextBytes && HouseholdJoinPayload.decoded(from: bytes) != nil)
    }

    /// The roster and keys are never cut: when they alone would pass the bound, nothing is handed over.
    @Test func aRosterThatWouldNotFitIsNeverCut() async throws {
        let rig = JoinRig()
        defer { rig.forget() }
        try rig.phone("mike")
        let session = try await rig.found("mike", account: "acct-mike")
        let replica = await session.replica
        #expect(HouseholdJoinHandoverBudget.select(from: replica, ring: Data(count: 5 * 1_024 * 1_024)) == nil)
        #expect(HouseholdJoinHandoverBudget.select(from: replica, ring: replica.ring.encoded()) != nil)
    }

    /// A join of a household past the bound hands the newcomer the newest recipes, and the rest stay on the shelf.
    @Test func aLargeHouseholdJoinsWithTheNewest() async throws {
        let rig = JoinRig()
        defer { rig.forget() }
        let mike = try rig.phone("mike"), rae = try rig.phone("rae")
        rig.link("mike", "rae")
        let session = try await largeHousehold(rig)
        mike.session = session
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.joined != nil })
        let joined = try #require(rae.joined)
        let handed = joined.visibleRows(of: .recipe)
        #expect(!handed.isEmpty && handed.count < 80, "some, not all")
        let hostStamps = await session.replica.visibleRows(of: .recipe).map(\.row.header.stamp).sorted(by: >)
        #expect(handed.map(\.row.header.stamp).sorted(by: >) == Array(hostStamps.prefix(handed.count)), "the newest")
    }
}
