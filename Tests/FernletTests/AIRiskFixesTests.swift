import Foundation
import Observation
import Testing
import AIContext
import AIProviders
import FernletDomainModel
@testable import Fernlet
#if canImport(FoundationModels)
import FoundationModels
#endif

// The state-machine map's AI risks, fixed 2026-12-01 with the owner's picks (page
// https://claude.ai/artifact/CXFJn4RDMy8vcfc2CKRbwZ). One suite per risk key.

/// `ai-provider-call#2`: every model call has a time limit. `AIModelDeadline.run` answers in time,
/// passes a thrown error on, and gives up on a stalled call with `AIModelTimedOut`.
@MainActor
struct AIModelDeadlineTests {
    /// The owner's picks: 45 s to read a page, 20 s for a quick answer, 30 s in the background.
    @Test func theBudgetsAreTheOwnersPicks() {
        #expect(AIModelDeadline.pageReading == .seconds(45))
        #expect(AIModelDeadline.quickAnswer == .seconds(20))
        #expect(AIModelDeadline.background == .seconds(30))
    }

    @Test func anAnswerInTimeIsReturned() async throws {
        let answer = try await AIModelDeadline.run(.seconds(5)) { "a gentle line" }
        #expect(answer == "a gentle line")
    }

    @Test func anErrorInTimeIsPassedOnUnchanged() async {
        struct ModelFailed: Error, Equatable {}
        await #expect(throws: ModelFailed()) {
            try await AIModelDeadline.run(.seconds(5)) { () async throws -> String in throw ModelFailed() }
        }
    }

    /// A call that never answers is given up on after its budget, not when it finally returns, and is
    /// cancelled.
    @Test func aStalledCallTimesOutAndIsCancelled() async {
        let probe = CancellationProbe()
        let started = ContinuousClock.now
        await #expect(throws: AIModelTimedOut(budget: .milliseconds(200))) {
            try await AIModelDeadline.run(.milliseconds(200)) { () async throws -> String in
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    probe.sawCancellation = true
                    throw error
                }
                return "too late"
            }
        }
        #expect(ContinuousClock.now - started < .seconds(5))
        // The cancelled work notices on its next hop to the main actor.
        for _ in 0..<50 where !probe.sawCancellation { await Task.yield() }
        #expect(probe.sawCancellation)
    }

    /// A timed-out call is audited as a fallback, not a schema failure.
    @Test func aTimeoutIsAuditedAsAFallback() {
        #expect(AIAuditOutcome.fromModelError(AIModelTimedOut(budget: .seconds(1))) == .fellBack)
    }
}

/// What a stalled call's work saw.
@MainActor
private final class CancellationProbe {
    var sawCancellation = false
}

/// `ai-provider-call#1`: a long page reaches the model cut to the part around its ingredients (a
/// product's: its nutrition label), and an overflow or a timeout reads as its own sentence.
@MainActor
struct LongPageModelTextTests {
    /// A long story, then the recipe card: the window starts just before the ingredients, fits the
    /// model's budget, and keeps the ingredient lines.
    @Test func aLongRecipePageIsCutToItsIngredients() {
        let story = String(repeating: "We walked to the market on a windy morning. ", count: 400)
        let card = "Ingredients\n2 cups flour\n1 tsp salt\n3 eggs\nMethod\nMix and bake."
        let window = SharedRecipePageReader.recipeWindow(of: story + card)
        #expect(window.count <= PastedRecipeReader.maxPastedCharacters)
        #expect(window.contains("2 cups flour"))
        #expect(window.contains("3 eggs"))
    }

