import Foundation

/// A question put to a callback-based system API that is answered exactly once: by the callback, or
/// by a fallback when the callback has not come within a time limit.
///
/// The share extension waits on callbacks it does not control: an item provider handing over a
/// shared item, and the system reporting whether the app opened. A callback that never fires would
/// leave the share card on "Saving" with no way out, and one that fired twice would resume a
/// continuation twice, which traps. This type owns the continuation, hands it the first answer and
/// ignores every later one.
///
/// Main-actor isolated, so the "already answered" check needs no lock. A callback on another thread
/// answers through ``resolveFromAnyThread(_:)``, which hops to the main actor first; only `Sendable`
/// values cross.
@MainActor
final class SingleAnswer<Value: Sendable> {
    /// The waiting caller, until the first answer is given.
    private var continuation: CheckedContinuation<Value, Never>?

    /// Wraps a continuation that has not been resumed.
    private init(_ continuation: CheckedContinuation<Value, Never>) {
        self.continuation = continuation
    }

    /// Asks a question and waits for its one answer.
    ///
    /// - Parameters:
    ///   - seconds: How long to wait before answering `fallback`.
    ///   - fallback: The answer when the callback does not come in time.
    ///   - start: Starts the callback-based work, and answers through the object it is handed. It may
    ///     answer before it returns.
    /// - Returns: The first answer given.
    static func first(
        within seconds: Double, fallback: Value, start: (SingleAnswer<Value>) -> Void
    ) async -> Value {
        await withCheckedContinuation { (continuation: CheckedContinuation<Value, Never>) in
            let answer = SingleAnswer(continuation)
            start(answer)
            answer.expire(with: fallback, afterSeconds: seconds)
        }
    }

    /// Gives `value` as the answer, unless one was already given.
    func resolve(_ value: Value) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(returning: value)
    }

    /// Gives `value` as the answer from a callback on any thread, unless one was already given.
    nonisolated func resolveFromAnyThread(_ value: Value) {
        Task { @MainActor in
            self.resolve(value)
        }
    }

    /// Answers `fallback` once `seconds` have passed, unless an answer came first.
    private func expire(with fallback: Value, afterSeconds seconds: Double) {
        guard continuation != nil else { return }
        let nanoseconds = UInt64(max(0, min(seconds, Self.maxWaitSeconds)) * 1_000_000_000)
        Task { @MainActor in
            do {
                try await Task.sleep(nanoseconds: nanoseconds)
            } catch {
                // Cancelled before the time was up: nothing cancels this task today, and answering
                // early is the safe reading, because a caller must never be left waiting.
            }
            self.resolve(fallback)
        }
    }

    /// The longest any wait may be, in seconds (R2): a bound on the time limit a caller can pass.
    private static var maxWaitSeconds: Double { 120 }
}
