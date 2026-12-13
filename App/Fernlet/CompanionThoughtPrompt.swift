// CompanionThoughtPrompt.swift
// Fernlet
//
// The words the on-device model is given for the companion's thought on Home (2026-12-12). The prompt used
// to call the companion "Fernlet" and hand over raw tokens ("moodTrend: needs gentleness") with third-person
// notes about the person ("stated goals are not backed by sustained day-to-day engagement"). It now says the
// companion's own name and a few plain facts. The tokens are frozen (`DerivedSignalFactory`,
// `LocalizationBoundaryTests`), so they are put into words HERE, at the prompt, and nowhere else.
//
// Every string is English prompt vocabulary, never display copy: what comes back is written in the app's
// language by the line `AIPromptLanguage` adds.

import Foundation
import AIContext
import FernletDomainModel

/// Builds the companion thought's prompt from its payload. See the file header. Pure, so tests read every
/// word without a model.
nonisolated enum CompanionThoughtPrompt {
    /// Who is speaking and how, then, outside English, the reply-language line.
    static func instructions(for payload: CompanionThoughtPayload) -> String {
        AIPromptLanguage.joined(
            """
            You are \(payload.companionName), a small kind creature who keeps someone company in an app. \
            You say one thing to them, out loud.
            One sentence, under 20 words, plain everyday words, speaking to them as "you".
            Base it only on the facts listed. Do not repeat the facts like a report, and never use your own name.
            No advice, no instructions, no medical words, no poetic language.
            """,
            payload.promptLanguage.replyInstruction
        )
    }

    /// The facts, one a line; nil when no signal can be said in words, and the model is not asked.
    static func prompt(for payload: CompanionThoughtPayload) -> String? {
        let noticed = payload.signalSummaries.compactMap(fact)
        guard !noticed.isEmpty else { return nil }
        let today = payload.journalTagLabel.flatMap(FeelingTag.init(rawValue:)).map(todayFact)
        return (["What you noticed:"] + noticed + [today].compactMap { $0 }).joined(separator: "\n")
    }

    /// One derived signal as a plain sentence, or nil for one the thought has no use for: the nutrient
    /// counts, "insufficient data", and any value this build does not know (never the raw token).
    static func fact(for signal: AISignalSummary) -> String? {
        switch signal.signalName {
        case "moodTrend": moodFacts[signal.value]
        case "energyTrend": energyFacts[signal.value]
        case "eatingPattern": eatingFacts[signal.value]
        case "progressionTrend": movementFacts[signal.value]
        case "intensityReadiness": readinessFacts[signal.value]
        default: nil
        }
    }

    /// What the person said of today with a journal mood.
    static func todayFact(_ tag: FeelingTag) -> String {
        switch tag {
        case .bright: "Today they said they feel great."
        case .good: "Today they said they feel good."
        case .neutral: "Today they said they feel okay."
        case .quiet: "Today they said they feel quiet."
        case .tired: "Today they said they feel tired."
        case .hard: "Today they said the day feels hard."
        }
    }

    // MARK: - The signals' values in words (keys: FROZEN tokens of `DerivedSignalFactory`)

    private static let moodFacts = [
        "improving": "Their mood has been getting better.",
        "declining": "Their mood has been a little lower lately.",
        "steady": "Their mood has been steady.",
        "needs gentleness": "They have had some hard days lately."
    ]
    private static let energyFacts = [
        "low": "Their energy has been low.",
        "rising": "Their energy has been going up.",
        "dipping": "Their energy has been going down a little.",
        "steady": "Their energy has been steady."
    ]
    private static let eatingFacts = [
        "light": "They have written down only a few meals lately.",
        "protein-forward": "They have been eating plenty of protein.",
        "inconsistent": "Some days they eat many small meals and some days only a few.",
        "consistent": "They have been eating regularly."
    ]
    private static let movementFacts = [
        "building": "They have been moving more lately.",
        "deloading": "They have been moving less lately.",
        "steady": "They have been moving about as much as before."
    ]
    private static let readinessFacts = [
        "needs rest": "Today they said they feel unwell.",
        "ready for light": "Their body could use an easy day.",
        "ready for moderate": "They are ready to move today.",
        "ready for hard": "They are rested and ready to move."
    ]
}
