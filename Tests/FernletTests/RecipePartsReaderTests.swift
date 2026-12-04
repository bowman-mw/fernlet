// RecipePartsReaderTests.swift
// FernletTests
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 2): several pictures' lines,
// or a caption with part headings, read into parts; the fuzzy links between a line and the earlier
// part it uses (the owner's rule: "herb oil and dill oil are named differently, but mean the same
// thing"); the roles that follow; and the plan of linked recipes with proposed Makes amounts, which
// must stay valid through every edit the parts screen offers.
//
// The carousel and the captions are look-alikes written for these tests, shaped like the owner's
// example (a raw fish tartare, a spiced buttermilk, a herb oil that makes a litre, a steps-only slide,
// a slide that uses both, a steps-only assembly for six, a garnish) with their own wording and their
// own fish. Never a creator's text. The model is not run: AI is off in every read.

import Foundation
import Testing
import AIContext
import FernletDomainModel
@testable import AIProviders

@MainActor
struct RecipePartsReaderTests {
    /// A quota store with nothing recorded, for a gate whose AI is off anyway.
    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    private static let english = InputLanguages([.english])

    private static func offGate() -> FernletAIGate {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        return FernletAIGate(router: router, quotaStore: NoQuota(), intent: .off)
    }

    private static func read(_ blocks: [RecipeTextBlock]) async -> RecipePartsReading {
        await RecipePartsReader.read(blocks: blocks, aiEnabled: false, gate: offGate(), languages: english)
    }

    // MARK: - The seven-slide look-alike

    private static let carousel: [RecipeTextBlock] = [
        RecipeTextBlock(lines: [
            "600g skinless, boneless trout suitable for eating raw",
            "2 tbsp capers, rinsed",
            "1 small shallot, finely diced",
            "Dice the trout into small cubes and fold through the capers and shallot."
        ], pictureIndex: 0, heading: "Trout tartare"),
        RecipeTextBlock(lines: [
            "Horseradish & lime buttermilk",
            "480 ml buttermilk",
            "25 g fresh horseradish, grated",
            "1 lime, juiced",
            "Whisk everything together and season well."
        ], pictureIndex: 1),
        RecipeTextBlock(lines: [
            "Herb oil",
            "Makes about 1 litre",
            "300 g dill, stalks and all",
            "100 g flat-leaf parsley",
            "1 litre neutral oil"
        ], pictureIndex: 2),
        RecipeTextBlock(lines: [
            "Blitz the herbs with the oil on full speed for four minutes.",
            "Strain through a cloth and freeze until needed"
        ], pictureIndex: 3),
        RecipeTextBlock(lines: [
            "To dress",
            "450 ml prepared buttermilk sauce",
            "90 ml dill oil",
            "Split the sauce with the oil just before serving."
        ], pictureIndex: 4),
        RecipeTextBlock(lines: [
            "Serves 6",
            "Spoon the tartare into six chilled bowls.",
            "Pour the dressing around each one."
        ], pictureIndex: 5),
        RecipeTextBlock(lines: ["To finish", "Dill fronds", "Pickled shallot rings", "Rye crisps"], pictureIndex: 6)
    ]

