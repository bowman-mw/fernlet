// RecipeLineReading.swift
// AIProviders
//
// The walk of the line-by-line reader over a text's prepared lines (2026-12-02): what each line adds to
// the recipe, and which of the opening lines is its name.

import Foundation
import FernletDomainModel

/// The line-by-line reader's state. See the file header.
nonisolated struct RecipeLineReading {
    /// Where the walk is: before any ingredient, among them, or at the steps.
    private enum Section { case opening, ingredients, steps }

    private let isNarrative: Bool
    private let languages: InputLanguages
    private var section = Section.opening
    private var opening: [String] = []
    private var servings: Int?
    private var ingredients: [PastedIngredientLine] = []
    private var steps: [String] = []
    /// The part whose ingredients are being read ("Garnish"), and the first step under its list: the part's
    /// own when a method of the dish follows.
    private var partName: String?
    private var partStep: (index: Int, name: String)?

    /// A reading of a text told in sentences, or of any other.
    init(isNarrative: Bool, languages: InputLanguages) {
        self.isNarrative = isNarrative
        self.languages = languages
    }

    // MARK: - One line

    /// Adds one prepared line; `next` is the line after it.
    mutating func take(_ line: String, next: String?) {
        let decorated = RecipePartsReader.decoratedHeading(line)
        let text = PastedRecipeReader.strippedBullet(decorated ?? line)
        guard !text.isEmpty else { return }
        let folded = LanguagePack.folded(text.lowercased()).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        if PastedRecipeReader.ingredientHeadings.contains(folded) { section = .ingredients; return }
        if PastedRecipeReader.stepHeadings.contains(folded) { return beginMethod() }
        if RecipeLineKind.statedMakes(folded, languages: languages) != nil { return }
        if let count = PastedRecipeReader.servingsCount(in: folded) { servings = servings ?? count; return }
        if decorated != nil {
            // "~caramelized onions~": the recipe's name when it comes first, else a part's name.
            if opening.isEmpty && section == .opening { opening.append(text) }
            return
        }
        if text.hasSuffix(":"), !RecipeWebImporter.startsWithAmount(text) {
            partName = section == .ingredients ? RecipePartsReader.partTitle(text) : nil
            return
        }
        if let step = PastedRecipeReader.numberedStep(text) {
            if section != .steps { beginMethod() }
            steps.append(step)
            return
        }
        guard section != .steps else { return addStep(text) }
        if isNarrative, takesSentence(text) { return }
        takeIngredient(text, next: next)
    }

    /// A line before the steps: an ingredient or several, a step among them, or an opening line.
    private mutating func takeIngredient(_ text: String, next: String?) {
        let inList = section == .ingredients
        let shares = inList || opensList(text)
            ? RecipeLineSeveral.shares(of: PastedRecipeReader.amountFirst(text, languages: languages, isIngredient: inList), languages: languages) : []
        if shares.count < 2, isInstruction(text) {
            guard inList else { return openOrNote(text) }
            return addInstruction(text, next: next)
        }
        guard !shares.isEmpty else {
            // "ICE" over "1 scoop protein", under the title: a food with no amount.
            if opensListUnamounted(text, next: next), let line = PastedRecipeReader.unparsedIngredient(text) {
                ingredients.append(line)
                section = .ingredients
                return
            }
            return openOrNote(text)
        }
        let read = shares.compactMap { PastedRecipeReader.ingredientLine($0, inList: inList || shares.count > 1, languages: languages) }
        guard !read.isEmpty else {
            // A bare mark ("~" alone above its amount) names no food.
            guard inList, text.contains(where: \.isLetter) else { return inList ? () : openOrNote(text) }
            return addInstruction(text, next: next)
        }
        ingredients.append(contentsOf: read.prefix(max(0, RecipeWebImporter.maxImportedIngredients - ingredients.count)))
        section = .ingredients
    }

    /// Foods a list with no heading opens on with no amount. FROZEN (`LocalizationBoundaryTests.frozenRecipeLineReading`).
    static let plainFirstFoods: Set<String> = ["ice", "salt", "pepper", "oil", "butter", "water", "eggs", "cooking spray", "olive oil", "salt and pepper", "bread", "rice"]

    /// Whether a line under the title is a plain food straight above the first amount.
    private func opensListUnamounted(_ text: String, next: String?) -> Bool {
        guard section == .opening, !opening.isEmpty, let next, RecipeWebImporter.startsWithAmount(next), !RecipeLineNoise.isTime(next) else { return false }
        return Self.plainFirstFoods.contains(RecipeLineNoise.bare(text))
    }

    /// Whether a line before any ingredient starts the list: it opens with an amount and is no title.
    private func opensList(_ text: String) -> Bool {
        guard RecipeWebImporter.startsWithAmount(text) else {
            // "A cup of flour", "Dash of cayenne" with no heading over them.
            guard ingredients.isEmpty == false || opening.isEmpty == false else { return false }
            return RecipeLineKind(text, languages: languages) == .amount
        }
        return !RecipeLineKind.isNumberedTitle(text) && !RecipeLineNoise.isTime(text)
    }

    /// Whether a line is an instruction whatever stands around it.
    private func isInstruction(_ text: String) -> Bool {
        if RecipeLineNoise.isHeat(text) || (RecipeLineNoise.isTime(text) && RecipeWebImporter.startsWithAmount(text)) { return true }
        guard !RecipeWebImporter.startsWithAmount(text) else { return isAmountSentence(text) }
        if SubjectiveMeasure.reading(of: text) != nil { return false }
        if PastedRecipeReader.readsAsMethod(text) { return true }
        return section == .ingredients && RecipeLineKind.endsAsSentence(text)
    }

    /// Whether a line opens with an amount and goes on as an instruction ("2 tsp oil and bake at 190°C …").
    private func isAmountSentence(_ text: String) -> Bool {
        guard text.hasSuffix(".") || text.hasSuffix("!"), PastedRecipeReader.wordCount(text) > PastedRecipeReader.maxPhraseWords else { return false }
        let words = LanguagePack.folded(text).split { !$0.isLetter && $0 != "-" }.map(String.init)
        return zip(words, words.dropFirst()).contains { $0 == "and" && RecipeLineKind.opensStep($1) }
    }

    /// A step among the ingredients: the list ends there unless it goes on with an amount. The foods a
    /// sentence that opens with an amount states are ingredients too.
    private mutating func addInstruction(_ text: String, next: String?) {
        if RecipeWebImporter.startsWithAmount(text) {
            for food in RecipeNarrative.ingredients(in: text, languages: languages) {
                if let line = PastedRecipeReader.ingredientLine(food, inList: true, languages: languages) { ingredients.append(line) }
            }
        }
        file(text)
        let nextOpens = next.map { RecipeWebImporter.startsWithAmount($0) || PastedRecipeReader.ingredientHeadings.contains(RecipeLineNoise.bare($0)) } ?? false
        let nextIsShort = next.map { !isInstruction($0) && PastedRecipeReader.looksLikeIngredient($0) } ?? false
        if !nextOpens, !nextIsShort, !ingredients.isEmpty { section = .steps }
    }

    /// A sentence of a recipe told in them: its foods, and itself as a step.
    private mutating func takesSentence(_ text: String) -> Bool {
        let kind = RecipeLineKind(text, languages: languages)
        guard kind == .step || kind == .phrase else { return false }
        let foods = RecipeNarrative.ingredients(in: text, languages: languages)
        guard !foods.isEmpty || (section == .ingredients && (kind == .step || PastedRecipeReader.readsAsMethod(text))) else { return false }
        let read = foods.compactMap { PastedRecipeReader.ingredientLine($0, inList: true, languages: languages) }
        ingredients.append(contentsOf: read.prefix(max(0, RecipeWebImporter.maxImportedIngredients - ingredients.count)))
        addStep(text)
        if !read.isEmpty { section = .ingredients }
        return true
    }

    private mutating func openOrNote(_ text: String) {
        opening.append(text)
    }

    private mutating func addStep(_ text: String) {
        guard !RecipeLineNoise.isTalk(text) else { return }
        file(text)
    }

    /// Files a step, under its part's name when it is the first below that part's list.
    private mutating func file(_ text: String) {
        if let name = partName { partStep = (steps.count, name) }
        partName = nil
        steps.append(String(text.prefix(RecipeWebImporter.maxImportedStepTextCharacters)))
    }

    /// The dish's method begins: a step filed under a part's list before it is that part's own, and says so
    /// ("Garnish: Toss the crumbs and toast them.").
    private mutating func beginMethod() {
        section = .steps
        partName = nil
        guard let own = partStep, steps.indices.contains(own.index) else { return }
        steps[own.index] = String((own.name + ": " + steps[own.index]).prefix(RecipeWebImporter.maxImportedStepTextCharacters))
        partStep = nil
    }

    // MARK: - The recipe

    /// The recipe read; nil when no ingredient was.
    func draft() -> PastedRecipeDraft? {
        guard !ingredients.isEmpty else { return nil }
        let body = ingredients.map(\.food) + steps
        let nameIndex = RecipeNameLine.index(in: opening, body: body)
        let name = nameIndex.map { RecipeNameLine.name(opening[$0]) } ?? ""
        let notes = opening.enumerated().filter { $0.offset != nameIndex }.map(\.element).prefix(PastedRecipeReader.maxNoteLines)
        return PastedRecipeDraft(
            name: name, servings: servings ?? RecipeSectionHeadings.divided(steps) ?? 1,
            ingredients: Array(ingredients.prefix(RecipeWebImporter.maxImportedIngredients)),
            steps: Array(steps.prefix(RecipeWebImporter.maxImportedSteps)),
            reader: .lineByLine,
            notes: String(notes.joined(separator: "\n").prefix(PastedRecipeReader.maxNoteCharacters)))
    }
}

