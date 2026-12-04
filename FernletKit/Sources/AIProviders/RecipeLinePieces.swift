// RecipeLinePieces.swift
// AIProviders
//
// A recipe line taken apart at its signs (2026-12-03): the words between two commas, brackets or dashes are one piece, and
// words of two pieces never make one name ("2 pork chops, seasoning to taste" names no pork chop seasoning). Read for the
// seasonings that count nothing, and for the real food a line names beside one ("stevia or honey").
//
// FROZEN ENGLISH MATCHING INPUTS, compared folded and pinned by `LocalizationBoundaryTests`.

import Foundation
import FernletDomainModel
import FoodCatalog

/// The pieces of a recipe line.
nonisolated enum RecipeLinePieces {
    /// Signs between two pieces.
    static let signs = ",;()[]{}/|:!?+•*"
    /// Dashes that part two pieces when spaces stand around them.
    static let dashes = "-–—"
    /// Most pieces read of one line (R2).
    static let maximumPieces = 12

    /// The words of each piece of `line`, folded, an apostrophe left out ("kinders"), an ampersand one of them.
    static func pieces(of line: String) -> [[String]] {
        var pieces: [[String]] = [], piece: [String] = [], word = ""
        let letters = Array(plain(line).prefix(RecipeWebImporter.maxImportedIngredientLineCharacters))
        func endWord() {
            if !word.isEmpty { piece.append(word) }
            word = ""
        }
        func endPiece() {
            endWord()
            if !piece.isEmpty { pieces.append(piece) }
            piece = []
        }
        for (position, letter) in letters.enumerated() {
            if letter.isLetter || letter.isNumber || letter == "%" {
                word.append(letter)
            } else if signs.contains(letter) || parts(letters, at: position) {
                endPiece()
                // "Swerve/sugar" offers a choice.
                if letter == "/", position > 0, letters[position - 1].isLetter { piece.append("or") }
            } else {
                endWord()
                if letter == "&" { piece.append("&") }
            }
        }
        endPiece()
        return Array(pieces.prefix(maximumPieces))
    }

    /// The words of `text`, folded as ``pieces(of:)`` folds them.
    static func words(of text: String) -> [String] { pieces(of: text).flatMap { $0 } }

    /// Where `words` stand in `piece`, or nil.
    static func position(of words: [String], in piece: [String]) -> Int? {
        guard !words.isEmpty, words.count <= piece.count else { return nil }
        return (0...(piece.count - words.count)).first { Array(piece[$0..<($0 + words.count)]) == words }
    }

    /// `words` as `line` writes them, with its capitals and apostrophes ("Kinder's The Blend"); nil when it does not.
    static func written(_ words: [String], in line: String) -> String? {
        let raw = line.split(whereSeparator: \.isWhitespace).prefix(RecipeFoodMatcher.maximumTokens).map(String.init)
        for start in raw.indices {
            var said: [String] = [], end = start
            while end < raw.count, said.count < words.count {
                said += Self.words(of: raw[end])
                end += 1
            }
            if said == words { return raw[start..<end].joined(separator: " ").trimmingCharacters(in: .punctuationCharacters) }
        }
        return nil
    }

    /// Whether the dash or full stop at `position` parts two pieces: a dash between spaces, a stop before one.
    private static func parts(_ letters: [Character], at position: Int) -> Bool {
        let before = position > 0 ? letters[position - 1] : " ", after = position + 1 < letters.count ? letters[position + 1] : " "
        if dashes.contains(letters[position]) { return before.isWhitespace && after.isWhitespace }
        // "Tbsp. cumin" is no two pieces: a stop ends a piece after a word that is no short one.
        guard letters[position] == ".", after.isWhitespace else { return letters[position].isNewline }
        return letters[..<position].reversed().prefix { $0.isLetter }.count >= longWord
    }

    /// Letters of a word a full stop ends, not one that shortens it ("tbsp.").
    static let longWord = 6

    private static func plain(_ text: String) -> String {
        LanguagePack.folded(text).filter { $0 != "'" && $0 != "\u{2019}" }
    }
}

