import Foundation

/// How long one on-device model call may run before Fernlet stops waiting for it (state-machine map
/// 2026-12-01, `ai-provider-call#2`; the owner's pick of the same day).
///
/// Before this, only the meal cascade (15 s) and the launch's Home thought (3 s) were bounded; every
/// other `respond()` waited for as long as the model took, so "Reading recipe", "Importing URL" or
/// "Adjusting…" stayed up while a generation stalled. Each call site now runs its one model call
/// through ``run(_:_:)`` with the budget of its kind, and a call that runs over throws
/// ``AIModelTimedOut``, which the call site handles exactly as it handles a model error today (a
/// line-by-line reading, the non-AI swaps, the "couldn't answer this time" line, an import error).
///
/// Caseless and `@MainActor`: every model call in the app is made from the main actor (the
/// `AIProviders` module's default isolation), so the operation's answer never crosses an isolation
/// boundary and needs no `Sendable` conformance.
@MainActor
public enum AIModelDeadline {
    /// Reading a recipe or a product page: pasted, shared or pictured recipe text, a recipe or product
    /// link, and the picture-parts helper match. Long answers, so the longest budget.
    public static let pageReading: Duration = .seconds(45)
    /// A short answer the person is waiting on: an ingredient swap, "Adjust with AI".
    public static let quickAnswer: Duration = .seconds(20)
    /// Work nobody is watching: the journal memory line and the day summaries.
    public static let background: Duration = .seconds(30)

    /// `operation`'s answer, or ``AIModelTimedOut`` once `budget` has passed.
    ///
    /// The late operation is cancelled and its answer, if one ever comes, is discarded; the caller
    /// does not wait for it. An error the operation throws in time is rethrown as it is. When the
    /// calling task itself is cancelled, the operation is cancelled too and `CancellationError` is
    /// thrown.
    public static func run<Value>(
        _ budget: Duration,
        _ operation: @escaping @MainActor () async throws -> Value
    ) async throws -> Value {
        let race = DeadlineRace<Value>()
        let (signals, signal) = AsyncStream<Void>.makeStream()
        let work = Task { @MainActor in
            do {
                race.finish(.success(try await operation()))
            } catch {
                race.finish(.failure(error))
            }
            signal.yield()
        }
        let timer = Task { @MainActor in
            do {
                try await Task.sleep(for: budget)
            } catch {
                return  // Cancelled: the work answered first, and has already signalled.
            }
            signal.yield()
        }
        // R2: the first signal ends the wait; one always comes, from the work or from the timer (or
        // the stream ends because the calling task was cancelled).
        for await _ in signals { break }
        timer.cancel()
        guard let result = race.result else {
            race.isAbandoned = true
            work.cancel()
            if Task.isCancelled { throw CancellationError() }
            throw AIModelTimedOut(budget: budget)
        }
        return try result.get()
    }
}

/// The error ``AIModelDeadline/run(_:_:)`` throws when a model call runs past its budget. The audit
/// log records it as a fallback (`AIAuditOutcome.fromModelError(_:)`), never as a schema failure.
public struct AIModelTimedOut: Error, Equatable, Sendable {
    /// The budget that ran out.
    public let budget: Duration

    /// A timeout after `budget`.
    public init(budget: Duration) {
        self.budget = budget
    }
}

/// The state of one ``AIModelDeadline/run(_:_:)`` race: the operation's result once it has one,
/// unless the wait was already abandoned.
@MainActor
private final class DeadlineRace<Value> {
    private(set) var result: Result<Value, Error>?
    var isAbandoned = false

    func finish(_ result: Result<Value, Error>) {
        guard !isAbandoned else { return }
        self.result = result
    }
}
