import Foundation
import Observation

/// Keeps the watch app running with the wrist down (``WatchMindfulSession``).
protocol WatchStayingAwake: AnyObject {
    /// Called when watchOS ended it because the person left Fernlet, or its time was up.
    var onLeft: (() -> Void)? { get set }
    /// Whether it runs, or was asked to and has not been refused.
    var isOn: Bool { get }
    func start()
    func stop()
}

/// Leads one slow-breathing session after another (watch plan step 11, pick I): it taps the wrist by the
/// ``WatchBreathingClock`` and says when a session is done. Only one led to its end is told to anyone (``onFinish``); one
/// ended early, left, or slept through is as if it had not been, as on the iPhone.
///
/// Compiled into the iPhone app too, whose tests run it with a time of their own.
@Observable
final class WatchBreather {
    /// What the page shows.
    enum Stage: Equatable {
        case setup
        case running(WatchBreathingClock)
        case finished(minutes: Int)
    }

    /// A tap on the wrist.
    enum Tap: Equatable { case breath, done }

    private(set) var stage = Stage.setup
    @ObservationIgnored var onTap: ((Tap) -> Void)?
    /// A session came to its end, at the date given.
    @ObservationIgnored var onFinish: ((WatchBreathingClock, Date) -> Void)?
    @ObservationIgnored private let awake: any WatchStayingAwake
    @ObservationIgnored private let now: () -> Date
    /// Waits for a date.
    @ObservationIgnored private let wait: (Date) async throws -> Void
    @ObservationIgnored private var leading: Task<Void, Never>?

    init(awake: any WatchStayingAwake, now: @escaping () -> Date = { Date() },
         wait: @escaping (Date) async throws -> Void = { try await Task.sleep(for: .seconds(max(0, $0.timeIntervalSinceNow))) }) {
        self.awake = awake
        self.now = now
        self.wait = wait
        awake.onLeft = { [weak self] in self?.end() }
    }

    /// The session goes with its page (the memory wall's ML1).
    isolated deinit {
        leading?.cancel()
        awake.stop()
    }

    /// Begins a session. Nothing while one runs.
    func begin(_ pattern: WatchBreath.Pattern, minutes: Int) {
        if case .running = stage { return }
        guard let clock = WatchBreathingClock(pattern, minutes: minutes, startedAt: now()) else { return }
        stage = .running(clock)
        awake.start()
        leading?.cancel()
        leading = Task { [weak self, wait] in
            for tap in clock.taps {
                guard await Self.waited(wait, for: tap), self?.isStillLed(clock, at: tap) == true else { return }
                self?.onTap?(.breath)
            }
            guard await Self.waited(wait, for: clock.end), self?.isStillLed(clock, at: clock.end) == true else { return }
            self?.finish(clock)
        }
    }

    /// Ends the session under way with nothing said and nothing kept: the End button, the page or the app left.
    func end() {
        guard case .running = stage else { return }
        leading?.cancel()
        leading = nil
        awake.stop()
        stage = .setup
    }

    /// The app went off the screen. While watchOS keeps it running, a wrist put down can look the same as leaving, so then
    /// only watchOS's own word (``WatchStayingAwake/onLeft``) ends the session. With nothing keeping it, it is over.
    func wentOffScreen() {
        if !awake.isOn { end() }
    }

    private static func waited(_ wait: (Date) async throws -> Void, for date: Date) async -> Bool {
        do { try await wait(date) } catch { return false }
        return !Task.isCancelled
    }

    /// Whether `clock`'s session is still the one under way, with nothing of it slept through.
    private func isStillLed(_ clock: WatchBreathingClock, at due: Date) -> Bool {
        guard stage == .running(clock) else { return false }
        guard !WatchBreathingClock.slept(over: due, until: now()) else {
            end()
            return false
        }
        return true
    }

    private func finish(_ clock: WatchBreathingClock) {
        onTap?(.done)
        stage = .finished(minutes: clock.minutes)
        onFinish?(clock, now())
        awake.stop()
    }
}
