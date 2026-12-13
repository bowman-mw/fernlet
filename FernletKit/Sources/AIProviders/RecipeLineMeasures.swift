// RecipeLineMeasures.swift
// AIProviders
//
// The amounts of a recipe line that take more than a number and a unit (2026-12-02): a package that states
// its size ("1 (15 oz) can black beans" is 15 oz), a thing the food is counted by ("2 celery stalks"), the
// juice or zest of a counted fruit ("juice of 1 lemon"), and a second amount of the same food ("1 cup (125
// g) flour", "200g/7oz chicken"). Before, the size was dropped with its bracket and the noun stayed in the
// food's name, so a can of beans was 100 g and "head garlic" bound a ham.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeLineMeasures` pins them.

import Foundation
import FernletDomainModel

/// Reads packages, counted things, juices and second amounts. See the file header.
nonisolated enum RecipeLineMeasures {
    /// A size as a package states it: never a fraction, so "1 1/2 lb" is not one of 1/2 lb.
    static let size = #"(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*\d+(?:\.\d+)?)?"#
    /// What a package's size may be stated in.
    static let sizeUnits = #"(fl\.?\s*oz|fluid\s+ounces?|ounces?|oz|grams?|g|kg|kilograms?|pounds?|lbs?|ml|milliliters?|millilitres?|l|liters?|litres?)"#
    /// The same size in another unit ("400g/14oz tin"), read past.
    static let otherSize = #"(?:\s*/\s*[\d./\s]+(?:fl\s*oz|oz|g|kg|ml|lbs?|l|pints?)\b(?:\s*\d+\s*oz\b)?)?"#
    /// The words between a size and its container ("1 14-oz small can").
    static let sizeWord = #"(?:(?:small|large|medium|big|standard|regular|whole|full)\s+)?"#

    /// The containers as an alternation, longest first.
    static let containers: String = {
        let words = RecipeCountNoun.words.filter { $0.value.isContainer }.keys.sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
        return "(" + words.joined(separator: "|") + ")"
    }()

    /// A package's own size, as the total a line states.
    struct Package: Equatable {
        /// The total.
        var quantity: Double
        /// Its unit.
        var unit: RecipeUnit
        /// The words of the food, uncleaned.
        var food: String
        /// What it comes in, when the line says.
        var container: RecipeCountNoun?
    }

    /// The shapes of a sized package: the pattern, and which groups hold the count, size, unit, container
    /// and food. FROZEN.
    static let shapes: [(pattern: String, count: Int?, container: Int?, isBracketed: Bool)] = [
        // "1 (15 oz) can black beans", "2 (6 oz) chicken breasts", "1 (14 oz/400 g) can".
        ("^(" + RecipeLineAmounts.number + #")\s*[x×]?\s*\(\s*(?:about|approx\.?|approximately|~)?\s*"# + size + #"\s*-?\s*"# + sizeUnits + #"\b\.?[^()]{0,24}\)\s*"# + sizeWord + "(?:" + containers + #"\b\.?\s*)?(?:of\s+)?(.+)$"#, 1, 4, false),
        // "2 x 400g tins chopped tomatoes", "2 x 200g salmon fillets".
        (#"^(\d+)\s*[x×]\s*"# + size + #"\s*-?\s*"# + sizeUnits + #"\b\.?"# + otherSize + #"\s+"# + sizeWord + "(?:" + containers + #"\b\.?\s+)?(?:of\s+)?(.+)$"#, 1, 4, false),
        // "1 15-oz can black beans", "2 14oz cans diced tomatoes".
        (#"^(\d+)\s+(?:[-–]\s*)?"# + size + #"\s*-?\s*"# + sizeUnits + #"\b\.?"# + otherSize + #"\s*-?\s*"# + sizeWord + containers + #"\b\.?\s+(?:of\s+)?(.+)$"#, 1, 4, false),
        // "2 6-oz salmon fillets", "2 200g steaks": no container, the size glued to its unit.
        (#"^(\d+)\s+(\d+(?:\.\d+)?)(?:-\s*|)"# + sizeUnits + #"\b\.?(?=\s)()\s+(?:of\s+)?(.+)$"#, 1, nil, false),
        // "15 oz can black beans", "8oz block of cheddar".
        (#"^()"# + size + #"\s*-?\s*"# + sizeUnits + #"\b\.?"# + otherSize + #"\s*-?\s*"# + sizeWord + containers + #"\b\.?\s+(?:of\s+)?(.+)$"#, nil, 4, false),
        // "1 can (14 oz) coconut milk".
        ("^(" + RecipeLineAmounts.number + #")\s+"# + sizeWord + containers + #"\b\.?\s*\(\s*(?:about|approx\.?|approximately|~)?\s*"# + size + #"\s*-?\s*"# + sizeUnits + #"\b\.?[^()]{0,24}\)\s*(?:of\s+)?(.+)$"#, 1, 2, true),
        // "1 can black beans (15 oz)", "1 can black beans, 15 oz".
        ("^(" + RecipeLineAmounts.number + #")\s+"# + sizeWord + containers + #"\b\.?\s+(?:of\s+)?([^(),]+?)\s*(?:\(|,)\s*"# + size + #"\s*-?\s*"# + sizeUnits + #"\b\.?\s*(?:each)?\)?([^()]{0,40})$"#, 1, 2, true)
    ]

    /// `line` (normalized) as a sized package, or nil.
    static func package(_ line: String) -> Package? {
        for (index, shape) in shapes.enumerated() {
            guard let found = RecipeLineText.groups(shape.pattern, in: line) else { continue }
            let read = index == 5 ? (size: found[3], unit: found[4], food: found[5])
                : index == 6 ? (size: found[4], unit: found[5], food: found[3].map { $0 + ", " + (found[6] ?? "") })
                : (size: found[2], unit: found[3], food: found[5])
            // "1 5.3oz cup vanilla yogurt": what it is sold in is none of its name.
            let named = read.food.map { index == 3 ? RecipeLineText.replacing(#"^(?:cups?|pots?|trays?|punnets?|pouch(?:es)?)\s+(?:of\s+)?(?=\p{L}{3})"#, in: $0, with: "") : $0 }
            guard let size = read.size.flatMap(Double.init), let unit = read.unit.flatMap(sizeUnit), let food = named,
                  food.contains(where: \.isLetter) else { continue }
            let count = shape.count.flatMap { found[$0] }.flatMap(RecipeLineAmounts.value) ?? 1
            let container = shape.container.flatMap { found[$0] }.flatMap { RecipeCountNoun.word(LanguagePack.folded($0)) }
            let isOfAll = count > 1 && isOfAll(line, shape: index, container: container, food: food)
            let total = isOfAll ? size : count * size
            guard total.isFinite, total > 0 else { continue }
            return Package(quantity: total, unit: unit, food: food, container: container)
        }
        return nil
    }

    /// Pieces a food is sold by, whose own weight a bracket states ("4 (6 oz) salmon fillets"). FROZEN.
    static let pieceNouns = #"\b(?:fill?ets?|steaks?|breasts?|chops?|cutlets?|patt(?:y|ies)|portions?|escalopes?|medallions?|loins?|burgers?|filetes?|pechugas?)\b"#
    /// What says that a weight is of all of them, and what that it is of each. FROZEN.
    static let ofAll = #"\b(?:total|in\s+all|altogether|combined|in\s+total|en\s+total)\b"#
    static let ofEach = #"\b(?:each|per|apiece|cada\s+un[oa])\b"#

    /// Shapes a food is counted by that carry no label, and the foods whose blocks do. FROZEN.
    static let piecesWithNoLabel: Set<RecipeCountNoun> = [.sheet, .cube, .bar, .log, .ball, .loaf]
    static let labelledBlocks = #"\b(?:tofu|tempeh|cheese|cheddar|feta|halloumi|paneer|mozzarella|butter|seitan|queso|mantequilla)\b"#

    /// Whether a size beside a count is the weight of all of it ("12 (about 500 g) new potatoes", "3 bags (600 g total)
    /// spinach"): it says so, or counts a food and no container whose label it is, no piece, and no size in a hyphen.
    private static func isOfAll(_ line: String, shape: Int, container: RecipeCountNoun?, food: String) -> Bool {
        if RecipeLineText.has(ofEach, in: line) { return false }
        if RecipeLineText.has(ofAll, in: line) { return true }
        // "2 scoops (62g) protein powder" is 62 g in all.
        if container == .scoop { return shapes[shape].isBracketed }
        // So are "10 sheets (270 g) filo" and "2 blocks (45 g) curry roux": shapes that carry no label. A block of tofu does.
        if let container, piecesWithNoLabel.contains(container) || (container == .block && !RecipeLineText.has(labelledBlocks, in: food)) || (container == .packet && RecipeLineText.has(#"\b(?:yeast|gelatine?|levadura|gelatina)\b"#, in: food)) { return shapes[shape].isBracketed }
        guard shape == 0, container == nil, !RecipeLineText.has(#"\(\s*(?:about\s+)?[\d.]+\s*-\s*\p{L}"#, in: line) else { return false }
        return RecipeLineText.has(#"\(\s*(?:about|approx|~|around|roughly)"#, in: line) || !RecipeLineText.has(pieceNouns, in: food)
    }

    /// The unit a package's size word names.
    static func sizeUnit(_ word: String) -> RecipeUnit? {
        let folded = LanguagePack.folded(word.replacingOccurrences(of: ".", with: " "))
        if folded.hasPrefix("fl") { return .fluidOunce }
        return RecipeUnit.normalized(folded, languages: .englishOnly)
    }

    // MARK: - Counted things

    /// A food counted by what it grows as, is cut as or comes in.
    struct Counted: Equatable {
        /// How many.
        var quantity: Double
        /// Of what.
        var noun: RecipeCountNoun
        /// The words of the food, uncleaned.
        var food: String
    }

    /// `line` (normalized) as a counted thing ("1 big head of garlic", "2 celery stalks, diced"), or nil.
    static func counted(_ line: String) -> Counted? {
        if let before = nounBefore(line) { return before }
        return nounAfter(line)
    }

    /// The noun before its food: "1 head garlic", "3 sprigs of thyme", "1 can coconut milk".
    private static func nounBefore(_ line: String) -> Counted? {
        let pattern = "^(" + RecipeLineAmounts.number + #")\s*(?:(?:small|large|medium|big|fresh|whole|full|good|heaped|heaping|generous)\s+)*([\p{L}]+)\b\.?\s+(?:of\s+|de\s+)?(.+)$"#
        guard let found = RecipeLineText.groups(pattern, in: line), let quantity = found[1].flatMap(RecipeLineAmounts.value),
              let word = found[2].map({ LanguagePack.folded($0) }), let food = found[3], food.first?.isLetter == true || food.hasPrefix("(") else { return nil }
        let next = LanguagePack.folded(String(food.prefix { $0.isLetter }))
        if word == "stick" || word == "sticks" {
            return RecipeCountNoun.stalkSticks.contains(next) ? Counted(quantity: quantity, noun: .stalk, food: food) : nil
        }
        guard let noun = RecipeCountNoun.word(word), !(noun.isFoodToo && RecipeCountNoun.ownNames.contains(next)),
              noun != .rib || next == "celery" || next == "of" else { return nil }
        return Counted(quantity: quantity, noun: noun, food: food)
    }

    /// The foods a noun behind them counts, for the nouns that are also the end of other foods' names ("2 stock cubes",
    /// but "4 ice cream bars"). FROZEN.
    static let nounFoods: [RecipeCountNoun: Set<String>] = [
        .rib: ["celery"], .cube: ["bouillon", "stock", "broth", "ice"], .strip: ["bacon", "jerky", "nori", "pepper"], .heart: ["romaine", "lettuce", "celery"],
        .ear: ["corn"], .cob: ["corn"], .head: ["garlic", "cauliflower", "broccoli", "lettuce", "cabbage"]
    ]

    /// The noun after its food: "2 celery stalks", "4 bacon strips", "10 mint leaves, torn".
    private static func nounAfter(_ line: String) -> Counted? {
        let pattern = "^(" + RecipeLineAmounts.number + #")\s+(?:(?:small|large|medium)\s+)?([\p{L}][\p{L}'’ -]{1,40}?)\s+([\p{L}]+)(?=\s*(?:$|[,(])|\s+(?:chopped|minced|diced|sliced|torn|halved|crushed|peeled|picked|finely|roughly|thinly|freshly|plus|for|to|cut|with|on)\b)(.*)$"#
        guard let found = RecipeLineText.groups(pattern, in: line), let quantity = found[1].flatMap(RecipeLineAmounts.value),
              let food = found[2], let word = found[3].map({ LanguagePack.folded($0) }) else { return nil }
        let foods = LanguagePack.folded(food).split(separator: " ").map(String.init)
        // "1 lime in wedges": one lime.
        guard let last = foods.last, !["in", "into", "as"].contains(last), foods.count <= 4, RecipeUnit.englishSpellings[foods[0]] == nil else { return nil }
        let noun: RecipeCountNoun? = word.hasPrefix("stick") ? (RecipeCountNoun.stalkSticks.contains(last) ? .stalk : nil) : RecipeCountNoun.word(word)
        guard let noun, RecipeCountNoun.followingNouns.contains(noun), nounFoods[noun]?.contains(last) ?? true,
              !(noun == .leaf && RecipeCountNoun.leafFoods.contains(last)), noun != .bunch else { return nil }
        return Counted(quantity: quantity, noun: noun, food: food + (found[4] ?? ""))
    }

    // MARK: - Juice and zest

    /// The fruits whose juice or zest a line counts by the fruit. FROZEN.
    static let citrus = #"(lemm?ons?|lemins?|limes?|lines?|oranges?|grapefruits?|clementines?|mandarins?)"#

    /// The juice or zest of so many of a fruit.
    struct Citrus: Equatable {
        /// How many fruits.
        var quantity: Double
        /// What is taken of them ("lemon juice", "lime zest").
        var name: String
    }

    /// `line` as the juice or zest of a counted fruit ("juice of half a lemon", "1 lime, juiced", "1/2
    /// lemon juice"), or nil. The fruit is what is counted, so the line is `quantity` each of the juice.
    static func citrusPart(_ line: String, languages: InputLanguages) -> Citrus? {
        let folded = RecipeLineText.replacing(#"^(?:the\s+|fresh\s+|freshly\s+squeezed\s+)+"#, in: line, with: "")
        if let found = RecipeLineText.groups(#"^(juice|zest|jest|grated zest|finely grated zest)\s+(?:(?:of|from)\s+|(?=\d))(.+)$"#, in: folded), let part = found[1], let rest = found[2] {
            let counted = RecipeLineAmounts.normalized(RecipeWebImporter.foldingVulgarFractions(rest), languages: languages)
            let pattern = "^(" + RecipeLineAmounts.number + #")?\s*(?:(?:large|small|medium|fresh|whole|ripe|juicy|unwaxed|organic|meyer|blood|navel|key)\s+)*"# + citrus + #"\b\W*(.*)$"#
            guard let fruit = RecipeLineText.groups(pattern, in: counted), let name = fruit[2],
                  (fruit[3] ?? "").split(separator: " ").count <= 4 else { return nil }
            return Citrus(quantity: fruit[1].flatMap(RecipeLineAmounts.value) ?? 1, name: juice(name, part: part))
        }
        if let found = RecipeLineText.groups("^" + citrus + #"\s+(juice|zest)\s+(?:of|from)\s+("# + RecipeLineAmounts.number + #")\s+(?:large\s+|small\s+|medium\s+)?"# + citrus + #"\W*$"#, in: folded),
           let name = found[1], let part = found[2], let quantity = found[3].flatMap(RecipeLineAmounts.value) {
            return Citrus(quantity: quantity, name: juice(name, part: part))
        }
        let after = "^(" + RecipeLineAmounts.number + #")\s+(?:(?:large|small|medium|fresh|whole|ripe|juicy|unwaxed|organic|meyer|blood|navel|key)\s+)*"# + citrus + #"\s*(?:[,(]\s*)?(?:freshly\s+|finely\s+)?(juiced|juice only|juice|squeezed|zested|zest only|zest)\W*$"#
        guard let found = RecipeLineText.groups(after, in: folded), let quantity = found[1].flatMap(RecipeLineAmounts.value),
              let name = found[2], let part = found[3] else { return nil }
        return Citrus(quantity: quantity, name: juice(name, part: part))
    }

    /// Slips of a citrus fruit. FROZEN.
    static let citrusSlips: [String: String] = ["line": "lime", "lemmon": "lemon", "lemin": "lemon"]

    private static func juice(_ fruit: String, part: String) -> String {
        let folded = LanguagePack.folded(fruit)
        let one = folded.hasSuffix("s") ? String(folded.dropLast()) : folded
        // Slips beside "juice of" that a spelling check cannot see, or sees as another fruit.
        return (citrusSlips[one] ?? one) + (part.lowercased().contains("est") ? " zest" : " juice")
    }

    // MARK: - A second amount

    /// A line without its second amount, and that amount.
    struct Second: Equatable {
        /// The line without it.
        var line: String
        /// The amount.
        var measure: RecipeLineMeasure
        /// It is what one of a counted food weighs ("(6 oz each)"), so it is multiplied by the count.
        var isEach = false
        /// It stands in a bracket with no "about" before it, so it is what the food weighs.
        var isWeight = false
    }

    /// `line` (normalized) without a second amount of the same food, and that amount; nil when it states one.
    static func second(_ line: String, languages: InputLanguages) -> Second? {
        let units = RecipeLineAmounts.unitPattern(languages: languages)
        let amount = #"(?:about|approx\.?|approximately|around|roughly|~|≈|=)?\s*("# + RecipeLineAmounts.number + #")\s?(?:-?\s?ish\s?)?(?:\s?(?:-|–|to)\s?"# + RecipeLineAmounts.number + #")?\s?-?\s?("# + units + #")\b\.?(?:\s?\d+(?:\.\d+)?\s*(?:oz|g)\b)?"#
        let first = "^(" + RecipeLineAmounts.number + #"\s*"# + units + #")\b\.?"#
        // "200g/7oz chicken", "1 cup / 240ml milk", "1 cup or 240 ml milk".
        if let found = RecipeLineText.groups(first + #"\s*(?:/|\bor\b|=)\s*"# + amount + #"(?=[\s,])(.*)$"#, in: line),
           let measure = measure(found[2], found[3], languages: languages) {
            return Second(line: (found[1] ?? "") + (found[4] ?? ""), measure: measure)
        }
        // "1 cup (125 g) flour", "2 chicken breasts (about 1 lb)", "1 squash (about 2 3/4 lb / 1.2 kg), halved".
        if let found = RecipeLineText.groups(#"^([^(]+)\(\s*"# + amount + #"([^()]*)\)(.*)$"#, in: line),
           let measure = measure(found[2], found[3], languages: languages), let before = found[1] {
            let says = LanguagePack.folded(found[4] ?? "")
            let isHedged = RecipeLineText.has(#"\(\s*(?:about|approx|around|roughly|~|≈|or\b)|\(\s*[^()]*(?:-|–|\bto\b|/|ish\b)[^()]*\)"#, in: line)
            return Second(line: before + (found[5] ?? ""), measure: measure, isEach: says.contains("each") || says.contains("per "), isWeight: !isHedged)
        }
        // "3 chops — loin or leg, around 150–180 g each".
        if let found = RecipeLineText.groups(#"^(\d.*?)[,\s]+"# + amount + #"\s+each\W*$"#, in: line), let measure = measure(found[2], found[3], languages: languages), let before = found[1],
           before.contains(where: \.isLetter) {
            return Second(line: before, measure: measure, isEach: true)
        }
        // "2 chicken breasts, about 1 lb", "2 chicken breasts, 500g".
        if let found = RecipeLineText.groups(#"^([^,(]+),\s*"# + amount + #"\s*(?:total|in total)?\s*$"#, in: line),
           let measure = measure(found[2], found[3], languages: languages), let before = found[1] {
            return Second(line: before, measure: measure)
        }
        return nil
    }

    private static func measure(_ number: String?, _ unit: String?, languages: InputLanguages) -> RecipeLineMeasure? {
        guard let value = number.flatMap(RecipeLineAmounts.value),
              let word = unit?.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " "),
              let read = RecipeUnit.normalized(word, languages: languages) else { return nil }
        return RecipeLineMeasure(quantity: value, unit: read.rawValue)
    }
}

nonisolated extension RecipeCountNoun {
    /// Whether the noun also opens the name of a food ("rib eye", "strip steak", "head cheese").
    var isFoodToo: Bool {
        switch self {
        case .rib, .strip, .head, .ball, .sheet, .leaf, .bar, .cube, .box, .fillet: true
        case .bulb, .stalk, .spear, .ear, .cob, .sprig, .bunch, .rasher, .link, .heart, .floret, .wedge, .can, .jar, .packet, .bag,
             .carton, .tub, .container, .package, .tube, .block, .log, .loaf, .sleeve, .scoop, .envelope: false
        }
    }
}
