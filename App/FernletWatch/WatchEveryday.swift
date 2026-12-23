import Foundation
import Observation
import FernletDomainModel
import FernletFoundation
import os

/// The watch app's everyday side (watch plan step 11), beside the workout: the list the iPhone sent, and the bottles,
/// feelings and breathing sessions logged here until the iPhone has them. The pages read ``today(at:)`` and call
/// ``tapWater(_:at:)``, ``feel(_:at:)`` and ``breathed(_:minutes:endedAt:)``; ``WatchRunKeeper`` owns the one of these and
/// hands it what the iPhone says.
///
/// Whatever is logged goes to the iPhone as one message with everything still waiting in it (``WatchLoggedBody``), and
/// again each time the iPhone comes within reach or speaks, until ``WatchListBody/got`` names it.
@Observable
final class WatchEveryday {
    /// What the widgets share, as last read.
    private(set) var shared = WatchShared()
    /// What waits in the app's own file, and the breathing last chosen.
    private(set) var kept: WatchKeptLog
    /// Something the faces and cards show has changed: reload them. The watch app sets it.
    @ObservationIgnored var onChange: (() -> Void)?
    /// The pairing the watch is under; nil until the iPhone has spoken, and nothing is sent then.
    @ObservationIgnored private var linkID: UUID?
    @ObservationIgnored private let transport: any WatchTransport
    @ObservationIgnored private let sharedFile: WatchSharedFile
    @ObservationIgnored private let keptFile: AppGroupRunStateStore<WatchKeptLog>
    /// Whether ``kept`` is what its file holds: not before the watch's first unlock.
    @ObservationIgnored private var isKeptRead = false
    private static let log = Logger(subsystem: "MBO.Fernlet", category: "watch-everyday")

    /// `container` is the App Group's folder, `directory` the watch app's own.
    init(transport: any WatchTransport, container: URL, directory: URL) {
        self.transport = transport
        sharedFile = WatchSharedFile(directory: container)
        keptFile = AppGroupRunStateStore(directory: directory)
        kept = WatchKeptLog()
        shared = sharedFile.read() ?? WatchShared()
        openKept()
    }

    // MARK: What the pages show

    /// Everything the pages show at `date`.
    func today(at date: Date) -> WatchToday { shared.today(at: date) }

    // MARK: What the person logs

    /// One tap on + (1) or − (-1), counted on the day it is made. False when it changes nothing, or could not be kept.
    @discardableResult
    func tapWater(_ change: Int, at now: Date = Date()) -> Bool {
        guard changeShared({ $0.add(WatchWaterTap(change, at: now)) }) else { return false }
        _ = sendLogged()
        return true
    }

    /// The same from an App Intent, which watchOS lets run only until this returns: it waits up to ``handOverWait`` for the
    /// line to the iPhone to open, so the tap is handed over now and not when Fernlet next runs. The tap counts either way.
    func tapWaterAndHandOver(_ change: Int, at now: Date = Date()) async -> Bool {
        guard changeShared({ $0.add(WatchWaterTap(change, at: now)) }) else { return false }
        for _ in 0..<Self.handOverTries {
            // Handed over, or answered while this waited, or no iPhone to speak to yet.
            guard linkID != nil, !shared.taps.isEmpty, !sendLogged() else { break }
            do {
                try await Task.sleep(for: Self.handOverWait / Self.handOverTries)
            } catch {
                return true
            }
        }
        return true
    }

    static let handOverWait = Duration.seconds(2)
    static let handOverTries = 20

    /// Keeps how the day feels until the iPhone has it. A second one today takes the first one's place.
    @discardableResult
    func feel(_ tag: FeelingTag, at now: Date = Date()) -> Bool {
        let feeling = WatchFeeling(id: UUID(), dayKey: FernletDate.dayKey(for: now), tag: tag.rawValue, at: Self.wholeSecond(now))
        return keepAndSend { $0.add(feeling) }
    }

    /// Keeps a breathing session done to its end until the iPhone has it. Never called for one ended early.
    @discardableResult
    func breathed(_ pattern: WatchBreath.Pattern, minutes: Int, endedAt: Date = Date()) -> Bool {
        let breath = WatchBreath(id: UUID(), pattern: pattern.rawValue, minutes: minutes, endedAt: Self.wholeSecond(endedAt))
        return breath.interval != nil && keepAndSend { _ = $0.add(breath) }
    }

    /// Remembers the pattern and minutes a session began with, for the next time.
    func choseBreathing(_ pattern: WatchBreath.Pattern, minutes: Int) {
        changeKept { $0.chose(pattern, minutes: minutes) }
    }

    /// Remembers whether a lift's tempo is counted, for the next workouts.
    func useTempo(_ isOn: Bool) { changeKept { $0.useTempo(isOn) } }

    // MARK: From the watch app

    /// The app came on screen, or its widgets may have written: reads the file again, starts the day if it is a new one,
    /// and sends what waits.
    func refresh(at now: Date = Date()) {
        let dayKey = FernletDate.dayKey(for: now)
        openKept()
        _ = changeShared { $0.startDay(dayKey); return true }
        belong(to: linkID)
        _ = sendLogged()
    }

