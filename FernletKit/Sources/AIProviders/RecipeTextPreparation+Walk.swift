// RecipeTextPreparation+Walk.swift
// AIProviders
//
// The walk that says of every line of a text what it is (2026-12-03): a heading, a line of the list or of the method,
// a note, or one of the few kinds that are no part of a recipe. Nothing else is lost: a line no rule claims stays where
// it stands, and a note stays among the lines, marked as one (`RecipeLineText.noteMark`).
//
// Left out, and only these: macros and the figures of a label, requests, credits, tags and wishes, the buttons, votes
// and scales of a page (`RecipeCardLines`), and what is only marks.
//
// A block of notes, tips, storage, equipment or nutrition ends at a heading, a numbered line, a food before the steps, and
// at a blank line with an instruction behind it.

import Foundation
import FernletDomainModel

nonisolated extension RecipeTextPreparation {
    /// A block a heading opened whose lines are no list and no method.
    enum Block { case none, notes, equipment, nutrition, pageEnd }

    /// Where the walk is.
    struct Walk {
        var kept: [Line] = []
        var section = Section.opening
        var block = Block.none
        var sawSteps = false
        /// Whether the line before was blank.
        var afterBlank = false
        /// The number of the last numbered step.
        var lastStep: Int?
        /// The headings of a text that head nothing: a page's "What you'll need" over talk, where the list comes later.
        var hollow: Set<Int> = []
        /// The short lines that stood over an amount, keyed: what the parts may be named.
        var names: Set<String> = []
        /// Where the last ingredients heading is, and the line the walk is at.
        var lastListHeading = -1
        var index = 0
        /// Whether the ingredients are still to come under a heading of their own.
        var isListAhead: Bool { index < lastListHeading }
        /// Whether anything but servings and notes was kept: the text has its first line. Asked anew of what was kept
        /// since the last line only.
        private(set) var hasOpened = false
        private var looked = 0

        /// How many lines of the method were kept, its headings aside, counted as they come.
        private(set) var stepsKept = 0
        private var counted = 0

        /// Counts the lines of the method kept since it was last asked.
        mutating func countSteps() {
            stepsKept += kept[min(counted, kept.count)...].filter { $0.section == .steps && !$0.isBlank && !$0.isNote && RecipeSectionHeadings.reading(of: $0.text) == nil }.count
            counted = kept.count
        }

        /// Looks at what was kept since it was last asked.
        mutating func look() {
            guard !hasOpened else { return }
            hasOpened = kept[min(looked, kept.count)...].contains { !$0.isBlank && !$0.isNote && PastedRecipeReader.servingsCount(in: LanguagePack.folded($0.text)) == nil }
            looked = kept.count
        }

        /// Keeps a line as a note.
        mutating func note(_ text: String) {
            let said = RecipeLineNoise.withoutTrailingRequest(text).trimmingCharacters(in: .whitespaces)
            guard said.contains(where: { $0.isLetter || $0.isNumber }) else { return }
            kept.append(Line(text: said, isNote: true, section: section))
        }
    }

    /// `lines` without macros, requests, credits, tags and a page's buttons, each with its section, its notes marked.
    static func withoutNoise(_ lines: [Line], languages: InputLanguages) -> [Line] {
        var walk = Walk()
        walk.hollow = hollowHeadings(lines, languages: languages)
        walk.lastListHeading = lines.lastIndex { !$0.isNote && RecipeSectionHeadings.reading(of: $0.text)?.kind == .ingredients } ?? -1
        let statesServings = lines.contains { !$0.isNote && PastedRecipeReader.servingsCount(in: LanguagePack.folded($0.text)) != nil }
        for (index, line) in lines.enumerated() {
            walk.index = index
            let next = lines[(index + 1)...].first { !$0.isBlank && !$0.isNote }
            take(line, next: next, previous: index > 0 ? lines[index - 1] : nil, languages: languages, walk: &walk)
            // "Rigatoni for two": the title says how many it serves, unless a line does.
            if index == 0, !statesServings, let count = RecipeSectionHeadings.titleCount(line.text) ?? RecipeSectionHeadings.bracketCount(line.text) { walk.kept.append(Line(text: "Serves \(count)")) }
            walk.afterBlank = line.isBlank
        }
        return walk.kept
    }

    /// The ingredients headings with no measured food before the next one, and the steps headings before any list, in a text
    /// whose list comes later under a heading of its own.
    private static func hollowHeadings(_ lines: [Line], languages: InputLanguages) -> Set<Int> {
        let kinds = lines.map { line -> RecipeSectionHeadings.Kind? in
            guard !line.isNote, !line.isBlank, let heading = RecipeSectionHeadings.reading(of: line.text), heading.rest.isEmpty else { return nil }
            return heading.kind
        }
        let lists = kinds.indices.filter { kinds[$0] == .ingredients }
        guard lists.count >= 2, let last = lists.last else { return [] }
        let holdsFood = { (range: Range<Int>) -> Bool in range.contains { !lines[$0].isBlank && !lines[$0].isNote && (RecipeMethodSteps.isListLine(lines[$0].text, languages: languages) || listsFoods(lines[$0].text, languages: languages)) } }
        var hollow: Set<Int> = []
        for (position, start) in lists.enumerated() where position + 1 < lists.count && !holdsFood(start..<lists[position + 1]) { hollow.insert(start) }
        // "How to Make It" in the talk above the list.
        for index in kinds.indices where kinds[index] == .steps && index < last && !holdsFood(0..<index) { hollow.insert(index) }
        return hollow
    }

    /// Whether a line is a whole list with commas ("2 lb chicken, 1/4 cup oil, 1 tbsp oregano"), however long.
    private static func listsFoods(_ text: String, languages: InputLanguages) -> Bool {
        RecipeWebImporter.startsWithAmount(text) && PastedRecipeReader.numberedStep(text) == nil && RecipeLineSeveral.amountPieces(text, languages: languages).count >= fewestInline
    }

    // MARK: - One line

    private static func take(_ line: Line, next: Line?, previous: Line?, languages: InputLanguages, walk: inout Walk) {
        walk.look()
        walk.countSteps()
        guard !line.isBlank else { return walk.kept.append(Line(text: "", section: walk.section)) }
        if line.isNote { return walk.note(line.text) }
        if takesHeading(line, walk: &walk) || takesPageEnd(line, walk: &walk) || takesLead(line, next: next, languages: languages, walk: &walk) { return }
        if let count = RecipeCardLines.originalYield(line.text) { return walk.kept.append(Line(text: "Serves \(count)", section: walk.section)) }
        if RecipeCardLines.isFurniture(line.text) { return }
        // Two columns of a label: "0.9g Salt", "5 WW Points".
        if walk.block == .nutrition, RecipeLineText.has(nutritionFigure, in: line.text) { return walk.note(line.text) }
        if RecipeCardLines.isFact(line.text) {
            if let count = RecipeCardLines.statedServings(line.text) { walk.kept.append(Line(text: "Serves \(count)", section: walk.section)) }
            return walk.note(line.text)
        }
        if walk.block != .none, let servings = RecipeSectionHeadings.servingsLine(line.text), RecipeCardLines.isServingsLine(line.text) {
            return walk.kept.append(Line(text: servings, section: walk.section))
        }
        if walk.block != .none, ends(line, languages: languages, walk: walk) { open(after: line, walk: &walk) }
        if !isMeasuredFood(line, next: next, previous: previous, walk: walk), takesNutrition(line, next: next, walk: &walk) { return }
        if asks(line.text), RecipeLineKind(line.text, languages: languages) != .amount { return RecipeLineNoise.isCredit(line.text) ? walk.note(line.text) : () }
        if walk.block != .none { return walk.note(line.text) }
        returnToList(line, next: next, languages: languages, walk: &walk)
        beginPartsMethod(line, next: next, walk: &walk)
        keep(headed(line, next: next, walk: walk), languages: languages, walk: &walk)
    }

    /// Begins the method where it is headed only by its parts' names: a name that stood over amounts stands over a step
    /// ("Dough" over "1. Warm the milk.").
    private static func beginPartsMethod(_ line: Line, next: Line?, walk: inout Walk) {
        guard walk.section != .steps, !walk.sawSteps, let next, PastedRecipeReader.wordCount(line.text) <= RecipeBareHeadings.maxWords, !RecipeWebImporter.startsWithAmount(line.text) else { return }
        let name = RecipeBareHeadings.key(line.text)
        guard !name.isEmpty else { return }
        if RecipeWebImporter.startsWithAmount(next.text), PastedRecipeReader.numberedStep(next.text) == nil {
            walk.names.insert(name)
        } else if walk.names.contains(name), PastedRecipeReader.numberedStep(next.text) != nil || RecipeLineKind.isInstruction(next.text) {
            (walk.section, walk.sawSteps) = (.steps, true)
            walk.kept.append(Line(text: RecipePartsReader.stepsHeadingLine, section: .steps))
        }
    }

    /// A line of the list that heads what the dish is served with ("To serve" over "Steamed rice") as the heading it is.
    private static func headed(_ line: Line, next: Line?, walk: Walk) -> Line {
        guard walk.section == .ingredients, !line.isBulleted, let next, RecipeLineText.has(servingHeading, in: LanguagePack.folded(line.text)), !RecipeLineKind.isInstruction(next.text),
              // "Top with" over "1 cup marinara" is a step that says its food on the next line.
              !RecipeLineText.has(#"\bwith\b"#, in: line.text) || !RecipeWebImporter.startsWithAmount(next.text) else { return line }
        var heading = line
        heading.text = line.text + ":"
        return heading
    }

    /// How a heading over what a dish is served with is worded. FROZEN.
    static let servingHeading = #"^(?:to\s+(?:serve|garnish|finish|decorate|top)|(?:serve|top|topped|served)\s+(?:it\s+)?with|for\s+(?:serving|garnish|the\s+topping)|garnish(?:es)?|(?:optional\s+)?toppings|guarnicion|para\s+(?:servir|decorar|acompanar))(?:\s+\(?(?:optional|opcional)\)?)?$"#

    /// Goes back to the list where one begins behind the method ("Frosting" over "8 oz cream cheese"): a measured food with
    /// another behind it. The name over it is the list's too.
    private static func returnToList(_ line: Line, next: Line?, languages: InputLanguages, walk: inout Walk) {
        guard walk.section == .steps, !line.isNote, RecipeMethodSteps.isListLine(line.text, languages: languages) else { return }
        let last = walk.kept.last { !$0.isBlank && !$0.isNote }
        guard last.map({ RecipeLineText.has(RecipeMethodSteps.hanging, in: $0.text) }) ?? false || RecipeMethodSteps.isServedList(line.text, languages: languages) || next.map({ RecipeMethodSteps.isListLine($0.text, languages: languages) }) ?? false else { return }
        walk.section = .ingredients
        guard let above = walk.kept.lastIndex(where: { !$0.isBlank && !$0.isNote }), walk.kept[above].section == .steps, PastedRecipeReader.numberedStep(walk.kept[above].text) == nil,
              !RecipeLineKind.isInstruction(walk.kept[above].text), PastedRecipeReader.wordCount(walk.kept[above].text) <= RecipeBareHeadings.maxWords, walk.kept[above].text.last != "." else { return }
        walk.kept[above].section = .ingredients
        if RecipeBareHeadings.sectionWords.contains(RecipeBareHeadings.key(walk.kept[above].text)), !walk.kept[above].text.hasSuffix(":") { walk.kept[above].text += ":" }
    }

    /// Keeps a line of the recipe, or of its notes, as what it is.
    private static func keep(_ line: Line, languages: InputLanguages, walk: inout Walk) {
        // A lone "3." in a method is a number whose step stands elsewhere.
        guard walk.section != .steps || line.text.contains(where: \.isLetter) else { return }
        var kept = line
        kept.text = RecipeLineNoise.withoutTrailingRequest(RecipeLineText.replacing(leadingTags, in: line.text, with: ""))
        guard kept.text.contains(where: { $0.isLetter || $0.isNumber }) || kept.text.hasPrefix("~"),
              kept.text == line.text || !RecipeLineNoise.isRequest(kept.text) else { return }
        if isAside(kept, walk: walk) { return walk.note(kept.text) }
        let kind = RecipeLineKind(kept.text, languages: languages)
        walk.lastStep = stepNumber(kept.text) ?? walk.lastStep
        advance(kind, text: kept.text, walk: &walk)
        kept.section = walk.section
        walk.kept.append(kept)
    }

    /// Whether a line asks for something or is a credit: never a title behind a tag ("#ad Cheesy Leek Dip").
    private static func asks(_ text: String) -> Bool {
        guard RecipeLineNoise.isRequest(text) else { return false }
        let untagged = RecipeLineText.replacing(leadingTags, in: text, with: "")
        return untagged == text || RecipeLineNoise.isRequest(untagged) || !RecipeNameLine.isTitle(untagged) || RecipeNameLine.isSentence(untagged)
    }

    /// The tags a line opens with. FROZEN.
    static let leadingTags = #"^(?:#[\p{L}\p{N}_]+\s+)+(?=\p{L})"#

    // MARK: - Headings and blocks

    /// A section heading moves the walk; a heading of notes or equipment opens a block.
    private static func takesHeading(_ line: Line, walk: inout Walk) -> Bool {
        guard let heading = RecipeSectionHeadings.reading(of: line.text), heading.rest.isEmpty else { return false }
        if heading.kind == .steps, !walk.hasOpened, PastedRecipeReader.wordCount(line.text) > 3 { return false }
        if walk.hollow.contains(walk.index) {
            walk.block = .notes
            walk.note(line.text)
            return true
        }
        switch heading.kind {
        case .notes where walk.block == .pageEnd, .leftOut where walk.block == .pageEnd: walk.note(line.text)
        case .notes: walk.block = .notes
        case .leftOut: walk.block = .equipment
        case .ingredients, .steps:
            walk.block = .none
            walk.section = heading.kind == .ingredients ? .ingredients : .steps
            walk.sawSteps = walk.sawSteps || heading.kind == .steps
            var kept = line
            kept.section = walk.section
            walk.kept.append(kept)
        }
        return true
    }

    /// What a page prints behind its method: its buttons are dropped, and from a heading of its own on all is a note.
    private static func takesPageEnd(_ line: Line, walk: inout Walk) -> Bool {
        if walk.hasOpened, RecipePageEnds.isButton(line.text) { return true }
        guard walk.section != .opening, !walk.isListAhead else { return false }
        if walk.block == .none, RecipePageEnds.isSaid(line.text) || (walk.section == .steps && RecipePageEnds.isFigure(line.text)) {
            walk.note(line.text)
            return true
        }
        guard walk.section == .steps, walk.stepsKept > 0 else { return false }
        if walk.block == .pageEnd {
            if let servings = RecipeSectionHeadings.servingsLine(line.text), RecipeCardLines.isServingsLine(line.text) {
                walk.kept.append(Line(text: servings, section: walk.section))
            } else if !RecipeCardLines.isFurniture(line.text) {
                walk.note(line.text)
            }
            return true
        }
        if RecipePageEnds.isEnd(line.text) {
            walk.block = .pageEnd
        } else if RecipePageEnds.isAside(line.text) {
            walk.block = .notes
        } else {
            return false
        }
        if !RecipeCardLines.isFurniture(line.text) { walk.note(line.text) }
        return true
    }

    /// A line that ends in a colon and heads no part of the recipe, kept as a note: what heads credits and sources, whose block
    /// it opens, and in the opening one over talk ("Why I love it:"). "Recipe:" behind the list is the method's heading.
    private static func takesLead(_ line: Line, next: Line?, languages: InputLanguages, walk: inout Walk) -> Bool {
        guard line.text.hasSuffix(":"), !RecipeWebImporter.startsWithAmount(line.text) else { return false }
        let folded = LanguagePack.folded(line.text)
        if walk.section != .opening, RecipeLineText.has(recipeHeading, in: folded) {
            (walk.block, walk.section, walk.sawSteps) = (.none, .steps, true)
            walk.kept.append(Line(text: RecipePartsReader.stepsHeadingLine, section: .steps))
            return true
        }
        let isLong = PastedRecipeReader.wordCount(line.text) > RecipePartsReader.maxTitleWords
        if RecipeLineText.has(credits, in: folded) || (isLong && RecipeLineText.has(creditWords, in: folded)) {
            walk.block = .notes
            walk.note(line.text)
            return true
        }
        guard walk.section == .opening, walk.hasOpened, walk.block == .none, let next, RecipeLineKind(next.text, languages: languages) != .amount,
              isLong || PastedRecipeReader.wordCount(next.text) > RecipePartsReader.maxTitleWords, RecipeSectionHeadings.reading(of: next.text) == nil, !RecipeLineKind.isInstruction(next.text) else { return false }
        walk.note(line.text)
        return true
    }

    /// "Recipe:" over a method. FROZEN.
    static let recipeHeading = #"^\W*(?:the\s+|la\s+)?(?:recipe|receta)\s*:\W*$"#
    /// What heads credits, sources and links. FROZEN.
    static let credits = #"^\W*(?:my\s+)?(?:(?:resources?|credits?|sources?|references?|inspirations?|shout\s?-?outs?|links?|further\s+reading|products?)(?:\s+(?:i\s+)?used)?(?:\s+(?:&|and)\s+\p{L}+)?|(?:recipe\s+)?(?:inspired\s+by|adapted\s+from|based\s+on)|(?:huge\s+|big\s+|special\s+)?thanks\s+to|fuentes|creditos|recursos|inspirad[oa]\s+en|gracias\s+a)\s*:\W*$"#
    /// Words of a sentence that heads them. FROZEN.
    static let creditWords = #"\b(?:creators?|professionals?|accounts?|channels?|blogs?|bloggers?|cookbooks?|videos?|content|articles?|sources?|resources?|inspired|inspiration|creadores|cuentas|canales)\b"#

    /// Whether a block ends at a line: a numbered one, a food before the steps with no list still to come ("1 baking tray"
    /// over the ingredients is equipment), a part's heading, an instruction behind a blank line.
    private static func ends(_ line: Line, languages: InputLanguages, walk: Walk) -> Bool {
        // "Notes" over "1. No browning? …" behind a method with no numbers: the notes' own.
        if let number = stepNumber(line.text) { return number == (walk.lastStep.map { $0 + 1 } ?? 1) && (walk.lastStep != nil || walk.stepsKept < fewestUnnumbered) }
        let isMacros = RecipeLineNoise.isMacros(line.text) || RecipeLineNoise.isNutritionHeading(line.text)
        guard !isMacros else { return false }
        if line.isDecorated || line.text.hasSuffix(":") { return !walk.sawSteps || !walk.isListAhead }
        if RecipeLineKind(line.text, languages: languages) == .amount { return !walk.sawSteps && !walk.isListAhead }
        return walk.afterBlank && !walk.isListAhead && RecipeLineKind.isInstruction(line.text) && !RecipeLineText.has(keepingVerb, in: line.text)
    }

    /// Fewest steps with no number for a method to have none.
    private static let fewestUnnumbered = 2

    /// How a line of storage or serving opens, and no step of the method. FROZEN.
    static let keepingVerb = #"^(?:store|keep|freeze|refrigerate|reheat|thaw|defrost|substitute|swap|use|serve\s+with|leftovers?|make\s+ahead|conserva|guarda|congela|recalienta|sustituye)\b"#

    /// Closes the block before a line; a step behind it is the method's.
    private static func open(after line: Line, walk: inout Walk) {
        walk.block = .none
        if stepNumber(line.text) != nil || (walk.section == .ingredients && RecipeLineKind.isInstruction(line.text)) { (walk.section, walk.sawSteps) = (.steps, true) }
    }

    /// The number a numbered step opens with, or nil.
    private static func stepNumber(_ text: String) -> Int? {
        guard PastedRecipeReader.numberedStep(text) != nil else { return nil }
        return Int(text.drop { !$0.isNumber }.prefix { $0.isNumber })
    }

    // MARK: - Macros

    /// Whether a line that reads as one macro is the food of a list ("100 g fat" in a pastry, "30g protein" in a
    /// shake): it states one figure, stands in the list or opens it, and no line beside it states macros.
    private static func isMeasuredFood(_ line: Line, next: Line?, previous: Line?, walk: Walk) -> Bool {
        guard walk.block != .nutrition, walk.section != .steps, RecipeLineText.has(oneFigure, in: RecipeLineText.withoutEmoji(line.text)) else { return false }
        let states = { (other: Line?) -> Bool in
            guard let text = other?.text, !text.isEmpty else { return false }
            return RecipeLineNoise.isMacros(text) || RecipeLineNoise.isNutritionHeading(text) || RecipeLineNoise.isMacroLabel(text) || RecipeLineNoise.isNutritionScope(text)
        }
        guard !states(next), !states(previous) else { return false }
        // "100 ml milk" / "Protein 25g": a list that states its amounts first names no food so.
        if line.text.lowercased().hasPrefix("protein"), let previous, RecipeWebImporter.startsWithAmount(previous.text) { return false }
        if walk.section == .ingredients { return true }
        // Before any other: only an amount first, straight over the next amount.
        return RecipeWebImporter.startsWithAmount(line.text) && (next.map { RecipeWebImporter.startsWithAmount($0.text) } ?? false) && walk.hasOpened
    }

    /// One macro with its grams and nothing else, as a food of a list is written. FROZEN.
    static let oneFigure = #"^\W*+(?:\d[\d.,/]*\s?(?:g|grams?|oz|servings?)\s(?:of\s)?(?:protein|fat|fib(?:re|er)|carbs?)(?:\s\(\d[\d.]*\s?g\))?|(?:protein|fat|fib(?:re|er))\s?[-–—:]?\s?\d[\d.,]*\s?g)\W*$"#

    /// Macros and the headings over them, with the servings they state kept.
    private static func takesNutrition(_ line: Line, next: Line?, walk: inout Walk) -> Bool {
        let text = line.text
        let nextIsMacros = next.map { RecipeLineNoise.isMacros($0.text) } ?? false
        let isMacros = RecipeLineNoise.isMacros(text)
        // "Nutrition information is an estimate only.": a sentence, and no heading.
        if !isMacros, RecipeLineNoise.isNutritionSentence(text) {
            walk.note(text)
            return true
        }
        let isHeading = RecipeLineNoise.isNutritionHeading(text) || (RecipeLineNoise.isNutritionScope(text) && nextIsMacros)
        let isLabel = RecipeLineNoise.isMacroLabel(text) && (next.map { RecipeLineText.has(#"^\d[\d.,]*\s*(?:g|kcal|cal)?\W*$"#, in: $0.text) } ?? false)
        let isFigure = walk.block == .nutrition && RecipeLineText.has(#"^\d[\d.,]*\s*(?:g|mg|kcal|cal|%)?\W*$"#, in: text)
        if isHeading || isMacros || isLabel || isFigure {
            // "High protein bowl 🔥 480 cal": the title opens the line.
            if isMacros, !isHeading, !walk.hasOpened {
                let title = String(text.prefix { !$0.isNumber }).trimmingCharacters(in: .whitespaces)
                if PastedRecipeReader.wordCount(title) >= 2 { walk.kept.append(Line(text: title)) }
            }
            if let servings = servingsBeside(text) { walk.kept.append(Line(text: servings, section: walk.section)) }
            if isHeading && !isMacros || isLabel { walk.block = .nutrition }
            // Nothing a person wrote is lost: the macros are a note.
            walk.note(text)
            return true
        }
        guard walk.block == .nutrition else { return false }
        // Nothing else is nutrition: a short label without a figure is, a sentence goes on as what it is.
        if RecipeLineText.has(nutritionRow, in: text) {
            walk.note(text)
            return true
        }
        walk.block = walk.sawSteps && !RecipeLineKind.isInstruction(text) ? .notes : .none
        return false
    }

    /// A line of a label that states a figure of it, whichever comes first. FROZEN.
    static let nutritionFigure = #"\b(?:calories|kcal|kj|energy)\b|^\W*(?:of\s+which\s+)?(?:\d[\d.,]*\s*(?:g|mg|mcg|µg|%|iu)?\s*)(?:saturates|saturated|salt|sugars?|fats?|fib(?:re|er)|protein|carbs?|carbohydrates?|sodium|cholesterol|potassium|iron|calcium|ww\s+points?|points?|vitamin\s+\p{L})\b.{0,20}$|^\W*(?:of\s+which\s+)?(?:saturates|saturated(?:\s+fat)?|salt|sugars?|fats?|fib(?:re|er)|protein|carbs?|carbohydrates?|sodium|cholesterol)\s*:?\s*<?\d[\d.,]*\s*(?:g|mg)\W*$|\bww\s+points\b"#

    /// A row of a label beside the macros' own. FROZEN.
    static let nutritionRow = #"^\W*(?:vitamins?\b|calcium|iron|potassium|sodium|cholesterol|sugars?|fib(?:re|er)|saturated|trans|serving\s+size|amount\s+per|%?\s*daily|unsaturated|polyunsaturated|monounsaturated|net\s+carbs?)\b.{0,40}$"#

    /// The servings a macros line also states ("Serves: 2 | Cal 450", "(Macros: Per Serving - 6 Total)").
    private static func servingsBeside(_ text: String) -> String? {
        if let total = RecipeLineText.groups(#"\bper\s+serv(?:e|ing)\s*[-–—:]\s*(\d{1,2})\s+total\b"#, in: text), let count = total[1] { return "Serves " + count }
        // "Per serving (serves 3): 430 cal", "MACROS (4 servings): …".
        if let inside = RecipeLineText.groups(#"\(([^()]{1,30})\)"#, in: text)?[1], let count = RecipeSectionHeadings.servings(in: "(" + inside + ")") { return "Serves \(count)" }
        // "Serving: 1 bowl" says how much one is, not how many there are.
        if let yield = RecipeLineText.groups(#"\byields?\s*:\s*(\d{1,3})\b"#, in: text)?[1].flatMap(Int.init) { return "Serves \(min(yield, RecipeWebImporter.maxImportedServings))" }
        guard !RecipeLineText.has(#"^\W*serving(?:\s+size)?\s*:"#, in: text) else { return nil }
        let cut = text.split(separator: "|").first.map(String.init) ?? text
        let head = RecipeLineText.replacing(#"\s+[-–—]\s+\d.*$"#, in: cut, with: "")
        let count = RecipeSectionHeadings.servings(in: RecipeLineText.withoutEmoji(head)) ?? RecipeSectionHeadings.servings(in: RecipeLineText.withoutEmoji(text))
        guard let count, RecipeLineText.has(#"serv|feeds|makes|portion"#, in: text), !RecipeLineText.has(#"^\W*per\b(?!.*total)"#, in: text) else { return nil }
        return "Serves \(count)"
    }

    // MARK: - Asides

    /// Whether a line is the writer's aside, kept as a note: a time alone before the steps, themselves in the list, how the
    /// dish keeps, talk among the steps.
    private static func isAside(_ line: Line, walk: Walk) -> Bool {
        // A text's first line is its title, whatever it opens with ("15 minute noodles").
        if walk.section != .steps, walk.hasOpened, RecipeLineNoise.isTime(line.text), !RecipeLineNoise.isHeat(line.text), walk.section == .opening || !RecipeLineKind.isInstruction(line.text) { return true }
        if walk.section == .ingredients, RecipeLineNoise.isAside(line.text) { return true }
        if walk.section != .opening, RecipeLineText.has(keeping, in: line.text) { return true }
        return walk.section == .steps && RecipeLineNoise.isTalk(line.text)
    }

    /// How a dish keeps, said of it and not told to the cook. FROZEN.
    static let keeping = #"^(?:it\s+)?(?:freezes|keeps|stores|lasts|reheats)\s+(?:well|great|beautifully|perfectly|fine|for|up|in|about|\d)|^(?:it|they|these|leftovers?)\s+(?:will\s+)?(?:freeze|keep|store|last|reheat)s?\s+(?:well|great|fine|for|up|in|about|\d)"#

    /// Moves the walk on from a line's own shape: the first ingredient, the first step after the last.
    private static func advance(_ kind: RecipeLineKind, text: String, walk: inout Walk) {
        switch kind {
        case .amount where walk.section == .opening: walk.section = .ingredients
        case .step where walk.section == .ingredients && PastedRecipeReader.numberedStep(text) != nil:
            (walk.section, walk.sawSteps) = (.steps, true)
        default: break
        }
    }
}
