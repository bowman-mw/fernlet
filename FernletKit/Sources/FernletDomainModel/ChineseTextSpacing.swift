//
//  ChineseTextSpacing.swift
//  FernletDomainModel
//
//  Chinese is written without spaces, and every typed-text engine (units, meals, food words, recipe lines) reads
//  words between spaces. This file puts the spaces in: "2个鸡蛋和一杯牛奶" becomes "2 个 鸡蛋 和 1 杯 牛奶", which the
//  engines then read through the Chinese `LanguagePack` exactly as they read Spanish.
//
//  It is a matching input only, never display text. It runs only while Chinese is an input language
//  (``InputLanguages/spaced(_:splittingFoods:)``) and only on text that holds a Chinese character, so English and
//  Spanish text passes through byte for byte.
//

import Foundation

/// Puts spaces into typed Chinese food text so the space-reading engines can read it.
///
/// The words come from the Chinese pack: a number before a unit ("两杯" → "2 杯"), a unit after a number, the words for
/// "and" and "with" between two foods, and the pack's food words. The longest word wins, and a food word is read
/// before a connector inside it ("和牛" is wagyu, never "and" + "cow").
public nonisolated enum ChineseTextSpacing {
    /// The longest word looked for, in characters.
    static let maximumWordLength = 6

    /// What one stretch of the text is.
    enum Kind: Equatable { case plain, number, unit, connector, food, word }

    /// One stretch of the text and what it was read as.
    struct Piece: Equatable {
        var text: String
        var kind: Kind
        /// How many characters of the source it covers.
        var length: Int
    }

    /// Whether `text` holds a Chinese character.
    public static func holdsHan(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: isHan)
    }

    /// `text` with spaces around its numbers, units and connectors, and full-width punctuation made half-width.
    ///
    /// - Parameters:
    ///   - text: Typed text. Returned unchanged when it holds no Chinese character.
    ///   - splittingFoods: Whether two food words in a row are spaced apart too ("鸡胸肉沙拉" → "鸡胸肉 沙拉"), which a
    ///     word-by-word lookup wants and a name that will be stored does not.
    public static func spaced(_ text: String, splittingFoods: Bool) -> String {
        guard holdsHan(text) else { return text }
        let characters = Array(halfWidth(text))
        var pieces: [Piece] = []
        var index = 0
        // R2: bounded by the text's length; every pass moves forward at least one character.
        while index < characters.count {
            let piece = piece(at: index, of: characters, after: pieces.last)
            index += max(piece.length, 1)
            if piece.kind == .plain, pieces.last?.kind == .plain {
                pieces[pieces.count - 1].text += piece.text
            } else {
                pieces.append(piece)
            }
        }
        return weighed(joined(pieces, splittingFoods: splittingFoods))
    }

    /// "2 斤" → "1000 克" and "3 两" → "150 克": the market weights, which no unit of Fernlet's holds. A range keeps its own.
    private static func weighed(_ spaced: String) -> String {
        guard spaced.contains("斤") || spaced.contains("两") else { return spaced }
        var words = spaced.split(separator: " ").map(String.init)
        // R2: bounded by the text's words.
        for index in words.indices.dropFirst() {
            guard let grams = marketGrams[words[index]], let count = Double(words[index - 1]) else { continue }
            let weight = (count * grams).rounded()
            words[index - 1] = String(Int(min(max(weight, 0), 100_000)))
            words[index] = "克"
        }
        return words.joined(separator: " ")
    }

    /// Mainland China's market weights in grams: a jin is 500, a liang 50.
    private static let marketGrams: [String: Double] = ["斤": 500, "市斤": 500, "两": 50]

    // MARK: - Reading

    private static func piece(at index: Int, of characters: [Character], after last: Piece?) -> Piece {
        let character = characters[index]
        guard character.unicodeScalars.allSatisfy(isHan) else {
            return Piece(text: String(character), kind: .plain, length: 1)
        }
        let words = Vocabulary.shared
        if followsNumber(last), let unit = longest(in: words.units, at: index, of: characters, minimum: 2) {
            return Piece(text: unit, kind: .unit, length: unit.count)
        }
        if let food = longest(in: words.foods, at: index, of: characters, minimum: 2) {
            return Piece(text: food, kind: .food, length: food.count)
        }
        if let number = numeral(at: index, of: characters) { return number }
        if followsNumber(last), let unit = longest(in: words.units, at: index, of: characters, minimum: 1) {
            return Piece(text: unit, kind: .unit, length: unit.count)
        }
        if let last, last.kind != .connector,
           let connector = longest(in: words.connectors, at: index, of: characters, minimum: minimumConnector(after: last)),
           index + connector.count < characters.count {
            return Piece(text: connector, kind: .connector, length: connector.count)
        }
        let kind: Kind = words.foods.contains(String(character)) ? .food : .word
        return Piece(text: String(character), kind: kind, length: 1)
    }

    /// The longest word of `words` that starts at `index`, at least `minimum` characters long.
    private static func longest(in words: Set<String>, at index: Int, of characters: [Character], minimum: Int) -> String? {
        let most = min(maximumWordLength, characters.count - index)
        guard most >= minimum else { return nil }
        // R2: bounded by `maximumWordLength`.
        for length in stride(from: most, through: minimum, by: -1) {
            let candidate = String(characters[index..<index + length])
            if words.contains(candidate) { return candidate }
        }
        return nil
    }

    /// A Chinese number right before a unit ("两杯", "半个", "十二片"), as digits. Nil for a number inside a word.
    private static func numeral(at index: Int, of characters: [Character]) -> Piece? {
        var end = index
        // R2: bounded by a number's few characters.
        while end < characters.count, end - index < 3, digits[characters[end]] != nil || characters[end] == "十" || characters[end] == "半" {
            end += 1
        }
        // R2: the longest number first, down to one character: "一两个" is one or two, "一两肉" one liang.
        for stop in stride(from: end, to: index, by: -1) {
            if let value = value(of: Array(characters[index..<stop])),
               longest(in: Vocabulary.shared.units, at: stop, of: characters, minimum: 1) != nil {
                return Piece(text: value, kind: .number, length: stop - index)
            }
        }
        return nil
    }

    private static let digits: [Character: Int] = [
        "一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9
    ]

    /// "三" → "3", "十二" → "12", "二十" → "20", "半" → "0.5", "两三" → "2-3". Nil for anything else.
    static func value(of numeral: [Character]) -> String? {
        if numeral == ["半"] { return "0.5" }
        guard !numeral.contains("半") else { return nil }
        guard let ten = numeral.firstIndex(of: "十") else {
            let values = numeral.compactMap { digits[$0] }
            if values.count == 2, values[1] == values[0] + 1 { return "\(values[0])-\(values[1])" }
            return values.count == 1 ? String(values[0]) : nil
        }
        let tens = ten == 0 ? 1 : digits[numeral[0]]
        let ones = ten == numeral.count - 1 ? 0 : digits[numeral[numeral.count - 1]]
        guard let tens, let ones, ten <= 1, numeral.count - ten <= 2 else { return nil }
        return String(tens * 10 + ones)
    }

    /// The shortest connector read after `last`: any after a food, and only one of two characters ("还有") after
    /// punctuation, a number or a unit, where a single "和" or "加" more likely starts a word.
    private static func minimumConnector(after last: Piece) -> Int {
        last.kind == .food || last.kind == .word ? 1 : 2
    }

    private static func followsNumber(_ last: Piece?) -> Bool {
        guard let last else { return false }
        if last.kind == .number { return true }
        guard last.kind == .plain, let end = last.text.last(where: { !$0.isWhitespace }) else { return false }
        return end.isNumber
    }

    // MARK: - Writing

    private static func joined(_ pieces: [Piece], splittingFoods: Bool) -> String {
        var text = ""
        var before: Piece?
        // R2: bounded by the pieces, at most one a character.
        for piece in pieces {
            if let before, needsSpace(between: before, and: piece, splittingFoods: splittingFoods) { text += " " }
            text += piece.text
            before = piece
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func needsSpace(between first: Piece, and second: Piece, splittingFoods: Bool) -> Bool {
        if first.kind == .connector || second.kind == .connector { return true }
        if first.kind == .plain {
            return first.text.last.map { $0.isLetter || $0.isNumber } ?? false
        }
        if second.kind == .plain {
            return second.text.first.map { $0.isLetter || $0.isNumber } ?? false
        }
        let isContent = { (kind: Kind) in kind == .food || kind == .word }
        guard isContent(first.kind), isContent(second.kind) else { return true }
        return splittingFoods && !(first.kind == .word && second.kind == .word)
    }

    /// Full-width letters, digits and punctuation as their half-width twins; "、" and "。" as "," and ".".
    private static func halfWidth(_ text: String) -> String {
        let plain = text.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? text
        return plain.replacingOccurrences(of: "、", with: ",").replacingOccurrences(of: "。", with: ".")
    }

    private static func isHan(_ scalar: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value)
    }

    /// The Chinese pack's words, by what they do in a line. Built once.
    struct Vocabulary: Sendable {
        /// Units and count words: read only right after a number.
        let units: Set<String>
        /// The words for "and", "with" and "of": read only between two foods.
        let connectors: Set<String>
        /// Food words, and other words that hold a connector's character and must stay whole.
        let foods: Set<String>

        static let shared = Vocabulary(pack: .chinese)

        init(pack: LanguagePack) {
            units = Set(pack.unitSpellings.keys).union(pack.countWords).union(RecipeSourceWords.chinese.measures.keys).union(["两", "市斤"])
            connectors = Set(pack.mealJoiners + pack.mealCompanions + pack.quantityConnectors)
            // A longer unit word with no number before it ("汤匙") stays one word too, never "汤" (soup) and a rest.
            foods = Set(pack.foodWords.common.keys).union(LanguagePack.chineseWholeWords)
                .subtracting(units.filter { $0.count == 1 }).subtracting(connectors)
        }
    }
}

extension InputLanguages {
    /// `text` with Chinese spaced for the word-reading engines (``ChineseTextSpacing``) while Chinese is an input
    /// language; any other text, and every text in any other language, unchanged.
    ///
    /// - Parameters:
    ///   - text: Typed text.
    ///   - splittingFoods: Whether two food words in a row are spaced apart too.
    public func spaced(_ text: String, splittingFoods: Bool = false) -> String {
        guard contains(.chinese) else { return text }
        return ChineseTextSpacing.spaced(text, splittingFoods: splittingFoods)
    }
}
