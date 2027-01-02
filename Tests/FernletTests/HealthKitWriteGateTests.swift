import Foundation
import HealthKit
import Testing
import FernletFoundation
import FernletDomainModel
import HealthKitGateway
import PrivateHealthStore
@testable import Fernlet

/// Pins the owner's rule of 2026-09-23 ("That shouldn't happen", DPA-118): with Fernlet's master
/// Health switch off, or the switch for THIS kind of data off, Fernlet writes nothing to Apple Health.
///
/// The defect it closes: `HealthKitService.saveWorkout` was gated on device availability alone and
/// its callers checked only HealthKit's share grant — which outlives Fernlet's own switches — so a
/// user who turned Fernlet's Health off kept having every logged workout written to Apple Health.
/// Four more writes checked the master switch but never their own capability's switch, and the
/// height/weight write bypassed both the gate and the test seam by calling the Health store directly.
///
/// Every write kind is driven through the REAL `HealthKitService` over a recording store seam, so the
/// assertion is on what reached the store — not on what a fake service chose to report. The source
/// scan at the bottom is the other half: it proves no write can reach HealthKit except through the two
/// gated doors this suite exercises.
@MainActor
struct HealthKitWriteGateTests {

    // MARK: - Every write kind, every closed switch

    /// One kind of write Fernlet makes into Apple Health, with the capability whose switch owns it.
    enum WriteKind: CaseIterable, CustomTestStringConvertible {
        case workout
        case heightAndWeight
        case mindfulSession
        case intimacy
        case cycle
        case genericSave

        var testDescription: String { "\(self)" }

        /// The capability switch this write must be refused behind.
        var capability: HealthCapability {
            switch self {
            case .workout: .workoutLogging
            case .heightAndWeight: .bodyProfile
            case .mindfulSession, .genericSave: .mindfulness
            case .intimacy: .intimateLogging
            case .cycle: .cycleTracking
            }
        }

        /// Performs the write through the service's public API — the same call the app makes.
        @MainActor
        func perform(on service: HealthKitService) async throws {
            let end = Date()
            let start = end.addingTimeInterval(-600)
            switch self {
            case .workout:
                _ = try await service.saveWorkout(WriteGateHarness.sampleWorkout)
            case .heightAndWeight:
                try await service.saveBodyProfileMeasurements(UserNutritionProfile(age: 30, weightPounds: 170, heightInches: 68, sex: .male))
            case .mindfulSession:
                try await service.saveMindfulSession(start: start, end: end)
            case .intimacy:
                try await service.saveIntimacyEvent(date: end, protectionUsed: nil, externalUUID: UUID())
            case .cycle:
                try await service.writeMirror(of: CycleRecord(event: UserLoggedCycleEvent(flowLevel: .medium)))
            case .genericSave:
                try await service.save([try WriteGateHarness.mindfulSample(start: start, end: end)])
            }
        }
    }

    /// Which of the two switches is off.
    enum ClosedSwitch: CaseIterable, CustomTestStringConvertible {
        /// The master "Share with Health" switch (this kind's own switch left ON).
        case master
        /// This kind's own switch (the master left ON).
        case capability

        var testDescription: String { "\(self)" }
    }

    @Test(arguments: WriteKind.allCases, ClosedSwitch.allCases)
    func aClosedSwitchWritesNothing(kind: WriteKind, closed: ClosedSwitch) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(
            masterEnabled: closed != .master,
            enabledCapabilities: closed == .capability ? [] : [kind.capability]
        )
        defer { harness.cleanup() }

