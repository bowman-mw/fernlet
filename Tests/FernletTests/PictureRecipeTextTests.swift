// PictureRecipeTextTests.swift
// FernletTests
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 2): the positioned lines
// Vision reads from one picture become that picture's recipe lines, with screenshot clutter dropped
// and wrapped lines joined. Every slide here is a look-alike written for these tests (made-up words on
// made-up boxes), never a creator's own slide. No device, no Vision, no model.

import Foundation
import Testing
import FernletDomainModel
@testable import AIProviders

@MainActor
struct PictureRecipeTextTests {
    /// Body text: 3 % of the picture's height, each character 2.1 % of its width, starting at the
    /// slide's left margin.
    nonisolated private static let bodyHeight = 0.03
    nonisolated private static let characterWidth = 0.021
    nonisolated private static let margin = 0.08

    /// One recognized line whose box is as wide as its text at `height`'s type size.
    private static func line(
        _ text: String, y: Double, x: Double = margin, height: Double = bodyHeight
    ) -> RecognizedTextLine {
        let width = Double(text.count) * characterWidth * (height / bodyHeight)
        return RecognizedTextLine(text: text, minX: x, minY: y, width: width, height: height)
    }

    /// A screenshot of a slide: phone and app furniture around a title, an ingredient list whose first
    /// line wraps, and a step that wraps.
    private static let tartareSlide: [RecognizedTextLine] = [
        line("9:41", y: 0.02, x: 0.06, height: 0.018),
        line("@sorrel.kitchen", y: 0.09, height: 0.02),
        line("1/7", y: 0.14, x: 0.86, height: 0.02),
        line("Trout tartare", y: 0.20, height: 0.05),
        line("600g skinless, boneless trout suitable", y: 0.30),
        line("for eating raw", y: 0.34),
        line("2 tbsp capers, rinsed", y: 0.38),
        line("1 small shallot, finely diced", y: 0.42),
        line("flaky sea salt", y: 0.46),
        line("Dice the trout into small cubes and fold", y: 0.54),
        line("through the capers and shallot.", y: 0.58),
        line("Season and chill until needed.", y: 0.62),
        line("1,204 likes", y: 0.90, height: 0.02),
        line("View all 212 comments", y: 0.93, height: 0.02),
        line("Add a comment...", y: 0.96, height: 0.02)
    ]

