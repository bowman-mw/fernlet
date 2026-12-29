// RecipePartsReader.swift
// AIProviders
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 2). A creator's carousel
// spreads one dish over several slides: a sauce on one, a herb oil on the next, a slide of steps, the
// plate itself. The same shape arrives as text when a caption has part headings: "For the sauce:",
// a name in decoration marks ("~sauce~"), a bare line that repeats the dish's own name, or a name with no
// colon that something confirms (`RecipeBareHeadings`, which gives it its colon before this reader asks).
// This reader turns either into a ``RecipePartsReading``: the parts, the links between a line and the
// earlier part it uses, and the pictures that held no recipe text.
//
// - ``RecipeTextBlock`` is one picture's lines (from ``PictureRecipeText``) or one headed group of a
//   text (from ``RecipePartsReader/blocks(fromText:languages:)``).
// - ``RecipePartsReader/read(blocks:aiEnabled:gate:promptLanguage:languages:progress:)`` reads each
//   block on its own through ``PastedRecipeReader`` (the on-device model when AI is on, else line by
//   line), so its 4,000-character cut applies per block and everything works with the model off.
//   A block with steps but no ingredients joins the part before it, and the steps of a text's last part
//   that tell the whole dish are the dish's. A picture of tips is the notes of the part before it, one that
//   states the servings gives the dish's, and a cover's one line names a first part with no name of its own;
//   any other picture with no recipe text is reported as a candidate for the dish's photo.
// - The links are proposed in code (`RecipePartLinker`), and the roles follow from them: a part some
//   later line uses is its own recipe, everything else is the dish. When AI is on, one more on-device
//   call is asked about the lines those rules left unlinked (`RecipePartHelperLinks`): code checks
//   each answer and adds it as an unsure link.
//
// The ingredient lines themselves are always read by the pasted-recipe reader and the web importer's
// line parser. What this file adds is the shape around them: which line is a part's title, which lines
// are steps, what a part says it makes.

import Foundation
import AIContext
import FernletDomainModel

/// One picture's lines, or one headed group of a text: what the parts reader reads as one part.
public nonisolated struct RecipeTextBlock: Equatable, Sendable {
    /// The block's lines in reading order, without its heading.
    public var lines: [String]
    /// The picture the lines were read from (an index into the shared pictures), or nil for text.
    public var pictureIndex: Int?
    /// The block's title when its source states one: a text's part heading ("For the sauce:" gives
    /// "Sauce"), or a picture's clearly larger first line. Nil otherwise; the reader then takes the
    /// block's first short line with no amount.
    public var heading: String?
    /// Whether the lines are about the whole dish, not one part: a caption's opening lines (its name,
    /// servings, description) and the steps after its steps heading. Such a block with no ingredient
    /// names and ends the dish instead of becoming, or joining, a part.
    public var isDishText: Bool

    public init(lines: [String], pictureIndex: Int? = nil, heading: String? = nil, isDishText: Bool = false) {
        self.lines = lines
        self.pictureIndex = pictureIndex
        self.heading = heading
        self.isDishText = isDishText
    }

    /// The block for one picture's reading.
    public init(picture: PictureRecipeLines, pictureIndex: Int) {
        // A slide that opens on "Ingredients" set large has no title of its own (2026-12-03).
        let title = picture.title.flatMap { RecipeSectionHeadings.reading(of: $0) == nil ? RecipePartsReader.partTitle($0) : nil }
        self.init(
            lines: title == nil ? picture.lines : Array(picture.lines.dropFirst()),
            pictureIndex: pictureIndex, heading: title)
    }
}

/// Reads several pictures' lines, or a text with part headings, into recipe parts. See the file header.
public enum RecipePartsReader {
    /// Most blocks read (R2/R3): one per shared picture, the share's own limit.
    nonisolated public static let maxBlocks = 20
    /// Most lines read from one block (R2).
    nonisolated static let maxBlockLines = 200
    /// How many of a block's first lines may be its title.
    nonisolated static let maxTitleScan = 3
    /// Most words in a title or a part heading.
    nonisolated static let maxTitleWords = 8
    /// Fewest amount-less lines that make a block a list of ingredients (a garnish slide) rather than
    /// a cover with a subtitle.
    nonisolated static let minListLines = 2
    /// The headings this reader inserts so the line-by-line reader files a block's lines the way their
    /// shape says. FROZEN matching inputs (`PastedRecipeReader.ingredientHeadings` / `stepHeadings`).
    nonisolated static let ingredientsHeadingLine = "Ingredients:"
    nonisolated static let stepsHeadingLine = "Method:"

    // MARK: - Reading

    /// Reads `blocks` into parts. Each block with ingredient lines is read on its own through
    /// ``PastedRecipeReader/read(_:aiEnabled:gate:promptLanguage:languages:isPage:pageTitle:)``; `progress` is told
    /// which block is being read, counted from 1, and how many there are.
    ///
    /// After the rule links, when AI is on and the gate dispatches, one more on-device call matches
    /// the lines the rules left unlinked to an earlier part named differently ("3 tbsp green sauce"
    /// uses "Salsa verde"). Code checks every answer and each match is an unsure link
    /// (`RecipePartHelperLinks`); with AI off or the call failing, the rule links stand alone.
    public static func read(
        blocks: [RecipeTextBlock], aiEnabled: Bool, gate: FernletAIGate,
        promptLanguage: AIPromptLanguage = .english, languages: InputLanguages = .current,
        progress: ((_ block: Int, _ count: Int) -> Void)? = nil
    ) async -> RecipePartsReading {
        await read(
            blocks: blocks, aiEnabled: aiEnabled, gate: gate, promptLanguage: promptLanguage,
            languages: languages, progress: progress, helper: nil)
    }

    /// ``read(blocks:aiEnabled:gate:promptLanguage:languages:progress:)`` with the helper's model
    /// call as a seam: nil asks the on-device model, a test passes a stand-in.
    static func read(
        blocks: [RecipeTextBlock], aiEnabled: Bool, gate: FernletAIGate,
        promptLanguage: AIPromptLanguage = .english, languages: InputLanguages = .current,
        progress: ((_ block: Int, _ count: Int) -> Void)? = nil, helper: RecipePartHelperLinks.Ask?
    ) async -> RecipePartsReading {
        let bounded = Array(blocks.prefix(maxBlocks))
        var builder = RecipePartsBuilder()
        for (index, block) in bounded.enumerated() {
            if Task.isCancelled { break }
            progress?(index + 1, bounded.count)
            let outline = RecipeBlockOutline(block: block, languages: languages)
            var draft: PastedRecipeDraft?
            if outline.hasIngredients {
                draft = await PastedRecipeReader.read(
                    outline.body.joined(separator: "\n"), aiEnabled: aiEnabled, gate: gate,
                    promptLanguage: promptLanguage, languages: languages)
            }
            builder.add(block, outline: outline, draft: draft)
        }
        var reading = builder.reading()
        if Task.isCancelled { return reading }
        reading.links += await RecipePartHelperLinks.links(
            for: reading, aiEnabled: aiEnabled, gate: gate, promptLanguage: promptLanguage, ask: helper)
        return reading
    }

    /// The links proposed for `parts` as they stand: for a caller that wants the proposals again
    /// after the person renamed parts. ``read(blocks:aiEnabled:gate:promptLanguage:languages:progress:)``
    /// already carries them.
    nonisolated public static func proposedLinks(for parts: [RecipePart]) -> [RecipePartLink] {
        RecipePartLinker.proposals(for: parts)
    }

    // MARK: - A text's part headings

