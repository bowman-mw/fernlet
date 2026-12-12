// FernletStore+SharedRecipe.swift
// Fernlet
//
// Share a recipe into Fernlet (owner picks 2026-11-30, page 3kerpkvoRf3afc3JduyaU8). The share
// extension leaves one record per share in the App-Group inbox (``AppServices/SharedRecipeInbox``);
// this file turns a record into the recipe editor's pre-filled seed, the same one pasted recipe text
// opens (``PastedRecipeSeed``), so every ingredient is matched to a Fernlet food and nothing is saved
// until the person taps Save.
//
// What is read, in order: the page Safari already loaded (its recipe data, else its text); shared
// text that holds a recipe (a video's caption); a shared photo or screenshot, read on the phone; and
// last a bare link, which Fernlet fetches itself. A link to an Instagram or TikTok post is read in
// tiers by ``RecipePostReader`` (owner picks 2026-11-30: caption, then the creator's own website,
// then the post's pictures, then TikTok's spoken words); any other link is one page fetch. A post
// shared from Safari is read by ``RecipePostReader`` too (owner pick 2026-12-02): the page Safari
// loaded is a post's page, whose text holds the caption on one line among buttons and counts, without
// the post's pictures or spoken words. That text is the fallback.
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 3a): a share's pictures are
// each read into positioned lines (``SharedRecipeTextRecognizer``), cleaned and joined by
// ``AIProviders/PictureRecipeText``, and read together by ``AIProviders/RecipePartsReader``. Two or
// more parts come back as ``SharedRecipeReading/parts(_:)`` for the parts screen; so does text with
// part headings ("For the sauce:", owner pick 7B). `FernletStore+RecipeParts.swift` turns the parts
// into linked recipes.

import Foundation
import AIContext
import AIProviders
import AppServices
import FernletDomainModel
import FernletFoundation
import FoodCatalog
import ImageIO
import Vision

/// Where a shared recipe came from: its page or video link, what that page or caption says its
/// nutrition is, and the page's main picture. Carried by the editor's seed so the saved recipe keeps
/// the link in its notes and, once saved, the picture.
struct SharedRecipeSource: Equatable {
    /// The shared address, without tracking parameters; nil for bare text or a photo.
    var url: URL?
    /// The page's or caption's own nutrition, shown beside Fernlet's totals (owner pick 3).
    var label: SharedPageLabel?
    /// The page's main picture; downloaded only after the person saves the recipe.
    var imageURL: URL?
    /// Whether the recipe was read from the words spoken in a TikTok video (its spoken-words file),
    /// which marks every row Check and has the review say so.
    var isSpokenWords = false
    /// Whether the recipe's steps, and only its steps, were read from the words spoken in a TikTok
    /// video because its caption gave none (owner pick 2026-12-02). The ingredients are the caption's,
    /// so no row is marked for it; the review says where the steps came from.
    var stepsAreSpokenWords = false
    /// Whether the on-device model wrote at least one of the steps read from the spoken words
    /// (owner pick 1B, 2026-12-02); the review's sentence says "wrote" then, and "took" otherwise.
    var stepsWrittenByHelper = false
    /// The method's stretch of the video's speech as it was said, one sentence each, for the review's
    /// "What was said" row (owner pick 2A, 2026-12-02). Shown on the review only: never saved with
    /// the recipe, and gone when the review closes.
    var spokenWords: [String] = []
    /// Whether the video's words are in another language and arrived without sentence marks, so they
    /// are shown translated and no step was made from them (owner pick 5, 2026-12-02).
    var speechMadeNoSteps = false
    /// Why nothing could translate a recipe that then read to no ingredient, so the review still asks for
    /// the translated caption. A reading with ingredients carries its own.
    var untranslated: RecipeTranslationNote?

    /// This source saying that the recipe's steps were written from the words spoken in the video:
    /// what was said, and whether the helper wrote any of them. A recipe read whole from the speech
    /// (``isSpokenWords``) already says so, so only a caption's recipe is marked
    /// ``stepsAreSpokenWords``.
    func noting(_ spoken: SpokenSteps, said: [String]) -> SharedRecipeSource {
        var source = self
        source.stepsAreSpokenWords = !isSpokenWords
        source.stepsWrittenByHelper = spoken.writtenByHelper > 0
        source.spokenWords = said
        return source
    }

