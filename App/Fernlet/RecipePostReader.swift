// RecipePostReader.swift
// Fernlet
//
// Instagram / TikTok post reading (owner picks 2026-11-30, pages H5hd16Wct1xZtSmV9fzr2M and
// CGH3adr14votMrAKAhwjXe; Docs/No-Tracking-Wall.md §4b). When the person shares a post from one of
// those two sites into Fernlet and the share itself carried no recipe, Fernlet asks the site for the
// post once, while the person is looking at the review, and reads it in tiers. Each tier runs only
// when the one before it found no recipe:
//
// 1. The caption (one request to the address the person shared). A caption that arrives on one line
//    gets its lines back first (``AIProviders/RecipePostCaption``).
// 2. A link in the caption to the creator's own website, read as any shared page is (owner pick 10).
//    That request goes to the creator's site, not to Instagram or TikTok.
// 3. The post's pictures: an Instagram photo post's or carousel's slides (one more request, for the
//    embed page, then the slides one after another), or a TikTok photo post's. Read for text on the
//    phone by the same reader as shared screenshots. Nothing is written to disk.
// 4. TikTok's spoken-words file for the video (text, never the video). Every row read from it is
//    marked Check.
//
// One tier does not end the reading (owner pick 2026-12-02, "A: read transcript"): a TikTok caption
// that lists the ingredients and gives no steps leaves the method to the video. Then the spoken-words
// file is asked for too (one more request, the same file tier 4 reads) and the method spoken in it
// becomes the recipe's steps, with the review saying where they came from. The ingredients stay the
// caption's. A file that does not arrive, is refused or holds no method leaves the recipe as the
// caption gave it.
//
// There is no comments tier: neither site serves comments to a plain request. A post whose recipe is
// in the comments ends at the review's "paste it or pick a screenshot".
//
// Pacing (``RecipePostTally``): at most 40 posts a day per site, and after a refusal the site is left
// alone for an hour. Nothing is retried and no block is worked round. The requests themselves are
// `RecipePostClient.swift`'s.
//
// Cancelling (2026-12-03): the reading stops when its task is cancelled (the person left the review).
// It looks before each request, between tiers and between pictures, so nothing more is asked of
// either site, and what it returns is to be dropped (``SharedRecipeReader``). A request that ended
// because the reading was cancelled is never the site refusing: no hour of rest starts in a cancelled
// reading (``startRest(for:)``). A post whose page was already asked for stays counted in the day's
// tally, because the request was sent; a reading cancelled before that counts nothing.

import Foundation
import AIProviders
import FernletDomainModel

/// Reads a shared Instagram or TikTok post into the review's reading. See the file header.
///
/// The transport, the tally's store and the clock are injected so tests run without a network.
@MainActor
struct RecipePostReader {
    /// Performs the requests (``EphemeralRecipePostTransport`` in the app).
    var transport: any RecipePostTransporting = EphemeralRecipePostTransport()
    /// Where the sites' daily tallies are kept.
    var defaults: UserDefaults = .standard
    /// The clock the tallies are read against.
    var now: () -> Date = { Date() }

    /// The fewest ingredient lines a caption or a video's spoken words must yield to count as holding
    /// the recipe. One number-led line ("5 ingredient pasta, recipe below") is not a recipe.
    static let minIngredients = 2

    /// Reads the post at `link`. `source` is the share's own (its link is replaced by the post's long
    /// address once a short link has been followed).
    func read(
        _ link: RecipePostLink, source: SharedRecipeSource, with reader: SharedRecipeReader,
        progress: SharedRecipeReader.Progress? = nil
    ) async -> SharedRecipeReading {
        let site = link.site
        // A profile, a sound or any other page that is not a post is never asked for.
        guard link.isPostAddress else { return .gap(.pageUnreadable, source) }
        if Task.isCancelled { return .cancelled(source) }
        switch RecipePostTally.standing(for: site, in: defaults, now: now()) {
        case .resting: return .gap(.postResting(site), source)
        case .spent: return .gap(.postLimit(site), source)
        case .open: break
        }
        RecipePostTally.recordPost(for: site, in: defaults, now: now())
        let name = RecipePostClient.name(for: link)
        let page: RecipePostPageAnswer
        do {
            page = try await RecipePostClient.page(link.url, on: site, as: name, transport: transport)
        } catch {
            return gap(for: error, site: site, source: source)
        }
        if Task.isCancelled { return .cancelled(source) }
        let post = RecipePostLink(page.finalURL) ?? link
        var kept = source
        kept.url = post.url
        // A short link that led somewhere other than a post (an expired one lands on the front page):
        // nothing to read, and not the site refusing.
        guard post.isPostAddress, !post.isShortLink else { return .gap(.pageUnreadable, kept) }
        let html = page.html
        let content = await Task.detached(priority: .userInitiated) { Self.content(inPage: html, site: site) }.value
        // A page without the post's data is a wall by another name.
        guard let content else { return gap(for: .refused, site: site, source: kept) }
        return await readTiers(post: post, content: content, source: kept, reader: reader, progress: progress)
    }

