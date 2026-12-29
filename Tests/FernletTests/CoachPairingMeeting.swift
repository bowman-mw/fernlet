@testable import FernletCoachPairing
import CryptoKit
import Foundation
import Testing

extension ConnectionMark {
    static func random() -> ConnectionMark { ConnectionMark(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })! }
}

extension ShownName {
    static let sam = ShownName("Sam")!, alex = ShownName("Alex")!
}

/// Something else came than the test goes on with.
struct Unexpected: Error {}

/// A coach's device and a phone, both real, and one connection between them. Messages wait until the test delivers them.
final class Meeting {
    let line = ConnectionMark.random()
    let coachKey: Curve25519.Signing.PrivateKey, phoneKey = Curve25519.Signing.PrivateKey()
    private var coachSide: CoachSide, phoneSide: PhoneSide
    var now = ContinuousClock.now
    /// The connection the phone had last.
    private(set) var phoneLine: ConnectionMark?
    var toCoach: [PhoneMessage] = [], toPhone: [CoachMessage] = []
    /// Everything that was ever sent or saved.
    private(set) var phoneSaid: [PhoneMessage] = [], coachSaid: [CoachMessage] = []
    private(set) var savedPhones: [PairedPhone] = [], savedCoaches: [PairedCoach] = []
    private(set) var hungUp: [ConnectionMark] = []
    /// What the two apps answer when they are asked to save. Nil leaves it to the test.
    var coachSaves: Bool? = true, phoneSaves: Bool? = true
    /// Whether messages go as bytes, as they do between two apps.
    var overBytes = false

    /// - Parameter picked: What the phone read in its list, if not what the coach sent out.
    init(coachKey: Curve25519.Signing.PrivateKey = .init(), picked: Invitation? = nil) {
        self.coachKey = coachKey
        coachSide = CoachSide(name: .sam, key: CoachLastingKey(coachKey), listNumber: ListNumber("4821")!)
        phoneSide = PhoneSide(picking: picked ?? Meeting.invitation, name: .alex, key: PhoneLastingKey(phoneKey))
    }

    static let invitation = Invitation(coachName: .sam, listNumber: ListNumber("4821")!, version: 1)

    var coachStage: CoachStage { coachSide.stage }
    var phoneStage: PhoneStage { phoneSide.stage }
    var announcement: Announcement? { coachSide.announcement }
    /// Whether the coach has sent its number, and the phone its own.
    var coachHasSigned: Bool { coachSaid.contains { if case .signs = $0 { true } else { false } } }
    var phoneHasOpened: Bool { phoneSaid.contains { if case .opens = $0 { true } else { false } } }
    var nothingSaved: Bool { savedPhones.isEmpty && savedCoaches.isEmpty }
    var codeText: CodeText { if case .showingCode(let text) = coachStage { text } else { CodeText("") } }
    var callerID: CallerID? { if case .someoneAsks(_, let id) = coachStage { id } else { nil } }
    var otherVersionCalled: Bool { coachSide.otherVersionCalled }
    var phoneSaysNotKept: Bool { coachSide.phoneSaysNotKept }
    var coachSafetyCode: SafetyCode? { if case .comparing(let code, _) = coachStage { code } else { nil } }
    var phoneSafetyCode: SafetyCode? { if case .comparing(let code, _) = phoneStage { code } else { nil } }
    func phoneMayComeBack() -> Bool { announcement.map { phoneSide.mayComeBack(to: $0) } ?? false }
    func phoneMayComeBack(to announcement: Announcement) -> Bool { phoneSide.mayComeBack(to: announcement) }

    @discardableResult func coach(_ event: CoachEvent) -> [CoachAction] {
        let actions = coachSide.handle(event, at: now)
        for action in actions {
            switch action {
            case .send(let message, _): toPhone.append(message); coachSaid.append(message)
            case .hangUp(let connection): hungUp.append(connection)
            case .save(let phone):
                if coachSaves == true { savedPhones.append(phone) }
                if let coachSaves { coach(coachSaves ? .saved(wasNew: true) : .couldNotSave) }
            case .takeBack(let phone): savedPhones.removeAll { $0 == phone }
            }
        }
        return actions
    }

