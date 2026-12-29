import FernletCoachPairing
import FernletFoundation
import Foundation
import Observation
import ProximityKit
import UIKit

/// Meeting a coach near by: the one object behind the pages, from the list to what arrived.
///
/// It holds the radio and one ``CoachMeetingAttempt``. ``page`` is worked out from what the rules and the radio say; the pages show it and call
/// the verbs below. Nothing here is kept: the coach goes to ``CoachBook``, and what came to the person's own plans and recipes, to
/// ``CoachLinkInbox`` or to ``CoachFiles``.
///
/// There is none while ``CoachMeetingFeature`` is off, in a decoy or during a wipe, and ``stop()`` ends one for good.
@MainActor
@Observable
final class CoachMeeting {
    /// The most rows of the list.
    nonisolated static let mostRows = 40
    /// Seconds a hand-over may take, all in all.
    nonisolated private static let mostTicks = 4 * 60 * 60

    /// Whether ``stop()`` was called, by the page or by a decoy or a wipe. The pages close then.
    private(set) var isStopped = false
    /// The devices listed now, as rows.
    private var nearby: [CoachMeetingRow] = []
    private var attempt: CoachMeetingAttempt?
    /// What came, and the files both ways.
    private let arrivals: CoachMeetingArrivals
    @ObservationIgnored let files: CoachMeetingFiles

    /// Records whose key a device with their name didn't have. The next try is for another of that name.
    @ObservationIgnored private var refused: Set<UUID> = []
    /// "Pair again": a device with this name is paired with, whoever is saved.
    @ObservationIgnored private var pairsAnew: ShownName?
    @ObservationIgnored private let store: FernletStore
    @ObservationIgnored private let radio: any CoachMeetingRadio
    @ObservationIgnored private let now: () -> ContinuousClock.Instant
    @ObservationIgnored private let tickEvery: Duration?
    @ObservationIgnored private let background: any SealedBackupBackgroundTaskAsserting
    /// The time iOS gives after Fernlet left the front, while it runs.
    @ObservationIgnored private var grace: Int?
    @ObservationIgnored private var ticker: Task<Void, Never>?

    /// A meeting that looks for coaches already, or nil where there must be none: while the feature is off, in a decoy, during a wipe, and for
    /// somebody the other radios are off for because of their age.
    ///
    /// - Parameters:
    ///   - radio: Makes the radio, once it is clear that there may be one.
    ///   - now: The clock of the rules.
    ///   - tickEvery: How often the rules hear that time passes; nil leaves it to a test (``tick()``).
    static func make(store: FernletStore, radio: @MainActor () -> any CoachMeetingRadio = { ProximityCoachRadio() },
                     now: @escaping () -> ContinuousClock.Instant = { .now }, tickEvery: Duration? = .seconds(1),
                     background: (any SealedBackupBackgroundTaskAsserting)? = nil) -> CoachMeeting? {
        guard isAllowed(store) else { return nil }
        store.coachMeeting?.stop()
        let meeting = CoachMeeting(store: store, radio: radio(), now: now, tickEvery: tickEvery, background: background ?? SealedBackupUIKitBackgroundTasks())
        store.coachMeeting = meeting
        store.coachBook.refresh()
        meeting.files.begin()
        meeting.look()
        return meeting
    }

    private init(store: FernletStore, radio: any CoachMeetingRadio, now: @escaping () -> ContinuousClock.Instant, tickEvery: Duration?,
                 background: any SealedBackupBackgroundTaskAsserting) {
        (self.store, self.radio, self.now, self.tickEvery, self.background) = (store, radio, now, tickEvery, background)
        arrivals = CoachMeetingArrivals(store: store)
        files = CoachMeetingFiles(store: store, arrivals: arrivals)
        radio.onEvent = { [weak self] in self?.hear($0) }
    }

    isolated deinit { ticker?.cancel() }

    /// Whether a coach may be met now.
    static func isAllowed(_ store: FernletStore) -> Bool {
        CoachMeetingFeature.isOn && !store.duressSessionActive && !store.deleteAllInProgress
            && !ProximityRunPolicy.belowMinimumAge(store.ageAssurance.record)
    }

