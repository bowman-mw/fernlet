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
    /// What stands among the lines as a note, and how many of them stand before the first ingredient.
    private var notes: [String] = []
    private var notesBeforeList = 0
    /// Which of them the writer numbered.
    private var numberedSteps: Set<Int> = []
    /// The part whose ingredients are being read ("Garnish"), and the first step under its list: the part's
    /// own when a method of the dish follows.
    private var partName: String?
    /// The stretch of the method whose first step comes next.
    private var groupName: String?
    /// The names over foods among the list, and how many foods stand before each.
    private var groups: [(name: String, first: Int)] = []
    /// Whether the line before was an instruction among the ingredients.
    private var lastWasStep = false
    /// Whether a heading stands over the list being read, and whether one of the method's is still to come.
    private var isHeaded = false
    private var isMethodAhead = false
    private var partStep: (index: Int, name: String)?

    /// A reading of a text told in sentences, or of any other.
    init(isNarrative: Bool, languages: InputLanguages) {
        self.isNarrative = isNarrative
        self.languages = languages
    }

    /// How many cups the dish makes, when it says no servings: a cup each ("Makes about 8 cups").
    private var cupsMade: Int?
    /// Fewest cups that are portions, and no sauce.
    static let fewestCupsMade = 4.0
    /// Dishes that go on others by the spoon, whose cups are no portions. FROZEN.
    static let pouredDishes = #"\b(?:sauces?|dressings?|stock|broth|syrups?|jam|jelly|salsa|pesto|marinade|gravy|icing|frosting|glaze|seasoning|rub|mix|paste|butter|vinaigrette|marinara|ketchup|relish|chutney|caldo|salsas?)\b"#

    // MARK: - One line

    /// Adds one prepared line; `next` is the line after it, and `isMethodAhead` whether a heading of the method's is.
    mutating func take(_ line: String, next: String?, isMethodAhead: Bool = false) {
        self.isMethodAhead = isMethodAhead
        if ingredients.isEmpty { notesBeforeList = notes.count }
        if RecipeLineText.isNote(line) { return notes.append(RecipeLineText.withoutNoteMark(line)) }
        let decorated = RecipePartsReader.decoratedHeading(line)
        let text = PastedRecipeReader.strippedBullet(decorated ?? line)
        guard !text.isEmpty else { return }
        let folded = LanguagePack.folded(text.lowercased()).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        if PastedRecipeReader.ingredientHeadings.contains(folded) { (section, isHeaded) = (.ingredients, true); return }
        if PastedRecipeReader.stepHeadings.contains(folded) { return beginMethod() }
        if RecipeLineKind.statedMakes(folded, languages: languages) != nil {
            // "Yield: about 2 ½ quarts (10 servings)": the servings it states too.
            if let count = RecipeSectionHeadings.servings(in: RecipeLineText.groups(#"\(([^()]*)\)"#, in: folded)?[1] ?? "") { servings = servings ?? count }
            if let made = RecipeLineKind.statedMakes(folded, languages: languages), made.unit == RecipeUnit.cup.rawValue, made.quantity >= Self.fewestCupsMade, !RecipeLineText.has(Self.pouredDishes, in: opening.joined(separator: " ")) { cupsMade = cupsMade ?? Int(min(made.quantity, Double(RecipeWebImporter.maxImportedServings))) }
            return notes.append(text)
        }
        if let count = PastedRecipeReader.servingsCount(in: folded) { servings = servings ?? count; return }
        if decorated != nil {
            // "~caramelized onions~": the recipe's name when it comes first, else a part's name.
            if opening.isEmpty && section == .opening { opening.append(text) } else if section == .ingredients { openGroup(text) }
            return
        }
        if text.hasSuffix(":"), !RecipeWebImporter.startsWithAmount(text) {
            // "Brown together. Add:" over the list it leads to.
            if section != .opening || !opening.isEmpty, RecipeLineText.has(RecipeMethodSteps.leading, in: text) { return file(text) }
            // A sentence that ends in a colon leads on and heads nothing.
            if PastedRecipeReader.wordCount(text) > RecipePartsReader.maxTitleWords { return section == .steps ? file(text) : notes.append(text) }
            // "My pesto:" over the list: the recipe's name when nothing else is.
            if section == .opening, opening.isEmpty { opening.append(text.trimmingCharacters(in: CharacterSet(charactersIn: ": "))) }
            partName = section == .ingredients ? RecipePartsReader.partTitle(text) : nil
            if section == .ingredients || (section == .opening && ingredients.isEmpty && !opening.isEmpty && RecipeBareHeadings.isPartName(text.trimmingCharacters(in: CharacterSet(charactersIn: ": ")))) { openGroup(text) }
            if section == .steps || (section == .ingredients && RecipeSectionHeadings.isStepGroup(text)) { (groupName, partName) = (RecipeLineText.withoutEmoji(text).trimmingCharacters(in: CharacterSet(charactersIn: ": ")), nil) }
            if section == .steps, opensFoods(text, next: next) { section = .ingredients }
            return
        }
        if let step = PastedRecipeReader.numberedStep(text) {
            if section != .steps { beginMethod() }
            numberedSteps.insert(steps.count)
            steps.append(grouped(step))
            return
        }
        if section == .steps, beginsSecondList(text, next: next) { section = .ingredients }
        guard section != .steps else { return addStep(text) }
        if isNarrative, takesSentence(text) { return }
        takeIngredient(text, next: next)
    }

    /// A line before the steps: an ingredient or several, a step among them, or an opening line.
    private mutating func takeIngredient(_ text: String, next: String?) {
        let inList = section == .ingredients
        // "3 DIPS FOR GAME DAY" under the name of the first of them.
        if ingredients.isEmpty, inList || !opening.isEmpty, RecipeLineText.has(RecipeLineKind.seriesTitle, in: text), RecipeLineKind.isNumberedTitle(text) { return notes.append(text) }
        if inList, let next, RecipeLineText.has(Self.timeHeading, in: LanguagePack.folded(text)), RecipeLineKind.isInstruction(next) { return addInstruction(text, next: next) }
        if inList, isListedFood(text), let line = PastedRecipeReader.unparsedIngredient(text) { return ingredients.append(line) }
        if inList, !lastWasStep, RecipeLineKind.isTopping(text), let line = toppingFood(text) { return ingredients.append(line) }
        if RecipeLineKind.isInstruction(text) { return inList ? addInstruction(text, next: next) : openOrNote(text) }
        if inList, ordersListed(text) { return addInstruction(text, next: next) }
        let shares = inList || opensList(text)
            ? RecipeLineSeveral.shares(of: PastedRecipeReader.amountFirst(text, languages: languages, isIngredient: inList), languages: languages) : []
        if shares.count < 2, isInstruction(text) {
            guard inList else { return openOrNote(text) }
            return addInstruction(text, next: next)
        }
        guard !shares.isEmpty else {
            // "ICE" over "1 scoop protein", under the title: a food with no amount.
            if opensListUnamounted(text, next: next), let line = PastedRecipeReader.ingredientLine(text, inList: true, languages: languages) {
                ingredients.append(line)
                section = .ingredients
                return
            }
            return openOrNote(text)
        }
        let read = shares.compactMap { PastedRecipeReader.ingredientLine($0, inList: inList || shares.count > 1, languages: languages) }
        guard !read.isEmpty else {
            // "50 g 🧈": the emoji is the food.
            if !inList, text.last.map({ RecipeLineText.isPictograph($0) }) ?? false, opensList(text), !opening.isEmpty, let line = PastedRecipeReader.unparsedIngredient(text) {
                ingredients.append(line)
                section = .ingredients
                return
            }
            // A bare mark ("~" alone above its amount) names no food.
            guard inList, text.contains(where: \.isLetter) else { return inList ? () : openOrNote(text) }
            return addInstruction(text, next: next)
        }
        // What a line says past the longest kept is not lost.
        if text.count > RecipeWebImporter.maxImportedIngredientLineCharacters { notes.append(text) }
        ingredients.append(contentsOf: read.prefix(max(0, RecipeWebImporter.maxImportedIngredients - ingredients.count)))
        section = .ingredients
        lastWasStep = false
    }

    /// Whether a line between the list's heading and the method's is one of its foods though a verb is spelled as its first
    /// word ("Season salt", "Toast, buttered"): short, with no figure and no end.
    private func isListedFood(_ text: String) -> Bool {
        guard isHeaded, isMethodAhead, text.last.map({ !".!?:".contains($0) }) ?? false, !text.contains(where: \.isNumber), PastedRecipeReader.wordCount(text) <= RecipeBareHeadings.maxWords else { return false }
        guard let first = LanguagePack.folded(text).split(whereSeparator: { !$0.isLetter && $0 != "-" }).first.map(String.init) else { return false }
        return RecipeLineKind.opensStep(first) && (RecipeLineKind.eitherVerbs.contains(first) || !RecipeLineKind.plainVerbs.contains(first))
    }

    /// The food of "Top with soda", on the line as it is written.
    private func toppingFood(_ text: String) -> PastedIngredientLine? {
        let food = RecipeLineText.replacing(RecipeLineKind.topping, in: text, with: "")
        guard var line = PastedRecipeReader.ingredientLine(food, inList: true, languages: languages) else { return nil }
        line.original = text
        return line
    }

    /// Whether a sentence of plain foods only puts those of the list in order ("Bread, butter, ham, cheese, bread.").
    private func ordersListed(_ text: String) -> Bool {
        guard text.hasSuffix("."), text.contains(","), !text.contains(where: \.isNumber), ingredients.count >= 2 else { return false }
        let words = RecipePartLinker.contentWords(text)
        let listed = RecipePartLinker.forms(ingredients.flatMap { RecipePartLinker.contentWords($0.food) })
        return words.count >= 3 && words.allSatisfy { RecipePartLinker.says(listed, $0) }
    }

    /// When a stretch of the method is done, said over it ("The night before", "To bake"). FROZEN.
    static let timeHeading = #"^\W*(?:the\s+)?(?:night|day)\s+before\W*$|^\W*(?:in\s+the\s+(?:morning|evening)|the\s+next\s+(?:day|morning)|(?:the\s+)?day\s+of|to\s+bake|to\s+cook|when\s+ready\s+to\s+(?:bake|cook|eat|serve))\W*$"#

    /// Foods a list with no heading opens on with no amount. FROZEN (`LocalizationBoundaryTests.frozenRecipeLineReading`).
    static let plainFirstFoods: Set<String> = ["ice", "salt", "pepper", "oil", "butter", "water", "eggs", "cooking spray", "olive oil", "salt and pepper", "bread", "rice"]

    /// Whether a line under the title is a plain food straight above the first amount, or a food by eye above another.
    private func opensListUnamounted(_ text: String, next: String?) -> Bool {
        guard section == .opening, let next, (RecipeWebImporter.startsWithAmount(next) && !RecipeLineNoise.isTime(next)) || RecipeEyeAmount.opens(next) else { return false }
        // "Glug of olive oil" over "1/2 onion, sliced".
        if RecipeEyeAmount.opens(text), PastedRecipeReader.looksLikeIngredient(text) { return true }
        guard !opening.isEmpty, RecipeWebImporter.startsWithAmount(next) else { return false }
        return Self.plainFirstFoods.contains(RecipeLineNoise.bare(text))
    }

    /// Whether a line before any ingredient starts the list: it opens with an amount and is no title.
    private func opensList(_ text: String) -> Bool {
        guard RecipeWebImporter.startsWithAmount(text) else {
            // "A cup of flour", "Dash of cayenne" with no heading over them.
            guard ingredients.isEmpty == false || opening.isEmpty == false else { return false }
            // "Zest of 2 lemons" under the title.
            if text.contains(where: \.isNumber) || RecipeLineText.has(#"\b(?:half|quarter|one|two|three|four)\b"#, in: text), RecipeLineMeasures.citrusPart(text, languages: languages) != nil || RecipeLineSeveral.juiceAndZest(text) != nil { return true }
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
        if RecipeWebImporter.startsWithAmount(text), !RecipeLineNoise.isHeat(text) {
            for food in RecipeNarrative.ingredients(in: text, languages: languages) {
                if let line = PastedRecipeReader.ingredientLine(food, inList: true, languages: languages) { ingredients.append(line) }
            }
        }
        file(text)
        // A method in one paragraph is all of it.
        if RecipeMethodSteps.paragraph(text).count > 1, !ingredients.isEmpty { section = .steps }
        // Between a list's heading and the method's the list goes on.
        guard section != .steps, !(isHeaded && isMethodAhead) else { return }
        let nextOpens = next.map { RecipeWebImporter.startsWithAmount($0) || PastedRecipeReader.ingredientHeadings.contains(RecipeLineNoise.bare($0)) } ?? false
        // "Note to self: 12 limes = 8 oz" behind a step is said of the dish.
        let nextIsShort = next.map { !isInstruction($0) && PastedRecipeReader.looksLikeIngredient($0) && !RecipeLineText.has(#"^\p{L}[^:]*:\s+\S"#, in: $0) } ?? false
        // Two instructions in a row: the method has begun.
        let followsStep = lastWasStep
        lastWasStep = true
        if !nextOpens, !nextIsShort || followsStep, !ingredients.isEmpty { section = .steps }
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
        guard !RecipeLineNoise.isTalk(text) else { return notes.append(text) }
        file(text)
    }

    /// Whether a line among the steps opens a list of its own ("Frosting" over "8 oz cream cheese"): a measured food, and
    /// another behind it, or a step before it that says no food yet ("Toss with").
    private func beginsSecondList(_ text: String, next: String?) -> Bool {
        guard RecipeMethodSteps.isListLine(text, languages: languages) else { return false }
        if let last = steps.last, RecipeLineText.has(RecipeMethodSteps.hanging, in: last) { return true }
        return RecipeMethodSteps.isServedList(text, languages: languages) || next.map { RecipeMethodSteps.isListLine($0, languages: languages) } ?? false
    }

    /// What foods with no amount are listed under behind the method. FROZEN.
    static let foodHeadings = #"^\W*(?:(?:optional\s+)?toppings?(?:\s+ideas)?|topping\s+options|garnish(?:es)?|serve\s+(?:it\s+)?with|to\s+serve|to\s+finish|for\s+serving|guarnicion|acompanamiento)\W*$"#

    /// Whether a heading among the steps heads foods: one of those, over a short line that is no instruction.
    private func opensFoods(_ heading: String, next: String?) -> Bool {
        guard let next, RecipeLineText.has(Self.foodHeadings, in: LanguagePack.folded(heading)), !RecipeLineText.isNote(next), !RecipeLineKind.isInstruction(next), PastedRecipeReader.numberedStep(next) == nil else { return false }
        return PastedRecipeReader.wordCount(next) <= PastedRecipeReader.maxFoodWords && next.last.map { !".!?".contains($0) } ?? false
    }

    /// Remembers a name over the foods that come next, behind the first of the list.
    private mutating func openGroup(_ text: String) {
        guard !RecipeSectionHeadings.isStepGroup(text), let name = RecipePartsReader.partTitle(text) else { return }
        groups.append((name, ingredients.count))
    }

    /// The names over foods of a list that is read as one, each with its foods: the list has no place for a name, and nothing
    /// of a text is lost.
    private func groupNotes() -> [String] {
        groups.indices.compactMap { index in
            let (name, first) = groups[index]
            let end = index + 1 < groups.count ? groups[index + 1].first : ingredients.count
            let foods = ingredients.indices.filter { $0 >= first && $0 < end }.map { ingredients[$0].original }
            // Over the whole list it says no more than its name.
            if foods.count == ingredients.count { return isSaid(name) ? nil : name }
            return foods.isEmpty || steps.contains { $0.hasPrefix(name + ": ") } ? nil : name + ": " + foods.joined(separator: ", ")
        }
    }

    /// Whether the opening says a name already.
    private func isSaid(_ name: String) -> Bool {
        let said = RecipePartLinker.forms(opening.flatMap { RecipePartLinker.contentWords($0) })
        let words = RecipePartLinker.contentWords(name)
        return words.isEmpty || words.allSatisfy { RecipePartLinker.says(said, $0) }
    }

    /// Files a step, under its part's name when it is the first below that part's list.
    private mutating func file(_ text: String) {
        if let name = partName { partStep = (steps.count, name) }
        partName = nil
        steps.append(String(grouped(text).prefix(RecipeWebImporter.maxImportedStepTextCharacters)))
    }

    /// A step behind the name of the stretch of the method it opens ("Prep work: Toast the nuts."): the model has no place
    /// for a heading among the steps, and nothing of a text is lost.
    private mutating func grouped(_ text: String) -> String {
        guard let name = groupName else { return text }
        groupName = nil
        return name + ": " + text
    }

    /// The dish's method begins: a step filed under a part's list before it is that part's own, and says so
    /// ("Garnish: Toss the crumbs and toast them.").
    private mutating func beginMethod() {
        section = .steps
        (partName, groupName) = (nil, nil)
        guard let own = partStep, steps.indices.contains(own.index) else { return }
        steps[own.index] = String((own.name + ": " + steps[own.index]).prefix(RecipeWebImporter.maxImportedStepTextCharacters))
        partStep = nil
    }

    // MARK: - The recipe

    /// The recipe read; nil when no ingredient was.
    func draft() -> PastedRecipeDraft? {
        guard !ingredients.isEmpty else { return nil }
        guard steps.isEmpty else { return settled() }
        // A method that stood in a block of notes is the method all the same.
        let told = notes.indices.filter { $0 >= notesBeforeList && RecipeLineKind.isInstruction(notes[$0]) && !RecipeLineText.has(RecipeTextPreparation.keepingVerb, in: notes[$0]) }
        var kept = self
        kept.steps = told.map { notes[$0] }
        kept.notes = notes.indices.filter { !told.contains($0) }.map { notes[$0] }
        return kept.settled()
    }

    /// The recipe as it stands.
    private func settled() -> PastedRecipeDraft? {
        let body = ingredients.map(\.food) + steps
        let nameIndex = RecipeNameLine.index(in: opening, body: body)
        let name = nameIndex.map { RecipeNameLine.name(opening[$0]) } ?? ""
        let rest = nameIndex.flatMap { RecipeNameLine.rest(of: opening[$0], name: name) }.map { [$0] } ?? []
        let said = rest + opening.enumerated().filter { $0.offset != nameIndex }.map(\.element) + groupNotes() + notes
        let method = isNarrative ? Array(steps.prefix(RecipeWebImporter.maxImportedSteps)) : RecipeMethodSteps.split(steps, numbered: numberedSteps)
        return PastedRecipeDraft(
            name: name, servings: servings ?? RecipeSectionHeadings.divided(steps) ?? cupsMade ?? 1,
            ingredients: Array(ingredients.prefix(RecipeWebImporter.maxImportedIngredients)),
            steps: method,
            reader: .lineByLine,
            notes: String(said.prefix(PastedRecipeReader.maxNoteLines).joined(separator: "\n").prefix(PastedRecipeReader.maxNoteCharacters)))
    }
}

/// Which of a text's opening lines names its dish. See `RecipeLineReading`.
nonisolated enum RecipeNameLine {
    /// The index of the line that names the dish among `opening`, or nil when there is none. The first line,
    /// unless it is a hook (longer than a title, a question, or no word of it in the recipe) and a later
    /// line is a short title.
    static func index(in opening: [String], body: [String]) -> Int? {
        guard let first = opening.first else { return nil }
        guard !isAsked(first) else { return behindAsked(opening) }
        let said = RecipePartLinker.forms(body.flatMap { RecipePartLinker.contentWords($0) })
        let named = { (line: String) -> Int in RecipePartLinker.contentWords(line).filter { RecipePartLinker.says(said, $0) }.count }
        let isPlainTitle = isTitle(first)
        if isPlainTitle, named(first) > 0 { return 0 }
        // Two of the recipe's own words: "Butter" over a grilled cheese is an ingredient, not its name. Under a title that is
        // no hook ("Shakshuka") only another title is, never what is said of it ("Eggs poached in a tomato sauce").
        let isName = isPlainTitle && !isHook(first)
        let later = opening.indices.dropFirst().first { isTitle(opening[$0]) && named(opening[$0]) >= 2 && (!isName || isCapitalised(opening[$0])) }
        if let later { return later }
        // A shout before the ingredients, under a line that is no name ("Careful: you will want these daily").
        if !isCapitalised(first), !isName || PastedRecipeReader.wordCount(first) >= fewestHookWords, let shout = opening.indices.dropFirst().first(where: { isTitle(opening[$0]) && isShout(opening[$0]) }) { return shout }
        if isPlainTitle { return 0 }
        return opening.indices.dropFirst().first { isTitle(opening[$0]) && isCapitalised(opening[$0]) } ?? 0
    }

    /// The index of a title under a first line that asks for something, or nil: such a line is no name.
    private static func behindAsked(_ opening: [String]) -> Int? {
        opening.indices.dropFirst().first { isTitle(opening[$0]) && isCapitalised(opening[$0]) && !isAsked(opening[$0]) && !isSentence(opening[$0]) }
    }

    /// Whether a line asks something of whoever reads it ("When you try these, tell me how they went."). FROZEN words.
    static func isAsked(_ line: String) -> Bool {
        RecipeLineText.has(asked, in: String(line.prefix(RecipeLineText.maxLineCharacters))) || RecipeLineNoise.isRequest(line)
    }

    /// How a post says hello, and nothing else. FROZEN.
    static let greeting = #"^(?:(?:hey|hi|hiya|hello|howdy|ok|okay|hola|buenas)\b[\s,!.]*)(?:(?:guys|friends|everyone|everybody|all|y['’]?all|there|again|folks|fam|team|foodies|chicos|chicas|amigos|a\s+todos)\b[\s,!.]*)?(?:here['’]?s|here\s+(?:is|are)|aqui\s+(?:va|esta|teneis))?[\s,!.]*$|^here(?:['’]?s|\s+is|\s+are)$"#

    /// Whether a name only says hello ("Hey guys!", "Hey! Here's").
    static func isGreeting(_ name: String) -> Bool {
        RecipeLineText.has(greeting, in: LanguagePack.folded(String(name.prefix(RecipeLineText.maxLineCharacters))).trimmingCharacters(in: .whitespaces))
    }

    /// How a line asks something of whoever reads it. FROZEN.
    static let asked = #"\b(?:let\s+me\s+know|tell\s+me\s+(?:if|what|how|in)|send\s+me\s+(?:a|your)|tag\s+me|dm\s+me|would\s+you\s+(?:make|try|eat)|who(?:['’]s|\s+is)\s+making)\b|^(?:if|when)\s+(?:any(?:body|one)|you\s+(?:make|try))\b|\b(?:avisadme|dime\s+si|cu[eé]ntame)\b"#

    /// Fewest words of a first line that a shout under it takes the name from.
    private static let fewestHookWords = 5

    /// Whether a first line is only a post's hook, however short: a question, a shout, a sentence, a word in lower case, or
    /// the foods of a list.
    static func isHook(_ line: String) -> Bool {
        // Longer than any name.
        guard line.count <= maxWholeCharacters else { return true }
        let text = RecipeLineText.withoutTrailingMarks(RecipeLineText.withoutEmoji(line))
        guard let first = text.first(where: \.isLetter), let last = line.trimmingCharacters(in: .whitespaces).last else { return true }
        return first.isLowercase || "?!…".contains(last) || "?!".contains(text.last ?? " ") || isSentence(text) || RecipeLineText.has(RecipePostName.hookOpening, in: text) || RecipeLineSeveral.isListed(text) || text.hasSuffix(",")
            || RecipeLineText.has(RecipePostName.menu, in: text) || RecipeLineText.has(seriesNumber, in: text)
    }

    /// A post's number in its series ("Desk lunch no. 7", "Dinners, part 2"). FROZEN.
    static let seriesNumber = #"\b(?:no\.|number|part|day|week|ep\.?|episode|vol\.?|#)\s*\d{1,3}$"#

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
        let parted = pieces.flatMap { piece in segments(piece).enumerated().map { (text: $0.element, isLater: $0.offset > 0 && !isHook(segments(piece)[0])) } }
        for (index, part) in parted.prefix(RecipePartsReader.maxTitleScan).enumerated() {
            let piece = part.text
            let text = RecipePostName.title(of: piece)
            // Behind an emoji in the middle of a title stands what is said of the dish, unless it is a title too.
            if part.isLater, !isCapitalised(text) || RecipeLineText.has(saidOf, in: text) { continue }
            if index > 0, RecipeLineText.has(saidOf, in: text) { continue }
            let words = RecipePartLinker.contentWords(text)
            let named = words.filter { RecipePartLinker.says(said, $0) }.count
            guard isTitle(text), !isSentence(text), !RecipeLineText.has(RecipePostName.hookOpening, in: text), !RecipeLineText.withoutEmoji(piece).trimmingCharacters(in: .whitespaces).hasSuffix("?"), index == 0 || pieces.count == 1 || isCapitalised(text),
                  index == 0 || best == nil || isCapitalised(text), named > best?.words ?? 0,
                  RecipeSectionHeadings.reading(of: piece) == nil, !RecipeLineText.has(#"^(?:ingredients?|ingredientes|instructions|method|directions)\b"#, in: piece), !RecipeWebImporter.startsWithAmount(text) || RecipeLineKind.isNumberedTitle(text) else { continue }
            best = (isShout(text) ? SpokenStepText.titled(text.lowercased().split(separator: " ").map(String.init)) : text, named)
        }
        return best?.text
    }

    /// How what is said of a dish opens ("ready in ten minutes", "with garlic bread", "brushed with butter"). FROZEN.
    static let saidOf = #"^(?:with|without|ready|no|not|made|served|topped|under|only|just|in|for|and|so|but|plus|that|which|heavy|crispy\s+in|con|sin|listo|lista)\b|^\p{L}+(?:ed|ing)\s+(?:with|in|by|from|for)\b"#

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

    /// What a line says behind the name taken from it, when that is more than marks and a word or two: a note.
    static func rest(of line: String, name: String) -> String? {
        guard name.count < line.count, line.hasPrefix(name) else { return nil }
        let rest = RecipeLineText.withoutEmoji(String(line.dropFirst(name.count))).trimmingCharacters(in: CharacterSet(charactersIn: "-–—|:.,!?").union(.whitespaces))
        return PastedRecipeReader.wordCount(rest) >= fewestRestWords ? String(line.dropFirst(name.count)).trimmingCharacters(in: CharacterSet(charactersIn: "-–—|:.,!?").union(.whitespaces)) : nil
    }

    /// Fewest words behind a name that are a note.
    private static let fewestRestWords = 3

    /// A line as a name: whole when it is short enough, else its first sentence, else cut to a name's length.
    static func name(_ line: String) -> String {
        let cap = RecipeWebImporter.maxImportedNameCharacters
        let sentence = RecipePostCaption.sentences(line).first ?? line
        // "Pumpkin Rolls 🧡 Tender, crisp …": the title ends at its emoji.
        let title = line.prefix { !RecipeLineText.isPictograph($0) }.trimmingCharacters(in: .whitespaces)
        // "wait for the cheese pull 🧀 Philly cheesesteak sloppy joes!": the dish stands behind the hook.
        let behind = line.dropFirst(title.count).drop { !$0.isLetter && !$0.isNumber }.trimmingCharacters(in: .whitespaces)
        if RecipeLineText.has(RecipePostName.hookOpening, in: title), isTitle(behind), PastedRecipeReader.wordCount(behind) >= 2, !isHook(String(behind.drop { !$0.isLetter }.prefix { !"!".contains($0) })) { return behind }
        if title.count < line.count, isTitle(title), PastedRecipeReader.wordCount(title) >= 2, !isTitle(line),
           line.dropFirst(title.count).contains(where: \.isLetter) { return title }
        // "Sticky sesame tofu!! So happy with …": the title and the talk after it.
        if sentence.count < line.count, isTitle(sentence), PastedRecipeReader.wordCount(sentence) >= 2, !isGreeting(sentence) { return sentence }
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
