// HouseholdGroceryNames.swift
// FernletHousehold
//
// Names on the grocery list (household step 3c): how two of them are the same, the id of a basic, and whether something a
// dinner needs is one of the basics. Pure.
//
// THE FOLD AND THE ID ARE FROZEN (`HouseholdGroceryNameTests`): a basic's item is a digest of its folded name, so "Milk" added
// on two phones at once is one basic. Matching is not frozen: it only says on which list a thing starts, and the arrows fix
// what it gets wrong.
//
// MATCHING. A catalog name says what a thing is before its first comma ("Olive oil, extra virgin"). Of that, the words that only
// say which sort are left off the ends ("large eggs", "leche entera"), never the last one, and what is left has to BE the basic
// but for a plural: a word more makes it something else ("Milk chocolate", "Coconut milk", "Butter lettuce"). What a basic itself
// says of the sort has to be said of the thing too ("Whole milk" is "Milk, whole", and "Black beans" are not white ones).
// Each language is compared by its own words, and both always: the basics are everyone's, whatever their phone speaks.

import FernletCrypto
import FernletDomainModel
import Foundation

/// Grocery names: folding, the id of a basic, and matching.
public nonisolated enum HouseholdGroceryNames {
    /// The longest name of a basic.
    public static let maxBasicCharacters = 60

    /// A name as it is compared: trimmed, its spaces collapsed, case and accents folded. FROZEN.
    public static func folded(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// A basic's name as it is kept: one line, bounded.
    static func cleaned(_ name: String) -> String { ItemNameModeration.sanitizedName(name, maxLength: maxBasicCharacters) }

    /// The item of a basic: 16 bytes of the digest of its folded name, under a household id's label with a tag of its own
    /// (`0x02` there is a person's, `0x03` a device's row). FROZEN.
    public static func basicID(_ name: String) -> HouseholdItemID {
        let purpose = FernletCryptoPurpose.Hash.householdIDV1
        return HouseholdItemID(unchecked: HouseholdDigest.sixteen(purpose, [Data([0x04]), Data(folded(cleaned(name)).utf8)]))
    }

    // MARK: - Matching

    /// Whether one of `names` is one of `basics`.
    public static func matches(_ names: [String], basics: [String]) -> Bool { HouseholdGroceryBasicsRead(basics).matches(names) }

    /// The most basics looked through.
    static let maxCompared = 500

    /// The languages names are read in.
    static let lexicons: [HouseholdGroceryLexicon] = [.english, .spanish]
}

/// The basics read once, for the many names that are compared with them: every thing of a dinner, and every letter typed.
nonisolated struct HouseholdGroceryBasicsRead: Sendable {
    /// What each basic says of the sort, by language and by what the thing is.
    private let sorts: [String: [[String]: [Set<String>]]]

    /// Reads `basics`.
    init(_ basics: [String]) {
        var sorts: [String: [[String]: [Set<String>]]] = [:]
        // R2: bounded by the languages and the most basics looked through.
        for lexicon in HouseholdGroceryNames.lexicons {
            for basic in basics.prefix(HouseholdGroceryNames.maxCompared) {
                let read = lexicon.reading(basic)
                if !read.core.isEmpty { sorts[lexicon.id, default: [:]][read.core, default: []].append(read.sort) }
            }
        }
        self.sorts = sorts
    }

    /// Whether one of `names` is one of the basics.
    func matches(_ names: [String]) -> Bool {
        guard !sorts.isEmpty else { return false }
        return HouseholdGroceryNames.lexicons.contains { lexicon in
            guard let basics = sorts[lexicon.id] else { return false }
            return names.contains { name in
                lexicon.readings(of: name).contains { read in basics[read.core]?.contains { $0.isSubset(of: read.all) } == true }
            }
        }
    }
}

/// A thing's name as it is compared: what it is, and everything said of it.
nonisolated struct HouseholdGroceryReading: Equatable {
    /// The words of what it is, in the singular, without those that say which sort.
    let core: [String]
    /// The words for the sort that were left off.
    let sort: Set<String>
    /// Every word of the whole name, in the singular.
    let all: Set<String>
}

/// The words of one language that matching needs. MATCHING INPUTS, never shown.
nonisolated struct HouseholdGroceryLexicon: Sendable {
    /// Which language.
    let id: String
    /// Words for the sort, left off the front of a name.
    let leading: Set<String>
    /// The same at its end.
    let trailing: Set<String>
    /// Words left off the front of one thing only, by that thing: "ground pepper" is pepper, and ground turkey is not turkey.
    let leadingOf: [String: Set<String>]
    /// What the catalog puts first though it isn't the thing: "Spices, pepper, black".
    let aisles: Set<String>
    /// What the catalog puts before the kind it is, with the word between them: "Oil, olive" is olive oil, "Aceite, oliva" aceite de oliva.
    let turned: [String: String]
    /// Whether the kind goes before it ("olive oil") or after ("aceite de oliva").
    let kindComesFirst: Bool
    /// What amounts are written in beside the units: "2 cloves garlic", "una pizca de sal".
    let measures: Set<String>
    /// Words that join an amount to its thing, and articles.
    let small: Set<String>
    /// The singular of a folded word.
    let singular: @Sendable (String) -> String

    /// How `name` may be read: as it stands, without an amount in front, and turned round where the catalog turned it.
    func readings(of name: String) -> [HouseholdGroceryReading] {
        var pieces = HouseholdGroceryNames.folded(name).split(separator: ",").map { Self.words(String($0)) }.filter { !$0.isEmpty }
        if pieces.count > 1, aisles.contains(pieces[0].joined(separator: " ")) { pieces.removeFirst() }
        guard let first = pieces.first else { return [] }
        let all = Set(pieces.flatMap { $0 }.map(singular)), said = Set(pieces.dropFirst().flatMap { $0 }.map(singular))
        var out: [HouseholdGroceryReading] = []
        for words in [first, withoutAmount(first)] {
            let read = reading(words, all: all)
            if Self.others[read.core.joined(separator: " ")]?.isDisjoint(with: said) != false, !out.contains(read) { out.append(read) }
        }
        if first.count == 1, pieces.count > 1, let joiner = turned[first[0]] {
            let between = joiner.isEmpty ? [] : [joiner]
            out.append(reading(kindComesFirst ? pieces[1] + between + first : first + between + pieces[1], all: all))
        }
        return out
    }

    /// A basic as it is compared.
    func reading(_ name: String) -> HouseholdGroceryReading {
        let words = Self.words(HouseholdGroceryNames.folded(name))
        return reading(words, all: Set(words.map(singular)))
    }

    private func reading(_ words: [String], all: Set<String>) -> HouseholdGroceryReading {
        var core = words[...], sort: [String] = []
        // R2: bounded by the words of one name; each turn takes one, and the last stays.
        while core.count > 1 {
            if let word = core.first, leading.contains(word) || core.last.flatMap({ leadingOf[$0] })?.contains(word) == true {
                sort.append(word)
                core.removeFirst()
            } else if let word = core.last, trailing.contains(word) {
                sort.append(word)
                core.removeLast()
            } else { break }
        }
        return HouseholdGroceryReading(core: core.map(singular), sort: Set(sort.map(singular)), all: all)
    }

    /// A recipe's line without what stands before the thing: "2 1/2 cups of", "1 (14 oz) can", "a pinch of".
    private func withoutAmount(_ words: [String]) -> [String] {
        var left = words[...], hasAmount = false
        // R2: bounded by the words of one line; each turn takes one, and the last stays.
        while left.count > 1, let word = left.first {
            let isNumber = word.contains { $0.isNumber }, isSmall = small.contains(word)
            let isMeasure = measures.contains(word) || RecipeUnit.normalized(word, languages: Self.everyLanguage) != nil
            let isFollowedByOf = left.dropFirst().first.map(small.contains) ?? false
            guard isNumber || isSmall || (isMeasure && (hasAmount || isFollowedByOf)) else { break }
            hasAmount = hasAmount || isNumber || isSmall
            left.removeFirst()
        }
        return Array(left)
    }

    /// Letters and digits: "all-purpose" is two words, "2%" is a number.
    private static func words(_ text: String) -> [String] {
        text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static let everyLanguage = InputLanguages(FernletLanguage.allCases)
}
