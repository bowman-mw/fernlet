// WorkoutHealthRetryTests.swift
// FernletTests
//
// Apple Watch step 9, pick E (2026-12-20): a workout Apple Health did not take waits on a device-local list,
// is tried again, and is never saved twice. For every workout Fernlet saves, not only the watch's.

import Foundation
import HealthKit
import Testing
import FernletDomainModel
import HealthKitGateway
@testable import Fernlet

@MainActor
@Suite(.serialized) struct WorkoutHealthRetryTests {
    private func workout() -> Workout {
        Workout(name: "Easy run-walk", type: .run, exercises: "", rpe: nil, notes: "", duration: 29, intensity: .moderate)
    }

    private func row(_ store: FernletStore) throws -> Workout { try #require(store.day.workouts.first) }

    /// Waits for `condition`, a turn at a time; the caller's expectation says what did not happen.
    private func settle(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<500 {
            if condition() { return }
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// A workout logged while Apple Health refuses it: the store, and the workout's id.
    private func loggedWithAFailedSave(
        _ health: RetryHealth, defaults: UserDefaults = uniqueSensitiveVisibilityDefaults()
    ) async throws -> (FernletStore, UUID) {
        let store = makeTestStore(sensitiveVisibilityDefaults: defaults, healthKitService: health)
        let logged = workout()
        store.addWorkout(logged, date: store.todayKey)
        await settle { !store.workoutHealthWrites.isRunning(logged.id) }
        return (store, logged.id)
    }

    @Test func aFailedSaveWaitsOnTheListAndTheRowSaysSo() async throws {
        let health = RetryHealth()
        health.failsSaves = true
        let (store, id) = try await loggedWithAFailedSave(health)
        #expect(store.workoutHealthRetries.isWaiting(id))
        #expect(store.workoutHealthRetries.entries.first?.failures == 1)
        #expect(try row(store).healthKitUUID == nil)
        #expect(health.copies.isEmpty)
    }

    @Test func aRetryThatSucceedsClearsIt() async throws {
        let health = RetryHealth()
        health.failsSaves = true
        let (store, id) = try await loggedWithAFailedSave(health)
        health.failsSaves = false
        await store.retryWorkoutHealthSaves()
        #expect(!store.workoutHealthRetries.isWaiting(id))
        #expect(store.workoutHealthRetries.entries.isEmpty)
        #expect(health.copies.count == 1)
        #expect(try row(store).healthKitUUID == health.copies.keys.first)
    }

    @Test func aRetryThatFailsAgainCountsOneMoreFailure() async throws {
        let health = RetryHealth()
        health.failsSaves = true
        let (store, id) = try await loggedWithAFailedSave(health)
        await store.retryWorkoutHealthSaves()
        #expect(store.workoutHealthRetries.isWaiting(id))
        #expect(store.workoutHealthRetries.entries.first?.failures == 2)
    }

    /// The save reached Apple Health and still reported a failure: the retry finds Fernlet's copy and saves nothing.
    @Test func aSaveThatLandedIsNotSavedTwice() async throws {
        let health = RetryHealth()
        health.landsThenFails = true
        let (store, id) = try await loggedWithAFailedSave(health)
        #expect(store.workoutHealthRetries.isWaiting(id))
        #expect(health.copies.count == 1 && health.saves == 1)
        health.landsThenFails = false
        await store.retryWorkoutHealthSaves()
        #expect(health.saves == 1, "found in Apple Health, not sent again")
        #expect(health.copies.count == 1)
        #expect(try row(store).healthKitUUID == health.copies.keys.first)
        #expect(!store.workoutHealthRetries.isWaiting(id))
    }

    /// Apple Health could not be asked whether it has the workout: nothing is sent, and the try counts.
    @Test func whenAppleHealthCannotBeAskedNothingIsSent() async throws {
        let health = RetryHealth()
        health.failsSaves = true
        let (store, id) = try await loggedWithAFailedSave(health)
        health.failsSaves = false
        health.failsLookups = true
        await store.retryWorkoutHealthSaves()
        #expect(health.saves == 1)
        #expect(store.workoutHealthRetries.entries.first?.failures == 2)
        #expect(store.workoutHealthRetries.isWaiting(id))
    }

    @Test func aDeletedWorkoutLeavesTheList() async throws {
        let health = RetryHealth()
        health.failsSaves = true
        let (store, id) = try await loggedWithAFailedSave(health)
        #expect(store.removeWorkout(id: id, date: store.todayKey))
        #expect(!store.workoutHealthRetries.isWaiting(id))
    }

    /// A workout the log no longer has (deleted on another device) is dropped at the next try, unsent.
    @Test func aWorkoutGoneFromTheLogIsDroppedWithoutASave() async throws {
        let health = RetryHealth()
        let store = makeTestStore(healthKitService: health)
        let gone = UUID()
        store.noteWorkoutHealthSaveFailed(workoutID: gone, date: store.todayKey)
        #expect(store.workoutHealthRetries.isWaiting(gone))
        await store.retryWorkoutHealthSaves()
        #expect(!store.workoutHealthRetries.isWaiting(gone))
        #expect(health.saves == 0)
    }

    @Test func stoppingWorkoutSharingEmptiesTheList() async throws {
        let health = RetryHealth()
        health.failsSaves = true
        let (store, id) = try await loggedWithAFailedSave(health)
        health.sharing = false
        await store.retryWorkoutHealthSaves()
        #expect(!store.workoutHealthRetries.isWaiting(id))
        #expect(health.saves == 1)

        health.sharing = true
        store.noteWorkoutHealthSaveFailed(workoutID: id, date: store.todayKey)
        store.recordWorkoutHealthOfferResolvedBySettings()
        #expect(store.workoutHealthRetries.entries.isEmpty, "turned off in Settings")
    }

    /// A pass asked for while one is running does not start a second: one save, not two.
    @Test func onlyOnePassRunsAtATime() async throws {
        let health = RetryHealth()
        health.failsSaves = true
        let (store, id) = try await loggedWithAFailedSave(health)
        health.failsSaves = false
        health.holdsSaves = true
        let first = Task { await store.retryWorkoutHealthSaves() }
        await settle { health.waiting == 1 }
        #expect(health.waiting == 1)
        await store.retryWorkoutHealthSaves()
        health.release()
        await first.value
        #expect(health.saves == 2, "the first save, then one retry")
        #expect(health.copies.count == 1)
        #expect(!store.workoutHealthRetries.isWaiting(id))
    }

    @Test func theListSurvivesARelaunch() async throws {
        let defaults = uniqueSensitiveVisibilityDefaults()
        let health = RetryHealth()
        health.failsSaves = true
        let (store, id) = try await loggedWithAFailedSave(health, defaults: defaults)
        #expect(store.workoutHealthRetries.isWaiting(id))

        let relaunched = makeTestStore(sensitiveVisibilityDefaults: defaults, healthKitService: RetryHealth())
        #expect(relaunched.workoutHealthRetries.isWaiting(id))
        #expect(WorkoutHealthRetryList(defaults: defaults).entries.map(\.id) == [id])
    }

    @Test func theListIsCappedOldestFirst() throws {
        let defaults = uniqueSensitiveVisibilityDefaults()
        let list = WorkoutHealthRetryList(defaults: defaults)
        let first = UUID()
        list.noteFailure(first, day: "2026-12-21", now: .now)
        for _ in 0..<WorkoutHealthRetryList.cap { list.noteFailure(UUID(), day: "2026-12-21", now: .now) }
        #expect(list.entries.count == WorkoutHealthRetryList.cap)
        #expect(!list.isWaiting(first))
    }

    @Test func aWorkoutIsGivenUpOnlyAfterManyFailuresOverALongTime() throws {
        let list = WorkoutHealthRetryList(defaults: uniqueSensitiveVisibilityDefaults())
        let now = Date()
        let old = now.addingTimeInterval(-WorkoutHealthRetryList.giveUpAge - 60)
        let (stale, oldButFew, manyButRecent) = (UUID(), UUID(), UUID())
        for _ in 0..<WorkoutHealthRetryList.giveUpFailures { list.noteFailure(stale, day: "2026-11-01", now: old) }
        for _ in 0..<3 { list.noteFailure(oldButFew, day: "2026-11-01", now: old) }
        for _ in 0..<WorkoutHealthRetryList.giveUpFailures { list.noteFailure(manyButRecent, day: "2026-12-20", now: now) }
        #expect(list.giveUp(now: now) == 1)
        #expect(!list.isWaiting(stale))
        #expect(list.isWaiting(oldButFew) && list.isWaiting(manyButRecent))
    }

    @Test func clearAllRemovesTheKey() throws {
        let defaults = uniqueSensitiveVisibilityDefaults()
        let list = WorkoutHealthRetryList(defaults: defaults)
        list.noteFailure(UUID(), day: "2026-12-21", now: .now)
        #expect(defaults.object(forKey: "fernlet.workout.healthRetries") != nil)
        list.clearAll()
        #expect(defaults.object(forKey: "fernlet.workout.healthRetries") == nil)
        #expect(list.waiting.isEmpty)
    }

    @Test(arguments: ["es", "es-MX", "es-419"])
    func theRowsWordsAreTheApprovedOnes(language: String) throws {
        #expect(WorkoutHealthSavingLine.words.key == "Apple Health: saving…")
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let table = try #require(Bundle(path: path))
        #expect(table.localizedString(forKey: "Apple Health: saving…", value: "missing", table: nil) == "Salud: guardando…")
    }
}

/// An Apple Health that keeps Fernlet's copies, and can refuse a save, land one and still report a failure,
/// fail the lookup, or hold a save open.
@MainActor
final class RetryHealth: HealthKitServicing {
    /// What Health holds, by its own id.
    private(set) var copies: [UUID: Workout] = [:]
    private(set) var saves = 0
    var sharing = true
    var failsSaves = false
    var landsThenFails = false
    var failsLookups = false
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
        if failsSaves { throw CocoaError(.fileWriteNoPermission) }
        let id = UUID()
        copies[id] = workout
        if landsThenFails { throw CocoaError(.fileWriteUnknown) }
        return id
    }
    func authoredWorkoutSampleUUID(fernletWorkoutID: UUID) async throws -> UUID? {
        if failsLookups { throw CocoaError(.fileReadUnknown) }
        return copies.first { $0.value.id == fernletWorkoutID }?.key
    }
    func deleteWorkout(fernletWorkoutID: UUID) async throws -> Bool {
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
