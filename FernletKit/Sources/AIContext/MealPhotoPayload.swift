import Foundation

/// Fields allowed beside a meal photo the on-device model reads (owner, 2026-12-12).
///
/// Built by the app's `MealPhotoRecognizer` when the person taps "Identify from photo", and consumed
/// by `AIProviders`' `FoundationMealPhotoReader`. The picture itself is not a field: it is handed to
/// the reader beside this value, for the one call, and only ever under ``AICapabilityTier/picture``,
/// which cannot leave the device. The audit log records that a photo was read, as the field name
/// `mealPhoto`, never the picture or the typed words.
///
/// A place may go with it as a hint (owner, 2026-12-14): the name of the place the person is at and up to
/// five meals they logged there (``MealPhotoPlaceHint``). The app decides it, in memory, for this one call; it
/// is never saved or shown, and the audit log names only the fields `placeName` and `placeMeals`.
///
/// A separate file from `AIContextPayload.swift`, where the text payloads live; the same contract.
public struct MealPhotoPayload: AIContextPayload {
    /// Frozen English token, **DO NOT LOCALIZE**. Audit-log key; never rendered. See
    /// ``AIContextPayload/payloadKind``.
    public let payloadKind = "meal-photo"
    /// What the person calls the meal, cleaned by ``cleanedName(_:)``; nil when they typed nothing.
    public let mealName: String?
    /// The place the person is at, as a hint; nil when there is none to give.
    public let place: MealPhotoPlaceHint?
    /// The language the person may have typed the name in. English by default, which adds nothing to
    /// the prompt or the audit row.
    public let promptLanguage: AIPromptLanguage

    /// The longest name that reaches the model. A dish's name is a few words; more is not a name.
    public static let maximumNameLength = 80

    /// The audit log's field names: the photo always, the name only when one was typed, and the place's
    /// field names only when a place went with it. Never the name of the place or its meals.
    public var includedFieldNames: [String] {
        ["mealPhoto"] + (mealName == nil ? [] : ["mealName"]) + (place?.includedFieldNames ?? [])
            + promptLanguage.includedFieldNames
    }

    /// A payload for one photo. `mealName` is cleaned here, so no caller can hand over a raw field (the
    /// place cleans its own words, ``MealPhotoPlaceHint/init(name:mealNames:)``).
    public init(mealName: String?, place: MealPhotoPlaceHint? = nil, promptLanguage: AIPromptLanguage = .english) {
        self.mealName = mealName.flatMap(Self.cleanedName(_:))
        self.place = place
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

/// The place a meal photo was taken at, as a hint for the on-device model (owner, 2026-12-14): its name
/// and up to ``maximumMeals`` meals the person logged there, newest first.
///
/// Built by the app, in memory, only at a place Fernlet already knows or a restaurant the person just
/// arrived at, from a precise and recent reading, with that place's own switch on, and never in a decoy.
/// The name may be Apple's (held in memory only); it reaches the model and nothing else: it is never
/// saved, never shown, and the audit log names the fields, never their words.
public struct MealPhotoPlaceHint: Sendable, Equatable {
    /// The most meals named beside the place.
    public static let maximumMeals = 5

    /// The place's name, cleaned by ``MealPhotoPayload/cleanedName(_:)``.
    public let name: String
    /// Meals logged there, newest first: cleaned, each once (case aside), at most ``maximumMeals``.
    public let mealNames: [String]

    /// A place called `name` where `mealNames` (newest first) were logged; nil when the name cleans to
    /// nothing, because a place with no name is no hint.
    public init?(name: String, mealNames: [String]) {
        guard let cleaned = MealPhotoPayload.cleanedName(name) else { return nil }
        self.name = cleaned
        var seen: Set<String> = []
        var kept: [String] = []
        for meal in mealNames.prefix(Self.maximumMeals * 4) {
            guard kept.count < Self.maximumMeals, let clean = MealPhotoPayload.cleanedName(meal),
                  seen.insert(clean.lowercased()).inserted else { continue }
            kept.append(clean)
        }
        self.mealNames = kept
    }

    /// The audit log's field names for a place: its name always, its meals only when there are any.
    public var includedFieldNames: [String] {
        ["placeName"] + (mealNames.isEmpty ? [] : ["placeMeals"])
    }
}