        let error = await #expect(throws: HealthKitServiceError.self) {
            try await kind.perform(on: harness.service)
        }

        #expect(error.map(Self.isSharingTurnedOff) == true, "the refusal must say sharing is off, not that Health is missing")
        #expect(harness.controller.writeCount == 0, "nothing may reach the Health store with a switch off")
    }

    /// The positive control: with both switches on (and the share grant in place) every kind DOES
    /// write — otherwise the refusals above could be the write path simply being broken.
    ///
    /// The one test here that REQUIRES a Health store rather than skipping without one: every other
    /// test returns early on a host without Health, so without this they would all pass vacuously.
    @Test(arguments: WriteKind.allCases)
    func bothSwitchesOnWrites(kind: WriteKind) async throws {
        try #require(HKHealthStore.isHealthDataAvailable(), "this host has no Health store, so the whole suite proves nothing")
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: [kind.capability])
        defer { harness.cleanup() }
        // The cycle mirror also asks Apple Health's own share grant (I1); granting every type is the
        // "share grant in place" this control promises, and only ever allows.
        harness.controller.grantAllShareTypes()

        try await kind.perform(on: harness.service)

        #expect(harness.controller.writeCount == 1)
    }

    /// Turning on a DIFFERENT kind never opens this one — the switch is per kind, not "any".
    @Test(arguments: WriteKind.allCases)
    func anotherKindsSwitchDoesNotOpenThisOne(kind: WriteKind) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let others = Set(HealthCapability.allCases).subtracting([kind.capability])
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: others)
        defer { harness.cleanup() }

        await #expect(throws: HealthKitServiceError.self) {
            try await kind.perform(on: harness.service)
        }
        #expect(harness.controller.writeCount == 0)
    }

    // MARK: - The generic door

    /// A batch mixing a kind that is shared with one that is not is refused WHOLE — never a partial
    /// write of the allowed half.
    @Test func aMixedBatchIsRefusedWhole() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: [.mindfulness])
        defer { harness.cleanup() }
        let now = Date()
        let height = HKQuantitySample(
            type: try HealthKitService.quantityType(.height),
            quantity: HKQuantity(unit: .inch(), doubleValue: 68),
            start: now,
            end: now
        )

        await #expect(throws: HealthKitServiceError.self) {
            try await harness.service.save([try WriteGateHarness.mindfulSample(start: now.addingTimeInterval(-60), end: now), height])
        }
        #expect(harness.controller.writeCount == 0)
    }

    /// A type Fernlet never asks to share (steps are only ever READ) has no switch that could have
    /// allowed it, so the generic door refuses it even with every switch on.
    @Test func aTypeFernletNeverSharesIsRefused() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: Set(HealthCapability.allCases))
        defer { harness.cleanup() }
        let now = Date()
        let steps = HKQuantitySample(
            type: try HealthKitService.quantityType(.stepCount),
            quantity: HKQuantity(unit: .count(), doubleValue: 100),
            start: now.addingTimeInterval(-60),
            end: now
        )

        await #expect(throws: HealthKitServiceError.self) {
            try await harness.service.save([steps])
        }
        #expect(harness.controller.writeCount == 0)
    }

    /// The gate's type→capability map, derived from the share sets: every share type maps back to
    /// exactly the capability that asks to share it, and the two read-only capabilities own none.
    @Test func everyShareTypeHasExactlyOneOwningCapability() throws {
        for capability in HealthCapability.allCases {
            let identifiers = HealthAuthorizationPresentation.writeTypeIdentifiers(for: capability)
            for identifier in identifiers {
                let type = try #require(Self.sampleType(identifier))
                #expect(HealthKitService.writeCapability(for: type) == capability, "\(identifier)")
            }
        }
        #expect(HealthKitService.writeCapability(for: HKObjectType.workoutType()) == .workoutLogging)
        #expect(HealthKitService.writesSamplesToHealth(.bodyContext) == false)
        #expect(HealthKitService.writesSamplesToHealth(.activityContext) == false)
        let readOnly = try HealthKitService.quantityType(.stepCount)
        #expect(HealthKitService.writeCapability(for: readOnly) == nil)
    }

    // MARK: - Removal is deliberately not switch-gated (decision 2026-09-23)

    /// Removing samples Fernlet wrote — a cycle day the user deleted — works with sharing OFF: a delete
    /// puts nothing into Health, HealthKit only lets Fernlet delete its own samples, and "sharing off"
    /// must not strand them. If this ever flips, `PeriodTrackerStore.deleteDay` stops removing
    /// Fernlet's copies for a user who turned sharing off, and the decision needs revisiting on purpose.
    @Test func removingFernletsOwnSamplesIsNotSwitchGated() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: false, enabledCapabilities: [])
        defer { harness.cleanup() }
        let now = Date()

        try await harness.service.delete([try WriteGateHarness.mindfulSample(start: now.addingTimeInterval(-60), end: now)])

        #expect(harness.controller.deleteCallCount == 1)
        #expect(harness.controller.writeCount == 0)
    }

    /// I1 (period-data design 2026-09-30, §7.1): the cycle MIRROR is refused exactly when a write
    /// would be — Fernlet's switches first, then Apple Health's own share grant for every type the
    /// record writes — and a record with no clinical field writes nothing and never throws, sharing or
    /// not. `PeriodTrackerStore` calls it only after the record is sealed.
    @Test func theCycleMirrorIsRefusedByTheSwitchesAndByHealthsOwnGrant() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: [])
        defer { harness.cleanup() }
        let flow = CycleRecord(event: UserLoggedCycleEvent(flowLevel: .light))

        await #expect(throws: HealthKitServiceError.self) { try await harness.service.writeMirror(of: flow) }
        try await harness.service.writeMirror(of: CycleRecord(event: UserLoggedCycleEvent(note: "a note only")))
        harness.enable(.cycleTracking)
        await #expect(throws: HKError.self, "Fernlet's switches are on, but Health never granted the type") {
            try await harness.service.writeMirror(of: flow)
        }
        #expect(harness.controller.writeCount == 0, "nothing reached Health before the grant")
        harness.controller.grantAllShareTypes()
        try await harness.service.writeMirror(of: flow)
        #expect(harness.controller.writeCount == 1)
    }

    /// The mirror's own delete is ungated and counts what it removed: with every switch off it still
    /// reaches the store, own source only, once per cycle kind, and returns HealthKit's count — the
    /// number an edit's "removed Fernlet's older copy" sentence is conditioned on (§6.3, R2-F11). A
    /// kind never granted counts 0 instead of failing the delete.
    @Test func theMirrorDeleteIsUngatedAndCounts() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: false, enabledCapabilities: [])
        defer { harness.cleanup() }
        harness.controller.deleteObjectsCount = 1

        #expect(try await harness.service.deleteMirror(recordID: UUID()) == CycleMirrorDeletion(deletedCount: 5), "five cycle kinds, one sample each")
        #expect(harness.controller.deletedObjectTypes.count == 5)
        #expect(harness.controller.writeCount == 0)

        harness.controller.deleteObjectsError = HKError(.errorAuthorizationNotDetermined)
        #expect(try await harness.service.deleteMirror(recordID: UUID()) == CycleMirrorDeletion(), "a never-granted kind left nothing behind")
    }

    /// Review round 1, R2: a kind whose share access Apple Health DENIES is reported, not thrown —
    /// HealthKit says "denied" both for access never granted (nothing of Fernlet's there) and for
    /// access taken away after a copy was written, so the store weighs it against the record. Every
    /// other kind is still deleted and counted (one refused kind never strands the rest), and an
    /// unexpected failure is still thrown, after every kind was attempted.
    @Test func theMirrorDeleteReportsRefusedKindsAndThrowsOnlyOtherFailures() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: false, enabledCapabilities: [])
        defer { harness.cleanup() }
        harness.controller.deleteObjectsCount = 1

        harness.controller.deleteObjectsError = HKError(.errorAuthorizationDenied)
        #expect(try await harness.service.deleteMirror(recordID: UUID())
                == CycleMirrorDeletion(deletedCount: 0, refusedKinds: Set(CycleMirrorSampleKind.allCases)),
                "Don't Allow on every cycle kind: refused, not thrown")

        harness.controller.deleteObjectsError = nil
        harness.controller.deleteObjectsErrorByType = [
            HKQuantityTypeIdentifier.basalBodyTemperature.rawValue: HKError(.errorAuthorizationDenied)
        ]
        let partial = try await harness.service.deleteMirror(recordID: UUID())
        #expect(partial == CycleMirrorDeletion(deletedCount: 4, refusedKinds: [.basalBodyTemperature]))

        harness.controller.deleteObjectsErrorByType = [
            HKCategoryTypeIdentifier.menstrualFlow.rawValue: HKError(.errorDatabaseInaccessible)
        ]
        let attemptedBefore = harness.controller.deletedObjectTypes.count
        await #expect(throws: HKError.self) { _ = try await harness.service.deleteMirror(recordID: UUID()) }
        #expect(harness.controller.deletedObjectTypes.count - attemptedBefore == 4, "the four other kinds were still deleted")
    }

    /// The store's kind vocabulary and the gateway's sample builder agree, kind by kind: a block that
    /// sets one field is mirrored as exactly one sample, of exactly the type that kind maps to — so a
    /// refusal the gateway reports for a kind names the samples the record's copy really holds (R2).
    @Test func eachMirrorKindIsTheSampleTypeTheBuilderWrites() throws {
        let now = Date()
        let oneFieldEach: [(CycleMirrorSampleKind, CycleClinicalFields)] = [
            (.menstrualFlow, CycleClinicalFields(flowLevel: .light, isCycleStart: true, updatedAt: now)),
            (.basalBodyTemperature, CycleClinicalFields(basalBodyTemperature: 97.9, updatedAt: now)),
            (.cervicalMucusQuality, CycleClinicalFields(cervicalMucusQuality: .creamy, updatedAt: now)),
            (.ovulationTestResult, CycleClinicalFields(ovulationTestResult: .positive, updatedAt: now)),
            (.intermenstrualBleeding, CycleClinicalFields(hasIntermenstrualBleeding: true, updatedAt: now))
        ]
        #expect(Set(oneFieldEach.map(\.0)) == Set(CycleMirrorSampleKind.allCases), "a kind is missing from this pin")
        for (kind, clinical) in oneFieldEach {
            var record = CycleRecord(event: UserLoggedCycleEvent(flowLevel: .light), now: now)
            record.clinical = clinical
            let samples = try HealthKitService.periodSamples(for: record)
            let expectedType = try HealthKitService.periodSampleType(for: kind)
            #expect(samples.count == 1, "\(kind)")
            #expect(samples.first?.sampleType == expectedType, "\(kind)")
            #expect(CycleMirrorSampleKind.kinds(writtenFor: clinical) == [kind], "\(kind)")
        }
        var unknown = CycleRecord(event: UserLoggedCycleEvent(note: "note only"), now: now)
        unknown.clinical = nil
        #expect(CycleMirrorSampleKind.possibleCopyKinds(of: unknown) == Set(CycleMirrorSampleKind.allCases),
                "an unknown block's pre-cutover samples could be of any kind")
    }

    /// Every mirror sample carries the record id twice — `HKMetadataKeyExternalUUID` and the frozen
    /// `FernletCycleRecordID` that tells a post-cutover mirror from a pre-cutover sample — and the
    /// temperature in the unit it was entered in.
    @Test func mirrorSamplesCarryTheRecordIDAndTheMarker() throws {
        let record = CycleRecord(event: UserLoggedCycleEvent(
            flowLevel: .medium, basalBodyTemperature: 36.6, temperatureUnit: .celsius, isCycleStart: true
        ))
        let samples = try HealthKitService.periodSamples(for: record)

        #expect(samples.count == 2)
        for sample in samples {
            #expect(sample.metadata?[HKMetadataKeyExternalUUID] as? String == record.id.uuidString)
            #expect(sample.metadata?[FernletCycleRecordMirror.recordIDKey] as? String == record.id.uuidString)
        }
        let temperature = try #require(samples.compactMap { $0 as? HKQuantitySample }.first)
        #expect(abs(temperature.quantity.doubleValue(for: .degreeCelsius()) - 36.6) < 0.001)
        #expect(try HealthKitService.periodSamples(for: CycleRecord(event: UserLoggedCycleEvent(note: "n"))).isEmpty)
    }

    // MARK: - The callers' quiet checks

    /// DPA-118 end to end: HealthKit's workout share grant is still in place (it outlives Fernlet's
    /// switches), Fernlet's Health is off, the user logs a workout — nothing reaches Health.
    @Test func loggingAWorkoutWithFernletsHealthOffWritesNothing() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: false, enabledCapabilities: [.workoutLogging])
        defer { harness.cleanup() }
        harness.controller.grantAllShareTypes()
        let store = makeTestStore(healthKitService: harness.service)

        store.addWorkout(WriteGateHarness.sampleWorkout)
        await Self.settle()

        #expect(harness.controller.savedWorkoutCount == 0)
        #expect(store.day.workouts.count == 1, "the workout is still logged — only Health is left alone")
        #expect(store.day.workouts.first?.healthKitUUID == nil)
    }

    /// The same log with Fernlet's Health on reaches Health and stamps the row — the control that
    /// makes the refusal above meaningful.
    @Test func loggingAWorkoutWithFernletsHealthOnWritesOnce() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: [.workoutLogging])
        defer { harness.cleanup() }
        harness.controller.grantAllShareTypes()
        let store = makeTestStore(healthKitService: harness.service)

        store.addWorkout(WriteGateHarness.sampleWorkout)
        await Self.settle { store.day.workouts.first?.healthKitUUID != nil }

        #expect(harness.controller.savedWorkoutCount == 1)
        #expect(store.day.workouts.first?.healthKitUUID == harness.controller.lastSavedWorkoutUUID)
    }

    /// A row's meters go to Apple Health's own rowing distance, never to walking and running. Until that
    /// type is granted (not asked yet, or turned down) the row is still saved, without its distance:
    /// HealthKit would refuse the whole workout over one ungranted sample.
    @Test(arguments: [HKAuthorizationStatus.sharingAuthorized, .sharingDenied, .notDetermined])
    func aRowWritesRowingDistanceOnlyWhenHealthGrantsIt(_ rowing: HKAuthorizationStatus) async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: [.workoutLogging])
        defer { harness.cleanup() }
        harness.controller.grantAllShareTypes()
        let distance = HKQuantityTypeIdentifier.distanceRowing.rawValue
        harness.controller.statuses[distance] = rowing
        var row = WriteGateHarness.sampleWorkout
        row.activityType = .rowing

        _ = try await harness.service.saveWorkout(row)

        let energy = HKQuantityTypeIdentifier.activeEnergyBurned.rawValue
        #expect(harness.controller.savedWorkoutCount == 1)
        #expect(harness.controller.lastSavedWorkoutSampleTypes == (rowing == .sharingAuthorized ? [energy, distance] : [energy]))
    }

    /// A workout's 1 to 10 rating goes to Apple Health only where the person granted it. Without that
    /// (not asked yet, or turned down) the workout is still saved, with no rating.
    @Test(arguments: [HKAuthorizationStatus.sharingAuthorized, .sharingDenied, .notDetermined])
    func effortIsWrittenOnlyWhenHealthGrantsIt(_ granted: HKAuthorizationStatus) async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: [.workoutLogging])
        defer { harness.cleanup() }
        harness.controller.grantAllShareTypes()
        harness.controller.statuses[HKQuantityTypeIdentifier.workoutEffortScore.rawValue] = granted
        var rated = WriteGateHarness.sampleWorkout
        rated.effort = 7

        _ = try await harness.service.saveWorkout(rated)

        let record = try #require(harness.controller.lastSavedWorkout)
        #expect(harness.controller.savedWorkoutCount == 1)
        #expect(record.effort?.quantity.doubleValue(for: .appleEffortScore()) == (granted == .sharingAuthorized ? 7 : nil))
    }

    /// An edit is delete-then-save. With workout sharing off the re-sync does NEITHER half: the save
    /// would be refused, and the delete alone would turn an edit into removing the workout from Health.
    @Test func editResyncWithSharingOffTouchesNothing() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: false, enabledCapabilities: [.workoutLogging])
        defer { harness.cleanup() }
        harness.controller.grantAllShareTypes()
        let context = SilentWorkoutSyncContext()
        let sync = WorkoutHealthKitSync(context: context, service: harness.service, ownBundleID: "fernlet.tests")

        // In a task, bounded: the recording seam never answers a query, so a regressed re-sync that
        // starts the delete's lookup would otherwise hang this test instead of failing it.
        // Cancelling unwinds that lookup (the one-shot query bridge honours cancellation).
        let resync = Task { await sync.resyncAuthoredWorkoutInHealth(WriteGateHarness.sampleWorkout, date: "2026-09-23") }
        await Self.settle()
        let lookupsStarted = harness.controller.executedQueries.count
        resync.cancel()
        #expect(await resync.value == .leftAsItWas)

        #expect(lookupsStarted == 0, "the delete's lookup must not even run")
        #expect(harness.controller.deleteCallCount == 0)
        #expect(harness.controller.savedWorkoutCount == 0)
    }

    /// Settings' height/weight Stepper writes back to Health on every edit; with body-measurement
    /// sharing off it must stay silent — no write, and no error sentence on every tick.
    @Test func bodyMeasurementWriteBackWithSharingOffIsSilent() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: [])
        defer { harness.cleanup() }
        harness.controller.grantAllShareTypes()
        let viewModel = HealthKitAuthorizationViewModel(
            service: harness.service,
            ledgerKeychainService: harness.serviceID,
            ledgerDefaults: harness.ledgerDefaults
        )

        await viewModel.syncBodyProfileMeasurements(UserNutritionProfile(age: 30, weightPounds: 170, heightInches: 68, sex: .male))

        #expect(harness.controller.writeCount == 0)
        #expect(viewModel.statusMessage.isEmpty)
    }

    // MARK: - Asking in context opens the switch the gate now reads

    /// The period sheet's own prompt used to leave cycle sharing's Fernlet switch off — harmless
    /// while writes ignored that switch, fatal to every period log once they do. Allowing the
    /// prompt now opens the switch (and records the ask), so the next log goes through.
    @Test func allowingTheContextualCyclePromptOpensItsSwitch() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: [])
        defer { harness.cleanup() }
        harness.controller.promptAnswer = .sharingAuthorized
        let viewModel = harness.authorizationViewModel()

        await HealthAccessGrant.requestInContext(.cycleTracking, source: "test", authorization: viewModel, preferences: harness.preferences)

        #expect(harness.preferences.preferences.healthKitCapabilityEnabled[HealthCapability.cycleTracking.rawValue] == true)
        #expect(viewModel.hasRequested(.cycleTracking))
        try await harness.service.writeMirror(of: CycleRecord(event: UserLoggedCycleEvent(flowLevel: .light)))
        #expect(harness.controller.writeCount == 1)
    }

    /// Declining puts the switch back, so Settings never shows "Shared" for a kind the user just
    /// said no to — and the log that follows is refused by Fernlet, never sent to be refused by iOS.
    @Test func decliningTheContextualPromptLeavesTheSwitchOff() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: true, enabledCapabilities: [])
        defer { harness.cleanup() }
        harness.controller.promptAnswer = .sharingDenied
        let viewModel = harness.authorizationViewModel()

        await HealthAccessGrant.requestInContext(.cycleTracking, source: "test", authorization: viewModel, preferences: harness.preferences)

        #expect(harness.preferences.preferences.healthKitCapabilityEnabled[HealthCapability.cycleTracking.rawValue] == false)
        #expect(harness.service.isWriteSharingEnabled(for: .cycleTracking) == false)
    }

    /// With Fernlet's Health switched off the contextual ask does nothing at all — no prompt, no
    /// switch. Only the user (or the first-workout offer) turns the master on.
    @Test func theContextualAskNeverRunsWithHealthOff() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let harness = WriteGateHarness(masterEnabled: false, enabledCapabilities: [])
        defer { harness.cleanup() }
        harness.controller.promptAnswer = .sharingAuthorized
        let viewModel = harness.authorizationViewModel()

        await HealthAccessGrant.requestInContext(.cycleTracking, source: "test", authorization: viewModel, preferences: harness.preferences)

        #expect(harness.controller.authorizationRequests.isEmpty)
        #expect(harness.preferences.preferences.healthKitCapabilityEnabled[HealthCapability.cycleTracking.rawValue] == false)
    }

    // MARK: - The only doors (source scan)

    /// The structural half: HealthKit is written through exactly two doors, both gated. No shipping
    /// file outside the gateway touches `HKHealthStore` or builds a workout; inside it, the raw Health
    /// store is only ever asked for the two characteristic READS, the builder lives only in the store
    /// seam, and each seam write is called from exactly one place — which calls the gate first.
    @Test func healthKitIsWrittenOnlyThroughTheGatedDoors() throws {
        let serviceSource = try Self.source("FernletKit/Sources/HealthKitGateway/HealthKitService.swift")
        let service = try #require(Self.body(of: "public final class HealthKitService", in: serviceSource))

        #expect(Self.occurrences(of: "HKWorkoutBuilder(", in: service) == 0)
        let rawStoreUses = Self.lines(containing: "healthStore.", in: service)
        #expect(rawStoreUses.allSatisfy { $0.contains("dateOfBirthComponents") || $0.contains("biologicalSex") },
                "the Health store may only be READ directly: \(rawStoreUses)")

        #expect(Self.occurrences(of: "storeController.save(", in: serviceSource) == 1)
        let saveBody = try #require(Self.body(of: "public func save(_ samples: [HKObject])", in: serviceSource))
        #expect(saveBody.contains("storeController.save("))
        #expect(saveBody.contains("requireWriteSharing("))

        #expect(Self.occurrences(of: "storeController.saveWorkout(", in: serviceSource) == 1)
        let workoutBody = try #require(Self.body(of: "public func saveWorkout(_ workout: Workout)", in: serviceSource))
        #expect(workoutBody.contains("storeController.saveWorkout("))
        #expect(workoutBody.contains("requireWriteSharing(.workoutLogging)"))

        // The one `finishWorkout` is the gated store seam's: a live session's builder is always discarded,
        // because the guided run's own log is the one workout Fernlet writes.
        let serviceCode = Self.strippingLineComments(serviceSource)
        #expect(Self.occurrences(of: "HKLiveWorkoutBuilder", in: serviceCode) > 0, "the scan no longer finds the live builder it guards")
        #expect(Self.occurrences(of: "finishWorkout(", in: serviceCode) == 1)
        // The Apple Watch app's session is the one named exception (`theWatchRunsOneSessionAndWritesNothing`).
        let elsewhere = try Self.shippingSwiftFiles().filter {
            $0 != "FernletKit/Sources/HealthKitGateway/HealthKitService.swift" && $0 != Self.watchSessionPath
        }
        for path in elsewhere {
            let code = Self.strippingLineComments(try Self.source(path))
            #expect(!code.contains("HKHealthStore"), "\(path) reaches HealthKit past the gateway")
            #expect(!code.contains("HKWorkoutBuilder"), "\(path) builds a workout past the gateway")
            // A live session's builder can save a workout too (`finishWorkout`), so it has one home as well.
            #expect(!code.contains("HKLiveWorkoutBuilder"), "\(path) runs a live workout builder past the gateway")
            #expect(!code.contains("HKWorkoutSession("), "\(path) starts a workout session past the gateway")
        }
    }

    /// Roadmap N118: the iPhone's session has two claims, and the one that only keeps the app running
    /// (so the workout card can alert at a rest's end) reads and saves nothing. So: the class makes one
    /// session in one place; its data source starts with everything off; heart rate is turned on in one
    /// place only, and only under the heart-rate claim; the keep-awake claim is gated on workout sharing
    /// like the other and never touches collection; and every end discards the builder's workout.
    @Test func thePhoneSessionKeepsAwakeWithoutReadingOrSaving() throws {
        let service = Self.strippingLineComments(try Self.source("FernletKit/Sources/HealthKitGateway/HealthKitService.swift"))
        let phone = try #require(Self.body(of: "public final class HealthKitLiveHeartRateSource", in: service))
        #expect(Self.occurrences(of: "HKWorkoutSession(", in: phone) == 1, "one session, made in one place")
        for forbidden in ["finishWorkout", "endCollection", ".save(", "saveWorkout", "HKWorkoutBuilder(", "addMetadata"] {
            #expect(!phone.contains(forbidden), "the iPhone's session must write nothing: found \(forbidden)")
        }
        let ends = Self.occurrences(of: ".end()", in: phone)
        #expect(ends == 2, "the session's end and the left-over one's")
        #expect(Self.occurrences(of: "discardWorkout()", in: phone) == ends)

        let quiet = try #require(Self.body(of: "private static func quietSource(", in: phone))
        #expect(quiet.contains("disableCollection(for: type)") && !quiet.contains("enableCollection"))
        #expect(Self.occurrences(of: "enableCollection(", in: phone) == 1, "heart rate, in one place")
        let apply = try #require(Self.body(of: "private func applyCollection()", in: phone))
        #expect(apply.contains("let wanted = heartRate != nil") && apply.contains("enableCollection(for: type"))
        #expect(apply.contains("HKQuantityType(.heartRate)"))

        let keepAwake = try #require(Self.body(of: "public func keepAwake(", in: phone))
        #expect(keepAwake.contains("Self.workoutSharingAllowed()"))
        for forbidden in ["enableCollection", "heartRate =", "onReading"] {
            #expect(!keepAwake.contains(forbidden), "the keep-awake claim must read nothing: found \(forbidden)")
        }
        let start = try #require(Self.body(of: "public func start(", in: phone))
        #expect(start.contains("Self.workoutSharingAllowed()"))

        // The app's half holds no HealthKit at all: it asks the gateway through a two-call seam.
        let app = Self.strippingLineComments(try Self.source("App/Fernlet/GuidedRestAlerts.swift"))
        for forbidden in ["import HealthKit\n", "HKWorkout", "HKHealthStore", "HKLive"] {
            #expect(!app.contains(forbidden), "GuidedRestAlerts.swift reaches HealthKit past the gateway: \(forbidden)")
        }
    }

    /// The Apple Watch app's one file that speaks HealthKit.
    private static let watchSessionPath = "App/FernletWatch/WatchWorkoutSession.swift"

    /// The watch plan's rule, step 8: the watch runs one workout session at a time and writes nothing. The session keeps
    /// the app running with the wrist down; the iPhone saves the one workout. So the watch's file makes one session,
    /// ends it and discards its builder's workout on every end path (the one it ends and one an earlier launch left),
    /// never finishes or saves anything, asks to share nothing but the workout type a session needs, and collects heart
    /// rate alone. The iPhone's mirror of it only reads.
    @Test func theWatchRunsOneSessionAndWritesNothing() throws {
        let code = Self.strippingLineComments(try Self.source(Self.watchSessionPath))
        #expect(Self.occurrences(of: "HKWorkoutSession(", in: code) == 1, "one session, made in one place")
        #expect(Self.occurrences(of: "HKHealthStore()", in: code) == 1)
        for forbidden in ["finishWorkout", "endCollection", ".save(", "saveWorkout", "HKWorkoutBuilder(", "HKQuantitySample(",
                          "HKCategorySample(", ".add(", "addMetadata", "addWorkoutEvents", ".delete("] {
            #expect(!code.contains(forbidden), "the watch's session must write nothing: found \(forbidden)")
        }
        // Every end discards: each `.end()` of a session is followed by its builder's discard.
        let ends = Self.occurrences(of: ".end()", in: code)
        #expect(ends == 2, "the session's end and the left-behind one's")
        #expect(Self.occurrences(of: "discardWorkout()", in: code) == ends)
        let endBody = try #require(Self.body(of: "func end()", in: code))
        #expect(endBody.contains("session.end()") && endBody.contains("discardWorkout()"))
        let retire = try #require(Self.body(of: "func retireRecoveredSession()", in: code))
        #expect(retire.contains("recovered.end()") && retire.contains("discardWorkout()"))
        // The one ask: share the workout type, read heart rate.
        #expect(Self.occurrences(of: "requestAuthorization(", in: code) == 1)
        #expect(code.contains("requestAuthorization(toShare: [workouts], read: read)"))
        #expect(code.contains("let workouts = HKObjectType.workoutType()"))
        #expect(code.contains("readingHeartRate ? [HKQuantityType(.heartRate)] : []"))
        // The data source starts from nothing and adds heart rate alone.
        let source = try #require(Self.body(of: "private static func dataSource(", in: code))
        #expect(source.contains("disableCollection(for: type)"))
        #expect(Self.occurrences(of: "enableCollection(", in: code) == 2, "heart rate, at start or when turned on")
        #expect(Self.occurrences(of: "enableCollection(for: HKQuantityType(.heartRate)", in: code) == 1)
        #expect(Self.occurrences(of: "enableCollection(for: heartRate", in: code) == 1)

        // The iPhone's mirror never ends, discards or finishes the watch's session, and makes none of its own.
        let service = Self.strippingLineComments(try Self.source("FernletKit/Sources/HealthKitGateway/HealthKitService.swift"))
        let mirror = try #require(Self.body(of: "public final class MirroredLiveHeartRateSource", in: service))
        for forbidden in [".end()", "discardWorkout", "finishWorkout", "HKWorkoutSession(", "stopActivity", "pause()", "resume()"] {
            #expect(!mirror.contains(forbidden), "the iPhone's mirror must only read: found \(forbidden)")
        }
        #expect(mirror.contains("workoutSessionMirroringStartHandler"))
    }

    // MARK: - Helpers

    private static func isSharingTurnedOff(_ error: HealthKitServiceError) -> Bool {
        if case .sharingTurnedOff = error { return true }
        return false
    }

    private static func sampleType(_ identifier: String) -> HKSampleType? {
        if let quantity = HKQuantityType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: identifier)) {
            return quantity
        }
        return HKCategoryType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: identifier))
    }

    /// Lets the store's detached Health tasks run; stops early once `until` holds.
    private static func settle(until: @MainActor () -> Bool = { false }) async {
        for _ in 0..<40 {
            if until() { return }
            await Task.yield()
            do {
                try await Task.sleep(for: .milliseconds(10))
            } catch {
                return
            }
        }
    }

    /// The repository root, derived from this file's path (`Tests/FernletTests/<this>`).
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private static func source(_ relativePath: String) throws -> String {
        try String(contentsOf: repositoryRoot.appendingPathComponent(relativePath), encoding: .utf8)
    }

    /// Every shipping Swift file under `App/` and `FernletKit/Sources/`, repo-relative.
    private static func shippingSwiftFiles() throws -> [String] {
        var paths: [String] = []
        for root in ["App", "FernletKit/Sources"] {
            let rootURL = repositoryRoot.appendingPathComponent(root)
            let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil)
            while let url = enumerator?.nextObject() as? URL {
                guard url.pathExtension == "swift" else { continue }
                paths.append(String(url.path.dropFirst(repositoryRoot.path.count + 1)))
            }
        }
        #expect(paths.count > 100, "the scan found almost nothing — the layout moved")
        return paths
    }

    /// The brace-balanced body that follows the first `signature` in `source`, or nil.
    private static func body(of signature: String, in source: String) -> String? {
        guard let start = source.range(of: signature),
              let open = source[start.upperBound...].firstIndex(of: "{") else { return nil }
        var depth = 0
        var index = open
        while index < source.endIndex {
            if source[index] == "{" { depth += 1 }
            if source[index] == "}" {
                depth -= 1
                if depth == 0 { return String(source[open...index]) }
            }
            index = source.index(after: index)
        }
        return nil
    }

    private static func occurrences(of needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    private static func lines(containing needle: String, in text: String) -> [String] {
        text.split(separator: "\n").map(String.init).filter { $0.contains(needle) && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("///") && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    }

    private static func strippingLineComments(_ source: String) -> String {
        source.split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> Substring in
                guard let range = line.range(of: "//") else { return line }
                return line[..<range.lowerBound]
            }
            .joined(separator: "\n")
    }
}

