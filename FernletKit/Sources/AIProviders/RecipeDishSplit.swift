// RecipeDishSplit.swift
// AIProviders
//
// Several recipes in one post (owner picks 2026-12-02, page CVhczrWgCtaRbF5so9Mn2G). A carousel is
// usually one dish spread over its slides, which is what ``RecipePartsReader`` reads. Some posts hold
// two or more separate dishes instead: each on a slide of its own with its name, its ingredients and
// its method, often with a plate picture that carries the same name. This file decides which a set of
// pictures is, BEFORE anything is read into parts, from the pictures' lines alone (no model):
//
// - A picture is a WHOLE RECIPE when it has a name, ingredient lines and step text of its own.
// - Two or more whole recipes with different names, none of whose ingredient lines uses another
//   (the parts reader's own fuzzy link test), are separate dishes. Anything else is one dish, read as
//   before: `RecipeDishSplitter.split(_:languages:)` returns nil.
// - The split is SURE when every dish states its own servings or has a picture that carries its name.
//   Otherwise it is unsure (a sauce slide and a chicken slide look the same), and the app asks.
// - A picture with recipe text that is not a whole recipe (a garnish list, a slide of steps) joins the
//   dish before it. A picture with no recipe text is a photo: the dish whose name its words repeat
//   gets it; failing that, the dish whose slide it sits right beside (before it when the post opens
//   with a photo, after it otherwise); any other is only offered.
//
// Each dish comes back as the blocks ``RecipePartsReader`` reads: a slide with part headings is split
// at them, as a caption with part headings is.
//
// TEXT can hold several recipes too (a caption, shared or pasted text, one long screenshot; owner,
// 2026-12-02: "Yes, build text too"). Pictures arrive already cut, one slide each; a text is cut
// first, where one recipe ends and the next begins: at the short line with no amount (a name) above
// a second list of ingredients, once the recipe above has had both its ingredients and its steps. The pieces are then judged exactly as pictures are, without the photos.

import Foundation
import FernletDomainModel

/// One dish of a post that holds several: the blocks to read it from, and its pictures.
public nonisolated struct RecipeDishGroup: Equatable, Sendable {
    /// The dish's name as its slide gives it.
    public var title: String
    /// What ``RecipePartsReader`` reads the dish from.
    public var blocks: [RecipeTextBlock]
    /// The pictures the dish's recipe text was read from (indexes into the shared pictures), in order.
    public var pictureIndexes: [Int]
    /// The picture proposed as the dish's photo, or nil when none fits. The person may change it.
    public var proposedPhoto: Int?

    public init(title: String, blocks: [RecipeTextBlock], pictureIndexes: [Int], proposedPhoto: Int? = nil) {
        self.title = title
        self.blocks = blocks
        self.pictureIndexes = pictureIndexes
        self.proposedPhoto = proposedPhoto
    }
}

/// A set of pictures read as two or more separate dishes. See the file header.
public nonisolated struct RecipeDishSplit: Equatable, Sendable {
    /// The dishes, in picture order. Always two or more.
    public var dishes: [RecipeDishGroup]
    /// Whether the pictures themselves say the dishes are separate; false when the person is asked.
    public var isSure: Bool
    /// Every picture with no recipe text, in order: the pictures any dish may be given as its photo.
    public var photoPictures: [Int]
    /// How many whole recipes past ``RecipeDishSplitter/maxDishes`` the pictures hold and the split
    /// leaves out; 0 for most posts.
    public var leftOutCount: Int

    public init(dishes: [RecipeDishGroup], isSure: Bool, photoPictures: [Int], leftOutCount: Int = 0) {
        self.dishes = dishes
        self.isSure = isSure
        self.photoPictures = photoPictures
        self.leftOutCount = leftOutCount
    }
}

