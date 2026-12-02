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
}
