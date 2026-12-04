import AIContext
import AIProviders
import Foundation
import FoodCatalog
import Testing
import FernletDomainModel
@testable import Fernlet

/// A recipe in another language through the import and its review (owner picks 2026-12-02). The
/// recipes are made up; the translator is a table, so no test needs Apple's models.
@MainActor
struct SharedRecipeTranslationTests {
    private struct TableTranslator: RecipeTranslating {
        var answers: [String: [String: String]] = [:]
        var standing: RecipeTranslatorStanding = .ready
        nonisolated var destination: AIDestination { .onDeviceFoundationModels }
        nonisolated func standing(from source: String, to target: String) async -> RecipeTranslatorStanding { standing }
        nonisolated func translate(_ lines: [String], from source: String, to target: String) async throws -> [String] {
            lines.map { answers[target]?[$0] ?? $0 }
        }
    }

    private final class NoQuota: AICallQuotaStore, @unchecked Sendable {
        func currentQuota() -> AICallQuota { AICallQuota() }
        @discardableResult func recordCall() -> AICallQuota { AICallQuota() }
        func reset() {}
    }

    private static let caption = "Pasta con le noci\nIngredienti per 2 persone\n400 g tagliatelle fresche\n30 g parmigiano grattugiato\nsale e pepe qb"
    private static let english = [
        "Pasta con le noci": "Walnut pasta", "Ingredienti per 2 persone": "Ingredients for 2 people",
        "400 g tagliatelle fresche": "400 g fresh tagliatelle", "30 g parmigiano grattugiato": "30 g grated parmesan",
        "sale e pepe quanto basta": "Salt and pepper to taste",
        "Cuocete la pasta per 5 minuti in acqua salata.": "Cook the pasta for 5 minutes in salted water.",
        "Condite con le noci tostate e il parmigiano.": "Add the toasted walnuts and the parmesan.",
        "cuocete la pasta e poi condite con le noci tostate": "cook the pasta and then add the toasted walnuts"
    ]
    private static var translator: TableTranslator {
        TableTranslator(answers: ["en": english, "it": Dictionary(english.map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })])
    }

    private static func food(_ name: String) -> FoodItem {
        FoodItem(name: name, servingSize: 100, servingUnit: "g", macros: Macros(protein: 5, carbs: 10, fat: 2),
                 micronutrients: Micronutrients(), category: "Fixtures", source: .usda, tags: [])
    }

    private static func reader(
        _ translator: TableTranslator? = nil, aiEnabled: Bool = true, postReader: RecipePostReader? = nil
    ) -> SharedRecipeReader {
        let router = FernletModelRouter(capabilityProvider: StaticAIDeviceCapabilityProvider(
            AIDeviceCapability(onDeviceFoundationModels: false)))
        var reader = SharedRecipeReader(
            catalog: FoodCatalog(source: InMemoryBundledFoodSource([food("Tagliatelle"), food("Parmesan")])), aiEnabled: aiEnabled,
            gate: FernletAIGate(router: router, quotaStore: NoQuota(), intent: aiEnabled ? .ready : .off))
        reader.postReader = postReader ?? .offline()
        reader.translator = translator ?? Self.translator
        reader.localizations = ["en"]
        return reader
    }

    private static func seed(_ reading: SharedRecipeReading) -> PastedRecipeSeed? {
        if case .recipe(let seed) = reading { return seed }
        return nil
    }

    @Test func aSharedCaptionIsTranslatedAndEveryRowQuotesIt() async throws {
        let seed = try #require(Self.seed(await Self.reader().read(
            text: Self.caption + "\nProcedimento\nCuocete la pasta per 5 minuti in acqua salata.", source: SharedRecipeSource())))
        #expect(seed.name == "Walnut pasta" && seed.servings == 2)
        #expect(seed.ingredients.map(\.quantity).prefix(2) == [400, 30])
        #expect(seed.steps.map(\.text) == ["Cook the pasta for 5 minutes in salted water."])
        let quoted = seed.ingredients.compactMap { seed.rowNotes[$0.id]?.original }
        // Salt and pepper are two ingredients (2026-12-03), each quoting the line that names them both.
        #expect(quoted == ["400 g tagliatelle fresche", "30 g parmigiano grattugiato", "sale e pepe qb", "sale e pepe qb"])
        let note = try #require(PastedReadNote(seed: seed))
        #expect(note.originalWords.first == "Pasta con le noci" && note.originalWords.count == 7)
        #expect(note.sentences.contains { $0.contains(RecipeLanguageName.name(of: "it")) })
    }

    @Test func keepingTheOriginalPutsTheNameAndStepsBack() async throws {
        let seed = try #require(Self.seed(await Self.reader().read(
            text: Self.caption + "\nProcedimento\nCuocete la pasta per 5 minuti in acqua salata.", source: SharedRecipeSource())))
        guard case .translated(let text) = seed.translation else { Issue.record("not translated"); return }
        let step = try #require(seed.steps.first?.text)
        #expect(text.inOriginalWords(seed.name) == "Pasta con le noci")
        #expect(text.inOriginalWords(step) == "Cuocete la pasta per 5 minuti in acqua salata.")
        #expect(text.inTranslation(text.inOriginalWords(step)) == step)
        #expect(text.inOriginalWords("A step the person typed") == "A step the person typed")
    }

    @Test func withNoTranslatorTheReviewAsksForTheTranslatedCaption() async throws {
        let source = SharedRecipeSource(url: URL(string: "https://www.tiktok.com/@made.up/video/7000000000000000001"))
        for (reader, reason) in [
            (Self.reader(TableTranslator(standing: .unavailable(.notInstalled))), RecipeTranslatorStanding.Reason.notInstalled),
            (Self.reader(aiEnabled: false), .off)
        ] {
            let reading = await reader.read(text: Self.caption, source: source)
            guard case .unavailable(let plan, let why) = reading.translation else { Issue.record("no note"); continue }
            #expect(plan.source == "it" && why == reason)
            #expect(reading.source.url == source.url, "the pasted caption still carries the link")
            #expect(Self.seed(reading)?.ingredients.isEmpty == false, "it can still be read as it is")
        }
    }

    @Test func partsAndTheirTitlesComeBackTranslated() async throws {
        let text = "Pasta con le noci\nPer la pasta:\n400 g tagliatelle fresche\nPer il pesto:\n30 g parmigiano grattugiato"
        var translator = Self.translator
        translator.answers["en"]?["Per la pasta:"] = "For the pasta:"
        translator.answers["en"]?["Per il pesto:"] = "For the pesto:"
        guard case .parts(let seed) = await Self.reader(translator).read(text: text, source: SharedRecipeSource()) else {
            Issue.record("not parts")
            return
        }
        #expect(seed.reading.parts.map(\.title) == ["Pasta", "Pesto"])
        #expect(seed.reading.parts.flatMap(\.lines).map(\.line.written) == ["400 g tagliatelle fresche", "30 g parmigiano grattugiato"])
        let drafts = seed.reading.plan().recipes.map(\.draft)
        #expect(drafts.allSatisfy { if case .translated = $0.translation { true } else { false } })
    }

    // MARK: - A post's speech

    private static func post(speech: [String]) throws -> RecipePostReader {
        let page = try RecipePostFetchTests.tiktokPage(item: ["desc": caption, "video": RecipePostFetchTests.spokenWordsBlock()])
        let vtt = "WEBVTT\n\n" + speech.enumerated().map { "00:00:0\($0.offset).000 --> 00:00:0\($0.offset + 1).000\n\($0.element)\n" }.joined(separator: "\n")
        return RecipePostReader(
            transport: CannedRecipePostTransport([
                RecipePostFetchTests.tiktokVideo: CannedRecipePostTransport.page(page, at: RecipePostFetchTests.tiktokVideo),
                RecipePostFetchTests.spokenFile: RecipePostAnswer(
                    statusCode: 200, finalURL: URL(string: RecipePostFetchTests.spokenFile), mimeType: "text/vtt", body: Data(vtt.utf8))
            ]),
            defaults: UserDefaults(suiteName: "SharedRecipeTranslationTests.\(UUID().uuidString)") ?? UserDefaults())
    }

    private static func read(speech: [String]) async throws -> PastedRecipeSeed? {
        let link = try #require(URL(string: RecipePostFetchTests.tiktokVideo).flatMap(RecipePostLink.init))
        let reader = reader(postReader: try post(speech: speech))
        return seed(await reader.postReader.read(link, source: SharedRecipeSource(), with: reader))
    }

    @Test func markedSpeechBecomesTranslatedSteps() async throws {
        let seed = try #require(await Self.read(speech: [
            "Cuocete la pasta per 5 minuti in acqua salata.", "Condite con le noci tostate e il parmigiano."]))
        #expect(seed.steps.count == 2 && seed.steps[0].text.contains("5 minutes"))
        #expect(seed.shared?.spokenWords.first == "Cook the pasta for 5 minutes in salted water.\nCuocete la pasta per 5 minuti in acqua salata.")
    }

    @Test func unmarkedSpeechIsShownAndMakesNoSteps() async throws {
        let seed = try #require(await Self.read(speech: ["cuocete la pasta e poi condite con le noci tostate"]))
        #expect(seed.steps.isEmpty && seed.shared?.speechMadeNoSteps == true)
        #expect(seed.shared?.spokenWords.first?.contains("cook the pasta") == true)
        let note = try #require(PastedReadNote(seed: seed))
        #expect(note.speechMadeNoSteps)
    }
}
