// ChineseRecipeText.swift
// AIProviders
//
// Recipes written in Chinese (owner pick 2026-12-30). Chinese puts no spaces between words, lists foods with "、" on one
// line, states the amount before or after the food ("200克鸡胸肉", "鸡胸肉200克") and numbers its steps "第一步" or "①",
// so the rules `ForeignRecipeText` breaks a European caption with find nothing. This reads the same three things, the
// headings, the ingredients with their amounts, and the steps, with the words of `RecipeSourceWords.chinese`.
//
// Used twice: by the translate-first path, for a Chinese recipe in an app shown in another language, and by
// `PastedRecipeReader.readLineByLine`, for one in the app shown in Chinese, which nothing translates.
//
// Traditional characters are read as their Simplified twins; every line keeps the writer's own for the review.

import Foundation
import FernletDomainModel

/// Splits, sorts and reads a Chinese recipe's text. See the file header.
nonisolated enum ChineseRecipeText {
    /// Most characters in an ingredient line that states an amount, and in one that states none.
    static let maxAmountCharacters = 30
    static let maxPlainCharacters = 10
    /// Fewest sentences in an unnumbered method line for each to be a step.
    static let fewestSentences = 2

    /// The Chinese word table.
    private static var words: RecipeSourceWords { .chinese }

    // MARK: - Lines

    /// Which part of the recipe the lines have reached.
    private enum Section { case none, ingredients, steps }

    /// The lines of `text` and what each is, as ``ForeignRecipeText/lines(of:words:)`` gives for other languages.
    static func lines(of text: String) -> [ForeignRecipeText.Line] {
        var section = Section.none
        var result: [ForeignRecipeText.Line] = []
        // R2: at most `ForeignRecipeText.maxLines`.
        for raw in broken(text).split(whereSeparator: \.isNewline).prefix(ForeignRecipeText.maxLines) {
            let line = PastedRecipeReader.strippedBullet(String(raw)).trimmingCharacters(in: .whitespaces)
            guard line.contains(where: \.isLetter) else { continue }
            for (piece, kind) in read(line, section: &section) {
                result.append(ForeignRecipeText.Line(original: piece, text: piece, kind: kind))
            }
        }
        return result
    }

    private static func read(_ line: String, section: inout Section) -> [(String, ForeignRecipeText.Kind)] {
        if let headings = headings(in: line, section: &section) { return headings.map { (line, $0) } }
        if let rest = ForeignRecipeText.afterStepNumber(line) {
            // "1. 鸡胸肉 200克": a numbered ingredient list, until a line that is no amount.
            if section != .steps, rest.count <= maxAmountCharacters, let amount = amount(of: rest), !amount.isToTaste {
                section = .ingredients
                return [(rest, .ingredient(amount))]
            }
            section = .steps
            return [(line, .text)]
        }
        if section == .steps { return sentences(line).map { ($0, .text) } }
        // "调料:" names a part of the list.
        if line.hasSuffix(":") { return [(line, .text)] }
        if let foods = listed(line, inList: section == .ingredients) {
            section = .ingredients
            return foods
        }
        if line.count <= maxAmountCharacters, !endsASentence(line), let amount = amount(of: line), section == .ingredients || !amount.isToTaste {
            section = .ingredients
            return [(line, .ingredient(amount))]
        }
        if section == .ingredients, line.count <= maxPlainCharacters, !endsASentence(line) { return [(line, .ingredient(nil))] }
        // A sentence under the list, with no heading between: the method has begun.
        if section == .ingredients { section = .steps }
        return [(line, .text)]
    }

    /// The readers' headings a line is, or nil: "食材:", "材料(2人份)", "做法", "4人份".
    private static func headings(in line: String, section: inout Section) -> [ForeignRecipeText.Kind]? {
        let simplified = simplified(line).trimmingCharacters(in: CharacterSet(charactersIn: ": 【】[]《》").union(.symbols))
        let name = RecipeLineText.replacing(#"\s*\([^()]*\)\s*$"#, in: simplified, with: "", caseless: false)
        let served = servings(in: simplified) ?? servings(in: String(simplified.dropFirst(name.count)))
        let serving = served.map { [ForeignRecipeText.Kind.heading("Serves \($0)")] } ?? []
        if words.ingredientHeadings.contains(name) {
            section = .ingredients
            return [.heading("Ingredients:")] + serving
        }
        if words.stepHeadings.contains(name) {
            section = .steps
            return [.heading("Method:")]
        }
        return serving.isEmpty || name != simplified && !name.isEmpty ? nil : serving
    }

    /// How many a line serves ("4人份", "份量:2-3人", "(两人份)"); nil when it says anything else.
    static func servings(in text: String) -> Int? {
        let spaced = ChineseTextSpacing.spaced(simplified(text), splittingFoods: false)
        let openers = words.servingOpeners.joined(separator: "|"), nouns = words.servingNouns.joined(separator: "|")
        let pattern = "^\\W*(?:(?:" + openers + ")\\W*)?(\\d{1,3})(?:\\s*[-~]\\s*\\d{1,3})?\\s*(?:" + nouns + ")\\W*$"
        guard let range = RecipeLineText.range(of: pattern, in: spaced, caseless: false),
              let count = spaced[range].split(whereSeparator: { !$0.isNumber }).first.flatMap({ Int($0) }) else { return nil }
        return min(max(count, 1), RecipeWebImporter.maxImportedServings)
    }

    /// The foods of a line that lists several ("鸡胸肉200克、西兰花1颗、盐适量"), or nil for one that does not: at least two
    /// state an amount, they are half of the line or more, and none is a sentence.
    private static func listed(_ line: String, inList: Bool) -> [(String, ForeignRecipeText.Kind)]? {
        guard !line.contains("。") || line.hasSuffix("。") else { return nil }
        for separators in ["、,，;；。", "、,，;；。 "] {
            // R2: bounded by the line's own marks.
            let pieces = outsideBrackets(line, splitAt: Set(separators)).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.contains(where: \.isLetter) }
            guard pieces.count >= 2, pieces.allSatisfy({ $0.count <= maxAmountCharacters }) else { continue }
            let read = pieces.map { amount(of: $0) }
            let stated = read.filter { $0 != nil }.count
            let isAllFoods = inList && pieces.allSatisfy { $0.count <= maxPlainCharacters / 2 }
            guard stated >= 2 && stated * 2 >= pieces.count || isAllFoods && separators.last != " " else { continue }
            return zip(pieces, read).map { ($0, .ingredient($1)) }
        }
        return nil
    }

    private static func outsideBrackets(_ line: String, splitAt separators: Set<Character>) -> [String] {
        var pieces = [""], depth = 0
        // R2: bounded by the line.
        for character in line {
            if character == "(" { depth += 1 } else if character == ")" { depth = max(0, depth - 1) }
            if depth == 0, separators.contains(character) { pieces.append("") } else { pieces[pieces.count - 1].append(character) }
        }
        return pieces
    }

    /// An unnumbered method line as its sentences, when it holds several.
    private static func sentences(_ line: String) -> [String] {
        let marked = RecipeLineText.replacing(#"(?<=[。!！])\s*(?=[^。!！)”])"#, in: line, with: "\n", caseless: false)
        let parts = marked.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count >= fewestSentences ? parts : [line]
    }

    private static func endsASentence(_ line: String) -> Bool { line.last.map { "。!！?？.".contains($0) } ?? false }

    /// `text` with a line for each heading, numbered step and bullet.
    private static func broken(_ text: String) -> String {
        var s = RecipePostCaption.withoutTrailingTags(halfWidth(text))
        // "①" and its kin, 1 to 20.
        for number in 1...20 {
            guard let mark = Unicode.Scalar(0x245F + number) else { continue }
            s = s.replacingOccurrences(of: String(Character(mark)), with: "\n\(number). ")
        }
        // "第三步:", R2: the longest numeral first.
        for number in stride(from: 20, through: 1, by: -1) {
            s = RecipeLineText.replacing("第(?:\(numeral(number))|\(number))步\\s*[:、,，.]?\\s*", in: s, with: "\n\(number). ", caseless: false)
        }
        let headings = (words.ingredientHeadings + words.partOpeners + words.stepHeadings).flatMap { [$0, traditional($0)] }
            .sorted { $0.count > $1.count }.joined(separator: "|")
        let rules: [(String, String)] = [
            (#"[ \t]*[•·▪‣◦●▢□☑✅✔➡👉🔸🔹▫◾◽✳➤►▶→➜★☆✦❖◆◇■🟢🔴🟠🟡🟣⚪⚫🔘☐✓][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s*"#, "\n"),
            // A gap between two foods is a line; between a food and its amount it is a column.
            (#"(?:\t| {2})\s*(?![\d¼½¾⅓⅔一二两三四五六七八九十半适少])"#, "\n"),
            ("[【\\[《]\\s*((?:" + headings + ")(?:\\([^()\\n]{0,12}\\))?)\\s*[】\\]》]\\s*:?\\s*", "\n$1:\n"),
            ("(?<![\\p{L}\\p{N}])((?:" + headings + ")(?:\\s*\\([^()\\n]{0,12}\\))?\\s*:)\\s*", "\n$1\n"),
            // "…切块。2.热锅": a new number inside a line, and one at its start with no space after it.
            (#"(?<=[。;；!！\s])(\d{1,2})\s*[.、)]\s*(?=\p{Han})"#, "\n$1. "),
            (#"(?m)^\s*(?:步骤|步驟)?\s*(\d{1,2})\s*[.、):]\s*(?=[^\d\s])"#, "$1. ")
        ]
        // R2: a fixed list of rules.
        for (pattern, template) in rules { s = RecipeLineText.replacing(pattern, in: s, with: template, caseless: false) }
        return s
    }

    // MARK: - Amounts

    /// The amount a Chinese line states, and its food; nil when it states none.
    static func amount(of line: String) -> ForeignRecipeLine.Amount? {
        let text = tidied(String(line.prefix(ForeignRecipeLine.maxCharacters)))
        // "鸡胸肉1块(约200克)": the weight in the brackets is the better amount; any other bracket is a remark.
        if let bracket = RecipeLineText.range(of: #"\([^()]*\)"#, in: text, caseless: false) {
            let outer = text.replacingCharacters(in: bracket, with: " ")
            let inner = stated(in: String(text[bracket].dropFirst().dropLast()))
            let whole = amount(of: outer)
            guard var weight = inner, ["g", "kg", "ml", "l"].contains(weight.unit), weight.food.isEmpty else { return whole }
            weight.food = whole?.food ?? cleaned(outer)
            return weight.food.isEmpty ? nil : weight
        }
        return stated(in: text)
    }

    /// The amount of a line with no brackets.
    private static func stated(in text: String) -> ForeignRecipeLine.Amount? {
        if !text.contains(where: \.isNumber), let phrase = words.toTaste.first(where: { text.contains($0) }) {
            let food = cleaned(text.replacingOccurrences(of: phrase, with: ""))
            if !food.isEmpty { return ForeignRecipeLine.Amount(number: "", unit: "", isToTaste: true, isAssumed: false, food: food) }
        }
        var spaced = ChineseTextSpacing.spaced(text, splittingFoods: false)
        // "3 个 鸡蛋" is a bare count: the measure word says nothing the food does not.
        spaced = RecipeLineText.replacing("(?<=[\\d¼½¾⅓⅔]) (?:" + countWords + ")(?= |$)", in: spaced, with: "", caseless: false)
        // "姜 5-6 片": a range behind its food goes in front, where a range is read.
        spaced = RecipeLineText.replacing(#"^(\D*\p{Han}) (\d+(?:\.\d+)?-\d+(?:\.\d+)?)((?: \S+)?)$"#, in: spaced, with: "$2$3 $1", caseless: false)
        // "10 分钟", "180 度": a time or a heat, never an amount.
        guard RecipeLineText.range(of: "[\\d¼½¾⅓⅔] ?(?:" + notAmounts.joined(separator: "|") + ")", in: spaced, caseless: false) == nil,
              var amount = ForeignRecipeLine.stated(in: spaced, words: words) else { return nil }
        amount.food = cleaned(amount.food)
        return amount.food.isEmpty && !text.allSatisfy({ !$0.isLetter }) && amount.unit.isEmpty ? nil : amount
    }

    /// Words after a number that make it a time, a heat, a size or a count of people. FROZEN matching inputs.
    static let notAmounts = [
        "分钟", "小时", "秒", "度", "℃", "°", "天", "次", "厘米", "毫米", "cm", "人", "岁", "点", "月", "年", "步", "遍", "千卡", "大卡", "成", "倍", "%"
    ]

    /// The pack's count words, longest first, as a pattern.
    private static let countWords: String = {
        let pack = LanguagePack.pack(for: .chinese)
        let each = pack?.unitSpellings.filter { $0.value == .each }.map(\.key) ?? []
        return ((pack?.countWords ?? []).subtracting(RecipeSourceWords.chinese.measures.keys) + each).sorted { ($0.count, $0) > ($1.count, $1) }
            .joined(separator: "|")
    }()

    /// `line` in Simplified characters with its number written one way: "1又1/2杯" → "1 1/2杯", "2~3个" → "2-3个",
    /// "一杯半" → "1.5杯", "生抽:2勺" → "生抽 2勺", "约200克" → "200克".
    private static func tidied(_ line: String) -> String {
        let numeral = "[\\d一二两三四五六七八九十半]"
        var s = simplified(line)
        // R2: nine digits.
        for (digit, value) in zip("一二三四五六七八九", 1...9) {
            let spelt = value == 2 ? "[二两]" : String(digit)
            s = RecipeLineText.replacing("(?:\(spelt)|(?<![\\d.])\(value))\\s*(杯|斤|公斤|大勺|小勺|勺|汤匙|茶匙|碗|个|根|块)半", in: s, with: "\(value).5$1", caseless: false)
        }
        let steps: [(String, String)] = [
            (#"(?<=\d)\s*又\s*(?=\d+/\d)"#, " "),
            (#"(?<=\d)\s*(?:~|—+|–|至|到|或)\s*(?=\d)"#, "-"),
            ("(?:大约|大概|约|各)\\s*(?=" + numeral + ")", " "),
            (#"左右|上下"#, ""),
            ("(?<=[\\p{L})])\\s*[:…\\-–—]+\\s*(?=" + numeral + ")", " ")
        ]
        for (pattern, template) in steps { s = RecipeLineText.replacing(pattern, in: s, with: template, caseless: false) }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func cleaned(_ food: String) -> String {
        food.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    // MARK: - The app's own language

    /// An ingredient line as the English-measured line the importer reads, its food kept in Chinese: "鸡胸肉200克" →
    /// "200 g 鸡胸肉". A line with no Chinese in it, or no amount, comes back as it is.
    static func importable(_ line: String) -> String {
        guard ChineseTextSpacing.holdsHan(line), let amount = amount(of: line), !amount.isToTaste, !amount.food.isEmpty else { return line }
        return amount.english(food: amount.food)
    }

    /// The recipe a Chinese text holds, read line by line; nil when no ingredient is found.
    static func draft(of text: String) -> PastedRecipeDraft? {
        guard ChineseTextSpacing.holdsHan(text) else { return nil }
        var name = "", servings = 1, notes: [String] = [], steps: [String] = [], ingredients: [PastedIngredientLine] = []
        var isMethod = false
        // R2: bounded by the capped lines.
        for line in lines(of: text) {
            switch line.kind {
            case .heading("Ingredients:"): isMethod = false
            case .heading("Method:"): isMethod = true
            case .heading(let said): servings = said.split(separator: " ").last.flatMap { Int($0) } ?? servings
            case .ingredient(let amount): ingredients.append(ingredient(line.original, amount))
            case .text:
                if line.original.hasSuffix(":") { continue }
                if isMethod || !ingredients.isEmpty || ForeignRecipeText.afterStepNumber(line.original) != nil {
                    steps.append(ForeignRecipeText.afterStepNumber(line.original) ?? line.original)
                } else if name.isEmpty {
                    name = RecipeNameLine.name(line.original.trimmingCharacters(in: CharacterSet(charactersIn: "【】《》[]# ").union(.symbols)))
                } else {
                    notes.append(line.original)
                }
            }
        }
        guard !ingredients.isEmpty else { return nil }
        return PastedRecipeDraft(
            name: name, servings: servings, ingredients: Array(ingredients.prefix(RecipeWebImporter.maxImportedIngredients)),
            steps: steps, reader: .lineByLine, notes: String(notes.joined(separator: "\n").prefix(PastedRecipeReader.maxNoteCharacters)))
    }

    private static func ingredient(_ original: String, _ amount: ForeignRecipeLine.Amount?) -> PastedIngredientLine {
        guard let amount, !amount.isToTaste,
              let parsed = RecipeWebImporter.parseIngredientLine(amount.english(food: amount.food), languages: .englishOnly) else {
            return PastedIngredientLine(original: original, quantity: nil, unit: nil, food: amount?.food ?? cleaned(original))
        }
        var line = PastedIngredientLine(
            original: original, quantity: parsed.quantity, unit: parsed.unit, food: amount.food.isEmpty ? parsed.name : amount.food)
        line.isDoubted = amount.isAssumed
        return line
    }

    // MARK: - Characters

    /// Full-width digits, letters, colons and brackets as their half-width twins. "，" and "。" stay as written.
    private static func halfWidth(_ text: String) -> String {
        String(text.map { character -> Character in
            guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return character }
            switch scalar.value {
            case 0x3000, 0xA0: return " "
            case 0x301C, 0xFF5E: return "~"
            case 0xFF08, 0xFF09, 0xFF0E...0xFF1A, 0xFF21...0xFF3A, 0xFF41...0xFF5A:
                return Unicode.Scalar(scalar.value - 0xFEE0).map(Character.init) ?? character
            default: return character
            }
        })
    }

    private static func simplified(_ text: String) -> String {
        let half = halfWidth(text)
        return half.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? half
    }

    private static func traditional(_ text: String) -> String {
        text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text
    }

    /// 1 to 20 in Chinese numerals.
    private static func numeral(_ number: Int) -> String {
        let digits = ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]
        guard number >= 10 else { return digits[number] }
        return (number >= 20 ? "二" : "") + "十" + digits[number % 10]
    }
}