// MARK: - Harness

/// A real `HealthKitService` over a recording store seam, with its own preferences keychain slot,
/// capability-ledger slot and defaults suite, so no test can see — or clear — another's switches.
@MainActor
final class WriteGateHarness {
    let controller = WriteRecordingStoreController()
    let preferences: StoragePreferencesStore
    let service: HealthKitService
    let serviceID: String
    let ledgerDefaults: UserDefaults
    private let ledgerSuiteName: String

    init(masterEnabled: Bool, enabledCapabilities: Set<HealthCapability>) {
        serviceID = "com.fernlet.healthkit-write-gate.tests.\(UUID().uuidString)"
        ledgerSuiteName = "com.fernlet.healthkit-write-gate.defaults.\(UUID().uuidString)"
        ledgerDefaults = UserDefaults(suiteName: ledgerSuiteName) ?? .standard
        preferences = StoragePreferencesStore(keychainService: serviceID)
        preferences.update { prefs in
            prefs.healthKitMasterEnabled = masterEnabled
            for capability in enabledCapabilities {
                prefs.healthKitCapabilityEnabled[capability.rawValue] = true
            }
        }
        // The mindful write also needs HealthKit's own grant; every other kind is gated by the switches.
        controller.statuses[HKCategoryTypeIdentifier.mindfulSession.rawValue] = .sharingAuthorized
        service = HealthKitService(
            storeController: controller,
            preferencesStore: preferences,
            capabilityLedgerKeychainService: serviceID,
            capabilityLedgerDefaults: ledgerDefaults
        )
    }

