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
    /// Shortest of the owner's words a longer misspelt one may be ("dashi" is no "dahi").
    static let minimumAgreedLetters = 5
    /// Most wordings kept while a line's words are corrected.
    static let maximumBegun = 24
    /// How many times as many products must say a word one edit away for one that products say to be its misspelling.
    static let dominance = 15
    /// The same for a word two edits away ("brocolli").
    static let farDominance = 100
    /// Letters up to which a word products say is a misspelling by another letter only of a far commoner one ("sause").
    static let shortWordLetters = 5
    /// Words that are foods or makers and no misspelling, whatever files are installed. FROZEN ENGLISH.
    static let ownWords: Set<String> = [
        "fanta", "pepsi", "coke", "sprite", "wheaties", "frisee", "skate", "milo", "trix", "crisco", "fluff", "kix", "tang", "jif", "spam", "ovaltine", "jello", "jell", "sticky", "cabrales", "pastirma", "panch"
    ]
    /// Other spellings of a word the rows say, read when nothing else names the food. FROZEN ENGLISH.
    static let variants: [String: String] = ["creme": "cream", "bleu": "blue", "coco": "cocoa", "nan": "naan"]

    /// `words` with one or more misspelt words replaced, likeliest first; empty when every word is one
    /// the reference rows or many products say.
    /// `includingKnown` also corrects a word the rows do say, to a far commoner one a letter away ("white whine").
    static func corrections(
        of words: [String], in index: FoodReferenceIndex, catalog: FoodCatalog, includingKnown: Bool = false
    ) -> [[String]] {
        var wordings: [[String]] = [[]]
        var isCorrected = false
        for word in words.prefix(RecipeFoodMatcher.maximumWords) {
            // A short word alone is a name of its own; beside a food's word it may be a slip ("soy sause"). A shape is no food's
            // word ("heath bits" is no heat).
            let isBeside = words.contains { $0 != word && $0.count >= minimumLetters && index.knows($0) && !RecipeFoodWords.shapes.contains(FoodWordStem.of($0)) }
            let nearest = includingKnown ? commoner(than: word, in: index, catalog: catalog, isBeside: isBeside) : corrections(of: word, in: index, catalog: catalog, isBeside: isBeside)
            if !nearest.isEmpty { isCorrected = true }
            // A word the rows do say may stay as it is beside a corrected one ("sour creme").
            let choices = nearest.isEmpty ? [word] : (includingKnown && index.knows(word) ? [word] + nearest : nearest)
            wordings = Array(wordings.flatMap { begun in choices.map { begun + [$0] } }.prefix(maximumBegun))
        }
        guard isCorrected else { return [] }
        let changes = wordings.enumerated().map { (wording: $0.element, offset: $0.offset, count: zip($0.element, words).filter { $0.0 != $0.1 }.count) }
        return Array(changes.filter { $0.count > 0 }.sorted { ($0.count, $0.offset) < ($1.count, $1.offset) }.map(\.wording).prefix(maximumWordings))
    }

    /// The reference words `word` may be a misspelling of, nearest and then commonest first; empty when
    /// it is a word itself.
    static func corrections(of word: String, in index: FoodReferenceIndex, catalog: FoodCatalog, isBeside: Bool = false) -> [String] {
        guard word.count >= minimumLetters, word.allSatisfy(\.isLetter), !ownWords.contains(word) else { return [] }
        let isOnce = word.count > oneEditLetters && index.documentCount(of: word) == 1
        guard !index.knows(word) || isOnce || RecipeFoodWords.fillers.contains(FoodWordStem.of(word)) else { return [] }
        // A word made of two ("saltfish") is a word of its own: a letter's slip at most, not two.
        let limit = isOnce || word.count <= oneEditLetters || !splits(of: [word], in: index).isEmpty ? 1 : 2
        let found = (nearest(to: word, within: limit, in: index, isBeside: isBeside) + agreedWords(near: word, within: limit, isBeside: isBeside)).enumerated()
            .sorted { ($0.element.distance, $0.offset) < ($1.element.distance, $1.offset) }.map(\.element)
        guard let nearest = found.first else { return [] }
        // USDA misspells too: a word one name says, one letter from a common one ("bluberries").
        if isOnce, nearest.documents < commonFloor { return [] }
        let alike = found.filter { $0.distance == nearest.distance && index.namesAFood($0.term) || $0.documents == commonFloor && agreedVocabulary.contains($0.term) }
        return alike.prefix(maximumCorrections).map(\.term).filter { !isAWord(word, beside: $0, distance: nearest.distance, catalog: catalog) }
    }

    /// Whether products say `word`, so that it is no misspelling of `term`: any product for a short word; for a longer
    /// one unless `term` is one letter away and far more products say it ("mozarella").
    private static func isAWord(_ word: String, beside term: String, distance: Int, catalog: FoodCatalog) -> Bool {
        let products = catalog.documentCount(of: word)
        guard products > 0 else { return false }
        // "Coke" is no cone: another letter written in a short word must make a far commoner one.
        let isChanged = word.count == term.count && word.sorted() != term.sorted()
        let isFar = distance > 1 || (word.count <= shortWordLetters && isChanged)
        return catalog.documentCount(of: term) < (isFar ? farDominance : dominance) * products
    }

    /// How many times as many rows say a commoner word.
    static let commonness = 4

    /// The far commoner food words a letter from a word the rows say.
    private static func commoner(than word: String, in index: FoodReferenceIndex, catalog: FoodCatalog, isBeside: Bool) -> [String] {
        guard word.count > minimumLetters, !ownWords.contains(word) else { return [] }
        let floor = index.knows(word) ? max(index.documentCount(of: word), 1) * commonness : commonFloor
        return nearest(to: word, within: 1, in: index, isBeside: isBeside)
            .filter { $0.documents >= floor && index.namesAFood($0.term) && !isAWord(word, beside: $0.term, distance: 1, catalog: catalog) }
            .prefix(maximumCorrections).map(\.term)
    }

    /// The owner's words (`RecipeApprovedFoods`, `RecipeAgreedSize`) a misspelt word may be, which no reference
    /// row says ("marscapone", "pannko").
    private static func agreedWords(near word: String, within limit: Int, isBeside: Bool) -> [(term: String, documents: Int, distance: Int)] {
        agreedVocabulary.compactMap { term in
            guard word.count >= longLetters || isBeside || isSlip(word, term), term.count >= minimumAgreedLetters || term.count > word.count, term.first == word.first,
                  let distance = FoodSearchVocabulary.distance(word, term, limit: limit), distance > 0, isNear(word, term, distance: distance) else { return nil }
            return (term, commonFloor, distance)
        }.sorted { ($0.distance, $0.term) < ($1.distance, $1.term) }
    }

    /// The words of the owner's tables, long enough to be told apart.
    private static let agreedVocabulary: Set<String> = {
        let names = RecipeFoodWording.entries.map(\.words) + RecipeAgreedWeight.table.flatMap { $0.foods.components(separatedBy: ", ") }
        return Set(names.flatMap { $0.split(separator: " ").map(String.init) }.filter { $0.count > minimumLetters && $0.allSatisfy(\.isLetter) })
    }()

    /// The reference words nearest `word` or its singular ("brests" to "breast"), fillers left out.
    private static func nearest(
        to word: String, within limit: Int, in index: FoodReferenceIndex, isBeside: Bool
    ) -> [(term: String, documents: Int, distance: Int)] {
        let singular = FoodWordStem.of(word)
        var found = index.nearestWords(to: word, within: limit)
        // "brests" is one letter from "breasts"; "wheaties" is not "wheaty".
        if singular != word, singular == word.dropLast() {
            found = (found + index.nearestWords(to: singular, within: limit)).sorted {
                $0.distance != $1.distance ? $0.distance < $1.distance : $0.documents > $1.documents
            }
        }
        // A letter left out or swapped is likelier than another one written ("scallons").
        let isChanged = { (term: String) in term.count == word.count && term.sorted() != word.sorted() }
        found = found.enumerated().sorted {
            ($0.element.distance, isChanged($0.element.term) ? 1 : 0, $0.offset) < ($1.element.distance, isChanged($1.element.term) ? 1 : 0, $1.offset)
        }.map(\.element)
        return found.filter { candidate in
            !RecipeFoodWords.fillers.contains(FoodWordStem.of(candidate.term)) && isLikely(candidate.term, documents: candidate.documents, distance: candidate.distance, for: word, isBeside: isBeside)
        }
    }

    /// Shortest word that is corrected as any misspelling is.
    static let longLetters = 6

    /// Everyday foods a short word one letter off may be, alone on its line (owner, 2026-12-04: Ingredient picks page 4,
    /// choice 3): "3 cloves galic" is garlic, "2 egss" eggs, "1 lb shrip" shrimp, "1 union" an onion; always to check, as
    /// every near spelling is. Foods of three or four letters (oil, rice, salt, lime, milk) are left out: one letter makes
    /// them too many other words. FROZEN ENGLISH MATCHING INPUTS.
    static let everydayFoods: Set<String> = [
        "egg", "eggs", "garlic", "onion", "onions", "shrimp", "basil", "butter", "sugar", "flour", "pepper", "cream", "cheese",
        "lemon", "lemons", "limes", "honey", "tomato", "potato", "carrot", "celery", "ginger", "bacon", "beans", "yogurt",
        "water", "cumin", "thyme", "chili", "chilli", "pasta", "bread", "apple", "apples", "banana", "olive", "olives"
    ]

    /// Real words and names a letter from an everyday food, never read as it ("crema", "floor", "basin"). FROZEN.
    static let realShortNames: Set<String> = [
        "crema", "limon", "limas", "oliva", "pasa", "bream", "palta", "patta", "choli", "basin", "floor", "macon"
    ]
    /// Shortest word, misspelt and right, that two edits may part ("brocolli").
    static let farLetters = 6

    /// Whether a word may be this misspelling of `term`. A short word is a name of its own ("smen", "maida", "pisco") unless two
    /// letters changed places or one was doubled ("onoin", "buter"), it is a letter from an everyday food ("galic"), or it
    /// stands beside a food's word (`isBeside`: "soy sause");
    /// two edits part only long words of about one length ("Calvados" is no caldo).
    private static func isLikely(_ term: String, documents: Int, distance: Int, for word: String, isBeside: Bool) -> Bool {
        if word.count >= longLetters { return isNear(word, term, distance: distance) }
        if term.first == word.first, isSlip(word, term) { return true }
        // A slip of one letter in an everyday food is that food, to check (owner, 2026-12-04: "galic", "egss", "shrip").
        if distance == 1, everydayFoods.contains(term), !realShortNames.contains(word) { return true }
        guard isBeside else { return false }
        if word.count > minimumLetters + 1 { return true }
        let isSwap = term.sorted() == word.sorted()
        if word.count == minimumLetters { return isSwap }
        guard term.first == word.first else { return isSwap }
        return isSwap || term.count != word.count || documents >= veryCommon
    }

    private static func isNear(_ word: String, _ term: String, distance: Int) -> Bool {
        // "Broccolini" is a longer form of broccoli.
        distance < 2 || (term.count > farLetters && word.hasPrefix(term)) || (abs(word.count - term.count) <= 1 && min(word.count, term.count) >= farLetters)
    }

    /// Whether two words differ by two neighbouring letters in each other's place, or by a letter doubled or not.
    private static func isSlip(_ word: String, _ term: String) -> Bool {
        let first = Array(word), second = Array(term)
        if first.count == second.count {
            let apart = first.indices.filter { first[$0] != second[$0] }
            return apart.count == 2 && apart[1] == apart[0] + 1 && first[apart[0]] == second[apart[1]] && first[apart[1]] == second[apart[0]]
        }
        let (long, short) = first.count > second.count ? (first, second) : (second, first)
        guard long.count == short.count + 1 else { return false }
        return long.indices.dropFirst().contains { long[$0] == long[$0 - 1] && Array(long[..<$0] + long[($0 + 1)...]) == short }
    }

    /// `words` with two neighbours written as one word, or one word as two, where the reference rows
    /// spell them that way: "corn starch" and "breadcrumbs". The same letters, so not a correction.
    static func joinings(of words: [String], in index: FoodReferenceIndex) -> [[String]] {
        var wordings: [[String]] = []
        for position in words.indices.dropLast() {
            let joined = words[position] + words[position + 1]
            guard index.knows(joined) || agreedVocabulary.contains(joined) else { continue }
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
