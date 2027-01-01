// PastedRecipeReader+Lines.swift
// AIProviders
//
// The line-by-line half of the pasted-recipe reader (see `PastedRecipeReader.swift`): which line of a
// text is the recipe's name, its servings, an ingredient, a step or neither, without the model.

import Foundation
import FernletDomainModel

extension PastedRecipeReader {
    // MARK: - Line-by-line reader

    /// Section headings, FROZEN matching inputs compared folded and without a trailing colon. Not display
    /// copy — they are the words recipe text arrives with.
    nonisolated static let ingredientHeadings: Set<String> = ["ingredients", "ingredientes", "ingredienti", "zutaten"]
    nonisolated static let stepHeadings: Set<String> = [
        "instructions", "directions", "method", "steps", "preparation",
        "instrucciones", "preparacion", "elaboracion", "pasos", "modo de preparacion",
        "procedimento", "preparazione", "zubereitung", "modo de preparo"
    ]
    /// Words a servings line opens with ("Serves 4", "Makes 12", "Raciones: 4"). FROZEN matching inputs.
    nonisolated static let servingWords: [String] = [
        "serves", "servings", "serving", "portions", "makes", "feeds", "yield", "yields",
        "raciones", "porciones", "comensales", "rinde", "cantidad", "para"
    ]

    /// Most description lines kept as notes, and their characters.
    nonisolated static let maxNoteLines = 80
    nonisolated static let maxNoteCharacters = 6_000

    /// Most lines read (R2): the text is already capped at ``maxPastedCharacters``.
    nonisolated static let maxLinesRead = 400

    /// Reads `text` without the model, over its prepared lines (`RecipeTextPreparation`): a short title
    /// among the opening lines is the name; a servings line sets the servings; a line that opens with an
    /// amount, or any line under an ingredients heading, is an ingredient, or several when it names
    /// several foods; every other line after the first ingredient (or under a steps heading) is a step,
    /// and the rest of the opening is the notes. A part's name is a heading: never an ingredient or a
    /// step. Nil when no ingredient line is found.
    ///
    /// A text whose lines hold no list that way is read once more as one that lost its line breaks (`RunOnCaption`), and
    /// that reading is kept when it finds measured foods: a list the first reading swallowed is not lost.
    nonisolated public static func readLineByLine(_ text: String, languages: InputLanguages = .current) -> PastedRecipeDraft? {
        if languages.contains(.chinese), let draft = ChineseRecipeText.draft(of: text) { return draft }
        let lines = RecipeTextPreparation.lines(of: text, languages: languages).filter { !$0.isEmpty }.prefix(maxLinesRead)
        if let draft = readLines(lines, languages: languages) {
            // "50g oats 150ml milk …, shake it, fridge": foods and no method, where the told reading has both.
            guard draft.steps.isEmpty, text.split(whereSeparator: \.isNewline).count <= mostToldLines, var told = readToldText(text, languages: languages), !told.steps.isEmpty,
                  told.ingredients.count >= draft.ingredients.count else { return draft }
            if told.name.isEmpty { told.name = draft.name }
            return told
        }
        // A text with no figure in it states no amount to find another way.
        guard text.contains(where: \.isNumber) else { return readToldText(text, languages: languages) }
        if let told = readTold(lines, languages: languages) { return told }
        return (statesMeasures(text, languages: languages) ? readBroken(text, languages: languages) : nil) ?? readToldText(text, languages: languages)
    }

    /// Most lines of a text whose method may be told in the one that lists its foods.
    nonisolated private static let mostToldLines = 2

    /// The last resort, for a text no other reader finds a food in: one told in sentences, its figures words or few ("a pound
    /// of ground pork and two cups of cabbage").
    nonisolated private static func readToldText(_ text: String, languages: InputLanguages) -> PastedRecipeDraft? {
        guard let told = RecipeToldText.lines(of: text, languages: languages, isLastResort: true) else { return nil }
        return readLines(RecipeTextPreparation.lines(of: told, languages: languages).filter { !$0.isEmpty }.prefix(maxLinesRead), languages: languages)
    }