    // MARK: What the pages show

    var page: CoachMeetingPage {
        if let page = attempt?.page { return page }
        let rows = rows
        return rows.isEmpty ? .nobody : .list(knowsSomeone: rows.contains(where: \.isSaved))
    }

    /// The list. The row that is dialled stays in it, also once its device takes itself off.
    var rows: [CoachMeetingRow] {
        guard let attempt, attempt.isDialling else { return nearby }
        var dialled = attempt.picked, rows = nearby
        dialled.isDialling = true
        if let place = rows.firstIndex(where: { $0.id == dialled.id || $0.invitation == dialled.invitation }) {
            rows[place] = dialled
        } else {
            rows.insert(dialled, at: 0)
        }
        return rows
    }

    /// Who the page is about, as the device listed itself. Nil on the list.
    var coachName: String? { attempt?.picked.name }
    var coachNumber: String? { attempt?.picked.number }

    /// Whether the coach's device has given all it had. It may finish before that.
    var isEverythingHere: Bool { attempt?.isEverythingHere ?? false }

    /// What came, in the order it came.
    var items: [CoachMeetingItem] { arrivals.items }

    /// The same with the files, for the pages.
    var things: CoachMeetThings {
        var clips = Set(files.files.filter { !$0.isVideo && $0.isSaved }.map(\.id))
        if let coachID, items.contains(where: { $0.copy != nil }) { clips.formUnion(store.coachFiles.copies(from: coachID).flatMap(\.clips.keys)) }
        return CoachMeetThings(items: items, files: files.files, clipsHere: clips)
    }

    /// The own id of the coach the page is about, once it is saved here.
    var coachID: UUID? { attempt?.coachID }

    // MARK: Giving the coach a check-in

    /// The own id of the coach whose device is connected now and has proved to be theirs.
    var connectedCoachID: UUID? { attempt?.isConnected == true ? coachID : nil }

    /// Whether ``giveCheckIn(_:id:)`` would take one: a coach is connected, and no other check-in is on its way.
    var isGivingPossible: Bool { !isStopped && connectedCoachID != nil && files.isFreeForCheckIn }

    /// The check-in that goes, or went last, with the coach's answer. Nil again when the meeting ended before there was one.
    var checkIn: CoachMeetingCheckIn? { files.checkIn }

    /// Gives the connected coach a check-in: a whole `CheckInFile`, already locked for them. ``checkIn`` tells how it goes. A connection that is
    /// lost and comes back goes on by itself.
    ///
    /// - Returns: False when nothing was done: ``isGivingPossible`` is false, it is empty or too large, or its id has had an answer in this
    ///   meeting that isn't one of those after which it `canBeTriedAgain`.
    @discardableResult func giveCheckIn(_ bytes: Data, id: UUID) -> Bool {
        guard mayGoOn(), isGivingPossible, let file = files.hold(bytes, id: id) else { return false }
        attempt?.give(file)
        return true
    }

    // MARK: What the person does

    /// Taps a row of the list: connects to a saved coach, pairs with anybody else. Another tap on the row that is dialled does nothing.
    func choose(_ id: CoachMeetingRow.ID) {
        guard mayGoOn(), attempt?.isDialling ?? true, let row = nearby.first(where: { $0.id == id }) else { return }
        if let attempt, attempt.picked.id == id { return }
        endAttempt()
        forgetThings()
        begin(row)
    }

    /// The camera read a code. It counts only while the camera's page is up, and is kept nowhere.
    func scanned(_ text: String) {
        guard mayGoOn(), page == .scan(isChecking: false) else { return }
        attempt?.scanned(text)
    }

    /// iOS doesn't let Fernlet use the camera.
    func cameraRefused() {
        guard mayGoOn(), let attempt, attempt.canScan else { return }
        attempt.isCameraOff = true
    }

    /// "Scan again", after a code ran out or once the camera is allowed. Back to the list if the pairing is over.
    func scanAgain() {
        guard mayGoOn(), let attempt else { return }
        if attempt.canScan { attempt.scanAgain() } else { backToList() }
    }

