// PictureRecipeColumnsTests.swift
// FernletTests
//
// A recipe slide set in columns (owner's example, 2026-12-02): the columns are found by their left
// edges and read one after another, a wrapped ingredient is joined by the line pitch, a heading in
// capitals becomes a part heading, the method column gets the steps heading, and old-style numerals
// read as letters are put back. A table of amounts beside names, and text indented at two depths, are
// still read as before.
//
// Every slide below is a made-up look-alike laid out by `ColumnSlideFixture`; no creator's words or
// pictures are in this file.

import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders

/// Lays out made-up recipe slides as the positioned lines a text recognizer returns.
enum ColumnSlideFixture {
    /// The height of a line of body text, and of a title.
    static let bodyHeight = 0.016
    static let titleHeight = 0.028
    /// The distance from one line to the line it wraps onto, and from one item to the next.
    static let wrapPitch = 0.016
    static let itemPitch = 0.021
    /// The width of one character of body text.
    static let characterWidth = 0.0072

    static func line(_ text: String, x: Double, y: Double, height: Double = bodyHeight) -> RecognizedTextLine {
        RecognizedTextLine(
            text: text, minX: x, minY: y,
            width: Double(text.count) * characterWidth * (height / bodyHeight), height: height)
    }

    /// A column at `x` starting at `top`: each item is its physical lines (a wrapped item has two or
    /// more), an empty item leaves a heading's gap.
    static func column(x: Double, top: Double, items: [[String]]) -> [RecognizedTextLine] {
        var lines: [RecognizedTextLine] = []
        var y = top
        for item in items {
            guard !item.isEmpty else {
                y += 0.012
                continue
            }
            for (index, text) in item.enumerated() {
                lines.append(line(text, x: x, y: y))
                y += index == item.count - 1 ? itemPitch : wrapPitch
            }
        }
        return lines
    }

    /// A column of prose at `x`: each paragraph's lines run the column's width but its last, and a
    /// paragraph's gap follows each.
    static func prose(x: Double, top: Double, paragraphs: [[String]]) -> [RecognizedTextLine] {
        var lines: [RecognizedTextLine] = []
        var y = top
        for paragraph in paragraphs {
            for text in paragraph {
                lines.append(line(text, x: x, y: y))
                y += 0.019
            }
            y += 0.010
        }
        return lines
    }

    /// A made-up recipe slide: a title and subtitle, a time-and-servings line, two columns of headed
    /// ingredient lists and one column of method. Numerals are as a recognizer reads an old-style face.
    static func gnocchiSlide() -> [RecognizedTextLine] {
        let title = [
            line("LEMON GNOCCHI", x: 0.12, y: 0.15, height: titleHeight),
            line("brown butter & sage", x: 0.12, y: 0.19, height: titleHeight),
            line("45 min • serves 3", x: 0.12, y: 0.24)
        ]
        let first = column(x: 0.12, top: 0.30, items: [
            ["GNOCCHI", "DOUGH"],
            ["500 g floury potatoes"], ["150 g plain flour,", "sifted"], ["i egg yolk"], ["Sea salt"],
            [],
            ["TO SERVE"],
            ["½ cup finely grated", "Pecorino"], ["Olive oil"], ["Cracked pepper"]
        ])
        let second = column(x: 0.31, top: 0.30, items: [
            ["BROWN BUTTER"], ["(makes about 1 cup)"],
            ["120 g unsalted butter"], ["I small bunch sage"], ["Zest of i lemon"], ["1 - 2 tbsp lemon juice,", "to taste"]
        ])
        let method = prose(x: 0.51, top: 0.14, paragraphs: [
            ["Boil the potatoes until tender, about 18-2o minutes,", "then peel and rice them while they are still warm.", "Leave to steam dry."],
            ["Fold in the flour, yolk and salt. Roll into ropes and", "cut into small pillows."],
            ["Melt i tbsp butter with the sage until it smells nutty.", "Poach the gnocchi, toss through the butter and serve."]
        ])
        return title + first + second + method
    }
}