    /// A text read as one that lost its line breaks; nil when that finds no two measured foods.
    nonisolated private static func readBroken(_ text: String, languages: InputLanguages) -> PastedRecipeDraft? {
        let broken = RunOnCaption(String(text.prefix(RecipePostCaption.maxCaptionCharacters).unicodeScalars.prefix(RecipePostCaption.maxCaptionScalars)), languages: languages).lines()
        guard broken.count >= 2, let draft = readLines(RecipeTextPreparation.lines(of: broken, languages: languages).filter { !$0.isEmpty }.prefix(maxLinesRead), languages: languages),
              draft.ingredients.filter({ ($0.unit.flatMap { RecipeUnit.normalized($0) }).map { $0.dimension == .mass || $0.dimension == .volume } ?? false }).count >= fewestMeasured else { return nil }
        return draft
    }

    /// A text that lists nothing and states its amounts in its steps ("Step 1: Cook 8 oz pasta."), as those; nil when they
    /// take fewer than three foods.
    nonisolated private static func readTold(_ prepared: ArraySlice<String>, languages: InputLanguages) -> PastedRecipeDraft? {
        let said = prepared.filter { !RecipeLineText.isNote($0) }.flatMap { numberedStep($0) == nil ? RecipeMethodSteps.sentences($0) : [$0] }
        guard let first = said.firstIndex(where: { numberedStep($0) != nil || RecipeLineKind.isInstruction($0) }) else { return nil }
        let servings = said.lazy.compactMap { servingsCount(in: LanguagePack.folded($0)) }.first ?? 1
        let steps = said[first...].filter { servingsCount(in: LanguagePack.folded($0)) == nil }.map { numberedStep($0) ?? $0 }
        let foods = steps.flatMap { RecipeNarrative.ingredients(in: $0, languages: languages) }.compactMap { ingredientLine($0, inList: true, languages: languages) }
        guard steps.count >= fewestMeasured, foods.count > fewestMeasured else { return nil }
        let notes = said[..<first].dropFirst().filter { servingsCount(in: LanguagePack.folded($0)) == nil } + prepared.filter { RecipeLineText.isNote($0) }.map { RecipeLineText.withoutNoteMark($0) }
        return PastedRecipeDraft(name: first > 0 ? RecipeNameLine.name(said[0]) : "", servings: servings, ingredients: Array(foods.prefix(RecipeWebImporter.maxImportedIngredients)),
                                 steps: RecipeMethodSteps.split(Array(steps), numbered: Set(steps.indices)), reader: .lineByLine, notes: String(notes.joined(separator: "\n").prefix(maxNoteCharacters)))
    }

    /// Whether a text states two measured amounts or more, wherever they stand.
    nonisolated private static func statesMeasures(_ text: String, languages: InputLanguages) -> Bool {
        let tokens = text.split(whereSeparator: \.isWhitespace).prefix(mostTokens).map(String.init)
        let units = RecipePostCaption.unitWords(languages: languages)
        return RecipePostCaption.amountStarts(tokens).filter { RecipePostCaption.isMeasured(tokens, at: $0, units: units) }.count >= fewestMeasured
    }

    /// Most words of a text asked for its amounts (R2).
    nonisolated private static let mostTokens = 1_200

    /// Fewest measured foods for a text read as a run-on one to be a recipe.
    nonisolated private static let fewestMeasured = 2

    nonisolated private static func readLines(_ lines: ArraySlice<String>, languages: InputLanguages) -> PastedRecipeDraft? {
        let methodHeading = lines.lastIndex { stepHeadings.contains(LanguagePack.folded($0).trimmingCharacters(in: CharacterSet(charactersIn: ": "))) }
        var reading = RecipeLineReading(isNarrative: RecipeNarrative.isNarrative(Array(lines), languages: languages), languages: languages)
        for (index, line) in lines.enumerated() {
            reading.take(line, next: index + 1 < lines.count ? lines[index + 1] : nil, isMethodAhead: index < (methodHeading ?? 0))
        }
        return reading.draft()
    }

