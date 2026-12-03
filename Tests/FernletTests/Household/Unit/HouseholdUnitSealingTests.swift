// HouseholdUnitSealingTests.swift
// Record names and the sealed payload (plan section 2, "A shelf's records": "A record's name is an
// HMAC of (kind, author, item) under a name key ... Payloads are padded to fixed sizes (1, 2, 4, 8 …
// KB)"; section 4, "The key": "with the household, record name and key id as additional data").

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitRecordNameTests {
    private let namer = HouseholdRecordNamer(nameKey: HouseholdUnitBytes.run(0, 32))
    private let author = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xa0, 16))
    private let item = HouseholdItemID(unchecked: HouseholdUnitBytes.run(0xb0, 16))

    @Test func aNameKeyIsThirtyTwoBytesOrNothing() {
        #expect(HouseholdRecordNamer(nameKey: Data(count: 31)) == nil)
        #expect(HouseholdRecordNamer(nameKey: Data(count: 33)) == nil)
        #expect(HouseholdRecordNamer(nameKey: Data()) == nil)
        #expect(namer?.nameKey == HouseholdUnitBytes.run(0, 32))
    }

    @Test func aNameIsStableForTheSameKindAuthorAndItem() throws {
        let namer = try #require(namer)
        let again = try #require(HouseholdRecordNamer(nameKey: HouseholdUnitBytes.run(0, 32)))
        let recipe = HouseholdRowKind(.recipe)
        #expect(namer.name(kind: recipe, author: author, item: item) == namer.name(kind: recipe, author: author, item: item))
        #expect(namer.name(kind: recipe, author: author, item: item) == again.name(kind: recipe, author: author, item: item))
        let grocery = HouseholdRowKind(.grocery)
        #expect(namer.name(kind: grocery, author: nil, item: item) == again.name(kind: grocery, author: nil, item: item))
    }

    @Test func aNameIsSixtyFourLowerCaseHexCharacters() throws {
        let namer = try #require(namer)
        let names = [namer.name(kind: HouseholdRowKind(.recipe), author: author, item: item),
                     namer.name(kind: HouseholdRowKind(.grocery), author: nil, item: item)]
        for name in names {
            #expect(name.utf8.count == 64)
            #expect(name.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) })
        }
    }

    @Test func aDifferentKindAuthorItemOrNameKeyGivesADifferentName() throws {
        let namer = try #require(namer)
        let recipe = HouseholdRowKind(.recipe)
        let base = namer.name(kind: recipe, author: author, item: item)
        var names: Set<String> = [base]
        names.insert(namer.name(kind: HouseholdRowKind(.product), author: author, item: item))
        names.insert(namer.name(kind: HouseholdRowKind(.food), author: author, item: item))
        var otherAuthor = author.bytes
        otherAuthor[15] ^= 1
        names.insert(namer.name(kind: recipe, author: HouseholdMemberID(unchecked: otherAuthor), item: item))
        var otherItem = item.bytes
        otherItem[0] ^= 0x80
        names.insert(namer.name(kind: recipe, author: author, item: HouseholdItemID(unchecked: otherItem)))
        var otherKey = HouseholdUnitBytes.run(0, 32)
        otherKey[31] ^= 1
        let otherNamer = try #require(HouseholdRecordNamer(nameKey: otherKey))
        names.insert(otherNamer.name(kind: recipe, author: author, item: item))
        #expect(names.count == 6)
    }

    @Test func everyKnownKindHasItsOwnNameForOneItem() throws {
        let namer = try #require(namer)
        var names: Set<String> = []
        for kind in HouseholdKnownKind.allCases {
            names.insert(namer.name(kind: HouseholdRowKind(kind), author: kind.rowClass == .authored ? author : nil, item: item))
        }
        #expect(names.count == HouseholdKnownKind.allCases.count)
    }

    @Test func anAuthoredAndAJointRowOfOneKindTokenAndItemNeverShareAName() throws {
        let namer = try #require(namer)
        // Only a kind this build does not know can arrive in both classes.
        let kind = try #require(HouseholdRowKind(token: "later-kind"))
        let joint = namer.name(kind: kind, author: nil, item: item)
        var seen: Set<String> = [joint]
        let authors = [author, HouseholdMemberID(unchecked: Data(count: 16)), HouseholdMemberID(unchecked: item.bytes),
                       HouseholdMemberID(unchecked: Data(repeating: 0xff, count: 16))]
        for author in authors {
            let authored = namer.name(kind: kind, author: author, item: item)
            #expect(authored != joint)
            seen.insert(authored)
        }
        #expect(seen.count == authors.count + 1)
    }

    @Test func aRowsNameIsTheNameOfItsKindAuthorAndItem() throws {
        let namer = try #require(namer)
        let person = HouseholdUnitPerson(member: author)
        let household = HouseholdID.random()
        let stamp = HouseholdUnitBytes.stamp(5)
        let authored = try person.row(HouseholdRowKind(.recipe), household: household, item: item, stamp: stamp, body: Data())
        #expect(namer.name(for: .authored(authored)) == namer.name(kind: HouseholdRowKind(.recipe), author: author, item: item))
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.grocery), item: item, stamp: stamp)
        let joint = try HouseholdJointRow(header: header, body: Data())
        #expect(namer.name(for: .joint(joint)) == namer.name(kind: HouseholdRowKind(.grocery), author: nil, item: item))
        // The name does not move when the row is edited, removed, or written by another of the author's phones.
        let later = try HouseholdUnitPerson(member: author).row(HouseholdRowKind(.recipe), household: household, item: item,
                                                                 stamp: HouseholdUnitBytes.stamp(9), body: Data("x".utf8),
                                                                 state: .removed)
        #expect(namer.name(for: .authored(later)) == namer.name(for: .authored(authored)))
    }
}

