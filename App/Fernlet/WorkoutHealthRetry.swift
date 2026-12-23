//
//  WorkoutHealthRetry.swift
//  Fernlet
//
//  Apple Watch step 9, pick E (owner, 2026-12-20: "every workout"): a workout Apple Health would not take is
//  tried again, and its row says "Apple Health: saving…" meanwhile. Before step 9 a failed save was noted
//  and given up. The iPhone stays the only device that writes a workout to Apple Health.
//

import Foundation
import Observation
import SwiftUI
import FernletDomainModel
import FernletFoundation
import FernletUI
import HealthKitGateway

/// The workouts whose Apple Health save failed, to be tried again.
///
/// Holds only what a retry needs to find the workout in the log again: its id, its day, when it first failed
/// and how often it has failed. The workout itself is read from the log at each try, so nothing from the
/// workout or from Apple Health is copied here. Device-local `UserDefaults`, never synced, never in iCloud;
/// it survives relaunch, which is the point.
///
/// A workout leaves the list once Apple Health has it, when it is deleted, when workout sharing with Apple
/// Health stops, and (the cautious bound) when it has failed ``giveUpFailures`` times over at least
/// ``giveUpAge``. At most ``cap`` wait; past that the oldest is dropped.
///
/// - Important: Like `WorkoutTombstoneStore`, unsynchronized read-modify-write over `UserDefaults`; callers
///   serialize access on the main actor.
@MainActor
@Observable
final class WorkoutHealthRetryList {
    /// One workout still to save.
    struct Entry: Codable, Equatable {
        /// The logged workout's id (`fernlet.workoutID` in Apple Health).
        let id: UUID
        /// The day key the workout is logged on.
        let day: String
        /// When its first save failed.
        let firstFailedAt: Date
        /// How many saves of it have failed, the first one included.
        var failures: Int
    }

    /// R3: the most workouts that wait. Far above a real backlog; the oldest goes first past it.
    static let cap = 100
    /// R2: the most workouts one pass tries, each a round trip to Apple Health.
    static let maxPerPass = 20
    /// A workout is given up only once it has failed this often…
    static let giveUpFailures = 10
    /// …and its first failure is at least this old, so a few bad days never lose a workout.
    static let giveUpAge: TimeInterval = 30 * 24 * 60 * 60

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String
    /// The ids waiting, kept in memory for the rows that say "Apple Health: saving…".
    private(set) var waiting: Set<UUID> = []
    /// Whether a pass is running: never more than one at a time.
    @ObservationIgnored private(set) var isPassRunning = false

    /// - Parameters:
    ///   - defaults: The backing defaults store (the store's device-local suite; injectable for tests).
    ///   - key: The defaults key the list persists under.
    init(defaults: UserDefaults = .standard, key: String = "fernlet.workout.healthRetries") {
        self.defaults = defaults
        self.key = key
        waiting = Set(entries.map(\.id))
    }

    /// The persisted list, oldest first, read fresh on every access. A value that does not decode reads as empty.
    var entries: [Entry] {
        guard let data = defaults.data(forKey: key) else { return [] }
        do {
            return Array(try JSONDecoder().decode([Entry].self, from: data).prefix(Self.cap))
        } catch {
            FernletAuditLog.log("healthkit.workout.retry.unreadable", context: ["errorType": "\(type(of: error))"])
            return []
        }
    }

    /// Whether workout `id` is waiting to be saved to Apple Health.
    func isWaiting(_ id: UUID) -> Bool { waiting.contains(id) }

    /// A save of `id` failed: it goes on the list, or counts one more failure if it is already there.
    func noteFailure(_ id: UUID, day: String, now: Date) {
        guard !day.isEmpty else { return }
        var list = entries
        if let index = list.firstIndex(where: { $0.id == id }) {
            list[index].failures += 1
        } else {
            list.append(Entry(id: id, day: day, firstFailedAt: now, failures: 1))
        }
        if list.count > Self.cap {
            FernletAuditLog.log("healthkit.workout.retry.dropped", context: ["reason": "cap"])
            list.removeFirst(list.count - Self.cap)
        }
        save(list)
    }

    /// Takes `id` off the list: Apple Health has it, or the workout is gone. No-op if absent.
    func remove(_ id: UUID) {
        let list = entries
        guard list.contains(where: { $0.id == id }) else { return }
        save(list.filter { $0.id != id })
    }

    /// Drops the workouts the give-up rule has reached, and says how many went.
    func giveUp(now: Date) -> Int {
        let list = entries
        let kept = list.filter { $0.failures < Self.giveUpFailures || now.timeIntervalSince($0.firstFailedAt) < Self.giveUpAge }
        guard kept.count != list.count else { return 0 }
        save(kept)
        return list.count - kept.count
    }

