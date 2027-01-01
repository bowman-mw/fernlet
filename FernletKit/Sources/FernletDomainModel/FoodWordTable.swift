//
//  FoodWordTable.swift
//  FernletDomainModel
//
//  One language's food words → the English words the USDA catalog names the foods by (localization
//  plan §5.3, owner 2026-12-02).
//

import Foundation

/// One language's food words and phrases, each mapped to the English words the catalog's names use
/// ("judia verde" → "green bean"), with the readings that differ between its countries kept apart.
///
/// A matching input only: "pollo asado" is SEARCHED as "chicken roasted" and nothing is stored or
/// shown in English because of it. The engine is ``FoodQueryTranslation``.
///
/// - Keys are in ``LanguagePack/folded(_:)`` form, one to ``maximumPhraseWords`` words, and the longest
///   phrase wins. A plural reaches its singular through the pack's plural rules.
/// - A value is never itself a key, so reading a text twice changes nothing; an empty value drops the
///   word ("picado").
/// - A word two countries read differently (a Spanish "tortilla" is an omelet, a Mexican one is corn)
///   stands in ``regional`` under each country, never in ``common``.
public nonisolated struct FoodWordTable: Sendable {
    /// The most words one key may have.
    public static let maximumPhraseWords = 4

    /// The readings that hold in every country.
    public let common: [String: String]
    /// The readings of one country, by its region code ("ES", "MX"). They win over ``common``.
    public let regional: [String: [String: String]]
    /// Region codes read as another's ("419", Latin America, as "MX").
    public let regionAliases: [String: String]
    /// The region an app localization without one means (`es` is Spain's Spanish).
    public let defaultRegion: String

    /// Readings that hold only for a word as it is spelled, lowercase with its marks: for a language where
    /// folding makes two foods one (Vietnamese "bơ" butter, "bò" beef). They win over the folded tables.
    public let marked: [String: String]

    /// ``common`` with each region's readings over it, merged once.
    private let merged: [String: [String: String]]
    /// The one-word keys of ``merged`` in order, for a word still being typed.
    private let sortedWords: [String: [String]]

    /// A table; see the type's doc for the rules its words keep.
    public init(
        common: [String: String], regional: [String: [String: String]],
        regionAliases: [String: String] = [:], defaultRegion: String, marked: [String: String] = [:]
    ) {
        self.common = common
        self.regional = regional
        self.regionAliases = regionAliases
        self.defaultRegion = defaultRegion
        self.marked = marked
        var merged: [String: [String: String]] = [defaultRegion: common]
        // R2: bounded by the table's regions, a handful.
        for (region, words) in regional {
            merged[region] = common.merging(words) { _, own in own }
        }
        self.merged = merged
        sortedWords = merged.mapValues { words in words.keys.filter { !$0.contains(" ") }.sorted() }
    }

    /// The region whose readings an app localization ("es", "es-MX", "es-419") takes.
    public func region(forLocalization localization: String?) -> String {
        guard let code = localization.flatMap({ Locale(identifier: $0).region?.identifier }) else { return defaultRegion }
        let region = regionAliases[code] ?? code
        return merged[region] == nil ? defaultRegion : region
    }

    /// Every word and phrase in force in `region`.
    public func words(inRegion region: String) -> [String: String] {
        merged[region] ?? merged[defaultRegion] ?? common
    }

    /// Every phrase that holds one of `connectors` inside it ("cafe con leche"), longest first, so a meal
    /// is never split in the middle of a food the table reads whole.
    func phrases(containing connectors: Set<String>) -> [String] {
        let all = Set(common.keys).union(regional.values.flatMap(\.keys))
        return all.filter { phrase in
            phrase.split(separator: " ").dropFirst().dropLast().contains { connectors.contains(String($0)) }
        }.sorted { ($0.count, $1) > ($1.count, $0) }
    }

    /// The shortest one-word key that begins with `prefix` in `region`, first in order among equals: the
    /// word someone part-way through typing it most likely means. Nil when none does.
    /// R2: a binary search, then only the keys that share the prefix.
    func completion(of prefix: String, inRegion region: String) -> String? {
        guard let words = sortedWords[region] ?? sortedWords[defaultRegion] else { return nil }
        var low = 0
        var high = words.count
        while low < high {
            let middle = (low + high) / 2
            if words[middle] < prefix { low = middle + 1 } else { high = middle }
        }
        return words[low...].prefix { $0.hasPrefix(prefix) }.min { $0.count < $1.count }
    }
}
