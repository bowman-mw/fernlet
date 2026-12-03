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
        "serves", "servings", "serving", "makes", "feeds", "yield", "yields",
        "raciones", "porciones", "rinde", "para"
    ]

    /// Most description lines kept as notes, and their characters.
    nonisolated static let maxNoteLines = 6
    nonisolated static let maxNoteCharacters = 1_000

    /// Most lines read (R2): the text is already capped at ``maxPastedCharacters``.
    nonisolated static let maxLinesRead = 400

    /// Reads `text` without the model, over its prepared lines (``RecipeTextPreparation``): a short title
    /// among the opening lines is the name; a servings line sets the servings; a line that opens with an
    /// amount, or any line under an ingredients heading, is an ingredient, or several when it names
    /// several foods; every other line after the first ingredient (or under a steps heading) is a step,
    /// and the rest of the opening is the notes. A part's name is a heading: never an ingredient or a
    /// step. Nil when no ingredient line is found.
    nonisolated public static func readLineByLine(_ text: String, languages: InputLanguages = .current) -> PastedRecipeDraft? {
        let lines = RecipeTextPreparation.lines(of: text, languages: languages).filter { !$0.isEmpty }.prefix(maxLinesRead)
        var reading = RecipeLineReading(isNarrative: RecipeNarrative.isNarrative(Array(lines), languages: languages), languages: languages)
        for (index, line) in lines.enumerated() {
            reading.take(line, next: index + 1 < lines.count ? lines[index + 1] : nil)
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
        if let parsed = RecipeWebImporter.parseIngredientLine(original, languages: languages),
           inList || RecipeWebImporter.startsWithAmount(original) || parsed.unitReading.isMeasured {
            var read = PastedIngredientLine(original: original, quantity: parsed.quantity, unit: parsed.unit, food: parsed.name)
            read.isDoubted = isMoreOrLess(original)
            return read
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
        guard words.count >= 2, let first = words.first, words[1] != RecipeLineKind.measureJoiner else { return false }
        if RecipeLineKind.plainVerbs.contains(first) { return true }
        guard words.count >= 3, RecipeLineKind.opensStep(first) else { return false }
        return words.dropFirst().contains { methodWords.contains($0) }
    }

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
        guard !RecipeWebImporter.startsWithAmount(line), !opensWithNumberWord(line, languages: languages) else { return line }
        guard let tail = line.range(of: #"\s*\((\d[^()]*)\)\s*$"#, options: .regularExpression) else {
            return isIngredient ? RecipeTrailingAmount.first(line, languages: languages) ?? line : line
        }
        let food = line[line.startIndex..<tail.lowerBound].trimmingCharacters(in: .whitespaces)
        let amount = line[tail].trimmingCharacters(in: CharacterSet(charactersIn: "()").union(.whitespaces))
        let reordered = amount + " " + food
        guard !food.isEmpty, food.split(separator: " ").count <= maxFoodWords, !RecipeLineNoise.isMacros(line), RecipeLineNoise.withoutMacroNotes(line) == line,
              RecipeWebImporter.parseIngredientLine(reordered, languages: languages) != nil else {
            return isIngredient ? RecipeTrailingAmount.first(line, languages: languages) ?? line : line
        }
        return reordered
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
        if RecipeLineText.has(servingsAlone, in: foldedLine), let count = RecipeSectionHeadings.servings(in: foldedLine) { return count }
        guard let word = servingWords.first(where: { foldedLine == $0 || foldedLine.hasPrefix($0 + " ") || foldedLine.hasPrefix($0 + ":") }),
              foldedLine.count <= 40 else { return nil }
        let rest = foldedLine.dropFirst(word.count)
        guard let digits = rest.split(whereSeparator: { !$0.isNumber }).first, let count = Int(digits) else {
            // "Serves two".
            return word == "para" ? nil : RecipeSectionHeadings.servings(in: foldedLine)
        }
        return min(max(count, 1), RecipeWebImporter.maxImportedServings)
    }

    /// A servings line that opens with its count ("4 servings", "2 portions"). A FROZEN matching input.
    nonisolated static let servingsAlone = #"^\W*\d{1,2}(?:\s*(?:-|–|to)\s*\d{1,2})?\s+(?:servings?|portions?|people|raciones|porciones|personas)\W*$"#

    /// A numbered step's text ("1. Heat the oven", "2) Stir", "Step 3: Bake") or nil. A number then a period or a
    /// parenthesis then a space marks a step, never an amount ("1 cup").
    nonisolated static func numberedStep(_ line: String) -> String? {
        guard let range = line.range(
            of: #"^(?:\d{1,3}[.)]\s+|(?i:step|paso)\s*\d{1,2}\s*(?:[:.)–-]\s*|\s+))"#, options: .regularExpression) else { return nil }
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
        let withoutAside = line.replacingOccurrences(of: #"\s*\([^()]*\)"#, with: "", options: .regularExpression)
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
        let food = RecipeLineFoods.reading(line, languages: .current).name
        return food.isEmpty ? line : food
    }
}
