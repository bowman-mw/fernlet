//
//  PersistenceReloadSingleFlightTests.swift
//  FernletTests
//
//  State-map gap `persistence-icloud-reload#0` (2026-11-30): Privacy & Data, the app's preference
//  `onChange`, the iCloud-account watcher and the 5-second startup activation could all rebuild the
//  Core Data stack at once. `isReloading` was one Bool cleared by whichever reload finished first,
//  and whichever load finished LAST became the container — so an "on" that started before the
//  person turned sync off could leave iCloud syncing. Reloads now run one at a time, in arrival
//  order, and `reloadLatest` reads the choice when its turn comes.
//

import CloudKitSync
import FernletFoundation
import Foundation
import Testing

@MainActor
@Suite(.serialized)
struct PersistenceReloadSingleFlightTests {

    /// A second reload waits for the first instead of loading beside it, and the LAST request is the
    /// one the container ends on — whichever load would have finished first.
    @Test func aSecondReloadWaitsAndTheLastRequestWins() async throws {
        let controller = PersistenceController(inMemory: true, preferences: StoragePreferences())
        let gate = ReloadGate()
        controller.reloadWillLoadHookForTesting = { await gate.arrive($0) }

        let turnOn = Task { try await controller.reload(with: StoragePreferences(iCloudSyncEnabled: true)) }
        try await gate.waitForArrivals(1)
        let turnOff = Task { try await controller.reload(with: StoragePreferences(iCloudSyncEnabled: false)) }
        await settle()
        #expect(gate.applied.count == 1, "the second reload loaded while the first was still loading")
        #expect(controller.isReloading)

        gate.open()
        try await turnOn.value
        try await turnOff.value
        #expect(gate.applied == [true, false])
        #expect(controller.loadedPreferences.iCloudSyncEnabled == false)
    }

    /// `isReloading` stays up until the last queued reload is done. It used to drop when the first
    /// of two finished, while the second was still swapping containers.
    @Test func isReloadingStaysUpUntilTheQueueDrains() async throws {
        let controller = PersistenceController(inMemory: true, preferences: StoragePreferences())
        let gate = ReloadGate()
        controller.reloadWillLoadHookForTesting = { await gate.arrive($0) }

        let first = Task { try await controller.reload(with: StoragePreferences()) }
        try await gate.waitForArrivals(1)
        let second = Task { try await controller.reload(with: StoragePreferences()) }
        await settle()
        gate.releaseOne()
        try await first.value
        try await gate.waitForArrivals(2)
        #expect(controller.isReloading, "the flag dropped with a reload still in flight")
        gate.open()
        try await second.value
        #expect(!controller.isReloading)
    }

