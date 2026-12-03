// RecipeFoodSpelling.swift
// AIProviders
//
// A recipe line's misspelt food word, corrected to the nearest word the catalog's reference rows say
// (2026-12-02): "parmesean" is parmesan, "brocolli" broccoli, "chicken breats" chicken breasts. The
// vocabulary is the reference rows' names only, because packaged products carry the same misspellings.
//
// Import only, and never a sure match: the row is one to check. The typed search still only ever OFFERS
// a spelling (`FoodSearchVocabulary`). The person's line is quoted as they wrote it.

import Foundation
import FernletDomainModel
import FoodCatalog

/// Corrects a recipe line's misspelt food words. Stateless; bounded by the reference vocabulary.
nonisolated enum RecipeFoodSpelling {
    /// Shortest word corrected.
    static let minimumLetters = 3
    /// How many reference names must say the word a name's own misspelling is corrected to.
    static let commonFloor = 5
    /// How many reference names say a very common word.
    static let veryCommon = 25
    /// Longest word that is corrected by one edit only; a longer one by two.
    static let oneEditLetters = 6
    /// Most corrections of one word tried.
    static let maximumCorrections = 3
    /// Most wordings tried for one line.
    static let maximumWordings = 6
    /// A word at least this many packaged products carry is a word of its own ("gochujang", "passata") …
    static let knownProductCount = 8
    /// … unless a reference word one edit away is carried by this many times as many ("mozarella").
    static let dominance = 15

    /// `words` with one or more misspelt words replaced, likeliest first; empty when every word is one
    /// the reference rows or many products say.
    static func corrections(of words: [String], in index: FoodReferenceIndex, catalog: FoodCatalog) -> [[String]] {
        var wordings: [[String]] = [[]]
        var isCorrected = false
        for word in words.prefix(RecipeFoodMatcher.maximumWords) {
            let nearest = corrections(of: word, in: index, catalog: catalog)
            if !nearest.isEmpty { isCorrected = true }
            let choices = nearest.isEmpty ? [word] : nearest
            wordings = Array(wordings.flatMap { begun in choices.map { begun + [$0] } }.prefix(maximumWordings))
        }
        return isCorrected ? wordings : []
    }

    /// The reference words `word` may be a misspelling of, nearest and then commonest first; empty when
    /// it is a word itself.
    static func corrections(of word: String, in index: FoodReferenceIndex, catalog: FoodCatalog) -> [String] {
        guard word.count >= minimumLetters, word.allSatisfy(\.isLetter) else { return [] }
        let isOnce = word.count > oneEditLetters && index.documentCount(of: word) == 1
        guard !index.knows(word) || isOnce || RecipeFoodWords.fillers.contains(FoodWordStem.of(word)) else { return [] }
        let limit = isOnce || word.count <= oneEditLetters ? 1 : 2
        let found = nearest(to: word, within: limit, in: index)
        guard let nearest = found.first else { return [] }
        // USDA misspells too: a word one name says, one letter from a common one ("bluberries").
        if isOnce, nearest.documents < commonFloor { return [] }
        let products = catalog.documentCount(of: word)
        if products >= knownProductCount {
            guard nearest.distance == 1, catalog.documentCount(of: nearest.term) >= dominance * products else { return [] }
        }
        return found.filter { $0.distance == nearest.distance }.prefix(maximumCorrections).map(\.term)
    }

    /// The reference words nearest `word` or its singular ("brests" to "breast"), fillers left out.
    private static func nearest(
        to word: String, within limit: Int, in index: FoodReferenceIndex
    ) -> [(term: String, documents: Int, distance: Int)] {
        let singular = FoodWordStem.of(word)
        var found = index.nearestWords(to: word, within: limit)
        if singular != word {
            found = (found + index.nearestWords(to: singular, within: limit)).sorted {
                $0.distance != $1.distance ? $0.distance < $1.distance : $0.documents > $1.documents
            }
        }
        return found.filter { candidate in
            !RecipeFoodWords.fillers.contains(FoodWordStem.of(candidate.term)) && isLikely(candidate.term, documents: candidate.documents, for: word)
        }
    }

    /// Whether a short word may be this correction: a three-letter word only with two letters swapped, a
    /// four-letter one with a letter missing, added or swapped, or changed to make a very common word.
    private static func isLikely(_ term: String, documents: Int, for word: String) -> Bool {
        if word.count > minimumLetters + 1 { return true }
        let isSwap = term.sorted() == word.sorted()
        if word.count == minimumLetters { return isSwap }
        guard term.first == word.first else { return isSwap }
        return isSwap || term.count != word.count || documents >= veryCommon
    }

    /// `words` with two neighbours written as one word, or one word as two, where the reference rows
    /// spell them that way: "corn starch" and "breadcrumbs". The same letters, so not a correction.
    static func joinings(of words: [String], in index: FoodReferenceIndex) -> [[String]] {
        var wordings: [[String]] = []
        for position in words.indices.dropLast() {
            let joined = words[position] + words[position + 1]
            guard index.knows(joined) else { continue }
            wordings.append(Array(words[..<position]) + [joined] + Array(words[(position + 2)...]))
        }
        for position in words.indices where !index.knows(words[position]) {
            wordings += splits(of: words, at: position, in: index)
        }
        return Array(wordings.prefix(maximumWordings))
    }

    /// `words` with one of them written as two ("semisweet" as a label's "semi sweet").
    static func splits(of words: [String], in index: FoodReferenceIndex) -> [[String]] {
        Array(words.indices.flatMap { splits(of: words, at: $0, in: index) }.prefix(maximumWordings))
    }

    private static func splits(of words: [String], at position: Int, in index: FoodReferenceIndex) -> [[String]] {
        let letters = words[position]
        guard letters.count >= 6 else { return [] }
        return (3...(letters.count - 3)).compactMap { cut in
            let first = String(letters.prefix(cut)), second = String(letters.dropFirst(cut))
            guard index.knows(first), index.knows(second), index.documentCount(of: first) > 1 else { return nil }
            return Array(words[..<position]) + [first, second] + Array(words[(position + 1)...])
        }
    }
}
