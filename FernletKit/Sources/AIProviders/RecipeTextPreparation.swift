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
// 2. Macros, requests, credits and tags are gone, and so is a label's block with its headings. Notes, tips, times
//    and talk stay where they stand, each marked as a note (`RecipeTextPreparation+Walk.swift`).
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

        /// Whether emoji or a pointing hand dress the line as a name.
        var isDressed = false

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
    /// - Parameter isWhole: false for a block of a text already prepared: a few short lines of it say nothing of a column.
    static func lines(of printed: [String], languages: InputLanguages, isWhole: Bool = true) -> [String] {
        // A printed column's lines are whole before anything is asked of one.
        let pieced = isWhole ? RecipeSplitAmounts.joined(Array(printed.prefix(maxLines)), languages: languages, isPage: false) : printed
        let written = isWhole ? RecipeWrappedLines.joined(pieced) : printed
        // A recipe told in sentences is its foods and its sentences.
        let filled = written.prefix(maxLines).filter { $0.contains { !$0.isWhitespace } }
        let raw = RecipeToldText.lines(of: RecipePostCaption.withoutTrailingTags(written.joined(separator: "\n")), languages: languages) ?? (written.count == 1 ? [RecipeToldText.methodApart(written[0])] : written)
        let plain = RecipePageEnds.withoutAisles(RecipeSiteLines.removed(from: othersNoted(Array(raw.prefix(maxLines)), languages: languages).flatMap { RecipeLineForms.fields($0) }.map { RecipeCardLines.saidOnce(RecipeLineForms.read(RecipeLineText.line($0))) }))
        let raws = RecipeCardLines.vesselsCounted(RecipeCardLines.methodTagsNoted(RecipeTimesCard.joined(plain))).flatMap { headingApart($0) }
        let first = raws.firstIndex { !$0.isEmpty }
        // A text's first line is its title, though it opens as a heading does ("How to make the perfect omelette").
        var lines = titleUndressed(siteApart(raws).enumerated().flatMap { index, raw in
            index == first ? (isHowToTitle(raw) ? [Line(text: raw)] : titleUncolonned(exploded(raw))) : exploded(raw)
        }, languages: languages)
        let isStyle = RecipeLineSeveral.labelsAreStyle(lines.map { $0.isNote ? "" : $0.text }, languages: languages)
        lines = numberedHeadings(numbersOffNames(labelsJoined(oneLanguage(lines))))
        if !isStyle { lines = listBehindTitle(lines, languages: languages) }
        lines = withoutListNumbers(lines)
        let isList = listZones(lines, languages: languages, isStyle: isStyle)
        lines = zip(lines, isList).flatMap { line, isList in isList ? labelled(line, languages: languages, isStyle: isStyle) : [line] }.flatMap { listApart($0, languages: languages) }
        if filled.count == 1, !lines.contains(where: { $0.isNote || RecipeSectionHeadings.reading(of: $0.text) != nil }) {
            let written = lines.map(\.text), whole = RecipeToldParagraph.withTakenFoods(written, languages: languages)
            if whole.count > written.count { lines = whole.map { Line(text: $0) } }
        }
        lines = withoutNoise(RecipeMethodGroups.opened(RecipeTerseMethod.headed(lines, languages: languages), languages: languages), languages: languages)
        // Notes keep their place; nothing below looks at one.
        lines = apartFromNotes(lines) { rest in
            let lines = wrapsJoined(rest.flatMap { itemsApart($0, languages: languages) }, languages: languages)
            return amountsJoined(lines, languages: languages)
        }
        lines = apartFromNotes(lines) { rest in
            var lines = amountsFirst(rest, languages: languages)
            lines = stepTitlesJoined(lines)
            return RecipeBareHeadings.marked(lines, languages: languages)
        }
        return RecipeNarrative.joined(lines.map { $0.isNote ? String(RecipeLineText.noteMark) + $0.text : $0.text }, languages: languages)
    }

    /// `raws` with a list of other recipes between the ingredients and the method as notes: none of them is the recipe's.
    private static func othersNoted(_ raws: [String], languages: InputLanguages) -> [String] {
        let others = RecipePageEnds.asides(in: raws, languages: languages).others
        guard !others.isEmpty else { return raws }
        return raws.indices.map { others.contains($0) && !RecipeLineText.isNote(raws[$0]) ? String(RecipeLineText.noteMark) + raws[$0] : raws[$0] }
    }

    /// `raws` with the first line's title apart from what a page prints behind a bar ("Apple Crisp | The Maple Table").
    private static func siteApart(_ raws: [String]) -> [String] {
        guard let first = raws.firstIndex(where: { !$0.isEmpty }), raws[first].count <= RecipeCardLines.maxCharacters, RecipeTimesCard.pieces(of: raws[first]) == nil else { return raws }
        let pieces = raws[first].components(separatedBy: " | ")
        guard pieces.count >= 2, let title = pieces.first, PastedRecipeReader.wordCount(title) >= 2, RecipeNameLine.isTitle(title), !RecipeWebImporter.startsWithAmount(title),
              RecipeSectionHeadings.reading(of: title) == nil, !RecipeLineKind.isInstruction(title), PastedRecipeReader.servingsCount(in: LanguagePack.folded(title)) == nil else { return raws }
        // "Mango Sticky Rice | Serves 4": the servings stay what they are.
        let behind = Array(pieces.dropFirst())
        let servings = behind.filter { RecipeCardLines.isServingsLine($0) }
        let rest = behind.filter { !RecipeCardLines.isServingsLine($0) }
        return raws[..<first] + [title] + servings + (rest.isEmpty ? [] : [String(RecipeLineText.noteMark) + rest.joined(separator: " | ")]) + raws[(first + 1)...]
    }

    /// A text's first line, a title with its servings behind it and no part's name, without the colon it ends with ("Brownies
    /// (serves 9):").
    private static func titleUncolonned(_ lines: [Line]) -> [Line] {
        guard lines.count == 2, !lines[0].isDecorated, lines[0].text.hasSuffix(":"), lines[1].text.hasPrefix("Serves "), RecipeSectionHeadings.reading(of: lines[0].text) == nil else { return lines }
        var title = lines[0]
        title.text = String(title.text.dropLast())
        return [title, lines[1]]
    }

    /// Whether a text's first line is a title worded as a method's heading.
    private static func isHowToTitle(_ raw: String) -> Bool {
        PastedRecipeReader.wordCount(raw) > 3 && !raw.contains(":") && RecipeSectionHeadings.reading(of: raw).map { $0.kind == .steps && $0.rest.isEmpty } ?? false
    }

    /// `lines` with `work` done to all but the notes, each note put back behind the line it stood behind.
    private static func apartFromNotes(_ lines: [Line], _ work: ([Line]) -> [Line]) -> [Line] {
        let rest = lines.filter { !$0.isNote }
        guard rest.count < lines.count else { return work(rest) }
        // The note's place: how many lines of the recipe with words stand before it.
        var before = 0
        var notes: [(place: Int, line: Line)] = []
        for line in lines {
            if line.isNote { notes.append((before, line)) } else if !line.isBlank { before += 1 }
        }
        let worked = work(rest)
        let total = max(before, 1)
        let count = worked.filter { !$0.isBlank }.count
        // A line may have been cut or joined: the place is the same share of the way.
        let places = notes.map { (place: before == count ? $0.place : $0.place * count / total, line: $0.line) }
        var placed: [Line] = []
        var seen = 0
        var next = 0
        // R2: each note once.
        func put() { while next < places.count, places[next].place <= seen { placed.append(places[next].line); next += 1 } }
        for line in worked {
            if !line.isBlank { put(); seen += 1 }
            placed.append(line)
        }
        return placed + places.dropFirst(next).map(\.line)
    }

    /// `lines` with the text's own title as it is, whatever dresses it as a part's name ("✨ Pumpkin Muffins ✨", "Pesto Wraps
    /// 👇"): the first line of a text, and any before the list that stands over no amount.
    private static func titleUndressed(_ lines: [Line], languages: InputLanguages) -> [Line] {
        let list = lines.firstIndex { !$0.isBlank && ($0.section != .opening || RecipeSectionHeadings.reading(of: $0.text)?.kind == .ingredients || (!$0.isDecorated && RecipeLineKind($0.text, languages: languages) == .amount)) } ?? lines.count
        let first = lines.firstIndex { !$0.isBlank && !$0.isNote }
        return lines.indices.map { index in
            // "**Noodle Bowls**": a first line in marks.
            let isMarked = index == first && lines[index].isDecorated
            guard lines[index].isDressed || isMarked, index < list, (index == first && lines[index].isDressed) || lines[(index + 1)...].first(where: { !$0.isBlank && !$0.isNote }).map({ RecipeLineKind($0.text, languages: languages) != .amount }) ?? true else { return lines[index] }
            var line = lines[index]
            line.text = (line.isDressed ? line.text : RecipePartsReader.decoratedHeading(line.text) ?? line.text).trimmingCharacters(in: CharacterSet(charactersIn: ":").union(.whitespaces))
            (line.isDecorated, line.isDressed) = (false, false)
            return line
        }
    }

    // MARK: - Run-on lines

    /// An ingredients heading inside a line, before the list. FROZEN.
    static let inlineHeading = #"(?<=\S)\s+(?=(?:ingredients?|ingredientes|ingredienti|zutaten)\s*(?:\([^()]{0,30}\)\s*)?:\s*\S*\d)"#

    /// A line with its ingredients heading inside it ("Garlic Ramen  Ingredients: 200 g ramen …"), as two.
    private static func headingApart(_ raw: String) -> [String] {
        RecipeLineText.isNote(raw) ? [raw] : RecipeLineText.replacing(inlineHeading, in: raw, with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    /// Fewest words in a line that could be several items.
    private static let fewestItemWords = 5

    /// A line that lists several measured foods with nothing between them ("200 g ramen 2 cloves garlic"), each
    /// on its own; any other line as it is. Only where every piece has a food of its own.
    private static func itemsApart(_ line: Line, languages: InputLanguages) -> [Line] {
        guard line.section != .steps, !line.isDecorated, RecipeWebImporter.startsWithAmount(line.text), PastedRecipeReader.wordCount(line.text) >= fewestItemWords,
              PastedRecipeReader.numberedStep(line.text) == nil, !RecipeLineNoise.isMacros(line.text), !RecipeLineNoise.isHeat(line.text), !RecipeLineNoise.isTime(line.text) else { return [line] }
        let items = RunOnCaption(line.text, languages: languages).items()
        guard items.count >= 2 else { return [line] }
        let foods = items.map { RecipeLineSeveral.holdsFood($0, languages: languages) }
        guard foods.filter({ $0 }).count >= 2, zip(items, foods).allSatisfy({ !RecipeWebImporter.startsWithAmount($0) || $1 }),
              !items.dropLast().contains(where: { RecipeLineText.has(#"(?:[,;/+&]|\b(?:and|plus|or|y|with|in|into|of|from|at|to|for|by|about|approx|than|per|every|each))\s*$"#, in: $0) }) else { return [line] }
        return items.map { Line(text: $0, isBulleted: line.isBulleted, section: line.section) }
    }

    // MARK: - 1. Headings

    /// `raw` as its own lines: a heading, its servings and what stands behind it apart.
    static func exploded(_ raw: String) -> [Line] {
        let plain = RecipeLineText.line(raw)
        guard !plain.isEmpty else { return [Line(text: "")] }
        if RecipeLineText.isNote(plain) { return [Line(text: RecipeLineText.withoutNoteMark(plain), isNote: true)] }
        if let card = RecipeTimesCard.pieces(of: plain) { return cardLines(card) }
        // "You need 4 things for the dough and 4 for the filling": said of the recipe.
        if RecipeSectionHeadings.countsThings(plain) { return [Line(text: plain, isNote: true)] }
        if RecipeCardLines.isCounts(plain) {
            return (RecipeCardLines.statedServings(plain).map { [Line(text: "Serves \($0)")] } ?? []) + [Line(text: plain, isNote: true)]
        }
        if let parted = servingsFirst(plain) { return parted }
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
        return lines + servingsSentenceApart(rest).flatMap { inlineApart($0) }.flatMap { servingsApart(line($0)).flatMap(saidBehindServings) }
    }

    /// What stands between a servings line's own words and what else it says. FROZEN.
    static let servingsSeparator = #"\s+[·|•]\s+"#

    /// A line that opens with its servings and says more behind a mark ("Serves 2 · 20 minutes · Vegetarian"), the rest as a
    /// note; nil for any other, macros among them.
    private static func servingsFirst(_ plain: String) -> [Line]? {
        guard plain.count <= RecipeCardLines.maxCharacters, !RecipeLineNoise.isMacros(plain), let mark = RecipeLineText.range(of: servingsSeparator, in: plain, caseless: false) else { return nil }
        let servings = String(plain[..<mark.lowerBound]), rest = String(plain[mark.upperBound...])
        guard PastedRecipeReader.servingsCount(in: LanguagePack.folded(servings)) != nil, !RecipeLineNoise.isMacros(rest), !RecipeWebImporter.startsWithAmount(rest) || RecipeLineNoise.isTime(rest) || RecipeTimesCard.opensWithTime(rest) else { return nil }
        return [Line(text: servings), Line(text: rest, isNote: true)]
    }

    /// What a recipe makes by measure, and no servings ("Yield: about 3 cups"). FROZEN.
    static let madeMeasure = #"\d\s*(?:cups?|quarts?|pints?|oz|ounces?|lbs?|pounds?|g|kg|ml|l|lit(?:er|re)s?|tbsp|tablespoons?)\b"#

    /// A card's line as its servings and its times, which are a note.
    private static func cardLines(_ pieces: [String]) -> [Line] {
        let servings = pieces.first { !RecipeLineText.has(madeMeasure, in: $0) && (PastedRecipeReader.servingsCount(in: LanguagePack.folded($0)) != nil || RecipeSectionHeadings.servings(in: $0) != nil) }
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
        if let name = decoratedName(text, bare: bare, unmarked: unmarked) { return Line(text: name + ":", isDecorated: true, isDressed: true) }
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

    /// Whether each of `lines` stands where a list may be: before the method, and under no heading of notes.
    private static func listZones(_ lines: [Line], languages: InputLanguages, isStyle: Bool) -> [Bool] {
        var isList = true
        var sawAmount = false
        return lines.map { line in
            if let heading = RecipeSectionHeadings.reading(of: line.text), !line.isNote {
                // "Tip: …" is that line only; "Assembly: 8 tortillas, 1 avocado" lists.
                if heading.kind == .notes || heading.kind == .leftOut, !heading.rest.isEmpty { return false }
                if heading.kind == .steps, RecipeWebImporter.startsWithAmount(heading.rest) { return isList }
                isList = heading.kind == .ingredients
            } else if isList, sawAmount, PastedRecipeReader.numberedStep(line.text) != nil || (RecipeLineKind.isInstruction(line.text) && RecipeLineSeveral.labelApart(line.text, languages: languages, isStyle: isStyle) == nil) {
                isList = false
            }
            sawAmount = sawAmount || RecipeWebImporter.startsWithAmount(line.text)
            return isList && !line.isNote && !RecipeCardLines.isServingsLine(line.text)
        }
    }

    /// A line that opens on a part's name ("Sauce: 3 tbsp mayo"), as two lines.
    private static func labelled(_ line: Line, languages: InputLanguages, isStyle: Bool) -> [Line] {
        guard !line.isNote, let apart = RecipeLineSeveral.labelApart(line.text, languages: languages, isStyle: isStyle) else { return [line] }
        return apart.map { Line(text: $0, isBulleted: line.isBulleted) }
    }

    /// Fewest amounts in a line for it to be a list written as a paragraph.
    static let minParagraphAmounts = 3

    /// A list and its method written as one paragraph ("8 oz pasta, 2 tbsp butter, 1 tsp pepper. Boil the
    /// pasta. Toss. Serves 2!"), as the list, the method and the servings; any other line as it is.
    private static func listApart(_ line: Line, languages: InputLanguages) -> [Line] {
        guard !line.isNote, RecipeWebImporter.startsWithAmount(line.text), RecipeLineText.has(#"\p{L}[.!]\s+\p{Lu}"#, in: line.text, caseless: false),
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
        guard let found = RecipeLineText.groups(servingsThenTalk, in: line.text) ?? RecipeLineText.groups(servingsThenSize, in: line.text), let servings = found[1], let rest = found[2],
              PastedRecipeReader.servingsCount(in: LanguagePack.folded(servings)) != nil else { return [line] }
        // What is no instruction and no request is said of the dish.
        let isStep = RecipeLineKind.isInstruction(rest) || PastedRecipeReader.readsAsMethod(rest) || RecipeLineNoise.isRequest(rest)
        return [Line(text: servings), Line(text: rest, isNote: !isStep)]
    }

    /// A count of servings and how big one is ("14 servings. 2 c per quart container"). FROZEN.
    static let servingsThenSize = #"^~?\s?(\d{1,2}\s+servings)[.!,;]\s+([^.!]*\b(?:per|each)\b.*)$"#

    /// A servings line, its emoji, and more. FROZEN.
    static let servingsThenTalk = #"^((?:makes|serves|feeds|yields)\s+(?:about\s+)?\d{1,2}(?:\s*[-–]\s*\d{1,2})?(?:\s+\p{L}+){0,3})\s*(?:[\p{Extended_Pictographic}\x{FE0F}]+|[.!])\s+(\p{Lu}.*)$"#

    /// A sentence of a paragraph that states the servings ("… for 30 minutes. Yield: 8 servings. …"). FROZEN.
    static let servingsSentence = #"(?<=[.!?])\s+((?:yields?|serves|servings?|feeds)\s*:?\s*(?:about\s+)?\d{1,2}(?:\s*[-–]\s*\d{1,2})?(?:\s+(?:servings|people|portions))?)\s*(?:[.!]\s*|$)"#

    /// A paragraph with its servings sentence on a line of its own.
    private static func servingsSentenceApart(_ text: String) -> [String] {
        RecipeLineText.replacing(servingsSentence, in: text, with: "\n$1\n").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// A title with its servings ("Sausage traybake 🌭 serves 4"), as two lines.
    private static func servingsApart(_ line: Line) -> [Line] {
        // Without the emoji it ends with, whose variation mark no pattern's end passes over.
        let text = RecipeLineText.withoutTrailingMarks(line.text)
        // "This serves 4 hungry people": no title.
        guard !RecipeLineText.has(PastedRecipeReader.servingsSaid, in: LanguagePack.folded(text)) else { return [line] }
        // "Pho (big pot, 8 servings)", "Oyakodon (2 bowls)": the title stays whole, its servings beside it.
        if let first = text.first, first.isLetter, let count = RecipeLineText.groups(RecipeSectionHeadings.titleBracketServings, in: text, caseless: true)?[1] {
            return [line, Line(text: "Serves " + count)]
        }
        guard let first = text.first, first.isLetter, !RecipeLineNoise.isNutritionHeading(text), let range = RecipeLineText.range(of: RecipeSectionHeadings.titleServings, in: text, caseless: true),
              let found = RecipeLineText.groups(RecipeSectionHeadings.titleServings, in: text), let count = found[1] else { return [line] }
        var title = line
        title.text = text[text.startIndex..<range.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: "-–—|, ").union(.whitespaces))
        guard !title.text.isEmpty else { return [line] }
        // "Pesto pasta (serves 2):": a heading still.
        if line.text.hasSuffix(":") { title.text += ":" }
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

    /// Units spelled in no language but English. FROZEN.
    static let englishSpoons: Set<String> = ["cup", "cups", "tsp", "tsps", "tbsp", "tbsps", "teaspoon", "teaspoons", "tablespoon", "tablespoons", "pinch", "lb", "lbs", "oz", "slice", "slices", "clove", "cloves"]

    /// The first half of "2 cups rice / 2 tazas de arroz": both halves open with the same number and go on
    /// in different words. A second amount ("1 cup / 235 ml milk") has another number or no food before it.
    private static func firstHalf(_ text: String) -> String? {
        guard let found = RecipeLineText.groups(#"^(.+?\S)\s+/\s+(\S.+)$"#, in: text), let first = found[1], let second = found[2],
              let a = number(first), let b = number(second), a == b else { return nil }
        let own = first.split { !$0.isLetter }, other = second.split { !$0.isLetter }
        // "1 tsp salt / 1 tsp pepper": the same language, and two foods.
        if let unit = own.first?.lowercased(), unit == other.first?.lowercased(), englishSpoons.contains(unit) { return nil }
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

    /// The notes among prepared `lines`, their own words.
    static func notes(ofPrepared lines: [String]) -> [String] {
        lines.filter { RecipeLineText.isNote($0) }.map { RecipeLineText.withoutNoteMark($0) }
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
            if let start = stepStart, index > start, index <= last, !line.isBlank, PastedRecipeReader.servingsCount(in: LanguagePack.folded(line.text)) == nil, let before = joined.indices.last {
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

    /// A count alone on its line, beside amounts with units. FROZEN.
    static let countAlone = #"^[x×]?\s*(?:\d{1,2}(?:\s+\d/\d)?|\d/\d|[½¼¾⅓⅔⅛])\s*$"#

    /// `lines` with an amount alone on its line joined to its food: the next line, or the one before it in
    /// a list written food first.
    static func amountsJoined(_ lines: [Line], languages: InputLanguages) -> [Line] {
        let measured = lines.indices.filter { !lines[$0].isBlank && lines[$0].section != .steps && isAmountAlone(lines[$0].text, languages: languages) }
        guard let firstMeasured = measured.first else { return lines }
        // Beside two of them a bare count between foods is an amount too ("Eggs" over "3").
        let counts = measured.count < 2 ? [] : lines.indices.filter { lines[$0].section != .steps && RecipeLineText.has(countAlone, in: lines[$0].text) }
        let alone = (measured + counts).sorted()
        let firstAlone = alone.first ?? firstMeasured
        let before = lines[..<firstAlone].last { !$0.isBlank }
        let after = lines[(firstAlone + 1)...].first { !$0.isBlank }
        let foodFirst = alone.count >= 2 && (before.map { isFoodAlone($0, languages: languages) } ?? false)
            && (after.map { !isFoodAlone($0, languages: languages) } ?? true || isLastAlone(alone, lines, languages: languages) || opensUnderHeading(lines, at: firstAlone))
        var joined: [Line] = []
        var skip: Set<Int> = []
        for index in lines.indices where !skip.contains(index) {
            guard alone.contains(index) else { joined.append(lines[index]); continue }
            if foodFirst, let last = joined.lastIndex(where: { !$0.isBlank }), isFoodAlone(joined[last], languages: languages) {
                joined[last].text = lines[index].text + " " + joined[last].text
            } else if let next = lines.indices.first(where: { $0 > index && !lines[$0].isBlank }), isFoodAlone(lines[next], languages: languages) {
                joined.append(Line(text: lines[index].text + " " + lines[next].text, isBulleted: lines[index].isBulleted, section: lines[index].section))
                skip.insert(next)
            } else {
                // An amount with no food either side is not an ingredient: a note.
                joined.append(Line(text: lines[index].text, isNote: true, section: lines[index].section))
            }
        }
        return joined
    }

    /// Whether the line before the first amount is the first of the list, straight under its heading: a food, and no title.
    private static func opensUnderHeading(_ lines: [Line], at index: Int) -> Bool {
        let before = lines[..<index].filter { !$0.isBlank }.suffix(2)
        return before.count == 2 && before.first.map { RecipeSectionHeadings.reading(of: $0.text)?.kind == .ingredients } ?? false
    }

    /// Whether the list ends on an amount, with no food behind it: one written food first.
    private static func isLastAlone(_ alone: [Int], _ lines: [Line], languages: InputLanguages) -> Bool {
        guard let last = alone.last else { return false }
        return !lines.indices.contains { $0 > last && lines[$0].section == .ingredients && isFoodAlone(lines[$0], languages: languages) && !RecipeLineKind.isInstruction(lines[$0].text) }
    }

    /// Whether a line names a food and no amount: short, no heading, no sentence.
    private static func isFoodAlone(_ line: Line, languages: InputLanguages) -> Bool {
        guard !line.isBlank, !line.isDecorated, RecipeLineKind(line.text, languages: languages) == .phrase else { return false }
        return !line.text.contains(where: \.isNumber) || line.text.first?.isLetter == true
    }

    /// Fewest lines that state their amount last for a list with no heading to be one.
    static let minAmountsLast = 3
    /// Fewest of them before any list.
    static let fewestInOpening = 2

    /// Most words of a line that ends as a sentence and may still be a food and its amount ("Salt 5 g.").
    private static let mostEndedWords = 4

    /// `lines` with an amount written after its food put first, under an ingredients heading or in a list
    /// that does it throughout.
    static func amountsFirst(_ lines: [Line], languages: InputLanguages) -> [Line] {
        // Behind an instruction of a text with no headings a line is as likely one more: only a measured food is turned.
        var isHeaded = false
        var sawStep = false
        // "Country loaf — 2 loaves" over a blank line is the title.
        let title = lines.firstIndex { !$0.isBlank }.flatMap { lines.indices.contains($0 + 1) && lines[$0 + 1].isBlank ? $0 : nil }
        let rewritten = lines.indices.map { index -> String? in
            let line = lines[index]
            guard index != title else { return nil }
            if let heading = RecipeSectionHeadings.reading(of: line.text) { (isHeaded, sawStep) = (heading.kind == .ingredients, false) }
            guard !line.isBlank, !line.isDecorated, line.section != .steps else { return nil }
            if !isHeaded, line.section == .ingredients, RecipeLineKind.isInstruction(line.text) { sawStep = true }
            guard !line.text.hasSuffix(".") || PastedRecipeReader.wordCount(line.text) <= mostEndedWords else { return nil }
            let text = PastedRecipeReader.amountFirst(line.text, languages: languages, isIngredient: true)
            guard text != line.text else { return nil }
            return !sawStep || RecipeWebImporter.parseIngredientLine(text, languages: languages)?.unitReading.isMeasured ?? false ? text : nil
        }
        // A label's own list between them ends the opening ("Chicken - 2 lbs", "Peppers - 3", "Marinade:", …, "Tortillas - 8").
        let isThroughout = zip(lines, rewritten).filter { $0.section == .opening && $1 != nil }.count >= fewestInOpening && rewritten.compactMap(\.self).count >= minAmountsLast
        var changed = lines
        for index in lines.indices {
            guard let text = rewritten[index] else { continue }
            guard lines[index].section == .ingredients || isThroughout else { continue }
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
            let isNumbered = index < lines.count && !lines[index].isNote && RecipeLineText.has(pattern, in: lines[index].text)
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
