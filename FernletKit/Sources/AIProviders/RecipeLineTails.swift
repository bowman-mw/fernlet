// RecipeLineTails.swift
// AIProviders
//
// What a recipe line writes behind its food that the closed list of kinds (`RecipeLineKinds`) does not hold (2026-12-03):
// "cheese, cottage", "noodles (zucchini)", "steak (ribeye)", "eggs (whites only)". The reader leaves such a tail out of the
// name, and the plain food was bound and said to be sure. The tail is put before the name, and behind it where the owner
// words the food so; a row that says both is the food. When none does and the tail's words are words foods are named by, the
// plain row is one to check. A preparation, a note, a size or a shape is no kind, and stays so.
//
// FROZEN ENGLISH MATCHING INPUTS, pinned by `LocalizationBoundaryTests`.

import Foundation
import FernletDomainModel
import FoodCatalog

/// Reads the tails of a line that no closed list reads.
nonisolated enum RecipeLineTails {
    /// Words of a note: what the food is for, where, or how much.
    static let noteOpeners: Set<String> = [
        "for", "to", "in", "on", "at", "if", "per", "see", "into", "until", "about", "approx", "approximately", "divided", "cut", "plus", "then", "when", "depending",
        "according", "no", "not", "without", "less", "more", "each", "note", "recipe", "optional", "adjust", "add", "do", "don", "make", "making", "so", "that", "which", "it", "they",
        "up", "enough", "around", "roughly", "equivalent", "equal", "aka", "called", "bought", "store", "from", "with", "be", "will", "this", "these", "above", "below", "total", "also", "packed"
    ]
    /// Words that make a tail a note wherever they stand: what is done with a part of the food.
    static let noteWords: Set<String> = [
        "removed", "discarded", "reserved", "intact", "attached", "off", "on", "out", "taste", "serve", "serving", "garnish", "needed", "desired", "preference", "optional",
        "room", "temp", "temperature", "separated", "apart", "time", "day", "days", "night", "overnight", "ahead", "soak", "hour", "hours", "minute", "minutes", "second", "seconds", "week", "month", "recipe", "link", "note", "notes", "inch", "cm", "total", "above", "below", "into", "if", "not", "you", "your", "color", "colour", "colors", "colours", "size", "brand"
    ]
    /// Words that open a kind said as an aside, left out with ``RecipeLineKinds/fillers``.
    static let asides: Set<String> = ["eg", "e", "g", "ie", "mine", "am", "im", "ive", "have", "had", "love", "prefer", "recommend", "go", "went", "such"]
    /// Parts of a food, which a line says what it does with.
    static let parts: Set<String> = [
        "seed", "stem", "skin", "peel", "rind", "core", "pit", "bone", "shell", "tail", "leave", "leaf", "green", "top", "end", "rib", "membrane", "juice", "zest", "liquid", "brine",
        "water", "half", "halve", "quarter", "piece", "chunk", "bite", "thick", "thin", "long", "tip", "root", "base", "side", "edge", "fat"
    ]
    /// Most words of a tail read.
    static let maximumWords = 4
    /// Most tails of one line looked up.
    static let maximumTails = 2

    /// The tails of `line` that say something the closed lists do not know and `row`'s name does not say, each its own words.
    static func unread(in line: String, name: String, row: FoodItem) -> [[String]] {
        let named = Set(FoodWordStem.letters(of: name).map(FoodWordStem.of)), said = FoodWordStem.stems(in: row.name)
        let found = RecipeLineKinds.tails(of: line).prefix(RecipeLineKinds.maximumTails).compactMap { tail -> [String]? in
            guard let words = kind(of: tail, named: named), !Set(words.map(FoodWordStem.of)).isSubset(of: said) else { return nil }
            return words
        }
        return Array(found.prefix(maximumTails))
    }

    /// The words of a tail that may be a kind of a food named by `named`, or nil for a note, a preparation, a size or a shape.
    private static func kind(of tail: String, named: Set<String>) -> [String]? {
        let all = RecipeLineKinds.words(of: tail.filter { $0 != "'" && $0 != "\u{2019}" })
        guard all.allSatisfy({ !noteOpeners.contains($0) && !noteWords.contains($0) }) else { return nil }
        // "(or agave)" is another food, as "butter (or oil)" is; so is the rest of a list the name is the first of ("ribeye
        // steaks" of "steaks: ribeye, sirloin or fillet").
        guard all.first != "or", !all.contains("or") || named.count <= 1 else { return nil }
        let opened = Array(all.drop { RecipeLineKinds.fillers.contains($0) || asides.contains($0) })
        // "Cheddar or Swiss" is the first of them.
        let words = Array(opened.prefix { $0 != "or" })
        guard !words.isEmpty, !words.contains(where: RecipeLineKinds.isAFigure),
              words.allSatisfy({ !$0.contains(where: \.isNumber) }) else { return nil }
        let kept = words.filter { !RecipeLineKinds.fillers.contains($0) && !named.contains(FoodWordStem.of($0)) && !isPassing($0) }
        // "Steak, seasoning" is no seasoning; "sugar (monk fruit)" may be the sweetener.
        let tail = kept.joined(separator: " ")
        guard !kept.isEmpty, kept.count <= maximumWords, !RecipeSeasonings.isSeasoning(named: tail) || RecipeCountsNothing.isSweetener(named: tail) else { return nil }
        return kept
    }

    /// Whether a word is how a food is cut, cleaned or kept, a part of it, or what it is sold in.
    private static func isPassing(_ word: String) -> Bool {
        let stem = FoodWordStem.of(word)
        return RecipeLineKinds.isPreparation(word) || RecipeLineFoods.preparation.contains(word) || RecipeLineFoods.adverbs.contains(word)
            || RecipeFoodWords.shapes.contains(stem) || RecipeFoodWords.sizeChanging.contains(word) || RecipeFoodWords.changingDescriptors.contains(word) || parts.contains(stem)
            || RecipeFoodWords.noun(of: stem) != nil || RecipeUnit.englishSpellings[word] != nil || isDone(word)
    }

    /// Whether a tail only says how a food was cut or cooked ("ground"), which a row may be filed by.
    static func isOnlyAForm(_ words: [String]) -> Bool { words.allSatisfy(RecipeFoodWords.nameless.contains) }

    /// Whether a word says what was done with the food ("zested", "shelled").
    private static func isDone(_ word: String) -> Bool { word.count > shortestDone && word.hasSuffix("ed") }

    /// Letters a word that says what was done has more than.
    static let shortestDone = 4

    /// Whether a tail's words are words foods are named by: a row or product of the head food says them too, the owner words a
    /// food so, or they are a food.
    static func namesAFood(_ words: [String], name: String, catalog: FoodCatalog, match: ([String]) -> RecipeFoodMatch?) -> Bool {
        let tail = words.joined(separator: " "), index = catalog.referenceIndex()
        if RecipeFoodWording.countsNothing(tail) || RecipeFoodWording.entry(for: tail) != nil { return true }
        guard let head = RecipeFoodMatcher.contentWords(name).last else { return false }
        let stems = [FoodWordStem.of(head)] + words.map(FoodWordStem.of)
        if !index.rows(sayingAll: stems).isEmpty { return true }
        let query = tail + " " + head
        if catalog.packagedFoods(for: query, maxNameCharacters: query.count * 2 + maximumBeside, limit: maximumProducts)
            .contains(where: { FoodWordStem.stems(in: $0.name).isSuperset(of: stems) }) { return true }
        guard words.contains(where: index.namesAFood), let found = match(words) else { return false }
        return !found.isAdjusted && found.kind != .packaged
    }

    /// Characters a product's name may say beside a tail and its food, and most products looked at.
    static let maximumBeside = 24
    static let maximumProducts = 8
}
