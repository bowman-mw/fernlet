// TwoDeviceCloud.swift
// FernletTests
//
// Two devices on one Apple Account, for the tests of what one person loses by using a phone and an
// iPad (2026-12-03). Each device has its OWN in-memory store, and `sync(_:)` moves whole records
// between a device's store and a pretend iCloud, which is what `NSPersistentCloudKitContainer` does:
// one record per row, whole records only, deletes included.
//
// What it does not know: which of two unsynced writes to ONE record iCloud keeps. The framework says
// only that it keeps one of them, so ``Conflict`` is a parameter and a test that meets a conflict runs
// both ways: a loss that happens whichever one survives does not depend on it.

import Combine
import CoreData
import Foundation
import CloudKitSync
import FernletDomainModel
import FernletPersistence
import LocalPersistence
@testable import Fernlet

/// The pretend iCloud between two devices' stores.
@MainActor
final class TwoDeviceCloud {
    /// Which whole record survives when both devices wrote one record before either had the other's.
    enum Conflict: String, CaseIterable, Sendable {
        /// The device that syncs second takes iCloud's record and drops its own write.
        case theFirstToSyncWins
        /// The device that syncs second replaces iCloud's record with its own.
        case theLastToSyncWins
    }

    /// One row's fields, as a record carries them.
    fileprivate struct Row: Equatable, @unchecked Sendable {
        let entity: String
        let values: [String: NSObject]
    }

    private struct ServerRecord {
        /// Nil once deleted.
        var row: Row?
        var version: Int
    }

    /// One device: its own store, its repository, and what it has seen of iCloud.
    @MainActor
    final class Device {
        let controller = PersistenceController(inMemory: true)
        /// The repository of this device's running app; every launch makes a new one.
        private(set) var repository: CoreDataFernletRepository
        /// Whether a store (``makeStore()``) is running over ``repository``.
        private var hasStore = false
        // This device's own files and defaults, the same at every launch of its app.
        private let legacyRecipesURL = Device.scratchURL()
        private let visibilityDefaults = uniqueSensitiveVisibilityDefaults()
        private let appGroup = uniqueAppGroupDirectory()
        private let recipeInbox = uniqueSharedRecipeImportQueueURL()
        private let photos = uniquePhotoDirectory()
        private let proximity = uniqueProximityDirectory()
        private let heartDrop = uniqueHeartDropKeychainService()
        private let quotaDefaults = uniqueAIQuotaDefaults()
        private let correctionDefaults = uniqueFoodSearchCorrectionDefaults()
        fileprivate var names: [NSManagedObjectID: String] = [:]
        fileprivate var seen: [String: Int] = [:]
        fileprivate var agreed: [String: Row] = [:]

        init() {
            repository = Self.freshRepository(controller)
        }

        private static func freshRepository(_ controller: PersistenceController) -> CoreDataFernletRepository {
            CoreDataFernletRepository(
                controller: controller, legacyRepository: LocalFernletRepository(fileURL: Self.scratchURL())
            )
        }

        private static func scratchURL() -> URL {
            FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("json")
        }

        /// What this device's app reads after a launch. With no store running this IS the launch; with
        /// one running it only looks at what is stored.
        func relaunch(todayKey: String) -> FernletSnapshot {
            let fresh = Self.freshRepository(controller)
            if !hasStore { repository = fresh }
            return fresh.loadSnapshot(todayKey: todayKey)
        }

        /// This device's app, as a launch builds it: a store over its repository and its per-row stores.
        func makeStore() -> FernletStore {
            hasStore = true
            repository = Self.freshRepository(controller)
            return FernletStore(
                repository: repository,
                savedRecipeRepository: SavedRecipeRepository(
                    controller: controller, legacyRepository: LegacySavedRecipeJSONRepository(fileURL: legacyRecipesURL)
                ),
                customItemRepository: CustomItemRepository(controller: controller),
                coinLedgerRepository: CoinLedgerRepository(controller: controller),
                milestoneLedgerRepository: MilestoneLedgerRepository(controller: controller),
                sensitiveVisibilityDefaults: visibilityDefaults,
                appGroupDirectory: appGroup,
                sharedRecipeImportQueueFileURL: recipeInbox,
                photoDocumentsDirectory: photos,
                proximitySupportDirectory: proximity,
                heartDropKeychainService: heartDrop,
                aiQuotaDefaults: quotaDefaults,
                foodSearchCorrectionDefaults: correctionDefaults
            )
        }
    }

