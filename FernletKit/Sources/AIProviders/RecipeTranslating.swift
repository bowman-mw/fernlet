// RecipeTranslating.swift
// AIProviders
//
// Who translates a recipe (owner picks 2026-12-02). One seam: today the only translator is Apple's, on
// the phone (``AppleRecipeTranslator``). The owner asked that an external model stay possible in a later
// phase ("Leave the option open for external ai to do the transaltion"): it would be a second
// conformance here, with its own ``RecipeTranslating/destination``, behind the gate every other external
// destination passes. None is built, and nothing in this file sends text anywhere.

import Foundation
import AIContext
import FernletDomainModel

/// Whether a translator can translate from one language into another right now.
public nonisolated enum RecipeTranslatorStanding: Equatable, Sendable {
    /// It can, with nothing to download and nothing to ask the person.
    case ready
    /// It can't, and why. The review then asks the person to copy the translated caption over.
    case unavailable(Reason)

    /// Why a recipe can't be translated on this phone.
    public enum Reason: Equatable, Sendable {
        /// Fernlet's AI is off.
        case off
        /// The system is older than the translator needs (iOS 26.4).
        case systemTooOld
        /// The languages aren't on this phone (no Apple Intelligence, or a pack would be downloaded).
        case notInstalled
        /// The translator doesn't know the pair of languages.
        case unsupportedLanguage
        /// It was asked and failed, or took too long.
        case failed
    }
}

/// Translates lines of a recipe. See the file header.
public protocol RecipeTranslating: Sendable {
    /// Where the lines go to be translated.
    nonisolated var destination: AIDestination { get }
    /// Whether it can translate from `source` into `target` right now. Never asks the person anything.
    nonisolated func standing(from source: String, to target: String) async -> RecipeTranslatorStanding
    /// `lines` in `target`, one for one and in order.
    nonisolated func translate(_ lines: [String], from source: String, to target: String) async throws -> [String]
}

/// A translator's answer that is not one line for each line it was given.
public nonisolated struct RecipeTranslationMismatch: Error {}