    /// What `site`'s post page holds, or nil when it carries no post data.
    nonisolated static func content(inPage html: String, site: RecipePostSite) -> RecipePostContent? {
        switch site {
        case .instagram: RecipePostPage.instagramCaption(inPostHTML: html).map { RecipePostContent(caption: $0) }
        case .tiktok: RecipePostPage.tiktokPost(inHTML: html)
        }
    }

    /// The tiers after the post's page has been read, in the file header's order.
    private func readTiers(
        post: RecipePostLink, content: RecipePostContent, source: SharedRecipeSource, reader: SharedRecipeReader,
        progress: SharedRecipeReader.Progress?
    ) async -> SharedRecipeReading {
        if let reading = await captionReading(content.caption, source: source, reader: reader) {
            let spoken = await addingSpokenSteps(to: reading, from: content.spokenWordsURL, reader: reader)
            return spoken.reading.namedAsDish(caption: Self.caption(of: reading, or: content.caption), spokenWords: spoken.words)
        }
        if Task.isCancelled { return .cancelled(source) }
        if let reading = await creatorSiteReading(content.caption, source: source, reader: reader) { return reading }
        if Task.isCancelled { return .cancelled(source) }
        if let reading = await picturesReading(post: post, content: content, source: source, reader: reader, progress: progress) {
            return reading
        }
        if Task.isCancelled { return .cancelled(source) }
        if let reading = await spokenWordsReading(content, source: source, reader: reader) { return reading }
        if Task.isCancelled { return .cancelled(source) }
        var kept = source
        // A caption that lists ingredients nothing here could read or translate is asked for translated.
        let listed = ForeignRecipeText.lines(of: content.caption, words: nil).filter(\.isIngredient).count
        if listed >= Self.minIngredients, case .unavailable(let plan, let reason) = await reader.translation.text(content.caption) {
            kept.untranslated = .unavailable(plan, reason)
        }
        return .gap(.postNoRecipe(post.site), kept)
    }

    /// The review's gap for a failed request. A refusal starts the site's hour of rest, unless the
    /// reading was cancelled (``startRest(for:)``): then this is the reading to drop.
    private func gap(for failure: RecipePostFailure, site: RecipePostSite, source: SharedRecipeSource) -> SharedRecipeReading {
        switch failure {
        case .refused:
            guard startRest(for: site) else { return .cancelled(source) }
            return .gap(.postRefused(site), source)
        case .unreachable:
            return .gap(.pageUnreadable, source)
        }
    }

    /// Starts `site`'s hour of rest after a refusal, and says whether it did.
    ///
    /// Never in a cancelled reading: a request that was cut short when the person left the review can
    /// come back as anything (no answer, half a page with no post data in it), and none of that is the
    /// site refusing. The cost: a real refusal that lands in the same instant as Cancel is not
    /// remembered, and the next post asked of the site meets it again.
    @discardableResult
    private func startRest(for site: RecipePostSite) -> Bool {
        guard !Task.isCancelled else { return false }
        RecipePostTally.recordRefusal(for: site, in: defaults, now: now())
        return true
    }

    /// Whether `reading` holds a recipe worth opening: parts, or one recipe with enough ingredient lines.
    static func holdsRecipe(_ reading: SharedRecipeReading) -> Bool {
        switch reading {
        case .recipe(let seed): seed.ingredients.count >= minIngredients
        case .parts, .dishes: true
        case .gap: false
        }
    }

    /// The caption the dish's name is looked for in: in the app's language when it was translated.
    private static func caption(of reading: SharedRecipeReading, or caption: String) -> String {
        if case .translated(let text) = reading.translation { return text.display }
        return caption
    }

    // MARK: - Tier 1: the caption

    private func captionReading(_ caption: String, source: SharedRecipeSource, reader: SharedRecipeReader) async -> SharedRecipeReading? {
        let caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !caption.isEmpty else { return nil }
        // Always: a caption that has its lines keeps them, and one that packs its ingredients into a
        // paragraph is broken at the same marks as a run-on one. A caption in another language is
        // broken at its own marks on the way to being translated.
        let reading = await reader.read(text: caption, source: source, preparing: { RecipePostCaption.lines(fromRunOn: $0) })
        return Self.holdsRecipe(reading) ? reading : nil
    }

    // MARK: - Tier 2: the creator's own website

