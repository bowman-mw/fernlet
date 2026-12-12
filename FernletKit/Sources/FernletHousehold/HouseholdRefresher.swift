// HouseholdRefresher.swift
// FernletHousehold
//
// Decides WHEN one device's household refreshes and sends (plan section 2, "Live updates"; section 14,
// "The driver"). The session knows how to read, merge and write; nothing in it runs by itself. This
// does, and only while Fernlet is in front:
//
//   - A push, coming to the front, a household screen, the network coming back and pulling down all
//     lead to one refresh. One refresh runs at a time, what arrives during it is answered by exactly
//     one more, and pushes closer than 5 seconds share one. There is no polling timer: every wait here
//     is for something that has already happened.
//   - The person's own edits go up 3 seconds after the last one, or 15 seconds after the first of a
//     steady run, or at once when the screen closes or Fernlet leaves the front. Never before a
//     refresh has finished since Fernlet came to the front: the roster is read first.
//   - What this device writes in answer to what it read (echoes) waits as the replica says, and one
//     task wakes a refresh when the next of them is due. The waits live in the replica, so nothing is
//     remembered here.
//   - What is done once for the whole account follows the person, never one device (section 18).
//
// WHAT STOPS IT. A decoy session, an age pause, another Apple Account and a wipe close the gate first
// and cancel every task second. Leaving the front sends the edits it may and then cancels everything.
// In the background, and while locked, nothing runs and nothing is remembered.

import FernletDomainModel
import FernletFoundation
import Foundation

/// Why a household was stopped.
public nonisolated enum HouseholdStopReason: Equatable, Sendable {
    /// A decoy session is on.
    case decoy
    /// An age ruling or a guardian's limit pauses the household. Nothing is deleted.
    case agePause
    /// Another Apple Account is signed in.
    case anotherAccount
    /// Everything was deleted, or the silent wipe ran. Final: this refresher never runs again.
    case wipe
}

/// The refresher's waits and bounds.
nonisolated enum HouseholdRefreshTiming {
    /// Pushes closer than this share one refresh.
    static let pushSpacing: TimeInterval = 5
    /// Edits go up this long after the last one.
    static let editQuiet: TimeInterval = 3
    /// Edits go up this long after the first of a steady run.
    static let editSteady: TimeInterval = 15
    /// Refreshes for echoes are at least this far apart, so that many echoes with their own waits
    /// are a few saves.
    static let echoSpacing: TimeInterval = 5
    /// An echo's refresh runs this long after it is due, so that a wait that ends a hair early does
    /// not find it not due yet.
    static let echoSlack: TimeInterval = 0.25
    /// How many refreshes in a row may follow because more echoes were due than one refresh writes.
    static let maxEchoRounds = 8
    /// How many refreshes in a row may follow because a shelf had more to come.
    static let maxMoreComing = 40
    /// How many refreshes in a row may follow because the person's edits were not all sent (a
    /// conflict that was merged, more rows than one refresh writes).
    static let maxEditRounds = 4
    /// The shortest pause a carrier's request makes: a carrier that asks for none and goes on
    /// refusing must not be asked without end.
    static let minPause: TimeInterval = 5
    /// The longest.
    static let maxPause: TimeInterval = 24 * 60 * 60
    /// The pause where the carrier's figure is no figure.
    static let unreadablePause: TimeInterval = 60
    /// How long leaving the front waits for a cancelled refresh to be over before it gives up sending.
    static let leaveGrace: TimeInterval = 2
    /// How many callers may wait for a refresh at once.
    static let maxWaiters = 16
    /// How many calls one run of the account's task makes.
    static let maxAccountCalls = 8
}

/// Drives one device's ``HouseholdSession``: see the file's head for the rules.
///
/// The owner makes one a launch, calls ``resume()`` once nothing stops the household, and reports what
/// happens. Until then, and after ``stop(_:)``, every trigger does nothing; only what is written down
/// for the account is tried again at each opening.
@MainActor
public final class HouseholdRefresher {
    /// What one refresh or save left behind.
    private struct Outcome {
        let report: HouseholdRefreshReport
        let replica: HouseholdReplica
        let at: Date
    }

    /// A pause a carrier asked for.
    private struct Pause {
        let until: Date
        let length: TimeInterval
    }

    /// Called after every finished refresh, for screens.
    public var onRefreshed: (@MainActor (HouseholdRefreshReport) -> Void)?

