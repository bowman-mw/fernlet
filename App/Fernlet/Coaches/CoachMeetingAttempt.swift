import CryptoKit
import FernletCoachPairing
import FernletFoundation
import Foundation
import Observation

/// One dial of one coach's device, from the tap to the end: a pairing and the hand-over that follows it, or a hand-over alone.
///
/// ``PhoneSide`` and ``HandOverPhone`` decide everything. This gives them what happens, does what they say, and shows their stages. What
/// they want of a file is ``CoachMeetingFiles``' to do.
@MainActor
@Observable
final class CoachMeetingAttempt {
    /// What the dial is for.
    enum Goal: Equatable {
        case pair
        /// A hand-over with the coach of this record.
        case meet(UUID)
    }

    /// Something for one of the two sets of rules.
    private enum Step { case pairing(PhoneEvent), handOver(HandOverPhoneEvent) }

    /// More than one event can lead to.
    private static let mostSteps = 16

    /// The row that was picked.
    let picked: CoachMeetingRow
    let goal: Goal
    /// The coach's record: the one that is tried, or the one the pairing made.
    private(set) var recordID: UUID?
    /// "Not allowed to use the camera".
    var isCameraOff = false
    private var pairing: PhoneStage?
    private var handOver: HandOverPhoneStage?
    private var radioEnd: CoachRadioEnd?
    private var hasMet = false
    /// The coach's device said that there is nothing more, and gave nothing since.
    private(set) var isEverythingHere = false
    private var isScanningAgain = false
    private var shownCode: SafetyCode?
    /// What the person was asked about who this is.
    private var question: CoachMeetingQuestion?
    /// They said it is the coach they have, and that is saved.
    private var isSameAgain = false
    /// There is no room for this coach.
    private var isBookFull = false
    /// The coach's own id, once it is saved here.
    private(set) var coachID: UUID?

    @ObservationIgnored private var pairingRules: PhoneSide?
    @ObservationIgnored private var handOverRules: HandOverPhone?
    /// The key made for this coach, until it is saved or the pairing ends.
    @ObservationIgnored private var newKey: Curve25519.Signing.PrivateKey?
    /// The pairing that waits for the answer to ``question``.
    @ObservationIgnored private var held: CoachHeldPairing?
    @ObservationIgnored private var connection: ConnectionMark?
    @ObservationIgnored private let radio: any CoachMeetingRadio
    @ObservationIgnored private let store: FernletStore
    @ObservationIgnored private let arrivals: CoachMeetingArrivals
    @ObservationIgnored private let files: CoachMeetingFiles
    /// Counts the connections. The disk's answer to something that came over an earlier one is no answer to what the rules ask now.
    @ObservationIgnored private var connections = 0
    @ObservationIgnored private let now: () -> ContinuousClock.Instant

    init(_ picked: CoachMeetingRow, goal: Goal, radio: any CoachMeetingRadio, store: FernletStore, arrivals: CoachMeetingArrivals,
         files: CoachMeetingFiles, now: @escaping () -> ContinuousClock.Instant) {
        (self.picked, self.goal, self.radio, self.store, self.arrivals, self.files, self.now) = (picked, goal, radio, store, arrivals, files, now)
    }

    // MARK: What the meeting reads

    /// The page, or nil while the list stays up.
    var page: CoachMeetingPage? {
        CoachMeetingFacts(pairing: pairing, handOver: handOver, radioEnd: radioEnd, hasMet: hasMet, hasItems: !arrivals.items.isEmpty || !files.files.isEmpty,
                          needsUpdate: arrivals.needsUpdate, lacksRoom: files.videos.contains { $0.reply == .noRoom } && !arrivals.isWaiting,
                          isCameraOff: isCameraOff, isScanningAgain: isScanningAgain, shownCode: shownCode,
                          question: question, isSameAgain: isSameAgain, isBookFull: isBookFull).page
    }

    /// A saved coach's device is dialled or proves who it is, which the list shows in its row.
    var isDialling: Bool { page == nil }
    /// The radio is done with this dial.
    var isOver: Bool { radioEnd != nil }
    /// The pairing went all the way, and the coach is saved.
    var hasPaired: Bool { if case .paired = pairing { true } else { false } }
    /// The rules still take a code.
    var canScan: Bool { if case .scanning = pairing, !isOver { true } else { false } }
    /// The connection was lost, and the radio looks for the same device.
    var isLost: Bool { !isOver && (handOver == .lost || handOver == nil && pairing == .lost) }
    /// The device that listed itself under a saved coach's name has another key than that coach.
    var isSomebodyElse: Bool { handOver == .ended(.notGenuine, by: .thisDevice) }

    /// The coach's device is connected, has proved who it is, and nothing is to be asked first.
    var isConnected: Bool { if case .connected = handOver, !isOver { true } else { false } }

    // MARK: What the person does