@Suite struct HouseholdUnitSealingTests {
    private let household = HouseholdID(unchecked: HouseholdUnitBytes.run(0x10, 16))
    private let name = String(repeating: "ab", count: 32)
    private let shelf = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xd0, 16))
    private let stamp = HouseholdUnitBytes.stamp(1_800_000_000_000)
    private static let bucketSizes = [1, 2, 4, 8, 16, 32, 64, 128, 256].map { $0 * 1024 }
    /// Version byte, key id, nonce, tag, and the 32-bit length inside the plaintext.
    private static let fixedCost = 1 + 16 + 12 + 16 + 4

    private func makeKey(_ person: HouseholdUnitPerson = HouseholdUnitPerson()) throws -> HouseholdKey {
        try person.makeKey(number: 1, household: household, madeAt: stamp)
    }

    @Test func everyPayloadIsOneOfNineSizesAtAndAroundEachEdge() throws {
        let key = try makeKey()
        var sizes: [Int] = [0, 1, 2, 100]
        for bucket in Self.bucketSizes {
            let most = bucket - Self.fixedCost
            sizes += [most - 1, most, most + 1]
        }
        for size in sizes where size + Self.fixedCost <= 256 * 1024 {
            let value = HouseholdUnitBytes.run(UInt8(truncatingIfNeeded: size), size)
            let payload = try HouseholdSealer.seal(value, name: name, shelf: shelf, household: household, key: key)
            let expected = try #require(Self.bucketSizes.first { size + Self.fixedCost <= $0 })
            #expect(payload.count == expected, "a value of \(size) bytes sealed to \(payload.count)")
            #expect(HouseholdSealer.bucket(for: size) == expected)
            #expect(try HouseholdSealer.open(payload, name: name, shelf: shelf, household: household, key: key) == value)
        }
    }

    @Test func aRealRowOfAnySizeSealsToOneOfTheNineSizes() throws {
        let person = HouseholdUnitPerson()
        let key = try makeKey(person)
        let item = HouseholdItemID.random()
        var seen: Set<Int> = []
        for bodySize in [0, 1, 700, 800, 900, 1_000, 1_800, 2_000, 4_000, 8_000, 16_000, 32_000, 65_000, 64 * 1024] {
            let row = try person.row(HouseholdRowKind(.recipe), household: household, item: item, stamp: stamp,
                                     body: Data(count: bodySize))
            let payload = try HouseholdSealer.seal(row.bytes, name: name, shelf: shelf, household: household, key: key)
            #expect(Self.bucketSizes.contains(payload.count), "\(bodySize) byte body sealed to \(payload.count)")
            #expect(payload.count >= row.bytes.count + Self.fixedCost)
            #expect(payload.count < 2 * (row.bytes.count + Self.fixedCost) || payload.count == 1024)
            seen.insert(payload.count)
        }
        // The largest row there can be (a 64 KB body) fits with room to spare.
        #expect(seen.max() == 128 * 1024)
        #expect(seen.min() == 1024)
    }

    @Test func aValueTooLargeToFitGivesTooLarge() throws {
        let key = try makeKey()
        let most = 256 * 1024 - Self.fixedCost
        #expect(try HouseholdSealer.seal(Data(count: most), name: name, shelf: shelf, household: household, key: key).count == 256 * 1024)
        #expect(throws: HouseholdCryptoError.tooLarge) {
            try HouseholdSealer.seal(Data(count: most + 1), name: name, shelf: shelf, household: household, key: key)
        }
        #expect(throws: HouseholdCryptoError.tooLarge) {
            try HouseholdSealer.seal(Data(count: 1024 * 1024), name: name, shelf: shelf, household: household, key: key)
        }
        #expect(HouseholdSealer.bucket(for: most + 1) == nil)
    }

    @Test func aPhotoUpToTwoHundredKilobytesSealsAndOneByteMoreIsTooLarge() throws {
        let key = try makeKey()
        let photo = HouseholdUnitBytes.run(3, HouseholdBounds.maxPhotoBytes)
        let payload = try HouseholdSealer.sealPhoto(photo, name: name, shelf: shelf, household: household, key: key)
        #expect(payload.count == 256 * 1024)
        #expect(try HouseholdSealer.openPhoto(payload, name: name, shelf: shelf, household: household, key: key) == photo)
        #expect(throws: HouseholdCryptoError.tooLarge) {
            try HouseholdSealer.sealPhoto(photo + Data([0]), name: name, shelf: shelf, household: household, key: key)
        }
        let small = try HouseholdSealer.sealPhoto(Data("tiny".utf8), name: name, shelf: shelf, household: household, key: key)
        #expect(small.count == 1024)
    }

    @Test func aPayloadStartsWithItsVersionAndKeyIdAndHidesTheRest() throws {
        let key = try makeKey()
        let value = Data("a recipe for soup, with leeks".utf8)
        let payload = try HouseholdSealer.seal(value, name: name, shelf: shelf, household: household, key: key)
        #expect(payload.first == 1)
        #expect(payload.dropFirst().prefix(16) == key.certificate.id.bytes)
        #expect(HouseholdSealer.keyID(ofPayload: payload) == key.certificate.id)
        #expect(payload.range(of: Data("soup".utf8)) == nil)
        // Sealing twice gives different bytes (a fresh nonce) of the same size.
        let again = try HouseholdSealer.seal(value, name: name, shelf: shelf, household: household, key: key)
        #expect(again != payload)
        #expect(again.count == payload.count)
    }

    @Test func openFailsForADifferentRecordName() throws {
        let key = try makeKey()
        let payload = try HouseholdSealer.seal(Data("row".utf8), name: name, shelf: shelf, household: household, key: key)
        let other = String(repeating: "ab", count: 31) + "ac"
        #expect(throws: HouseholdCryptoError.openFailed) { try HouseholdSealer.open(payload, name: other, shelf: shelf, household: household, key: key) }
        #expect(throws: HouseholdCryptoError.openFailed) { try HouseholdSealer.open(payload, name: "", shelf: shelf, household: household, key: key) }
    }

    @Test func openFailsForADifferentHousehold() throws {
        let key = try makeKey()
        let payload = try HouseholdSealer.seal(Data("row".utf8), name: name, shelf: shelf, household: household, key: key)
        var bytes = household.bytes
        bytes[0] ^= 1
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(payload, name: name, shelf: shelf, household: HouseholdID(unchecked: bytes), key: key)
        }
    }

    @Test func openFailsOnADifferentShelf() throws {
        // A record copied from one person's shelf to another's does not open there, row or photo.
        let key = try makeKey()
        let payload = try HouseholdSealer.seal(Data("row".utf8), name: name, shelf: shelf, household: household, key: key)
        let photo = try HouseholdSealer.sealPhoto(Data("photo".utf8), name: name, shelf: shelf, household: household, key: key)
        var bytes = shelf.bytes
        bytes[15] ^= 1
        let other = HouseholdMemberID(unchecked: bytes)
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(payload, name: name, shelf: other, household: household, key: key)
        }
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.openPhoto(photo, name: name, shelf: other, household: household, key: key)
        }
        // The shelf and the household are separate fields: swapping their bytes does not open either.
        let swappedShelf = HouseholdMemberID(unchecked: household.bytes)
        let swappedHousehold = HouseholdID(unchecked: shelf.bytes)
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(payload, name: name, shelf: swappedShelf, household: swappedHousehold, key: key)
        }
        #expect(try HouseholdSealer.open(payload, name: name, shelf: shelf, household: household, key: key) == Data("row".utf8))
    }

    @Test func aRecordFromOneShelfIsRefusedWhenItIsReadFromAnother() async throws {
        // Through the replica: the founder's own sealed record, offered back as if it sat on another member's shelf.
        var founder = try await HouseholdUnitFounder()
        let other = HouseholdUnitPerson()
        let now = HouseholdUnitFounder.start.addingTimeInterval(60)
        try founder.add(other, now: now)
        let item = HouseholdItemID.random()
        try founder.replica.putJoint(.grocery, item: item, body: Data("leeks".utf8), now: now)
        let name = founder.replica.namer.name(kind: HouseholdRowKind(.grocery), author: nil, item: item)
        let outboxItem = try #require(founder.replica.outbox(now: now).items.first { $0.name == name })
        let record = try founder.replica.seal(outboxItem, photo: nil)

        var reader = founder.replica
        reader.rows[name] = nil
        let moved = HouseholdShelfChanges(member: other.member.bytes, state: .readable, changed: [record])
        let own = HouseholdShelfChanges(member: reader.me.bytes, state: .readable)
        let refused = reader.ingest(HouseholdFetchResult(own: own, others: [moved]), now: now)
        #expect(refused.recordsRefused == 1)
        #expect(refused.rowsTaken == 0)
        #expect(reader.rows[name] == nil)
        // On the shelf it was sealed for, it is read.
        let inPlace = HouseholdShelfChanges(member: reader.me.bytes, state: .readable, changed: [record])
        let taken = reader.ingest(HouseholdFetchResult(own: inPlace, others: []), now: now)
        #expect(taken.recordsRefused == 0)
        #expect(reader.rows[name]?.body == Data("leeks".utf8))
    }

    @Test func openFailsForADifferentKey() throws {
        let person = HouseholdUnitPerson()
        let key = try makeKey(person)
        let payload = try HouseholdSealer.seal(Data("row".utf8), name: name, shelf: shelf, household: household, key: key)
        // Another key with its own id: refused by the id in the payload.
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(payload, name: name, shelf: shelf, household: household, key: try makeKey(person))
        }
        // Another secret under the same id: refused by the cipher, not only by the id check.
        let sameID = try #require(try HouseholdUnitCertificate.key(number: 1, id: key.certificate.id, household: household,
                                                                   maker: person, madeAt: stamp,
                                                                   secret: HouseholdUnitBytes.run(9, 32)))
        #expect(sameID.certificate.id == key.certificate.id)
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(payload, name: name, shelf: shelf, household: household, key: sameID)
        }
        // The same secret under another id: the id is in the key derivation and the authenticated data.
        let sameSecret = try #require(try HouseholdUnitCertificate.key(number: 1, id: .random(), household: household,
                                                                       maker: person, madeAt: stamp, secret: key.secret))
        var relabelled = payload
        relabelled.replaceSubrange(relabelled.startIndex + 1 ..< relabelled.startIndex + 17, with: sameSecret.certificate.id.bytes)
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(relabelled, name: name, shelf: shelf, household: household, key: sameSecret)
        }
    }

    @Test func openFailsForAFlippedByteAnywhere() throws {
        let key = try makeKey()
        let payload = try HouseholdSealer.seal(Data("row".utf8), name: name, shelf: shelf, household: household, key: key)
        #expect(payload.count == 1024)
        var opened: [Int] = []
        for index in 0 ..< payload.count {
            let changed = HouseholdUnitBytes.flipped(payload, at: index)
            if (try? HouseholdSealer.open(changed, name: name, shelf: shelf, household: household, key: key)) != nil { opened.append(index) }
        }
        #expect(opened.isEmpty, "a payload changed at byte \(opened) still opened")
    }

    @Test func openFailsForATruncatedOrExtendedPayload() throws {
        let key = try makeKey()
        let payload = try HouseholdSealer.seal(Data("row".utf8), name: name, shelf: shelf, household: household, key: key)
        for count in [0, 1, 16, 17, 44, 45, 46, 512, 1022, 1023] {
            #expect(throws: HouseholdCryptoError.openFailed, "\(count) bytes") {
                try HouseholdSealer.open(Data(payload.prefix(count)), name: name, shelf: shelf, household: household, key: key)
            }
        }
        #expect(throws: HouseholdCryptoError.openFailed) {
            try HouseholdSealer.open(payload + Data([0]), name: name, shelf: shelf, household: household, key: key)
        }
        #expect(HouseholdSealer.keyID(ofPayload: Data(payload.prefix(44))) == nil)
        var otherVersion = payload
        otherVersion[otherVersion.startIndex] = 2
        #expect(HouseholdSealer.keyID(ofPayload: otherVersion) == nil)
    }

    @Test func aSealedPhotoDoesNotOpenAsARowAndASealedRowDoesNotOpenAsAPhoto() throws {
        let key = try makeKey()
        let bytes = Data("the same bytes".utf8)
        let asRow = try HouseholdSealer.seal(bytes, name: name, shelf: shelf, household: household, key: key)
        let asPhoto = try HouseholdSealer.sealPhoto(bytes, name: name, shelf: shelf, household: household, key: key)
        #expect(try HouseholdSealer.open(asRow, name: name, shelf: shelf, household: household, key: key) == bytes)
        #expect(try HouseholdSealer.openPhoto(asPhoto, name: name, shelf: shelf, household: household, key: key) == bytes)
        #expect(throws: HouseholdCryptoError.openFailed) { try HouseholdSealer.open(asPhoto, name: name, shelf: shelf, household: household, key: key) }
        #expect(throws: HouseholdCryptoError.openFailed) { try HouseholdSealer.openPhoto(asRow, name: name, shelf: shelf, household: household, key: key) }
    }

    @Test func thePhotoDigestIsNotTheRowDigestOfTheSameBytes() throws {
        let bytes = Data("the same bytes".utf8)
        let header = HouseholdRowHeader(household: household, kind: HouseholdRowKind(.grocery), item: .random(), stamp: stamp)
        let row = HouseholdLastingRow.joint(try HouseholdJointRow(header: header, body: bytes))
        #expect(HouseholdSealer.photoDigest(row.bytes) != row.digest)
        #expect(HouseholdSealer.photoDigest(bytes).count == 32)
        #expect(HouseholdSealer.photoDigest(bytes) != HouseholdSealer.photoDigest(bytes + Data([0])))
    }

    // MARK: - Through the replica

    @Test func theReplicaSealsARowWithItsPhotoAndRefusesAnyOtherPhoto() async throws {
        var founder = try await HouseholdUnitFounder()
        let now = HouseholdUnitFounder.start.addingTimeInterval(60)
        let item = HouseholdItemID.random()
        let photo = HouseholdUnitBytes.run(0x55, 9_000)
        let row = try founder.put(.recipe, item: item, body: Data("soup".utf8), photo: photo, now: now)
        #expect(row.header.photoDigest == HouseholdSealer.photoDigest(photo))

        let outbox = founder.replica.outbox(now: now)
        let name = founder.replica.namer.name(for: .authored(row))
        let outboxItem = try #require(outbox.items.first { $0.name == name })

        // The photo digest binds: a wrong photo, or none, is refused.
        var wrong = photo
        wrong[100] ^= 1
        #expect(throws: HouseholdCryptoError.self) { try founder.replica.seal(outboxItem, photo: wrong) }
        #expect(throws: HouseholdCryptoError.self) { try founder.replica.seal(outboxItem, photo: nil) }
        #expect(throws: HouseholdCryptoError.self) { try founder.replica.seal(outboxItem, photo: Data()) }

        let record = try founder.replica.seal(outboxItem, photo: photo)
        #expect(record.name == name)
        #expect(Self.bucketSizes.contains(record.payload.count))
        let sealedPhoto = try #require(record.photo)
        #expect(Self.bucketSizes.contains(sealedPhoto.count))
        let key = try #require(founder.replica.writeKey)
        #expect(try HouseholdSealer.open(record.payload, name: name, shelf: founder.replica.me, household: founder.replica.household, key: key) == row.bytes)
        #expect(try HouseholdSealer.openPhoto(sealedPhoto, name: name, shelf: founder.replica.me, household: founder.replica.household, key: key) == photo)
    }

    @Test func aRowWithoutAPhotoIsSealedWithoutOneEvenWhenHandedOne() async throws {
        var founder = try await HouseholdUnitFounder()
        let now = HouseholdUnitFounder.start.addingTimeInterval(60)
        let row = try founder.put(.recipe, item: .random(), body: Data("soup".utf8), now: now)
        let name = founder.replica.namer.name(for: .authored(row))
        let outboxItem = try #require(founder.replica.outbox(now: now).items.first { $0.name == name })
        let record = try founder.replica.seal(outboxItem, photo: Data("stray".utf8))
        #expect(record.photo == nil)
    }
}
