import Foundation
import AIContext
import FoodCatalog
import FernletDomainModel
import WebScrapingKit

#if canImport(FoundationModels)
import FoundationModels
#endif

/// The structured result of a recipe web import: name, ingredient lines, per-serving macros, and
/// optional ordered cooking steps, tied to the page they came from.
///
/// Produced by ``RecipeWebImporter`` from either JSON-LD structured data (macros from the site's
/// own nutrition label when present, else USDA estimation against the local catalog) or the
/// on-device model fallback (always USDA-estimated, `servings == 1`). The `AppServices` module
/// bridges it into a `RecipeDefinition` via `RecipeDefinition(importedRecipe:)` — the wall-legal
/// downward edge that carries imports into the diary. Explicitly `nonisolated`: a plain value type
/// in a MainActor-default module.
public nonisolated struct ImportedRecipe: Equatable {
    /// The page the recipe was imported from, retained for attribution.
    public var sourceURL: URL
    /// The recipe title as the source gave it.
    public var name: String
    /// Raw ingredient lines exactly as the source listed them (unparsed display strings).
    public var ingredients: [String]
    /// A short 1–2 sentence cooking-method blurb (site instructions condensed, or model-written).
    public var summary: String
    /// The serving count the macros are divided by; 1 when the source gave none.
    public var servings: Int
    /// Per-serving grams of protein.
    public var protein: Int
    /// Per-serving grams of carbohydrate.
    public var carbs: Int
    /// Per-serving grams of fat.
    public var fat: Int
    /// Per-serving grams of alcohol the ingredient lines carry (a braise's wine, a sauce's brandy),
    /// counted from the catalog drinks the lines bind (`Macros.alcohol`); 0 for a recipe made with
    /// none. It rides into the recipe's `RecipeWebImport.macros` so the calories count it, and is
    /// never shown as a number of its own. A drink the page's steps cook counts only the share of its
    /// alcohol those steps leave (`CookedAlcohol`, owner 2026-11-30, replacing the same morning's
    /// "count the whole bottle"). When the page states its own nutrition, the lines' alcohol
    /// is added under the page's calories as a ceiling
    /// (`RecipeWebImporter.alcoholWithinStatedCalories(estimate:statedCalories:protein:carbs:fat:)`).
    public var alcohol: Int
    /// Per-serving micronutrient detail from the site's own nutrition label; empty when macros were
    /// estimated from ingredients.
    public var micronutrients: Micronutrients
    /// Ordered cooking steps parsed from JSON-LD `recipeInstructions` (F5). `nil` when the source had no
    /// structured instructions. `summary` stays the short blurb; steps are a separate, ordered list.
    public var steps: [RecipeStep]?
    /// The page's main food-picture URL (JSON-LD `image` first, `og:image`/`twitter:image` meta
    /// fallback — see ``RecipeWebImporter/extractedImageURL(from:sourceURL:)``), or `nil` when the
    /// page offered none. Only the URL is extracted here; the bytes are downloaded separately by
    /// user-present paths (owner decision 2026-08-09) via
    /// ``RecipeWebImporter/downloadImage(from:userAgent:maxBytes:)`` — never during the
    /// share-extension background drain.
    public var imageURL: URL?
    /// How many ingredient lines the USDA estimate LEFT OUT (ingredient-search round, F11): a line
    /// with an amount that matched no catalog row, or bound one its amount does not convert on. 0
    /// when the site's own nutrition label supplied the macros, or when every amount counted. The
    /// recipe keeps it (`RecipeWebImport.uncountedIngredientLines`) so a partial estimate is never
    /// shown as a whole one.
    public var uncountedIngredientCount: Int
    /// How many counted ingredient lines the USDA estimate weighed by a curated USDA typical size
    /// because the matched row's own data could not ("3 cloves garlic" on a row with no clove; F4b fix
    /// round 1). 0 for a label-sourced import. The recipe keeps it
    /// (`RecipeWebImport.estimatedIngredientLines`) so an estimate leaning on typical sizes says so.
    public var estimatedIngredientCount: Int

    public init(
        sourceURL: URL,
        name: String,
        ingredients: [String],
        summary: String,
        servings: Int,
        protein: Int,
        carbs: Int,
        fat: Int,
        alcohol: Int = 0,
        micronutrients: Micronutrients = Micronutrients(),
        steps: [RecipeStep]? = nil,
        imageURL: URL? = nil,
        uncountedIngredientCount: Int = 0,
        estimatedIngredientCount: Int = 0
    ) {
        self.sourceURL = sourceURL
        self.name = name
        self.ingredients = ingredients
        self.summary = summary
        self.servings = servings
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.alcohol = max(alcohol, 0)
        self.micronutrients = micronutrients
        self.steps = steps
        self.imageURL = imageURL
        self.uncountedIngredientCount = max(uncountedIngredientCount, 0)
        self.estimatedIngredientCount = max(estimatedIngredientCount, 0)
    }
}

/// The USDA fallback's per-serving estimate for a page's ingredient lines, with how many lines it
/// left out (ingredient-search round, F11). Produced by ``RecipeWebImporter``'s ingredient
/// estimation; a value type in a MainActor-default module, hence `nonisolated`.
nonisolated struct IngredientMacroEstimate: Equatable {
    /// Per-serving grams of protein.
    let protein: Int
    /// Per-serving grams of carbohydrate.
    let carbs: Int
    /// Per-serving grams of fat.
    let fat: Int
    /// Per-serving grams of alcohol from the lines that bound a catalog drink (`Macros.alcohol`); 0
    /// when none did. Summed and divided exactly as the three grams are.
    var alcohol: Int = 0
    /// Lines with an amount that contributed nothing: the line could not be read past its amount (a
    /// unit word the reader cannot use, no food name), no catalog row matched its name, or its amount
    /// does not convert on the row it bound.
    let uncountedLines: Int
    /// Counted lines weighed by a curated USDA typical size (`TypicalPortionTable`) because the bound
    /// row's own data could not weigh them — "3 cloves garlic" on a row with no clove (F4b fix round 1,
    /// finding s2-L-F4b-DT-3), so the recipe can say its estimate leans on typical sizes.
    var estimatedLines: Int = 0
}

/// One ingredient line as the web importer's USDA fallback reads it (ingredient-search round, F11):
/// the leading amount, the unit token it binds, the cleaned food name, and how the unit was read —
/// which decides the units the estimator may try on the bound row.
nonisolated struct ParsedIngredientLine: Equatable {
    /// How a line's unit was read.
    enum UnitReading: Equatable {
        /// A `RecipeUnit` spelling ("cups", "g", "tbsp", "each"): only that unit is tried.
        case stated
        /// A count or size word ("3 cloves garlic", "1 medium onion", "2 large eggs"): "each" is tried
        /// and nothing else, so it counts only on a row that has a count portion or whose ingredient
        /// has a USDA typical count (F4b, counted as an estimate) — never as a 100 g serving, and never
        /// voiding the page when it does not.
        case countWord
        /// No unit ("1 lemon", "2 eggs"): "each" first, where the row has a count portion (a lemon is
        /// its 58 g fruit, not a 100 g serving); otherwise one serving, but only where that serving
        /// is one item (``servingIsAnItem(_:)``) — never USDA's 100 g reference amount (fix round 1,
        /// u3-L-U3-4: "1 bay leaf" counted 100 g of the spice, 404 kcal, and "6 strawberries" 600 g).
        case bareCount
        /// A bottle ("1 bottle red wine", "2 bottles of beer"): weighed only by the bottle the bound
        /// row itself states (`FoodPortionReader.bottleGrams(in:)`), and left out on a row that
        /// states none. No `RecipeUnit` is tried: a bottle is not one.
        case bottle
        /// A measure by eye ("2 pinches of salt"; owner, 2026-12-02): the review estimates it and shows
        /// the estimate (``PastedRecipeReader/byEyeRow(_:count:match:unbound:)``); the web estimate
        /// counts that same amount as an estimate (owner, 2026-12-03).
        case byEye(SubjectiveMeasure)
        /// Things counted by what they come in or are cut as ("1 head garlic", "2 stalks celery", "3
        /// sprigs thyme", "1 can coconut milk"; 2026-12-02): weighed by the portion of that name the
        /// bound row states, else by an agreed typical weight, else left for the person to weigh.
        case countNoun(RecipeCountNoun)
    }

    /// The leading amount.
    let quantity: Double
    /// The `RecipeUnit` token the unit binds: its own for a stated unit, "each" for a count word,
    /// "serving" for a bare count. A bottle's is ``RecipeWebImporter/bottleUnit``, which is no
    /// `RecipeUnit`.
    let unit: String
    /// The cleaned food name the catalog is searched for.
    let name: String
    /// How ``unit`` was read.
    let unitReading: UnitReading
    /// A second amount the line states for the same food ("1 cup (125 g) flour", "200g/7oz chicken"),
    /// tried when the first cannot be weighed; nil when it states one only.
    var alternate: RecipeLineMeasure?
    /// What the line says of the food's state, taken off its name ("cooked rice", "flour, sifted").
    var states: Set<RecipeFoodState> = []

    /// The unit tokens tried on `row`, the row the line bound, in order; the first that converts
    /// counts the line, and none converting leaves it out.
    func candidateUnits(on row: FoodItem) -> [String] {
        switch unitReading {
        case .stated: [unit]
        case .countWord: [RecipeUnit.each.rawValue]
        case .bareCount: Self.servingIsAnItem(row)
            ? [RecipeUnit.each.rawValue, RecipeUnit.serving.rawValue] : [RecipeUnit.each.rawValue]
        case .bottle, .byEye, .countNoun: []
        }
    }

    /// Whether `row`'s own serving is ONE ITEM, so a bare count with no count portion to read ("3
    /// bagels") may count servings of it: a serving someone declared — a branded or restaurant label,
    /// the person's own food, an Open Food Facts or AI row — or a USDA serving stated in a unit that is
    /// neither a mass nor a volume (FNDDS "1 sandwich", "1 piece"). Not an SR Legacy or Foundation row's
    /// 100 g reference amount, which is a basis for the numbers and not a portion anyone eats as
    /// "one", and not a survey dish's "1 cup".
    static func servingIsAnItem(_ row: FoodItem) -> Bool {
        guard row.source.isBundledReference, row.dataType != .branded, row.dataType != .restaurant else { return true }
        guard let unit = RecipeUnit.normalized(row.servingUnit) else { return true }
        return unit.dimension != .mass && unit.dimension != .volume
    }
}

/// Failure modes of the recipe web-import pipeline, each carrying user-facing copy.
///
/// The one distinction callers branch on is transient vs. persistent: ``aiBudgetExhausted`` clears
/// at midnight (retry tomorrow, without consuming a bounded retry attempt), while every other case
/// is terminal for this attempt. The deferred-link queue drain relies on that split, and since
/// 2026-12-01 (`shared-recipe-queue#0`) it also waits, without spending an attempt, on
/// ``modelNotReady`` and ``appleIntelligenceOff``, which the person or iOS can clear.
public enum RecipeWebImportError: LocalizedError {
    /// The URL failed the SSRF guard: not HTTPS, no host, or a loopback / private / link-local
    /// address literal.
    case invalidURL
    /// The network fetch failed, returned a non-2xx status (including a refused redirect), or was
    /// not HTML.
    case fetchFailed
    /// The response body decoded to empty or whitespace-only text.
    case emptyHTML
    /// The page had no JSON-LD recipe and AI extraction was disabled, or the cleaned body text was
    /// empty.
    case noRecipeFound
    /// The device cannot run on-device extraction — a PERSISTENT incapability, unlike
    /// ``aiBudgetExhausted``: this iPhone cannot run Apple Intelligence, or the reason is one this
    /// build does not name. The three cases below are the incapabilities the person can do something
    /// about, each with its own sentence (state-machine map 2026-11-30, `ai-route-decision#0`: every
    /// one of them used to say the DEVICE could not do it).
    case modelUnavailable
    /// The iPhone can run Apple Intelligence, but it is turned off in iOS Settings.
    case appleIntelligenceOff
    /// Apple Intelligence is on, but its model is still downloading or otherwise getting ready.
    case modelNotReady
    /// The model is ready, but it does not support the language Fernlet is running in.
    case languageNotSupported
    /// The model's extraction lacked a name or any ingredients.
    case incompleteRecipe
    /// The device is capable of on-device extraction, but today's AI budget is spent
    /// (`.resting` / `.sleepy` ambient) — a TRANSIENT state that clears at midnight. Distinct from
    /// `.modelUnavailable` (a persistent device incapability) so a deferred queue can retry tomorrow
    /// instead of burning a finite retry attempt on a state that isn't the page's fault.
    case aiBudgetExhausted
    /// The page's text did not fit the on-device model, even cut to the part around its ingredients
    /// (state-machine map 2026-12-01, `ai-provider-call#1`; owner's pick): the person is told to paste
    /// the recipe's text instead. Persistent for this page.
    case pageTooLong
    /// The model did not answer within ``AIModelDeadline/pageReading`` (`ai-provider-call#2`).
    case timedOut

