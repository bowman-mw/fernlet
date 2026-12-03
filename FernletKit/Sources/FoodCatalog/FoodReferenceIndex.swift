// FoodReferenceIndex.swift
// FoodCatalog
//
// The generic reference rows of the bundled catalog as words (2026-12-02): which USDA, survey,
// Canadian or regional rows NAME a food, read whole word by whole word. The recipe importer's matcher
// (`RecipeFoodMatcher`) asks this before it looks at any packaged product, and its spelling fix takes
// its vocabulary from here, because packaged names carry the same misspellings people write.
//
// The layers' rows are in it beside the base's. Which of them may answer an imported line is not decided here: that
// is AIProviders' `RecipeLayerRule` (the owner's decision of 2026-12-03: a bare row, a regional food or a pick as
// before, any other layer row only when nothing else does, and to check).
//
// Names only, so one index of all ~16,600 rows is cheap to build and to ask; the few rows the matcher
// settles on are then fetched in full by id.

import Foundation
import FernletDomainModel

/// One generic reference row's name, as the catalog's files state it.
public nonisolated struct FoodReferenceName: Sendable, Equatable {
    /// The row's id.
    public let id: UUID
    /// The row's name.
    public let name: String
    /// The row's category.
    public let category: String
    /// Where the row comes from.
    public let source: FoodItemSource
    /// The row's tier.
    public let dataType: FoodDataType

    public init(id: UUID, name: String, category: String, source: FoodItemSource, dataType: FoodDataType) {
        self.id = id
        self.name = name
        self.category = category
        self.source = source
        self.dataType = dataType
    }
}

/// One reference row of ``FoodReferenceIndex``: its name in words.
public nonisolated struct FoodReferenceRow: Sendable, Equatable {
    /// The row's name and where it is filed.
    public let reference: FoodReferenceName
    /// The name's normalized words, in order.
    public let words: [String]
    /// The words' stems (``FoodWordStem``).
    public let stems: Set<String>
    /// The stems without a note on what the row includes ("(includes crisphead types)").
    public let ownStems: Set<String>
}

