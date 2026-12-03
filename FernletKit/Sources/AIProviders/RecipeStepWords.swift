// RecipeStepWords.swift
// AIProviders
//
// The text's own words for the steps a model read from it (2026-12-03). The on-device model gives a step
// back with its marks changed ("30°-35° minutes", "1--2 minutes") and now and then drops one, where the
// line-by-line reader has every step as it was written. Pure text: the caller decides when to ask.

import Foundation
import FernletDomainModel

/// Puts a text's own step words back. See the file header.
public nonisolated enum RecipeStepWords {
    /// The steps the model gave with each that only differs from a step of the text in its marks or figures
    /// replaced by that step; all the text's steps when every one of the model's is one of them, so that none
    /// is dropped.
    ///
    /// - Parameters:
    ///   - model: The model's steps.
    ///   - read: The line-by-line reader's steps of the same text.
    public static func restored(_ model: [String], from read: [String]) -> [String] {
        guard !model.isEmpty, !read.isEmpty else { return model }
        var own: [String: String] = [:]
        for step in read.prefix(RecipeWebImporter.maxImportedSteps) where !key(step).isEmpty { own[key(step)] = own[key(step)] ?? step }
        let steps = model.prefix(RecipeWebImporter.maxImportedSteps)
        let isAll = steps.allSatisfy { own[key($0)] != nil }
        return isAll ? Array(read.prefix(RecipeWebImporter.maxImportedSteps)) : steps.map { own[key($0)] ?? $0 }
    }

    /// The notes of a recipe the model read: its own, else the ones the line-by-line reader keeps.
    public static func notes(_ model: String, from read: String) -> String {
        model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? read : model
    }

    /// A step as it is compared: its letters alone.
    private static func key(_ step: String) -> String {
        LanguagePack.folded(step).filter(\.isLetter)
    }
}