    /// A caption that only points at the recipe: the linked page is read as a shared page is, under the
    /// shared-page fetch's own guards and its honest client name. The saved recipe keeps that page's
    /// address, because that is where the recipe is.
    private func creatorSiteReading(_ caption: String, source: SharedRecipeSource, reader: SharedRecipeReader) async -> SharedRecipeReading? {
        guard let link = RecipePostCaption.creatorLink(in: caption).map(SharedRecipeSource.cleaned) else { return nil }
        var site = source
        site.url = link
        let reading = await reader.readFetchedPage(link, source: site)
        if case .gap = reading { return nil }
        return reading
    }

    // MARK: - Tier 3: the post's pictures

    /// The post's pictures, fetched one after another and read on the phone. All of them or none: when
    /// one does not arrive, the fetching stops (nothing is retried) and this tier yields nothing, so a
    /// recipe is never opened with a slide silently missing. A refusal on the way (the embed page, or a
    /// picture answered with anything but 200) ends the reading with the refusal's gap.
    private func picturesReading(
        post: RecipePostLink, content: RecipePostContent, source: SharedRecipeSource, reader: SharedRecipeReader,
        progress: SharedRecipeReader.Progress?
    ) async -> SharedRecipeReading? {
        var pictures: [Data] = []
        do {
            var addresses = content.pictureURLs
            if post.isInstagramPicturePost { addresses = try await instagramSlides(of: post) }
            // R2: at most `maxPictures`, in order, never in parallel.
            for address in addresses.prefix(RecipePostPage.maxPictures) {
                if Task.isCancelled { return nil }
                pictures.append(try await RecipePostClient.picture(address, transport: transport))
            }
        } catch {
            return error == .refused ? gap(for: .refused, site: post.site, source: source) : nil
        }
        guard !pictures.isEmpty else { return nil }
        let reading = await reader.read(photos: pictures, source: source, progress: progress)
        if case .gap = reading { return nil }
        return reading
    }

    /// An Instagram photo post's or carousel's slide addresses, from its embed page (one request).
    /// An embed page without the post's data is a refusal, as a post page without it is.
    private func instagramSlides(of post: RecipePostLink) async throws(RecipePostFailure) -> [URL] {
        guard let code = post.instagramCode, let address = RecipePostClient.instagramEmbedAddress(code: code) else { return [] }
        let page = try await RecipePostClient.page(address, on: .instagram, transport: transport)
        let html = page.html
        let embed = await Task.detached(priority: .userInitiated) { RecipePostPage.instagramEmbed(inHTML: html) }.value
        guard let embed else { throw .refused }
        return embed.pictureURLs
    }

    // MARK: - Tier 4: TikTok's spoken words

    /// The video's spoken words as text, read as one recipe with every row marked Check: speech is
    /// transcribed by TikTok and heard amounts are easy to get wrong.
    ///
    /// Its steps are written from the speech as a caption's missing steps are (owner picks
    /// 2026-12-02), and it is named after its dish when the caption's tags or the speech show one.
    private func spokenWordsReading(_ content: RecipePostContent, source: SharedRecipeSource, reader: SharedRecipeReader) async -> SharedRecipeReading? {
        guard let address = content.spokenWordsURL else { return nil }
        let words: String
        do {
            words = try await spokenWords(at: address)
        } catch {
            return error == .refused ? gap(for: .refused, site: .tiktok, source: source) : nil
        }
        guard !words.isEmpty else { return nil }
        if Task.isCancelled { return nil }
        var spoken = source
        spoken.isSpokenWords = true
        let heard = await Self.heard(words, by: reader)
        // Speech in another language with no sentence marks runs together when it is translated: no
        // recipe is made from it (owner pick 5, 2026-12-02).
        if case .translated(let speech) = heard.speech, !speech.hasSentenceMarks { return nil }
        // Speech has no lines of its own: it is broken at the same marks as a run-on caption.
        let text = RecipePostCaption.lines(fromRunOn: heard.words)
        let reading = await reader.readAsIs(text, source: spoken, allowsParts: false, note: heard.unavailable)
        guard Self.holdsRecipe(reading) else { return nil }
        let sentences = RecipePostCaption.spokenSteps(inSpokenWords: heard.words)
        let written = sentences.isEmpty ? SpokenSteps(steps: [], writtenByHelper: 0) : await reader.spokenSteps(from: sentences)
        return await reading.withSpokenSteps(heard.shown(written, by: reader), said: heard.said(sentences))
            .namedAsDish(caption: Self.caption(of: reading, or: content.caption), spokenWords: heard.words)
    }

    /// A video's words as the steps are looked for in them.
    private struct Heard {
        /// English when the speech was translated, as spoken otherwise.
        let words: String
        /// What became of speech in another language.
        let speech: RecipeTranslationOutcome<TranslatedSpeech>