    /// Turns one capability's switch on.
    func enable(_ capability: HealthCapability) {
        preferences.update { $0.healthKitCapabilityEnabled[capability.rawValue] = true }
    }

    /// A Settings-style view model over this harness's service and ledger slot.
    func authorizationViewModel() -> HealthKitAuthorizationViewModel {
        HealthKitAuthorizationViewModel(service: service, ledgerKeychainService: serviceID, ledgerDefaults: ledgerDefaults)
    }

    func cleanup() {
        KeychainItem.delete(for: .storagePreferences, service: serviceID)
        _ = HealthCapabilityRequestLedger.clear(keychainService: serviceID, legacyDefaults: ledgerDefaults)
        ledgerDefaults.removePersistentDomain(forName: ledgerSuiteName)
    }

    /// A plain Fernlet-logged activity workout with energy and distance, so the workout write carries
    /// samples as well as the workout itself.
    static var sampleWorkout: Workout {
        Workout(
            name: "Morning run",
            type: .cardio,
            mode: .activity,
            activityType: .running,
            exercises: "",
            rpe: nil,
            notes: "",
            duration: 30,
            distanceMiles: 3,
            activeEnergyKcal: 280,
            intensity: .moderate
        )
    }

    static func mindfulSample(start: Date, end: Date) throws -> HKCategorySample {
        HKCategorySample(
            type: try HealthKitService.categoryType(.mindfulSession),
            value: HKCategoryValue.notApplicable.rawValue,
            start: start,
            end: end
        )
    }
}

