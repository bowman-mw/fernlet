// RecipeDishSplitTests.swift
// FernletTests
//
// Several recipes in one post (owner picks 2026-12-02): when a set of pictures is two or more
// separate dishes and when it is one dish's parts, when the split is sure, which slides join which
// dish, and which picture each dish is given as its photo.
//
// Every recipe below is made up; no creator's words or pictures are in this file.

import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders

struct RecipeDishSplitTests {
    private static let english = InputLanguages([])

    /// A picture whose text is exactly `lines`, the first one its title when `titled`.
    private static func picture(_ lines: [String], titled: Bool = true) -> PictureRecipeLines {
        PictureRecipeLines(lines: lines, title: titled ? lines.first : nil)
    }

    private static let gnocchi = picture([
        "Lemon Gnocchi, brown butter & sage", "serves 3",
        "500 g floury potatoes", "150 g plain flour", "1 egg yolk",
        "Method:", "Boil the potatoes until tender, then peel and rice them.", "Fold in the flour and the yolk, then roll and cut."
    ])
    private static let troutToast = picture([
        "Smoked Trout Toast, pickled shallots", "serves 2",
        "4 slices rye bread", "200 g smoked trout", "2 shallots, thinly sliced", "60 ml cider vinegar",
        "Method:", "Pickle the shallots in the vinegar for twenty minutes.", "Toast the bread, then pile on the trout and the shallots."
    ])
    private static let gnocchiPlate = picture(["LEMON GNOCCHI", "brown butter & sage"], titled: false)
    private static let troutPlate = picture(["SMOKED TROUT TOAST", "pickled shallots"], titled: false)
    private static let portrait = picture(["Summer 2019"], titled: false)
    private static let wordless = PictureRecipeLines(lines: [])

