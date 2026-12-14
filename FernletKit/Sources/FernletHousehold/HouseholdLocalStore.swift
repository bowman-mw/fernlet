// HouseholdLocalStore.swift
// FernletHousehold
//
// Where one phone keeps its household between launches (plan section 6, "Local copies"): one Core
// Data store of its own for the rows, what each shelf holds and the small state; photos beside it as
// files; and the name key and key ring in the keychain and nowhere else.
//
// Nothing here is mirrored to iCloud, and the folder is always left out of device backups, whatever
// the person chose for the rest of the app: "Apple stores them only in sealed form" would not be
// true of a household that rode along in an ordinary backup. The store file and every photo are
// written with complete file protection, and the keychain item can be read only while the phone is
// unlocked and never leaves this device (plan section 11, "Keys").

import CoreData
import FernletDomainModel
import FernletFoundation
import Foundation
import Security
import Synchronization

/// Why the household's local store refused something or could not finish it.
public nonisolated enum HouseholdLocalStoreError: Error, Equatable, Sendable {
    /// No folder could be found for the store, or it could not be kept out of device backups.
    case noFolder
    /// The store file is not open (the phone locked, or the disk is full). Nothing was written.
    case storeUnavailable
    /// The keychain could not be read just now. The secrets may well be there; nothing was changed.
    case secretsUnavailable
    /// The secrets could not be written to the keychain, so nothing else was written either.
    case secretsNotSaved
    /// A stored row lacks a column it is always written with.
    case damaged
    /// More rows, holdings or photos than the store's named limits allow.
    case overLimit
    /// The photo is empty or larger than ``HouseholdBounds/maxPhotoBytes``.
    case photoSize
    /// The photo's bytes do not have the digest they were handed over under.
    case photoDigest
    /// Part of a wipe did not finish. Every other part was still carried out.
    case wipeIncomplete
}

/// What reading the secrets found.
nonisolated enum HouseholdSecretsRead: Equatable, Sendable {
    /// The secrets.
    case found(Data)
    /// There are none.
    case absent
    /// They could not be read just now (the phone is locked, or the keychain failed).
    case unreadable
}

/// Where the name key and the key ring are kept: the keychain on a phone, plain memory for a store
/// that is itself in memory.
nonisolated protocol HouseholdSecretKeeping: Sendable {
    /// The stored secrets.
    func read() -> HouseholdSecretsRead
    /// Replaces the stored secrets. Returns whether they were written.
    func write(_ secrets: Data) -> Bool
    /// Removes the stored secrets. Returns whether they are gone.
    func remove() -> Bool
}

/// The secrets as one keychain item: readable only while the phone is unlocked, kept on this device
/// only, never part of iCloud Keychain.
nonisolated struct HouseholdKeychainSecrets: HouseholdSecretKeeping {
    /// The item's account (a frozen token).
    static let account = "secrets"
    /// The keychain service the item lives under.
    let service: String

    func read() -> HouseholdSecretsRead {
        switch KeychainItem.loadDistinguishingAbsence(account: Self.account, service: service, synchronizable: .local) {
        case .found(let data): return .found(data)
        case .absent: return .absent
        case .unreadable: return .unreadable
        }
    }

    /// An existing item is updated in place, which the keychain does as one step, so a crash cannot
    /// leave the phone without its keys. Only a first write adds an item.
    func write(_ secrets: Data) -> Bool {
        let updated = KeychainItem.updateReportingStatus(secrets, account: Self.account, service: service,
                                                         synchronizable: .local)
        guard updated != errSecSuccess else { return true }
        guard updated == errSecItemNotFound else { return false }
        let added = KeychainItem.store(secrets, account: Self.account, service: service,
                                       accessibility: kSecAttrAccessibleWhenUnlockedThisDeviceOnly)
        return added == errSecSuccess
    }

    func remove() -> Bool {
        KeychainItem.deleteReportingStatus(account: Self.account, service: service) == errSecSuccess
    }
}

