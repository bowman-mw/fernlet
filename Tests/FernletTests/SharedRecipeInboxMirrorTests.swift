import Foundation
import Testing
// @testable for the inbox's internal limits helper and directory override.
@testable import AppServices

/// Guards the hand-copied share-extension twin of the shared-recipe inbox against drift.
///
/// `FernletShareExtension` links no FernletKit products (that is what keeps a share-sheet launch
/// cheap), so the inbox record and its file conventions exist twice: once in
/// `FernletKit/Sources/AppServices/SharedRecipeInbox.swift` (the app reads and deletes) and once in
/// `App/FernletShareExtension/SharedRecipeInboxWriter.swift` (the extension writes). A field one side
/// declares and the other omits is silently dropped on the way across; a limit that differs makes one
/// side cut or evict what the other still counts on; a directory that differs splits the hand-off in
/// two.
///
/// The extension's sources are compiled only into the extension target, so the test target cannot
/// import them. These tests read both files off disk and compare their declared shapes (the
/// source-scanning technique `S3BoundaryTests` uses), and back that up with a real round trip over
/// the on-disk JSON format through the app-side reader.
struct SharedRecipeInboxMirrorTests {
    private static let appSourcePath = "FernletKit/Sources/AppServices/SharedRecipeInbox.swift"
    private static let extensionSourcePath = "App/FernletShareExtension/SharedRecipeInboxWriter.swift"
    private static let pageScriptPath = "App/FernletShareExtension/SharedRecipePage.js"

    /// Every limit both sides declare under the same name, with the value the app side compiles to.
    private static let sharedLimits: [(name: String, appValue: Int)] = [
        ("maxRecords", SharedRecipeInbox.maxRecords),
        ("maxURLByteCount", SharedRecipeInbox.maxURLByteCount),
        ("maxTitleCharacters", SharedRecipeInbox.maxTitleCharacters),
        ("maxJSONLDBlocks", SharedRecipeInbox.maxJSONLDBlocks),
        ("maxJSONLDCharacters", SharedRecipeInbox.maxJSONLDCharacters),
        ("maxPageTextCharacters", SharedRecipeInbox.maxPageTextCharacters),
        ("maxTextCharacters", SharedRecipeInbox.maxTextCharacters),
        ("maxPhotoFileBytes", SharedRecipeInbox.maxPhotoFileBytes)
    ]

    /// A record shaped the way the extension writes one: the twin's fields, restated here because the
    /// twin itself cannot be imported. ``theLocalShapeIsTheTwinsShape()`` holds it to the twin's source.
    private struct ExtensionShapedRecord: Codable {
        var id: UUID
        var createdAt: Date
        var urlString: String?
        var title: String?
        var jsonLD: [String]?
        var pageText: String?
        var pageImageURLString: String?
        var text: String?
        var photoFileName: String?
    }

    // MARK: - Source scanning

