// HouseholdByteCoding.swift
// FernletHousehold
//
// The one byte layout every household row, statement and signed transcript is written in: big-endian
// integers, fixed-width ids, and variable fields behind a 32-bit length. A signed transcript begins
// with its purpose behind a 64-bit length, the framing FernletCrypto's registry calls
// `.lengthPrefixed`, so the phone's identity checks the purpose at the signing boundary.

import FernletCrypto
import Foundation

/// Why bytes could not be read as a household value.
public nonisolated enum HouseholdDecodingError: Error, Equatable, Sendable {
    /// The bytes ended before the value did.
    case truncated
    /// A length or count was past its named limit.
    case overLimit
    /// A field held a value the format does not allow.
    case malformed
    /// Bytes were left over after the value.
    case trailingBytes
    /// The layout version is one this build cannot read at all.
    case unknownLayout
}

/// Appends values in the household byte layout.
nonisolated struct HouseholdByteWriter {
    /// What has been written.
    private(set) var bytes = Data()

    /// One byte.
    mutating func appendByte(_ value: UInt8) {
        bytes.append(value)
    }

    /// 16 bits, big-endian.
    mutating func appendUInt16(_ value: UInt16) {
        bytes.append(UInt8(truncatingIfNeeded: value >> 8))
        bytes.append(UInt8(truncatingIfNeeded: value))
    }

    /// 32 bits, big-endian.
    mutating func appendUInt32(_ value: UInt32) {
        for shift in stride(from: 24, through: 0, by: -8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt32(shift)))
        }
    }

    /// 64 bits, big-endian.
    mutating func appendUInt64(_ value: UInt64) {
        for shift in stride(from: 56, through: 0, by: -8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    /// Bytes of a width the reader already knows.
    mutating func appendFixed(_ data: Data) {
        bytes.append(data)
    }

    /// Bytes behind a 32-bit length.
    mutating func appendData(_ data: Data) {
        appendUInt32(UInt32(truncatingIfNeeded: data.count))
        bytes.append(data)
    }

    /// A purpose behind a 64-bit length: the first field of every signed transcript and digest.
    mutating func appendPurpose(_ purpose: CryptographicPurpose) {
        let label = purpose.data
        appendUInt64(UInt64(label.count))
        bytes.append(label)
    }
}

/// Reads values in the household byte layout, never past the end and never past a named limit.
nonisolated struct HouseholdByteReader {
    private let bytes: Data
    private var offset: Int

    /// Reads from the start of `data`.
    init(_ data: Data) {
        bytes = Data(data)
        offset = 0
    }

    /// How many bytes are left.
    var remaining: Int { bytes.count - offset }

    /// How many bytes have been read.
    var consumed: Int { offset }

    /// The next `count` bytes.
    mutating func readFixed(_ count: Int) throws(HouseholdDecodingError) -> Data {
        guard count >= 0, count <= remaining else { throw .truncated }
        let start = bytes.startIndex + offset
        offset += count
        return Data(bytes[start ..< start + count])
    }

    /// One byte.
    mutating func readByte() throws(HouseholdDecodingError) -> UInt8 {
        let data = try readFixed(1)
        guard let value = data.first else { throw .truncated }
        return value
    }

    /// 16 bits, big-endian.
    mutating func readUInt16() throws(HouseholdDecodingError) -> UInt16 {
        UInt16(truncatingIfNeeded: try readInteger(byteCount: 2))
    }

    /// 32 bits, big-endian.
    mutating func readUInt32() throws(HouseholdDecodingError) -> UInt32 {
        UInt32(truncatingIfNeeded: try readInteger(byteCount: 4))
    }

    /// 64 bits, big-endian.
    mutating func readUInt64() throws(HouseholdDecodingError) -> UInt64 {
        try readInteger(byteCount: 8)
    }

    /// Bytes behind a 32-bit length that may not pass `limit`.
    mutating func readData(limit: Int) throws(HouseholdDecodingError) -> Data {
        let count = Int(try readUInt32())
        guard count <= limit else { throw .overLimit }
        return try readFixed(count)
    }

    /// Fails unless every byte has been read.
    func finish() throws(HouseholdDecodingError) {
        guard remaining == 0 else { throw .trailingBytes }
    }

    private mutating func readInteger(byteCount: Int) throws(HouseholdDecodingError) -> UInt64 {
        let data = try readFixed(byteCount)
        var value: UInt64 = 0
        for byte in data {
            value = (value << 8) | UInt64(byte)
        }
        return value
    }
}
