import Foundation

/// Fields allowed beside a meal photo the on-device model reads (owner, 2026-12-12).
///
/// Built by the app's `MealPhotoRecognizer` when the person taps "Identify from photo", and consumed
/// by `AIProviders`' `FoundationMealPhotoReader`. The picture itself is not a field: it is handed to
/// the reader beside this value, for the one call, and only ever under ``AICapabilityTier/picture``,
/// which cannot leave the device. The audit log records that a photo was read, as the field name
/// `mealPhoto`, never the picture or the typed words.
///
/// A separate file from `AIContextPayload.swift`, where the text payloads live; the same contract.
public struct MealPhotoPayload: AIContextPayload {
    /// Frozen English token, **DO NOT LOCALIZE**. Audit-log key; never rendered. See
    /// ``AIContextPayload/payloadKind``.
    public let payloadKind = "meal-photo"
    /// What the person calls the meal, cleaned by ``cleanedName(_:)``; nil when they typed nothing.
    public let mealName: String?
    /// The language the person may have typed the name in. English by default, which adds nothing to
    /// the prompt or the audit row.
    public let promptLanguage: AIPromptLanguage

    /// The longest name that reaches the model. A dish's name is a few words; more is not a name.
    public static let maximumNameLength = 80

    /// The audit log's field names: the photo always, the name only when one was typed.
    public var includedFieldNames: [String] {
        ["mealPhoto"] + (mealName == nil ? [] : ["mealName"]) + promptLanguage.includedFieldNames
    }

    /// A payload for one photo. `mealName` is cleaned here, so no caller can hand over a raw field.
    public init(mealName: String?, promptLanguage: AIPromptLanguage = .english) {
        self.mealName = mealName.flatMap(Self.cleanedName(_:))
        self.promptLanguage = promptLanguage
    }

    /// `text` as one short line the prompt can quote: line breaks and control characters become
    /// spaces, quotation marks go (the prompt puts its own around the name), runs of spaces
    /// collapse, and it stops at ``maximumNameLength`` characters. Nil when nothing is left.
    ///
    /// The name is typed by a person and goes into a prompt, so it must not be able to end its own
    /// quotation or add a line of its own.
    public static func cleanedName(_ text: String) -> String? {
        let quotes: Set<Character> = ["\"", "\u{201C}", "\u{201D}", "\u{201E}", "\u{00AB}", "\u{00BB}"]
        let spaced = text.prefix(maximumNameLength * 4).map { character -> Character in
            let isControl = character.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
            return isControl || character.isNewline || quotes.contains(character) ? " " : character
        }
        let words = String(spaced).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let name = String(words.prefix(maximumNameLength)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }
}
