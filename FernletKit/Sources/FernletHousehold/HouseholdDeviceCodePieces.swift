// HouseholdDeviceCodePieces.swift
// FernletHousehold
//
// The moving code (plan section 18): one QR code as Fernlet draws them holds about 1.7 KB, and dense ones
// scan badly, so a code is shown as numbered pieces of about 700 bytes, a few a second, each carrying the
// run's number and a digest of the whole. The scanning device puts them back together in any order, with
// repeats and gaps, from pieces of one code of one run only. A small code is one piece.
//
// Piece layout (version 1): u8 version ‖ 16 the run's number ‖ 16 digest of the whole code ‖ u16 index ‖
// u16 count ‖ the piece's bytes. The digest is 16 bytes of SHA-256 over the code purpose (inner tag 02)
// and the whole code. It only puts the pieces back together: what a code says is signed and, for the
// keys, sealed, inside it.

import FernletCrypto
import Foundation

/// Splits codes into numbered pieces.
public nonisolated enum HouseholdDeviceCodePieces {
    /// The piece layout's version.
    static let version: UInt8 = 1
    /// How many bytes of a code one piece carries.
    public static let pieceBytes = 700
    /// The most pieces one code may be.
    static let maxPieces = 512
    /// The header before a piece's bytes.
    static let headerBytes = 1 + HouseholdDeviceCode.numberByteCount + 16 + 2 + 2

    /// The digest of a whole code that each of its pieces carries.
    static func digest(of code: Data) -> Data {
        HouseholdDigest.sixteen(FernletCryptoPurpose.Hash.householdDeviceCodeV1, [Data([0x02]), code])
    }

    /// A code as the pieces of a moving code, in order. A code that is not a household code, or is too
    /// large, gives none.
    public static func split(_ code: Data) -> [Data] {
        let head = 2 + HouseholdDeviceCode.numberByteCount
        guard code.count > head, code.count <= HouseholdDeviceCode.maxCodeBytes,
              HouseholdDeviceCode.step(of: code) != nil else { return [] }
        let number = Data(code[code.startIndex + 2 ..< code.startIndex + head])
        let digest = digest(of: code)
        let count = (code.count + pieceBytes - 1) / pieceBytes
        guard count <= maxPieces else { return [] }
        var pieces: [Data] = []
        // R2: bounded by maxPieces.
        for index in 0 ..< count {
            let start = code.startIndex + index * pieceBytes
            let end = min(start + pieceBytes, code.endIndex)
            var writer = HouseholdByteWriter()
            writer.appendByte(version)
            writer.appendFixed(number)
            writer.appendFixed(digest)
            writer.appendUInt16(UInt16(index))
            writer.appendUInt16(UInt16(count))
            writer.appendFixed(Data(code[start ..< end]))
            pieces.append(writer.bytes)
        }
        return pieces
    }
}

/// Puts a moving code back together from its pieces, in any order, with repeats and gaps.
public nonisolated struct HouseholdDeviceCodeAssembler: Sendable {
    /// One piece, read.
    private struct Piece {
        let number: Data
        let digest: Data
        let index: Int
        let count: Int
        let bytes: Data
    }

    /// The run this assembler waits for, when it knows it.
    private let expectedRun: Data?
    /// The run and the code the pieces so far belong to.
    private var run: Data?
    private var digest: Data?
    private var pieces: [Int: Data] = [:]
    /// How many pieces the code being put together has, once one has been seen.
    public private(set) var count = 0

    /// Waits for the pieces of one code. `run` is the run's number when this device knows it (the new
    /// device does, from its own first code); without it, the first piece read decides the run.
    public init(run: Data? = nil) {
        expectedRun = run
    }

    /// How many different pieces of the code have been read.
    public var received: Int { pieces.count }

    /// Takes one piece. Returns the whole code once every piece has been read, and `nil` until then. A
    /// piece of another run is refused and changes nothing; a repeat changes nothing; a piece of another
    /// code of the same run (the code shown again) starts over with that code.
    public mutating func add(_ bytes: Data) throws(HouseholdDeviceCodeError) -> Data? {
        let piece = try Self.read(bytes)
        if let expectedRun, piece.number != expectedRun { throw .anotherRun }
        if let run, piece.number != run { throw .anotherRun }
        if digest != piece.digest {
            run = piece.number
            digest = piece.digest
            count = piece.count
            pieces = [:]
        }
        guard piece.count == count else { throw .malformed }
        if pieces[piece.index] == nil { pieces[piece.index] = piece.bytes }
        guard pieces.count == count else { return nil }
        var whole = Data()
        // R2: bounded by count, at most maxPieces.
        for index in 0 ..< count {
            guard let part = pieces[index] else { return nil }
            whole.append(part)
        }
        guard HouseholdDeviceCodePieces.digest(of: whole) == digest else {
            pieces = [:]
            throw .malformed
        }
        return whole
    }

    private static func read(_ bytes: Data) throws(HouseholdDeviceCodeError) -> Piece {
        guard bytes.count > HouseholdDeviceCodePieces.headerBytes,
              bytes.count <= HouseholdDeviceCodePieces.headerBytes + HouseholdDeviceCodePieces.pieceBytes else {
            throw .malformed
        }
        var reader = HouseholdByteReader(bytes)
        return try HouseholdDeviceCode.reading { () throws(HouseholdDecodingError) -> Piece in
            guard try reader.readByte() == HouseholdDeviceCodePieces.version else { throw .unknownLayout }
            let number = try reader.readFixed(HouseholdDeviceCode.numberByteCount)
            let digest = try reader.readFixed(16)
            let index = Int(try reader.readUInt16())
            let count = Int(try reader.readUInt16())
            guard count >= 1, count <= HouseholdDeviceCodePieces.maxPieces, index < count else { throw .malformed }
            return Piece(number: number, digest: digest, index: index, count: count,
                         bytes: try reader.readFixed(reader.remaining))
        }
    }
}