    /// Empties the list: workout sharing stopped, or "Delete everything". Removes the key outright.
    func clearAll() {
        defaults.removeObject(forKey: key)
        if !waiting.isEmpty { waiting = [] }
    }

    /// Starts a pass; false while one is running.
    func beginPass() -> Bool {
        guard !isPassRunning else { return false }
        isPassRunning = true
        return true
    }

    /// The pass is over.
    func endPass() { isPassRunning = false }

    /// Writes `list` (an empty one as no key at all) and refreshes ``waiting`` when it changed.
    private func save(_ list: [Entry]) {
        if list.isEmpty {
            defaults.removeObject(forKey: key)
        } else {
            do {
                defaults.set(try JSONEncoder().encode(list), forKey: key)
            } catch {
                FernletAuditLog.log("healthkit.workout.retry.unsaved", context: ["errorType": "\(type(of: error))"])
            }
        }
        let ids = Set(list.map(\.id))
        if ids != waiting { waiting = ids }
    }
}

extension FernletStore {
    /// Apple Health did not take workout `workoutID` (`WorkoutSyncContext`): it waits on the list.
    func noteWorkoutHealthSaveFailed(workoutID: UUID, date: String) {
        workoutHealthRetries.noteFailure(workoutID, day: date, now: .now)
    }

    /// Tries the waiting saves again, one pass at a time: at launch once the first screen is up, each time
    /// Fernlet comes back to the front, and after Health access may have changed (Settings closed, the
    /// first-workout ask answered). With workout sharing off, the list is emptied instead.
    func retryWorkoutHealthSaves() async {
        guard !workoutHealthRetries.waiting.isEmpty, workoutHealthRetries.beginPass() else { return }
        defer { workoutHealthRetries.endPass() }
        // No gateway to ask (a headless store): nothing is decided, the list waits.
        guard let shares = healthSyncCoordinator.sharesWorkoutsIfKnown else { return }
        guard shares else { return stopWorkoutHealthRetries() }
        for entry in workoutHealthRetries.entries.prefix(WorkoutHealthRetryList.maxPerPass) {
            guard await retryWorkoutHealthSave(entry) != .notShared else { return stopWorkoutHealthRetries() }
        }
        let gaveUp = workoutHealthRetries.giveUp(now: .now)
        if gaveUp > 0 {
            FernletAuditLog.log("healthkit.workout.retry.gaveUp", context: ["count": "\(gaveUp)"])
        }
    }

    /// Workout sharing with Apple Health stopped: nothing waits any more.
    func stopWorkoutHealthRetries() {
        guard !workoutHealthRetries.waiting.isEmpty else { return }
        FernletAuditLog.log("healthkit.workout.retry.cleared", context: ["reason": "notShared"])
        workoutHealthRetries.clearAll()
    }

    /// One retry, through the same one-write-at-a-time desk as a first save, so an edit made meanwhile is
    /// written after it. A workout gone from the log, imported from Apple Health, or already carrying its Apple
    /// Health id leaves the list without a save. Nil when nothing was tried.
    private func retryWorkoutHealthSave(_ entry: WorkoutHealthRetryList.Entry) async -> WorkoutHealthSave? {
        guard let row = loggedWorkout(id: entry.id, date: entry.day), !row.isHealthImported, row.healthKitUUID == nil else {
            workoutHealthRetries.remove(entry.id)
            return nil
        }
        // A write of it is under way: that one adds it back if it fails.
        guard workoutHealthWrites.begin(entry.id) else { return nil }
        workoutHealthWrites.forgetChange(entry.id)
        let outcome = await healthSyncCoordinator.retryWorkoutSaveInHealth(row, date: entry.day)
        await writeLaterChangesToHealth(entry.id, date: entry.day)
        return outcome
    }
}

/// "Apple Health: saving…" under a workout's name while its Apple Health save waits to be tried again
/// (approved 19 December; watch plan step 9, E and F).
struct WorkoutHealthSavingLine: View {
    /// The approved words.
    static let words: LocalizedStringResource = LocalizedStringResource(
        "Apple Health: saving…",
        comment: "Move, a logged workout: Apple Health has not taken the workout yet and Fernlet will try again."
    )
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Text(Self.words)
            .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.body)
            .foregroundStyle(look?.dim ?? Color.slate)
            .fernletWrappingText()
            .accessibilityIdentifier("workout.log.healthSaving")
    }
}