/// Decides whether a set of pictures holds several separate dishes. See the file header.
public nonisolated enum RecipeDishSplitter {
    /// Most dishes one post is split into (owner, 2026-12-02: "5 is a good upper limit"). A post with
    /// more lists its first five, and the split says how many it left out.
    public static let maxDishes = 5
    /// Fewest words of meaning a photo's text must share with a dish's name to carry it, unless the
    /// name itself has fewer.
    static let minSharedNameWords = 2

    /// What one picture holds, as far as the split needs to know.
    struct Facts: Equatable {
        /// The picture's name: its large title, else its first short line. Nil when it has neither.
        var title: String?
        /// Whether it holds ingredient lines.
        var hasIngredients = false
        /// Whether it holds step text.
        var hasStepText = false
        /// The servings it states.
        var servings: Int?
        /// Its ingredient lines, read line by line: for the link test only.
        var lines: [PastedIngredientLine] = []

        /// Whether the picture is a recipe on its own.
        var isWholeRecipe: Bool { title != nil && hasIngredients && hasStepText }
        /// Whether the picture holds any recipe text.
        var hasRecipeText: Bool { hasIngredients || hasStepText }
    }

    /// `pictures` as two or more separate dishes, or nil when they are one dish (or none), to be read
    /// as before.
    public static func split(_ pictures: [PictureRecipeLines], languages: InputLanguages = .current) -> RecipeDishSplit? {
        split(pictures, languages: languages, asPictures: true)
    }

    /// `text` as two or more separate dishes, or nil when it is one recipe (or none), to be read as
    /// before. The text is cut where a new recipe begins (``sections(ofText:languages:)``) and the
    /// pieces are judged as pictures are; a dish read from text has no picture and no photo.
    public static func split(text: String, languages: InputLanguages = .current) -> RecipeDishSplit? {
        let sections = sections(ofText: text, languages: languages)
        guard sections.count >= 2, !repeatsFirstName(sections), !cutsAList(sections, languages: languages) else { return nil }
        return split(sections, languages: languages, asPictures: false)
    }

    /// ``split(_:languages:)`` for pictures, or for a text's sections (`asPictures` false): then no
    /// section is a photo, nothing is proposed as one, and no block or dish names a picture.
    static func split(_ pictures: [PictureRecipeLines], languages: InputLanguages, asPictures: Bool) -> RecipeDishSplit? {
        let bounded = Array(pictures.prefix(RecipePartsReader.maxBlocks))
        let facts = bounded.map { Self.facts(of: $0, languages: languages) }
        let whole = facts.indices.filter { facts[$0].isWholeRecipe }
        guard whole.count >= 2, namesDiffer(whole.compactMap { facts[$0].title }),
              !usesOneAnother(whole.map { facts[$0] }) else { return nil }
        var dishes = whole.prefix(maxDishes).map { index in
            RecipeDishGroup(
                title: facts[index].title ?? "",
                blocks: blocks(of: bounded[index], at: asPictures ? index : nil, languages: languages),
                pictureIndexes: asPictures ? [index] : [])
        }
        // A picture of ingredients or steps alone belongs to the whole recipe before it (the first,
        // when none is before it), unless that recipe is one of those left out.
        for index in facts.indices where facts[index].hasRecipeText && !facts[index].isWholeRecipe {
            let owner = whole.lastIndex { $0 < index } ?? 0
            guard dishes.indices.contains(owner) else { continue }
            var block = RecipeTextBlock(picture: bounded[index], pictureIndex: index)
            if !asPictures { block.pictureIndex = nil }
            dishes[owner].blocks.append(block)
            if asPictures { dishes[owner].pictureIndexes.append(index) }
        }
        let photos = asPictures ? facts.indices.filter { !facts[$0].hasRecipeText } : []
        let named = proposePhotos(for: &dishes, photos: photos, pictures: bounded)
        // A dish of a text is certain only under a name a person wrote as one.
        let isSure = whole.prefix(maxDishes).enumerated().allSatisfy { position, index in
            named.contains(position) || (facts[index].servings != nil && (asPictures || RecipeNameLine.isTitle(facts[index].title ?? "")))
        }
        return RecipeDishSplit(
            dishes: dishes, isSure: isSure, photoPictures: photos, leftOutCount: max(whole.count - maxDishes, 0))
    }

    /// What `picture` holds.
    static func facts(of picture: PictureRecipeLines, languages: InputLanguages) -> Facts {
        guard !picture.isEmpty else { return Facts() }
        let outline = RecipeBlockOutline(block: RecipeTextBlock(picture: picture, pictureIndex: 0), languages: languages)
        var facts = Facts(
            title: outline.title, hasIngredients: outline.hasIngredients, hasStepText: outline.hasStepText,
            servings: outline.servings)
        if outline.hasIngredients {
            facts.lines = PastedRecipeReader.readLineByLine(outline.body.joined(separator: "\n"), languages: languages)?
                .ingredients ?? []
        }
        return facts
    }

    /// Whether no two of `names` are the same dish's (compared folded).
    static func namesDiffer(_ names: [String]) -> Bool {
        Set(names.map(LanguagePack.folded)).count == names.count
    }

    /// Whether an ingredient line of one whole recipe uses another: then they are one dish's parts.
    /// The parts reader's own link proposals, asked about each recipe as one part under its name.
    static func usesOneAnother(_ recipes: [Facts]) -> Bool {
        usesOneAnother(recipes.map { ($0.title, $0.lines) })
    }

    /// ``usesOneAnother(_:)`` for recipes already read (a page's own data).
    static func usesOneAnother(_ drafts: [PastedRecipeDraft]) -> Bool {
        usesOneAnother(drafts.map { ($0.name, $0.ingredients) })
    }

    private static func usesOneAnother(_ recipes: [(title: String?, lines: [PastedIngredientLine])]) -> Bool {
        var nextLine = 0
        let parts = recipes.prefix(RecipePartsReader.maxBlocks).enumerated().map { index, recipe -> RecipePart in
            let lines = recipe.lines.prefix(RecipeWebImporter.maxImportedIngredients).map { line -> RecipePartLine in
                nextLine += 1
                return RecipePartLine(id: nextLine - 1, line: line)
            }
            return RecipePart(id: index, title: recipe.title, lines: lines)
        }
        return !RecipePartLinker.proposals(for: parts).isEmpty
    }

    /// The blocks one whole-recipe picture is read from: its headed parts when its text has part
    /// headings (each part keeps the picture, the dish's own lines do not, so they are read as a
    /// caption's opening and closing lines are), else the picture as one block.
    static func blocks(of picture: PictureRecipeLines, at index: Int?, languages: InputLanguages) -> [RecipeTextBlock] {
        guard let headed = RecipePartsReader.blocks(fromText: picture.text, languages: languages) else {
            var block = RecipeTextBlock(picture: picture, pictureIndex: index ?? 0)
            block.pictureIndex = index
            return [block]
        }
        return headed.map { block in
            var placed = block
            if !block.isDishText { placed.pictureIndex = index }
            return placed
        }
    }

    // MARK: - Cutting a text

    /// Most lines looked back over from a recipe's first ingredient for its name (R2): servings and
    /// "makes" lines, the name, and a line or two under it.
    static let maxOpeningLines = 6

    /// One line of a text and whether it opens a paragraph (the text's first, or after a blank line).
    struct TextLine: Equatable {
        var text: String
        var kind: RecipeLineKind
        var opensParagraph: Bool
    }

    /// `text`'s lines with their kinds, blank lines dropped but remembered, at most as many as the
    /// pasted-recipe reader reads.
    static func lines(ofText text: String, languages: InputLanguages) -> [TextLine] {
        var lines: [TextLine] = []
        var afterBlank = true
        for line in RecipeTextPreparation.lines(of: text, languages: languages).prefix(PastedRecipeReader.maxLinesRead) {
            guard !line.isEmpty else {
                afterBlank = true
                continue
            }
            lines.append(TextLine(
                text: line, kind: RecipeLineKind(line, languages: languages), opensParagraph: afterBlank))
            afterBlank = false
        }
        return lines.indices.flatMap { index in
            freeingName(lines[index], next: lines.indices.contains(index + 1) ? lines[index + 1].kind : nil)
        }
    }

    /// A step line that runs on into the next recipe's name ("Roast until soft. Coconut dal", then
    /// "Serves 4"), as the step and the name: a caption served on one line has no break between them.
    /// Any other line comes back as it is.
    static func freeingName(_ line: TextLine, next: RecipeLineKind?) -> [TextLine] {
        switch next {
        case .servings, .ingredientsHeading, .amount: break
        default: return [line]
        }
        guard line.kind == .step, !PictureRecipeText.endsSentence(line.text),
              let end = line.text.range(of: #"[.!?]\s+(?=\p{Lu})"#, options: [.regularExpression, .backwards]) else { return [line] }
        let name = String(line.text[end.upperBound...])
        guard isName(name) else { return [line] }
        let step = line.text[..<end.upperBound].trimmingCharacters(in: .whitespaces)
        return [TextLine(text: step, kind: .step, opensParagraph: line.opensParagraph),
                TextLine(text: name, kind: .phrase, opensParagraph: false)]
    }

    /// Whether a short phrase can be a recipe's name: at most a title's words, and not a clause left
    /// hanging on a comma, nor a food by eye ("Glug of olive oil").
    static func isName(_ text: String) -> Bool {
        guard let last = text.last, !",;:".contains(last), !RecipeLineText.has(#"[.!?]\s"#, in: text), !text.contains(":"), !RecipeCardLines.isFurniture(text), !RecipeCardLines.isFact(text), !RecipeEyeAmount.opens(text), !RecipeLineText.has(listed, in: LanguagePack.folded(text)) else { return false }
        return PastedRecipeReader.wordCount(text) <= RecipePartsReader.maxTitleWords
    }

    /// `text` cut where a new recipe begins, each piece as a picture's lines are, its name first. One
    /// piece for a text that never starts a second recipe.
    ///
    /// A new recipe begins where ingredients start again after the recipe above has shown both an
    /// ingredient and a step, at the name above them (``openingName(before:in:from:)``). "To serve"
    /// over two more ingredients is cut off the same way, and ``split(_:languages:asPictures:)`` gives
    /// a piece with no steps back to the recipe before it.
    static func sections(ofText text: String, languages: InputLanguages) -> [PictureRecipeLines] {
        let lines = lines(ofText: text, languages: languages)
        guard let first = lines.first else { return [] }
        var starts = [0]
        var names: [Int?] = [first.kind == .phrase ? 0 : nil]
        var hasIngredients = false
        var hasSteps = false
        for index in lines.indices {
            let kind = lines[index].kind
            let beginsList = kind == .amount || kind == .ingredientsHeading
            if beginsList, !hasIngredients, starts.count == 1 {
                names[0] = openingName(before: index, in: lines, from: 0) ?? names[0]
            }
            if beginsList, hasIngredients, hasSteps, let name = openingName(before: index, in: lines, from: 1) {
                starts.append(name)
                names.append(name)
                hasSteps = false
            }
            hasIngredients = hasIngredients || beginsList
            hasSteps = hasSteps || (hasIngredients && kind == .step)
        }
        return starts.enumerated().map { position, start in
            let end = position + 1 < starts.count ? starts[position + 1] : lines.count
            return section(Array(lines[start..<end].map(\.text)), nameAt: names[position].map { $0 - start })
        }
    }

    /// One piece of a text with its name first: an opening line above the name ("My two favourite
    /// pastas") follows it, and is read as a description.
    static func section(_ lines: [String], nameAt index: Int?) -> PictureRecipeLines {
        guard let index, lines.indices.contains(index) else { return PictureRecipeLines(lines: lines) }
        var ordered = lines
        let name = ordered.remove(at: index)
        ordered.insert(name, at: 0)
        return PictureRecipeLines(lines: ordered, title: name)
    }

    /// The line that names the recipe whose ingredients start at `index`: among the short phrases
    /// straight above them (servings and "makes" lines passed over), the last one that opens a
    /// paragraph of its own, else the first for the text's opening and the last for a later recipe,
    /// where a method's own short last line ("Enjoy") may stand above the name. Nil when there is
    /// none, or when the phrases have run past what an opening holds.
    static func openingName(before index: Int, in lines: [TextLine], from lowest: Int) -> Int? {
        var phrases: [Int] = []
        // R2: at most `maxOpeningLines` lines.
        for above in stride(from: index - 1, through: max(lowest, index - maxOpeningLines), by: -1) {
            switch lines[above].kind {
            case .phrase:
                if isName(lines[above].text) { phrases.append(above) }
                continue
            case .servings, .makes, .note:
                continue
            case .amount, .step, .heading, .ingredientsHeading, .stepsHeading:
                break
            }
            break
        }
        // A name written as one straight above the list, under a hook that is not ("Dinner + dessert under $15").
        if lowest == 0, let near = phrases.first, let far = phrases.last, near != far, RecipeNameLine.isCapitalised(lines[near].text) || RecipeBareHeadings.isCapitals(lines[near].text), !RecipeNameLine.isCapitalised(lines[far].text) || RecipeLineText.has(RecipePostName.menu, in: lines[far].text) { return near }
        // `phrases` runs upward from the ingredients: its first is the nearest.
        return phrases.first { lines[$0].opensParagraph && $0 > 0 } ?? (lowest == 0 ? phrases.last : phrases.first)
    }

    /// Whether the first piece of a text is only the start of the list that the next goes on with: one amount ("Cauliflower,
    /// 1 medium" and "cut into florets").
    static func cutsAList(_ sections: [PictureRecipeLines], languages: InputLanguages) -> Bool {
        guard let first = sections.first else { return false }
        let foods = first.lines.filter { RecipePartsReader.holdsIngredient($0, languages: languages) }
        return foods.count == 1 && RecipeLineSeveral.amountPieces(foods[0], languages: languages).count == 1
    }

    /// What names a food of a list, or half of one, and no dish ("La piel de medio limón", "Potatoes, peeled and"). FROZEN.
    static let listed = #"^(?:(?:la|el|the)\s+)?(?:piel|ralladura|cascara|corteza|zumo|jugo|zest|juice|peel|rind)\s+(?:de|of)\b|\b(?:and|or|of|with|the|y|de|con)$|\b(?:to\s+taste|al\s+gusto)$|,\s+(?:\p{L}+ly\s+)?(?:peeled|chopped|sliced|diced|minced|grated|halved|cut|crushed|beaten|melted|softened|drained|picad[oa]s?|pelad[oa]s?|cortad[oa]s?)\b"#

    /// Whether a later piece of a text repeats the dish's own name ("Mac 'n Cheese" under "French
    /// Onion Mac 'n Cheese"): a part of it, as ``RecipePartsReader/echoesDishName(_:dishName:)`` reads
    /// such a line, and so one recipe.
    static func repeatsFirstName(_ sections: [PictureRecipeLines]) -> Bool {
        guard let dish = sections.first?.title else { return false }
        return sections.dropFirst().contains { piece in
            piece.title.map { RecipePartsReader.echoesDishName($0, dishName: dish) } ?? false
        }
    }

    // MARK: - Photos

    /// Proposes a photo for each dish (see the file header) and returns the dishes a picture NAMES.
    static func proposePhotos(for dishes: inout [RecipeDishGroup], photos: [Int], pictures: [PictureRecipeLines]) -> Set<Int> {
        var free = photos
        var named: Set<Int> = []
        for index in dishes.indices {
            guard let match = free.first(where: { carries(pictures[$0].text, name: dishes[index].title) }) else { continue }
            dishes[index].proposedPhoto = match
            named.insert(index)
            free.removeAll { $0 == match }
        }
        // By place: a post that opens with a photo shows each plate before its recipe.
        let photoComesFirst = photos.first == 0
        for index in dishes.indices where dishes[index].proposedPhoto == nil {
            let slides = dishes[index].pictureIndexes
            let beside = photoComesFirst ? (slides.min() ?? 0) - 1 : (slides.max() ?? 0) + 1
            guard free.contains(beside) else { continue }
            dishes[index].proposedPhoto = beside
            free.removeAll { $0 == beside }
        }
        return named
    }

    /// Whether a photo's `text` carries a dish's `name`: every word of meaning in the shorter of the
    /// two is in the other, and they share at least ``minSharedNameWords`` (or the whole name, when
    /// it is one word). A photo with no words carries nothing.
    static func carries(_ text: String, name: String) -> Bool {
        let shown = RecipePartLinker.contentWords(text)
        let wanted = RecipePartLinker.contentWords(name)
        guard !shown.isEmpty, !wanted.isEmpty else { return false }
        let (short, long) = shown.count <= wanted.count ? (shown, wanted) : (wanted, shown)
        let forms = RecipePartLinker.forms(long)
        return short.allSatisfy { RecipePartLinker.says(forms, $0) }
            && short.count >= min(minSharedNameWords, wanted.count)
    }
}
