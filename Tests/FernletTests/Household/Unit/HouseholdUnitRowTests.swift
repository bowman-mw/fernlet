// HouseholdUnitRowTests.swift
// The two kinds of lasting row and their one byte layout (plan section 2, "There are two kinds of
// row"; the layout comment at the top of HouseholdRow.swift).

import CryptoKit
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdUnitRowTests {
    private let household = HouseholdID(unchecked: HouseholdUnitBytes.run(0x10, 16))
    private let item = HouseholdItemID(unchecked: HouseholdUnitBytes.run(0x30, 16))
    private let stamp = HouseholdStamp(milliseconds: 1_800_000_000_000, counter: 2, tieBreak: 99)

    /// The bytes of a row up to and including its body, written by hand from the layout comment.
    private func prefix(layout: UInt8 = 1, format: UInt16 = 1, minReader: UInt16 = 1, rowClass: UInt8,
                        token: Data, tokenCount: UInt8? = nil, owner: Data = Data(), state: UInt8 = 0,
                        photoFlag: UInt8 = 0, photoDigest: Data = Data(), body: Data,
                        bodyCount: UInt32? = nil) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendByte(layout)
        writer.appendUInt16(format)
        writer.appendUInt16(minReader)
        writer.appendByte(rowClass)
        writer.appendFixed(household.bytes)
        writer.appendByte(tokenCount ?? UInt8(token.count))
        writer.appendFixed(token)
        writer.appendFixed(owner)
        writer.appendFixed(item.bytes)
        stamp.write(to: &writer)
        writer.appendByte(state)
        writer.appendByte(photoFlag)
        writer.appendFixed(photoDigest)
        writer.appendUInt32(bodyCount ?? UInt32(body.count))
        writer.appendFixed(body)
        return writer.bytes
    }

    private func header(_ kind: HouseholdKnownKind, state: HouseholdRowState = .live, photoDigest: Data? = nil,
                        minReader: UInt16 = HouseholdFormat.reader) -> HouseholdRowHeader {
        HouseholdRowHeader(minReader: minReader, household: household, kind: HouseholdRowKind(kind), item: item,
                           stamp: stamp, state: state, photoDigest: photoDigest)
    }

    // MARK: - Round trips

    @Test func anAuthoredRowRoundTripsByteForByte() throws {
        let person = HouseholdUnitPerson()
        let digest = Data(SHA256.hash(data: Data("photo".utf8)))
        let bodies = [Data(), Data("soup".utf8), HouseholdUnitBytes.run(0, 3_000)]
        for state in [HouseholdRowState.live, .removed] {
            for photoDigest in [nil, digest] {
                for body in bodies {
                    let row = try person.row(HouseholdRowKind(.recipe), household: household, item: item,
                                             stamp: stamp, body: body, state: state, photoDigest: photoDigest)
                    let decoded = try HouseholdLastingRow.decode(row.bytes)
                    #expect(decoded == .authored(row))
                    #expect(decoded.bytes == row.bytes)
                    guard case .authored(let again) = decoded else {
                        Issue.record("an authored row decoded as something else")
                        continue
                    }
                    #expect(again.author == person.member)
                    #expect(again.device == person.device)
                    #expect(again.body == body)
                    #expect(again.header == header(.recipe, state: state, photoDigest: photoDigest))
                    #expect(again.signature.count == 64)
                    // Written again from its decoded fields, it is the same bytes.
                    let redraft = try HouseholdAuthoredDraft(header: again.header, author: again.author,
                                                             device: again.device, body: again.body)
                    #expect(try redraft.signed(with: again.signature).bytes == row.bytes)
                }
            }
        }
    }

    @Test func aJointRowRoundTripsByteForByte() throws {
        let bodies = [Data(), Data("leeks".utf8), HouseholdUnitBytes.run(7, 5_000)]
        for state in [HouseholdRowState.live, .cleared, .removed] {
            for body in bodies {
                let row = try HouseholdJointRow(header: header(.grocery, state: state), body: body)
                let decoded = try HouseholdLastingRow.decode(row.bytes)
                #expect(decoded == .joint(row))
                #expect(decoded.bytes == row.bytes)
                #expect(decoded.body == body)
                #expect(decoded.header == header(.grocery, state: state))
                #expect(decoded.author == nil)
                #expect(decoded.rowClass == .joint)
                #expect(try HouseholdJointRow(header: decoded.header, body: decoded.body).bytes == row.bytes)
            }
        }
    }

    @Test func theLargestBodyRoundTripsAndOneByteMoreIsRefused() throws {
        let person = HouseholdUnitPerson()
        let largest = Data(count: HouseholdBounds.maxBodyBytes)
        let joint = try HouseholdJointRow(header: header(.grocery), body: largest)
        #expect(try HouseholdLastingRow.decode(joint.bytes).body.count == 64 * 1024)
        let authored = try person.row(HouseholdRowKind(.recipe), household: household, item: item, stamp: stamp, body: largest)
        #expect(try HouseholdLastingRow.decode(authored.bytes).body.count == 64 * 1024)

        let tooLarge = Data(count: HouseholdBounds.maxBodyBytes + 1)
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdJointRow(header: header(.grocery), body: tooLarge) }
        #expect(throws: HouseholdDecodingError.overLimit) {
            try HouseholdAuthoredDraft(header: header(.recipe), author: person.member, device: person.device, body: tooLarge)
        }
    }

    @Test func aBodyOverSixtyFourKilobytesIsRefusedOnTheWireToo() {
        let tooLarge = Data(count: HouseholdBounds.maxBodyBytes + 1)
        let bytes = prefix(rowClass: 2, token: Data("grocery".utf8), body: tooLarge)
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdLastingRow.decode(bytes) }
        // A length that claims more than 64 KB is refused before the body is looked for.
        let claimed = prefix(rowClass: 2, token: Data("grocery".utf8), body: Data(), bodyCount: UInt32.max)
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdLastingRow.decode(claimed) }
    }

    // MARK: - What a joint row does not carry

    @Test func aJointRowHasNoAuthorDeviceOrSignatureBytes() throws {
        let body = Data("leeks".utf8)
        let joint = try HouseholdJointRow(header: header(.grocery), body: body)
        // Every byte is accounted for by the fields a joint row has; there is no room for anything else.
        let token = "grocery".utf8.count
        let expected = 1 + 2 + 2 + 1 + 16 + 1 + token + 16 + 20 + 1 + 1 + 4 + body.count
        #expect(joint.bytes.count == expected)
        #expect(joint.bytes == prefix(rowClass: 2, token: Data("grocery".utf8), body: body))
        // The item follows the kind token directly: no 16-byte author and no 32-byte device between.
        let afterToken = 1 + 2 + 2 + 1 + 16 + 1 + token
        #expect(joint.bytes.dropFirst(afterToken).prefix(16) == item.bytes)
        // The row ends with its body: no signature length and no signature after it.
        #expect(joint.bytes.suffix(body.count) == body)
        #expect(HouseholdLastingRow.joint(joint).author == nil)
    }

    @Test func anAuthoredRowIsAJointRowsFieldsPlusAuthorDeviceAndSignature() throws {
        let person = HouseholdUnitPerson()
        let body = Data("soup".utf8)
        let row = try person.row(HouseholdRowKind(.recipe), household: household, item: item, stamp: stamp, body: body)
        let unsigned = prefix(rowClass: 1, token: Data("recipe".utf8), owner: person.member.bytes + person.device, body: body)
        #expect(row.bytes.prefix(unsigned.count) == unsigned)
        #expect(row.bytes.count == unsigned.count + 2 + 64)
        #expect(row.bytes.dropFirst(unsigned.count).prefix(2) == Data([0, 64]))
        #expect(row.bytes.suffix(64) == row.signature)
    }

    @Test func aJointRowWithAnythingAfterItsBodyIsRefused() throws {
        let joint = try HouseholdJointRow(header: header(.grocery), body: Data("leeks".utf8))
        // A signature glued on to a joint row does not make it an authored one.
        #expect(throws: HouseholdDecodingError.trailingBytes) { try HouseholdLastingRow.decode(joint.bytes + Data([0])) }
        #expect(throws: HouseholdDecodingError.trailingBytes) {
            try HouseholdLastingRow.decode(joint.bytes + Data([0, 64]) + Data(count: 64))
        }
    }

    // MARK: - Tampering

    @Test func anySingleFlippedBitInAnAuthoredRowMakesDecodeThrow() throws {
        let person = HouseholdUnitPerson()
        let row = try person.row(HouseholdRowKind(.recipe), household: household, item: item, stamp: stamp,
                                 body: Data("soup".utf8))
        _ = try HouseholdLastingRow.decode(row.bytes)
        var accepted: [String] = []
        for index in 0 ..< row.bytes.count {
            for bit in 0 ..< 8 {
                let changed = HouseholdUnitBytes.flipped(row.bytes, at: index, mask: 1 << UInt8(bit))
                if (try? HouseholdLastingRow.decode(changed)) != nil { accepted.append("\(index).\(bit)") }
            }
        }
        #expect(row.bytes.count > 150)
        #expect(accepted.isEmpty, "decode accepted a row changed at byte.bit \(accepted)")
    }

    @Test func anAuthoredRowWithAPhotoDigestIsTamperEvidentToo() throws {
        let person = HouseholdUnitPerson()
        let digest = Data(SHA256.hash(data: Data("photo".utf8)))
        let row = try person.row(HouseholdRowKind(.recipe), household: household, item: item, stamp: stamp,
                                 body: Data(), state: .removed, photoDigest: digest)
        var accepted: [Int] = []
        for index in 0 ..< row.bytes.count {
            let changed = HouseholdUnitBytes.flipped(row.bytes, at: index, mask: 0xff)
            if (try? HouseholdLastingRow.decode(changed)) != nil { accepted.append(index) }
        }
        #expect(accepted.isEmpty, "decode accepted a row changed at byte \(accepted)")
    }

    @Test func aTruncatedOrExtendedAuthoredRowIsRefused() throws {
        let person = HouseholdUnitPerson()
        let row = try person.row(HouseholdRowKind(.recipe), household: household, item: item, stamp: stamp,
                                 body: Data("soup".utf8))
        for count in 0 ..< row.bytes.count {
            #expect(throws: HouseholdDecodingError.self) { try HouseholdLastingRow.decode(Data(row.bytes.prefix(count))) }
        }
        #expect(throws: HouseholdDecodingError.trailingBytes) { try HouseholdLastingRow.decode(row.bytes + Data([0])) }
    }

    @Test func aSignatureByAnotherPhoneIsRefused() throws {
        let author = HouseholdUnitPerson()
        let other = HouseholdUnitPerson()
        let draft = try HouseholdAuthoredDraft(header: header(.recipe), author: author.member, device: author.device,
                                               body: Data("soup".utf8))
        #expect(throws: HouseholdDecodingError.malformed) { try draft.signed(with: try other.signature(over: draft.transcript)) }
        #expect(throws: HouseholdDecodingError.malformed) { try draft.signed(with: Data(count: 64)) }
        #expect(throws: HouseholdDecodingError.malformed) { try draft.signed(with: Data()) }
    }

    @Test func aSignatureOverTheRowWithoutItsPurposeIsRefused() throws {
        let person = HouseholdUnitPerson()
        let draft = try HouseholdAuthoredDraft(header: header(.recipe), author: person.member, device: person.device,
                                               body: Data("soup".utf8))
        // The transcript is the purpose behind its length, then the unsigned row. A signature over
        // the unsigned row alone is some other protocol's signature.
        #expect(throws: HouseholdDecodingError.malformed) { try draft.signed(with: try person.signature(over: draft.unsigned)) }
        #expect(try draft.signed(with: try person.signature(over: draft.transcript)).body == Data("soup".utf8))
    }

    @Test func aDraftNeedsAThirtyTwoByteDeviceKey() {
        #expect(throws: HouseholdDecodingError.malformed) {
            try HouseholdAuthoredDraft(header: header(.recipe), author: .random(), device: Data(count: 31), body: Data())
        }
    }

    // MARK: - Classes

    @Test func aKnownJointKindWrittenAsAuthoredIsRefused() throws {
        let person = HouseholdUnitPerson()
        for kind in HouseholdKnownKind.allCases where kind.rowClass == .joint {
            let draft = try HouseholdAuthoredDraft(header: header(kind), author: person.member, device: person.device,
                                                   body: Data("x".utf8))
            // The signature is good; the class is wrong.
            #expect(throws: HouseholdDecodingError.malformed, "\(kind.rawValue)") {
                try draft.signed(with: try person.signature(over: draft.transcript))
            }
        }
    }

    @Test func aKnownAuthoredKindWrittenAsJointIsRefused() throws {
        for kind in HouseholdKnownKind.allCases where kind.rowClass == .authored {
            let bytes = prefix(rowClass: 2, token: Data(kind.rawValue.utf8), body: Data("x".utf8))
            #expect(throws: HouseholdDecodingError.malformed, "\(kind.rawValue)") { try HouseholdLastingRow.decode(bytes) }
        }
    }

    @Test func everyKnownKindDecodesInItsOwnClass() throws {
        let person = HouseholdUnitPerson()
        for kind in HouseholdKnownKind.allCases {
            switch kind.rowClass {
            case .joint:
                let row = try HouseholdJointRow(header: header(kind), body: Data("x".utf8))
                #expect(try HouseholdLastingRow.decode(row.bytes).header.kind.known == kind)
            case .authored:
                // A device's own row is its signer's: its item is a digest of the signing key.
                let own = kind == .device ? HouseholdDeviceRow.item(for: person.device) : item
                let row = try person.row(HouseholdRowKind(kind), household: household, item: own, stamp: stamp, body: Data("x".utf8))
                #expect(try HouseholdLastingRow.decode(row.bytes).header.kind.known == kind)
            }
        }
    }

    // Class byte 3 is reserved for the "today rows" of step 3 (dishes on the table, tubs, walks). They
    // pass only in person and are never stored on a shelf, so nothing that reads a lasting row may
    // take one: HouseholdRow.swift, "TODAY ROWS ARE NOT LASTING ROWS", and plan section 11, "Today rows".
    @Test func classByteThreeIsRefusedBecauseTodayRowsPassOnlyInPersonAndAreNeverLastingRows() {
        let jointShaped = prefix(rowClass: 3, token: Data("grocery".utf8), body: Data("x".utf8))
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(jointShaped) }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(jointShaped, verifying: false) }
        let unknownKind = prefix(rowClass: 3, token: Data("table-dish".utf8), body: Data("x".utf8))
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(unknownKind) }
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(unknownKind, verifying: false) }
        let authoredShaped = prefix(rowClass: 3, token: Data("table-dish".utf8), owner: Data(count: 48), body: Data("x".utf8))
            + Data([0, 64]) + Data(count: 64)
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(authoredShaped, verifying: false) }
        #expect(HouseholdRowClass(rawValue: 3) == nil)
        #expect(HouseholdRowClass(rawValue: 0) == nil)
    }

    @Test func noOtherClassByteIsAccepted() {
        for value in UInt8.min ... UInt8.max where value != 1 && value != 2 {
            let bytes = prefix(rowClass: value, token: Data("future-kind".utf8), body: Data())
            #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(bytes, verifying: false) }
        }
    }

    // MARK: - Layout, readers and kinds

    @Test func anUnknownLayoutByteGivesUnknownLayout() throws {
        let joint = try HouseholdJointRow(header: header(.grocery), body: Data("leeks".utf8))
        for layout in [UInt8(0), 2, 3, 0xff] {
            var bytes = joint.bytes
            bytes[bytes.startIndex] = layout
            #expect(throws: HouseholdDecodingError.unknownLayout) { try HouseholdLastingRow.decode(bytes) }
        }
        #expect(throws: HouseholdDecodingError.truncated) { try HouseholdLastingRow.decode(Data()) }
    }

    @Test func aRowThatNeedsANewerReaderDecodesAndSaysItIsNotReadable() throws {
        let person = HouseholdUnitPerson()
        let newer = HouseholdFormat.reader + 1
        let joint = try HouseholdJointRow(header: header(.grocery, minReader: newer), body: Data("future".utf8))
        let decodedJoint = try HouseholdLastingRow.decode(joint.bytes)
        #expect(decodedJoint.header.minReader == newer)
        #expect(decodedJoint.header.isReadable == false)
        #expect(decodedJoint.body == Data("future".utf8))
        #expect(decodedJoint.bytes == joint.bytes)

        let authored = try person.row(HouseholdRowKind(.recipe), household: household, item: item, stamp: stamp,
                                      body: Data("future".utf8), minReader: .max)
        let decodedAuthored = try HouseholdLastingRow.decode(authored.bytes)
        #expect(decodedAuthored.header.isReadable == false)
        #expect(decodedAuthored.header.kind.known == .recipe)
        #expect(decodedAuthored.author == person.member)

        #expect(try HouseholdLastingRow.decode(try HouseholdJointRow(header: header(.grocery), body: Data()).bytes).header.isReadable)
    }

    @Test func aNewerBodyFormatIsKeptAsWritten() throws {
        let header = HouseholdRowHeader(format: 7, minReader: 1, household: household, kind: HouseholdRowKind(.grocery),
                                        item: item, stamp: stamp)
        let joint = try HouseholdJointRow(header: header, body: Data("v7".utf8))
        let decoded = try HouseholdLastingRow.decode(joint.bytes)
        #expect(decoded.header.format == 7)
        #expect(decoded.header.isReadable)
    }

    @Test func anUnknownKindTokenDecodesWithNoKnownKind() throws {
        let person = HouseholdUnitPerson()
        let kind = try #require(HouseholdRowKind(token: "fridge-tub-2"))
        let header = HouseholdRowHeader(household: household, kind: kind, item: item, stamp: stamp)
        let joint = try HouseholdJointRow(header: header, body: Data("later".utf8))
        let decodedJoint = try HouseholdLastingRow.decode(joint.bytes)
        #expect(decodedJoint.header.kind.token == "fridge-tub-2")
        #expect(decodedJoint.header.kind.known == nil)
        #expect(decodedJoint.header.isReadable == false)
        #expect(decodedJoint.bytes == joint.bytes)

        // A kind this build does not know may be of either class: only a later build can say.
        let authored = try person.row(kind, household: household, item: item, stamp: stamp, body: Data("later".utf8))
        let decodedAuthored = try HouseholdLastingRow.decode(authored.bytes)
        #expect(decodedAuthored.header.kind.known == nil)
        #expect(decodedAuthored.author == person.member)
    }

    @Test func aKindTokenIsLowerCaseLettersDigitsAndHyphensUpToFortyBytes() {
        #expect(HouseholdRowKind(token: "recipe")?.known == .recipe)
        #expect(HouseholdRowKind(token: "a") != nil)
        #expect(HouseholdRowKind(token: "kind-2") != nil)
        #expect(HouseholdRowKind(token: String(repeating: "k", count: 40)) != nil)
        let refused = ["", "Recipe", "RECIPE", "reciPe", "my kind", " recipe", "recipe ", "re\tcipe", "recipe\n",
                       "gym_item", "gym.item", "café", "рецепт", "recipe\u{0}",
                       String(repeating: "k", count: 41), String(repeating: "k", count: 255)]
        for token in refused {
            #expect(HouseholdRowKind(token: token) == nil, "\(token.debugDescription) was accepted")
        }
    }

    @Test func aBadKindTokenOnTheWireIsRefused() {
        for token in ["Recipe", "my kind", "gym_item", "recipe\u{0}", "café"] {
            let bytes = prefix(rowClass: 2, token: Data(token.utf8), body: Data())
            #expect(throws: HouseholdDecodingError.malformed, "\(token.debugDescription)") {
                try HouseholdLastingRow.decode(bytes)
            }
        }
        let empty = prefix(rowClass: 2, token: Data(), body: Data())
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(empty) }
        let invalidUTF8 = prefix(rowClass: 2, token: Data([0xff, 0xfe]), body: Data())
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(invalidUTF8) }
    }

    @Test func aKindTokenOverFortyBytesOnTheWireIsRefused() throws {
        let forty = prefix(rowClass: 2, token: Data(String(repeating: "k", count: 40).utf8), body: Data())
        #expect(try HouseholdLastingRow.decode(forty).header.kind.known == nil)
        let fortyOne = prefix(rowClass: 2, token: Data(String(repeating: "k", count: 41).utf8), body: Data())
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdLastingRow.decode(fortyOne) }
        let claimed = prefix(rowClass: 2, token: Data("k".utf8), tokenCount: 255, body: Data())
        #expect(throws: HouseholdDecodingError.overLimit) { try HouseholdLastingRow.decode(claimed) }
    }

    @Test func anUnknownStateOrPhotoFlagIsRefused() {
        let state = prefix(rowClass: 2, token: Data("grocery".utf8), state: 3, body: Data())
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(state) }
        let flag = prefix(rowClass: 2, token: Data("grocery".utf8), photoFlag: 2, photoDigest: Data(count: 32), body: Data())
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdLastingRow.decode(flag) }
    }

    @Test func theRowDigestCoversEveryByte() throws {
        let one = try HouseholdJointRow(header: header(.grocery), body: Data("leeks".utf8))
        let two = try HouseholdJointRow(header: header(.grocery), body: Data("leekS".utf8))
        #expect(HouseholdLastingRow.joint(one).digest.count == 32)
        #expect(HouseholdLastingRow.joint(one).digest != HouseholdLastingRow.joint(two).digest)
        #expect(HouseholdLastingRow.joint(one).digest == (try HouseholdLastingRow.decode(one.bytes)).digest)
    }
}