/// Records every write, delete and query that reaches the store seam; reports the share statuses a
/// test sets.
@MainActor
final class WriteRecordingStoreController: HealthKitStoreControlling {
    var statuses: [String: HKAuthorizationStatus] = [:]
    private(set) var savedBatches: [[HKObject]] = []
    private(set) var savedWorkoutCount = 0
    private(set) var lastSavedWorkoutUUID: UUID?
    /// The last workout that reached the store, as the builder would have collected it: activity
    /// type, the collection's start and end, and how many energy/distance samples rode along.
    private(set) var lastSavedWorkoutActivityType: HKWorkoutActivityType?
    private(set) var lastSavedWorkoutStart: Date?
    private(set) var lastSavedWorkoutEnd: Date?
    private(set) var lastSavedWorkoutSampleCount: Int?
    /// The sample types that rode along with the last workout.
    private(set) var lastSavedWorkoutSampleTypes: Set<String> = []
    private(set) var deleteCallCount = 0
    private(set) var executedQueries: [HKQuery] = []
    private(set) var authorizationRequests: [Set<String>] = []

    /// Every write that reached the store: sample batches plus workouts.
    var writeCount: Int { savedBatches.count + savedWorkoutCount }

    /// Marks every type Fernlet can share as granted — HealthKit's side of the permission, which
    /// persists regardless of Fernlet's own switches.
    func grantAllShareTypes() {
        for capability in HealthCapability.allCases {
            for identifier in HealthAuthorizationPresentation.writeTypeIdentifiers(for: capability) {
                statuses[identifier] = .sharingAuthorized
            }
        }
        statuses[HKObjectType.workoutType().identifier] = .sharingAuthorized
    }