    /// One food's share of a line as an ingredient: its amount, unit and food, or the food alone. Nil for a
    /// line that names none.
    ///
    /// - `inList` says the line stands under an ingredients heading, where a number word is an amount ("two
    ///   eggs") and a short line may open on a measure ("Pinch sea salt").
    nonisolated static func ingredientLine(_ line: String, inList: Bool, languages: InputLanguages) -> PastedIngredientLine? {
        let original = String(line.prefix(RecipeWebImporter.maxImportedIngredientLineCharacters))
        // "a grating of nutmeg": the food, and no amount to weigh.
        if let food = RecipeEyeAmount.food(of: original) { return PastedIngredientLine(original: original, quantity: nil, unit: nil, food: unamountedFood(food)) }
        if let parsed = RecipeWebImporter.parseIngredientLine(original, languages: languages),
           inList || RecipeWebImporter.startsWithAmount(original) || parsed.unitReading.isMeasured {
            var read = PastedIngredientLine(original: original, quantity: parsed.quantity, unit: parsed.unit, food: parsed.name)
            read.isDoubted = isMoreOrLess(original)
            return read
        }
        // "a handful of peas (80g)", "pinch of salt (1/4 tsp)": what the writer gave beside the measure by eye.
        if original.contains(where: \.isNumber), SubjectiveMeasure.reading(of: original, inList: inList) != nil,
           let written = RecipeWebImporter.parseIngredientLine("1 " + RecipeLineText.replacing(#"^(?:an?|one|una?)\s+"#, in: original, with: ""), languages: languages), written.unitReading == .stated {
            return PastedIngredientLine(original: original, quantity: written.quantity, unit: written.unit, food: written.name)
        }
        if let byEye = SubjectiveMeasure.reading(of: original, inList: inList), inList || byEye.isCounted,
           let parsed = RecipeWebImporter.byEyeLine(byEye, languages: languages) {
            return PastedIngredientLine(original: original, quantity: parsed.quantity, unit: parsed.unit, food: parsed.name)
        }
        return inList ? unparsedIngredient(original) : nil
    }

    /// A spoon or cup filled higher than its measure, and an amount that is not all eaten. FROZEN.
    nonisolated static let heapedMeasure = #"\b(?:heaped|heaping|rounded|generous)\s+(?:tbsps?|tsps?|tablespoons?|teaspoons?|cups?|spoons?)\b|\b(?:tbsps?|tsps?|tablespoons?|teaspoons?|cups?)\s+(?:\(?heaped|heaping|rounded)\b"#
    nonisolated static let notAllUsed = #"\b(?:not\s+all|only\s+some|won['’]?t\s+(?:use|need)\s+(?:it\s+|them\s+)?all|some)\s+(?:of\s+(?:it|this|the\s+\p{L}+)\s+)?(?:(?:is|gets?|will\s+be)\s+(?:used|eaten|absorbed|left)|sticks)|\bwon['’]?t\s+(?:use|need)\s+(?:it\s+|them\s+)?all\b|\bmost\s+(?:of\s+it\s+)?(?:is|gets)\s+(?:discarded|left)\b"#

    /// Whether a line says its amount is more or less than what it states, so its row is one to check
    /// whatever it bound: "2 heaped tbsp", "120g flour (not all of it gets used)".
    nonisolated static func isMoreOrLess(_ line: String) -> Bool {
        RecipeLineText.has(heapedMeasure, in: line) || RecipeLineText.has(notAllUsed, in: line)
    }

    /// Words that make a cooking verb before them an instruction ("drizzle THE oil", "season WITH salt").
    /// FROZEN matching inputs, English and Spanish.
    nonisolated static let methodWords: Set<String> = [
        "the", "with", "over", "on", "onto", "in", "into", "it", "them", "all", "your", "until", "con", "el", "la", "los", "las", "sobre"
    ]

    /// Whether an amount-less line opens with a cooking verb and goes on as an instruction ("Drizzle the
    /// oil over the rice", "Season with salt", "Stir through the spinach"). "Roast beef" and "drizzle of
    /// oil" are foods.
    nonisolated static func readsAsMethod(_ line: String) -> Bool {
        let words = LanguagePack.folded(RecipeLineText.withoutEmoji(line)).split { !$0.isLetter && $0 != "'" }.map(String.init)
        guard words.count >= 2, let first = words.first, words[1] != RecipeLineKind.measureJoiner, !RecipeLineKind.isServed(line, first: first) else { return false }
        // "Layer 2 – Fruit & jelly": a numbered heading.
        guard !RecipeLineText.has(numberedHeading, in: line) else { return false }
        if RecipeLineKind.plainVerbs.contains(first) { return true }
        guard words.count >= 3, RecipeLineKind.opensStep(first) else { return false }
        return words.dropFirst().contains { methodWords.contains($0) }
    }

    /// A heading that numbers what it heads ("Layer 2 – Fruit & jelly", "Part 1: the dough"). FROZEN.
    nonisolated static let numberedHeading = #"^\W*(?!(?i:step|paso|day)\b)\p{L}{3,}\s+\d{1,2}(?:\s*[-–—]\s+|\s*:\s*)\p{L}[^.!?]*$"#

    /// A line under an ingredients heading that the ingredient parser did not read, as a line to pick a
    /// food for, or nil when it is not an ingredient (a heading, a sentence, a step).
    ///
    /// - It opens with an amount the parser cannot read past ("2 pinches salt"): kept whole.
    /// - It states no amount and reads as an ingredient (``looksLikeIngredient(_:)``): its food is what
    ///   ``unamountedFood(_:)`` finds ("salt, pepper (I never measure)" is "salt").
    nonisolated static func unparsedIngredient(_ line: String) -> PastedIngredientLine? {
        if RecipeWebImporter.startsWithAmount(line) {
            let original = String(line.prefix(RecipeWebImporter.maxImportedIngredientLineCharacters))
            return PastedIngredientLine(original: original, quantity: nil, unit: nil, food: original)
        }
        guard !line.hasSuffix(":"), line.count <= RecipeWebImporter.maxImportedIngredientLineCharacters, line.contains(where: \.isLetter),
              looksLikeIngredient(line) else { return nil }
        return PastedIngredientLine(original: line, quantity: nil, unit: nil, food: unamountedFood(line))
    }

    /// A line that states its amount last, rewritten amount first: in parentheses ("Flour (250g)" reads
    /// "250g Flour" and "Eggs (2 medium)" reads "2 medium Eggs", the way video captions often list
    /// ingredients), or, for a line known to be an ingredient, behind its food in any way lists write it
    /// ("Spaghetti 320 g", "Flour - 2 cups", "Garlic: 4 cloves", "Eggs x2", "Salt, a pinch"). Any other line
    /// comes back unchanged: one that already opens with an amount, one whose parenthetical does not open
    /// with a digit ("Nutmeg (a dusting)"), a food longer than six words (a sentence), or a rewrite the
    /// ingredient parser still cannot read.
    nonisolated static func amountFirst(_ line: String, languages: InputLanguages, isIngredient: Bool = false) -> String {
        guard !RecipeWebImporter.startsWithAmount(line), !RecipeLineKind.isInstruction(line), !opensWithNumberWord(line, languages: languages) else { return line }
        // "flour: 250 g or 2 cups": two amounts of it.
        if let both = RecipeTwoAmounts.amountsFirst(line, languages: languages) { return both }
        guard RecipeTrailingAmount.mayBeFood(line), let tail = RecipeLineText.range(of: #"\s*\((\d[^()]*)\)\s*$"#, in: line, caseless: false) else {
            return isIngredient ? RecipeTrailingAmount.first(line, languages: languages) ?? line : line
        }
        let food = line[line.startIndex..<tail.lowerBound].trimmingCharacters(in: .whitespaces)
        let amount = line[tail].trimmingCharacters(in: CharacterSet(charactersIn: "()").union(.whitespaces))
        let reordered = amount + " " + food
        guard !food.isEmpty, food.split(separator: " ").count <= maxFoodWords, statesMeasure(amount, languages: languages), !RecipeLineNoise.isMacros(line), RecipeLineNoise.withoutMacroNotes(line) == line,
              RecipeWebImporter.parseIngredientLine(reordered, languages: languages) != nil else {
            return isIngredient ? RecipeTrailingAmount.first(line, languages: languages) ?? line : line
        }
        return reordered
    }

    /// Sizes a bracket counts a food by ("Eggs (2 medium)").
    nonisolated static let bracketSizes: Set<String> = ["small", "medium", "large", "big", "heaped", "level", "rounded", "whole", "half", "x", "each", "about", "approx", "approximately", "drained", "cooked", "uncooked"]

    /// Whether a bracket behind a food says how much of it there is: a unit, what it is counted by, a size, how it is
    /// prepared, or a figure alone. "(4 portions)", "(2 pies)" and "(3 ingredients)" are a dish's.
    nonisolated static func statesMeasure(_ bracket: String, languages: InputLanguages) -> Bool {
        let words = LanguagePack.folded(bracket).split { !$0.isLetter }.map(String.init)
        guard let first = words.first else { return true }
        guard !["portions", "servings", "people", "persons", "meals", "raciones", "porciones", "personas", "ingredients", "ingredientes"].contains(first) else { return false }
        return words.contains { RecipeLineAmounts.isUnit($0, languages: languages) || RecipeUnit.englishSpellings[$0] != nil || RecipeCountNoun.word($0) != nil || bracketSizes.contains($0) || RecipeLineFoods.preparation.contains($0) || SubjectiveMeasure.words[$0] != nil }
    }

    /// Most words in a food written before its amount.
    nonisolated static let maxFoodWords = 6

    /// Whether a line opens with its amount in words or by eye ("half an onion (100g)", "a pinch of salt").
    nonisolated private static func opensWithNumberWord(_ line: String, languages: InputLanguages) -> Bool {
        RecipeLineAmounts.wordsAsDigits(line, languages: languages) != line || SubjectiveMeasure.reading(of: line) != nil
    }

    /// What opens a nutrition line ("Protein 40g"), which states no ingredient. FROZEN matching inputs.
    nonisolated static let nutritionWords: Set<String> = [
        "protein", "proteins", "carb", "carbs", "carbohydrate", "carbohydrates", "fat", "fats", "fiber", "fibre", "calories", "kcal",
        "energy", "sodium", "saturated", "net", "proteinas", "proteina", "carbohidratos", "hidratos", "grasa", "grasas", "fibra"
    ]

    /// `line` trimmed, without a leading bullet ("-", "•", "✅", "→"; ``RecipeLineText/withoutBullet(_:)``). A
    /// keycap number is a list number ("1️⃣ Melt" is "1. Melt").
    nonisolated static func strippedBullet(_ line: String) -> String { RecipeLineText.withoutBullet(line) }

    /// The servings a line states ("serves 4", "makes 12 cookies", "servings: 6", "para 4 personas"),
    /// clamped into the importer's range, or nil when the line is not a servings line.
    nonisolated static func servingsCount(in foldedLine: String) -> Int? {
        if RecipeLineText.has(servingsSaid, in: foldedLine) { return RecipeSectionHeadings.servings(in: foldedLine) }
        if RecipeLineText.has(servingsAlone, in: foldedLine), let count = RecipeSectionHeadings.servings(in: foldedLine) { return count }
        guard let word = servingWords.first(where: { foldedLine == $0 || foldedLine.hasPrefix($0 + " ") || foldedLine.hasPrefix($0 + ":") }),
              foldedLine.count <= 40 else { return nil }
        let rest = RecipeSectionHeadings.withoutSizes(String(foldedLine.dropFirst(word.count)))
        if word != "para", let count = RecipeSectionHeadings.countOf(rest) { return count }
        guard let digits = rest.split(whereSeparator: { !$0.isNumber }).first, let count = Int(digits) else {
            // "Serves two".
            return word == "para" ? nil : RecipeSectionHeadings.servings(in: foldedLine)
        }
        return min(max(count, 1), RecipeWebImporter.maxImportedServings)
    }

    /// A line that says its servings in a sentence ("This serves 4 hungry people", "It's enough for 8", "Salen unas 35"), or about
    /// how many ("~14 servings"). A FROZEN matching input.
    nonisolated static let servingsSaid = #"^\W*(?:(?:this(?:\s+(?:one|recipe|dish))?|it|recipe)\s+(?:serves|feeds)|(?:(?:it['’]?s|this\s+is|makes|there['’]?s)\s+)?enough\s+for|salen|da\s+para)\s+[^.!?]{1,40}[.!]*$|^\s*~\s*\d{1,2}\s+(?:servings?|portions?)\W*$"#

    /// A servings line that opens with its count ("4 servings", "2 portions"). A FROZEN matching input.
    nonisolated static let servingsAlone = #"^\W*(?:for\s+)?\d{1,2}(?:\s*(?:-|–|to)\s*\d{1,2})?\s+(?:servings?|portions?|people|ppl|pax|diners|guests|dine-in\s+customers|raciones|porciones|personas|comensales)(?:\s+(?:with|con)\s+\p{L}+)?\W*$"#

    /// A numbered step's text ("1. Heat the oven", "2) Stir", "Step 3: Bake") or nil. A number then a period or a
    /// parenthesis then a space marks a step, never an amount ("1 cup").
    nonisolated static func numberedStep(_ line: String) -> String? {
        guard let range = RecipeLineText.range(of: #"^(?:\d{1,3}[.)](?:\s+|(?=\p{Lu}\p{L})|(?=\p{Ll}{3})(?!(?:cups?|tbsp|tsp|tablespoons?|teaspoons?|lbs?|grams?|lit(?:er|re)s?|taza|tazas|cdas?|cditas?)\b))|(?i:step|paso)\s*\d{1,2}\s*(?:[:.)–-]\s*|\s+))"#, in: line, caseless: false) else { return nil }
        let text = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
        let isWorded = line.first?.isLetter == true
        guard !text.isEmpty, isWorded || !RecipeWebImporter.startsWithAmount(text) else { return nil }
        return String(text.prefix(RecipeWebImporter.maxImportedStepTextCharacters))
    }

    /// Most words in an amount-less ingredient line, a title or a part heading.
    nonisolated static let maxPhraseWords = 8

    /// Whether an amount-less line under an ingredients heading reads as one ("salt to taste") rather
    /// than a sentence: at most eight words and no sentence end. An aside in brackets is not counted,
    /// however long: "salt, pepper (I never measure, go slowly because the cheese is salty)" is still
    /// an ingredient, and the bracket stays on its line for the person to read.
    nonisolated static func looksLikeIngredient(_ line: String) -> Bool {
        let withoutAside = RecipeLineText.replacing(#"\s*\([^()]*\)"#, in: line, with: "", caseless: false)
            .trimmingCharacters(in: .whitespaces)
        let plain = withoutAside.isEmpty ? line : withoutAside
        return wordCount(plain) <= maxPhraseWords && !plain.hasSuffix(".")
    }

    /// How many words `text` holds. A run of emoji or marks with no letter or digit in it is not a
    /// word: "Mac 'n Cheese 🎄❄️" is three.
    nonisolated static func wordCount(_ text: String) -> Int {
        text.split(separator: " ").reduce(0) { count, word in
            word.contains(where: { $0.isLetter || $0.isNumber }) ? count + 1 : count
        }
    }

    /// The food an amount-less line names (``RecipeLineFoods/reading(_:languages:)``): no parenthetical,
    /// nothing after a comma, no "to taste", "to serve" or "for frying".
    nonisolated static func unamountedFood(_ line: String) -> String {
        let food = RecipeLineFoods.reading(RecipeCardLines.withoutPrice(line), languages: .current).name
        return food.isEmpty ? line : food
    }
}