    /// The host as a person names it ("seriouseats.com"), or nil.
    var displayHost: String? {
        guard let host = url?.host()?.lowercased(), !host.isEmpty else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// Query parameters that only identify who shared a link, dropped before the link is kept.
    static let trackingParameters: Set<String> = [
        "igsh", "igshid", "_r", "_t", "fbclid", "gclid", "is_from_webapp", "sender_device", "share_id"
    ]

    /// `url` without its share-tracking parameters (`igsh`, `_r`, `_t`, `utm_…`) and without a fragment.
    static func cleaned(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.fragment = nil
        let kept = (parts.queryItems ?? []).filter {
            let name = $0.name.lowercased()
            return !trackingParameters.contains(name) && !name.hasPrefix("utm_")
        }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.url ?? url
    }
}

/// Why a share could not be read into a recipe, which decides what the review says before it offers
/// "paste the text" and "pick a screenshot".
enum SharedRecipeGap: Equatable {
    /// Instagram or TikTok would not serve the post (any answer but the post's page).
    case postRefused(RecipePostSite)
    /// The site refused a request within the last hour, so it is being left alone.
    case postResting(RecipePostSite)
    /// The day's limit of posts read from the site is used up.
    case postLimit(RecipePostSite)
    /// The post was read and neither its caption, its pictures nor its spoken words hold a recipe
    /// (often: the recipe is in the comments, which Fernlet does not read).
    case postNoRecipe(RecipePostSite)
    /// The page could not be fetched (offline, blocked, not a web page).
    case pageUnreadable
    /// The page was read but held no ingredient list.
    case noRecipeOnPage
    /// No text could be read in the photo.
    case noTextInPhoto
    /// Text was read (shared, pasted or from a photo) but held no ingredient line.
    case noIngredients
    /// The share's reading was started twice and never came back (the app crashed, hung or was closed
    /// each time), so it is not read again (`AppServices/SharedRecipeReviewNote/readingGaveOut`).
    case readingStopped
}

/// A recipe read as two or more parts (several pictures, or text with part headings), or as one part
/// that came with a picture to offer as its photo, before anything is saved: what the parts screen
/// opens with and edits.
struct SharedRecipePartsSeed {
    /// The parts, the proposed links between them and the pictures with no recipe text. The parts
    /// screen edits it through its own mutating functions; `AIProviders/RecipePartsReading/plan()`
    /// is always valid.
    var reading: RecipePartsReading
    /// The pictures the parts were read from, in share order: what a part's
    /// `AIProviders/RecipePart/pictureIndexes` and the reading's `textlessPictures` index into, for
    /// thumbnails and for the dish's photo. Empty for text.
    let pictures: [Data]
    /// Where the share came from; nil for text pasted inside the app (Import recipe).
    let source: SharedRecipeSource?
}

/// One dish of a share whose pictures hold several separate recipes (owner picks 2026-12-02).
struct SharedRecipeDish: Identifiable {
    /// The dish's place in the post, counted from 0.
    let id: Int
    /// What the dish's own check opens with: its parts, every shared picture, and the share's source.
    /// The reading's `textlessPictures` are the pictures this dish may keep as its photo, its own
    /// proposal first.
    var parts: SharedRecipePartsSeed
    /// The picture proposed as the dish's photo (an index into the shared pictures): one whose words
    /// repeat the dish's name, else one right beside its slide. Nil when none fits.
    let proposedPhoto: Int?

    /// The dish's name as read; empty when none was found.
    var name: String { parts.reading.dishName ?? "" }
}

/// A share whose pictures were read as two or more separate recipes, before anything is saved: what
/// the list of recipes opens with (`AIProviders/RecipeDishSplitter` decides it).
struct SharedRecipeDishesSeed {
    /// The dishes, in the post's order. Always two or more.
    var dishes: [SharedRecipeDish]
    /// Whether the pictures themselves say the dishes are separate. When false the review asks
    /// "one dish, or separate recipes?" before it shows the list (owner pick 4).
    let isSure: Bool
    /// The pictures, in share order.
    let pictures: [Data]
    /// Each picture's lines, kept so the same pictures can be read again as ONE dish when the person
    /// says that is what they are (``SharedRecipeReader/readAsOneDish(lines:pictures:source:progress:)``).
    let lines: [PictureRecipeLines]
    /// Where the share came from.
    let source: SharedRecipeSource
    /// How many more recipes the pictures hold past the five the list shows
    /// (`AIProviders/RecipeDishSplitter/maxDishes`); 0 for most shares. The list says so.
    var leftOutCount = 0
    /// The text the recipes were read from, when they came from text and not from pictures (a
    /// caption, shared or pasted text, one screenshot's words): kept so it can be read again as ONE
    /// recipe. Nil for pictures, which are read again from ``lines``.
    var text: String?

    /// Whether the recipes are a web page's own data, each with its own link picture and nutrition:
    /// the page says they are separate, so "one dish" is not offered.
    var isFromPage = false

    /// What became of recipes in another language, kept for reading them again as one dish.
    var translation: RecipeTranslationNote?

    /// Whether the recipes were read from text, so the list has no pictures to show or name.
    var isFromText: Bool { text != nil }
}

/// How far a reading of several pictures has got, for "Reading picture 3 of 9".
struct SharedRecipeReadProgress: Equatable {
    /// Which pass over the pictures is running.
    enum Stage: Equatable {
        /// The picture's text is being recognised on the phone.
        case recognizingText
        /// The picture's lines are being read into ingredients and steps (the slower pass with AI on).
        case readingRecipe
    }

    let stage: Stage
    /// The picture being worked on, counted from 1.
    let picture: Int
    /// How many pictures there are.
    let count: Int
}

/// What reading a share came to.
///
/// A reading whose task was cancelled part-way is not a result: it is ``cancelled(_:)`` or whatever
/// the reader had in hand when it stopped. Whoever asked for it checks `Task.isCancelled` when the
/// reading comes back and, when it is set, shows nothing of it (see ``SharedRecipeReader``).
enum SharedRecipeReading {
    /// The editor's seed.
    case recipe(PastedRecipeSeed)
    /// Two or more parts, or one part and a picture to offer as its photo: the parts screen's seed.
    case parts(SharedRecipePartsSeed)
    /// Two or more separate recipes in one share's pictures: the list of recipes' seed.
    case dishes(SharedRecipeDishesSeed)
    /// Nothing to open the editor with; the source is kept so a pasted caption still carries the link.
    case gap(SharedRecipeGap, SharedRecipeSource)

    /// What a reader returns the moment it finds its task cancelled: the cheapest reading there is, a
    /// gap around the source it was given. It says nothing about the share (which may well hold a
    /// recipe) and is never to be shown: the caller drops the reading of a cancelled task.
    static func cancelled(_ source: SharedRecipeSource) -> SharedRecipeReading { .gap(.noIngredients, source) }

    /// Whether this is a recipe (or parts) with ingredients and not one step: a caption that leaves
    /// the method to the video. Never true of a gap.
    var lacksSteps: Bool {
        switch self {
        case .recipe(let seed): seed.steps.isEmpty
        case .parts(let seed): seed.reading.dishSteps.isEmpty && seed.reading.parts.allSatisfy(\.steps.isEmpty)
        case .dishes, .gap: false
        }
    }

