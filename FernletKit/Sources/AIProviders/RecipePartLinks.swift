// RecipePartLinks.swift
// AIProviders
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 2): which ingredient line of a
// LATER part uses an EARLIER part. The owner's requirement is a fuzzy match: "herb oil and dill oil
// are named differently, but mean the same thing". So a line is compared with a part's title words
// AND the food words of the part's own ingredients, plurals folded and a short table of short forms
// and spelling variants read as one word ("garlic mayo" names "Roast garlic mayonnaise"), and four
// kinds of evidence make a link:
//
// - The line names the part by its head noun, with a telling word to go with it. "90 ml dill oil"
//   uses "Herb oil" when that part's ingredients include dill: they share the head noun "oil", and
//   "dill" is one of its ingredients. It also uses a part titled "My herb oil, using dill".
// - The line points back at something made earlier ("prepared", "reserved", "from above", "the …")
//   and says the part's head noun: "450 ml prepared buttermilk sauce" uses "Horseradish & lime
//   buttermilk".
// - The line points back plainly ("prepared", "reserved") and shares a telling title word that is
//   not just one of the part's raw ingredients.
// - The line's amount is worded as a batch of something made earlier ("1 batch pizza dough",
//   "1 quantity shortcrust pastry"). The batch word is a cue, not part of the food, and with it a
//   shared generic head noun is enough: "1 batch pizza dough" uses "48-hour dough", unsure.
//
// Without such a cue a generic noun alone ("oil", "sauce", "dough") is never enough, and a line that is simply one of the
// part's own ingredients ("2 tbsp olive oil", when the herb oil is made with olive oil) is that raw
// food, not the part. Water and liquid are what a dish was cooked in ("pasta water", "reserved liquid") and link
// only to a part the line itself names ("poaching liquid", 2026-12-03). Every link carries whether it is sure; an unsure one is still proposed, for the
// person to confirm on the parts screen.
//
// These rules compare words, so the same thing under another NAME ("3 tbsp green sauce" and a part
// titled "Salsa verde") stays unlinked here on purpose. When AI is on, `RecipePartHelperLinks` asks
// the on-device model about the lines these rules left unlinked and reuses this file's word folding
// to refuse a match with one of the part's own raw ingredients.
//
// Every word list here is a FROZEN matching input compared with recipe text, never display copy.

import Foundation
import FernletDomainModel

