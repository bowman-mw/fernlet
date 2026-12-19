// SharedRecipePageReader.swift
// AIProviders
//
// Share a recipe into Fernlet (owner picks 2026-11-30, page 3kerpkvoRf3afc3JduyaU8): a page shared
// from Safari or another app opens the recipe editor pre-filled, the way pasted recipe text does
// (``PastedRecipeReader``), instead of saving straight into the book. This reader turns what the
// share carried into the same ``PastedRecipeDraft``:
//
// 1. The page's own recipe data (schema.org JSON-LD) when it has some: name, servings, ingredient
//    lines and steps exactly as the page states them, read in code with no model call. Each line is
//    split into amount, unit and food by the web importer's own line parser, so it binds to a catalog
//    food just as a pasted line does, and the person can fix every row (owner pick 2).
// 2. Otherwise the page's visible text, line by line, cut to the part around its ingredients heading,
//    through the pasted-recipe reader (the on-device model when AI is on, else line by line), which is told
//    it is a page's, so its menu, buttons and comments join nothing (2026-12-12).
//
// The page's own per-serving nutrition, when it states some, comes back as a ``SharedPageLabel`` to
// show BESIDE Fernlet's totals; it never replaces them (owner pick 3). A video caption that states
// its creator's numbers ("688 calories … 63g P") is read the same way by ``statedLabel(in:)``.

import Foundation
import AIContext
import FernletDomainModel
import FoodCatalog
import WebScrapingKit

/// The nutrition a shared page or caption states for itself, as whole numbers, shown beside the totals
/// Fernlet works out from the matched ingredients (owner pick 3). Never used as the recipe's nutrition.
public nonisolated struct SharedPageLabel: Equatable, Sendable {
    /// Where the figures came from, which decides how the review words them.
    public enum Origin: Equatable, Sendable {
        /// A page's schema.org `nutrition` block: per serving by definition.
        case page
        /// Numbers found in a caption's text: the caption may or may not say per what.
        case caption
    }

    /// Calories, or nil when not stated.
    public var calories: Int?
    /// Grams of protein, or nil when not stated.
    public var protein: Int?
    /// Where the figures came from.
    public var origin: Origin

    public init(calories: Int?, protein: Int?, origin: Origin) {
        self.calories = calories
        self.protein = protein
        self.origin = origin
    }

    /// Whether neither figure is stated.
    public var isEmpty: Bool { calories == nil && protein == nil }
}

/// What a shared page reads as: the editor draft, the page's own nutrition if it states some, and its
/// main picture's address (never fetched here).
public nonisolated struct SharedPageRecipe: Equatable, Sendable {
    /// The draft the editor opens with.
    public var draft: PastedRecipeDraft
    /// The page's own nutrition, shown beside Fernlet's totals; nil when the page states none.
    public var label: SharedPageLabel?
    /// The page's main food picture (JSON-LD `image`, else `og:image`), or nil.
    public var imageURL: URL?

    public init(draft: PastedRecipeDraft, label: SharedPageLabel?, imageURL: URL?) {
        self.draft = draft
        self.label = label
        self.imageURL = imageURL
    }
}

/// Reads a shared page into an editor draft. See the file header.
public enum SharedRecipePageReader {
    /// Most JSON-LD blocks examined on one page (R2/R3: page-controlled input).
    nonisolated public static let maxScripts = 32
    /// Most characters of one JSON-LD block parsed (R3): a recipe's block is a few KB.
    nonisolated public static let maxScriptCharacters = 512 * 1024
    /// Most "ingredient" headings looked at while finding the recipe in a long page's text (R2).
    nonisolated static let maxHeadingHits = 64
    /// The heading a recipe's ingredient list opens with ("Ingredients", "Ingredientes"): a FROZEN
    /// matching input, never display copy.
    nonisolated public static let ingredientHeading = "ingredient"
    /// The heading a product's label opens with ("Nutrition Facts", "Información nutricional"): a
    /// FROZEN matching input, never display copy.
    nonisolated public static let nutritionHeading = "nutri"
    /// How much text before the ingredients heading the window keeps, for the recipe's name and servings.
    nonisolated static let windowLeadCharacters = 400
    /// How far after a heading an amount must appear for the heading to count as the recipe's.
    nonisolated static let headingAmountReach = 300
    /// Largest stated calories or protein kept (R5): anything above is not a serving's figure.
    nonisolated static let maxStatedFigure = 20_000