    @discardableResult func phone(_ event: PhoneEvent) -> [PhoneAction] {
        let actions = phoneSide.handle(event, at: now)
        if case .connected(let line) = event { phoneLine = line }
        for action in actions {
            switch action {
            case .send(let message, _): toCoach.append(message); phoneSaid.append(message)
            case .hangUp(let connection): hungUp.append(connection)
            case .save(let coach):
                if phoneSaves == true { savedCoaches.append(coach) }
                if let phoneSaves { phone(phoneSaves ? .saved : .couldNotSave) }
            }
        }
        return actions
    }

    /// "They match", for the digits on that screen now, or last.
    @discardableResult func coachSaysSame() -> [CoachAction] { coach(.theyMatch(coachSafetyCode ?? SafetyCode(from: Data(count: 8)))) }
    @discardableResult func phoneSaysSame() -> [PhoneAction] { phone(.theyMatch(phoneSafetyCode ?? SafetyCode(from: Data(count: 8)))) }

    /// Yes to whoever asks now.
    func accept() { if let callerID { coach(.accept(callerID)) } }

    /// Delivers what waits, and the answers to it.
    func deliver(over other: ConnectionMark? = nil) {
        let line = other ?? self.line
        while !toCoach.isEmpty || !toPhone.isEmpty {
            if !toCoach.isEmpty {
                let message = toCoach.removeFirst()
                coach(overBytes ? .received(message.bytes, over: line) : .heard(message, over: line))
            }
            if !toPhone.isEmpty {
                let message = toPhone.removeFirst()
                phone(overBytes ? .received(message.bytes, over: line) : .heard(message, over: line))
            }
        }
    }

    /// Both ends notice that the connection went, and what was under way is lost.
    func drop() {
        (toCoach, toPhone) = ([], [])
        coach(.dropped(line))
        phone(.dropped(line))
    }

    /// How far the two have come.
    enum Step: Int, CaseIterable, Comparable {
        case asked, showing, comparing, coachSame, phoneSame
        static func < (one: Step, other: Step) -> Bool { one.rawValue < other.rawValue }
    }

    /// Goes as far as `step`, everything delivered. `phoneSame` is the last: both are paired.
    func go(to step: Step, over other: ConnectionMark? = nil) {
        let line = other ?? self.line
        coach(.called(line))
        phone(.connected(line))
        deliver(over: line)
        if step >= .showing { accept(); deliver(over: line) }
        if step >= .comparing { phone(.scanned(codeText)); deliver(over: line) }
        if step >= .coachSame { coachSaysSame(); deliver(over: line) }
        if step >= .phoneSame { phoneSaysSame(); deliver(over: line) }
    }
}

/// A phone that does as the test likes, with real keys of its own.
struct HandPhone {
    let throwaway = OwnKey(), lasting = OwnKey()

    func opening(_ line: ConnectionMark) -> Opening {
        Opening(connection: line, coachName: .sam, listNumber: Meeting.invitation.listNumber, phoneName: .alex, phoneThrowaway: throwaway.publicHalf)
    }

    func asks(_ line: ConnectionMark, version: Int = 1) throws -> PhoneMessage {
        .asks(version: version, name: "Alex", throwaway: throwaway.publicHalf.bytes, signature: try throwaway.sign(opening(line).text(.phoneAsks)))
    }

