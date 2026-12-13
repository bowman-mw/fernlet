// RecipeSectionHeadings.swift
// AIProviders
//
// The headings a post puts over its recipe (2026-12-02): "INGREDIENTS 👇", "What you'll need:",
// "Ingredients, makes 1 big roll", "Directions for the broth:", "HOW TO MAKE IT 👨‍🍳", "Method -". The
// readers knew a handful of exact words, so any other heading was an ingredient, the first words of step
// 1 or a part of the dish. One reading of a heading serves every reader.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeSectionHeadings` pins them.

import Foundation
import FernletDomainModel

/// Reads the headings of a recipe. See the file header.
nonisolated enum RecipeSectionHeadings {
    /// What a heading heads.
    enum Kind: Equatable, Sendable {
        /// The ingredients.
        case ingredients
        /// The steps.
        case steps
        /// Notes, tips and storage: kept as notes.
        case notes
        /// Macros, equipment: left out.
        case leftOut
    }

    /// One heading read from a line.
    struct Reading: Equatable, Sendable {
        /// What it heads.
        var kind: Kind
        /// The part of the dish it names ("Directions for the broth" names "For the broth").
        var part: String?
        /// What its own line says of the servings, as a line of its own ("serves 4", "makes 1 big roll").
        var servings: String?
        /// The text behind it on its line; empty for a heading alone on its line.
        var rest = ""
    }

    /// Words for the ingredients beside `PastedRecipeReader.ingredientHeadings`.
    static let ingredientPhrases: [String] = [
        "here's what you'll need", "heres what youll need", "here's what you need", "heres what you need", "here is what you need",
        "what you'll need", "what youll need", "what you will need", "what you need", "everything you need", "all you need is", "all you need",
        "you will need", "you'll need", "youll need", "you need", "shopping list", "grocery list", "ingredients list", "ingredient list",
        "the ingredients", "what goes in", "what u need", "what you will need", "recipe ingredients", "ingredients needed", "ingredients below", "ingredient", "lista de ingredientes", "necesitas", "lo que necesitas"
    ]
    /// Words for the steps beside `PastedRecipeReader.stepHeadings`.
    static let stepPhrases: [String] = [
        "here's how to make it", "heres how to make it", "here's how i make it", "here's how you make it", "here's how to", "here's how", "heres how",
        "how to make it", "how to make this", "how to make", "how to cook it", "how to cook", "how to prepare it", "how to prepare", "how to prep",
        "how i make it", "how to do it", "how to assemble", "how to", "how it's made", "what to do", "what you do", "what you'll do", "what youll do", "what you will do", "do this", "here's what to do", "heres what to do", "the how", "how", "get cooking", "how it comes together", "steps roughly", "order of play", "game plan", "the game plan", "prep order", "cook order", "cooking order", "the plan", "plan of attack", "the order", "to make it", "to make", "let's cook", "lets cook", "let's make it",
        "the method", "the steps", "the process", "the directions", "the instructions", "instruction", "direction", "instructions below", "directions below", "method below",
        "cooking instructions", "cooking directions", "cooking method", "recipe steps", "recipe instructions", "recipe method", "method of preparation", "step by step",
        "process", "procedure", "prep", "cooking", "como hacerlo paso a paso", "como hacerlo", "como hacerla", "como hacerlos", "como hacerlas", "como hacer", "procedimiento", "como se hace", "como prepararlo", "modo de preparacion", "paso a paso"
    ]
    /// Headings of notes.
    static let notePhrases: Set<String> = [
        "notes", "note", "recipe notes", "tips", "tip", "pro tip", "pro tips", "top tip", "top tips", "tips & tricks", "tips and tricks", "storage", "to store",
        "make ahead", "substitutions", "variations", "swap", "swap it", "dunk with", "cook's notes", "chef's notes", "chef's tip", "chef's tips", "chef tips", "chef tip", "cook's tips", "chef notes", "notas", "nota", "consejos", "consejo", "truco", "trucos", "serving suggestions", "sugerencias", "sugerencia", "conservacion", "swaps", "footnotes", "reviews", "user reviews", "comments", "ratings & reviews", "ratings and reviews", "related recipes", "more recipes", "you might also like", "you may also like", "how-to videos", "topping ideas", "flavor ideas", "flavour ideas", "flavor variations", "flavour variations", "variation", "serving suggestion", "substitution", "options", "ratings", "recipe ratings", "user ratings", "your rating", "good to know", "do ahead", "my private notes", "private notes", "leave a private comment", "video", "will it keep", "keeps", "troubleshooting", "shopping tip", "faq", "faqs", "frequently asked questions", "make it ahead", "leftovers", "opiniones", "comentarios"
    ]
    /// Notes and tips by whose or of what they are ("Baker's notes", "Expert tips"). FROZEN.
    static let notesNamed = #"^(?:baker['’]?s|cook['’]?s|chef['’]?s|author['’]?s|my|our|expert|helpful|extra|quick|recipe|serving|storage|cooking|baking|important|additional|final)\s(?:recipe\s)?(?:notes?|tips?)$|^(?:tips?|tricks?|secrets?)\s(?:for|to)\s[\p{L} ]{2,40}$|^a\snote\s(?:on|about)\s[\p{L} ]{2,40}$|^how\s(?:to|do\si)\s(?:store|keep|freeze|reheat)\b(?:\s\p{L}+){0,4}$|^why\syou[\x27’]?ll\slove\s(?:it|this|these)(?:\s[\p{L} ]{2,30})?$"#
    /// Of those, the ones that only say that a note follows.
    static let plainNotes: Set<String> = ["note", "notes", "tip", "tips", "pro tip", "pro tips", "top tip", "top tips", "nota", "notas", "consejo", "consejos", "trucos", "chef's tip", "chef tip", "cook's tip"]
    /// Headings of what is left out.
    static let leftOutPhrases: Set<String> = ["equipment", "tools", "you may also need", "utensils", "equipment needed", "special equipment", "utensilios"]
    /// Words a heading of a single long word may be misspelled from ("Ingrediants", "Directons").
    static let spelledHeadings: [(word: String, kind: Kind)] = [
        ("ingredients", .ingredients), ("instructions", .steps), ("directions", .steps), ("preparation", .steps)
    ]
    /// What a stretch of the method is called over it ("Prep Work:", "The night before:"): kept, in front of its first
    /// step. FROZEN.
    static let stepGroup = #"^\W*(?:prep\s+work|mise\s+en\s+place|before\s+you\s+(?:start|begin)|(?:the\s+)?(?:night|day)\s+before|in\s+the\s+morning|the\s+next\s+(?:day|morning)|preparacion\s+previa|la\s+noche\s+anterior)\s*:\W*$"#

    /// Whether `line` names a stretch of the method.
    static func isStepGroup(_ line: String) -> Bool {
        line.count <= maxServingsCharacters && RecipeLineText.has(stepGroup, in: LanguagePack.folded(line))
    }

    /// Most words in a heading with its tail.
    static let maxHeadingWords = 12

    /// `line` read as a heading, or nil.
    static func reading(of line: String) -> Reading? {
        let plain = RecipeLineText.withoutBullet(RecipeLineText.plain(RecipePartsReader.decoratedHeading(line) ?? line))
        let text = RecipeLineText.withoutTrailingMarks(plain).trimmingCharacters(in: .whitespaces)
        guard let first = text.first, first.isLetter, !RecipeLineText.isProse(text) || text.contains(":"), RecipeTimesCard.pieces(of: text) == nil else { return nil }
        if let exact = wholeLine(text) { return exact }
        // "做法 Method": a heading beside its own word in another script.
        let latin = text.split(separator: " ").filter { $0.contains { $0.isASCII && $0.isLetter } }.joined(separator: " ")
        if latin != text, !latin.isEmpty, text.contains(where: { $0.isLetter && ($0.unicodeScalars.first?.value ?? 0) > lastLatin }), let exact = wholeLine(latin) { return exact }
        // "Ingrédients (the English way)": a heading with an aside behind it.
        if let aside = RecipeLineText.groups(#"^([\p{L} '’&]{3,30}?)\s*\(([^()]{1,40})\)$"#, in: text), let words = aside[1], let said = aside[2],
           let exact = wholeLine(words), servingsLine(said) == nil, exact.kind != .notes { return exact }
        return opening(text)
    }

    /// The last letter of the Latin alphabets (Latin Extended-B); a letter beyond is another script's.
    static let lastLatin: UInt32 = 0x24F

    /// The headings of notes of two words or more, each with its length, and the longest of them.
    private static let longNotes: [(phrase: String, count: Int)] = notePhrases.filter { $0.contains(" ") && $0.count >= 8 }.map { ($0, $0.count) }
    private static let longestNote = longNotes.map(\.count).max() ?? 0

    /// A heading alone on its line.
    private static func wholeLine(_ text: String) -> Reading? {
        guard PastedRecipeReader.wordCount(text) <= maxHeadingWords else { return nil }
        let folded = RecipeLineNoise.bare(apostrophes(text))
        if let kind = kind(ofPhrase: folded) { return Reading(kind: kind) }
        let halves = folded.split { "/|".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }
        if halves.count == 2, let one = kind(ofPhrase: halves[0]), one == kind(ofPhrase: halves[1]) { return Reading(kind: one) }
        // A picture's words arrive a letter out ("Chef Lips").
        let length = folded.count
        if length >= 8, length <= longestNote + 1, longNotes.contains(where: { abs($0.count - length) <= 1 && RecipeLineText.distance(folded, $0.phrase, limit: 1) != nil }) {
            return Reading(kind: .notes)
        }
        if !folded.contains(" "), length >= 8, let near = spelledHeadings.first(where: {
            RecipeLineText.distance(folded, $0.word, limit: 2) != nil
        }) { return Reading(kind: near.kind) }
        return nil
    }

    /// What a whole folded phrase heads, or nil.
    static func kind(ofPhrase folded: String) -> Kind? {
        if PastedRecipeReader.ingredientHeadings.contains(folded) || ingredientPhrases.contains(folded) { return .ingredients }
        if PastedRecipeReader.stepHeadings.contains(folded) || stepPhrases.contains(folded) { return .steps }
        if notePhrases.contains(folded) || RecipeLineText.has(notesNamed, in: folded) { return .notes }
        if leftOutPhrases.contains(folded) { return .leftOut }
        return nil
    }

    /// A heading with something behind it on its line: a colon, a dash, a bracket, its servings, the part it
    /// is for. "Method man", "Steps to success" and "Prep the veg" head nothing.
    private static func opening(_ text: String) -> Reading? {
        let simple = apostrophes(text)
        let folded = simple.lowercased()
        guard let opener = folded.first, let phrase = phrasesByFirst[opener]?.first(where: { folded.hasPrefix($0) && endsAWord(folded, after: $0) }),
              let kind = kind(ofPhrase: LanguagePack.folded(phrase)) else { return nil }
        let tail = String(simple.dropFirst(phrase.count))
        guard let next = tail.first(where: { !$0.isWhitespace }) else { return Reading(kind: kind) }
        if next == ":" {
            // "Prep: 20 min, plus rising": a time, whatever else is said of it.
            guard kind != .steps || !RecipeTimesCard.opensWithTime(String(tail.drop { !$0.isLetter && !$0.isNumber })) else { return nil }
            return behindColon(kind, tail: tail)
        }
        if "-–—".contains(next), RecipeLineText.has(#"^\s*[-–—]\s*$"#, in: tail) { return Reading(kind: kind) }
        if next == "(" , let inside = RecipeLineText.groups(#"^\s*\(([^()]{0,40})\)\s*[:\-–—]?\s*(.*)$"#, in: tail) {
            guard (inside[2] ?? "").isEmpty || kind != .notes else { return nil }
            return Reading(kind: kind, servings: servingsLine(inside[1] ?? ""), rest: inside[2] ?? "")
        }
        return wordsBehind(kind, tail: tail, isHowTo: ["how to make", "how to cook", "how to prepare", "how to assemble"].contains(phrase))
    }

    /// Every heading phrase, longest first.
    static let allPhrases: [String] = {
        let all = Set(PastedRecipeReader.ingredientHeadings).union(ingredientPhrases).union(PastedRecipeReader.stepHeadings).union(stepPhrases)
            .union(notePhrases).union(leftOutPhrases).union(["preparación", "elaboración", "modo de preparación"])
        return all.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }()

    /// Them by the letter they open on, longest first still.
    private static let phrasesByFirst: [Character: [String]] = Dictionary(grouping: allPhrases) { $0.first ?? " " }

    /// "Ingredients: Serves 3:", "Method: sauté the onion …", "Ingredients for the broth:".
    private static func behindColon(_ kind: Kind, tail: String) -> Reading {
        let rest = tail.drop { $0.isWhitespace || $0 == ":" }.trimmingCharacters(in: .whitespaces)
        if let servings = servingsLine(rest) { return Reading(kind: kind, servings: servings) }
        return Reading(kind: kind, rest: rest)
    }

    /// Words straight behind a heading: its servings or the part it is for. Nil for any others, which make
    /// it a sentence.
    private static func wordsBehind(_ kind: Kind, tail: String, isHowTo: Bool) -> Reading? {
        let text = tail.trimmingCharacters(in: CharacterSet(charactersIn: ",:-–— ").union(.whitespaces))
        if RecipeLineText.has(#"^(?:below|needed|list)\W*$"#, in: text) { return Reading(kind: kind) }
        if let servings = servingsLine(text) { return Reading(kind: kind, servings: servings) }
        // "How to make cinnamon rolls" over the method.
        if kind == .steps, RecipeLineText.has(#"^\s+(?:the\s+|a\s+|an\s+|your\s+|these\s+|this\s+)?\p{L}[\p{L}' -]{2,40}:?\s*$"#, in: tail), isHowTo, PastedRecipeReader.wordCount(text) <= 5 { return Reading(kind: kind) }
        if opensList(kind, rest: tail.trimmingCharacters(in: .whitespaces)) { return Reading(kind: kind, rest: tail.trimmingCharacters(in: CharacterSet(charactersIn: ":").union(.whitespaces))) }
        if kind == .ingredients, !text.contains("."), !text.contains(","), let named = RecipeLineText.groups(listedPart, in: text)?[1] { return Reading(kind: kind, part: named) }
        guard kind == .ingredients || kind == .steps,
              RecipeLineText.has(#"^for\s+(?:the\s+)?\p{L}"#, in: text), PastedRecipeReader.wordCount(text) <= RecipePartsReader.maxTitleWords,
              !text.contains("."), !text.contains(",") else { return nil }
        // "Steps for success" is prose: the part a heading is for is named with "the", or ends with a colon.
        guard tail.trimmingCharacters(in: .whitespaces).hasSuffix(":") || text.lowercased().hasPrefix("for the ") else { return nil }
        return Reading(kind: kind, part: text)
    }

    /// The part an ingredients heading names as its own ("Ingredientes del relleno", "Ingredientes para la masa", "Ingredients of
    /// the dough"); the recipe itself is none. FROZEN.
    static let listedPart = #"^(?:del|de\s+(?:la|los|las)|para\s+(?:la|el|los|las)|of\s+the)\s+(?!(?:receta|recipe|plato|dish)\b)(\p{L}[\p{L} ]{1,28}?)\s*:?$"#

    /// Whether the list, or the method, stands straight behind a heading with no colon ("Ingredients 2 chicken breasts, 1
    /// lemon", "METHOD Slice it.", "Method - Slice it - Fry it").
    private static func opensList(_ kind: Kind, rest: String) -> Bool {
        let bare = String(rest.drop { !$0.isLetter && !$0.isNumber && RecipeWebImporter.vulgarFractions[$0] == nil })
        guard let first = bare.first, PastedRecipeReader.wordCount(bare) >= fewestBehind else { return false }
        if kind == .ingredients {
            let tokens = bare.split(separator: " ").prefix(RecipePostCaption.maxTokens).map(String.init)
            return RecipePostCaption.opensWithNumber(tokens[0]) && (RecipePostCaption.amountStarts(tokens).count >= 2 || bare != rest)
        }
        guard kind == .steps else { return false }
        if RecipeLineText.has(#"^\W*1\s?[.):]\s*\p{L}"#, in: rest) { return true }
        return first.isUppercase && RecipeLineKind.isInstruction(bare) && !bare.contains(":")
    }

    /// A sentence that counts what is needed and names no food ("You need 4 things for the dough", "All you need is 5 simple
    /// things"). FROZEN.
    static let talkedCount = #"^\W*(?:all\s+)?(?:you(?:['’]ll|\s+will)?\s+)?(?:only\s+)?need(?:\s+is)?\s+(?:only\s+|just\s+)?\d{1,2}\s+(?:\p{L}+\s+)?(?:things?|items?)\b"#

    /// Whether a line only says how many things a recipe takes, and does not go on to list them.
    static func countsThings(_ line: String) -> Bool {
        !line.contains(":") && line.count <= RecipeCardLines.maxCharacters && RecipeLineText.has(talkedCount, in: line)
    }

    /// Fewest words behind a heading with no colon.
    private static let fewestBehind = 2

    /// Whether `phrase` ends at a word's end in `folded`.
    private static func endsAWord(_ folded: String, after phrase: String) -> Bool {
        guard let next = folded.dropFirst(phrase.count).first else { return true }
        return !next.isLetter && !next.isNumber && next != "'"
    }

    /// Curly apostrophes made straight, so "you’ll" and "you'll" are one word.
    static func apostrophes(_ text: String) -> String {
        text.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'")
    }

    // MARK: - Servings

    /// The words servings are counted in (`RecipeLineAmounts.numberWords`), as alternatives.
    static let numberWord = RecipeLineAmounts.numberWords.keys.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }.joined(separator: "|")
    /// "serves 4", "makes 12", "feeds 4-6", "for 4 people", "per 2", "4 servings", "Per Serving - 6 Total".
    static let servingPatterns: [String] = [
        #"^(?:this(?:\s+(?:one|recipe|dish))?|it|recipe)\s+(?:serves|feeds)\s+(?:about|around|up\s+to|roughly)?\s*(\d{1,2}|"# + numberWord + #")\b"#,
        #"^(?:(?:it['’]?s|this\s+is|makes|there['’]?s)\s+)?enough\s+for\s+(?:about|around|roughly)?\s*(\d{1,2}|"# + numberWord + #")\b(?!\s+(?:days?|weeks?|batch(?:es)?|jars?|\p{L}+\s+(?:pizzas|trays|loaves|batches)))"#,
        #"^(?:salen|da\s+para)\s+(?:unas?|unos|aprox\.?|como)?\s*(\d{1,2})\b"#,
        #"^(?:serves|servings?|feeds|makes(?:\s+enough\s+for)?|yields?|raciones|porciones|rinde(?:\s+para)?)\b\s*:?\s*(?:about|around|enough\s+for|roughly|approximately|up\s+to|para|unas|unos)?\s*(?:serves\s+)?(\d{1,2}|"# + numberWord + #")\b"#,
        #"^(?:for|per|para|pour|fur|für)\s+(\d{1,2})(?:\s+(?:people|persons?|servings?|portions?|personas|persone|personnes|personen|portionen))?\W*$"#,
        #"^(\d{1,2})(?:\s*(?:-|–|to)\s*\d{1,2})?\s+(?:servings?|portions?|people|ppl|pax|serves|diners|guests|dine-in\s+customers|raciones|porciones|personas|comensales)\b"#,
        #"\bper\s+serv(?:e|ing)\s*[-–—:]\s*(\d{1,2})\s+total\b"#,
        #"[(,|🍽]\s*(?:serves|feeds|makes|yields|servings?:?)\s+(\d{1,2})\b"#,
        #"\(\s*(\d{1,2})(?:\s*(?:-|–|to)\s*\d{1,2})?\s+(?:servings?|portions?|people)\s*\)"#,
        #"\b(?:dish|recipe|batch)\s+(?:serves|feeds|makes)\s+(\d{1,2})\b"#,
        #"^original\s+recipe\s*\(\s*1x\s*\)\s*(?:yields|makes|serves)\s+(\d{1,2})\b"#,
        #"^comensales\s*:?\s*(\d{1,2})\b"#
    ]
    /// Servings in a bracket at the end of a title ("Pho (big pot, 8 servings)", "Oyakodon (2 bowls)"). FROZEN.
    static let titleBracketServings = #"\S\s*\((?:[^()]*,\s*)?(\d{1,2})\s+(?:servings?|portions?|people|bowls|plates|porciones|raciones|personas)\s*\)$"#
    /// Servings at the end of a title ("Sausage traybake serves 4").
    static let titleServings = #"(?:\s+\(?(?:serves|feeds)\s*:?\s+|\s*[-–—|,]\s*makes\s+(?:about\s+|around\s+|~\s*)?|[.,]\s+(?=for\s+\d{1,2}\s+(?:people|persons)\b)for\s+)(\d{1,2})(?:\s?ish\b)?(?:\s*[-–]\s*\d{1,2})?(?:\s+(?!(?:cups?|ml|lit(?:er|re)s?|pints?|quarts?|g|kg|oz|lbs?|pounds?|big|large|inch|x|minutes?|mins?|as|with|and|for)\b)\p{L}+){0,2}\)?\W*$"#

    /// A title that ends with how many it is for ("Spicy rigatoni for two ❤️"). FROZEN.
    static let titleFor = #"\sfor\s+("# + numberWord + #"|[2-9]|1[0-2])\s*(?:people)?\W*$"#

    /// How many a title says it is for, or nil.
    static func titleCount(_ line: String) -> Int? {
        guard let first = line.first, first.isLetter, PastedRecipeReader.wordCount(line) <= RecipePartsReader.maxTitleWords,
              let found = RecipeLineText.groups(titleFor, in: RecipeLineText.withoutTrailingMarks(line)), let word = found[1]?.lowercased() else { return nil }
        return Int(word) ?? RecipeLineAmounts.numberWords[word]
    }

    /// How many a title says it is for in a bracket ("Pizza dough (2 pies)" says none; "(for 2)", "(makes 4)", "(4 portions)").
    static func bracketCount(_ line: String) -> Int? {
        guard let inside = RecipeLineText.groups(#"\(([^()]{3,24})\)\W*$"#, in: RecipeLineText.replacing(aboutMarks, in: line, with: ""))?[1] else { return nil }
        return RecipeLineText.groups(#"^\s*(?:for|makes|serves|feeds|yields|para)\s+(\d{1,2})\b|^\s*(\d{1,2})\s+(?:servings|portions|people)\b(?!\s+(?:each|apiece|per)\b)"#, in: inside).flatMap { $0[1] ?? $0[2] }.flatMap(Int.init)
    }

    /// What says that a count is about right. FROZEN.
    static let aboutMarks = #"(?<=\d)\s?ish\b|^\s*~\s*(?=\d)|(?<=\s)~\s*(?=\d)"#

    /// How many servings a short piece of text states, or nil.
    static func servings(in text: String) -> Int? {
        // "serves 4ish", "~14 servings": about as many.
        let folded = RecipeLineText.replacing(aboutMarks, in: LanguagePack.folded(RecipeLineText.withoutTrailingMarks(RecipeLineText.withoutBullet(text))), with: "")
        guard folded.count <= maxServingsCharacters else { return nil }
        for pattern in servingPatterns {
            guard let found = RecipeLineText.groups(pattern, in: folded), let word = found[1] else { continue }
            guard let count = Int(word) ?? RecipeLineAmounts.numberWords[word], count > 0 else { continue }
            return min(count, RecipeWebImporter.maxImportedServings)
        }
        return nil
    }

    /// A servings line without the size of one ("8 (1½ cups each)", "two 12-inch pizzas").
    static func withoutSizes(_ text: String) -> String {
        RecipeLineText.replacing(#"\(\s*[\d½¼¾⅓⅔./ ]+\s*(?:cups?|tbsp|tablespoons?|g|oz|ml|tacos?|slices?|pieces?|bars?|cookies?|each)\b[^()]*\beach\)|\b\d+(?:\.\d+)?\s*-?\s*(?:inch(?:es)?|in|cm|oz|ml|g)\b"#, in: text, with: "")
    }

    /// The count a servings line gives in words, in dozens or in the pieces behind its one loaf; nil for a plain figure.
    static func countOf(_ rest: String) -> Int? {
        if let dozens = RecipeLineText.groups(#"^\W*(?:(?:about|around|approx(?:imately|\.)?|roughly|some|unas?|unos|~)\s*)?(\d{1,2})\s*(?:dozens?|doz)\b"#, in: rest)?[1].flatMap(Int.init) { return min(dozens * 12, RecipeWebImporter.maxImportedServings) }
        if let pieces = RecipeLineText.groups(#"^\W*(?:1|one)\s+\p{L}+\W*\(\s*(\d{1,2})\s+(?:slices|servings|pieces|portions|bars|squares)"#, in: rest)?[1].flatMap(Int.init) { return min(pieces, RecipeWebImporter.maxImportedServings) }
        guard let word = RecipeLineText.groups("^\\W*(" + numberWord + #")\b"#, in: rest)?[1], let count = RecipeLineAmounts.numberWords[word] else { return nil }
        return count
    }

    /// A step that divides the dish among containers ("Divide into 5 containers"). FROZEN.
    static let dividedPattern = #"\b(?:divide|split|portion|separate)\w*(?:\s+\p{L}+){0,6}?\s+(?:into|between|among|over|across)\s+(\d{1,2})\s+(?:\p{L}+\s+){0,2}?(?:containers?|bowls?|plates?|boxes|tupperwares?|meal\s+preps?|servings?)\b"#

    /// How many servings a method divides its dish into, or nil.
    static func divided(_ steps: [String]) -> Int? {
        for step in steps.prefix(RecipeWebImporter.maxImportedSteps) {
            guard let count = RecipeLineText.groups(dividedPattern, in: step)?[1].flatMap(Int.init), count > 0 else { continue }
            return min(count, RecipeWebImporter.maxImportedServings)
        }
        return nil
    }

    /// Longest text a servings statement is looked for in.
    static let maxServingsCharacters = 60

    /// `text` as a servings line of its own ("serves 4", "makes 1 big roll"), or nil when it states none.
    static func servingsLine(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: ":()[] ").union(.whitespaces))
        guard !trimmed.isEmpty, PastedRecipeReader.wordCount(trimmed) <= maxHeadingWords, let count = servings(in: trimmed) else { return nil }
        // Nothing but the servings: "Makes 2 cups flour …" is not one.
        guard !RecipeLineText.has(#"\b(?:cups?|tbsp|tsp|g|kg|ml|oz|lb|litres?|liters?)\b"#, in: trimmed) else { return nil }
        return "Serves \(count)"
    }
}