/// Proposes the links between ingredient lines and the earlier parts they use. See the file header.
nonisolated enum RecipePartLinker {
    /// Most words read from one line or title (R2).
    static let maxWords = 16
    /// Shortest word that can carry meaning; shorter ones ("of", "g", "ml") are skipped.
    static let minWordLength = 3

    /// Words that say a line points back at something made earlier, strongly enough on their own.
    static let strongCues: Set<String> = [
        "prepared", "reserved", "homemade", "leftover", "remaining", "above", "earlier", "previous",
        "preparada", "preparado", "reservada", "reservado", "casera", "casero"
    ]
    /// Words that point back only together with the part's own head noun ("the buttermilk").
    static let weakCues: Set<String> = ["the", "my", "your", "our", "this", "that"]
    /// Words a phrase's head noun comes before ("herb oil WITH dill", "dill oil FOR drizzling").
    static let prepositions: Set<String> = [
        "with", "using", "for", "from", "in", "on", "to", "into", "onto", "over", "without",
        "con", "para", "sin"
    ]
    /// Words that carry no food: articles, counts, hedges.
    static let fillers: Set<String> = [
        "and", "plus", "some", "any", "more", "extra", "about", "approx", "each", "all", "per", "its",
        "one", "two", "three", "half", "quarter", "few", "little", "own", "also", "optional", "needed",
        "taste", "serve", "serving", "recipe", "see", "slide", "page", "del", "los", "las", "una", "uno"
    ]
    /// How a food is cut, kept or sized: never what it is.
    static let preparationWords: Set<String> = [
        "chopped", "minced", "sliced", "diced", "grated", "shredded", "crushed", "peeled", "picked",
        "fresh", "freshly", "finely", "roughly", "coarsely", "thinly", "lightly", "cold", "warm", "hot",
        "chilled", "strained", "frozen", "melted", "softened", "cooked", "raw", "skinless", "boneless",
        "large", "small", "medium", "ripe", "whole", "dried", "ground", "good", "quality", "very", "well"
    ]
    /// Measures and containers the line reader does not take as units.
    static let measureWords: Set<String> = [
        "bunch", "handful", "pinch", "sprig", "sprigs", "tin", "can", "jar", "stick", "sheet", "drop",
        "dash", "splash", "glug", "knob", "clove", "cloves", "bottle", "pack", "packet", "bag", "tub", "head"
    ]
    /// What a made component is called whatever it is made of. One of these alone never links.
    static let genericNouns: Set<String> = [
        "sauce", "mixture", "mix", "dressing", "dough", "batter", "oil", "paste", "stock", "broth",
        "glaze", "marinade", "filling", "base", "crust", "topping", "syrup", "puree", "dip", "crumb",
        "crumble", "rub", "brine", "vinaigrette", "gravy", "icing", "frosting", "seasoning", "blend",
        "liquid", "cream", "butter", "jam", "pickle", "relish", "compote", "curd", "salsa",
        "mezcla", "masa", "aceite", "aderezo", "crema", "caldo", "relleno"
    ]
    /// What a dish is cooked in as often as it is made: the pot's own ("pasta water", "reserved liquid") is no part.
    /// Pinned by `LocalizationBoundaryTests.frozenRecipePartWater`.
    static let wateryWords: Set<String> = ["water", "liquid"]
    /// Words that word a line's amount as a whole made thing: "1 batch pizza dough", "1 quantity
    /// shortcrust pastry", "1 portion of the dough", "1 recipe pie crust". Opening the food phrase,
    /// one is a cue that the line uses something made earlier, and never part of the food's name.
    static let batchWords: Set<String> = ["batch", "quantity", "portion", "recipe"]
    /// Most words looked at for a batch word at the start of a line ("half a batch of …") (R2).
    static let maxBatchLead = 4
    /// Short forms and spelling variants that are the same word, each with the spelling it is
    /// compared in: "garlic mayo" names "Roast garlic mayonnaise". Singular; plurals fold first
    /// (``spellings(of:)``). Deliberately short, and never another NAME for a food ("green sauce" /
    /// "salsa verde"): that takes knowledge, not spelling.
    static let sameWordSpellings: [String: String] = [
        "mayo": "mayonnaise", "yoghurt": "yogurt", "chilli": "chili", "chile": "chili",
        "bbq": "barbecue", "barbeque": "barbecue", "veg": "vegetable", "veggie": "vegetable",
        "choc": "chocolate", "guac": "guacamole", "houmous": "hummus"
    ]

    // MARK: - Words

    /// `text` as folded lower-case words, letters only. Parenthetical notes are dropped unless
    /// `keepingNotes`: "(from above)" names no food, but it does point back.
    static func tokens(_ text: String, keepingNotes: Bool = false) -> [String] {
        let plain = keepingNotes
            ? text
            : RecipeLineText.replacing(#"\([^)]*\)"#, in: text, with: " ", caseless: false)
        return LanguagePack.folded(plain)
            .split { !$0.isLetter }
            .prefix(maxWords * 2)
            .map(String.init)
    }

    /// Whether `word` names a food or a component rather than an amount, a cue or a way of cutting.
    static func carriesMeaning(_ word: String) -> Bool {
        guard word.count >= minWordLength else { return false }
        return !fillers.contains(word) && !strongCues.contains(word) && !weakCues.contains(word)
            && !prepositions.contains(word) && !preparationWords.contains(word) && !measureWords.contains(word)
            && RecipeUnit.englishSpellings[word] == nil
    }

    /// Every meaningful word of `text`, in order, each once.
    static func contentWords(_ text: String) -> [String] {
        var seen: Set<String> = []
        return tokens(text).filter { carriesMeaning($0) && seen.insert($0).inserted }.prefix(maxWords).map { $0 }
    }

    /// The meaningful words of `text`'s main phrase: its first comma segment, up to the first
    /// preposition that follows a meaningful word. The last of them is the phrase's head noun.
    static func phraseWords(_ text: String) -> [String] {
        let segment = text.split(separator: ",").first.map(String.init) ?? text
        var words: [String] = []
        for token in tokens(segment) {
            if prepositions.contains(token), !words.isEmpty { break }
            if carriesMeaning(token), !words.contains(token) { words.append(token) }
        }
        return Array(words.prefix(maxWords))
    }

    /// Every spelling `word` is compared in: its singular and plural forms, and for a short form or
    /// a spelling variant (``sameWordSpellings``) the spelling it stands for.
    static func spellings(of word: String) -> Set<String> {
        let forms = FoodIngredientIdentity.forms(of: word)
        return forms.union(forms.compactMap { sameWordSpellings[$0] })
    }

    /// Every spelling of `words`: singular, plural, and what a short form stands for.
    static func forms(_ words: [String]) -> Set<String> {
        words.reduce(into: Set<String>()) { $0.formUnion(spellings(of: $1)) }
    }

    /// Whether `word`, in any number or spelling, is among `forms`.
    static func says(_ forms: Set<String>, _ word: String) -> Bool {
        !spellings(of: word).isDisjoint(with: forms)
    }

    static func isGeneric(_ word: String) -> Bool {
        says(genericNouns, word)
    }

    /// Whether `tokens` open with a batch word (``batchWords``), articles and counts aside: "batch
    /// pizza dough", "half a batch of the dough". Only the opening counts, where the amount is
    /// worded: a batch word later in a line ("2 onions, cut into portions") is no cue.
    static func opensWithBatchWord(_ tokens: [String]) -> Bool {
        let first = tokens.prefix(maxBatchLead).first { token in
            says(batchWords, token)
                || (token.count >= minWordLength && !fillers.contains(token) && !weakCues.contains(token))
        }
        return first.map { says(batchWords, $0) } ?? false
    }

    // MARK: - A part's and a line's words

    /// What a part is called and made of, as words to match against.
    struct PartWords {
        let partID: Int
        /// Whether the part can be linked to at all: it has a title and ingredients.
        let isLinkable: Bool
        /// Every meaningful title word, in every number.
        let titleForms: Set<String>
        /// The title's head noun ("oil" in "My herb oil, using dill"), in every number.
        let headForms: Set<String>
        let headIsGeneric: Bool
        /// Every meaningful word of the part's ingredient lines.
        let ingredientForms: Set<String>
        /// The same, one set per ingredient: a line all of whose words sit in one of these is that
        /// raw ingredient.
        let eachIngredientForms: [Set<String>]

        init(part: RecipePart) {
            let title = part.title ?? ""
            let head = RecipePartLinker.phraseWords(title).last
            partID = part.id
            titleForms = RecipePartLinker.forms(RecipePartLinker.contentWords(title))
            headForms = head.map { RecipePartLinker.forms([$0]) } ?? []
            headIsGeneric = head.map(RecipePartLinker.isGeneric) ?? false
            eachIngredientForms = part.lines.prefix(RecipeWebImporter.maxImportedIngredients).map { line in
                RecipePartLinker.forms(
                    RecipePartLinker.contentWords(line.line.food) + RecipePartLinker.contentWords(line.line.original))
            }
            ingredientForms = eachIngredientForms.reduce(into: Set<String>()) { $0.formUnion($1) }
            isLinkable = head != nil && !part.lines.isEmpty
        }
    }

    /// What an ingredient line says, as words to match with.
    struct LineWords {
        /// The meaningful words of the line's food phrase, a batch word that opens it left out.
        let words: [String]
        /// Its head noun: the last of them.
        var head: String? { words.last }
        let hasStrongCue: Bool
        let hasWeakCue: Bool
        /// Whether the amount is worded as a batch of something made earlier ("1 batch pizza dough").
        let hasBatchCue: Bool

        init(line: PastedIngredientLine) {
            let fromFood = RecipePartLinker.phraseWords(line.food)
            let phrase = fromFood.isEmpty ? RecipePartLinker.phraseWords(line.original) : fromFood
            let foodTokens = RecipePartLinker.tokens(line.food)
            let opensWithBatch = RecipePartLinker.opensWithBatchWord(
                foodTokens.isEmpty ? RecipePartLinker.tokens(line.original) : foodTokens)
            hasBatchCue = opensWithBatch
            words = opensWithBatch
                ? phrase.filter { !RecipePartLinker.says(RecipePartLinker.batchWords, $0) }
                : phrase
            let said = Set(RecipePartLinker.tokens(line.original, keepingNotes: true)
                + RecipePartLinker.tokens(line.food, keepingNotes: true))
            hasStrongCue = !said.isDisjoint(with: RecipePartLinker.strongCues)
            hasWeakCue = !said.isDisjoint(with: RecipePartLinker.weakCues)
        }
    }

    /// How well one line matches one part.
    struct Match: Equatable {
        let partID: Int
        let isSure: Bool
        let score: Int
    }

    // MARK: - Matching

    /// The links proposed for `parts`: each ingredient line of a part after the first, against every
    /// part before it, the best match kept.
    static func proposals(for parts: [RecipePart]) -> [RecipePartLink] {
        let bounded = Array(parts.prefix(RecipePartsReader.maxBlocks))
        let words = bounded.map(PartWords.init)
        var links: [RecipePartLink] = []
        for (index, part) in bounded.enumerated() where index > 0 {
            let earlier = Array(words[..<index])
            for line in part.lines.prefix(RecipeWebImporter.maxImportedIngredients) {
                let said = LineWords(line: line.line)
                // Water something was cooked in is water, not the dish it cooked; a liquid that is itself a part is it.
                let isWatery = said.head.map { says(wateryWords, $0) } ?? false
                guard let match = bestMatch(said, among: isWatery ? earlier.filter { names($0, said) } : earlier) else { continue }
                links.append(RecipePartLink(lineID: line.id, partID: match.partID, isSure: match.isSure))
            }
        }
        return links
    }

    /// Whether `line` says `part`'s own name: its head noun and a telling word of it with it ("poaching liquid", "tomato
    /// water"), or that noun alone pointed back at ("the liquid").
    static func names(_ part: PartWords, _ line: LineWords) -> Bool {
        guard let head = line.head, says(part.headForms, head), line.words.allSatisfy({ says(part.titleForms, $0) }) else { return false }
        return line.words.count > 1 || line.hasStrongCue || line.hasWeakCue || line.hasBatchCue
    }

    /// The best match for `line` among `parts`, the nearest part winning a tie.
    static func bestMatch(_ line: LineWords, among parts: [PartWords]) -> Match? {
        var best: Match?
        for part in parts.reversed() {
            guard let found = match(line, part) else { continue }
            if found.score > (best?.score ?? Int.min) { best = found }
        }
        return best
    }

    /// Whether `line` uses `part`, and how surely. See the file header for the four kinds of evidence.
    static func match(_ line: LineWords, _ part: PartWords) -> Match? {
        guard part.isLinkable, let head = line.head else { return nil }
        let inTitle = line.words.filter { says(part.titleForms, $0) }
        let inIngredients = line.words.filter {
            !isGeneric($0) && !inTitle.contains($0) && says(part.ingredientForms, $0)
        }
        let tellingTitleWord = inTitle.contains { !isGeneric($0) }
        let isRawIngredient = part.eachIngredientForms.contains { one in line.words.allSatisfy { says(one, $0) } }
        let saysPartHead = line.words.contains { says(part.headForms, $0) }
        let isExplained = line.words.allSatisfy {
            isGeneric($0) || inTitle.contains($0) || inIngredients.contains($0)
        }
        let namesTitle = tellingTitleWord && line.words.allSatisfy { isGeneric($0) || inTitle.contains($0) }
        let pointsBack = line.hasStrongCue || line.hasWeakCue || line.hasBatchCue

        let isSure: Bool
        if says(part.headForms, head), tellingTitleWord || !inIngredients.isEmpty, pointsBack || !isRawIngredient {
            isSure = namesTitle || (pointsBack && isExplained)
        } else if pointsBack, saysPartHead, !part.headIsGeneric || line.words.count == 1 {
            isSure = !part.headIsGeneric && isExplained
        } else if line.hasStrongCue, tellingTitleWord, !isRawIngredient {
            isSure = false
        } else if line.hasBatchCue, says(part.headForms, head) {
            isSure = false
        } else {
            return nil
        }
        return Match(
            partID: part.partID, isSure: isSure,
            score: (isSure ? 1_000 : 0) + inTitle.count * 10 + inIngredients.count * 3)
    }
}