/// The real food a line names beside a seasoning or a sweetener that counts nothing: its sugar is never lost.
nonisolated enum RecipeLineBeside {
    /// Words that open a note on what the food is for or of, which names no food beside it.
    static let noteOpeners: Set<String> = [
        "for", "to", "from", "in", "on", "as", "at", "if", "per", "see", "into", "until", "about", "approx", "divided", "adjust", "depending", "according", "no", "not", "without"
    ]
    /// Words between two foods of one piece.
    static let joints: Set<String> = ["and", "with", "plus", "like", "as", "use", "used", "using", "or", "&", "mixed", "mix", "combined"]
    /// Words that say the next food stands in for the first.
    static let choices: Set<String> = ["or"]
    /// Words that name nothing beside a food.
    static let fillers: Set<String> = [
        "a", "an", "the", "i", "we", "you", "your", "my", "such", "some", "any", "extra", "more", "of", "other", "another", "favorite", "favourite", "preferred", "choice", "similar",
        "equivalent", "brand", "seasoning", "seasonings", "spice", "spices", "herb", "herbs", "blend", "powder", "rub", "packet", "packets", "optional", "taste", "each", "just", "also", "only", "even"
    ]

    /// What a line names beside a seasoning or sweetener.
    struct Beside: Equatable {
        /// The food's words.
        let words: [String]
        /// As much of it may be meant in place of a sweetener ("stevia or honey"); nothing says how much there is of one
        /// beside a seasoning ("rub (brown sugar, paprika)").
        let isInstead: Bool
    }

    /// The real food `line` names beside `seasoning`, or nil. A choice of a seasoning in little is as little of the food.
    static func food(beside seasoning: String, in line: String, catalog: FoodCatalog) -> Beside? {
        let isSweetener = RecipeCountsNothing.isSweetener(named: seasoning)
        for said in foods(beside: RecipeLinePieces.words(of: seasoning), in: line) where isSweetener || !said.isChoice {
            if let words = food(said.words, catalog: catalog) { return Beside(words: words, isInstead: isSweetener) }
        }
        return nil
    }

    /// The other foods' words of a line, as they stand, each with whether it is a choice.
    private static func foods(beside seasoning: [String], in line: String) -> [(words: [String], isChoice: Bool)] {
        var found: [(words: [String], isChoice: Bool)] = [], isPast = false
        for piece in RecipeLinePieces.pieces(of: line) {
            var rest = piece
            if !isPast, let start = RecipeLinePieces.position(of: seasoning, in: piece) {
                isPast = true
                rest = Array(piece[(start + seasoning.count)...])
            }
            let opens = rest.first.map(choices.contains) ?? false
            for part in rest.split(whereSeparator: joints.contains).map(Array.init) where !(part.first.map(noteOpeners.contains) ?? true) {
                found.append((part, opens))
            }
        }
        return found
    }

    /// The words of `said` that name a real food of the catalog's: no seasoning, nothing without calories.
    private static func food(_ said: [String], catalog: FoodCatalog) -> [String]? {
        let line = said.joined(separator: " ")
        let name = RecipeWebImporter.parseIngredientLine(line)?.name ?? line
        let words = RecipeFoodMatcher.contentWords(name).filter { !fillers.contains($0) && !RecipeFoodWords.descriptors.contains($0) && Double($0) == nil }
        let named = words.joined(separator: " ")
        guard !words.isEmpty, words.count <= RecipeFoodMatcher.maximumWords, !RecipeFoodWording.countsNothing(named),
              !RecipeSeasonings.isSeasoning(named: named),
              let found = RecipeFoodMatcher.match(RecipeFoodRequest(name: named), catalog: catalog), !found.isAdjusted, found.kind != .packaged,
              !RecipeSeasonings.isSeasoning(found.item), hasCalories(found.item) else { return nil }
        return words
    }

    private static func hasCalories(_ food: FoodItem) -> Bool {
        let macros = food.exactMacros
        return macros.protein + macros.carbs + macros.fat > leastGrams
    }

    /// Macros of a food that counts, in grams of one serving.
    static let leastGrams = 1.0
}