    /// What the "user" answers when a system prompt is presented: every requested share type takes
    /// this status. Nil leaves the statuses untouched (a prompt HealthKit had nothing to show for).
    var promptAnswer: HKAuthorizationStatus?

    func requestAuthorization(toShare shareTypes: Set<HKSampleType>, read readTypes: Set<HKObjectType>) async throws {
        authorizationRequests.append(Set(shareTypes.map(\.identifier)))
        guard let promptAnswer else { return }
        for type in shareTypes {
            statuses[type.identifier] = promptAnswer
        }
    }

    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus {
        statuses[type.identifier] ?? .notDetermined
    }

    /// Whether HealthKit "would show" a sheet: what `authorizationRequestStatus` reports.
    var requestStatus: HKAuthorizationRequestStatus = .unknown
    /// How many times the would-a-sheet-show question was asked.
    private(set) var requestStatusQueries = 0

    func authorizationRequestStatus(toShare shareTypes: Set<HKSampleType>, read readTypes: Set<HKObjectType>) async -> HKAuthorizationRequestStatus {
        requestStatusQueries += 1
        return requestStatus
    }

    func execute(_ query: HKQuery) { executedQueries.append(query) }
    func stop(_ query: HKQuery) { }

    func save(_ samples: [HKObject]) async throws {
        savedBatches.append(samples)
    }