    /// A reload queued with a reader of the live choice applies the choice as it stands when its turn
    /// comes, not the one captured when it was asked for (the parked-request half of the gap).
    @Test func reloadLatestReadsTheChoiceWhenItsTurnComes() async throws {
        let controller = PersistenceController(inMemory: true, preferences: StoragePreferences())
        let gate = ReloadGate()
        controller.reloadWillLoadHookForTesting = { await gate.arrive($0) }
        let live = LiveChoice(value: StoragePreferences(iCloudSyncEnabled: true))

        let inFlight = Task { try await controller.reload(with: StoragePreferences()) }
        try await gate.waitForArrivals(1)
        let queued = Task { try await controller.reloadLatest { live.value } }
        await settle()
        live.value = StoragePreferences(iCloudSyncEnabled: false)
        gate.open()
        try await inFlight.value
        try await queued.value
        #expect(controller.loadedPreferences.iCloudSyncEnabled == false,
                "the queued reload applied the choice captured while it waited")
    }

    /// R2: the queue is bounded; one more request past it is refused, and every reload already
    /// waiting still runs.
    @Test func theQueueIsBounded() async throws {
        let controller = PersistenceController(inMemory: true, preferences: StoragePreferences())
        let gate = ReloadGate()
        controller.reloadWillLoadHookForTesting = { await gate.arrive($0) }

        let running = Task { try await controller.reload(with: StoragePreferences()) }
        try await gate.waitForArrivals(1)
        var waiting: [Task<Void, any Error>] = []
        for _ in 0..<PersistenceController.maxQueuedReloads {
            waiting.append(Task { try await controller.reload(with: StoragePreferences()) })
        }
        await settle()
        await #expect(throws: PersistenceReloadError.queueFull) {
            try await controller.reload(with: StoragePreferences())
        }
        gate.open()
        try await running.value
        for task in waiting { try await task.value }
        #expect(gate.applied.count == PersistenceController.maxQueuedReloads + 1)
        #expect(!controller.isReloading)
    }

    /// State-map risk `persistence-icloud-reload#1`: a failed rebuild used to be only audit-logged.
    /// The controller now remembers it, and names a sync choice the stack never reached, until a
    /// reload succeeds. A failed reload whose choice the container already runs raises nothing.
    @Test func aFailedSwitchIsRememberedUntilAReloadSucceeds() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let storeURL = base.appendingPathExtension("sqlite")
        let unopenable = base.appendingPathComponent("not-a-store.sqlite")
        try FileManager.default.createDirectory(at: unopenable, withIntermediateDirectories: true)
        defer {
            for suffix in ["", "-shm", "-wal"] {
                try? FileManager.default.removeItem(at: URL(fileURLWithPath: storeURL.path + suffix))
            }
            try? FileManager.default.removeItem(at: base)
        }
        let controller = PersistenceController(preferences: StoragePreferences(), storeURL: storeURL)
        let chosenOn = StoragePreferences(iCloudSyncEnabled: true)

        controller.reloadStoreURLOverrideForTesting = unopenable
        await #expect(throws: (any Error).self) { try await controller.reload(with: chosenOn) }
        #expect(controller.lastReloadFailed)
        #expect(controller.syncSwitchUnfinished(chosen: chosenOn), "the unreached 'on' was not named")
        #expect(!controller.syncSwitchUnfinished(chosen: StoragePreferences()),
                "a failure whose choice the stack already runs was named")

        controller.reloadStoreURLOverrideForTesting = nil
        try await controller.reload(with: chosenOn)
        #expect(!controller.lastReloadFailed)
        #expect(!controller.syncSwitchUnfinished(chosen: chosenOn))
    }

    /// The app retries an unfinished switch each time it comes to the foreground (owner pick
    /// 2026-11-30), and Privacy & data shows the note with Try again.
    @Test func theAppAndThePageActOnAnUnfinishedSwitch() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let app = try String(contentsOf: root.appendingPathComponent("App/Fernlet/FernletApp.swift"), encoding: .utf8)
        #expect(app.contains("syncSwitchUnfinished(chosen: storagePreferencesStore.preferences)"),
                "the foreground retry of an unfinished sync switch is gone")
        let page = try String(contentsOf: root.appendingPathComponent("App/Fernlet/PrivacyDataSettingsView.swift"), encoding: .utf8)
        #expect(page.contains("privacy.icloud.switchUnfinished"), "Privacy & data no longer names an unfinished switch")
    }

    /// Lets every queued main-actor job run, so a reload that should be waiting has had its chance
    /// to start loading if the wait were missing.
    private func settle() async {
        for _ in 0..<20 { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(50))
    }
}

/// Holds each reload at the controller's test hook until released, recording the sync choice each
/// one was about to apply.
@MainActor
private final class ReloadGate {
    /// The `iCloudSyncEnabled` of every reload that reached the hook, in order.
    private(set) var applied: [Bool] = []
    private var held: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    /// The hook: records the choice, then waits unless the gate is open.
    func arrive(_ preferences: StoragePreferences) async {
        applied.append(preferences.iCloudSyncEnabled)
        guard !isOpen else { return }
        await withCheckedContinuation { held.append($0) }
    }

    /// Lets the oldest held reload through.
    func releaseOne() {
        guard !held.isEmpty else { return }
        held.removeFirst().resume()
    }

    /// Lets every held reload, and every later one, through.
    func open() {
        isOpen = true
        held.forEach { $0.resume() }
        held.removeAll()
    }

    /// Returns once `count` reloads have reached the hook (bounded: about five seconds).
    func waitForArrivals(_ count: Int) async throws {
        for _ in 0..<500 where applied.count < count {
            try await Task.sleep(for: .milliseconds(10))
        }
        guard applied.count >= count else { throw GateTimeout() }
    }

    /// Too few reloads arrived in time.
    struct GateTimeout: Error {}
}

/// A stand-in for the app's live preferences store, changed while a reload waits.
@MainActor
private final class LiveChoice {
    /// The current choice.
    var value: StoragePreferences

    /// A choice holder starting at `value`.
    init(value: StoragePreferences) {
        self.value = value
    }
}