/// The secrets held in memory for this process only: an in-memory store, and tests.
nonisolated final class HouseholdMemorySecrets: HouseholdSecretKeeping {
    private let held = Mutex<Data?>(nil)

    func read() -> HouseholdSecretsRead {
        held.withLock { secrets in
            guard let secrets else { return .absent }
            return .found(secrets)
        }
    }

    func write(_ secrets: Data) -> Bool {
        held.withLock { $0 = secrets }
        return true
    }

    func remove() -> Bool {
        held.withLock { $0 = nil }
        return true
    }
}

/// The store's Core Data model, built in code: four entities and no relationships.
nonisolated enum HouseholdStoreModel {
    /// The model's version, written into the store's metadata.
    static let version = "FernletHousehold.v1"
    /// One row, under its record name, exactly as written.
    static let rowEntity = "HouseholdRowEntity"
    /// What one shelf holds under one record name.
    static let holdingEntity = "HouseholdHoldingEntity"
    /// The small state. One row at most.
    static let metaEntity = "HouseholdMetaEntity"
    /// One of the person's private zones, as one block, or what passes only in person, as another. One row
    /// a key at most.
    static let drawerEntity = "HouseholdDrawerEntity"

    /// A fresh model. One is made per store: a model belongs to the coordinator it is given to.
    static func make() -> NSManagedObjectModel {
        let model = NSManagedObjectModel()
        model.entities = [makeRowEntity(), makeHoldingEntity(), makeMetaEntity(), makeDrawerEntity()]
        model.versionIdentifiers = [version]
        return model
    }

    /// `name` (indexed) and `bytes`. One row per name is the store's own fetch-then-write, not a
    /// uniqueness constraint, as with the app's other code-built stores.
    private static func makeRowEntity() -> NSEntityDescription {
        let entity = makeEntity(rowEntity, [
            CoreDataModelBuilding.makeAttribute("name", type: .stringAttributeType),
            CoreDataModelBuilding.makeAttribute("bytes", type: .binaryDataAttributeType)
        ])
        entity.indexes = [makeIndex("householdRowByName", on: entity, ["name"])]
        return entity
    }

    /// `shelf` (16 bytes) and `name`, indexed together, then the holding's four optional fields.
    /// `stamp` is the stamp's own 20-byte form.
    private static func makeHoldingEntity() -> NSEntityDescription {
        let entity = makeEntity(holdingEntity, [
            CoreDataModelBuilding.makeAttribute("shelf", type: .binaryDataAttributeType),
            CoreDataModelBuilding.makeAttribute("name", type: .stringAttributeType),
            CoreDataModelBuilding.makeAttribute("digest", type: .binaryDataAttributeType),
            CoreDataModelBuilding.makeAttribute("stamp", type: .binaryDataAttributeType),
            CoreDataModelBuilding.makeAttribute("keyID", type: .binaryDataAttributeType),
            CoreDataModelBuilding.makeAttribute("changeTag", type: .stringAttributeType)
        ])
        entity.indexes = [makeIndex("householdHoldingByShelfAndName", on: entity, ["shelf", "name"])]
        return entity
    }

    private static func makeMetaEntity() -> NSEntityDescription {
        makeEntity(metaEntity, [CoreDataModelBuilding.makeAttribute("meta", type: .binaryDataAttributeType)])
    }

    private static func makeDrawerEntity() -> NSEntityDescription {
        makeEntity(drawerEntity, [
            CoreDataModelBuilding.makeAttribute("zone", type: .stringAttributeType),
            CoreDataModelBuilding.makeAttribute("state", type: .binaryDataAttributeType)
        ])
    }

    private static func makeEntity(_ name: String, _ attributes: [NSAttributeDescription]) -> NSEntityDescription {
        let entity = NSEntityDescription()
        entity.name = name
        entity.managedObjectClassName = NSStringFromClass(NSManagedObject.self)
        entity.properties = attributes
        return entity
    }

    private static func makeIndex(_ name: String, on entity: NSEntityDescription,
                                  _ attributes: [String]) -> NSFetchIndexDescription {
        let elements = attributes.compactMap { entity.propertiesByName[$0] }.map {
            NSFetchIndexElementDescription(property: $0, collationType: .binary)
        }
        return NSFetchIndexDescription(name: name, elements: elements)
    }
}

