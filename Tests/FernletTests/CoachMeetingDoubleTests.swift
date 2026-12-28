import CryptoKit
@testable import Fernlet
import FernletCoachPairing
import Foundation
import ProximityKit
import Testing

/// The radio in memory, with the real rules on both ends: what tests and test scenes rest on has to behave as the real one does.
@MainActor struct CoachMeetingDoubleTests {
    /// A phone that does what the rules say, with nothing of the app's own.
    @MainActor private final class Phone {
        let radio: CoachMeetingDouble, key = Curve25519.Signing.PrivateKey()
        var events: [CoachRadioEvent] = []
        private(set) var saved: PairedCoach?, taken: [HandOverItem] = [], kept: [CoachStanding] = []
        private(set) var couldNotSend = 0
        /// The clock of the rules on this phone.
        var clock: () -> ContinuousClock.Instant = { .now }
        private var side: PhoneSide?
        private var handOver: HandOverPhone?

        init(_ radio: CoachMeetingDouble) {
            self.radio = radio
            radio.onEvent = { [weak self] in self?.hear($0) }
        }

        var stage: PhoneStage? { side?.stage }
        var handOverStage: HandOverPhoneStage? { handOver?.stage }

        /// Looks, and dials the first row.
        func dial(known: Bool = false) throws {
            try radio.look()
            let row = try #require(radio.listings.first)
            let invitation = Invitation(coachName: try #require(ShownName(row.name)), listNumber: try #require(ListNumber(row.number)), version: PairingVersion.current)
            if known { startHandOver() } else { side = PhoneSide(picking: invitation, name: try #require(ShownName("Alex")), key: PhoneLastingKey(key)) }
            try radio.dial(row.id, as: "Alex")
        }

        func tell(_ event: PhoneEvent) {
            for action in side?.handle(event, at: clock()) ?? [] {
                switch action {
                case .send(let message, _): send(message.bytes)
                case .hangUp: radio.leave()
                case .save(let coach):
                    saved = coach
                    tell(.saved)
                    startHandOver()
                    if let mark = connection { tell(.connected(mark, afterPairing: true)) }
                }
            }
        }

        func tell(_ event: HandOverPhoneEvent) {
            for action in handOver?.handle(event, at: clock()) ?? [] {
                switch action {
                case .send(let bytes, _): send(bytes)
                case .hangUp: radio.leave()
                case .keep(let standing): kept.append(standing); tell(.kept(standing))
                case .ask(let coach): Issue.record("asked about \(coach)")
                case .take(let item): taken.append(item); tell(.replies(item.id, .saved))
                case .keepAddress(let id): tell(.keptAddress(id))
                case .file: break
                }
            }
        }

        /// Goes on until both have said that the codes match.
        func pair() throws {
            try dial()
            radio.deliver()
            radio.coach.accept()
            radio.deliver()
            tell(.scanned(try #require(radio.coach.codeText)))
            radio.deliver()
            guard case .comparing(let code, _) = stage else { throw Unexpected() }
            #expect(radio.coach.safetyCode == code)
            radio.coach.theyMatch()
            tell(.theyMatch(code))
            radio.deliver()
        }

        private var connection: ConnectionMark?

        private func startHandOver() {
            let coach = radio.coach
            handOver = HandOverPhone(coach: KnownCoach(key: coach.key.publicKey.rawRepresentation, standing: nil, otherCoaches: []), key: PhoneLastingKey(key))
        }

        private func send(_ bytes: Data) {
            do { try radio.send(bytes) } catch { couldNotSend += 1 }
        }

        private func hear(_ event: CoachRadioEvent) {
            events.append(event)
            switch event {
            case .connected(let mark):
                connection = mark
                if handOver == nil { tell(.connected(mark)) } else { tell(.connected(mark, afterPairing: false)) }
            case .received(let bytes, let mark):
                if handOver == nil { tell(PhoneEvent.received(bytes, over: mark)) } else { tell(HandOverPhoneEvent.received(bytes, over: mark)) }
            case .dropped(let mark):
                connection = nil
                if handOver == nil { tell(PhoneEvent.dropped(mark)) } else { tell(HandOverPhoneEvent.dropped(mark)) }
            case .listings, .ended: break
            }
        }

        var ends: [CoachRadioEnd] { events.compactMap { if case .ended(let end) = $0 { end } else { nil } } }
    }

    private static func item(_ text: String) throws -> HandOverItem { try #require(HandOverItem(id: UUID(), kind: .plan, document: Data(text.utf8))) }

    private static func meeting(isWilling: Bool = false, pace: CoachMeetingDouble.Pace = .byHand) throws -> (CoachMeetingDouble, Phone) {
        let radio = CoachMeetingDouble(coach: try #require(CoachDeviceDouble(isWilling: isWilling)), pace: pace)
        return (radio, Phone(radio))
    }

    @Test("A pairing, and then what the coach hands over, all on one connection")
    func wholeWay() throws {
        let (radio, phone) = try Self.meeting(), first = try Self.item("one"), second = try Self.item("two")
        radio.coach.give(first)
        radio.coach.waitForNewPhone()
        try phone.pair()
        #expect(phone.saved?.name.text == "Sam")
        #expect(radio.coach.phones == [phone.key.publicKey.rawRepresentation])
        #expect(phone.kept == [radio.coach.standing] && radio.coach.phoneKnows == radio.coach.standing)
        #expect(phone.taken == [first])
        radio.coach.give(second)
        radio.deliver()
        #expect(phone.taken == [first, second])
        #expect(radio.coach.replies == [first.id: .saved, second.id: .saved])
        radio.coach.finish()
        radio.deliver()
        #expect(phone.handOverStage == .finished && radio.coach.handOverStage == .finished)
        #expect(phone.ends == [.coachEnded])
        #expect(phone.events.filter { if case .connected = $0 { true } else { false } }.count == 1)
        #expect(radio.dialledAs == "Alex")
    }

    @Test("A phone the coach knows gets a drop and a return in the middle, seen or not, and nothing twice")
    func dropAndReturn() throws {
        for isSeen in [true, false] {
            let (radio, phone) = try Self.meeting(), first = try Self.item("one"), second = try Self.item("two")
            radio.coach.know(phone.key.publicKey.rawRepresentation)
            radio.coach.give(first)
            radio.coach.waitForKnownPhone()
            try phone.dial(known: true)
            radio.deliver()
            #expect(phone.taken == [first])
            phone.events = []
            if isSeen {
                radio.drop()
                #expect(phone.handOverStage == .lost)
                radio.comeBack()
            } else {
                radio.dropUnseen()
                #expect(phone.events.isEmpty)
                #expect(throws: ProximityHostedError.notConnected) { try radio.send(Data([1])) }
            }
            radio.coach.give(second)
            radio.deliver()
            guard case .dropped(let gone) = phone.events.first, phone.events.count > 1, case .connected(let back) = phone.events[1] else { throw Unexpected() }
            #expect(gone == back)
            #expect(phone.taken == [first, second])
            #expect(phone.handOverStage == .connected(everythingIsHere: true))
        }
    }

    @Test("A pairing starts over after a drop once the coach has said yes, and is lost for good before")
    func dropInPairing() throws {
        let (radio, phone) = try Self.meeting()
        radio.coach.waitForNewPhone()
        try phone.dial()
        radio.deliver()
        #expect(phone.stage == .waitingForCoach)
        radio.coach.accept()
        radio.deliver()
        radio.drop()
        #expect(radio.coach.stage == .waitingForSamePhone && radio.coach.listing == nil)
        radio.comeBack()
        radio.deliver()
        #expect(phone.stage == .waitingForCoach)

        let (other, stranger) = try Self.meeting()
        other.coach.waitForNewPhone()
        try stranger.dial()
        other.deliver()
        other.drop()
        #expect(other.listings.count == 1, "the coach is in the list again")
        other.comeBack()
        #expect(stranger.ends == [.lostForGood])
    }

    @Test("A coach who says no, stops, or lets the code run out")
    func endings() throws {
        let (no, first) = try Self.meeting()
        no.coach.waitForNewPhone()
        try first.dial()
        no.deliver()
        no.coach.decline()
        no.deliver()
        #expect(first.stage == .ended(.declined, by: .theOther) && first.ends.count == 1)
        #expect(no.coach.listing == nil)

        let (stops, second) = try Self.meeting()
        stops.coach.waitForNewPhone()
        try second.dial()
        stops.deliver()
        stops.coach.accept()
        stops.coach.cancel()
        stops.deliver()
        #expect(second.stage == .ended(.cancelled, by: .theOther))

        let (late, third) = try Self.meeting()
        late.coach.waitForNewPhone()
        try third.dial()
        late.deliver()
        late.coach.accept()
        late.deliver()
        late.coach.letTimePass(.seconds(301))
        late.deliver()
        #expect(late.coach.stage == .codeRanOut && third.stage == .scanning(.codeRanOut))
        late.coach.showNewCode()
        #expect(late.coach.codeText != nil)
    }

    @Test("Dials that lead nowhere")
    func dials() throws {
        let (radio, phone) = try Self.meeting()
        radio.coach.waitForNewPhone()
        radio.answer = .refuses
        try phone.dial()
        #expect(throws: ProximityHostedError.busy) { try radio.dial(radio.listings[0].id, as: "Alex") }
        #expect(phone.ends.isEmpty, "it takes a moment")
        radio.deliver()
        radio.neighbours = [CoachListing(id: "x", name: "Kim", number: "1111")]
        #expect(radio.listings.map(\.name) == ["Sam", "Kim"])
        try radio.dial("x", as: "Alex")
        radio.deliver()
        #expect(phone.ends == [.refused, .notReached])
        #expect(throws: ProximityHostedError.listingGone) { try radio.dial("gone", as: "Alex") }
        radio.stopLooking()
        #expect(radio.listings.isEmpty)
    }

    @Test("Messages wait until they are delivered, and a goodbye comes after them")
    func delayed() throws {
        let (radio, phone) = try Self.meeting()
        radio.coach.waitForNewPhone()
        try phone.dial()
        radio.deliver(atMost: 1)
        #expect(phone.stage == .waitingForCoach && radio.coach.stage == .waitingForPhone)
        radio.deliver(atMost: 1)
        guard case .someoneAsks(let name, _) = radio.coach.stage else { throw Unexpected() }
        #expect(name.text == "Alex")
        phone.tell(PhoneEvent.cancel)
        #expect(phone.ends == [.left])
        radio.deliver()
        #expect(radio.coach.stage == .ended(.cancelled, by: .theOther), "what was sent before leaving still arrives")
    }

    @Test("Stale bytes over the next connection don't pass for new ones")
    func staleBytes() throws {
        let (radio, phone) = try Self.meeting()
        radio.coach.know(phone.key.publicKey.rawRepresentation)
        radio.coach.give(try Self.item("one"))
        radio.coach.waitForKnownPhone()
        try phone.dial(known: true)
        radio.deliver()
        let before = radio.saidByCoach
        radio.drop()
        radio.comeBack()
        // The greeting is new. The proof is the one from the connection before.
        radio.deliver(atMost: 1)
        radio.sayAsCoach(before[1])
        for _ in 0..<4 { radio.deliver(atMost: 1) }
        guard case .ended(let ending, by: .thisDevice) = phone.handOverStage else { throw Unexpected() }
        #expect(ending == .notGenuine)
        #expect(phone.taken.count == 1)
    }

    @Test("A coach with another version of the rules is told apart, in a hand-over and in a pairing")
    func otherVersion() throws {
        let (radio, phone) = try Self.meeting()
        radio.coach.know(phone.key.publicKey.rawRepresentation)
        radio.coach.speaksVersion = 9
        radio.coach.waitForKnownPhone()
        try phone.dial(known: true)
        radio.deliver()
        #expect(phone.handOverStage == .ended(.thisIsTooOld, by: .thisDevice))

        let (other, stranger) = try Self.meeting(isWilling: true)
        other.coach.speaksVersion = 9
        other.coach.waitForNewPhone()
        try stranger.dial()
        other.deliver()
        #expect(stranger.stage == .ended(.otherVersion, by: .thisDevice))
    }

    /// The clock of the rules stands still on both ends. A step of a hand-over may take 10 seconds, and on a busy machine the main actor can be
    /// taken for longer than that between two messages: with a real clock the hand-over then ends, as it should, and never gets there.
    @Test("By itself, with a willing coach, as a test scene uses it")
    func byItself() async throws {
        let (radio, phone) = try Self.meeting(isWilling: true, pace: .byItself(after: .milliseconds(1)))
        let start = ContinuousClock.now
        (radio.coach.clock, phone.clock) = ({ start }, { start })
        radio.coach.waitForNewPhone()
        try phone.dial()
        try await Self.wait { phone.stage == .scanning(nil) }
        phone.tell(.scanned(try #require(radio.coach.codeText)))
        try await Self.wait { if case .comparing = phone.stage { true } else { false } }
        guard case .comparing(let code, _) = phone.stage else { throw Unexpected() }
        phone.tell(.theyMatch(code))
        try await Self.wait { phone.handOverStage == .connected(everythingIsHere: true) }
        #expect(phone.saved != nil)
    }

    /// Turns, not seconds: a busy machine may take long over each. The clock of the rules has to stand still meanwhile.
    private static func wait(for isThere: () -> Bool) async throws {
        for _ in 0..<5_000 where !isThere() { try await Task.sleep(for: .milliseconds(2)) }
        #expect(isThere())
    }
}