    private let session: HouseholdSession?
    private let gate: HouseholdRunGate
    private let account: (any HouseholdAccountKeeping)?
    private let now: @MainActor () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    /// Closed by a wipe: what was being saved for the account then finds that nobody is in.
    private let householdIsHere = HouseholdRunGate()

    // Where Fernlet stands.
    private var isInFront = false
    /// Moves at every coming to and leaving the front, so that a leaving that had to wait notices.
    private var opening: UInt64 = 0
    private var stopReason: HouseholdStopReason?
    /// Whether a refresh has finished since Fernlet came to the front: until then nothing is sent
    /// without reading first.
    private var hasRefreshed = false
    private var lastStatus: HouseholdStatus?

    // The four tasks of the plan, and the waits for a push, a pause, a leaving and the account.
    private var refreshTask: Task<Void, Never>?
    private var batchTask: Task<Void, Never>?
    private var trailingTask: Task<Void, Never>?
    private var echoTask: Task<Void, Never>?
    private var pushTask: Task<Void, Never>?
    private var pauseTask: Task<Void, Never>?
    private var graceTask: Task<Void, Never>?
    private var accountTask: Task<Void, Never>?

    // What is wanted next.
    private var wantsRefresh = false
    private var wantsBatch = false
    private var pushIsWaiting = false
    private var lastPushRefresh: Date?
    private var lastEchoRefresh: Date?
    private var moreComingInARow = 0
    private var editRoundsInARow = 0
    private var echoRoundsInARow = 0
    private var pause: Pause?
    private var waiters: [CheckedContinuation<Void, Never>] = []

    // The person's edits.
    /// Whether the person edited something that is not known to be on their shelf.
    private var editsAreWaiting = false
    /// The first and last edit since the last refresh or save began.
    private var firstEdit: Date?
    private var lastEdit: Date?

    // The account.
    private var wantsToFinish = false
    private var wantedListening: HouseholdListening?
    private var wantedGoing: HouseholdGoing?
    /// What the account was last asked to hear of in this launch.
    private var listeningFor: HouseholdListening?
    /// Whether the account has been told, in this opening, that the person is out.
    private var hasToldOfGoing = false
    /// Whether what is pending for the account is to be tried once this opening's first reading is in.
    private var finishesAfterReading = false

    /// Makes a refresher. `session` is `nil` on a device with no household, where only what is still
    /// written down for the account is tried again.
    public init(session: HouseholdSession?, gate: HouseholdRunGate, account: (any HouseholdAccountKeeping)? = nil,
                now: @escaping @MainActor () -> Date = { Date() },
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.session = session
        self.gate = gate
        self.account = account
        self.now = now
        self.sleep = sleep
        householdIsHere.open()
    }

    isolated deinit {
        refreshTask?.cancel()
        batchTask?.cancel()
        trailingTask?.cancel()
        echoTask?.cancel()
        pushTask?.cancel()
        pauseTask?.cancel()
        graceTask?.cancel()
        accountTask?.cancel()
    }

    /// Whether anything may be started: in front, and nothing stops the household.
    private var isRunning: Bool { isInFront && gate.isOpen }

    /// Whether a refresh or a save is under way. Never two at once.
    private var isBusy: Bool { refreshTask != nil || batchTask != nil }

    /// Whether nothing is under way, the account's calls included. For tests.
    var isIdle: Bool { !isBusy && accountTask == nil }

    /// How many waits are running. For tests.
    var waitCount: Int {
        [trailingTask, echoTask, pushTask, pauseTask, graceTask].reduce(0) { $0 + ($1 == nil ? 0 : 1) }
    }

    // MARK: - Triggers

    /// A push said that something changed. While Fernlet is not in front, while something stops the
    /// household, and on a device that is out, it does nothing at all and remembers nothing.
    public func pushArrived() {
        guard isRunning, !isOut else { return }
        pushIsWaiting = true
        if !isBusy { schedulePush() }
    }

    /// Fernlet came to the front.
    public func cameToFront() {
        guard !isInFront else { return }
        isInFront = true
        opening &+= 1
        begin()
    }

    /// A household screen opened.
    public func screenOpened() {
        request()
    }

    /// A household screen closed: waiting edits go up at once.
    public func screenClosed() {
        guard isRunning, editsAreWaiting else { return }
        wantsBatch = true
        next()
    }

