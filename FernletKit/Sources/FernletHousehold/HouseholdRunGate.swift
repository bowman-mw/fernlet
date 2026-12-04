// HouseholdRunGate.swift
// FernletHousehold
//
// The one switch that stops a household cold. The session (its `mayRun`) and the carrier ask it before
// every step, so whatever stops the household (a decoy session, an age pause, another Apple Account,
// a wipe) closes the gate FIRST and cancels tasks second: a step that was already under way when the
// tasks were cancelled still finds the gate closed before its next one.
//
// It also answers no inside a cancelled task. A refresh that was cancelled because Fernlet left the
// front stays stopped when the gate is open again a moment later: nothing an older refresh was going
// to do may happen beside the one that follows.
//
// It remembers why it was closed (step 2c), for the one thing a person may still do while the household
// is stopped: leave, while it is paused by age or another Apple Account is signed in. The leaving is
// signed and written down on this device only; nothing reaches any shelf until the gate opens again.

import Synchronization

/// Whether the household may run now: asked by a session and its carrier before every step, closed by
/// whatever stops the household before it cancels anything. Closed until it is opened.
public final class HouseholdRunGate: Sendable {
    /// Whether the gate is open, and why it was closed if it says.
    private struct State {
        var isOpen = false
        var reason: HouseholdStopReason?
    }

    private let state = Mutex(State())

    /// Makes a closed gate.
    public init() {}

    /// Whether the gate is open.
    public var isOpen: Bool { state.withLock { $0.isOpen } }

    /// Whether the next step may be taken: the gate is open and the task that asks was not cancelled.
    /// This is what a session's `mayRun` and a carrier ask.
    public var mayRun: Bool { isOpen && !Task.isCancelled }

    /// Why the gate is closed, when whoever closed it said: `nil` while it is open, and for a gate that
    /// was never opened or was closed without a reason. A wipe is final: once closed for it, the reason
    /// stays a wipe until the gate is opened.
    public var stopReason: HouseholdStopReason? {
        state.withLock { $0.isOpen ? nil : $0.reason }
    }

    /// Lets the household run.
    public func open() {
        state.withLock { $0 = State(isOpen: true, reason: nil) }
    }

    /// Stops the household. Every step asked for from now on is refused.
    public func close() {
        state.withLock { $0.isOpen = false }
    }

    /// Stops the household and remembers why. Every step asked for from now on is refused.
    public func close(because reason: HouseholdStopReason) {
        state.withLock { state in
            state.isOpen = false
            if state.reason != .wipe { state.reason = reason }
        }
    }
}