    private let conflict: Conflict
    private var server: [String: ServerRecord] = [:]
    private var version = 0

    init(conflict: Conflict = .theLastToSyncWins) {
        self.conflict = conflict
    }

    /// Brings `device` in step: takes what is new in iCloud, then sends what it changed.
    func sync(_ device: Device) throws {
        try pull(device)
        try push(device)
    }

    /// Both devices back and forth until neither has anything new.
    func settle(_ devices: Device...) throws {
        // R2: two rounds over the devices reach a fixed point (one to send, one to receive).
        for _ in 0..<2 { for device in devices { try sync(device) } }
    }

    /// Writes iCloud's newer records into the device's store and says the store changed, as the mirror does.
    func pull(_ device: Device) throws {
        let local = try rows(of: device)
        let background = device.controller.container.newBackgroundContext()
        var applied: [(String, NSManagedObject?, Row?)] = []
        for (name, record) in server.sorted(by: { $0.key < $1.key }) where record.version > (device.seen[name] ?? 0) {
            let mine = local[name]
            let agreed = device.agreed[name]
            let changedHere = mine?.row != agreed
            if changedHere, conflict == .theLastToSyncWins {
                // Kept for the push, which replaces iCloud's record.
                device.seen[name] = record.version
                continue
            }
            let object = try apply(record.row, over: mine?.objectID, in: background)
            applied.append((name, object, record.row))
            device.seen[name] = record.version
        }
        guard !applied.isEmpty else { return }
        try background.performAndWait { try background.save() }
        device.controller.container.viewContext.refreshAllObjects()
        for (name, object, row) in applied {
            device.agreed[name] = row
            if let object { device.names[object.objectID] = name }
        }
        NotificationCenter.default.post(
            name: .NSPersistentStoreRemoteChange, object: device.controller.container.persistentStoreCoordinator
        )
    }

    /// Sends the device's new, changed and deleted rows.
    func push(_ device: Device) throws {
        let local = try rows(of: device)
        for (name, mine) in local where mine.row != device.agreed[name] {
            send(mine.row, as: name, from: device)
        }
        for (name, row) in device.agreed where local[name] == nil {
            _ = row
            send(nil, as: name, from: device)
        }
    }

    private func send(_ row: Row?, as name: String, from device: Device) {
        version += 1
        server[name] = ServerRecord(row: row, version: version)
        device.seen[name] = version
        device.agreed[name] = row
    }

    /// The device's rows by record name, naming any it has not named yet.
    private func rows(of device: Device) throws -> [String: (objectID: NSManagedObjectID, row: Row)] {
        let context = device.controller.container.viewContext
        var out: [String: (objectID: NSManagedObjectID, row: Row)] = [:]
        for entity in device.controller.container.managedObjectModel.entities {
            guard let entityName = entity.name else { continue }
            for object in try context.fetch(NSFetchRequest<NSManagedObject>(entityName: entityName)) {
                let name = device.names[object.objectID] ?? UUID().uuidString
                device.names[object.objectID] = name
                let keys = entity.attributesByName.keys
                let values = keys.reduce(into: [String: NSObject]()) { $0[$1] = object.value(forKey: $1) as? NSObject }
                out[name] = (object.objectID, Row(entity: entityName, values: values))
            }
        }
        return out
    }

    private func apply(_ row: Row?, over objectID: NSManagedObjectID?, in context: NSManagedObjectContext) throws -> NSManagedObject? {
        try context.performAndWait {
            guard let row else {
                if let objectID { context.delete(try context.existingObject(with: objectID)) }
                return nil
            }
            let object = try objectID.map { try context.existingObject(with: $0) }
                ?? NSEntityDescription.insertNewObject(forEntityName: row.entity, into: context)
            for key in object.entity.attributesByName.keys { object.setValue(row.values[key], forKey: key) }
            if object.objectID.isTemporaryID { try context.obtainPermanentIDs(for: [object]) }
            return object
        }
    }
}
