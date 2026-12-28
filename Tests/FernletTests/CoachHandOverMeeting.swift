import CryptoKit
@testable import FernletCoachPairing
import Foundation
import Testing

/// What the hand-over tests hand over.
enum HandOverSamples {
    static func id(_ number: UInt8) -> UUID { UUID(uuid: (number, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number)) }
    static func device(_ value: UInt8) throws -> CoachDeviceMark { try #require(CoachDeviceMark(WireSamples.bytes(value))) }

    static func standing(coach: UInt8 = 0xC0, edition: UInt32 = 1, key: UInt8? = nil, removed: [UInt8] = []) throws -> CoachStanding {
        try #require(CoachStanding(coach: id(coach), edition: edition, receivingKey: key.map { WireSamples.bytes($0, ReceivingKey.length) }, removedDevices: Set(try removed.map { try device($0) })))
    }

    static func file(_ number: UInt8, _ kind: HandOverFile.Kind, _ content: Data) throws -> HandOverFile {
        try #require(HandOverFile(id: id(number), kind: kind, bytes: content.count, hash: Data(SHA256.hash(data: content))))
    }

    /// So many bytes that no two pieces are the same.
    static func content(_ count: Int, seed: UInt8 = 1) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8 &+ $0 >> 16 &+ Int(seed)) }) }

    static func item(_ number: UInt8, _ kind: HandOverItem.Kind = .plan) throws -> HandOverItem {
        try #require(HandOverItem(id: id(number), kind: kind, document: Data("document \(number)".utf8)))
    }
}

/// What an app does with files, on a disk that outlives a connection.
final class HandOverFileApp {
    /// The files it can send, and what came of others: the hash is in the name, as the rules want it.
    var sources: [UUID: Data] = [:], parts: [HandOverFile: Data] = [:]
    private(set) var taken: [UUID: Data] = [:], replies: [(HandOverFile, HandOverFileReply)] = [], asked: [HandOverFileAction] = []
    private(set) var takenBack: [HandOverFile] = [], discarded: [HandOverFile] = []
    /// What it says when it is asked about a file, if not how much of it is there.
    var refusal: HandOverFileReply?
    /// What it says once a file is whole.
    var answer = HandOverFileReply.saved
    /// Without it the test answers.
    var answersByItself = true

    /// The file with this content, which this app can send from now on.
    func file(_ number: UInt8, _ kind: HandOverFile.Kind, _ content: Data) throws -> HandOverFile {
        sources[HandOverSamples.id(number)] = content
        return try HandOverSamples.file(number, kind, content)
    }

    func answers(to action: HandOverFileAction) -> [HandOverFileEvent] {
        asked.append(action)
        return answersByItself ? answer(to: action) : []
    }

    func answer(to action: HandOverFileAction) -> [HandOverFileEvent] {
        switch action {
        case .read(let file, let start, let count): return [sources[file.id].map { .read(Data($0.dropFirst(start).prefix(count)), of: file.id, from: start) } ?? .takeBack(file.id)]
        case .answered(let file, let reply): replies.append((file, reply))
        case .look(let file):
            if let refusal { return [.replies(file.id, refusal)] }
            return [taken[file.id] == nil ? .has(file.id, bytes: parts[file]?.count ?? 0) : .replies(file.id, .alreadyHad)]
        case .write(let bytes, let file, let start):
            parts[file] = Data((parts[file] ?? Data()).prefix(start)) + bytes
            return [.wrote(file.id, upTo: start + bytes.count)]
        case .check(let file):
            var hash = HandOverFileHash()
            hash.add(parts[file] ?? Data())
            return [.hashed(file.id, hash.value)]
        case .take(let file):
            if answer == .saved { taken[file.id] = parts.removeValue(forKey: file) }
            return [.replies(file.id, answer)]
        case .discard(let file): discarded.append(file); parts[file] = nil
        case .takenBack(let file): takenBack.append(file); parts[file] = nil
        }
        return []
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
    /// The ids the phone was asked to save as its own, and those the coach heard are saved.
    private(set) var addresses: [UUID] = [], knownAddresses: [UUID] = []
    /// The files of the two apps.
    let coachFiles = HandOverFileApp(), phoneFiles = HandOverFileApp()
    private(set) var hungUp: [ConnectionMark] = []
    /// What Fernlet says to every item. Nil leaves it to the test.
    var answer: HandOverReply? = .saved
    /// Nil leaves it to the test.
    var saves: Bool? = true

    /// What the coach calls the trainee.
    static let address = HandOverSamples.id(0xA1)

    init(_ keys: Keys = Keys(), line: ConnectionMark = .random(), standing: CoachStanding, device: CoachDeviceMark, saved: CoachStanding? = nil, phones: Set<Data>? = nil, otherCoaches: Set<UUID> = [], address: UUID? = nil) {
        (self.line, self.keys) = (line, keys)
        coachSide = HandOverCoach(key: CoachLastingKey(keys.coach), device: device, standing: standing, phones: Dictionary(uniqueKeysWithValues: (phones ?? [keys.phoneKey]).map { ($0, Self.address) }))
        phoneSide = HandOverPhone(coach: KnownCoach(key: keys.coachKey, standing: saved, otherCoaches: otherCoaches, address: address), key: PhoneLastingKey(keys.phone))
    }

    var coachStage: HandOverCoachStage { coachSide.stage }
    var phoneStage: HandOverPhoneStage { phoneSide.stage }
    var replies: [UUID: HandOverReply] { coachSide.replies }
    var unanswered: [HandOverItem] { coachSide.unanswered }
    var lastSentAway: HandOverEnding? { coachSide.lastSentAway }
    var fileReplies: [UUID: HandOverFileReply] { coachSide.fileReplies }
    var coachUnansweredFiles: [HandOverFile] { coachSide.unansweredFiles }
    var phoneUnansweredFiles: [HandOverFile] { phoneSide.unansweredFiles }
    var coachSending: HandOverFileProgress? { coachSide.sending }
    var phoneReceiving: HandOverFileProgress? { phoneSide.receiving }

    @discardableResult func coach(_ event: HandOverCoachEvent) -> [HandOverCoachAction] {
        let actions = coachSide.handle(event, at: now)
        for action in actions {
            switch action {
            case .send(let bytes, _): toPhone.append(bytes); coachSaid.append(bytes)
            case .hangUp(let connection): hungUp.append(connection)
            case .phoneKnows(let standing): known.append(standing)
            case .answered(let id, let reply): answers.append((id, reply))
            case .phoneHasAddress(let id): knownAddresses.append(id)
            case .file(let action): for event in coachFiles.answers(to: action) { coach(.file(event)) }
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
            case .keepAddress(let id):
                addresses.append(id)
                if saves == true { phone(.keptAddress(id)) }
            case .file(let action): for event in phoneFiles.answers(to: action) { phone(.file(event)) }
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
