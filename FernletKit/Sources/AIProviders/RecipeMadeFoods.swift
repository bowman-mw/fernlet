// RecipeMadeFoods.swift
// AIProviders
//
// An ingredient the recipe itself says how to make out of one food ("80 g amber flakes", "For the amber flakes,
// crumble a milk chocolate bar …"; owner 2026-12-03): with no sure match of its own it is weighed as that food, and is
// always a row to check. The person's line, its amount and every step stay as written.
//
// Only one food counts: an instruction that puts two together ("For the sauce, melt the butter and stir in the flour")
// makes neither, water and vessels are no food, and a food made of itself ("To make the toasted oats, toast the oats")
// is none. It is asked once for a line, of the line's own recipe's steps, and what it answers is never asked again.
//
// Every word is a FROZEN matching input, English and Spanish, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeMadeFoods` pins them.

import Foundation
import FernletDomainModel
import FoodCatalog

/// Finds the one food an ingredient is made of. See the file header.
nonisolated enum RecipeMadeFoods {
    /// How an instruction that makes an ingredient opens, the ingredient its first group and what is done its second.
    static let openings: [String] = [
        lead + #"(?:first,?\s+|next,?\s+|then,?\s+)?to\s+(?:make|prepare)\s+(.{2,40}?)\s*(?:[,:–]|\s-\s)\s*(?:you\s+(?:will|can|need\s+to)\s+|simply\s+|just\s+|first\s+)?(.+)$"#,
        lead + #"for\s+(?:the|your|this)\s+(.{2,40}?)\s*(?:[,:–]|\s-\s)\s*(?:simply\s+|just\s+|first\s+)?(.+)$"#,
        lead + #"(?:first,?\s+|next,?\s+|then,?\s+)?(?:make|prepare)\s+(.{2,40}?)\s*(?::|–|\s-\s)\s*(.+)$"#,
        lead + #"para\s+(?:hacer|preparar)\s+(.{2,40}?)\s*(?:[,:–]|\s-\s)\s*(?:primero\s+)?(.+)$"#,
        lead + #"para\s+(?:el|la|los|las)\s+(.{2,40}?)\s*(?:[,:–]|\s-\s)\s*(?:primero\s+)?(.+)$"#
    ]
    /// How many of them are English; the rest are Spanish, where a food's own word comes first.
    private static let englishOpenings = 3
    /// The name of a stretch of the method a step may open with ("Day before: Blend …").
    private static let lead = #"^(?:[\p{L} ]{2,24}:\s+)?"#
    /// How an ingredient's own line says what it is made of ("(made from milk chocolate)").
    static let made = #"\((?:home)?made\s+(?:from|of|with)\s+([^()]{2,60})\)|\(hech[oa]s?\s+(?:de|con)\s+([^()]{2,60})\)"#
    /// What is done to one food to make another of it.
    static let verbs: Set<String> = [
        "chop", "melt", "toast", "blend", "cook", "roast", "grate", "grind", "crush", "mash", "puree", "boil", "bake", "simmer", "caramelize", "caramelise", "whip", "blitz", "process", "pulse", "shred", "soak", "steam", "heat", "reduce", "char", "grill",
        "dice", "mince", "slice", "cut", "crumble", "tear", "brown", "fry", "smash", "cube", "peel", "strain", "dehydrate",
        "pica", "derrite", "tuesta", "licua", "tritura", "cocina", "cuece", "asa", "ralla", "machaca", "hierve", "hornea", "muele", "corta", "funde", "carameliza", "pela", "bate"
    ]
    /// Words between the verb and the food that say nothing of it.
    static let fillers: Set<String> = [
        "up", "down", "out", "off", "a", "an", "the", "your", "some", "of", "about", "high", "quality", "good", "great", "nice", "decent", "best", "favorite", "favourite", "large", "small", "medium", "big", "ripe", "fresh", "whole", "one", "two", "three", "four", "few",
        "standard", "bar", "bars", "block", "blocks", "piece", "pieces", "chunk", "chunks", "can", "cans", "tin", "tins", "bag", "bags", "box", "handful", "cup", "cups", "g", "oz", "lb", "kg", "tbsp", "tsp", "ml", "grams", "ounces", "roughly", "finely", "coarsely", "gently",
        "un", "una", "el", "la", "los", "las", "tu", "unos", "unas", "de", "buen", "buena", "tableta", "tabletas", "lata", "latas", "trozo", "trozos"
    ]
    /// Words that end a food's name.
    static let ends: Set<String> = [
        "and", "or", "in", "into", "on", "onto", "over", "until", "till", "with", "for", "to", "then", "by", "at", "using", "while", "from", "as", "so", "through", "under", "between", "about", "before", "after", "if", "when", "not", "very", "well", "gently", "slowly",
        "y", "o", "en", "hasta", "con", "para", "a", "al", "por", "sobre", "durante", "luego", "despues", "bien"
    ]
    /// Words no food that something is made of is named by: water, vessels, and what stands for other foods.
    static let notFoods: Set<String> = [
        "water", "agua", "pot", "pan", "skillet", "saucepan", "bowl", "oven", "tray", "sheet", "blender", "processor", "mixture", "mix", "everything", "all", "ingredients", "ingredient", "it", "them", "this", "these", "rest", "remaining", "mold", "jar", "dish",
        "olla", "sarten", "cazo", "bol", "horno", "bandeja", "mezcla", "todo", "todos", "ingredientes", "resto"
    ]
    /// How a second food is put to the first: what is made is no longer the first alone.
    static let combining = #"\b(?:add|combine|stir\s+in|whisk\s+in|mix(?:\s+(?:in|with|together))|fold\s+in|beat\s+in|blend\s+in|pour\s+in|toss\s+(?:in|with)|season|sprinkle|together\s+with|along\s+with|anade|agrega|incorpora|mezcla|combina)\b"#
    /// What "with" may stand before and be no food.
    static let tools = #"^(?:a|an|the|your|one|un|una|el|la)?\s*(?:\p{L}+\s+)?(?:fork|knife|spoon|whisk|blender|mixer|spatula|grater|masher|rolling\s+pin|hands?|lid|foil|paper|towel|tongs|processor|tenedor|cuchillo|cuchara|batidora|rallador|tapa|papel)\b"#
    /// How an instruction that makes something else opens ("To loosen the batter, …").
    private static let otherMaking = #"^to\s+\p{L}+\s+(?:the|your)\b"#
    /// Most steps, sentences of them, sentences behind an instruction, and words of one looked at (R2).
    static let maxSteps = 80
    static let maxSentences = 200
    static let maxStepCharacters = 2_000
    static let sentencesBehind = 2
    static let maxWords = 60
    /// Most words in a food's name.
    static let maxFoodWords = 4

    // MARK: - The food

    /// An instruction that makes an ingredient.
    struct Making: Equatable, Sendable {
        /// The words of what it makes, as stems.
        var made: Set<String>
        /// What is done, its first words the verb and its food.
        var done: String
        /// Whether a sentence of it puts another food to the first.
        var combines: Bool
        /// Whether it is Spanish.
        var isSpanish: Bool
    }

    /// The instructions among `steps`, one recipe's, that make an ingredient.
    static func makings(in steps: [String]) -> [Making] {
        let sentences = Array(steps.prefix(maxSteps).flatMap { RecipeMethodSteps.sentences(String($0.prefix(maxStepCharacters))) }.prefix(maxSentences))
        let opened = sentences.map { opening(of: $0) }
        return opened.indices.compactMap { index in
            guard let own = opened[index] else { return nil }
            let behind = sentences[(index + 1)...].prefix(sentencesBehind).enumerated()
                .prefix { opened[index + 1 + $0.offset] == nil && !RecipeLineText.has(otherMaking, in: LanguagePack.folded($0.element)) }.map(\.element)
            return Making(made: words(own.made), done: own.done, combines: ([own.done] + behind).contains { RecipeLineText.has(combining, in: LanguagePack.folded($0)) }, isSpanish: own.isSpanish)
        }
    }

    /// The one food `food` is made of, as `line` or an instruction among `steps` says it; nil when neither does, or when it
    /// is of two.
    ///
    /// - Parameters:
    ///   - food: The ingredient's own name ("amber flakes").
    ///   - line: Its line as written, which may say it ("… (made from milk chocolate)").
    ///   - steps: The steps of the same recipe.
    static func base(of food: String, line: String = "", in steps: [String]) -> String? {
        base(of: food, line: line, makings: makings(in: steps))
    }

    /// ``base(of:line:in:)`` of steps already looked through.
    static func base(of food: String, line: String, makings: [Making]) -> String? {
        let own = words(food)
        guard !own.isEmpty else { return nil }
        if let found = RecipeLineText.groups(made, in: String(line.prefix(RecipeLineText.maxLineCharacters))), let named = found[1] ?? found[2] {
            return single(tokens(named), isSpanish: found[2] != nil).flatMap { isOwn($0, of: food, isSpanish: found[2] != nil) ? nil : $0 }
        }
        // The first instruction that makes it is the one that says what of.
        guard let making = makings.first(where: { $0.made == own }), !making.combines else { return nil }
        return fed(making.done, isSpanish: making.isSpanish).flatMap { isOwn($0, of: food, isSpanish: making.isSpanish) ? nil : $0 }
    }

    /// An instruction's parts when it opens by saying what it makes.
    private static func opening(of sentence: String) -> (made: String, done: String, isSpanish: Bool)? {
        let folded = LanguagePack.folded(RecipeLineText.withoutBullet(String(sentence.prefix(RecipeLineText.maxLineCharacters))))
        for (index, pattern) in openings.enumerated() {
            if let found = RecipeLineText.groups(pattern, in: folded), let made = found[1], let done = found[2] { return (made, done, index >= englishOpenings) }
        }
        return nil
    }

    /// The one food straight behind the verb `done` opens on, or nil.
    private static func fed(_ done: String, isSpanish: Bool) -> String? {
        let all = tokens(done)
        guard let verb = all.first?.word, verbs.contains(verb) else { return nil }
        return single(Array(all.dropFirst()), isSpanish: isSpanish)
    }

    /// The food `tokens` open on, when they name one alone: what stands behind it is an instruction or nothing.
    private static func single(_ tokens: [Token], isSpanish: Bool) -> String? {
        var food: [String] = []
        for (index, token) in tokens.enumerated() {
            if food.isEmpty, fillers.contains(token.word) || token.word.allSatisfy({ !$0.isLetter }) || token.word.first?.isNumber ?? false { continue }
            guard !ends.contains(token.word) else {
                guard !food.isEmpty, goesOn(tokens, at: index) else { return nil }
                break
            }
            // "Tuesta el pan": bread, and no vessel.
            guard !notFoods.contains(token.word) || (isSpanish && token.word == "pan"), token.word.contains(where: \.isLetter) else { return nil }
            food.append(token.word)
            guard !token.closes else {
                guard token.ends || index + 1 == tokens.count || follows(tokens, at: index + 1) else { return nil }
                break
            }
            guard food.count <= maxFoodWords + 1 else { return nil }
        }
        // "a white chocolate bar": the thing it comes in is said behind it too.
        let named = food.reversed().drop { fillers.contains($0) }.reversed().map { $0 }
        return named.isEmpty || named.count > maxFoodWords ? nil : named.joined(separator: " ")
    }

    /// Whether what stands behind a food's comma is no second food: an instruction, or a word that leads on to one.
    private static func follows(_ tokens: [Token], at index: Int) -> Bool {
        let word = tokens[index].word
        return isInstruction(word) || word.hasSuffix("ing") || (ends.contains(word) && goesOn(tokens, at: index))
    }

    /// Whether the word that ended a food leads on to no second one: "and place", "with a fork", "until soft".
    private static func goesOn(_ tokens: [Token], at index: Int) -> Bool {
        let rest = tokens[(index + 1)...].map(\.word)
        switch tokens[index].word {
        case "and", "y": return rest.first.map { isInstruction($0) || $0 == "then" || $0 == "let" } ?? false
        case "or", "o": return false
        case "with", "con": return RecipeLineText.has(tools, in: rest.prefix(5).joined(separator: " "))
        default: return true
        }
    }

    private static func isInstruction(_ word: String) -> Bool {
        RecipeLineKind.opensStep(word) || RecipeLineKind.instructionVerbs.contains(word) || verbs.contains(word)
    }

    /// Whether a food is made of itself: every word of the base is the ingredient's, the one that names it among them
    /// ("toasted oats" of oats; "plantain crisps" are none of plantain's own).
    private static func isOwn(_ base: String, of food: String, isSpanish: Bool) -> Bool {
        let own = LanguagePack.folded(food).split { !$0.isLetter }.map(String.init).filter { !articles.contains($0) }.map { FoodWordStem.of($0) }
        guard let head = isSpanish ? own.first : own.last else { return true }
        let made = words(base)
        return made.isSubset(of: Set(own)) && made.contains(head)
    }

    /// A word of an instruction, and whether a mark behind it closes what it is part of, or ends the sentence.
    private struct Token {
        var word: String
        var closes = false
        var ends = false
    }

    private static func tokens(_ text: String) -> [Token] {
        LanguagePack.folded(text).split(whereSeparator: \.isWhitespace).prefix(maxWords).compactMap { piece in
            let word = piece.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?()[]\"'”“’‘–-"))
            guard !word.isEmpty, let last = piece.last else { return nil }
            return Token(word: word, closes: ",.;:!?".contains(last), ends: ".;!?".contains(last))
        }
    }

    /// The meaningful words of a food, as stems.
    private static func words(_ food: String) -> Set<String> {
        Set(LanguagePack.folded(food).split { !$0.isLetter }.map(String.init).filter { !articles.contains($0) }.map { FoodWordStem.of($0) })
    }

    /// Words that name no food in what is made ("the amber flakes", "homemade breadcrumbs").
    static let articles: Set<String> = ["the", "a", "an", "your", "my", "some", "homemade", "of", "el", "la", "los", "las", "un", "una", "tu", "de", "casero", "casera"]

    // MARK: - Its row

    /// `row`, or the row of the food its line is made of when it has no sure match of its own: always one to check, with the
    /// line and its amount as written.
    static func row(_ row: PastedIngredientRow, of line: PastedIngredientLine, makings: [Making], catalog: FoodCatalog) -> PastedIngredientRow {
        guard row.match != .confident, let base = base(of: line.food, line: line.original, makings: makings), let stated = PastedRecipeReader.parsedLine(line) else { return row }
        let amount = stated.quantity == stated.quantity.rounded() && stated.quantity < 1e6 ? String(Int(stated.quantity)) : String(stated.quantity)
        let made = PastedIngredientLine(original: [amount, stated.unit, base].filter { !$0.isEmpty }.joined(separator: " "), quantity: stated.quantity, unit: stated.unit, food: base)
        let bound = PastedRecipeReader.bind(made, readAs: stated.naming([base]), catalog: catalog)
        // A row that does not say the base is some other food.
        let head = LanguagePack.folded(base).split { !$0.isLetter }.map { FoodWordStem.of(String($0)) }
        guard bound.match != .noMatch, let item = bound.input.selectedFoodItemId.flatMap({ catalog.item(id: $0) }),
              bound.match == .confident || !FoodWordStem.stems(in: item.name).isDisjoint(with: [head.first, head.last].compactMap { $0 }) else { return row }
        return PastedIngredientRow(input: bound.input, match: .check, original: line.shown, isEstimatedAmount: bound.isEstimatedAmount, isTranslated: line.written != nil)
    }
}
