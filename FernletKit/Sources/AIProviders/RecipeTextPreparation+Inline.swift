// RecipeTextPreparation+Inline.swift
// AIProviders
//
// Several things written on one line of a text that has its lines (2026-12-03): a method numbered, bulleted or dashed
// along one line ("Method: 1. Slice. 2. Fry."), a list behind its heading with no colon ("Ingredients 2 eggs, 1 lemon"),
// and a title or a sentence with the whole list behind it ("Easy dip - 8 oz cream cheese, 1 cup salsa"). Each is put on
// its own line, so that nothing of them is swallowed.

import Foundation
import FernletDomainModel

nonisolated extension RecipeTextPreparation {
    /// Fewest items of a run of marks along a line.
    static let fewestInline = 2
    /// Most items cut out of one line (R2).
    static let maxInline = 80

    /// The marks a list along a line is bulleted with. FROZEN.
    static let inlineBullet = #"\s*[•·▪‣◦●▢□☑✅✔➡👉🔸🔹▫◾◽✳➤►▶→➜★☆✦❖◆🟢🔴🟠🟡🟣⚪⚫🔘☐✓][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s+(?=\S)"#
    /// A step's number along a line, never an oven's mark ("gas 6. Glaze"). FROZEN.
    static let inlineNumber = #"(?:^|(?<=\s))(?<!\b(?i:gas|mark)\s)(?:(?i:step|paso)\s+)?(\d{1,2})(?:\s?[.):]|-(?=\s))\s*(?=[\p{L}¿¡\d¼½¾⅓⅔⅛])"#

    /// `text` as the steps or items marked along it; itself when none are.
    static func inlineApart(_ text: String) -> [String] {
        guard PastedRecipeReader.wordCount(text) >= 3, !RecipeLineText.isNote(text), !RecipeLineNoise.isMacros(text), !RecipeCardLines.isTagline(text), !RecipeCardLines.isFurniture(text) else { return [text] }
        return numbersApart(text) ?? bulletsApart(text) ?? dashesApart(text) ?? barsApart(text) ?? [text]
    }

    /// "1. Slice. 2. Fry it. 3. Serve": numbers that count up from the first, which opens the line or is 1.
    private static func numbersApart(_ text: String) -> [String]? {
        let numbers = RecipeLineText.ranges(of: inlineNumber, group: 1, in: text, limit: maxInline)
        guard numbers.count >= fewestInline else { return nil }
        var starts: [String.Index] = []
        var expected: Int?
        for range in numbers {
            guard let value = Int(text[range]) else { continue }
            let opens = text[..<range.lowerBound].allSatisfy { !$0.isLetter && !$0.isNumber } || RecipeLineText.has(#"^(?:step|paso)\s*$"#, in: String(text[..<range.lowerBound]))
            guard value == expected ?? (opens ? value : 1) else { continue }
            let start = text[..<range.lowerBound].range(of: #"(?i)(?:step|paso)\s+$"#, options: [.regularExpression])?.lowerBound ?? range.lowerBound
            starts.append(start)
            expected = value + 1
        }
        guard starts.count >= fewestInline else { return nil }
        var pieces = [String(text[..<starts[0]])]
        for (index, start) in starts.enumerated() { pieces.append(String(text[start..<(index + 1 < starts.count ? starts[index + 1] : text.endIndex)])) }
        return cleaned(pieces)
    }

    /// "• Slice it • Fry it", "• 2 eggs • 1 lemon".
    private static func bulletsApart(_ text: String) -> [String]? {
        guard RecipeLineText.ranges(of: inlineBullet, in: text, limit: maxInline).count >= fewestInline else { return nil }
        let pieces = cleaned(RecipeLineText.replacing(inlineBullet, in: text, with: "\n").split(separator: "\n").map(String.init))
        let telling = pieces.filter { RecipeWebImporter.startsWithAmount($0) || RecipeLineKind.isInstruction($0) }.count
        let opens = text.first.map { RecipeLineText.bulletMarks.contains($0) || RecipeLineText.isPictograph($0) } ?? false
        return telling >= fewestInline || (opens && pieces.count >= 3 && pieces.allSatisfy { PastedRecipeReader.wordCount($0) <= 6 }) ? pieces : nil
    }

    /// "- 2 eggs - 1 lemon", "-2 eggs -1 lemon", "- Slice it - Fry it": a line that opens with a dash and goes on with them.
    private static func dashesApart(_ text: String) -> [String]? {
        let pattern = #"(?:^|\s)[-–](?:\s+(?=[\p{L}\d¼½¾⅓⅔⅛])|(?=\d))"#
        guard RecipeLineText.has("^[-–]", in: text), RecipeLineText.ranges(of: pattern, in: text, limit: maxInline).count >= fewestInline else { return nil }
        let pieces = cleaned(RecipeLineText.replacing(pattern, in: text, with: "\n").split(separator: "\n").map(String.init))
        let telling = pieces.filter { RecipeWebImporter.startsWithAmount($0) || RecipeLineKind.isInstruction($0) }.count
        return pieces.count >= fewestInline && telling * 2 >= pieces.count ? pieces : nil
    }

    /// "1 lb shrimp | 8 oz linguine | 1 lemon", "Boil it. | Drain it. | Serve.": bars between three items or more.
    private static func barsApart(_ text: String) -> [String]? {
        guard text.count <= RecipeMethodSteps.maxCharacters else { return nil }
        let pieces = cleaned(text.components(separatedBy: " | "))
        guard pieces.count > fewestInline, pieces.count <= maxInline else { return nil }
        let telling = pieces.filter { RecipeWebImporter.startsWithAmount($0) || RecipeLineKind.isInstruction($0) }.count
        return telling >= fewestInline && telling * 2 >= pieces.count ? pieces : nil
    }

    private static func cleaned(_ pieces: [String]) -> [String] {
        pieces.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains { $0.isLetter || $0.isNumber } }
    }

    // MARK: - A title and its list

    /// Most words of a title before the list on its own line.
    static let mostTitleWords = 8

    /// `lines` with the first of them that holds a title, or sentences, and the whole list apart; only where no line of the
    /// text opens the list before it.
    static func listBehindTitle(_ lines: [Line], languages: InputLanguages) -> [Line] {
        for (start, line) in lines.enumerated() where !line.isBlank && !line.isNote && !RecipeCardLines.isServingsLine(line.text) {
            let heading = RecipeSectionHeadings.reading(of: line.text)
            // The list has its own line.
            if heading?.kind == .ingredients || RecipeWebImporter.startsWithAmount(line.text) { return lines }
            // Notes and a method hold no list.
            if heading?.kind == .steps || heading?.kind == .notes || heading?.kind == .leftOut { return lines }
            guard heading == nil, !line.isDecorated, let apart = titleApart(line.text, languages: languages) else { continue }
            return lines[..<start] + apart.map { Line(text: $0, isBulleted: false, section: line.section) } + lines[(start + 1)...]
        }
        return lines
    }

    /// A line's title, its list and what is said behind that, each a line; nil when it holds no list of two measured foods
    /// or more.
    private static func titleApart(_ text: String, languages: InputLanguages) -> [String]? {
        guard !RecipeLineKind.isInstruction(text), !RecipeLineNoise.isMacros(text), !RecipeCardLines.isFurniture(text), !RecipeCardLines.isTagline(text), RecipeTimesCard.pieces(of: text) == nil, PastedRecipeReader.numberedStep(text) == nil else { return nil }
        let sentences = RecipeMethodSteps.sentences(text)
        if sentences.count >= 2, let list = sentences.firstIndex(where: { RecipeWebImporter.startsWithAmount($0) && foods($0, languages: languages) >= minParagraphAmounts }) {
            return cleaned([sentences[..<list].joined(separator: " "), sentences[list], sentences[(list + 1)...].joined(separator: " ")])
        }
        let tokens = text.split(separator: " ").prefix(RecipePostCaption.maxTokens).map(String.init)
        guard let first = RecipePostCaption.amountStarts(tokens).min(), first > 0 else { return nil }
        let title = tokens[..<first].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "-–—:|, ").union(.whitespaces))
        let list = tokens[first...].joined(separator: " ")
        let isMarked = tokens[first - 1].last.map { "-–—:|".contains($0) } ?? false
        guard PastedRecipeReader.wordCount(title) <= mostTitleWords, title.contains(where: \.isLetter), !title.hasSuffix("."),
              foods(list, languages: languages) >= (isMarked ? fewestInline : minParagraphAmounts) else { return nil }
        // "Lemon Leeks INGREDIENTS 2 leeks, 1 lemon": the heading between them.
        if let last = title.split(separator: " ").last.map(String.init), PastedRecipeReader.ingredientHeadings.contains(LanguagePack.folded(last)), title.count > last.count {
            return cleaned([title.dropLast(last.count).trimmingCharacters(in: .whitespaces), RecipePartsReader.ingredientsHeadingLine] + RecipeMethodSteps.sentences(list))
        }
        // "You need 2 eggs, 1 lemon …" is a heading and its list.
        if let heading = RecipeSectionHeadings.reading(of: title), heading.kind == .ingredients { return [RecipePartsReader.ingredientsHeadingLine, list] }
        // Amounts said in a sentence are no list.
        let last = LanguagePack.folded(title).split { !$0.isLetter }.last.map(String.init) ?? ""
        guard !RecipeLineText.has(#"[.!?]\s+\p{L}"#, in: title), !RunOnCaption.sayingWords.contains(last), !RecipeNarrative.takingVerbs.contains(last), !RecipeNameLine.isSentence(title) || isMarked else { return nil }
        return cleaned([title] + RecipeMethodSteps.sentences(list))
    }

    /// As much of a stretch as is asked whether it is a list.
    private static let mostListCharacters = 400

    /// How many measured foods a stretch lists, at least as far as three.
    private static func foods(_ list: String, languages: InputLanguages) -> Int {
        let first = String((RecipeMethodSteps.sentences(list).first ?? list).prefix(mostListCharacters))
        let pieces = RecipeLineSeveral.amountPieces(first, languages: languages).count
        guard pieces < minParagraphAmounts else { return pieces }
        return max(pieces, RunOnCaption(first, languages: languages).items().filter { RecipeLineSeveral.holdsFood($0, languages: languages) }.count)
    }

    // MARK: - Numbered names and foods

    /// `lines` with a step's label alone on its line put in front of the step ("STEP 1" over "Heat the oil"), and steps
    /// numbered by a bare figure given its full stop ("1 Put the potatoes in a pan").
    static func labelsJoined(_ lines: [Line]) -> [Line] {
        var changed: [Line] = []
        var label: String?
        for line in lines {
            if !line.isNote, let found = RecipeLineText.groups(#"^(?:step|paso)\s*(\d{1,2})\W*$"#, in: line.text)?[1] {
                label = found
                continue
            }
            var kept = line
            if let number = label, !line.isBlank, !line.isNote {
                if PastedRecipeReader.numberedStep(line.text) == nil { kept.text = number + ". " + line.text }
                label = nil
            }
            changed.append(kept)
        }
        // "1 Put", "1/ Heat", "1- Fry", "1.- Corta", "1: Mix".
        let pattern = #"^(\d{1,2})(?:\s*[/:]\s*|\s*\.?\s*[-–]\s*|\s+)(?=\p{Lu}\p{L})"#
        let bare = changed.indices.filter { index in
            guard !changed[index].isNote, let found = RecipeLineText.groups(pattern, in: changed[index].text, caseless: false), let whole = found[0] else { return false }
            return RecipeLineKind.isInstruction(String(changed[index].text.dropFirst(whole.count)))
        }
        let numbers = bare.compactMap { RecipeLineText.groups(pattern, in: changed[$0].text, caseless: false)?[1].flatMap(Int.init) }
        guard numbers.count >= fewestInline, zip(numbers, numbers.dropFirst()).allSatisfy({ $0 < $1 }) else { return changed }
        // Among them one whose verb is not known is one too.
        let others = changed.indices.filter { index in
            guard index > bare[0], index < bare[bare.count - 1], !bare.contains(index), !changed[index].isNote, let number = RecipeLineText.groups(pattern, in: changed[index].text, caseless: false)?[1].flatMap(Int.init) else { return false }
            return !numbers.contains(number) && number > numbers[0] && number < numbers[numbers.count - 1] && changed[index].text.hasSuffix(".")
        }
        for index in bare + others { changed[index].text = RecipeLineText.replacing(pattern, in: changed[index].text, with: "$1. ", caseless: false) }
        return changed
    }

    /// What a dish of several is labelled before its name ("Recipe 2: Protein Balls", "Monday: Sheet Pan Sausage"). FROZEN.
    static let dishLabel = #"^(?:(?:recipe|meal|dish|dinner|lunch|breakfast|snack|receta)\s*\d{0,2}|day\s*\d{1,2}|monday|tuesday|wednesday|thursday|friday|saturday|sunday|lunes|martes|miercoles|jueves|viernes|sabado|domingo)\s*[:.–-]\s*(?=\p{Lu})"#

    /// `lines` with a heading that numbers what it heads ("Layer 2 – Fruit & jelly") marked as one over its list.
    static func numberedHeadings(_ lines: [Line]) -> [Line] {
        var changed = lines
        for index in lines.indices where !lines[index].isNote && !lines[index].text.hasSuffix(":") && RecipeLineText.has(PastedRecipeReader.numberedHeading, in: lines[index].text) {
            guard lines.indices.contains(index + 1), RecipeWebImporter.startsWithAmount(lines[index + 1].text) else { continue }
            changed[index].text += ":"
        }
        return changed
    }

    /// The days a week's plan is labelled by. FROZEN.
    static let weekday = #"^\W*(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|lunes|martes|miercoles|jueves|viernes|sabado|domingo)\b"#

    /// Most words in a dish's name or a food that is numbered.
    static let mostNumberedWords = 6

    /// `lines` with the number off a dish's name that stands over its list ("1. Teriyaki Salmon" over "4 salmon fillets"), and
    /// off the foods of a list numbered under its heading; there a keycap that does not count up is the food's amount.
    static func numbersOffNames(_ lines: [Line]) -> [Line] {
        let pattern = #"^(\d{1,2})[.)]\s+(?=\p{L})"#
        var changed = lines
        var isList = false
        var run: [Int] = []
        // The numbers of a list's lines: foods with an amount behind theirs count too.
        var numbers: [Int] = []
        func close() {
            let counts = numbers == Array(1...max(1, numbers.count))
            for index in run { changed[index].text = counts ? RecipeLineText.replacing(pattern, in: lines[index].text, with: "") : RecipeLineText.replacing(pattern, in: lines[index].text, with: "$1 ") }
            (run, numbers) = ([], [])
        }
        for index in lines.indices where !lines[index].isNote {
            if isList, let number = RecipeLineText.groups(#"^(\d{1,2})[.)]\s"#, in: lines[index].text)?[1].flatMap(Int.init) { numbers.append(number) }
            if let heading = RecipeSectionHeadings.reading(of: lines[index].text) {
                close()
                isList = heading.kind == .ingredients
                continue
            }
            if RecipeLineText.has(dishLabel, in: LanguagePack.folded(lines[index].text).count == lines[index].text.count ? lines[index].text : "") {
                let name = RecipeLineText.replacing(dishLabel, in: lines[index].text, with: "")
                guard PastedRecipeReader.wordCount(name) <= RecipePartsReader.maxTitleWords, !RecipeWebImporter.startsWithAmount(name) else { continue }
                // "MONDAY – Lemon herb chicken & rice" over its list: the day's dish heads its part.
                let next = lines[(index + 1)...].first { !$0.isBlank && !$0.isNote }
                let isDay = RecipeLineText.has(weekday, in: LanguagePack.folded(lines[index].text))
                // A day with a method of its own is a dish of its own, which the dishes' reader finds.
                let block = lines[(index + 1)...].prefix { !$0.isBlank }
                let cooks = block.contains { RecipeLineKind.isInstruction($0.text) && !RecipeWebImporter.startsWithAmount($0.text) }
                changed[index].text = isDay && !cooks && next.map { RecipeWebImporter.startsWithAmount($0.text) } == true && !name.hasSuffix(":") ? name + ":" : name
                continue
            }
            guard let step = PastedRecipeReader.numberedStep(lines[index].text), RecipeLineText.has(pattern, in: lines[index].text), PastedRecipeReader.wordCount(step) <= mostNumberedWords, !RecipeLineKind.isInstruction(step), !step.hasSuffix(".") else {
                if let step = PastedRecipeReader.numberedStep(lines[index].text), !isList || !RecipeWebImporter.startsWithAmount(step) { run = [] }
                continue
            }
            if isList { run.append(index); continue }
            let next = lines[(index + 1)...].first { !$0.isBlank && !$0.isNote }
            if let next, RecipeWebImporter.startsWithAmount(next.text), PastedRecipeReader.numberedStep(next.text) == nil {
                changed[index].text = step
            }
        }
        close()
        return changed
    }
}
