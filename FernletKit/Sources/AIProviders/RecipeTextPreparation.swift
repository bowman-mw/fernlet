// RecipeTextPreparation.swift
// AIProviders
//
// What every line reader is given (2026-12-02): a text's lines with the post taken off and the recipe's
// own shape made plain. The same preparation serves a caption, pasted text, a web page's text and a
// picture's lines, and the one-recipe, parts and several-dishes readers all read its result, so a line is
// the same thing to each of them.
//
// 1. A heading is one the readers know, alone on its line: "INGREDIENTS (serves 4) 👇" is "Ingredients:"
//    and "Serves 4", "Directions for the broth:" is "Method:" and "For the broth:".
// 2. Macros, requests, credits, tags and talk are gone, and so is a nutrition block with its headings.
//    Notes, tips and times move up to the description, which is kept as the recipe's notes.
// 3. An amount alone on its line joins its food, an amount written after its food goes first, and a
//    numbered list of ingredients loses its numbers.
// 4. A part's name with no colon is a heading when something confirms it (``RecipeBareHeadings``).
// 5. A recipe told in sentences has its sentences whole (``RecipeNarrative``).
//
// Preparing a prepared text changes nothing, so a block of it may be read again. Its words are FROZEN matching
// inputs, never display copy: `LocalizationBoundaryTests.frozenRecipeLineNoise` pins them.

import Foundation
import FernletDomainModel