    /// The import error a model call's thrown `error` stands for: a timeout and a context-window
    /// overflow get their own sentences (the system's own text for the overflow is technical and
    /// often English); every other error passes through unchanged. Pure, so the mapping is pinned
    /// without a model.
    public nonisolated static func forModelError(_ error: Error) -> Error {
        if error is AIModelTimedOut { return RecipeWebImportError.timedOut }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *),
           let generation = error as? LanguageModelSession.GenerationError,
           case .exceededContextWindowSize = generation {
            return RecipeWebImportError.pageTooLong
        }
        #endif
        return error
    }

    /// The error for a gate fallback. A transient daily-budget fallback (clears at midnight) stays
    /// distinct from every persistent one: the caller (share-extension queue) uses that split to
    /// decide whether to retry tomorrow or spend an attempt. A device-incapable fallback names the
    /// reason the person can act on (Apple Intelligence off, still getting ready, the app's language)
    /// and blames the device only when it really cannot run the model. The person's own AI switch
    /// being off reads like the `aiEnabled: false` path: no recipe could be read from the page.
    /// Pure, so the mapping is pinned without a model or a fetch.
    public nonisolated static func forFallback(
        _ reason: AIDeterministicReason, availability: OnDeviceModelAvailability
    ) -> RecipeWebImportError {
        switch reason {
        case .resting, .sleepy: .aiBudgetExhausted
        case .aiOff: .noRecipeFound
        case .allRungsExhausted, .contentRefusal: .modelUnavailable
        case .deviceIncapable:
            switch availability {
            case .appleIntelligenceNotEnabled: .appleIntelligenceOff
            case .modelNotReady: .modelNotReady
            case .languageNotSupported: .languageNotSupported
            case .available, .deviceNotEligible, .unavailable: .modelUnavailable
            }
        }
    }

    /// Package source, so every lookup passes `bundle: .module`: without it the resolution goes to
    /// `Bundle.main`, finds nothing, and silently renders the English `defaultValue` forever.
    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            String(localized: "recipeImport.error.invalidURL",
                   defaultValue: "Pasteboard does not contain a valid URL.",
                   bundle: .module,
                   comment: "Shown when a pasted recipe link is not https, has no host, or resolves to a private address.")
        case .fetchFailed:
            String(localized: "recipeImport.error.fetchFailed",
                   defaultValue: "Could not fetch that recipe page.",
                   bundle: .module,
                   comment: "Shown when the network fetch of a recipe page failed, returned a non-2xx status, or was not HTML.")
        case .emptyHTML:
            String(localized: "recipeImport.error.emptyHTML",
                   defaultValue: "The page did not return readable HTML.",
                   bundle: .module,
                   comment: "Shown when a recipe page loaded but its body decoded to empty or whitespace-only text.")
        case .noRecipeFound:
            String(localized: "recipeImport.error.noRecipeFound",
                   defaultValue: "No recipe could be extracted from that page.",
                   bundle: .module,
                   comment: "Shown when a page carried no structured recipe and on-device extraction was disabled or found nothing.")
        case .modelUnavailable:
            String(localized: "recipeImport.error.modelUnavailable",
                   defaultValue: "On-device recipe extraction is not available on this device.",
                   bundle: .module,
                   comment: "Shown when this iPhone cannot run Apple Intelligence at all (or for a reason the app cannot name) — a permanent limit, not today's budget. Apple Intelligence turned off, still downloading, or not in this language each have their own message.")
        case .appleIntelligenceOff:
            String(localized: "recipeImport.error.appleIntelligenceOff",
                   defaultValue: "Turn on Apple Intelligence in Settings, then try this link again.",
                   bundle: .module,
                   comment: "Shown when a recipe page needs on-device AI to read and the iPhone can run Apple Intelligence, but it is turned off in iOS Settings. Settings is the iOS Settings app.")
        case .modelNotReady:
            String(localized: "recipeImport.error.modelNotReady",
                   defaultValue: "Apple Intelligence is still getting ready on this iPhone. Try this link again in a little while.",
                   bundle: .module,
                   comment: "Shown when a recipe page needs on-device AI to read and Apple Intelligence is on but its model is still downloading.")
        case .languageNotSupported:
            String(localized: "recipeImport.error.languageNotSupported",
                   defaultValue: "Apple Intelligence can't read recipes in this language yet.",
                   bundle: .module,
                   comment: "Shown when a recipe page needs on-device AI to read and Apple Intelligence does not support the language Fernlet is running in.")
        case .incompleteRecipe:
            String(localized: "recipeImport.error.incompleteRecipe",
                   defaultValue: "The extracted recipe was missing a name or ingredients.",
                   bundle: .module,
                   comment: "Shown when on-device extraction returned something, but without a name or any ingredients.")
        case .aiBudgetExhausted:
            String(localized: "recipeImport.error.aiBudgetExhausted",
                   defaultValue: "The quiet helper is resting for today. I'll try this recipe again tomorrow.",
                   bundle: .module,
                   comment: "Shown when today's on-device AI budget is spent. Deliberately gentle and first-person: this clears at midnight and the import retries itself, so it is a reassurance rather than a failure.")
        case .pageTooLong, .timedOut:
            modelCallDescription
        }
    }

    /// The sentences for a model call that could not finish: the page did not fit, or it ran past its
    /// time limit (state-machine map 2026-12-01). Split from ``errorDescription`` to keep each switch
    /// short (Power of 10, R4).
    private var modelCallDescription: String? {
        switch self {
        case .pageTooLong:
            String(localized: "recipeImport.error.pageTooLong",
                   defaultValue: "This page is too long to read on this iPhone. Paste the recipe's text instead.",
                   bundle: .module,
                   comment: "Shown when a recipe page's text does not fit the on-device model even after it was cut to the part around its ingredients. 'Paste the recipe's text' means copying the recipe from the page and pasting it into Fernlet's recipe text field.")
        case .timedOut:
            String(localized: "recipeImport.error.timedOut",
                   defaultValue: "That took too long. Try again.",
                   bundle: .module,
                   comment: "Shown when on-device AI took too long to read a recipe page and Fernlet stopped waiting for it.")
        default:
            nil
        }
    }
}

/// Fetches a public recipe page and turns it into an ``ImportedRecipe`` — structured JSON-LD first,
/// on-device AI extraction as the fallback.
///
/// The pipeline (``importRecipe(from:catalog:aiEnabled:userInvoked:gate:)``):
/// 1. SSRF guard — ``isSafePublicHTTPSURL(_:)`` rejects non-HTTPS URLs and loopback / private /
///    link-local address literals, and the `RedirectValidator` delegate re-applies the same check
///    on every redirect hop.
/// 2. Bounded fetch — HTML content types only, capped at 3 MB, over `WebScrapingKit`'s
///    `EphemeralWebSession`: no cookie jar, no URL cache, no credential store, so nothing a page sets
///    during one import survives to be read back during another (Docs/No-Tracking-Wall.md §2a).
/// 3. JSON-LD path — a schema.org `Recipe` object yields name, ingredients, servings, ordered steps
///    (``orderedSteps(from:)``), and macros from the site's own nutrition label, else USDA
///    estimation against the local `FoodCatalog`. No model call, no gate charge.
/// 4. AI fallback — only when no JSON-LD recipe was found AND `aiEnabled` is true: body text is
///    cleaned and cut to the 4,000 characters around its ingredients heading
///    (``SharedRecipePageReader/recipeWindow(of:limit:heading:)``, `ai-provider-call#1`), the one
///    model call is bounded by ``AIModelDeadline/pageReading``, dispatch routes through `FernletAIGate` (via
///    `resolveRoute`, so a transient budget fallback surfaces as
///    ``RecipeWebImportError/aiBudgetExhausted`` while persistent incapability surfaces as the
///    reason the person can act on, through ``RecipeWebImportError/forFallback(_:availability:)``),
///    and every model call is recorded in `AIAuditLog`.
///
/// Only the page host and the cleaned-text character count reach the audit payload
/// (`RecipeExtractionPayload`) — never page content. Callers: the paste-a-URL import flow
/// (user-invoked) and the share-extension queue drain (`userInvoked: false`, which defers on budget
/// exhaustion rather than burning a retry attempt). MainActor by the module's default isolation;
/// the parsing and SSRF helpers are `nonisolated` pure functions, and the module persists nothing.
///
/// The importer also owns the app's only recipe-image HTTP path (owner decision 2026-08-09):
/// ``extractedImageURL(from:sourceURL:)`` pulls the page's main food-picture URL out of the already
/// fetched HTML (no extra request), and ``downloadImage(from:userAgent:maxBytes:)`` downloads image
/// bytes under the same SSRF/redirect/MIME/size guard rigor as the page fetch. Import never
/// downloads the image itself — user-present callers do, so the background drain stays image-free.
public enum RecipeWebImporter {
    /// Fetch cap: HTML accumulation stops at 3 MB so a hostile or bloated page cannot exhaust memory.
    private static let maxFetchBytes = 3 * 1024 * 1024  // 3 MB

    /// Imports one recipe page end to end: SSRF-guarded fetch, JSON-LD extraction, then the gated
    /// on-device model fallback.
    ///
    /// - Parameter url: Public HTTPS page to fetch and inspect for recipe content.
    /// - Parameter catalog: Food catalog used to resolve imported ingredients against Fernlet foods.
    /// - Parameter aiEnabled: When false, the FoundationModels fallback is skipped so that
    ///   users who have disabled AI are not silently opted in via recipe import.
    /// - Parameter gate: routes the on-device model dispatch (`standard` tier). The gate caps by device
    ///   capability, applies the sleepy/resting budget, and charges one call; a transient budget
    ///   fallback surfaces as `.aiBudgetExhausted`, a persistent one as its reason
    ///   (``RecipeWebImportError/forFallback(_:availability:)``).
    /// - Parameter userInvoked: `true` for a foreground tap (the user pasted a recipe URL and is
    ///   waiting); `false` for the ambient share-extension queue drain. Ambient work falls back in the
    ///   `.sleepy` band (a user tap still runs), so the drain leaves the record queued for tomorrow
    ///   rather than consuming a retry attempt on a state that clears at midnight.
    /// - Parameter translation: Translates a page in another language (owner, 2026-12-02); nil reads it as
    ///   written. There is no review here, so a line that fails a check keeps its own words.
    public static func importRecipe(
        from url: URL, catalog: FoodCatalog, aiEnabled: Bool, userInvoked: Bool, gate: FernletAIGate,
        translation: RecipeTextTranslation? = nil
    ) async throws -> ImportedRecipe {
        guard isSafePublicHTTPSURL(url) else {
            throw RecipeWebImportError.invalidURL
        }

        let html = try await fetchHTML(from: url)
        // M10: the JSON-LD scan is linear now, but it still walks up to 3 MB of page-controlled
        // markup, and this module is MainActor-by-default. Run the scan OFF the main actor and bring
        // back only the `[String]` blocks (Sendable) — the JSON parse, the bounded object walk and
        // the catalog conversion stay on-actor. A pathological page then degrades this import
        // instead of freezing the UI that is awaiting it.
        let scripts = await Task.detached(priority: .userInitiated) {
            JSONLDScraper.scriptContents(from: html)
        }.value
        // The page's main food picture, as a URL only — no second fetch happens here, so the
        // background queue drain stays image-free; user-present callers download it later.
        let imageURL = extractedImageURL(from: html, sourceURL: url)
        if var recipe = try await jsonLDRecipe(from: scripts, sourceURL: url, catalog: catalog, translation: translation) {
            recipe.imageURL = imageURL
            return recipe
        }

        guard aiEnabled else {
            throw RecipeWebImportError.noRecipeFound
        }

        // ai-provider-call#1 (owner's pick 2026-12-01): only the part around the ingredients goes to
        // the model, as a shared page's does; 12,000 characters overflowed its context window.
        let cleanedText = SharedRecipePageReader.recipeWindow(of: try await cleanedBodyText(from: html))
        var read = cleanedText
        var translated: TranslatedRecipeText?
        if case .translated(let text) = await translation?.text(cleanedText) ?? .notNeeded { (read, translated) = (text.english, text) }
        var recipe = try await extractWithFoundationModel(from: read, sourceURL: url, catalog: catalog, userInvoked: userInvoked, gate: gate)
        if let translated {
            recipe.name = translated.line(forEnglish: recipe.name)?.display ?? recipe.name
            recipe.ingredients = recipe.ingredients.map { line in
                guard let found = translated.line(forEnglish: line) else { return line }
                return found.isToCheck ? found.original : found.display
            }
        }
        recipe.imageURL = imageURL
        return recipe
    }

    /// Streams the page with a 15 s idle timeout (plus the session's 120 s whole-transfer ceiling,
    /// `EphemeralWebSession.maxResourceSeconds`), redirect re-validation, an HTML-only MIME check, and the
    /// 3 MB cap; UTF-8 with an ISO-Latin-1 fallback.
    ///
    /// Transport is `WebScrapingKit`'s `EphemeralWebSession` — no cookie jar, no cache, no credential
    /// store — so a page imported today cannot set state that a later, unrelated import hands back.
    /// Everything *else* here is this importer's own policy and deliberately differs from the product
    /// importer's: an honest `Fernlet/1.0` User-Agent (not a Safari spoof), a `mimeType`-prefix content
    /// check (not a header-substring one), and truncation rather than failure at the size cap.
    static func fetchHTML(from url: URL) async throws -> String {
        // Instagram and TikTok are asked only by the post client, under its pacing, link cleaning and
        // client name (Docs/No-Tracking-Wall.md §4b, 2026-11-30). A link to either that reaches this
        // fetch (pasted into Import recipe) is not asked for.
        guard RecipePostSite.site(forHost: url.host()) == nil else { throw RecipeWebImportError.fetchFailed }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("Fernlet/1.0", forHTTPHeaderField: "User-Agent")

        let (asyncBytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            // Validate every redirect hop, not just the initial URL: a public https page can 30x
            // to an internal/link-local address. A rejected redirect surfaces the 3xx response,
            // which the status-code guard below treats as a failed fetch.
            //
            // RedirectValidator is a per-TASK delegate, so it keeps working unchanged on a custom
            // session — the SSRF guard is untouched by the move off URLSession.shared.
            (asyncBytes, response) = try await EphemeralWebSession.shared.bytes(for: request, delegate: RedirectValidator())
        } catch {
            throw RecipeWebImportError.fetchFailed
        }

        guard let httpResponse = response as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
            throw RecipeWebImportError.fetchFailed
        }

        let mimeType = httpResponse.mimeType ?? ""
        guard mimeType.hasPrefix("text/html") || mimeType.hasPrefix("application/xhtml+xml") else {
            throw RecipeWebImportError.fetchFailed
        }

        var accumulated = Data()
        do {
            for try await byte in asyncBytes {
                accumulated.append(byte)
                if accumulated.count >= maxFetchBytes { break }
            }
        } catch {
            throw RecipeWebImportError.fetchFailed
        }