/// The reference rows by the words their names say. Immutable; built once per catalog
/// (``FoodCatalog/referenceIndex()``).
public nonisolated final class FoodReferenceIndex: Sendable {
    /// Most rows read (R2/R3): the shipped files hold about 16,600.
    public static let maximumRows = 40_000
    /// The rows, in the files' order.
    public let rows: [FoodReferenceRow]
    private let rowsByStem: [String: [Int]]
    private let documents: [String: Int]
    /// The vocabulary by its words' first letter and length: a misspelling is compared with a few hundred, not with all.
    private let wordsByOpening: [String: [(term: String, documents: Int, letters: UInt32)]]
    /// How many comma segments of a name say what the food is.
    static let namingSegments = 3

    /// Indexes `names`, at most ``maximumRows`` of them.
    public init(_ names: [FoodReferenceName]) {
        var rows: [FoodReferenceRow] = []
        var rowsByStem: [String: [Int]] = [:]
        var documents: [String: Int] = [:]
        for name in names.prefix(Self.maximumRows) {
            let words = FoodItemSearch.normalized(name.name).split(separator: " ").map(String.init)
            let stems = Set(words.map(FoodWordStem.of))
            for stem in stems { rowsByStem[stem, default: []].append(rows.count) }
            // The English vocabulary: no maker's names, and no regional row's Spanish ones.
            if name.source == .usda || name.source == .canadianNutrientFile {
                for word in Set(words).subtracting(Self.makerWords(in: name.name)) { documents[word, default: 0] += 1 }
            }
            rows.append(FoodReferenceRow(reference: name, words: words, stems: stems, ownStems: Self.ownStems(of: name.name, all: stems)))
        }
        self.rows = rows
        self.rowsByStem = rowsByStem
        self.documents = documents
        let vocabulary = documents.filter { $0.key.count >= Self.minimumWordLetters && $0.key.allSatisfy(\.isLetter) }
            .map { (term: $0.key, documents: $0.value, letters: Self.letters(of: $0.key)) }
        self.wordsByOpening = Dictionary(grouping: vocabulary) { Self.opening($0.term.first, $0.term.count) }
    }

    /// The letters of `word` as bits: two words one edit apart differ by two of them at most.
    private static func letters(of word: String) -> UInt32 {
        word.utf8.reduce(into: 0 as UInt32) { if $1 >= 0x61, $1 <= 0x7A { $0 |= 1 << UInt32($1 - 0x61) } }
    }

    /// The key of ``wordsByOpening``.
    private static func opening(_ first: Character?, _ length: Int) -> String { "\(first.map(String.init) ?? "")\(length)" }

    /// Whether some name says `word` where it says what the food is (its first segments): "cisco" of "Fish, cisco",
    /// never the "state" of "Fish, trout, brook, New York State".
    public func namesAFood(_ word: String) -> Bool {
        let stem = FoodWordStem.of(word)
        return (rowsByStem[stem] ?? []).contains { position in
            rows[position].reference.name.split(separator: ",").prefix(Self.namingSegments).contains { FoodWordStem.stems(in: String($0)).contains(stem) }
        }
    }

    /// Shortest word a misspelling may be corrected to.
    public static let minimumWordLetters = 3
    /// Most words a misspelling is compared with (R2); the whole vocabulary is under 8,000.
    public static let maximumComparisons = 40_000

    /// The words of the reference names at most `limit` edits from `word` (a swap of neighbouring letters
    /// is one edit), nearest first, then the ones sharing its first letter, then the commonest. A word
    /// that opens with another letter must be one edit away.
    public func nearestWords(to word: String, within limit: Int) -> [(term: String, documents: Int, distance: Int)] {
        guard limit > 0, let first = word.first else { return [] }
        var budget = Self.maximumComparisons
        var found: [(term: String, documents: Int, distance: Int)] = []
        let letters = Self.letters(of: word)
        for candidate in candidates(for: word, first: first, limit: limit) where budget > 0 && candidate.term != word {
            budget -= 1
            guard (candidate.letters ^ letters).nonzeroBitCount <= 2 * limit else { continue }
            let allowed = candidate.term.first == first ? limit : 1
            guard let distance = FoodSearchVocabulary.distance(word, candidate.term, limit: allowed) else { continue }
            found.append((candidate.term, candidate.documents, distance))
        }
        return found.sorted {
            if $0.distance != $1.distance { return $0.distance < $1.distance }
            let sharesFirst = ($0.term.first == first, $1.term.first == first)
            if sharesFirst.0 != sharesFirst.1 { return sharesFirst.0 }
            return $0.documents != $1.documents ? $0.documents > $1.documents : $0.term < $1.term
        }
    }

    /// The words that may be `word` misspelt: those with its first letter and about its length, and those one slip of
    /// the first letter makes (left out, put in, swapped or another one).
    private func candidates(for word: String, first: Character, limit: Int) -> [(term: String, documents: Int, letters: UInt32)] {
        let lengths = max(word.count - limit, Self.minimumWordLetters)...max(word.count + limit, Self.minimumWordLetters)
        var found = lengths.flatMap { wordsByOpening[Self.opening(first, $0)] ?? [] }
        let rest = String(word.dropFirst())
        if let second = rest.first, second != first {
            found += (wordsByOpening[Self.opening(second, word.count)] ?? []).filter { $0.term.dropFirst().first == first }
            found += documents[rest].map { [(term: rest, documents: $0, letters: Self.letters(of: rest))] } ?? []
        }
        for letter in "abcdefghijklmnopqrstuvwxyz" where letter != first {
            for term in [String(letter) + rest, String(letter) + word] {
                if let count = documents[term], term.count >= Self.minimumWordLetters { found.append((term, count, Self.letters(of: term))) }
            }
        }
        return found
    }

    /// Capitals that are no maker's name. FROZEN MATCHING INPUTS (`LocalizationBoundaryTests.frozenRecipeFoodMatching`).
    public static let plainCapitals: Set<String> = ["NFS", "USDA", "DHA", "ARA", "BBQ", "USA"]
    /// Most characters of one name read (R2).
    public static let maximumNameCharacters = 400

    /// The maker's names a reference name carries, which USDA writes in capitals ("PREGO", "REESE'S"),
    /// lower case.
    public static func makerWords(in name: String) -> [String] {
        name.prefix(maximumNameCharacters).split { !$0.isLetter }.map(String.init)
            .filter { $0.count >= 3 && $0 == $0.uppercased() && !plainCapitals.contains($0) }
            .map { $0.lowercased() }
    }

    /// `all` without the words only a parenthetical "(includes …)" says.
    private static func ownStems(of name: String, all: Set<String>) -> Set<String> {
        guard let note = name.range(of: #"\(includes[^)]*\)"#, options: [.regularExpression, .caseInsensitive]) else { return all }
        let rest = FoodItemSearch.normalized(name.replacingCharacters(in: note, with: " "))
        return Set(rest.split(separator: " ").map { FoodWordStem.of(String($0)) })
    }

    /// The rows whose names say every one of `stems`, in the files' order.
    public func rows(sayingAll stems: [String]) -> [FoodReferenceRow] {
        let lists = stems.map { rowsByStem[$0] ?? [] }
        guard let shortest = lists.min(by: { $0.count < $1.count }), !shortest.isEmpty else { return [] }
        let wanted = Set(stems)
        return shortest.map { rows[$0] }.filter { wanted.isSubset(of: $0.stems) }
    }

    /// Whether some reference row's name says `word`, in either number.
    public func knows(_ word: String) -> Bool {
        rowsByStem[FoodWordStem.of(word)] != nil
    }

    /// How many names say `word` exactly as spelled.
    public func documentCount(of word: String) -> Int { documents[word] ?? 0 }
}