        /// The note for a recipe read whole from speech nothing could translate.
        var unavailable: RecipeTranslationNote? {
            if case .unavailable(let plan, let reason) = speech { return .unavailable(plan, reason) }
            return nil
        }

        /// What was said where `sentences` come from: translated speech as the app's language has it,
        /// with the words as spoken under each.
        func said(_ sentences: [String]) -> [String] {
            guard case .translated(let speech) = speech else { return sentences }
            let wanted = Set(sentences)
            return speech.english.indices.filter { wanted.contains(speech.english[$0]) }
                .map { speech.display[$0] + "\n" + speech.spoken[$0] }
        }

        /// `written` in the app's language when it was written from translated speech.
        @MainActor func shown(_ written: SpokenSteps, by reader: SharedRecipeReader) async -> SpokenSteps {
            guard case .translated = speech else { return written }
            return SpokenSteps(steps: await reader.translation.forReading(written.steps), writtenByHelper: written.writtenByHelper)
        }
    }

    /// `words`, translated when they are in another language.
    private static func heard(_ words: String, by reader: SharedRecipeReader) async -> Heard {
        let speech = await reader.translation.speech(words)
        guard case .translated(let translated) = speech else { return Heard(words: words, speech: speech) }
        return Heard(words: translated.english.joined(separator: "\n"), speech: speech)
    }

    /// The words in the spoken-words file at `address`, one sentence to a line (one request). Empty
    /// when the file is not spoken words.
    private func spokenWords(at address: URL) async throws(RecipePostFailure) -> String {
        let file = try await RecipePostClient.spokenWordsFile(address, transport: transport)
        return RecipePostCaption.spokenWords(fromWebVTT: file)
    }

    // MARK: - A caption with no steps: the method spoken in the video

    /// `reading` (the caption's) with the method spoken in the video as its steps, when the caption
    /// gave none and the post has a spoken-words file. See the file header.
    ///
    /// The method's stretch of the speech (`AIProviders/RecipePostCaption/spokenSteps(inSpokenWords:)`)
    /// is written as steps by `AIProviders/SpokenStepWriter`: the sentences that are steps, with the
    /// talk off their fronts, each written short by the on-device model when the quiet helper can
    /// run and its step passes the check (owner picks 2026-12-02). A refused file starts TikTok's
    /// hour of rest as any refusal does, and the caption's recipe still opens.
    ///
    /// - Returns: The reading, and the spoken words when the file was read (for the dish's name).
    private func addingSpokenSteps(
        to reading: SharedRecipeReading, from address: URL?, reader: SharedRecipeReader
    ) async -> (reading: SharedRecipeReading, words: String) {
        guard let address, reading.leavesStepsToTheVideo else { return (reading, "") }
        if Task.isCancelled { return (reading, "") }
        let words: String
        do {
            words = try await spokenWords(at: address)
        } catch {
            if error == .refused { startRest(for: .tiktok) }
            return (reading, "")
        }
        if Task.isCancelled { return (reading, "") }
        let heard = await Self.heard(words, by: reader)
        switch heard.speech {
        case .unavailable:
            // Nothing here can read it: the rules that find steps know English and the app's language.
            return (reading, "")
        case .translated(let speech) where !speech.hasSentenceMarks:
            return (reading.withSpeechOnly(heard.said(speech.english)), "")
        case .translated, .notNeeded:
            break
        }
        let sentences = RecipePostCaption.spokenSteps(inSpokenWords: heard.words)
        guard !sentences.isEmpty else { return (reading, heard.words) }
        let written = await reader.spokenSteps(from: sentences)
        return (reading.withSpokenSteps(await heard.shown(written, by: reader), said: heard.said(sentences)), heard.words)
    }
}

private extension SharedRecipeReading {
    /// The most lines a caption may leave under its ingredients and still be taken as leaving its
    /// method to the video. A written method is longer than this.
    static let mostLeftoverLines = 2

    /// Whether the caption's recipe leaves its method to the video: it has no step at all, or the
    /// only "steps" read from the caption are one or two leftover lines that are not steps, such as a
    /// line asking to be tagged or followed (found on a real post, 2026-12-02: one such line made the
    /// caption count as having steps, and the spoken words were never read). A line is a step when it
    /// names a cooking action, an amount, a time or a heat (`AIProviders/SpokenStepText/isStep(_:)`).
    ///
    /// Never more than ``mostLeftoverLines`` lines: `isStep` knows English and Spanish cooking words,
    /// so a written method in French, Italian or German with no number in it fails that test line by
    /// line, and a written method is never to be replaced by what is said in the video.
    var leavesStepsToTheVideo: Bool {
        guard case .recipe(let seed) = self else { return lacksSteps }
        return seed.steps.count <= Self.mostLeftoverLines && !seed.steps.contains { SpokenStepText.isStep($0.text) }
    }
}
