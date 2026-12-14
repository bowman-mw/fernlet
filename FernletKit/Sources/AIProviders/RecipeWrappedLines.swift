// RecipeWrappedLines.swift
// AIProviders
//
// A recipe printed in a column and copied as text (2026-12-13): a photographed card, a cookbook page or a slide gives one
// line for each PRINTED line, so "800g tinned plum" / "tomatoes" is two lines and every reader behind took each for a thing
// of its own. Here the lines are put back whole, once, before any reader looks at them.
//
// Two questions, in this order:
//
// 1. Is the text set to a column? A line that opens in lower case behind one that has not ended goes on from it only
//    because the column was full. So nearly all of those must stand behind a FULL line: one its next word would not have fit
//    on. A list typed in lower case has them behind lines of any length, and is left alone.
// 2. Does this line go on from the one before? Never at a bullet, a number or a heading. Always inside a broken word or an
//    open bracket, or behind a word that needs another ("with", "for 20"). Else only behind a full line: one that opens in
//    lower case does, one that opens with a figure or a capital only inside an instruction that has not ended.
//
// `PictureRecipeText` and `PictureRecipeColumns` know from their boxes whether a line is full, and ask the same second
// question. Every word is a FROZEN matching input: `LocalizationBoundaryTests.frozenRecipeWrappedLines` pins them.

import Foundation
import FernletDomainModel

