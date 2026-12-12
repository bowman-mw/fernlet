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
    ///   - isPage: The text is a web page's, where what stands around the method ("Related: …") reads as steps
    ///     too: only the steps from the model's first to its last are put back.
    public static func restored(_ model: [String], from read: [String], isPage: Bool = false) -> [String] {
        guard !model.isEmpty, !read.isEmpty else { return model }
        var own: [String: String] = [:]
        for step in read.prefix(RecipeWebImporter.maxImportedSteps) where !key(step).isEmpty { own[key(step)] = own[key(step)] ?? step }
        let steps = model.prefix(RecipeWebImporter.maxImportedSteps)
        let isAll = steps.allSatisfy { own[key($0)] != nil }
        let given = Set(steps.map(key))
        let found = read.prefix(RecipeWebImporter.maxImportedSteps).indices.filter { given.contains(key(read[$0])) }
        if isPage, isAll, let first = found.first, let last = found.last { return Array(read[first...last]) }
        return isAll ? Array(read.prefix(RecipeWebImporter.maxImportedSteps)) : steps.flatMap { step in own[key(step)].map { [$0] } ?? run(of: read, saying: step) ?? [step] }
    }

    /// The text's own steps one after another that say just what the model gave as one step; nil when none do.
    private static func run(of read: [String], saying step: String) -> [String]? {
        let wanted = key(step)
        let keys = read.prefix(RecipeWebImporter.maxImportedSteps).map { key($0) }
        guard !wanted.isEmpty, let start = keys.indices.first(where: { !keys[$0].isEmpty && wanted.hasPrefix(keys[$0]) }) else { return nil }
        var said = ""
        for index in start..<keys.count {
            said += keys[index]
            if said == wanted { return Array(read[start...index]) }
            guard wanted.hasPrefix(said) else { return nil }
        }
        return nil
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
