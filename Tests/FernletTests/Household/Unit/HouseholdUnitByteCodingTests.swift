// HouseholdUnitByteCodingTests.swift
// The byte layout every row, statement and transcript is written in: big-endian integers, fixed
// fields, 32-bit lengths, and a reader that never reads past the end or past a named limit.

import FernletCrypto
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitByteCodingTests {
    @Test func everyWidthIsWrittenBigEndian() {
        var writer = HouseholdByteWriter()
        writer.appendByte(0xab)
        writer.appendUInt16(0x0102)
        writer.appendUInt32(0x0304_0506)
        writer.appendUInt64(0x0708_090a_0b0c_0d0e)
        #expect(HouseholdUnitBytes.hex(writer.bytes) == "ab01020304050607" + "08090a0b0c0d0e")
    }

    @Test func everyWidthRoundTripsAtItsEdges() throws {
        let bytes: [UInt8] = [0, 1, 0x7f, 0x80, 0xff]
        let words: [UInt16] = [0, 1, 0x00ff, 0x0100, 0x7fff, 0x8000, .max]
        let longs: [UInt32] = [0, 1, 0xffff, 0x1_0000, 0x7fff_ffff, 0x8000_0000, .max]
        let quads: [UInt64] = [0, 1, 0xffff_ffff, 0x1_0000_0000, 0x7fff_ffff_ffff_ffff, 0x8000_0000_0000_0000, .max]
        var writer = HouseholdByteWriter()
        for value in bytes { writer.appendByte(value) }
        for value in words { writer.appendUInt16(value) }
        for value in longs { writer.appendUInt32(value) }
        for value in quads { writer.appendUInt64(value) }
        #expect(writer.bytes.count == bytes.count + words.count * 2 + longs.count * 4 + quads.count * 8)

        var reader = HouseholdByteReader(writer.bytes)
        for value in bytes { #expect(try reader.readByte() == value) }
        for value in words { #expect(try reader.readUInt16() == value) }
        for value in longs { #expect(try reader.readUInt32() == value) }
        for value in quads { #expect(try reader.readUInt64() == value) }
        try reader.finish()
    }

    @Test func fixedAndLengthPrefixedFieldsRoundTrip() throws {
        let fixed = HouseholdUnitBytes.run(0x10, 16)
        let empty = Data()
        let long = HouseholdUnitBytes.run(0, 70_000)
        var writer = HouseholdByteWriter()
        writer.appendFixed(fixed)
        writer.appendData(empty)
        writer.appendData(long)
        #expect(writer.bytes.count == 16 + 4 + 4 + 70_000)

        var reader = HouseholdByteReader(writer.bytes)
        #expect(try reader.readFixed(16) == fixed)
        #expect(try reader.readData(limit: 0) == empty)
        #expect(reader.remaining == 4 + 70_000)
        #expect(try reader.readData(limit: 70_000) == long)
        #expect(reader.consumed == writer.bytes.count)
        try reader.finish()
    }

    @Test func aLengthPrefixIsThirtyTwoBitsBigEndian() {
        var writer = HouseholdByteWriter()
        writer.appendData(Data([0xaa, 0xbb, 0xcc]))
        #expect(HouseholdUnitBytes.hex(writer.bytes) == "00000003aabbcc")
    }

    @Test func aPurposeIsWrittenBehindASixtyFourBitLength() {
        let purpose = FernletCryptoPurpose.Signature.householdRowV1
        var writer = HouseholdByteWriter()
        writer.appendPurpose(purpose)
        let label = Data("fernlet.household.row.v1".utf8)
        #expect(writer.bytes == Data([0, 0, 0, 0, 0, 0, 0, UInt8(label.count)]) + label)
        #expect(purpose.signingBytes(writer.bytes) == writer.bytes)
    }

    @Test func aReaderWorksOnASliceThatDoesNotStartAtZero() throws {
        let whole = Data([0xff, 0xff, 0x00, 0x00, 0x00, 0x02, 0x11, 0x22, 0x33])
        var reader = HouseholdByteReader(whole.dropFirst(2))
        #expect(try reader.readData(limit: 8) == Data([0x11, 0x22]))
        #expect(try reader.readByte() == 0x33)
        try reader.finish()
    }

    @Test func everyReadPastTheEndIsTruncatedAndReadsNothing() {
        var one = HouseholdByteReader(Data([0x01]))
        #expect(throws: HouseholdDecodingError.truncated) { try one.readUInt16() }
        var three = HouseholdByteReader(Data([1, 2, 3]))
        #expect(throws: HouseholdDecodingError.truncated) { try three.readUInt32() }
        var seven = HouseholdByteReader(Data(count: 7))
        #expect(throws: HouseholdDecodingError.truncated) { try seven.readUInt64() }
        var none = HouseholdByteReader(Data())
        #expect(throws: HouseholdDecodingError.truncated) { try none.readByte() }
        var fixed = HouseholdByteReader(Data(count: 15))
        #expect(throws: HouseholdDecodingError.truncated) { try fixed.readFixed(16) }
        // A failed read leaves the reader where it was.
        #expect(fixed.remaining == 15)
        #expect(fixed.consumed == 0)
    }

    @Test func aNegativeCountIsTruncatedNotATrap() {
        var reader = HouseholdByteReader(Data(count: 4))
        #expect(throws: HouseholdDecodingError.truncated) { try reader.readFixed(-1) }
        #expect(reader.remaining == 4)
    }

    @Test func aLengthThatPromisesMoreThanIsThereIsTruncated() {
        // Says 5 bytes follow, 4 do.
        var reader = HouseholdByteReader(Data([0, 0, 0, 5, 1, 2, 3, 4]))
        #expect(throws: HouseholdDecodingError.truncated) { try reader.readData(limit: 100) }
        // The largest length a field can claim, with nothing behind it.
        var huge = HouseholdByteReader(Data([0xff, 0xff, 0xff, 0xff]))
        #expect(throws: HouseholdDecodingError.truncated) { try huge.readData(limit: Int.max) }
    }

    @Test func aLengthPastItsLimitIsOverLimitBeforeAnythingIsRead() {
        var writer = HouseholdByteWriter()
        writer.appendData(Data(count: 11))
        var reader = HouseholdByteReader(writer.bytes)
        #expect(throws: HouseholdDecodingError.overLimit) { try reader.readData(limit: 10) }
        var exact = HouseholdByteReader(writer.bytes)
        #expect((try? exact.readData(limit: 11))?.count == 11)
        // Over the limit wins over truncated: the limit is checked first.
        var both = HouseholdByteReader(Data([0, 0, 1, 0]))
        #expect(throws: HouseholdDecodingError.overLimit) { try both.readData(limit: 255) }
    }

    @Test func finishRejectsBytesLeftOver() throws {
        var reader = HouseholdByteReader(Data([1, 2]))
        _ = try reader.readByte()
        #expect(throws: HouseholdDecodingError.trailingBytes) { try reader.finish() }
        _ = try reader.readByte()
        try reader.finish()
        let empty = HouseholdByteReader(Data())
        try empty.finish()
    }

    @Test func anIdIsSixteenBytesOrNothing() {
        #expect(HouseholdItemID(Data(count: 16)) != nil)
        #expect(HouseholdItemID(Data(count: 15)) == nil)
        #expect(HouseholdItemID(Data(count: 17)) == nil)
        #expect(HouseholdMemberID(Data()) == nil)
        #expect(HouseholdItemID.random() != HouseholdItemID.random())
        #expect(HouseholdDeviceKeys(signing: Data(count: 32), agreement: Data(count: 31)) == nil)
        #expect(HouseholdDeviceKeys(signing: Data(count: 33), agreement: Data(count: 32)) == nil)
    }

    @Test func idsOrderByteWiseAndAUUIDKeepsItsBytes() throws {
        let low = try #require(HouseholdItemID(Data([0x00] + [UInt8](repeating: 0xff, count: 15))))
        let high = try #require(HouseholdItemID(Data([0x01] + [UInt8](repeating: 0x00, count: 15))))
        #expect(low < high)
        #expect(!(high < low))
        let uuid = try #require(UUID(uuidString: "00112233-4455-6677-8899-AABBCCDDEEFF"))
        #expect(HouseholdItemID(uuid: uuid).hex == "00112233445566778899aabbccddeeff")
    }

    @Test func hexHelperReadsWhatTheModuleWrites() {
        let bytes = HouseholdUnitBytes.run(0xf0, 40)
        #expect(HouseholdUnitBytes.hex(HouseholdHex.string(bytes)) == bytes)
        #expect(HouseholdHex.string(Data([0x00, 0x0f, 0xa0, 0xff])) == "000fa0ff")
    }
}