    /// Headings that end with a colon but name no part. FROZEN matching inputs.
    nonisolated static let otherHeadings: Set<String> = [
        "notes", "note", "tips", "tip", "nutrition", "macros", "equipment", "recipe", "storage",
        "notas", "nota", "consejos", "consejo"
    ]
    /// What a part heading opens with, dropped from its title. FROZEN matching inputs, longest first.
    nonisolated static let headingOpeners: [String] = [
        "ingredientes para la ", "ingredientes para el ", "ingredientes para los ", "ingredientes para las ", "ingredientes para ", "ingredients for the ", "ingredients for ",
        "for the ", "for ", "the ", "para la ", "para el ", "para los ", "para las ", "para "
    ]

    /// `text` split at its part headings ("For the sauce:", "Sauce:", "Tempura batter:"; never
    /// "Ingredients:" or "Method:"), for the parts screen. Nil unless at least two headed parts each hold an ingredient
    /// line, or one does behind the dish's own list of two foods or more ("TOPPING" over the second list, 2026-12-03): any
    /// other text is one recipe, read as before.
    ///
    /// A caption also names a part with no colon. Two such shapes are read as headings:
    /// a name in decoration marks (`decoratedHeading(_:)`: "~caramelized onions~"), and, among the
    /// ingredients, a bare line straight before an amount that repeats the dish's own name
    /// (`echoesDishName(_:dishName:)`: "Mac 'n Cheese" under "French Onion Soup Mac 'n Cheese").
    /// Any other bare line among the ingredients stays an ingredient ("sea salt").
    ///
    /// The lines before the first heading (the recipe's name, servings, description) and the steps
    /// after a steps heading that no further part follows come back as blocks about the whole dish
    /// (``RecipeTextBlock/isDishText``). Under a steps heading, the names of the parts send the steps below them to
    /// those parts, when every name there is one and they come in order (`RecipeMethodGroups`); else the method stays whole.
    nonisolated public static func blocks(fromText text: String, languages: InputLanguages = .current) -> [RecipeTextBlock]? {
        let lines = RecipeTextPreparation.lines(of: text, languages: languages).prefix(PastedRecipeReader.maxLinesRead).filter { !$0.isEmpty }
        guard !RecipeNarrative.isNarrative(lines, languages: languages) else { return nil }
        var split = RecipeTextSplit.collected(lines, movesSteps: false, languages: languages)
        guard !split.parts.isEmpty else { return nil }
        if split.hasPartsUnderSteps || RecipeMethodGroups.followsParts(split.method, titles: split.parts.map(\.title), languages: languages) {
            split = RecipeTextSplit.collected(lines, movesSteps: true, languages: languages)
        } else {
            split.shared = Array(split.shared.prefix(1)) + RecipeMethodGroups.named(Array(split.shared.dropFirst()))
        }
        split.nameFirst()
        split.shareLastServings(languages: languages)
        split.shareLastSteps(languages: languages)
        let blocks = split.blocks()
        let withIngredients = blocks.filter { block in
            !block.isDishText && block.lines.contains { holdsIngredient($0, languages: languages) }
        }
        guard withIngredients.count >= 2 || (withIngredients.count == 1 && split.opensWithList(languages: languages)) else { return nil }
        return blocks
    }

    /// Whether `line` is an ingredient line the importer's parser reads: an amount, then a food.
    nonisolated static func holdsIngredient(_ line: String, languages: InputLanguages) -> Bool {
        let cleaned = PastedRecipeReader.amountFirst(PastedRecipeReader.strippedBullet(line), languages: languages)
        return RecipeWebImporter.startsWithAmount(cleaned)
            && RecipeWebImporter.parseIngredientLine(cleaned, languages: languages) != nil
    }

    /// The part a heading line names, or nil when the line is not a part heading: a short line ending
    /// in a colon or wrapped in decoration marks that is not a section, servings or other heading, or
    /// a short "For the …" line.
    nonisolated static func partHeadingTitle(_ line: String, kind: RecipeLineKind) -> String? {
        let plain = decoratedHeading(line) ?? line
        let folded = LanguagePack.folded(PastedRecipeReader.strippedBullet(plain))
        let opensAsPart = folded.hasPrefix("for the ")
        guard kind == .heading || (kind == .phrase && opensAsPart),
              PastedRecipeReader.wordCount(plain) <= maxTitleWords else { return nil }
        let bare = folded.trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        guard !otherHeadings.contains(bare), !RecipeLineText.has(RecipeMethodSteps.leading, in: plain) else { return nil }
        return partTitle(plain)
    }

    /// The marks a caption wraps a part's name in: "~sauce~", "**Sauce**", "— Sauce —", "_Sauce_".
    /// FROZEN matching inputs, never display copy.
    nonisolated static let headingDecorations = CharacterSet(charactersIn: "~*_=|-–—")

    /// The name inside a line that is wrapped in decoration marks ("~caramelized onions~" gives
    /// "caramelized onions"), or nil for any other line.
    ///
    /// The line must open AND close with a mark, so a bulleted ingredient ("- olive oil") is not one.
    /// What is inside must read as a name: it opens with a letter (never an amount), holds at most
    /// ``maxTitleWords`` words, no comma and no mark of its own, and does not end a sentence.
    nonisolated static func decoratedHeading(_ line: String) -> String? {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasSuffix(":") { text = String(text.dropLast()).trimmingCharacters(in: .whitespaces) }
        guard let first = text.unicodeScalars.first, let last = text.unicodeScalars.last,
              headingDecorations.contains(first), headingDecorations.contains(last) else { return nil }
        let inner = text.trimmingCharacters(in: headingDecorations.union(.whitespaces).union(CharacterSet(charactersIn: ":")))
        guard let opening = inner.first, opening.isLetter, let closing = inner.last, !".!?".contains(closing),
              !inner.contains(","), PastedRecipeReader.wordCount(inner) <= maxTitleWords,
              !inner.unicodeScalars.contains(where: { "~*_=|".unicodeScalars.contains($0) }) else { return nil }
        return inner
    }

    /// Most words in a bare part heading (``echoesDishName(_:dishName:)``).
    nonisolated static let maxBareHeadingWords = 5

    /// Whether a short line with no amount, no colon and no decoration repeats the dish's own name:
    /// "Mac 'n Cheese" under a dish named "French Onion Soup Mac 'n Cheese". A dish named after its
    /// parts lists them under those names, so such a line straight before an amount names a part.
    ///
    /// At least two words that carry meaning, every one of them in `dishName` (plurals folded), in a
    /// line of at most ``maxBareHeadingWords`` words with no comma, bracket, digit or sentence end.
    /// One word is never enough ("Cheese"), and a food the dish is not named after never matches
    /// ("sea salt"), so an ingredient with no amount stays an ingredient.
    nonisolated static func echoesDishName(_ line: String, dishName: String?) -> Bool {
        guard let dishName, PastedRecipeReader.wordCount(line) <= maxBareHeadingWords,
              !line.contains(where: { ",()".contains($0) || $0.isNumber }),
              let closing = line.last, !".!?:".contains(closing) else { return false }
        let words = RecipePartLinker.contentWords(line)
        guard words.count >= 2 else { return false }
        let named = RecipePartLinker.forms(RecipePartLinker.contentWords(dishName))
        return words.allSatisfy { RecipePartLinker.says(named, $0) }
    }

