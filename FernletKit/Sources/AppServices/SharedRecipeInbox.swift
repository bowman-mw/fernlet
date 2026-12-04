import Foundation
import os

/// One thing shared to Fernlet from the share sheet, waiting for its recipe review: a web page (with
/// what Safari already loaded of it), a link, a caption's text, or up to 20 pictures.
///
/// Written by `FernletShareExtension` as `<id>.json` in the App-Group inbox
/// (``SharedRecipeInbox``); read, and removed once reviewed or discarded, by the app. Every field
/// but `id` and `createdAt` is optional, and the app treats each as untrusted input: a share can
/// come from any app, and a page's text and recipe data are whatever the page says.
///
/// **DELIBERATE TWIN — keep in sync with `SharedRecipeInboxRecord` in
/// `App/FernletShareExtension/SharedRecipeInboxWriter.swift`.** The share extension links no
/// FernletKit products, so it hand-copies this type. `FernletTests/SharedRecipeInboxMirrorTests`
/// reads both source files and fails when the fields or the limits drift.
public struct SharedRecipeInboxRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    /// The shared page's or video's address (http or https), or nil for bare text or a photo.
    public var urlString: String?
    /// The page's title as Safari gave it.
    public var title: String?
    /// The page's schema.org JSON-LD blocks, read by Safari from the page it already loaded.
    public var jsonLD: [String]?
    /// The page's visible text, read by Safari from the page it already loaded.
    public var pageText: String?
    /// The page's main picture address (`og:image`), never fetched by the extension.
    public var pageImageURLString: String?
    /// Shared plain text that is more than a link: a video's caption, or a recipe someone selected.
    public var text: String?
    /// The file name, beside the record, of the first shared photo or screenshot (`<id>.jpg`). The
    /// only photo field a record written before several pictures were supported carries.
    public var photoFileName: String?
    /// The file names, beside the record, of every shared picture in share order: `<id>.jpg`, then
    /// `<id>-02.jpg` up to `<id>-20.jpg`. Nil in a record with no picture and in an older record,
    /// whose one picture is ``photoFileName``. Never opened on trust: see ``SharedRecipeInbox/photos(for:)``.
    public var photoFileNames: [String]?

    public init(
        id: UUID = UUID(), createdAt: Date = Date(), urlString: String? = nil, title: String? = nil,
        jsonLD: [String]? = nil, pageText: String? = nil, pageImageURLString: String? = nil,
        text: String? = nil, photoFileName: String? = nil, photoFileNames: [String]? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.urlString = urlString
        self.title = title
        self.jsonLD = jsonLD
        self.pageText = pageText
        self.pageImageURLString = pageImageURLString
        self.text = text
        self.photoFileName = photoFileName
        self.photoFileNames = photoFileNames
    }

    /// The shared address, when it is a web address within the size limit.
    public var url: URL? {
        guard let urlString, urlString.utf8.count <= SharedRecipeInbox.maxURLByteCount,
              let url = URL(string: urlString), let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        return url
    }
}

/// The App-Group inbox the share extension leaves shared recipes in, one file per share.
///
/// `SharedRecipeImports/Inbox/<id>.json` inside `group.MBO.Fernlet`, with the share's pictures beside
/// it (`<id>.jpg`, then `<id>-02.jpg` up to `<id>-20.jpg`), falling back to Application Support, then
/// tmp, when the group container is unavailable (unit tests). Each file is written once, atomically,
/// by the extension and only read or deleted here, so there is no shared file to coordinate: the two
/// processes never rewrite the same bytes.
///
/// Everything read is bounded where it enters (R3): the number of files listed, each file's size,
/// each field's length, and the number and total size of a record's pictures, because another
/// process fills this directory while the app is closed. A record older than ``maxAge`` is removed
/// unread. ``clear()`` is the Delete Everything hook.
///
/// A picture is opened only under a name this type would generate for the record's id at that place
/// in the list (``photos(for:)``): a name in the JSON is compared, never used as a path. Everything
/// that deletes a record (``remove(_:)``, ``purgeExpired(now:)``, ``clear()`` and the eviction in
/// ``save(_:photos:)``) deletes every picture file the record could own, and with it the note the
/// app keeps beside the record about its review (`<id>.review`, ``SharedRecipeReviewNote``). The
/// extension knows nothing of that note: one it leaves behind when it evicts a record is no live
/// record's file, so the next ``purgeExpired(now:)`` removes it.
///
/// **DELIBERATE TWIN — keep in sync with `SharedRecipeInboxWriter` in
/// `App/FernletShareExtension/SharedRecipeInboxWriter.swift`**: the directory, the fallback chain,
/// the JSON coder configuration and every limit below must match
/// (`FernletTests/SharedRecipeInboxMirrorTests`).
public struct SharedRecipeInbox {
    static let appGroupIdentifier = "group.MBO.Fernlet"

