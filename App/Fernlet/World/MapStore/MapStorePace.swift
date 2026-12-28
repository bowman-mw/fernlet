import Foundation

/// When the next map file may be asked for.
///
/// The map host answers 100 requests in 10 seconds from one internet address, then refuses that address for 10 seconds
/// (its limit since 2026-12-27), and everyone at home shares an address. So the app starts at most ``startsPerWindow``
/// files in any ``window``, and when the host says to slow down, every file waits, not only the refused one.
///
/// One for the app (``shared``), so two fetches together keep to the limit. It holds times alone, no place or name.
actor MapStorePace {
    /// The app's own.
    static let shared = MapStorePace()
    /// The most files started in any ``window``: under the host's 100, with room for another phone in the house.
    static let startsPerWindow = 80
    /// The stretch of time the host counts over.
    static let window: Duration = .seconds(10)
    /// The wait when the host doesn't say how long, in seconds.
    static let usualWait = 10
    /// The longest wait taken from the host, in seconds.
    static let longestWait = 60
    /// The most times one file waits for its turn before its fetch gives up.
    static let waitsPerTurn = 16

    private let clock: MapStoreClock
    /// When the last files started, oldest first: ``startsPerWindow`` at most.
    private var starts: [Duration] = []
    /// No file starts before this.
    private var pausedUntil: Duration = .zero

    /// A pace on `clock`, with nothing started yet.
    init(clock: MapStoreClock = .system) {
        self.clock = clock
    }

    /// Returns when one file may start, and counts it as started. Throws when the fetch is cancelled, waiting or not.
    func turn() async throws {
        // Bounded: waitsPerTurn. Another file may take the place waited for, so each wait is checked again.
        for _ in 0..<Self.waitsPerTurn {
            try Task.checkCancellation()
            let now = clock.now()
            starts.removeAll { $0 + Self.window <= now }
            let free = starts.count < Self.startsPerWindow ? now : (starts.first ?? now) + Self.window
            let ready = max(free, pausedUntil)
            guard ready > now else {
                starts.append(now)
                return
            }
            try await clock.sleepUntil(ready)
        }
        throw MapStoreError.unreachable
    }

    /// Holds every file back for `seconds`, or ``usualWait`` when the host did not say, plus up to a second so that
    /// phones refused together do not come back together. A shorter pause never cuts a longer one.
    func pause(seconds: Int?) {
        let wait = min(max(seconds ?? Self.usualWait, 1), Self.longestWait)
        pausedUntil = max(pausedUntil, clock.now() + .seconds(wait) + .milliseconds(Int.random(in: 0...1_000)))
    }

    /// Waits `duration`, or throws when cancelled.
    func rest(_ duration: Duration) async throws {
        try await clock.sleepUntil(clock.now() + duration)
    }
}

/// The time, and waiting for it: a seam, so tests need not wait.
nonisolated struct MapStoreClock: Sendable {
    /// Time since a fixed moment. Never goes back.
    let now: @Sendable () -> Duration
    /// Waits until a time ``now`` will reach, or throws when cancelled.
    let sleepUntil: @Sendable (Duration) async throws -> Void

    /// The phone's own clock, which the person can't set.
    static let system: MapStoreClock = {
        let start = ContinuousClock.now
        return MapStoreClock(now: { ContinuousClock.now - start }, sleepUntil: { try await Task.sleep(until: start + $0, clock: .continuous) })
    }()
}
