#if DEBUG
import FernletCoachPairing
import Foundation
import ProximityKit

/// DEBUG-only: a radio in memory with a real coach's side on the other end (``CoachDeviceDouble``), for tests and test scenes.
///
/// It uses the same ``CoachRadioTrail`` as the real radio, so the events come in the same order and with the same gaps. Everything that takes
/// time on the air (a dial, a message, a goodbye) waits on the line, in order, until it is delivered: by hand with ``deliver(atMost:)``, or by
/// itself after a pause.
///
///     let radio = CoachMeetingDouble(coach: coach)          // a CoachDeviceDouble
///     radio.coach.waitForNewPhone()
///     try radio.look()                                      // .listings
///     try radio.dial(radio.listings[0].id, as: "Alex")
///     radio.deliver()                                       // .connected, and whatever the two sides say
///     radio.coach.accept(); radio.deliver()                 // the phone now reads `radio.coach.codeText`
@MainActor final class CoachMeetingDouble: CoachMeetingRadio {
    /// What becomes of a dial.
    enum Answer { case joins, refuses, isNotThere }
    /// When what is on the line arrives.
    enum Pace { case byHand, byItself(after: Duration) }

    /// What is on its way, with the number of the connection it belongs to.
    private enum Parcel {
        case dial
        case toPhone(Data, Int), toCoach(Data, Int)
        case coachHangsUp(Int), phoneLeaves(Int)
    }

    private static let mostOnTheLine = 1_024

    /// The coach's device on the other end.
    let coach: CoachDeviceDouble
    let pace: Pace
    /// For the next dial.
    var answer = Answer.joins
    /// What ``look()`` throws, if anything.
    var lookFailure: (any Error)?
    /// Other rows of the list. Nobody is there when one of them is dialled.
    var neighbours: [CoachListing] = [] { didSet { changed() } }

    private(set) var isLooking = false
    /// Whether there is a connection or a dial, or the radio still waits for a lost one to come back.
    var isHeld: Bool { trail.isUnderWay }
    /// What this phone called its owner in the last dial.
    private(set) var dialledAs: String?
    private(set) var timesBecameActive = 0
    /// Nothing is on its way.
    var isQuiet: Bool { waiting.isEmpty }
    /// Everything either side sent, in order, whether it arrived or not.
    private(set) var saidByCoach: [Data] = [], saidByPhone: [Data] = []

    /// What the phone's end of the radio shows, in place of a guest session.
    private var link: CoachRadioLook.Link?
    private var end: CoachRadioEnd?
    /// The number of the connection each end has. The two ends learn of a goodbye one after the other.
    private var phoneLine: Int?, coachLine: Int?
    private var lines = 0
    /// The pair's mark, from the dial to the end, over every return.
    private var mark: ConnectionMark?
    private var isReturning = false
    private var waiting: [Parcel] = []
    private var isDelivering = false
    private var pump: Task<Void, Never>?
    private lazy var trail = CoachRadioTrail { [weak self] in self?.now ?? CoachRadioLook() }

    init(coach: CoachDeviceDouble, pace: Pace = .byHand) {
        (self.coach, self.pace) = (coach, pace)
        coach.onSend = { [weak self] in self?.coachSends($0) }
        coach.onHangUp = { [weak self] in self?.coachHangsUp() }
        coach.onListing = { [weak self] in self?.changed() }
    }

    isolated deinit { pump?.cancel() }

    // MARK: What Fernlet calls

    var listings: [CoachListing] { trail.listings }

    var onEvent: ((CoachRadioEvent) -> Void)? {
        get { trail.onEvent }
        set { trail.onEvent = newValue }
    }

    func look() throws {
        if let lookFailure { throw lookFailure }
        isLooking = true
        changed()
    }

    func stopLooking() {
        isLooking = false
        changed()
    }

    func dial(_ id: String, as name: String) throws {
        changed()
        guard !trail.isUnderWay else { throw ProximityHostedError.busy }
        guard let row = now.listings.first(where: { $0.id == id }) else { throw ProximityHostedError.listingGone }
        if row != coach.listing { answer = .isNotThere }
        (dialledAs, end) = (name, nil)
        trail.dialled()
        put(.dial)
    }

    func send(_ message: Data) throws {
        guard trail.isUpToDate, let phoneLine else { throw ProximityHostedError.notConnected }
        guard (1...HandOverWire.longestMessage).contains(message.count) else { throw ProximityHostedError.messageSize }
        saidByPhone.append(message)
        put(.toCoach(message, phoneLine))
    }

    func leave() {
        guard trail.isUnderWay else { return }
        waiting.removeAll { if case .dial = $0 { true } else { false } }
        if let phoneLine { put(.phoneLeaves(phoneLine)) }
        finish(.left)
    }

