import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing

/// Bytes that are easy to know again.
enum WireSamples {
    static func bytes(_ value: UInt8, _ count: Int = 32) -> Data { Data(repeating: value, count: count) }
    static func number(_ value: UInt8) throws -> OneTimeNumber { try #require(OneTimeNumber(bytes(value))) }

    static func hex(_ data: Data) -> String {
        data.map { byte in
            let digits = String(byte, radix: 16)
            return digits.count == 1 ? "0" + digits : digits
        }.joined()
    }

    /// "11*32" is 32 times the byte 0x11; a blank changes nothing.
    static func spelled(_ text: String) -> String {
        text.split(separator: " ").map { part in
            let parts = part.split(separator: "*")
            return parts.count == 2 ? String(repeating: String(parts[0]), count: Int(parts[1]) ?? 0) : String(part)
        }.joined()
    }

    /// Whatever can be done to a message by cutting it, adding to it or saying another length.
    static func damaged(_ whole: Data) -> [Data] {
        let head = WireFrame.headLength
        var all = (0..<min(whole.count, 400)).map { Data(whole.prefix($0)) }
        all.append(whole + [0])
        // The length says one more or less than there is.
        for change in [1, 255] {
            var other = whole
            other[head - 1] = other[head - 1] &+ UInt8(change)
            all.append(other)
        }
        // One byte more or less in the rest, and a length that fits.
        for rest in [whole.dropFirst(head) + [0], whole.dropFirst(head).dropLast()] where whole.count > head {
            all.append(whole.prefix(head - 4) + WireBytes.number(rest.count, in: 4) + rest)
        }
        return all
    }
}

/// The pairing messages as bytes. **The fixtures are never changed**: a change that breaks one breaks pairing with every app that is out.
struct CoachPairingWireTests {
    private static let signature = WireSamples.bytes(0xAA, 64), other = WireSamples.bytes(0xBB, 64)

    static func phoneMessages() throws -> [(PhoneMessage, String)] {
        [(.asks(version: 1, name: "Zoë", throwaway: WireSamples.bytes(0x11), signature: signature), "4643 50 0001 01 00000066 0004 5a6fc3ab 11*32 aa*64"),
         (.proof(WireSamples.bytes(0x22), commitment: WireSamples.bytes(0x33)), "4643 50 0001 02 00000040 22*32 33*32"),
         (.opens(try WireSamples.number(0x44)), "4643 50 0001 03 00000020 44*32"),
         (.same(signature: signature), "4643 50 0001 04 00000040 aa*64"),
         (.lastingKey(WireSamples.bytes(0x55), byThrowaway: signature, byItself: other), "4643 50 0001 05 000000a0 55*32 aa*64 bb*64"),
         (.stops(.cancelled), "4643 50 0001 0f 00000001 02")]
    }

    static func coachMessages() throws -> [(CoachMessage, String)] {
        [(.accepts(version: 1, throwaway: WireSamples.bytes(0x11), signature: signature), "4643 50 0001 81 00000060 11*32 aa*64"),
         (.codeRanOut, "4643 50 0001 82 00000000"),
         (.signs(lastingKey: WireSamples.bytes(0x66), number: try WireSamples.number(0x77), signature: signature), "4643 50 0001 83 00000080 66*32 77*32 aa*64"),
         (.same(signature: signature), "4643 50 0001 84 00000040 aa*64"),
         (.hasKey(signature: other), "4643 50 0001 85 00000040 bb*64"),
         (.stops(.declined), "4643 50 0001 8f 00000001 01")]
    }

    @Test func everyMessageHasItsFixedBytesAndComesBack() throws {
        for (message, spelling) in try Self.phoneMessages() {
            #expect(WireSamples.hex(message.bytes) == WireSamples.spelled(spelling))
            #expect(try PhoneMessage(bytes: message.bytes) == message)
        }
        for (message, spelling) in try Self.coachMessages() {
            #expect(WireSamples.hex(message.bytes) == WireSamples.spelled(spelling))
            #expect(try CoachMessage(bytes: message.bytes) == message)
        }
    }

    @Test func everyEndingHasItsNumber() throws {
        let numbers: [PairingEnding: UInt8] = [
            .declined: 1, .cancelled: 2, .saidDifferent: 3, .codeExpired: 4, .wrongProof: 5, .notGenuine: 6, .outOfTurn: 7, .otherVersion: 8,
            .tooManyTries: 9, .noAnswer: 10, .couldNotSign: 11, .couldNotSave: 12]
        #expect(numbers.count == PairingEnding.allCases.count)
        for ending in PairingEnding.allCases {
            #expect(PhoneMessage.stops(ending).bytes.last == numbers[ending])
            #expect(try PhoneMessage(bytes: PhoneMessage.stops(ending).bytes) == .stops(ending))
            #expect(try CoachMessage(bytes: CoachMessage.stops(ending).bytes) == .stops(ending))
        }
        for byte: UInt8 in [0, 13, 255] {
            #expect(throws: WireFailure.malformed) { try PhoneMessage(bytes: WireFrame.bytes(.pairing, version: 1, kind: 0x0F, Data([byte]))) }
        }
    }

