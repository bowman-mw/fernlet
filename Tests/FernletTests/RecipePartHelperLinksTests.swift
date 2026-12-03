// RecipePartHelperLinksTests.swift
// FernletTests
//
// A recipe in several pictures, the quiet helper match (owner-approved 2026-11-30): when AI is on,
// one on-device call is asked which earlier part each line the rules left unlinked uses, and code
// checks every answer before it becomes an unsure link.
//
// The model is never run here. Its call sits behind a seam (`RecipePartHelperLinks.Ask`), and these
// tests feed a stand-in answer with AI "on" through a gate that dispatches: a stand-in that answers
// right, one that answers wrongly in every way code must catch, one that throws, and a count of how
// often it is asked at all. What the real model answers is checked on the phone.
//
// Every recipe line is a look-alike written for these tests, never a creator's text.

import Foundation
import Testing
import AIContext
import FernletDomainModel
import FoodCatalog
@testable import AIProviders

@MainActor
struct RecipePartHelperLinksTests {
    /// A quota store that counts the calls charged, and can report a day already used up for its
    /// first few reads (the gate reads it once per dispatch), so a gate rests and then wakes.
    private final class ScriptedQuota: AICallQuotaStore, @unchecked Sendable {
        private let lock = NSLock()
        private var restingReads: Int
        private var charged = 0

        init(restingReads: Int = 0) { self.restingReads = restingReads }

        var chargedCalls: Int {
            lock.lock(); defer { lock.unlock() }
            return charged
        }

        func currentQuota() -> AICallQuota {
            lock.lock(); defer { lock.unlock() }
            let key = AICallQuota.dayKey(for: Date())
            guard restingReads > 0 else { return AICallQuota(dayKey: key, count: 0) }
            restingReads -= 1
            return AICallQuota(dayKey: key, count: AICallQuota.restingThreshold)
        }

        @discardableResult func recordCall() -> AICallQuota {
            lock.lock(); defer { lock.unlock() }
            charged += 1
            return AICallQuota()
        }

        func reset() {}
    }

    /// The model's stand-in: it records each question and answers from `answer`.
    @MainActor
    private final class StandIn {
        var questions: [RecipePartHelperQuestion] = []
        var answer: (RecipePartHelperQuestion) throws -> [RecipePartHelperAnswer]

        init(_ answer: @escaping (RecipePartHelperQuestion) throws -> [RecipePartHelperAnswer]) {
            self.answer = answer
        }

        var ask: RecipePartHelperLinks.Ask {
            { question, _ in
                self.questions.append(question)
                return try self.answer(question)
            }
        }
    }

    /// What a stand-in throws in place of a model failure.
    private struct ModelDown: Error {}

    private static let english = InputLanguages([.english])

