// SharedRecipeReadingCancelTests.swift
// FernletTests
//
// Leaving a share's review stops its reading (2026-12-03). Cancel used to close the sheet while the
// reading ran on to its end behind it: every picture read, every page and slide asked for, every
// model call made and every ingredient matched, for a result nobody would see. These tests cancel a
// reading from inside one of its injected steps (a picture's text reader, the page fetch, the post
// transport), which is where leaving the review lands, and say what must not happen afterwards.
//
// Nothing here touches a network, Vision or a model: the fixtures are the injected ones
// `SharedRecipeReviewTests` and `RecipePostFetchTests` use (whose made-up posts are reused), AI off.

import Foundation
import Testing
import AIContext
import AppServices
import FernletDomainModel
import FoodCatalog
@testable import AIProviders
@testable import Fernlet

/// One piece of work run in a task of its own, so that a step injected into it (a picture's text
/// reader, the page fetch, the post transport) can cancel that task from inside: what leaving the
/// review does to a reading that is under way.
nonisolated final class CancellableReadingRun: @unchecked Sendable {
    /// What the task came to. Written and read on the main actor only.
    @MainActor private final class Outcome<Value> {
        var value: Value?
        var wasCancelled = false
    }

    private let lock = NSLock()
    private var task: Task<Void, Never>?

    /// Cancels the task. Does nothing before ``run(cancelledFirst:_:)`` has started one.
    func cancel() {
        lock.withLock { task }?.cancel()
    }

    /// Runs `work` in its own task and returns what it came to, and whether that task had been
    /// cancelled by the time it ended. With `cancelledFirst` the task is cancelled before it starts.
    @MainActor
    func run<Value>(
        cancelledFirst: Bool = false, _ work: @escaping @MainActor () async -> Value
    ) async throws -> (value: Value, wasCancelled: Bool) {
        let outcome = Outcome<Value>()
        // The task's body waits for the main actor, which this function holds until `task.value`.
        let task = Task { @MainActor in
            outcome.value = await work()
            outcome.wasCancelled = Task.isCancelled
        }
        lock.withLock { self.task = task }
        if cancelledFirst { task.cancel() }
        await task.value
        let value = try #require(outcome.value)
        return (value, outcome.wasCancelled)
    }
}

/// A post transport that answers each address from a table, records every address it was asked for,
/// and cancels the reading when one chosen address is asked for. An address with no entry fails as a
/// dropped connection does.
nonisolated final class CancellingRecipePostTransport: RecipePostTransporting, @unchecked Sendable {
    /// What becomes of the request the reading is cancelled on.
    enum Ending: Sendable {
        /// It is answered from the table all the same, as a request that had already landed is.
        case answered
        /// It throws, as `URLSession` does for a request cut short.
        case cutShort
    }

    private let lock = NSLock()
    private var seen: [String] = []
    private let answers: [String: RecipePostAnswer]
    private let cancelAt: String?
    private let ending: Ending
    private let run: CancellableReadingRun

    /// - Parameters:
    ///   - answers: What each address answers with.
    ///   - cancelAt: The address whose request cancels `run`; nil cancels nothing.
    ///   - ending: What becomes of that request.
    ///   - run: The reading to cancel.
    init(_ answers: [String: RecipePostAnswer], cancelAt: String?, ending: Ending = .answered, run: CancellableReadingRun) {
        self.answers = answers
        self.cancelAt = cancelAt
        self.ending = ending
        self.run = run
    }

    /// The addresses asked for, in order.
    var addresses: [String] { lock.withLock { seen } }

    func answer(for request: URLRequest, maxBytes: Int, stayingOn site: RecipePostSite?) async throws -> RecipePostAnswer {
        let address = request.url?.absoluteString ?? ""
        lock.withLock { seen.append(address) }
        if address == cancelAt {
            run.cancel()
            if ending == .cutShort { throw CancellationError() }
        }
        guard let found = answers[address] else { throw RecipePostTransportError.network }
        return found
    }
}

/// Pins that a share's reading stops when its task is cancelled, which is what leaving the review
/// does: no picture is read after the one under way, no page, slide or spoken-words file is asked
/// for, no further step is written, and a reading already cancelled asks for nothing at all. Pins
/// too that a cancelled reading never starts Instagram's or TikTok's hour of rest (leaving the review
/// is not the site refusing), while the post it had already asked for stays counted. One case reads
/// pictures, a link and a post to their ends with nothing cancelled, so the guards change nothing
/// there and ingredients matched off the main actor still bind.
///
/// What a cancelled reading returns is to be dropped by its caller; these tests only say it opens
/// nothing.
@MainActor
struct SharedRecipeReadingCancelTests {
    // MARK: - Fixtures (made up)