    @Test func nothingDamagedIsRead() throws {
        for (message, _) in try Self.phoneMessages() {
            for bytes in WireSamples.damaged(message.bytes) { #expect(throws: WireFailure.self) { try PhoneMessage(bytes: bytes) } }
        }
        for (message, _) in try Self.coachMessages() {
            for bytes in WireSamples.damaged(message.bytes) { #expect(throws: WireFailure.self) { try CoachMessage(bytes: bytes) } }
        }
    }

    /// Every kind but the known ones, and the other side's, is refused.
    @Test func unknownKindsAreRefused() throws {
        for kind in UInt8.min...UInt8.max {
            let bytes = WireFrame.bytes(.pairing, version: 1, kind: kind)
            if ![0x01, 0x02, 0x03, 0x04, 0x05, 0x0F].contains(kind) { #expect(throws: WireFailure.unknownKind) { try PhoneMessage(bytes: bytes) } }
            if ![0x81, 0x82, 0x83, 0x84, 0x85, 0x8F].contains(kind) { #expect(throws: WireFailure.unknownKind) { try CoachMessage(bytes: bytes) } }
        }
        for (message, _) in try Self.phoneMessages() { #expect(throws: WireFailure.unknownKind) { try CoachMessage(bytes: message.bytes) } }
        for (message, _) in try Self.coachMessages() { #expect(throws: WireFailure.unknownKind) { try PhoneMessage(bytes: message.bytes) } }
    }

    @Test func whatIsTooLongIsntLookedAt() {
        #expect(throws: WireFailure.tooLong) { try PhoneMessage(bytes: Data(count: 1_025)) }
        #expect(throws: WireFailure.notThisProtocol) { try PhoneMessage(bytes: Data(count: 1_024)) }
        #expect(throws: WireFailure.notThisProtocol) { try PhoneMessage(bytes: Data("FCH".utf8) + Data(count: 20)) }
    }

    /// A name's length, its bytes and its spelling.
    @Test func aNameHasToBeText() throws {
        func asks(_ name: Data, saying length: Int? = nil) -> Data {
            WireFrame.bytes(.pairing, version: 1, kind: 0x01, WireBytes.number(length ?? name.count, in: 2), name, WireSamples.bytes(1), Self.signature)
        }
        #expect(try PhoneMessage(bytes: asks(Data(repeating: 0x61, count: 200))) != .stops(.cancelled))
        for bytes in [asks(Data()), asks(Data(repeating: 0x61, count: 201)), asks(Data([0xC3, 0x28])), asks(Data([0xC0, 0x80])), asks(Data("Alex".utf8), saying: 5), asks(Data("Alex".utf8), saying: 3),
                      asks(Data("Alex".utf8), saying: 65_535)] {
            #expect(throws: WireFailure.malformed) { try PhoneMessage(bytes: bytes) }
        }
    }

    /// Of another version's message only the version is read, whatever comes after it.
    @Test func anotherVersionIsToldApart() throws {
        for version in [2, 65_535] {
            let start = Data("FCP".utf8) + WireBytes.number(version, in: 2)
            for bytes in [start, start + WireSamples.bytes(9, 40)] {
                #expect(throws: WireFailure.otherVersion(version)) { try PhoneMessage(bytes: bytes) }
                #expect(PhoneMessage(received: bytes) == .asks(version: version, name: "", throwaway: Data(), signature: Data()))
                #expect(CoachMessage(received: bytes) == .accepts(version: version, throwaway: Data(), signature: Data()))
            }
        }
        #expect(throws: WireFailure.malformed) { try PhoneMessage(bytes: Data("FCP".utf8) + [0, 0]) }
    }

    @Test func bytesSayWhichProtocolTheyAre() throws {
        #expect(CoachWireProtocol(of: CoachMessage.codeRanOut.bytes) == .pairing && CoachWireProtocol(of: CoachHandOverMessage.done.bytes) == .handOver)
        for bytes in [Data(), Data("FC".utf8), Data("FCX".utf8), Data("CFP".utf8)] { #expect(CoachWireProtocol(of: bytes) == nil) }
        // Bytes that don't start at zero, as a piece of something longer.
        let piece = (Data([1, 2, 3]) + CoachMessage.codeRanOut.bytes).dropFirst(3)
        #expect(try CoachWireProtocol(of: piece) == .pairing && CoachMessage(bytes: piece) == .codeRanOut)
    }

    /// What is signed, for fixed facts. A signature is another one each time, so the text under it is held instead.
    @Test func theSignedTextsAreFixed() throws {
        let line = try #require(ConnectionMark(WireSamples.bytes(1))), key = try #require(PublicHalf(Curve25519.Signing.PrivateKey(rawRepresentation: WireSamples.bytes(2)).publicKey.rawRepresentation))
        let opening = Opening(connection: line, coachName: .sam, listNumber: try #require(ListNumber("4821")), phoneName: .alex, phoneThrowaway: key)
        let facts = PairingFacts(opening: opening, coachThrowaway: key, fingerprint: key.fingerprint(version: 1))
        let offer = facts.offer(try WireSamples.number(3), by: SymmetricKey(data: WireSamples.bytes(4)))
        let proven = try #require(offer.opened(coachNumber: try WireSamples.number(5), phoneNumber: try WireSamples.number(3), secret: SymmetricKey(data: WireSamples.bytes(4))))
        #expect(WireSamples.hex(offer.proof) == Self.proofFixture)
        #expect(WireSamples.hex(proven.text(.coachHasKey, phoneKey: key).hash) == Self.lastTextFixture)
        #expect(proven.safetyCode.digits == Self.digitsFixture)
        #expect(WireSamples.hex(PairingCode(for: key).fingerprint) == WireSamples.hex(facts.fingerprint))
        let greeting = Greeting(connection: line, coachNumber: try WireSamples.number(5), phoneNumber: try WireSamples.number(3))
        #expect(WireSamples.hex(greeting.byCoach(key).hash) == Self.coachProvesFixture)
        #expect(WireSamples.hex(greeting.byPhone(key, to: key).hash) == Self.phoneProvesFixture)
    }

    private static let proofFixture = "364a64bb57a063c839105f2f9d94c28c2205446c7cfd9f34db87b6b27a0501a6", lastTextFixture = "96ef9ba5313640a713f1b96854618ea6826f4cb762ed5c1c719d356598d32f54", digitsFixture = "519290"
    private static let coachProvesFixture = "9baf22709660e9264635d26bd1324d504bf3fa8e21ac87df59d38f33d6ed86bd", phoneProvesFixture = "9067c3f40f8f07669baf0150a8ef8d7f2ce02116fbe383fbeeeba216bc5a0208"

    // MARK: The two sides over bytes

    /// A whole pairing in which nothing but bytes goes between the two.
    @Test func aPairingOverBytesAlone() {
        let meeting = Meeting()
        meeting.overBytes = true
        meeting.go(to: .phoneSame)
        #expect(meeting.savedPhones.count == 1 && meeting.savedCoaches.count == 1)
        #expect(meeting.phoneStage == meeting.savedCoaches.first.map { .paired($0) })
    }

    @Test func nonsenseSendsAStrangerAwayAndEndsAPairing() {
        let stranger = Meeting()
        stranger.coach(.called(stranger.line))
        #expect(stranger.coach(.received(Data("hello".utf8), over: stranger.line)) == [.hangUp(stranger.line)])
        #expect(stranger.coachStage == .waitingForPhone)
        for step in [Meeting.Step.asked, .showing, .comparing] {
            let one = Meeting(), other = Meeting()
            one.go(to: step)
            other.go(to: step)
            one.coach(.received(Data("hello".utf8), over: one.line))
            other.phone(.received(Data("hello".utf8), over: other.line))
            #expect(one.coachStage == .ended(.outOfTurn, by: .thisDevice) && other.phoneStage == .ended(.outOfTurn, by: .thisDevice))
        }
        // From another connection it changes nothing.
        let meeting = Meeting(), third = ConnectionMark.random()
        meeting.go(to: .comparing)
        #expect(meeting.coach(.received(Data(), over: third)) == [.hangUp(third)] && meeting.phone(.received(Data(), over: third)) == [.hangUp(third)])
        #expect(meeting.coachSafetyCode != nil && meeting.phoneSafetyCode != nil)
    }

    /// Once paired, what comes over the connection is the hand-over's.
    @Test func handingOverDoesntDisturbAPairing() {
        let meeting = Meeting()
        meeting.go(to: .phoneSame)
        let coach = meeting.coachStage, phone = meeting.phoneStage, bytes = CoachHandOverMessage.allHere.bytes
        #expect(meeting.coach(.received(bytes, over: meeting.line)).isEmpty && meeting.phone(.received(bytes, over: meeting.line)).isEmpty)
        #expect(meeting.coachStage == coach && meeting.phoneStage == phone)
    }

    @Test func twoVersionsTellEachOther() {
        let new = Data("FCP".utf8) + [0, 2, 7, 7], waiting = Meeting(), asking = Meeting()
        waiting.coach(.called(waiting.line))
        #expect(waiting.coach(.received(new, over: waiting.line)) == [.send(.stops(.otherVersion), over: waiting.line), .hangUp(waiting.line)])
        #expect(waiting.otherVersionCalled && waiting.coachStage == .waitingForPhone)
        asking.phone(.connected(asking.line))
        asking.phone(.received(new, over: asking.line))
        #expect(asking.phoneStage == .ended(.otherVersion, by: .thisDevice))
    }
}