    /// This reading with `spoken`, written from the words spoken in the post's video, as its steps,
    /// and its source saying so (``SharedRecipeSource/noting(_:said:)``). Parts get them as the whole
    /// dish's steps, since speech does not say which part a sentence belongs to. Unchanged when
    /// `spoken` holds no step, and for a gap.
    ///
    /// - Parameter said: The sentences the steps were written from, as spoken, for "What was said".
    func withSpokenSteps(_ spoken: SpokenSteps, said: [String]) -> SharedRecipeReading {
        guard !spoken.steps.isEmpty else { return self }
        switch self {
        case .recipe(var seed):
            seed.setSpokenSteps(spoken, said: said)
            return .recipe(seed)
        case .parts(let seed):
            var reading = seed.reading
            reading.dishSteps = Array(spoken.steps.prefix(RecipeWebImporter.maxImportedSteps))
            let source = (seed.source ?? SharedRecipeSource()).noting(spoken, said: said)
            return .parts(SharedRecipePartsSeed(reading: reading, pictures: seed.pictures, source: source))
        case .dishes, .gap:
            return self
        }
    }

    /// What became of a recipe in another language; nil for one read as written.
    var translation: RecipeTranslationNote? {
        switch self {
        case .recipe(let seed): seed.translation
        case .parts(let seed): seed.reading.translation
        case .dishes(let seed): seed.translation
        case .gap(_, let source): source.untranslated
        }
    }

    /// Where what was read came from; an empty source for text pasted in the app.
    var source: SharedRecipeSource {
        switch self {
        case .recipe(let seed): seed.shared ?? SharedRecipeSource()
        case .parts(let seed): seed.source ?? SharedRecipeSource()
        case .dishes(let seed): seed.source
        case .gap(_, let source): source
        }
    }

    /// This reading with the video's words to look at and no step made from them, in place of leftover
    /// lines that are not steps (owner pick 5, 2026-12-02).
    func withSpeechOnly(_ said: [String]) -> SharedRecipeReading {
        switch self {
        case .recipe(var seed):
            seed.setSpeechOnly(said)
            return .recipe(seed)
        case .parts(let seed):
            var source = seed.source ?? SharedRecipeSource()
            source.spokenWords = said
            source.speechMadeNoSteps = true
            return .parts(SharedRecipePartsSeed(reading: seed.reading, pictures: seed.pictures, source: source))
        case .dishes, .gap:
            return self
        }
    }

    /// This reading named after its dish (owner picks 2026-12-02): the name
    /// `AIProviders/SpokenStepText/dishName(caption:spokenWords:helperName:)` finds in the post's
    /// caption and speech, which counts the name the on-device model read as one candidate (after a
    /// title the caption opens with and after the creator's tag). When it finds none, a line-by-line
    /// reading keeps its name only when that is at most six words (a caption's first line is
    /// otherwise a sentence about the dish); any other name is emptied, and the review asks for one.
    /// Parts keep their title unless a name is found, or it is a hook: then the dish is named after its
    /// first part.
    ///
    /// A title the reader took from a line under the caption's first words comes before all of it
    /// (2026-12-03): a post often opens on a hook, with the dish's name on a line of its own below.
    func namedAsDish(caption: String, spokenWords: String) -> SharedRecipeReading {
        /// The reader's own name against what the caption's front gives. The helper's is one of the candidates
        /// when the helper read the caption.
        func settled(_ name: String, isHelper: Bool = false, lines: [String], steps: [String]) -> String? {
            SpokenStepText.postName(
                read: name, isHelper: isHelper, lines: lines, steps: steps, caption: caption, spokenWords: spokenWords)
        }
        switch self {
        case .recipe(var seed):
            let lines = seed.ingredients.map(\.name)
            let named = settled(seed.name, isHelper: !seed.readLineByLine, lines: lines, steps: seed.steps.map(\.text))
            if let named {
                seed.name = named
            } else if !seed.readLineByLine || seed.name.split(whereSeparator: \.isWhitespace).count > Self.mostWordsInAName {
                seed.name = ""
            }
            return .recipe(seed)
        case .parts(let seed):
            var reading = seed.reading
            let lines = reading.parts.flatMap(\.lines).map(\.line.original)
            let steps = reading.dishSteps + reading.parts.flatMap(\.steps)
            if let named = settled(reading.dishTitle ?? "", lines: lines, steps: steps) {
                reading.dishTitle = named
            } else if let kept = reading.dishTitle, !SpokenStepText.isTitleLong(kept) {
                // A question or a sentence about the dish: the dish is named after its first part.
                reading.dishTitle = nil
            }
            return .parts(SharedRecipePartsSeed(reading: reading, pictures: seed.pictures, source: seed.source))
        case .dishes, .gap:
            return self
        }
    }

