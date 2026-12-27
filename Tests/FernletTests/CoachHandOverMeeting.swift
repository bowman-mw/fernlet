import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing

/// What the hand-over tests hand over.
enum HandOverSamples {
    static func id(_ number: UInt8) -> UUID { UUID(uuid: (number, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number)) }
    static func device(_ value: UInt8) throws -> CoachDeviceMark { try #require(CoachDeviceMark(WireSamples.bytes(value))) }

    static func standing(coach: UInt8 = 0xC0, edition: UInt32 = 1, key: UInt8? = nil, removed: [UInt8] = []) throws -> CoachStanding {
        try #require(CoachStanding(coach: id(coach), edition: edition, receivingKey: key.map { WireSamples.bytes($0) }, removedDevices: Set(try removed.map { try device($0) })))
    }

    static func item(_ number: UInt8, _ kind: HandOverItem.Kind = .plan) throws -> HandOverItem {
        try #require(HandOverItem(id: id(number), kind: kind, document: Data("document \(number)".utf8)))
    }
}

/// A coach's device and a trainee's phone that were paired, with one connection between them. Bytes wait until the test delivers them.
final class HandOverMeeting {
    /// The keys and what is saved, which outlive one hand-over.
    struct Keys {
        var coach = Curve25519.Signing.PrivateKey(), phone = Curve25519.Signing.PrivateKey()
        var phoneKey: Data { phone.publicKey.rawRepresentation }
        var coachKey: Data { coach.publicKey.rawRepresentation }
    }

    let line: ConnectionMark, keys: Keys
    private var coachSide: HandOverCoach, phoneSide: HandOverPhone
    var now = ContinuousClock.now
    var toCoach: [Data] = [], toPhone: [Data] = []
    /// Everything that was ever sent.
    private(set) var coachSaid: [Data] = [], phoneSaid: [Data] = []
    private(set) var taken: [HandOverItem] = [], kept: [CoachStanding] = [], known: [CoachStanding] = []
    /// The ids the phone asked the trainee about.
    private(set) var asked: [UUID] = []
    private(set) var answers: [(UUID, HandOverReply)] = []
    private(set) var hungUp: [ConnectionMark] = []
    /// What Fernlet says to every item. Nil leaves it to the test.
    var answer: HandOverReply? = .saved
    /// Nil leaves it to the test.
    var saves: Bool? = true

    init(_ keys: Keys = Keys(), line: ConnectionMark = .random(), standing: CoachStanding, device: CoachDeviceMark, saved: CoachStanding? = nil, phones: Set<Data>? = nil, otherCoaches: Set<UUID> = []) {
        (self.line, self.keys) = (line, keys)
        coachSide = HandOverCoach(key: CoachLastingKey(keys.coach), device: device, standing: standing, phones: phones ?? [keys.phoneKey])
        phoneSide = HandOverPhone(coach: KnownCoach(key: keys.coachKey, standing: saved, otherCoaches: otherCoaches), key: PhoneLastingKey(keys.phone))
    }

    var coachStage: HandOverCoachStage { coachSide.stage }
    var phoneStage: HandOverPhoneStage { phoneSide.stage }
    var replies: [UUID: HandOverReply] { coachSide.replies }
    var unanswered: [HandOverItem] { coachSide.unanswered }
    var lastSentAway: HandOverEnding? { coachSide.lastSentAway }

    @discardableResult func coach(_ event: HandOverCoachEvent) -> [HandOverCoachAction] {
        let actions = coachSide.handle(event, at: now)
        for action in actions {
            switch action {
            case .send(let bytes, _): toPhone.append(bytes); coachSaid.append(bytes)
            case .hangUp(let connection): hungUp.append(connection)
            case .phoneKnows(let standing): known.append(standing)
            case .answered(let id, let reply): answers.append((id, reply))
            }
        }
        return actions
    }

    @discardableResult func phone(_ event: HandOverPhoneEvent) -> [HandOverPhoneAction] {
        let actions = phoneSide.handle(event, at: now)
        for action in actions {
            switch action {
            case .send(let bytes, _): toCoach.append(bytes); phoneSaid.append(bytes)
            case .hangUp(let connection): hungUp.append(connection)
            case .keep(let standing):
                if saves == true { kept.append(standing) }
                if let saves { phone(saves ? .kept(standing) : .couldNotKeep(standing)) }
            case .take(let item):
                taken.append(item)
                if let answer { phone(.replies(item.id, answer)) }
            case .ask(let coach): asked.append(coach)
            }
        }
        return actions
    }

    func connect(afterPairing: Bool = false) {
        phone(.connected(line, afterPairing: afterPairing))
        coach(.connected(line))
    }

    /// Both ends notice that the connection went, and what was under way is lost.
    func drop() {
        (toCoach, toPhone) = ([], [])
        coach(.dropped(line))
        phone(.dropped(line))
    }

    /// Delivers what waits and the answers to it, at most `most` messages.
    func deliver(most: Int = 10_000) {
        var left = most
        while left > 0, !toCoach.isEmpty || !toPhone.isEmpty {
            left -= 1
            if !toPhone.isEmpty { phone(.received(toPhone.removeFirst(), over: line)) } else { coach(.received(toCoach.removeFirst(), over: line)) }
        }
    }
}