    func appBecameActive() { timesBecameActive += 1 }

    // MARK: What happens on the air

    /// Delivers what is on the line and the answers to it, or only the first few.
    func deliver(atMost most: Int = 4_096) {
        guard !isDelivering else { return }
        isDelivering = true
        defer { isDelivering = false }
        for _ in 0..<most {
            guard !waiting.isEmpty else { return }
            arrive(waiting.removeFirst())
        }
    }

    /// The connection is lost, with everything on its way. Both sides notice.
    func drop() {
        guard phoneLine != nil else { return }
        loseConnection()
        isReturning = true
        changed()
        coachIsAlone()
    }

    /// The two find each other again after ``drop()``. A coach who hadn't said yes yet kept no place for this phone, so then it is lost for good.
    func comeBack() {
        guard isReturning else { return }
        guard coach.keepsThePlace else { return neverComesBack() }
        connect(isReturn: true)
        changed()
    }

    /// The time to come back is over.
    func neverComesBack() {
        guard isReturning else { return }
        finish(.lostForGood)
    }

    /// The connection goes and is back before anyone has looked: the radio tells of it only with the next message, or with ``lookNow()``.
    func dropUnseen() {
        guard phoneLine != nil, coach.keepsThePlace else { return }
        loseConnection()
        coachIsAlone()
        connect(isReturn: true)
    }

    /// Somebody looks at the radio, as watching it does sooner or later.
    func lookNow() { changed() }

    /// A hostile end: any bytes over the connection there is now. ``saidByCoach`` has what was sent before, for sending something stale again.
    func sayAsCoach(_ bytes: Data) { coachSends(bytes) }

    // MARK: Inside

    private var now: CoachRadioLook {
        let rows = isLooking ? [coach.listing].compactMap(\.self) + neighbours : []
        return CoachRadioLook(listings: rows, link: link, end: end)
    }

    private func changed() { trail.catchUp() }

    private func arrive(_ parcel: Parcel) {
        switch parcel {
        case .dial: join()
        case .toPhone(let bytes, let line): if line == phoneLine { trail.received(bytes) }
        case .toCoach(let bytes, let line): if line == coachLine, let mark { coach.heard(bytes, over: mark) }
        case .coachHangsUp(let line): if line == phoneLine { finish(.coachEnded) }
        case .phoneLeaves(let line): if line == coachLine { coachIsAlone() }
        }
    }

    private func join() {
        switch answer {
        case .joins where coach.listing != nil:
            mark = ConnectionMark(CoachDeviceDouble.randomBytes())
            connect(isReturn: false)
            changed()
        case .joins, .isNotThere: finish(.notReached)
        case .refuses: finish(.refused)
        }
        answer = .joins
    }

    private func connect(isReturn: Bool) {
        guard let mark else { return }
        lines += 1
        (phoneLine, coachLine, isReturning) = (lines, lines, false)
        link = CoachRadioLook.Link(mark: mark, interfaces: ["memory"], secondsToJoin: Double(lines), isReturn: isReturn)
        coach.called(over: mark)
    }

    private func loseConnection() {
        waiting = []
        (link, phoneLine) = (nil, nil)
    }

    /// The coach's end is without a phone from now on.
    private func coachIsAlone() {
        guard coachLine != nil, let mark else { return }
        coachLine = nil
        coach.lost(mark)
    }

    private func finish(_ how: CoachRadioEnd) {
        (link, phoneLine, isReturning, end) = (nil, nil, false, how)
        changed()
    }

    private func coachSends(_ bytes: Data) {
        guard let coachLine else { return }
        saidByCoach.append(bytes)
        put(.toPhone(bytes, coachLine))
    }

    private func coachHangsUp() {
        guard let line = coachLine else { return }
        coachLine = nil
        put(.coachHangsUp(line))
    }

    private func put(_ parcel: Parcel) {
        guard waiting.count < Self.mostOnTheLine else { return }
        waiting.append(parcel)
        guard case .byItself(let pause) = pace, pump == nil else { return }
        pump = Task { [weak self] in await Self.deliver(for: { self }, every: pause) }
    }

    /// One parcel after each pause, until the line is empty.
    private static func deliver(for radio: () -> CoachMeetingDouble?, every pause: Duration) async {
        for _ in 0..<mostOnTheLine {
            do { try await Task.sleep(for: pause) } catch { return }
            guard let radio = radio() else { return }
            radio.deliver(atMost: 1)
            guard !radio.waiting.isEmpty else { break }
        }
        radio()?.pump = nil
    }
}
#endif
