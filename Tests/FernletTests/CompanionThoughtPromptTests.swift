import Foundation
import Testing
import AIContext
import FernletDomainModel
import LocalPersistence
@testable import Fernlet

/// What the on-device model is told before it writes the companion's thought (2026-12-12): the companion's
/// own name, and plain sentences instead of the signals' frozen tokens.
struct CompanionThoughtPromptTests {
    private static func payload(
        name: String = "Moss", _ signals: [(String, String)], feeling: String? = nil
    ) -> CompanionThoughtPayload {
        CompanionThoughtPayload(
            companionName: name, signalSummaries: signals.map { AISignalSummary(signalName: $0.0, value: $0.1) },
            journalTagLabel: feeling)
    }

    @Test func theCompanionIsCalledByItsOwnName() {
        let instructions = CompanionThoughtPrompt.instructions(for: Self.payload([]))
        #expect(instructions.hasPrefix("You are Moss, a small kind creature"))
        #expect(!instructions.contains("Fernlet") && !instructions.contains("Sprout"))
    }

    @Test func theFactsArePlainSentences() {
        let prompt = CompanionThoughtPrompt.prompt(
            for: Self.payload([("moodTrend", "needs gentleness"), ("energyTrend", "low")], feeling: "tired"))
        #expect(prompt == """
            What you noticed:
            They have had some hard days lately.
            Their energy has been low.
            Today they said they feel tired.
            """)
    }

    /// Every value the factory's four word signals and readiness can take has a sentence, and no token is
    /// ever sent as it is.
    @Test func everySignalValueHasWords() throws {
        let source = try RepoRoot.source("FernletKit/Sources/LocalPersistence/DerivedSignalFactory.swift")
        let values: [String: [String]] = [
            "moodTrend": ["improving", "declining", "steady", "needs gentleness"],
            "energyTrend": ["low", "rising", "dipping", "steady"],
            "eatingPattern": ["light", "protein-forward", "inconsistent", "consistent"],
            "progressionTrend": ["building", "deloading", "steady"],
            "intensityReadiness": ["needs rest", "ready for light", "ready for moderate", "ready for hard"]
        ]
        for (signal, tokens) in values {
            for token in tokens {
                #expect(source.contains("\"\(token)\""), "the factory no longer says \(token)")
                let fact = try #require(CompanionThoughtPrompt.fact(for: AISignalSummary(signalName: signal, value: token)), "\(signal): \(token)")
                #expect(fact.hasSuffix(".") && !fact.contains(signal) && !fact.contains(":"))
                #expect(CompanionThoughtPolicy.accepted(fact) != nil, "a fact must pass the reply's own check")
            }
        }
    }

    @Test func aSignalWithNoWordsIsLeftOut() {
        #expect(CompanionThoughtPrompt.fact(for: AISignalSummary(signalName: "micronutrientGaps7Day", value: "2 possible gaps")) == nil)
        #expect(CompanionThoughtPrompt.fact(for: AISignalSummary(signalName: "moodTrend", value: "insufficient data")) == nil)
        #expect(CompanionThoughtPrompt.fact(for: AISignalSummary(signalName: "moodTrend", value: "sideways")) == nil)
        #expect(CompanionThoughtPrompt.prompt(for: Self.payload([("micronutrientGaps7Day", "2 possible gaps")], feeling: "good")) == nil)
        #expect(CompanionThoughtPrompt.prompt(for: Self.payload([])) == nil)
    }

    @Test func everyMoodWordHasASentence() {
        for tag in FeelingTag.allCases {
            let prompt = CompanionThoughtPrompt.prompt(for: Self.payload([("energyTrend", "steady")], feeling: tag.rawValue))
            #expect(prompt?.hasSuffix(CompanionThoughtPrompt.todayFact(tag)) == true)
        }
        let unknown = CompanionThoughtPrompt.prompt(for: Self.payload([("energyTrend", "steady")], feeling: "sideways"))
        #expect(unknown == "What you noticed:\nTheir energy has been steady.")
    }

    /// The launch builds the payload from the store's companion name and never asks for Tier-2 notes.
    @Test func theLaunchSendsTheNameAndNoMemoryNotes() throws {
        let source = try RepoRoot.source("App/Fernlet/LaunchPreparationService.swift")
        #expect(source.contains("companionName: store.worldCompanionName"))
        #expect(!source.contains("tierTwoMemories") && !source.contains("filteredContext"))
    }
}