    /// The most words a line-by-line reading's name may have and still be taken for a dish's name.
    static let mostWordsInAName = 6
}

/// Reads a share into the recipe editor's seed. See the file header for the order.
///
/// A value built per review from the store's catalog, AI setting and gate; the page fetch and the
/// photo reading are injected so tests run without a network or Vision.
///
/// Cancelling (2026-12-03): a reading stops when its task is cancelled. It looks between pictures,
/// between dishes, between a post's tiers and after each wait, so a cancelled reading asks for no
/// further page, reads no further picture, makes no further model call and matches no further food.
/// What it then returns (``SharedRecipeReading/cancelled(_:)``, or a reading with rows missing) is
/// not the share's reading. The caller's part: after every `await` of a reading, check
/// `Task.isCancelled` and drop the reading when it is set; never show its gap or open its recipe.
@MainActor
struct SharedRecipeReader {
    let catalog: FoodCatalog
    let aiEnabled: Bool
    let gate: FernletAIGate
    var promptLanguage: AIPromptLanguage = .english
    /// Fetches a shared link's page (`SharedRecipePageReader/fetchPage(_:)` in the app).
    var fetchPage: (URL) async throws -> String = { try await SharedRecipePageReader.fetchPage($0) }
    /// Reads the lines in a picture, with where each sits (``SharedRecipeTextRecognizer`` in the app).
    var recognizeLines: (Data) async -> [RecognizedTextLine] = { await SharedRecipeTextRecognizer.lines(in: $0) }
    /// Reads a link to an Instagram or TikTok post in tiers; its transport and tally are injected in tests.
    var postReader = RecipePostReader()
    /// Who translates a recipe in another language (Apple's, on the phone), and the app's own languages.
    var translator: any RecipeTranslating = AppleRecipeTranslator()
    var localizations: [String] = Bundle.main.preferredLocalizations

    /// The one place a recipe's text is translated, for every source (owner, 2026-12-02).
    var translation: RecipeTextTranslation {
        RecipeTextTranslation(aiEnabled: aiEnabled, translator: translator, localizations: localizations)
    }

    /// Tells how far a reading of several pictures has got.
    typealias Progress = (SharedRecipeReadProgress) -> Void

    /// Reads one inbox record and every picture it came with (`AppServices/SharedRecipeInbox/photos(for:)`).
    func read(
        _ record: SharedRecipeInboxRecord, photos: [Data], progress: Progress? = nil
    ) async -> SharedRecipeReading {
        let url = record.url.map(SharedRecipeSource.cleaned)
        let source = SharedRecipeSource(
            url: url, label: nil, imageURL: record.pageImageURLString.flatMap { URL(string: $0) })
        let post = url.flatMap(RecipePostLink.init)
        if record.jsonLD != nil || record.pageText != nil {
            guard let post, post.isPostAddress else { return await readSafariPage(record, source: source) }
            return await readSafariPost(record, post: post, source: source, progress: progress)
        }
        var thinText: SharedRecipeReading?
        if let text = record.text {
            let reading = await read(text: text, source: source)
            // Text that is only a comment around a link ("look at this https://…") falls through to the
            // link. So does text sent with a post's link that reads as less than a recipe (one number-led
            // line); it is kept in case the post itself yields nothing.
            let isThin = post != nil && photos.isEmpty && !RecipePostReader.holdsRecipe(reading)
            guard url != nil, Self.isGap(reading) || isThin else { return reading }
            if !Self.isGap(reading) { thinText = reading }
        }
        if Task.isCancelled { return .cancelled(source) }
        if !photos.isEmpty { return await read(photos: photos, source: source, progress: progress) }
        guard let url else { return .gap(.noIngredients, source) }
        guard let post else { return await readFetchedPage(url, source: source) }
        let reading = await postReader.read(post, source: source, with: self, progress: progress)
        if let thinText, Self.isGap(reading) { return thinText }
        return reading
    }

    /// Whether `reading` came to nothing.
    static func isGap(_ reading: SharedRecipeReading) -> Bool {
        if case .gap = reading { return true }
        return false
    }

    /// A bare link Fernlet fetches itself: the page's recipe data, else its text. Also how a link in a
    /// post's caption to the creator's own website is read (``RecipePostReader``).
    func readFetchedPage(_ url: URL, source: SharedRecipeSource) async -> SharedRecipeReading {
        if Task.isCancelled { return .cancelled(source) }
        do {
            let html = try await fetchPage(url)
            if Task.isCancelled { return .cancelled(source) }
            let recipes = await SharedRecipePageReader.structuredRecipes(fetchedHTML: html, sourceURL: url)
            if let dishes = Self.pageDishes(await translated(recipes), source: source) { return .dishes(dishes) }
            if Task.isCancelled { return .cancelled(source) }
            guard let page = await SharedRecipePageReader.read(
                fetchedHTML: html, sourceURL: url, aiEnabled: aiEnabled, gate: gate, promptLanguage: promptLanguage,
                translation: translation)
            else { return .gap(.noRecipeOnPage, source) }
            var kept = source
            kept.label = page.label
            kept.imageURL = page.imageURL ?? source.imageURL
            return .recipe(await seed(page.draft, source: kept))
        } catch {
            return .gap(.pageUnreadable, source)
        }
    }

    /// A page's separate recipes, each translated when it is in another language.
    private func translated(_ recipes: [SharedPageRecipe]) async -> [SharedPageRecipe] {
        guard recipes.count >= 2 else { return recipes }
        var read: [SharedPageRecipe] = []
        // R2: only as many as the list shows.
        for recipe in recipes.prefix(RecipeDishSplitter.maxDishes) {
            if Task.isCancelled { return recipes }
            read.append(await SharedRecipePageReader.translated(recipe, by: translation))
        }
        return read + recipes.dropFirst(RecipeDishSplitter.maxDishes)
    }

    /// The page Safari already loaded: its recipe data, else its text. No request is made.
    private func readSafariPage(_ record: SharedRecipeInboxRecord, source: SharedRecipeSource) async -> SharedRecipeReading {
        let recipes = SharedRecipePageReader.structuredRecipes(fromJSONLD: record.jsonLD ?? [], sourceURL: source.url)
        if let dishes = Self.pageDishes(await translated(recipes), source: source) { return .dishes(dishes) }
        if Task.isCancelled { return .cancelled(source) }
        guard let page = await SharedRecipePageReader.read(
            jsonLD: record.jsonLD ?? [], pageText: record.pageText ?? "", sourceURL: source.url,
            aiEnabled: aiEnabled, gate: gate, promptLanguage: promptLanguage, translation: translation)
        else { return .gap(.noRecipeOnPage, source) }
        var kept = source
        kept.label = page.label
        kept.imageURL = page.imageURL ?? source.imageURL
        return .recipe(await seed(page.draft, source: kept))
    }