    /// "They match". `code` is the one the page showed: a tap for another counts for nothing.
    func theyMatch(_ code: SafetyCode) {
        guard mayGoOn() else { return }
        attempt?.theyMatch(code)
    }

    /// "They're different".
    func theyAreDifferent() {
        guard mayGoOn() else { return }
        attempt?.theyAreDifferent()
    }

    /// "Try again" and "Connect again": the same device, if it is listed as before, else the list. While the radio still looks for a device
    /// it lost, it goes on looking. From the list it looks afresh.
    func tryAgain() {
        guard mayGoOn() else { return }
        guard let attempt else { return lookAfresh() }
        let isGone = !nearby.contains { $0.invitation.coachName == attempt.picked.invitation.coachName }
        if attempt.isLost, isGone { return radio.appBecameActive() }
        goBackTo(attempt.picked, preferring: attempt.isSomebodyElse ? nil : attempt.recordID)
    }

    /// "Pair again": pairs with the device even though its name is a saved coach's. If it isn't listed now, the list, where the next tap on
    /// that name pairs.
    func pairAgain() {
        guard mayGoOn(), let attempt else { return }
        pairsAnew = attempt.picked.invitation.coachName
        goBackTo(attempt.picked, preferring: nil)
    }

    /// "Cancel", "Stop" and "Look again": ends what is going on, says so to the coach's device, and shows the list.
    func backToList() {
        guard mayGoOn() else { return }
        endAttempt()
        forgetThings()
        look()
    }

    /// "Yes, it’s Sam" and "No, it isn’t". `question` is the one the page showed.
    func answer(_ question: CoachMeetingQuestion, isSame: Bool) {
        guard mayGoOn() else { return }
        attempt?.answer(question, isSame: isSame)
    }

    /// The person decided about the thing `id` in its questions' sheet. A sheet that was only closed is no decision, so this isn't called then.
    func decisionMade(on id: CoachMeetingItem.ID) {
        guard mayGoOn(), let reply = arrivals.decided(id) else { return }
        attempt?.answer(reply, about: id)
    }

    /// "Close" and "Done", and what a decoy or a wipe calls: ends everything, now and for good. No event, tick or tap after it does
    /// anything.
    func stop() {
        guard !isStopped else { return }
        isStopped = true
        radio.onEvent = nil
        endAttempt()
        radio.leave()
        radio.stopLooking()
        (nearby, refused, pairsAnew) = ([], [], nil)
        arrivals.forget()
        files.stop()
        endGrace()
        if store.coachMeeting === self { store.coachMeeting = nil }
    }

    // MARK: Leaving Fernlet and coming back

    /// Fernlet isn't in front any more. The meeting goes on for the time iOS gives, and ``stop()`` ends it then.
    func appWentToBackground() {
        guard !isStopped, grace == nil else { return }
        let given = background.begin("coachMeeting") { [weak self] in self?.stop() }
        guard given != UIBackgroundTaskIdentifier.invalid.rawValue else { return stop() }
        if isStopped { background.end(given) } else { grace = given }
    }

    /// Fernlet is in front again.
    func appBecameActive() {
        endGrace()
        guard mayGoOn() else { return }
        radio.appBecameActive()
    }

    private func endGrace() {
        guard let given = grace else { return }
        grace = nil
        background.end(given)
    }

    // MARK: Time and the radio

    /// A second or so has passed.
    func tick() {
        guard mayGoOn() else { return }
        attempt?.timePassed()
    }

    /// Looks each time whether there may still be a meeting, so that nothing is taken in a moment between a decoy's start and its ``stop()``.
    private func mayGoOn() -> Bool {
        guard !isStopped else { return false }
        guard Self.isAllowed(store) else {
            stop()
            return false
        }
        return true
    }

    private func hear(_ event: CoachRadioEvent) {
        guard mayGoOn() else { return }
        if event == .listings { refreshList() } else { attempt?.hear(event) }
    }

