// FoodLogLaneTests.swift
// FernletTests
//
// The World build's Food logging lane (designs b2-food-rest, b3-meal draft 2, b3-meal-macros draft 2):
// the live camera's nutrition-label cue, the one meal-type dropdown's options, and the macro tags'
// arithmetic.

import AppServices
import FernletDomainModel
import FernletLook
import Foundation
import Testing
@testable import Fernlet

/// Pure logic behind the Food logging screens in the World look.
struct FoodLogLaneTests {

    // MARK: - The live camera's label cue

    @Test func aLabelHeadlineAloneIsALabel() {
        #expect(FoodLabelCue.looksLikeNutritionLabel(["Nutrition Facts", "8 servings per container"]))
        #expect(FoodLabelCue.looksLikeNutritionLabel(["INFORMACIÓN NUTRICIONAL"]))
    }

    @Test func threeRowWordsMakeALabelWithoutAHeadline() {
        let lines = ["Serving size 1 bar (40g)", "Total Fat 9g", "Protein 4g"]
        #expect(FoodLabelCue.looksLikeNutritionLabel(lines))
    }

    @Test func twoRowWordsOrOrdinaryTextAreNotALabel() {
        #expect(!FoodLabelCue.looksLikeNutritionLabel(["High protein", "Calories burned today"]))
        #expect(!FoodLabelCue.looksLikeNutritionLabel(["Hazelnut oat bar", "Best before 12/27"]))
        #expect(!FoodLabelCue.looksLikeNutritionLabel([]))
    }

    @Test func aRepeatedRowWordCountsOnce() {
        let lines = Array(repeating: "Protein 4g", count: 10)
        #expect(!FoodLabelCue.looksLikeNutritionLabel(lines))
    }

    @Test func onlyTheFirstLinesAreRead() {
        let filler = Array(repeating: "lorem ipsum", count: FoodLabelCue.maxLines)
        #expect(!FoodLabelCue.looksLikeNutritionLabel(filler + ["Nutrition Facts"]))
    }

    // MARK: - Photographing a label by itself

    private static let wholeLabel = ["Nutrition Facts", "Calories 230", "Total Fat 8g", "Total Carbohydrate 37g", "Protein 3g"]

    @MainActor
    @Test func aWholeLabelIsPhotographedAtOnce() {
        var watch = FoodLabelWatch()
        let start = Date(timeIntervalSince1970: 1_000)
        let answer1 = watch.shouldPhotograph(Self.wholeLabel, now: start)
        #expect(answer1)
        let answer2 = watch.shouldPhotograph(Self.wholeLabel, now: start + 0.6)
        #expect(!answer2, "not again within a second")
        let answer3 = watch.shouldPhotograph(Self.wholeLabel, now: start + 1.2)
        #expect(answer3)
    }

    @MainActor
    @Test func aLabelThatDoesNotReadWholeWaitsThenGetsAPhotoAnyway() {
        var watch = FoodLabelWatch()
        let start = Date(timeIntervalSince1970: 1_000)
        let partial = ["Nutrition Facts", "Calories 230"]
        var photos: [Int] = []
        for tick in 0...14 where watch.shouldPhotograph(partial, now: start + Double(tick) * 0.5) { photos.append(tick) }
        #expect(photos == [6, 12], "after three seconds, then every three")
    }

    @MainActor
    @Test func lookingAwayStartsTheWaitAgain() {
        var watch = FoodLabelWatch()
        let start = Date(timeIntervalSince1970: 1_000)
        let partial = ["Nutrition Facts"]
        let answer4 = watch.shouldPhotograph(partial, now: start)
        #expect(!answer4)
        let answer5 = watch.shouldPhotograph(["Hazelnut oat bar"], now: start + 1)
        #expect(!answer5)
        let answer6 = watch.shouldPhotograph(partial, now: start + 3.5)
        #expect(!answer6)
    }

    @MainActor
    @Test func aPartialReadingIsOnlyTakenAfterAFewPhotos() {
        let whole = NutritionLabelScanner.parse(lines: Self.wholeLabel)
        #expect(FoodLabelWatch.isWhole(whole))
        #expect(FoodLabelWatch.accepts(whole, reads: 1))
        let partial = NutritionLabelScanner.parse(lines: ["Calories 230", "Total Fat 8g", "Protein 3g"])
        #expect(!FoodLabelWatch.accepts(partial, reads: 2))
        #expect(FoodLabelWatch.accepts(partial, reads: 3))
        #expect(!FoodLabelWatch.accepts(NutritionLabelScanner.parse(lines: ["Protein 3g"]), reads: 9))
    }

    @Test func piecesOnOneRowReadAsOneLine() {
        let pieces = [FoodLiveText(transcript: "4g", top: 101, left: 200, height: 20),
                      FoodLiveText(transcript: "Calories\n230", top: 40, left: 10, height: 44),
                      FoodLiveText(transcript: "Protein", top: 100, left: 10, height: 20)]
        #expect(FoodLiveText.lines(from: pieces) == ["Calories", "230", "Protein 4g"])
    }

    @Test func eachSubjectHasItsOwnIcon() {
        let icons = [FoodCameraSubject.food, .barcode, .label].map(\.sprite.rows)
        #expect(Set(icons).count == 3)
    }

    // MARK: - The one meal-type dropdown

    @MainActor
    @Test func theDropdownOffersAutoThenEverySlot() {
        let options = FoodMealTypeDropdown.options
        #expect(options.first == .some(nil))
        #expect(Array(options.dropFirst()) == MealType.allCases.map { Optional($0) })
    }

    // MARK: - Macro tags

    @Test func eachTagReadsItsOwnMacro() {
        let macros = Macros(protein: 28, carbs: 34, fat: 9)
        #expect(FoodMacroKind.allCases.map { $0.grams(in: macros) } == [28, 34, 9])
    }

    @Test func tagFillsStayLight() {
        for kind in FoodMacroKind.allCases {
            #expect(kind.tagFillOpacity > 0 && kind.tagFillOpacity <= 0.25)
        }
    }
}
