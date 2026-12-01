import Foundation

/// One word, number or mark of a recipe step's folded text, with the sentence it sits in.
nonisolated struct RecipeStepToken: Equatable, Sendable {
    /// What the token is.
    enum Kind: Equatable, Sendable {
        /// A run of letters, lowercased and folded ("ebullicion").
        case word
        /// A number ("50", "1.5", "1/2", "½"), its value in ``RecipeStepToken/value``.
        case number
        /// A mark kept for reading: "°", ":", "-", "/", "(", ")", ",", "~".
        case mark
    }

    /// What the token is.
    var kind: Kind
    /// The folded word, the number as written, or the mark.
    var text: String
    /// A number's value; 0 for a word or a mark.
    var value: Double = 0
    /// True for a fraction ("1/2", "½"), which adds to a whole number before it ("1 ½").
    var isFraction = false
    /// The sentence the token sits in (a step's sentences are numbered from 0).
    var sentence = 0
    /// True inside a label: the short text before a colon that starts a sentence ("Oven 1 hour:").
    var isLabel = false
}

/// Splits a step's words into ``RecipeStepToken``s: folded, numbers read, sentences and labels marked.
nonisolated enum RecipeStepLexer {
    /// Fraction characters and their values.
    static let fractions: [Character: Double] = [
        "½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125, "⅜": 0.375, "⅝": 0.625, "⅞": 0.875,
    ]
    /// Characters that end a sentence.
    static let breaks: Set<Character> = [".", "!", "?", ";", "\n", "\r"]
    /// Marks kept as tokens.
    static let marks: Set<Character> = ["°", ":", "-", "/", "(", ")", ",", "~"]

    /// The running state of one lexing pass.
    struct State {
        /// The tokens so far.
        var tokens: [RecipeStepToken] = []
        /// The current sentence.
        var sentence = 0

        /// Appends a token in the current sentence.
        mutating func append(_ kind: RecipeStepToken.Kind, _ text: String, value: Double = 0, fraction: Bool = false) {
            tokens.append(RecipeStepToken(kind: kind, text: text, value: value, isFraction: fraction, sentence: sentence))
        }

        /// Starts a new sentence, unless the current one is still empty.
        mutating func endSentence() {
            guard let last = tokens.last, last.sentence == sentence else { return }
            sentence += 1
        }
    }

    /// `text` lowercased and folded, with the degree and dash spellings recipes use made one.
    static func normalized(_ text: String) -> String {
        var folded = text.replacingOccurrences(of: "º", with: "°").replacingOccurrences(of: "˚", with: "°")
        for dash in ["–", "—", "−", "‐", "‑"] { folded = folded.replacingOccurrences(of: dash, with: "-") }
        folded = folded.replacingOccurrences(of: "’", with: "'")
        return folded.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The tokens of `text`, with sentences numbered and labels marked.
    static func tokens(of text: String) -> [RecipeStepToken] {
        let chars = Array(normalized(text))
        var state = State()
        var index = 0
        while index < chars.count {
            let next = lex(chars, at: index, into: &state)
            assert(next > index, "the lexer always moves forward")
            index = max(next, index + 1)
        }
        return labelled(state.tokens)
    }

    /// Reads one token (or skips one character) at `index`; returns where the next one starts.
    static func lex(_ chars: [Character], at index: Int, into state: inout State) -> Int {
        let char = chars[index]
        if char.isNewline || breaks.contains(char) {
            state.endSentence()
            return index + 1
        }
        if let value = fractions[char] {
            state.append(.number, String(char), value: value, fraction: true)
            return index + 1
        }
        if char.isASCII, char.isWholeNumber { return number(chars, from: index, into: &state) }
        if char.isLetter { return word(chars, from: index, into: &state) }
        let joinsWords = char == "-" && state.tokens.last?.kind == .word && index + 1 < chars.count && chars[index + 1].isLetter
        if marks.contains(char), !joinsWords { state.append(.mark, String(char)) }
        return index + 1
    }

    /// Reads a word from `start`.
    static func word(_ chars: [Character], from start: Int, into state: inout State) -> Int {
        var end = start
        for index in start..<chars.count {
            let char = chars[index]
            let apostrophe = char == "'" && index + 1 < chars.count && chars[index + 1].isLetter
            guard char.isLetter || apostrophe else { break }
            end = index + 1
        }
        state.append(.word, String(chars[start..<end]))
        return end
    }

    /// Reads a number from `start`: digits, a decimal ("1.5", "1,5") or a fraction ("1/2").
    static func number(_ chars: [Character], from start: Int, into state: inout State) -> Int {
        let whole = digits(chars, from: start)
        let wholeValue = Double(String(chars[start..<whole])) ?? 0
        guard whole + 1 < chars.count, isDigit(chars[whole + 1]) else {
            state.append(.number, String(chars[start..<whole]), value: wholeValue)
            return whole
        }
        let tail = digits(chars, from: whole + 1)
        let tailText = String(chars[(whole + 1)..<tail])
        switch chars[whole] {
        case "/":
            let denominator = Double(tailText) ?? 0
            guard denominator > 0 else { break }
            state.append(.number, String(chars[start..<tail]), value: wholeValue / denominator, fraction: true)
            return tail
        case ".", ",":
            guard chars[whole] == "." || tailText.count == 1 else { break }
            state.append(.number, String(chars[start..<tail]), value: Double("\(Int(wholeValue)).\(tailText)") ?? wholeValue)
            return tail
        default: break
        }
        state.append(.number, String(chars[start..<whole]), value: wholeValue)
        return whole
    }

    /// One past the run of ASCII digits from `start`.
    static func digits(_ chars: [Character], from start: Int) -> Int {
        var end = start
        for index in start..<chars.count {
            guard isDigit(chars[index]) else { break }
            end = index + 1
        }
        return end
    }

    /// True for an ASCII digit.
    static func isDigit(_ char: Character) -> Bool { char.isASCII && char.isWholeNumber }

    /// `tokens` with each sentence's leading labels marked ("SLOW-COOK: Oven 45 minutes: Bring …").
    static func labelled(_ tokens: [RecipeStepToken]) -> [RecipeStepToken] {
        var result = tokens
        for index in result.indices where index == 0 || result[index].sentence != result[index - 1].sentence {
            markLabels(&result, from: index)
        }
        return result
    }

    /// Marks up to three leading labels of the sentence starting at `start`.
    static func markLabels(_ tokens: inout [RecipeStepToken], from start: Int) {
        var head = start
        for _ in 0..<3 {
            guard head < tokens.count, tokens[head].sentence == tokens[start].sentence,
                  let colon = labelColon(tokens, from: head) else { return }
            for index in head...colon { tokens[index].isLabel = true }
            head = colon + 1
        }
    }

    /// The colon closing a label that starts at `head`: one to six words or numbers, then ":".
    static func labelColon(_ tokens: [RecipeStepToken], from head: Int) -> Int? {
        var count = 0
        for index in head..<min(tokens.count, head + 14) {
            let token = tokens[index]
            guard token.sentence == tokens[head].sentence else { return nil }
            if token.kind == .mark, token.text == ":" {
                let clock = index > head && tokens[index - 1].kind == .number
                    && index + 1 < tokens.count && tokens[index + 1].kind == .number
                return count >= 1 && !clock ? index : nil
            }
            if token.kind != .mark { count += 1 }
            guard count <= 6 else { return nil }
        }
        return nil
    }
}
