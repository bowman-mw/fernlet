// RecipeLineRereading.swift
// AIProviders
//
// What a recipe line says of its food that the food's name leaves out (2026-12-03): "3 cups rice, day old" is cooked rice,
// "chickpeas, soaked overnight" dry ones, "popcorn kernels" unpopped, and "red or green grapes" grapes. The line is read
// again before its food is matched, for the reviewed imports and the web estimate alike.
//
// FROZEN ENGLISH MATCHING INPUTS, compared folded and pinned by `LocalizationBoundaryTests`.

import Foundation
import FernletDomainModel
import FoodCatalog

/// Reads a line again for what its food's name leaves out.
nonisolated enum RecipeLineRereading {
    /// Grains and pasta by the last word of their name, cooked when a line says they are left over or cold.
    static let grains: Set<String> = [
        "rice", "quinoa", "couscous", "grain", "pasta", "noodle", "spaghetti", "macaroni", "penne", "orzo", "farro", "barley", "bulgur", "millet", "freekeh", "buckwheat", "linguine",
        "fettuccine", "rigatoni", "fusilli", "rotini", "vermicelli"
    ]
    /// Words that say a grain was cooked before.
    static let leftover: Set<String> = ["cold", "chilled", "warm", "hot", "leftover", "leftovers", "reheated", "old", "yesterday", "yesterdays", "precooked"]
    /// Words said beside them.
    static let besideLeftover: Set<String> = [
        "day", "days", "refrigerated", "one", "two", "overnight", "night", "nights", "last", "before", "from", "the", "a", "an", "fridge", "preferably", "ideally", "and", "or", "best", "works", "well", "at", "least", "cooked",
        "use", "i", "used", "if", "possible", "previously", "already", "fresh", "freshly", "steamed", "takeout", "is", "day-old", "white", "brown", "long", "short", "medium"
    ]
    /// Words that say a bean was soaked, which only a dry one is.
    static let soaked: Set<String> = ["soaked", "soak", "presoaked"]
    /// A popcorn's kernels, which are unpopped.
    static let unpopped = ["unpopped", "kernels", "popcorn"]

    /// Other names of three foods the owner's first lists weigh, and the name they weigh it by (the owner's answer of
    /// 2026-12-03 on the spice list's words). FROZEN ENGLISH AND SPANISH MATCHING INPUTS.
    static let sisters: [(words: String, food: String)] = [
        ("ceremonial matcha, culinary matcha, matcha green tea powder, green tea powder, matcha en polvo", "matcha powder"),
        ("xantham gum, goma xantana", "xanthan gum"),
        ("vanilla pod, whole vanilla bean, vanilla stick, vaina de vainilla, rama de vainilla", "vanilla bean")
    ]

    /// Foods with no row of their own that the owner reads as another (2026-12-03): crispy shallots are the crispy onions of a
    /// tin, to check; raw shallots a line only goes on to fry ("2 shallots, sliced and fried") are no such words. FROZEN
    /// ENGLISH MATCHING INPUTS.
    static let standIns: [(words: String, food: String)] = [
        ("crispy shallot, fried shallot, crispy fried shallot, fried crispy shallot, crisp fried shallot, crispy fried shallot slice, shallot crisp, crispy shallot piece", "crispy fried onions")
    ]

    /// The food ``sisters`` or ``standIns`` name by `name`, in English or in the app's language, or nil.
    static func sister(of name: String) -> String? {
        let key = { (text: String) in RecipeLinePieces.words(of: text).map(FoodWordStem.of).joined(separator: " ") }
        let english = FoodQueryTranslation.english(for: name), named = english == name ? [key(name)] : [key(name), key(english)]
        return (sisters + standIns).first { $0.words.components(separatedBy: ", ").contains { named.contains(key($0)) } }?.food
    }

    /// Words that only say what a food looks like or which kind it is, beside ``RecipeFoodWords/descriptors``: they name none.
    static let adjectives: Set<String> = [
        "red", "green", "yellow", "purple", "black", "white", "brown", "golden", "blue", "pink", "dark", "light", "long", "short", "thick", "thin", "sweet", "hot", "mild", "sharp", "spicy",
        "smoked", "quick", "instant", "old", "fashioned", "seedless", "italian", "french", "english", "greek", "spanish", "soft", "firm", "crunchy", "creamy", "smooth", "chunky",
        "sweetened", "tart", "crispy", "mixed", "multicolored", "blond", "blonde", "bottled"
    ]
    /// A colour that is a fruit too, which another colour beside it makes a colour.
    static let fruitColour = "orange"

    /// Whether a name says only a kind or a look of a food, and no food ("red" of "red or green grapes").
    static func isOnlyAKind(_ name: String) -> Bool {
        let words = RecipeLinePieces.words(of: name)
        return !words.isEmpty && words.allSatisfy(isAdjective) && RecipeFoodWording.entries(for: name).isEmpty
    }

    private static func isAdjective(_ word: String) -> Bool {
        adjectives.contains(word) || RecipeFoodWords.descriptors.contains(word) || RecipeFoodWords.changingDescriptors.contains(word) || RecipeFoodWords.sizeChanging.contains(word)
    }

    /// The names the first of two choices may have with the noun it shares with the second, the fullest first: "red grapes" and
    /// "grapes" of "red or green grapes", "creamy peanut butter" and "peanut butter" of "creamy or crunchy peanut butter", "pork
    /// ribs" of "pork or beef ribs". Empty when the line offers no choice behind the
    /// name, or one of a word.
    static func sharingItsNoun(_ parsed: ParsedIngredientLine, line: String) -> [ParsedIngredientLine] {
        let all = RecipeLinePieces.words(of: parsed.name), pieces = RecipeLinePieces.pieces(of: line)
        // The reader may have put the last word of the second choice behind the first already ("light sugar").
        let isShared = all.count > 1 && pieces.allSatisfy { RecipeLinePieces.position(of: all, in: $0) == nil }
        let named = isShared ? Array(all.dropLast()) : all
        guard let at = pieces.firstIndex(where: { RecipeLinePieces.position(of: named, in: $0) != nil }),
              let start = RecipeLinePieces.position(of: named, in: pieces[at]) else { return [] }
        // "Red, yellow or orange bell pepper": the choice may stand behind a comma, after another kind.
        let rest = Array(pieces[at][(start + named.count)...]), next = pieces.dropFirst(at + 1).first ?? []
        let said = rest.isEmpty ? next : rest
        guard let joint = said.lastIndex(of: "or"), said[..<joint].allSatisfy(isAdjective) else { return [] }
        let other = said[(joint + 1)...].prefix { !noteOpeners.contains($0) }
        // As many kinds stand before the noun as before the "or": the noun of "light or dark brown sugar" is brown sugar.
        let kinds = other.prefix(named.count).prefix { isAdjective($0) || $0 == fruitColour || $0.contains(where: \.isNumber) }.count
        let noun = other.dropFirst(kinds).filter { !named.contains($0) }
        let isColour = named == [fruitColour] && (other.first.map(adjectives.contains) ?? false)
        guard let last = noun.last, other.count > 1 || isColour else { return [] }
        if isShared { return noun.count > 1 && last == all.last && named.allSatisfy(isAdjective) ? [named + noun, noun].map { parsed.naming($0) } : [] }
        guard isOnlyAKind(parsed.name) || isColour else { return [parsed.naming(named + [last])] }
        return [named + noun, noun, named + [last]].map { parsed.naming($0) }
    }

    /// Words that end the second of two choices.
    static let noteOpeners: Set<String> = ["for", "to", "with", "cut", "in", "from", "at", "and", "plus", "if"]

    /// `parsed` with what its line says of its food beside its name.
    static func reread(_ parsed: ParsedIngredientLine, line: String) -> ParsedIngredientLine {
        var read = kernels(sister(of: parsed.name).map { parsed.naming([$0]) } ?? parsed, line: line)
        read = RecipeLineNames.renamed(read, line: line)
        if isLeftover(read, line: line) { read.states.insert(.cooked) }
        if read.alternate == nil, let about = RecipeLineNames.about(line), read.unitReading != .stated { read.alternate = about }
        return withoutSoaking(read)
    }

    /// Whether a line says its grain was cooked before: straight before its name, or in a tail that says nothing else.
    static func isLeftover(_ parsed: ParsedIngredientLine, line: String) -> Bool {
        let named = RecipeLinePieces.words(of: parsed.name)
        guard let last = named.last, grains.contains(FoodWordStem.of(last)), parsed.states.isDisjoint(with: [.raw, .uncooked, .dry, .dried]) else { return false }
        if !leftover.isDisjoint(with: named) { return true }
        for piece in RecipeLinePieces.pieces(of: line) {
            if let start = RecipeLinePieces.position(of: named, in: piece) {
                let before = piece[..<start].suffix(while: { leftover.contains($0) || besideLeftover.contains($0) })
                if !leftover.isDisjoint(with: before) { return true }
                let after = piece[(start + named.count)...]
                if !after.isEmpty, saysLeftover(Array(after)) { return true }
            } else if saysLeftover(piece) {
                return true
            }
        }
        return false
    }

    private static func saysLeftover(_ words: [String]) -> Bool {
        !leftover.isDisjoint(with: words) && words.allSatisfy { leftover.contains($0) || besideLeftover.contains($0) }
    }

    /// `parsed` with its food named without its soaking ("white beans soaked overnight", "soaked chickpeas").
    private static func withoutSoaking(_ parsed: ParsedIngredientLine) -> ParsedIngredientLine {
        let words = parsed.name.split(separator: " ").map(String.init)
        guard let at = words.firstIndex(where: { soaked.contains(LanguagePack.folded($0)) }) else { return parsed }
        return parsed.naming(at > 0 ? Array(words[..<at]) : Array(words.dropFirst()))
    }

    /// `parsed` named as popcorn's kernels when it is popcorn the line has not popped.
    private static func kernels(_ parsed: ParsedIngredientLine, line: String) -> ParsedIngredientLine {
        let stems = Set(RecipeFoodMatcher.contentWords(parsed.name).map(FoodWordStem.of)), said = FoodWordStem.stems(in: line)
        let isPopcorn = stems.contains("popcorn") || (stems.contains("corn") && said.contains("unpopped")) || stems.isSuperset(of: ["popping", "corn"])
        guard isPopcorn, !stems.contains("popped"), said.contains("unpopped") || stems.contains("kernel") || stems.contains("popping") else { return parsed }
        return parsed.naming(unpopped)
    }
}