    /// The whole of the last workout saved.
    private(set) var lastSavedWorkout: HealthWorkoutRecord?

    func saveWorkout(_ record: HealthWorkoutRecord) async throws -> UUID {
        savedWorkoutCount += 1
        lastSavedWorkout = record
        lastSavedWorkoutActivityType = record.configuration.activityType
        lastSavedWorkoutStart = record.span.start
        lastSavedWorkoutEnd = record.span.end
        lastSavedWorkoutSampleCount = record.samples.count
        lastSavedWorkoutSampleTypes = Set(record.samples.map(\.sampleType.identifier))
        let uuid = UUID()
        lastSavedWorkoutUUID = uuid
        return uuid
    }

    func delete(_ samples: [HKSample]) async throws { deleteCallCount += 1 }

    /// What each bulk delete reports deleting.
    var deleteObjectsCount = 0
    /// When set, every bulk delete throws it.
    var deleteObjectsError: Error?
    /// The type of every bulk delete that reached the store.
    private(set) var deletedObjectTypes: [String] = []

    /// When set for a type, that type's bulk delete throws it.
    var deleteObjectsErrorByType: [String: Error] = [:]

    func deleteObjects(of type: HKObjectType, predicate: NSPredicate) async throws -> Int {
        if let deleteObjectsError { throw deleteObjectsError }
        if let typeError = deleteObjectsErrorByType[type.identifier] { throw typeError }
        deletedObjectTypes.append(type.identifier)
        return deleteObjectsCount
    }
}

/// A `WorkoutSyncContext` that holds nothing and records nothing — for driving the sync's outbound
/// legs where only what reached the store matters.
@MainActor
final class SilentWorkoutSyncContext: WorkoutSyncContext {
    var todayKey: String { "2026-09-23" }
    func workoutExists(id: UUID) -> Bool { false }
    func workoutExists(healthKitUUID: UUID) -> Bool { false }
    func setWorkoutHealthKitUUID(workoutID: UUID, hkUUID: UUID, date: String) { }
    func upsertWorkout(_ workout: Workout, date: String) { }
    func isWorkoutTombstoned(fernletWorkoutID: UUID) -> Bool { false }
    func clearWorkoutTombstone(fernletWorkoutID: UUID) { }
    func removeWorkoutByHealthKitUUID(_ hkUUID: UUID) { }
}
