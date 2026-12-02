import Foundation

/// The acceptance test an AI-written Home thought must pass before Home shows it (state-machine map
/// 2026-12-01, `launch-ai#1`; the owner's pick of the same day).
///
/// The launch asks the on-device model for one gentle observation on the first open of the day. Its
/// INPUT was already screened (`MemoryAgent` filters the memory context), but its OUTPUT was stored as
/// written: no length bound and no diagnostic-language screen. Now the reply is tidied the way a
/// journal memory's is (one line, no wrapping quotation marks) and kept only when it is at most
/// ``maxCharacters`` long and passes ``DiagnosticLanguage`` (every language pack's clinical terms). A
/// rejected thought is dropped, never repaired: the caller uses the fixed (non-AI) thought and audits
/// the call as a fallback.
///
/// A caseless enum of pure, nonisolated functions — no state, safe from any isolation domain.
public nonisolated enum CompanionThoughtPolicy {
    /// The longest thought kept, in characters: the prompt asks for under 20 words, and Home's thought
    /// bubble is sized for one or two short sentences.
    public static let maxCharacters = 140

    /// The thought Home may show — trimmed, collapsed to one line, and unwrapped from any quotation
    /// marks — or `nil` when the reply is empty, has no words, runs past ``maxCharacters``, or uses
    /// diagnostic language.
    public static func accepted(_ candidate: String) -> String? {
        let thought = JournalMemorySummaryPolicy.collapsedToOneLine(candidate)
        guard !thought.isEmpty, thought.count <= maxCharacters else { return nil }
        guard !JournalMemorySummaryPolicy.words(in: thought).isEmpty else { return nil }
        guard !DiagnosticLanguage.contains(thought) else { return nil }
        return thought
    }
}
