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
        ("maxPhotoFileBytes", SharedRecipeInbox.maxPhotoFileBytes),
        ("maxPhotos", SharedRecipeInbox.maxPhotos),
        ("maxPhotoBytesPerShare", SharedRecipeInbox.maxPhotoBytesPerShare),
        ("maxListedFiles", SharedRecipeInbox.maxListedFiles)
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
        var photoFileNames: [String]?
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

        #expect(appFields.count >= 10, "field scan found \(appFields) in \(Self.appSourcePath): the scan is broken, not the twin")
        #expect(appFields == twinFields, "the twins declare the same fields in a different order")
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

    // MARK: - Picture file names

    /// The text of the function `signature` opens in `source`, up to its closing brace at member
    /// depth, or nil when it is not there.
    private func functionText(_ signature: String, in source: String) -> String? {
        guard let start = source.range(of: signature),
              let end = source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex) else { return nil }
        return String(source[start.lowerBound..<end.upperBound])
    }

    /// Both sides generate a record's picture names with the same code (`<id>.jpg`, then `<id>-02.jpg`
    /// up to `<id>-20.jpg`), and the app side compiles to exactly those names. The app opens a
    /// picture only under a name it generates itself, so a writer that named them differently would
    /// write pictures the app never reads.
    @Test func bothSidesGenerateTheSamePictureFileNames() throws {
        let appSource = try RepoRoot.source(Self.appSourcePath)
        let twinSource = try RepoRoot.source(Self.extensionSourcePath)
        for signature in ["static func photoFileName(_ id: UUID, number: Int = 1) -> String {",
                          "static func allPhotoFileNames(_ id: UUID) -> [String] {"] {
            let appText = try #require(functionText(signature, in: appSource), "the app side lost `\(signature)`")
            let twinText = try #require(functionText(signature, in: twinSource), "the extension lost `\(signature)`")
            #expect(appText == twinText, "the two sides name a record's pictures differently")
        }

        let id = UUID()
        let names = SharedRecipeInbox.allPhotoFileNames(id)
        #expect(names.count == SharedRecipeInbox.maxPhotos && Set(names).count == names.count)
        #expect(names.first == id.uuidString + ".jpg", "the first picture keeps the single-picture name")
        #expect(names[1] == id.uuidString + "-02.jpg")
        #expect(names[8] == id.uuidString + "-09.jpg")
        #expect(names[9] == id.uuidString + "-10.jpg")
        #expect(names.last == id.uuidString + "-20.jpg")
        #expect(SharedRecipeInbox.photoFileName(id) == names.first)
    }

    /// The extension's writer, which the test target cannot run, still takes every picture of a
    /// record with it: on eviction and when a save fails part-way. It also takes the pictures as a
    /// list, cuts them through `keptPhotos`, and writes both name fields.
    @Test func theExtensionRemovesEveryPictureOfARecordItDrops() throws {
        let twinSource = try RepoRoot.source(Self.extensionSourcePath)
        let eviction = try #require(functionText("private func evictOldest(keeping keptID: UUID) {", in: twinSource))
        #expect(eviction.contains("removePhotos(of: id)"), "an evicted record's pictures are no longer removed")
        let removal = try #require(functionText("private func removePhotos(of id: UUID) {", in: twinSource))
        #expect(removal.contains("Self.allPhotoFileNames(id)"), "removePhotos no longer covers every picture name")

        let save = try #require(functionText("func save(_ record: SharedRecipeInboxRecord, photos: [Data] = []) throws {", in: twinSource))
        for token in ["Self.keptPhotos(photos)", "bounded.photoFileName = names.first",
                      "bounded.photoFileNames = names.isEmpty ? nil : names", "removePhotos(of: record.id)"] {
            #expect(save.contains(token), "the extension's save lost `\(token)`")
        }
        let kept = try #require(functionText("static func keptPhotos(_ photos: [Data]) -> [Data] {", in: twinSource))
        for token in ["photos.prefix(maxPhotos)", "maxPhotoFileBytes", "maxPhotoBytesPerShare"] {
            #expect(kept.contains(token), "keptPhotos lost `\(token)`")
        }
    }

    /// The share sheet offers Fernlet for as many pictures as the inbox carries, and the reader takes
    /// that many, one after another.
    @Test func theExtensionAcceptsAsManyPicturesAsTheInboxCarries() throws {
        let plist = try RepoRoot.source("App/FernletShareExtension/Info.plist")
        let key = try #require(plist.range(of: "<key>NSExtensionActivationSupportsImageWithMaxCount</key>"))
        let open = try #require(plist.range(of: "<integer>", range: key.upperBound..<plist.endIndex))
        let offered = Int(plist[open.upperBound...].prefix { $0.isNumber })
        #expect(offered == SharedRecipeInbox.maxPhotos)

        let reader = try RepoRoot.source("App/FernletShareExtension/SharePayloadReader.swift")
        #expect(reader.contains("static let maxPhotos = SharedRecipeInboxWriter.maxPhotos"))
        let providers = try #require(limit(named: "maxProviders", in: reader))
        #expect(providers >= SharedRecipeInbox.maxPhotos + 3, "no room left for a page, a link and text beside the pictures")
        let loading = try #require(functionText("private static func loadPhotos(", in: reader))
        let isOneAtATime = loading.contains("await loadPhoto(from: provider)")
            && !loading.contains("async let") && !loading.contains("TaskGroup")
        #expect(isOneAtATime, "the pictures must be loaded one at a time: the extension's memory budget is small")
    }

    /// Safari's page and many apps' text arrive wrapped in a keyed archive, which loading them as text, as
    /// a link or as a property list reads as nothing. Each of the three loads must also unwrap one.
    @Test func everyLoadReadsAnItemAnAppHandedOverWrapped() throws {
        let reader = try RepoRoot.source("App/FernletShareExtension/SharePayloadReader.swift")
        let unwrap = try #require(functionText("static func item(in data: Data?) -> Any? {", in: reader))
        #expect(unwrap.contains("NSKeyedUnarchiver.unarchivedObject(ofClasses: values, from: data)"))
        for (load, call) in [
            ("func loadPage(from", "item(in: data)"),
            ("func loadLink(from", "loadWrappedString(from: provider, type: .url)"),
            ("func loadText(from", "loadWrappedString(from: provider, type: .plainText)")
        ] {
            let body = try #require(functionText("private static \(load)", in: reader))
            #expect(body.contains(call), "\(load) no longer reads a wrapped item")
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
        #expect(read.photoFileNames == nil, "a record from before several pictures has only the one name")
        #expect(inbox.photos(for: read) == [photo], "an older single-picture record still reads its picture")
        #expect(inbox.records().map(\.id) == [id])
    }

    /// A record carrying several pictures, shaped as the extension writes it (both name fields),
    /// reads back with every picture in share order, and leaves no file behind when removed.
    @Test func anExtensionShapedRecordWithSeveralPicturesReadsBackInOrder() throws {
        let directory = try temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        let names = Array(SharedRecipeInbox.allPhotoFileNames(id).prefix(7))
        let photos = (0..<7).map { Data([0xFF, 0xD8, UInt8($0)]) }
        for (name, photo) in zip(names, photos) {
            try photo.write(to: directory.appendingPathComponent(name))
        }
        try write(ExtensionShapedRecord(
            id: id, createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            photoFileName: names.first, photoFileNames: names), to: directory)

        let inbox = SharedRecipeInbox(directory: directory)
        let read = try #require(inbox.record(id: id))
        #expect(read.photoFileNames == names)
        #expect(inbox.photos(for: read) == photos)
        #expect(inbox.photoData(for: read) == photos.first)
        #expect(inbox.remove(id))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    /// The app opens a picture only under the name it would generate for that record at that place:
    /// a path, another record's picture and a repeated name are all refused, and the genuine names
    /// around them still read.
    @Test func aForgedPictureNameIsRefused() throws {
        let parent = try temporaryInbox()
        defer { try? FileManager.default.removeItem(at: parent) }
        let directory = parent.appendingPathComponent("Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let id = UUID()
        let other = UUID()
        let own = SharedRecipeInbox.allPhotoFileNames(id)
        let secret = Data("secret".utf8)
        try secret.write(to: parent.appendingPathComponent("secret.jpg"))
        try secret.write(to: directory.appendingPathComponent(SharedRecipeInbox.photoFileName(other)))
        for (index, name) in own.prefix(5).enumerated() {
            try Data([UInt8(index)]).write(to: directory.appendingPathComponent(name))
        }
        let claimed = [own[0], "../secret.jpg", SharedRecipeInbox.photoFileName(other), own[0], own[4]]
        try write(ExtensionShapedRecord(
            id: id, createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            photoFileName: "../secret.jpg", photoFileNames: claimed), to: directory)

        let inbox = SharedRecipeInbox(directory: directory)
        let read = try #require(inbox.record(id: id))
        #expect(SharedRecipeInbox.ownPhotoFileNames(of: read) == [own[0], own[4]])
        #expect(inbox.photos(for: read) == [Data([0]), Data([4])])

        // The single-name field alone, forged, opens nothing either.
        let lone = UUID()
        try write(ExtensionShapedRecord(
            id: lone, createdAt: Date(timeIntervalSince1970: 1_800_000_000), text: "x",
            photoFileName: "../secret.jpg"), to: directory)
        let loneRead = try #require(inbox.record(id: lone))
        #expect(inbox.photos(for: loneRead).isEmpty && inbox.photoData(for: loneRead) == nil)
    }

    /// More names than the limit are cut when the record is read, and the pictures past the limit
    /// are never opened, whatever the writer did.
    @Test func morePictureNamesThanTheLimitAreCut() throws {
        let directory = try temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        let limit = SharedRecipeInbox.maxPhotos
        var names = SharedRecipeInbox.allPhotoFileNames(id)
        names.append(id.uuidString + "-21.jpg")
        names.append(id.uuidString + "-22.jpg")
        for name in names {
            try Data([0xFF, 0xD8]).write(to: directory.appendingPathComponent(name))
        }
        try write(ExtensionShapedRecord(
            id: id, createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            photoFileName: names.first, photoFileNames: names), to: directory)

        let inbox = SharedRecipeInbox(directory: directory)
        let read = try #require(inbox.record(id: id))
        #expect(read.photoFileNames?.count == limit)
        #expect(inbox.photos(for: read).count == limit)
        #expect(inbox.records().map(\.id) == [id], "a record's pictures do not crowd it out of the listing")

        // Removing the record takes its pictures; the two files past the limit are strays the purge takes.
        #expect(inbox.remove(id))
        inbox.purgeExpired()
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }

    /// The pictures read for one share stay within the total limit: one that would pass it is left
    /// out, and no single picture over the per-file limit is read.
    @Test func picturesPastTheTotalByteLimitAreLeftOut() throws {
        let directory = try temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = UUID()
        let names = Array(SharedRecipeInbox.allPhotoFileNames(id).prefix(8))
        let full = Data(count: SharedRecipeInbox.maxPhotoFileBytes)
        for name in names.prefix(6) {
            try full.write(to: directory.appendingPathComponent(name))
        }
        try Data(count: SharedRecipeInbox.maxPhotoFileBytes + 1).write(to: directory.appendingPathComponent(names[6]))
        try Data([7]).write(to: directory.appendingPathComponent(names[7]))
        try write(ExtensionShapedRecord(
            id: id, createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            photoFileName: names.first, photoFileNames: names), to: directory)

        let inbox = SharedRecipeInbox(directory: directory)
        let read = try #require(inbox.record(id: id))
        let photos = inbox.photos(for: read)
        let fits = SharedRecipeInbox.maxPhotoBytesPerShare / SharedRecipeInbox.maxPhotoFileBytes
        #expect(fits < 6, "precondition: six full-size pictures pass the total limit")
        #expect(photos.count == fits + 1, "the full-size pictures that fit, then the small last one")
        #expect(photos.last == Data([7]))
        let total = photos.reduce(0) { $0 + $1.count }
        #expect(total <= SharedRecipeInbox.maxPhotoBytesPerShare)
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
        #expect(read.photoFileName == nil && read.photoFileNames == nil)
        #expect(SharedRecipeInbox(directory: directory).photos(for: read).isEmpty)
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
