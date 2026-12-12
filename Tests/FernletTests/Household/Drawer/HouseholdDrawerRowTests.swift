// HouseholdDrawerRowTests.swift
// The drawer row's frozen bytes, its strict reading, and which of two copies wins.

import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdDrawerRowTests {
    private typealias Fixed = HouseholdDrawerFixed

    /// Both literals were worked out away from Swift, from the layout at the top of the source file.
    private enum Frozen {
        static let justYou = """
            0101101112131415161718191a1b1c1d1e1fa0a1a2a3a4a5a6a7a8a9aaabacadaeaf02086a7573742d796f75b0b1b2b3\
            b4b5b6b7b8b9babbbcbdbebf000001a3185c500000000003010203040506070800000000056c65656b73
            """
        static let blockRemoved = """
            0101101112131415161718191a1b1c1d1e1fa0a1a2a3a4a5a6a7a8a9aaabacadaeaf0305626c6f636bb0b1b2b3b4b5b6\
            b7b8b9babbbcbdbebf000001a3185c50000000000301020304050607080200000000
            """
    }

    private func frozenRow(_ kind: HouseholdKnownDrawerKind, state: HouseholdRowState, body: String) -> HouseholdDrawerRow {
        Fixed.row(kind, at: Fixed.start, counter: 3, tieBreak: 0x0102_0304_0506_0708, state: state, body: body)
    }

    @Test func theLayoutIsFrozen() throws {
        #expect(frozenRow(.justYou, state: .live, body: "leeks").bytes == HouseholdUnitBytes.hex(Frozen.justYou))
        #expect(frozenRow(.block, state: .removed, body: "").bytes == HouseholdUnitBytes.hex(Frozen.blockRemoved))
        let read = try HouseholdDrawerRow.decode(HouseholdUnitBytes.hex(Frozen.justYou))
        #expect(read == frozenRow(.justYou, state: .live, body: "leeks"))
        #expect(read.stamp.milliseconds == 1_800_000_000_000 && read.stamp.counter == 3)
    }

    @Test func theTokensZoneBytesAndStateBytesAreFrozen() {
        let tokens = Dictionary(uniqueKeysWithValues: HouseholdKnownDrawerKind.allCases.map { ($0.rawValue, $0.zone) })
        #expect(tokens == ["answer": .drawer, "dish-answer": .drawer, "just-you": .drawer, "mine-tub": .drawer, "block": .blocks])
        #expect(HouseholdDrawerZone.drawer.byte == 2 && HouseholdDrawerZone.blocks.byte == 3)
        #expect(HouseholdDrawerZone.drawer.ownZone.prefix == "ho-" && HouseholdDrawerZone.blocks.ownZone.prefix == "hb-")
        #expect(HouseholdDrawerZone(byte: 1) == nil, "the shelf's byte is no drawer zone")
        #expect([HouseholdRowState.live, .cleared, .removed].map(\.rawValue) == [0, 1, 2])
        #expect(HouseholdDrawerFormat.layout == 1 && HouseholdDrawerFormat.body == 1)
    }

    @Test func everyStateAndABodyOfTheLargestSizeRoundTrip() throws {
        for state in [HouseholdRowState.live, .cleared, .removed] {
            let row = Fixed.row(at: Fixed.start, state: state, body: "x")
            #expect(try HouseholdDrawerRow.decode(row.bytes) == row)
        }
        let large = String(repeating: "a", count: HouseholdBounds.maxBodyBytes)
        let row = Fixed.row(at: Fixed.start, body: large)
        #expect(try HouseholdDrawerRow.decode(row.bytes).body.count == HouseholdBounds.maxBodyBytes)
        #expect(throws: HouseholdDecodingError.overLimit) {
            try HouseholdDrawerRow(household: Fixed.household, member: Fixed.member, zone: .drawer,
                                   kind: HouseholdDrawerKind(.justYou), item: Fixed.item, stamp: row.stamp,
                                   body: Data(large.utf8) + Data([0]))
        }
    }

    @Test func everyShortReadingAndEveryLeftOverByteIsRefused() {
        let bytes = HouseholdUnitBytes.hex(Frozen.justYou)
        for count in 0 ..< bytes.count {
            #expect(throws: HouseholdDecodingError.self, "\(count) bytes") { try HouseholdDrawerRow.decode(Data(bytes.prefix(count))) }
        }
        #expect(throws: HouseholdDecodingError.trailingBytes) { try HouseholdDrawerRow.decode(bytes + Data([0])) }
    }

    @Test func everyFieldWithAValueTheFormatDoesNotAllowIsRefused() {
        let bytes = HouseholdUnitBytes.hex(Frozen.justYou)
        func changed(_ offset: Int, _ value: UInt8) -> Data {
            var copy = bytes
            copy[copy.startIndex + offset] = value
            return copy
        }
        func error(_ data: Data) -> HouseholdDecodingError? {
            do {
                _ = try HouseholdDrawerRow.decode(data)
                return nil
            } catch {
                return error
            }
        }
        #expect(error(changed(0, 2)) == .unknownLayout)
        #expect(error(changed(0, 0)) == .unknownLayout)
        #expect(error(changed(1, 0)) == .malformed, "no body format is 0")
        for zone: UInt8 in [0, 1, 4, 255] { #expect(error(changed(34, zone)) == .malformed, "zone \(zone)") }
        #expect(error(changed(35, 41)) == .overLimit, "kind length")
        #expect(error(changed(35, 0)) == .malformed, "an empty kind")
        #expect(error(changed(36, 0x4a)) == .malformed, "a capital in a token")
        #expect(error(changed(36, 0xff)) == .malformed, "a token that is not UTF-8")
        #expect(error(changed(80, 3)) == .malformed, "an unknown state")
        #expect(error(changed(82, 0xff)) == .overLimit, "a body past its limit")
    }

    @Test func aKnownKindInTheOtherZoneIsRefusedToWriteAndToRead() {
        #expect(throws: HouseholdDecodingError.malformed) {
            try HouseholdDrawerRow(household: Fixed.household, member: Fixed.member, zone: .drawer,
                                   kind: HouseholdDrawerKind(.block), item: Fixed.item,
                                   stamp: HouseholdUnitBytes.stamp(1), body: Data())
        }
        var bytes = HouseholdUnitBytes.hex(Frozen.justYou)
        bytes[bytes.startIndex + 34] = 3
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdDrawerRow.decode(bytes) }
    }

    @Test func aKindOfALaterBuildIsKeptByteForByteAndNotShown() throws {
        let kind = try #require(HouseholdDrawerKind(token: "kind-of-2028"))
        let row = try HouseholdDrawerRow(household: Fixed.household, member: Fixed.member, zone: .drawer, kind: kind,
                                         item: Fixed.item, stamp: HouseholdUnitBytes.stamp(5), body: Data("?".utf8))
        let read = try HouseholdDrawerRow.decode(row.bytes)
        #expect(read.bytes == row.bytes && read.kind.token == "kind-of-2028" && read.kind.known == nil && !read.isShown)
        for token in ["", "Upper", "under_score", "caf\u{e9}", String(repeating: "a", count: 41)] {
            #expect(HouseholdDrawerKind(token: token) == nil, "\(token)")
        }
    }

    @Test func theNewestStampWinsThenTheStateThenTheBytes() {
        let base = Fixed.row(at: Fixed.start, counter: 1, body: "m")
        let newer = Fixed.row(at: Fixed.start, counter: 2, body: "a")
        let cleared = Fixed.row(at: Fixed.start, counter: 1, state: .cleared, body: "a")
        let removed = Fixed.row(at: Fixed.start, counter: 1, state: .removed, body: "a")
        let higher = Fixed.row(at: Fixed.start, counter: 1, body: "n")
        for (winner, loser) in [(newer, base), (newer, removed), (removed, base), (removed, cleared), (cleared, base), (higher, base)] {
            #expect(winner.beats(loser))
            #expect(!loser.beats(winner))
        }
        #expect(!base.beats(base))
    }

    @Test func aDrawerRowIsNoLastingRowAndALastingRowIsNoDrawerRow() throws {
        #expect(throws: HouseholdDecodingError.self) { try HouseholdLastingRow.decode(HouseholdUnitBytes.hex(Frozen.justYou)) }
        let header = HouseholdRowHeader(household: Fixed.household, kind: HouseholdRowKind(.grocery), item: Fixed.item,
                                        stamp: HouseholdUnitBytes.stamp(5))
        let joint = try HouseholdJointRow(header: header, body: Data("leeks".utf8))
        #expect(throws: HouseholdDecodingError.self) { try HouseholdDrawerRow.decode(joint.bytes) }
        // And the two digests of one byte string differ.
        #expect(try HouseholdDrawerRow.decode(HouseholdUnitBytes.hex(Frozen.justYou)).digest
                != HouseholdLastingRow.joint(joint).digest)
    }
}