    /// An Instagram or TikTok post shared from Safari (owner pick 2026-12-02): read by the post reader,
    /// exactly as a link-only share of the same post is (one request to the site, under its pacing).
    ///
    /// Safari hands over the text of the page it loaded, but a post's page is the site's own buttons
    /// and counts around a caption on one line: without the caption's line breaks, and without the
    /// post's pictures or spoken words.
    /// When the post reader ends in a gap (the site refused or is resting, the day's limit, no recipe
    /// in the post), the page Safari loaded is still read, as it was before, with no request. When
    /// that holds no recipe either, the post reader's gap is the one shown: it says why.
    private func readSafariPost(
        _ record: SharedRecipeInboxRecord, post: RecipePostLink, source: SharedRecipeSource, progress: Progress?
    ) async -> SharedRecipeReading {
        let reading = await postReader.read(post, source: source, with: self, progress: progress)
        guard Self.isGap(reading) else { return reading }
        if Task.isCancelled { return .cancelled(source) }
        let page = await readSafariPage(record, source: source)
        return Self.isGap(page) ? reading : page
    }

    /// The steps written from `sentences`, the method's stretch of the words spoken in a post's video
    /// (owner picks 2026-12-02): the sentences that are steps, with the talk taken off their fronts,
    /// each written short by the on-device model when the quiet helper can run and what it writes
    /// passes the check against its sentence (`AIProviders/SpokenStepWriter`). One charge against the
    /// day's helper budget for the whole reading.
    func spokenSteps(from sentences: [String]) async -> SpokenSteps {
        if Task.isCancelled { return SpokenSteps(steps: [], writtenByHelper: 0) }
        return await SpokenStepWriter.steps(from: sentences, aiEnabled: aiEnabled, gate: gate)
    }

    /// Reads shared or pasted text (a caption): the pasted-recipe reader, plus the text's own stated
    /// calories and protein for the line beside Fernlet's totals. Text with part headings ("For the
    /// sauce:") that reads as two or more parts comes back as ``SharedRecipeReading/parts(_:)``
    /// (owner pick 7B), unless `allowsParts` is false (a video's spoken words are always one recipe).
    ///
    /// Text that holds two or more separate recipes (`AIProviders/RecipeDishSplitter/split(text:languages:)`:
    /// each with its own name, ingredients and method) comes back as ``SharedRecipeReading/dishes(_:)``
    /// (owner, 2026-12-02), unless `allowsDishes` is false: the person has said it is one recipe.
    ///
    /// Text in another language is translated first (``translation``); `preparing` is what is done to
    /// text that is not (a run-on caption's line breaks, whose marks are English and Spanish).
    func read(
        text: String, source: SharedRecipeSource, allowsParts: Bool = true, allowsDishes: Bool = true,
        preparing: (String) -> String = { $0 }
    ) async -> SharedRecipeReading {
        switch await translation.text(text, preparing: preparing) {
        case .notNeeded:
            return await readAsIs(preparing(text), source: source, allowsParts: allowsParts, allowsDishes: allowsDishes)
        case .unavailable(let plan, let reason):
            return await readAsIs(
                preparing(text), source: source, allowsParts: allowsParts, allowsDishes: allowsDishes,
                note: .unavailable(plan, reason))
        case .translated(let translated):
            return await readAsIs(
                translated.english, source: source, allowsParts: allowsParts, allowsDishes: allowsDishes,
                note: .translated(translated))
        }
    }

    /// Reads text that is already in a language the readers know, with what became of its translation.
    func readAsIs(
        _ text: String, source: SharedRecipeSource, allowsParts: Bool = true, allowsDishes: Bool = true,
        note: RecipeTranslationNote? = nil
    ) async -> SharedRecipeReading {
        if Task.isCancelled { return .cancelled(source) }
        var kept = source
        kept.label = SharedRecipePageReader.statedLabel(in: text) ?? source.label
        if allowsParts, allowsDishes, let dishes = await textDishes(in: text, source: source, note: note) {
            return .dishes(dishes)
        }
        if allowsParts, let reading = await partsReading(inText: text, note: note) {
            return .parts(SharedRecipePartsSeed(reading: reading, pictures: [], source: kept))
        }
        if Task.isCancelled { return .cancelled(source) }
        guard let draft = await PastedRecipeReader.read(
            text, aiEnabled: aiEnabled, gate: gate, promptLanguage: language(for: note))
        else {
            var kept = source
            if case .unavailable = note { kept.untranslated = note }
            return .gap(.noIngredients, kept)
        }
        return .recipe(await seed(Self.noting(note, on: draft), source: kept))
    }

    /// The language the on-device model is told to write in: a translated text is English throughout,
    /// and its name and steps are put into the app's language afterwards.
    private func language(for note: RecipeTranslationNote?) -> AIPromptLanguage {
        if case .translated = note { return .english }
        return promptLanguage
    }

    /// `draft` with what became of its translation, and the way back when it was translated.
    static func noting(_ note: RecipeTranslationNote?, on draft: PastedRecipeDraft) -> PastedRecipeDraft {
        if case .translated(let text) = note { return text.applied(to: draft) }
        var noted = draft
        noted.translation = note
        return noted
    }

    /// `reading` with what became of its translation, and the way back when it was translated.
    static func noting(_ note: RecipeTranslationNote?, on reading: RecipePartsReading) -> RecipePartsReading {
        if case .translated(let text) = note { return text.applied(to: reading) }
        var noted = reading
        noted.translation = note
        return noted
    }