struct PictureRecipeColumnsTests {
    @Test func aSlideInColumnsIsReadColumnByColumn() {
        let read = PictureRecipeText.read(ColumnSlideFixture.gnocchiSlide())
        #expect(read.title == "Lemon Gnocchi, brown butter & sage")
        #expect(read.lines == [
            "Lemon Gnocchi, brown butter & sage",
            "serves 3",
            "Gnocchi dough:",
            "500 g floury potatoes", "150 g plain flour, sifted", "1 egg yolk", "Sea salt",
            "To serve:",
            "½ cup finely grated Pecorino", "Olive oil", "Cracked pepper",
            "Brown butter:",
            "makes about 1 cup",
            "120 g unsalted butter", "1 small bunch sage", "Zest of 1 lemon", "1 - 2 tbsp lemon juice, to taste",
            "Method:",
            "Boil the potatoes until tender, about 18-20 minutes, then peel and rice them while they are still warm. Leave to steam dry.",
            "Fold in the flour, yolk and salt. Roll into ropes and cut into small pillows.",
            "Melt 1 tbsp butter with the sage until it smells nutty. Poach the gnocchi, toss through the butter and serve."
        ])
    }

    @Test func theSlidesTextReadsAsARecipeWithParts() throws {
        let text = PictureRecipeText.read(ColumnSlideFixture.gnocchiSlide()).text
        let blocks = try #require(RecipePartsReader.blocks(fromText: text, languages: InputLanguages([])))
        #expect(blocks.compactMap(\.heading) == ["Gnocchi dough", "To serve", "Brown butter"])
        #expect(blocks.first?.isDishText == true, "the name and servings are the dish's own lines")
        #expect(blocks.last?.isDishText == true, "the method is the whole dish's")
        #expect(blocks.last?.lines.count == 4, "the steps heading and three paragraphs")
    }

    @Test func aTableOfAmountsBesideNamesIsStillReadAcross() {
        let amounts = ColumnSlideFixture.column(x: 0.10, top: 0.20, items: [["200 g"], ["2 tbsp"], ["1 tsp"], ["3"]])
        let names = ColumnSlideFixture.column(x: 0.30, top: 0.20, items: [["bread flour"], ["olive oil"], ["fine salt"], ["eggs"]])
        #expect(PictureRecipeColumns.split(amounts + names, mainHeight: ColumnSlideFixture.bodyHeight) == nil)
        #expect(PictureRecipeText.lines(from: amounts + names) == ["200 g bread flour", "2 tbsp olive oil", "1 tsp fine salt", "3 eggs"])
    }

    @Test func textIndentedAtTwoDepthsIsNotColumns() {
        // Numbered steps whose wrapped lines hang under the text, not under the number.
        var lines: [RecognizedTextLine] = []
        for step in 0..<3 {
            let y = 0.20 + Double(step) * 0.06
            lines.append(ColumnSlideFixture.line("\(step + 1). Whisk the eggs with the sugar until pale and thick enough to", x: 0.10, y: y))
            lines.append(ColumnSlideFixture.line("hold a ribbon, then fold in the flour a spoonful at a time.", x: 0.13, y: y + 0.019))
        }
        #expect(PictureRecipeColumns.split(lines, mainHeight: ColumnSlideFixture.bodyHeight) == nil)
    }

    @Test func oneColumnIsReadAsBefore() {
        let lines = ColumnSlideFixture.column(x: 0.10, top: 0.20, items: [["Herb oil"], ["100 g dill"], ["200 ml rapeseed oil"], ["Blend until smooth."]])
        #expect(PictureRecipeColumns.split(lines, mainHeight: ColumnSlideFixture.bodyHeight) == nil)
    }

    @Test func aWrappedIngredientIsJoinedByItsPitchAndFirstLetter() {
        let rows = ColumnSlideFixture.column(x: 0.12, top: 0.30, items: [
            ["½ cup finely grated", "Pecorino"], ["Olive oil"], ["Sea salt and cracked", "black pepper, to taste"], ["2 tbsp capers"]
        ])
        #expect(PictureRecipeColumns.listParagraphs(rows).map(\.text) == [
            "½ cup finely grated Pecorino", "Olive oil", "Sea salt and cracked black pepper, to taste", "2 tbsp capers"
        ])
    }

    @Test func oldStyleNumeralsReadAsLettersArePutBack() {
        #expect(PictureRecipeColumns.repairedNumerals(in: "i tsp kosher salt", inList: true) == "1 tsp kosher salt")
        #expect(PictureRecipeColumns.repairedNumerals(in: "I medium squash", inList: true) == "1 medium squash")
        #expect(PictureRecipeColumns.repairedNumerals(in: "Zest of i lemon", inList: true) == "Zest of 1 lemon")
        #expect(PictureRecipeColumns.repairedNumerals(in: "cut into I-inch cubes", inList: true) == "cut into 1-inch cubes")
        #expect(PictureRecipeColumns.repairedNumerals(in: "Knead for 8-1o minutes, rest 3o", inList: false) == "Knead for 8-10 minutes, rest 30")
        #expect(PictureRecipeColumns.repairedNumerals(in: "Melt i tbsp butter", inList: false) == "Melt 1 tbsp butter")
        // A sentence may open with "I", and a word is never a number.
        #expect(PictureRecipeColumns.repairedNumerals(in: "I like to rest the dough overnight", inList: false) == "I like to rest the dough overnight")
        #expect(PictureRecipeColumns.repairedNumerals(in: "Italian sausage", inList: true) == "Italian sausage")
        #expect(PictureRecipeColumns.repairedNumerals(in: "2 tbsp miso", inList: true) == "2 tbsp miso")
    }

    @Test func aTimeAndServingsLineKeepsItsServings() {
        let meta = PictureRecipeColumns.Paragraph(
            text: "1½ hr • serves 2-3", last: ColumnSlideFixture.line("1½ hr • serves 2-3", x: 0.1, y: 0.1), isCapitals: false)
        #expect(PictureRecipeColumns.written(meta, inList: true) == ["serves 2-3"])
        #expect(PictureRecipeColumns.unbracketed("(makes about 2 cups)") == "makes about 2 cups")
        #expect(PictureRecipeColumns.unbracketed("(approximately 20% fat)") == nil)
    }

    @Test func twoHeadingsReadAsOneLineAreCutAtTheGutter() {
        // A recognizer sometimes returns the headings of two columns that share a row as one line.
        let merged = ColumnSlideFixture.line("POTATO GNOCCHI DOUGH BASE BROWN BUTTER", x: 0.12, y: 0.30)
        let cut = PictureRecipeColumns.cutAtGutters(merged, edges: [0.12, 0.31, 0.51], mainHeight: ColumnSlideFixture.bodyHeight)
        #expect(cut.map(\.text) == ["POTATO GNOCCHI DOUGH BASE", "BROWN BUTTER"])
        #expect(cut.last?.minX == 0.31)
        let whole = ColumnSlideFixture.line("500 g floury potatoes", x: 0.12, y: 0.34)
        #expect(PictureRecipeColumns.cutAtGutters(whole, edges: [0.12, 0.31, 0.51], mainHeight: ColumnSlideFixture.bodyHeight) == [whole])
    }

    @Test func aWrappedLinesShortEndIsNotClutter() {
        // "water" has no tall letter, so its box is under the clutter rule's height.
        var slide = ColumnSlideFixture.gnocchiSlide()
        slide = slide.map { line in
            guard line.text == "to taste" else { return line }
            var short = line
            short.text = "or more"
            short.height = ColumnSlideFixture.bodyHeight * 0.5
            return short
        }
        let lines = PictureRecipeText.read(slide).lines
        #expect(lines.contains("1 - 2 tbsp lemon juice, or more"))
    }
}
