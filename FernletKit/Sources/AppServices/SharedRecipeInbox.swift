import Foundation
import os

/// One thing shared to Fernlet from the share sheet, waiting for its recipe review: a web page (with
/// what Safari already loaded of it), a link, a caption's text, or a photo.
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
    /// The file name, beside the record, of a shared photo or screenshot (`<id>.jpg`).
    public var photoFileName: String?

    public init(
        id: UUID = UUID(), createdAt: Date = Date(), urlString: String? = nil, title: String? = nil,
        jsonLD: [String]? = nil, pageText: String? = nil, pageImageURLString: String? = nil,
        text: String? = nil, photoFileName: String? = nil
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
/// `SharedRecipeImports/Inbox/<id>.json` (and `<id>.jpg` for a photo) inside `group.MBO.Fernlet`,
/// falling back to Application Support, then tmp, when the group container is unavailable (unit
/// tests). Each file is written once, atomically, by the extension and only read or deleted here,
/// so there is no shared file to coordinate: the two processes never rewrite the same bytes.
///
/// Everything read is bounded where it enters (R3): the number of files listed, each file's size,
/// and each field's length, because another process fills this directory while the app is closed.
/// A record older than ``maxAge`` is removed unread. ``clear()`` is the Delete Everything hook.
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
    /// How long an unreviewed share is kept.
    public static let maxAge: TimeInterval = 7 * 24 * 3600

    private static let logger = Logger(subsystem: "com.fernlet", category: "sharedRecipeInbox")

    private let fileManager: FileManager
    private let directory: URL

    public init(fileManager: FileManager = .default, directory: URL? = nil) {
        self.fileManager = fileManager
        self.directory = directory ?? Self.defaultDirectory(fileManager: fileManager)
    }

    /// Every waiting record, oldest first, at most ``maxRecords``. Unreadable files are skipped and logged.
    public func records() -> [SharedRecipeInboxRecord] {
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        var result: [SharedRecipeInboxRecord] = []
        // R2: a directory another process fills is listed up to a fixed multiple of the cap.
        for name in names.sorted().prefix(Self.maxRecords * 4) where name.hasSuffix(".json") {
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

    /// The shared photo's bytes for `record`, or nil when it has none, the name is not its own, or the
    /// file is too large.
    public func photoData(for record: SharedRecipeInboxRecord) -> Data? {
        guard record.photoFileName == Self.photoFileName(record.id) else { return nil }
        let url = directory.appendingPathComponent(Self.photoFileName(record.id))
        guard let size = fileSize(url), size <= Self.maxPhotoFileBytes else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Removes one record and its photo. True when no file of it remains.
    @discardableResult public func remove(_ id: UUID) -> Bool {
        var removedAll = true
        for url in [recordURL(id), directory.appendingPathComponent(Self.photoFileName(id))]
        where fileManager.fileExists(atPath: url.path) {
            do { try fileManager.removeItem(at: url) } catch { removedAll = false }
        }
        return removedAll
    }

    /// Removes records older than ``maxAge`` and files that are not a readable record's.
    public func purgeExpired(now: Date = Date()) {
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names.prefix(Self.maxRecords * 8) {
            let stem = String(name.prefix(36))
            guard let id = UUID(uuidString: stem), let record = record(id: id),
                  now.timeIntervalSince(record.createdAt) <= Self.maxAge else {
                removeStray(named: name)
                continue
            }
        }
    }

    /// Removes one expired or unreadable file, logging a failure: the file then waits for the next purge.
    private func removeStray(named name: String) {
        do {
            try fileManager.removeItem(at: directory.appendingPathComponent(name))
        } catch {
            Self.logger.error("shared recipe inbox purge failed: \(String(describing: type(of: error)), privacy: .public)")
        }
    }

    /// Empties the inbox (Delete Everything). True when the directory is gone or empty afterwards.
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

    /// Writes `record` (and `photo`) the way the extension does. For the app's tests and for a page the
    /// app itself puts back to retry; the extension has its own writer.
    public func save(_ record: SharedRecipeInboxRecord, photo: Data? = nil) throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        if let photo {
            try photo.write(to: directory.appendingPathComponent(Self.photoFileName(record.id)), options: options)
        }
        try encoder.encode(record).write(to: recordURL(record.id), options: options)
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
        return bounded
    }

    private static func trimmed(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        let cut = String(text.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
        return cut.isEmpty ? nil : cut
    }

    static func photoFileName(_ id: UUID) -> String { id.uuidString + ".jpg" }

    private func recordURL(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString + ".json") }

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