    /// The person changed something on this device, and it is written down.
    public func didEdit() {
        guard isRunning else { return }
        let at = now()
        editsAreWaiting = true
        firstEdit = min(firstEdit ?? at, at)
        lastEdit = at
        if hasRefreshed { scheduleTrailing() }
    }

    /// The network came back.
    public func networkCameBack() {
        request()
    }

    /// The person pulled down on a household screen. Returns when the refresh that answers it is over,
    /// or at once where none may run now.
    public func pulledDown() async {
        guard isRunning else { return }
        request()
        await waitUntilIdle()
    }

    /// Fernlet left the front. Returns when the edits that may still go have gone; cancelling the
    /// caller ends the wait and the sending. A refresh under way is cancelled first: what it was going
    /// to carry is sent by itself, if an earlier one has finished since Fernlet came to the front.
    public func leftFront() async {
        guard isInFront else { return }
        isInFront = false
        opening &+= 1
        let leaving = opening
        let maySend = gate.isOpen && hasRefreshed && pause == nil
        cancelWaits()
        forgetWishes()
        refreshTask?.cancel()
        accountTask?.cancel()
        if maySend { await sendBeforeLeaving(leaving) }
        guard opening == leaving else { return }
        cancelEverything()
    }

    /// Stops the household: the gate is closed first, then everything is cancelled. Nothing is sent.
    public func stop(_ reason: HouseholdStopReason) {
        // The gate keeps the reason too: the session asks it whether the person may still leave.
        gate.close(because: reason)
        if stopReason != .wipe { stopReason = reason }
        if stopReason == .wipe { householdIsHere.close() }
        cancelEverything()
    }

    /// Nothing stops the household any more: opens the gate, and refreshes if Fernlet is in front. A
    /// wipe is final.
    public func resume() {
        guard stopReason != .wipe, !gate.isOpen else { return }
        stopReason = nil
        gate.open()
        if isInFront { begin() }
    }

    /// The person leaves (``HouseholdSession/leave(now:carrierSaysAnotherAccount:)``). While the household
    /// runs, the leaving goes up at once. While it is stopped for an age pause, or another Apple Account is
    /// signed in and no other device of the person is in, it is signed and written down on this device and
    /// goes up at the first refresh after ``resume()``. In a decoy and after a wipe it is refused, and
    /// nothing is signed.
    ///
    /// `carrierSaysAnotherAccount` is whether the carrier's health is waiting for another account now (the
    /// app: `health.waiting == .anotherAccount`, asked just before). The gate does not know of accounts,
    /// so with it this refuses, as ``HouseholdEditError/notAllowed``, a leaving under another account
    /// while another device of the person is in, which would take that device out too.
    public func leave(carrierSaysAnotherAccount: Bool) async throws {
        guard let session else { throw HouseholdEditError.notIn }
        try await session.leave(now: now(), carrierSaysAnotherAccount: carrierSaysAnotherAccount)
        request()
    }

    // MARK: - One thing at a time

    /// The start of an opening, or of what follows a stop.
    private func begin() {
        hasRefreshed = false
        hasToldOfGoing = false
        // With a household that may run, what is pending waits for the first reading of this opening: a
        // person who is back must be listened for, which ends an old going, before that going is tried
        // again. Otherwise (no household here, or a decoy) it is tried at once, Delete Everything's above all.
        wantsToFinish = account != nil && (session == nil || !gate.isOpen)
        finishesAfterReading = account != nil && !wantsToFinish
        tendAccount()
        if let pause, pause.until <= now() { self.pause = nil }
        schedulePause()
        request()
    }

    /// Asks for one refresh. One that has not begun to read yet answers it (`refreshBegins`); one that
    /// is reading is followed by exactly one more.
    private func request() {
        guard isRunning else { return }
        wantsRefresh = true
        next()
    }

    /// Starts whatever is wanted next, if anything may be started.
    private func next() {
        guard !isBusy else { return }
        if isRunning, session != nil, pause == nil {
            if wantsRefresh {
                startRefresh()
                return
            }
            if wantsBatch, hasRefreshed {
                wantsBatch = false
                if editsAreWaiting {
                    startBatch()
                    return
                }
            }
        }
        releaseWaiters()
    }