    // MARK: - The page's own recipe data

    /// The first schema.org `Recipe` among `scripts` (JSON-LD blocks) as an editor draft, or nil when
    /// none has an ingredient line. No model call and no catalog search.
    nonisolated public static func structuredRecipe(fromJSONLD scripts: [String], sourceURL: URL?) -> SharedPageRecipe? {
        for raw in scripts.prefix(maxScripts) where raw.utf8.count <= maxScriptCharacters {
            guard let data = RecipeWebImporter.htmlDecoded(raw).data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let recipe = JSONLDScraper.object(ofType: "Recipe", in: object),
                  let read = structuredRecipe(from: recipe, sourceURL: sourceURL) else { continue }
            return read
        }
        return nil
    }

    /// Most `Recipe` objects read from one page (R2), repeats included.
    nonisolated static let maxPageRecipes = 20
    /// The share of a recipe's lines another's must hold for the two to be one recipe stated twice.
    nonisolated static let repeatedLineShare = 0.5

    /// A page's separate recipes, in its order, when its data states two or more (owner, 2026-12-02);
    /// empty otherwise, and the page is read as its first recipe (``structuredRecipe(fromJSONLD:sourceURL:)``).
    ///
    /// A recipe counts when it has a name, ingredients and steps of its own. One stated twice (the same
    /// name, or half its lines in common, as two plug-ins on one page do) counts once. When a line of
    /// one uses another, they are a dish and its sauce, not separate recipes.
    nonisolated public static func structuredRecipes(fromJSONLD scripts: [String], sourceURL: URL?) -> [SharedPageRecipe] {
        var kept: [SharedPageRecipe] = []
        for raw in scripts.prefix(maxScripts) where raw.utf8.count <= maxScriptCharacters {
            guard let data = RecipeWebImporter.htmlDecoded(raw).data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) else { continue }
            for recipe in JSONLDScraper.objects(ofType: "Recipe", in: object, limit: maxPageRecipes) {
                guard kept.count < maxPageRecipes, let read = structuredRecipe(from: recipe, sourceURL: sourceURL),
                      !read.draft.name.isEmpty, !read.draft.steps.isEmpty,
                      !kept.contains(where: { isSameRecipe($0.draft, read.draft) }) else { continue }
                kept.append(read)
            }
        }
        guard kept.count >= 2, !RecipeDishSplitter.usesOneAnother(kept.map(\.draft)) else { return [] }
        return kept
    }

    /// Whether two drafts of one page are the same recipe stated twice.
    nonisolated static func isSameRecipe(_ first: PastedRecipeDraft, _ second: PastedRecipeDraft) -> Bool {
        if LanguagePack.folded(first.name) == LanguagePack.folded(second.name) { return true }
        let lines = Set(first.ingredients.map { LanguagePack.folded($0.original) })
        let others = Set(second.ingredients.map { LanguagePack.folded($0.original) })
        let smaller = min(lines.count, others.count)
        return smaller > 0 && Double(lines.intersection(others).count) >= repeatedLineShare * Double(smaller)
    }

    /// The separate recipes of a page Fernlet fetched itself (``structuredRecipes(fromJSONLD:sourceURL:)``),
    /// scanned off the main actor (M10).
    public static func structuredRecipes(fetchedHTML html: String, sourceURL: URL) async -> [SharedPageRecipe] {
        await Task.detached(priority: .userInitiated) {
            structuredRecipes(fromJSONLD: JSONLDScraper.scriptContents(from: html), sourceURL: sourceURL)
        }.value
    }

    /// One `Recipe` object as a draft: its lines parsed in code, its steps in order, its servings from
    /// `recipeYield`, its nutrition block as the label. Nil without an ingredient line.
    nonisolated static func structuredRecipe(from recipe: [String: Any], sourceURL: URL?) -> SharedPageRecipe? {
        let lines = RecipeWebImporter.stringArrayValue(recipe["recipeIngredient"])
            .prefix(RecipeWebImporter.maxImportedIngredients)
            .flatMap { ingredientLines($0) }
            .prefix(RecipeWebImporter.maxImportedIngredients)
        guard !lines.isEmpty else { return nil }
        let name = RecipeWebImporter.stringValue(recipe["name"])
            .map { String($0.prefix(RecipeWebImporter.maxImportedNameCharacters)) } ?? ""
        let steps = RecipeWebImporter.orderedSteps(from: recipe["recipeInstructions"])
            .prefix(RecipeWebImporter.maxImportedSteps)
            .map(\.text)
        let draft = PastedRecipeDraft(
            name: name, servings: RecipeWebImporter.parseServings(from: recipe["recipeYield"]),
            ingredients: Array(lines), steps: Array(steps), reader: .pageData)
        let image = sourceURL.flatMap { RecipeWebImporter.imageURLValue(recipe["image"], relativeTo: $0) }
        return SharedPageRecipe(draft: draft, label: pageLabel(from: recipe), imageURL: image)
    }

    /// A page ingredient line as the foods it names ("salt and pepper", "1 tsp each cumin and paprika"), each a
    /// line of its own (``RecipeLineSeveral``), as every other reader gives them (2026-12-03).
    nonisolated static func ingredientLines(_ text: String, languages: InputLanguages = .current) -> [PastedIngredientLine] {
        let line = PastedRecipeReader.amountFirst(PastedRecipeReader.strippedBullet(RecipeLineText.line(text)), languages: languages, isIngredient: true)
        let shares = RecipeLineSeveral.shares(of: line, languages: languages)
        guard shares.count >= 2 else { return [ingredientLine(text, languages: languages)] }
        return shares.map { share in
            PastedRecipeReader.ingredientLine(share, inList: true, languages: languages) ?? ingredientLine(share, languages: languages)
        }
    }

    /// A saved web recipe's lines read as a shared page's are: amount, unit and food, in code.
    nonisolated public static func ingredientLines(_ lines: [String]) -> [PastedIngredientLine] {
        lines.prefix(RecipeWebImporter.maxImportedIngredients).map { ingredientLine($0) }
    }

    /// One page ingredient line split into amount, unit and food by the web importer's parser; a line
    /// with no amount ("salt to taste") keeps its food words and binds nothing until a food is picked.
    nonisolated static func ingredientLine(_ text: String, languages: InputLanguages = .current) -> PastedIngredientLine {
        let line = PastedRecipeReader.amountFirst(
            String(PastedRecipeReader.strippedBullet(RecipeLineText.line(text)).prefix(RecipeWebImporter.maxImportedIngredientLineCharacters)),
            languages: languages, isIngredient: true)
        if let parsed = RecipeWebImporter.parseIngredientLine(line, languages: languages) {
            var read = PastedIngredientLine(original: line, quantity: parsed.quantity, unit: parsed.unit, food: parsed.name)
            read.isDoubted = PastedRecipeReader.isMoreOrLess(line)
            return read
        }
        return PastedIngredientLine(original: line, quantity: nil, unit: nil, food: PastedRecipeReader.unamountedFood(line))
    }

    /// The `nutrition` block's calories and protein, or nil when it states neither.
    nonisolated static func pageLabel(from recipe: [String: Any]) -> SharedPageLabel? {
        guard let nutrition = RecipeWebImporter.nutritionDictionary(from: recipe["nutrition"]) else { return nil }
        let label = SharedPageLabel(
            calories: statedFigure(nutrition["calories"]),
            protein: statedFigure(nutrition["proteinContent"]),
            origin: .page)
        return label.isEmpty ? nil : label
    }

    /// A page figure ("420 kcal", 31, "31 g") as a whole number, or nil when absent or implausible.
    nonisolated static func statedFigure(_ value: Any?) -> Int? {
        guard let number = RecipeWebImporter.nutritionDoubleValue(value),
              number <= Double(maxStatedFigure) else { return nil }
        return Int(exactly: number.rounded())
    }

    // MARK: - Page text

    /// The part of a long page's text most likely to hold the recipe, at most `limit` characters: from a
    /// little before the last `heading` ("ingredient…" by default) that an amount follows, else the
    /// text's start.
    ///
    /// Recipe pages often put a long story before the recipe card, and the pasted-recipe reader reads only
    /// ``PastedRecipeReader/maxPastedCharacters``, so reading from the top would miss the recipe. The
    /// link importer cuts a page to the same window before the model reads it (``RecipeWebImporter``,
    /// `ai-provider-call#1`), and the app's product importer passes ``nutritionHeading`` to find a
    /// product's label. `heading` is a frozen matching input, compared case-insensitively.
    nonisolated public static func recipeWindow(
        of text: String, limit: Int = PastedRecipeReader.maxPastedCharacters, heading: String = ingredientHeading
    ) -> String {
        guard text.count > limit, limit > 0 else { return String(text.prefix(max(0, limit))) }
        // The default heading also stands for the other languages' own ("Zutaten"): the ones that don't
        // already hold it.
        let headings = heading == ingredientHeading ? [heading] + otherIngredientHeadings : [heading]
        // R2: a fixed list of headings, each searched a bounded number of times.
        let anchor = headings.compactMap { lastHeading($0, in: text) }.max()
        guard let anchor else { return String(text.prefix(limit)) }
        let start = text.index(anchor, offsetBy: -windowLeadCharacters, limitedBy: text.startIndex) ?? text.startIndex
        return String(text[start...].prefix(limit))
    }

    /// Ingredient headings of the languages recipes arrive in that don't hold ``ingredientHeading``. FROZEN
    /// matching inputs (`RecipeSourceWords`).
    nonisolated static let otherIngredientHeadings: [String] = RecipeSourceWords.all.flatMap(\.ingredientHeadings)
        .filter { !$0.contains(ingredientHeading) }

    /// Where the last `heading` that an amount follows stands, or nil.
    nonisolated private static func lastHeading(_ heading: String, in text: String) -> String.Index? {
        var anchor: String.Index?
        var searchRange = text.startIndex..<text.endIndex
        for _ in 0..<maxHeadingHits {
            guard let hit = text.range(of: heading, options: [.caseInsensitive, .diacriticInsensitive], range: searchRange) else { break }
            if amountFollows(in: text, from: hit.upperBound) { anchor = hit.lowerBound }
            searchRange = hit.upperBound..<text.endIndex
        }
        return anchor
    }

    /// Whether a digit or a fraction character appears within ``headingAmountReach`` characters of `index`.
    nonisolated static func amountFollows(in text: String, from index: String.Index) -> Bool {
        text[index...].prefix(headingAmountReach).contains { $0.isNumber }
    }

    // MARK: - A caption's own numbers

    /// Calories and protein a caption states for itself ("688 Calories", "63gP", "45 g protein"), or nil
    /// when it states neither. The first figure of each kind wins.
    nonisolated public static func statedLabel(in text: String) -> SharedPageLabel? {
        let calories = firstNumber(in: text, matching: #"(\d{2,5})\s*(?:kcal|calories|cals?)\b"#)
        let protein = firstNumber(in: text, matching: #"(\d{1,4})\s*g\s*(?:of\s+)?(?:protein\b|p\b)"#)
        let label = SharedPageLabel(calories: calories, protein: protein, origin: .caption)
        return label.isEmpty ? nil : label
    }

    /// The first capture of `pattern` (case-insensitive) in `text` as a plausible whole number.
    nonisolated static func firstNumber(in text: String, matching pattern: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let bounded = String(text.prefix(PastedRecipeReader.maxPastedCharacters))
        guard let match = regex.firstMatch(in: bounded, range: NSRange(bounded.startIndex..<bounded.endIndex, in: bounded)),
              let range = Range(match.range(at: 1), in: bounded),
              let number = Int(bounded[range]), number <= maxStatedFigure else { return nil }
        return number
    }

    // MARK: - Reading

    /// Reads what Safari handed over: the page's JSON-LD blocks first, else its visible text through the
    /// pasted-recipe reader. Nil when neither yields an ingredient line. `title` is the page's own, for its recipe's name.
    public static func read(
        jsonLD: [String], pageText: String, title: String? = nil, sourceURL: URL?, aiEnabled: Bool, gate: FernletAIGate,
        promptLanguage: AIPromptLanguage = .english, translation: RecipeTextTranslation? = nil
    ) async -> SharedPageRecipe? {
        if let structured = structuredRecipe(fromJSONLD: jsonLD, sourceURL: sourceURL) {
            return await translated(structured, by: translation)
        }
        // Joined before the cut: blank lines between the pieces of an amount count against the window too.
        let window = recipeWindow(of: RecipeSplitAmounts.joined(pageText, languages: .current, isPage: true))
        let outcome = await translation?.text(window) ?? .notNeeded
        var text = window, language = promptLanguage
        if case .translated(let translated) = outcome { (text, language) = (translated.english, .english) }
        guard var draft = await PastedRecipeReader.read(
            text, aiEnabled: aiEnabled, gate: gate, promptLanguage: language, isPage: true, pageTitle: title) else { return nil }
        switch outcome {
        case .translated(let translated): draft = translated.applied(to: draft)
        case .unavailable(let plan, let reason): draft.translation = .unavailable(plan, reason)
        case .notNeeded: break
        }
        return SharedPageRecipe(draft: draft, label: nil, imageURL: nil)
    }

    /// `recipe`, a page's own data, translated when it is in another language than the app's.
    public static func translated(_ recipe: SharedPageRecipe, by translation: RecipeTextTranslation?) async -> SharedPageRecipe {
        var read = recipe
        switch await translation?.draft(recipe.draft) ?? .notNeeded {
        case .translated(let draft): read.draft = draft
        case .unavailable(let plan, let reason): read.draft.translation = .unavailable(plan, reason)
        case .notNeeded: break
        }
        return read
    }

    /// The title a page gives itself: its `og:title`, else its `<title>`, which may hold the site's name too. Nil without one.
    nonisolated static func pageTitle(in html: String) -> String? {
        let source = String(html.prefix(HTMLScraper.maxTextExtractionCharacters))
        let title = HTMLScraper.metaContent(named: "og:title", in: source)
            ?? HTMLScraper.firstMatchLastCapture(in: source, pattern: #"(?is)<title\b[^>]*>([^<]*)</title>"#)
        return title.map { RecipeLineText.line(HTMLScraper.htmlDecoded($0, decodingNumericEntities: true)) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Reads a page Fernlet fetched itself (a link shared from an app other than Safari). The JSON-LD
    /// scan and text cleaning run off the main actor (M10: up to 3 MB of page-controlled markup). The text
    /// keeps the page's lines, as the text Safari hands over does: on one long line a button read as a part
    /// of the ingredient behind it.
    public static func read(
        fetchedHTML html: String, sourceURL: URL, aiEnabled: Bool, gate: FernletAIGate,
        promptLanguage: AIPromptLanguage = .english, translation: RecipeTextTranslation? = nil
    ) async -> SharedPageRecipe? {
        let scripts = await Task.detached(priority: .userInitiated) { JSONLDScraper.scriptContents(from: html) }.value
        if Task.isCancelled { return nil }
        let text = await Task.detached(priority: .userInitiated) {
            HTMLScraper.cleanedBodyText(from: html, decodingNumericEntities: true, characterLimit: 60_000, keepingLines: true)
        }.value ?? ""
        let title = await Task.detached(priority: .userInitiated) { pageTitle(in: html) }.value
        guard var read = await read(
            jsonLD: scripts, pageText: text, title: title, sourceURL: sourceURL, aiEnabled: aiEnabled, gate: gate,
            promptLanguage: promptLanguage, translation: translation) else { return nil }
        if read.imageURL == nil { read.imageURL = RecipeWebImporter.extractedImageURL(from: html, sourceURL: sourceURL) }
        return read
    }

    /// Fetches a shared link's page under the web importer's guards: public HTTPS only (SSRF check on the
    /// link and every redirect), HTML only, 3 MB cap, over `EphemeralWebSession` (no cookies, cache or
    /// credentials; Docs/No-Tracking-Wall.md §2a).
    public static func fetchPage(_ url: URL) async throws -> String {
        guard RecipeWebImporter.isSafePublicHTTPSURL(url) else { throw RecipeWebImportError.invalidURL }
        return try await RecipeWebImporter.fetchHTML(from: url)
    }
}
