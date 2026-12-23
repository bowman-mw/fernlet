// WorkoutHealthCopyTests.swift
// FernletTests
//
// Editing a logged workout must leave Apple Health with one copy of it, carrying the last edit, however the edit
// and the save fall together (2026-12-19: the finish screen asks for a rating seconds after the log).

import Foundation
import HealthKit
import Testing
import FernletDomainModel
import HealthKitGateway
@testable import Fernlet

@MainActor
@Suite(.serialized) struct WorkoutHealthCopyTests {
    private func workout() -> Workout {
        Workout(name: "Push", type: .upper, exercises: "Bench press - 3 x 8", rpe: nil, notes: "", duration: 40,
                loggedFromGuidedSession: true, intensity: .moderate)
    }

    private func row(_ store: FernletStore) throws -> Workout { try #require(store.day.workouts.first) }

    private func rate(_ effort: Int?, _ store: FernletStore) throws {
        var edited = try row(store)
        edited.effort = effort
        #expect(store.updateWorkout(edited, date: store.todayKey))
    }

    /// Waits for `condition`, a turn at a time; the caller's expectation says what did not happen.
    private func settle(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    private func logged(_ health: HealthCopies) async throws -> FernletStore {
        let store = makeTestStore(healthKitService: health)
        let workout = workout()
        store.addWorkout(workout, date: store.todayKey)
        await settle { store.day.workouts.first?.isHealthAuthored == true && !store.workoutHealthWrites.isRunning(workout.id) }
        #expect(try row(store).healthKitUUID == health.copies.keys.first)
        return store
    }

    /// One copy in Health, with `effort`, and the row points at it.
    private func expectOneCopy(_ health: HealthCopies, _ store: FernletStore, effort: Int?) async throws {
        let id = try row(store).id
        await settle { !store.workoutHealthWrites.isRunning(id) }
        #expect(health.copies.count == 1)
        #expect(health.copies.values.first?.effort == effort)
        #expect(try row(store).effort == effort)
        #expect(try row(store).healthKitUUID == health.copies.keys.first)
        #expect(try row(store).isHealthAuthored)
    }

    @Test func aRatingGivenWhileTheFirstSaveIsUnderWayReachesHealth() async throws {
        let health = HealthCopies()
        health.holdsSaves = true
        let store = makeTestStore(healthKitService: health)
        store.addWorkout(workout(), date: store.todayKey)
        await settle { health.waiting == 1 }
        #expect(health.waiting == 1)
        try rate(7, store)
        health.release()
        try await expectOneCopy(health, store, effort: 7)
    }

    @Test func aRatingGivenBeforeTheFirstSaveStartsIsInIt() async throws {
        let health = HealthCopies()
        let store = makeTestStore(healthKitService: health)
        store.addWorkout(workout(), date: store.todayKey)
        try rate(4, store)
        try await expectOneCopy(health, store, effort: 4)
        #expect(health.saves == 1, "nothing to replace")
    }

    @Test func quickTapsEndOnTheLastAnswer() async throws {
        let health = HealthCopies()
        let store = try await logged(health)
        health.holdsSaves = true
        try rate(3, store)
        try rate(5, store)
        await settle { health.waiting == 1 }
        #expect(health.waiting == 1)
        try rate(8, store)
        try rate(6, store)
        health.release()
        try await expectOneCopy(health, store, effort: 6)
    }

    @Test func clearingTheRatingClearsItInHealth() async throws {
        let health = HealthCopies()
        let store = try await logged(health)
        try rate(9, store)
        try rate(nil, store)
        try await expectOneCopy(health, store, effort: nil)
    }

    @Test func aDeleteThatFailsLeavesNoSecondCopyAndTheNextEditTriesAgain() async throws {
        let health = HealthCopies()
        let store = try await logged(health)
        health.failsDeletes = true
        try rate(7, store)
        let id = try row(store).id
        await settle { !store.workoutHealthWrites.isRunning(id) }
        #expect(health.copies.count == 1 && health.saves == 1)
        #expect(try row(store).effort == 7, "the log keeps the answer")
        #expect(try row(store).healthKitUUID == health.copies.keys.first)

        health.failsDeletes = false
        try rate(8, store)
        try await expectOneCopy(health, store, effort: 8)
    }

    @Test func withSharingOffTheOldCopyStays() async throws {
        let health = HealthCopies()
        let store = try await logged(health)
        health.sharing = false
        try rate(7, store)
        let id = try row(store).id
        await settle { !store.workoutHealthWrites.isRunning(id) }
        #expect(health.copies.count == 1 && health.deletes == 0)
        #expect(try row(store).healthKitUUID == health.copies.keys.first)
    }

    /// The observer can report the old copy after the edit took it off the row. Taking it back would let the
    /// deletion remove the row, and with it everything logged.
    @Test func theOldCopyNeitherComesBackNorTakesTheRowWithIt() async throws {
        let health = HealthCopies()
        let store = try await logged(health)
        let old = try #require(try row(store).healthKitUUID)
        health.holdsSaves = true
        try rate(7, store)
        let id = try row(store).id
        store.setWorkoutHealthKitUUID(workoutID: id, hkUUID: old, date: store.todayKey)
        #expect(try row(store).healthKitUUID == nil)
        await settle { health.waiting == 1 }
        store.setWorkoutHealthKitUUID(workoutID: id, hkUUID: old, date: store.todayKey)
        store.removeWorkoutByHealthKitUUID(old)
        #expect(store.day.workouts.count == 1)
        health.release()
        try await expectOneCopy(health, store, effort: 7)
    }

    /// Health holds no "How did it feel?", so the answer replaces nothing there.
    @Test func howCardioFeltRewritesNothingInHealth() async throws {
        let health = HealthCopies()
        let store = try await logged(health)
        var edited = try row(store)
        edited.cardioFeel = .tough
        #expect(store.updateWorkout(edited, date: store.todayKey))
        #expect(try row(store).cardioFeel == .tough)
        #expect(try row(store).isHealthAuthored)
        #expect(!store.workoutHealthWrites.isRunning(edited.id))
        #expect(health.saves == 1 && health.deletes == 0)
    }

    @Test func theListOfReplacedCopiesIsBounded() {
        let writes = WorkoutHealthWrites()
        let first = UUID()
        writes.retire(first, of: UUID())
        #expect(writes.isRetired(first))
        for _ in 0..<WorkoutHealthWrites.maxReplaced { writes.retire(UUID(), of: UUID()) }
        #expect(!writes.isRetired(first))
    }
}

/// An Apple Health that keeps its copies, and can hold a save open or refuse a delete.
@MainActor
final class HealthCopies: HealthKitServicing {
    /// What Health holds, by its own id.
    private(set) var copies: [UUID: Workout] = [:]
    private(set) var saves = 0
    private(set) var deletes = 0
    var sharing = true
    var failsDeletes = false
    /// Keeps each save open until ``release()``.
    var holdsSaves = false
    private var held: [CheckedContinuation<Void, Never>] = []
    /// Saves held open now.
    var waiting: Int { held.count }

    /// Lets every held save finish, and holds no more.
    func release() {
        holdsSaves = false
        let finishing = held
        held = []
        for save in finishing { save.resume() }
    }

    func saveWorkout(_ workout: Workout) async throws -> UUID {
        saves += 1
        if holdsSaves { await withCheckedContinuation { held.append($0) } }
        let id = UUID()
        copies[id] = workout
        return id
    }
    func deleteWorkout(fernletWorkoutID: UUID) async throws -> Bool {
        if failsDeletes { throw CocoaError(.featureUnsupported) }
        deletes += 1
        let before = copies.count
        copies = copies.filter { $0.value.id != fernletWorkoutID }
        return copies.count < before
    }
    func isWriteSharingEnabled(for capability: HealthCapability) -> Bool { sharing }
    func isCapabilityRequestedAndEnabled(_ capability: HealthCapability) -> Bool { sharing }

    func isHealthDataAvailable() -> Bool { true }
    func requestAuthorization(for capability: HealthCapability) async throws -> AuthorizationOutcome { AuthorizationOutcome(writeStatuses: [:]) }
    func currentAuthorizationSnapshot() -> AuthorizationSnapshot {
        AuthorizationSnapshot(isAvailable: true, writeStatuses: [HKObjectType.workoutType().identifier: .sharingAuthorized])
    }
    func startObserving(_ type: HKSampleType, handler: @escaping (HKAnchoredObjectQuery, [HKSample], [HKDeletedObject]) -> Void) async throws { }
    func startObservingWorkouts(handler: @escaping ([HKWorkout], [UUID]) -> Void) async throws { }
    func stopObservingWorkouts() { }
    func recentWorkouts(since anchorDate: Date) async throws -> [HKWorkout] { [] }
    func backfillWorkoutsFromHealth(referenceDate: Date) async throws -> [HKWorkout] { [] }
    func save(_ samples: [HKObject]) async throws { }
    func delete(_ samples: [HKSample]) async throws { }
    func statistics(for type: HKQuantityType, options: HKStatisticsOptions, interval: DateComponents, anchor: Date) async throws -> [HKStatistics] { [] }
    func requestBodyProfileAuthorization() async throws -> HealthBodyProfile { HealthBodyProfile() }
    func loadBodyProfile() async throws -> HealthBodyProfile { HealthBodyProfile() }
    func saveBodyProfileMeasurements(_ profile: UserNutritionProfile) async throws { }
    func loadLastNightSleepHours(referenceDate: Date) async throws -> Double? { nil }
    func loadDailyHealthContext(referenceDate: Date, capabilities: Set<HealthCapability>?) async throws -> HealthDailyContext { HealthDailyContext() }
    func disableIntegration() async throws { }
    func enableIntegration() async throws { }
    func openHealthPrivacySettings() async { }
}