    /// The pairing the watch is under. Another one than before means Fernlet was erased on the iPhone, so everything here
    /// goes: the shared file, what waits, and what is on its way.
    func belong(to linkID: UUID?) {
        guard let linkID else { return }
        self.linkID = linkID
        if let old = shared.linkID, old != linkID { eraseShared() }
        if let old = kept.linkID, old != linkID {
            transport.dropLogged()
            _ = keptFile.clear()
            kept = WatchKeptLog()
        }
        if shared.linkID == nil { _ = changeShared { $0.linkID = linkID; return true } }
        if kept.linkID == nil { changeKept { $0.linkID = linkID } }
    }

    private func eraseShared() {
        transport.dropLogged()
        if !sharedFile.clear() { Self.log.error("the shared file outlived an erase") }
        shared = WatchShared()
        onChange?()
    }

    /// Takes in a ``WatchLink/Kind/list`` message of this pairing.
    func hear(_ head: WatchMessageHead, _ opened: Data) {
        guard head.sender == GuidedWorkoutRunState.CarrierToken.phone, head.linkID == linkID,
              let body = WatchLink.body(WatchListBody.self, of: opened) else { return }
        belong(to: linkID)
        _ = changeShared {
            if $0.linkID != head.linkID { $0 = WatchShared() }
            $0.linkID = head.linkID
            $0.take(body)
            return true
        }
        changeKept { $0.drop(body.got ?? []) }
        _ = sendLogged()
    }

    /// Where the workout on this watch stands, for the next-workout piece.
    func note(_ carrier: WatchRunCarrier) {
        let now = WatchWorkoutNow(carrier, before: shared.workout)
        guard shared.workout != now else { return }
        _ = changeShared { $0.workout = now; return true }
    }

    /// Hands the iPhone everything that waits. False when nothing was handed over: nothing waits, or there is no iPhone to
    /// speak to yet.
    func sendLogged() -> Bool {
        let body = WatchLoggedBody(water: shared.taps.isEmpty ? nil : shared.taps,
                                   feelings: kept.feelings.isEmpty ? nil : kept.feelings,
                                   breaths: kept.breaths.isEmpty ? nil : kept.breaths)
        guard let linkID, !body.isEmpty else { return false }
        let head = WatchMessageHead(kind: WatchLink.Kind.logged, sender: GuidedWorkoutRunState.CarrierToken.watch,
                                    linkID: linkID, sentAt: body.madeAt)
        guard let data = try? WatchLink.write(head, body) else { return false }
        return transport.send(data, as: .logged)
    }

    // MARK: The files

    /// Changes what the widgets share, in the file first. False when it was refused or not kept. What the widgets wrote
    /// meanwhile is read with it.
    private func changeShared(_ change: (inout WatchShared) -> Bool) -> Bool {
        let before = shared
        guard let next = sharedFile.change(change) else { return false }
        shared = next
        if next != before { onChange?() }
        return true
    }

    /// Reads the app's own file, unless it was read before: it cannot be before the watch's first unlock.
    private func openKept() {
        guard !isKeptRead else { return }
        if let read = keptFile.read() { kept = read }
        isKeptRead = kept != WatchKeptLog() || !keptFile.hasFile
    }

    private func changeKept(_ change: (inout WatchKeptLog) -> Void) {
        openKept()
        var next = kept
        change(&next)
        guard next != kept else { return }
        if keptFile.write(next) { kept = next } else { Self.log.error("what waits for the iPhone was not kept") }
    }

    /// Keeps something and sends it. False when it could not be kept.
    private func keepAndSend(_ change: (inout WatchKeptLog) -> Void) -> Bool {
        let before = kept
        changeKept(change)
        guard kept != before else { return false }
        _ = sendLogged()
        return true
    }

    /// The file keeps whole seconds, so the same feeling is the same bytes after a relaunch.
    private static func wholeSecond(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }
}

extension WatchWorkoutNow {
    /// Where `carrier` stands. The workout last finished stays from `before` once the carrier let it go.
    init(_ carrier: WatchRunCarrier, before: WatchWorkoutNow?) {
        ready = carrier.plan?.title
        running = carrier.run.flatMap { $0.isDone ? nil : Running($0) }
        done = carrier.run.flatMap(Done.init) ?? carrier.waiting.last.flatMap(Done.init) ?? before?.done
    }
}

extension WatchWorkoutNow.Running {
    init?(_ run: GuidedWorkoutRunState) {
        guard let step = run.currentExercise else { return nil }
        let sets = run.totalSetsForCurrent
        self.init(title: run.title, exercise: step.displayedName, set: sets > 1 ? min(run.currentSet, sets) : nil,
                  of: sets > 1 ? sets : nil)
    }
}

extension WatchWorkoutNow.Done {
    /// Nil for a run that did not come to its natural end.
    init?(_ run: GuidedWorkoutRunState) {
        guard run.isFinishedNaturally else { return nil }
        self.init(title: run.title, dayKey: run.finishedAt.map(FernletDate.dayKey(for:)) ?? run.committedDayKey)
    }
}