/// One phone's household, written down.
///
/// - **Rows, holdings, small state**: a Core Data store of its own (`Household.sqlite` in the
///   `Household` folder of Application Support). It has no CloudKit options and no persistent
///   history, and on a phone its file carries complete file protection.
/// - **Photos**: files in the `Photos` folder beside it, named by the lower-case hex of their
///   digest, written with complete file protection.
/// - **Secrets** (the name key and the key ring): one keychain item under ``keychainService``,
///   readable only while the phone is unlocked, on this device only. They are never written into
///   the Core Data store.
/// - **Backups**: the folder, the store file and every photo are marked as left out of device
///   backups each time the store opens and after every photo write. This is not a setting.
///
/// ``wipe()`` removes all of it: the rows, the store file they lived in, the photos and the
/// keychain item.
///
/// Every Core Data and keychain call runs inside the one private-queue context's `performAndWait`,
/// so calls from any thread are taken one at a time. `Sendable`, checked: every stored property is
/// a `let` of a `Sendable` type.
public nonisolated final class HouseholdLocalStore: HouseholdStoring, Sendable {
    /// The keychain service the secrets live under (a frozen token).
    public nonisolated static let keychainService = "com.fernlet.household"
    /// The store's folder inside Application Support.
    static let folderName = "Household"
    /// The store file's name.
    static let storeFileName = "Household.sqlite"
    /// The photos folder's name, inside the store's folder.
    static let photosFolderName = "Photos"
    /// How many names one fetch asks for.
    static let fetchChunk = 400
    /// The most holdings the store keeps: a full shelf for every member a household may ever have had.
    static let maxHoldings = HouseholdBounds.maxRowsPerShelf * HouseholdBounds.maxRosterStatements
    /// The most photos an in-memory store keeps.
    static let maxMemoryPhotos = 256
    /// The longest digest a photo may be filed under, in bytes.
    static let maxDigestBytes = 64

    private let context: NSManagedObjectContext
    private let secrets: any HouseholdSecretKeeping
    private let storeURL: URL
    /// The photos folder, or `nil` for an in-memory store, whose photos are in ``memoryPhotos``.
    private let photosDirectory: URL?
    private let memoryPhotos = Mutex<[String: Data]>([:])

    /// Opens the store, making it when there is none.
    ///
    /// - Parameters:
    ///   - inMemory: `true` keeps everything in memory, secrets included: nothing touches the disk
    ///     or the keychain. For previews and tests.
    ///   - directory: The store's own folder, in place of `Household` in Application Support. The
    ///     seam tests use for a store on disk.
    ///   - keychainService: The keychain service for the secrets. Tests pass one of their own.
    public convenience init(inMemory: Bool = false, directory: URL? = nil,
                            keychainService: String = HouseholdLocalStore.keychainService) throws {
        if inMemory {
            try self.init(inMemory: true, directory: nil, secrets: HouseholdMemorySecrets())
        } else {
            try self.init(inMemory: false, directory: directory,
                          secrets: HouseholdKeychainSecrets(service: keychainService))
        }
    }

    /// Opens the store with the secrets kept wherever `secrets` keeps them.
    init(inMemory: Bool, directory: URL?, secrets: any HouseholdSecretKeeping) throws {
        self.secrets = secrets
        if inMemory {
            storeURL = URL(fileURLWithPath: "/dev/null")
            photosDirectory = nil
        } else {
            let folder = try Self.preparedFolder(directory)
            storeURL = folder.appendingPathComponent(Self.storeFileName)
            photosDirectory = folder.appendingPathComponent(Self.photosFolderName, isDirectory: true)
        }
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: HouseholdStoreModel.make())
        try Self.attachStore(to: coordinator, at: storeURL)
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        context.mergePolicy = NSMergePolicy(merge: .mergeByPropertyObjectTrumpMergePolicyType)
        context.undoManager = nil
        self.context = context
        keepFilesOutOfBackups()
    }

    // MARK: - Opening

    /// The store's folder with its photos folder inside, both made if missing, and the store's folder
    /// marked as left out of device backups before anything is written into it.
    private static func preparedFolder(_ directory: URL?) throws -> URL {
        let files = FileManager.default
        let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let folder = directory ?? support?.appendingPathComponent(folderName, isDirectory: true) else {
            throw HouseholdLocalStoreError.noFolder
        }
        try files.createDirectory(at: folder.appendingPathComponent(photosFolderName, isDirectory: true),
                                  withIntermediateDirectories: true)
        var target = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try target.setResourceValues(values)
        target.removeAllCachedResourceValues()
        guard try target.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
            throw HouseholdLocalStoreError.noFolder
        }
        return folder
    }

    /// Adds the store's one SQLite file to `coordinator`: local only, never mirrored, and on a phone
    /// under complete file protection.
    private static func attachStore(to coordinator: NSPersistentStoreCoordinator, at url: URL) throws {
        guard coordinator.persistentStores.isEmpty else { return }
        let description = NSPersistentStoreDescription(url: url)
        description.type = NSSQLiteStoreType
        description.shouldAddStoreAsynchronously = false
        description.shouldMigrateStoreAutomatically = true
        description.shouldInferMappingModelAutomatically = true
        // Never set: this store is not mirrored to iCloud.
        description.cloudKitContainerOptions = nil
        #if os(iOS)
        description.setOption(FileProtectionType.complete as NSString, forKey: NSPersistentStoreFileProtectionKey)
        #endif
        var failure: (any Error)?
        coordinator.addPersistentStore(with: description) { _, error in failure = error }
        if let failure { throw failure }
        guard !coordinator.persistentStores.isEmpty else { throw HouseholdLocalStoreError.storeUnavailable }
    }

    /// Marks the store's folder, the store file with its sidecars and the photos folder as left out
    /// of device backups. Always, not by preference. Nothing to do for an in-memory store.
    private func keepFilesOutOfBackups() {
        guard let photosDirectory else { return }
        BackupExclusion.apply(fileURL: storeURL.deletingLastPathComponent(), excluded: true)
        BackupExclusion.apply(storeURL: storeURL, excluded: true, includeSupportDir: true)
        BackupExclusion.apply(fileURL: photosDirectory, excluded: true)
    }

    /// Makes sure the store file is open, opening it again if a wipe could not put it back.
    private func requireStore() throws {
        guard let coordinator = context.persistentStoreCoordinator else {
            throw HouseholdLocalStoreError.storeUnavailable
        }
        try Self.attachStore(to: coordinator, at: storeURL)
    }

    // MARK: - Reading

    /// The stored replica, or `nil` when there is no small state or there are no secrets.
    ///
    /// Throws ``HouseholdLocalStoreError/secretsUnavailable`` when the keychain cannot be read just
    /// now, so a locked phone is never mistaken for a phone with no household.
    public func load() throws -> HouseholdPersistedState? {
        try context.performAndWait { () throws -> HouseholdPersistedState? in
            try requireStore()
            defer { context.reset() }
            guard let meta = try storedMeta()?.value(forKey: "meta") as? Data else { return nil }
            let secretBytes: Data
            switch secrets.read() {
            case .found(let data): secretBytes = data
            case .absent: return nil
            case .unreadable: throw HouseholdLocalStoreError.secretsUnavailable
            }
            return HouseholdPersistedState(meta: meta, secrets: secretBytes, rows: try storedRows(),
                                           holdings: try storedHoldings())
        }
    }

    /// The household's secrets alone, whether or not the rest of the store is there: after Fernlet was
    /// deleted and put back the keychain may still hold them while the store is gone, and the device
    /// begins again from its person's shelf (``HouseholdReplica/init(beginningAgainFrom:device:now:)``).
    /// `nil` when there are none, or they were written before step 2c. Throws
    /// ``HouseholdLocalStoreError/secretsUnavailable`` when the keychain cannot be read just now.
    public func keptSecrets() throws -> HouseholdKeptSecrets? {
        try context.performAndWait { () throws -> HouseholdKeptSecrets? in
            switch secrets.read() {
            case .found(let data): return HouseholdKeptSecrets(data)
            case .absent: return nil
            case .unreadable: throw HouseholdLocalStoreError.secretsUnavailable
            }
        }
    }

    private func storedMeta() throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: HouseholdStoreModel.metaEntity)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }

    private func storedRows() throws -> [String: Data] {
        let request = NSFetchRequest<NSManagedObject>(entityName: HouseholdStoreModel.rowEntity)
        request.fetchLimit = HouseholdBounds.maxRowsPerPhone + 1
        request.returnsObjectsAsFaults = false
        let objects = try context.fetch(request)
        guard objects.count <= HouseholdBounds.maxRowsPerPhone else { throw HouseholdLocalStoreError.overLimit }
        var rows = [String: Data](minimumCapacity: objects.count)
        for object in objects {
            guard let name = object.value(forKey: "name") as? String,
                  let bytes = object.value(forKey: "bytes") as? Data else { throw HouseholdLocalStoreError.damaged }
            rows[name] = bytes
        }
        return rows
    }

    private func storedHoldings() throws -> [HouseholdHoldingKey: HouseholdHolding] {
        let request = NSFetchRequest<NSManagedObject>(entityName: HouseholdStoreModel.holdingEntity)
        request.fetchLimit = Self.maxHoldings + 1
        request.returnsObjectsAsFaults = false
        let objects = try context.fetch(request)
        guard objects.count <= Self.maxHoldings else { throw HouseholdLocalStoreError.overLimit }
        var holdings = [HouseholdHoldingKey: HouseholdHolding](minimumCapacity: objects.count)
        for object in objects {
            guard let shelfBytes = object.value(forKey: "shelf") as? Data, let shelf = HouseholdMemberID(shelfBytes),
                  let name = object.value(forKey: "name") as? String else { throw HouseholdLocalStoreError.damaged }
            holdings[HouseholdHoldingKey(shelf: shelf, name: name)] = try Self.holding(from: object)
        }
        return holdings
    }

    private static func holding(from object: NSManagedObject) throws -> HouseholdHolding {
        var stamp: HouseholdStamp?
        if let stampBytes = object.value(forKey: "stamp") as? Data {
            var reader = HouseholdByteReader(stampBytes)
            guard let read = try? HouseholdStamp.read(from: &reader), (try? reader.finish()) != nil else {
                throw HouseholdLocalStoreError.damaged
            }
            stamp = read
        }
        var keyID: HouseholdKeyID?
        if let keyBytes = object.value(forKey: "keyID") as? Data {
            guard let read = HouseholdKeyID(keyBytes) else { throw HouseholdLocalStoreError.damaged }
            keyID = read
        }
        return HouseholdHolding(digest: object.value(forKey: "digest") as? Data, stamp: stamp, keyID: keyID,
                                changeTag: object.value(forKey: "changeTag") as? String)
    }

    // MARK: - Writing

    /// Writes changes down: rows and holdings (`nil` deletes), the small state and the secrets, in
    /// one save. When anything fails nothing is kept: the Core Data changes are rolled back, and the
    /// keychain item is put back as it was.
    public func apply(_ changes: HouseholdStoreChanges) throws {
        guard !changes.isEmpty else { return }
        guard changes.rows.count <= HouseholdBounds.maxRowsPerPhone,
              changes.holdings.count <= Self.maxHoldings else { throw HouseholdLocalStoreError.overLimit }
        try context.performAndWait {
            try requireStore()
            defer { context.reset() }
            do {
                try stage(rows: changes.rows)
                try stage(holdings: changes.holdings)
                if let meta = changes.meta { try stage(meta: meta) }
                try checkLimits()
                try save(withSecrets: changes.secrets)
            } catch {
                context.rollback()
                throw error
            }
        }
    }

    /// Writes the secrets, if they changed, then saves. The keychain goes first because it is the
    /// part that can be put back: when the save fails, the item is returned to what it held.
    private func save(withSecrets changed: Data?) throws {
        guard let changed else {
            if context.hasChanges { try context.save() }
            return
        }
        let before = secrets.read()
        guard before != .unreadable, secrets.write(changed) else { throw HouseholdLocalStoreError.secretsNotSaved }
        do {
            if context.hasChanges { try context.save() }
        } catch {
            var restored = true
            switch before {
            case .found(let old): restored = secrets.write(old)
            case .absent: restored = secrets.remove()
            case .unreadable: break
            }
            guard restored else { throw HouseholdLocalStoreError.secretsNotSaved }
            throw error
        }
    }

    /// Refuses a change that would leave more rows or holdings than ``load()`` is willing to read.
    private func checkLimits() throws {
        let rows = try context.count(for: NSFetchRequest<NSManagedObject>(entityName: HouseholdStoreModel.rowEntity))
        guard rows <= HouseholdBounds.maxRowsPerPhone else { throw HouseholdLocalStoreError.overLimit }
        let holdings = try context.count(for: NSFetchRequest<NSManagedObject>(entityName: HouseholdStoreModel.holdingEntity))
        guard holdings <= Self.maxHoldings else { throw HouseholdLocalStoreError.overLimit }
    }

    private func stage(rows: [String: Data?]) throws {
        let names = Array(rows.keys)
        // R2: bounded by the number of names, itself checked against maxRowsPerPhone.
        for start in stride(from: 0, to: names.count, by: Self.fetchChunk) {
            let chunk = Array(names[start ..< min(start + Self.fetchChunk, names.count)])
            let stored = try storedObjects(HouseholdStoreModel.rowEntity, shelf: nil, names: chunk)
            for name in chunk {
                guard let bytes = rows[name] ?? nil else {
                    if let object = stored[name] { context.delete(object) }
                    continue
                }
                let object = stored[name] ?? insert(HouseholdStoreModel.rowEntity)
                object.setValue(name, forKey: "name")
                object.setValue(bytes, forKey: "bytes")
            }
        }
    }

    private func stage(holdings: [HouseholdHoldingKey: HouseholdHolding?]) throws {
        var namesByShelf: [HouseholdMemberID: [String]] = [:]
        for key in holdings.keys {
            namesByShelf[key.shelf, default: []].append(key.name)
        }
        for (shelf, names) in namesByShelf {
            // R2: bounded by the number of names, itself checked against maxHoldings.
            for start in stride(from: 0, to: names.count, by: Self.fetchChunk) {
                let chunk = Array(names[start ..< min(start + Self.fetchChunk, names.count)])
                let stored = try storedObjects(HouseholdStoreModel.holdingEntity, shelf: shelf, names: chunk)
                for name in chunk {
                    guard let holding = holdings[HouseholdHoldingKey(shelf: shelf, name: name)] ?? nil else {
                        if let object = stored[name] { context.delete(object) }
                        continue
                    }
                    let object = stored[name] ?? insert(HouseholdStoreModel.holdingEntity)
                    object.setValue(shelf.bytes, forKey: "shelf")
                    object.setValue(name, forKey: "name")
                    Self.write(holding, to: object)
                }
            }
        }
    }

    private static func write(_ holding: HouseholdHolding, to object: NSManagedObject) {
        var stampBytes: Data?
        if let stamp = holding.stamp {
            var writer = HouseholdByteWriter()
            stamp.write(to: &writer)
            stampBytes = writer.bytes
        }
        object.setValue(holding.digest, forKey: "digest")
        object.setValue(stampBytes, forKey: "stamp")
        object.setValue(holding.keyID?.bytes, forKey: "keyID")
        object.setValue(holding.changeTag, forKey: "changeTag")
    }

    private func stage(meta: Data) throws {
        let object = try storedMeta() ?? insert(HouseholdStoreModel.metaEntity)
        object.setValue(meta, forKey: "meta")
    }

    /// The stored objects of `entity` with these names (on `shelf`, for holdings), by name. A second
    /// object under one name is deleted, so one name is one row.
    private func storedObjects(_ entity: String, shelf: HouseholdMemberID?,
                               names: [String]) throws -> [String: NSManagedObject] {
        guard !names.isEmpty else { return [:] }
        let request = NSFetchRequest<NSManagedObject>(entityName: entity)
        // What this save staged already is never among them: one save names each row, and each holding of a
        // shelf, once. Leaving it out keeps a large save from looking through everything staged at each chunk.
        request.includesPendingChanges = false
        if let shelf {
            request.predicate = NSPredicate(format: "shelf == %@ AND name IN %@", shelf.bytes as NSData, names)
        } else {
            request.predicate = NSPredicate(format: "name IN %@", names)
        }
        var byName: [String: NSManagedObject] = [:]
        for object in try context.fetch(request) {
            guard let name = object.value(forKey: "name") as? String, byName[name] == nil else {
                context.delete(object)
                continue
            }
            byName[name] = object
        }
        return byName
    }

    private func insert(_ entity: String) -> NSManagedObject {
        NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
    }

    // MARK: - Photos

    /// The file name a photo is kept under: its digest in lower-case hex.
    private static func photoFileName(_ digest: Data) -> String? {
        guard !digest.isEmpty, digest.count <= maxDigestBytes else { return nil }
        return HouseholdHex.string(digest)
    }

    /// The photo with this digest, if held. `nil` also when the file cannot be read just now.
    public func photo(digest: Data) -> Data? {
        guard let name = Self.photoFileName(digest) else { return nil }
        guard let photosDirectory else { return memoryPhotos.withLock { $0[name] } }
        let url = photosDirectory.appendingPathComponent(name)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= HouseholdBounds.maxPhotoBytes else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Keeps a photo under its digest. Refuses one that is empty, larger than
    /// ``HouseholdBounds/maxPhotoBytes``, or whose bytes do not have that digest.
    public func savePhoto(_ photo: Data, digest: Data) throws {
        guard !photo.isEmpty, photo.count <= HouseholdBounds.maxPhotoBytes else {
            throw HouseholdLocalStoreError.photoSize
        }
        guard let name = Self.photoFileName(digest), HouseholdSealer.photoDigest(photo) == digest else {
            throw HouseholdLocalStoreError.photoDigest
        }
        guard let photosDirectory else {
            let kept = memoryPhotos.withLock { photos -> Bool in
                guard photos[name] != nil || photos.count < Self.maxMemoryPhotos else { return false }
                photos[name] = photo
                return true
            }
            guard kept else { throw HouseholdLocalStoreError.overLimit }
            return
        }
        try FileManager.default.createDirectory(at: photosDirectory, withIntermediateDirectories: true)
        let url = photosDirectory.appendingPathComponent(name)
        try photo.write(to: url, options: [.atomic, .completeFileProtection])
        // An atomic write makes a new file, which starts without the flag: set it again each time.
        BackupExclusion.apply(fileURL: photosDirectory, excluded: true)
        BackupExclusion.apply(fileURL: url, excluded: true)
    }

    // MARK: - Wiping

    /// Removes the household from this phone: the keychain item, every row, holding and the small
    /// state, the store file they lived in, and every photo. The store stays usable and is empty.
    ///
    /// Every part is attempted whatever happens to the others; if any part did not finish this
    /// throws ``HouseholdLocalStoreError/wipeIncomplete`` once all have been tried.
    public func wipe() throws {
        let storeIsClean = context.performAndWait { () -> Bool in
            let secretsGone = secrets.remove()
            let rowsGone = removeAllRows()
            let fileRebuilt = rebuildStoreFile()
            return secretsGone && rowsGone && fileRebuilt
        }
        let photosGone = removeAllPhotos()
        keepFilesOutOfBackups()
        guard storeIsClean, photosGone else { throw HouseholdLocalStoreError.wipeIncomplete }
    }

    /// Removes what a household left in its ordinary places on this phone, when no store is open: the
    /// keychain item, and the folder with the store and photos if there is one. A phone that never had a
    /// household gets no folder from it. Returns whether everything is gone.
    ///
    /// - Parameters:
    ///   - directory: The store's own folder, in place of `Household` in Application Support.
    ///   - keychainService: The keychain service for the secrets.
    public static func wipeOrdinaryPlaces(directory: URL? = nil,
                                          keychainService: String = HouseholdLocalStore.keychainService) -> Bool {
        let secretsGone = HouseholdKeychainSecrets(service: keychainService).remove()
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        guard let folder = directory ?? support?.appendingPathComponent(folderName, isDirectory: true),
              FileManager.default.fileExists(atPath: folder.path) else { return secretsGone }
        do {
            // The whole folder, the store's file, its sidecars and the photos: no store is open, and one
            // that cannot be opened (damaged, or from a newer build) goes all the same. Nothing is left that
            // says a household was here.
            try FileManager.default.removeItem(at: folder)
            return secretsGone
        } catch {
            return false
        }
    }

    /// Deletes every object of the four entities without loading any. Returns whether all went.
    private func removeAllRows() -> Bool {
        context.reset()
        var allGone = true
        let entities = [HouseholdStoreModel.rowEntity, HouseholdStoreModel.holdingEntity, HouseholdStoreModel.metaEntity,
                        HouseholdStoreModel.drawerEntity]
        for entity in entities {
            let request = NSBatchDeleteRequest(fetchRequest: NSFetchRequest<NSFetchRequestResult>(entityName: entity))
            do {
                try requireStore()
                try context.execute(request)
            } catch {
                allGone = false
            }
        }
        context.reset()
        return allGone
    }

    /// Destroys the store file and puts an empty one in its place, so deleted rows do not linger in
    /// the file's free pages or its write-ahead log. Returns whether the file was replaced; when the
    /// old file could not be taken off the coordinator it is left as it is, with its rows deleted.
    private func rebuildStoreFile() -> Bool {
        guard let coordinator = context.persistentStoreCoordinator else { return false }
        context.reset()
        for store in coordinator.persistentStores {
            do { try coordinator.remove(store) } catch { return false }
        }
        var rebuilt = true
        if photosDirectory != nil {
            do {
                try coordinator.destroyPersistentStore(at: storeURL, type: .sqlite)
            } catch {
                rebuilt = false
            }
        }
        do {
            try Self.attachStore(to: coordinator, at: storeURL)
        } catch {
            // The next call opens the file again (`requireStore()`); nothing saves against no store.
            rebuilt = false
        }
        return rebuilt
    }

    /// Removes the photos folder with everything in it and makes it again, empty.
    private func removeAllPhotos() -> Bool {
        guard let photosDirectory else {
            memoryPhotos.withLock { $0.removeAll() }
            return true
        }
        let files = FileManager.default
        do {
            if files.fileExists(atPath: photosDirectory.path) { try files.removeItem(at: photosDirectory) }
            try files.createDirectory(at: photosDirectory, withIntermediateDirectories: true)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - The drawer

extension HouseholdLocalStore: HouseholdDrawerStoring {
    /// The block kept for one of the person's private zones, or `nil` when there is none.
    public func loadDrawer(_ zone: HouseholdDrawerZone) throws -> Data? {
        try loadBlock(zone.rawValue)
    }

    /// Keeps a block. When it fails what was kept before stays.
    public func saveDrawer(_ data: Data, zone: HouseholdDrawerZone) throws {
        try saveBlock(data, key: zone.rawValue)
    }

    // MARK: - Blocks by key

    /// The block kept under a key, or `nil` when there is none. One entity holds them all, so a wipe takes
    /// every one, whoever keeps it.
    func loadBlock(_ key: String) throws -> Data? {
        try context.performAndWait { () throws -> Data? in
            try requireStore()
            defer { context.reset() }
            return try storedBlock(key)?.value(forKey: "state") as? Data
        }
    }

    /// Keeps a block under a key. When it fails what was kept before stays.
    func saveBlock(_ data: Data, key: String) throws {
        try context.performAndWait {
            try requireStore()
            defer { context.reset() }
            do {
                let object = try storedBlock(key) ?? insert(HouseholdStoreModel.drawerEntity)
                object.setValue(key, forKey: "zone")
                object.setValue(data, forKey: "state")
                try context.save()
            } catch {
                context.rollback()
                throw error
            }
        }
    }

    private func storedBlock(_ key: String) throws -> NSManagedObject? {
        let request = NSFetchRequest<NSManagedObject>(entityName: HouseholdStoreModel.drawerEntity)
        request.predicate = NSPredicate(format: "zone == %@", key)
        request.fetchLimit = 1
        return try context.fetch(request).first
    }
}