    /// `text` read as two or more separate recipes, or nil for any other text. Shared with the in-app
    /// paste path (``FernletStore/pastedRecipeReading(from:allowsDishes:)``).
    func textDishes(
        in text: String, source: SharedRecipeSource, note: RecipeTranslationNote? = nil
    ) async -> SharedRecipeDishesSeed? {
        guard let split = RecipeDishSplitter.split(text: text) else { return nil }
        return await readDishes(split, lines: [], pictures: [], source: source, text: text, note: note, progress: nil)
    }

    /// A web page's separate recipes as the list's seed, each with its own nutrition and picture
    /// address; nil when the page's data holds fewer than two. Nothing is fetched.
    static func pageDishes(_ recipes: [SharedPageRecipe], source: SharedRecipeSource) -> SharedRecipeDishesSeed? {
        guard recipes.count >= 2 else { return nil }
        let listed = recipes.prefix(RecipeDishSplitter.maxDishes)
        let dishes = listed.enumerated().map { index, recipe -> SharedRecipeDish in
            let draft = recipe.draft
            let lines = draft.ingredients.enumerated().map { RecipePartLine(id: $0.offset, line: $0.element) }
            let part = RecipePart(
                id: 0, title: draft.name, lines: lines, steps: draft.steps, notes: draft.notes,
                servings: draft.servings, reader: draft.reader)
            var reading = RecipePartsReading(parts: [part], dishTitle: draft.name, dishServings: draft.servings)
            reading.translation = draft.translation
            var kept = source
            kept.label = recipe.label
            kept.imageURL = recipe.imageURL
            return SharedRecipeDish(
                id: index, parts: SharedRecipePartsSeed(reading: reading, pictures: [], source: kept), proposedPhoto: nil)
        }
        return SharedRecipeDishesSeed(
            dishes: dishes, isSure: true, pictures: [], lines: [], source: source,
            leftOutCount: recipes.count - listed.count, isFromPage: true,
            translation: listed.lazy.compactMap(\.draft.translation).first)
    }

    /// `text` read into parts when it has part headings and reads as two or more parts; nil for any
    /// other text, which is one recipe. Shared with the in-app paste path
    /// (``FernletStore/pastedRecipeReading(from:)``).
    func partsReading(inText text: String, note: RecipeTranslationNote? = nil) async -> RecipePartsReading? {
        if Task.isCancelled { return nil }
        guard let blocks = RecipePartsReader.blocks(fromText: text) else { return nil }
        // A line that names a food of its own is not another part (2026-12-03).
        let reading = await RecipePartsReader.read(
            blocks: blocks, aiEnabled: aiEnabled, gate: gate, promptLanguage: language(for: note)
        ).droppingHelperLinks(onFoodsOf: catalog)
        return reading.parts.count >= 2 ? Self.noting(note, on: reading) : nil
    }

    /// Most pictures read from one share: the share's own limit, and the parts reader's.
    static let maxPictures = min(SharedRecipeInbox.maxPhotos, RecipePartsReader.maxBlocks)

    /// Reads one or more photos or screenshots, each recognised on the phone and cleaned of screen
    /// clutter (`AIProviders/PictureRecipeText`).
    ///
    /// One picture is read as text, as ``read(text:source:allowsParts:)`` reads it. Two or more are read as parts,
    /// one per picture: two or more parts come back as ``SharedRecipeReading/parts(_:)``, and none as
    /// a gap (no text in any picture, or text with no ingredient). Exactly one part is the editor's
    /// seed, unless a picture with no recipe text came with it: then it too comes back as
    /// ``SharedRecipeReading/parts(_:)``, so the parts screen can offer that picture as the recipe's
    /// photo (owner pick 6A).
    ///
    /// Pictures that hold two or more separate recipes (`AIProviders/RecipeDishSplitter`: each with
    /// its own name, ingredients and method, none using another) come back as
    /// ``SharedRecipeReading/dishes(_:)`` (owner picks 2026-12-02).
    func read(photos: [Data], source: SharedRecipeSource, progress: Progress? = nil) async -> SharedRecipeReading {
        let pictures = Array(photos.prefix(Self.maxPictures))
        var lines: [PictureRecipeLines] = []
        for (index, picture) in pictures.enumerated() {
            if Task.isCancelled { return .cancelled(source) }
            progress?(SharedRecipeReadProgress(stage: .recognizingText, picture: index + 1, count: pictures.count))
            lines.append(PictureRecipeText.read(await recognizeLines(picture)))
        }
        if Task.isCancelled { return .cancelled(source) }
        guard lines.contains(where: { !$0.isEmpty }) else { return .gap(.noTextInPhoto, source) }
        if lines.count == 1, let only = lines.first {
            return await read(text: only.text, source: source)
        }
        var note: RecipeTranslationNote?
        switch await translation.pictures(lines) {
        case .notNeeded: break
        case .unavailable(let plan, let reason): note = .unavailable(plan, reason)
        case .translated(let translated):
            note = .translated(translated.text)
            lines = translated.pictures
        }
        if Task.isCancelled { return .cancelled(source) }
        if let split = RecipeDishSplitter.split(lines),
           let dishes = await readDishes(
            split, lines: lines, pictures: pictures, source: source, text: nil, note: note, progress: progress) {
            return .dishes(dishes)
        }
        return await readAsOneDish(lines: lines, pictures: pictures, source: source, note: note, progress: progress)
    }