/// A fraction of a pack whose bracket says how much that is (2026-12-03): "1/2 block feta (100g)" is 100 g, as "1/2 onion
/// (75g)" is 75 g. A bracket that is the pack's own size ("1/2 can (400 g)") leaves it open which is meant: to check.
nonisolated enum RecipeFractionPack {
    /// The fraction a line opens with.
    static let fraction = #"^(?:(half)\b(?:\s+an?\b|\s+of\s+an?\b)?|(\d+)/(\d+)|(0?\.\d+))\s*(?![\s(\d])"#
    /// A size in brackets.
    static let bracket = #"\(\s*(?:about|approx\.?|approximately|~|ca\.?)?\s*(\d+(?:\.\d+)?)\s*-?\s*([a-z]+)\.?[^()]{0,12}\)"#
    /// How near a bracket is to the pack's own size, as a share of it.
    static let tolerance = 0.2
    /// A can's own size, in grams or millilitres.
    static let cans: ClosedRange<Double> = 380...440

    /// `parsed` holding the bracket's amount, when its amount is that share of it and the bracket is no pack's own size.
    static func read(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> ParsedIngredientLine {
        guard let size = size(parsed, line: line), !isThePack(size, parsed, line: line, on: food) else { return parsed }
        var whole = ParsedIngredientLine(quantity: size, unit: parsed.unit, name: parsed.name, unitReading: parsed.unitReading)
        whole.alternate = parsed.alternate
        whole.states = parsed.states
        return whole
    }

    /// Whether a bracket may be the pack's size or the fraction's.
    static func isDoubted(_ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> Bool {
        size(parsed, line: line).map { isThePack($0, parsed, line: line, on: food) } ?? false
    }

    /// The bracket's amount of a line read as a share of it, in its own unit; nil for any other line.
    private static func size(_ parsed: ParsedIngredientLine, line: String) -> Double? {
        let text = LanguagePack.folded(RecipeWebImporter.foldingVulgarFractions(line)).trimmingCharacters(in: .whitespaces)
        guard parsed.unitReading == .stated, let share = share(of: text), share > 0, share < 1,
              let found = RecipeLineText.groups(bracket, in: text), let size = found[1].flatMap(Double.init), let unit = found[2].flatMap(RecipeLineMeasures.sizeUnit),
              unit.rawValue == parsed.unit, abs(parsed.quantity - share * size) <= tolerance / 10 * parsed.quantity,
              text.range(of: #"\beach\b|\bper\b"#, options: .regularExpression) == nil else { return nil }
        return size
    }

    private static func share(of text: String) -> Double? {
        guard let found = RecipeLineText.groups(fraction, in: text) else { return nil }
        if found[1] != nil { return 0.5 }
        if let point = found[4].flatMap(Double.init) { return point }
        guard let top = found[2].flatMap(Double.init), let bottom = found[3].flatMap(Double.init), bottom > 0 else { return nil }
        return top / bottom
    }

    /// Whether `size` is the pack's own: about its agreed weight, else a can's usual size.
    private static func isThePack(_ size: Double, _ parsed: ParsedIngredientLine, line: String, on food: FoodItem) -> Bool {
        guard let base = RecipeUnit.normalized(parsed.unit)?.baseAmount(for: size), base > 0,
              let noun = FoodWordStem.letters(of: line).lazy.compactMap({ RecipeCountNoun.word($0) }).first(where: \.isContainer) else { return false }
        if noun == .can, cans.contains(base) { return true }
        let pack = ParsedIngredientLine(quantity: 1, unit: noun.rawValue, name: parsed.name, unitReading: .countNoun(noun))
        let agreed = RecipeAgreedWeight.amount(pack, line: noun.rawValue + " " + parsed.name, on: food).flatMap { RecipeLineWeight.grams($0.amount, on: food) }
        let net = noun == .can || noun == .jar ? RecipeAgreedWeight.drained(pack, line: parsed.name, on: food)?.net : nil
        return [agreed, net].compactMap { $0 }.contains { abs($0 - base) <= tolerance * $0 }
    }
}

nonisolated extension ArraySlice {
    /// The elements at the end that satisfy `isIncluded`.
    func suffix(while isIncluded: (Element) -> Bool) -> ArraySlice {
        let count = reversed().prefix(while: isIncluded).count
        return suffix(count)
    }
}
