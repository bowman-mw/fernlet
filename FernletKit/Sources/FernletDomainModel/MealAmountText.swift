// MealAmountText.swift
// Food search review 2026-11-29, findings F7 and F8 (the owner's calls of 2026-11-30): a typed meal's
// amounts and everyday short forms are rewritten into the spelling every resolver tier already reads.
// Pure value logic over the typed text; nothing here touches the catalog.

import Foundation

/// Rewrites the amounts and short forms a person types into a meal ("half a banana", "1/2 cup
/// oatmeal", "two eggs", "200g chicken", "oj") into the plain spelling the resolver's tiers read
/// ("0.5 banana", "0.5 cup oatmeal", "2 eggs", "200 g chicken", "orange juice").
///
/// **Why a rewrite, not a parser per tier.** Three tiers read an amount, each its own way: the
/// whole-description probe reads a count word only before a unit word, the plan tier read the first
/// digit run of the folded text (so "1/2 cup" was 1 cup and "1.5 cups" was 1), and the dish templates
/// have a third reader. One rewrite, applied once before any of them, gives all three the same digits.
///
/// What it rewrites, in order:
/// - **Glued units:** "200g", "12oz", "250ml" gain their space (``gluedUnits``).
/// - **Fractions:** "1 1/2", "1/2", "½", "1½" become decimals.
/// - **Half:** "half a banana", "half an apple", "a half cup", "half cup" become 0.5.
/// - **Count words:** "two eggs", "a dozen eggs", "a couple of eggs" become digits — only where a meal
///   item starts (the start of the text, or after "and", "with", "plus", a comma or "&"), and never
///   before a word that makes the number part of a food's name (``nameWordsAfterACount``: "three
///   bean salad", "five spice", "seven up").
/// - **Short forms** (``shortForms``): "oj", "pb", "pb and j", "mac and cheese".
///
/// Every word list is a FROZEN ENGLISH MATCHING INPUT (localization wall): typed English, never
/// displayed. `LocalizationBoundaryTests.frozenMealAmountWords` pins them.
///
/// Bounded (Power-of-10 R2): a text over ``maxCharacters`` is returned as typed, and each rule is one
/// regular-expression pass or one pass over its words.
public nonisolated enum MealAmountText {
    /// The longest text the rewrite reads; a longer one is returned unchanged.
    static let maxCharacters = 512

    /// Units a number may be glued to ("200g"), longest first so "ml" is not read as "m" + "l".
    static let gluedUnits = ["tbsp", "tsp", "cups", "cup", "lbs", "lb", "kg", "ml", "oz", "g", "l"]

    /// Count words and the digits they stand for.
    static let countWords: [String: String] = [
        "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7",
        "eight": "8", "nine": "9", "ten": "10", "eleven": "11", "twelve": "12"
    ]

    /// Words that make a preceding count word part of a food's NAME: "three bean salad", "four cheese
    /// pizza", "five spice", "seven up", "seven layer dip", "one pot pasta".
    static let nameWordsAfterACount: Set<String> = [
        "bean", "cheese", "spice", "up", "layer", "pot", "grain", "berry", "bite", "alarm", "star", "meat", "pepper"
    ]

    /// Words after which a new meal item starts, so a count word there is a count.
    static let itemStarters: Set<String> = ["and", "with", "plus"]

    /// Unicode fraction characters and their decimals.
    static let fractionCharacters: [Character: String] = [
        "½": ".5", "¼": ".25", "¾": ".75", "⅓": ".33", "⅔": ".67"
    ]

    /// Everyday short forms and the food they mean, as whole phrases (regular-expression sources,
    /// matched case-insensitively at word boundaries). Longest first: "pb and j" before "pb".
    static let shortForms: [(pattern: String, food: String)] = [
        (#"\bpb\s*(?:&|and|n)\s*j\b"#, "peanut butter and jelly sandwich"),
        (#"\bpbj\b"#, "peanut butter and jelly sandwich"),
        (#"\bmac\s*(?:&|and|n|'n')\s*cheese\b"#, "macaroni and cheese"),
        (#"\boj\b"#, "orange juice"),
        (#"\bpb\b"#, "peanut butter")
    ]

    /// `text` with its amounts and short forms in the resolver's spelling; see the type.
    public static func canonicalized(_ text: String) -> String {
        guard text.count <= maxCharacters, !text.isEmpty else { return text }
        var result = expandingShortForms(in: FoodShortQuery.respelled(text))
        result = separatingGluedUnits(in: result)
        result = decimalFractions(in: result)
        result = halves(in: result)
        return shotsAsCounts(in: countWordsAsDigits(in: result))
    }

    /// The first number an item states ("2 eggs" → 2, "0.5 cup oatmeal" → 0.5, "1.5 cups" → 1.5), read
    /// from the text's own words so a decimal point survives, or nil when it states none. R2: one pass.
    public static func leadingCount(in item: String) -> Double? {
        for word in item.split(whereSeparator: \.isWhitespace).prefix(maxCharacters) {
            let trimmed = word.trimmingCharacters(in: CharacterSet(charactersIn: ",;:()"))
            if let value = Double(trimmed), value.isFinite, value > 0 { return value }
        }
        return nil
    }

    /// The food an item names, without its amount: "2 eggs" → "eggs", "0.5 cup oatmeal" → "oatmeal", "1
    /// slice toasted white bread" → "toasted white bread", "chicken breast 200 g" → "chicken breast".
    /// A number is dropped, with the unit word right after it and an "of" after that. The resolver
    /// scores a bind against this text: the scorer drops a count from its search words and still
    /// measures the phrase WITH it, so "2 eggs" scored the egg row 58 where "eggs" scores it 807, and
    /// a perfectly bound item looked unsure. A leading article goes the same way (``leadingArticles``):
    /// "a big mac" scored McDonald's Big Mac 119 where "big mac" scores it 369. `item` unchanged when
    /// nothing but an amount would be left.
    /// R2: one pass over the item's words.
    public static func foodText(of item: String) -> String {
        let words = item.split(whereSeparator: \.isWhitespace).map(String.init)
        var kept: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index].trimmingCharacters(in: CharacterSet(charactersIn: ",;:()"))
            guard Double(word) != nil else {
                kept.append(words[index])
                index += 1
                continue
            }
            index += 1
            if index < words.count, RecipeUnit.normalized(FoodItemSearch.normalized(words[index])) != nil {
                index += 1
                if index < words.count, words[index].lowercased() == "of" { index += 1 }
            }
        }
        if kept.count > 1, leadingArticles.contains(kept[0].lowercased()) { kept.removeFirst() }
        return kept.isEmpty ? item : kept.joined(separator: " ")
    }

    /// The words that open an item without naming its food: "a big mac", "an apple", "some rice".
    static let leadingArticles: Set<String> = ["a", "an", "the", "some"]

    /// ``shortForms`` applied in order.
    static func expandingShortForms(in text: String) -> String {
        shortForms.reduce(text) { partial, form in
            partial.replacingOccurrences(of: form.pattern, with: form.food, options: [.regularExpression, .caseInsensitive])
        }
    }

    /// "200g" → "200 g", "12oz" → "12 oz".
    static func separatingGluedUnits(in text: String) -> String {
        let units = gluedUnits.joined(separator: "|")
        return text.replacingOccurrences(
            of: #"(?<![A-Za-z0-9])(\d+(?:\.\d+)?)("# + units + #")\b"#, with: "$1 $2",
            options: [.regularExpression, .caseInsensitive]
        )
    }

    /// "1 1/2" → "1.5", "1/2" → "0.5", "1½" → "1.5", "½" → "0.5". A fraction with a zero or oversized
    /// part is left as typed.
    static func decimalFractions(in text: String) -> String {
        var result = ""
        var previous: Character = " "
        for character in text {
            if let decimal = fractionCharacters[character] {
                result += previous.isNumber ? decimal : "0" + decimal
            } else {
                result.append(character)
            }
            previous = character
        }
        result = replacingFractions(in: result, pattern: #"(?<![\d./])(\d{1,3})\s+(\d{1,2})/(\d{1,2})(?![\d/])"#, hasWhole: true)
        return replacingFractions(in: result, pattern: #"(?<![\d./])(\d{1,2})/(\d{1,2})(?![\d/])"#, hasWhole: false)
    }

    /// One fraction rule of ``decimalFractions(in:)``. R2: at most ``maxCharacters`` matches.
    private static func replacingFractions(in text: String, pattern: String, hasWhole: Bool) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var result = text
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).prefix(maxCharacters)
        for match in matches.reversed() {
            let parts = (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: text).map { Double(text[$0]) ?? 0 } }
            guard parts.count == (hasWhole ? 3 : 2), let range = Range(match.range, in: result),
                  let denominator = parts.last, denominator > 0 else { continue }
            let numerator = parts[parts.count - 2]
            let value = (hasWhole ? parts[0] : 0) + numerator / denominator
            result.replaceSubrange(range, with: decimalText(value))
        }
        return result
    }

    /// A count as the shortest decimal text: 0.5, 1.5, 0.33, 2.
    static func decimalText(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }

    /// "half a banana" → "0.5 banana", "a half cup" → "0.5 cup", "half cup" → "0.5 cup".
    static func halves(in text: String) -> String {
        text.replacingOccurrences(
            of: #"\b(?:a\s+)?half(?:\s+of)?(?:\s+an?)?\s+(?=[A-Za-z])"#, with: "0.5 ",
            options: [.regularExpression, .caseInsensitive]
        )
    }

    /// "a shot of vodka" → "1 vodka", "2 shots of tequila" → "2 tequila": a shot is a count of the
    /// drink, and the drink's own row says what one is (a spirit's "shot", 42 g). Read only where a
    /// meal item starts: after a number, or as "shot of" / "a shot of" at the start of the text or
    /// after "and", "with", "plus" or a comma. "ginger shot" and "a double shot of espresso" name a
    /// food and are left alone. FROZEN English matching input
    /// (`LocalizationBoundaryTests.frozenMealAmountWords`).
    static func shotsAsCounts(in text: String) -> String {
        text.replacingOccurrences(
            of: countedShotsPattern, with: "$1 ", options: [.regularExpression, .caseInsensitive]
        ).replacingOccurrences(
            // "$1" then a literal "1": the pattern has one group, so "$11" cannot mean an eleventh.
            of: oneShotPattern, with: "$11 ", options: [.regularExpression, .caseInsensitive]
        )
    }

    /// A number, then "shot of" or "shots of", then a word: group 1 is the number.
    static let countedShotsPattern = #"(?<![\w.])(\d+(?:\.\d+)?)\s+shots?\s+of\s+(?=[A-Za-z])"#

    /// "shot of" or "a shot of" where an item starts, then a word: group 1 is what came before it.
    static let oneShotPattern = #"(^\s*|\b(?:and|with|plus)\s+|,\s*)(?:an?\s+)?shot\s+of\s+(?=[A-Za-z])"#

    /// Count words to digits where a meal item starts. R2: one pass over the words.
    static func countWordsAsDigits(in text: String) -> String {
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        var result: [String] = []
        var index = 0
        while index < words.count {
            let word = words[index].lowercased()
            let startsItem = result.last.map { last in
                itemStarters.contains(last.lowercased()) || last.hasSuffix(",") || last == "&"
            } ?? true
            let next = index + 1 < words.count ? words[index + 1].lowercased() : ""
            let afterNext = index + 2 < words.count ? words[index + 2].lowercased() : ""
            if startsItem, word == "a" || word == "an", next == "dozen" {
                result.append("12")
                index += 2
            } else if startsItem, word == "a", next == "couple" {
                result.append("2")
                index += afterNext == "of" ? 3 : 2
            } else if startsItem, word == "dozen", !next.isEmpty {
                result.append("12")
                index += 1
            } else if startsItem, let digits = countWords[word], !next.isEmpty,
                      !nameWordsAfterACount.contains(next.trimmingCharacters(in: .punctuationCharacters)) {
                result.append(digits)
                index += 1
            } else {
                result.append(words[index])
                index += 1
            }
        }
        return result.joined(separator: " ")
    }
}