/// Puts the wrapped lines of a printed column back together. See the file header.
nonisolated enum RecipeWrappedLines {
    /// The narrowest and the widest column a card, a page or a slide is set to, in characters.
    static let narrowest = 16
    static let widest = 72
    /// The widest of a narrow one, where a title of three words is set on two lines.
    static let narrow = 30
    /// The share of the column a line and the next word must pass for the line to be full: print is not evenly spaced.
    static let fullShare = 0.86
    /// Fewest lines that go on for a text to be set to a column, and the share of them that must stand behind a full line.
    static let fewestWraps = 2
    static let wrapShare = 0.75
    /// Most words in each line of a title set on two.
    static let mostTitleWords = 5

    /// Words that need another behind them: a line that ends on one has not ended.
    static let openEnds: Set<String> = [
        "and", "or", "with", "of", "to", "for", "in", "into", "the", "a", "an", "at", "until", "from", "about", "plus", "by", "on", "onto", "over", "then", "if", "as", "is",
        "are", "your", "per", "each", "some", "any", "than", "when", "while", "it", "approx", "roughly", "another", "through", "&", "+",
        "y", "o", "de", "con", "en", "la", "el", "los", "las", "para", "hasta", "un", "una", "por", "al", "del", "sin", "unos", "unas", "durante"
    ]
    /// First halves of words that keep their hyphen ("long-" / "grain rice").
    static let keptHalves: Set<String> = [
        "all", "bone", "skin", "long", "short", "low", "full", "half", "semi", "self", "extra", "free", "medium", "non", "oven", "heavy", "well", "stir", "deep", "pre", "dry", "cold", "hot",
        "sun", "air", "pan", "store", "ready", "home", "thick", "thin", "fine", "quick", "slow", "egg", "fat", "sugar", "gluten", "dairy", "firm", "flat", "hard", "soft", "good", "one", "two", "three",
        "four", "five", "six", "eight", "ten", "day", "whole", "stone", "corn", "freshly", "finely", "bite", "salt", "sea", "boil", "no", "pea", "five-spice"
    ]
    /// A part's label before its own list ("CUSTARD: 300ml"), which no line goes on with. FROZEN.
    static let label = #"^\p{L}[\p{L} ]{1,24}:\s"#
    /// A page's number alone, and with the running words beside it ("112", "86 COOKIES & BARS", "PIES & BAKES 87"). FROZEN.
    static let pageHead = #"^(?:\d{1,3}|(?:[3-9]\d|[1-9]\d\d)\s+\p{Lu}[\p{Lu}&' -]{3,40}|\p{Lu}[\p{Lu}&' -]{3,40}\s+[1-9]\d{1,2})$"#
    static let pageFoot = #"^(?:\d{1,3}|\d{1,3}\s+[|•·-]?\s*\p{Lu}[\p{Lu}&' -]{3,40}|\p{Lu}[\p{Lu}&' -]{3,40}\s+[|•·-]?\s*\d{1,3}|(?i:page|p\.)\s*\d{1,3})$"#
    /// What a bullet looks like at a line's start.
    static let bullets = "-•*▢□·–—●○▪◦☐✓✔►➤"

    /// How a text is set: its column, and whether its own lines open in lower case too.
    struct Column: Equatable {
        /// The longest line, in characters.
        let width: Int
        /// Whether a line that stands behind no full one opens in lower case: lower case alone says less.
        let hasLowercaseItems: Bool

        /// Whether `line` is full: `next`'s first word would not have fit on it. `strictly` leaves nothing for uneven print.
        func isFull(_ line: String, before next: String, strictly: Bool = false) -> Bool {
            // One word is an item of a short list ("cucumber" / "avocado") unless it fills the column by itself.
            guard line.contains(" ") || Double(line.count) > Double(width) * RecipeWrappedLines.fullShare else { return false }
            let word = next.prefix { !$0.isWhitespace }.count
            return Double(line.count + 1 + word) > Double(width) * (strictly ? 0.97 : RecipeWrappedLines.fullShare)
        }
    }

    // MARK: - Is the text set to a column?

    /// The column `lines` are set to; nil for a text that is not.
    static func column(of lines: [String]) -> Column? {
        let filled = lines.filter { !$0.isEmpty }
        guard filled.count > fewestWraps, let width = filled.map(\.count).max(), (narrowest...widest).contains(width) else { return nil }
        let plain = Column(width: width, hasLowercaseItems: false)
        // A method's sentences say the text is prose; without one a list in lower case looks much the same, so print must be
        // even and one line at least must stop where nothing can.
        let hasSentences = filled.contains { RecipeLineText.has(#"\p{L}{2}[.!?](?:\s+\p{Lu}|$)"#, in: $0, caseless: false) }
        var (going, full, proven) = (0, 0, 0)
        for (line, next) in zip(lines, lines.dropFirst()) where !line.isEmpty && !next.isEmpty {
            if isBrokenWord(line, next) { (going, full, proven) = (going + 1, full + 1, proven + 1); continue }
            guard opensLowercase(next), !isEnded(line), !line.hasSuffix(":"), !RecipeLineText.has(label, in: next, caseless: false) else { continue }
            going += 1
            if hasOpenEnd(line) { proven += 1 }
            if hasOpenEnd(line) || plain.isFull(line, before: next, strictly: !hasSentences) { full += 1 }
        }
        guard full >= fewestWraps, hasSentences || proven > 0, Double(full) >= wrapShare * Double(going) else { return nil }
        return Column(width: width, hasLowercaseItems: full < going)
    }

    // MARK: - Does a line go on?

    /// What joins `next` to the unfinished `text`: the text of both; nil when `next` starts a line of its own.
    /// - Parameters:
    ///   - isFull: whether the last line of `text` is full, loosely and strictly measured.
    ///   - isMethod: whether the line stands in the method.
    static func joined(_ text: String, _ next: String, isFull: (loose: Bool, strict: Bool), isMethod: Bool) -> String? {
        guard text.count + next.count < RecipeWebImporter.maxImportedStepTextCharacters, let first = next.first, !bullets.contains(first), PastedRecipeReader.numberedStep(next) == nil,
              !text.hasSuffix(":"), !isHeading(next), !isHeading(text, isAlone: true), !RecipeLineText.has(label, in: next, caseless: false) else { return nil }
        if isBrokenWord(text, next) { return withoutBreak(text, next) }
        // "1) SHEET PAN CHICKEN" / "FAJITAS".
        if isFull.loose, PictureRecipeColumns.isCapitals(text), PictureRecipeColumns.isCapitals(next) { return text + " " + next }
        let opensAmount = RecipeWebImporter.startsWithAmount(next)
        let isTold = isMethod || isInstruction(text)
        let isItem = RecipeWebImporter.startsWithAmount(PastedRecipeReader.strippedBullet(text)) && !isTold
        if hasOpenBracket(text) { return text + " " + next }
        guard isFull.loose else { return nil }
        // "1 can crushed tomatoes," / "400 g": the same food's; "2 onions," / "1 carrot" is the next.
        let isBare = opensAmount && RecipeLineText.has(PictureRecipeColumns.bareAmountPattern, in: next)
        // "Green cardamom   4" / "Kasuri methi": a table's amount, or one behind its food.
        let isTrailing = text.last?.isNumber ?? false && !isTold && !opensLowercase(next)
        if hasOpenEnd(text), !isTrailing, isBare || !(opensAmount && isItem && text.hasSuffix(",")) { return text + " " + next }
        if opensLowercase(next) || first == "(" { return text + " " + next }
        if isFull.strict, isItem, isSplitName(text, next) { return text + " " + next }
        guard isFull.strict, isTold, !isEnded(text) else { return isNumberedParagraph(text, isMethod: isMethod, isFull: isFull.strict) ? text + " " + next : nil }
        // "Parmesan", "20 minutes": inside an instruction; a verb with a capital opens the next.
        return opensAmount || !opensStep(next) ? text + " " + next : nil
    }

    /// Whether a name of capitals is cut in two ("such as Sweet" / "Baby Ray's") in a line that is not all capitals.
    private static func isSplitName(_ text: String, _ next: String) -> Bool {
        let words = text.split(separator: " ")
        guard words.last?.first?.isUppercase ?? false, next.first?.isUppercase ?? false else { return false }
        return words.contains { $0.count > 3 && $0.allSatisfy(\.isLowercase) }
    }

    /// A numbered step's sentences are one step: the next stands behind a full line.
    private static func isNumberedParagraph(_ text: String, isMethod: Bool, isFull: Bool) -> Bool {
        isMethod && isFull && isEnded(text) && PastedRecipeReader.numberedStep(text) != nil
    }

    /// Whether `text` has not ended: its last word needs another, its last mark is a comma, or it stops at a bare figure.
    static func hasOpenEnd(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        if ",&+".contains(last) { return true }
        guard let word = text.split(separator: " ").last.map({ LanguagePack.folded(String($0)) }) else { return false }
        return openEnds.contains(word) || (last.isNumber && word.allSatisfy { $0.isNumber || "./-–¼½¾⅓⅔".contains($0) } && text.contains(" "))
    }

    /// Whether `line` ends inside a word that `next` goes on with.
    static func isBrokenWord(_ line: String, _ next: String) -> Bool {
        guard line.hasSuffix("-") || line.hasSuffix("\u{00AD}"), let before = line.dropLast().last, before.isLetter else { return false }
        return opensLowercase(next)
    }

    /// The two halves of a broken word together, the hyphen kept only where the word has one of its own.
    static func withoutBreak(_ text: String, _ next: String) -> String {
        let half = LanguagePack.folded(String(text.dropLast().reversed().prefix { $0.isLetter }.reversed()))
        return (keptHalves.contains(half) ? text : String(text.dropLast())) + next
    }

    /// `text` and the line that goes on from it as one.
    static func together(_ text: String, _ next: String) -> String {
        if isBrokenWord(text, next) { return withoutBreak(text, next) }
        return text.hasSuffix("-") ? text + next : text + " " + next
    }

    private static func hasOpenBracket(_ text: String) -> Bool {
        guard let open = text.lastIndex(of: "(") else { return false }
        return !text[open...].contains(")") && text.distance(from: open, to: text.endIndex) < widest
    }

    static func opensLowercase(_ text: String) -> Bool {
        text.first(where: { !"(\"“'‘".contains($0) })?.isLowercase ?? false
    }

    private static func isEnded(_ text: String) -> Bool { text.last(where: { !")\"”’".contains($0) }).map { ".!?".contains($0) } ?? false }

    /// Whether `text` is a heading; `isAlone`: with nothing behind it ("Ingredients: 4 slices of" goes on).
    private static func isHeading(_ text: String, isAlone: Bool = false) -> Bool {
        guard !opensLowercase(text) else { return false }
        return RecipeSectionHeadings.reading(of: text).map { !isAlone || $0.rest.isEmpty } ?? false || RecipeCardLines.isServingsLine(text)
    }

    private static func firstWord(_ text: String) -> String { LanguagePack.folded(String(text.prefix { $0.isLetter })) }

    private static func opensStep(_ text: String) -> Bool {
        let word = firstWord(text)
        return RecipeLineKind.opensStep(word) || RecipeLineKind.instructionVerbs.contains(word) || RecipeNarrative.clauseOpeners.contains(word)
    }

    /// Whether the sentence `text` ends in opens as an instruction.
    static func isInstruction(_ text: String) -> Bool {
        let sentence = RecipeLineText.range(of: #".*[.!?]\s+"#, in: text, caseless: false).map { String(text[$0.upperBound...]) } ?? text
        return opensStep(PastedRecipeReader.numberedStep(sentence) ?? sentence)
    }

    // MARK: - The text

    /// The column of `lines`, or of the paragraphs of a text whose list is short lines in lower case: its method is set to one
    /// all the same.
    private static func columnOfText(_ lines: [String]) -> Column? {
        if let column = column(of: lines) { return column }
        guard let width = lines.map(\.count).max(), (narrowest...widest).contains(width) else { return nil }
        let blocks = lines.split(separator: "").filter { $0.count > fewestWraps && !$0.contains { RecipeWebImporter.startsWithAmount($0) } }
        let isSet = blocks.contains { block in column(of: Array(block)).map { Double($0.width) >= fullShare * Double(width) } ?? false }
        return isSet ? Column(width: width, hasLowercaseItems: true) : nil
    }

    /// `written` with every wrapped line joined to the one it goes on from; a text set to no column is unchanged.
    static func joined(_ written: [String]) -> [String] {
        let lines = stepsNumbered(written.map { $0.trimmingCharacters(in: .whitespaces) })
        guard let column = columnOfText(lines) else { return lines == written ? written : stepsNumbered(written) }
        var whole: [String] = []
        var last = ""
        var isMethod = false
        // A page's number and running foot, beside its text.
        let foot = lines.lastIndex { !$0.isEmpty }
        for (index, line) in lines.enumerated() {
            if index == foot || index == 0, RecipeLineText.has(index == foot ? pageFoot : pageHead, in: line, caseless: false) { continue }
            if let text = whole.last, !text.isEmpty, !line.isEmpty {
                let isLoose = column.isFull(last, before: line, strictly: column.hasLowercaseItems && !(isMethod && !RecipeWebImporter.startsWithAmount(text)))
                let isFull = (loose: isLoose, strict: column.isFull(last, before: line, strictly: true))
                if let both = titled(whole, line, before: lines.indices.contains(index + 1) ? lines[index + 1] : "", in: column) ?? joined(text, line, isFull: isFull, isMethod: isMethod) {
                    whole[whole.count - 1] = both
                    last = line
                    continue
                }
            }
            if let heading = RecipeSectionHeadings.reading(of: line) { isMethod = heading.kind == .steps }
            if PastedRecipeReader.numberedStep(line) != nil { isMethod = true }
            whole.append(line)
            last = line
        }
        return whole
    }

    /// Words a line under the title opens with that says whose it is. FROZEN.
    static let bylines: Set<String> = ["from", "by", "recipe", "de", "por", "receta", "serves", "makes", "courtesy"]
    /// A step's bare number, and its sentence. FROZEN.
    static let bareStep = #"^(\d{1,2})\s+(\p{Lu}\p{Ll}+,?\s.+)$"#
    /// Fewest steps numbered so, in order from 1.
    static let fewestBareSteps = 3

    /// `lines` of a page that numbers its steps with no mark ("1 Mix the flour …", "2 For the filling, heat …") with the stop
    /// its numbers lack: three or more in order from 1, most of them opening as instructions do.
    static func stepsNumbered(_ lines: [String]) -> [String] {
        var found: [Int] = []
        var verbs = 0
        for (index, line) in lines.enumerated() {
            guard let groups = RecipeLineText.groups(bareStep, in: line, caseless: false), let text = groups[2], PastedRecipeReader.wordCount(text) > mostStepNameWords else { continue }
            // "1" begins the numbers anew: the list above may hold "1 Large onion, finely sliced".
            if groups[1] == "1" { (found, verbs) = ([], 0) }
            guard groups[1] == String(found.count + 1) else { continue }
            found.append(index)
            if opensStep(text) { verbs += 1 }
        }
        guard found.count >= fewestBareSteps, verbs * 2 > found.count else { return lines }
        var numbered = lines
        for index in found { numbered[index] = RecipeLineText.replacing(#"^(\d{1,2})\s+"#, in: lines[index], with: "$1. ") }
        return numbered
    }
    /// A numbered line of so few words may be a food ("2 Large eggs").
    static let mostStepNameWords = 3

    /// The text's title when it is set on two lines ("Miso-glazed" / "aubergine", "SPAGHETTI ALLA" / "PUTTANESCA"): larger
    /// than the rest, so it never fills the column.
    private static func titled(_ whole: [String], _ line: String, before next: String, in column: Column) -> String? {
        guard whole.count == 1, let title = whole.first, !isEnded(title), !title.hasSuffix(":"), !title.contains(where: \.isNumber), !line.contains(where: \.isNumber), !isEnded(line), !line.hasSuffix(":"),
              PastedRecipeReader.wordCount(title) <= mostTitleWords, PastedRecipeReader.wordCount(line) <= mostTitleWords, !bylines.contains(firstWord(line)), !isHeading(title), !isHeading(line) else { return nil }
        let areCapitals = PictureRecipeColumns.isCapitals(title) && PictureRecipeColumns.isCapitals(line)
        // "Quick Pickled" / "Cucumbers" over the list of a narrow column.
        let isNarrow = column.width <= narrow && RecipeWebImporter.startsWithAmount(next) && PastedRecipeReader.wordCount(line) < PastedRecipeReader.wordCount(title)
        return isNarrow || areCapitals || hasOpenEnd(title) || opensLowercase(line) ? title + " " + line : nil
    }
}