    /// Dials. What it throws is the radio's, and then nothing is under way.
    ///
    /// - Parameter owner: What this phone calls its owner.
    func start(as owner: ShownName) throws {
        switch goal {
        case .pair:
            let key = Curve25519.Signing.PrivateKey()
            newKey = key
            pairingRules = PhoneSide(picking: picked.invitation, name: owner, key: PhoneLastingKey(key))
        case .meet(let id):
            guard startHandOver(with: id) else {
                (handOver, radioEnd) = (.connecting, .notReached)
                return
            }
        }
        refresh()
        try radio.dial(picked.id, as: owner.text)
    }

    /// Instead of a dial: there is no room for another coach, so the device isn't asked for anything.
    func turnAway() { isBookFull = true }

    /// The dial didn't come about.
    func couldNotDial() {
        radioEnd = .notReached
        forget()
    }

    func scanned(_ text: String) { run(.pairing(.scanned(CodeText(text)))) }
    func scanAgain() { (isScanningAgain, isCameraOff) = (true, false) }
    func theyMatch(_ code: SafetyCode) { run(.pairing(.theyMatch(code))) }
    func theyAreDifferent() { run(.pairing(.theyAreDifferent)) }

    /// The answer to the question on the page. One to another question counts for nothing.
    func answer(_ asked: CoachMeetingQuestion, isSame: Bool) {
        guard asked == question, case .asking(let coach) = handOver else { return }
        run(.handOver(isSame ? .isSameCoach(coach) : .isAnotherCoach(coach)))
    }

    /// The last word on something the person had to decide about.
    func answer(_ reply: HandOverReply, about id: UUID) { run(.handOver(.replies(id, reply))) }

    /// Gives the coach's device a check-in, whose bytes ``CoachMeetingFiles`` holds.
    func give(_ file: HandOverFile) { run(.handOver(.file(.give(file)))) }

    /// Says goodbye and leaves the radio.
    func cancel() {
        files.endAttempt()
        run(handOverRules == nil ? .pairing(.cancel) : .handOver(.cancel))
        radio.leave()
        forget()
    }

    // MARK: What happens

    func hear(_ event: CoachRadioEvent) {
        switch event {
        case .listings: break
        case .connected(let mark):
            connection = mark
            connections += 1
            files.connected()
            run(handOverRules == nil ? .pairing(.connected(mark)) : .handOver(.connected(mark, afterPairing: goal == .pair && !hasMet)))
        case .received(let bytes, let mark):
            // Whatever comes now is news about the code: that another one ran out has to be shown again.
            isScanningAgain = false
            run(handOverRules == nil ? .pairing(.received(bytes, over: mark)) : .handOver(.received(bytes, over: mark)))
        case .dropped(let mark):
            connection = nil
            run(handOverRules == nil ? .pairing(.dropped(mark)) : .handOver(.dropped(mark)))
            // An end over a connection that is gone says nothing about hanging up, and the radio would look for the device again.
            if case .ended = handOver, !isOver { radio.leave() }
        case .ended(let end):
            radioEnd = end
            forget()
        }
    }

    func timePassed() {
        // The coach's device hangs up after its last word. One that doesn't isn't waited for.
        if handOver == .finished, !isOver { return radio.leave() }
        run(handOverRules == nil ? .pairing(.timePassed) : .handOver(.timePassed))
    }

    // MARK: What the rules say to do

    /// Gives the rules one event, and then whatever follows from it on this phone, in order.
    private func run(_ first: Step) {
        var steps = [first]
        for _ in 0..<Self.mostSteps {
            guard !steps.isEmpty else { return }
            steps += perform(steps.removeFirst())
        }
    }

    private func perform(_ step: Step) -> [Step] {
        switch step {
        case .pairing(let event):
            let actions = pairingRules?.handle(event, at: now()) ?? []
            refresh()
            return actions.flatMap { perform($0) }
        case .handOver(let event):
            let actions = handOverRules?.handle(event, at: now()) ?? []
            refresh()
            return actions.flatMap { perform($0) }
        }
    }

    private func perform(_ action: PhoneAction) -> [Step] {
        switch action {
        case .send(let message, _): send(message.bytes)
        case .hangUp(let mark): hangUp(mark)
        case .save(let coach): return save(coach)
        }
        return []
    }

    private func perform(_ action: HandOverPhoneAction) -> [Step] {
        switch action {
        case .send(let bytes, _): send(bytes)
        case .hangUp(let mark): hangUp(mark)
        case .keep(let standing): return [.handOver(keep(standing) ? .kept(standing) : .couldNotKeep(standing))]
        case .ask(let coach): return ask(about: coach)
        case .take(let item): return [.handOver(.replies(item.id, arrivals.take(item, from: giver)))]
        case .keepAddress(let id): return keep(address: id)
        case .file(let action): return perform(action)
        }
        return []
    }

    /// A check-in is read out of memory at once. Everything about a file that comes takes its time.
    private func perform(_ action: HandOverFileAction) -> [Step] {
        switch action {
        case .read(let file, let offset, let count): return [.handOver(.file(files.read(file, from: offset, count: count)))]
        case .answered(let file, let reply): files.answered(file, reply)
        case .look, .write, .check, .take, .discard, .takenBack:
            let connection = connections
            files.perform(action, from: coachID) { [weak self] event in
                guard let self, connection == connections else { return }
                run(.handOver(.file(event)))
            }
        }
        return []
    }