    /// Calls the coach of `meeting`, is let in, and reads the code. The facts and the secret, as an honest phone would know them.
    func reachShowing(_ meeting: Meeting) throws -> (facts: PairingFacts, secret: SymmetricKey) {
        meeting.coach(.called(meeting.line))
        meeting.coach(.heard(try asks(meeting.line), over: meeting.line))
        meeting.accept()
        guard case .accepts(_, let coach, _) = meeting.coachSaid.last else { throw PairingEnding.outOfTurn }
        let code = try PairingCode(scanned: meeting.codeText)
        return (PairingFacts(opening: opening(meeting.line), coachThrowaway: try #require(PublicHalf(coach)), fingerprint: code.fingerprint), code.secret)
    }

    /// Goes on until the coach has signed and waits for the number.
    func reachSigned(_ meeting: Meeting, number: OneTimeNumber) throws -> (offer: Offer, coachNumber: OneTimeNumber, secret: SymmetricKey) {
        let (facts, secret) = try reachShowing(meeting), offer = facts.offer(number, by: secret)
        meeting.coach(.heard(.proof(offer.proof, commitment: offer.commitment), over: meeting.line))
        guard case .signs(_, let coachNumber, _) = meeting.coachSaid.last else { throw PairingEnding.outOfTurn }
        return (offer, coachNumber, secret)
    }

    /// Goes on until the safety codes are compared.
    func reachComparing(_ meeting: Meeting) throws -> Proven {
        let number = OneTimeNumber(), (offer, coachNumber, secret) = try reachSigned(meeting, number: number)
        meeting.coach(.heard(.opens(number), over: meeting.line))
        let proven = try #require(offer.opened(coachNumber: coachNumber, phoneNumber: number, secret: secret))
        #expect(meeting.coachSafetyCode == proven.safetyCode)
        return proven
    }

    func same(_ proven: Proven) throws -> PhoneMessage { .same(signature: try throwaway.sign(proven.text(.phoneSaysSame))) }

    func lastingKey(_ proven: Proven) throws -> PhoneMessage {
        let key = lasting.publicHalf
        return .lastingKey(key.bytes, byThrowaway: try throwaway.sign(proven.text(.phoneKeyFromThrowaway, phoneKey: key)),
                           byItself: try lasting.sign(proven.text(.phoneKeyFromItself, phoneKey: key)))
    }
}

/// A coach's device that does as the test likes, with real keys of its own.
struct HandCoach {
    let throwaway = OwnKey(), lasting = OwnKey()
    let code: PairingCode

    init() { code = PairingCode(for: lasting.publicHalf) }

    func opening(_ meeting: Meeting) throws -> Opening {
        guard case .asks(_, _, let phone, _) = meeting.phoneSaid.first else { throw PairingEnding.outOfTurn }
        return Opening(connection: meeting.line, coachName: .sam, listNumber: Meeting.invitation.listNumber, phoneName: .alex, phoneThrowaway: try #require(PublicHalf(phone)))
    }

    func accepts(_ meeting: Meeting) throws -> CoachMessage {
        .accepts(version: 1, throwaway: throwaway.publicHalf.bytes, signature: try throwaway.sign(try opening(meeting).accepted(throwaway.publicHalf)))
    }

    /// Lets the phone of `meeting` in. The facts, if it then reads a code with that fingerprint.
    func reachScanning(_ meeting: Meeting, fingerprint: Data? = nil) throws -> PairingFacts {
        meeting.phone(.connected(meeting.line))
        meeting.phone(.heard(try accepts(meeting), over: meeting.line))
        return PairingFacts(opening: try opening(meeting), coachThrowaway: throwaway.publicHalf, fingerprint: fingerprint ?? code.fingerprint)
    }

    /// And has it read this coach's code, or another. What it offered comes back.
    func reachChecking(_ meeting: Meeting, code other: CodeText? = nil) throws -> Offer {
        let text = other ?? code.text, facts = try reachScanning(meeting, fingerprint: try PairingCode(scanned: text).fingerprint)
        meeting.phone(.scanned(text))
        return try offered(meeting, facts)
    }

    func offered(_ meeting: Meeting, _ facts: PairingFacts) throws -> Offer {
        guard case .proof(let proof, let commitment) = meeting.phoneSaid.last else { throw PairingEnding.outOfTurn }
        return Offer(facts: facts, commitment: commitment, proof: proof)
    }

    func signs(_ offer: Offer, _ number: OneTimeNumber = OneTimeNumber()) throws -> CoachMessage {
        .signs(lastingKey: lasting.publicHalf.bytes, number: number, signature: try lasting.sign(offer.signed(adding: number)))
    }

    /// Goes on until the phone shows a safety code.
    func reachComparing(_ meeting: Meeting) throws -> Proven {
        let offer = try reachChecking(meeting), number = OneTimeNumber()
        meeting.phone(.heard(try signs(offer, number), over: meeting.line))
        guard case .opens(let theirs) = meeting.phoneSaid.last else { throw PairingEnding.outOfTurn }
        return try #require(offer.opened(coachNumber: number, phoneNumber: theirs, secret: code.secret))
    }
}
