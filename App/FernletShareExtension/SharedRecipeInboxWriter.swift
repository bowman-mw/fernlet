import Foundation

/// One thing shared to Fernlet from the share sheet, waiting for its recipe review: a web page (with
/// what Safari already loaded of it), a link, a caption's text, or a photo.
///
/// Written once by ``SharedRecipeInboxWriter`` as `<id>.json` in the App-Group inbox; read, and
/// removed once reviewed or discarded, by the app. Every field but `id` and `createdAt` is optional.
///
/// **DELIBERATE TWIN — keep in sync with `SharedRecipeInboxRecord` in
/// `FernletKit/Sources/AppServices/SharedRecipeInbox.swift`.** This target links no FernletKit
/// products, so a share sheet opens without loading the app's frameworks, and the record is
/// hand-copied instead of imported. The two definitions share one JSON shape: the same stored
/// property names and types, ISO-8601 dates, sorted keys.
///
/// - Important: When a field is added on either side, add it on the other in the same commit.
///   `FernletTests/SharedRecipeInboxMirrorTests` reads both source files and fails when the fields
///   or the limits drift.
struct SharedRecipeInboxRecord: Codable, Identifiable, Equatable, Sendable {
    /// The record's identity: its file name, and the only thing the open link carries.
    var id: UUID
    /// When the share was saved.
    var createdAt: Date
    /// The shared page's or video's address (http or https), or nil for bare text or a photo.
    var urlString: String?
    /// The page's title as Safari gave it.
    var title: String?
    /// The page's schema.org JSON-LD blocks, read by Safari from the page it already loaded.
    var jsonLD: [String]?
    /// The page's visible text, read by Safari from the page it already loaded.
    var pageText: String?
    /// The page's main picture address (`og:image`), never fetched by the extension.
    var pageImageURLString: String?
    /// Shared plain text that is more than a link: a video's caption, or a recipe someone selected.
    var text: String?
    /// The file name, beside the record, of a shared photo or screenshot (`<id>.jpg`).
    var photoFileName: String?

    /// Creates a record; everything but the identity and the time defaults to absent.
    init(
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

    /// Whether the record carries nothing a recipe could be read from: no address, no text, no page
    /// content and no photo. A title or a picture address alone is not enough.
    var isEmpty: Bool {
        urlString == nil && text == nil && pageText == nil && jsonLD == nil && photoFileName == nil
    }
}

/// Leaves one shared recipe in the App-Group inbox for the app to review: one file per share.
///
/// `SharedRecipeImports/Inbox/<id>.json` (and `<id>.jpg` for a photo) inside `group.MBO.Fernlet`,
/// falling back to Application Support, then tmp, when the group container is unavailable. Each file
/// is written once, atomically, with protection until first unlock, and never rewritten: the app
/// only reads and deletes, so the two processes never coordinate over the same bytes.
///
/// Everything is bounded where it enters (R3). ``save(_:photo:)`` cuts every field to its limit
/// before writing, and then removes the OLDEST records (by file modification date) so that at most
/// ``maxRecords`` stay: a share is a repeated action whose point is that the app may stay closed, so
/// nothing else bounds this directory.
///
/// **DELIBERATE TWIN — keep in sync with `SharedRecipeInbox` in
/// `FernletKit/Sources/AppServices/SharedRecipeInbox.swift`**: the directory, the fallback chain,
/// the file names, the JSON coder configuration and every limit below must match
/// (`FernletTests/SharedRecipeInboxMirrorTests`). Both sides must fall back to the SAME path, or the
/// hand-off splits in two and the extension saves into a directory the app never reads.
struct SharedRecipeInboxWriter {
    /// The shared container; must match both targets' entitlements and the app-side inbox.
    static let appGroupIdentifier = "group.MBO.Fernlet"

    /// Most records kept; the oldest are evicted past this, and the app lists no more.
    static let maxRecords = 20
    /// Largest address kept, in UTF-8 bytes (the import queue's limit).
    static let maxURLByteCount = 2048
    /// Longest page title kept.
    static let maxTitleCharacters = 300
    /// Most JSON-LD blocks kept from one page.
    static let maxJSONLDBlocks = 32
    /// Most characters of JSON-LD kept from one page, across its blocks.
    static let maxJSONLDCharacters = 512 * 1024
    /// Most characters of a page's visible text kept.
    static let maxPageTextCharacters = 60_000
    /// Most characters of shared plain text kept.
    static let maxTextCharacters = 8_000
    /// Largest photo file the app reads, in bytes; a larger one is not written.
    static let maxPhotoFileBytes = 6 * 1024 * 1024
    /// Most directory entries looked at when evicting (R2): far more than ``maxRecords`` files and
    /// their photos, so a directory this writer keeps trimmed is always seen whole.
    static let maxListedFiles = 320

    private let fileManager: FileManager
    private let directory: URL

    /// Creates a writer over the inbox directory.
    ///
    /// - Parameters:
    ///   - fileManager: The file manager used for the container lookup and every file operation.
    ///   - directory: An override for the inbox's location; `nil` resolves the App-Group path.
    init(fileManager: FileManager = .default, directory: URL? = nil) {
        self.fileManager = fileManager
        self.directory = directory ?? Self.defaultDirectory(fileManager: fileManager)
    }