    /// A product page's window opens at its nutrition label, not at the marketing copy before it.
    @Test func aLongProductPageIsCutToItsLabel() {
        let copy = String(repeating: "Crunchy, golden and made with care since 1923. ", count: 300)
        let label = "Nutrition Facts\nServing size 30 g\nCalories 120\nTotal Fat 4 g\nProtein 3 g"
        let window = SharedRecipePageReader.recipeWindow(
            of: copy + label + copy, heading: SharedRecipePageReader.nutritionHeading
        )
        #expect(window.count <= PastedRecipeReader.maxPastedCharacters)
        #expect(window.contains("Calories 120"))
        #expect(window.contains("Protein 3 g"))
    }

    /// A short page goes through whole, and a nonsense limit never traps.
    @Test func aShortPageIsUntouched() {
        #expect(SharedRecipePageReader.recipeWindow(of: "Ingredients\n1 egg") == "Ingredients\n1 egg")
        #expect(SharedRecipePageReader.recipeWindow(of: "Ingredients\n1 egg", limit: -1).isEmpty)
    }

    @Test func aTimeoutReadsAsTookTooLong() {
        let mapped = RecipeWebImportError.forModelError(AIModelTimedOut(budget: AIModelDeadline.pageReading))
        #expect((mapped as? RecipeWebImportError) == .timedOut)
        #expect(RecipeWebImportError.timedOut.errorDescription == "That took too long. Try again.")
        let product = FoodProductWebImportError.forModelError(AIModelTimedOut(budget: AIModelDeadline.pageReading))
        #expect((product as? FoodProductWebImportError) == .timedOut)
    }

    #if canImport(FoundationModels)
    /// The model's context-window overflow says the page is too long, in Fernlet's words.
    @Test func anOverflowReadsAsTooLong() {
        let overflow = LanguageModelSession.GenerationError.exceededContextWindowSize(
            .init(debugDescription: "Exceeded the model's context window")
        )
        #expect((RecipeWebImportError.forModelError(overflow) as? RecipeWebImportError) == .pageTooLong)
        #expect(RecipeWebImportError.pageTooLong.errorDescription
            == "This page is too long to read on this iPhone. Paste the recipe's text instead.")
        #expect((FoodProductWebImportError.forModelError(overflow) as? FoodProductWebImportError) == .pageTooLong)
        #expect(FoodProductWebImportError.pageTooLong.errorDescription
            == "This page is too long to read on this iPhone. Enter the label yourself instead.")
    }
    #endif

    /// Any other error is passed on as it is.
    @Test func otherErrorsPassThrough() {
        #expect((RecipeWebImportError.forModelError(RecipeWebImportError.incompleteRecipe) as? RecipeWebImportError)
            == .incompleteRecipe)
        #expect((FoodProductWebImportError.forModelError(FoodProductWebImportError.nutritionNotFound)
            as? FoodProductWebImportError) == .nutritionNotFound)
    }
}

#if canImport(FoundationModels)
/// The system's model errors mean the same to Fernlet on iOS 26 (`GenerationError`) and on iOS 27
/// (`LanguageModelError`).
@MainActor
struct AIModelFailureTests {
    @Test func theIOS26ErrorsAreRecognized() {
        let context = LanguageModelSession.GenerationError.Context(debugDescription: "test")
        let guardrail = LanguageModelSession.GenerationError.guardrailViolation(context)
        let refusal = LanguageModelSession.GenerationError.refusal(.init(transcriptEntries: []), context)
        #expect(AIModelFailure.reason(for: LanguageModelSession.GenerationError.exceededContextWindowSize(context))
            == .contextOverflow)
        #expect(AIModelFailure.reason(for: guardrail) == .refused)
        #expect(AIModelFailure.reason(for: refusal) == .refused)
        #expect(AIAuditOutcome.fromModelError(guardrail) == .refused)
        #expect(AIAuditOutcome.fromModelError(refusal) == .refused)
    }

    /// A model error with no reason of its own, and an error that is not the model's, are neither.
    @Test func otherErrorsHaveNoReason() {
        let decoding = LanguageModelSession.GenerationError.decodingFailure(.init(debugDescription: "test"))
        #expect(AIModelFailure.reason(for: decoding) == nil)
        #expect(AIModelFailure.reason(for: CancellationError()) == nil)
        #expect(AIAuditOutcome.fromModelError(decoding) == .schemaFailed)
    }
}
#endif