    /// Most records kept; the extension evicts the oldest past this, and the app lists no more.
    public static let maxRecords = 20
    /// Largest address acted on, in UTF-8 bytes (the import queue's limit).
    public static let maxURLByteCount = 2048
    /// Longest page title kept.
    public static let maxTitleCharacters = 300
    /// Most JSON-LD blocks kept from one page.
    public static let maxJSONLDBlocks = 32
    /// Most characters of JSON-LD kept from one page, across its blocks.
    public static let maxJSONLDCharacters = 512 * 1024
    /// Most characters of a page's visible text kept.
    public static let maxPageTextCharacters = 60_000
    /// Most characters of shared plain text kept.
    public static let maxTextCharacters = 8_000
    /// Largest record file read, in bytes: the limits above with room for JSON escaping.
    public static let maxRecordFileBytes = 4 * 1024 * 1024
    /// Largest photo file read, in bytes.
    public static let maxPhotoFileBytes = 6 * 1024 * 1024
    /// Most pictures one share carries; names past this are cut and never opened.
    public static let maxPhotos = 20
    /// Most picture bytes read for one share, across its pictures; one that would pass it is skipped.
    public static let maxPhotoBytesPerShare = 32 * 1024 * 1024
    /// Most directory entries looked at in one pass (R2): more than ``maxRecords`` records with
    /// ``maxPhotos`` pictures each, so a directory the extension keeps trimmed is always seen whole.
    public static let maxListedFiles = 1024
    /// How long an unreviewed share is kept.
    public static let maxAge: TimeInterval = 7 * 24 * 3600

    private static let logger = Logger(subsystem: "com.fernlet", category: "sharedRecipeInbox")

    /// Internal, not private: the review notes kept beside the records live in their own file
    /// (`SharedRecipeReviewNote.swift`).
    let fileManager: FileManager
    let directory: URL

    public init(fileManager: FileManager = .default, directory: URL? = nil) {
        self.fileManager = fileManager
        self.directory = directory ?? Self.defaultDirectory(fileManager: fileManager)
    }

    /// Every waiting record, oldest first, at most ``maxRecords``. Unreadable files are skipped and logged.
    public func records() -> [SharedRecipeInboxRecord] {
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        var result: [SharedRecipeInboxRecord] = []
        // R2: a directory another process fills is listed up to a fixed bound, and its records up to a
        // fixed multiple of the cap. Pictures are set aside first, so they cannot crowd records out.
        let recordNames = names.prefix(Self.maxListedFiles).filter { $0.hasSuffix(".json") }
        for name in recordNames.sorted().prefix(Self.maxRecords * 4) {
            guard let id = UUID(uuidString: String(name.dropLast(5))), let record = record(id: id) else { continue }
            result.append(record)
        }
        return Array(result.sorted { $0.createdAt < $1.createdAt }.suffix(Self.maxRecords))
    }