    /// Writes `record` (and `photo`, as `<id>.jpg`) to the inbox, then evicts the oldest records.
    ///
    /// The record is cut to the limits first (``bounded(_:)``), and its `photoFileName` is set here
    /// from whether a photo within ``maxPhotoFileBytes`` is written, so the name always matches the
    /// file. The photo goes first: a record never names a photo that is not there.
    ///
    /// - Throws: ``SharedRecipeInboxWriterError/emptyRecord`` when nothing usable is left after the
    ///   limits, or the file system's error when the directory or a file cannot be written.
    func save(_ record: SharedRecipeInboxRecord, photo: Data? = nil) throws {
        let keptPhoto = photo.flatMap { $0.isEmpty || $0.count > Self.maxPhotoFileBytes ? nil : $0 }
        var bounded = Self.bounded(record)
        bounded.photoFileName = keptPhoto == nil ? nil : Self.photoFileName(record.id)
        guard !bounded.isEmpty else { throw SharedRecipeInboxWriterError.emptyRecord }

        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(bounded)
        let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        let photoURL = directory.appendingPathComponent(Self.photoFileName(record.id))
        if let keptPhoto {
            try keptPhoto.write(to: photoURL, options: options)
        }
        do {
            try data.write(to: directory.appendingPathComponent(Self.recordFileName(record.id)), options: options)
        } catch {
            remove(photoURL)   // no record names it, so it must not stay behind
            throw error
        }
        evictOldest(keeping: record.id)
    }

    // MARK: - Limits

    /// `record` with every field cut to its limit, empty fields dropped, and an address that is
    /// over-long or not http(s) removed. Mirrors the app side's `SharedRecipeInbox.bounded`, which
    /// applies the same limits again when it reads.
    static func bounded(_ record: SharedRecipeInboxRecord) -> SharedRecipeInboxRecord {
        var bounded = record
        bounded.urlString = webAddress(record.urlString)
        bounded.pageImageURLString = webAddress(record.pageImageURLString)
        bounded.title = trimmed(record.title, limit: maxTitleCharacters)
        bounded.pageText = trimmed(record.pageText, limit: maxPageTextCharacters)
        bounded.text = trimmed(record.text, limit: maxTextCharacters)
        bounded.jsonLD = boundedBlocks(record.jsonLD)
        return bounded
    }

    /// `string` when it is an http or https address within ``maxURLByteCount``, else nil.
    static func webAddress(_ string: String?) -> String? {
        guard let candidate = string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !candidate.isEmpty, candidate.utf8.count <= maxURLByteCount,
              let scheme = URL(string: candidate)?.scheme?.lowercased(),
              scheme == "https" || scheme == "http" else { return nil }
        return candidate
    }

    /// The first `limit` characters of `text` without surrounding white space, or nil when none remain.
    static func trimmed(_ text: String?, limit: Int) -> String? {
        guard let text, limit > 0 else { return nil }
        let cut = String(text.prefix(limit)).trimmingCharacters(in: .whitespacesAndNewlines)
        return cut.isEmpty ? nil : cut
    }

    /// At most ``maxJSONLDBlocks`` of `blocks`, skipping any that would take the total past
    /// ``maxJSONLDCharacters``; nil when none are kept.
    static func boundedBlocks(_ blocks: [String]?) -> [String]? {
        guard let blocks else { return nil }
        var kept: [String] = []
        var total = 0
        for block in blocks.prefix(maxJSONLDBlocks) where !block.isEmpty && total + block.count <= maxJSONLDCharacters {
            kept.append(block)
            total += block.count
        }
        return kept.isEmpty ? nil : kept
    }

    // MARK: - Eviction

    /// Removes the oldest records, by file modification date, until at most ``maxRecords`` remain,
    /// never the one just written. Each evicted record's photo goes with it.
    ///
    /// Best effort: a share that was saved is not failed because an older one could not be removed.
    /// The app lists at most its own `maxRecords` and removes what has aged out.
    private func evictOldest(keeping keptID: UUID) {
        let dateKey = URLResourceKey.contentModificationDateKey
        guard let urls = try? fileManager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [dateKey], options: [.skipsHiddenFiles]
        ) else { return }
        var others: [(url: URL, modified: Date)] = []
        for url in urls.prefix(Self.maxListedFiles) where url.pathExtension == "json" {
            guard url.deletingPathExtension().lastPathComponent != keptID.uuidString else { continue }
            let modified = (try? url.resourceValues(forKeys: [dateKey]))?.contentModificationDate
            others.append((url, modified ?? .distantPast))   // an unreadable date goes first
        }
        let excess = others.count - (Self.maxRecords - 1)
        guard excess > 0 else { return }
        for entry in others.sorted(by: { $0.modified < $1.modified }).prefix(excess) {
            remove(entry.url)
            remove(entry.url.deletingPathExtension().appendingPathExtension("jpg"))
        }
    }

    /// Removes one inbox file if it is there.
    private func remove(_ url: URL) {
        guard fileManager.fileExists(atPath: url.path) else { return }
        do {
            try fileManager.removeItem(at: url)
        } catch {
            // Benign, and nothing here can report it: the file stays until the next share's eviction
            // or the app's own clean-up of aged and unreadable inbox files removes it.
        }
    }

    // MARK: - Paths

    /// The photo's file name for record `id`; the app accepts no other name for it.
    static func photoFileName(_ id: UUID) -> String { id.uuidString + ".jpg" }

    /// The record's file name for `id`.
    static func recordFileName(_ id: UUID) -> String { id.uuidString + ".json" }

    /// The inbox: `SharedRecipeImports/Inbox` in the App-Group container, with the same fallback
    /// chain as the app side (Application Support, then tmp, the one the system may purge).
    private static func defaultDirectory(fileManager: FileManager) -> URL {
        let base = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
            ?? fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base
            .appendingPathComponent("SharedRecipeImports", isDirectory: true)
            .appendingPathComponent("Inbox", isDirectory: true)
    }
}

/// Why ``SharedRecipeInboxWriter/save(_:photo:)`` wrote nothing, apart from a file-system error.
enum SharedRecipeInboxWriterError: Error {
    /// Nothing usable was left in the record once the limits were applied.
    case emptyRecord
}