    @Test func sevenSlidesReadAsFivePartsWithStepsOnlySlidesJoined() async throws {
        let reading = await Self.read(Self.carousel)
        #expect(reading.parts.map(\.title) == [
            "Trout tartare", "Horseradish & lime buttermilk", "Herb oil", "To dress", "To finish"
        ])
        #expect(reading.parts.map(\.id) == [0, 1, 2, 3, 4])
        #expect(reading.parts.map(\.lines.count) == [3, 3, 3, 2, 3])
        #expect(reading.parts.map(\.pictureIndexes) == [[0], [1], [2, 3], [4, 5], [6]])
        #expect(reading.textlessPictures.isEmpty)

        let tartare = reading.parts[0]
        #expect(tartare.lines[0].line.original == "600g skinless, boneless trout suitable for eating raw")
        #expect(tartare.lines[0].line.quantity == 600 && tartare.lines[0].line.unit == "g")
        #expect(tartare.steps == ["Dice the trout into small cubes and fold through the capers and shallot."])

        let oil = reading.parts[2]
        #expect(oil.statedMakes == RecipeYield(quantity: 1, unit: "l"), "\"Makes about 1 litre\" is its Makes, not its servings")
        #expect(oil.servings == nil)
        #expect(oil.steps == [
            "Blitz the herbs with the oil on full speed for four minutes.",
            "Strain through a cloth and freeze until needed"
        ])

        let dress = reading.parts[3]
        #expect(dress.servings == 6, "the steps-only assembly slide states the servings")
        #expect(dress.steps.count == 3)

        let finish = reading.parts[4]
        #expect(finish.lines.map(\.line.food) == ["Dill fronds", "Pickled shallot rings", "Rye crisps"])
        let allUnamounted = finish.lines.allSatisfy { $0.line.quantity == nil }
        #expect(allUnamounted, "a garnish slide's amount-less lines are ingredients")
        let allLineIDs = reading.parts.flatMap { $0.lines.map(\.id) }
        #expect(Set(allLineIDs).count == allLineIDs.count, "line ids are unique in the reading")
    }

    @Test func theSlideThatUsesTheSauceAndTheOilLinksToBothAndRolesFollow() async throws {
        let reading = await Self.read(Self.carousel)
        #expect(reading.links.count == 2)
        let sauceLine = try #require(reading.parts[3].lines.first { $0.line.original == "450 ml prepared buttermilk sauce" })
        let oilLine = try #require(reading.parts[3].lines.first { $0.line.original == "90 ml dill oil" })
        let sauceLink = try #require(reading.link(forLine: sauceLine.id))
        let oilLink = try #require(reading.link(forLine: oilLine.id))
        #expect(sauceLink.partID == 1 && sauceLink.isSure && sauceLink.isOn, "a cue word and the part's own head noun")
        #expect(oilLink.partID == 2 && !oilLink.isSure && oilLink.isOn, "a guess through its ingredients: proposed, to confirm")
        #expect(reading.parts.map { reading.role(of: $0.id) } == [.dish, .ownRecipe, .ownRecipe, .dish, .dish])
        #expect(reading.dishName == "Trout tartare")
        #expect(reading.servings == 6)
    }

    @Test func thePlanMakesTheSubRecipesFirstAndTheDishLastWithProposedMakes() async throws {
        let plan = await Self.read(Self.carousel).plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.id) == [1, 2, RecipeLinkPlan.dishID])
        #expect(plan.subRecipes.map(\.draft.name) == ["Horseradish & lime buttermilk", "Herb oil"])

        let sauce = try #require(plan.recipe(1))
        #expect(sauce.makes == RecipeYield(quantity: 450, unit: "ml"),
                "the dish uses 450 of its 480 ml: about all of it, so Makes is what is used")
        #expect(sauce.draft.servings == 1 && sauce.draft.ingredients.count == 3 && sauce.uses.isEmpty)
        #expect(sauce.draft.steps == ["Whisk everything together and season well."])

        let oil = try #require(plan.recipe(2))
        #expect(oil.makes == RecipeYield(quantity: 1, unit: "l"), "the amount the slide states")
        #expect(oil.draft.steps.count == 2 && oil.pictureIndexes == [2, 3])

        let dish = try #require(plan.dish)
        #expect(dish.draft.name == "Trout tartare" && dish.draft.servings == 6 && dish.makes == nil)
        #expect(dish.partIDs == [0, 3, 4] && dish.pictureIndexes == [0, 4, 5, 6])
        #expect(dish.draft.ingredients.map(\.original) == [
            "600g skinless, boneless trout suitable for eating raw", "2 tbsp capers, rinsed",
            "1 small shallot, finely diced", "450 ml prepared buttermilk sauce", "90 ml dill oil",
            "Dill fronds", "Pickled shallot rings", "Rye crisps"
        ])
        #expect(dish.draft.steps == [
            "Dice the trout into small cubes and fold through the capers and shallot.",
            "Split the sauce with the oil just before serving.",
            "Spoon the tartare into six chilled bowls.",
            "Pour the dressing around each one."
        ])
        #expect(dish.uses.map(\.ingredientIndex) == [3, 4] && dish.uses.map(\.recipeID) == [1, 2])
        #expect(dish.uses[0].usesWholeBatch && dish.uses[0].isSure)
        #expect(dish.uses[1].amount == RecipeYield(quantity: 0.09, unit: "l") && !dish.uses[1].isSure)

        // The servings a bound row is saved in: the whole batch, or its share of what the recipe makes.
        #expect(dish.uses[0].servings(ofBatchServings: 2, makes: sauce.makes) == 2)
        #expect(abs(dish.uses[1].servings(ofBatchServings: 4, makes: oil.makes) - 0.36) < 0.000_001)
        let editedMakes = RecipeYield(quantity: 900, unit: "ml")
        #expect(abs(dish.uses[1].servings(ofBatchServings: 4, makes: editedMakes) - 0.4) < 0.000_001)
        #expect(dish.uses[1].servings(ofBatchServings: 4, makes: nil) == 4, "no Makes: the whole batch")
    }

    // MARK: - Blocks that are not parts

    @Test func aPictureWithNoRecipeTextIsAPhotoCandidateAndAFirstStepsSlideIsTheDish() async {
        let reading = await Self.read([
            RecipeTextBlock(lines: ["Trout tartare", "with buttermilk & dill oil"], pictureIndex: 0),
            RecipeTextBlock(lines: [], pictureIndex: 1),
            RecipeTextBlock(lines: ["Assembly", "Chill six bowls before you start.", "Work quickly and keep everything cold."],
                            pictureIndex: 2),
            RecipeTextBlock(lines: ["Tartare", "600g trout", "2 tbsp capers"], pictureIndex: 3)
        ])
        #expect(reading.textlessPictures == [0, 1], "a cover's title and subtitle are not recipe text")
        #expect(reading.parts.map(\.title) == ["Assembly", "Tartare"])
        #expect(reading.parts[0].lines.isEmpty && reading.parts[0].steps.count == 2)
        #expect(reading.role(of: reading.parts[0].id) == .dish, "a part with no ingredients is always the dish")
        let plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.count == 1)
        #expect(plan.dish?.draft.name == "Assembly" && plan.dish?.draft.ingredients.count == 2)
        #expect(plan.dish?.draft.steps.first == "Chill six bowls before you start.")
    }

    @Test func noBlocksOrOnlyTextlessOnesReadAsNoParts() async {
        let empty = await Self.read([])
        #expect(empty.parts.isEmpty && empty.plan().recipes.isEmpty)
        let covers = await Self.read([RecipeTextBlock(lines: ["Dinner"], pictureIndex: 0)])
        #expect(covers.parts.isEmpty && covers.textlessPictures == [0] && covers.plan().dish == nil)
    }

    @Test func theNumberOfBlocksReadIsBoundedAndProgressCountsThem() async {
        let many = (0..<(RecipePartsReader.maxBlocks + 5)).map {
            RecipeTextBlock(lines: ["Part \($0)x", "100 g flour"], pictureIndex: $0)
        }
        var seen: [Int] = []
        let reading = await RecipePartsReader.read(
            blocks: many, aiEnabled: false, gate: Self.offGate(), languages: Self.english,
            progress: { block, count in
                seen.append(block)
                #expect(count == RecipePartsReader.maxBlocks)
            })
        #expect(reading.parts.count == RecipePartsReader.maxBlocks)
        #expect(seen == Array(1...RecipePartsReader.maxBlocks))
    }

    // MARK: - Fuzzy links (the owner's examples)

    private static func part(_ id: Int, _ title: String?, _ lines: [String]) -> RecipePart {
        RecipePart(id: id, title: title, lines: lines.enumerated().map { offset, text in
            RecipePartLine(id: id * 100 + offset, line: SharedRecipePageReader.ingredientLine(text, languages: english))
        })
    }

    /// The link proposed for the one line of a part placed after `earlier`.
    private static func link(_ line: String, after earlier: [RecipePart]) -> RecipePartLink? {
        let user = part(earlier.count, "To serve", [line])
        return RecipePartsReader.proposedLinks(for: earlier + [user]).first { $0.lineID == user.lines[0].id }
    }

    @Test func dillOilLinksToAHerbOilMadeWithDill() throws {
        let herbOil = Self.part(0, "Herb oil", ["300 g dill", "100 g parsley", "1 litre neutral oil"])
        let link = try #require(Self.link("90 ml dill oil", after: [herbOil]))
        #expect(link.partID == 0 && link.isOn)
        #expect(!link.isSure, "named differently: the shared head noun plus one of its ingredients")
        // The same line, with no dill in the oil: the generic head noun alone is not enough.
        let plainOil = Self.part(0, "Herb oil", ["100 g parsley", "1 litre neutral oil"])
        #expect(Self.link("90 ml dill oil", after: [plainOil]) == nil)
    }

    @Test func dillOilLinksToATitleThatNamesTheDill() throws {
        let herbOil = Self.part(0, "My herb oil, using dill", ["2 bunches soft herbs", "1 litre neutral oil"])
        let link = try #require(Self.link("90 ml dill oil", after: [herbOil]))
        #expect(link.partID == 0 && link.isSure, "every word the line says is in the title")
    }

    @Test func aCueWordAndTheTitlesHeadNounLink() throws {
        let buttermilk = Self.part(0, "Horseradish & lime buttermilk", ["480 ml buttermilk", "25 g horseradish", "1 lime"])
        let prepared = try #require(Self.link("450 ml prepared buttermilk sauce", after: [buttermilk]))
        #expect(prepared.partID == 0 && prepared.isSure)
        #expect(Self.link("prepared buttermilk sauce", after: [buttermilk])?.partID == 0, "with no amount too")
        #expect(Self.link("450 ml of the buttermilk", after: [buttermilk])?.partID == 0)
        #expect(Self.link("buttermilk sauce, from above", after: [buttermilk])?.partID == 0)
        #expect(Self.link("450 ml buttermilk dressing (from above)", after: [buttermilk])?.partID == 0,
                "a note in brackets still points back")
        // Plain buttermilk is the raw ingredient the part itself uses, not the part.
        #expect(Self.link("450 ml buttermilk", after: [buttermilk]) == nil)
        // "prepared horseradish" is a food the part also uses, however it is worded.
        #expect(Self.link("2 tbsp prepared horseradish", after: [buttermilk]) == nil)
    }

    @Test func genericNounsAloneNeverLink() {
        let parts = [
            Self.part(0, "Herb oil", ["300 g dill", "1 litre olive oil"]),
            Self.part(1, "Tomato sauce", ["800 g tomatoes", "2 cloves garlic"]),
            Self.part(2, "Pizza dough", ["500 g flour", "7 g yeast"]),
            Self.part(3, "Tempura batter", ["100 g flour", "150 ml sparkling water"]),
            Self.part(4, "House dressing", ["3 tbsp vinegar", "1 tsp mustard"]),
            Self.part(5, "Spice mixture", ["1 tbsp cumin", "1 tbsp coriander seed"])
        ]
        for line in ["2 tbsp oil", "100 ml sauce", "250 g dough", "1 cup batter", "2 tbsp dressing", "1 tsp mixture"] {
            #expect(Self.link(line, after: parts) == nil, "\(line) names nothing in particular")
        }
        // A raw ingredient the part also uses is that ingredient.
        #expect(Self.link("2 tbsp olive oil", after: parts) == nil)
        #expect(Self.link("3 tomatoes", after: parts) == nil)
        #expect(Self.link("200 g flour", after: parts) == nil)
        // A different thing with the same head noun is not the part.
        #expect(Self.link("1 tbsp chilli oil", after: parts) == nil)
        #expect(Self.link("2 tbsp soy sauce", after: parts) == nil)
        // A food that shares a title word but not the head noun is not the part.
        #expect(Self.link("600 g pizza stone", after: parts) == nil)
    }

    @Test func aLineThatNamesThePartLinksSurelyWithPluralsFolded() throws {
        let parts = [
            Self.part(0, "Tomato sauce", ["800 g tomatoes", "2 cloves garlic"]),
            Self.part(1, "Pickled shallots", ["4 shallots", "100 ml vinegar"]),
            Self.part(2, "Tempura batter", ["100 g flour", "150 ml sparkling water"])
        ]
        let sauce = try #require(Self.link("200 ml tomato sauce", after: parts))
        #expect(sauce.partID == 0 && sauce.isSure)
        let shallot = try #require(Self.link("1 tbsp pickled shallot", after: parts))
        #expect(shallot.partID == 1 && shallot.isSure, "shallot / shallots")
        let batter = try #require(Self.link("the tempura batter", after: parts))
        #expect(batter.partID == 2 && batter.isSure)
        // A lone generic noun with a word that points back links, unsure, to the nearest part it fits.
        let pointed = try #require(Self.link("100 ml of the sauce", after: parts))
        #expect(pointed.partID == 0 && !pointed.isSure)
    }

    @Test func onlyALaterLineLinksAndOnlyToAnEarlierPartWithIngredients() {
        let dishFirst = [
            Self.part(0, "Tacos", ["400 g cod", "1 cup lime slaw"]),
            Self.part(1, "Lime slaw", ["1/4 red cabbage", "1 lime"])
        ]
        #expect(RecipePartsReader.proposedLinks(for: dishFirst).isEmpty, "a line never links forward")
        let stepsOnly = [RecipePart(id: 0, title: "Lime slaw", lines: [], steps: ["Shred."])]
        #expect(Self.link("1 cup lime slaw", after: stepsOnly) == nil)
        let untitled = [Self.part(0, nil, ["1/4 red cabbage"])]
        #expect(Self.link("1 cup lime slaw", after: untitled) == nil)
    }

    // MARK: - Fuzzy links on more look-alike lines (the 2026-11-30 probe, made permanent)

    /// One look-alike line placed after earlier parts (a title and its ingredient lines each), and
    /// the title of the part it must link to: nil for a line that must stay unlinked.
    private struct LookAlike {
        let line: String
        let parts: [(title: String, lines: [String])]
        let uses: String?

        init(_ line: String, after parts: [(title: String, lines: [String])], uses: String? = nil) {
            self.line = line
            self.parts = parts
            self.uses = uses
        }
    }

    /// The link proposed for `probe`'s line and the title of the part it points at.
    private static func proposed(_ probe: LookAlike) -> (link: RecipePartLink?, title: String?) {
        let earlier = probe.parts.enumerated().map { part($0.offset, $0.element.title, $0.element.lines) }
        let found = link(probe.line, after: earlier)
        return (found, found.flatMap { link in earlier.first { $0.id == link.partID }?.title })
    }

    private static let twoOils: [(title: String, lines: [String])] = [
        ("Herb oil", ["2 bunches basil", "500 ml sunflower oil"]),
        ("Chilli oil", ["30 g chilli flakes", "250 ml sunflower oil"])
    ]

    /// Lines that use an earlier part, named closely enough for word matching.
    private static let linesThatUseAPart: [LookAlike] = [
        LookAlike("2 tbsp chilli crisp", after: [("Homemade chilli crisp", [
            "250 ml neutral oil", "40 g chilli flakes", "4 cloves garlic", "2 shallots"
        ])], uses: "Homemade chilli crisp"),
        LookAlike("1 quantity shortcrust pastry", after: [("Sweet shortcrust pastry", [
            "250 g plain flour", "125 g butter", "80 g icing sugar", "1 egg"
        ])], uses: "Sweet shortcrust pastry"),
        LookAlike("200g of the caramel", after: [("Salted caramel", [
            "200 g sugar", "120 ml double cream", "60 g butter", "1 tsp sea salt"
        ])], uses: "Salted caramel"),
        LookAlike("the pickled onions, drained", after: [("Quick pickled red onions", [
            "2 red onions", "150 ml cider vinegar", "1 tbsp sugar", "1 tsp salt"
        ])], uses: "Quick pickled red onions"),
        LookAlike("1 batch pizza dough", after: [("48-hour dough", [
            "500 g bread flour", "325 ml water", "10 g salt", "2 g yeast"
        ])], uses: "48-hour dough"),
        LookAlike("all of the marinade", after: [("Yoghurt marinade", [
            "200 g yoghurt", "2 tbsp garam masala", "1 lemon", "3 cloves garlic"
        ])], uses: "Yoghurt marinade"),
        LookAlike("120 g lemon curd", after: [("Curd", ["3 lemons", "150 g sugar", "3 eggs", "100 g butter"])],
                  uses: "Curd"),
        LookAlike("tahini dressing, to serve", after: [("Tahini & lemon dressing", [
            "80 g tahini", "1 lemon", "60 ml water", "1 clove garlic"
        ])], uses: "Tahini & lemon dressing"),
        LookAlike("4 tbsp miso butter, softened", after: [("Miso butter", ["100 g butter", "2 tbsp white miso"])],
                  uses: "Miso butter"),
        LookAlike("150ml garlic mayo", after: [("Roast garlic mayonnaise", [
            "1 head garlic", "2 egg yolks", "250 ml sunflower oil", "1 tsp mustard"
        ])], uses: "Roast garlic mayonnaise"),
        LookAlike("2 tbsp of your chimichurri", after: [("Chimichurri", [
            "1 bunch parsley", "4 cloves garlic", "120 ml olive oil", "2 tbsp red wine vinegar"
        ])], uses: "Chimichurri"),
        LookAlike("500 ml prepared stock", after: [("Quick chicken stock", [
            "1 chicken carcass", "1 onion", "2 carrots", "2 litres water"
        ])], uses: "Quick chicken stock"),
        LookAlike("2 tbsp chilli oil", after: twoOils, uses: "Chilli oil"),
        LookAlike("60 ml basil oil", after: twoOils, uses: "Herb oil")
    ]

    /// A plain shop ingredient that shares a word with a part is that ingredient, not the part.
    private static let shopIngredients: [LookAlike] = [
        LookAlike("2 tbsp olive oil", after: [("Chilli oil", ["30 g chilli flakes", "250 ml sunflower oil"])]),
        LookAlike("400g tomatoes", after: [("Tomato sauce", ["800 g tinned tomatoes", "1 onion", "2 cloves garlic"])]),
        LookAlike("50g butter", after: [("Brown butter", ["250 g butter"])]),
        LookAlike("1 tsp salt", after: [("Salted caramel", ["200 g sugar", "120 ml double cream", "1 tsp sea salt"])]),
        LookAlike("1 lemon, juiced", after: [("Lemon curd", ["3 lemons", "150 g sugar", "3 eggs"])]),
        LookAlike("dill, to garnish", after: [("Herb oil", ["3 bunches dill", "1 litre sunflower oil"])]),
        LookAlike("2 eggs", after: [("Egg wash", ["1 egg", "1 tbsp milk"])]),
        LookAlike("200 ml buttermilk", after: [("Buttermilk dressing", [
            "150 ml buttermilk", "2 tbsp mayonnaise", "1 tbsp chives"
        ])]),
        LookAlike("2 cloves garlic, sliced", after: [("Roast garlic mayonnaise", [
            "1 head garlic", "2 egg yolks", "250 ml sunflower oil"
        ])]),
        LookAlike("300 g sushi rice", after: [("Seasoned rice", ["300 g sushi rice", "60 ml rice vinegar"])]),
        LookAlike("1 tbsp soy sauce", after: [("Dipping sauce", [
            "3 tbsp soy sauce", "1 tbsp rice vinegar", "1 tsp sesame oil"
        ])]),
        LookAlike("100 ml double cream", after: [("Salted caramel", ["200 g sugar", "120 ml double cream", "60 g butter"])]),
        // The rice the part is made from, cooked: linking it would risk linking plain rice.
        LookAlike("300 g cooked sushi rice", after: [("Seasoned rice", [
            "300 g sushi rice", "60 ml rice vinegar", "1 tbsp sugar"
        ])])
    ]

    /// The same thing under another name. No word is shared, so word matching cannot link these:
    /// only the on-device model could know that green sauce is salsa verde.
    private static let sameThingUnderAnotherName: [LookAlike] = [
        LookAlike("3 tbsp green sauce", after: [("Salsa verde", [
            "1 bunch parsley", "2 tbsp capers", "6 anchovies", "100 ml olive oil"
        ])]),
        LookAlike("100 ml brown butter", after: [("Beurre noisette", ["250 g butter"])]),
        LookAlike("the reserved poaching liquid", after: [("Poached chicken", [
            "1 chicken", "1 thumb ginger", "4 spring onions", "2 litres water"
        ])])
    ]

    /// A liquid that is a part of its own, named by the line's own words.
    private static let liquidsThatAreParts: [LookAlike] = [
        LookAlike("600 ml poaching liquid", after: [("Poaching liquid", ["1 l water", "1 star anise", "2 bay leaves"])], uses: "Poaching liquid"),
        LookAlike("100 ml pickling liquid", after: [("For the pickling liquid", ["200 ml vinegar", "200 ml water", "50 g sugar"])], uses: "For the pickling liquid"),
        LookAlike("all of the tomato water", after: [("Tomato water", ["1 kg tomatoes", "1 tsp salt"])], uses: "Tomato water"),
        LookAlike("250 ml of the reserved liquid", after: [("Braising liquid", ["1 l stock", "100 ml soy sauce"])], uses: "Braising liquid")
    ]
    /// What a dish was cooked in: water and liquid of the pot, whatever was in it.
    private static let liquidsOfThePot: [LookAlike] = [
        LookAlike("1 cup pasta water", after: [("Pasta", ["400 g spaghetti", "2 l water", "1 tbsp salt"])]),
        LookAlike("200 ml of the cooking water", after: [("Chickpeas", ["200 g chickpeas", "1 l water"])]),
        LookAlike("the reserved poaching liquid", after: [("Poached chicken", ["1 chicken", "2 litres water"])]),
        LookAlike("100 ml water", after: [("Tomato water", ["1 kg tomatoes", "1 tsp salt"])]),
        LookAlike("1/2 cup reserved bean liquid", after: [("Beans", ["2 cans beans", "1 cup water"])])
    ]

    @Test func aLiquidLinksOnlyToThePartItsOwnWordsName() {
        for probe in Self.liquidsThatAreParts {
            let found = Self.proposed(probe)
            #expect(found.title == probe.uses, "\(probe.line) links to \(found.title ?? "nothing")")
        }
        for probe in Self.liquidsOfThePot {
            #expect(Self.proposed(probe).link == nil, "\(probe.line) is the pot's")
        }
    }

    @Test func lookAlikeLinesThatUseAnEarlierPartLinkToIt() {
        #expect(Self.linesThatUseAPart.count == 14)
        for probe in Self.linesThatUseAPart {
            let found = Self.proposed(probe)
            #expect(found.link?.isOn == true, "\(probe.line) uses \(probe.uses ?? "a part")")
            #expect(found.title == probe.uses, "\(probe.line) links to the part it names")
        }
    }

    @Test func lookAlikeShopIngredientsNeverLink() {
        #expect(Self.shopIngredients.count == 13)
        for probe in Self.shopIngredients {
            #expect(Self.proposed(probe).link == nil, "\(probe.line) is a plain ingredient")
        }
    }

    @Test func theSameThingUnderAnotherNameIsNotMatchedByWords() {
        // Expected, not a gap to close here: only the on-device model could match these.
        #expect(Self.sameThingUnderAnotherName.count == 3)
        for probe in Self.sameThingUnderAnotherName {
            #expect(Self.proposed(probe).link == nil, "\(probe.line) shares no telling word with its part")
        }
    }

    @Test func shortFormsAndSpellingVariantsAreTheSameWord() throws {
        let mayonnaise = Self.part(0, "Roast garlic mayonnaise", ["1 head garlic", "2 egg yolks", "250 ml sunflower oil"])
        let mayo = try #require(Self.link("150ml garlic mayo", after: [mayonnaise]))
        #expect(mayo.partID == 0 && mayo.isSure, "mayo is mayonnaise: every word the line says is in the title")

        let marinade = Self.part(0, "Yoghurt marinade", ["200 g yoghurt", "2 tbsp garam masala"])
        #expect(Self.link("the yogurt marinade", after: [marinade])?.partID == 0)
        // Plain yogurt, in either spelling, is the raw ingredient the part itself uses.
        #expect(Self.link("100 g yogurt", after: [marinade]) == nil)

        let chilliOil = Self.part(0, "Chilli oil", ["30 g chilli flakes", "250 ml sunflower oil"])
        for line in ["2 tbsp chili oil", "2 tbsp chile oil", "2 tbsp chilli oil"] {
            let link = try #require(Self.link(line, after: [chilliOil]), "\(line) names the chilli oil")
            #expect(link.partID == 0 && link.isSure)
        }
        // Plurals fold first: the "chiles" the sauce is made with are the line's "chilli".
        let hotSauce = Self.part(0, "Hot sauce", ["6 green chiles", "1 onion", "100 ml vinegar"])
        let viaIngredient = try #require(Self.link("2 tbsp chilli sauce", after: [hotSauce]))
        #expect(viaIngredient.partID == 0 && !viaIngredient.isSure)

        let stock = Self.part(0, "Vegetable stock", ["2 carrots", "1 onion", "2 litres water"])
        #expect(Self.link("500 ml veg stock", after: [stock])?.partID == 0)
        let barbecue = Self.part(0, "Barbecue sauce", ["200 g ketchup", "2 tbsp brown sugar"])
        #expect(Self.link("4 tbsp bbq sauce", after: [barbecue])?.partID == 0)
        // A short form is only its own word: it does not make a generic noun link.
        #expect(Self.link("2 tbsp mayo", after: [stock, barbecue]) == nil)
        #expect(Self.link("4 tbsp soy sauce", after: [barbecue]) == nil)
    }

    @Test func aBatchWordIsACueAndThenASharedGenericNounIsEnough() throws {
        let dough = Self.part(0, "48-hour dough", ["500 g bread flour", "325 ml water", "10 g salt", "2 g yeast"])
        let batch = try #require(Self.link("1 batch pizza dough", after: [dough]))
        #expect(batch.partID == 0 && batch.isOn)
        #expect(!batch.isSure, "only the generic head noun is shared: proposed, to confirm")
        for line in ["2 batches pizza dough", "1 quantity pizza dough","1 portion of the dough", "1 recipe pizza dough"] {
            let link = try #require(Self.link(line, after: [dough]), "\(line) is worded as a batch")
            #expect(link.partID == 0 && !link.isSure)
        }
        let crust = Self.part(0, "All-butter crust", ["250 g plain flour", "200 g cold butter"])
        #expect(Self.link("1 recipe pie crust", after: [crust])?.isSure == false)

        // A batch of a part the line names in full is sure: the batch word is not part of the food.
        let pastry = Self.part(0, "Sweet shortcrust pastry", ["250 g plain flour", "125 g butter", "1 egg"])
        #expect(Self.link("1 quantity shortcrust pastry", after: [pastry])?.isSure == true)

        // Without the cue the generic noun alone still never links, and a batch of something else
        // is not the part.
        #expect(Self.link("250 g pizza dough", after: [dough]) == nil)
        #expect(Self.link("1 batch tomato sauce", after: [dough]) == nil)
        let chilliOil = Self.part(0, "Chilli oil", ["30 g chilli flakes", "250 ml sunflower oil"])
        #expect(Self.link("2 tbsp olive oil", after: [chilliOil]) == nil)
        // Only the amount's wording is the cue: a batch word later in the line is not.
        let onions = Self.part(0, "Quick pickled red onions", ["2 red onions", "150 ml cider vinegar"])
        #expect(Self.link("2 onions, cut into portions", after: [onions]) == nil)
    }

    // MARK: - Text with part headings (pick 7B)

    private static let tacoCaption = """
    Crispy cod tacos
    Serves 4
    A quick Friday dinner.

    For the lime slaw:
    1/4 red cabbage, shredded
    2 tbsp mayonnaise
    1 lime, juiced

    For the tacos:
    400 g cod fillet
    100 g plain flour
    8 small tortillas
    1 cup lime slaw

    Method:
    1. Toss the cabbage with the mayonnaise and lime.
    2. Flour and fry the cod.
    3. Pile everything into the tortillas.
    """

    @Test func aCaptionWithPartHeadingsSplitsIntoBlocks() throws {
        let blocks = try #require(RecipePartsReader.blocks(fromText: Self.tacoCaption, languages: Self.english))
        #expect(blocks.map(\.heading) == [nil, "Lime slaw", "Tacos", nil])
        #expect(blocks.map(\.isDishText) == [true, false, false, true])
        #expect(blocks[0].lines == ["Crispy cod tacos", "Serves 4", "A quick Friday dinner."])
        #expect(blocks[1].lines == ["1/4 red cabbage, shredded", "2 tbsp mayonnaise", "1 lime, juiced"])
        #expect(blocks[3].lines.first == "Method:" && blocks[3].lines.count == 4)
        let noPictures = blocks.allSatisfy { $0.pictureIndex == nil }
        #expect(noPictures)
    }

    @Test func aCaptionReadsIntoALinkedSubRecipeAndTheDishWithItsSharedSteps() async throws {
        let blocks = try #require(RecipePartsReader.blocks(fromText: Self.tacoCaption, languages: Self.english))
        let reading = await Self.read(blocks)
        #expect(reading.parts.map(\.title) == ["Lime slaw", "Tacos"])
        #expect(reading.dishTitle == "Crispy cod tacos" && reading.dishServings == 4)
        #expect(reading.dishNotes == "A quick Friday dinner.")
        #expect(reading.dishSteps == [
            "Toss the cabbage with the mayonnaise and lime.", "Flour and fry the cod.",
            "Pile everything into the tortillas."
        ])
        #expect(reading.links.count == 1 && reading.links[0].partID == 0 && reading.links[0].isSure)
        #expect(reading.dishName == "Crispy cod tacos" && reading.servings == 4)

        let plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.draft.name) == ["Lime slaw", "Crispy cod tacos"])
        let slaw = try #require(plan.subRecipes.first)
        #expect(slaw.makes == RecipeYield(quantity: 1, unit: "cup"), "the dish uses more than its measured parts: the whole batch")
        let dish = try #require(plan.dish)
        #expect(dish.draft.servings == 4 && dish.draft.notes == "A quick Friday dinner.")
        #expect(dish.draft.ingredients.count == 4 && dish.draft.steps.count == 3)
        #expect(dish.uses == [PlannedRecipeUse(ingredientIndex: 3, recipeID: 0, lineID: reading.links[0].lineID)])
    }

    @Test func stepsUnderARepeatedPartHeadingGoToThatPart() async throws {
        let caption = """
        Weeknight ramen
        For the tare:
        60 ml soy sauce
        1 tbsp mirin
        For the bowls:
        2 nests ramen noodles
        30 ml of the tare
        Method
        For the tare:
        Simmer the soy and mirin for a minute.
        For the bowls:
        Cook the noodles, then season with the tare.
        To serve:
        Top with sliced spring onion.
        """
        let blocks = try #require(RecipePartsReader.blocks(fromText: caption, languages: Self.english))
        #expect(blocks.map(\.heading) == [nil, "Tare", "Bowls", nil])
        let reading = await Self.read(blocks)
        #expect(reading.parts.map(\.steps) == [
            ["Simmer the soy and mirin for a minute."], ["Cook the noodles, then season with the tare."]
        ])
        #expect(reading.dishSteps == ["To serve: Top with sliced spring onion."])
        #expect(reading.links.map(\.partID) == [0] && reading.links[0].isSure)

        let plan = reading.plan()
        Self.expectValid(plan)
        let tare = try #require(plan.recipe(0))
        #expect(tare.makes == RecipeYield(quantity: 75, unit: "ml"), "60 ml and a tablespoon, in its own unit, to a whole millilitre")
        #expect(plan.dish?.uses.first?.amount == RecipeYield(quantity: 30, unit: "ml"))
        #expect(plan.dish?.draft.name == "Weeknight ramen")
        #expect(plan.dish?.draft.steps == ["Cook the noodles, then season with the tare.", "To serve: Top with sliced spring onion."])
    }

    @Test func eachPartsOwnMethodStaysWithItAndTheLastIsTheDishs() async throws {
        let caption = """
        Lemon tart
        For the pastry:
        200 g plain flour
        100 g cold butter
        Method:
        Rub the butter into the flour and chill.
        For the filling:
        4 lemons
        3 eggs
        Method:
        Whisk and pour into the pastry case, then bake.
        """
        let blocks = try #require(RecipePartsReader.blocks(fromText: caption, languages: Self.english))
        #expect(blocks.map(\.heading) == [nil, "Pastry", "Filling", nil])
        let reading = await Self.read(blocks)
        #expect(reading.parts[0].steps == ["Rub the butter into the flour and chill."])
        #expect(reading.dishSteps == ["Whisk and pour into the pastry case, then bake."])
        #expect(reading.links.isEmpty, "nothing uses the pastry by name: both parts are the dish")
        let plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.count == 1 && plan.subRecipes.isEmpty)
        #expect(plan.dish?.draft.name == "Lemon tart" && plan.dish?.draft.ingredients.count == 4)
        #expect(plan.dish?.draft.steps == [
            "Rub the butter into the flour and chill.", "Whisk and pour into the pastry case, then bake."
        ])
    }

    @Test func textWithoutTwoPartsThatHoldIngredientsIsOneRecipe() {
        let plain = "Pancakes\nIngredients:\n2 cups flour\n2 eggs\nMethod:\nWhisk and fry."
        #expect(RecipePartsReader.blocks(fromText: plain, languages: Self.english) == nil,
                "section headings are not part headings")
        let onePart = "Soup\nFor the stock:\n1 l water\n2 carrots\nSimmer for an hour."
        #expect(RecipePartsReader.blocks(fromText: onePart, languages: Self.english) == nil)
        let noIngredients = "Sauce:\n200 ml cream\nTo serve:\nplenty of bread\nNotes:\nKeeps a week."
        #expect(RecipePartsReader.blocks(fromText: noIngredients, languages: Self.english) == nil,
                "a heading with no ingredient line under it is not a second part")
        #expect(RecipePartsReader.blocks(fromText: "", languages: Self.english) == nil)
    }

    @Test func aPartHeadingIsToldFromOtherLines() {
        func title(_ line: String) -> String? {
            RecipePartsReader.partHeadingTitle(line, kind: RecipeLineKind(line, languages: Self.english))
        }
        #expect(title("For the sauce:") == "Sauce")
        #expect(title("Sauce:") == "Sauce")
        #expect(title("Tempura batter:") == "Tempura batter")
        #expect(title("FOR THE GLAZE") == "GLAZE")
        #expect(title("- For the crumb:") == "Crumb")
        for line in ["Ingredients:", "Method:", "Instructions", "Notes:", "Tips:", "Serves 4", "Makes: 500 ml",
                     "2 tbsp oil:", "Whisk it all together.", "Tempura batter"] {
            #expect(title(line) == nil, "\(line) is not a part heading")
        }
    }

    @Test func aMakesLineIsAnAmountAndNeverServings() {
        func kind(_ line: String) -> RecipeLineKind { RecipeLineKind(line, languages: Self.english) }
        #expect(kind("Makes about 1 litre") == .makes(RecipeYield(quantity: 1, unit: "l")))
        #expect(kind("Makes 500ml") == .makes(RecipeYield(quantity: 500, unit: "ml")))
        #expect(kind("Yields approx. 2 cups") == .makes(RecipeYield(quantity: 2, unit: "cup")))
        #expect(kind("Makes 12 cookies") == .servings(12))
        #expect(kind("Serves 6") == .servings(6))
        #expect(kind("Makes 9000 ml") == .makes(nil), "out of range: read as a Makes line, proposed as nothing")
        #expect(kind("Strain through a cloth") == .step && kind("Garnish") == .phrase && kind("Rye crisps") == .phrase)
    }

    // MARK: - Misreads from one shared caption (owner's import, 2026-12-01)

    /// "drizzle of olive oil" is an ingredient with no amount. "Drizzle" is also a verb a step opens
    /// with, so the line read as a step, and every ingredient under it was filed as a step too.
    @Test func aMeasureThatIsAlsoACookingVerbIsAnIngredientWhenOfFollowsIt() async {
        func kind(_ line: String) -> RecipeLineKind { RecipeLineKind(line, languages: Self.english) }
        for line in ["drizzle of sesame oil", "Squeeze of lime juice", "sprinkle of flaky salt", "- pat of butter"] {
            #expect(kind(line) == .phrase, "\(line) names a food")
        }
        for line in ["Drizzle the oil over the rice", "Squeeze over the lime", "Sprinkle with flaky salt",
                     "Drizzle of oil goes on last, then serve.", "Pat the fish dry"] {
            #expect(kind(line) == .step, "\(line) is still a step")
        }

        let reading = await Self.read([RecipeTextBlock(lines: [
            "2 cups cooked rice",
            "drizzle of sesame oil",
            "1 tbsp sesame seeds",
            "Toss everything together while the rice is still warm."
        ], pictureIndex: 0, heading: "Sesame rice")])
        let part = reading.parts.first
        #expect(part?.lines.map(\.line.original) == ["2 cups cooked rice", "drizzle of sesame oil", "1 tbsp sesame seeds"])
        #expect(part?.steps == ["Toss everything together while the rice is still warm."])
    }

    private static let longNameCaption = """
    The crispiest sheet pan gnocchi with burst tomatoes and whipped feta
    Serves 4
    Ready in half an hour.
    For the whipped feta:
    200 g feta
    3 tbsp greek yogurt
    For the gnocchi:
    500 g potato gnocchi
    300 g cherry tomatoes
    Method:
    1. Blend the feta with the yogurt.
    2. Roast the gnocchi with the tomatoes.
    """

    /// The one-recipe reader takes a text's first line as the name whatever its length. On the parts
    /// path a first line of more than eight words was a note, and the dish took its last part's name.
    @Test func aCaptionsLongOpeningLineIsTheDishsNameAsInTheOneRecipeReader() async throws {
        let name = "The crispiest sheet pan gnocchi with burst tomatoes and whipped feta"
        let blocks = try #require(RecipePartsReader.blocks(fromText: Self.longNameCaption, languages: Self.english))
        let reading = await Self.read(blocks)
        #expect(reading.parts.map(\.title) == ["Whipped feta", "Gnocchi"])
        #expect(reading.dishTitle == name)
        #expect(reading.dishName == name && reading.servings == 4)
        #expect(reading.dishNotes == "Ready in half an hour.", "the long line is the name, not a note")
        #expect(reading.plan().dish?.draft.name == name)

        // The same opening with no part headings: the one-recipe reader's name.
        let plain = "\(name)\nServes 4\n200 g feta\n500 g potato gnocchi\nRoast everything together."
        #expect(PastedRecipeReader.readLineByLine(plain, languages: Self.english)?.name == name)
    }

    /// Only a text's opening lines: a picture's long first line, a numbered step and the steps after a
    /// steps heading are never a name.
    @Test func aLongFirstLineIsANameOnlyInATextsOpening() {
        func outline(_ block: RecipeTextBlock) -> RecipeBlockOutline { RecipeBlockOutline(block: block, languages: Self.english) }
        let long = "Blitz the herbs with the oil on full speed for four minutes"
        #expect(outline(RecipeTextBlock(lines: [long, "Strain through a cloth"], pictureIndex: 3)).title == nil)
        #expect(outline(RecipeTextBlock(lines: [long, "Strain through a cloth"], isDishText: true)).title == long)
        #expect(outline(RecipeTextBlock(lines: ["Serves 6", "- \(long):", "A note."], isDishText: true)).title == long)
        #expect(outline(RecipeTextBlock(lines: ["1. \(long)", "Strain through a cloth"], isDishText: true)).title == nil)
        #expect(outline(RecipeTextBlock(lines: ["Method:", long], isDishText: true)).title == nil)
        #expect(outline(RecipeTextBlock(lines: ["200 g dill", long], isDishText: true)).title == nil)
        let short = outline(RecipeTextBlock(lines: ["For the love of gnocchi", long], isDishText: true))
        #expect(short.title == "Love of gnocchi", "a short opening line reads as it did")
    }

    // MARK: - The parts screen's edits keep the plan valid

    @Test func turningALinkOffSendsThePartBackToTheDish() async throws {
        var reading = await Self.read(Self.carousel)
        let oilLine = try #require(reading.links.first { $0.partID == 2 })
        reading.setLink(on: false, line: oilLine.lineID)
        #expect(reading.role(of: 2) == .dish, "nothing uses the herb oil now")
        let plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.id) == [1, RecipeLinkPlan.dishID])
        #expect(plan.dish?.partIDs == [0, 2, 3, 4] && plan.dish?.draft.ingredients.count == 11)
        #expect(plan.dish?.uses.map(\.recipeID) == [1], "the dill oil line is an ordinary line again")
        reading.setLink(on: true, line: oilLine.lineID)
        #expect(reading.plan().recipes.map(\.id) == [1, 2, RecipeLinkPlan.dishID])
    }

    @Test func aPartMadeItsOwnRecipeWithNoLineGetsAWholeBatchRowInTheDish() async throws {
        var reading = await Self.read(Self.carousel)
        let oilLine = try #require(reading.links.first { $0.partID == 2 })
        reading.pointLink(line: oilLine.lineID, at: nil)
        reading.setRole(.ownRecipe, part: 2)
        reading.setRole(.ownRecipe, part: 4)
        let plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.id) == [1, 2, 4, RecipeLinkPlan.dishID])
        let dish = try #require(plan.dish)
        #expect(dish.draft.ingredients.count == 7, "five lines of its own and a row for each unused sub-recipe")
        #expect(dish.draft.ingredients.suffix(2).map(\.original) == ["Herb oil", "To finish"])
        let added = dish.uses.filter { $0.lineID == nil }
        #expect(added.map(\.recipeID) == [2, 4] && added.map(\.ingredientIndex) == [5, 6])
        let allWhole = added.allSatisfy(\.usesWholeBatch)
        #expect(allWhole)
        #expect(plan.recipe(2)?.makes == RecipeYield(quantity: 1, unit: "l"), "its stated Makes still stands")
        #expect(plan.recipe(4)?.makes == nil, "nothing to sum and no unit to sum in")
    }

    @Test func switchingAPartToTheDishOrLeavingItOutMakesItsLinksInert() async throws {
        var reading = await Self.read(Self.carousel)
        reading.setRole(.dish, part: 1)
        var plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.id) == [2, RecipeLinkPlan.dishID])
        #expect(plan.dish?.partIDs == [0, 1, 3, 4] && plan.dish?.uses.map(\.recipeID) == [2])

        reading.setRole(.ownRecipe, part: 1)
        reading.setLeftOut(true, part: 1)
        plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.id) == [2, RecipeLinkPlan.dishID])
        #expect(plan.dish?.draft.ingredients.count == 8, "the sauce line stays, as an ordinary line")

        // Leaving out the part that USES the oil leaves the oil with no user: back to the dish.
        reading.setLeftOut(true, part: 3)
        #expect(reading.role(of: 2) == .dish)
        plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.id) == [RecipeLinkPlan.dishID] && plan.dish?.partIDs == [0, 2, 4])
        #expect(plan.dish?.draft.servings == 1, "the servings left with the part that stated them")
    }

    @Test func joiningAPartWithTheOneAboveMovesItsLinesAndLinks() async throws {
        var reading = await Self.read(Self.carousel)
        #expect(!reading.canJoinWithPartAbove(0) && reading.canJoinWithPartAbove(2))
        reading.joinWithPartAbove(0)
        #expect(reading.parts.count == 5, "the first part has nothing above it")
        reading.joinWithPartAbove(2)
        #expect(reading.parts.map(\.id) == [0, 1, 3, 4])
        let joined = try #require(reading.part(1))
        #expect(joined.title == "Horseradish & lime buttermilk" && joined.lines.count == 6)
        #expect(joined.pictureIndexes == [1, 2, 3] && joined.statedMakes == RecipeYield(quantity: 1, unit: "l"))
        #expect(reading.links.map(\.partID) == [1, 1], "the oil's link follows it into the joined part")
        let plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.id) == [1, RecipeLinkPlan.dishID])
        #expect(plan.dish?.uses.map(\.amount) == [RecipeYield(quantity: 0.45, unit: "l"), RecipeYield(quantity: 0.09, unit: "l")])

        // Joining the user into the part it uses drops the links between them: a part cannot use itself.
        reading.joinWithPartAbove(3)
        #expect(reading.parts.map(\.id) == [0, 1, 4] && reading.links.isEmpty)
        #expect(reading.part(1)?.servings == 6)
        let merged = reading.plan()
        Self.expectValid(merged)
        #expect(merged.recipes.count == 1 && merged.dish?.draft.ingredients.count == 14)
    }

    @Test func pointingALinkAtAnotherPartMakesThatPartItsOwnRecipe() async throws {
        var reading = await Self.read(Self.carousel)
        let oilLine = try #require(reading.links.first { $0.partID == 2 })
        #expect(reading.linkChoices(forLine: oilLine.lineID).map(\.id) == [0, 1, 2, 4])
        reading.setRole(.dish, part: 4)
        reading.pointLink(line: oilLine.lineID, at: 4)
        #expect(reading.link(forLine: oilLine.lineID) == RecipePartLink(lineID: oilLine.lineID, partID: 4, isSure: true))
        #expect(reading.role(of: 4) == .ownRecipe && reading.role(of: 2) == .dish)
        Self.expectValid(reading.plan())
        #expect(reading.plan().recipes.map(\.id) == [1, 4, RecipeLinkPlan.dishID])

        // A line that had no link gets one; a part it may not use changes nothing.
        let capers = try #require(reading.parts[0].lines.first { $0.line.food == "capers" })
        reading.pointLink(line: capers.id, at: 0)
        #expect(reading.link(forLine: capers.id) == nil, "a line cannot use its own part")
        reading.pointLink(line: capers.id, at: 99)
        #expect(reading.link(forLine: capers.id) == nil)
        reading.pointLink(line: capers.id, at: 1)
        #expect(reading.link(forLine: capers.id)?.partID == 1)
        Self.expectValid(reading.plan())
    }

    @Test func aLoopOrAChainTooDeepIsPassedOverNotPlanned() async throws {
        var reading = await Self.read(Self.carousel)
        // The buttermilk now "uses" the part that uses it, and that part becomes its own recipe.
        let buttermilk = try #require(reading.parts[1].lines.first)
        reading.pointLink(line: buttermilk.id, at: 3)
        #expect(reading.role(of: 3) == .ownRecipe)
        let plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.id) == [2, 3, 1, RecipeLinkPlan.dishID], "what is used comes before what uses it")
        #expect(plan.recipe(1)?.uses.map(\.recipeID) == [3])
        #expect(plan.recipe(3)?.uses.isEmpty == true, "its links back would close the loop or nest four deep")
        let dishRows = try #require(plan.dish?.uses)
        let allAdded = dishRows.allSatisfy { $0.lineID == nil }
        #expect(dishRows.map(\.recipeID) == [1, 2] && allAdded)

        // Three sub-recipes in a chain would be four levels with the dish: the third link is passed over.
        var chain = RecipePartsReading(parts: [
            Self.part(0, "Stock", ["1 l water"]),
            Self.part(1, "Glaze", ["200 ml stock"]),
            Self.part(2, "Sauce", ["50 ml glaze"]),
            Self.part(3, "Plate", ["30 ml sauce", "1 steak"])
        ])
        chain.pointLink(line: 100, at: 0)
        chain.pointLink(line: 200, at: 1)
        chain.pointLink(line: 300, at: 2)
        let deep = chain.plan()
        Self.expectValid(deep)
        #expect(deep.recipe(1)?.uses.map(\.recipeID) == [0])
        #expect(deep.recipe(2)?.uses.isEmpty == true, "stock → glaze → sauce → plate is one level too many")
        #expect(deep.dish?.uses.map(\.recipeID) == [2, 1], "the sauce by its line, the glaze by a whole-batch row")
    }

    @Test func whateverIsSwitchedThereIsOneDishAndAnEmptyReadingPlansNothing() async {
        var reading = await Self.read(Self.carousel)
        for part in reading.parts { reading.setRole(.ownRecipe, part: part.id) }
        var plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.dish?.partIDs == [4], "every part its own recipe: the last one is the dish")
        #expect(plan.subRecipes.map(\.id).sorted() == [0, 1, 2, 3])

        for part in reading.parts { reading.setLeftOut(true, part: part.id) }
        plan = reading.plan()
        #expect(plan.recipes.isEmpty && plan.dish == nil)
        reading.setLeftOut(false, part: 2)
        plan = reading.plan()
        Self.expectValid(plan)
        #expect(plan.recipes.map(\.isDish) == [true] && plan.dish?.draft.name == "Herb oil")
    }

    @Test func renamingAPartNamesItsRecipeAndAnEmptyNameClearsIt() async {
        var reading = await Self.read(Self.carousel)
        reading.renamePart(2, to: "  Dill oil  ")
        #expect(reading.part(2)?.title == "Dill oil")
        #expect(reading.plan().recipe(2)?.draft.name == "Dill oil")
        reading.renamePart(0, to: "   ")
        #expect(reading.part(0)?.title == nil)
        #expect(reading.dishName == "To dress", "the first dish part that has a title")
        #expect(reading.plan().dish?.draft.name == "To dress")
        reading.renamePart(99, to: "Nothing")
        reading.setRole(.dish, part: 99)
        reading.setLeftOut(true, part: 99)
        reading.setLink(on: false, line: 9_999)
        reading.joinWithPartAbove(99)
        #expect(reading.parts.count == 5, "an edit that names no part changes nothing")
    }

    // MARK: - Makes

    @Test func aSubRecipeUsedBySpoonfulsMakesItsOwnMillilitres() async throws {
        // The owner's simulator check, 2026-11-30: the oil is written in millilitres and the dish
        // takes two tablespoons of it. Makes was proposed as "16.91 Tablespoons".
        let caption = """
        Chilli noodle bowls
        For the chilli oil:
        250 ml sunflower oil
        30 g chilli flakes
        2 cloves garlic
        For the bowls:
        200 g noodles
        2 tbsp chilli oil
        """
        let blocks = try #require(RecipePartsReader.blocks(fromText: caption, languages: Self.english))
        let plan = await Self.read(blocks).plan()
        Self.expectValid(plan)
        let oil = try #require(plan.subRecipes.first)
        #expect(oil.draft.name == "Chilli oil")
        #expect(oil.makes == RecipeYield(quantity: 250, unit: "ml"), "its own unit and a whole figure")
        let use = try #require(plan.dish?.uses.first)
        #expect(use.amount == RecipeYield(quantity: 29.5736, unit: "ml"), "two tablespoons, in the unit of Makes")
        // The dish row is the same share whatever unit Makes is in: 2 tbsp of 250 ml.
        let share = 2 * 14.7868 / 250
        #expect(abs(use.servings(ofBatchServings: 1, makes: oil.makes) - share) < 0.000_001)
        #expect(abs(use.servings(ofBatchServings: 4, makes: oil.makes) - 4 * share) < 0.000_001)
        let inTablespoons = RecipeYield(quantity: 16.91, unit: "tbsp")
        #expect(abs(use.servings(ofBatchServings: 1, makes: inTablespoons) - share) < 0.000_1, "a Makes the person retyped in spoonfuls")
        #expect(use.servings(ofBatchServings: 3, makes: RecipeYield(quantity: 240, unit: "g")) == 3, "a Makes of another kind: the whole batch")
    }

    @Test func makesIsWhatThePartStatesElseItsIngredientsInItsOwnUnit() {
        func line(_ text: String) -> PastedIngredientLine { SharedRecipePageReader.ingredientLine(text, languages: Self.english) }
        func user(_ id: Int, _ text: String) -> RecipeMakesProposer.UsingLine { .init(lineID: id, line: line(text)) }
        let brine = [line("1 l water"), line("2 cups vinegar"), line("60 g salt"), line("2 bay leaves")]

        // Summed in its own unit, same kind as the using line only (the salt is a mass, the leaves a
        // count): the litre carries more of the sum than the cups, and the sum is a tidy figure.
        let partly = RecipeMakesProposer.proposal(stated: nil, ingredients: brine, users: [user(1, "250 ml pickling brine")])
        #expect(partly.makes == RecipeYield(quantity: 1.47, unit: "l"))
        #expect(partly.amounts == [1: RecipeYield(quantity: 0.25, unit: "l")])
        #expect(RecipeMakesProposer.ownMeasure(of: brine, like: .teaspoon)?.unit == .liter)
        #expect(RecipeMakesProposer.ownMeasure(of: brine, like: .pound)?.unit == .gram)
        #expect(RecipeMakesProposer.ownMeasure(of: [line("2 bay leaves")], like: .gram) == nil)
        // Written in two units: the one that carries more of the sum, the first written on a tie.
        let stock = [line("100 ml cream"), line("1 cup stock"), line("50 ml wine")]
        let ownCups = RecipeMakesProposer.ownMeasure(of: stock, like: .milliliter)
        #expect(ownCups?.unit == .cup)
        let tied = RecipeMakesProposer.ownMeasure(of: [line("1 kg flour"), line("1000 g sugar")], like: .gram)
        #expect(tied?.unit == .kilogram && tied?.sum == 2)

        // A line in spoonfuls takes its share of a sub-recipe written in millilitres.
        let oil = [line("250 ml sunflower oil"), line("30 g chilli flakes"), line("2 cloves garlic")]
        let spooned = RecipeMakesProposer.proposal(stated: nil, ingredients: oil, users: [user(1, "2 tbsp chilli oil")])
        #expect(spooned.makes == RecipeYield(quantity: 250, unit: "ml"))
        #expect(spooned.amounts == [1: RecipeYield(quantity: 29.5736, unit: "ml")])
        // About all of it, in spoonfuls: the whole batch, and Makes is the amount the line states.
        let allSpooned = RecipeMakesProposer.proposal(stated: nil, ingredients: oil, users: [user(1, "16 tbsp chilli oil")])
        #expect(allSpooned.makes == RecipeYield(quantity: 16, unit: "tbsp") && allSpooned.amounts.isEmpty)

        // A mass line sums the masses.
        let byWeight = RecipeMakesProposer.proposal(stated: nil, ingredients: brine, users: [user(1, "20 g brine")])
        #expect(byWeight.makes == RecipeYield(quantity: 60, unit: "g") && byWeight.amounts[1]?.quantity == 20)

        // About all of it: the whole batch, and Makes is the amount used.
        let nearlyAll = RecipeMakesProposer.proposal(stated: nil, ingredients: brine, users: [user(1, "1.4 l brine")])
        #expect(nearlyAll.makes == RecipeYield(quantity: 1.4, unit: "l") && nearlyAll.amounts.isEmpty)

        // Two lines that together take it all keep their shares.
        let shared = RecipeMakesProposer.proposal(
            stated: nil, ingredients: brine, users: [user(1, "1 l brine"), user(2, "400 ml brine")])
        #expect(shared.makes == RecipeYield(quantity: 1.4, unit: "l"))
        #expect(shared.amounts == [1: RecipeYield(quantity: 1, unit: "l"), 2: RecipeYield(quantity: 0.4, unit: "l")])

        // Nothing of the line's kind to sum, or a line with no measure: no Makes, the whole batch.
        let dry = [line("60 g salt"), line("2 bay leaves")]
        #expect(RecipeMakesProposer.proposal(stated: nil, ingredients: dry, users: [user(1, "100 ml brine")]) == .init())
        #expect(RecipeMakesProposer.proposal(stated: nil, ingredients: brine, users: [user(1, "2 jars brine")]) == .init())
        #expect(RecipeMakesProposer.proposal(stated: nil, ingredients: brine, users: []) == .init())

        // The stated amount wins over the sum; a line of another kind uses the whole batch.
        let stated = RecipeYield(quantity: 1, unit: "l")
        let withStated = RecipeMakesProposer.proposal(
            stated: stated, ingredients: brine, users: [user(1, "250 ml brine"), user(2, "30 g brine")])
        #expect(withStated.makes == stated && withStated.amounts == [1: RecipeYield(quantity: 0.25, unit: "l")])
        let allOfStated = RecipeMakesProposer.proposal(stated: stated, ingredients: brine, users: [user(1, "950 ml brine")])
        #expect(allOfStated.makes == stated && allOfStated.amounts.isEmpty)
    }

    // MARK: - What a valid plan is

    /// A plan the app can save in order: one dish, last; every row that is another recipe points at a
    /// recipe saved before it, at a row that exists, never at itself; no chain deeper than recipes nest.
    private static func expectValid(_ plan: RecipeLinkPlan, sourceLocation: SourceLocation = #_sourceLocation) {
        guard !plan.recipes.isEmpty else { return }
        #expect(plan.recipes.filter(\.isDish).count == 1, sourceLocation: sourceLocation)
        #expect(plan.recipes.last?.isDish == true, sourceLocation: sourceLocation)
        #expect(plan.recipes.last?.id == RecipeLinkPlan.dishID, sourceLocation: sourceLocation)
        #expect(Set(plan.recipes.map(\.id)).count == plan.recipes.count, sourceLocation: sourceLocation)
        var saved: Set<Int> = []
        var depth: [Int: Int] = [:]
        for recipe in plan.recipes {
            var deepest = 0
            for use in recipe.uses {
                #expect(saved.contains(use.recipeID), "\(recipe.id) uses \(use.recipeID) before it is saved", sourceLocation: sourceLocation)
                #expect(recipe.draft.ingredients.indices.contains(use.ingredientIndex), sourceLocation: sourceLocation)
                deepest = max(deepest, depth[use.recipeID] ?? 0)
            }
            #expect(Set(recipe.uses.map(\.ingredientIndex)).count == recipe.uses.count, sourceLocation: sourceLocation)
            depth[recipe.id] = deepest + 1
            saved.insert(recipe.id)
            if recipe.isDish {
                #expect(recipe.makes == nil, sourceLocation: sourceLocation)
            } else {
                #expect(!recipe.draft.ingredients.isEmpty, "a sub-recipe needs an ingredient", sourceLocation: sourceLocation)
            }
        }
        let deepestChain = depth.values.max() ?? 0
        #expect(deepestChain <= RecipeNestingLimits.maxDepth, sourceLocation: sourceLocation)
        // Every sub-recipe is used by something saved after it.
        let used = Set(plan.recipes.flatMap { $0.uses.map(\.recipeID) })
        let unused = plan.subRecipes.filter { !used.contains($0.id) }
        #expect(unused.isEmpty, "every sub-recipe has a row somewhere", sourceLocation: sourceLocation)
    }
}