    private func startRefresh() {
        guard let session, !isBusy else { return }
        refreshTask = Task { [weak self] in
            guard !Task.isCancelled, let at = self?.refreshBegins() else {
                self?.refreshEnded(nil, wasCancelled: true)
                return
            }
            let report = await session.refresh(now: at, sending: .dueEchoes)
            let outcome = Outcome(report: report, replica: await session.replica, at: at)
            self?.refreshEnded(outcome, wasCancelled: Task.isCancelled)
        }
    }

    /// What a refresh answers is settled the moment it begins to read. Returns the time it reads at.
    private func refreshBegins() -> Date {
        let at = now()
        wantsRefresh = false
        wantsBatch = false
        if pushIsWaiting { lastPushRefresh = at }
        pushIsWaiting = false
        pushTask?.cancel()
        pushTask = nil
        echoTask?.cancel()
        echoTask = nil
        takeEditsInHand()
        return at
    }

    private func refreshEnded(_ outcome: Outcome?, wasCancelled: Bool) {
        refreshTask = nil
        if let outcome, !wasCancelled, isRunning, outcome.report.ran {
            let previous = lastStatus
            lastStatus = outcome.report.status
            notePause(after: outcome.report.saveFailure)
            noteMoreComing(outcome.report)
            noteEdits(outcome)
            noteEchoes(outcome)
            noteAccount(outcome, previous: previous)
            schedulePush()
            onRefreshed?(outcome.report)
        }
        next()
    }

    private func startBatch() {
        guard let session, !isBusy else { return }
        let at = now()
        takeEditsInHand()
        batchTask = Task { [weak self] in
            guard !Task.isCancelled else {
                self?.batchEnded(nil, wasCancelled: true)
                return
            }
            let report = await session.send(now: at, sending: .editsOnly)
            let outcome = Outcome(report: report, replica: await session.replica, at: at)
            self?.batchEnded(outcome, wasCancelled: Task.isCancelled)
        }
    }

    private func batchEnded(_ outcome: Outcome?, wasCancelled: Bool) {
        batchTask = nil
        if let outcome, !wasCancelled, outcome.report.ran {
            let previous = lastStatus
            lastStatus = outcome.report.status
            notePause(after: outcome.report.saveFailure)
            noteEdits(outcome)
            if isRunning {
                noteAccount(outcome, previous: previous)
                schedulePush()
            }
        }
        next()
    }

    // MARK: - After a refresh

    /// A shelf that has more to come is read on at once, a bounded number of times in a row. While it
    /// goes on no reading has ended, so nothing is sent without reading.
    private func noteMoreComing(_ report: HouseholdRefreshReport) {
        guard report.moreComing, moreComingInARow < HouseholdRefreshTiming.maxMoreComing else {
            if report.moreComing { FernletAuditLog.log("household.refresher.moreComingBound") }
            moreComingInARow = 0
            hasRefreshed = true
            return
        }
        moreComingInARow += 1
        wantsRefresh = true
    }

    /// What became of the person's edits. Those a failure kept back wait for the next refresh; those
    /// made meanwhile have their own wait; those that are left with no failure (a conflict that was
    /// merged, or more than one refresh writes) are read and sent again, a bounded number of times.
    private func noteEdits(_ outcome: Outcome) {
        guard outcome.report.saveFailure == nil, !wantsRefresh else { return }
        guard firstEdit == nil else {
            if isRunning, hasRefreshed { scheduleTrailing() }
            return
        }
        guard editsAreWaiting || outcome.report.recordsSaved >= HouseholdReplica.outboxBatch else { return }
        var copy = outcome.replica
        guard !copy.outbox(now: outcome.at, sending: .editsOnly).isEmpty else {
            editsAreWaiting = false
            editRoundsInARow = 0
            return
        }
        guard editRoundsInARow < HouseholdRefreshTiming.maxEditRounds else {
            editRoundsInARow = 0
            return
        }
        editRoundsInARow += 1
        wantsRefresh = true
    }

