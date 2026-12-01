//
//  ProductLookupRun.swift
//  Fernlet
//
//  The Import product screen's one lookup at a time (state-map `product-web-search#0`, 2026-12-01).
//

import Foundation

/// Holds the Import product screen's web lookup: at most one runs, and leaving the screen cancels it.
///
/// The Find button was disabled while a lookup ran, but the field's Return called the same lookup
/// straight away with no guard: two lookups ran (two egresses, two audit entries), the first to end
/// cleared "loading" while the second still ran, and the last to end won the preview. The `Task` was
/// also never cancelled when the person left. Every entry point now goes through ``start(_:)``, which
/// refuses while one is running, and the screen's `onDisappear` calls ``cancel()``.
///
/// **Concurrency:** main-actor, like the view that owns it; the work runs on the main actor too (it
/// writes the screen's state), and its network calls suspend rather than block.
@MainActor
final class ProductLookupRun {
    private var task: Task<Void, Never>?
    /// Bumped on every start, so a finished lookup clears ``isRunning`` only for itself.
    private var generation = 0

    /// Whether a lookup is running now.
    private(set) var isRunning = false

    /// The lookup's work ends with the screen's holder (the memory wall's ML1).
    isolated deinit {
        task?.cancel()
    }

    /// Starts `work` unless a lookup is already running.
    ///
    /// - Returns: Whether it started (false: one was running, and nothing new left the device).
    @discardableResult
    func start(_ work: @escaping @MainActor () async -> Void) -> Bool {
        guard !isRunning else { return false }
        isRunning = true
        generation += 1
        let mine = generation
        task = Task { [weak self] in
            await work()
            guard let self, self.generation == mine else { return }
            self.isRunning = false
            self.task = nil
        }
        return true
    }

    /// Cancels the running lookup, if any (the screen is going away); a new one may start at once.
    func cancel() {
        task?.cancel()
        task = nil
        isRunning = false
        generation += 1
    }

    /// Waits for the running lookup to end. A test seam.
    func settled() async {
        await task?.value
    }
}