    /// The record `id` names, with every field cut to its limit, or nil when it is missing, too large or
    /// not a record.
    public func record(id: UUID) -> SharedRecipeInboxRecord? {
        let url = recordURL(id)
        guard let size = fileSize(url), size <= Self.maxRecordFileBytes,
              let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let record = try decoder.decode(SharedRecipeInboxRecord.self, from: data)
            guard record.id == id else { return nil }
            return Self.bounded(record)
        } catch {
            Self.logger.error("unreadable shared recipe record: \(String(describing: type(of: error)), privacy: .public)")
            return nil
        }
    }

    /// The record's shared pictures in share order, at most ``maxPhotos``.
    ///
    /// The names come from `photoFileNames`, or from `photoFileName` alone for a record written before
    /// several pictures were supported. A name is honoured only when it is exactly the one this type
    /// generates for the record's id at that place in the list, so nothing in the JSON can point the
    /// app at another file. A forged name, a missing file, one over ``maxPhotoFileBytes`` and one that
    /// would take the total past ``maxPhotoBytesPerShare`` are skipped; the rest keep their order.
    public func photos(for record: SharedRecipeInboxRecord) -> [Data] {
        var photos: [Data] = []
        var totalBytes = 0
        for name in Self.ownPhotoFileNames(of: record) {
            guard let photo = photoData(named: name, within: Self.maxPhotoBytesPerShare - totalBytes) else { continue }
            photos.append(photo)
            totalBytes += photo.count
        }
        return photos
    }

    /// The record's first shared picture, or nil when it has none: what ``photos(for:)`` would give
    /// first, without reading the others.
    public func photoData(for record: SharedRecipeInboxRecord) -> Data? {
        for name in Self.ownPhotoFileNames(of: record) {
            if let photo = photoData(named: name, within: Self.maxPhotoBytesPerShare) { return photo }
        }
        return nil
    }

    /// The bytes of the inbox file `name`, or nil when it is missing, empty, over ``maxPhotoFileBytes``
    /// or over `budget`. `name` is always one this type generated.
    private func photoData(named name: String, within budget: Int) -> Data? {
        let url = directory.appendingPathComponent(name)
        guard let size = fileSize(url), size > 0, size <= Self.maxPhotoFileBytes, size <= budget else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Removes one record, every picture of it and the app's review note of it
    /// (``SharedRecipeReviewNote``). True when no file of it remains. Removing a record that is
    /// already gone changes nothing and is true: the end of a review may be reported more than once.
    @discardableResult public func remove(_ id: UUID) -> Bool {
        var removedAll = true
        for name in [Self.recordFileName(id), Self.noteFileName(id)] + Self.allPhotoFileNames(id) {
            let url = directory.appendingPathComponent(name)
            guard fileManager.fileExists(atPath: url.path) else { continue }
            do { try fileManager.removeItem(at: url) } catch { removedAll = false }
        }
        return removedAll
    }

    /// Removes records older than ``maxAge`` with their pictures, and files that are not a readable
    /// record's. Each record is read once, however many pictures stand beside it.
    public func purgeExpired(now: Date = Date()) {
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        var isKeptByStem: [String: Bool] = [:]
        for name in names.prefix(Self.maxListedFiles) {
            let stem = String(name.prefix(36))
            let isKept = isKeptByStem[stem] ?? isLiveRecord(stem: stem, now: now)
            isKeptByStem[stem] = isKept
            if !isKept { removeStray(named: name) }
        }
    }

    /// Whether `stem` (a file name's first 36 characters) is the id of a readable record no older than
    /// ``maxAge``.
    private func isLiveRecord(stem: String, now: Date) -> Bool {
        guard let id = UUID(uuidString: stem), let record = record(id: id) else { return false }
        return now.timeIntervalSince(record.createdAt) <= Self.maxAge
    }

    /// Removes one expired or unreadable file, logging a failure: the file then waits for the next purge.
    private func removeStray(named name: String) {
        do {
            try fileManager.removeItem(at: directory.appendingPathComponent(name))
        } catch {
            Self.logger.error("shared recipe inbox purge failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Empties the inbox, records and pictures alike (Delete Everything). True when the directory is
    /// gone or empty afterwards.
    @discardableResult public func clear() -> Bool {
        guard fileManager.fileExists(atPath: directory.path) else { return true }
        do {
            try fileManager.removeItem(at: directory)
            return true
        } catch {
            Self.logger.error("shared recipe inbox clear failed: \(String(describing: type(of: error)), privacy: .public)")
            return false
        }
    }

    // MARK: - Writing (the extension's twin)

    /// Writes `record` with one picture, or none. See ``save(_:photos:)``.
    public func save(_ record: SharedRecipeInboxRecord, photo: Data? = nil) throws {
        try save(record, photos: photo.map { [$0] } ?? [])
    }

    /// Writes `record` and `photos` the way the extension does, then evicts the oldest records past
    /// ``maxRecords``. For the app's tests and for a page the app itself puts back to retry; the
    /// extension has its own writer.
    ///
    /// When pictures are given, the record's `photoFileName` and `photoFileNames` are set from the
    /// ones written (at most ``maxPhotos``, each non-empty and within ``maxPhotoFileBytes``), so a name
    /// always matches a file. With no pictures the record is written as it is. The pictures go first:
    /// a record never names a picture that is not there.
    ///
    /// - Returns: The record as written.
    @discardableResult
    public func save(_ record: SharedRecipeInboxRecord, photos: [Data]) throws -> SharedRecipeInboxRecord {
        let kept = photos.prefix(Self.maxPhotos).filter { !$0.isEmpty && $0.count <= Self.maxPhotoFileBytes }
        var written = record
        if !kept.isEmpty {
            let names = Array(Self.allPhotoFileNames(record.id).prefix(kept.count))
            written.photoFileName = names.first
            written.photoFileNames = names
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        let data = try encoder.encode(written)
        do {
            for (name, photo) in zip(Self.allPhotoFileNames(record.id), kept) {
                try photo.write(to: directory.appendingPathComponent(name), options: options)
            }
            try data.write(to: recordURL(record.id), options: options)
        } catch {
            if !kept.isEmpty { remove(record.id) }   // no record names these pictures, so none may stay
            throw error
        }
        evictOldest(keeping: record.id)
        return written
    }

    /// Removes the oldest records, by file modification date, until at most ``maxRecords`` remain,
    /// never the one just written. Each evicted record's pictures go with it. Best effort, as in the
    /// extension: a record that was saved is not failed because an older one could not be removed.
    private func evictOldest(keeping keptID: UUID) {
        let dateKey = URLResourceKey.contentModificationDateKey
        guard let urls = try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [dateKey], options: [.skipsHiddenFiles]
        ) else { return }
        var others: [(id: UUID, modified: Date)] = []
        for url in urls.prefix(Self.maxListedFiles) where url.pathExtension == "json" {
            guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent), id != keptID else { continue }
            let modified = (try? url.resourceValues(forKeys: [dateKey]))?.contentModificationDate
            others.append((id, modified ?? .distantPast))   // an unreadable date goes first
        }
        let excess = others.count - (Self.maxRecords - 1)
        guard excess > 0 else { return }
        for entry in others.sorted(by: { $0.modified < $1.modified }).prefix(excess) {
            guard !remove(entry.id) else { continue }
            Self.logger.error("shared recipe inbox eviction left a file behind")
        }
    }

    // MARK: - Helpers

    /// `record` with every field cut to its limit and empty fields dropped.
    static func bounded(_ record: SharedRecipeInboxRecord) -> SharedRecipeInboxRecord {
        var bounded = record
        bounded.urlString = record.urlString.flatMap { $0.utf8.count <= maxURLByteCount ? $0 : nil }
        bounded.pageImageURLString = record.pageImageURLString.flatMap { $0.utf8.count <= maxURLByteCount ? $0 : nil }
        bounded.title = trimmed(record.title, limit: maxTitleCharacters)
        bounded.pageText = trimmed(record.pageText, limit: maxPageTextCharacters)
        bounded.text = trimmed(record.text, limit: maxTextCharacters)
        if let blocks = record.jsonLD {
            var kept: [String] = []
            var total = 0
            for block in blocks.prefix(maxJSONLDBlocks) where total + block.count <= maxJSONLDCharacters {
                kept.append(block)
                total += block.count
            }
            bounded.jsonLD = kept.isEmpty ? nil : kept
        }
        if let names = record.photoFileNames {
            bounded.photoFileNames = names.isEmpty ? nil : Array(names.prefix(maxPhotos))
        }
        return bounded
    }

    /// The picture file names `record` may open, in share order: its `photoFileNames` (or its lone
    /// `photoFileName`, for a record written before several pictures were supported), cut to
    /// ``maxPhotos``, keeping only a name that is exactly the one generated for the record's id at
    /// that place in the list. Anything else in the JSON (a path, another record's picture, the same
    /// name twice) is dropped here and so never reaches the file system.
    static func ownPhotoFileNames(of record: SharedRecipeInboxRecord) -> [String] {
        var claimed = record.photoFileNames ?? []
        if claimed.isEmpty, let single = record.photoFileName { claimed = [single] }
        var own: [String] = []
        for (claimedName, generatedName) in zip(claimed, allPhotoFileNames(record.id)) where claimedName == generatedName {
            own.append(claimedName)
        }
        return own
    }

    private static func trimmed(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let cut = String(text.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
        return cut.isEmpty ? nil : cut
    }

    /// The file name of record `id`'s picture `number` (1 = first): `<id>.jpg`, then `<id>-02.jpg`
    /// up to `<id>-20.jpg`. The first keeps the name it had when a share carried one picture.
    static func photoFileName(_ id: UUID, number: Int = 1) -> String {
        guard number > 1 else { return id.uuidString + ".jpg" }
        return id.uuidString + (number < 10 ? "-0" : "-") + String(number) + ".jpg"
    }

    /// Every picture file name record `id` can own, in order: ``maxPhotos`` names.
    static func allPhotoFileNames(_ id: UUID) -> [String] {
        (1...maxPhotos).map { photoFileName(id, number: $0) }
    }

    /// The record's file name for `id`.
    static func recordFileName(_ id: UUID) -> String { id.uuidString + ".json" }

    private func recordURL(_ id: UUID) -> URL { directory.appendingPathComponent(Self.recordFileName(id)) }

    private func fileSize(_ url: URL) -> Int? {
        (try? fileManager.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue
    }

    private static func defaultDirectory(fileManager: FileManager) -> URL {
        let base = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base
            .appendingPathComponent("SharedRecipeImports", isDirectory: true)
            .appendingPathComponent("Inbox", isDirectory: true)
    }
}

/// The containing-app link the share extension opens after leaving a record: `fernlet://shared-recipe/<id>`.
/// It carries only the record's id; the shared content stays in the inbox.
public enum SharedRecipeLink {
    /// The link's host.
    public static let host = "shared-recipe"

    /// The record id `url` names, or nil when it is not this link.
    public static func recordID(from url: URL) -> UUID? {
        guard url.scheme?.lowercased() == "fernlet", url.host()?.lowercased() == host else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }

    /// The link for `id`.
    public static func url(for id: UUID) -> URL? {
        URL(string: "fernlet://\(host)/\(id.uuidString)")
    }
}