/// Prepares a text's lines for the recipe readers. See the file header.
nonisolated enum RecipeTextPreparation {
    /// Which part of the recipe a line is in.
    enum Section: Equatable, Sendable { case opening, ingredients, steps }

    /// One line being prepared.
    struct Line: Equatable, Sendable {
        /// Its text; empty for a blank line.
        var text: String
        /// Whether it was written with a bullet in front.
        var isBulleted = false
        /// Whether it was written as a decorated name ("~sauce~", "➕ CRUST ➕", "Slaw 👇", "The sauce -").
        var isDecorated = false
        /// Whether it is a note by what it opens with, whatever stands around it.
        var isNote = false
        /// Where it is.
        var section = Section.opening

        /// Whether the line is blank.
        var isBlank: Bool { text.isEmpty }
    }

    /// Most lines prepared (R2).
    static let maxLines = 400

    /// The lines of `text`, prepared; a blank line stays as "".
    static func lines(of text: String, languages: InputLanguages) -> [String] {
        lines(of: text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(maxLines).map(String.init), languages: languages)
    }

    /// ``lines(of:languages:)`` for lines already cut.
    static func lines(of raw: [String], languages: InputLanguages) -> [String] {
        let plain = RecipeSiteLines.removed(from: raw.prefix(maxLines).map { RecipeLineText.line($0) })
        var lines = RecipeTimesCard.joined(plain).flatMap { headingApart($0) }.flatMap { exploded($0) }
        lines = withoutListNumbers(oneLanguage(lines)).flatMap { labelled($0, languages: languages) }.flatMap { listApart($0, languages: languages) }
        lines = withoutNoise(lines, languages: languages)
        lines = lines.flatMap { itemsApart($0, languages: languages) }
        lines = wrapsJoined(lines, languages: languages)
        lines = amountsJoined(lines, languages: languages)
        lines = amountsFirst(lines, languages: languages)
        lines = stepTitlesJoined(lines)
        lines = RecipeBareHeadings.marked(lines, languages: languages)
        return RecipeNarrative.joined(lines.map(\.text), languages: languages)
    }

    // MARK: - Run-on lines

    /// An ingredients heading inside a line, before the list. FROZEN.
    static let inlineHeading = #"(?<=\S)\s+(?=(?:ingredients?|ingredientes|ingredienti|zutaten)\s*(?:\([^()]{0,30}\)\s*)?:\s*\S*\d)"#

    /// A line with its ingredients heading inside it ("Garlic Ramen  Ingredients: 200 g ramen …"), as two.
    private static func headingApart(_ raw: String) -> [String] {
        RecipeLineText.replacing(inlineHeading, in: raw, with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    /// Fewest words in a line that could be several items.
    private static let fewestItemWords = 5

    /// A line that lists several measured foods with nothing between them ("200 g ramen 2 cloves garlic"), each
    /// on its own; any other line as it is. Only where every piece has a food of its own.
    private static func itemsApart(_ line: Line, languages: InputLanguages) -> [Line] {
        guard line.section != .steps, !line.isDecorated, RecipeWebImporter.startsWithAmount(line.text), PastedRecipeReader.wordCount(line.text) >= fewestItemWords,
              PastedRecipeReader.numberedStep(line.text) == nil, !RecipeLineNoise.isMacros(line.text) else { return [line] }
        let items = RunOnCaption(line.text, languages: languages).items()
        guard items.count >= 2, items.filter({ RecipeLineSeveral.holdsFood($0, languages: languages) }).count >= 2,
              items.allSatisfy({ !RecipeWebImporter.startsWithAmount($0) || RecipeLineSeveral.holdsFood($0, languages: languages) }),
              !items.dropLast().contains(where: { RecipeLineText.has(#"(?:[,;/+&]|\b(?:and|plus|or|y|with|in|into|of|from|at|to|for|by|about|approx|than))\s*$"#, in: $0) }) else { return [line] }
        return items.map { Line(text: $0, isBulleted: line.isBulleted, section: line.section) }
    }

    // MARK: - 1. Headings

    /// `raw` as its own lines: a heading, its servings and what stands behind it apart.
    static func exploded(_ raw: String) -> [Line] {
        let plain = RecipeLineText.line(raw)
        guard !plain.isEmpty else { return [Line(text: "")] }
        if let card = RecipeTimesCard.pieces(of: plain) { return cardLines(card) }
        var lines: [Line] = []
        var rest = plain
        // R2: a line holds a heading or two.
        for _ in 0..<4 {
            guard let heading = RecipeSectionHeadings.reading(of: rest) else { break }
            if let note = inlineNote(heading, written: rest) { return lines + [note] }
            lines.append(Line(text: headingText(heading.kind, written: rest, isAlone: heading.rest.isEmpty && heading.part == nil && heading.servings == nil)))
            if let servings = heading.servings { lines.append(Line(text: servings)) }
            if let part = heading.part { lines.append(Line(text: part.hasSuffix(":") ? part : part + ":")) }
            rest = heading.rest
            guard !rest.isEmpty else { return lines }
        }
        return lines + servingsApart(line(rest)).flatMap(saidBehindServings)
    }

    /// A card's line as its servings and its times, which are a note.
    private static func cardLines(_ pieces: [String]) -> [Line] {
        let servings = pieces.first { PastedRecipeReader.servingsCount(in: LanguagePack.folded($0)) != nil || RecipeSectionHeadings.servings(in: $0) != nil }
        let rest = pieces.filter { $0 != servings }.joined(separator: " | ")
        let count = servings.flatMap { PastedRecipeReader.servingsCount(in: LanguagePack.folded($0)) ?? RecipeSectionHeadings.servings(in: $0) }
        return (count.map { [Line(text: "Serves \($0)")] } ?? []) + [Line(text: rest, isNote: true)]
    }

    /// A note on its own line ("Tip: use a wide pan", "Equipment: a Dutch oven"): that line and nothing after
    /// it. Nil for a heading that stands alone, which opens a block.
    private static func inlineNote(_ heading: RecipeSectionHeadings.Reading, written: String) -> Line? {
        guard heading.kind == .notes || heading.kind == .leftOut, !heading.rest.isEmpty else { return nil }
        let label = RecipeLineNoise.bare(String(written.prefix { $0 != ":" }))
        // "Note:" and "Tip:" say nothing the notes do not; "To store:" and "Equipment:" say what it is about.
        let isPlain = RecipeSectionHeadings.plainNotes.contains(label) && !RecipeWebImporter.startsWithAmount(heading.rest) && RecipeSectionHeadings.reading(of: heading.rest) == nil
        return Line(text: isPlain ? heading.rest : RecipeLineText.withoutBullet(written), isNote: true)
    }

    /// The heading a line becomes: itself when the readers know it as it stands, else the one they know.
    private static func headingText(_ kind: RecipeSectionHeadings.Kind, written: String, isAlone: Bool) -> String {
        let folded = LanguagePack.folded(written).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        switch kind {
        case .ingredients: return isAlone && PastedRecipeReader.ingredientHeadings.contains(folded) ? written : RecipePartsReader.ingredientsHeadingLine
        case .steps: return isAlone && PastedRecipeReader.stepHeadings.contains(folded) ? written : RecipePartsReader.stepsHeadingLine
        case .notes: return notesHeading
        case .leftOut: return leftOutHeading
        }
    }

    /// The headings of what is no part of the recipe, as this preparation marks them. FROZEN.
    static let notesHeading = "Notes:"
    static let leftOutHeading = "Equipment:"

    /// `text` as a line, its bullet and marks off. A decorated name is kept as a name.
    private static func line(_ text: String) -> Line {
        if RecipePartsReader.decoratedHeading(text) != nil { return Line(text: text, isDecorated: true) }
        let bare = RecipeLineText.withoutBullet(text)
        let unmarked = RecipeLineText.withoutTrailingMarks(bare).trimmingCharacters(in: .whitespaces)
        if let name = decoratedName(text, bare: bare, unmarked: unmarked) { return Line(text: name + ":", isDecorated: true) }
        return Line(text: bare, isBulleted: bare != text && !RecipeLineText.has(#"^\d+\.\s"#, in: text))
    }

    /// The name in a line dressed as a heading: "Slaw 👇", "➕ CRUST ➕", "The sauce -". Nil for any other.
    private static func decoratedName(_ text: String, bare: String, unmarked: String) -> String? {
        let isPointed = RecipeLineText.has(#"[\x{1F447}\x{2B07}\x{2935}\x{25BC}\x{1F53D}\x{1F4DD}][\W\x{FE0F}]*$"#, in: text) || RecipeLineText.has(#"\S\s+[-–—]\s*$"#, in: text)
        let first = text.first.map { RecipeLineText.isPictograph($0) } ?? false
        let last = text.last.map { RecipeLineText.isPictograph($0) } ?? false
        guard isPointed || (first && last && text.first == text.last), unmarked != bare || isPointed,
              let opening = unmarked.first, opening.isLetter, let closing = unmarked.last, !".!?:,".contains(closing),
              !unmarked.contains(","), !unmarked.contains(where: \.isNumber),
              PastedRecipeReader.wordCount(unmarked) <= RecipeBareHeadings.maxWords, !RecipeLineNoise.isRequest(unmarked) else { return nil }
        return unmarked
    }

    /// A line that opens on a part's name ("Sauce: 3 tbsp mayo"), as two lines.
    private static func labelled(_ line: Line, languages: InputLanguages) -> [Line] {
        guard let apart = RecipeLineSeveral.labelApart(line.text, languages: languages) else { return [line] }
        return apart.map { Line(text: $0, isBulleted: line.isBulleted) }
    }

    /// Fewest amounts in a line for it to be a list written as a paragraph.
    static let minParagraphAmounts = 3

    /// A list and its method written as one paragraph ("8 oz pasta, 2 tbsp butter, 1 tsp pepper. Boil the
    /// pasta. Toss. Serves 2!"), as the list, the method and the servings; any other line as it is.
    private static func listApart(_ line: Line, languages: InputLanguages) -> [Line] {
        guard RecipeWebImporter.startsWithAmount(line.text), RecipeLineText.has(#"\p{L}[.!]\s+\p{Lu}"#, in: line.text, caseless: false),
              PastedRecipeReader.numberedStep(line.text) == nil else { return [line] }
        let sentences = RecipePostCaption.sentences(line.text)
        guard sentences.count >= 2, let list = sentences.first, !RecipeWebImporter.startsWithAmount(sentences[1]),
              RecipeLineSeveral.amountPieces(list, languages: languages).count >= minParagraphAmounts else { return [line] }
        let rest = sentences.dropFirst()
        let isServings = { (sentence: String) -> Bool in PastedRecipeReader.servingsCount(in: LanguagePack.folded(sentence)) != nil }
        let method = rest.filter { !isServings($0) }.joined(separator: " ")
        return ([list, method] + rest.filter(isServings)).filter { !$0.isEmpty }.map { Line(text: $0) }
    }

    /// "Makes 12 pancakes 🥞 Grab a bag …": the servings and what is said behind them, as two lines.
    private static func saidBehindServings(_ line: Line) -> [Line] {
        guard let found = RecipeLineText.groups(servingsThenTalk, in: line.text), let servings = found[1], let rest = found[2],
              PastedRecipeReader.servingsCount(in: LanguagePack.folded(servings)) != nil else { return [line] }
        return [Line(text: servings), Line(text: rest)]
    }

    /// A servings line, its emoji, and more. FROZEN.
    static let servingsThenTalk = #"^((?:makes|serves|feeds|yields)\s+(?:about\s+)?\d{1,2}(?:\s*[-–]\s*\d{1,2})?(?:\s+\p{L}+){0,3})\s*(?:[\p{Extended_Pictographic}\x{FE0F}]+|[.!])\s+(\p{Lu}.*)$"#

    /// A title with its servings ("Sausage traybake 🌭 serves 4"), as two lines.
    private static func servingsApart(_ line: Line) -> [Line] {
        // Without the emoji it ends with, whose variation mark no pattern's end passes over.
        let text = RecipeLineText.withoutTrailingMarks(line.text)
        guard let first = text.first, first.isLetter, !RecipeLineNoise.isNutritionHeading(text), let range = RecipeLineText.range(of: RecipeSectionHeadings.titleServings, in: text, caseless: true),
              let found = RecipeLineText.groups(RecipeSectionHeadings.titleServings, in: text), let count = found[1] else { return [line] }
        var title = line
        title.text = text[text.startIndex..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        guard !title.text.isEmpty else { return [line] }
        return [title, Line(text: "Serves " + count)]
    }

    // MARK: - Two languages

    /// Lines that are only a language's name, which head a second copy of the recipe. FROZEN.
    static let languageNames: [String: Bool] = [
        "english": true, "english version": true, "english recipe": true, "in english": true, "eng": true, "ingles": true,
        "espanol": false, "spanish": false, "en espanol": false, "version en espanol": false, "castellano": false, "italiano": false, "deutsch": false, "francais": false, "portugues": false
    ]
    /// Fewest lines written in both languages for a caption to be one that is.
    static let minBilingualLines = 3

    /// A caption written twice, in one language: "2 cups rice / 2 tazas de arroz" keeps its first half, and
    /// of two copies under language names the English one is read.
    static func oneLanguage(_ lines: [Line]) -> [Line] {
        let halves = lines.map { firstHalf($0.text) }
        var kept = lines
        if halves.filter({ $0 != nil }).count >= minBilingualLines {
            for index in kept.indices {
                if let half = halves[index] ?? sentenceHalf(kept[index].text) { kept[index].text = half }
            }
        }
        guard let marker = kept.firstIndex(where: { languageNames[RecipeLineNoise.bare($0.text)] != nil }) else { return kept }
        let hasAnother = { (part: ArraySlice<Line>) in part.contains { RecipeSectionHeadings.reading(of: $0.text)?.kind == .ingredients } }
        guard hasAnother(kept[..<marker]), hasAnother(kept[(marker + 1)...]) else { return kept.enumerated().filter { $0.offset != marker }.map(\.element) }
        let isEnglish = languageNames[RecipeLineNoise.bare(kept[marker].text)] ?? false
        guard isEnglish else { return Array(kept[..<marker]) }
        return Array(kept[..<marker].prefix { RecipeSectionHeadings.reading(of: $0.text) == nil }) + Array(kept[(marker + 1)...])
    }

    /// The first half of "2 cups rice / 2 tazas de arroz": both halves open with the same number and go on
    /// in different words. A second amount ("1 cup / 235 ml milk") has another number or no food before it.
    private static func firstHalf(_ text: String) -> String? {
        guard let found = RecipeLineText.groups(#"^(.+?\S)\s+/\s+(\S.+)$"#, in: text), let first = found[1], let second = found[2],
              let a = number(first), let b = number(second), a == b else { return nil }
        let own = first.split { !$0.isLetter }, other = second.split { !$0.isLetter }
        guard own.count >= 2 || (own.count == 1 && first.contains(" ")), other.count >= 1, own.map({ $0.lowercased() }) != other.map({ $0.lowercased() }) else { return nil }
        return first
    }

    private static func number(_ text: String) -> Double? {
        let folded = RecipeWebImporter.foldingVulgarFractions(text)
        guard let range = RecipeLineText.range(of: "^" + RecipeLineAmounts.number, in: folded, caseless: false) else { return nil }
        return RecipeLineAmounts.value(String(folded[range]))
    }

    private static func sentenceHalf(_ text: String) -> String? {
        guard let range = RecipeLineText.range(of: #"\s+/\s+(?=\p{Lu})"#, in: text, caseless: false) else { return nil }
        return String(text[text.startIndex..<range.lowerBound])
    }

    // MARK: - 2. Noise

    /// The walk that takes out what is no part of the recipe.
    private struct NoiseWalk {
        var kept: [Line] = []
        var notes: [String] = []
        var section = Section.opening
        /// Under a nutrition or equipment heading, or a notes one.
        var isLeftOut = false
        var isEquipment = false
        var isNotes = false
        var sawSteps = false
        /// The number of the last numbered step.
        var lastStep: Int?
        /// Where the last ingredients heading is, and the line the walk is at.
        var lastListHeading = -1
        var index = 0
        /// Whether the ingredients are still to come under a heading of their own.
        var isListAhead: Bool { index < lastListHeading }
    }

    /// `lines` without macros, requests, credits, tags and talk, each with its section.
    static func withoutNoise(_ lines: [Line], languages: InputLanguages) -> [Line] {
        var walk = NoiseWalk()
        walk.lastListHeading = lines.lastIndex { RecipeSectionHeadings.reading(of: $0.text)?.kind == .ingredients } ?? -1
        for (index, line) in lines.enumerated() {
            walk.index = index
            let next = lines[(index + 1)...].first { !$0.isBlank }
            take(line, next: next, previous: index > 0 ? lines[index - 1] : nil, languages: languages, walk: &walk)
            // "Rigatoni for two": the title says how many it serves.
            if index == 0, let count = RecipeSectionHeadings.titleCount(line.text) { walk.kept.append(Line(text: "Serves \(count)")) }
        }
        guard !walk.notes.isEmpty else { return walk.kept }
        // The description stands before the ingredients, after the name.
        guard let start = walk.kept.firstIndex(where: { !$0.isBlank && $0.section != .opening }), start > 0,
              walk.kept[..<start].contains(where: { !$0.isBlank }) else { return walk.kept }
        // A note that opens with an amount says that it is a note, so that no reader takes it for an ingredient; a
        // time alone is none to any.
        let noted = walk.notes.prefix(PastedRecipeReader.maxNoteLines).map { Line(text: RecipeWebImporter.startsWithAmount($0) && !RecipeLineNoise.isTime($0) ? notePrefix + $0 : $0) }
        return Array(walk.kept[..<start]) + noted + Array(walk.kept[start...])
    }

    /// The tags a line opens with. FROZEN.
    static let leadingTags = #"^(?:#[\p{L}\p{N}_]+\s+)+(?=\p{L})"#

    /// What a note that opens with an amount is written behind. FROZEN.
    static let notePrefix = "Note: "

    private static func take(_ line: Line, next: Line?, previous: Line?, languages: InputLanguages, walk: inout NoiseWalk) {
        guard !line.isBlank else {
            walk.kept.append(Line(text: "", section: walk.section))
            return
        }
        if line.isNote {
            let note = RecipeLineNoise.withoutTrailingRequest(line.text)
            // Among the opening lines it already stands where the notes do.
            if walk.section == .opening, walk.kept.contains(where: { !$0.isBlank && PastedRecipeReader.servingsCount(in: LanguagePack.folded($0.text)) == nil }) { walk.kept.append(Line(text: note)) } else { walk.notes.append(note) }
            return
        }
        if takesHeading(line, walk: &walk) { return }
        if walk.isNotes || walk.isLeftOut { endsBlock(line, languages: languages, walk: &walk) }
        if !isMeasuredFood(line, next: next, previous: previous, walk: walk), takesNutrition(line, next: next, walk: &walk) { return }
        guard !RecipeLineNoise.isRequest(line.text) || RecipeLineKind(line.text, languages: languages) == .amount else { return }
        if walk.isNotes {
            walk.notes.append(RecipeLineNoise.withoutTrailingRequest(line.text))
            return
        }
        // A lone "3." in a method is a number whose step stands elsewhere.
        guard walk.section != .steps || line.text.contains(where: \.isLetter) else { return }
        var kept = line
        let untagged = RecipeLineText.replacing(leadingTags, in: line.text, with: "")
        kept.text = RecipeLineNoise.withoutTrailingRequest(untagged)
        guard kept.text.contains(where: { $0.isLetter || $0.isNumber }) || kept.text.hasPrefix("~"),
              kept.text == line.text || !RecipeLineNoise.isRequest(kept.text) else { return }
        if takesAside(kept, walk: &walk) { return }
        let kind = RecipeLineKind(kept.text, languages: languages)
        walk.lastStep = stepNumber(kept.text) ?? walk.lastStep
        advance(kind, text: kept.text, walk: &walk)
        kept.section = walk.section
        walk.kept.append(kept)
    }

    /// Ends a block of notes or equipment where the recipe goes on: an amount before the steps with no list still to
    /// come ("1 baking tray" over the ingredients is equipment), a step that continues the numbering, a part's
    /// heading. Losing one of those is worse than a note among the steps.
    private static func endsBlock(_ line: Line, languages: InputLanguages, walk: inout NoiseWalk) {
        let number = stepNumber(line.text)
        let goesOn = number != nil && number == (walk.lastStep.map { $0 + 1 } ?? 1)
        let isPart = line.isDecorated || (line.text.hasSuffix(":") && !RecipeLineNoise.isMacros(line.text) && !RecipeLineNoise.isNutritionHeading(line.text))
        let isFood = !walk.sawSteps && !walk.isListAhead && RecipeLineKind(line.text, languages: languages) == .amount && !RecipeLineNoise.isMacros(line.text)
        guard goesOn || isFood || (isPart && !walk.sawSteps) else { return }
        (walk.isNotes, walk.isLeftOut) = (false, false)
        if goesOn { (walk.section, walk.sawSteps) = (.steps, true) }
    }

    /// The number a numbered step opens with, or nil.
    private static func stepNumber(_ text: String) -> Int? {
        guard PastedRecipeReader.numberedStep(text) != nil else { return nil }
        return Int(text.drop { !$0.isNumber }.prefix { $0.isNumber })
    }

    /// A section heading moves the walk; a heading of notes or equipment starts what is not read.
    private static func takesHeading(_ line: Line, walk: inout NoiseWalk) -> Bool {
        guard let heading = RecipeSectionHeadings.reading(of: line.text), heading.rest.isEmpty else { return false }
        walk.isEquipment = heading.kind == .leftOut
        switch heading.kind {
        case .notes: (walk.isNotes, walk.isLeftOut) = (true, false)
        case .leftOut: (walk.isNotes, walk.isLeftOut) = (false, true)
        case .ingredients, .steps:
            (walk.isNotes, walk.isLeftOut) = (false, false)
            walk.section = heading.kind == .ingredients ? .ingredients : .steps
            walk.sawSteps = walk.sawSteps || heading.kind == .steps
            var kept = line
            kept.section = walk.section
            walk.kept.append(kept)
        }
        return true
    }

    /// Whether a line that reads as one macro is the food of a list ("100 g fat" in a pastry, "30g protein" in a
    /// shake): it states one figure, stands in the list or opens it, and no line beside it states macros.
    private static func isMeasuredFood(_ line: Line, next: Line?, previous: Line?, walk: NoiseWalk) -> Bool {
        guard !walk.isLeftOut, walk.section != .steps, RecipeLineText.has(oneFigure, in: RecipeLineText.withoutEmoji(line.text)) else { return false }
        let states = { (other: Line?) -> Bool in
            guard let text = other?.text, !text.isEmpty else { return false }
            return RecipeLineNoise.isMacros(text) || RecipeLineNoise.isNutritionHeading(text) || RecipeLineNoise.isMacroLabel(text) || RecipeLineNoise.isNutritionScope(text)
        }
        guard !states(next), !states(previous) else { return false }
        if walk.section == .ingredients { return true }
        // Before any other: only an amount first, straight over the next amount.
        return RecipeWebImporter.startsWithAmount(line.text) && (next.map { RecipeWebImporter.startsWithAmount($0.text) } ?? false) && walk.kept.contains { !$0.isBlank }
    }

    /// One macro with its grams and nothing else, as a food of a list is written. FROZEN.
    static let oneFigure = #"^\W*+(?:\d[\d.,/]*\s?(?:g|grams?|oz|servings?)\s(?:of\s)?(?:protein|fat|fib(?:re|er)|carbs?)(?:\s\(\d[\d.]*\s?g\))?|(?:protein|fat|fib(?:re|er))\s?[-–—:]?\s?\d[\d.,]*\s?g)\W*$"#

    /// Macros and the headings over them, with the servings they state kept.
    private static func takesNutrition(_ line: Line, next: Line?, walk: inout NoiseWalk) -> Bool {
        let text = line.text
        let nextIsMacros = next.map { RecipeLineNoise.isMacros($0.text) } ?? false
        let isHeading = RecipeLineNoise.isNutritionHeading(text) || (RecipeLineNoise.isNutritionScope(text) && nextIsMacros)
        let isLabel = RecipeLineNoise.isMacroLabel(text) && (next.map { RecipeLineText.has(#"^\d[\d.,]*\s*(?:g|kcal|cal)?\W*$"#, in: $0.text) } ?? false)
        let isMacros = RecipeLineNoise.isMacros(text)
        let isFigure = walk.isLeftOut && RecipeLineText.has(#"^\d[\d.,]*\s*(?:g|mg|kcal|cal)?\W*$"#, in: text)
        if isHeading || isMacros || isLabel || isFigure {
            // "High protein bowl 🔥 480 cal": the title opens the line.
            if isMacros, !isHeading, !walk.kept.contains(where: { !$0.isBlank }) {
                let title = String(text.prefix { !$0.isNumber }).trimmingCharacters(in: .whitespaces)
                if PastedRecipeReader.wordCount(title) >= 2 { walk.kept.append(Line(text: title)) }
            }
            if let servings = servingsBeside(text) { walk.kept.append(Line(text: servings, section: walk.section)) }
            if isHeading && !isMacros || isLabel { (walk.isLeftOut, walk.isNotes) = (true, false) }
            return true
        }
        guard walk.isLeftOut, PastedRecipeReader.servingsCount(in: LanguagePack.folded(text)) == nil else { return false }
        // "Equipment" over "A loaf tin", and the list after it.
        if walk.isEquipment, walk.isListAhead, !text.hasSuffix(":"), !line.isDecorated { return true }
        // Before the steps a nutrition block ends where the recipe goes on; after them nothing follows it.
        guard !walk.sawSteps, RecipeWebImporter.startsWithAmount(text) || text.hasSuffix(":") || line.isDecorated || walk.section == .opening else { return true }
        walk.isLeftOut = false
        return false
    }

    /// The servings a macros line also states ("Serves: 2 | Cal 450", "(Macros: Per Serving - 6 Total)").
    private static func servingsBeside(_ text: String) -> String? {
        if let total = RecipeLineText.groups(#"\bper\s+serv(?:e|ing)\s*[-–—:]\s*(\d{1,2})\s+total\b"#, in: text), let count = total[1] { return "Serves " + count }
        // "Per serving (serves 3): 430 cal", "MACROS (4 servings): …".
        if let inside = RecipeLineText.groups(#"\(([^()]{1,30})\)"#, in: text)?[1], let count = RecipeSectionHeadings.servings(in: "(" + inside + ")") { return "Serves \(count)" }
        let cut = text.split(separator: "|").first.map(String.init) ?? text
        let head = RecipeLineText.replacing(#"\s+[-–—]\s+\d.*$"#, in: cut, with: "")
        let count = RecipeSectionHeadings.servings(in: RecipeLineText.withoutEmoji(head)) ?? RecipeSectionHeadings.servings(in: RecipeLineText.withoutEmoji(text))
        guard let count, RecipeLineText.has(#"serv|feeds|makes|portion"#, in: text), !RecipeLineText.has(#"^\W*per\b(?!.*total)"#, in: text) else { return nil }
        return "Serves \(count)"
    }

    /// A time alone, the writer speaking of themselves: for the notes, not the recipe.
    private static func takesAside(_ line: Line, walk: inout NoiseWalk) -> Bool {
        // A text's first line is its title, whatever it opens with ("15 minute noodles").
        if walk.section != .steps, walk.kept.contains(where: { !$0.isBlank }), RecipeLineNoise.isTime(line.text), !RecipeLineNoise.isHeat(line.text) {
            walk.notes.append(RecipeLineText.withoutEmoji(line.text))
            return true
        }
        if walk.section == .ingredients, RecipeLineNoise.isAside(line.text) {
            walk.notes.append(RecipeLineText.withoutEmoji(line.text))
            return true
        }
        // "Freezes well for a month!": how it keeps, after the list.
        if walk.section != .opening, RecipeLineText.has(keeping, in: line.text) {
            walk.notes.append(line.text)
            return true
        }
        return walk.section == .steps && RecipeLineNoise.isTalk(line.text)
    }

    /// How a dish keeps, said of it and not told to the cook. FROZEN.
    static let keeping = #"^(?:it\s+)?(?:freezes|keeps|stores|lasts|reheats)\s+(?:well|great|beautifully|perfectly|fine|for|up|in|about|\d)"#

    /// Moves the walk on from a line's own shape: the first ingredient, the first step after the last.
    private static func advance(_ kind: RecipeLineKind, text: String, walk: inout NoiseWalk) {
        switch kind {
        case .amount where walk.section == .opening: walk.section = .ingredients
        case .step where walk.section == .ingredients && PastedRecipeReader.numberedStep(text) != nil:
            walk.section = .steps
            walk.sawSteps = true
        default: break
        }
    }

    /// What `lines` say under a heading of notes or tips: for a picture that holds nothing else.
    static func notes(of lines: [String]) -> [String] {
        var notes: [String] = []
        var isUnder = false
        for line in lines.prefix(maxLines) {
            if let heading = RecipeSectionHeadings.reading(of: line) {
                isUnder = heading.kind == .notes
                if isUnder, !heading.rest.isEmpty { notes.append(heading.rest) }
            } else if isUnder, !RecipeLineNoise.isRequest(line) {
                notes.append(RecipeLineText.withoutBullet(line))
            }
        }
        return Array(notes.prefix(PastedRecipeReader.maxNoteLines))
    }

    // MARK: - Steps under their own titles

    /// Most words in a numbered step's title, and most lines under one.
    static let maxStepTitleWords = 6
    static let maxStepTitleLines = 4

    /// `lines` with a numbered step that is only a title joined to the sentences under it ("1. Make the
    /// Sponge" over "Stir the rye and water …"), one step each.
    static func stepTitlesJoined(_ lines: [Line]) -> [Line] {
        let isTitle = { (line: Line) -> Bool in
            guard let step = PastedRecipeReader.numberedStep(line.text), let last = step.last, !".!?:,".contains(last) else { return false }
            return PastedRecipeReader.wordCount(step) <= maxStepTitleWords
        }
        let isText = { (line: Line) -> Bool in
            !line.isBlank && !line.isDecorated && PastedRecipeReader.numberedStep(line.text) == nil && RecipeSectionHeadings.reading(of: line.text) == nil && !line.text.hasSuffix(":")
        }
        // Two or more titles with text under them: a method written so.
        let titled = lines.indices.filter { isTitle(lines[$0]) && lines.indices.contains($0 + 1) && isText(lines[$0 + 1]) }
        guard titled.count >= 2 else { return lines }
        var joined: [Line] = []
        var taken = 0
        var open = false
        for (index, line) in lines.enumerated() {
            if titled.contains(index) { (open, taken) = (true, 0) } else if line.isBlank || !isText(line) { open = false }
            if open, !titled.contains(index), taken < maxStepTitleLines, let last = joined.indices.last {
                joined[last].text += (taken == 0 ? ": " : " ") + line.text
                taken += 1
            } else {
                joined.append(line)
            }
        }
        return joined
    }

    // MARK: - 3. Amounts

    /// Whether `text` is an amount with no food ("1 cup (230 g)", "2 tbsp", "500g").
    static func isAmountAlone(_ text: String, languages: InputLanguages) -> Bool {
        let folded = RecipeLineAmounts.normalized(RecipeWebImporter.foldingVulgarFractions(text + " x"), languages: languages).dropLast(2)
        let units = RecipeLineText.kept("alternatives " + languages.languages.map(\.rawValue).joined(separator: " ")) {
            RecipeWebImporter.unitAlternatives(languages: languages).joined(separator: "|")
        }
        // "6 cloves" may be the spice.
        guard !RecipeLineText.has(#"\bcloves?\s*$"#, in: text), PastedRecipeReader.servingsCount(in: LanguagePack.folded(text)) == nil else { return false }
        let range = "(?:" + RecipeLineAmounts.number + #")(?:\s*[-–]\s*(?:"# + RecipeLineAmounts.number + "))?"
        return RecipeLineText.has("^" + range + #"\s*(?:"# + units + #")\.?(?:\s*\([^()]*\))?\s*$"#, in: String(folded))
    }

    /// How a picture's line goes on from the one above it ("3 times in cold water", "and roast for 2 hours").
    /// FROZEN.
    static let wrapOpener = #"^(?:\d+\s+times\b|(?:and|then|or)\s+\p{Ll})"#

    /// `lines` with a line that goes on from the one above it joined to it, and with the pieces of a step that
    /// stand behind the last ingredient joined into one ("thighs with salt, honey," / "bay leaves, cloves" /
    /// "and roast for 1½-2 hours").
    static func wrapsJoined(_ lines: [Line], languages: InputLanguages) -> [Line] {
        let ingredients = lines.indices.filter { lines[$0].section == .ingredients && !lines[$0].isBlank }
        guard let last = ingredients.last else { return lines }
        let lastAmount = ingredients.last { RecipeWebImporter.startsWithAmount(lines[$0].text) && !RecipeLineText.has(wrapOpener, in: lines[$0].text) }
        // Behind the last amount: pieces of a sentence, not foods.
        let tail = ingredients.filter { $0 > (lastAmount ?? Int.max) }
        let opening = tail.first { lines[$0].text.hasSuffix(",") }
        let goesOn = tail.contains { $0 > (opening ?? Int.max) && RecipeLineText.has(wrapOpener, in: lines[$0].text) }
        let stepStart = goesOn ? opening : nil
        var joined: [Line] = []
        for index in lines.indices {
            let line = lines[index]
            if let start = stepStart, index > start, index <= last, !line.isBlank, let before = joined.indices.last {
                joined[before].text += " " + line.text
            } else if line.section != .steps, RecipeLineText.has(wrapOpener, in: line.text), let before = joined.indices.last, !joined[before].isBlank,
                      !joined[before].text.hasSuffix("."), !joined[before].text.hasSuffix(":"), joined[before].section == .ingredients {
                joined[before].text += " " + line.text
            } else {
                joined.append(line)
            }
        }
        return joined
    }

    /// `lines` with an amount alone on its line joined to its food: the next line, or the one before it in
    /// a list written food first.
    static func amountsJoined(_ lines: [Line], languages: InputLanguages) -> [Line] {
        let alone = lines.indices.filter { !lines[$0].isBlank && lines[$0].section != .steps && isAmountAlone(lines[$0].text, languages: languages) }
        guard let firstAlone = alone.first else { return lines }
        let before = lines[..<firstAlone].last { !$0.isBlank }
        let after = lines[(firstAlone + 1)...].first { !$0.isBlank }
        let foodFirst = alone.count >= 2 && (before.map { isFoodAlone($0, languages: languages) } ?? false)
            && (after.map { !isFoodAlone($0, languages: languages) } ?? true || isLastAlone(alone, lines))
        var joined: [Line] = []
        var skip: Set<Int> = []
        for index in lines.indices where !skip.contains(index) {
            guard alone.contains(index) else { joined.append(lines[index]); continue }
            if foodFirst, let last = joined.lastIndex(where: { !$0.isBlank }), isFoodAlone(joined[last], languages: languages) {
                joined[last].text = lines[index].text + " " + joined[last].text
            } else if let next = lines.indices.first(where: { $0 > index && !lines[$0].isBlank }), isFoodAlone(lines[next], languages: languages) {
                joined.append(Line(text: lines[index].text + " " + lines[next].text, isBulleted: lines[index].isBulleted, section: lines[index].section))
                skip.insert(next)
            }
            // An amount with no food either side is not an ingredient: it is left out.
        }
        return joined
    }

    /// Whether the list ends on an amount: one written food first.
    private static func isLastAlone(_ alone: [Int], _ lines: [Line]) -> Bool {
        guard let last = alone.last else { return false }
        return !lines.indices.contains { $0 > last && lines[$0].section == .ingredients && !lines[$0].isBlank }
    }

    /// Whether a line names a food and no amount: short, no heading, no sentence.
    private static func isFoodAlone(_ line: Line, languages: InputLanguages) -> Bool {
        guard !line.isBlank, !line.isDecorated, RecipeLineKind(line.text, languages: languages) == .phrase else { return false }
        return !line.text.contains(where: \.isNumber) || line.text.first?.isLetter == true
    }

    /// Fewest lines that state their amount last for a list with no heading to be one.
    static let minAmountsLast = 3

    /// `lines` with an amount written after its food put first, under an ingredients heading or in a list
    /// that does it throughout.
    static func amountsFirst(_ lines: [Line], languages: InputLanguages) -> [Line] {
        let rewritten = lines.map { line -> String? in
            guard !line.isBlank, !line.isDecorated, line.section != .steps else { return nil }
            let text = PastedRecipeReader.amountFirst(line.text, languages: languages, isIngredient: true)
            return text == line.text ? nil : text
        }
        let openingCount = zip(lines, rewritten).filter { $0.section == .opening && $1 != nil }.count
        var changed = lines
        for index in lines.indices {
            guard let text = rewritten[index] else { continue }
            guard lines[index].section == .ingredients || openingCount >= minAmountsLast else { continue }
            changed[index].text = text
            changed[index].section = .ingredients
        }
        return changed
    }

    /// `lines` without the numbers of a numbered list of ingredients ("3. 1 onion", "8. Salt to taste"): a
    /// run of numbered lines most of which open with an amount.
    static func withoutListNumbers(_ lines: [Line]) -> [Line] {
        let pattern = #"^\d{1,2}[.)]\s+(?=\S)"#
        var changed = lines
        var run: [Int] = []
        // R2: one pass over the lines, the run closed at the first line with no number.
        for index in 0...lines.count {
            let isNumbered = index < lines.count && RecipeLineText.has(pattern, in: lines[index].text)
            if isNumbered { run.append(index) }
            if isNumbered || (index < lines.count && lines[index].isBlank) { continue }
            let items = run.map { RecipeLineText.replacing(pattern, in: lines[$0].text, with: "") }
            if items.filter({ RecipeWebImporter.startsWithAmount($0) }).count * 2 > items.count {
                for (position, item) in zip(run, items) { changed[position].text = item }
            }
            run = []
        }
        return changed
    }
}