    @Test func twoNamedRecipesWithTheirPlatesAreSeparateAndSure() throws {
        let split = try #require(RecipeDishSplitter.split(
            [Self.gnocchiPlate, Self.gnocchi, Self.troutPlate, Self.troutToast, Self.portrait], languages: Self.english))
        #expect(split.isSure)
        #expect(split.dishes.map(\.title) == ["Lemon Gnocchi, brown butter & sage", "Smoked Trout Toast, pickled shallots"])
        #expect(split.dishes.map(\.pictureIndexes) == [[1], [3]])
        #expect(split.dishes.map(\.proposedPhoto) == [0, 2], "each plate carries its dish's name")
        #expect(split.photoPictures == [0, 2, 4], "the portrait is offered, and proposed to no dish")
    }

    @Test func aPlateGoesToTheDishItNamesWhateverItsPlace() throws {
        // Both plates come last, in the other order.
        let split = try #require(RecipeDishSplitter.split(
            [Self.gnocchi, Self.troutToast, Self.troutPlate, Self.gnocchiPlate], languages: Self.english))
        #expect(split.dishes.map(\.proposedPhoto) == [3, 2])
    }

    @Test func aWordlessPhotoGoesToTheRecipeItSitsBeside() throws {
        let photoFirst = try #require(RecipeDishSplitter.split(
            [Self.wordless, Self.gnocchi, Self.wordless, Self.troutToast], languages: Self.english))
        #expect(photoFirst.dishes.map(\.proposedPhoto) == [0, 2], "a post that opens with a photo shows each plate first")
        let recipeFirst = try #require(RecipeDishSplitter.split(
            [Self.gnocchi, Self.wordless, Self.troutToast, Self.wordless], languages: Self.english))
        #expect(recipeFirst.dishes.map(\.proposedPhoto) == [1, 3])
        #expect(recipeFirst.isSure, "each recipe states its own servings")
    }

    @Test func namedRecipesWithNothingElseToSeparateThemAreUnsure() throws {
        let sauce = Self.picture([
            "Lemon sauce", "2 lemons", "100 g butter", "Method:", "Melt the butter and whisk in the lemon juice."
        ])
        let chicken = Self.picture([
            "Crispy chicken", "4 chicken thighs", "2 tbsp flour", "Method:", "Dust the thighs with the flour and fry until crisp."
        ])
        let split = try #require(RecipeDishSplitter.split([sauce, chicken], languages: Self.english))
        #expect(!split.isSure, "no servings of their own and no picture that names them: the person is asked")
        #expect(split.dishes.count == 2)
    }

    @Test func aRecipeThatUsesTheOtherIsOneDish() {
        let herbOil = Self.picture([
            "Herb oil", "100 g dill", "200 ml rapeseed oil", "Method:", "Blend the dill with the oil, then strain."
        ])
        let crudo = Self.picture([
            "Trout crudo", "serves 4", "300 g trout", "90 ml herb oil", "Method:", "Slice the trout and dress it with the oil."
        ])
        #expect(RecipeDishSplitter.split([herbOil, crudo], languages: Self.english) == nil)
    }

    @Test func oneRecipeWithASlideOfGarnishIsOneDish() {
        let garnish = Self.picture(["To serve", "2 tbsp capers", "1 lemon"])
        #expect(RecipeDishSplitter.split([Self.gnocchi, garnish], languages: Self.english) == nil)
        #expect(RecipeDishSplitter.split([Self.gnocchiPlate, Self.gnocchi], languages: Self.english) == nil)
        #expect(RecipeDishSplitter.split([Self.gnocchi, Self.gnocchi], languages: Self.english) == nil, "the same name twice is one dish")
    }

    @Test func aSlideOfIngredientsOrStepsAloneJoinsTheDishBeforeIt() throws {
        let garnish = Self.picture(["To serve", "2 tbsp capers", "1 lemon"])
        let split = try #require(RecipeDishSplitter.split([Self.gnocchi, Self.troutToast, garnish], languages: Self.english))
        #expect(split.dishes.map(\.pictureIndexes) == [[0], [1, 2]])
        #expect(split.dishes[1].blocks.last?.pictureIndex == 2)
    }

    @Test func aSlideWithPartHeadingsIsReadAsItsParts() throws {
        let headed = Self.picture([
            "Lemon Gnocchi, brown butter & sage", "serves 3",
            "Gnocchi dough:", "500 g floury potatoes", "150 g plain flour",
            "Brown butter:", "makes about 1 cup", "120 g unsalted butter", "1 small bunch sage",
            "Method:", "Boil the potatoes until tender, then peel and rice them.", "Brown the butter with the sage."
        ])
        let split = try #require(RecipeDishSplitter.split([headed, Self.troutToast], languages: Self.english))
        let blocks = split.dishes[0].blocks
        #expect(blocks.compactMap(\.heading) == ["Gnocchi dough", "Brown butter"])
        #expect(blocks.filter { !$0.isDishText }.allSatisfy { $0.pictureIndex == 0 }, "each part keeps its slide")
        #expect(blocks.filter(\.isDishText).allSatisfy { $0.pictureIndex == nil }, "the dish's own lines read as a caption's")
    }

    @Test func aPhotosWordsMustCarryTheDishesName() {
        #expect(RecipeDishSplitter.carries("LEMON GNOCCHI\nbrown butter & sage", name: "Lemon Gnocchi, brown butter & sage"))
        #expect(RecipeDishSplitter.carries("Lemon gnocchi", name: "Lemon Gnocchi, brown butter & sage"))
        #expect(!RecipeDishSplitter.carries("Summer 2019", name: "Lemon Gnocchi, brown butter & sage"))
        #expect(!RecipeDishSplitter.carries("Gnocchi", name: "Lemon Gnocchi, brown butter & sage"), "one shared word of a longer name is not the name")
        #expect(RecipeDishSplitter.carries("GNOCCHI", name: "Gnocchi"))
        #expect(!RecipeDishSplitter.carries("", name: "Gnocchi"))
    }

    /// A made-up whole recipe named `name`.
    private static func recipe(_ name: String) -> PictureRecipeLines {
        picture([name, "serves 2", "200 g rice", "1 tbsp oil", "Method:", "Cook the rice in the oil until it is tender."])
    }

    @Test func threeRecipesAreThreeDishes() throws {
        let split = try #require(RecipeDishSplitter.split(
            [Self.gnocchi, Self.troutToast, Self.recipe("Saffron pilaf")], languages: Self.english))
        #expect(split.dishes.map(\.title) == ["Lemon Gnocchi, brown butter & sage", "Smoked Trout Toast, pickled shallots", "Saffron pilaf"])
        #expect(split.leftOutCount == 0)
    }

    @Test func aPostListsItsFirstFiveRecipesAndSaysHowManyItLeftOut() throws {
        let names = ["Saffron pilaf", "Coconut dal", "Miso aubergine", "Charred leeks", "Braised fennel", "Sesame noodles", "Pea fritters"]
        let garnish = Self.picture(["To serve", "2 tbsp capers", "1 lemon"])
        let split = try #require(RecipeDishSplitter.split(names.map(Self.recipe) + [garnish], languages: Self.english))
        #expect(RecipeDishSplitter.maxDishes == 5)
        #expect(split.dishes.map(\.title) == Array(names.prefix(5)))
        #expect(split.leftOutCount == 2)
        #expect(split.dishes.allSatisfy { $0.pictureIndexes.count == 1 }, "a slide that follows a recipe left out joins no listed dish")
    }

    // MARK: - Text that holds several recipes (owner, 2026-12-02: "Yes, build text too")

    private static let gnocchiText = """
    Lemon Gnocchi
    Serves 3
    Ingredients:
    500 g floury potatoes
    150 g plain flour
    Method:
    Boil the potatoes until tender, then peel and rice them.
    Fold in the flour, then roll and cut.
    """
    private static let toastText = """
    Smoked Trout Toast
    Serves 2
    4 slices rye bread
    200 g smoked trout
    Toast the bread, then pile on the trout.
    """

    /// A made-up whole recipe in text, stating its servings unless `serves` is nil.
    private static func recipeText(_ name: String, serves: Int? = 2) -> String {
        [name, serves.map { "Serves \($0)" }, "200 g rice", "1 tbsp oil", "Cook the rice in the oil until it is tender."]
            .compactMap { $0 }.joined(separator: "\n")
    }

    private static func split(_ text: String) -> RecipeDishSplit? {
        RecipeDishSplitter.split(text: text, languages: english)
    }

    @Test func aTextOfTwoRecipesIsTwoDishesWithNoPictures() throws {
        for joiner in ["\n\n", "\n"] {
            let split = try #require(Self.split(Self.gnocchiText + joiner + Self.toastText))
            #expect(split.dishes.map(\.title) == ["Lemon Gnocchi", "Smoked Trout Toast"])
            #expect(split.isSure, "each states its servings")
            #expect(split.photoPictures.isEmpty)
            #expect(split.dishes.allSatisfy { $0.pictureIndexes.isEmpty && $0.proposedPhoto == nil })
            let blocksNamePictures = split.dishes.flatMap(\.blocks).contains { $0.pictureIndex != nil }
            #expect(!blocksNamePictures)
        }
    }

    @Test func aTextListsItsFirstFiveRecipesToo() throws {
        let names = ["Saffron pilaf", "Coconut dal", "Miso aubergine", "Charred leeks", "Braised fennel", "Sesame noodles"]
        let split = try #require(Self.split(names.map { Self.recipeText($0) }.joined(separator: "\n\n")))
        #expect(split.dishes.map(\.title) == Array(names.prefix(5)))
        #expect(split.leftOutCount == 1)
    }

    @Test func aTextWithNoServingsIsUnsure() throws {
        let split = try #require(Self.split(Self.recipeText("Saffron pilaf", serves: nil) + "\n\n" + Self.recipeText("Coconut dal", serves: nil)))
        #expect(!split.isSure, "the person is asked")
    }

    @Test func oneRecipeInTextIsNeverSplit() {
        #expect(Self.split(Self.gnocchiText) == nil)
        #expect(Self.split(Self.gnocchiText + "\nTo serve\n2 tbsp capers\n1 lemon") == nil, "a tail with no steps joins the recipe")
        #expect(Self.split(Self.gnocchiText + "\n\nEnjoy\n#gnocchi #dinner") == nil)
        #expect(Self.split("") == nil)
    }

    @Test func aTextWhoseLaterRecipeUsesTheFirstIsOneDish() {
        let oil = "Herb oil\n100 g dill\n200 ml rapeseed oil\nBlend the dill with the oil, then strain."
        let crudo = "Trout crudo\nServes 4\n300 g trout\n90 ml herb oil\nSlice the trout and dress it with the oil."
        #expect(Self.split(oil + "\n\n" + crudo) == nil)
    }

    @Test func aPartThatRepeatsTheDishsNameIsOneDish() {
        let text = """
        French Onion Mac 'n Cheese
        Serves 4
        3 onions
        Cook the onions slowly until brown.
        Mac 'n Cheese
        300 g macaroni
        Boil the macaroni, then fold in the onions.
        """
        #expect(Self.split(text) == nil)
    }

    @Test func linesAroundANameAreNotTheName() throws {
        // An opening line over the first name, a method's short last line over the second, and a line
        // under a name that opens its own paragraph.
        let intro = try #require(Self.split("My two favourite dinners\n\n" + Self.gnocchiText + "\nEnjoy\n" + Self.toastText))
        #expect(intro.dishes.map(\.title) == ["Lemon Gnocchi", "Smoked Trout Toast"])
        let subtitle = try #require(Self.split(
            Self.gnocchiText + "\n\nSmoked Trout Toast\nmy lunch all summer\n4 slices rye bread\nToast the bread, then pile on the trout."))
        #expect(subtitle.dishes.map(\.title) == ["Lemon Gnocchi", "Smoked Trout Toast"])
    }

    @Test func aNameRunOntoTheLastStepIsFreed() throws {
        // A caption served on one line, as the caption reader breaks it.
        let text = """
        Miso aubergine
        Serves 2
        2 aubergines
        3 tbsp miso paste
        Brush the aubergines with the miso and roast them until soft. Coconut dal
        Serves 4
        250 g red lentils
        400 ml coconut milk
        Simmer the lentils in the coconut milk until thick.
        """
        let split = try #require(Self.split(text))
        #expect(split.dishes.map(\.title) == ["Miso aubergine", "Coconut dal"])
        #expect(split.dishes[0].blocks.first?.lines.last == "Brush the aubergines with the miso and roast them until soft.")
        #expect(!RecipeDishSplitter.isName("Once the onions are done,"))
    }
}