        let html = String(data: accumulated, encoding: .utf8) ?? String(data: accumulated, encoding: .isoLatin1)
        guard let html, html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw RecipeWebImportError.emptyHTML
        }
        return html
    }

    // MARK: - SSRF guard

    /// A URL is safe to fetch only if it is https with a host that is not a loopback, private, or
    /// link-local address literal. Applied to the initial URL and re-checked on every redirect.
    public nonisolated static func isSafePublicHTTPSURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), !host.isEmpty else {
            return false
        }
        if host == "localhost" || host.hasSuffix(".localhost") { return false }
        return !isPrivateOrLoopbackIPLiteral(host)
    }

    /// Classifies `host` as a loopback / private / link-local IP literal in ANY of its spellings.
    ///
    /// IPv4 literals are canonicalized through `inet_aton`, which accepts every classic form the
    /// system connector does — dotted quad, hexadecimal (`0x7f.0.0.1`), octal (`0177.0.0.1`),
    /// bare 32-bit integer (`2130706433` = 127.0.0.1), and 2/3-part forms — so an encoding trick
    /// can't smuggle a loopback/private target past a dotted-quad-only check. That matters most
    /// for the image download: its URL comes verbatim from page-controlled content (JSON-LD
    /// `image` / `og:image`), not from anything the user typed. IPv6 literals go through
    /// `inet_pton` (URL.host strips the surrounding brackets), covering loopback, link-local,
    /// unique-local, and the IPv4-mapped/compatible forms (`::ffff:127.0.0.1`) whose embedded
    /// IPv4 is classified by the same rules. Non-literal hostnames are never classified here —
    /// and, unlike the old prefix check, a REAL hostname starting with "fc"/"fd" is no longer
    /// misread as a unique-local IPv6 literal.
    nonisolated static func isPrivateOrLoopbackIPLiteral(_ host: String) -> Bool {
        if host.contains(":") {
            // IPv6 literal in any spelling.
            var address = in6_addr()
            guard inet_pton(AF_INET6, host, &address) == 1 else { return false }
            // The platform's own typed accessor for the same 16 bytes — no Unsafe* seam (R9).
            let octets = address.__u6_addr.__u6_addr8
            let bytes: [UInt8] = [octets.0, octets.1, octets.2, octets.3,
                                  octets.4, octets.5, octets.6, octets.7,
                                  octets.8, octets.9, octets.10, octets.11,
                                  octets.12, octets.13, octets.14, octets.15]
            if bytes == Array(repeating: 0, count: 15) + [1] { return true }        // ::1 loopback
            if bytes[0] == 0xFE, bytes[1] & 0xC0 == 0x80 { return true }            // fe80::/10 link-local
            if bytes[0] & 0xFE == 0xFC { return true }                              // fc00::/7 unique-local
            if bytes[0..<10].allSatisfy({ $0 == 0 }),
               (bytes[10] == 0xFF && bytes[11] == 0xFF) || (bytes[10] == 0 && bytes[11] == 0) {
                // ::ffff:a.b.c.d (v4-mapped) / ::a.b.c.d (v4-compatible): judge the embedded IPv4.
                return isPrivateOrLoopbackIPv4(a: Int(bytes[12]), b: Int(bytes[13]))
            }
            return false
        }
        // IPv4 literal in any classic spelling; real hostnames fail inet_aton and pass through.
        var address = in_addr()
        guard inet_aton(host, &address) == 1 else { return false }
        let value = UInt32(bigEndian: address.s_addr)
        return isPrivateOrLoopbackIPv4(a: Int(value >> 24), b: Int((value >> 16) & 0xFF))
    }

    /// The IPv4 range classification shared by the plain and IPv6-embedded paths: loopback
    /// (127/8), this-network (0/8), RFC 1918 private (10/8, 172.16/12, 192.168/16), and
    /// link-local (169.254/16). Takes the two leading octets of the CANONICAL address.
    private nonisolated static func isPrivateOrLoopbackIPv4(a: Int, b: Int) -> Bool {
        if a == 127 || a == 10 || a == 0 { return true }                  // loopback / private / this-network
        if a == 192 && b == 168 { return true }                           // private
        if a == 172 && (16...31).contains(b) { return true }              // private
        if a == 169 && b == 254 { return true }                           // link-local
        return false
    }

    /// Per-task delegate that re-validates each redirect target and cancels unsafe ones.
    ///
    /// Closes the redirect half of the SSRF guard: a public HTTPS page can 30x toward an internal or
    /// link-local address, so every hop re-runs ``RecipeWebImporter/isSafePublicHTTPSURL(_:)`` and an
    /// unsafe hop is refused — the 3xx then becomes the final response and fails the caller's
    /// status-code guard. Stateless, which is why the `@unchecked Sendable` is sound even though
    /// URLSession invokes it off the main actor.
    ///
    /// **Public because the product importer needs the same delegate** (2026-08-18). Reused, not
    /// relocated: `App/Fernlet/FoodProductWebImporter.swift` passes one of these to its own page
    /// fetch so both egress seams re-validate every hop with one implementation. Moving it into
    /// `WebScrapingKit` instead would drag ``isSafePublicHTTPSURL(_:)`` below the wall and add
    /// another shipping file naming `URLSession` — which the no-tracking wall's
    /// `onlyThePinnedWebImportersMayHoldAnHTTPClient` pins to an exact, reviewed set of files.
    ///
    /// Explicitly `nonisolated`: this module is built with `.defaultIsolation(MainActor.self)`
    /// (see `Package.swift`), and URLSession invokes the delegate off the main actor.
    public nonisolated final class RedirectValidator: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        /// Creates a stateless validator. One per task; it holds nothing between hops.
        public override init() { super.init() }

        /// Whether a redirect to `url` is followed: public https, and not onto Instagram or TikTok.
        ///
        /// Those two sites are asked only by the post client, under its own pacing, link cleaning and
        /// client name (Docs/No-Tracking-Wall.md §4b, 2026-11-30), never as the tail of some other
        /// page's redirect.
        public static func follows(_ url: URL?) -> Bool {
            guard let url, RecipeWebImporter.isSafePublicHTTPSURL(url) else { return false }
            return RecipePostSite.site(forHost: url.host()) == nil
        }

        public func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            // A refused redirect leaves the 3xx as the final response.
            completionHandler(Self.follows(request.url) ? request : nil)
        }
    }

    // MARK: - Recipe image (owner decision 2026-08-09, reversing the 2026-07-16 "no external
    // image fetch" tester decision — see Docs/No-Tracking-Wall.md §4b)

    /// Hard byte cap for a recipe-image download (10 MB). An image stream that exceeds it is
    /// ABORTED (the download throws), never truncated — a truncated JPEG is corrupt, not smaller.
    public static let maxImageFetchBytes = 10 * 1024 * 1024

    /// The page's best "main food picture" URL, or `nil` when the page offers none.
    ///
    /// Precedence: the JSON-LD `Recipe` object's `image` value first (handling a bare string, a
    /// string array, an `ImageObject` dictionary, and an array of `ImageObject`s), then the
    /// `og:image` / `og:image:url` / `twitter:image` / `twitter:image:src` meta tags. Values are
    /// entity-decoded per this importer's policy, resolved against `sourceURL` when relative, and
    /// an `http` scheme is upgraded to `https` (the download guard would refuse plain http anyway,
    /// and virtually every image host serves both). `data:` URIs and non-web schemes yield `nil`.
    /// Pure and `nonisolated` so tests can drive it with literal HTML.
    public nonisolated static func extractedImageURL(from html: String, sourceURL: URL) -> URL? {
        for rawJSON in JSONLDScraper.scriptContents(from: html) {
            guard let jsonData = htmlDecoded(rawJSON).data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: jsonData),
                  let recipe = JSONLDScraper.object(ofType: "Recipe", in: object),
                  let url = imageURLValue(recipe["image"], relativeTo: sourceURL) else { continue }
            return url
        }
        for name in ["og:image", "og:image:url", "twitter:image", "twitter:image:src"] {
            if let content = HTMLScraper.metaContent(named: name, in: html),
               let url = normalizedImageURL(from: htmlDecoded(content), relativeTo: sourceURL) {
                return url
            }
        }
        return nil
    }

    /// Max JSON-LD nodes examined while resolving one `image` value (R1/R3: the value comes from an
    /// arbitrary page, so the walk needs a bound that is visible at the loop).
    nonisolated private static let maxImageNodeVisits = 256

    /// Resolves a JSON-LD `image` value of any of its four schema.org shapes — string, `[string]`,
    /// `ImageObject`, `[ImageObject]` — to the first usable URL. `ImageObject` reads `url` first,
    /// then `contentUrl` (both appear in the wild).
    ///
    /// A bounded pre-order worklist rather than recursion (R1): the value is page-controlled, so
    /// stack depth must not follow it. Precedence is preserved by push order — the last node pushed
    /// is the next one popped.
    nonisolated static func imageURLValue(_ value: Any?, relativeTo sourceURL: URL) -> URL? {
        var work: [Any] = value.map { [$0] } ?? []
        var budget = maxImageNodeVisits
        while let node = work.popLast(), budget > 0 {
            budget -= 1
            if let string = stringValue(node) {
                if let url = normalizedImageURL(from: string, relativeTo: sourceURL) { return url }
                continue
            }
            if let array = node as? [Any] {
                work.append(contentsOf: array.reversed())      // reversed → first element popped first
                continue
            }
            if let dictionary = node as? [String: Any] {
                if let contentURL = dictionary["contentUrl"] { work.append(contentURL) }
                if let url = dictionary["url"] { work.append(url) }   // pushed last → tried first
            }
        }
        return nil
    }

    /// Trims, resolves against the page URL, upgrades `http` to `https`, and refuses anything that
    /// is not a web URL (`data:` and exotic schemes yield `nil`). The full SSRF guard runs again at
    /// download time; this only normalizes what extraction hands over.
    nonisolated static func normalizedImageURL(from source: String, relativeTo sourceURL: URL) -> URL? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.lowercased().hasPrefix("data:"),
              let resolved = URL(string: trimmed, relativeTo: sourceURL)?.absoluteURL else { return nil }
        switch resolved.scheme?.lowercased() {
        case "https":
            return resolved
        case "http":
            var components = URLComponents(url: resolved, resolvingAgainstBaseURL: false)
            components?.scheme = "https"
            return components?.url
        default:
            return nil
        }
    }

    /// Downloads image bytes with the SAME guard rigor as the page fetch: ``isSafePublicHTTPSURL(_:)``
    /// on the initial URL, `RedirectValidator` re-validation on every redirect hop, a 2xx +
    /// image MIME requirement (an `image/*` declaration, or a generic binary one whose bytes then
    /// must pass the ``looksLikeImageBytes(_:)`` magic-number sniff — mislabeled S3-style image
    /// CDNs stay importable, HTML error pages do not), a 15 s idle timeout (the session adds the 120 s
    /// whole-transfer ceiling), and a hard byte cap that
    /// aborts (never truncates) an oversize stream — all over `EphemeralWebSession.shared`.
    ///
    /// - Parameter url: The image URL (typically from ``extractedImageURL(from:sourceURL:)``).
    /// - Parameter userAgent: Sent as `User-Agent`. This importer's honest default; the product
    ///   importer passes its Safari spoof so retailer CDNs keep serving its label images.
    /// - Parameter maxBytes: The abort cap; defaults to ``maxImageFetchBytes``.
    /// - Throws: ``RecipeWebImportError/invalidURL`` on a guard-refused URL,
    ///   ``RecipeWebImportError/fetchFailed`` on any transport, status, MIME, or size failure.
    /// - Returns: The raw image bytes. Callers own decoding/normalizing them (the app seals recipe
    ///   pictures through its private media store, which downscales and strips EXIF).
    public static func downloadImage(
        from url: URL,
        userAgent: String = "Fernlet/1.0",
        maxBytes: Int = maxImageFetchBytes
    ) async throws -> Data {
        guard isSafePublicHTTPSURL(url) else {
            throw RecipeWebImportError.invalidURL
        }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("image/*", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (asyncBytes, response): (URLSession.AsyncBytes, URLResponse)
        do {
            // Same per-hop SSRF re-validation as the page fetch — an image URL can 30x to an
            // internal/link-local address exactly like a page URL can.
            (asyncBytes, response) = try await EphemeralWebSession.shared.bytes(for: request, delegate: RedirectValidator())
        } catch {
            throw RecipeWebImportError.fetchFailed
        }

        try validateImageResponse(response, maxBytes: maxBytes)

        let data: Data
        do {
            data = try await accumulateImageBytes(asyncBytes, maxBytes: maxBytes)
        } catch {
            throw RecipeWebImportError.fetchFailed
        }
        guard !data.isEmpty else { throw RecipeWebImportError.fetchFailed }
        // A response tolerated under a generic binary declaration must actually LOOK like an
        // image: the header check alone would let an octet-stream HTML error page through, and
        // the sniff closes that without refusing the (common) mislabeled image CDNs.
        if !isImageMIMEType(response.mimeType), !looksLikeImageBytes(data) {
            throw RecipeWebImportError.fetchFailed
        }
        return data
    }

    /// Response-header half of the image-download guard: 2xx status, an `image/*` MIME type — or a
    /// generic binary one (``isGenericBinaryMIMEType(_:)``), which ``downloadImage(from:userAgent:maxBytes:)``
    /// then re-checks against the received bytes' magic numbers — and a declared `Content-Length`
    /// (when present) within `maxBytes`. Factored out `nonisolated` — and public, matching
    /// ``orderedSteps(from:)``'s plain-`import` test precedent — so tests can drive it with
    /// constructed `HTTPURLResponse`s, no network required.
    /// - Throws: ``RecipeWebImportError/fetchFailed`` on any violation.
    public nonisolated static func validateImageResponse(_ response: URLResponse, maxBytes: Int) throws {
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw RecipeWebImportError.fetchFailed
        }
        guard isImageMIMEType(httpResponse.mimeType) || isGenericBinaryMIMEType(httpResponse.mimeType) else {
            throw RecipeWebImportError.fetchFailed
        }
        if httpResponse.expectedContentLength > Int64(maxBytes) {
            throw RecipeWebImportError.fetchFailed
        }
    }

    /// Whether a response MIME type is an image (`image/*` prefix, case-insensitive). `nil` fails.
    /// Public for plain-`import` tests, like the response validator above.
    public nonisolated static func isImageMIMEType(_ mimeType: String?) -> Bool {
        mimeType?.lowercased().hasPrefix("image/") == true
    }

    /// Whether a response MIME type is a generic binary declaration (`application/octet-stream` /
    /// `binary/octet-stream`) — the S3-style default when an image host sets no content-type
    /// metadata. Real label and hero images ship under these in the wild (browsers sniff `<img>`
    /// sources, so the mislabel persists), so the download guard tolerates them — but ONLY paired
    /// with the ``looksLikeImageBytes(_:)`` sniff of the received bytes, which keeps text/HTML
    /// error pages out. `nil` fails. Public for plain-`import` tests.
    public nonisolated static func isGenericBinaryMIMEType(_ mimeType: String?) -> Bool {
        guard let mimeType = mimeType?.lowercased() else { return false }
        let bare = mimeType.split(separator: ";").first.map(String.init) ?? mimeType
        let trimmed = bare.trimmingCharacters(in: .whitespaces)
        return trimmed == "application/octet-stream" || trimmed == "binary/octet-stream"
    }

    /// Magic-number sniff for the image containers the downstream decoders accept: JPEG, PNG, GIF,
    /// WebP (RIFF), the ISO BMFF family (HEIC/HEIF/AVIF via `ftyp`), TIFF, and BMP. Consulted only
    /// for responses tolerated under a generic binary MIME type — a correctly-declared `image/*`
    /// response skips it, and every other declaration was already refused at the header check.
    /// `UIImage(data:)`/ImageIO remain the final arbiters; this only keeps obvious non-images from
    /// riding the octet-stream tolerance. Public for plain-`import` tests.
    public nonisolated static func looksLikeImageBytes(_ data: Data) -> Bool {
        func hasPrefix(_ magic: [UInt8]) -> Bool {
            data.count >= magic.count && data.prefix(magic.count).elementsEqual(magic)
        }
        if hasPrefix([0xFF, 0xD8, 0xFF]) { return true }                                // JPEG
        if hasPrefix([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) { return true }  // PNG
        if hasPrefix([0x47, 0x49, 0x46, 0x38]) { return true }                          // GIF
        if hasPrefix([0x52, 0x49, 0x46, 0x46]),                                         // RIFF…
           data.dropFirst(8).prefix(4).elementsEqual([0x57, 0x45, 0x42, 0x50]) {        // …WEBP
            return true
        }
        if data.count >= 12,
           data.dropFirst(4).prefix(4).elementsEqual([0x66, 0x74, 0x79, 0x70]) {        // ISO BMFF ftyp
            return true
        }
        if hasPrefix([0x49, 0x49, 0x2A, 0x00]) || hasPrefix([0x4D, 0x4D, 0x00, 0x2A]) { return true } // TIFF
        if hasPrefix([0x42, 0x4D]) { return true }                                      // BMP
        return false
    }

    /// Streaming-accumulation half of the image-download guard: collects `bytes` and ABORTS (throws)
    /// the moment the count exceeds `maxBytes` — an undeclared-length oversize stream must fail,
    /// not silently truncate into a corrupt image. Generic over the byte sequence so tests can feed
    /// an `AsyncStream` instead of a live `URLSession.AsyncBytes`. Explicitly `nonisolated` with a
    /// `sending` sequence: accumulating up to megabytes of a live byte stream (the product path
    /// tries as many as 8 label images) must not run its buffered synchronous bursts on the main
    /// actor during a user-visible import — the stream is handed off whole, iterated off-main, and
    /// only the finished `Data` returns to the caller.
    /// - Throws: ``RecipeWebImportError/fetchFailed`` when the cap is exceeded; rethrows transport errors.
    /// Public for plain-`import` tests, like the response validator above.
    public nonisolated static func accumulateImageBytes<S: AsyncSequence>(
        _ bytes: sending S, maxBytes: Int
    ) async throws -> Data where S.Element == UInt8 {
        var accumulated = Data()
        accumulated.reserveCapacity(min(256 * 1024, maxBytes))
        for try await byte in bytes {
            accumulated.append(byte)
            if accumulated.count > maxBytes {
                throw RecipeWebImportError.fetchFailed
            }
        }
        return accumulated
    }

    /// Converts the first usable schema.org `Recipe` object in `scripts` (the page's already-extracted
    /// `application/ld+json` blocks); `nil` sends the caller to the AI fallback.
    ///
    /// Takes the extracted blocks rather than the raw HTML so the caller can run the scan off the main
    /// actor (M10) — the catalog conversion below is MainActor work and cannot move with it.
    private static func jsonLDRecipe(
        from scripts: [String], sourceURL: URL, catalog: FoodCatalog, translation: RecipeTextTranslation?
    ) async throws -> ImportedRecipe? {
        for rawJSON in scripts {
            guard let jsonData = htmlDecoded(rawJSON).data(using: .utf8) else { continue }
            guard let object = try? JSONSerialization.jsonObject(with: jsonData) else { continue }
            guard let recipe = JSONLDScraper.object(ofType: "Recipe", in: object) else { continue }
            let translated = await translatedDraft(of: recipe, sourceURL: sourceURL, translation: translation)
            if let imported = importedRecipe(from: recipe, sourceURL: sourceURL, catalog: catalog, translated: translated) {
                return imported
            }
        }
        return nil
    }

    /// A page's own data translated, or nil when it needs none or can't be.
    private static func translatedDraft(
        of recipe: [String: Any], sourceURL: URL, translation: RecipeTextTranslation?
    ) async -> PastedRecipeDraft? {
        guard let translation, let page = SharedRecipePageReader.structuredRecipe(from: recipe, sourceURL: sourceURL),
              case .translated(let draft) = await translation.draft(page.draft) else { return nil }
        return draft
    }

    /// The ingredient lines a recipe saved without a review keeps from a translated draft: each in the
    /// app's language, or as written when it failed a check.
    nonisolated static func keptLines(of draft: PastedRecipeDraft) -> [String] {
        guard case .translated(let text) = draft.translation else { return draft.ingredients.map(\.original) }
        return draft.ingredients.map { line in
            if line.isDoubted { return line.shown }
            return text.lines.first { $0.original == line.written && $0.isIngredient }?.display ?? line.original
        }
    }

    /// Reduces the page to model-ready plain text: body only, nav/footer/script/style stripped, tags
    /// flattened, entities decoded, whitespace collapsed, capped at 12k characters.
    ///
    /// The pass itself is `WebScrapingKit`'s; only the *empty-page* verdict is this importer's, which
    /// is why the shared helper returns `nil` instead of throwing — `.noRecipeFound` carries recipe
    /// copy and recipe retry semantics that the product importer's `.productNotFound` does not.
    /// M10: the reduction runs off the main actor — it keeps regex passes over page-controlled
    /// markup (bounded by `HTMLScraper.maxTextExtractionCharacters`, but still up to 512 KB of it) —
    /// and only the `String?` verdict crosses back.
    private static func cleanedBodyText(from html: String) async throws -> String {
        let text = await Task.detached(priority: .userInitiated) {
            HTMLScraper.cleanedBodyText(from: html, decodingNumericEntities: true)
        }.value
        guard let text else {
            throw RecipeWebImportError.noRecipeFound
        }
        return text
    }

    /// The gated model dispatch: resolves the route (distinguishing transient budget fallbacks from
    /// persistent incapability), runs guided extraction into ``ExtractedRecipe``, and records the
    /// outcome in `AIAuditLog` before returning or rethrowing.
    private static func extractWithFoundationModel(from text: String, sourceURL: URL, catalog: FoodCatalog, userInvoked: Bool, gate: FernletAIGate) async throws -> ImportedRecipe {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *) {
            let destination: AIDestination
            switch gate.resolveRoute(tier: .standard, userInvoked: userInvoked) {
            case .destination(let resolved):
                destination = resolved
            case .deterministicFallback(let reason):
                throw RecipeWebImportError.forFallback(reason, availability: gate.onDeviceAvailability)
            }

            let payload = RecipeExtractionPayload(
                sourceHost: sourceURL.host() ?? "unknown",
                cleanedTextCharCount: text.count
            )
            let auditKind = payload.payloadKind
            let auditFields = payload.includedFieldNames

            let instructions = """
            Extract one cooking recipe from cleaned webpage text.
            Use the recipe title as the name. Put each ingredient line in ingredients.
            Summarize the cooking method in 1-2 sentences. Do not invent missing details.
            """
            let prompt = """
            Cleaned webpage text:
            \(text)
            """
            let session = LanguageModelSession(instructions: instructions)
            do {
                let response = try await AIModelDeadline.run(AIModelDeadline.pageReading) {
                    try await session.respond(to: prompt, generating: ExtractedRecipe.self)
                }
                let recipe = try response.content.importedRecipe(sourceURL: sourceURL, catalog: catalog)
                await AIAuditLog.shared.record(
                    payloadKind: auditKind,
                    destination: destination,
                    modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                    includedFields: auditFields,
                    outcome: .succeeded
                )
                return recipe
            } catch {
                await AIAuditLog.shared.record(
                    payloadKind: auditKind,
                    destination: destination,
                    modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                    includedFields: auditFields,
                    outcome: AIAuditOutcome.fromModelError(error)
                )
                throw RecipeWebImportError.forModelError(error)
            }
        }
        #endif

        throw RecipeWebImportError.modelUnavailable
    }

    // MARK: - JSON-LD parsing

    // `jsonLDScriptContents` / `scriptAttributesContainJSONLD` / `recipeObject` / `isRecipe` now live
    // in WebScrapingKit as `JSONLDScraper.scriptContents(from:)` and
    // `JSONLDScraper.object(ofType:in:)`, shared with the product importer. The one behaviour change
    // is documented on `JSONLDScraper.object(ofType:in:)`: the old `@graph` branch returned early, so
    // a page whose `@graph` held no recipe never reached `itemListElement`. The shared version falls
    // through, which can only find MORE recipes, never a different kind of object.

    /// One schema.org `Recipe` object as an ``ImportedRecipe``, or nil when it has no name, no
    /// ingredient lines, or neither its own nutrition nor a line the catalog can count. Internal
    /// rather than private so a test can hand it a literal object with a small catalog.
    ///
    /// `translated` is the same data put into the app's language (``RecipeTextTranslation/draft(_:)``): its
    /// English lines are the ones counted, and what is kept is in the app's language.
    static func importedRecipe(
        from dictionary: [String: Any], sourceURL: URL, catalog: FoodCatalog, translated: PastedRecipeDraft? = nil
    ) -> ImportedRecipe? {
        let name = (translated?.name ?? stringValue(dictionary["name"])).map { String($0.prefix(maxImportedNameCharacters)) }
        // R3: `recipeIngredient` is page-controlled and otherwise bounded only by the 3 MB HTML cap;
        // every kept line costs one main-actor catalog search in ingredientEstimate.
        let stated = Array(stringArrayValue(dictionary["recipeIngredient"]).prefix(maxImportedIngredients))
        let ingredients = translated.map(keptLines) ?? stated
        let countedLines = translated?.ingredients.map(\.original) ?? stated
        let fullSummary = translated?.steps.joined(separator: " ") ?? instructionsText(from: dictionary["recipeInstructions"])
        let summary = briefSummary(from: fullSummary)
        // F5: keep the ordered steps separately (briefSummary above still destroys them into a blurb).
        var steps = orderedSteps(from: dictionary["recipeInstructions"])
        if let translated {
            steps = zip(steps, translated.steps).map { step, text in
                var shown = step
                shown.text = text
                return shown
            }
        }
        guard let name, name.isEmpty == false, ingredients.isEmpty == false else {
            return nil
        }

        let servings = parseServings(from: dictionary["recipeYield"])

        // Prefer the site's own nutrition label; fall back to USDA ingredient matching
        let protein: Int
        let carbs: Int
        let fat: Int
        let micronutrients: Micronutrients
        let alcohol: Int
        var uncounted = 0
        var estimated = 0
        if let siteNutrition = nutritionMacros(from: dictionary) {
            protein = siteNutrition.protein
            carbs = siteNutrition.carbs
            fat = siteNutrition.fat
            micronutrients = siteNutrition.micronutrients
            // A page states protein, carbohydrate and fat and no alcohol, so the wine in its lines
            // is counted from the lines, under the page's own calories as a ceiling.
            alcohol = alcoholWithinStatedCalories(
                estimate: ingredientEstimate(countedLines, servings: servings, catalog: catalog, steps: steps)?.alcohol ?? 0,
                statedCalories: statedCalories(from: dictionary),
                protein: protein, carbs: carbs, fat: fat)
        } else {
            guard let estimate = ingredientEstimate(countedLines, servings: servings, catalog: catalog, steps: steps) else {
                return nil
            }
            (protein, carbs, fat) = (estimate.protein, estimate.carbs, estimate.fat)
            alcohol = estimate.alcohol
            uncounted = estimate.uncountedLines
            estimated = estimate.estimatedLines
            micronutrients = Micronutrients()
        }

        return ImportedRecipe(
            sourceURL: sourceURL,
            name: name,
            ingredients: ingredients,
            summary: summary.isEmpty ? "Imported from structured recipe data." : summary,
            servings: servings,
            protein: protein,
            carbs: carbs,
            fat: fat,
            alcohol: alcohol,
            micronutrients: micronutrients,
            steps: steps.isEmpty ? nil : steps,
            uncountedIngredientCount: uncounted,
            estimatedIngredientCount: estimated
        )
    }

    // MARK: - Servings

    /// Max array-nesting levels unwrapped from a page's `recipeYield` (R1/R2: page-controlled input,
    /// so the unwrap needs a bound visible at the loop).
    nonisolated private static let maxYieldUnwrapDepth = 8

    /// Public for tests: `RecipeWebImporterTests` drives it with a literal `recipeYield` (plain
    /// `import AIProviders`, matching ``orderedSteps(from:)``) — no network, no `FoodCatalog`.
    public nonisolated static func parseServings(from value: Any?) -> Int {
        // Unwrap `[[4]]`-style nesting iteratively rather than recursively (R1); a scalar or a string
        // is not an `[Any]`, so this loop leaves every classified shape untouched.
        var current = value
        var depth = 0
        while let array = current as? [Any], depth < maxYieldUnwrapDepth {
            current = array.first
            depth += 1
        }
        // R5: `recipeYield` is page-controlled. `Int(d.rounded())` TRAPS for a `Double` outside
        // Int's range (1e300 in a JSON-LD field is one hostile page away), so the conversion is
        // `Int(exactly:)` and a non-representable value falls through to the trailing `return 1` —
        // "unreadable yield means one serving", the default this function already had.
        if let n = current as? Int { return boundedServings(n) }
        if let d = current as? Double, let n = Int(exactly: d.rounded()) { return boundedServings(n) }
        if let s = stringValue(current) {
            // "4 servings", "Makes 12 cookies", "4-6 servings" — take the first integer
            let digits = s.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
            if let first = digits.first, let n = Int(first) { return boundedServings(n) }
        }
        return 1
    }

    /// Clamps a page's claimed yield into `[1, maxImportedServings]`. Clamping (not rejecting) is
    /// right here because servings is a DIVISOR, not a claim: a bogus yield must not fail an
    /// otherwise-good import, it must only stop skewing the per-serving macros.
    nonisolated private static func boundedServings(_ count: Int) -> Int {
        min(max(count, 1), maxImportedServings)
    }

    // MARK: - Nutrition label (JSON-LD schema.org/NutritionInformation)

    /// Public for tests (same reason as ``orderedSteps(from:)``): the hostile-number cases below are
    /// pure-function tests over a literal JSON-LD dictionary.
    public nonisolated static func nutritionMacros(from dictionary: [String: Any]) -> (protein: Int, carbs: Int, fat: Int, micronutrients: Micronutrients)? {
        guard let nutrition = nutritionDictionary(from: dictionary["nutrition"]) else { return nil }
        guard let protein = nutritionValue(nutrition["proteinContent"]),
              let carbs = nutritionValue(nutrition["carbohydrateContent"]),
              let fat = nutritionValue(nutrition["fatContent"]) else { return nil }
        return (
            protein,
            carbs,
            fat,
            Micronutrients(
                fiber: nutritionDoubleValue(nutrition["fiberContent"]),
                sugar: nutritionDoubleValue(nutrition["sugarContent"]),
                saturatedFat: nutritionDoubleValue(nutrition["saturatedFatContent"]),
                cholesterol: nutritionDoubleValue(nutrition["cholesterolContent"]),
                sodium: nutritionDoubleValue(nutrition["sodiumContent"])
            // R5: the page's own micronutrient numbers are finite by the guard in
            // `nutritionDoubleValue`, but a finite 1e300 sodium would still reach a trapping
            // `Int(_:)` in a day-detail row, so drop implausible amounts at the door.
            ).sanitizedForImport()
        )
    }

    nonisolated static func nutritionDictionary(from value: Any?) -> [String: Any]? {
        if let dictionary = value as? [String: Any] { return dictionary }
        if let array = value as? [Any] {
            return array.compactMap { $0 as? [String: Any] }.first
        }
        return nil
    }

    /// A page's nutrition figure as `Int`, or nil when it is not representable.
    ///
    /// R5: `Int(_: Double)` traps outside Int's range (see `Macros.clampedInt`'s note), so the
    /// conversion is `Int(exactly:)`. A nil here makes ``nutritionMacros(from:)`` return nil for the
    /// WHOLE label, which falls the import back to USDA ingredient estimation — the degrade path
    /// every other unparseable nutrition field already takes.
    nonisolated private static func nutritionValue(_ value: Any?) -> Int? {
        nutritionDoubleValue(value).flatMap { Int(exactly: $0.rounded()) }
    }

    /// Page-supplied nutrition numbers, rejected unless finite and non-negative.
    ///
    /// R5: a long digit run parses to `+infinity` and a 27-digit one to ~1e27; both would trap in
    /// `Int(_:)` one line later. One guard covers every branch, so no shape can slip past it.
    nonisolated static func nutritionDoubleValue(_ value: Any?) -> Double? {
        guard let raw = rawNutritionDouble(value), raw.isFinite, raw >= 0 else { return nil }
        return raw
    }

    /// The raw shape-matching half of ``nutritionDoubleValue(_:)`` — Int, Double, or leading numeric
    /// prefix of a string. Never call it directly: it applies no bounds.
    nonisolated private static func rawNutritionDouble(_ value: Any?) -> Double? {
        if let n = value as? Int { return Double(n) }
        if let d = value as? Double { return d }
        if let s = stringValue(value) {
            // "25 g", "25g", "25.4 grams" — take leading numeric part
            let numeric = s.prefix(while: { $0.isNumber || $0 == "." })
            if !numeric.isEmpty, let d = Double(numeric) { return d }
        }
        return nil
    }

    // MARK: - USDA ingredient macro estimation

    /// USDA fallback when the site publishes no nutrition label: parses each ingredient line, matches
    /// its cleaned name against the catalog's top result, sums scaled macros, and divides by servings.
    ///
    /// **A line that cannot be counted is skipped and COUNTED AS SKIPPED, never silent**
    /// (ingredient-search round, F11). A line with an amount that matches no row, or binds a row its
    /// amount does not convert on ("1 cup" of a row that has no cup), contributes nothing and adds one
    /// to ``IngredientMacroEstimate/uncountedLines``; the import carries that count
    /// (``ImportedRecipe/uncountedIngredientCount``) and the recipe shows it beside the estimate. Until
    /// F11 one such line voided the WHOLE estimate — and with it the page's import — which is how
    /// "1 cup chocolate chips" (a chip cookie with only a bar portion) or "3 cloves garlic" lost every
    /// other line's nutrition. A line with no leading amount ("salt to taste", a "For the sauce:"
    /// header) is not an amount to count and joins neither side; a line that STARTS with an amount but
    /// cannot be read past it is counted as left out (fix round 1, u3-L-U3-2). A skipped line is never
    /// guessed. A line the bound row's own data cannot weigh but whose ingredient has a curated USDA
    /// typical size is counted by that size (F4b) and COUNTED AS ESTIMATED
    /// (``IngredientMacroEstimate/estimatedLines``), which the recipe shows beside the estimate too (F4b
    /// fix round 1, finding s2-L-F4b-DT-3) — so an estimate built partly on typical sizes never reads
    /// as one built on the rows' own data. A measure by eye ("a drizzle of oil") counts the same way.
    ///
    /// Returns nil only when no line counted at all.
    ///
    /// - Important: one catalog search per line, on the main actor. Callers cap `ingredients` at
    ///   ``maxImportedIngredients`` where the page's list enters (R3); do not hand it an uncapped
    ///   page-controlled array.
    ///
    /// A drink line's alcohol counts only the share the page's `steps` leave once cooked
    /// (``CookedAlcohol``, owner 2026-11-30): the steps that name it ("wine", "vino") and the heat after
    /// them. With no steps, or none naming it, it counts in full.
    nonisolated static func ingredientEstimate(
        _ ingredients: [String], servings: Int, catalog: FoodCatalog, steps: [RecipeStep] = []
    ) -> IngredientMacroEstimate? {
        var totalProtein = 0.0, totalCarbs = 0.0, totalFat = 0.0, totalAlcohol = 0.0
        var counted = 0
        var uncounted = 0
        var estimated = 0
        for text in ingredients {
            guard let line = estimateLine(text) else {
                if startsWithAmount(text) { uncounted += 1 }
                continue
            }
            guard let (macros, isEstimated) = lineEstimate(for: line, written: text, catalog: catalog) else {
                // A herb, a spice, salt or pepper is never missed (owner, 2026-12-02).
                if !RecipeSeasonings.isSeasoning(named: line.name) { uncounted += 1 }
                continue
            }
            counted += 1
            if isEstimated { estimated += 1 }
            totalProtein += Double(macros.protein)
            totalCarbs += Double(macros.carbs)
            totalFat += Double(macros.fat)
            totalAlcohol += Double(macros.alcohol) * cookedShare(forLineNamed: line.name, alcohol: macros.alcohol, steps: steps)
        }
        guard counted > 0 else { return nil }
        let d = max(Double(servings), 1.0)
        return IngredientMacroEstimate(
            protein: Macros.clampedInt(totalProtein / d),
            carbs: Macros.clampedInt(totalCarbs / d),
            fat: Macros.clampedInt(totalFat / d),
            alcohol: Macros.clampedInt(totalAlcohol / d),
            uncountedLines: uncounted,
            estimatedLines: estimated
        )
    }

    /// The share of a line's alcohol its recipe's `steps` leave (``CookedAlcohol``): 1 for a line with
    /// none, or when no step names the drink the line's words say it is.
    nonisolated static func cookedShare(forLineNamed name: String, alcohol: Int, steps: [RecipeStep]) -> Double {
        guard alcohol > 0, !steps.isEmpty else { return 1 }
        return max(CookedAlcohol.share(forWords: CookedAlcohol.stepWords(forFoodNamed: name), steps: steps),
                   CookedAlcohol.floor)
    }

    /// Kilocalories of slack the page's calories always leave for alcohol: the floor under the
    /// tenth of the stated figure, about the widest gap label rounding alone explains on an ordinary
    /// serving (`NutritionPlausibility.declarationRoundingSlackKcal`, 13.5 kcal).
    nonisolated static let statedCalorieSlackFloorKcal = 13.0

    /// The calories a page's own nutrition states for a serving (schema.org `calories`: "270
    /// calories", "270 kcal", a bare number), or nil when it states none this code can use as
    /// kilocalories: the field is absent or unreadable, or its text names kilojoules ("1130 kJ"),
    /// which is another unit and is not converted.
    nonisolated static func statedCalories(from dictionary: [String: Any]) -> Double? {
        guard let nutrition = nutritionDictionary(from: dictionary["nutrition"]) else { return nil }
        let raw = nutrition["calories"]
        if let text = stringValue(raw), text.range(of: "kj", options: .caseInsensitive) != nil
            || text.range(of: "kilojoule", options: .caseInsensitive) != nil {
            return nil
        }
        return nutritionDoubleValue(raw)
    }

    /// The per-serving alcohol to add beside a page's own protein, carbohydrate and fat: the
    /// ingredient lines' `estimate`, held under what the page's stated calories can hold.
    ///
    /// A page that states its nutrition states three grams and no alcohol, so a braise made with a
    /// bottle of wine read as its meat and vegetables alone. The lines say how much alcohol went in,
    /// but a line is bound by a search, and a line bound to the wrong row (a vinegar or a stock
    /// landing on a wine) must not add more calories than the page itself counts. So the page's own figure is the
    /// ceiling: with stated calories `C` and stated grams P, Cb and F, alcohol may fill the calories
    /// the three grams leave unexplained, `max(0, C − (4P + 4Cb + 9F))`, plus the label check's
    /// tolerance, `max(0.10 × C, 13)` (`NutritionPlausibility.energyToleranceFraction` and
    /// ``statedCalorieSlackFloorKcal``), at `Macros.kcalPerGramAlcohol` a gram, rounded down. A page
    /// that states no calories (``statedCalories(from:)``) has no ceiling to give, and the estimate
    /// is used as it is.
    ///
    /// - Returns: `estimate`, or the ceiling when that is lower; never negative.
    nonisolated static func alcoholWithinStatedCalories(
        estimate: Int, statedCalories: Double?, protein: Int, carbs: Int, fat: Int
    ) -> Int {
        let estimate = max(estimate, 0)
        guard let stated = statedCalories, stated.isFinite, stated >= 0 else { return estimate }
        // R5: the grams are page-controlled whole numbers of any size, so the sum is taken in Double.
        let fromGrams = 4 * Double(protein) + 4 * Double(carbs) + 9 * Double(fat)
        let allowedKcal = max(0, stated - fromGrams)
            + max(NutritionPlausibility.energyToleranceFraction * stated, statedCalorieSlackFloorKcal)
        let ceiling = (allowedKcal / Double(Macros.kcalPerGramAlcohol)).rounded(.down)
        // Converted only when it is under `estimate`, so no page figure can trap the conversion.
        guard ceiling < Double(estimate) else { return estimate }
        return Int(ceiling)
    }

    /// One parsed line's macros on the row its name binds, or nil when the line is not counted: no row
    /// is the food its words name, or its amount does not weigh on that row: by the row's own data, else
    /// as a recipe means it (`RecipeAssumedAmount`), else by the USDA typical size of the ingredient the
    /// row IS (ingredient-search round F4b, `TypicalPortionTable`: "3 cloves garlic" on a row with no
    /// clove is 3 × 3 g, "2 cups all-purpose flour" on a row with no cup 2 × 125 g).
    nonisolated static func estimatedMacros(for line: ParsedIngredientLine, catalog: FoodCatalog) -> Macros? {
        lineEstimate(for: line, written: line.name, catalog: catalog)?.macros
    }

    /// A page's line as the estimate reads it: an amount in digits, else a measure by eye with none ("a
    /// drizzle of olive oil"), as the reviewed imports read it. Nil for a line that states neither.
    nonisolated static func estimateLine(_ text: String) -> ParsedIngredientLine? {
        parseIngredientLine(text) ?? SubjectiveMeasure.reading(of: text).flatMap { byEyeLine($0, languages: .current) }
    }

    /// ``estimatedMacros(for:catalog:)``, and whether an assumed amount, a typical size or a measure by eye
    /// weighed the line (``IngredientMacroEstimate/estimatedLines``). `written` is the line as the page has it.
    ///
    /// The same matcher as the reviewed imports (``RecipeFoodMatcher``), but nobody reviews this total: a
    /// packaged product is taken only when the line's words name it as they stand, and a wording that was
    /// respelled or shortened not at all.
    nonisolated static func lineEstimate(
        for line: ParsedIngredientLine, written: String, catalog: FoodCatalog
    ) -> (macros: Macros, isEstimated: Bool)? {
        let text = written
        let plain = RecipeLineRereading.reread((RecipeFoodWording.openChoice(line.name).map { line.naming([$0]) } ?? line).withoutItsSeasoning, line: text)
        let seasoning = RecipeFoodWording.seasoning(named: line.name, in: text)
        // A seasoning blend or a sweetener counts nothing: the line is counted, at zero; not one that names a food beside it.
        if let seasoning, RecipeFoodWording.countsNothing(seasoning, amount: RecipeFoodWording.amount(of: line, line: text)),
           matched(plain, line: text, catalog: catalog)?.match.kind != .own {
            return RecipeLineBeside.food(beside: seasoning, in: text, catalog: catalog) == nil ? (.zero, false) : nil
        }
        let find = { (read: ParsedIngredientLine) in matched(read, line: text, catalog: catalog) }
        let asked = PastedRecipeReader.sharingItsNoun(plain, line: text, match: find) ?? plain
        guard !RecipeLineRereading.isOnlyAKind(asked.name), let first = find(asked) else { return nil }
        // More of a seasoning than counts nothing is no row that does not say it, as the reviewed imports have it.
        if let seasoning, first.match.kind != .own, !PastedRecipeReader.isNamed(seasoning, by: first.match.item) { return nil }
        var found = first.match, named = asked
        // The kind written after the food, which no row says, is not counted as the plain food.
        if let kind = PastedRecipeReader.ofItsKind(asked, line: text, plain: found, catalog: catalog, match: find) {
            guard let row = kind.found?.match else { return nil }
            (found, named) = (row, kind.parsed)
        }
        if let dry = PastedRecipeReader.dryPulse(named, line: text, found: found, catalog: catalog, match: find) {
            (found, named) = (dry.match, dry.parsed)
        }
        guard !found.isAdjusted else { return nil }
        // A measure by eye counts the amount the review's own row holds, as an estimate (owner, 2026-12-03).
        if case .byEye(let measure) = line.unitReading {
            return byEyeMacros(measure, count: line.quantity, match: found.item).map { ($0, true) }
        }
        let counted = named.counting(found.shape)
        let amount = PastedRecipeReader.weighedAmount(counted, line: text, on: found.item, catalog: catalog)
        let held = amount.portion.flatMap(\.gramsPerOne).map { (quantity: $0 * amount.quantity, unit: RecipeUnit.gram.rawValue) }
            ?? (quantity: amount.quantity, unit: amount.unit)
        guard let conversion = RecipeIngredient(foodItemId: found.item.id, quantity: held.quantity, unit: held.unit)
            .servingConversion(using: found.item) else { return nil }
        let isOwn = RecipeLineWeight.weighing(of: counted, line: text, on: found.item) == .stated && !amount.isAgreed && !amount.isEstimate
        return (conversion.scaledMacros(for: found.item), !isOwn && line.unitReading != .bottle)
    }

    /// The row of one line for the estimate: the catalog's standard order, and no other row looked for beside one a
    /// typical size weighs, which is counted and said to be so.
    private nonisolated static func matched(
        _ line: ParsedIngredientLine, line text: String, catalog: FoodCatalog
    ) -> (match: RecipeFoodMatch, isToCheck: Bool)? {
        var request = PastedRecipeReader.foodRequest(for: line, name: line.name, line: text)
        request.order = .standard
        let weighs = request.weighs
        request.weighs = { food, shape in weighs(food, shape) == .typical ? .stated : weighs(food, shape) }
        return RecipeFoodMatcher.match(request, catalog: catalog).map { ($0, false) }
    }

    /// The macros of a measure by eye: the amount the review's own row for it holds
    /// (``PastedRecipeReader/byEyeRow(_:count:match:unbound:)``), so a page and a paste count alike. Nil
    /// when no amount was agreed for this food, or the food cannot weigh it.
    nonisolated static func byEyeMacros(_ measure: SubjectiveMeasure, count: Double, match: FoodItem) -> Macros? {
        let none = PastedIngredientRow(input: ManualRecipeIngredientInput(name: match.name), match: .noMatch, original: match.name)
        let input = PastedRecipeReader.byEyeRow(measure, count: count, match: match, unbound: none).input
        guard input.selectedFoodItemId != nil else { return nil }
        let ingredient = input.portion?.gramsPerOne.map {
            RecipeIngredient(foodItemId: match.id, quantity: $0 * input.quantity, unit: RecipeUnit.gram.rawValue)
        } ?? RecipeIngredient(foodItemId: match.id, quantity: input.quantity, unit: input.unit)
        return ingredient.servingConversion(using: match)?.scaledMacros(for: match)
    }

    /// The grams a bottle line weighs on `row`: its count of the bottle the row states, or nil when
    /// the row states none (`FoodPortionReader.bottleGrams(in:)`) or the product is not a usable
    /// amount.
    nonisolated static func bottleGrams(of line: ParsedIngredientLine, on row: FoodItem) -> Double? {
        guard line.unitReading == .bottle, let perBottle = FoodPortionReader.bottleGrams(in: row.portions) else { return nil }
        let grams = line.quantity * perBottle
        return grams.isFinite && grams > 0 ? grams : nil
    }

    // MARK: - Ingredient parsing

    /// The unit words the line parser reads after a leading amount, LONGEST FIRST, as regex
    /// alternatives: every spelling `RecipeUnit.normalized` reads in `languages`
    /// (`RecipeUnit.spellings(languages:)` — the one unit table, localization plan §5.2) plus the
    /// count words (``countWords`` and each active pack's), a space inside one matching any run of
    /// whitespace.
    ///
    /// Order matters twice: an alternation takes its first match, so "grams" must be tried before "g"
    /// and "large" before "l"; and the pattern requires a word end after the unit, so "g" can no
    /// longer take the first letter of "garlic" (before F11, "2 large eggs" read as 2 liters of "arge
    /// eggs" and "1 lemon" as a liter of "emon"). Longest first by characters, then alphabetical, so
    /// the order is total. Before the consolidation this was a hand-kept regex list and the plural
    /// abbreviations "tbsps"/"tsps" had a fold table of their own (fix round 1, u3-L-U3-3); both now
    /// come from `RecipeUnit.englishSpellings`.
    nonisolated static func unitAlternatives(languages: InputLanguages = .current) -> [String] {
        let words = Set(RecipeUnit.spellings(languages: languages).keys)
            .union(countWords)
            .union(bottleWords)
            .union(languages.packs.flatMap(\.countWords))
        return words
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
            .map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: #"\s+"#) }
    }

    /// Unicode vulgar fractions recipe pages write amounts with ("½ cup butter", "1½ cups flour"), and
    /// the ASCII fraction each folds to before a line is read. ICU's `\d` matches none of them (they
    /// are `No`, not `Nd`), so before the fold (fix round 1, u3-L-U3-2) "½ cup butter" had no leading
    /// amount and was dropped without being counted. Numeric symbols, not words.
    nonisolated static let vulgarFractions: [Character: String] = [
        "¼": "1/4", "½": "1/2", "¾": "3/4", "⅐": "1/7", "⅑": "1/9", "⅒": "1/10", "⅓": "1/3", "⅔": "2/3",
        "⅕": "1/5", "⅖": "2/5", "⅗": "3/5", "⅘": "4/5", "⅙": "1/6", "⅚": "5/6", "⅛": "1/8", "⅜": "3/8",
        "⅝": "5/8", "⅞": "7/8"
    ]

    /// Count and size words that mean "this many of the food" rather than a measure: they bind "each",
    /// and count only on a row that has a count portion or whose ingredient has a USDA typical count
    /// (F4b, counted as an estimate) — never a 100 g "serving". FROZEN English matching inputs,
    /// compared after lowercasing and collapsing inner whitespace.
    nonisolated static let countWords: Set<String> = [
        "clove", "cloves", "extra large", "extra small", "large", "medium", "small", "whole"
    ]

    /// The words that read a line's amount as bottles ("1 bottle red wine", "2 bottles beer"). FROZEN
    /// English matching inputs, compared lowercased.
    nonisolated static let bottleWords: Set<String> = ["bottle", "bottles"]

    /// The unit token a bottle line carries (``ParsedIngredientLine/unit``): a word the line parser
    /// reads back as a bottle, so a line recomposed from its parts ("1 bottle red wine") reads the
    /// same. Not a `RecipeUnit`.
    nonisolated static let bottleUnit = "bottle"

    /// Parses "2 cups all-purpose flour" → (quantity: 2.0, unit: "cup", name: "all-purpose flour").
    /// Internal (not private) only so `RecipeImportIngredientLineTests` can pin its answers; the
    /// estimator reads ``parseIngredientLine(_:)``, which also says how the unit was read.
    nonisolated static func parseIngredient(_ text: String) -> (quantity: Double, unit: String, name: String)? {
        parseIngredientLine(text).map { (quantity: $0.quantity, unit: $0.unit, name: $0.name) }
    }

    /// One line as its amount, unit and food: a leading amount (mixed fraction "1 1/2", fraction "3/4",
    /// decimal or integer; "½", a number word, a hedge or another spelling of the unit is made plain
    /// first, ``RecipeLineAmounts``), an optional unit from ``unitAlternatives(languages:)`` that must END
    /// there (whitespace, a comma, the line's end, or a period then one of those — "2 tbsp. butter"), then
    /// the food name, cleaned (``RecipeLineFoods``). A package or bottle that states its size is read as
    /// that much, a counted thing by its noun, the juice of a fruit by the fruit, and a second amount of
    /// the same food beside the first (``RecipeLineMeasures``). nil when there is no amount, no name, or
    /// a unit word the reader matched but cannot use.
    nonisolated static func parseIngredientLine(
        _ text: String, languages: InputLanguages = .current
    ) -> ParsedIngredientLine? {
        let unmarked = RecipeLineNoise.withoutMacroNotes(RecipeLineFoods.withoutMarks(RecipeLineAmounts.withLostFigures(RecipeLineText.line(foldingVulgarFractions(text)))))
            .trimmingCharacters(in: CharacterSet(charactersIn: "*,;|").union(.whitespacesAndNewlines))
        let plain = RecipeLineText.replacing(#"(?<=\p{L}{4})[.!]+$"#, in: unmarked, with: "", caseless: false)
        let counted = RecipeLineAmounts.leadingMultiple(RecipeLineAmounts.withoutHedge(plain))
        if let citrus = RecipeLineMeasures.citrusPart(
            RecipeLineAmounts.normalized(counted, languages: languages), languages: languages) {
            // The fruit is what is counted: the matcher weighs each on the juice's own data.
            return ParsedIngredientLine(
                quantity: citrus.quantity, unit: RecipeUnit.each.rawValue, name: citrus.name, unitReading: .bareCount)
        }
        // "1 and 1/2 cup milk" is one amount, "half an onion" 1/2, "2 T" 2 tbsp (`RecipeLineAmounts`).
        let folded = RecipeLineAmounts.normalized(metricAmount(counted), languages: languages)
        // A range is its low end: "3-4 cups milk" is 3 cups (owner, 2026-12-02). It read as 3 servings.
        let s = RecipeLineAmounts.normalized(
            RecipeAmountRange.lowEnd(of: folded) ?? RecipeAmountRange.droppingApproximateMark(folded), languages: languages)
        guard s.first?.isNumber == true else { return nil }
        // "1 12 oz bottle beer" is "1 (12 oz) bottle beer".
        let bottled = RecipeLineText.replacing(#"^(\d+)\s+(\d+(?:\.\d+)?\s*-?\s*(?:fl\.?\s*oz|oz|ml|cl))\s+(?=bottles?\b)"#, in: s, with: "$1 ($2) ")
        if let sized = sizedBottleLine(bottled, languages: languages) ?? packageLine(s, languages: languages) { return sized }
        if let byEye = SubjectiveMeasure.reading(of: s) { return writtenBeside(byEye, in: s, languages: languages) ?? byEyeLine(byEye, languages: languages) }
        return measuredLine(s, languages: languages)
    }

    /// A measure by eye with the amount the writer gave beside it ("a handful of peas (80g)", "a splash of cream, 50 ml"):
    /// what they wrote is how much it is. Nil when they gave none.
    nonisolated private static func writtenBeside(_ byEye: SubjectiveMeasure.Reading, in s: String, languages: InputLanguages) -> ParsedIngredientLine? {
        guard let second = RecipeLineMeasures.second(s, languages: languages), let unit = RecipeUnit.normalized(second.measure.unit), unit.dimension == .mass || unit.dimension == .volume,
              let read = byEyeLine(SubjectiveMeasure.reading(of: second.line) ?? byEye, languages: languages) else { return nil }
        return ParsedIngredientLine(quantity: second.measure.quantity, unit: second.measure.unit, name: read.name, unitReading: .stated, states: read.states)
    }

    /// A line that opens with an amount, its second amount set beside the first
    /// (``RecipeLineMeasures/second(_:languages:)``): a counted thing, else the one pattern.
    nonisolated private static func measuredLine(_ s: String, languages: InputLanguages) -> ParsedIngredientLine? {
        let second = RecipeLineMeasures.second(s, languages: languages)
        let line = second?.line ?? s
        guard var parsed = countNounLine(line, languages: languages) ?? patternLine(line, languages: languages) else {
            return second == nil ? nil : patternLine(s, languages: languages)
        }
        guard let second else { return parsed }
        // "1 ring of chorizo (225g)": the weight says how much, so the word for its shape is none of the food.
        if parsed.unitReading == .bareCount, let found = RecipeLineText.groups(#"^(?:ring|roll|slab|hunk|lump|wheel|length|side|rack|wedge|portion|pouch|punnet|nest)(?:e?s)?\s+(?:of\s+)?(\p{L}.{2,})$"#, in: parsed.name), let food = found[1] {
            parsed = ParsedIngredientLine(quantity: parsed.quantity, unit: parsed.unit, name: food, unitReading: parsed.unitReading, states: parsed.states)
        }
        parsed.states.formUnion(RecipeLineFoods.states(in: s))
        let isCount = parsed.unitReading != .stated
        let total = second.isEach && isCount ? second.measure.quantity * parsed.quantity : second.measure.quantity
        guard total.isFinite, total > 0 else { return parsed }
        // "1 banana (140g)", "4 chicken thighs (400g)": so many that weigh that much, so the weight is the amount.
        if isCount, second.isWeight, RecipeUnit.normalized(second.measure.unit)?.dimension == .mass {
            return ParsedIngredientLine(quantity: total, unit: second.measure.unit, name: parsed.name, unitReading: .stated, states: parsed.states)
        }
        parsed.alternate = RecipeLineMeasure(quantity: total, unit: second.measure.unit)
        return parsed
    }

    /// A package that states its size, read as that much of its food ("1 (15 oz) can black beans" is 15 oz,
    /// "2 x 400g tins chopped tomatoes" 800 g). A can's food is canned.
    nonisolated private static func packageLine(_ s: String, languages: InputLanguages) -> ParsedIngredientLine? {
        guard let package = RecipeLineMeasures.package(s) else { return nil }
        let food = RecipeLineFoods.reading(package.food, languages: languages)
        guard food.name.count >= 3 else { return nil }
        return ParsedIngredientLine(
            quantity: package.quantity, unit: package.unit.rawValue, name: food.name, unitReading: .stated,
            states: food.states.union(package.container == .can && RecipeLineFoods.isCannedFood(food.name) ? [.canned] : []))
    }

    /// A food counted by what it grows as, is cut as or comes in ("1 head garlic", "2 celery stalks").
    nonisolated private static func countNounLine(_ s: String, languages: InputLanguages) -> ParsedIngredientLine? {
        guard let counted = RecipeLineMeasures.counted(s) else { return nil }
        let food = RecipeLineFoods.reading(counted.food, languages: languages)
        guard food.name.count >= 3 else { return nil }
        // A scoop of protein is of the powder.
        let name = counted.noun == .scoop && LanguagePack.folded(food.name).hasSuffix("protein") ? food.name + " powder" : food.name
        return ParsedIngredientLine(
            quantity: counted.quantity, unit: counted.noun.rawValue, name: name, unitReading: .countNoun(counted.noun),
            states: food.states.union(counted.noun == .can && RecipeLineFoods.isCannedFood(food.name) ? [.canned] : []))
    }

    /// "2 cups all-purpose flour": an amount, the unit word the pattern knows, the food.
    nonisolated private static func patternLine(_ s: String, languages: InputLanguages) -> ParsedIngredientLine? {
        let units = RecipeLineText.kept("alternatives " + languages.languages.map(\.rawValue).joined(separator: " ")) {
            unitAlternatives(languages: languages).joined(separator: "|")
        }
        let pattern = #"^(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?)\s*(?:("# + units + #")\.?(?=[\s,]|$))?[\s,]*(.+)$"#
        guard let found = RecipeLineText.groups(pattern, in: s), let quantity = found[1].flatMap(parseQuantity),
              let rest = found[3] else { return nil }
        let unitStr = found[2] ?? ""
        let food = RecipeLineFoods.reading(rest, languages: languages)
        // "1 cup" is an amount of nothing, never one of a food called cup.
        guard food.name.count >= 3, let (unit, reading) = resolveUnit(unitStr, languages: languages),
              !(unitStr.isEmpty && RecipeLineSeveral.isUnitWord(food.name.lowercased(), languages: languages)) else { return nil }
        if reading == .bottle, let first = food.name.split(separator: " ").first, bottleNamedFoods.contains(first.lowercased()) {
            // "1 bottle gourd" is one gourd, not a bottle of anything.
            return ParsedIngredientLine(
                quantity: quantity, unit: RecipeUnit.serving.rawValue, name: unitStr + " " + food.name, unitReading: .bareCount)
        }
        if reading == .bareCount || reading == .countWord, let clove = clovesAfterFood(food.name) {
            // "4 garlic cloves" is 4 cloves of garlic, as "4 cloves garlic" is.
            return ParsedIngredientLine(
                quantity: quantity, unit: RecipeUnit.each.rawValue, name: clove, unitReading: .countWord, states: food.states)
        }
        return ParsedIngredientLine(quantity: quantity, unit: unit, name: food.name, unitReading: reading, states: food.states)
    }

    /// "garlic" for "garlic cloves": the count word written after its food. A FROZEN matching input.
    nonisolated private static func clovesAfterFood(_ name: String) -> String? {
        RecipeLineText.groups(#"^(?:(?:fat|big|plump|thick)\s+)?((?:[\p{L}]+\s+)?garlic)\s+cloves?$"#, in: name)?[1] ?? nil
    }

    /// A measure by eye as a line: its count, the measure's own word as the unit (no `RecipeUnit`) and
    /// the food's words cleaned. Nil when no food is named.
    nonisolated static func byEyeLine(_ reading: SubjectiveMeasure.Reading, languages: InputLanguages) -> ParsedIngredientLine? {
        let food = RecipeLineFoods.reading(reading.food, languages: languages)
        var name = food.name
        guard name.count >= 3 else { return nil }
        // A squeeze is of the juice, whichever way the line words it.
        if reading.measure == .squeeze, SubjectiveMeasure.squeezedFruits.contains(LanguagePack.folded(name)) { name += " juice" }
        // A bunch and a sprig are counted, as "3 thyme sprigs" is.
        let noun: RecipeCountNoun? = switch reading.measure {
        case .bunch: .bunch
        case .sprig: .sprig
        default: nil
        }
        return ParsedIngredientLine(
            quantity: reading.count, unit: noun?.rawValue ?? reading.measure.rawValue, name: name,
            unitReading: noun.map { .countNoun($0) } ?? .byEye(reading.measure), states: food.states)
    }

    /// Most centilitres or decilitres read: past it a line states no amount of food (and no whole number of
    /// millilitres can be written of it).
    nonisolated static let maxMetricAmount = 100_000.0

    /// `line` with a decimal comma made a point ("0,5 l") and centilitres and decilitres made millilitres
    /// ("60 cl" is 600 ml), which no unit here names. A thousands comma ("1,000 g") is left alone.
    nonisolated static func metricAmount(_ line: String) -> String {
        let text = RecipeLineText.replacing(#"^(\d+),(\d{1,2})(?!\d)"#, in: line, with: "$1.$2", caseless: false)
        guard let range = RecipeLineText.range(of: #"(?i)^\d+(?:\.\d+)?\s*[cd]l\b"#, in: text, caseless: false),
              let amount = Double(text[range].prefix { $0.isNumber || $0 == "." }), amount <= maxMetricAmount else { return text }
        let milliliters = (amount * (text[range].lowercased().hasSuffix("cl") ? 10 : 100) * 10).rounded() / 10
        let number = milliliters == milliliters.rounded() ? String(Int(milliliters)) : String(milliliters)
        return number + " ml" + text[range.upperBound...]
    }

    /// Foods whose own name opens with "bottle": the word before one is part of the name. FROZEN
    /// English matching inputs, compared lowercased.
    nonisolated static let bottleNamedFoods: Set<String> = ["gourd", "gourds"]

    /// The volume a bottle's size note may state, and the unit it means there: "1 (750 ml) bottle red
    /// wine", "2 (12-ounce) bottles beer". An ounce on a bottle is a fluid ounce. FROZEN English
    /// matching inputs, compared lowercased.
    nonisolated static let bottleSizeUnits: [String: RecipeUnit] = [
        "ml": .milliliter, "milliliter": .milliliter, "milliliters": .milliliter,
        "l": .liter, "liter": .liter, "liters": .liter,
        "oz": .fluidOunce, "ounce": .fluidOunce, "ounces": .fluidOunce, "fl oz": .fluidOunce
    ]

    /// The pattern of a bottle's line with its size: the count, then the size and its unit before or behind the word.
    nonisolated private static let bottlePattern: String = {
        let sizeUnits = bottleSizeUnits.keys.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
            .map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: #"\s+"#) }
            .joined(separator: "|")
        let note = #"\(\s*(\d+(?:\.\d+)?)\s*-?\s*("# + sizeUnits + #")\.?\s*\)"#
        return #"^(\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?)\s*(?:"# + note + #"\s*bottles?|bottles?\s*"# + note + #")(?=[\s,]|$)[\s,]*(.+)$"#
    }()

    /// A bottle line that states its own size, read as that volume: "1 (750 ml) bottle dry red wine"
    /// is 750 ml of red wine and "2 bottles (12 oz) beer" 24 fl oz of beer, as a stated unit. The
    /// line's own size is used before any bottle a catalog row states, so a half bottle is not
    /// counted as a whole one. Nil for every other line, a bottle with no size note included. `s` is
    /// the line with its fractions folded. R2: one anchored match over a line the caller capped.
    nonisolated static func sizedBottleLine(_ s: String, languages: InputLanguages) -> ParsedIngredientLine? {
        guard let groups = RecipeLineText.groups(bottlePattern, in: s), groups.count >= 7,
              let count = groups[1].flatMap(parseQuantity),
              let size = (groups[2] ?? groups[4]).flatMap(Double.init),
              let word = groups[3] ?? groups[5],
              let unit = bottleSizeUnits[word.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")],
              let rest = groups[6] else { return nil }
        let name = cleanFoodName(rest, languages: languages)
        let quantity = count * size
        guard name.count >= 3, quantity.isFinite, quantity > 0 else { return nil }
        return ParsedIngredientLine(quantity: quantity, unit: unit.rawValue, name: name, unitReading: .stated)
    }

    /// `text` with each ``vulgarFractions`` character folded to ASCII — "1½" and "1 ½" both read
    /// "1 1/2", a lone "½" reads "1/2" — and the fraction slash (U+2044, "1⁄2") to "/". One pass over
    /// at most ``maxImportedIngredientLineCharacters`` characters, the cap every page line enters at.
    nonisolated static func foldingVulgarFractions(_ text: String) -> String {
        var folded = ""
        var previous: Character?
        for character in text.prefix(maxImportedIngredientLineCharacters) {
            if let ascii = vulgarFractions[character] {
                if let previous, previous.isASCII, previous.isNumber { folded.append(" ") }
                folded += ascii
            } else {
                folded.append(character == "\u{2044}" ? "/" : character)
            }
            previous = character
        }
        return folded
    }

    /// Whether `text` opens with an amount — any numeral, a Unicode fraction included. Such a line is
    /// a quantity of something, so when it cannot be read it is counted as left out rather than
    /// passed over like "salt to taste".
    nonisolated static func startsWithAmount(_ text: String) -> Bool {
        let trimmed = RecipeAmountRange.droppingApproximateMark(text.trimmingCharacters(in: .whitespacesAndNewlines))
        // "x2 eggs" and ".5 oz" open with an amount too.
        let line = RecipeLineAmounts.leadingMultiple(trimmed).drop { $0 == "." }
        guard let first = line.first else { return false }
        return first.isNumber && !RecipeLineText.isKeycap(first)
    }

    nonisolated private static func parseQuantity(_ text: String) -> Double? {
        let s = text.trimmingCharacters(in: .whitespaces)
        // Mixed number: "1 1/2"
        let parts = s.components(separatedBy: " ")
        if parts.count == 2, let whole = Double(parts[0]), let frac = parseFraction(parts[1]) {
            return whole + frac
        }
        // Pure fraction: "3/4"
        if let frac = parseFraction(s) { return frac }
        // Integer or decimal
        return Double(s)
    }

    nonisolated private static func parseFraction(_ text: String) -> Double? {
        let parts = text.split(separator: "/")
        guard parts.count == 2,
              let num = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let den = Double(parts[1].trimmingCharacters(in: .whitespaces)),
              den != 0 else { return nil }
        return num / den
    }

    /// The unit token a parsed unit word binds, and how it was read: a `RecipeUnit` spelling in
    /// `languages` (after collapsing inner whitespace) is stated; a count word (``countWords`` or an
    /// active pack's) binds "each" as a count; a bottle (``bottleWords``) is a bottle; no word at all
    /// is a bare count ("1 lemon"), tried as "each" and then as one serving. nil for a word the unit pattern matched but neither list reads
    /// — such a line is left out and counted, never read as a bare count (fix round 1, u3-L-U3-3).
    nonisolated private static func resolveUnit(
        _ unitString: String, languages: InputLanguages
    ) -> (String, ParsedIngredientLine.UnitReading)? {
        let word = unitString.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !word.isEmpty else { return (RecipeUnit.serving.rawValue, .bareCount) }
        if let unit = RecipeUnit.normalized(word, languages: languages) { return (unit.rawValue, .stated) }
        let folded = LanguagePack.folded(word)
        if countWords.contains(word) || languages.packs.contains(where: { $0.countWords.contains(folded) }) {
            return (RecipeUnit.each.rawValue, .countWord)
        }
        if bottleWords.contains(word) { return (bottleUnit, .bottle) }
        return nil
    }

    /// The food name a line's text after its amount and unit names (``RecipeLineFoods/reading(_:languages:)``):
    /// no notes, nothing after the comma that ends the food (``foodSegment(of:)``), no preparation at either
    /// end, and no connector of an active pack ("2 tazas de harina" names "harina").
    nonisolated private static func cleanFoodName(_ text: String, languages: InputLanguages) -> String {
        RecipeLineFoods.reading(text, languages: languages).name
    }

    /// The words a table wine may carry between "dry" and "wine" ("dry white wine"). FROZEN English
    /// matching inputs, compared lowercased; "rosé" is written both ways.
    nonisolated static let wineStyleWords: Set<String> = ["red", "white", "rose", "rosé", "sparkling"]

    /// `name` without a leading "dry" or "extra dry" when it names a table wine: "dry wine", or "dry"
    /// then one of ``wineStyleWords`` then "wine" ("dry white wine" and "extra dry white wine" name
    /// "white wine", 2026-11-30). Recipes ask for a dry wine by default and no catalog row says so,
    /// and the catalog's search needs every word, so the commonest wording of all bound nothing — and
    /// a bare "dry wine" bound a dessert wine, the one row with both words.
    ///
    /// Nowhere else: "dry" is the food itself in "dry milk", "dry mustard" and "dry rice". A fortified
    /// wine keeps it too ("dry marsala wine", "dry vermouth", "dry sherry"): there the word chooses
    /// USDA's dry dessert wine over its sweet one (`FoodPlainness.drinkNames`). R2: reads the name's
    /// first four words.
    nonisolated static func droppingDryBeforeWine(_ name: String) -> String {
        let words = name.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true).map { $0.lowercased() }
        let lead = words.first == "extra" ? 1 : 0
        guard words.count >= lead + 2, words[lead] == "dry" else { return name }
        let rest = words.dropFirst(lead + 1)
        let namesWine = rest.first == "wine"
            || (rest.count >= 2 && wineStyleWords.contains(rest[rest.startIndex]) && rest[rest.startIndex + 1] == "wine")
        guard namesWine else { return name }
        // Drops the leading words as written, whatever the spacing between them.
        var remainder = Substring(name)
        for _ in 0...lead {
            remainder = remainder.drop { $0 == " " }.drop { $0 != " " }
        }
        return remainder.trimmingCharacters(in: .whitespaces)
    }

    /// Where a food's name ends and a note on what it suits begins. A FROZEN matching input.
    nonisolated static let suitabilityTail = " suitable for "

    /// Most comma segments of one line looked at for its food (R2).
    nonisolated static let maxFoodSegments = 8

    /// The comma segment of `text` that names the food. That is the first one ("chicken, boneless
    /// skinless" names "chicken"), unless the line opens with a list of descriptors: a leading segment
    /// that holds only words for how a food is cut, kept or sized (`RecipePartLinker.preparationWords`:
    /// never a food, unlike the catalog-name list ``PastedRecipeReader/preparationWords``, which also
    /// holds "chicken", "egg" and "salt") is passed over, and the descriptors that carry on into the
    /// next segment are dropped with it. So "skinless, boneless trout fillet" names "trout fillet",
    /// where the first comma alone made the food "skinless". When every segment is descriptors, the
    /// first one is kept, as before.
    nonisolated static func foodSegment(of text: String) -> String {
        guard let comma = text.range(of: ",") else { return text }
        let first = String(text[text.startIndex..<comma.lowerBound])
        guard holdsOnlyDescriptors(first) else { return first }
        let later = text[comma.upperBound...].split(separator: ",", omittingEmptySubsequences: false)
            .prefix(maxFoodSegments).map { $0.trimmingCharacters(in: .whitespaces) }
        guard let food = later.first(where: { !holdsOnlyDescriptors($0) }) else { return first }
        return droppingLeadingDescriptors(food)
    }

    /// `segment` as lower-case words, letters only.
    nonisolated private static func descriptorWords(_ segment: String) -> [String] {
        LanguagePack.folded(segment).split { !$0.isLetter }.map(String.init)
    }

    /// Whether `segment` has words and every one is a descriptor.
    nonisolated static func holdsOnlyDescriptors(_ segment: String) -> Bool {
        let words = descriptorWords(segment)
        return !words.isEmpty && words.allSatisfy(isDescriptor)
    }

    /// Words for a food's kind that a list of descriptors may open with ("low-fat, unsweetened almond
    /// milk"), beside `RecipePartLinker.preparationWords`. FROZEN English matching inputs, compared folded.
    nonisolated static let kindDescriptors: Set<String> = [
        "full", "fat", "low", "reduced", "unsweetened", "unsalted", "peeled", "deveined", "pitted", "trimmed", "thick", "thin", "cut", "bone", "skin", "in", "on",
        "free", "range", "organic", "seedless", "halved", "cubed", "drained", "rinsed", "cooled", "toasted", "and", "quartered", "thawed"
    ]

    /// Whether one folded word describes a food without naming it.
    nonisolated private static func isDescriptor(_ word: String) -> Bool {
        RecipePartLinker.preparationWords.contains(word) || kindDescriptors.contains(word)
    }

    /// `segment` without the descriptor words it opens with ("boneless trout fillet" reads "trout
    /// fillet"). The caller has checked that a word that is not a descriptor follows.
    nonisolated static func droppingLeadingDescriptors(_ segment: String) -> String {
        var rest = Substring(segment)
        // R2: a line holds a handful of descriptors at most.
        for _ in 0..<maxFoodSegments {
            let word = rest.prefix { $0.isLetter }
            let after = rest.dropFirst(word.count)
            guard !word.isEmpty, after.first == " ", isDescriptor(LanguagePack.folded(String(word))) else { break }
            rest = after.drop { $0 == " " }
        }
        return String(rest)
    }

    // MARK: - Shared text helpers

    private static func briefSummary(from text: String, maxLength: Int = 280) -> String {
        guard text.count > maxLength else { return text }
        let prefix = String(text.prefix(maxLength))
        for sep in [". ", "! ", "? "] {
            if let range = prefix.range(of: sep, options: .backwards) {
                return String(prefix[...range.lowerBound]) + "."
            }
        }
        if let range = prefix.range(of: " ", options: .backwards) {
            return String(prefix[..<range.lowerBound]) + "…"
        }
        return prefix + "…"
    }

    nonisolated static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }

    nonisolated static func stringArrayValue(_ value: Any?) -> [String] {
        if let strings = value as? [String] {
            return strings
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                // R3: one page-controlled ingredient line is otherwise bounded only by the 3 MB HTML cap.
                .map { String($0.prefix(RecipeWebImporter.maxImportedIngredientLineCharacters)) }
        }
        if let string = stringValue(value) {
            return [string]
        }
        return []
    }

    /// Max JSON-LD nodes examined while flattening one `recipeInstructions` value (R1/R2/R3: the
    /// value comes from an arbitrary page, so both the walk and the result need visible bounds).
    nonisolated private static let maxInstructionNodeVisits = 4_000

    /// Ingredient lines kept from one imported page (R3: page-controlled input). No real recipe
    /// approaches 100 lines, and each kept line costs one catalog search during a user-visible import.
    /// Deliberately EQUAL to the wire cap: a web-imported recipe can be shared over the mesh, and every
    /// import path keeps exactly that many lines (`FernletStore.RecipeImportLimits`).
    nonisolated public static let maxImportedIngredients = SharedRecipeLimits.maxIngredients

    /// Ordered steps kept from one imported page (R3: page-controlled input). A real recipe is far
    /// below this; the cap exists because these steps are persisted and then serialised into the
    /// app-group file a cold-launched Live Activity intent must decode on every Lock Screen tap.
    nonisolated public static let maxImportedSteps = 200

    /// Largest serving count believed from a page's `recipeYield` (R3/R5: page-controlled). Matches
    /// `FernletStore.RecipeImportLimits.maxServings`, the cap the mesh/paste paths already enforce.
    nonisolated public static let maxImportedServings = 100

    /// Longest recipe NAME kept from an imported page (R3: page-controlled input). Deliberately
    /// EQUAL to the wire cap, not larger: a web-imported recipe can be shared over the mesh, and a
    /// name this importer kept but `SharedSavedRecipePayload.init(from:)` rejects would mean Fernlet
    /// emitting a share Fernlet refuses.
    nonisolated public static let maxImportedNameCharacters = SharedRecipeLimits.maxNameCharacters

    /// Longest single ingredient LINE kept from an imported page (R3: page-controlled input).
    nonisolated public static let maxImportedIngredientLineCharacters = 300

    /// Longest single STEP text kept from an imported page (R3: page-controlled input; the steps are
    /// persisted and then serialised into the app-group file a cold Live Activity intent decodes).
    nonisolated public static let maxImportedStepTextCharacters = 2_000

    // Page strings are TRUNCATED here, not rejected: unlike a peer's wire payload, page text carries
    // no authorship contract, and failing a whole import over one long step is bad UX.

    private static func instructionsText(from value: Any?) -> String {
        instructionTexts(from: value).joined(separator: " ")
    }

    /// Flattens any `recipeInstructions` shape to its text, in order, with a node budget.
    ///
    /// The bounded, iterative replacement for the old mutually-recursive `instructionText` overload
    /// pair (R1) — depth used to follow page-controlled `itemListElement` nesting. Joining the flat
    /// leaf sequence with a single space is what the nested joins produced, because every level used
    /// the same separator and an empty subtree contributed nothing. The one ordering detail kept from
    /// the old dictionary overload: `text`/`name` win over `itemListElement`.
    nonisolated private static func instructionTexts(from value: Any?) -> [String] {
        var out: [String] = []
        var work: [Any] = value.map { [$0] } ?? []
        var budget = maxInstructionNodeVisits
        while let node = work.popLast(), budget > 0 {
            budget -= 1
            if let string = stringValue(node) { out.append(string); continue }
            if let array = node as? [Any] {
                work.append(contentsOf: array.reversed())      // reversed → original order
                continue
            }
            if let dictionary = node as? [String: Any] {
                if let text = stringValue(dictionary["text"]) ?? stringValue(dictionary["name"]) {
                    out.append(text)
                    continue
                }
                if let itemList = dictionary["itemListElement"], !(itemList is NSNull) {
                    work.append(itemList)
                }
            }
        }
        return out
    }

    /// F5: parse `recipeInstructions` into ORDERED steps rather than flattening them (which
    /// `instructionsText` does for the `briefSummary`). Preserves step order and section order:
    /// - a plain string array → one step per element, in order;
    /// - an array of `HowToStep` dictionaries → one step each (`text`, falling back to `name`);
    /// - `HowToSection` dictionaries (those with `itemListElement`) → their sub-steps flattened in
    ///   place, so sections concatenate section-by-section in order;
    /// - a single string, or a list of one → its lines, or its instructions when it is one paragraph
    ///   (`RecipeMethodSteps`, 2026-12-03).
    /// Each step's method, time and heat (2026-11-30) are read from its words in code
    /// (`RecipeStepReader.filled`), the words kept as written; the page's own JSON-LD timing is not
    /// used. Blank steps are dropped. The walk is purely shape-based.
    /// The result is capped at ``maxImportedSteps`` and the walk at `maxInstructionNodeVisits`.
    /// Public so `RecipeStepsTests` can drive it directly (plain `import AIProviders`, matching the other
    /// importer tests) — it needs no network fetch or `FoodCatalog`, unlike the full import path.
    public nonisolated static func orderedSteps(from value: Any?) -> [RecipeStep] {
        RecipeStepReader.filled(wholeMethod(value) ?? plainOrderedSteps(from: value))
    }

    /// A method the page gives as one text, cut into its steps; nil when it gives several.
    private nonisolated static func wholeMethod(_ value: Any?) -> [RecipeStep]? {
        let only = (value as? [Any]).flatMap { $0.count == 1 ? $0.first : nil } ?? value
        let item = only as? [String: Any]
        guard let text = stringValue(only) ?? (item?["itemListElement"] == nil ? stringValue(item?["text"]) : nil) else { return nil }
        return RecipeMethodSteps.steps(ofWhole: text).map { RecipeStep(text: String($0.prefix(maxImportedStepTextCharacters))) }
    }

    /// The walk behind ``orderedSteps(from:)``: the steps in order, as text only, before any is read.
    private nonisolated static func plainOrderedSteps(from value: Any?) -> [RecipeStep] {
        // A bounded pre-order worklist rather than recursion (R1) — the value is page-controlled, so
        // stack depth must not follow it — and capped at `maxImportedSteps` (R3).
        var out: [RecipeStep] = []
        var work: [Any] = value.map { [$0] } ?? []
        var budget = maxInstructionNodeVisits
        while let node = work.popLast(), budget > 0, out.count < maxImportedSteps {
            budget -= 1
            if let string = stringValue(node) {
                out.append(RecipeStep(text: String(string.prefix(maxImportedStepTextCharacters))))
                continue
            }
            if let values = node as? [Any] {
                work.append(contentsOf: values.reversed())     // reversed → original order
                continue
            }
            guard let dictionary = node as? [String: Any] else { continue }
            // HowToSection: flatten its ordered sub-steps (never surface the section name as a step).
            // schema.org permits `itemListElement` to be either an array OR a single object, so push
            // the raw value rather than only matching `[Any]` — a single-object section would
            // otherwise fall through to the text/name branch and emit the SECTION NAME as the step
            // (dropping every real sub-step). An empty result drops the section, matching the array path.
            if let itemList = dictionary["itemListElement"], !(itemList is NSNull) {
                work.append(itemList)
                continue
            }
            // HowToStep: prefer `text`, fall back to `name`.
            if let text = stringValue(dictionary["text"]) ?? stringValue(dictionary["name"]) {
                out.append(RecipeStep(text: String(text.prefix(maxImportedStepTextCharacters))))
            }
        }
        return out
    }

    /// This importer's entity-decoding policy: numeric character references (`&#8217;`, `&#x2019;`)
    /// ARE decoded, then the named entities.
    ///
    /// The machinery is shared with the product importer, but the policy is not — that importer
    /// decodes named entities only, and the difference is real (it changes what an href or a JSON-LD
    /// blob looks like after decoding), so `WebScrapingKit` takes it as a required parameter rather
    /// than guessing. Kept as a one-line shim so this file states its policy in exactly one place.
    /// `nonisolated` (pure) so the nonisolated image-extraction helpers can apply the same policy.
    nonisolated static func htmlDecoded(_ text: String) -> String {
        HTMLScraper.htmlDecoded(text, decodingNumericEntities: true)
    }
}

#if canImport(FoundationModels)
/// The `@Generable` response schema for AI recipe extraction: a name, raw ingredient lines, and a
/// short method summary — no numbers, per the prompt's instructions.
///
/// ``importedRecipe(sourceURL:catalog:)`` validates and converts the raw response; the model never
/// supplies macros, so nutrition is always USDA-estimated in code at one serving.
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
struct ExtractedRecipe {
    var name: String
    var ingredients: [String]
    var summary: String

    /// Trims and validates the response — a blank name or zero ingredients throws
    /// ``RecipeWebImportError/incompleteRecipe`` — then builds the ``ImportedRecipe`` with
    /// USDA-estimated macros at `servings: 1`.
    func importedRecipe(sourceURL: URL, catalog: FoodCatalog) throws -> ImportedRecipe {
        let trimmedName = String(name.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(RecipeWebImporter.maxImportedNameCharacters))
        // Same R3 cap as the JSON-LD path: the model's ingredient list is derived from page content.
        let trimmedIngredients = ingredients
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(RecipeWebImporter.maxImportedIngredients)
            .map { String($0.prefix(RecipeWebImporter.maxImportedIngredientLineCharacters)) }
        let trimmedSummary = summary.trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmedName.isEmpty == false, trimmedIngredients.isEmpty == false else {
            throw RecipeWebImportError.incompleteRecipe
        }

        guard let estimate = RecipeWebImporter.ingredientEstimate(
            trimmedIngredients, servings: 1, catalog: catalog
        ) else { throw RecipeWebImportError.incompleteRecipe }

        return ImportedRecipe(
            sourceURL: sourceURL,
            name: trimmedName,
            ingredients: trimmedIngredients,
            summary: trimmedSummary.isEmpty ? "Imported with on-device extraction." : trimmedSummary,
            servings: 1,
            protein: estimate.protein,
            carbs: estimate.carbs,
            fat: estimate.fat,
            alcohol: estimate.alcohol,
            uncountedIngredientCount: estimate.uncountedLines,
            estimatedIngredientCount: estimate.estimatedLines
        )
    }
}
#endif
