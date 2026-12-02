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
        let bounded = Array(pictures.prefix(RecipePartsReader.maxBlocks))
        let facts = bounded.map { Self.facts(of: $0, languages: languages) }
        let whole = facts.indices.filter { facts[$0].isWholeRecipe }
        guard whole.count >= 2, namesDiffer(whole.compactMap { facts[$0].title }),
              !usesOneAnother(whole.map { facts[$0] }) else { return nil }
        var dishes = whole.prefix(maxDishes).map { index in
            RecipeDishGroup(
                title: facts[index].title ?? "", blocks: blocks(of: bounded[index], at: index, languages: languages),
                pictureIndexes: [index])
        }
        // A picture of ingredients or steps alone belongs to the whole recipe before it (the first,
        // when none is before it), unless that recipe is one of those left out.
        for index in facts.indices where facts[index].hasRecipeText && !facts[index].isWholeRecipe {
            let owner = whole.lastIndex { $0 < index } ?? 0
            guard dishes.indices.contains(owner) else { continue }
            dishes[owner].blocks.append(RecipeTextBlock(picture: bounded[index], pictureIndex: index))
            dishes[owner].pictureIndexes.append(index)
        }
        let photos = facts.indices.filter { !facts[$0].hasRecipeText }
        let named = proposePhotos(for: &dishes, photos: photos, pictures: bounded)
        let isSure = dishes.indices.allSatisfy { index in
            named.contains(index) || dishes[index].pictureIndexes.contains { facts[$0].servings != nil }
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
    static func blocks(of picture: PictureRecipeLines, at index: Int, languages: InputLanguages) -> [RecipeTextBlock] {
        guard let headed = RecipePartsReader.blocks(fromText: picture.text, languages: languages) else {
            return [RecipeTextBlock(picture: picture, pictureIndex: index)]
        }
        return headed.map { block in
            var placed = block
            if !block.isDishText { placed.pictureIndex = index }
            return placed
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