    /// Reads a split's dishes, each on its own through the parts reader. A dish that reads to no
    /// ingredient is dropped; with fewer than two left this is nil, and the caller reads the pictures
    /// or the text as one dish after all.
    private func readDishes(
        _ split: RecipeDishSplit, lines: [PictureRecipeLines], pictures: [Data], source: SharedRecipeSource,
        text: String?, note: RecipeTranslationNote?, progress: Progress?
    ) async -> SharedRecipeDishesSeed? {
        let proposed = Set(split.dishes.compactMap(\.proposedPhoto))
        let unclaimed = split.photoPictures.filter { !proposed.contains($0) }
        var dishes: [SharedRecipeDish] = []
        // R2: at most `RecipeDishSplitter.maxDishes` dishes.
        for group in split.dishes.prefix(RecipeDishSplitter.maxDishes) {
            if Task.isCancelled { return nil }
            let slide = (group.pictureIndexes.first ?? 0) + 1
            var reading = await RecipePartsReader.read(
                blocks: group.blocks, aiEnabled: aiEnabled, gate: gate, promptLanguage: language(for: note),
                progress: { _, _ in
                    progress?(SharedRecipeReadProgress(stage: .readingRecipe, picture: slide, count: pictures.count))
                }).droppingHelperLinks(onFoodsOf: catalog)
            guard reading.parts.contains(where: { !$0.lines.isEmpty }) else { continue }
            if reading.dishTitle == nil, reading.dishName == nil, !group.title.isEmpty { reading.dishTitle = group.title }
            reading = Self.noting(note, on: reading)
            // The dish's own photo first, then the pictures no dish was given.
            reading.textlessPictures = (group.proposedPhoto.map { [$0] } ?? []) + unclaimed
            dishes.append(SharedRecipeDish(
                id: dishes.count, parts: SharedRecipePartsSeed(reading: reading, pictures: pictures, source: source),
                proposedPhoto: group.proposedPhoto))
        }
        guard dishes.count >= 2 else { return nil }
        return SharedRecipeDishesSeed(
            dishes: dishes, isSure: split.isSure, pictures: pictures, lines: lines, source: source,
            leftOutCount: split.leftOutCount, text: text, translation: note)
    }

    /// Reads a list of recipes' pictures or text again as ONE dish: what "These are parts of one
    /// dish" asks for. Pictures are read one part per picture; text is read as one recipe (or its
    /// parts), never as several recipes again.
    func readAsOneDish(_ seed: SharedRecipeDishesSeed, progress: Progress? = nil) async -> SharedRecipeReading {
        if let text = seed.text {
            return await readAsIs(text, source: seed.source, allowsDishes: false, note: seed.translation)
        }
        return await readAsOneDish(
            lines: seed.lines, pictures: seed.pictures, source: seed.source, note: seed.translation, progress: progress)
    }

    /// Reads several pictures' lines as ONE dish, one part per picture: what a share's pictures are
    /// read as unless they hold separate recipes, and what the list of recipes reads them as again
    /// when the person says they are parts of one dish. See ``read(photos:source:progress:)``.
    func readAsOneDish(
        lines: [PictureRecipeLines], pictures: [Data], source: SharedRecipeSource,
        note: RecipeTranslationNote? = nil, progress: Progress? = nil
    ) async -> SharedRecipeReading {
        if Task.isCancelled { return .cancelled(source) }
        let blocks = lines.enumerated().map { RecipeTextBlock(picture: $0.element, pictureIndex: $0.offset) }
        let reading = Self.noting(note, on: await RecipePartsReader.read(
            blocks: blocks, aiEnabled: aiEnabled, gate: gate, promptLanguage: language(for: note),
            progress: { block, count in
                progress?(SharedRecipeReadProgress(stage: .readingRecipe, picture: block, count: count))
            }).droppingHelperLinks(onFoodsOf: catalog))
        var kept = source
        let allText = lines.map(\.text).joined(separator: "\n")
        kept.label = SharedRecipePageReader.statedLabel(in: allText) ?? source.label
        if reading.parts.count >= 2 {
            return .parts(SharedRecipePartsSeed(reading: reading, pictures: pictures, source: kept))
        }
        // One part: an ordinary recipe. (Nothing is linked, so the plan is the dish alone.)
        guard let dish = reading.plan().dish, !dish.draft.ingredients.isEmpty else {
            return .gap(.noIngredients, source)
        }
        // With a picture that held no recipe text, the parts screen opens on the one part to offer
        // that picture as the recipe's photo.
        guard reading.textlessPictures.isEmpty else {
            return .parts(SharedRecipePartsSeed(reading: reading, pictures: pictures, source: kept))
        }
        return .recipe(await seed(dish.draft, source: kept))
    }

    /// The editor's seed for `draft`, each ingredient line matched to a Fernlet food.
    ///
    /// The matching (one catalog search a line, ``matchedRows(for:catalog:)``) runs off the main
    /// actor, so the review keeps drawing and Cancel keeps answering while a long list is looked up.
    /// A cancelled reading matches nothing: its seed has no rows, and the caller drops it.
    private func seed(_ draft: PastedRecipeDraft, source: SharedRecipeSource) async -> PastedRecipeSeed {
        var rows: [PastedIngredientRow] = []
        if !Task.isCancelled { rows = await Self.matchedRows(for: draft, catalog: catalog) }
        if Task.isCancelled { rows = [] }
        return PastedRecipeSeed(draft: draft, rows: rows, shared: source, checkEveryRow: source.isSpokenWords)
    }

