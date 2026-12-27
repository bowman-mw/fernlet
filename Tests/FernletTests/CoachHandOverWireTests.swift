@testable import FernletCoachPairing
import Foundation
import Testing

/// The hand-over's messages as bytes. **The fixtures are never changed**, as in ``CoachPairingWireTests``.
struct CoachHandOverWireTests {
    private static let signature = WireSamples.bytes(0xAA, 64)

    static func coachMessages() throws -> [(CoachHandOverMessage, String)] {
        let id = "01 00*5 40 00 80 00*6 01", coach = "c0 00*5 40 00 80 00*6 c0"
        return [(.greets(try WireSamples.number(0x11)), "4643 48 0001 81 00000020 11*32"),
                (.proves(signature: signature), "4643 48 0001 82 00000040 aa*64"),
                (.standing(try HandOverSamples.standing(edition: 258), from: try HandOverSamples.device(0xD1)), "4643 48 0001 83 00000036 d1*32 \(coach) 00000102 00 00"),
                (.standing(try HandOverSamples.standing(edition: 1, key: 0x77, removed: [0xE2, 0xE1]), from: try HandOverSamples.device(0xD1)),
                 "4643 48 0001 83 00000096 d1*32 \(coach) 00000001 01 77*32 02 e1*32 e2*32"),
                (.item(try #require(HandOverItem(id: HandOverSamples.id(1), kind: .plan, document: Data("{}".utf8)))), "4643 48 0001 84 00000013 \(id) 50 7b7d"),
                (.item(try #require(HandOverItem(id: HandOverSamples.id(1), kind: .recipe, document: Data("{}".utf8)))), "4643 48 0001 84 00000013 \(id) 52 7b7d"),
                (.allHere, "4643 48 0001 85 00000000"), (.done, "4643 48 0001 8e 00000000"), (.stops(.unknownPhone), "4643 48 0001 8f 00000001 07")]
    }

    static func phoneMessages() throws -> [(PhoneHandOverMessage, String)] {
        [(.answers(try WireSamples.number(0x22)), "4643 48 0001 01 00000020 22*32"),
         (.proves(key: WireSamples.bytes(0x33), signature: signature), "4643 48 0001 02 00000060 33*32 aa*64"),
         (.knows(WireSamples.bytes(0x44)), "4643 48 0001 03 00000020 44*32"),
         (.replies(HandOverSamples.id(1), .leftOut), "4643 48 0001 04 00000011 01 00*5 40 00 80 00*6 01 03"),
         (.asks, "4643 48 0001 05 00000000"),
         (.done, "4643 48 0001 0e 00000000"), (.stops(.cancelled), "4643 48 0001 0f 00000001 01")]
    }

    @Test func everyMessageHasItsFixedBytesAndComesBack() throws {
        for (message, spelling) in try Self.coachMessages() {
            #expect(WireSamples.hex(message.bytes) == WireSamples.spelled(spelling))
            #expect(try CoachHandOverMessage(bytes: message.bytes, most: 1_024) == message)
        }
        for (message, spelling) in try Self.phoneMessages() {
            #expect(WireSamples.hex(message.bytes) == WireSamples.spelled(spelling))
            #expect(try PhoneHandOverMessage(bytes: message.bytes) == message)
        }
    }

    /// The mark of a standing is kept by phones, so it is fixed as well.
    @Test func theMarkOfAStandingIsFixed() throws {
        #expect(WireSamples.hex(try HandOverSamples.standing(edition: 1, key: 0x77, removed: [0xE1]).mark) == "c7d4ac1cbda5a9db4e4ddf6901c6e5e1607a0edca15338d8246d86d5bd94e649")
    }

    @Test func everyAnswerAndEndingHasItsNumber() throws {
        let answers: [HandOverReply: UInt8] = [.saved: 1, .waiting: 2, .leftOut: 3, .alreadyHad: 4, .receivingOff: 5, .noRoom: 6, .couldNotSave: 7, .needsUpdate: 8, .cannotRead: 9]
        for reply in HandOverReply.allCases {
            let message = PhoneHandOverMessage.replies(HandOverSamples.id(1), reply)
            #expect(try message.bytes.last == answers[reply] && PhoneHandOverMessage(bytes: message.bytes) == message)
        }
        let endings: [HandOverEnding: UInt8] = [.cancelled: 1, .notGenuine: 2, .outOfTurn: 3, .thisIsTooOld: 4, .otherIsTooOld: 5, .noAnswer: 6, .unknownPhone: 7, .removedDevice: 8, .couldNotSign: 9, .notKept: 10]
        for ending in HandOverEnding.allCases {
            #expect(PhoneHandOverMessage.stops(ending).bytes.last == endings[ending])
            #expect(try CoachHandOverMessage(bytes: CoachHandOverMessage.stops(ending).bytes, most: 100) == .stops(ending))
        }
        for byte: UInt8 in [0, 11, 255] {
            #expect(throws: WireFailure.malformed) { try PhoneHandOverMessage(bytes: WireFrame.bytes(.handOver, version: 1, kind: 0x0F, Data([byte]))) }
        }
        for byte: UInt8 in [0, 10, 255] {
            #expect(throws: WireFailure.malformed) { try PhoneHandOverMessage(bytes: WireFrame.bytes(.handOver, version: 1, kind: 0x04, Data(count: 16), Data([byte]))) }
        }
    }

    @Test func nothingDamagedIsRead() throws {
        for (message, _) in try Self.coachMessages() {
            for bytes in WireSamples.damaged(message.bytes) {
                // A document has no length of its own, so one byte more or less is another document.
                if case .item = message, let read = try? CoachHandOverMessage(bytes: bytes, most: 1_024) { #expect(read != message); continue }
                #expect(throws: WireFailure.self) { try CoachHandOverMessage(bytes: bytes, most: 1_024) }
            }
        }
        for (message, _) in try Self.phoneMessages() {
            for bytes in WireSamples.damaged(message.bytes) { #expect(throws: WireFailure.self) { try PhoneHandOverMessage(bytes: bytes) } }
        }
    }

    /// The kinds kept for later among them.
    @Test func unknownKindsAreRefused() {
        for kind in UInt8.min...UInt8.max {
            let bytes = WireFrame.bytes(.handOver, version: 1, kind: kind)
            if !(0x81...0x85).contains(kind), ![0x8E, 0x8F].contains(kind) { #expect(throws: WireFailure.unknownKind) { try CoachHandOverMessage(bytes: bytes, most: 100) } }
            if !(0x01...0x05).contains(kind), ![0x0E, 0x0F].contains(kind) { #expect(throws: WireFailure.unknownKind) { try PhoneHandOverMessage(bytes: bytes) } }
        }
    }

    /// One standing has one spelling.
    @Test func aStandingHasOneSpelling() throws {
        let start = WireSamples.bytes(0xD1) + Data(count: 16) + WireBytes.number(1, in: 4)
        func standing(_ rest: Data) throws -> CoachHandOverMessage { try CoachHandOverMessage(bytes: WireFrame.bytes(.handOver, version: 1, kind: 0x83, start, rest), most: 10_000) }
        #expect(throws: Never.self) { try standing(Data([0, 0])) }
        let one = WireSamples.bytes(1), two = WireSamples.bytes(2)
        let noSuchFlag: Data = Data([2]) + one + Data([0])
        let wrongOrder: Data = Data([0, 2]) + two + one
        let sameTwice: Data = Data([0, 2]) + one + one
        let tooMany: Data = Data([0, 65]) + Data(count: 65 * 32)
        let missing = Data([0, 1])
        for rest in [noSuchFlag, wrongOrder, sameTwice, tooMany, missing] {
            #expect(throws: WireFailure.malformed) { try standing(rest) }
        }
    }

    @Test func theLargestItemJustFits() throws {
        let item = try #require(HandOverItem(id: UUID(), kind: .plan, document: Data(count: HandOverItem.mostBytes))), bytes = CoachHandOverMessage.item(item).bytes
        #expect(bytes.count == HandOverWire.longestMessage && bytes.count <= 256 * 1_024)
        #expect(try CoachHandOverMessage(bytes: bytes, most: HandOverWire.longestMessage) == .item(item))
        #expect(throws: WireFailure.tooLong) { try CoachHandOverMessage(bytes: bytes + [0], most: HandOverWire.longestMessage) }
        #expect(HandOverItem(id: UUID(), kind: .plan, document: Data(count: HandOverItem.mostBytes + 1)) == nil && HandOverItem(id: UUID(), kind: .plan, document: Data()) == nil)
        // The longest standing fits before anything long does.
        let many = try #require(CoachStanding(coach: UUID(), edition: .max, receivingKey: WireSamples.bytes(1), removedDevices: Set(try (0..<64).map { try HandOverSamples.device($0) })))
        let message = CoachHandOverMessage.standing(many, from: try HandOverSamples.device(0xFF))
        #expect(try CoachHandOverMessage(bytes: message.bytes, most: HandOverWire.longestMessage) == message)
    }
}
