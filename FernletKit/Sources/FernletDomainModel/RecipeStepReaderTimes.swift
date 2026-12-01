import Foundation

/// A time a step's words state: where it sits and its short and long ends, in seconds.
nonisolated struct RecipeStepTime: Equatable, Sendable {
    /// The first token of the time.
    var start: Int
    /// One past its last token.
    var end: Int
    /// Its time, or the short end of a range, in seconds.
    var short: Int
    /// The long end of a range, or ``short`` for a single time.
    var long: Int
    /// True for "overnight", "de víspera", "toda la noche": a rest, never heat.
    var overnight = false
    /// True for a bound or an interval ("up to 3 hours", "every 15 minutes") or a time restated in
    /// brackets: not a cooking time.
    var ignored = false
    /// True inside a label ("Oven 1 hour:"), which counts only when the step's words state no time.
    var isLabel = false
    /// The sentence it sits in.
    var sentence = 0
}

/// Reads ``RecipeStepTime``s out of a step's tokens.
nonisolated enum RecipeStepTimeParser {
    /// "Overnight" counts eight hours.
    static let overnightSeconds = 8 * 60 * 60

    /// A number read from the tokens and where the next token starts.
    struct Quantity: Equatable, Sendable {
        /// The value.
        var value: Double
        /// The token after it.
        var next: Int
    }

    /// Every time in `tokens`, in order, none overlapping.
    static func times(in tokens: [RecipeStepToken]) -> [RecipeStepTime] {
        var found: [RecipeStepTime] = []
        var index = 0
        while index < tokens.count {
            if let time = time(in: tokens, at: index) {
                found.append(time)
                index = max(time.end, index + 1)
            } else {
                index += 1
            }
        }
        return found
    }

    /// The time starting at `index`, or nil.
    static func time(in tokens: [RecipeStepToken], at index: Int) -> RecipeStepTime? {
        guard var time = phrase(in: tokens, at: index) ?? measured(in: tokens, at: index) else { return nil }
        time.start = index
        time.short = min(time.short, RecipeStep.maxDurationSeconds)
        time.long = min(max(time.long, time.short), RecipeStep.maxDurationSeconds)
        time.ignored = isBound(tokens, before: index)
        time.isLabel = tokens[index].isLabel
        time.sentence = tokens[index].sentence
        guard time.short > 0 else { return nil }
        return time
    }

    /// The fixed phrases: "overnight", "de víspera", "toda la noche", "hora y media".
    static func phrase(in tokens: [RecipeStepToken], at index: Int) -> RecipeStepTime? {
        let night: [[String]] = [["overnight"], ["all", "night"], ["de", "vispera"], ["toda", "la", "noche"]]
        for words in night where RecipeStepMethodScanner.matches(words, in: tokens, at: index) {
            return RecipeStepTime(start: index, end: index + words.count, short: overnightSeconds,
                                  long: overnightSeconds, overnight: true)
        }
        guard tokens[index].text == "hora", let end = halfTail(tokens, at: index + 1) else { return nil }
        return RecipeStepTime(start: index, end: end, short: 5400, long: 5400)
    }

    /// A number and a unit, or a range of them ("50-60 minutes", "entre dos y tres horas").
    static func measured(in tokens: [RecipeStepToken], at index: Int) -> RecipeStepTime? {
        let between = tokens[index].text == "entre"
        guard let first = quantity(in: tokens, at: between ? index + 1 : index) else { return nil }
        guard let unit = unit(in: tokens, at: first.next) else {
            return sharedUnitRange(in: tokens, first: first, between: between)
        }
        var short = first.value * Double(unit)
        var next = first.next + 1
        if let end = halfTail(tokens, at: next) {
            short += Double(unit) / 2
            next = end
        }
        if let more = smallerTail(tokens, at: next, below: unit) {
            short += more.value
            next = more.next
        }
        let seconds = Int(short.rounded())
        if let upper = rangeTail(tokens, at: next), Int(upper.value.rounded()) > seconds {
            return RecipeStepTime(start: index, end: upper.next, short: seconds, long: Int(upper.value.rounded()))
        }
        return RecipeStepTime(start: index, end: next, short: seconds, long: seconds)
    }

    /// "2 o 3 minutos", "45 to 60 minutes", "entre 2 y 3 horas": two numbers sharing one unit.
    static func sharedUnitRange(in tokens: [RecipeStepToken], first: Quantity, between: Bool) -> RecipeStepTime? {
        guard first.next < tokens.count else { return nil }
        let join = tokens[first.next].text
        guard RecipeStepLexicon.rangeJoins.contains(join) || (between && join == "y"),
              let second = quantity(in: tokens, at: first.next + 1), second.value > first.value,
              let unit = unit(in: tokens, at: second.next) else { return nil }
        return RecipeStepTime(start: 0, end: second.next + 1, short: Int((first.value * Double(unit)).rounded()),
                              long: Int((second.value * Double(unit)).rounded()))
    }

    /// The long end after a full time: "45 minutes to 1 hour".
    static func rangeTail(_ tokens: [RecipeStepToken], at index: Int) -> Quantity? {
        guard index < tokens.count, RecipeStepLexicon.rangeJoins.contains(tokens[index].text),
              let second = quantity(in: tokens, at: index + 1), let unit = unit(in: tokens, at: second.next) else { return nil }
        return Quantity(value: second.value * Double(unit), next: second.next + 1)
    }

    /// A smaller unit after a time: "1 hour 30 minutes", "1 hora y 30 minutos".
    static func smallerTail(_ tokens: [RecipeStepToken], at index: Int, below unitSeconds: Int) -> Quantity? {
        var start = index
        if start < tokens.count, ["and", "y"].contains(tokens[start].text) { start += 1 }
        guard let more = quantity(in: tokens, at: start), more.value >= 1,
              let unit = unit(in: tokens, at: more.next), unit < unitSeconds else { return nil }
        return Quantity(value: more.value * Double(unit), next: more.next + 1)
    }

    /// "and a half", "and half", "y media" after a unit: where it ends.
    static func halfTail(_ tokens: [RecipeStepToken], at index: Int) -> Int? {
        let tails: [[String]] = [["and", "a", "half"], ["and", "half"], ["y", "media"], ["y", "medio"]]
        let match = tails.first { RecipeStepMethodScanner.matches($0, in: tokens, at: index) }
        return match.map { index + $0.count }
    }

    /// Seconds in the unit at `index`, or nil.
    static func unit(in tokens: [RecipeStepToken], at index: Int) -> Int? {
        guard index < tokens.count, tokens[index].kind == .word else { return nil }
        return RecipeStepLexicon.unitSeconds[tokens[index].text]
    }

    /// The number at `index`: digits with a fraction after ("1 ½", "1 1/2"), or a spelled number.
    static func quantity(in tokens: [RecipeStepToken], at index: Int) -> Quantity? {
        guard index < tokens.count else { return nil }
        let token = tokens[index]
        switch token.kind {
        case .number:
            let next = index + 1
            if next < tokens.count, !token.isFraction, tokens[next].isFraction, tokens[next].value < 1 {
                return Quantity(value: token.value + tokens[next].value, next: next + 1)
            }
            return Quantity(value: token.value, next: next)
        case .word: return spelled(tokens, at: index)
        case .mark: return nil
        }
    }

    /// A spelled number: "an", "twenty five", "cuarenta y cinco", "half an", "media".
    static func spelled(_ tokens: [RecipeStepToken], at index: Int) -> Quantity? {
        let word = tokens[index].text
        if ["half", "media", "medio"].contains(word) {
            let skipsArticle = index + 1 < tokens.count && ["a", "an"].contains(tokens[index + 1].text)
            return Quantity(value: 0.5, next: index + (skipsArticle ? 2 : 1))
        }
        guard let value = RecipeStepLexicon.numberWords[word] else { return nil }
        guard value >= 20 else { return Quantity(value: value, next: index + 1) }
        if let units = unitsWord(tokens, at: index + 1) { return Quantity(value: value + units, next: index + 2) }
        let afterEntre = index > 0 && tokens[index - 1].text == "entre"
        if !afterEntre, index + 1 < tokens.count, tokens[index + 1].text == "y", let units = unitsWord(tokens, at: index + 2) {
            return Quantity(value: value + units, next: index + 3)
        }
        return Quantity(value: value, next: index + 1)
    }

    /// A spelled 1…9 at `index` ("five", "cinco"), not "a"/"an"/"un".
    static func unitsWord(_ tokens: [RecipeStepToken], at index: Int) -> Double? {
        guard index < tokens.count, !["a", "an", "un", "una", "another"].contains(tokens[index].text),
              let value = RecipeStepLexicon.numberWords[tokens[index].text], value < 10 else { return nil }
        return value
    }

    /// True when the words before `index` make the time a bound or interval ("up to", "hasta", "every").
    static func isBound(_ tokens: [RecipeStepToken], before index: Int) -> Bool {
        var cursor = index - 1
        for _ in 0..<3 {
            guard cursor >= 0 else { return false }
            let word = tokens[cursor].text
            if RecipeStepLexicon.boundWords.contains(word) { return true }
            if word == "to", cursor > 0, tokens[cursor - 1].text == "up" { return true }
            guard RecipeStepLexicon.hedges.contains(word) else { return false }
            cursor -= 1
        }
        return false
    }
}