    private func startTicking() {
        guard let tickEvery else { return }
        ticker?.cancel()
        ticker = Task { [weak self] in
            for _ in 0..<Self.mostTicks {
                do { try await Task.sleep(for: tickEvery) } catch { return }
                guard let self, attempt?.isOver == false else { return }
                tick()
            }
            self?.stop()
        }
    }

    private func look() {
        do {
            try radio.look()
        } catch {
            FernletAuditLog.log("coachMeeting.look.failed")
        }
        refreshList()
    }

    private func lookAfresh() {
        radio.stopLooking()
        look()
    }

    // MARK: One device

    private func goBackTo(_ picked: CoachMeetingRow, preferring record: UUID?) {
        guard let row = nearby.first(where: { $0.invitation == picked.invitation }) else { return backToList() }
        endAttempt()
        begin(row, preferring: record)
    }

    /// - Parameter record: The coach who was met or paired just now, before others of the same name.
    private func begin(_ row: CoachMeetingRow, preferring record: UUID? = nil) {
        guard let owner = ShownName(store.resolvedProximityDisplayName) ?? ShownName(UIDevice.current.model) else { return }
        let goal = goal(for: row.invitation.coachName, preferring: record)
        if record == nil || goal != record.map({ .meet($0) }) { forgetThings() }
        let next = CoachMeetingAttempt(row, goal: goal, radio: radio, store: store, arrivals: arrivals, files: files, now: now)
        attempt = next
        if goal == .pair, hasNoRoom(for: row.invitation.coachName) { return next.turnAway() }
        do {
            try next.start(as: owner)
        } catch ProximityHostedError.listingGone {
            endAttempt()
        } catch ProximityHostedError.tooManyUnfinishedJoins {
            endAttempt()
            lookAfresh()
        } catch {
            FernletAuditLog.log("coachMeeting.dial.failed")
            next.couldNotDial()
        }
        if attempt != nil { startTicking() }
    }

    /// The listed name only says which saved key to try, one at a time. The device's signature decides.
    private func goal(for name: ShownName, preferring record: UUID?) -> CoachMeetingAttempt.Goal {
        let saved = savedCoaches().filter { ShownName($0.name) == name }.map(\.id)
        guard pairsAnew != name, let first = saved.first else { return .pair }
        if let record, saved.contains(record) { return .meet(record) }
        if let next = saved.first(where: { !refused.contains($0) }) { return .meet(next) }
        refused.subtract(saved)
        return .meet(first)
    }

    /// Whether this phone has as many coaches as it keeps, and none of that name. One of that name may be the coach who is paired with again,
    /// and takes no room; the book decides about that once the device's key is known.
    private func hasNoRoom(for name: ShownName) -> Bool {
        let kept = store.coachBook.coaches
        return kept.count >= CoachBook.maxCoaches && !kept.contains { ShownName($0.name) == name }
    }

    private func forgetThings() {
        arrivals.forget()
        files.forget()
    }

    private func endAttempt() {
        ticker?.cancel()
        ticker = nil
        guard let ended = attempt else { return }
        ended.cancel()
        attempt = nil
        if ended.isSomebodyElse, let record = ended.recordID { refused.insert(record) }
        if ended.hasPaired { (refused, pairsAnew) = ([], nil) }
        if !isStopped { refreshList() }
    }

    private func refreshList() {
        let names = Set(savedCoaches().compactMap { ShownName($0.name) }.filter { $0 != pairsAnew })
        let rows = radio.listings.lazy.compactMap { CoachMeetingRow($0, savedNames: names) }.prefix(Self.mostRows)
        nearby = Array(rows)
    }

    /// The coaches this phone has a key for. One whose key didn't come along to a new phone is paired with again. In a decoy the book isn't
    /// asked: everything that comes here has passed ``mayGoOn()`` or ``isAllowed(_:)``.
    private func savedCoaches() -> [CoachRecord] {
        store.coachBook.coaches.filter { if case .absent = store.coachBook.key(for: $0.id) { false } else { true } }
    }
}

extension CoachMeeting: CoachUnprinted {}
extension CoachMeetingAttempt: CoachUnprinted {}
extension CoachMeetingArrivals: CoachUnprinted {}