    /// Saves the coach, and has the rules of the hand-over ready before this returns: the coach's device begins at once.
    private func save(_ coach: PairedCoach) -> [Step] {
        guard let key = newKey, let connection else { return [.pairing(.couldNotSave)] }
        newKey = nil
        do {
            let record = try store.coachBook.pair(coach, key: key)
            guard startHandOver(with: record.id) else {
                radio.leave()
                return [.pairing(.saved)]
            }
            return [.pairing(.saved), .handOver(.connected(connection, afterPairing: true))]
        } catch {
            FernletAuditLog.log("coachMeeting.pairing.notSaved")
            // Another coach under the name of a saved one is found out only now.
            if error as? CoachBookProblem == .full { isBookFull = true }
            return [.pairing(.couldNotSave)]
        }
    }

    private func startHandOver(with id: UUID) -> Bool {
        recordID = id
        do {
            let known = try store.coachBook.known(id)
            guard case .found(let key) = store.coachBook.key(for: id) else { return false }
            handOverRules = HandOverPhone(coach: known, key: PhoneLastingKey(key))
            return true
        } catch {
            FernletAuditLog.log("coachMeeting.record.unreadable")
            return false
        }
    }

    /// Takes the new pairing out of the book before the page is up: until the person says yes there is no second coach, whatever happens to the app.
    private func ask(about coach: UUID) -> [Step] {
        do {
            guard let recordID, let saved = try store.coachBook.records().first(where: { $0.coachID == coach }) else { return [.handOver(.isAnotherCoach(coach))] }
            held = try store.coachBook.takeOut(recordID)
            question = CoachMeetingQuestion(coachName: saved.name, pairedAt: saved.pairedAt, deviceName: picked.name)
            return []
        } catch {
            FernletAuditLog.log("coachMeeting.question.notAsked")
            return [.handOver(.isAnotherCoach(coach))]
        }
    }

    private func keep(_ standing: CoachStanding) -> Bool {
        guard let recordID else { return false }
        do {
            if let held {
                try store.coachBook.replace(with: held, standing: standing)
                (self.held, isSameAgain) = (nil, true)
                return true
            }
            try store.coachBook.keep(standing, for: recordID)
            return true
        } catch {
            FernletAuditLog.log("coachMeeting.standing.notSaved")
            return false
        }
    }

    /// If it can't be saved the rules hear nothing, and the coach's device says it again next time.
    private func keep(address: UUID) -> [Step] {
        guard let recordID else { return [] }
        do {
            try store.coachBook.keepAddress(address, for: recordID)
            return [.handOver(.keptAddress(address))]
        } catch {
            FernletAuditLog.log("coachMeeting.address.notSaved")
            return []
        }
    }

    /// The coach under the id and the name that are saved. Nil until an id is.
    private var giver: CoachLinkGiver? {
        do {
            guard let record = try store.coachBook.records().first(where: { $0.id == recordID }), let coachID = record.coachID else { return nil }
            return CoachLinkGiver(id: coachID, name: record.name)
        } catch {
            FernletAuditLog.log("coachMeeting.record.unreadable")
            return nil
        }
    }

    /// The coach's device has proved who it is, on this phone.
    private func noteMeeting() {
        guard let recordID else { return }
        do {
            try store.coachBook.noteMeeting(with: recordID)
        } catch {
            FernletAuditLog.log("coachMeeting.meeting.notNoted")
        }
    }

    /// A message for a connection that has just gone is no ending: the radio says next that it dropped.
    private func send(_ bytes: Data) {
        do {
            try radio.send(bytes)
        } catch {
            FernletAuditLog.log("coachMeeting.send.failed")
        }
    }

    private func hangUp(_ mark: ConnectionMark) {
        if mark == connection { radio.leave() }
    }

    // MARK: What is shown, and what is let go

    /// Copies the rules' stages for the page. Rules that have ended go, and the keys in them.
    private func refresh() {
        if let stage = pairingRules?.stage {
            pairing = stage
            switch stage {
            case .comparing(let code, _): shownCode = code
            case .finishing: break
            case .paired, .ended:
                pairingRules = nil
                (newKey, shownCode) = (nil, nil)
            case .connecting, .waitingForCoach, .scanning, .checking, .lost: shownCode = nil
            }
        }
        guard let stage = handOverRules?.stage else { return }
        handOver = stage
        files.noteSending(handOverRules?.sending)
        if coachID == nil, case .connected = stage { coachID = giver?.id }
        if case .connected(let everythingIsHere) = stage { isEverythingHere = everythingIsHere }
        switch stage {
        case .connected where !hasMet:
            hasMet = true
            noteMeeting()
        case .finished, .ended:
            handOverRules = nil
            held = nil
        case .connecting, .connected, .asking, .lost: break
        }
    }

    private func forget() {
        refresh()
        files.letGoOfCheckIn()
        pairingRules = nil
        handOverRules = nil
        (newKey, held, shownCode, connection) = (nil, nil, nil, nil)
    }
}
