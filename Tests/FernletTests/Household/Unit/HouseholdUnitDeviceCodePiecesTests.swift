import Foundation
import Testing
@testable import FernletHousehold

/// The moving code (plan section 18): a code as numbered pieces of about 700 bytes with a digest of the
/// whole, put back together in any order, with repeats and gaps, from one code of one run only.
@Suite struct HouseholdUnitDeviceCodePiecesTests {
    /// A code of `size` bytes in the layout every code has: version, step, the run's number, a body.
    private func code(size: Int, number: Data = HouseholdRandom.bytes(16), step: UInt8 = 4) -> Data {
        var bytes = Data([HouseholdDeviceCode.version, step]) + number
        bytes += Data((0 ..< max(0, size - bytes.count)).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        return bytes
    }

    private func assemble(_ pieces: [Data], run: Data? = nil) throws -> (whole: Data?, assembler: HouseholdDeviceCodeAssembler) {
        var assembler = HouseholdDeviceCodeAssembler(run: run)
        for piece in pieces {
            if let whole = try assembler.add(piece) { return (whole, assembler) }
        }
        return (nil, assembler)
    }

    @Test func aCodeIsSplitIntoPiecesOfAbout700BytesAndASmallOneIsOnePiece() {
        let big = code(size: 2_000)
        let pieces = HouseholdDeviceCodePieces.split(big)
        #expect(pieces.count == 3)
        #expect(pieces.allSatisfy { $0.count <= HouseholdDeviceCodePieces.headerBytes + 700 })
        #expect(HouseholdDeviceCodePieces.split(code(size: 200)).count == 1)
        #expect(HouseholdDeviceCodePieces.split(Data()).isEmpty)
        #expect(HouseholdDeviceCodePieces.split(Data("not a code at all, just text".utf8)).isEmpty)
        #expect(HouseholdDeviceCodePieces.split(code(size: HouseholdDeviceCode.maxCodeBytes + 1)).isEmpty)
    }

    @Test func piecesOutOfOrderAndRepeatedMakeTheWholeOnce() throws {
        let whole = code(size: 5_000)
        let pieces = HouseholdDeviceCodePieces.split(whole)
        #expect(pieces.count == 8)
        var assembler = HouseholdDeviceCodeAssembler()
        // Every other piece, twice, then the rest backwards: nothing until the last one.
        let order = stride(from: 0, to: 8, by: 2).flatMap { [pieces[$0], pieces[$0]] } + stride(from: 7, through: 1, by: -2).map { pieces[$0] }
        var made: [Data] = []
        for piece in order {
            if let done = try assembler.add(piece) { made.append(done) }
            #expect(assembler.count == 8)
        }
        #expect(made == [whole])
        #expect(assembler.received == 8)
    }

    @Test func aGapWaitsAndNothingIsMadeOfPart() throws {
        let pieces = HouseholdDeviceCodePieces.split(code(size: 2_000))
        var assembler = HouseholdDeviceCodeAssembler()
        #expect(try assembler.add(pieces[0]) == nil)
        #expect(try assembler.add(pieces[2]) == nil)
        #expect(try assembler.add(pieces[0]) == nil)
        #expect(assembler.received == 2)
        #expect(assembler.count == 3, "2 of 3 pieces")
        #expect(try assembler.add(pieces[1]) != nil)
    }

    @Test func aPieceOfAnotherRunIsRefusedAndChangesNothing() throws {
        let mine = HouseholdRandom.bytes(16)
        let pieces = HouseholdDeviceCodePieces.split(code(size: 2_000, number: mine))
        let stale = HouseholdDeviceCodePieces.split(code(size: 2_000))
        // The new device knows its run.
        var waiting = HouseholdDeviceCodeAssembler(run: mine)
        #expect(throws: HouseholdDeviceCodeError.anotherRun) { _ = try waiting.add(stale[0]) }
        #expect(waiting.received == 0)
        // A device that does not know the run takes the first piece's, and refuses any other.
        var first = HouseholdDeviceCodeAssembler()
        #expect(try first.add(pieces[0]) == nil)
        #expect(throws: HouseholdDeviceCodeError.anotherRun) { _ = try first.add(stale[1]) }
        #expect(first.received == 1)
        #expect(try first.add(pieces[1]) == nil)
        #expect(try first.add(pieces[2]) != nil)
    }

    @Test func theSameRunShownAgainStartsOverWithTheNewCode() throws {
        let number = HouseholdRandom.bytes(16)
        let shown = HouseholdDeviceCodePieces.split(code(size: 2_000, number: number))
        let again = code(size: 2_100, number: number)
        let shownAgain = HouseholdDeviceCodePieces.split(again)
        var assembler = HouseholdDeviceCodeAssembler(run: number)
        #expect(try assembler.add(shown[0]) == nil)
        #expect(try assembler.add(shown[1]) == nil)
        #expect(try assembler.add(shownAgain[2]) == nil)
        #expect(assembler.received == 1)
        #expect(try assembler.add(shownAgain[0]) == nil)
        #expect(try assembler.add(shownAgain[1]) == again)
    }

    @Test func aChangedOrForgedPieceIsRefused() throws {
        let pieces = HouseholdDeviceCodePieces.split(code(size: 2_000))
        // One byte of the middle piece's own bytes changed: the whole's digest no longer matches.
        var bent = pieces[1]
        bent[bent.endIndex - 1] ^= 0x01
        var assembler = HouseholdDeviceCodeAssembler()
        _ = try assembler.add(pieces[0])
        _ = try assembler.add(bent)
        #expect(throws: HouseholdDeviceCodeError.malformed) { _ = try assembler.add(pieces[2]) }
        // It starts over and takes the right pieces.
        _ = try assembler.add(pieces[0])
        _ = try assembler.add(pieces[1])
        #expect(try assembler.add(pieces[2]) != nil)
        // Not pieces at all.
        var other = HouseholdDeviceCodeAssembler()
        for junk in [Data(), Data([1]), Data(repeating: 7, count: 40), Data(repeating: 0, count: 2_000)] {
            #expect(throws: HouseholdDeviceCodeError.malformed) { _ = try other.add(junk) }
        }
        // A count or an index out of bounds.
        var header = Data([HouseholdDeviceCodePieces.version]) + HouseholdRandom.bytes(16) + HouseholdRandom.bytes(16)
        header += Data([0, 3, 0, 3]) + Data([1, 2, 3])
        #expect(throws: HouseholdDeviceCodeError.malformed) { _ = try other.add(header) }
    }

    @Test func theDigestOfTheWholeIsFrozen() {
        let whole = Data([1, 4]) + Data(repeating: 0x22, count: 16) + Data("body".utf8)
        // SHA-256 over the code purpose behind its length, then 02 and the whole, each behind a length.
        #expect(HouseholdDeviceCodePieces.digest(of: whole).count == 16)
        let pieces = HouseholdDeviceCodePieces.split(whole)
        #expect(pieces.count == 1)
        let piece = pieces[0]
        #expect(piece.prefix(1) == Data([1]))
        #expect(piece.dropFirst(1).prefix(16) == Data(repeating: 0x22, count: 16), "the run's number")
        #expect(piece.dropFirst(17).prefix(16) == HouseholdDeviceCodePieces.digest(of: whole))
        #expect(piece.dropFirst(33).prefix(4) == Data([0, 0, 0, 1]), "index 0 of 1")
        #expect(piece.dropFirst(37) == whole)
    }
}
