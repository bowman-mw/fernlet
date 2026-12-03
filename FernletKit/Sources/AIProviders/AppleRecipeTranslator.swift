// AppleRecipeTranslator.swift
// AIProviders
//
// Apple's Translation framework, on the phone (owner pick 1, 2026-12-02). The one file that imports it.
//
// The high-fidelity strategy (iOS 26.4) uses Apple Intelligence's own models, which are there once Apple
// Intelligence is on: no language download, no screen of Apple's, no prompt. A session made with
// `installedSource` can never ask for a download; it throws instead. `LanguageAvailability` is asked
// first, so text is only ever handed over when the languages are already on the phone.
//
// Apple documents that the text is processed on the device, and that Apple may collect that the app
// used the framework and between which languages, never the text (Docs/No-Tracking-Wall.md §4).

import Foundation
import AIContext
import FernletDomainModel
#if canImport(Translation)
import Translation
#endif

/// Apple's on-device translation as a ``RecipeTranslating``. See the file header.
public nonisolated struct AppleRecipeTranslator: RecipeTranslating {
    /// On the phone: the same destination as every on-device model call.
    public var destination: AIDestination { .onDeviceFoundationModels }

    /// A translator. It holds no state; each call makes its own session.
    public init() {}

    /// Whether the languages are already on this phone.
    public func standing(from source: String, to target: String) async -> RecipeTranslatorStanding {
        #if canImport(Translation)
        guard #available(iOS 26.4, macOS 26.4, *) else { return .unavailable(.systemTooOld) }
        let status = await LanguageAvailability(preferredStrategy: .highFidelity)
            .status(from: Locale.Language(identifier: source), to: Locale.Language(identifier: target))
        switch status {
        case .installed: return .ready
        case .supported: return .unavailable(.notInstalled)
        case .unsupported: return .unavailable(.unsupportedLanguage)
        @unknown default: return .unavailable(.unsupportedLanguage)
        }
        #else
        return .unavailable(.unsupportedLanguage)
        #endif
    }

    /// `lines` in `target`, one for one. Throws what the framework throws, and
    /// ``RecipeTranslationMismatch`` when a line has no answer.
    public func translate(_ lines: [String], from source: String, to target: String) async throws -> [String] {
        guard !lines.isEmpty else { return [] }
        #if canImport(Translation)
        guard #available(iOS 26.4, macOS 26.4, *) else { throw RecipeTranslationMismatch() }
        let session = TranslationSession(
            installedSource: Locale.Language(identifier: source), target: Locale.Language(identifier: target),
            preferredStrategy: .highFidelity)
        let requests = lines.enumerated().map {
            TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset))
        }
        let answers = try await session.translations(from: requests)
        var translated = [String?](repeating: nil, count: lines.count)
        // R2: one answer per line asked for.
        for answer in answers.prefix(lines.count) {
            guard let id = answer.clientIdentifier.flatMap(Int.init), lines.indices.contains(id) else { throw RecipeTranslationMismatch() }
            translated[id] = answer.targetText
        }
        let whole = translated.compactMap(\.self)
        guard whole.count == lines.count else { throw RecipeTranslationMismatch() }
        return whole
        #else
        throw RecipeTranslationMismatch()
        #endif
    }
}