    /// The stored-property names the `SharedRecipeInboxRecord` struct in `source` declares, in order.
    /// Deliberately crude (a `var <name>:` scan from the struct's opening to its initializer): it only
    /// has to see what a reader sees, and both definitions are plain stored-property structs. A line
    /// carrying a `{` is a computed property, which never crosses the file, and is skipped.
    private func recordFieldNames(in source: String) -> [String] {
        guard let structRange = source.range(of: "struct SharedRecipeInboxRecord") else { return [] }
        var names: [String] = []
        for line in source[structRange.upperBound...].components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("init(") || trimmed.hasPrefix("public init(") { break }
            if trimmed.contains("{") { continue }
            guard let match = trimmed.range(of: #"^(?:public\s+)?var\s+[A-Za-z_]\w*\s*:"#, options: .regularExpression) else {
                continue
            }
            let declaration = String(trimmed[match]).replacingOccurrences(of: ":", with: "")
            guard let name = declaration.split(separator: " ").last else { continue }
            names.append(String(name))
        }
        return names
    }

    /// The integer `static let <name> = <literal>` declares in `source`: one literal, or a product of
    /// literals (`512 * 1024`), with `_` separators allowed. Nil when it is missing or not that shape.
    private func limit(named name: String, in source: String) -> Int? {
        guard let declaration = source.range(of: "static let \(name) = ") else { return nil }
        let expression = source[declaration.upperBound...].prefix { $0.isNumber || $0 == "_" || $0 == "*" || $0 == " " }
        let factors = expression.split(separator: "*").map {
            Int($0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: ""))
        }
        guard !factors.isEmpty, !factors.contains(nil) else { return nil }
        return factors.compactMap { $0 }.reduce(1, *)
    }

    /// The integer the page script declares as `<name>: <literal>`, or nil.
    private func scriptLimit(named name: String, in script: String) -> Int? {
        guard let declaration = script.range(of: "\(name): ") else { return nil }
        return Int(script[declaration.upperBound...].prefix { $0.isNumber })
    }

    // MARK: - The twin's shape

    /// (a) The extension's hand-copied record declares exactly the app-side record's stored
    /// properties: a field missing on either side is dropped on the way across.
    @Test func theTwinDeclaresExactlyTheAppSideRecordFields() throws {
        let appFields = recordFieldNames(in: try RepoRoot.source(Self.appSourcePath))
        let twinFields = recordFieldNames(in: try RepoRoot.source(Self.extensionSourcePath))

        #expect(appFields.count >= 9, "field scan found \(appFields) in \(Self.appSourcePath): the scan is broken, not the twin")
        #expect(
            Set(appFields) == Set(twinFields),
            """
            The share-extension twin of SharedRecipeInboxRecord has drifted.
            app-only:  \(Set(appFields).subtracting(twinFields).sorted())
            twin-only: \(Set(twinFields).subtracting(appFields).sorted())
            """
        )
        #expect(appFields.count == Set(appFields).count && twinFields.count == Set(twinFields).count,
                "a field is declared twice: the scan is reading past the record")
    }

    /// The record this suite writes in the round trips below has the twin's fields, so those round
    /// trips test the shape the extension really writes.
    @Test func theLocalShapeIsTheTwinsShape() throws {
        let twinFields = Set(recordFieldNames(in: try RepoRoot.source(Self.extensionSourcePath)))
        let shaped = ExtensionShapedRecord(id: UUID(), createdAt: Date())
        let localFields = Set(Mirror(reflecting: shaped).children.compactMap(\.label))
        #expect(localFields == twinFields)
    }

    /// (b) Every shared limit is the same number in both source files, and the number the app side
    /// compiles to. A smaller limit on one side cuts or evicts what the other still counts on.
    @Test func bothSidesDeclareTheSameLimits() throws {
        let appSource = try RepoRoot.source(Self.appSourcePath)
        let twinSource = try RepoRoot.source(Self.extensionSourcePath)
        for (name, appValue) in Self.sharedLimits {
            let scannedApp = limit(named: name, in: appSource)
            let scannedTwin = limit(named: name, in: twinSource)
            #expect(scannedApp == appValue, "\(name): the scan read \(String(describing: scannedApp)) from the app source, which compiles to \(appValue): the scan is broken")
            #expect(scannedTwin == appValue, "\(name): the extension declares \(String(describing: scannedTwin)), the app \(appValue)")
        }
    }

    /// The Safari page script reads within the same limits, so what it returns is not cut again in a
    /// way the page's author could not predict.
    @Test func thePageScriptReadsWithinTheInboxLimits() throws {
        let script = try RepoRoot.source(Self.pageScriptPath)
        #expect(scriptLimit(named: "maxJSONLDBlocks", in: script) == SharedRecipeInbox.maxJSONLDBlocks)
        #expect(scriptLimit(named: "maxJSONLDCharacters", in: script) == SharedRecipeInbox.maxJSONLDCharacters)
        #expect(scriptLimit(named: "maxPageTextCharacters", in: script) == SharedRecipeInbox.maxPageTextCharacters)
        let blockLimit = try #require(scriptLimit(named: "maxJSONLDBlockCharacters", in: script))
        #expect(blockLimit > 0 && blockLimit <= SharedRecipeInbox.maxJSONLDCharacters)
        for key in ["url:", "title:", "jsonLD:", "pageText:", "pageImage:"] {
            #expect(script.contains(key), "the page script no longer returns `\(key)`, which the extension reads by name")
        }
    }

    /// Both sides name the same directory, fall back in the same order (Application Support before
    /// tmp, the purgeable last resort), and write with the same coder settings and file protection. A
    /// difference in the first two splits the hand-off: the extension saves where the app never looks.
    @Test func bothSidesShareTheDirectoryTheFallbackChainAndTheFileConventions() throws {
        for path in [Self.appSourcePath, Self.extensionSourcePath] {
            let text = try RepoRoot.source(path)
            for token in [
                "\"group.MBO.Fernlet\"", "\"SharedRecipeImports\"", "\"Inbox\"", "\".json\"", "\".jpg\"",
                ".sortedKeys", "dateEncodingStrategy = .iso8601",
                ".atomic", ".completeFileProtectionUntilFirstUserAuthentication"
            ] {
                #expect(text.contains(token), "\(path) lost `\(token)`")
            }
            #expect(!text.contains(".prettyPrinted"), "\(path): inbox records are written compact on both sides")
            let applicationSupport = try #require(text.range(of: "applicationSupportDirectory"), "\(path) lost the Application Support fallback")
            let temporary = try #require(text.range(of: "NSTemporaryDirectory"), "\(path) lost the tmp fallback")
            #expect(applicationSupport.lowerBound < temporary.lowerBound,
                    "\(path) must fall back to Application Support BEFORE tmp")
        }
    }

    // MARK: - Round trips through the app-side reader

    /// A fresh, empty directory standing in for the inbox, removed when the test ends.
    private func temporaryInbox() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("shared-recipe-inbox-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Writes `record` as `<id>.json` the way the extension does: ISO-8601 dates, sorted keys, atomic.
    private func write(_ record: ExtensionShapedRecord, to directory: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(record).write(
            to: directory.appendingPathComponent(record.id.uuidString + ".json"), options: [.atomic])
    }

    /// (c) A record the extension writes comes back through the app-side inbox with every field
    /// intact, and its photo is found by the name the record carries.
    @Test func anExtensionShapedRecordReadsBackIntact() throws {
        let directory = try temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        // A whole-second date: `.iso8601` carries no fractional seconds on either side.
        let written = ExtensionShapedRecord(
            id: id, createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            urlString: "https://example.com/recipes/braise", title: "Sunday braise",
            jsonLD: [#"{"@type":"Recipe","name":"Sunday braise"}"#, #"{"@type":"WebSite"}"#],
            pageText: "Ingredients\n2 onions\n1 kg beef\nMethod\nBrown the beef.",
            pageImageURLString: "https://example.com/images/braise.jpg",
            text: "688 calories, 63g P", photoFileName: id.uuidString + ".jpg")
        try write(written, to: directory)
        let photo = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])
        try photo.write(to: directory.appendingPathComponent(id.uuidString + ".jpg"))

        let inbox = SharedRecipeInbox(directory: directory)
        let read = try #require(inbox.record(id: id), "the app could not read a record shaped like the extension's")
        #expect(read.id == written.id)
        #expect(read.createdAt == written.createdAt)
        #expect(read.urlString == written.urlString)
        #expect(read.url == URL(string: "https://example.com/recipes/braise"))
        #expect(read.title == written.title)
        #expect(read.jsonLD == written.jsonLD)
        #expect(read.pageText == written.pageText)
        #expect(read.pageImageURLString == written.pageImageURLString)
        #expect(read.text == written.text)
        #expect(read.photoFileName == written.photoFileName)
        #expect(inbox.photoData(for: read) == photo)
        #expect(inbox.records().map(\.id) == [id])
    }

    /// A share that is only a link omits every other key, and still reads back.
    @Test func aLinkOnlyRecordReadsBack() throws {
        let directory = try temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let written = ExtensionShapedRecord(
            id: UUID(), createdAt: Date(timeIntervalSince1970: 1_800_000_000), urlString: "https://example.com/a")
        try write(written, to: directory)

        let read = try #require(SharedRecipeInbox(directory: directory).record(id: written.id))
        #expect(read.urlString == "https://example.com/a")
        #expect(read.title == nil && read.jsonLD == nil && read.pageText == nil && read.text == nil)
        #expect(read.photoFileName == nil)
    }

    /// (d) The app cuts an over-long page text to its limit when it reads, whatever the writer did.
    @Test func anOverLongPageTextIsCutWhenRead() throws {
        let directory = try temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let written = ExtensionShapedRecord(
            id: UUID(), createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            pageText: String(repeating: "a", count: 70_000))
        try write(written, to: directory)

        let read = try #require(SharedRecipeInbox(directory: directory).record(id: written.id))
        #expect(read.pageText?.count == 60_000)
        #expect(read.pageText?.count == SharedRecipeInbox.maxPageTextCharacters)
    }

    // MARK: - The open link

    /// (e) The link the extension opens names its record and nothing else, and no other Fernlet link
    /// reads as one. The extension builds the link as a string, so its spelling is pinned here too.
    @Test func theOpenLinkRoundTripsItsRecordID() throws {
        let id = UUID()
        let link = try #require(SharedRecipeLink.url(for: id))
        #expect(SharedRecipeLink.recordID(from: link) == id)
        #expect(link.absoluteString == "fernlet://shared-recipe/\(id.uuidString)")

        let widgetLink = try #require(URL(string: "fernlet://widget/home"))
        #expect(SharedRecipeLink.recordID(from: widgetLink) == nil)
        let wrongScheme = try #require(URL(string: "https://shared-recipe/\(id.uuidString)"))
        #expect(SharedRecipeLink.recordID(from: wrongScheme) == nil)

        let controller = try RepoRoot.source("App/FernletShareExtension/ShareViewController.swift")
        #expect(controller.contains(#""fernlet://shared-recipe/\(id.uuidString)""#),
                "the extension no longer builds the link SharedRecipeLink reads")
    }
}