    /// The post reader's made-up posts and pages.
    private typealias Post = RecipePostFetchTests

    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    /// What an injected step was asked for, in order, from whichever thread it ran on.
    private final class StepLog: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String] = []

        func note(_ entry: String) { lock.withLock { entries.append(entry) } }
        var all: [String] { lock.withLock { entries } }
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let link = "https://noodles.example.com/ramen"
    /// A page whose own data holds one recipe.
    private static let recipePage = "<html><head><script type=\"application/ld+json\">\(Post.recipeJSONLD)</script></head><body>x</body></html>"
    /// A caption that only points at the creator's own website.
    private static let pointingCaption = "The creamiest ramen! Full recipe at example.com/garlic-ramen?utm_source=ig 🙌"

    private static func gate() -> FernletAIGate {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        return FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off)
    }

    private static func scratchDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "SharedRecipeReadingCancelTests.\(UUID().uuidString)"))
    }

    /// A share reader with AI off whose injected steps can cancel `run`.
    ///
    /// - Parameters:
    ///   - pages: Told each address the page fetch is asked for.
    ///   - pictures: Told each picture the text reader is handed, as "picture 0", "picture 1", …
    ///   - html: What a fetched page answers with; nil fails the fetch.
    ///   - pictureTexts: What the text reader finds on each picture, by its number.
    ///   - cancelsAtPicture: The picture whose reading cancels `run`.
    ///   - cancelsAtFetch: Whether a page fetch cancels `run` before it answers.
    ///   - postReader: Reads a post's link; nil reaches no network at all.
    private static func reader(
        run: CancellableReadingRun, pages: StepLog = StepLog(), pictures: StepLog = StepLog(), html: String? = nil,
        pictureTexts: [String] = [], cancelsAtPicture: Int? = nil, cancelsAtFetch: Bool = false,
        postReader: RecipePostReader? = nil
    ) -> SharedRecipeReader {
        let ramen = FoodItem(name: "Ramen", servingSize: 100, servingUnit: "g",
                             macros: Macros(protein: 5, carbs: 10, fat: 2), micronutrients: Micronutrients(),
                             category: "Fixtures", source: .usda, tags: [])
        return SharedRecipeReader(
            catalog: FoodCatalog(source: InMemoryBundledFoodSource([ramen])), aiEnabled: false, gate: gate(),
            fetchPage: { url in
                pages.note(url.absoluteString)
                if cancelsAtFetch { run.cancel() }
                guard let html else { throw RecipeWebImportError.fetchFailed }
                return html
            },
            recognizeLines: { data in
                // A shared picture here is one byte, its number; a post's fake slide carries its number fifth.
                let picture = data.count > 4 ? Int(data[data.startIndex + 4]) : Int(data.first ?? 0)
                pictures.note("picture \(picture)")
                if picture == cancelsAtPicture { run.cancel() }
                return RecognizedLinesFixture.stacked(pictureTexts.indices.contains(picture) ? pictureTexts[picture] : "")
            },
            postReader: postReader ?? .offline())
    }

    /// A post reader that asks `transport`, on a scratch tally read against ``now``.
    private static func postReader(_ transport: CancellingRecipePostTransport, defaults: UserDefaults) -> RecipePostReader {
        RecipePostReader(transport: transport, defaults: defaults, now: { Self.now })
    }

    /// `count` shared pictures, each one byte: its number.
    private static func photos(_ count: Int) -> [Data] {
        (0..<count).map { Data([UInt8($0)]) }
    }

    private static func record(_ link: String) -> SharedRecipeInboxRecord {
        SharedRecipeInboxRecord(urlString: link)
    }

    /// An Instagram carousel of three slides: its post page, its embed page and the slides.
    private static func carousel() throws -> [String: RecipePostAnswer] {
        let embed = try Post.embedPage(caption: "Recipe in the slides", slides: 3)
        return [
            Post.instagramPost: CannedRecipePostTransport.page(Post.instagramPage(caption: "Recipe in the slides"), at: Post.instagramPost),
            Post.instagramEmbed: CannedRecipePostTransport.page(embed, at: Post.instagramEmbed),
            Post.slideAddress(0): Post.slidePicture(0), Post.slideAddress(1): Post.slidePicture(1), Post.slideAddress(2): Post.slidePicture(2)
        ]
    }

    private static func seed(_ reading: SharedRecipeReading) -> PastedRecipeSeed? {
        if case .recipe(let seed) = reading { return seed }
        return nil
    }

    private static func gap(_ reading: SharedRecipeReading) -> SharedRecipeGap? {
        if case .gap(let gap, _) = reading { return gap }
        return nil
    }

    // MARK: - Pictures

    @Test func noPictureIsReadAfterTheOneUnderWayAtCancel() async throws {
        let run = CancellableReadingRun()
        let pictures = StepLog()
        let told = StepLog()
        let reader = Self.reader(
            run: run, pictures: pictures, pictureTexts: [Post.slideText, Post.slideText, Post.slideText], cancelsAtPicture: 0)
        let read = try await run.run {
            await reader.read(photos: Self.photos(3), source: SharedRecipeSource(), progress: { told.note("\($0.picture)") })
        }
        #expect(read.wasCancelled)
        #expect(pictures.all == ["picture 0"], "pictures 2 and 3 are never read")
        #expect(told.all == ["1"], "and the review is told of no further picture")
        #expect(SharedRecipeReader.isGap(read.value), "a cancelled reading opens nothing")
    }

    // MARK: - A link

    @Test func aLinkIsNotFetchedForAReadingAlreadyCancelled() async throws {
        let run = CancellableReadingRun()
        let pages = StepLog()
        let reader = Self.reader(run: run, pages: pages, html: Self.recipePage)
        let read = try await run.run(cancelledFirst: true) { await reader.read(Self.record(Self.link), photos: []) }
        #expect(read.wasCancelled)
        #expect(pages.all.isEmpty, "no request is made")
        #expect(SharedRecipeReader.isGap(read.value))
    }

    @Test func aPageThatArrivesAsTheReviewClosesIsNotReadIntoARecipe() async throws {
        let run = CancellableReadingRun()
        let pages = StepLog()
        let reader = Self.reader(run: run, pages: pages, html: Self.recipePage, cancelsAtFetch: true)
        let read = try await run.run { await reader.read(Self.record(Self.link), photos: []) }
        #expect(read.wasCancelled)
        #expect(pages.all == [Self.link], "the one request already under way, and no other")
        #expect(SharedRecipeReader.isGap(read.value), "the page is not read and no food is matched")
    }

    // MARK: - A post

    @Test func aPostIsNeitherAskedForNorCountedForAReadingAlreadyCancelled() async throws {
        let run = CancellableReadingRun()
        let transport = CancellingRecipePostTransport(try Self.carousel(), cancelAt: nil, run: run)
        let defaults = try Self.scratchDefaults()
        let reader = Self.reader(run: run, postReader: Self.postReader(transport, defaults: defaults))
        let read = try await run.run(cancelledFirst: true) { await reader.read(Self.record(Post.instagramPost), photos: []) }
        #expect(read.wasCancelled)
        #expect(transport.addresses.isEmpty, "nothing is asked of Instagram")
        #expect(RecipePostTally.budget(for: .instagram, in: defaults, now: Self.now).used == 0, "and no post is counted")
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: Self.now) == .open)
    }

    @Test func aCancelledPostAsksForNoFurtherSlideAndReadsNone() async throws {
        let run = CancellableReadingRun()
        let transport = CancellingRecipePostTransport(try Self.carousel(), cancelAt: Post.slideAddress(0), run: run)
        let defaults = try Self.scratchDefaults()
        let pictures = StepLog()
        let reader = Self.reader(
            run: run, pictures: pictures, pictureTexts: [Post.slideText, "", ""],
            postReader: Self.postReader(transport, defaults: defaults))
        let read = try await run.run { await reader.read(Self.record(Post.instagramPost), photos: []) }
        #expect(read.wasCancelled)
        #expect(transport.addresses == [Post.instagramPost, Post.instagramEmbed, Post.slideAddress(0)],
                "slides 2 and 3 are never asked for")
        #expect(pictures.all.isEmpty, "and no slide is read")
        #expect(SharedRecipeReader.isGap(read.value))
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: Self.now) == .open)
    }

    @Test func aCancelledPostNeverGoesOnToTheCreatorsWebsite() async throws {
        let answers = [
            Post.instagramReel: CannedRecipePostTransport.page(Post.instagramPage(caption: Self.pointingCaption), at: Post.instagramReel)
        ]
        // The control: nothing cancelled, the creator's page is fetched.
        do {
            let run = CancellableReadingRun()
            let pages = StepLog()
            let transport = CancellingRecipePostTransport(answers, cancelAt: nil, run: run)
            let defaults = try Self.scratchDefaults()
            let reader = Self.reader(
                run: run, pages: pages, html: Self.recipePage, postReader: Self.postReader(transport, defaults: defaults))
            let read = try await run.run { await reader.read(Self.record(Post.instagramReel), photos: []) }
            #expect(pages.all == ["https://example.com/garlic-ramen"])
            #expect(Self.seed(read.value)?.name == "Garlic Ramen")
        }
        let run = CancellableReadingRun()
        let pages = StepLog()
        let transport = CancellingRecipePostTransport(answers, cancelAt: Post.instagramReel, run: run)
        let defaults = try Self.scratchDefaults()
        let reader = Self.reader(
            run: run, pages: pages, html: Self.recipePage, postReader: Self.postReader(transport, defaults: defaults))
        let read = try await run.run { await reader.read(Self.record(Post.instagramReel), photos: []) }
        #expect(read.wasCancelled)
        #expect(transport.addresses == [Post.instagramReel])
        #expect(pages.all.isEmpty, "the creator's page is never fetched")
        #expect(SharedRecipeReader.isGap(read.value))
    }

    // MARK: - The hour of rest

    @Test func aCancelledPostDoesNotStartTheSitesHourOfRest() async throws {
        let refusal = CannedRecipePostTransport.page("<html>no</html>", at: Post.instagramReel, status: 403)
        // The control: the same answer in a reading nobody cancelled is a refusal, and the site rests.
        do {
            let run = CancellableReadingRun()
            let defaults = try Self.scratchDefaults()
            let transport = CancellingRecipePostTransport([Post.instagramReel: refusal], cancelAt: nil, run: run)
            let reader = Self.reader(run: run, postReader: Self.postReader(transport, defaults: defaults))
            let read = try await run.run { await reader.read(Self.record(Post.instagramReel), photos: []) }
            #expect(!read.wasCancelled)
            #expect(Self.gap(read.value) == .postRefused(.instagram))
            #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: Self.now) == .resting)
        }
        // R2: two endings. Whether the cut-off request comes back as the site's "no" or as nothing at
        // all, leaving the review is not the site refusing.
        for ending in [CancellingRecipePostTransport.Ending.answered, .cutShort] {
            let run = CancellableReadingRun()
            let defaults = try Self.scratchDefaults()
            let transport = CancellingRecipePostTransport(
                [Post.instagramReel: refusal], cancelAt: Post.instagramReel, ending: ending, run: run)
            let reader = Self.reader(run: run, postReader: Self.postReader(transport, defaults: defaults))
            let read = try await run.run { await reader.read(Self.record(Post.instagramReel), photos: []) }
            #expect(read.wasCancelled, "\(ending)")
            #expect(transport.addresses == [Post.instagramReel], "asked once, never again (\(ending))")
            #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: Self.now) == .open, "no rest (\(ending))")
            #expect(RecipePostTally.budget(for: .instagram, in: defaults, now: Self.now).used == 1,
                    "the request was sent, so the post stays counted (\(ending))")
            #expect(SharedRecipeReader.isGap(read.value), "\(ending)")
        }
    }

    @Test func aSlideRefusedAsTheReviewClosesStartsNoRest() async throws {
        var answers = try Self.carousel()
        answers[Post.slideAddress(1)] = RecipePostAnswer(
            statusCode: 403, finalURL: URL(string: Post.slideAddress(1)), mimeType: "text/html", body: Data("no".utf8))
        let run = CancellableReadingRun()
        let defaults = try Self.scratchDefaults()
        let transport = CancellingRecipePostTransport(answers, cancelAt: Post.slideAddress(1), run: run)
        let reader = Self.reader(run: run, postReader: Self.postReader(transport, defaults: defaults))
        let read = try await run.run { await reader.read(Self.record(Post.instagramPost), photos: []) }
        #expect(read.wasCancelled)
        #expect(transport.addresses.last == Post.slideAddress(1), "slide 3 is never asked for")
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: Self.now) == .open)
        #expect(SharedRecipeReader.isGap(read.value))
    }

    @Test func aSpokenWordsFileRefusedAsTheReviewClosesStartsNoRest() async throws {
        let page = try Post.tiktokPage(item: ["desc": Post.steplessCaption, "video": Post.spokenWordsBlock()])
        let answers = [
            Post.tiktokVideo: CannedRecipePostTransport.page(page, at: Post.tiktokVideo),
            Post.spokenFile: Post.spokenAnswer("", status: 403)
        ]
        let run = CancellableReadingRun()
        let defaults = try Self.scratchDefaults()
        let transport = CancellingRecipePostTransport(answers, cancelAt: Post.spokenFile, run: run)
        let reader = Self.reader(run: run, postReader: Self.postReader(transport, defaults: defaults))
        let read = try await run.run { await reader.read(Self.record(Post.tiktokVideo), photos: []) }
        #expect(read.wasCancelled)
        #expect(transport.addresses == [Post.tiktokVideo, Post.spokenFile])
        #expect(RecipePostTally.standing(for: .tiktok, in: defaults, now: Self.now) == .open)
    }

    // MARK: - Nothing cancelled

    @Test func aReadingThatIsNotCancelledIsUnchanged() async throws {
        let run = CancellableReadingRun()

        // Three shared pictures, the recipe on the second: every one is read.
        let pictures = StepLog()
        let photoReader = Self.reader(run: run, pictures: pictures, pictureTexts: ["", Post.slideText, ""])
        let pictureRun = try await run.run { await photoReader.read(photos: Self.photos(3), source: SharedRecipeSource()) }
        #expect(!pictureRun.wasCancelled)
        #expect(pictures.all == ["picture 0", "picture 1", "picture 2"])
        #expect(!SharedRecipeReader.isGap(pictureRun.value))

        // A link: fetched once, and its ingredients (now matched off the main actor) still bind.
        let pages = StepLog()
        let linkReader = Self.reader(run: run, pages: pages, html: Self.recipePage)
        let linkRun = try await run.run { await linkReader.read(Self.record(Self.link), photos: []) }
        let seed = try #require(Self.seed(linkRun.value))
        #expect(!linkRun.wasCancelled)
        #expect(pages.all == [Self.link])
        #expect(seed.name == "Garlic Ramen")
        #expect(seed.ingredients.count == 2)
        #expect(seed.ingredients.first?.selectedFoodItemId != nil, "200 g ramen binds the catalog's ramen")
        #expect(seed.steps.map(\.text) == ["Boil the ramen."])

        // A carousel post: its page, its embed page and every slide, each slide read.
        let slides = StepLog()
        let defaults = try Self.scratchDefaults()
        let transport = CancellingRecipePostTransport(try Self.carousel(), cancelAt: nil, run: run)
        let carouselReader = Self.reader(
            run: run, pictures: slides, pictureTexts: ["", Post.slideText, ""],
            postReader: Self.postReader(transport, defaults: defaults))
        let postRun = try await run.run { await carouselReader.read(Self.record(Post.instagramPost), photos: []) }
        #expect(!postRun.wasCancelled)
        #expect(transport.addresses == [
            Post.instagramPost, Post.instagramEmbed, Post.slideAddress(0), Post.slideAddress(1), Post.slideAddress(2)
        ])
        #expect(slides.all == ["picture 0", "picture 1", "picture 2"])
        #expect(!SharedRecipeReader.isGap(postRun.value))
        #expect(RecipePostTally.budget(for: .instagram, in: defaults, now: Self.now).used == 1)
        #expect(RecipePostTally.standing(for: .instagram, in: defaults, now: Self.now) == .open)
    }

    // MARK: - The readers underneath

    @Test func theTextReadersDoNothingInACancelledTask() async throws {
        let text = Post.linedCaption
        let whole = await PastedRecipeReader.read(text, aiEnabled: false, gate: Self.gate())
        #expect(whole != nil, "the control: this text reads")
        let cancelled = Task { @MainActor in
            await PastedRecipeReader.read(text, aiEnabled: false, gate: Self.gate())
        }
        cancelled.cancel()
        #expect(await cancelled.value == nil)

        let blocks = try #require(RecipePartsReader.blocks(fromText: Post.steplessPartsCaption))
        let told = StepLog()
        let parts = await RecipePartsReader.read(
            blocks: blocks, aiEnabled: false, gate: Self.gate(), progress: { block, _ in told.note("\(block)") })
        #expect(parts.parts.count >= 2, "the control: this text reads as parts")
        #expect(told.all.count == blocks.count)
        let untold = StepLog()
        let stopped = Task { @MainActor in
            await RecipePartsReader.read(
                blocks: blocks, aiEnabled: false, gate: Self.gate(), progress: { block, _ in untold.note("\(block)") }
            ).parts.count
        }
        stopped.cancel()
        #expect(await stopped.value == 0, "no block is read")
        #expect(untold.all.isEmpty, "and the review is told of none")
    }

    @Test func noFurtherStepIsWrittenAfterCancel() async throws {
        let kept = SpokenStepText.kept(in: Post.spokenMethod)
        try #require(kept.count >= 2)
        let run = CancellableReadingRun()
        let asked = StepLog()
        let written = try await run.run {
            await SpokenStepWriter.steps(for: kept) { sentence in
                asked.note(sentence.sentence)
                run.cancel()
                return nil
            }
        }
        #expect(written.wasCancelled)
        #expect(asked.all.count == 1, "the helper is asked for the step under way and no other")
        #expect(written.value.steps.count == 1)
    }
}
