// SpokenStepPrompt.swift
// AIProviders
//
// Cleaner steps from a shared video (owner pick 1B, 2026-12-02): what the on-device model is asked.
// It is given ONE spoken sentence, with the two said before it for context, and writes it as one
// short step. One sentence at a time on purpose. Given a whole speech the model wrote tidy steps in
// three seconds, and moved "cook the pasta" to the top, left out the mustard and the cream, and put
// the eggs on the potatoes (checked on the on-device model, 2026-12-02). With one sentence it cannot
// reorder or leave a step out, and what it writes is checked against that one sentence
// (``SpokenStepText/refusal(of:for:context:)``).
//
// This file needs Foundation and FoundationModels only, so it compiles into the check that runs the
// real model on a Mac. The gate, the time limit and the audit log are ``SpokenStepWriter``'s.

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The on-device model's part in writing a step from a spoken sentence. See the file header.
public enum SpokenStepPrompt {
    /// The model's instructions. FROZEN English prompt vocabulary, never display copy: the step
    /// itself is written in the words, and so the language, of the sentence.
    nonisolated public static let instructions = """
        You are given one sentence spoken in a cooking video. Write it as one short written recipe step.
        Start with the cooking action. Drop filler words, jokes, opinions and reasons.
        Keep everything the cook needs from the sentence, in its own words and its own language: each \
        ingredient, each amount, each time, the heat, and any part that begins with once, until, when, \
        while, before or after.
        Use only what the sentence says. Never add an ingredient, an amount, a time or a temperature, \
        and never change a number.

        Examples:
        "Dice up one onion and get that into the pot." becomes "Dice one onion and add it to the pot."
        "Once the butter is nice and foamy, toss in about two tablespoons of flour, trust me on this." \
        becomes "Once the butter is foamy, toss in about two tablespoons of flour."
        "Let that simmer for about twenty minutes on low until it looks super thick and gorgeous." \
        becomes "Simmer for about twenty minutes on low until thick."
        "A big pinch of salt." becomes "Add a big pinch of salt."
        """

    /// How low the model's temperature is set: the same sentence should read the same way twice.
    nonisolated static let temperature = 0.2
    /// Most tokens in one written step (R3): a step is a line, and a runaway answer is cut off.
    nonisolated static let maxResponseTokens = 120

    /// What the model is shown for one sentence: what was said just before, marked as context, then
    /// the sentence with the talk already off its front.
    nonisolated public static func prompt(for kept: SpokenStepText.Kept) -> String {
        let sentence = "Sentence: " + kept.trimmed
        guard !kept.context.isEmpty else { return sentence }
        return "Said just before (for context only): " + kept.context + "\n" + sentence
    }

    #if canImport(FoundationModels)
    /// The step the model writes for `kept`, unchecked. Throws what the model throws.
    @available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
    public static func step(for kept: SpokenStepText.Kept) async throws -> String {
        let session = LanguageModelSession(instructions: instructions)
        let options = GenerationOptions(temperature: temperature, maximumResponseTokens: maxResponseTokens)
        let response = try await session.respond(to: prompt(for: kept), generating: SpokenStepResponse.self, options: options)
        return response.content.step
    }
    #endif
}

#if canImport(FoundationModels)
/// The `@Generable` schema for one written step: words only.
@available(iOS 26.0, macOS 26.0, visionOS 26.0, *)
@Generable
struct SpokenStepResponse {
    @Guide(description: "The sentence as one short written instruction")
    var step: String
}
#endif
