@testable import FernletCoachPairing
import Foundation
import Testing

/// The hand-over's messages as bytes. **The fixtures are never changed**, as in ``CoachPairingWireTests``.
struct CoachHandOverWireTests {
    private static let signature = WireSamples.bytes(0xAA, 64)

    private static func file(_ kind: HandOverFile.Kind) throws -> HandOverFile {
        try #require(HandOverFile(id: HandOverSamples.id(1), kind: kind, bytes: 200_000, hash: WireSamples.bytes(0x55)))
    }

    static func coachMessages() throws -> [(CoachHandOverMessage, String)] {
        let id = "01 00*5 40 00 80 00*6 01", coach = "c0 00*5 40 00 80 00*6 c0"
        return [(.greets(try WireSamples.number(0x11)), "4643 48 0002 81 00000020 11*32"),
                (.proves(signature: signature), "4643 48 0002 82 00000040 aa*64"),
                (.standing(try HandOverSamples.standing(edition: 258), from: try HandOverSamples.device(0xD1)), "4643 48 0002 83 00000036 d1*32 \(coach) 00000102 00 00"),
                (.standing(try HandOverSamples.standing(edition: 1, key: 0x77, removed: [0xE2, 0xE1]), from: try HandOverSamples.device(0xD1)),
                 "4643 48 0002 83 00000536 d1*32 \(coach) 00000001 01 77*1216 02 e1*32 e2*32"),
                (.item(try #require(HandOverItem(id: HandOverSamples.id(1), kind: .plan, document: Data("{}".utf8)))), "4643 48 0002 84 00000013 \(id) 50 7b7d"),
                (.item(try #require(HandOverItem(id: HandOverSamples.id(1), kind: .recipe, document: Data("{}".utf8)))), "4643 48 0002 84 00000013 \(id) 52 7b7d"),
                (.item(try #require(HandOverItem(id: HandOverSamples.id(1), kind: .copy, document: Data("{}".utf8)))), "4643 48 0002 84 00000013 \(id) 43 7b7d"),
                (.address(HandOverSamples.id(1)), "4643 48 0002 86 00000010 \(id)"),
                (.file(.offers(try file(.coachVideo))), "4643 48 0002 90 00000035 \(id) 56 00030d40 55*32"), (.file(.offers(try file(.clip))), "4643 48 0002 90 00000035 \(id) 43 00030d40 55*32"),
                (.file(.piece(Data([1, 2]), of: HandOverSamples.id(1), at: 196_608)), "4643 48 0002 91 00000016 \(id) 00030000 0102"),
                (.file(.takesBack(HandOverSamples.id(1))), "4643 48 0002 92 00000010 \(id)"),
                (.file(.wants(HandOverSamples.id(1), from: 258)), "4643 48 0002 98 00000014 \(id) 00000102"), (.file(.got(HandOverSamples.id(1), upTo: 258)), "4643 48 0002 99 00000014 \(id) 00000102"),
                (.file(.replies(HandOverSamples.id(1), .saved)), "4643 48 0002 9a 00000011 \(id) 01"),
                (.allHere, "4643 48 0002 85 00000000"), (.done, "4643 48 0002 8e 00000000"), (.stops(.unknownPhone), "4643 48 0002 8f 00000001 07")]
    }

    static func phoneMessages() throws -> [(PhoneHandOverMessage, String)] {
        [(.answers(try WireSamples.number(0x22)), "4643 48 0002 01 00000020 22*32"),
         (.proves(key: WireSamples.bytes(0x33), signature: signature), "4643 48 0002 02 00000060 33*32 aa*64"),
         (.knows(WireSamples.bytes(0x44)), "4643 48 0002 03 00000020 44*32"),
         (.replies(HandOverSamples.id(1), .leftOut), "4643 48 0002 04 00000011 01 00*5 40 00 80 00*6 01 03"),
         (.hasAddress(HandOverSamples.id(1)), "4643 48 0002 06 00000010 01 00*5 40 00 80 00*6 01"),
         (.file(.offers(try file(.checkIn))), "4643 48 0002 10 00000035 01 00*5 40 00 80 00*6 01 49 00030d40 55*32"),
         (.file(.replies(HandOverSamples.id(1), .notGenuine)), "4643 48 0002 1a 00000011 01 00*5 40 00 80 00*6 01 0a"),
         (.asks, "4643 48 0002 05 00000000"),
         (.done, "4643 48 0002 0e 00000000"), (.stops(.cancelled), "4643 48 0002 0f 00000001 01")]
    }

    @Test func everyMessageHasItsFixedBytesAndComesBack() throws {
        for (message, spelling) in try Self.coachMessages() {
            #expect(WireSamples.hex(message.bytes) == WireSamples.spelled(spelling))
            #expect(try CoachHandOverMessage(bytes: message.bytes, most: 10_000) == message)
        }
        for (message, spelling) in try Self.phoneMessages() {
            #expect(WireSamples.hex(message.bytes) == WireSamples.spelled(spelling))
            #expect(try PhoneHandOverMessage(bytes: message.bytes, most: 1_024) == message)
        }
    }

    /// Both devices work the mark of a standing out, so it is fixed as well, within one version of the rules.
    @Test func theMarkOfAStandingIsFixed() throws {
        #expect(WireSamples.hex(try HandOverSamples.standing(edition: 1, key: 0x77, removed: [0xE1]).mark) == "cbd1d2998d064944d5a40adf307318d408e0840b7b03fc2fef89f2238aaca8a9")
    }

    @Test func everyAnswerAndEndingHasItsNumber() throws {
        let answers: [HandOverReply: UInt8] = [.saved: 1, .waiting: 2, .leftOut: 3, .alreadyHad: 4, .receivingOff: 5, .noRoom: 6, .couldNotSave: 7, .needsUpdate: 8, .cannotRead: 9]
        for reply in HandOverReply.allCases {
            let message = PhoneHandOverMessage.replies(HandOverSamples.id(1), reply)
            #expect(try message.bytes.last == answers[reply] && PhoneHandOverMessage(bytes: message.bytes, most: 1_024) == message)
        }
        let endings: [HandOverEnding: UInt8] = [.cancelled: 1, .notGenuine: 2, .outOfTurn: 3, .thisIsTooOld: 4, .otherIsTooOld: 5, .noAnswer: 6, .unknownPhone: 7, .removedDevice: 8, .couldNotSign: 9, .notKept: 10]
        for ending in HandOverEnding.allCases {
            #expect(PhoneHandOverMessage.stops(ending).bytes.last == endings[ending])
            #expect(try CoachHandOverMessage(bytes: CoachHandOverMessage.stops(ending).bytes, most: 100) == .stops(ending))
        }
        for byte: UInt8 in [0, 11, 255] {
            #expect(throws: WireFailure.malformed) { try PhoneHandOverMessage(bytes: WireFrame.bytes(.handOver, version: 2, kind: 0x0F, Data([byte])), most: 100) }
        }
        for byte: UInt8 in [0, 10, 255] {
            #expect(throws: WireFailure.malformed) { try PhoneHandOverMessage(bytes: WireFrame.bytes(.handOver, version: 2, kind: 0x04, Data(count: 16), Data([byte])), most: 100) }
        }
    }

    /// The words about files have the same numbers both ways, and each device may offer only its own kinds.
    @Test func filesHaveTheirNumbers() throws {
        let answers: [HandOverFileReply: UInt8] = [.saved: 1, .alreadyHad: 2, .notWanted: 3, .receivingOff: 4, .noRoom: 5, .couldNotSave: 6, .damaged: 7, .cannotOpen: 8, .needsUpdate: 9, .notGenuine: 10, .noKeyYet: 11]
        for reply in HandOverFileReply.allCases {
            let said = PhoneHandOverMessage.file(.replies(HandOverSamples.id(1), reply)).bytes
            #expect(said.last == answers[reply] ?? 0)
            // What a device can only say to its own app is no word between two.
            if reply == .takenBack { #expect(throws: WireFailure.malformed) { try PhoneHandOverMessage(bytes: said, most: 100) } } else {
                #expect(try PhoneHandOverMessage(bytes: said, most: 100) == .file(.replies(HandOverSamples.id(1), reply)))
            }
        }
        for kind in HandOverFile.Kind.allCases {
            let offer = FileWord.offers(try Self.file(kind))
            #expect(((try? CoachHandOverMessage(bytes: CoachHandOverMessage.file(offer).bytes, most: 100)) != nil) == (kind != .checkIn))
            #expect(((try? PhoneHandOverMessage(bytes: PhoneHandOverMessage.file(offer).bytes, most: 100)) != nil) == (kind == .checkIn))
        }
    }

    /// An offer beyond what its kind may have isn't read, and a piece never has more than one.
    @Test func filesAreBounded() throws {
        for kind in HandOverFile.Kind.allCases {
            #expect(HandOverFile(id: UUID(), kind: kind, bytes: kind.mostBytes, hash: WireSamples.bytes(1)) != nil && kind.mostBytes < Int(UInt32.max))
            #expect(HandOverFile(id: UUID(), kind: kind, bytes: kind.mostBytes + 1, hash: WireSamples.bytes(1)) == nil && HandOverFile(id: UUID(), kind: kind, bytes: 0, hash: WireSamples.bytes(1)) == nil)
        }
        #expect(HandOverFile(id: UUID(), kind: .clip, bytes: 1, hash: WireSamples.bytes(1, 31)) == nil)
        let head = HandOverSamples.id(1).wireBytes
        for size in [0, HandOverFile.Kind.coachVideo.mostBytes + 1] {
            let offer = WireFrame.bytes(.handOver, version: 2, kind: 0x90, head, Data([0x56]), WireBytes.number(size, in: 4), WireSamples.bytes(1))
            #expect(throws: WireFailure.malformed) { try CoachHandOverMessage(bytes: offer, most: 100) }
        }
        let largest = CoachHandOverMessage.file(.piece(Data(count: HandOverFile.pieceBytes), of: HandOverSamples.id(1), at: 0)).bytes
        #expect(largest.count <= HandOverWire.longestMessage)
        #expect(throws: Never.self) { try CoachHandOverMessage(bytes: largest, most: HandOverWire.longestMessage) }
        for bytes in [Data(), Data(count: HandOverFile.pieceBytes + 1)] {
            let piece = WireFrame.bytes(.handOver, version: 2, kind: 0x91, head, WireBytes.number(0, in: 4), bytes)
            #expect(throws: WireFailure.malformed) { try CoachHandOverMessage(bytes: piece, most: HandOverWire.longestMessage) }
        }
    }

    @Test func nothingDamagedIsRead() throws {
        for (message, _) in try Self.coachMessages() {
            for bytes in WireSamples.damaged(message.bytes) {
                // A document and a piece have no length of their own, so one byte more or less is another one.
                let isOpen = switch message { case .item, .file(.piece): true default: false }
                if isOpen, let read = try? CoachHandOverMessage(bytes: bytes, most: 10_000) { #expect(read != message); continue }
                #expect(throws: WireFailure.self) { try CoachHandOverMessage(bytes: bytes, most: 10_000) }
            }
        }
        for (message, _) in try Self.phoneMessages() {
            for bytes in WireSamples.damaged(message.bytes) { #expect(throws: WireFailure.self) { try PhoneHandOverMessage(bytes: bytes, most: 1_024) } }
        }
    }

    /// The kinds kept for later among them.
    @Test func unknownKindsAreRefused() {
        for kind in UInt8.min...UInt8.max {
            let bytes = WireFrame.bytes(.handOver, version: 2, kind: kind)
            if !(0x81...0x86).contains(kind), ![0x8E, 0x8F, 0x90, 0x91, 0x92, 0x98, 0x99, 0x9A].contains(kind) { #expect(throws: WireFailure.unknownKind) { try CoachHandOverMessage(bytes: bytes, most: 100) } }
            if !(0x01...0x06).contains(kind), ![0x0E, 0x0F, 0x10, 0x11, 0x12, 0x18, 0x19, 0x1A].contains(kind) { #expect(throws: WireFailure.unknownKind) { try PhoneHandOverMessage(bytes: bytes, most: 1_024) } }
        }
    }

    /// One standing has one spelling.
    @Test func aStandingHasOneSpelling() throws {
        let start = WireSamples.bytes(0xD1) + Data(count: 16) + WireBytes.number(1, in: 4)
        func standing(_ rest: Data) throws -> CoachHandOverMessage { try CoachHandOverMessage(bytes: WireFrame.bytes(.handOver, version: 2, kind: 0x83, start, rest), most: 10_000) }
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
        let many = try #require(CoachStanding(coach: UUID(), edition: .max, receivingKey: WireSamples.bytes(1, ReceivingKey.length), removedDevices: Set(try (0..<64).map { try HandOverSamples.device($0) })))
        let message = CoachHandOverMessage.standing(many, from: try HandOverSamples.device(0xFF))
        #expect(try CoachHandOverMessage(bytes: message.bytes, most: HandOverWire.longestMessage) == message)
    }
}
