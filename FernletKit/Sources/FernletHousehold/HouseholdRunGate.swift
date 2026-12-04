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

import Synchronization

/// Whether the household may run now: asked by a session and its carrier before every step, closed by
/// whatever stops the household before it cancels anything. Closed until it is opened.
public final class HouseholdRunGate: Sendable {
    private let opened = Mutex(false)

    /// Makes a closed gate.
    public init() {}

    /// Whether the gate is open.
    public var isOpen: Bool { opened.withLock { $0 } }

    /// Whether the next step may be taken: the gate is open and the task that asks was not cancelled.
    /// This is what a session's `mayRun` and a carrier ask.
    public var mayRun: Bool { isOpen && !Task.isCancelled }

    /// Lets the household run.
    public func open() {
        opened.withLock { $0 = true }
    }

    /// Stops the household. Every step asked for from now on is refused.
    public func close() {
        opened.withLock { $0 = false }
    }
}
