//
//  WorkoutHealthWrites.swift
//  Fernlet
//
//  Keeps a logged workout's Apple Health copy equal to its row when the row is edited while a write is under
//  way (2026-12-19). The finish screen asks for a rating seconds after a workout is logged, often before its
//  first Apple Health save has landed, and one answer can follow another.
//

import Foundation
import DiaryStore
import FernletDomainModel
import HealthKitGateway

/// Which logged workouts are being written to Apple Health right now, and which changed meanwhile.
///
/// One write per workout at a time. An edit that arrives during one is only noted, and the writer goes round
/// again with the row as it then is, so the last edit is the one Apple Health ends with and no second copy is
/// left behind. In memory only: nothing here outlives the write.
@MainActor
final class WorkoutHealthWrites {
    /// Rounds one write may go at most (R2). Each is a round trip to Apple Health, so taps cannot reach it.
    static let maxRounds = 64
    /// Replaced Apple Health ids remembered at most (R3), newest last.
    static let maxReplaced = 64

    /// The workouts being written.
    private var running: Set<UUID> = []
    /// The workouts whose row changed and whose copy has not been written since.
    private var changed: Set<UUID> = []
    /// Apple Health ids taken off a row so its copy could be replaced.
    private var replaced: [UUID] = []
    /// The last id taken off each workout being written, until Apple Health deletes that copy.
    private var lastCopy: [UUID: UUID] = [:]

    /// Whether `id` is being written now.
    func isRunning(_ id: UUID) -> Bool { running.contains(id) }

    /// Starts a write for `id`; false when one is already under way.
    func begin(_ id: UUID) -> Bool { running.insert(id).inserted }

    /// Notes that `id`'s row changed, for the write under way or the one about to begin.
    func noteChange(_ id: UUID) { changed.insert(id) }

    /// Drops the note: what is about to be written already holds the change.
    func forgetChange(_ id: UUID) { changed.remove(id) }

    /// Whether `id` changed since it was last written; clears the note.
    func takeChange(_ id: UUID) -> Bool { changed.remove(id) != nil }

    /// The write for `id` is over.
    func end(_ id: UUID) {
        running.remove(id)
        changed.remove(id)
        lastCopy[id] = nil
    }

    /// `copy` was taken off `id`'s row: its Apple Health workout is about to be replaced.
    func retire(_ copy: UUID, of id: UUID) {
        lastCopy[id] = copy
        replaced.removeAll { $0 == copy }
        replaced.append(copy)
        if replaced.count > Self.maxReplaced { replaced.removeFirst(replaced.count - Self.maxReplaced) }
    }

    /// Whether `copy` is an Apple Health workout being replaced, or already gone. Its row must not take it
    /// back: the deletion Apple Health then reports would remove the row.
    func isRetired(_ copy: UUID) -> Bool { replaced.contains(copy) }

    /// The copy last taken off `id`'s row that Apple Health may still hold.
    func lastRetired(of id: UUID) -> UUID? { lastCopy[id] }

    /// Apple Health deleted `copy`, `id`'s old one. A newer one, taken off the row meanwhile, stays noted.
    func copyWasReplaced(_ copy: UUID?, of id: UUID) {
        if lastCopy[id] == copy { lastCopy[id] = nil }
    }

    /// Apple Health still holds `id`'s old copy after all: the id the row should carry again, if it had one.
    func reinstate(_ id: UUID) -> UUID? {
        guard let copy = lastCopy.removeValue(forKey: id) else { return nil }
        replaced.removeAll { $0 == copy }
        return copy
    }
}

extension FernletStore {
    /// Writes a workout just logged to Apple Health, once the first-workout question (if it is on screen) has
    /// been answered. The row is read when the write starts, so an edit made while it waited is in it.
    func writeNewWorkoutToHealth(_ workout: Workout, date: String) {
        let offer = offerWorkoutHealthAccessOnFirstUse()
        guard workoutHealthWrites.begin(workout.id) else {
            workoutHealthWrites.noteChange(workout.id)
            return
        }
        Task { [weak self] in
            await offer?.value
            await self?.saveNewWorkoutToHealth(workout, date: date)
        }
    }

    /// The first save of `workout`, then whatever changed while it was under way. A row removed meanwhile is
    /// still sent as logged; its tombstone has the copy deleted when it lands.
    private func saveNewWorkoutToHealth(_ workout: Workout, date: String) async {
        let row = loggedWorkout(id: workout.id, date: date)
        workoutHealthWrites.forgetChange(workout.id)
        await healthSyncCoordinator.saveWorkoutToHealthIfAuthorized(row ?? workout, date: date)
        await writeLaterChangesToHealth(workout.id, date: date)
    }

    /// Replaces the Apple Health copy of an edited row. `copy` is the id the edit took off the row.
    func rewriteWorkoutInHealth(_ id: UUID, date: String, replacing copy: UUID?) {
        if let copy { workoutHealthWrites.retire(copy, of: id) }
        workoutHealthWrites.noteChange(id)
        guard workoutHealthWrites.begin(id) else { return }
        Task { [weak self] in
            await self?.writeLaterChangesToHealth(id, date: date)
        }
    }

    /// Writes `id`'s row again for as long as it keeps changing, and ends the write. There is no await between
    /// the last look and the end, so no edit falls between them. Also ends a retry's write (`WorkoutHealthRetry.swift`).
    func writeLaterChangesToHealth(_ id: UUID, date: String) async {
        for _ in 0..<WorkoutHealthWrites.maxRounds {
            guard workoutHealthWrites.takeChange(id), let row = rowReadyToRewrite(id, date: date) else { break }
            let old = workoutHealthWrites.lastRetired(of: id)
            switch await healthSyncCoordinator.resyncWorkoutInHealth(row, date: date) {
            case .replaced:
                workoutHealthWrites.copyWasReplaced(old, of: id)
            case .leftAsItWas:
                if let copy = workoutHealthWrites.reinstate(id) {
                    setWorkoutHealthKitUUID(workoutID: id, hkUUID: copy, date: date)
                }
            }
        }
        workoutHealthWrites.end(id)
    }

    /// `id`'s row without its Apple Health id, so the deletion that follows cannot remove it. Nil when the row
    /// is gone, or came from Apple Health.
    private func rowReadyToRewrite(_ id: UUID, date: String) -> Workout? {
        guard var row = loggedWorkout(id: id, date: date), !row.isHealthImported else { return nil }
        guard let copy = row.healthKitUUID else { return row }
        row.healthKitUUID = nil
        row.healthKitAuthored = nil
        guard diary.updateWorkout(row, date: date) else { return nil }
        workoutHealthWrites.retire(copy, of: id)
        return row
    }

    /// The logged workout `id` on `date`.
    func loggedWorkout(id: UUID, date: String) -> Workout? {
        loadDay(for: date).workouts.first { $0.id == id }
    }
}
