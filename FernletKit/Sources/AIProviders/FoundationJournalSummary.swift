import Foundation
import AIContext
import FernletDomainModel
import FoundationModels

/// On-device AI stage for the journal → Core Memory summary (owner decision 2026-09-23: a journal
/// entry is summarized into Core Memory, never copied).
///
/// The model contributes one thing: a short note, in its own words, of what an entry was about. It
/// receives the entry and nothing else — a `JournalSummaryPayload` built by the app store from the
/// plaintext it already holds at append time; no Tier-2 memory, no health data, no other entry, and
/// no handle to the sealed journal store (this module cannot name one). CODE then decides whether
/// the reply may be stored: `JournalMemorySummaryPolicy` rejects a reply that is empty, runs past its
/// bound, uses diagnostic language, reads as a refusal, or reproduces the entry (verbatim, a prefix, or
/// an excerpt). A rejected reply is dropped, never repaired, and the caller's emotion-only memory stands.
///
/// **Why plain text and the rewriting guardrails (owner, 2026-12-19).** Asked for a `@Generable` line, iOS
/// 27's model refused ordinary sad entries (a parent's death, a hangover: 6 of 6, 2026-12-12) and was vague
/// about the rest. Apple's guardrails for transforming the person's own text,
/// `permissiveContentTransformations`, work for plain-text replies only. With them and this wording, 16 of
/// 16 fresh answers came back, and they say what happened and who was there. That is the owner's choice:
/// the accepted line, names included, syncs with Core Memory.
///
/// Routing goes through the shipped `FernletAIGate` at the payload's pinned tier and invocation
/// class — `light` (never leaves the device) and ambient (falls back in the sleepy band) — so the
/// gate caps by device capability, applies the daily budget, and charges exactly one call. A `nil`
/// gate result (off / resting / sleepy / incapable) returns `nil` without touching the model.
///
/// Every model call is recorded in `AIAuditLog` (payload kind + the field NAME `entryText`, never
/// the entry or the reply): a reply the policy rejects is recorded as `.fellBack`, not `.succeeded`,
/// and session errors are audited and then rethrown. There is deliberately NO retry: a retry record
/// would have to hold the entry's text, and the AI retry queue rides the synced blob. MainActor by
/// the module's default isolation.
public enum FoundationJournalSummaryModel {

    /// Summarizes one journal entry for Core Memory. Returns the ACCEPTED summary — already through
    /// `JournalMemorySummaryPolicy` — or `nil` when AI did not run or its reply was rejected; the
    /// caller then keeps the emotion-only memory it already stored. Session errors are audited and
    /// rethrown.
    public static func summarize(_ payload: JournalSummaryPayload, gate: FernletAIGate) async throws -> String? {
        guard !payload.entryText.isEmpty else { return nil }
        guard let destination = gate.dispatch(
            tier: JournalSummaryPayload.capabilityTier,
            userInvoked: JournalSummaryPayload.isUserInvoked
        ) else { return nil }
        return try await respond(to: payload, destination: destination)
    }

    /// The session instructions: one line that finds the day again, from the page alone — then, outside
    /// English, the line saying which language to write the memory in and how to address the person
    /// (``AIPromptLanguage/replyInstruction``). The memory list is read by the person, so the line is
    /// in their language.
    nonisolated static func instructions(for payload: JournalSummaryPayload) -> String {
        AIPromptLanguage.joined(baseInstructions, payload.promptLanguage.replyInstruction)
    }

    /// The English instructions every language shares, byte for byte as measured on iOS 27's model
    /// (2026-12-12), with the prompt's label and ``options``.
    nonisolated private static let baseInstructions = """
    Shorten one page of someone's private diary to a single line, so they can find that day again later.
    Keep what happened and who was there. Use only what the page says. Never add a person, a place, a feeling or a detail that is not on the page.
    Under 15 words, past tense, starting with a verb. Change the wording so it is not a copy.
    Do not name an illness, a medicine or a diagnosis. Do not give advice or an opinion.
    """

    /// A steady, short reply: the line is under 15 words, and a longer one would be refused anyway.
    nonisolated private static let options = GenerationOptions(temperature: 0.3, maximumResponseTokens: 60)

    /// The prompt: the entry is the LAST block, so a line break inside it cannot forge a section
    /// that follows.
    private static func prompt(for payload: JournalSummaryPayload) -> String {
        """
        Diary page:
        \(payload.entryText)
        """
    }

    /// Records one outcome in the device-local audit log — the payload kind and field NAMES only.
    private static func audit(
        _ payload: JournalSummaryPayload,
        destination: AIDestination,
        outcome: AIAuditOutcome
    ) async {
        await AIAuditLog.shared.record(
            payloadKind: payload.payloadKind,
            destination: destination,
            modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
            includedFields: payload.includedFieldNames,
            outcome: outcome
        )
    }

    /// One plain-text call on a fresh session, then the acceptance policy against the entry.
    private static func respond(
        to payload: JournalSummaryPayload,
        destination: AIDestination
    ) async throws -> String? {
        let session = LanguageModelSession(
            model: SystemLanguageModel(guardrails: .permissiveContentTransformations),
            instructions: instructions(for: payload)
        )
        do {
            let response = try await AIModelDeadline.run(AIModelDeadline.background) {
                try await session.respond(to: prompt(for: payload), options: options)
            }
            let accepted = JournalMemorySummaryPolicy.accepted(response.content, entryText: payload.entryText)
            await audit(payload, destination: destination, outcome: accepted == nil ? .fellBack : .succeeded)
            return accepted
        } catch {
            await audit(payload, destination: destination, outcome: AIAuditOutcome.fromModelError(error))
            throw error
        }
    }
}
