import CryptoKit
import Foundation

/// The lengths that have only one right value.
enum WireLength {
    static let key = 32, signature = 64, hash = 32, id = 16
}

/// What stands for each pairing message. The phone's are below 0x80 and the coach's above, so a message sent back to its sender is no message.
/// **A number here is never changed or used again.**
private enum PairingKind {
    static let asks: UInt8 = 0x01, proof: UInt8 = 0x02, opens: UInt8 = 0x03, phoneSame: UInt8 = 0x04, lastingKey: UInt8 = 0x05, phoneStops: UInt8 = 0x0F
    static let accepts: UInt8 = 0x81, codeRanOut: UInt8 = 0x82, signs: UInt8 = 0x83, coachSame: UInt8 = 0x84, hasKey: UInt8 = 0x85, coachStops: UInt8 = 0x8F
}

/// A pairing message is short. This is looked at before anything is read.
private enum PairingWire {
    static let most = 1_024

    static func frame(_ bytes: Data) throws(WireFailure) -> WireFrame {
        try WireFrame(bytes, of: .pairing, version: PairingVersion.current, most: most)
    }

    static func bytes(_ kind: UInt8, version: Int = PairingVersion.current, _ rest: Data...) -> Data {
        WireFrame.bytes(.pairing, version: version, kind: kind, rest.reduce(Data(), +))
    }
}

extension PhoneMessage {
    /// As it is sent.
    public var bytes: Data {
        switch self {
        case .asks(let version, let name, let throwaway, let signature):
            let name = Data(name.utf8)
            return PairingWire.bytes(PairingKind.asks, version: version, WireBytes.number(name.count, in: 2), name, throwaway, signature)
        case .proof(let proof, let commitment): return PairingWire.bytes(PairingKind.proof, proof, commitment)
        case .opens(let number): return PairingWire.bytes(PairingKind.opens, number.bytes)
        case .same(let signature): return PairingWire.bytes(PairingKind.phoneSame, signature)
        case .lastingKey(let key, let byThrowaway, let byItself): return PairingWire.bytes(PairingKind.lastingKey, key, byThrowaway, byItself)
        case .stops(let ending): return PairingWire.bytes(PairingKind.phoneStops, ending.wireByte)
        }
    }

    /// The message in `bytes`. That they can be read says nothing about who sent them.
    public init(bytes: Data) throws(WireFailure) {
        var frame = try PairingWire.frame(bytes)
        switch frame.kind {
        case PairingKind.asks:
            let length = try frame.rest.number(in: 2)
            guard (1...ShownName.longest).contains(length), let name = String(validating: try frame.rest.take(length), as: UTF8.self) else { throw .malformed }
            self = .asks(version: PairingVersion.current, name: name, throwaway: try frame.rest.take(WireLength.key), signature: try frame.rest.take(WireLength.signature))
        case PairingKind.proof: self = .proof(try frame.rest.take(WireLength.hash), commitment: try frame.rest.take(WireLength.hash))
        case PairingKind.opens: self = .opens(try frame.rest.oneTimeNumber())
        case PairingKind.phoneSame: self = .same(signature: try frame.rest.take(WireLength.signature))
        case PairingKind.lastingKey:
            self = .lastingKey(try frame.rest.take(WireLength.key), byThrowaway: try frame.rest.take(WireLength.signature), byItself: try frame.rest.take(WireLength.signature))
        case PairingKind.phoneStops: self = .stops(try frame.rest.ending())
        default: throw .unknownKind
        }
        try frame.rest.end()
    }

    /// For ``CoachSide``, which knows another version by the number a phone asks with. Of such a message nothing else is read, so nothing else is
    /// in it. Nil when it is no message.
    init?(received bytes: Data) {
        do throws(WireFailure) { try self.init(bytes: bytes) } catch {
            guard case .otherVersion(let version) = error else { return nil }
            self = .asks(version: version, name: "", throwaway: Data(), signature: Data())
        }
    }
}

extension CoachMessage {
    /// As it is sent.
    public var bytes: Data {
        switch self {
        case .accepts(let version, let throwaway, let signature): return PairingWire.bytes(PairingKind.accepts, version: version, throwaway, signature)
        case .codeRanOut: return PairingWire.bytes(PairingKind.codeRanOut)
        case .signs(let lastingKey, let number, let signature): return PairingWire.bytes(PairingKind.signs, lastingKey, number.bytes, signature)
        case .same(let signature): return PairingWire.bytes(PairingKind.coachSame, signature)
        case .hasKey(let signature): return PairingWire.bytes(PairingKind.hasKey, signature)
        case .stops(let ending): return PairingWire.bytes(PairingKind.coachStops, ending.wireByte)
        }
    }

    /// The message in `bytes`. That they can be read says nothing about who sent them.
    public init(bytes: Data) throws(WireFailure) {
        var frame = try PairingWire.frame(bytes)
        switch frame.kind {
        case PairingKind.accepts:
            self = .accepts(version: PairingVersion.current, throwaway: try frame.rest.take(WireLength.key), signature: try frame.rest.take(WireLength.signature))
        case PairingKind.codeRanOut: self = .codeRanOut
        case PairingKind.signs:
            self = .signs(lastingKey: try frame.rest.take(WireLength.key), number: try frame.rest.oneTimeNumber(), signature: try frame.rest.take(WireLength.signature))
        case PairingKind.coachSame: self = .same(signature: try frame.rest.take(WireLength.signature))
        case PairingKind.hasKey: self = .hasKey(signature: try frame.rest.take(WireLength.signature))
        case PairingKind.coachStops: self = .stops(try frame.rest.ending())
        default: throw .unknownKind
        }
        try frame.rest.end()
    }

    /// For ``PhoneSide``, which knows another version by the number a coach's device accepts with. Of such a message nothing else is read, so
    /// nothing else is in it. Nil when it is no message.
    init?(received bytes: Data) {
        do throws(WireFailure) { try self.init(bytes: bytes) } catch {
            guard case .otherVersion(let version) = error else { return nil }
            self = .accepts(version: version, throwaway: Data(), signature: Data())
        }
    }
}

extension WireReader {
    mutating func oneTimeNumber() throws(WireFailure) -> OneTimeNumber {
        guard let number = OneTimeNumber(try take(OneTimeNumber.length)) else { throw .malformed }
        return number
    }

    fileprivate mutating func ending() throws(WireFailure) -> PairingEnding {
        let byte = try number(in: 1)
        guard let ending = PairingEnding.allCases.first(where: { Int($0.wireNumber) == byte }) else { throw .malformed }
        return ending
    }
}

extension PairingEnding {
    /// **Never changed or used again.**
    fileprivate var wireNumber: UInt8 {
        switch self {
        case .declined: 1
        case .cancelled: 2
        case .saidDifferent: 3
        case .codeExpired: 4
        case .wrongProof: 5
        case .notGenuine: 6
        case .outOfTurn: 7
        case .otherVersion: 8
        case .tooManyTries: 9
        case .noAnswer: 10
        case .couldNotSign: 11
        case .couldNotSave: 12
        }
    }

    fileprivate var wireByte: Data { Data([wireNumber]) }
}
