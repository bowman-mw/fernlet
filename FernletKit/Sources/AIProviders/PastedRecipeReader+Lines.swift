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
        "serves", "servings", "serving", "makes", "yield", "yields",
        "raciones", "porciones", "rinde", "para"
    ]

    /// Most description lines kept as notes, and their characters.
    nonisolated static let maxNoteLines = 6
    nonisolated static let maxNoteCharacters = 1_000

    /// Most lines read (R2): the text is already capped at ``maxPastedCharacters``.
    nonisolated static let maxLinesRead = 400

    /// Reads `text` without the model: the first plain line is the name; a servings line sets the
    /// servings; a line that opens with an amount, or any line under an ingredients heading, is an
    /// ingredient; every other line after the first ingredient (or under a steps heading) is a step,
    /// and prose before it is the notes. A part's name in decoration marks ("~sauce~") is a heading:
    /// never an ingredient or a step. Nil when no ingredient line is found.
    nonisolated public static func readLineByLine(_ text: String, languages: InputLanguages = .current) -> PastedRecipeDraft? {
        /// Which part of the pasted recipe the reader is in: before any heading, under ingredients, or under steps.
        enum Section { case none, ingredients, steps }
        var section = Section.none
        var name = ""
        var servings = 1
        var ingredients: [PastedIngredientLine] = []
        var steps: [String] = []
        var notes: [String] = []
        let lines = text.split(whereSeparator: \.isNewline).prefix(maxLinesRead)
        for raw in lines {
            let decorated = RecipePartsReader.decoratedHeading(String(raw))
            let line = amountFirst(strippedBullet(decorated ?? String(raw)), languages: languages, isIngredient: section == .ingredients)
            guard !line.isEmpty else { continue }
            let folded = LanguagePack.folded(line.lowercased()).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            if ingredientHeadings.contains(folded) { section = .ingredients; continue }
            if stepHeadings.contains(folded) { section = .steps; continue }
            if let count = servingsCount(in: folded) { servings = count; continue }
            if decorated != nil {
                // "~caramelized onions~": the recipe's name when it comes first, else a part's name.
                if name.isEmpty && section == .none { name = String(line.prefix(RecipeWebImporter.maxImportedNameCharacters)) }
                continue
            }
            if let stepText = numberedStep(line) {
                steps.append(stepText)
                section = .steps
                continue
            }
            if section != .steps, let parsed = RecipeWebImporter.parseIngredientLine(line, languages: languages) {
                ingredients.append(PastedIngredientLine(
                    original: line, quantity: parsed.quantity, unit: parsed.unit, food: parsed.name))
                if section == .none { section = .ingredients }
                continue
            }
            // A bare mark ("~" alone above its amount) names no food.
            if section == .ingredients, !line.contains(where: \.isLetter) { continue }
            if section == .ingredients, readsAsMethod(line) {
                // "Drizzle the oil over the rice" under the ingredients is method, not food.
                steps.append(String(line.prefix(RecipeWebImporter.maxImportedStepTextCharacters)))
                continue
            }
            if section == .ingredients, ingredients.count < RecipeWebImporter.maxImportedIngredients,
               let unparsed = unparsedIngredient(line) {
                ingredients.append(unparsed)
                continue
            }
            if name.isEmpty && section == .none {
                name = String(line.prefix(RecipeWebImporter.maxImportedNameCharacters))
                continue
            }
            if line.hasSuffix(":") { continue }
            if section == .none {
                // Before any ingredient or heading: the recipe's description, not a step.
                if notes.count < maxNoteLines { notes.append(line) }
                continue
            }
            steps.append(String(line.prefix(RecipeWebImporter.maxImportedStepTextCharacters)))
        }
        guard !ingredients.isEmpty else { return nil }
        return PastedRecipeDraft(
            name: name, servings: servings,
            ingredients: Array(ingredients.prefix(RecipeWebImporter.maxImportedIngredients)),
            steps: Array(steps.prefix(RecipeWebImporter.maxImportedSteps)),
            reader: .lineByLine,
            notes: String(notes.joined(separator: "\n").prefix(maxNoteCharacters))
        )
    }

    /// Words that make a cooking verb before them an instruction ("drizzle THE oil", "season WITH salt").
    /// FROZEN matching inputs, English and Spanish.
    nonisolated static let methodWords: Set<String> = [
        "the", "with", "over", "on", "onto", "in", "into", "it", "them", "all", "your", "until", "con", "el", "la", "los", "las", "sobre"
    ]

    /// Whether an amount-less line opens with a cooking verb and goes on as an instruction ("Drizzle the
    /// oil over the rice", "Season with salt"). "Roast beef" and "drizzle of oil" are foods.
    nonisolated static func readsAsMethod(_ line: String) -> Bool {
        let words = LanguagePack.folded(line).split(separator: " ")
        guard words.count >= 3, let first = words.first, methodWords.contains(String(words[1])) else { return false }
        return RecipeLineKind.cookingVerbs.contains(String(first))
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
        guard !line.hasSuffix(":"), line.count <= RecipeWebImporter.maxImportedIngredientLineCharacters,
              looksLikeIngredient(line) else { return nil }
        return PastedIngredientLine(original: line, quantity: nil, unit: nil, food: unamountedFood(line))
    }

    /// A line that states its amount last, rewritten amount first: in parentheses ("Flour (250g)" reads
    /// "250g Flour" and "Eggs (2 medium)" reads "2 medium Eggs", the way video captions often list
    /// ingredients), or, for a line known to be an ingredient, a weight or volume with its unit
    /// ("Spaghetti 320 g", the way Italian recipe sites do). Any other line comes back unchanged: one that already opens with an amount, one
    /// whose parenthetical does not open with a digit ("Nutmeg (a dusting)"), a food longer than six
    /// words (a sentence), or a rewrite the ingredient parser still cannot read.
    nonisolated static func amountFirst(_ line: String, languages: InputLanguages, isIngredient: Bool = false) -> String {
        guard !RecipeWebImporter.startsWithAmount(line),
              let tail = line.range(of: #"\s*\((\d[^()]*)\)\s*$"#, options: .regularExpression)
                ?? (isIngredient ? trailingMeasure(in: line) : nil)
        else { return line }
        let food = line[line.startIndex..<tail.lowerBound].trimmingCharacters(in: .whitespaces)
        let amount = line[tail].trimmingCharacters(in: CharacterSet(charactersIn: "()").union(.whitespaces))
        let reordered = amount + " " + food
        guard !food.isEmpty, food.split(separator: " ").count <= 6,
              RecipeWebImporter.parseIngredientLine(reordered, languages: languages) != nil else { return line }
        return reordered
    }

    /// What opens a nutrition line ("Protein 40g"), which states no ingredient. FROZEN matching inputs.
    nonisolated static let nutritionWords: Set<String> = [
        "protein", "proteins", "carb", "carbs", "carbohydrate", "carbohydrates", "fat", "fats", "fiber", "fibre", "calories", "kcal",
        "energy", "sodium", "saturated", "net", "proteinas", "proteina", "carbohidratos", "hidratos", "grasa", "grasas", "fibra"
    ]

    /// Where a weight or volume ends a line of the form "Spaghetti 320 g"; nil when the line opens as a
    /// servings line ("Makes 500ml") or with a cooking verb ("Add the milk, 200 ml").
    nonisolated private static func trailingMeasure(in line: String) -> Range<String.Index>? {
        guard let first = LanguagePack.folded(line).split(whereSeparator: { !$0.isLetter }).first.map(String.init),
              !servingWords.contains(first), !nutritionWords.contains(first),
              !RecipeLineKind.cookingVerbs.contains(first) else { return nil }
        return line.range(of: #"(?i)\s+\d+(?:[.,]\d+)?\s*(?:g|kg|ml|cl|dl|l|oz|lb)\s*$"#, options: .regularExpression)
    }

    /// `line` trimmed, without a leading bullet ("-", "•", "*", "▢", "□", "·").
    nonisolated static func strippedBullet(_ line: String) -> String {
        var s = line.trimmingCharacters(in: .whitespaces)
        // R2: a bullet is a mark or two; stop after a few.
        for _ in 0..<4 {
            guard let first = s.first, "-•*▢□·–".contains(first) else { break }
            s = String(s.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return s
    }

    /// The servings a line states ("serves 4", "makes 12 cookies", "servings: 6", "para 4 personas"),
    /// clamped into the importer's range, or nil when the line is not a servings line.
    nonisolated static func servingsCount(in foldedLine: String) -> Int? {
        guard let word = servingWords.first(where: { foldedLine == $0 || foldedLine.hasPrefix($0 + " ") || foldedLine.hasPrefix($0 + ":") }),
              foldedLine.count <= 40 else { return nil }
        let rest = foldedLine.dropFirst(word.count)
        guard let digits = rest.split(whereSeparator: { !$0.isNumber }).first, let count = Int(digits) else { return nil }
        return min(max(count, 1), RecipeWebImporter.maxImportedServings)
    }

    /// A numbered step's text ("1. Heat the oven", "2) Stir") or nil. A number then a period or a
    /// parenthesis then a space marks a step, never an amount ("1 cup").
    nonisolated static func numberedStep(_ line: String) -> String? {
        guard let range = line.range(of: #"^\d{1,3}[.)]\s+"#, options: .regularExpression) else { return nil }
        let text = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !RecipeWebImporter.startsWithAmount(text) else { return nil }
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

    /// What ends an amount-less line without being its food. FROZEN matching inputs, lower case.
    nonisolated static let unamountedTails: [String] = [
        " to taste", " to serve", " to garnish", " for garnish", " for serving", " for frying", " for drizzling", " for topping",
        " as needed", " al gusto", " para servir", " para decorar", " para adornar"
    ]
    /// What opens an amount-less line without being its food. FROZEN matching inputs, lower case.
    nonisolated static let unamountedLeads: [String] = ["some ", "a little ", "a bit of ", "un poco de "]

    /// The food an amount-less line names: no parenthetical, nothing after a comma, no "to taste",
    /// "to serve" or "for frying".
    nonisolated static func unamountedFood(_ line: String) -> String {
        var s = line.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
        if let comma = s.range(of: ",") { s = String(s[s.startIndex..<comma.lowerBound]) }
        for tail in unamountedTails where s.lowercased().hasSuffix(tail) {
            s = String(s.dropLast(tail.count))
        }
        s = s.trimmingCharacters(in: .whitespaces)
        if let lead = unamountedLeads.first(where: { s.lowercased().hasPrefix($0) }), s.count > lead.count + 2 {
            s = String(s.dropFirst(lead.count))
        }
        return s.trimmingCharacters(in: .whitespaces)
    }
}