    /// One task wakes a refresh when the next echo is due. One that is still overdue could not go (no
    /// network, no key, a photo not held) and is not looked at again before something else happens,
    /// unless it is one of more than a refresh writes.
    private func noteEchoes(_ outcome: Outcome) {
        echoTask?.cancel()
        echoTask = nil
        let isOverdue = outcome.report.nextEchoDue.map { $0 <= outcome.at } ?? false
        let wroteAll = outcome.report.saveFailure != nil || outcome.report.recordsSaved < HouseholdReplica.outboxBatch
        if isOverdue, !wroteAll, echoRoundsInARow < HouseholdRefreshTiming.maxEchoRounds {
            echoRoundsInARow += 1
            wantsRefresh = true
            return
        }
        echoRoundsInARow = 0
        guard let due = outcome.replica.nextEchoDue(after: outcome.at), pause == nil else { return }
        let at = now()
        // No echo waits longer than the longest wait, whatever the clock did meanwhile.
        var wait = min(max(0, due.timeIntervalSince(at)), HouseholdReplica.rowEchoWait.upperBound)
        if let lastEchoRefresh {
            let spacing = HouseholdRefreshTiming.echoSpacing
            wait = max(wait, min(spacing, spacing - at.timeIntervalSince(lastEchoRefresh)))
        }
        echoTask = timer(wait + HouseholdRefreshTiming.echoSlack) { $0.echoIsDue() }
    }

    private func echoIsDue() {
        echoTask = nil
        lastEchoRefresh = now()
        request()
    }

    // MARK: - Edits

    /// A refresh or a save begins: it carries every edit made so far.
    private func takeEditsInHand() {
        firstEdit = nil
        lastEdit = nil
        trailingTask?.cancel()
        trailingTask = nil
    }

    private func scheduleTrailing() {
        guard let firstEdit, let lastEdit else { return }
        let quiet = lastEdit.addingTimeInterval(HouseholdRefreshTiming.editQuiet)
        let steady = firstEdit.addingTimeInterval(HouseholdRefreshTiming.editSteady)
        let wait = min(quiet, steady).timeIntervalSince(now())
        trailingTask?.cancel()
        trailingTask = timer(min(wait, HouseholdRefreshTiming.editQuiet)) { $0.trailingIsOver() }
    }

    private func trailingIsOver() {
        trailingTask = nil
        wantsBatch = true
        next()
    }

    /// The last thing before everything is cancelled: the edits that may go, go. Only after a refresh
    /// that was under way is over (it was cancelled, and a step of it may still be ending), for at most
    /// a moment, and only while Fernlet has not come back meanwhile.
    private func sendBeforeLeaving(_ leaving: UInt64) async {
        if refreshTask != nil {
            graceTask = timer(HouseholdRefreshTiming.leaveGrace) { $0.graceIsOver() }
            await waitUntilIdle()
            guard opening == leaving else { return }
            graceTask?.cancel()
            graceTask = nil
        }
        guard refreshTask == nil else { return }
        if let batchTask { await end(of: batchTask) }
        guard opening == leaving, gate.isOpen, editsAreWaiting, pause == nil, !Task.isCancelled else { return }
        startBatch()
        if let batchTask { await end(of: batchTask) }
    }

    private func graceIsOver() {
        graceTask = nil
        releaseWaiters()
    }

