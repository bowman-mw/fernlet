// SpokenStepWriter.swift
// AIProviders
//
// Cleaner steps from a shared video (owner picks 2026-12-02, page JJMiBJCRJcq9zReQnQoGGo): the
// method spoken in a video, written as the recipe's steps.
//
// ``SpokenStepText`` decides which sentences are steps and takes the talk off their fronts; that
// alone is the answer when the quiet helper is off, resting, not available, out of time or refusing.
// With the helper, each kept sentence is also handed to the on-device model (``SpokenStepPrompt``),
// and what the model writes is used only when it passes the check against that sentence. A step that
// fails is thrown away and the trimmed sentence stands, so the steps' order and count never depend
// on the model.
//
// One reading is ONE charge against the day's helper budget, however many sentences it holds: the
// sentences are one piece of work the person asked for once, and together they generate about as
// much as one pasted recipe does. The whole reading shares the page-reading time limit
// (`AIModelDeadline.pageReading`); sentences the limit cuts off keep their trimmed form.

import Foundation
import AIContext
#if canImport(FoundationModels)
import FoundationModels
#endif

/// The steps written from a video's spoken method, and who wrote them.
public nonisolated struct SpokenSteps: Equatable, Sendable {
    /// The steps, in the order spoken.
    public var steps: [String]
    /// How many of ``steps`` the on-device model wrote (each passed the check); 0 without the helper.
    public var writtenByHelper: Int

    /// Steps and how many of them the helper wrote.
    public init(steps: [String], writtenByHelper: Int) {
        self.steps = steps
        self.writtenByHelper = writtenByHelper
    }
}

/// Writes a video's spoken method as steps. See the file header.
public enum SpokenStepWriter {
    /// Writes one kept sentence as a step, or nil when the model has nothing (an error, a refusal,
    /// the time limit). Injected so tests need no model.
    public typealias Rewrite = (SpokenStepText.Kept) async -> String?

    /// The longest one sentence may take the model (R3), inside the reading's whole limit.
    static let sentenceLimit: Duration = .seconds(12)
    /// Most characters of one step (the importer's own cap).
    nonisolated static let maxStepCharacters = RecipeWebImporter.maxImportedStepTextCharacters

    /// The steps for `sentences` (the method's stretch of the speech, one sentence each): with the
    /// on-device model when `aiEnabled` and the gate allows a user-invoked standard-tier call, else
    /// the kept sentences trimmed. Never more steps than sentences, and never in another order.
    public static func steps(from sentences: [String], aiEnabled: Bool, gate: FernletAIGate) async -> SpokenSteps {
        let kept = SpokenStepText.kept(in: sentences)
        if Task.isCancelled { return SpokenSteps(steps: [], writtenByHelper: 0) }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, visionOS 26.0, *), aiEnabled, !kept.isEmpty,
           let destination = gate.dispatch(tier: .standard, userInvoked: true) {
            let characters = kept.reduce(0) { $0 + $1.trimmed.count }
            let payload = RecipeTextParsePayload(pastedTextCharCount: characters)
            let started = ContinuousClock.now
            let written = await steps(for: kept) { sentence in
                let left = AIModelDeadline.pageReading - (ContinuousClock.now - started)
                guard left > .zero else { return nil }
                return try? await AIModelDeadline.run(min(left, sentenceLimit)) { try await SpokenStepPrompt.step(for: sentence) }
            }
            await AIAuditLog.shared.record(
                payloadKind: payload.payloadKind, destination: destination,
                modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                includedFields: payload.includedFieldNames,
                outcome: written.writtenByHelper > 0 ? .succeeded : .fellBack)
            return written
        }
        #endif
        return await steps(for: kept, rewrite: nil)
    }

    /// The steps for `kept`: each sentence as `rewrite` writes it when that passes the check, else
    /// trimmed. With no `rewrite`, every step is the trimmed sentence.
    public static func steps(for kept: [SpokenStepText.Kept], rewrite: Rewrite?) async -> SpokenSteps {
        var steps: [String] = []
        var writtenByHelper = 0
        // R2: `kept` is capped by `SpokenStepText.kept(in:)`.
        for sentence in kept {
            if Task.isCancelled { break }
            if let rewrite, let written = await rewrite(sentence),
               SpokenStepText.refusal(of: written, for: sentence.sentence, context: sentence.context) == nil {
                steps.append(String(SpokenStepText.written(written).prefix(maxStepCharacters)))
                writtenByHelper += 1
            } else {
                steps.append(String(sentence.trimmed.prefix(maxStepCharacters)))
            }
        }
        return SpokenSteps(steps: steps, writtenByHelper: writtenByHelper)
    }
}
