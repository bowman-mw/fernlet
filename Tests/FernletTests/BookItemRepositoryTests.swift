import Testing
import CoreData
import Foundation
@testable import CloudKitSync
import FernletDomainModel
import FernletFoundation
import FernletPersistence

/// Two devices, Step 2 (owner 2026-12-03, design D2a): the book items (recipes, foods, goals, friends,
/// settings) as `BookItemRecord` rows, one per item per device. Two devices are played over one
/// in-memory store, each repository writing as its own device key ("A", "B"), the way the mirror leaves
/// both devices' rows side by side: each writes only its own row, a read serves the newest row per item,
/// a tombstone beats any later write and heals what a stale device brings back, adoption never writes
/// over a row or a tombstone, and a read never gives the install a device key.
@MainActor
struct BookItemRepositoryTests {
    private let stamp = Date(timeIntervalSince1970: 1_780_000_000)
    private let recipe = "recipe:6F1C2A8E-0000-4000-8000-000000000001"
    private let food = "food:6F1C2A8E-0000-4000-8000-000000000002"

    // MARK: - Newest wins, own rows only

    @Test func theNewestRowWinsWhicheverDeviceWroteIt() throws {
        let controller = PersistenceController(inMemory: true)
        let phone = BookItemRepository(controller: controller, deviceKey: "A")
        let iPad = BookItemRepository(controller: controller, deviceKey: "B")

        #expect(phone.write([recipe: (bytes("phone 1"), stamp)]))
        #expect(iPad.write([recipe: (bytes("iPad"), stamp.addingTimeInterval(10))]))
        #expect(phone.loadIfReadable()?.rows[recipe] == BookItemRow(
            payload: bytes("iPad"), updatedAt: stamp.addingTimeInterval(10), deviceKey: "B"))

        #expect(phone.write([recipe: (bytes("phone 2"), stamp.addingTimeInterval(20))]))
        let read = try #require(iPad.loadIfReadable())
        #expect(read.rows[recipe]?.payload == bytes("phone 2"))
        #expect(read.rows[recipe]?.deviceKey == "A")
        #expect(read.tombstoned.isEmpty && read.skipped == 0)
    }

    @Test func aDeviceWritesOnlyItsOwnRow() throws {
        let controller = PersistenceController(inMemory: true)
        let phone = BookItemRepository(controller: controller, deviceKey: "A")
        let iPad = BookItemRepository(controller: controller, deviceKey: "B")
        #expect(iPad.write([recipe: (bytes("iPad"), stamp)]))

        #expect(phone.write([recipe: (bytes("phone 1"), stamp.addingTimeInterval(1))]))
        #expect(phone.write([recipe: (bytes("phone 2"), stamp.addingTimeInterval(2))]))

        let rows = try rawRows(controller).filter { $0.idString == recipe }
        #expect(rows.count == 2, "one row per device, never a second row of the same device")
        #expect(rows.first { $0.deviceKey == "B" }?.payload == bytes("iPad"), "the other device's row was touched")
        #expect(rows.first { $0.deviceKey == "A" }?.payload == bytes("phone 2"))
    }

    @Test func aDevicesDuplicateRowsAreWrittenTogether() throws {
        let controller = PersistenceController(inMemory: true)
        try insertRow(controller, recipe, device: "A", payload: bytes("one"), at: stamp)
        try insertRow(controller, recipe, device: "A", payload: bytes("two"), at: stamp)

        #expect(BookItemRepository(controller: controller, deviceKey: "A")
            .write([recipe: (bytes("three"), stamp.addingTimeInterval(5))]))

        let rows = try rawRows(controller)
        #expect(rows.count == 2)
        #expect(rows.allSatisfy { $0.payload == bytes("three") && $0.updatedAt == stamp.addingTimeInterval(5) })
    }

    @Test func aTieOnTheDateGoesToTheGreaterDeviceKeyOnEveryDevice() {
        let controller = PersistenceController(inMemory: true)
        let phone = BookItemRepository(controller: controller, deviceKey: "A")
        let iPad = BookItemRepository(controller: controller, deviceKey: "B")
        #expect(iPad.write([food: (bytes("iPad"), stamp)]))
        #expect(phone.write([food: (bytes("phone"), stamp)]))
        #expect(phone.loadIfReadable()?.rows[food]?.payload == bytes("iPad"))
        #expect(iPad.loadIfReadable()?.rows[food]?.payload == bytes("iPad"))
    }

    // MARK: - Row dates

    @Test func rowDatesSitOnTheMillisecondGridAndNeverFallBehindTheOwnRow() throws {
        let controller = PersistenceController(inMemory: true)
        let phone = BookItemRepository(controller: controller, deviceKey: "A")
        // 0.4 ms past a whole millisecond: written as the next whole millisecond.
        #expect(phone.write([recipe: (bytes("first"), stamp.addingTimeInterval(0.0004))]))
        let first = try #require(phone.loadIfReadable()?.rows[recipe]?.updatedAt)
        #expect(BookItemRepository.millis(first) == BookItemRepository.millis(stamp) + 1)

        // The clock went back a minute: the edit still lands after this device's own row.
        #expect(phone.write([recipe: (bytes("second"), stamp.addingTimeInterval(-60))]))
        let second = try #require(phone.loadIfReadable()?.rows[recipe])
        #expect(second.payload == bytes("second"))
        #expect(BookItemRepository.millis(second.updatedAt) == BookItemRepository.millis(first) + 1)
    }

    // MARK: - Tombstones

    @Test func aTombstoneRemovesEveryDevicesRowAndHoldsNothingOfTheItem() throws {
        let controller = PersistenceController(inMemory: true)
        let phone = BookItemRepository(controller: controller, deviceKey: "A")
        let iPad = BookItemRepository(controller: controller, deviceKey: "B")
        #expect(phone.write([recipe: (bytes("Grandma's chili"), stamp)]))
        #expect(iPad.write([recipe: (bytes("Grandma's chili, less salt"), stamp.addingTimeInterval(1))]))

        #expect(phone.tombstone([recipe], at: stamp.addingTimeInterval(2)))
        #expect(phone.tombstone([recipe], at: stamp.addingTimeInterval(3)), "a second deletion is a no-op write")

        let rows = try rawRows(controller)
        #expect(rows.map(\.idString) == [BookItemRepository.tombstonePrefix + recipe])
        let payload = try #require(rows.first?.payload)
        #expect(!String(decoding: payload, as: UTF8.self).contains("chili"))
        let decoded = try RowPayloadCoders.makeDecoder().decode(BookItemTombstonePayload.self, from: payload)
        #expect(decoded.format == 1)
        let read = try #require(iPad.loadIfReadable())
        #expect(read.rows.isEmpty && read.tombstoned == [recipe])
    }

    @Test func aTombstoneBeatsALaterWriteAndHealsWhatAStaleDeviceBringsBack() throws {
        let controller = PersistenceController(inMemory: true)
        let phone = BookItemRepository(controller: controller, deviceKey: "A")
        let iPad = BookItemRepository(controller: controller, deviceKey: "B")
        #expect(phone.write([recipe: (bytes("Chili"), stamp), food: (bytes("Oats"), stamp)]))
        #expect(phone.tombstone([recipe], at: stamp.addingTimeInterval(1)))

        // The iPad has not heard of the deletion and edits the recipe a day later: skipped, not an error.
        #expect(iPad.write([recipe: (bytes("Chili, edited"), stamp.addingTimeInterval(86_400))]))
        #expect(try rawRows(controller).filter { $0.idString == recipe }.isEmpty)

        // The mirror brings in a row the iPad wrote before it heard: hidden, then hard-deleted by the read.
        try insertRow(controller, recipe, device: "B", payload: bytes("Chili, stale"), at: stamp.addingTimeInterval(90_000))
        let read = try #require(phone.loadIfReadable())
        #expect(read.rows[recipe] == nil && read.rows[food]?.payload == bytes("Oats"))
        #expect(read.tombstoned == [recipe])
        #expect(try rawRows(controller).filter { $0.idString == recipe }.isEmpty, "the stale row was not healed")
    }

    // MARK: - Adoption

    @Test func adoptionNeverWritesOverARowOrATombstone() throws {
        let controller = PersistenceController(inMemory: true)
        let phone = BookItemRepository(controller: controller, deviceKey: "A")
        let iPad = BookItemRepository(controller: controller, deviceKey: "B")
        let goal = "goal:6F1C2A8E-0000-4000-8000-000000000003"
        #expect(iPad.write([recipe: (bytes("iPad's edit"), stamp)]))
        #expect(iPad.write([goal: (bytes("Walk"), stamp)]))
        #expect(iPad.tombstone([goal], at: stamp.addingTimeInterval(1)))

        #expect(phone.adopt([
            recipe: (bytes("record copy"), stamp.addingTimeInterval(100), false),
            goal: (bytes("Walk"), stamp.addingTimeInterval(100), true),
            food: (bytes("Oats"), stamp.addingTimeInterval(100), false)
        ]))

        let read = try #require(phone.loadIfReadable())
        #expect(read.rows[recipe]?.payload == bytes("iPad's edit"))
        #expect(read.rows[goal] == nil && read.tombstoned == [goal])
        #expect(read.rows[food] == BookItemRow(payload: bytes("Oats"), updatedAt: stamp.addingTimeInterval(100), deviceKey: "A"))
    }

    @Test func adoptionReplacesAnOlderRowOnlyWhenItIsLaterAndDifferent() throws {
        let controller = PersistenceController(inMemory: true)
        let phone = BookItemRepository(controller: controller, deviceKey: "A")
        let iPad = BookItemRepository(controller: controller, deviceKey: "B")
        #expect(iPad.write([recipe: (bytes("rows"), stamp)]))

        #expect(phone.adopt([recipe: (bytes("older"), stamp.addingTimeInterval(-1), true)]))
        #expect(phone.adopt([recipe: (bytes("rows"), stamp.addingTimeInterval(5), true)]))
        #expect(try rawRows(controller).count == 1, "an older copy, or the same bytes, wrote a row")

        #expect(phone.adopt([recipe: (bytes("newer"), stamp.addingTimeInterval(5), true)]))
        #expect(phone.loadIfReadable()?.rows[recipe] == BookItemRow(
            payload: bytes("newer"), updatedAt: stamp.addingTimeInterval(5), deviceKey: "A"))
    }

    // MARK: - Device key, wipe, failures

    @Test func aReadNeverMintsTheDeviceKeyAndTheDayRowsShareIt() throws {
        let controller = PersistenceController(inMemory: true)
        let repo = BookItemRepository(controller: controller)
        try insertRow(controller, recipe, device: "other", payload: bytes("Chili"), at: stamp)
        try insertRow(controller, BookItemRepository.tombstonePrefix + food, device: "other", payload: bytes("{}"), at: stamp)
        try insertRow(controller, food, device: "other", payload: bytes("Oats"), at: stamp)

        #expect(repo.loadIfReadable()?.rows.keys.sorted() == [recipe])
        #expect(SyncDeviceKey.stored(in: controller.localDefaults) == nil, "a read minted a device key")
        #expect(repo.tombstone([food], at: stamp), "only live rows to remove")
        #expect(SyncDeviceKey.stored(in: controller.localDefaults) == nil, "a deletion that wrote no row minted a key")

        #expect(repo.write([recipe: (bytes("Chili, mine"), stamp.addingTimeInterval(1))]))
        let minted = try #require(SyncDeviceKey.stored(in: controller.localDefaults))
        #expect(repo.loadIfReadable()?.rows[recipe]?.deviceKey == minted)
        #expect(DayRecordRepository(controller: controller).upsert([
            DayRecordUpsert(day: FernletDay(date: "2026-12-04", bottleCount: 1), updatedAt: stamp)
        ]))
        let day = try #require(try controller.container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "DayRecord")).first)
        #expect(day.value(forKey: "deviceKey") as? String == minted, "the day rows minted a second key")
    }

    @Test func deleteAllRemovesEveryRowAndEveryTombstone() throws {
        let controller = PersistenceController(inMemory: true)
        let phone = BookItemRepository(controller: controller, deviceKey: "A")
        let iPad = BookItemRepository(controller: controller, deviceKey: "B")
        #expect(phone.write([recipe: (bytes("Chili"), stamp), "setting:units": (bytes("\"metric\""), stamp)]))
        #expect(iPad.write([recipe: (bytes("Chili 2"), stamp.addingTimeInterval(1))]))
        #expect(iPad.tombstone([food], at: stamp))

        #expect(phone.deleteAll())

        #expect(try rawRows(controller).isEmpty)
        #expect(iPad.loadIfReadable() == BookItemRead(rows: [:], tombstoned: [], skipped: 0))
    }

    @Test func aRowWithNoPayloadIsCountedNotServedAndNotDeleted() throws {
        let controller = PersistenceController(inMemory: true)
        try insertRow(controller, recipe, device: "B", payload: nil, at: stamp.addingTimeInterval(10))
        try insertRow(controller, recipe, device: "A", payload: bytes("Chili"), at: stamp)

        let read = try #require(BookItemRepository(controller: controller, deviceKey: "A").loadIfReadable())
        #expect(read.rows[recipe]?.payload == bytes("Chili"))
        #expect(read.skipped == 1)
        #expect(try rawRows(controller).count == 2)
    }

    @Test func anUnreadableStoreAnswersNilNotEmpty() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fernlet.tests.bookitems.\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Fernlet.sqlite")
        let controller = PersistenceController(
            inMemory: false, preferences: StoragePreferences(iCloudSyncEnabled: false), storeURL: url, iCloudAvailable: false)
        let repo = BookItemRepository(controller: controller, deviceKey: "A")
        #expect(repo.write([recipe: (bytes("Chili"), stamp)]))
        #expect(repo.loadIfReadable()?.rows.count == 1)

        // The file is overwritten under the open connection, so the next fetch itself fails.
        let garbage = Data(repeating: 0xFF, count: 64 * 1024)
        try garbage.write(to: url)
        for suffix in ["-wal", "-shm"] where FileManager.default.fileExists(atPath: url.path + suffix) {
            try garbage.write(to: URL(fileURLWithPath: url.path + suffix))
        }
        controller.container.viewContext.reset()

        #expect(repo.loadIfReadable() == nil)
    }

    @Test func theEntityIsInTheMirroredModelWithItsFrozenAttributes() throws {
        let model = PersistenceController(inMemory: true).container.managedObjectModel
        let entity = try #require(model.entitiesByName[BookItemRepository.entityName])
        #expect(Set(entity.attributesByName.keys) == ["idString", "deviceKey", "payloadData", "updatedAt"])
        #expect(entity.attributesByName["payloadData"]?.allowsExternalBinaryDataStorage == false)
    }

    // MARK: - Helpers

    private func bytes(_ text: String) -> Data {
        Data(text.utf8)
    }

    /// One row as the mirror would leave it, written straight into the store.
    private func insertRow(_ controller: PersistenceController, _ idString: String, device: String,
                           payload: Data?, at date: Date) throws {
        let context = controller.container.viewContext
        let record = NSEntityDescription.insertNewObject(forEntityName: BookItemRepository.entityName, into: context)
        record.setValue(idString, forKey: "idString")
        record.setValue(device, forKey: "deviceKey")
        record.setValue(payload, forKey: "payloadData")
        record.setValue(date, forKey: "updatedAt")
        try context.save()
    }

    /// Every stored row, as stored.
    private func rawRows(_ controller: PersistenceController) throws
        -> [(idString: String?, deviceKey: String?, payload: Data?, updatedAt: Date?)] {
        let request = NSFetchRequest<NSManagedObject>(entityName: BookItemRepository.entityName)
        return try controller.container.viewContext.fetch(request).map {
            ($0.value(forKey: "idString") as? String, $0.value(forKey: "deviceKey") as? String,
             $0.value(forKey: "payloadData") as? Data, $0.value(forKey: "updatedAt") as? Date)
        }
    }
}
