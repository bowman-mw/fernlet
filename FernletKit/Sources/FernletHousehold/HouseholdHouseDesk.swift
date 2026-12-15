// HouseholdHouseDesk.swift
// FernletHousehold
//
// One device's house at work (household step 4a), shaped as the desk of step 3d: it reads the rows into ``shelf`` and writes
// what a person moved, one save after another. There is no ledger of acts: a move goes straight into the replica. Which of the
// person's homes the house stands at is not known here, and nothing here could say it: that is a mark on the device (in the app).

import FernletFoundation
import Foundation

/// The household's house at work on one device.
@MainActor
public final class HouseholdHouseDesk {
    /// The room as last read.
    public private(set) var shelf = HouseholdHouseShelf()
    /// Called when the room was read again and something of it changed, and after every act, whatever came of it.
    public var onChanged: (@MainActor () -> Void)?
    /// Called after rows were written: the refresher sends them with the person's other edits.
    public var onCarriedOut: (@MainActor () -> Void)?

    private let session: HouseholdSession
    private let now: @MainActor () -> Date
    private var acts: [@Sendable (inout HouseholdReplica, Date) throws -> Int] = []
    private var actsUnderWay = 0
    private var workTask: Task<Void, Never>?
    private var workIsWanted = false
    private var isStopped = false

    /// Makes a desk over an open household, and reads the room.
    public init(session: HouseholdSession, now: @escaping @MainActor () -> Date = { Date() }) {
        self.session = session
        self.now = now
        work()
    }

    isolated deinit {
        workTask?.cancel()
    }

    // MARK: - What a person does

    /// Whether something the person did is not in ``shelf`` yet: until it is, the shelf lacks it, and nobody took it out.
    public var hasActsWaiting: Bool { !acts.isEmpty || actsUnderWay > 0 }

    /// Writes what the person changed: the things that differ between the room they saw and the one they left, and nothing else.
    public func apply(from: HouseholdHouseRoom, to: HouseholdHouseRoom) {
        act { try $0.changeHouse(from: from, to: to, now: $1) }
    }

    // MARK: - When

    /// The household changed on this device, or a refresh brought something: the room is read again.
    public func householdChanged() { work() }

    /// Waits until nothing is under way.
    public func settled() async {
        // R2: bounded; each turn ends one run of the work.
        for _ in 0 ..< 64 {
            guard let workTask else { return }
            await workTask.value
        }
    }

    /// Stops what is under way for good: the household closes here.
    public func stop() {
        isStopped = true
        workTask?.cancel()
        workTask = nil
        acts = []
        onChanged = nil
        onCarriedOut = nil
    }

    // MARK: - At work

    private func act(_ act: @escaping @Sendable (inout HouseholdReplica, Date) throws -> Int) {
        guard !isStopped else { return }
        acts.append(act)
        work()
    }

    /// One run of the work at a time; what is asked for during it is answered by one more.
    private func work() {
        workIsWanted = true
        guard workTask == nil, !isStopped else { return }
        workTask = Task { [weak self] in
            // R2: bounded: each turn needs a new request, and a run that brings more than this many is resumed below.
            for _ in 0 ..< 64 {
                guard let self, self.workIsWanted, !Task.isCancelled else { break }
                self.workIsWanted = false
                await self.workOnce()
            }
            guard let self, !Task.isCancelled else { return }
            self.workTask = nil
            if self.workIsWanted { self.work() }
        }
    }

    private func workOnce() async {
        let before = shelf, waiting = acts
        acts = []
        actsUnderWay = waiting.count
        var written = 0
        // R2: bounded by what the person did since the last turn.
        for act in waiting {
            guard !Task.isCancelled else { return }
            written += await carryOut(act)
        }
        let replica = await session.replica, mayEdit = await session.mayEditNow
        let read = await Task.detached(priority: .userInitiated) { HouseholdHouseShelf(replica, mayEdit: mayEdit) }.value
        guard !Task.isCancelled else { return }
        actsUnderWay = 0
        shelf = read
        if written > 0 { onCarriedOut?() }
        if before != read || !waiting.isEmpty { onChanged?() }
    }

    private func carryOut(_ act: @escaping @Sendable (inout HouseholdReplica, Date) throws -> Int) async -> Int {
        let now = now()
        do {
            return try await session.edit { try act(&$0, now) }
        } catch {
            // Only what went wrong: never what was changed.
            FernletAuditLog.log("household.house.refused", context: ["error": "\(error)"])
            return 0
        }
    }
}