    /// A title as a part is named: no bullet, no decoration marks, no trailing colon, no "For the"
    /// opener, first letter upper case, cut to a recipe name's length. Nil when nothing is left.
    nonisolated static func partTitle(_ text: String) -> String? {
        var title = PastedRecipeReader.strippedBullet(decoratedHeading(text) ?? text)
            .trimmingCharacters(in: CharacterSet(charactersIn: ":").union(.whitespacesAndNewlines))
        let folded = LanguagePack.folded(title)
        if let opener = headingOpeners.first(where: { folded.hasPrefix($0) }),
           folded.count == title.count, title.count > opener.count {
            title = String(title.dropFirst(opener.count)).trimmingCharacters(in: .whitespaces)
        }
        guard !title.isEmpty else { return nil }
        let named = title.prefix(1).uppercased() + title.dropFirst()
        return String(named.prefix(RecipeWebImporter.maxImportedNameCharacters))
    }
}

/// What one line of a block is, by its shape alone.
nonisolated enum RecipeLineKind: Equatable {
    /// "Ingredients:".
    case ingredientsHeading
    /// "Method:", "Instructions".
    case stepsHeading
    /// "Makes about 1 litre": the amount when it is a mass or a volume the plan can use.
    case makes(RecipeYield?)
    /// "Serves 6".
    case servings(Int)
    /// Any other line ending in a colon or wrapped in decoration marks ("~sauce~"): a part heading or
    /// a "Notes:" style one.
    case heading
    /// A line that opens with an amount: an ingredient.
    case amount
    /// A numbered step, a sentence, or a line that opens with a cooking verb.
    case step
    /// A short phrase with no amount: a title, or an ingredient with no amount ("flaky salt").
    case phrase
    /// A note the preparation found (``RecipeLineText/noteMark``): part of nothing else.
    case note

    /// Verbs a step opens with. FROZEN matching inputs, never display copy.
    static let cookingVerbs: Set<String> = [
        "add", "arrange", "assemble", "bake", "beat", "blend", "blitz", "boil", "bring", "chill", "chop",
        "combine", "cook", "cover", "cure", "cut", "dice", "divide", "drain", "dress", "drizzle", "fold",
        "freeze", "fry", "garnish", "grill", "heat", "leave", "let", "marinate", "mix", "pat", "place",
        "plate", "pour", "preheat", "put", "reduce", "remove", "roast", "scatter", "season", "serve",
        "simmer", "slice", "spoon", "sprinkle", "squeeze", "stir", "store", "strain", "taste", "toss",
        "transfer", "whisk", "anadir", "batir", "cocer", "cortar", "hornear", "mezclar", "servir"
    ]
    /// More verbs a step opens with (2026-12-02). FROZEN matching inputs.
    static let moreVerbs: Set<String> = [
        "saute", "sear", "brown", "melt", "brush", "dip", "top", "spread", "coat", "roll", "load", "eat", "flip", "return", "mash", "layer", "broil", "toast", "soften", "fill", "finish", "scoop", "shape",
        "form", "press", "knead", "rest", "repeat", "set", "start", "begin", "make", "prepare", "warm", "wash", "rinse", "peel", "grate", "mince", "crack", "poke", "pull", "scrape", "lower", "raise", "turn", "keep", "cool", "wrap", "build", "lay",
        "line", "grease", "dust", "rub", "massage", "poach", "steam", "deglaze", "thicken", "crush", "scramble", "shred", "dunk", "devour", "gently", "carefully", "slowly", "meanwhile", "once", "when", "then", "next", "first", "finally", "after", "while",
        "now", "give", "air", "whip", "puree", "cream", "microwave", "smash", "stuff", "trim", "air-fry", "airfry", "pan-fry", "stir-fry", "deep-fry", "dissolve", "emulsify", "swirl", "ladle", "remove", "discard", "allow", "continue", "pit", "measure", "assembly", "combine", "blanch", "char", "season", "in", "to"
    ]
    /// Verbs that open nothing but an instruction, however short the line ("Boil pasta", "Mix well").
    static let plainVerbs: Set<String> = [
        "add", "arrange", "assemble", "bake", "blitz", "boil", "bring", "combine", "cook", "cover", "divide", "drain", "fold", "heat", "leave", "marinate", "mix", "place", "pour", "preheat", "put", "reduce", "remove", "scatter", "serve", "simmer",
        "stir", "strain", "toss", "transfer", "whisk", "saute", "sear", "flip", "layer", "spread", "coat", "melt", "deglaze", "knead", "repeat", "discard", "prepare", "season", "refrigerate", "chop", "slice", "taste", "let"
    ]
    /// Verbs that also open a food's name ("brown sugar", "cream cheese", "top sirloin", "roast beef").
    static let foodVerbs: Set<String> = [
        "brown", "cream", "toast", "top", "roast", "dress", "garnish", "plate", "cut", "dice", "grill", "spoon", "squeeze", "pat", "cure", "chill", "freeze", "fry", "beat", "roll", "shape", "form", "press", "rest", "set", "start", "warm", "crack", "cool",
        "wrap", "line", "dust", "rub", "steam", "crush", "mash", "fill", "finish", "load", "scoop", "lay", "whip", "stuff", "char", "pit", "in", "to", "first", "once", "then", "next", "make", "turn", "lower", "raise", "keep", "puree", "brush", "dip",
        "drizzle", "sprinkle", "season", "slice", "mince", "peel", "grate", "shred", "soften", "eat"
    ]

    /// Whether a folded word opens a step.
    static func opensStep(_ word: String) -> Bool { cookingVerbs.contains(word) || moreVerbs.contains(word) }

    /// Verbs that are a measure by eye before a food. FROZEN matching inputs.
    static let byEyeVerbs: Set<String> = ["squeeze", "drizzle", "sprinkle"]
    /// The word that makes a cooking verb before it a measure ("drizzle of"). A FROZEN matching input.
    static let measureJoiner = "of"
    /// Words a "makes" line opens with, and the hedges that may follow. FROZEN matching inputs.
    static let makesPattern = #"^(makes|yields?|rinde|cantidad)\s*:?\s+(about|approximately|approx\.?|around|roughly|unos|unas|aprox\.?)?\s*"#

    init(_ line: String, languages: InputLanguages) {
        if RecipeLineText.isNote(line) {
            self = .note
            return
        }
        let decorated = RecipePartsReader.decoratedHeading(line)
        let bare = PastedRecipeReader.strippedBullet(decorated ?? line)
        let cleaned = Self.isInstruction(bare) ? bare : PastedRecipeReader.amountFirst(bare, languages: languages)
        let folded = LanguagePack.folded(cleaned).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        if RecipeLineText.isProse(line) {
            // Too long for anything but a paragraph: a step, or a list written as one.
            self = PastedRecipeReader.numberedStep(cleaned) == nil && RecipeWebImporter.startsWithAmount(cleaned) ? .amount : .step
        } else if PastedRecipeReader.ingredientHeadings.contains(folded) {
            self = .ingredientsHeading
        } else if PastedRecipeReader.stepHeadings.contains(folded) {
            self = .stepsHeading
        } else if let makes = Self.statedMakes(folded, languages: languages) {
            self = .makes(makes.validated)
        } else if let count = PastedRecipeReader.servingsCount(in: folded) {
            self = .servings(count)
        } else if PastedRecipeReader.numberedStep(cleaned) != nil || RecipeLineNoise.isHeat(cleaned) {
            self = .step
        } else if RecipeWebImporter.startsWithAmount(cleaned) {
            self = Self.isNumberedTitle(cleaned) ? .phrase : RecipeLineNoise.isTime(cleaned) ? .step : .amount
        } else if Self.isInstruction(line) {
            self = .step
        } else if Self.measuresInWords(cleaned, languages: languages) || Self.labelsAmount(cleaned) {
            self = .amount
        } else if cleaned.hasSuffix(":") || decorated != nil {
            self = .heading
        } else {
            self = Self.readsAsStep(cleaned, folded: folded) ? .step : .phrase
        }
    }

    /// A title that opens with a number: "3 ingredient banana pancakes", "15 minute garlic noodles", "40g
    /// protein chicken wrap". A FROZEN matching input.
    static let numberedTitle = #"^\d{1,2}-(?:pan|pot|bowl|tray|skillet|sheet)\b[\s-]*\p{L}.*[^.]$|^\d{1,2}[\s-]+(?:ingredients?|minutes?|mins?|min|steps?|ways?|hours?|days?|layer|cheese)\b[\s-]*\p{L}.*[^.]$|^\d{1,3}\s*g\s+protein\s+(?!powder|bar|shake|yogh?urt|milk|granola|oats|mix|blend|water|cookie|isolate|pancake mix)\p{L}"#

    /// A title that says how many recipes follow ("3 high protein breakfasts you can prep on Sunday"), and the most words
    /// of one. A FROZEN matching input.
    static let seriesTitle = #"^\d{1,2}\s+(?:\p{L}+[\s-]+){0,4}(?:breakfasts|lunches|dinners|meals|recipes|snacks|desserts|ideas)\b[^:,]*[^.:,]$|^\d{1,2}\s+(?:\p{L}+[\s-]+){0,3}(?:dips|sauces|salads|soups|smoothies|dressings|marinades|cocktails|mocktails|drinks|sandwiches|pastas|curries|bakes|spreads)\s+(?:for(?!\s+(?:serving|dipping|garnish))|you|that|i|to\s+(?!(?:taste|serve|garnish|finish|top|drizzle)\b)\p{L}+|under|in)\b[^:,]*[^.:,]$"#
    static let maxSeriesWords = 12

    /// Whether a line that opens with a number is a title and no amount.
    static func isNumberedTitle(_ line: String) -> Bool {
        let words = PastedRecipeReader.wordCount(line)
        return (words <= RecipePartsReader.maxTitleWords && RecipeLineText.has(numberedTitle, in: line)) || (words <= maxSeriesWords && RecipeLineText.has(seriesTitle, in: line))
    }

    /// Whether a short line opens with an amount in words or by eye: "half a cup of milk", "a pinch of salt".
    /// A bare count in words ("Two classics") is not one.
    static func measuresInWords(_ line: String, languages: InputLanguages) -> Bool {
        guard let first = line.first, first.isLetter, PastedRecipeReader.looksLikeIngredient(line), !line.hasSuffix(":") else { return false }
        if let byEye = SubjectiveMeasure.reading(of: line) {
            return byEye.isCounted
        }
        if RecipeEyeAmount.isCounted(line) { return true }
        guard RecipeLineAmounts.wordsAsDigits(line, languages: languages) != line || RecipeLineAmounts.withoutHedge(line) != line else { return false }
        return RecipeWebImporter.parseIngredientLine(line, languages: languages)?.unitReading.isMeasured ?? false
    }

    /// Whether a line lists amounts behind a label ("Spices: 1 tsp cumin, 1 tsp paprika").
    static func labelsAmount(_ line: String) -> Bool {
        let body = RecipeLineSeveral.withoutLabel(line)
        return body != line && RecipeWebImporter.startsWithAmount(body)
    }

    /// What of a fruit a line opens on. A FROZEN matching input.
    static let zestOrJuice = #"^(?:(?:finely\s+)?grated\s+)?(?:zest|juice|rind|peel)(?:\s+(?:and|&|\+)\s+(?:zest|juice))?\s+of\s"#

    /// Whether a line that states no amount ends as a sentence does.
    static func endsAsSentence(_ line: String) -> Bool {
        // "Sal c.s.": as much as is needed.
        let text = RecipeLineText.replacing(#"\s+(?:c\.?\s?s\.?|c/n)$"#, in: RecipeLineText.withoutTrailingMarks(line), with: "")
        // "Zest of 1 lemon and juice of 2 lemons": however long.
        if RecipeLineText.has(zestOrJuice, in: text), text.last.map({ !".!?".contains($0) }) ?? false { return false }
        // A long list of seasonings is no sentence.
        if text.contains(","), RecipeLineSeveral.plainShares(RecipeLineSeveral.withoutLabel(text)) != nil { return false }
        return !PastedRecipeReader.looksLikeIngredient(text) || (text.hasSuffix("!") && !isExclaimedFood(text)) || text.hasSuffix("?")
    }

    /// Most words of a food said with an exclamation ("salt!", "parmesan, loads!").
    static let mostExclaimedWords = 3

    /// Whether a line is a food said with an exclamation, and no sentence: a few words a food may be, no request or sign-off.
    private static func isExclaimedFood(_ text: String) -> Bool {
        let bare = text.trimmingCharacters(in: CharacterSet(charactersIn: "!¡ "))
        return PastedRecipeReader.wordCount(bare) <= mostExclaimedWords && PastedRecipeReader.looksLikeIngredient(bare) && !RecipeLineNoise.isRequest(text)
            && !RecipeLineKind.opensStep(LanguagePack.folded(String(bare.prefix { $0.isLetter })))
    }

    /// A count of things that say their size. A FROZEN matching input.
    static let sizedCount = #"^\d{1,2}(?!\d)\s*(?:\(|x\s*\d|(?<=\s)\d+(?:\.\d+)?[\s-]?(?:g|ml|oz|ounces?|lbs?|cl|l)\b|(?:half[\s-])?(?:pint|quart|cup|litre|liter|ounce|oz)s?[\s-](?:jars?|bottles?|portions?|servings?|pots?|containers?|loaves|rolls?|bowls?|patties)\b)"#

    /// The mass or volume a "makes about 1 litre" line states, valid or not; nil for any other line
    /// ("Makes 12 cookies" is a servings line). The amount is read by the importer's own line parser.
    static func statedMakes(_ folded: String, languages: InputLanguages) -> RecipeYield? {
        guard let opener = RecipeLineText.range(of: makesPattern, in: folded, caseless: false) else { return nil }
        let rest = String(folded[opener.upperBound...])
        // "Makes 8 (4 oz) patties", "Makes 4 pint jars": a count of things of a size.
        guard RecipeWebImporter.startsWithAmount(rest), !RecipeLineText.has(sizedCount, in: rest),
              let parsed = RecipeWebImporter.parseIngredientLine(rest + " batch", languages: languages),
              parsed.unitReading == .stated, let unit = RecipeUnit.normalized(parsed.unit),
              unit.dimension == .mass || unit.dimension == .volume else { return nil }
        return RecipeYield(quantity: parsed.quantity, unit: unit.rawValue)
    }

    /// Whether an amount-less line is step text rather than a title or an ingredient: it ends a
    /// sentence, runs longer than an ingredient does, or opens with a cooking verb and goes on.
    /// A verb with "of" straight after it is a measure, not a verb ("drizzle of olive oil", "squeeze
    /// of lime", "pat of butter"): that line names a food.
    static func readsAsStep(_ line: String, folded: String) -> Bool {
        let words = folded.split(separator: " ")
        if endsAsSentence(line) { return true }
        guard words.count >= 2, let first = words.first, words[1] != measureJoiner else { return false }
        // "squeeze lemon", "drizzle olive oil": a measure by eye.
        if byEyeVerbs.contains(String(first)), words.count <= 3, !words.dropFirst().contains(where: { instructionFollowers.contains(String($0)) || cookingVerbs.contains(String($0)) }) { return false }
        return cookingVerbs.contains(String(first)) || PastedRecipeReader.readsAsMethod(line)
    }
}

/// One block's lines sorted by shape: its title, what it says it makes and serves, the text the
/// pasted-recipe reader is given, and its steps for when it holds no ingredient.
nonisolated struct RecipeBlockOutline: Equatable {
    /// The block's title: its heading, else its first short line with no amount.
    var title: String?
    /// The amount the block says it makes.
    var makes: RecipeYield?
    /// The servings the block states.
    var servings: Int?
    /// Whether ``servings`` is how many pieces the block makes ("Makes 20 ravioli"): a part's yield, and no
    /// servings of it.
    var countsPieces = false
    /// Whether the block holds ingredient lines: an amount line, or a list of amount-less ones.
    var hasIngredients = false
    /// The lines for ``PastedRecipeReader``: the title first, the "makes" line left out (it is not a
    /// servings line), and a heading inserted where the block's shape says steps or a list begin.
    var body: [String] = []
    /// Every line that is not the title, a heading, a servings or a makes line, numbered steps
    /// without their numbers: the block's steps when it holds no ingredient.
    var steps: [String] = []
    /// Which of ``steps`` the writer numbered.
    private var numberedSteps: Set<Int> = []
    /// Of ``steps``, how many come before the block's steps heading: a caption's description.
    var stepsBeforeHeading = 0
    /// Whether the block holds step text (a numbered step, a sentence, a line that opens with a
    /// cooking verb). A picture with neither ingredients nor step text holds no recipe text.
    var hasStepText = false
    /// What a picture says under a heading of notes or tips.
    var notes: [String] = []
    /// The notes among its lines, those among them.
    var asides: [String] = []

    init(block: RecipeTextBlock, languages: InputLanguages) {
        let prepared = RecipeTextPreparation.lines(of: Array(block.lines.prefix(RecipePartsReader.maxBlockLines)), languages: languages, isWhole: false)
            .filter { !$0.isEmpty }
        let lines = block.pictureIndex == nil ? prepared : Self.titleJoined(prepared)
        let kinds = lines.map { RecipeLineKind($0, languages: languages) }
        let shortTitle = block.heading == nil ? Self.titleIndex(lines, kinds: kinds) : nil
        // A text's opening lines only: their first line is the dish's name whatever its length.
        let opensText = block.heading == nil && block.isDishText && block.pictureIndex == nil
        let longName = shortTitle == nil && opensText ? Self.openingNameIndex(lines, kinds: kinds) : nil
        let titleIndex = shortTitle ?? longName
        title = block.heading.flatMap(RecipePartsReader.partTitle)
            ?? shortTitle.flatMap { RecipePartsReader.partTitle(lines[$0]) }
            ?? longName.flatMap { Self.openingName(lines[$0]) }

        let rest = kinds.enumerated().filter { $0.offset != titleIndex }.map(\.element)
        let amounts = rest.filter { $0 == .amount }.count
        let phrases = rest.filter { $0 == .phrase }.count
        let stepLines = rest.filter { $0 == .step }.count
        // One food under a text's own part heading is its list ("Finishing:" over "Melted butter").
        let isHeadedText = block.heading != nil && block.pictureIndex == nil
        let leading = rest.prefix { $0 == .phrase }.count
        let isCard = block.isDishText && block.pictureIndex == nil && !kinds.contains(.ingredientsHeading)
        // Short lines under a text's title are its byline and its tags, and no list.
        let isList = amounts == 0 && !isCard && (isHeadedText ? leading >= 1 : phrases >= RecipePartsReader.minListLines && phrases > stepLines)
        // Behind its own heading a method is one, whatever its lines open with ("2nd rise: 1 hour"), unless it lists.
        let isMethod = block.isDishText && kinds.first(where: { $0 != .note }) == .stepsHeading && lines.filter { RecipeMethodSteps.isListLine($0, languages: languages) }.count < RecipePartsReader.minListLines
        hasIngredients = (amounts > 0 || isList) && !isMethod
        // A picture's sentences are steps only when some of them cook: a cover's shout and a closing "Tag me"
        // are not (2026-12-03).
        hasStepText = stepLines > 0 && !(amounts == 0 && Self.closes(block)) && (block.pictureIndex == nil || hasIngredients || zip(lines, kinds).contains { $1 == .step && Self.cooks($0) })
        notes = RecipeTextPreparation.notes(of: block.lines)
        if let title { body.append(title) }
        if let longName, let title, let rest = RecipeNameLine.rest(of: PastedRecipeReader.strippedBullet(lines[longName]), name: title) { asides.append(rest) }
        // Under "Garnish" or "To serve" a food is often several words ("Fresh coriander leaves").
        let named = block.heading ?? titleIndex.map { lines[$0] } ?? ""
        let isServing = RecipeLineText.has(RecipeLineReading.foodHeadings, in: LanguagePack.folded(named))
        fill(lines, kinds: kinds, titleIndex: titleIndex, isList: isList, isHeaded: isHeadedText && hasIngredients, isServing: isServing, languages: languages)
        // What the whole dish makes has no other place.
        if block.isDishText { asides += zip(lines, kinds).filter { if case .makes = $0.1 { true } else { false } }.map(\.0) }
    }

    /// The ``steps`` from `start` on as a method, its paragraph cut into its instructions (`RecipeMethodSteps`).
    func method(from start: Int = 0) -> [String] {
        RecipeMethodSteps.split(Array(steps.dropFirst(start)), numbered: Set(numberedSteps.filter { $0 >= start }.map { $0 - start }))
    }

    /// A picture's lines with a title broken over two ("SERVE WITH" / "CHIVES") on one.
    static func titleJoined(_ lines: [String]) -> [String] {
        guard let first = lines.first, lines.count >= 2, RecipeNameLine.isShout(first), PastedRecipeReader.wordCount(lines[1]) <= RecipeBareHeadings.maxWords,
              !lines[1].contains(where: { $0.isLowercase || $0.isNumber }), RecipeLineText.has(#"\b(?:with|and|of|the|&|for|in|on)$"#, in: first) else { return lines }
        return [first + " " + lines[1]] + lines.dropFirst(2)
    }

    /// Whether a picture says goodbye: most of its lines ask for something ("Save it.", "Tag me in yours.").
    static func closes(_ block: RecipeTextBlock) -> Bool {
        guard block.pictureIndex != nil, !block.lines.contains(where: { PastedRecipeReader.numberedStep($0) != nil }) else { return false }
        return block.lines.filter { RecipeLineNoise.isRequest($0) }.count * 2 > block.lines.count
    }

    /// Whether a line of a picture is an instruction: numbered, naming a cooking action, or opening with a verb.
    static func cooks(_ line: String) -> Bool {
        if PastedRecipeReader.numberedStep(line) != nil || RecipeLineNoise.isHeat(line) { return true }
        let words = LanguagePack.folded(line).split { !$0.isLetter }.map(String.init)
        guard let first = words.first else { return false }
        return RecipeLineKind.cookingVerbs.contains(first) || RecipeLineKind.plainVerbs.contains(first)
            || words.prefix(RecipePostCaption.maxTokens).contains { RecipePostCaption.namesAction($0) }
    }

    /// The index of the title line among the block's first lines: the first short phrase or heading
    /// before any ingredient, step or section heading.
    static func titleIndex(_ lines: [String], kinds: [RecipeLineKind]) -> Int? {
        for index in kinds.indices.prefix(RecipePartsReader.maxTitleScan) {
            switch kinds[index] {
            case .phrase, .heading:
                // "Glug of olive oil" over the list is a food of it.
                guard PastedRecipeReader.wordCount(lines[index]) <= RecipePartsReader.maxTitleWords, !RecipeEyeAmount.opens(lines[index]) else { return nil }
                return index
            case .servings, .makes, .note:
                continue
            case .amount, .step, .ingredientsHeading, .stepsHeading:
                return nil
            }
        }
        return nil
    }

    /// The index of the line that names the dish in a text's opening lines when no short title was
    /// found: the first line that is not a servings or makes line, however long. The one-recipe reader
    /// names a recipe by its first plain line whatever its length
    /// (``PastedRecipeReader/readLineByLine(_:languages:)``), so a caption with part headings does too
    /// instead of filing a title of more than ``RecipePartsReader/maxTitleWords`` words as a note.
    /// Nil when that line is an ingredient, a numbered step or a section heading. Never asked for a
    /// picture, whose long first line is step text.
    static func openingNameIndex(_ lines: [String], kinds: [RecipeLineKind]) -> Int? {
        for index in kinds.indices.prefix(RecipePartsReader.maxTitleScan) {
            switch kinds[index] {
            case .servings, .makes, .note:
                continue
            case .phrase, .heading:
                return index
            case .step:
                let numbered = PastedRecipeReader.numberedStep(PastedRecipeReader.strippedBullet(lines[index])) != nil
                return numbered ? nil : index
            case .amount, .ingredientsHeading, .stepsHeading:
                return nil
            }
        }
        return nil
    }

    /// A long opening line as the dish's name: no bullet, no trailing colon, cut to a recipe name's
    /// length. Nil when nothing is left.
    static func openingName(_ line: String) -> String? {
        let name = PastedRecipeReader.strippedBullet(line)
            .trimmingCharacters(in: CharacterSet(charactersIn: ":").union(.whitespacesAndNewlines))
        return name.isEmpty ? nil : String(RecipeNameLine.name(name).prefix(RecipeWebImporter.maxImportedNameCharacters))
    }

    /// A servings line that counts pieces. FROZEN.
    static let pieceCount = #"^\W*(?:makes|yields?)\s*:?\s*(?:about\s+|around\s+|approx\.?\s+)?\d{1,2}(?:\s*(?:-|–|to)\s*\d{1,2})?\s+(?!servings?|portions?|people|serves|enough|for\b)\p{L}"#

    /// Most words in a food that opens a part's list with no amount: a longer line is the dish's title.
    static let maxOpeningFoodWords = 2

    /// Sorts every line after the title into ``body`` and ``steps``.
    private mutating func fill(_ lines: [String], kinds: [RecipeLineKind], titleIndex: Int?, isList: Bool, isHeaded: Bool, isServing: Bool, languages: InputLanguages) {
        /// Where the walk is in the block.
        enum Section { case opening, ingredients, steps }
        var section = Section.opening
        var sawStepsHeading = false
        // The stretch of the method whose first step comes next.
        var group: String?
        let openingWords = isServing ? PastedRecipeReader.maxFoodWords : Self.maxOpeningFoodWords
        for (index, line) in lines.enumerated() where index != titleIndex {
            switch kinds[index] {
            case .makes(let stated):
                makes = makes ?? stated
                continue
            case .note:
                asides.append(RecipeLineText.withoutNoteMark(line))
                continue
            case .servings(let count):
                countsPieces = servings == nil && RecipeLineText.has(Self.pieceCount, in: line)
                servings = servings ?? count
            case .ingredientsHeading:
                section = .ingredients
            case .stepsHeading:
                section = .steps
                sawStepsHeading = true
                stepsBeforeHeading = steps.count
            case .heading:
                // "Brown together. Add:" is said to the cook.
                if section != .opening, RecipeLineText.has(RecipeMethodSteps.leading, in: line) || PastedRecipeReader.wordCount(line) > RecipePartsReader.maxTitleWords {
                    steps.append(line)
                } else if section == .steps {
                    group = RecipeLineText.withoutEmoji(RecipePartsReader.decoratedHeading(line) ?? line).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
                }
            case .amount, .phrase:
                // "Salt and pepper" straight under a part's name opens its list.
                let opensHeaded = isHeaded && kinds[index] == .phrase && (RecipeLineSeveral.plainShares(line) != nil || (RecipeLineSeveral.isListed(line) && PastedRecipeReader.wordCount(line) <= openingWords) || RecipeLineText.has(RecipeLineKind.zestOrJuice, in: LanguagePack.folded(line)) || (line.contains(where: \.isNumber) && PastedRecipeReader.ingredientLine(line, inList: true, languages: languages)?.quantity != nil))
                if section == .opening, kinds[index] == .amount || isList || opensHeaded {
                    if isList || opensHeaded { body.append(RecipePartsReader.ingredientsHeadingLine) }
                    section = .ingredients
                }
                steps.append(group.map { $0 + ": " + line } ?? line)
                group = nil
            case .step:
                let isInList = (kinds[..<index].contains(.ingredientsHeading) && kinds[index...].contains(.stepsHeading)) || (index > 0 && kinds[index - 1] == .amount && RecipeLineKind.isTopping(line))
                if section == .ingredients, !isInList {
                    body.append(RecipePartsReader.stepsHeadingLine)
                    section = .steps
                }
                let numbered = PastedRecipeReader.numberedStep(PastedRecipeReader.strippedBullet(line))
                if numbered != nil { numberedSteps.insert(steps.count) }
                steps.append((group.map { $0 + ": " } ?? "") + (numbered ?? line))
                group = nil
            }
            body.append(line)
        }
        if !sawStepsHeading { stepsBeforeHeading = steps.count }
    }
}

/// Collects a text's lines into its opening, its headed parts and the steps shared by the whole dish.
nonisolated struct RecipeTextSplit {
    /// Where the next line goes.
    enum Target: Equatable { case opening, part(Int), shared }

    /// One headed part being collected.
    struct Headed: Equatable {
        var title: String
        var lines: [String] = []
        /// Whether the part already holds a steps heading, so steps sent to it later need none.
        var hasStepsHeading = false
    }

    var opening: [String] = []
    var parts: [Headed] = []
    /// The lines since the last steps heading, the heading first: the dish's own unless another part
    /// starts after them.
    var shared: [String] = []
    /// Where the lines went before that steps heading.
    var sharedOwner = Target.opening
    var target = Target.opening
    var isUnderSteps = false
    /// Whether the steps under a part's name go to that part (`RecipeMethodGroups`).
    var movesSteps = false
    /// Whether a part began behind a method: each has its own.
    private(set) var hasPartsUnderSteps = false
    /// The lines behind the first steps heading.
    private(set) var method: [String] = []
    /// Whether the ingredients have begun: an ingredients heading or a line with an amount was filed.
    var hasReachedIngredients = false

    /// How the steps that bring the parts together are headed. FROZEN.
    static let finishing = #"^\W*(?:to\s+(?:finish|assemble|serve|bake|cook|put\s+(?:it\s+)?together|build|plate)|assembly|assemble(?:\s+and\s+bake)?|putting\s+it\s+(?:all\s+)?together|finish|finishing|bake|para\s+(?:montar|terminar|servir)|montaje)\W*$"#

    /// Most lines of an opening list that are asked for.
    static let fewestOpeningFoods = 2

    /// `lines` collected.
    static func collected(_ lines: [String], movesSteps: Bool, languages: InputLanguages) -> RecipeTextSplit {
        var split = RecipeTextSplit()
        split.movesSteps = movesSteps
        let kinds = lines.map { RecipeLineKind($0, languages: languages) }
        for (index, line) in lines.enumerated() {
            split.take(line, kind: kinds[index], nextIsAmount: index + 1 < lines.count && kinds[index + 1] == .amount)
        }
        return split
    }

    /// Whether the dish's own list stands before the first named part, with no name over it.
    func opensWithList(languages: InputLanguages) -> Bool {
        opening.filter { RecipeLineKind($0, languages: languages) == .amount && RecipePartsReader.holdsIngredient($0, languages: languages) }.count >= Self.fewestOpeningFoods
    }

    /// Files one line.
    mutating func take(_ line: String, kind: RecipeLineKind, nextIsAmount: Bool) {
        // Behind the parts a note is the dish's.
        if kind == .note { return append(line, to: isUnderSteps && target == .shared ? .shared : target) }
        if isUnderSteps || !method.isEmpty { method.append(line) }
        // "To finish" over the last steps: the whole dish's again.
        if isUnderSteps, case .part = target, RecipeLineText.has(Self.finishing, in: line) {
            target = .shared
            return append(line.hasSuffix(":") ? line : line + ":", to: .shared)
        }
        if kind == .stepsHeading {
            returnShared()
            sharedOwner = target == .shared ? sharedOwner : target
            (target, isUnderSteps) = (.shared, true)
            shared.append(line)
            return
        }
        // A second "Ingredients:" over the next part's list adds nothing to the part before it.
        if kind == .ingredientsHeading, hasReachedIngredients, !isUnderSteps { return }
        let bareTitle = bareHeadingTitle(line, kind: kind, nextIsAmount: nextIsAmount)
        if kind == .amount || kind == .ingredientsHeading { hasReachedIngredients = true }
        if let title = RecipePartsReader.partHeadingTitle(line, kind: kind) ?? bareTitle {
            let known = parts.firstIndex { LanguagePack.folded($0.title) == LanguagePack.folded(title) }
            if isUnderSteps, movesSteps, let known {
                if !parts[known].hasStepsHeading, let heading = shared.first {
                    parts[known].lines.append(heading)
                    parts[known].hasStepsHeading = true
                }
                target = .part(known)
                return
            }
            if (!isUnderSteps || nextIsAmount), parts.count < RecipePartsReader.maxBlocks {
                returnShared()
                hasPartsUnderSteps = hasPartsUnderSteps || isUnderSteps
                parts.append(Headed(title: title))
                (target, isUnderSteps) = (.part(parts.count - 1), false)
                return
            }
            // A heading inside the steps that names no part ("To serve:"): the dish's own again.
            if isUnderSteps { target = .shared }
        }
        append(line, to: target)
    }

    /// The part a bare line names (no colon, no decoration), or nil: among the ingredients, straight
    /// before a line with an amount, and repeating the dish's own name, which is the text's first line
    /// (`RecipePartsReader.echoesDishName(_:dishName:)`). Never under the steps, and never before the
    /// ingredients begin, where such a line is the dish's subtitle.
    private func bareHeadingTitle(_ line: String, kind: RecipeLineKind, nextIsAmount: Bool) -> String? {
        guard kind == .phrase, nextIsAmount, hasReachedIngredients, !isUnderSteps,
              RecipePartsReader.echoesDishName(line, dishName: opening.first) else { return nil }
        return RecipePartsReader.partTitle(line)
    }

    /// Puts the opening line that names the dish first (`RecipeNameLine`): a post may open with a hook.
    mutating func nameFirst() {
        // Only what stands over the list: "2 bay leaves" of it is no name.
        let above = opening.prefix { (!RecipeWebImporter.startsWithAmount($0) || RecipeLineKind.isNumberedTitle($0)) && RecipeSectionHeadings.reading(of: $0)?.kind != .ingredients }
        let titles = above.filter { PastedRecipeReader.servingsCount(in: LanguagePack.folded($0)) == nil && !PastedRecipeReader.ingredientHeadings.contains(LanguagePack.folded($0).trimmingCharacters(in: CharacterSet(charactersIn: ": "))) }
        let body = parts.flatMap { [$0.title] + $0.lines } + shared
        guard let index = RecipeNameLine.index(in: titles, body: body), index > 0, let place = opening.firstIndex(of: titles[index]) else { return }
        // Under a plain title a name straight over the first amounts is their heading ("Moussaka" / "Lamb & Eggplant").
        if !parts.isEmpty, RecipeNameLine.isTitle(titles[0]), !RecipeNameLine.isHook(titles[0]), place + 1 < opening.count, RecipeWebImporter.startsWithAmount(opening[place + 1]) { return }
        opening.insert(opening.remove(at: place), at: 0)
    }

    /// What the dish makes or serves, said at the end of the last part behind its steps ("Makes 30 pieces"), as the dish's.
    mutating func shareLastServings(languages: InputLanguages) {
        guard let last = parts.indices.last, let end = parts[last].lines.lastIndex(where: { !RecipeLineText.isNote($0) }), end > 0 else { return }
        let kinds = parts[last].lines.map { RecipeLineKind($0, languages: languages) }
        let isServings: Bool = switch kinds[end] { case .servings, .makes: true; default: false }
        guard isServings, kinds[..<end].contains(.step) else { return }
        opening.append(parts[last].lines.remove(at: end))
    }

    /// Fewest of the other parts' foods the last part's steps name to be the whole dish's.
    static let fewestOtherFoods = 2

    /// Makes the steps behind the last part's list the dish's own when they are: no part has steps of its own,
    /// and these name what the other parts list ("Crush the crackers …" under the filling).
    mutating func shareLastSteps(languages: InputLanguages) {
        guard let last = parts.last, shared.isEmpty, !last.hasStepsHeading else { return }
        let isStep = { (line: String) -> Bool in RecipeLineKind(line, languages: languages) == .step }
        guard !parts.dropLast().contains(where: { $0.hasStepsHeading || $0.lines.contains(where: isStep) }), !opening.dropFirst().contains(where: isStep),
              let start = last.lines.indices.first(where: { index in
                  isStep(last.lines[index]) && index > (last.lines.lastIndex(where: { RecipeLineKind($0, languages: languages) == .amount }) ?? -1)
              }) else { return }
        let steps = Array(last.lines[start...])
        let said = RecipePartLinker.forms(steps.flatMap { RecipePartLinker.contentWords($0) })
        let own = RecipePartLinker.forms(last.lines[..<start].flatMap { RecipePartLinker.contentWords($0) })
        let others = (opening.dropFirst() + parts.dropLast().flatMap { [$0.title] + $0.lines }).flatMap { RecipePartLinker.contentWords($0) }
        let named = Set(others.filter { RecipePartLinker.says(said, $0) && !RecipePartLinker.says(own, $0) })
        // "Mix the meatloaf ingredients": another part by its name.
        let titled = parts.dropLast().contains { part in
            let words = RecipePartLinker.contentWords(part.title)
            return !words.isEmpty && words.allSatisfy { RecipePartLinker.says(said, $0) && !RecipePartLinker.says(own, $0) }
        }
        // Behind the one named part of a list with no name the steps are the dish's.
        // "Fold everything together".
        let isAll = steps.contains { RecipeLineText.has(#"\b(?:everything|it\s+all|all\s+(?:together|the\s+ingredients|of\s+it))\b"#, in: $0) }
        guard titled || isAll || parts.count == 1 || named.count >= Self.fewestOtherFoods else { return }
        parts[parts.count - 1].lines.removeSubrange(start...)
        shared = [RecipePartsReader.stepsHeadingLine] + steps
    }

    /// Gives the lines collected under a steps heading back to the part they followed: another part
    /// started after them, so they were that part's own steps, not the dish's.
    private mutating func returnShared() {
        guard !shared.isEmpty else { return }
        if case .part(let index) = sharedOwner, parts.indices.contains(index) { parts[index].hasStepsHeading = true }
        for line in shared { append(line, to: sharedOwner) }
        shared = []
    }

    private mutating func append(_ line: String, to target: Target) {
        switch target {
        case .opening: opening.append(line)
        case .part(let index): if parts.indices.contains(index) { parts[index].lines.append(line) }
        case .shared: shared.append(line)
        }
    }

    /// The text as blocks: the opening and the shared steps about the whole dish, each part between.
    func blocks() -> [RecipeTextBlock] {
        var blocks: [RecipeTextBlock] = []
        if !opening.isEmpty { blocks.append(RecipeTextBlock(lines: opening, isDishText: true)) }
        blocks += parts.map { RecipeTextBlock(lines: $0.lines, heading: $0.title) }
        if !shared.isEmpty { blocks.append(RecipeTextBlock(lines: shared, isDishText: true)) }
        return blocks
    }
}

/// Builds a ``RecipePartsReading`` from each block's outline and draft, in order.
nonisolated struct RecipePartsBuilder {
    private var result = RecipePartsReading()
    private var nextLineID = 0
    /// The line a cover picture shows alone.
    private var coverTitle: String?
    /// The parts whose count is of pieces ("makes 20 ravioli").
    private var pieceParts: Set<Int> = []

    /// Files one block: a part when it holds ingredients, more steps for the part before it when it
    /// holds only steps, the dish's own text when it is about the whole dish, and a picture's words
    /// otherwise (``addWords(_:pictures:)``).
    mutating func add(_ block: RecipeTextBlock, outline: RecipeBlockOutline, draft: PastedRecipeDraft?) {
        let pictures = block.pictureIndex.map { [$0] } ?? []
        if let draft, !draft.ingredients.isEmpty {
            addPart(block, outline: outline, draft: draft, pictures: pictures)
        } else if block.isDishText {
            addDishText(outline)
        } else if !outline.hasStepText {
            addWords(outline, pictures: pictures)
        } else if let last = result.parts.indices.last {
            result.parts[last].notes = Self.noted(result.parts[last].notes, outline.asides)
            let steps = result.parts[last].steps + outline.method()
            result.parts[last].steps = Array(steps.prefix(RecipeWebImporter.maxImportedSteps))
            result.parts[last].pictureIndexes += pictures
            result.parts[last].servings = result.parts[last].servings ?? outline.servings
            result.parts[last].statedMakes = result.parts[last].statedMakes ?? outline.makes
        } else {
            result.parts.append(RecipePart(
                id: result.parts.count, title: outline.title, lines: [],
                steps: Array(outline.method().prefix(RecipeWebImporter.maxImportedSteps)), notes: Self.noted("", outline.asides),
                pictureIndexes: pictures, servings: outline.servings, statedMakes: outline.makes))
        }
    }

    /// Notes with more behind them, each line once.
    private static func noted(_ notes: String, _ more: [String]) -> String {
        let own = notes.split(whereSeparator: \.isNewline).map(String.init)
        return String((own + more.filter { !own.contains($0) }).joined(separator: "\n").prefix(PastedRecipeReader.maxNoteCharacters))
    }

    /// A picture with no recipe in it: its tips are the part's before it, the servings it states the dish's, and
    /// a cover's one short line the name of a dish whose own slides give none. Any other is a candidate photo.
    private mutating func addWords(_ outline: RecipeBlockOutline, pictures: [Int]) {
        if !outline.notes.isEmpty, let last = result.parts.indices.last {
            result.parts[last].notes = Self.noted(result.parts[last].notes, outline.notes + outline.asides.filter { !outline.notes.contains($0) })
            return
        }
        if !outline.asides.isEmpty { result.dishNotes = Self.noted(result.dishNotes, outline.asides) }
        if let servings = outline.servings { result.dishServings = result.dishServings ?? servings }
        // An intro slide's instructions ("Freeze the stock a day ahead.") are the dish's notes.
        let told = outline.steps.filter { Self.isInstruction($0) }
        if !told.isEmpty {
            let joined = ([result.dishNotes] + told).filter { !$0.isEmpty }.joined(separator: "\n")
            result.dishNotes = String(joined.prefix(PastedRecipeReader.maxNoteCharacters))
        }
        if result.parts.isEmpty, coverTitle == nil, let title = outline.title, outline.steps.isEmpty, RecipeNameLine.isTitle(title) { coverTitle = title }
        if outline.servings == nil { result.textlessPictures += pictures }
    }

    /// Fewest words in an intro slide's instruction.
    private static let fewestInstructionWords = 4

    /// Whether a line of a picture with no recipe tells the cook to do something: it opens with a verb a step
    /// does, or with how much to allow.
    private static func isInstruction(_ line: String) -> Bool {
        guard PastedRecipeReader.wordCount(line) >= fewestInstructionWords, !RecipeNameLine.isShout(line), !RecipeLineNoise.isRequest(line),
              let first = LanguagePack.folded(line).split(whereSeparator: { !$0.isLetter }).first.map(String.init) else { return false }
        return (RecipeLineKind.opensStep(first) && !["in", "to", "once", "when", "first", "next", "now", "then"].contains(first)) || first == "allow" || first == "plan"
    }

    private mutating func addPart(
        _ block: RecipeTextBlock, outline: RecipeBlockOutline, draft: PastedRecipeDraft, pictures: [Int]
    ) {
        let lines = draft.ingredients.prefix(RecipeWebImporter.maxImportedIngredients).map { line -> RecipePartLine in
            nextLineID += 1
            return RecipePartLine(id: nextLineID - 1, line: line)
        }
        let readName = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = outline.title ?? (readName.isEmpty ? nil : readName)
        if block.isDishText {
            result.dishTitle = result.dishTitle ?? title
            result.dishServings = result.dishServings ?? outline.servings
        }
        if outline.countsPieces, !block.isDishText { pieceParts.insert(result.parts.count) }
        result.parts.append(RecipePart(
            id: result.parts.count, title: title, lines: lines, steps: draft.steps, notes: Self.noted(draft.notes, outline.asides),
            pictureIndexes: pictures,
            servings: outline.servings ?? (draft.servings > 1 ? draft.servings : nil),
            statedMakes: outline.makes, reader: draft.reader, wasShortened: draft.wasShortened,
            helperMiss: draft.helperMiss))
    }

    /// A caption's lines about the whole dish with no ingredient among them: its name and servings,
    /// its description (the lines before a steps heading) and the steps after one.
    private mutating func addDishText(_ outline: RecipeBlockOutline) {
        result.dishTitle = result.dishTitle ?? outline.title
        result.dishServings = result.dishServings ?? outline.servings
        let notes = outline.steps.prefix(outline.stepsBeforeHeading).prefix(PastedRecipeReader.maxNoteLines)
        let steps = outline.method(from: outline.stepsBeforeHeading)
        result.dishNotes = Self.noted(result.dishNotes, Array(notes) + outline.asides)
        result.dishSteps = Array((result.dishSteps + steps).prefix(RecipeWebImporter.maxImportedSteps))
    }

    /// The reading, with its links proposed.
    func reading() -> RecipePartsReading {
        var reading = result
        if let coverTitle, let first = reading.parts.indices.first, reading.parts[first].title == nil { reading.parts[first].title = coverTitle }
        if reading.dishServings == nil, !reading.parts.contains(where: { $0.servings != nil }) {
            reading.dishServings = RecipeSectionHeadings.divided(reading.dishSteps + reading.parts.flatMap(\.steps))
        }
        // How many pieces one of several parts makes is no servings of it.
        if reading.parts.count >= 2 { for index in pieceParts where reading.parts.indices.contains(index) { reading.parts[index].servings = nil } }
        reading.links = RecipePartLinker.proposals(for: reading.parts)
        return reading
    }
}
