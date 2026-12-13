// RecipeTwoAmounts.swift
// AIProviders
//
// A recipe line that states its amount twice, in two units (owner, 2026-12-03): "1 cup | 200 g sugar", "1 lb 450g
// mince", "113g/1 stick butter", "3 bananas / 350 g", "flour: 250 g or 2 cups". The second amount was left in the
// food's name, and two amounts side by side were added up. Such a line is written as the line parser knows it, the
// second amount in a bracket behind the first, where it is the same food's other amount.
//
// Two amounts side by side are a sum only when both are of one system and the second is the smaller unit ("1 cup 2
// tbsp", "1 lb 4 oz"); a metric one beside a household one is the same amount again, and so are two that are near.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeTwoAmounts` pins them.

import Foundation
import FernletDomainModel

/// Puts a line's second amount in a bracket behind its first. See the file header.
nonisolated enum RecipeTwoAmounts {
    /// What may stand between two amounts of one food, its group; a bracket, a hedge or nothing may too.
    static let joiner = #"^\s*([/|=≈~;,–—-]|\b(?:or|o|aka|a\.k\.a\.|equals?|equal\s+to|is)\b)?\s*(\(|\[)?\s*((?:about|approx(?:imately|\.)?|around|roughly|circa|ca\.?|~|≈|=)\s*)?(?=\d)"#
    /// What adds the second amount to the first.
    static let adds = #"^\s*(?:\+|&|plus\b|and\b|y\b|m[aá]s\b)"#
    /// What a package's size stands before, so a line of sizes is the package's.
    static let packages: Set<String> = ["can", "cans", "tin", "tins", "jar", "jars", "bag", "bags", "box", "boxes", "bottle", "bottles", "carton", "cartons", "pack", "packs", "package", "packages", "packet", "packets", "pkg", "tub", "tubs", "block", "blocks", "container", "containers", "pouch", "pouches", "log", "logs", "brick", "bricks"]
    /// Counts that say nothing of the food: the weight beside one is the amount.
    static let shapeWords: Set<String> = ["stick", "sticks", "knob", "knobs", "pat", "pats"]
    /// Counts that name no food by themselves, beside those.
    static let countsOfFood: Set<String> = ["bunch", "bunches", "sprig", "sprigs", "bulb", "bulbs"]
    /// Most amounts of one food on a line (R2).
    static let maxAmounts = 4
    /// How near two amounts are to be one written twice.
    static let nearness = 0.7...1.3

    /// One amount read from a line.
    struct Amount: Equatable {
        /// As the line writes it, without a hedge.
        var text: String
        /// Its number, and its unit when it is a mass or a volume; a counted thing has none.
        var value: Double
        var unit: RecipeUnit?
        /// The word it counts by.
        var word: String
        /// Whether it says "about".
        var isHedged = false

        /// The amount as the line parser reads it.
        var written: String { unit.map { RecipeLineAmounts.text(of: value) + " " + $0.rawValue } ?? text }
    }

    /// The amounts a line opens with, and the rest of it.
    struct Run: Equatable {
        var amounts: [Amount]
        var rest: String
        /// Whether every amount after the first stands in one bracket, as the parser knows it.
        var isBracketed: Bool
    }

    // MARK: - A line

    /// `line`, which opens with an amount, with its second amount in a bracket behind the first; unchanged when it
    /// states one, or two that add up.
    static func canonical(_ line: String, languages: InputLanguages) -> String {
        guard line.first?.isNumber == true, !RecipeLineText.isProse(line) else { return line }
        if let run = run(of: line, languages: languages), run.amounts.count >= 2 {
            let food = withoutOf(run.rest)
            if let first = food.first(where: { !$0.isWhitespace }), first.isLetter || first == "(" {
                let word = LanguagePack.folded(String(food.prefix { $0.isLetter }))
                let isPackage = packages.contains(word) && run.amounts.allSatisfy { $0.unit != nil }
                let isShape = run.amounts.first.map { shapeWords.contains($0.word) } ?? false
                return isPackage || (run.isBracketed && !isShape) ? line : composed(run.amounts, food: food)
            }
        }
        return weighed(line) ?? behindFood(line, languages: languages) ?? line
    }

    /// A line that names its food first and then states its amount twice ("flour: 250 g or 2 cups", "butter 113g / 1/2
    /// cup"), with the amounts first; nil for any other.
    static func amountsFirst(_ line: String, languages: InputLanguages) -> String? {
        let text = RecipeWebImporter.foldingVulgarFractions(line).trimmingCharacters(in: .whitespaces)
        guard !RecipeLineText.isProse(text), let found = RecipeLineText.groups(#"^([@\p{L}][^\d()\[\]]{0,60}?)(?:\s*[-–—:=,]\s*|\s+)(\d.*)$"#, in: text), let food = found[1]?.trimmingCharacters(in: .whitespaces), let amounts = found[2],
              PastedRecipeReader.wordCount(food) <= PastedRecipeReader.maxFoodWords, RecipeTrailingAmount.mayBeFood(text), !RecipeLineNoise.isMacros(text),
              let run = run(of: amounts, languages: languages), run.amounts.count >= 2, run.amounts.contains(where: { $0.unit != nil }) else { return nil }
        let tail = run.rest.trimmingCharacters(in: .whitespaces)
        guard tail.isEmpty || tail.hasPrefix(",") || tail.hasPrefix("(") else { return nil }
        let written = composed(run.amounts, food: food) + (tail.isEmpty || tail.hasPrefix(",") ? tail : " " + tail)
        return RecipeWebImporter.parseIngredientLine(written, languages: languages) == nil ? nil : written
    }

    /// Whether `words` are an amount with no food: figures, units, counts and what joins them ("1 stick /", "1 lb").
    static func isAmountAlone(_ words: [String], languages: InputLanguages) -> Bool {
        let text = RecipeWebImporter.foldingVulgarFractions(words.joined(separator: " "))
        guard let run = run(of: text, languages: languages) else { return false }
        let rest = RecipeLineText.replacing(joiner.replacingOccurrences(of: #"(?=\d)"#, with: "$"), in: run.rest, with: "", caseless: true)
        return rest.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Whether `word` only says what a food is counted by or sold in.
    static func namesNoFood(_ word: String) -> Bool {
        shapeWords.contains(word) || packages.contains(word) || countsOfFood.contains(word)
    }

    // MARK: - Reading

    /// The amounts `line` opens with; nil when it opens with none that is measured or counted by a word.
    static func run(of line: String, languages: InputLanguages) -> Run? {
        guard let first = amount(at: line, languages: languages) else { return nil }
        var run = Run(amounts: [first.amount], rest: first.rest, isBracketed: true)
        var isClosed = false
        for _ in 1..<maxAmounts {
            guard !RecipeLineText.has(adds, in: run.rest), let join = RecipeLineText.groups(joiner, in: run.rest), let whole = join[0] else { break }
            let after = String(run.rest.dropFirst(whole.count))
            guard let next = amount(at: after, languages: languages), let last = run.amounts.last else { break }
            let word = (join[1] ?? "").lowercased(), opens = join[2] != nil
            if !opens, addsUp(last, next.amount, by: word) { return nil }
            run.isBracketed = run.isBracketed && (join[2] == "(" || (run.amounts.count >= 2 && !isClosed))
            run.rest = next.rest
            if let close = RecipeLineText.range(of: #"^\s*[)\]]"#, in: next.rest) {
                run.rest = String(next.rest[close.upperBound...])
                isClosed = true
            } else if opens, !holdsMore(next.rest, languages: languages) {
                return nil
            }
            var amount = next.amount
            amount.isHedged = join[3] != nil || ["~", "≈"].contains(word)
            run.amounts.append(amount)
        }
        return run
    }

    /// Whether another amount follows inside the bracket.
    private static func holdsMore(_ rest: String, languages: InputLanguages) -> Bool {
        guard let join = RecipeLineText.groups(joiner, in: rest), let whole = join[0] else { return false }
        return amount(at: String(rest.dropFirst(whole.count)), languages: languages) != nil
    }

    /// Whether the second amount is added to the first or is the end of its range, so the line is left as it is.
    private static func addsUp(_ first: Amount, _ second: Amount, by word: String) -> Bool {
        guard let one = first.unit, let other = second.unit else { return false }
        if ["-", "–", "—"].contains(word), one == other { return true }
        guard word.isEmpty || word == ",", one.dimension == other.dimension, isMetric(one) == isMetric(other) else { return false }
        guard let ratio = ratio(first, second) else { return false }
        return ratio < nearness.lowerBound
    }

    /// The second amount as a share of the first, when both are masses or both are volumes.
    private static func ratio(_ first: Amount, _ second: Amount) -> Double? {
        guard let one = first.unit, let other = second.unit else { return nil }
        for table in [RecipeLineAmounts.teaspoons, RecipeLineAmounts.grams] {
            if let a = table[one], let b = table[other], first.value > 0, a > 0 { return second.value * b / (first.value * a) }
        }
        return nil
    }

    private static func isMetric(_ unit: RecipeUnit) -> Bool {
        [.gram, .kilogram, .milligram, .milliliter, .liter].contains(unit)
    }

    /// One amount at the start of `text`, measured or counted by a word, and what stands behind it.
    private static func amount(at text: String, languages: InputLanguages) -> (amount: Amount, rest: String)? {
        let pattern = RecipeLineText.kept("two amounts " + languages.languages.map(\.rawValue).joined(separator: " ")) {
            let measured = RecipeUnit.spellings(languages: languages).filter { $0.value.dimension == .mass || $0.value.dimension == .volume }.keys
            let words = Set(measured).union(RecipeLineAmounts.spellings.filter { $0.key.count > 1 && RecipeUnit.englishSpellings[$0.value.unit] != nil }.keys).union(RecipeCountNoun.words.keys).union(shapeWords).union(["clove", "cloves"])
            let units = words.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
                .map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: #"\s+"#) }.joined(separator: "|")
            return "^(" + RecipeLineAmounts.number + #")(?:\s?(?:-|–|to)\s?"# + RecipeLineAmounts.number + #")?\s?-?\s?("# + units + #")\.?(?![\p{L}\d])"#
        }
        guard let found = RecipeLineText.groups(pattern, in: text), let whole = found[0], let value = found[1].flatMap(RecipeLineAmounts.value), let said = found[2] else { return nil }
        let word = LanguagePack.folded(said).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let extra = RecipeLineAmounts.spellings[word]
        let unit = RecipeUnit.spellings(languages: languages)[word] ?? extra.flatMap { RecipeUnit.englishSpellings[$0.unit] }
        let isMeasured = unit.map { $0.dimension == .mass || $0.dimension == .volume } ?? false
        let isFirst = Amount(text: whole.trimmingCharacters(in: .whitespaces), value: value * (extra?.factor ?? 1), unit: isMeasured ? unit : nil, word: word)
        return (isFirst, String(text.dropFirst(whole.count)))
    }

    // MARK: - Writing

    /// The amounts and the food as the parser knows them: the first, and the one that says most beside it in a bracket.
    private static func composed(_ amounts: [Amount], food: String) -> String {
        guard let first = amounts.first else { return food }
        let others = Array(amounts.dropFirst())
        let isMetricWeight = { (amount: Amount) -> Bool in amount.unit == .gram || amount.unit == .kilogram }
        let weight = others.first(where: isMetricWeight) ?? others.first { $0.unit?.dimension == .mass }
        let bracket = { (amount: Amount) -> String in "(" + (amount.isHedged ? "about " : "") + amount.written + ")" }
        guard first.unit != nil else {
            guard let measured = weight ?? others.first(where: { $0.unit != nil }) else { return first.text + " " + food }
            // "1 stick / 113 g butter" is 113 g of butter.
            return shapeWords.contains(first.word) ? measured.written + " (" + first.text + ") " + food : first.text + " " + bracket(measured) + " " + food
        }
        let other = (first.unit?.dimension == .volume ? others.first(where: isMetricWeight) : nil) ?? others.first { $0.unit != nil } ?? others.first
        return first.text + (other.map { " " + bracket($0) } ?? "") + " " + food
    }

    /// A weight, as a pattern. FROZEN.
    static let weight = #"(?:about\s+|approx\.?\s+|~\s*)?\d+(?:[.,]\d+)?\s?(?:g|gr|grs|grams?|gramos?|kg|kilos?|oz|ounces?|lbs?|pounds?)\b\.?"#
    /// How what is done with a food opens, behind its weight ("450g diced fine", "200g, cut in coins"). FROZEN.
    static let doneOpeners: Set<String> = ["cut", "in", "into", "broken", "torn", "each", "apiece", "per", "a", "cada", "total", "left", "kept", "en", "picado", "picada", "pelado", "pelada"]
    /// What says a weight is of one ("150g each", "200 g apiece", "a piece"). FROZEN.
    static let eachOne = #"^(?:each(?:\s+one)?|apiece|per\s+(?:piece|item|one)|a\s+piece|cada\s+un[oa])\b"#
    /// Words beside those that say only how. FROZEN.
    static let doneWords: Set<String> = ["fine", "thick", "thin", "small", "large", "and", "or", "skin", "on", "off", "white", "part", "parts", "only"]

    /// Whether what stands behind a comma is only the weight of the food before it ("3 onions, 450g, diced fine").
    static func isWeightBehind(_ right: String, mark: Substring) -> Bool {
        guard mark.contains(","), let found = RecipeLineText.groups("^\\s*(?:" + weight + ")(.*)$", in: right), let rest = found[1] else { return false }
        return endsWeight(rest)
    }

    /// Whether what stands behind a weight is no food: nothing, a comma, or what is done with it.
    private static func endsWeight(_ rest: String) -> Bool {
        // "7g (1 packet) instant yeast": behind its other amount in a bracket.
        let text = RecipeLineText.replacing(#"^\s*\([^()]*\)"#, in: rest, with: "").trimmingCharacters(in: .whitespaces)
        guard let first = text.first, first != ",", first != ";" else { return true }
        let words = LanguagePack.folded(String(text.prefix { $0 != "," && $0 != "(" })).split { !$0.isLetter && $0 != "-" }.map(String.init)
        guard let word = words.first else { return true }
        // "450g diced fine", never "1 lb shredded mozzarella".
        return doneOpeners.contains(word) || words.allSatisfy { RecipeLineFoods.preparation.contains($0) || RecipeLineFoods.adverbs.contains($0) || doneWords.contains($0) }
    }

    /// "3 onions, 450g, diced fine", "2 large eggs 100 g, beaten": a count of a food and its weight, which goes in a bracket.
    private static func weighed(_ line: String) -> String? {
        guard !RecipeLineText.isProse(line), let found = RecipeLineText.groups("^(\\d[\\d\\s./]*\\s\\p{L}[^,()\\[\\]\\d]{1,40}?)(,\\s*|\\s+)(" + weight + ")(.*)$", in: line), let food = found[1], let mark = found[2], let weight = found[3], let rest = found[4] else { return nil }
        let tail = rest.trimmingCharacters(in: .whitespaces)
        // With no comma before the weight, one behind it.
        guard endsWeight(tail), mark.contains(",") || tail.hasPrefix(","), !tail.isEmpty, RecipeLineText.has(#"\p{L}{3}"#, in: food) else { return nil }
        // "4 chicken breasts, 150g each": the weight of one.
        if let each = RecipeLineText.range(of: eachOne, in: tail) {
            let after = tail[each.upperBound...].trimmingCharacters(in: .whitespaces)
            return food.trimmingCharacters(in: .whitespaces) + " (" + weight + " each)" + (after.isEmpty || after.hasPrefix(",") ? after : ", " + after)
        }
        return food.trimmingCharacters(in: .whitespaces) + " (" + weight + ")" + (tail.hasPrefix(",") ? tail : ", " + tail)
    }

    /// "3 bananas / 350 g", "1 cup flour = 125 g", "2 eggs 100g": the second amount behind the food, put in a bracket;
    /// nil when the line ends in none, or in one that is another's.
    private static func behindFood(_ line: String, languages: InputLanguages) -> String? {
        let pattern = #"^(\d[^()\[\]]*?\p{L}[^()\[\]\d]*?)(?:\s*([/|=≈~–—-]|\b(?:or|aka|equals?)\b)\s*|\s+)((?:about|approx(?:imately|\.)?|around|roughly|~|≈)\s*)?(\d[\d\s./-]*\p{L}+\.?)$"#
        guard let found = RecipeLineText.groups(pattern, in: line), let before = found[1], let said = found[4], let second = amount(at: said, languages: languages), second.rest.isEmpty, second.amount.unit != nil,
              !RecipeLineText.has(#"(?:[+&]|\b(?:plus|and|y))\s*$"#, in: before), namesFood(before, languages: languages) else { return nil }
        var amount = second.amount
        amount.isHedged = found[3] != nil
        if let first = run(of: before, languages: languages)?.amounts.first, let ratio = ratio(first, amount), !nearness.contains(ratio) { return nil }
        return before.trimmingCharacters(in: .whitespaces) + " (" + (amount.isHedged ? "about " : "") + amount.written + ")"
    }

    /// Whether the words before a last amount name a food, and no macro.
    private static func namesFood(_ text: String, languages: InputLanguages) -> Bool {
        let words = LanguagePack.folded(text).split { !$0.isLetter }.map(String.init)
        guard let last = words.last, !RecipeLineNoise.macroWords.contains(last) else { return false }
        return words.contains { $0.count > 2 && !RecipeLineAmounts.isUnit($0, languages: languages) && !RecipeLineFoods.preparation.contains($0) }
    }

    private static func withoutOf(_ text: String) -> String {
        RecipeLineText.replacing(#"^\s*(?:,\s*)?(?:of\s+)?"#, in: text, with: "")
    }
}