#if canImport(FoundationModels) && compiler(>=6.4)
/// The iOS 27 half of ``AIModelFailureTests``: compiled with the iOS 27 SDK, run on iOS 27.
@MainActor
struct AIModelFailureIOS27Tests {
    @available(iOS 27.0, *)
    @Test func anOverflowReadsAsTooLong() {
        let overflow = LanguageModelError.contextSizeExceeded(
            .init(contextSize: 4096, tokenCount: 5000, debugDescription: "test", metadata: [:])
        )
        #expect((RecipeWebImportError.forModelError(overflow) as? RecipeWebImportError) == .pageTooLong)
        #expect((FoodProductWebImportError.forModelError(overflow) as? FoodProductWebImportError) == .pageTooLong)
        #expect(AIAuditOutcome.fromModelError(overflow) == .schemaFailed)
    }

    @available(iOS 27.0, *)
    @Test func aRefusalIsFiledAsRefused() {
        let guardrail = LanguageModelError.guardrailViolation(.init(debugDescription: "test", metadata: [:]))
        let refusal = LanguageModelError.refusal(.init(explanation: "No", debugDescription: "test", metadata: [:]))
        #expect(AIAuditOutcome.fromModelError(guardrail) == .refused)
        #expect(AIAuditOutcome.fromModelError(refusal) == .refused)
    }

    @available(iOS 27.0, *)
    @Test func aSystemTimeoutReadsAsTookTooLong() {
        let timeout = LanguageModelError.timeout(.init(debugDescription: "test", metadata: [:]))
        #expect((RecipeWebImportError.forModelError(timeout) as? RecipeWebImportError) == .timedOut)
        #expect((FoodProductWebImportError.forModelError(timeout) as? FoodProductWebImportError) == .timedOut)
        #expect(AIAuditOutcome.fromModelError(timeout) == .fellBack)
    }
}
#endif

/// `shared-recipe-queue#0`: a deferred recipe link waits, without spending a try, whenever AI cannot
/// run today; it spends a try only for the page's own failures and an iPhone that never can.
@MainActor
struct SharedRecipeQueueWaitTests {
    @Test func aIThatCannotRunTodayWaits() {
        let waits: [(RecipeWebImportError, Bool, String)] = [
            (.aiBudgetExhausted, false, "aiBudgetExhausted"),
            (.modelNotReady, false, "modelNotReady"),
            (.appleIntelligenceOff, false, "appleIntelligenceOff"),
            (.noRecipeFound, true, "aiSwitchOff")
        ]
        for (error, switchedOff, reason) in waits {
            #expect(FernletStore.sharedRecipeWaitReason(for: error, aiSwitchedOff: switchedOff) == reason)
        }
    }

    @Test func thePagesOwnFailuresSpendATry() {
        let spends: [RecipeWebImportError] = [
            .invalidURL, .fetchFailed, .emptyHTML, .noRecipeFound, .modelUnavailable, .languageNotSupported,
            .incompleteRecipe, .pageTooLong, .timedOut
        ]
        for error in spends {
            #expect(FernletStore.sharedRecipeWaitReason(for: error, aiSwitchedOff: false) == nil)
        }
        struct Unrelated: Error {}
        #expect(FernletStore.sharedRecipeWaitReason(for: Unrelated(), aiSwitchedOff: true) == nil)
    }
}

/// `launch-ai#1`: the Home thought is kept only when it is short and free of diagnostic words; else
/// the launch uses the fixed thought.
struct CompanionThoughtPolicyTests {
    @Test func aShortGentleThoughtIsKeptTidied() {
        #expect(CompanionThoughtPolicy.accepted("  \"A calm, steady day.\"\n") == "A calm, steady day.")
        #expect(CompanionThoughtPolicy.accepted("You moved a little\nand rested well.") == "You moved a little and rested well.")
    }