    private static func gate(on: Bool, quota: ScriptedQuota = ScriptedQuota()) -> FernletAIGate {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: on)))
        return FernletAIGate(router: router, quotaStore: quota, intent: on ? .ready : .off)
    }

    private static func part(_ id: Int, _ title: String?, _ lines: [String]) -> RecipePart {
        RecipePart(id: id, title: title, lines: lines.enumerated().map { offset, text in
            RecipePartLine(id: id * 100 + offset, line: SharedRecipePageReader.ingredientLine(text, languages: english))
        })
    }

    /// A reading of `parts` with the rule links proposed, as the reader leaves it before the helper.
    private static func reading(_ parts: [RecipePart]) -> RecipePartsReading {
        RecipePartsReading(parts: parts, links: RecipePartsReader.proposedLinks(for: parts))
    }

    /// One answer in the question's own numbers: the line that reads `line` uses the part titled
    /// `title`. Nil when the question lists no such line or part.
    private static func answer(
        _ question: RecipePartHelperQuestion, _ line: String, uses title: String
    ) -> RecipePartHelperAnswer? {
        guard let asked = question.lines.first(where: { $0.text == line }),
              let part = question.parts.first(where: { $0.title == title }) else { return nil }
        return RecipePartHelperAnswer(line: asked.number, part: part.number)
    }

    private static func lineID(_ reading: RecipePartsReading, _ text: String, inPart partID: Int) -> Int? {
        reading.part(partID)?.lines.first { $0.line.original == text }?.id
    }

    private static func helperLinks(
        _ reading: RecipePartsReading, aiEnabled: Bool = true, gate: FernletAIGate? = nil, standIn: StandIn
    ) async -> [RecipePartLink] {
        await RecipePartHelperLinks.links(
            for: reading, aiEnabled: aiEnabled, gate: gate ?? Self.gate(on: true),
            promptLanguage: .english, ask: standIn.ask)
    }

    // MARK: - The same thing under another name

    /// The three look-alikes word matching cannot link (`RecipePartsReaderTests`), in one recipe.
    private static func hardCases() -> RecipePartsReading {
        reading([
            part(0, "Salsa verde", ["1 bunch parsley", "2 tbsp capers", "6 anchovies", "100 ml olive oil"]),
            part(1, "Beurre noisette", ["250 g butter"]),
            part(2, "Poached chicken", ["1 chicken", "1 thumb ginger", "4 spring onions", "2 litres water"]),
            part(3, "To serve", [
                "3 tbsp green sauce", "100 ml brown butter", "the reserved poaching liquid", "1 lemon, cut into wedges"
            ])
        ])
    }

    private static let hardAnswers: [(line: String, title: String)] = [
        ("3 tbsp green sauce", "Salsa verde"),
        ("100 ml brown butter", "Beurre noisette"),
        ("the reserved poaching liquid", "Poached chicken")
    ]

    @Test func aStandInThatAnswersRightLinksTheThreeHardCasesAsUnsure() async throws {
        var reading = Self.hardCases()
        #expect(reading.links.isEmpty, "the rules link none of these")
        let standIn = StandIn { question in
            // Every other line is a plain ingredient: 0.
            let named = Self.hardAnswers.compactMap { Self.answer(question, $0.line, uses: $0.title) }
            let plain = question.lines.filter { line in !named.contains { $0.line == line.number } }
            return named + plain.map { RecipePartHelperAnswer(line: $0.number, part: 0) }
        }
        let quota = ScriptedQuota()
        let links = await Self.helperLinks(reading, gate: Self.gate(on: true, quota: quota), standIn: standIn)

        #expect(standIn.questions.count == 1 && quota.chargedCalls == 1, "one call, charged once")
        #expect(links.count == 3)
        for (offset, expected) in Self.hardAnswers.enumerated() {
            let id = try #require(Self.lineID(reading, expected.line, inPart: 3))
            let link = try #require(links.first { $0.lineID == id })
            #expect(link.partID == offset, "\(expected.line) uses \(expected.title)")
            #expect(!link.isSure && link.isOn, "a helper match is proposed, on, for the person to confirm")
        }

        // The roles follow a helper link as they follow a rule link, and the plan stays valid.
        reading.links += links
        #expect(reading.parts.map { reading.role(of: $0.id) } == [.ownRecipe, .ownRecipe, .ownRecipe, .dish])
        let plan = reading.plan()
        #expect(plan.recipes.map(\.id) == [0, 1, 2, RecipeLinkPlan.dishID])
        #expect(plan.recipes.last?.isDish == true)
        let dishUses = Set(plan.recipes.last?.uses.map(\.recipeID) ?? [])
        #expect(dishUses == [0, 1, 2], "the dish has a row for each sub-recipe")
    }

    /// What the real helper did on every post it was tried on (2026-12-03): it tied plain ingredients to a part.
    /// A line that names a food of the catalog by itself loses such a link; one that names none keeps it.
    @Test func aStandInThatLinksPlainFoodsIsNotBelieved() async throws {
        let catalog = FoodCatalog.bundled()
        try #require(catalog.bundledCount > 100_000, "the shipped catalog must be loaded")
        var parts = Self.hardCases().parts
        parts[3] = Self.part(3, "To serve", parts[3].lines.map(\.line.original) + ["2 tbsp butter", "1 cucumber", "300 g pasta", "90 ml dill oil"])
        var reading = Self.reading(parts)
        let rules = reading.links
        let standIn = StandIn { question in
            let named = Self.hardAnswers.compactMap { Self.answer(question, $0.line, uses: $0.title) }
            let rest = question.lines.filter { line in !named.contains { $0.line == line.number } }
            return named + rest.map { RecipePartHelperAnswer(line: $0.number, part: 1) }
        }
        reading.links += await Self.helperLinks(reading, standIn: standIn)
        #expect(reading.links.count > rules.count + 4, "the stand-in links plain foods too")
        let kept = reading.droppingHelperLinks(onFoodsOf: catalog)
        let texts = kept.links.compactMap { link in parts[3].lines.first { $0.id == link.lineID }?.line.original }
        #expect(Set(texts) == Set(Self.hardAnswers.map(\.line) + ["90 ml dill oil"]), "\(texts)")
        #expect(kept.parts == reading.parts && rules.allSatisfy(kept.links.contains))
    }

    @Test func theQuestionListsEarlierPartsAndUnlinkedLinesByNumber() throws {
        let question = try #require(RecipePartHelperQuestion(reading: Self.reading([
            Self.part(0, "Salsa verde", ["30 g parsley", "100 ml olive oil"]),
            Self.part(1, "To serve", ["3 tbsp green sauce", "1 lemon"])
        ])))
        #expect(question.parts.map(\.title) == ["Salsa verde"], "the last part has no line after it to use it")
        #expect(question.prompt == """
            Recipes made earlier:
            1. Salsa verde (made with: parsley, olive oil)

            Ingredient lines:
            1. 3 tbsp green sauce
            2. 1 lemon
            """)

        // In a longer recipe a middle part is both asked about and has its own lines asked.
        let hard = try #require(RecipePartHelperQuestion(reading: Self.hardCases()))
        #expect(hard.parts.map(\.title) == ["Salsa verde", "Beurre noisette", "Poached chicken"])
        #expect(hard.parts.map(\.number) == [1, 2, 3])
        #expect(hard.lines.map(\.number) == Array(1...9))
        #expect(hard.lines.first?.text == "250 g butter")
    }

    @Test func theInstructionsSayMostLinesAreZeroAndStayEnglish() {
        let english = RecipePartHelperLinks.instructions(for: .english)
        #expect(english.contains("Most lines are plain ingredients bought in a shop: answer 0 for them."))
        #expect(english.contains("When you are not sure, answer 0."))
        #expect(!english.contains("may be written in"))
        let spanish = RecipePartHelperLinks.instructions(for: AIPromptLanguage(language: .spanish))
        #expect(spanish == english + "\nThe recipe text may be written in Spanish.")
    }

    // MARK: - A stand-in that answers wrongly

    /// A recipe whose later lines tempt every wrong answer. Only "90 ml dill oil" is linked by rule.
    private static func temptingRecipe() -> RecipePartsReading {
        reading([
            part(0, "Seasoned rice", ["300 g sushi rice", "60 ml rice vinegar"]),
            part(1, "Herb oil", ["3 bunches dill", "1 litre sunflower oil"]),
            part(2, "Salted caramel", ["200 g sugar", "120 ml double cream", "60 g butter"]),
            part(3, "Chilli oil", ["30 g chilli flakes", "250 ml sunflower oil"]),
            part(4, "To serve", [
                "300 g sushi rice", "dill, to garnish", "100 ml double cream", "2 tbsp olive oil",
                "1 tbsp sesame seeds", "90 ml dill oil", "4 nori sheets"
            ]),
            part(5, "Dipping bowl", ["3 tbsp tamari"])
        ])
    }

    @Test func wrongAnswersAreFilteredAndOnlyWhatCodeCannotRefuteIsKept() async throws {
        var reading = Self.temptingRecipe()
        let dillOil = try #require(Self.lineID(reading, "90 ml dill oil", inPart: 4))
        let ruleLinks = reading.links
        #expect(ruleLinks == [RecipePartLink(lineID: dillOil, partID: 1, isSure: false)])

        let standIn = StandIn { question in
            let wrong: [RecipePartHelperAnswer?] = [
                // A line that is one of the part's own raw ingredients, three ways.
                Self.answer(question, "300 g sushi rice", uses: "Seasoned rice"),
                Self.answer(question, "dill, to garnish", uses: "Herb oil"),
                Self.answer(question, "100 ml double cream", uses: "Salted caramel"),
                // A part that comes LATER than the line's own part, and the line's own part.
                Self.answer(question, "60 g butter", uses: "Chilli oil"),
                Self.answer(question, "200 g sugar", uses: "Salted caramel"),
                // Two answers for one line.
                Self.answer(question, "4 nori sheets", uses: "Seasoned rice"),
                Self.answer(question, "4 nori sheets", uses: "Herb oil"),
                // A part number and a line number that were never asked about.
                question.lines.first(where: { $0.text == "1 tbsp sesame seeds" })
                    .map { RecipePartHelperAnswer(line: $0.number, part: 99) },
                RecipePartHelperAnswer(line: 99, part: 1),
                RecipePartHelperAnswer(line: -1, part: 1),
                // Wrong too, but code cannot know better: olive oil is not what the chilli oil is
                // made with, so nothing here refutes it. It is kept, unsure, for the person to turn off.
                Self.answer(question, "2 tbsp olive oil", uses: "Chilli oil")
            ]
            return wrong.compactMap { $0 }
        }
        let links = await Self.helperLinks(reading, standIn: standIn)

        let asked = try #require(standIn.questions.first)
        #expect(asked.lines.count == 14 && asked.parts.count == 5, "every unlinked later line, every part a line follows")
        let wrongAnswers = try standIn.answer(asked)
        #expect(wrongAnswers.count == 11, "every wrong answer above named a line and a part that were asked")
        let asksAboutLinkedLine = asked.lines.contains { $0.lineID == dillOil }
        #expect(!asksAboutLinkedLine, "a line the rules linked is not even asked about")

        let oliveOil = try #require(Self.lineID(reading, "2 tbsp olive oil", inPart: 4))
        #expect(links == [RecipePartLink(lineID: oliveOil, partID: 3, isSure: false, isOn: true)])

        reading.links += links
        #expect(reading.link(forLine: dillOil) == ruleLinks.first, "the rule link is untouched")
        #expect(Set(reading.links.map(\.lineID)).count == reading.links.count, "one link per line")
    }

    @Test func anAnswerForALineThatAlreadyCarriesALinkIsDropped() throws {
        var reading = Self.hardCases()
        let question = try #require(RecipePartHelperQuestion(reading: reading))
        let sauce = try #require(question.lines.first { $0.text == "3 tbsp green sauce" })
        let butter = try #require(question.lines.first { $0.text == "100 ml brown butter" })
        // The person (or a rule) linked the sauce line while the model was thinking.
        reading.links.append(RecipePartLink(lineID: sauce.lineID, partID: 2, isSure: true))
        let links = RecipePartHelperLinks.accepted([
            RecipePartHelperAnswer(line: sauce.number, part: 1),
            RecipePartHelperAnswer(line: butter.number, part: 2),
            RecipePartHelperAnswer(line: butter.number, part: 2)
        ], to: question, in: reading)
        #expect(links == [RecipePartLink(lineID: butter.lineID, partID: 1, isSure: false)],
                "the linked line keeps its link; the same answer twice is one link")
    }

    @Test func aPartLeftOutIsNeitherAskedAboutNorLinkedTo() throws {
        var reading = Self.hardCases()
        let question = try #require(RecipePartHelperQuestion(reading: reading))
        let sauce = try #require(question.lines.first { $0.text == "3 tbsp green sauce" })
        reading.setLeftOut(true, part: 0)
        let answers = [RecipePartHelperAnswer(line: sauce.number, part: 1)]
        #expect(RecipePartHelperLinks.accepted(answers, to: question, in: reading).isEmpty)
        let later = try #require(RecipePartHelperQuestion(reading: reading))
        #expect(later.parts.map(\.title) == ["Beurre noisette", "Poached chicken"])
        let asksLeftOutLines = later.lines.contains { $0.text == "1 bunch parsley" }
        #expect(!asksLeftOutLines)
    }

    @Test func aLineThatIsThePartsOwnIngredientIsVetoed() {
        func line(_ text: String) -> PastedIngredientLine {
            SharedRecipePageReader.ingredientLine(text, languages: Self.english)
        }
        let rice = Self.part(0, "Seasoned rice", ["300 g sushi rice", "60 ml rice vinegar"])
        let herbOil = Self.part(1, "Herb oil", ["3 bunches dill", "1 litre sunflower oil"])
        let caramel = Self.part(2, "Salted caramel", ["200 g sugar", "120 ml double cream", "60 g butter"])
        #expect(RecipePartHelperLinks.isRawIngredient(line("300 g sushi rice"), of: rice))
        #expect(RecipePartHelperLinks.isRawIngredient(line("300 g cooked sushi rice"), of: rice), "however it is prepared")
        #expect(RecipePartHelperLinks.isRawIngredient(line("dill, to garnish"), of: herbOil))
        #expect(RecipePartHelperLinks.isRawIngredient(line("100 ml double cream"), of: caramel))
        // Not the part's ingredient: the model's match stands for the person to judge.
        #expect(!RecipePartHelperLinks.isRawIngredient(line("2 tbsp olive oil"), of: herbOil))
        #expect(!RecipePartHelperLinks.isRawIngredient(line("100 ml brown butter"), of: Self.part(3, "Beurre noisette", ["250 g butter"])))
        #expect(!RecipePartHelperLinks.isRawIngredient(line("4 tbsp caramel sauce"), of: caramel))
    }

    // MARK: - When the helper is not asked, or fails

    @Test func aiOffOrAGateThatFallsBackLeavesTheRuleLinksAndAsksNothing() async {
        let reading = Self.temptingRecipe()
        let standIn = StandIn { question in
            question.lines.map { RecipePartHelperAnswer(line: $0.number, part: 1) }
        }
        let quota = ScriptedQuota()
        let off = await Self.helperLinks(reading, aiEnabled: false, gate: Self.gate(on: true, quota: quota), standIn: standIn)
        #expect(off.isEmpty && standIn.questions.isEmpty && quota.chargedCalls == 0, "AI off: no call, nothing charged")
        let resting = await Self.helperLinks(reading, gate: Self.gate(on: false), standIn: standIn)
        #expect(resting.isEmpty && standIn.questions.isEmpty, "the gate falls back: no call")

        // Through the reader itself, with AI off: exactly the rule links.
        let blocks = reading.parts.map { RecipeTextBlock(lines: $0.lines.map(\.line.original), heading: $0.title) }
        let read = await RecipePartsReader.read(
            blocks: blocks, aiEnabled: false, gate: Self.gate(on: false), languages: Self.english, helper: standIn.ask)
        #expect(read.links == RecipePartsReader.proposedLinks(for: read.parts))
        #expect(read.links.count == 1 && standIn.questions.isEmpty)
    }

    @Test func aStandInThatThrowsLeavesExactlyTheRuleLinks() async {
        let reading = Self.temptingRecipe()
        let standIn = StandIn { _ in throw ModelDown() }
        let links = await Self.helperLinks(reading, standIn: standIn)
        #expect(standIn.questions.count == 1, "it was asked")
        #expect(links.isEmpty, "and its failure adds nothing: the rule links stand alone")
    }

    @Test func withNothingUnlinkedOrNoEarlierPartTheHelperIsNotCalledAtAll() async {
        let everything = StandIn { question in
            question.lines.map { RecipePartHelperAnswer(line: $0.number, part: 1) }
        }
        let quota = ScriptedQuota()
        let gate = Self.gate(on: true, quota: quota)
        let notAsked: [(why: String, reading: RecipePartsReading)] = [
            ("no parts", RecipePartsReading()),
            ("one part: no earlier part", Self.reading([Self.part(0, "Tomato sauce", ["800 g tomatoes", "2 cloves garlic"])])),
            ("the one later line is linked by rule", Self.reading([
                Self.part(0, "Tomato sauce", ["800 g tomatoes", "2 cloves garlic"]),
                Self.part(1, "To serve", ["200 ml tomato sauce"])
            ])),
            ("the earlier part has no title", Self.reading([
                Self.part(0, nil, ["800 g tomatoes"]), Self.part(1, "To serve", ["200 g spaghetti"])
            ])),
            ("the earlier part has no ingredients", Self.reading([
                RecipePart(id: 0, title: "Tomato sauce", lines: [], steps: ["Simmer."]),
                Self.part(1, "To serve", ["200 g spaghetti"])
            ]))
        ]
        for probe in notAsked {
            let links = await Self.helperLinks(probe.reading, gate: gate, standIn: everything)
            #expect(links.isEmpty, "\(probe.why)")
            #expect(RecipePartHelperQuestion(reading: probe.reading) == nil, "\(probe.why)")
        }
        #expect(everything.questions.isEmpty, "never asked")
        #expect(quota.chargedCalls == 0, "and no call charged against the day")
    }

    // MARK: - Through the reader

    @Test func theReaderAsksTheHelperOnceAfterTheRuleLinks() async throws {
        let blocks = [
            RecipeTextBlock(lines: ["1 bunch parsley", "2 tbsp capers", "100 ml olive oil"], heading: "Salsa verde"),
            RecipeTextBlock(lines: ["4 lamb chops", "3 tbsp green sauce"], heading: "Lamb chops")
        ]
        let standIn = StandIn { question in
            [Self.answer(question, "3 tbsp green sauce", uses: "Salsa verde")].compactMap { $0 }
        }
        // The day's budget reads as used up while the two blocks are read, so each is read line by
        // line and no model runs in this test; it reads as fresh again when the helper asks.
        let quota = ScriptedQuota(restingReads: blocks.count)
        let reading = await RecipePartsReader.read(
            blocks: blocks, aiEnabled: true, gate: Self.gate(on: true, quota: quota),
            languages: Self.english, helper: standIn.ask)

        #expect(reading.parts.map(\.reader) == [.lineByLine, .lineByLine])
        #expect(standIn.questions.count == 1 && quota.chargedCalls == 1)
        let sauce = try #require(Self.lineID(reading, "3 tbsp green sauce", inPart: 1))
        #expect(reading.links == [RecipePartLink(lineID: sauce, partID: 0, isSure: false)])
        #expect(reading.role(of: 0) == .ownRecipe && reading.role(of: 1) == .dish)
        #expect(reading.plan().recipes.map(\.id) == [0, RecipeLinkPlan.dishID])
    }

    // MARK: - Bounds

    @Test func theQuestionIsCappedAndEachTextStaysOnOneShortLine() throws {
        // Many parts, a line each: the parts listed stop at the cap.
        let manyParts = (0..<14).map { Self.part($0, "Batch \($0)", ["\($0 + 1) g seed kind \($0)"]) }
        let wide = try #require(RecipePartHelperQuestion(reading: RecipePartsReading(parts: manyParts)))
        #expect(wide.parts.map(\.number) == Array(1...RecipePartHelperLinks.maxPartsSent))
        #expect(wide.lines.count == 13)

        // Many lines: the lines listed stop at the cap, and so do a part's foods.
        let longTitle = String(repeating: "Very slow braise ", count: 10)
        var manyLines = [Self.part(0, longTitle, (0..<12).map { "\($0 + 1) g herb kind \($0)" })]
        manyLines += (1..<4).map { index in
            Self.part(index, "Batch \(index)", (0..<12).map { "\($0 + 1) g spice number \(index) dot \($0)" })
        }
        manyLines[1].title = "Two\nlines"
        let reading = RecipePartsReading(parts: manyLines)
        let question = try #require(RecipePartHelperQuestion(reading: reading))
        #expect(question.lines.map(\.number) == Array(1...RecipePartHelperLinks.maxLinesSent))
        #expect(question.parts.map(\.foods.count) == [8, 8, 8] && RecipePartHelperLinks.maxFoodsPerPart == 8)
        #expect(question.parts.first?.title.count == RecipePartHelperLinks.maxTitleCharacters)
        #expect(question.parts.dropFirst().first?.title == "Two lines", "a line break never splits the numbered list")
        let promptLines = question.prompt.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(promptLines.count == question.parts.count + question.lines.count + 3, "one line each, two headings, one gap")

        // Every line answered with the first part: each is linked once.
        let all = question.lines.map { RecipePartHelperAnswer(line: $0.number, part: 1) }
        #expect(RecipePartHelperLinks.accepted(all + all, to: question, in: reading).count == RecipePartHelperLinks.maxLinesSent)
        // Answers are read up to a cap: a good answer after that many bad ones is never reached.
        let noise = Array(repeating: RecipePartHelperAnswer(line: 99, part: 1), count: RecipePartHelperLinks.maxAnswersRead)
        #expect(RecipePartHelperLinks.accepted(noise + all, to: question, in: reading).isEmpty)
    }
}
