// SharedRecipeReviewTests.swift
// FernletTests
//
// Share a recipe into Fernlet (owner picks 2026-11-30): what a share reads as (the Safari page first,
// then caption text, a photo, and last a fetched link, with TikTok and Instagram links never fetched),
// what the editor's opening note says, how a kept link is cleaned, and the inbox's bounds. The page
// fetch and the photo reading are injected, so nothing here touches a network or Vision; AI is off.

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
            recognizeText: { _ in photoText })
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
        let seed = try #require(Self.seed(await Self.reader(log: log).read(record, photo: nil)))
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
        #expect(Self.gap(await Self.reader().read(record, photo: nil)) == .noRecipeOnPage)
    }

    @Test func aCaptionSharedAsTextIsReadAndKeepsItsLinkAndNumbers() async throws {
        let log = FetchLog()
        let caption = "Garlic Ramen\n420 Calories 30gP\nIngredients:\n200 g ramen\n2 cloves garlic\n1. Boil."
        let record = SharedRecipeInboxRecord(
            urlString: "https://www.tiktok.com/@cook/video/123?_r=1&_t=abc", text: caption)
        let seed = try #require(Self.seed(await Self.reader(log: log).read(record, photo: nil)))
        #expect(log.urls.isEmpty)
        #expect(seed.name == "Garlic Ramen")
        #expect(seed.shared?.url?.absoluteString == "https://www.tiktok.com/@cook/video/123")
        #expect(seed.shared?.label == SharedPageLabel(calories: 420, protein: 30, origin: .caption))
        let everyNoteIsShared = seed.rowNotes.values.filter { !$0.isShared }.isEmpty
        #expect(everyNoteIsShared)
    }

    @Test func aTikTokOrInstagramLinkIsNeverFetched() async {
        let log = FetchLog()
        for link in ["https://www.tiktok.com/t/ZTabc/", "https://vm.tiktok.com/ZMabc/",
                     "https://www.instagram.com/reel/Cabc/?igsh=xyz", "https://instagram.com/p/Cabc/"] {
            let reading = await Self.reader(html: "<html></html>", log: log).read(
                SharedRecipeInboxRecord(urlString: link), photo: nil)
            #expect(Self.gap(reading) == .videoLink, "\(link)")
        }
        #expect(log.urls.isEmpty)
        #expect(!SharedRecipeSource.isNeverFetched(URL(string: "https://nottiktok.com/x")!))
    }

    @Test func aCommentAroundAVideoLinkStillAsksForTheCaption() async {
        let record = SharedRecipeInboxRecord(
            urlString: "https://www.instagram.com/reel/Cabc/", text: "look at this https://www.instagram.com/reel/Cabc/")
        #expect(Self.gap(await Self.reader().read(record, photo: nil)) == .videoLink)
    }

    @Test func aBareLinkIsFetchedAndRead() async throws {
        let log = FetchLog()
        let html = "<html><head><script type=\"application/ld+json\">\(Self.recipeJSONLD)</script></head><body>x</body></html>"
        let record = SharedRecipeInboxRecord(urlString: "https://noodles.example.com/ramen#comments")
        let seed = try #require(Self.seed(await Self.reader(html: html, log: log).read(record, photo: nil)))
        #expect(log.urls.map(\.absoluteString) == ["https://noodles.example.com/ramen"])
        #expect(seed.name == "Garlic Ramen")
    }

    @Test func aLinkThatCannotBeFetchedSaysSo() async {
        let record = SharedRecipeInboxRecord(urlString: "https://noodles.example.com/ramen")
        #expect(Self.gap(await Self.reader(html: nil).read(record, photo: nil)) == .pageUnreadable)
    }

    @Test func aPhotoIsReadFromItsText() async throws {
        let record = SharedRecipeInboxRecord(photoFileName: "x.jpg")
        let text = "Garlic Ramen\nIngredients\n200 g ramen\nMethod\n1. Boil."
        let seed = try #require(Self.seed(await Self.reader(photoText: text).read(record, photo: Data([1]))))
        #expect(seed.name == "Garlic Ramen")
        #expect(seed.shared?.url == nil)
        #expect(Self.gap(await Self.reader(photoText: "  ").read(record, photo: Data([1]))) == .noTextInPhoto)
        #expect(Self.gap(await Self.reader(photoText: "Just a nice bowl").read(record, photo: Data([1]))) == .noIngredients)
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
        #expect(inbox.photoData(for: older) == nil)
        #expect(inbox.remove(newer.id))
        #expect(inbox.records().map(\.id) == [older.id])
        #expect((try FileManager.default.contentsOfDirectory(atPath: directory.path)).count == 1)
    }

    @Test func aPhotoNameThatIsNotTheRecordsOwnIsNeverRead() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        var record = SharedRecipeInboxRecord()
        record.photoFileName = "../../secrets.jpg"
        try inbox.save(record)
        #expect(inbox.photoData(for: record) == nil)
    }

    @Test func oldSharesAndStrayFilesArePurgedAndClearEmptiesTheInbox() throws {
        let (inbox, directory) = Self.temporaryInbox()
        defer { try? FileManager.default.removeItem(at: directory) }
        let stale = SharedRecipeInboxRecord(createdAt: Date(timeIntervalSinceNow: -8 * 24 * 3600), text: "old")
        let fresh = SharedRecipeInboxRecord(text: "new")
        try inbox.save(stale)
        try inbox.save(fresh)
        try Data("junk".utf8).write(to: directory.appendingPathComponent("notes.txt"))
        inbox.purgeExpired()
        #expect(inbox.records().map(\.id) == [fresh.id])
        #expect((try FileManager.default.contentsOfDirectory(atPath: directory.path)).count == 1)
        #expect(inbox.clear())
        #expect(inbox.records().isEmpty)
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