    @Test func aLongThoughtIsRefused() {
        let long = String(repeating: "Gentle day. ", count: 13)
        #expect(long.count > CompanionThoughtPolicy.maxCharacters)
        #expect(CompanionThoughtPolicy.accepted(long) == nil)
        #expect(CompanionThoughtPolicy.maxCharacters == 140)
    }

    @Test func diagnosticWordsAreRefusedInEveryLanguage() {
        #expect(CompanionThoughtPolicy.accepted("You seem anxious today.") == nil)
        #expect(CompanionThoughtPolicy.accepted("Hoy pareces con ansiedad.") == nil)
    }

    @Test func anEmptyOrWordlessReplyIsRefused() {
        #expect(CompanionThoughtPolicy.accepted("   ") == nil)
        #expect(CompanionThoughtPolicy.accepted("\"…\"") == nil)
    }
}

/// `ai-availability#1`: a change in whether the on-device model can run redraws what reads it.
@MainActor
struct AIDeviceAvailabilityRefreshTests {
    /// A refresh that sees a new availability notifies observers of `aiDeviceAvailability`; the value
    /// read is always the provider's live answer.
    @Test func aRefreshThatSeesAChangeRedraws() {
        let store = makeTestStore()
        store.aiCapabilityProvider = FixedAvailabilityProvider(onDeviceAvailability: .modelNotReady)
        store.refreshAIDeviceAvailability()
        let redraw = RedrawProbe()
        withObservationTracking {
            _ = store.aiDeviceAvailability
        } onChange: {
            redraw.count += 1
        }
        store.aiCapabilityProvider = FixedAvailabilityProvider(onDeviceAvailability: .available)
        #expect(store.aiDeviceAvailability == .available)
        store.refreshAIDeviceAvailability()
        #expect(redraw.count == 1)
        #expect(store.observedAIDeviceAvailability == .available)
    }

    /// A refresh that sees nothing new does not redraw.
    @Test func aRefreshWithNoChangeIsQuiet() {
        let store = makeTestStore()
        store.aiCapabilityProvider = FixedAvailabilityProvider(onDeviceAvailability: .available)
        store.refreshAIDeviceAvailability()
        let redraw = RedrawProbe()
        withObservationTracking {
            _ = store.aiStatusPresentation
        } onChange: {
            redraw.count += 1
        }
        store.refreshAIDeviceAvailability()
        #expect(redraw.count == 0)
    }

    /// The watch stops at once unless the model is getting ready, and stops when its view goes.
    @Test func theWatchOnlyWaitsWhileGettingReady() async {
        let store = makeTestStore()
        store.aiCapabilityProvider = FixedAvailabilityProvider(onDeviceAvailability: .available)
        await store.watchAIDeviceAvailability()
        #expect(store.observedAIDeviceAvailability == .available)

        store.aiCapabilityProvider = FixedAvailabilityProvider(onDeviceAvailability: .modelNotReady)
        let watch = Task { await store.watchAIDeviceAvailability() }
        for _ in 0..<50 where store.observedAIDeviceAvailability != .modelNotReady { await Task.yield() }
        #expect(store.observedAIDeviceAvailability == .modelNotReady)
        watch.cancel()
        await watch.value
        #expect(FernletStore.aiDeviceAvailabilityPollInterval == .seconds(30))
    }
}

/// A capability provider that names one on-device availability.
private struct FixedAvailabilityProvider: AIDeviceCapabilityProviding {
    let onDeviceAvailability: OnDeviceModelAvailability
    var capability: AIDeviceCapability {
        AIDeviceCapability(onDeviceFoundationModels: onDeviceAvailability == .available)
    }
}

/// Counts observation change callbacks.
private final class RedrawProbe: @unchecked Sendable {
    var count = 0
}