/// Which of a text's opening lines names its dish. See `RecipeLineReading`.
nonisolated enum RecipeNameLine {
    /// The index of the line that names the dish among `opening`, or nil when there is none. The first line,
    /// unless it is a hook (longer than a title, a question, or no word of it in the recipe) and a later
    /// line is a short title.
    static func index(in opening: [String], body: [String]) -> Int? {
        guard let first = opening.first else { return nil }
        let said = RecipePartLinker.forms(body.flatMap { RecipePartLinker.contentWords($0) })
        let named = { (line: String) -> Int in RecipePartLinker.contentWords(line).filter { RecipePartLinker.says(said, $0) }.count }
        let isPlainTitle = isTitle(first)
        if isPlainTitle, named(first) > 0 { return 0 }
        // Two of the recipe's own words: "Butter" over a grilled cheese is an ingredient, not its name.
        let later = opening.indices.dropFirst().first { isTitle(opening[$0]) && named(opening[$0]) >= 2 }
        if let later { return later }
        // A shout before the ingredients, under a line that is no name ("Careful: you will want these daily").
        if !isCapitalised(first), let shout = opening.indices.dropFirst().first(where: { isTitle(opening[$0]) && isShout(opening[$0]) }) { return shout }
        if isPlainTitle { return 0 }
        return opening.indices.dropFirst().first { isTitle(opening[$0]) && isCapitalised(opening[$0]) } ?? 0
    }

    /// The dish's name when `line`, the name a reader took, is a title a person wrote and no hook: as long
    /// as a title, with a word of it said again in `body` (the recipe's lines and steps). A longer line gives
    /// its first sentence that is one ("…, part 2. Leek and Potato Soup."). Emoji and end marks go, and a
    /// title in capitals is written with ordinary ones. Nil for anything else.
    static func dishTitle(_ line: String, saidIn body: [String]) -> String? {
        let said = RecipePartLinker.forms(body.flatMap { RecipePartLinker.contentWords($0) })
        let sentences = RecipePostCaption.sentences(line)
        let pieces = isTitle(RecipePostName.title(of: line)) && sentences.count < 2 ? [line] : sentences
        var best: (text: String, words: Int)?
        // R2: a name line holds a sentence or two.
        for (index, piece) in pieces.flatMap(segments).prefix(RecipePartsReader.maxTitleScan).enumerated() {
            let text = RecipePostName.title(of: piece)
            let words = RecipePartLinker.contentWords(text)
            let named = words.filter { RecipePartLinker.says(said, $0) }.count
            guard isTitle(text), !isSentence(text), !RecipeLineText.has(RecipePostName.hookOpening, in: text), !RecipeLineText.withoutEmoji(piece).trimmingCharacters(in: .whitespaces).hasSuffix("?"), index == 0 || pieces.count == 1 || isCapitalised(text),
                  index == 0 || best == nil || isCapitalised(text), named > best?.words ?? 0,
                  RecipeSectionHeadings.reading(of: piece) == nil, !RecipeLineText.has(#"^(?:ingredients?|ingredientes|instructions|method|directions)\b"#, in: piece), !RecipeWebImporter.startsWithAmount(text) || RecipeLineKind.isNumberedTitle(text) else { continue }
            best = (isShout(text) ? SpokenStepText.titled(text.lowercased().split(separator: " ").map(String.init)) : text, named)
        }
        return best?.text
    }

    /// A line as what stands between its emoji ("Lunch box idea no. 12 🍱 Pesto pasta salad").
    private static func segments(_ line: String) -> [String] {
        line.split(whereSeparator: { RecipeLineText.isPictograph($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains(where: \.isLetter) }
    }

    /// Whether a title's words are a sentence's about the dish ("This one is a must").
    static func isSentence(_ text: String) -> Bool {
        SpokenStepText.nameWords(text).contains { word in
            let folded = word.lowercased().replacingOccurrences(of: "’", with: "'")
            // "Marry Me Chicken", "My Big Fat Greek Salad": a title's own words.
            return SpokenStepText.sentenceWords.contains(folded) && !["me", "my", "ever"].contains(folded)
        }
    }

    /// Whether a line is as long as a title and ends like one.
    static func isTitle(_ line: String) -> Bool {
        let text = RecipeLineText.withoutTrailingMarks(RecipeLineText.withoutEmoji(line))
        guard let last = text.last, !".?,;".contains(last) else { return false }
        let words = PastedRecipeReader.wordCount(text)
        return words >= 1 && words <= RecipePartsReader.maxTitleWords
    }

    /// Whether most of a line's longer words open with a capital.
    static func isCapitalised(_ line: String) -> Bool {
        let words = line.split(separator: " ").filter { $0.filter(\.isLetter).count >= 4 }
        guard words.count >= 2 else { return false }
        return words.filter { $0.first(where: \.isLetter)?.isUppercase ?? false }.count * 2 > words.count
    }

    /// Whether a line is two words or more, all in capitals.
    static func isShout(_ line: String) -> Bool {
        PastedRecipeReader.wordCount(line) >= 2 && line.filter(\.isLetter).count >= 6 && !line.contains(where: \.isLowercase)
    }

    /// Longest line kept whole as a name.
    static let maxWholeCharacters = 100

    /// A line as a name: whole when it is short enough, else its first sentence, else cut to a name's length.
    static func name(_ line: String) -> String {
        let cap = RecipeWebImporter.maxImportedNameCharacters
        let sentence = RecipePostCaption.sentences(line).first ?? line
        // "Pumpkin Rolls 🧡 Tender, crisp …": the title ends at its emoji.
        let title = line.prefix { !RecipeLineText.isPictograph($0) }.trimmingCharacters(in: .whitespaces)
        if title.count < line.count, isTitle(title), PastedRecipeReader.wordCount(title) >= 2, !isTitle(line),
           line.dropFirst(title.count).contains(where: \.isLetter) { return title }
        // "Sticky sesame tofu!! So happy with …": the title and the talk after it.
        if sentence.count < line.count, isTitle(sentence), PastedRecipeReader.wordCount(sentence) >= 2 { return sentence }
        guard line.count > maxWholeCharacters else { return line }
        return String((sentence.count <= cap ? sentence : line).prefix(cap))
    }
}

extension ParsedIngredientLine.UnitReading {
    /// Whether the amount was measured by a unit, a count noun or the eye, and is not a bare count.
    nonisolated var isMeasured: Bool {
        switch self {
        case .stated, .byEye, .countNoun, .bottle: true
        case .countWord, .bareCount: false
        }
    }
}
