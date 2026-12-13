// RecipeTimesCard.swift
// AIProviders
//
// The line of a recipe card that states its times ("Prep: 15 min", "Prep: 15 min | Cook: 20 min | Serves 4",
// "Cooking time" over "20 mins"; 2026-12-03). "Prep", "Cooking" and "Preparation" are also what a method is
// headed by, so every line of a card is asked here first: what stands behind the word decides.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeTimesCard` pins them.

import Foundation
import FernletDomainModel

/// Reads a recipe card's times. See the file header.
nonisolated enum RecipeTimesCard {
    /// What a time is called.
    static let labels: [String] = [
        "prep", "preparation", "cook", "cooking", "oven", "total", "rest", "resting", "chill", "chilling", "active", "inactive", "hands-on", "hands on", "ready in", "ready", "bake", "baking", "additional", "marinating", "marinate",
        "rise", "rising", "proofing", "soak", "soaking", "freeze", "freezing", "cooling", "time", "duration", "takes", "preparacion", "coccion", "elaboracion", "tiempo", "reposo", "horneado", "listo en"
    ]
    /// How hard a recipe is, and for whom it is.
    static let difficulties: Set<String> = [
        "easy", "very easy", "medium", "moderate", "hard", "difficult", "intermediate", "advanced", "beginner", "simple", "super easy", "more effort", "a challenge", "facil", "muy facil", "media", "dificil", "intermedia",
        "vegetarian", "vegan", "gluten-free", "gluten free", "dairy-free", "dairy free", "nut-free", "nut free", "egg-free", "keto", "paleo", "low-carb", "low carb", "vegetariano", "vegana", "sin gluten"
    ]
    /// What else a card states behind a colon.
    static let facts: Set<String> = ["difficulty", "level", "skill", "skill level", "course", "cuisine", "category", "cost", "author", "diet", "dificultad", "categoria", "cocina", "autor"]
    /// What servings are called over their count.
    static let servingsLabels: Set<String> = ["servings", "serves", "yield", "makes", "raciones", "porciones", "portions"]
    /// A length of time, as a pattern. FROZEN.
    static let time = #"(?:about\s|approx\.?\s|around\s|under\s|~\s?)?\d[\d./½¼¾]*(?:\s?(?:-|–|to|a)\s?\d[\d./½¼¾]*)?(?:\s\d/\d)?\s?(?:mins?|minutes?|minutos?|hours?|hrs?|hr|h|horas?|m|days?|dias?)\b\.?(?:\s?(?:,|and|y)?\s?\d{1,2}(?:\s?(?:-|–)\s?\d{1,2})?\s?(?:mins?|minutes?|minutos?|m)\b\.?)?(?:\s?(?:plus|\+|y|and)\s[\p{L}\d\s]{2,40})?"#
    /// The space before a label and its colon, as a pattern.
    private static let beforeLabel: String = {
        let times = labels.filter { $0 != "time" }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return "\\s(?=(?:" + times + ")(?:\\stime)?\\s?(?::|\\d))|\\s(?=(?:serves|servings?|makes|yields?|feeds|raciones|porciones|comensales|" + facts.sorted().joined(separator: "|") + ")\\s?(?::|\\d))|\\s(?=(?:easy|medium|moderate|hard|facil|media|dificil)(?:\\s|$))|(?<=\\d|people|servings|mins|min|hrs|hr)\\s(?=time\\s?:)"
    }()
    /// Most pieces of a card on one line (R2), and most words in what one states.
    static let maxPieces = 10
    /// Fewest emoji that part a line's pieces.
    private static let fewestMarks = 2
    static let maxFactWords = 6

    /// The pieces of `line` when it is a card's and at least one states a time, servings among them; nil for any
    /// other line.
    static func pieces(of line: String) -> [String]? {
        guard !RecipeLineText.isProse(line) else { return nil }
        // "⏲ 45 min 🍽 serves 4 🌱 vegan": an emoji in front of each piece parts them.
        let marked = line.filter { RecipeLineText.isPictograph($0) }.count >= fewestMarks ? String(line.map { RecipeLineText.isPictograph($0) ? "|" : $0 }) : line
        let text = RecipeLineText.withoutBullet(RecipeLineText.withoutEmoji(marked))
        let parted = RecipeLineText.replacing(beforeLabel, in: text, with: "\u{1E}")
        let cut = RecipeLineText.replacing(#"\s?[|•·;/]\s?|,\s(?=\p{L})|\s[-–—]\s(?=\p{L})"#, in: parted, with: "\u{1E}")
        let pieces = cut.split(separator: "\u{1E}").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-–—•·,;. ").union(.whitespaces)) }.filter { !$0.isEmpty }
        // "Cook 20 minutes" alone is a step, and so is "Bake 20 minutes, cool 10 minutes"; beside "Prep 10 minutes" or
        // another of a card's pieces it is a time.
        let saysMore = pieces.count > 1 && pieces.contains { isTimeAlone($0) || isFact($0) || isLabelledTime($0, isAlone: true) }
        let isTime = { (piece: String) -> Bool in isLabelledTime(piece, isAlone: !saysMore) }
        // "45 min, serves 4": a time with no label before the servings. One that opens on its servings has its own reading.
        let isPlain = pieces.first.map(isTimeAlone) ?? false && pieces.dropFirst().contains { PastedRecipeReader.servingsCount(in: LanguagePack.folded($0)) != nil }
        guard pieces.count <= maxPieces, !line.hasSuffix(".") || pieces.count > 1, isPlain || pieces.contains(where: isTime),
              pieces.allSatisfy({ isTime($0) || isFact($0) || isTimeAlone($0) || (pieces.count > 1 && isBareTime($0)) }) else { return nil }
        return pieces
    }

    /// Whether `line` is only a time's label ("Prep:", "Cook time"), whose value stands on another line.
    static func isLabel(_ line: String) -> Bool {
        let folded = RecipeLineNoise.bare(line)
        return labels.contains { folded == $0 || folded == $0 + " time" || folded == "tiempo de " + $0 }
    }

    /// Whether `text` opens with a length of time ("20 min, plus rising").
    static func opensWithTime(_ text: String) -> Bool {
        RecipeLineText.has("^" + time + #"(?!\w)"#, in: LanguagePack.folded(String(text.prefix(RecipeLineText.maxLineCharacters))))
    }

    /// Whether `line` is only what servings are called, whose count stands on the next line.
    private static func isServingsLabel(_ line: String) -> Bool {
        servingsLabels.contains(RecipeLineNoise.bare(line))
    }

    /// Whether `line` is only a length of time ("15 mins", "1 hr 20 min").
    static func isTimeAlone(_ line: String) -> Bool {
        RecipeLineText.has("^" + time + #"\W*$"#, in: LanguagePack.folded(RecipeLineText.withoutEmoji(line)).trimmingCharacters(in: .whitespaces))
    }

    /// Whether a piece is a time with its label ("Prep: 15 min", "Cook time 20 minutes", "Chill: overnight").
    private static func isLabelledTime(_ piece: String, isAlone: Bool) -> Bool {
        let folded = LanguagePack.folded(piece)
        guard let label = labels.first(where: { folded.hasPrefix($0) && folded.dropFirst($0.count).first?.isLetter != true }) else { return false }
        guard !isAlone || !(RecipeLineKind.opensStep(label) || RecipeLineKind.instructionVerbs.contains(label)) || RecipeLineText.has(#"^\s?(?:time\b|[:=])"#, in: String(folded.dropFirst(label.count))) else { return false }
        let rest = RecipeLineText.replacing(#"^\s?(?:time|de\s\p{L}+)?\s?[:=–—-]?\s?"#, in: String(folded.dropFirst(label.count)), with: "")
        return isTimeAlone(rest) || ["overnight", "none", "0"].contains(rest)
    }

    /// Whether a piece is a time's label and its figure, its unit left out ("Prep 20" beside "Cook 1hr").
    private static func isBareTime(_ piece: String) -> Bool {
        let folded = LanguagePack.folded(piece)
        guard let label = labels.first(where: { folded.hasPrefix($0) && folded.dropFirst($0.count).first?.isLetter != true }) else { return false }
        return RecipeLineText.has(#"^\s?(?:time)?\s?[:=]?\s?\d{1,3}$"#, in: String(folded.dropFirst(label.count)))
    }

    /// Whether a piece states servings, how hard it is, or another of a card's facts.
    private static func isFact(_ piece: String) -> Bool {
        let folded = LanguagePack.folded(piece).trimmingCharacters(in: CharacterSet(charactersIn: ":. "))
        if difficulties.contains(folded) || RecipeCardLines.isFact(piece) || PastedRecipeReader.servingsCount(in: folded) != nil || RecipeSectionHeadings.servings(in: folded) != nil { return true }
        guard let colon = folded.firstIndex(of: ":") else { return false }
        return facts.contains(folded[..<colon].trimmingCharacters(in: .whitespaces)) && PastedRecipeReader.wordCount(String(folded[colon...])) <= maxFactWords
    }

    /// What a recipe makes, under the label that says so: about a count, or a measure ("About 8 cups", "2 1/2 cups"). FROZEN.
    static let madeValue = #"^(?:(?:about|approx\.?|approximately|around|roughly|unos|unas|~)\s*(?:\d|[½¼¾⅓⅔⅛])[\d\s./½¼¾⅓⅔⅛–-]*(?:\s?\p{L}+){0,2}|(?:\d|[½¼¾⅓⅔⅛])[\d\s./½¼¾⅓⅔⅛–-]*\s?(?:cups?|quarts?|pints?|oz|ounces?|lbs?|pounds?|g|kg|ml|l|lit(?:er|re)s?|dozen|doz|tazas?))\W*$"#

    /// A count on its own, or of something ("6", "12 cookies"). FROZEN.
    static let servingsCount = #"^\d{1,2}(?:\s?[-–]\s?\d{1,2})?(?:\s\p{L}+)?$"#

    /// Whether a label says what a recipe makes, which may be a measure, and not how many it serves.
    private static func isMade(_ label: String) -> Bool { ["yield", "makes"].contains(RecipeLineNoise.bare(label)) }

    /// `raw` with a label and its value on the next line as one line ("Prep" over "15 mins", "Servings" over "6").
    static func joined(_ raw: [String]) -> [String] {
        var lines: [String] = []
        for (index, line) in raw.enumerated() {
            if let last = lines.last, index > 0, isLabel(last), isTimeAlone(line) {
                lines[lines.count - 1] = last.trimmingCharacters(in: CharacterSet(charactersIn: ": ")) + ": " + line
            } else if let last = lines.last, isServingsLabel(last), RecipeLineText.has(madeValue, in: line), isMade(last) || !RecipeLineText.has(servingsCount, in: line) {
                lines[lines.count - 1] = last.trimmingCharacters(in: CharacterSet(charactersIn: ": ")) + ": " + line
            } else if let last = lines.last, isServingsLabel(last), RecipeLineText.has(servingsCount, in: line) {
                lines[lines.count - 1] = "Serves " + line
            } else {
                lines.append(line)
            }
        }
        return lines
    }
}
