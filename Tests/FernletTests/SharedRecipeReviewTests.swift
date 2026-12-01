// SharedRecipeReviewTests.swift
// FernletTests
//
// Share a recipe into Fernlet (owner picks 2026-11-30): what a share reads as (the Safari page first,
// then caption text, a photo, and last a fetched link; a TikTok or Instagram link goes to the post
// reader, which is offline here and covered by `RecipePostFetchTests`),
// what the editor's opening note says, how a kept link is cleaned, and the inbox's bounds (a share's
// several pictures in order, an older single-picture record, forged names, eviction and purge). The page
// fetch and the photo reading are injected (the photo's text as lines stacked top to bottom,
// `RecognizedLinesFixture`), so nothing here touches a network or Vision; AI is off.

import Foundation
import SwiftUI
import Testing
import AIContext
import AppServices
import FernletDomainModel
import FoodCatalog
@testable import AIProviders
@testable import Fernlet

@MainActor
struct SharedRecipeReviewTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    /// Counts page fetches, so a test can say none was made.
    private final class FetchLog: @unchecked Sendable {
        var urls: [URL] = []
    }

    private static func reader(
        html: String? = nil, photoText: String = "", log: FetchLog = FetchLog()
    ) -> SharedRecipeReader {
        let ramen = FoodItem(name: "Ramen", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 5, carbs: 10, fat: 2), micronutrients: Micronutrients(),
                             category: "Fixtures", source: .usda, tags: [])
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        return SharedRecipeReader(
            catalog: FoodCatalog(source: InMemoryBundledFoodSource([ramen])), aiEnabled: false,
            gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off),
            fetchPage: { url in
                log.urls.append(url)
                guard let html else { throw RecipeWebImportError.fetchFailed }
                return html
            },
            recognizeLines: { _ in RecognizedLinesFixture.stacked(photoText) },
            postReader: .offline())
    }

    private static let recipeJSONLD = """
    {"@type":"Recipe","name":"Garlic Ramen","recipeYield":"2",
     "recipeIngredient":["200 g ramen","salt to taste"],
     "recipeInstructions":["Boil the ramen."],
     "nutrition":{"calories":"380 kcal","proteinContent":"12 g"}}
    """

    private static func seed(_ reading: SharedRecipeReading) -> PastedRecipeSeed? {
        if case .recipe(let seed) = reading { return seed }
        return nil
    }

    private static func gap(_ reading: SharedRecipeReading) -> SharedRecipeGap? {
        if case .gap(let gap, _) = reading { return gap }
        return nil
    }

    // MARK: - What a share reads as

    @Test func aSafariPageOpensTheEditorWithoutAnyFetch() async throws {
        let log = FetchLog()
        let record = SharedRecipeInboxRecord(
            urlString: "https://noodles.example.com/ramen?utm_source=share", jsonLD: [Self.recipeJSONLD],
            pageText: "ignored", pageImageURLString: "https://noodles.example.com/ramen.jpg")
        let seed = try #require(Self.seed(await Self.reader(log: log).read(record, photos: [])))
        #expect(log.urls.isEmpty)
        #expect(seed.name == "Garlic Ramen")
        #expect(seed.servings == 2)
        #expect(seed.ingredients.count == 2)
        #expect(seed.ingredients[0].selectedFoodItemId != nil, "200 g ramen binds the catalog's ramen")
        #expect(seed.ingredients[1].selectedFoodItemId == nil, "a line with no amount waits for a food")
        #expect(seed.steps.map(\.text) == ["Boil the ramen."])
        #expect(seed.shared?.url?.absoluteString == "https://noodles.example.com/ramen")
        #expect(seed.shared?.label == SharedPageLabel(calories: 380, protein: 12, origin: .page))
        #expect(seed.shared?.imageURL?.absoluteString == "https://noodles.example.com/ramen.jpg")
        #expect(seed.notes == "https://noodles.example.com/ramen", "the saved recipe keeps where it came from")
    }

    @Test func aSafariPageWithNoRecipeAsksForItsText() async {
        let record = SharedRecipeInboxRecord(urlString: "https://news.example.com/a", pageText: "A story about soup.")
        #expect(Self.gap(await Self.reader().read(record, photos: [])) == .noRecipeOnPage)
    }

    @Test func aCaptionSharedAsTextIsReadAndKeepsItsLinkAndNumbers() async throws {
        let log = FetchLog()
        let caption = "Garlic Ramen\n420 Calories 30gP\nIngredients:\n200 g ramen\n2 cloves garlic\n1. Boil."
        let record = SharedRecipeInboxRecord(
            urlString: "https://www.tiktok.com/@cook/video/123?_r=1&_t=abc", text: caption)
        let seed = try #require(Self.seed(await Self.reader(log: log).read(record, photos: [])))
        #expect(log.urls.isEmpty)
        #expect(seed.name == "Garlic Ramen")
        #expect(seed.shared?.url?.absoluteString == "https://www.tiktok.com/@cook/video/123")
        #expect(seed.shared?.label == SharedPageLabel(calories: 420, protein: 30, origin: .caption))
        let everyNoteIsShared = seed.rowNotes.values.filter { !$0.isShared }.isEmpty
        #expect(everyNoteIsShared)
    }

    @Test func aTikTokOrInstagramLinkGoesToThePostReaderNeverThePageFetch() async {
        let log = FetchLog()
        for link in ["https://www.tiktok.com/t/ZTabc/", "https://vm.tiktok.com/ZMabc/",
                     "https://www.instagram.com/reel/Cabcdef/?igsh=xyz", "https://instagram.com/p/Cabcdef/"] {
            let reading = await Self.reader(html: "<html></html>", log: log).read(
                SharedRecipeInboxRecord(urlString: link), photos: [])
            #expect(Self.gap(reading) == .pageUnreadable, "\(link): the post reader is offline in this suite")
        }
        #expect(log.urls.isEmpty, "the ordinary page fetch (and its client name) is never used for the two sites")
    }

    @Test func aCommentAroundAVideoLinkFallsThroughToTheLink() async {
        let record = SharedRecipeInboxRecord(
            urlString: "https://www.instagram.com/reel/Cabcdef/", text: "look at this https://www.instagram.com/reel/Cabcdef/")
        #expect(Self.gap(await Self.reader().read(record, photos: [])) == .pageUnreadable)
    }

    @Test func aBareLinkIsFetchedAndRead() async throws {
        let log = FetchLog()
        let html = "<html><head><script type=\"application/ld+json\">\(Self.recipeJSONLD)</script></head><body>x</body></html>"
        let record = SharedRecipeInboxRecord(urlString: "https://noodles.example.com/ramen#comments")
        let seed = try #require(Self.seed(await Self.reader(html: html, log: log).read(record, photos: [])))
        #expect(log.urls.map(\.absoluteString) == ["https://noodles.example.com/ramen"])
        #expect(seed.name == "Garlic Ramen")
    }

    @Test func aLinkThatCannotBeFetchedSaysSo() async {
        let record = SharedRecipeInboxRecord(urlString: "https://noodles.example.com/ramen")
        #expect(Self.gap(await Self.reader(html: nil).read(record, photos: [])) == .pageUnreadable)
    }

    @Test func aPhotoIsReadFromItsText() async throws {
        let record = SharedRecipeInboxRecord(photoFileName: "x.jpg")
        let text = "Garlic Ramen\nIngredients\n200 g ramen\nMethod\n1. Boil."
        let seed = try #require(Self.seed(await Self.reader(photoText: text).read(record, photos: [Data([1])])))
        #expect(seed.name == "Garlic Ramen")
        #expect(seed.shared?.url == nil)
        #expect(Self.gap(await Self.reader(photoText: "  ").read(record, photos: [Data([1])])) == .noTextInPhoto)
        #expect(Self.gap(await Self.reader(photoText: "Just a nice bowl").read(record, photos: [Data([1])])) == .noIngredients)
    }

    @Test func aPastedCaptionKeepsTheGapsLink() async throws {
        let source = SharedRecipeSource(url: URL(string: "https://www.tiktok.com/@cook/video/123"))
        let reading = await Self.reader().read(text: "Ramen\n200 g ramen", source: source)
        let seed = try #require(Self.seed(reading))
        #expect(seed.shared?.displayHost == "tiktok.com")
    }

    // MARK: - The kept link

    @Test func trackingParametersAreDroppedAndTheRestKept() {
        func cleaned(_ text: String) -> String? { URL(string: text).map { SharedRecipeSource.cleaned($0).absoluteString } }
        #expect(cleaned("https://www.instagram.com/reel/Cabc/?igsh=MWx5") == "https://www.instagram.com/reel/Cabc/")
        #expect(cleaned("https://a.example.com/r?id=7&utm_medium=social&fbclid=x") == "https://a.example.com/r?id=7")
        #expect(cleaned("https://a.example.com/r?page=2#top") == "https://a.example.com/r?page=2")
    }

    @Test func theKeptLinkIsATappableLinkInTheRecipesNotes() throws {
        let notes = "Great with lemon.\nhttps://www.tiktok.com/@cook/video/123\nMail me at cook@example.com"
        let links = RecipeNotesLinks.webLinks(in: notes)
        #expect(links.map(\.url.absoluteString) == ["https://www.tiktok.com/@cook/video/123"])
        let drawn = RecipeNotesLinks.linked(notes, linkColor: .green)
        #expect(String(drawn.characters) == notes, "the notes' text is unchanged")
        let linkedRuns = drawn.runs.filter { $0.link != nil }
        #expect(linkedRuns.count == 1)
        #expect(RecipeNotesLinks.webLinks(in: "No address here.").isEmpty)
    }

    // MARK: - The editor's opening note

    @Test func theOpeningNoteNamesTheSourceAndThePagesNumbers() throws {
        let draft = PastedRecipeDraft(name: "Soup", servings: 2, ingredients: [], steps: [], reader: .pageData)
        let source = SharedRecipeSource(
            url: URL(string: "https://www.soups.example.com/a"),
            label: SharedPageLabel(calories: 420, protein: 31, origin: .page))
        let note = try #require(PastedReadNote(seed: PastedRecipeSeed(draft: draft, rows: [], shared: source)))
        #expect(note.sourceHost == "soups.example.com")
        #expect(note.sentences.count == 3)
        #expect(note.sentences[1].contains("420") && note.sentences[1].contains("31"))
    }

    @Test func aPastedRecipeReadByTheModelStillOpensWithNoNote() {
        let draft = PastedRecipeDraft(name: "Soup", servings: 2, ingredients: [], steps: [], reader: .model)
        #expect(PastedReadNote(seed: PastedRecipeSeed(draft: draft, rows: [])) == nil)
        #expect(PastedReadNote.labelSentence(SharedPageLabel(calories: nil, protein: nil, origin: .page)) == nil)
    }

    // MARK: - The inbox

    private static func temporaryInbox() -> (SharedRecipeInbox, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedRecipeReviewTests-\(UUID().uuidString)", isDirectory: true)
        return (SharedRecipeInbox(directory: directory), directory)
    }

    @Test func theInboxListsOldestFirstAndRemovesARecordWithItsPhoto() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let older = SharedRecipeInboxRecord(createdAt: Date(timeIntervalSinceNow: -60), urlString: "https://a.example.com/1")
        var newer = SharedRecipeInboxRecord(createdAt: Date(), text: "caption")
        newer.photoFileName = newer.id.uuidString + ".jpg"
        try inbox.save(older)
        try inbox.save(newer, photo: Data([0xFF, 0xD8]))
        #expect(inbox.records().map(\.id) == [older.id, newer.id])
        #expect(inbox.photoData(for: newer) == Data([0xFF, 0xD8]))
        #expect(inbox.photos(for: newer) == [Data([0xFF, 0xD8])])
        #expect(inbox.photoData(for: older) == nil)
        #expect(inbox.photos(for: older).isEmpty)
        #expect(inbox.remove(newer.id))
        #expect(inbox.records().map(\.id) == [older.id])
        #expect((try FileManager.default.contentsOfDirectory(atPath: directory.path)).count == 1)
    }

    /// The names of the files in `directory`, sorted.
    private static func fileNames(in directory: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    /// `count` small, distinct stand-ins for reduced pictures.
    private static func pictures(_ count: Int) -> [Data] {
        (0..<count).map { Data([0xFF, 0xD8, UInt8($0)]) }
    }

    @Test func severalPicturesComeBackInShareOrderAndLeaveWithTheirRecord() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let record = SharedRecipeInboxRecord(urlString: "https://a.example.com/1")
        let photos = Self.pictures(9)
        let saved = try inbox.save(record, photos: photos)
        let id = record.id.uuidString
        #expect(saved.photoFileName == id + ".jpg")
        #expect(saved.photoFileNames?.count == 9)
        #expect(Array((saved.photoFileNames ?? []).prefix(3)) == [id + ".jpg", id + "-02.jpg", id + "-03.jpg"])

        let read = try #require(inbox.record(id: record.id))
        #expect(read.photoFileNames == saved.photoFileNames)
        #expect(inbox.photos(for: read) == photos)
        #expect(inbox.photoData(for: read) == photos.first, "the single-picture call gives the first")
        #expect(try Self.fileNames(in: directory).count == 10)
        #expect(inbox.remove(record.id))
        #expect(try Self.fileNames(in: directory).isEmpty, "a removed record leaves no picture behind")
    }

    @Test func aRecordFromBeforeSeveralPicturesStillReadsItsPicture() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let id = UUID()
        // The JSON an earlier build of the extension wrote: one photo name and no list of names.
        let json = """
        {"createdAt":"2027-01-15T08:00:00Z","id":"\(id.uuidString)","photoFileName":"\(id.uuidString).jpg","text":"caption"}
        """
        try Data(json.utf8).write(to: directory.appendingPathComponent(id.uuidString + ".json"))
        try Data([0xFF, 0xD8, 0x01]).write(to: directory.appendingPathComponent(id.uuidString + ".jpg"))

        let read = try #require(inbox.record(id: id))
        #expect(read.photoFileNames == nil)
        #expect(inbox.photos(for: read) == [Data([0xFF, 0xD8, 0x01])])
        #expect(inbox.photoData(for: read) == Data([0xFF, 0xD8, 0x01]))
        #expect(inbox.remove(id))
        #expect(try Self.fileNames(in: directory).isEmpty)
    }

    @Test func aPhotoNameThatIsNotTheRecordsOwnIsNeverRead() throws {
        let parent = FileManager.default.temporaryDirectory
            .appendingPathComponent("SharedRecipeReviewTests-\(UUID().uuidString)", isDirectory: true)
        let directory = parent.appendingPathComponent("Inbox", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: parent) }
        let inbox = SharedRecipeInbox(directory: directory)
        let other = try inbox.save(SharedRecipeInboxRecord(text: "someone else's"), photos: Self.pictures(1))
        try Data("secret".utf8).write(to: parent.appendingPathComponent("secrets.jpg"))

        // The old single name, forged: a path out of the inbox.
        var record = SharedRecipeInboxRecord()
        record.photoFileName = "../secrets.jpg"
        try inbox.save(record)
        let read = try #require(inbox.record(id: record.id))
        #expect(read.photoFileName == "../secrets.jpg", "precondition: the forged name reached the file")
        #expect(inbox.photoData(for: read) == nil)
        #expect(inbox.photos(for: read).isEmpty)

        // The list of names, forged among genuine ones: a path, another record's picture, a name
        // from the wrong place in the list. Only the genuine first and fourth are opened.
        var listed = SharedRecipeInboxRecord(text: "caption")
        let id = listed.id.uuidString
        _ = try inbox.save(listed, photos: Self.pictures(4))
        listed.photoFileName = "../secrets.jpg"
        listed.photoFileNames = [id + ".jpg", "../secrets.jpg", other.photoFileName ?? "", id + "-04.jpg", id + "-02.jpg"]
        try inbox.save(listed)   // no pictures given: the record is written as it is, over the first
        let listedRead = try #require(inbox.record(id: listed.id))
        #expect(listedRead.photoFileNames?.count == 5, "precondition: the forged names reached the file")
        #expect(inbox.photos(for: listedRead) == [Self.pictures(4)[0], Self.pictures(4)[3]])
    }

    @Test func morePicturesThanTheLimitAreCut() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let limit = SharedRecipeInbox.maxPhotos
        #expect(limit == 20)
        let record = SharedRecipeInboxRecord()
        let saved = try inbox.save(record, photos: Self.pictures(limit + 5))
        #expect(saved.photoFileNames?.count == limit)
        #expect(try Self.fileNames(in: directory).count == limit + 1)

        // A record that claims more names than the limit is cut when read, and opens no more.
        var greedy = saved
        greedy.photoFileNames = (saved.photoFileNames ?? []) + [record.id.uuidString + "-21.jpg"]
        try Data([0xFF]).write(to: directory.appendingPathComponent(record.id.uuidString + "-21.jpg"))
        try inbox.save(greedy)
        let read = try #require(inbox.record(id: record.id))
        #expect(read.photoFileNames?.count == limit)
        #expect(inbox.photos(for: read) == Array(Self.pictures(limit + 5).prefix(limit)))
        #expect(inbox.photos(for: greedy).count == limit, "even a record that was never cut opens no more")
    }

    @Test func theOldestRecordIsEvictedWithEveryPicture() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let cap = SharedRecipeInbox.maxRecords
        var ids: [UUID] = []
        for index in 0..<cap {
            let record = SharedRecipeInboxRecord(createdAt: Date(timeIntervalSince1970: 1_800_000_000 + Double(index)))
            try inbox.save(record, photos: Self.pictures(3))
            // Eviction goes by the record file's modification date, as in the extension.
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSince1970: 1_800_000_000 + Double(index))],
                ofItemAtPath: directory.appendingPathComponent(record.id.uuidString + ".json").path)
            ids.append(record.id)
        }
        #expect(try Self.fileNames(in: directory).count == cap * 4)

        let newest = SharedRecipeInboxRecord(createdAt: Date(timeIntervalSince1970: 1_800_001_000))
        try inbox.save(newest, photos: Self.pictures(2))
        let names = try Self.fileNames(in: directory)
        let evicted = ids[0].uuidString
        let leftBehind = names.filter { $0.hasPrefix(evicted) }
        #expect(leftBehind.isEmpty, "the evicted record left \(leftBehind) behind")
        #expect(names.count == (cap - 1) * 4 + 3)
        #expect(inbox.records().map(\.id) == Array(ids.dropFirst()) + [newest.id])
    }

    @Test func oldSharesAndStrayFilesArePurgedAndClearEmptiesTheInbox() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stale = SharedRecipeInboxRecord(createdAt: Date(timeIntervalSinceNow: -8 * 24 * 3600), text: "old")
        let fresh = SharedRecipeInboxRecord(text: "new")
        try inbox.save(stale, photos: Self.pictures(6))
        try inbox.save(fresh, photos: Self.pictures(4))
        try Data("junk".utf8).write(to: directory.appendingPathComponent("notes.txt"))
        // A picture whose record is gone: what a failed removal would leave.
        try Data([0xFF]).write(to: directory.appendingPathComponent(UUID().uuidString + "-03.jpg"))
        #expect(try Self.fileNames(in: directory).count == 7 + 5 + 2)
        inbox.purgeExpired()
        #expect(inbox.records().map(\.id) == [fresh.id])
        let kept = try Self.fileNames(in: directory)
        let allAreTheFreshRecords = kept.filter { !$0.hasPrefix(fresh.id.uuidString) }.isEmpty
        #expect(kept.count == 5 && allAreTheFreshRecords, "the purge left \(kept)")
        let freshRead = try #require(inbox.record(id: fresh.id))
        #expect(inbox.photos(for: freshRead) == Self.pictures(4))
        #expect(inbox.clear())
        #expect(inbox.records().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: directory.path), "clear takes every picture with the inbox")
    }

    @Test func aRecordsAddressMustBeAWebAddress() {
        #expect(SharedRecipeInboxRecord(urlString: "file:///etc/passwd").url == nil)
        #expect(SharedRecipeInboxRecord(urlString: "https://a.example.com/r").url != nil)
        #expect(SharedRecipeInboxRecord(urlString: "https://a.example.com/" + String(repeating: "x", count: 3000)).url == nil)
    }

    @Test func theShareLinkOpensTheReviewAndOtherLinksDoNot() throws {
        let link = try #require(SharedRecipeLink.url(for: UUID()))
        #expect(SharedRecipeReviewRequest.request(from: link))
        #expect(!SharedRecipeReviewRequest.request(from: URL(string: "fernlet://widget/home")!))
    }
}