    /// Waits for a task's end; cancelling the caller cancels the task.
    private func end(of task: Task<Void, Never>) async {
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - Pushes and pauses

    /// Starts the refresh a waiting push asks for, or the wait that keeps such refreshes apart.
    private func schedulePush() {
        guard pushIsWaiting, pause == nil, pushTask == nil else { return }
        let spacing = HouseholdRefreshTiming.pushSpacing
        let wait = lastPushRefresh.map { spacing - now().timeIntervalSince($0) } ?? 0
        guard wait > 0 else {
            request()
            return
        }
        pushTask = timer(min(wait, spacing)) { $0.pushIsDue() }
    }

    private func pushIsDue() {
        pushTask = nil
        request()
    }

    /// A pause the carrier asked for is waited out before anything is asked of it again by itself.
    private func notePause(after failure: HouseholdSaveFailure?) {
        guard case .retryAfter(let seconds) = failure else { return }
        let asked = seconds.isFinite ? seconds : HouseholdRefreshTiming.unreadablePause
        let length = min(max(asked, HouseholdRefreshTiming.minPause), HouseholdRefreshTiming.maxPause)
        pause = Pause(until: now().addingTimeInterval(length), length: length)
        if isInFront { schedulePause() }
    }

    private func schedulePause() {
        pauseTask?.cancel()
        pauseTask = nil
        guard let pause, isRunning else { return }
        let left = min(max(0, pause.until.timeIntervalSince(now())), pause.length)
        pauseTask = timer(left) { $0.pauseIsOver() }
    }

    /// Everything that was asked for during the pause is answered by the one refresh that follows it.
    private func pauseIsOver() {
        pauseTask = nil
        pause = nil
        request()
    }

    // MARK: - Waiting and cancelling

    /// A wait that ends in `then`, unless it was cancelled or the refresher is gone.
    private func timer(_ seconds: TimeInterval, _ then: @escaping @MainActor (HouseholdRefresher) -> Void) -> Task<Void, Never> {
        let sleep = sleep
        let wait = Duration.seconds(max(0, seconds))
        return Task { [weak self] in
            do { try await sleep(wait) } catch { return }
            guard !Task.isCancelled, let self else { return }
            then(self)
        }
    }

    /// Returns when nothing is under way and nothing follows at once.
    private func waitUntilIdle() async {
        guard isBusy, waiters.count < HouseholdRefreshTiming.maxWaiters else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func releaseWaiters() {
        let released = waiters
        waiters = []
        for waiter in released { waiter.resume() }
    }

    private func cancelWaits() {
        for task in [trailingTask, echoTask, pushTask, pauseTask, graceTask] { task?.cancel() }
        trailingTask = nil
        echoTask = nil
        pushTask = nil
        pauseTask = nil
        graceTask = nil
    }

    private func forgetWishes() {
        wantsRefresh = false
        wantsBatch = false
        pushIsWaiting = false
        lastPushRefresh = nil
        moreComingInARow = 0
        editRoundsInARow = 0
        echoRoundsInARow = 0
        firstEdit = nil
        lastEdit = nil
        wantsToFinish = false
        wantedListening = nil
        wantedGoing = nil
    }

    /// Cancels every task and forgets what was wanted. A refresh or save that is still ending keeps its
    /// place until it has ended, so that the next one never runs beside it: a carrier ends a cancelled
    /// call soon.
    private func cancelEverything() {
        cancelWaits()
        forgetWishes()
        hasRefreshed = false
        refreshTask?.cancel()
        batchTask?.cancel()
        accountTask?.cancel()
        releaseWaiters()
    }
}

// MARK: - The account

extension HouseholdRefresher {
    /// One thing asked of the account.
    private enum AccountCall: Sendable {
        case finishWhatIsPending(Date)
        case listen(HouseholdListening)
        case personWentOut(HouseholdGoing, Date)
    }

    /// Whether this device is out as far as its last refresh or save showed. A push is nothing to it,
    /// its day of reading on included: its openings are.
    private var isOut: Bool {
        switch lastStatus {
        case .left, .takenOut: return true
        case .active, .ownShelfGone, .suspended, .askingToLeave, .leaving, nil: return false
        }
    }

    /// What the account has to hear of after this reading: at the first one of a launch while in, when
    /// the coming-in or whether another device is in changed, when the person's own shelf is back (a
    /// subscription ends with its zone), and when the person is out on every device.
    private func noteAccount(_ outcome: Outcome, previous: HouseholdStatus?) {
        guard account != nil else { return }
        if previous == .ownShelfGone, outcome.report.status != .ownShelfGone { listeningFor = nil }
        let replica = outcome.replica
        if let listening = replica.listening, outcome.report.status.isIn {
            let isNews = listening.joining != listeningFor?.joining
                || listening.hasAnotherDevice != listeningFor?.hasAnotherDevice
            if isNews { wantedListening = listening }
        } else if outcome.report.personIsOut, replica.hasFinishedGoing(now: outcome.at), !hasToldOfGoing {
            wantedGoing = replica.going
            wantedListening = nil
            listeningFor = nil
        }
        if finishesAfterReading, hasRefreshed {
            finishesAfterReading = false
            wantsToFinish = true
        }
        tendAccount()
    }

    /// Starts the account's task if something is wanted that may be done now.
    private func tendAccount() {
        guard let account, accountTask == nil, hasAccountCall else { return }
        accountTask = Task { [weak self] in
            // R2: bounded by maxAccountCalls.
            for _ in 0 ..< HouseholdRefreshTiming.maxAccountCalls {
                guard !Task.isCancelled, let call = self?.takeAccountCall() else { break }
                switch call {
                case .finishWhatIsPending(let at):
                    await account.finishWhatIsPending(now: at)
                case .personWentOut(let going, let at):
                    await account.personWentOut(going, now: at)
                case .listen(let listening):
                    guard let isStillIn = self?.isStillIn else { break }
                    await account.listen(listening, isStillIn: isStillIn)
                }
                if Task.isCancelled { self?.accountCallWasCutShort(call) }
            }
            self?.accountTaskEnded()
        }
    }

    /// What is written down for the account is tried again at every opening, also where the household
    /// is out, or stopped, or there is none. Which of it may be done is the keeper's to say, for it alone
    /// knows what is written down: a wipe's removals go on inside a decoy, and nothing else does.
    private var mayFinish: Bool { wantsToFinish && isInFront }

    private var hasAccountCall: Bool {
        mayFinish || (isRunning && (wantedGoing != nil || wantedListening != nil))
    }

    private func takeAccountCall() -> AccountCall? {
        // Listening first: it ends what an old going still owes.
        if mayFinish, !(isRunning && wantedListening != nil) {
            wantsToFinish = false
            return .finishWhatIsPending(now())
        }
        guard isRunning else { return nil }
        if let going = wantedGoing {
            wantedGoing = nil
            hasToldOfGoing = true
            return .personWentOut(going, now())
        }
        guard let listening = wantedListening else { return nil }
        wantedListening = nil
        listeningFor = listening
        return .listen(listening)
    }

    /// Asks again later for what a cancelled call may not have done.
    private func accountCallWasCutShort(_ call: AccountCall) {
        if case .listen = call { listeningFor = nil }
    }

    private func accountTaskEnded() {
        accountTask = nil
        tendAccount()
    }

    /// Whether the person is in by the roster as it is when this is asked. The person, not the
    /// coming-in that was listened for: that one may belong to a device that has been removed since
    /// while the person stays in on another, and then the account's subscription is left alone.
    private var isStillIn: (@Sendable () async -> Bool)? {
        guard let session else { return nil }
        let householdIsHere = householdIsHere
        return {
            guard householdIsHere.isOpen else { return false }
            let replica = await session.replica
            return replica.roster.view.isCurrent(replica.me)
        }
    }
}

// MARK: - What a refresher reads from a replica

extension HouseholdReplica {
    /// The next echo due after `date`, whatever is overdue by then and could not go.
    func nextEchoDue(after date: Date) -> Date? {
        echoDue.values.filter { $0 > date }.min()
    }

    /// What the account is to hear of, while this device is in. The coming-in is the person's newest
    /// that has not ended, the same on every device of theirs that has read the same roster.
    var listening: HouseholdListening? {
        let view = roster.view
        guard view.isCurrent(device: device.signing, of: me) else { return nil }
        let open = view.memberships.filter { $0.member == me && $0.endedAt == nil }
        guard let newest = open.max(by: { ($0.addedAt, $0.addID) < ($1.addedAt, $1.addID) }) else { return nil }
        return HouseholdListening(joining: newest.addID.bytes, ownZones: ownZoneNames, ownAccess: view.access(for: me),
                                  hasAnotherDevice: Set(open.map(\.keys.signing)).count > 1)
    }

    /// Whether this device is done going: it left, or it was taken out and its day of reading on has
    /// passed.
    func hasFinishedGoing(now: Date) -> Bool {
        switch status {
        case .left: return true
        case .takenOut: return !isReadingOn(now: now)
        case .active, .ownShelfGone, .suspended, .askingToLeave, .leaving: return false
        }
    }

    /// A person who is out on every device, as the account needs to know it.
    var going: HouseholdGoing? {
        let view = roster.view
        // Not while the shelf shows that another device of the person's is using it: something on it
        // changed that this device did not write, or something is on it that this device cannot open (a
        // key made after it went, by a device of theirs that is in). Its roster stopped moving when it
        // went, so it cannot know they came back; the shelf can.
        let ownHeld = holdings[me] ?? [:]
        guard personIsOut, !ownShelfUsedByAnother, (unopened[me] ?? [:]).isEmpty,
              !ownHeld.values.contains(where: { $0.digest == nil }) else { return nil }
        let ended = view.memberships.filter { $0.member == me && $0.endedAt != nil }
        let last = ended.max { lhs, rhs in
            (lhs.endedAt ?? lhs.addedAt, lhs.addedAt, lhs.addID) < (rhs.endedAt ?? rhs.addedAt, rhs.addedAt, rhs.addID)
        }
        guard let last else { return nil }
        let others = view.everMembers.filter { $0 != me }.compactMap { view.access(for: $0) }
        return HouseholdGoing(joining: last.addID.bytes, ownZones: ownZoneNames, ownAccess: view.access(for: me),
                              otherShelves: others)
    }
}