    /// `draft`'s ingredient lines bound to editor rows (`AIProviders/PastedRecipeReader/rows(for:catalog:)`),
    /// off the main actor. ``FoodCatalog`` is made to be searched from any thread: its SQLite sources
    /// keep their own serial queue and its snapshots sit behind one lock, and the food typeahead and
    /// the meal resolver already search it this way. The call stays in the reading's own task, so a
    /// test's language override still applies; a matching already running when the task is cancelled
    /// runs to its end (R2: at most `RecipeWebImporter.maxImportedIngredients` lines) and is dropped.
    @concurrent nonisolated private static func matchedRows(
        for draft: PastedRecipeDraft, catalog: FoodCatalog
    ) async -> [PastedIngredientRow] {
        PastedRecipeReader.rows(for: draft, catalog: catalog)
    }
}

/// Reads the text in a shared photo or screenshot on the phone (Vision), keeping where each line sits.
/// Nothing leaves the device.
enum SharedRecipeTextRecognizer {
    /// The longest side the photo is read at: enough for a phone screenshot's text.
    nonisolated static let maxPixelSize = 2_048
    /// Most text lines kept (R3: a photo can hold any amount of text).
    nonisolated static let maxLines = PictureRecipeText.maxRecognizedLines

    /// The photo's recognised lines, each with its box, in the order Vision found them; empty when the
    /// bytes are not an image or hold no text. `AIProviders/PictureRecipeText` puts them in reading
    /// order. Runs off the main actor.
    nonisolated static func lines(in data: Data) async -> [RecognizedTextLine] {
        await Task.detached(priority: .userInitiated) { recognizeLines(data) }.value
    }

    /// The synchronous half of ``lines(in:)``: a bounded ImageIO decode, then one accurate text request.
    nonisolated static func recognizeLines(_ data: Data) -> [RecognizedTextLine] {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return [] }
        let image = enlarged(decoded)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch {
            return []
        }
        return (request.results ?? []).prefix(maxLines).compactMap { observation in
            observation.topCandidates(1).first.map { line($0.string, visionBox: observation.boundingBox) }
        }
    }

    /// `image` at double size when it arrived smaller than the reading size (its longest side under
    /// ``maxPixelSize``): a post's slide is about 1,200 pixels wide, and a recipe set small on it
    /// reads its fractions wrong at that size ("¼ cup" as "4 cup") and right at double. A picture
    /// already at the reading size (a phone screenshot) is returned as it is.
    nonisolated static func enlarged(_ image: CGImage) -> CGImage {
        guard max(image.width, image.height) < maxPixelSize, image.width > 0, image.height > 0 else { return image }
        let (width, height) = (image.width * 2, image.height * 2)
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage() ?? image
    }

    /// One recognised line from Vision's box. Vision normalizes a box to the picture with its origin
    /// at the BOTTOM-left; `AIProviders/RecognizedTextLine` has its origin at the top-left, so the
    /// line's top edge is one minus the box's upper edge.
    nonisolated static func line(_ text: String, visionBox box: CGRect) -> RecognizedTextLine {
        RecognizedTextLine(
            text: text, minX: Double(box.minX), minY: 1 - Double(box.maxY),
            width: Double(box.width), height: Double(box.height))
    }
}

/// Reduces a screenshot picked inside the review ("Pick screenshots") to the size a reading needs,
/// as the share extension reduces a shared one: ImageIO draws a copy no larger than
/// ``maxPixelSize`` straight from the encoded bytes, upright, and that copy is kept as JPEG. Up to 20
/// originals are never held at full size, and the copy carries pixels only (no location or camera
/// data).
nonisolated enum SharedRecipePickedPicture {
    /// Longest side of the kept copy: what the text recognizer reads at.
    static let maxPixelSize = SharedRecipeTextRecognizer.maxPixelSize
    /// Largest original read at all, in bytes (R3).
    static let maxSourceBytes = 64 * 1024 * 1024
    /// JPEG quality of the kept copy.
    static let quality = 0.8

    /// The reduced JPEG for `data`, or nil when it is not an image or is too large to read safely.
    /// Runs off the main actor.
    static func reduced(_ data: Data) async -> Data? {
        await Task.detached(priority: .userInitiated) { jpeg(from: data) }.value
    }

    /// The synchronous half of ``reduced(_:)``.
    static func jpeg(from data: Data) -> Data? {
        guard !data.isEmpty, data.count <= maxSourceBytes else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output as CFMutableData, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

extension FernletStore {
    /// The inbox the share extension leaves shares in, beside the import queue's file.
    var sharedRecipeInbox: SharedRecipeInbox { sharedRecipeImportQueue.sharedInbox }

    /// The reader for one share review, on this store's catalog, AI setting and gate.
    func sharedRecipeReader() -> SharedRecipeReader {
        SharedRecipeReader(
            catalog: foodCatalog, aiEnabled: settings.aiStatus != .off, gate: aiGate,
            promptLanguage: AIPromptLanguage.forApp())
    }

    /// Translates a recipe in another language into the app's, on the phone (owner, 2026-12-02), when
    /// Fernlet's AI is not off.
    var recipeTranslation: RecipeTextTranslation { sharedRecipeReader().translation }

    /// After a shared recipe is saved: downloads its page's main picture as the recipe's photo.
    ///
    /// A user-present fetch of a host the person chose by sharing its page (Docs/No-Tracking-Wall.md
    /// §4b), under the web importer's image guards. Never replaces a photo the person already picked,
    /// and a recipe deleted while the download ran gets none. A failed download leaves no photo.
    func keepSharedRecipePicture(from url: URL?, for recipeID: UUID) async {
        guard let url, recipePhotoData(for: recipeID) == nil else { return }
        guard let downloaded = try? await RecipeWebImporter.downloadImage(from: url) else { return }
        guard recipes.contains(where: { $0.id == recipeID }), recipePhotoData(for: recipeID) == nil else { return }
        if !keepFetchedRecipePhoto(data: downloaded, for: recipeID) {
            FernletAuditLog.log("recipe.sharedReview.pictureNotSaved", context: ["host": url.host() ?? "unknown"])
        }
    }
}
