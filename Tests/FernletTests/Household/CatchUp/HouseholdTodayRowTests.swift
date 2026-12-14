// HouseholdTodayRowTests.swift
// The row that passes only in person (household step 3a): its bytes, its bounds, and that no lasting
// row's decoder takes it. The golden bytes were written by hand from the layout, in another language,
// and not from this module's output: if one fails the format moved. Never paste new hex over it.

import CryptoKit
import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdTodayRowTests {
    // MARK: - Fixed inputs and frozen bytes

    private enum Fixed {
        static let household = HouseholdID(unchecked: HouseholdUnitBytes.run(0x10, 16))
        static let author = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xa0, 16))
        static let other = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xd0, 16))
        static let item = HouseholdItemID(unchecked: HouseholdUnitBytes.run(0xb0, 16))
        static let milliseconds: UInt64 = 1_800_000_000_000
        static let day: UInt64 = 86_400_000
        static let stamp = HouseholdStamp(milliseconds: milliseconds, counter: 3, tieBreak: 0x0102_0304_0506_0708)

        static func key() throws -> Curve25519.Signing.PrivateKey {
            try Curve25519.Signing.PrivateKey(rawRepresentation: HouseholdUnitBytes.run(0x01, 32))
        }

        static func dish(passing: HouseholdTodayPassing = .ownersDevices) -> HouseholdTodayHeader {
            HouseholdTodayHeader(household: household, kind: HouseholdRowKind(.dish), owner: author, item: item, stamp: stamp,
                                 keepUntil: milliseconds + 4 * day, rank: HouseholdTodayRank.allDone, passing: passing)
        }
    }

    /// The rows as bytes; their marks are frozen in HouseholdTodayBoardTests.
    enum Frozen {
        static let dishUnsigned = """
            010001000103101112131415161718191a1b1c1d1e1f0464697368a0a1a2a3a4a5a6a7a8a9aaabacadaeaf79b5562e8f\
            e654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664a0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4\
            b5b6b7b8b9babbbcbdbebf000001a3185c5000000000030102030405060708000001a32cf5c00002000100000004736f\
            7570
            """
        static let dishTranscript = """
            000000000000001e6665726e6c65742e686f757365686f6c642e746f6461792d726f772e763101000100010310111213\
            1415161718191a1b1c1d1e1f0464697368a0a1a2a3a4a5a6a7a8a9aaabacadaeaf79b5562e8fe654f94078b112e8a98b\
            a7901f853ae695bed7e0e3910bad049664a0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4b5b6b7b8b9babbbcbdbe\
            bf000001a3185c5000000000030102030405060708000001a32cf5c00002000100000004736f7570
            """
        static let dishRow = """
            010001000103101112131415161718191a1b1c1d1e1f0464697368a0a1a2a3a4a5a6a7a8a9aaabacadaeaf79b5562e8f\
            e654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664a0a1a2a3a4a5a6a7a8a9aaabacadaeafb0b1b2b3b4\
            b5b6b7b8b9babbbcbdbebf000001a3185c5000000000030102030405060708000001a32cf5c00002000100000004736f\
            75700040d33917c91a3a60aac633835344de7b7feae0116e15b6b4ba8320b7fa52f3421700db54957237bfdf82fff072\
            48b0a43292ed5bcf4658e4249a659fa2ce74c70e
            """
        static let stateRow = """
            010001000103101112131415161718191a1b1c1d1e1f0a646973682d7374617465a0a1a2a3a4a5a6a7a8a9aaabacadae\
            af79b5562e8fe654f94078b112e8a98ba7901f853ae695bed7e0e3910bad049664d0d1d2d3d4d5d6d7d8d9dadbdcddde\
            dfb0b1b2b3b4b5b6b7b8b9babbbcbdbebf000001a3185c5000000000030102030405060708000001a3321c1c00000400\
            0000000000409f41be65f83898a238650873761467cb59c52f1314220be0906fafc26a657cacdeba0aba6715deb18f33\
            3dd20157de586eebb75eb3179f325cc125d9462b1007
            """
    }

    private func hex(_ data: Data) -> String { HouseholdUnitBytes.hex(data) }

    /// A signed row with any header bytes at all: what a changed app could send.
    private func forged(kind: String = "dish", layout: UInt8 = 1, rowClass: UInt8 = 3, owner: HouseholdMemberID = Fixed.author,
                        milliseconds: UInt64 = Fixed.milliseconds, keepUntil: UInt64 = Fixed.milliseconds + Fixed.day,
                        rank: UInt8 = 0, value: UInt8 = 0, passing: UInt8 = 0, body: Data = Data("soup".utf8),
                        bodyCount: UInt32? = nil, minReader: UInt16 = 1, signatureCount: UInt16 = 64) throws -> Data {
        let key = try Fixed.key()
        var writer = HouseholdByteWriter()
        writer.appendByte(layout)
        writer.appendUInt16(1)
        writer.appendUInt16(minReader)
        writer.appendByte(rowClass)
        writer.appendFixed(Fixed.household.bytes)
        writer.appendByte(UInt8(kind.utf8.count))
        writer.appendFixed(Data(kind.utf8))
        writer.appendFixed(Fixed.author.bytes)
        writer.appendFixed(key.publicKey.rawRepresentation)
        writer.appendFixed(owner.bytes)
        writer.appendFixed(Fixed.item.bytes)
        HouseholdStamp(milliseconds: milliseconds, counter: 0, tieBreak: 7).write(to: &writer)
        writer.appendUInt64(keepUntil)
        writer.appendByte(rank)
        writer.appendByte(value)
        writer.appendByte(passing)
        writer.appendUInt32(bodyCount ?? UInt32(body.count))
        writer.appendFixed(body)
        let signature = try key.signature(for: HouseholdTodayLayout.transcript(unsigned: writer.bytes))
        writer.appendUInt16(signatureCount)
        writer.appendFixed(signature)
        return writer.bytes
    }

    // MARK: - Golden

    @Test func aDishsBytesAndTranscriptAreFrozen() throws {
        let key = try Fixed.key()
        let draft = try HouseholdTodayDraft(header: Fixed.dish(), author: Fixed.author, device: key.publicKey.rawRepresentation,
                                            body: Data("soup".utf8))
        #expect(hex(draft.unsigned) == Frozen.dishUnsigned)
        #expect(hex(draft.transcript) == Frozen.dishTranscript)
        let row = try draft.signed(with: try key.signature(for: draft.transcript))
        #expect(hex(row.bytes).hasPrefix(Frozen.dishUnsigned + "0040"), "the signature follows behind its 16-bit length")
    }

    @Test func theFrozenRowsStillRead() throws {
        let dish = try HouseholdTodayRow.decode(HouseholdUnitBytes.hex(Frozen.dishRow))
        #expect(dish.header == Fixed.dish() && dish.author == Fixed.author && dish.body == Data("soup".utf8))
        #expect(dish.device == (try Fixed.key()).publicKey.rawRepresentation && hex(dish.bytes) == Frozen.dishRow)
        #expect(dish.header.passing == .ownersDevices && dish.header.isReadable && dish.header.dishState == nil)
        let state = try HouseholdTodayRow.decode(HouseholdUnitBytes.hex(Frozen.stateRow))
        #expect(state.header.kind.today == .dishState && state.header.owner == Fixed.other && state.author == Fixed.author)
        #expect(state.header.dishState == .gone && state.header.keepUntil == Fixed.milliseconds + 5 * Fixed.day)
        #expect(state.body.isEmpty && state.header.passing == .anyone)
    }

    @Test func theBytesThatMeanSomethingAreFrozen() {
        #expect(HouseholdTodayFormat.layout == 1 && HouseholdTodayFormat.classByte == 3)
        #expect(HouseholdTodayFormat.reader == 1 && HouseholdTodayFormat.body == 1)
        #expect(HouseholdTodayBounds.maxBodyBytes == 110_592 && HouseholdTodayBounds.maxKeepMilliseconds == 604_800_000)
        #expect([HouseholdTodayRank.plain, HouseholdTodayRank.loggedMeal, HouseholdTodayRank.allDone] == [0, 1, 2])
        #expect((0 ... 5).map { HouseholdTodayPassing(byte: UInt8($0)) }
            == [.anyone, .ownersDevices, .writerOnly, .writerOnly, .writerOnly, .writerOnly])
        #expect(HouseholdTodayKind.allCases.allSatisfy { HouseholdRowKind($0).today == $0 && HouseholdRowKind($0).known == nil })
        #expect(HouseholdKnownKind.allCases.allSatisfy { HouseholdRowKind($0).today == nil })
    }

    // MARK: - Apart from everything else

    @Test func noLastingRowDecoderTakesOneAndNoTodayDecoderALastingRow() async throws {
        for bytes in [Frozen.dishRow, Frozen.stateRow].map(HouseholdUnitBytes.hex) {
            #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(bytes) }
            #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(bytes, verifying: false) }
        }
        var founder = try await HouseholdUnitFounder()
        let recipe = try founder.put(.recipe, item: HouseholdItemID.random(), body: Data("r".utf8), now: HouseholdUnitFounder.start)
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(recipe.bytes) }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(recipe.bytes, verifying: false) }
    }

    /// A signature over the same fields under the lasting row's purpose is no signature here, nor the other way.
    @Test func theSignatureIsUnderItsOwnPurpose() throws {
        let key = try Fixed.key()
        let draft = try HouseholdTodayDraft(header: Fixed.dish(), author: Fixed.author, device: key.publicKey.rawRepresentation)
        let wrong = try key.signature(for: HouseholdRowLayout.transcript(unsigned: draft.unsigned))
        #expect(throws: HouseholdDecodingError.malformed) { try draft.signed(with: wrong) }
        #expect(FernletCryptoPurpose.Signature.householdTodayRowV1.rawValue == "fernlet.household.today-row.v1")
        #expect(FernletCryptoPurpose.Signature.householdTodayRowV1.signingBytes(draft.transcript) == draft.transcript)
        #expect(FernletCryptoPurpose.Signature.householdRowV1.signingBytes(draft.transcript) == nil)
        #expect(FernletCryptoPurpose.Signature.householdTodayRowV1.signingBytes(draft.unsigned) == nil)
    }

    @Test func anIdentitySignsOnlyItsOwnDraft() async throws {
        let mine = HouseholdUnitPerson()
        let theirs = HouseholdUnitPerson()
        let header = HouseholdTodayHeader(household: Fixed.household, kind: HouseholdRowKind(.dish), owner: mine.member,
                                          item: Fixed.item, stamp: Fixed.stamp, keepUntil: Fixed.milliseconds + Fixed.day)
        let draft = try HouseholdTodayDraft(header: header, author: mine.member, device: mine.device)
        #expect(try await mine.identity.sign(draft).author == mine.member)
        await #expect(throws: HouseholdCryptoError.invalidKey) { try await theirs.identity.sign(draft) }
    }

    @Test func anyChangedByteIsRefused() throws {
        let bytes = HouseholdUnitBytes.hex(Frozen.dishRow)
        for index in bytes.indices {
            #expect(throws: HouseholdDecodingError.self) { try HouseholdTodayRow.decode(HouseholdUnitBytes.flipped(bytes, at: index)) }
        }
    }

    @Test func aRowCutShortOrWithMoreBehindItIsRefused() throws {
        let bytes = HouseholdUnitBytes.hex(Frozen.dishRow)
        for count in 0 ..< bytes.count {
            #expect(throws: HouseholdDecodingError.self) { try HouseholdTodayRow.decode(Data(bytes.prefix(count)), verifying: false) }
        }
        #expect(throws: HouseholdDecodingError.trailingBytes) { try HouseholdTodayRow.decode(bytes + Data([0])) }
    }

    // MARK: - Each field's bounds

    @Test func layoutClassKindAndSignatureLength() throws {
        #expect(throws: HouseholdDecodingError.unknownLayout) { try HouseholdTodayRow.decode(forged(layout: 2)) }
        for other in [UInt8(0), 1, 2, 4, 255] {
            #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(rowClass: other)) }
        }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(kind: "")) }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(kind: "Dish")) }
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdTodayRow.decode(forged(kind: String(repeating: "a", count: 41))) }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(kind: "recipe")) }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(signatureCount: 63)) }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(signatureCount: 65_535)) }
    }

    @Test func aDishOrAWalkOfSomebodyElsesIsNoRow() throws {
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(owner: Fixed.other)) }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(kind: "walk", owner: Fixed.other, passing: 2)) }
        #expect(try HouseholdTodayRow.decode(forged(kind: "dish-state", owner: Fixed.other, value: 1, body: Data())).header.owner == Fixed.other)
    }

    @Test func aWalkGoesOnlyFromTheDeviceThatWroteIt() throws {
        for loose in [UInt8(0), 1] {
            #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(kind: "walk", passing: loose)) }
        }
        #expect(try HouseholdTodayRow.decode(forged(kind: "walk", passing: 2)).header.passing == .writerOnly)
    }

    @Test func aStateHasNoBody() throws {
        #expect(throws: HouseholdDecodingError.malformed) {
            try HouseholdTodayRow.decode(forged(kind: "dish-state", value: 1, body: Data([0])))
        }
    }

    /// Never more than 7 days after the stamp, and no number, however large, traps.
    @Test func keepUntilIsAtMostSevenDaysAfterTheStamp() throws {
        let last = Fixed.milliseconds + 7 * Fixed.day
        #expect(try HouseholdTodayRow.decode(forged(keepUntil: last)).header.keepUntil == last)
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(keepUntil: last + 1)) }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdTodayRow.decode(forged(keepUntil: .max)) }
        // Written after its own time was over (a clock that was ahead): a row, and already expired.
        #expect(try HouseholdTodayRow.decode(forged(milliseconds: .max, keepUntil: 0)).header.keepUntil == 0)
        let furthest = try HouseholdTodayRow.decode(forged(milliseconds: .max, keepUntil: .max))
        #expect(!furthest.header.isExpired(at: Date(timeIntervalSince1970: 1_800_000_000)))
        #expect(furthest.header.stamp.isHeld(at: Date(timeIntervalSince1970: 1_800_000_000)))
    }

    @Test func expiryIsToTheMillisecond() throws {
        let row = try HouseholdTodayRow.decode(forged(keepUntil: Fixed.milliseconds + 1_000))
        #expect(!row.header.isExpired(at: Date(timeIntervalSince1970: 1_800_000_000.5)))
        #expect(row.header.isExpired(at: Date(timeIntervalSince1970: 1_800_000_001)))
    }

    @Test func theBodyIsBounded() throws {
        let most = Data(count: HouseholdTodayBounds.maxBodyBytes)
        let largest = try forged(kind: String(repeating: "k", count: 40), body: most)
        #expect(largest.count == HouseholdTodayBounds.maxRowBytes, "the largest row is exactly the bound")
        #expect(try HouseholdTodayRow.decode(largest).body == most)
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdTodayRow.decode(forged(body: most + Data([0]))) }
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdTodayRow.decode(forged(bodyCount: .max)) }
        #expect(throws: HouseholdDecodingError.overLimit) {
            try HouseholdTodayDraft(header: Fixed.dish(), author: Fixed.author, device: try Fixed.key().publicKey.rawRepresentation,
                                    body: most + Data([0]))
        }
    }

    /// What a later build may write: kept as it came, and shown as nothing.
    @Test func anUnknownKindValueRankPassingOrReaderIsKept() throws {
        let kind = try HouseholdTodayRow.decode(forged(kind: "picnic", owner: Fixed.other, rank: 9, value: 200))
        #expect(kind.header.kind.today == nil && !kind.header.isReadable && kind.header.rank == 9)
        let value = try HouseholdTodayRow.decode(forged(kind: "dish-state", value: 77, body: Data()))
        #expect(value.header.value == 77 && value.header.dishState == nil)
        let passing = try HouseholdTodayRow.decode(forged(passing: 77))
        #expect(passing.header.passing == .writerOnly && passing.header.passingByte == 77)
        let newer = try HouseholdTodayRow.decode(forged(minReader: 2))
        #expect(!newer.header.isReadable && newer.header.kind.today == .dish)
    }

    @Test func aDraftRefusesWhatNoDeviceWouldRead() throws {
        let device = try Fixed.key().publicKey.rawRepresentation
        #expect(throws: HouseholdDecodingError.malformed) {
            try HouseholdTodayDraft(header: Fixed.dish(), author: Fixed.other, device: device)
        }
        #expect(throws: HouseholdDecodingError.malformed) {
            try HouseholdTodayDraft(header: Fixed.dish(), author: Fixed.author, device: Data(device.dropLast()))
        }
    }
}
