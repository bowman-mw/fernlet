// HouseholdTodayMessageTests.swift
// The five messages of a catch-up as bytes (household step 3a): each reads back, and nothing a changed app
// can put in one is read past its bound.

import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdTodayMessageTests {
    private let household = HouseholdID(unchecked: HouseholdUnitBytes.run(0x10, 16))

    private func id(_ start: Int) -> HouseholdItemID { HouseholdItemID(unchecked: HouseholdUnitBytes.run(UInt8(truncatingIfNeeded: start), 16)) }

    private func entry(_ start: Int) throws -> HouseholdTodayEntry {
        let name = try #require(HouseholdTodayName(HouseholdUnitBytes.run(UInt8(truncatingIfNeeded: start), 16)))
        return HouseholdTodayEntry(mark: HouseholdTodayMark(name: name, check: Data([1, 2, 3, 4, 5, 6, 7, 8])), rank: 2,
                                   stamp: HouseholdStamp(milliseconds: 5, counter: 6, tieBreak: 7))
    }

    @Test func eachMessageReadsBack() throws {
        let messages: [HouseholdTodayMessage] = [
            .who(version: 1, reader: 1, household: household, statements: [id(1), id(2)]),
            .statements([Data([1, 2]), Data()], more: true), .statements([], more: false),
            .have(wraps: [id(3)], entries: [try entry(4), try entry(5)]),
            .rows(wraps: [Data([9])], rows: [Data([8, 8])], place: .moreParts),
            .rows(wraps: [], rows: [], place: .last), .rows(wraps: [], rows: [], place: .lastAndSomeLeft),
        ]
        for message in messages {
            let bytes = message.encoded
            #expect(try HouseholdTodayMessage.decode(bytes) == message)
            if case .who = message {
                #expect(try HouseholdTodayMessage.decode(bytes + Data([0, 9])) == message, "what a later build adds is ignored")
            } else {
                #expect(throws: HouseholdDecodingError.trailingBytes) { try HouseholdTodayMessage.decode(bytes + Data([0])) }
            }
            for count in 0 ..< bytes.count {
                #expect(throws: HouseholdDecodingError.self) { try HouseholdTodayMessage.decode(Data(bytes.prefix(count))) }
            }
        }
    }

    @Test func theLayoutsAreAsWritten() throws {
        #expect(HouseholdUnitBytes.hex(HouseholdTodayMessage.who(version: 1, reader: 1, household: household, statements: [id(0xb0)]).encoded)
            == "0100010001101112131415161718191a1b1c1d1e1f0001b0b1b2b3b4b5b6b7b8b9babbbcbdbebf")
        #expect(HouseholdUnitBytes.hex(HouseholdTodayMessage.statements([Data([7])], more: true).encoded) == "0201" + "0001" + "0000000107")
        #expect(HouseholdUnitBytes.hex(HouseholdTodayMessage.have(wraps: [], entries: [try entry(0xc0)]).encoded)
            == "03" + "0000" + "0001" + "c0c1c2c3c4c5c6c7c8c9cacbcccdcecf" + "02" + "0000000000000005" + "00000006" + "0000000000000007" + "0102030405060708")
        #expect(HouseholdUnitBytes.hex(HouseholdTodayMessage.rows(wraps: [], rows: [Data([7])], place: .last).encoded) == "0401" + "0000" + "0001" + "0000000107")
        #expect(HouseholdTodayMessage.done.encoded == Data([5]))
        #expect([true, false].map { HouseholdTodayMessage.doneBetweenMembers(isPhone: $0).encoded } == [Data([5, 1]), Data([5, 0])])
    }

    @Test func nothingIsReadPastItsBound() throws {
        for bytes in [Data(), Data([0]), Data([6]), Data([2, 2, 0, 0]), Data([4, 3, 0, 0, 0, 0])] {
            #expect(throws: HouseholdDecodingError.self) { try HouseholdTodayMessage.decode(bytes) }
        }
        // Counts and lengths that promise more than a bound, with nothing behind them.
        let promises = ["0100010001" + HouseholdUnitBytes.hex(household.bytes) + "ffff", "0200ffff", "03ffff", "030000ffff", "0401ffff",
                        "04010000ffff", "040100000001ffffffff", "02000001ffffffff", "04010001000010010000"]
        for promise in promises {
            let bytes = HouseholdUnitBytes.hex(promise)
            #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdTodayMessage.decode(bytes) }
        }
        #expect(throws: HouseholdDecodingError.overLimit) {
            try HouseholdTodayMessage.decode(Data([1]) + Data(count: HouseholdTodayBounds.maxWhoBytes))
        }
        #expect(throws: HouseholdDecodingError.overLimit) {
            try HouseholdTodayMessage.decode(Data([4]) + Data(count: HouseholdTodayBounds.maxPartBytes))
        }
        #expect(throws: HouseholdDecodingError.overLimit) {
            try HouseholdTodayMessage.decode(Data([2]) + Data(count: HouseholdTodayBounds.maxStatementsMessageBytes))
        }
    }

    /// The largest messages there can be are within what the bounds say, and those within what the design does.
    @Test func theLargestMessagesFit() throws {
        let ids = (0 ..< HouseholdBounds.maxRosterStatements).map { _ in HouseholdItemID.random() }
        let who = HouseholdTodayMessage.who(version: 1, reader: 1, household: household, statements: ids).encoded
        #expect(who.count <= HouseholdTodayBounds.maxWhoBytes && who.count <= 9 * 1024)
        #expect(try HouseholdTodayMessage.decode(who) == .who(version: 1, reader: 1, household: household, statements: ids))
        let entries = try (0 ..< HouseholdTodayBounds.maxEntries).map { try entry($0) }
        let have = HouseholdTodayMessage.have(wraps: Array(ids.prefix(HouseholdTodayBounds.maxWraps)), entries: entries).encoded
        #expect(have.count <= HouseholdTodayBounds.maxHaveBytes && HouseholdTodayBounds.maxHaveBytes <= 56 * 1024)
        #expect(try HouseholdTodayMessage.decode(have).encoded == have)
        #expect(HouseholdTodayBounds.maxWraps == 48 && HouseholdTodayBounds.maxPartners == 24)
        // Everything a board can hold has a line in the list.
        let held = HouseholdTodayBounds.maxShares * (HouseholdTodayBounds.maxItemsPerMember + HouseholdTodayBounds.maxStatesPerMember)
        #expect(held == HouseholdTodayBounds.maxStoredRows && held <= HouseholdTodayBounds.maxEntries)
    }

    /// Four megabytes of rows of any size go in parts that each fit, in fewer than a swap may have.
    @Test func partsHoldEverythingAndEachFits() throws {
        for size in [300, 3_000, 40_000, 70_000, HouseholdTodayBounds.maxRowBytes] {
            let count = min(HouseholdTodayBounds.maxEntries, HouseholdTodayBounds.maxSwapBytes / size)
            let rows = (0 ..< count).map { Data(repeating: UInt8(truncatingIfNeeded: $0), count: size) }
            let wraps = (0 ..< 48).map { Data(repeating: UInt8($0), count: 700) }
            let parts = HouseholdTodayMessage.parts(wraps: wraps, rows: rows, leftSome: true)
            #expect(parts.count <= HouseholdTodayBounds.maxParts, "\(parts.count) parts of rows of \(size)")
            var gotWraps: [Data] = []
            var gotRows: [Data] = []
            for (index, part) in parts.enumerated() {
                let bytes = part.encoded
                #expect(bytes.count <= HouseholdTodayBounds.maxPartBytes)
                guard case .rows(let theseWraps, let theseRows, let place) = try HouseholdTodayMessage.decode(bytes) else { return }
                gotWraps += theseWraps
                gotRows += theseRows
                #expect(place == (index == parts.count - 1 ? .lastAndSomeLeft : .moreParts))
            }
            #expect(gotWraps == wraps && gotRows == rows)
        }
        #expect(HouseholdTodayMessage.parts(wraps: [], rows: [], leftSome: false) == [.rows(wraps: [], rows: [], place: .last)])
    }
}