    @Test func aScreenshotLosesItsClutterAndJoinsItsWrappedLines() {
        let read = PictureRecipeText.read(Self.tartareSlide)
        #expect(read.lines == [
            "Trout tartare",
            "600g skinless, boneless trout suitable for eating raw",
            "2 tbsp capers, rinsed",
            "1 small shallot, finely diced",
            "flaky sea salt",
            "Dice the trout into small cubes and fold through the capers and shallot.",
            "Season and chill until needed."
        ])
        #expect(read.title == "Trout tartare", "the clearly larger first line is the picture's title")
        #expect(read.text.hasPrefix("Trout tartare\n600g skinless"))
        #expect(PictureRecipeText.lines(from: Self.tartareSlide) == read.lines)
    }

    @Test func linesComeBackInReadingOrderWhateverOrderTheyWereFoundIn() {
        let shuffled = Array(Self.tartareSlide.reversed())
        #expect(PictureRecipeText.read(shuffled).lines == PictureRecipeText.read(Self.tartareSlide).lines)
    }

    @Test func theJoinedIngredientLineReadsAsOneIngredient() throws {
        let read = PictureRecipeText.read(Self.tartareSlide)
        let draft = try #require(PastedRecipeReader.readLineByLine(read.text, languages: InputLanguagesFixture.english))
        #expect(draft.name == "Trout tartare")
        #expect(draft.ingredients.count == 4)
        #expect(draft.ingredients[0].original == "600g skinless, boneless trout suitable for eating raw")
        #expect(draft.ingredients[0].quantity == 600 && draft.ingredients[0].unit == "g")
        #expect(draft.ingredients[3].original == "flaky sea salt" && draft.ingredients[3].quantity == nil)
    }

    @Test func eachKindOfClutterIsDroppedOnlyWhereItIsClutter() {
        let main = Self.bodyHeight
        func clutter(_ line: RecognizedTextLine) -> Bool { PictureRecipeText.isClutter(line, mainHeight: main) }
        // Furniture, by its words, even at body size.
        for text in ["12:05", "9:41 AM", "@pat.cooks", "Follow", "Like", "Reply", "See translation",
                     "2.4k likes", "Liked by pat and 40 others", "View all 18 comments", "pat.cooks • Follow"] {
            #expect(clutter(Self.line(text, y: 0.5)), "\(text) is screen furniture")
        }
        // Text much smaller than the picture's main text, whatever it says.
        #expect(clutter(Self.line("Swipe for the method", y: 0.5, height: 0.012)))
        // A slide counter: at the picture's right or edge, or in smaller text.
        #expect(clutter(Self.line("3/9", y: 0.5, x: 0.85)))
        #expect(clutter(Self.line("3/9", y: 0.03)))
        #expect(clutter(Self.line("2/7", y: 0.5, height: 0.022)))
        // The same marks as an amount, in the ingredient column at body size, are kept.
        #expect(!clutter(Self.line("3/4", y: 0.5)))
        #expect(!clutter(Self.line("9/3", y: 0.5, x: 0.85)), "nine of three is no counter")
        // Battery level only where a status bar is.
        #expect(clutter(Self.line("82%", y: 0.02)))
        #expect(!clutter(Self.line("82%", y: 0.5)))
        // Recipe words that merely contain furniture words stay.
        for text in ["2 tbsp capers", "Share between six bowls.", "Follow with the oil", "flaky sea salt"] {
            #expect(!clutter(Self.line(text, y: 0.5)), "\(text) is recipe text")
        }
    }

    @Test func fragmentsOnOneRowAreOneLine() {
        let read = PictureRecipeText.read([
            Self.line("cup buttermilk", y: 0.301, x: 0.20),
            Self.line("3/4", y: 0.30),
            Self.line("2 tbsp lime juice", y: 0.34)
        ])
        #expect(read.lines == ["3/4 cup buttermilk", "2 tbsp lime juice"])
        #expect(read.title == nil)
    }

    @Test func twoListItemsNeverMerge() {
        // No amounts, lower case, no full stops: nothing wrapped, so nothing joins.
        let garnish = PictureRecipeText.read([
            Self.line("To finish", y: 0.20),
            Self.line("extra virgin olive oil", y: 0.24),
            Self.line("flaky sea salt", y: 0.28),
            Self.line("a few dill fronds", y: 0.32)
        ])
        #expect(garnish.lines == ["To finish", "extra virgin olive oil", "flaky sea salt", "a few dill fronds"])

        // The longest line of a short list is not a wrap: its edge mirrors no margin and only it reaches it.
        let short = PictureRecipeText.read([
            Self.line("2 tbsp capers, rinsed and chopped", y: 0.24),
            Self.line("a little lemon zest", y: 0.28)
        ])
        #expect(short.lines == ["2 tbsp capers, rinsed and chopped", "a little lemon zest"])
    }

    @Test func anIngredientNeverSwallowsTheNextItem() {
        // The first line runs to the edge, but the next starts a new item with a capital.
        let read = PictureRecipeText.read([
            Self.line("2 tbsp finely chopped preserved lemon rind", y: 0.24),
            Self.line("Flaky sea salt", y: 0.28),
            Self.line("600g skinless, boneless trout suitable for", y: 0.32),
            Self.line("eating raw", y: 0.36)
        ])
        #expect(read.lines == [
            "2 tbsp finely chopped preserved lemon rind", "Flaky sea salt",
            "600g skinless, boneless trout suitable for eating raw"
        ])
    }

    @Test func aStepJoinsIntoOneParagraphAndAGapStartsANewOne() {
        // Centered prose: the first line is the widest, the second stops short, the third still
        // continues it (no full stop above, lower case below). A paragraph's gap starts a new step.
        let read = PictureRecipeText.read([
            Self.line("Strain the oil through a fine cloth into a", y: 0.20, x: 0.06),
            Self.line("shallow tray, cover it and", y: 0.24, x: 0.22),
            Self.line("freeze until you need it.", y: 0.28, x: 0.24),
            Self.line("Blitz the frozen oil again and strain it into", y: 0.40, x: 0.04),
            Self.line("a jug.", y: 0.44, x: 0.42)
        ])
        #expect(read.lines == [
            "Strain the oil through a fine cloth into a shallow tray, cover it and freeze until you need it.",
            "Blitz the frozen oil again and strain it into a jug."
        ])
        #expect(read.title == nil, "a first line that is a sentence at body size is no title")
    }

    @Test func aTitleNeverJoinsAnIngredientAndATwoLineTitleIsOne() {
        // A body-size first line is still the title: the amount-less line under it stays its own.
        let plain = PictureRecipeText.read([
            Self.line("Spiced buttermilk", y: 0.20),
            Self.line("buttermilk, well shaken", y: 0.24),
            Self.line("20 g fresh horseradish", y: 0.28)
        ])
        #expect(plain.lines == ["Spiced buttermilk", "buttermilk, well shaken", "20 g fresh horseradish"])
        #expect(plain.title == nil, "no size says it is a title; the parts reader takes the first short line")

        // A large title on two lines is one title, and the ingredient under it never joins it.
        let large = PictureRecipeText.read([
            Self.line("Horseradish & lime", y: 0.18, height: 0.05),
            Self.line("buttermilk", y: 0.24, height: 0.05),
            Self.line("buttermilk, well shaken", y: 0.31),
            Self.line("20 g fresh horseradish", y: 0.35)
        ])
        #expect(large.lines == ["Horseradish & lime buttermilk", "buttermilk, well shaken", "20 g fresh horseradish"])
        #expect(large.title == "Horseradish & lime buttermilk")
    }

    @Test func aSlideSetLargerThanTheCaptionUnderItKeepsItsListApart() {
        // A screenshot whose small caption holds most of the characters: every slide line is "large"
        // beside it. Size then says nothing about a title, and list items still never merge.
        let read = PictureRecipeText.read([
            Self.line("to finish", y: 0.20, height: 0.05),
            Self.line("dill fronds", y: 0.27, height: 0.05),
            Self.line("pickled shallot rings", y: 0.34, height: 0.05),
            Self.line("sorrel.kitchen A cold starter for a warm", y: 0.80),
            Self.line("evening, made a day ahead and plated in", y: 0.84),
            Self.line("five minutes with whatever herbs are in", y: 0.88),
            Self.line("the garden just now", y: 0.92)
        ])
        #expect(Array(read.lines.prefix(3)) == ["to finish", "dill fronds", "pickled shallot rings"])
        #expect(read.title == nil)
    }

    @Test func numberedStepsAndHeadingsStayTheirOwnLines() {
        let read = PictureRecipeText.read([
            Self.line("Method:", y: 0.20),
            Self.line("1. Whisk the buttermilk with the lime and", y: 0.24),
            Self.line("horseradish until smooth.", y: 0.28),
            Self.line("2. Chill for an hour.", y: 0.32),
            Self.line("- a pinch of salt", y: 0.36)
        ])
        #expect(read.lines == [
            "Method:", "1. Whisk the buttermilk with the lime and horseradish until smooth.",
            "2. Chill for an hour.", "- a pinch of salt"
        ])
    }

    @Test func aPictureWithNoTextOrNoUsableBoxesReadsAsEmpty() {
        #expect(PictureRecipeText.read([]).isEmpty)
        let broken = [
            RecognizedTextLine(text: "   ", minX: 0.1, minY: 0.1, width: 0.2, height: 0.03),
            RecognizedTextLine(text: "ghost", minX: 0.1, minY: 0.1, width: 0, height: 0.03),
            RecognizedTextLine(text: "nan", minX: .nan, minY: 0.1, width: 0.2, height: 0.03)
        ]
        #expect(PictureRecipeText.read(broken).isEmpty)
        // Only furniture: nothing left.
        #expect(PictureRecipeText.read([Self.line("9:41", y: 0.02), Self.line("@pat.cooks", y: 0.5)]).isEmpty)
    }

    @Test func theNumberOfLinesReadIsBounded() {
        let many = (0..<(PictureRecipeText.maxRecognizedLines + 50)).map { index in
            RecognizedTextLine(text: "\(index + 1) g salt", minX: 0.1, minY: Double(index) * 0.001, width: 0.3, height: 0.0008)
        }
        #expect(PictureRecipeText.read(many).lines.count <= PictureRecipeText.maxRecognizedLines)
    }

    @Test func aPictureBecomesABlockWhoseHeadingIsItsLargeTitle() {
        let block = RecipeTextBlock(picture: PictureRecipeText.read(Self.tartareSlide), pictureIndex: 3)
        #expect(block.heading == "Trout tartare" && block.pictureIndex == 3 && !block.isDishText)
        #expect(block.lines.first == "600g skinless, boneless trout suitable for eating raw")
        let untitled = RecipeTextBlock(picture: PictureRecipeLines(lines: ["2 tbsp capers"]), pictureIndex: 0)
        #expect(untitled.heading == nil && untitled.lines == ["2 tbsp capers"])
    }
}

/// The input languages the picture and parts suites read with.
enum InputLanguagesFixture {
    static let english = InputLanguages([.english])
}
