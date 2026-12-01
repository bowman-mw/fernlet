import Foundation

/// Everything the reader finds in one step's words, before it chooses: tokens, times, method words,
/// heats, "off the heat" marks, and where the step offers alternatives.
nonisolated struct RecipeStepScan: Sendable {
    /// The step's tokens.
    let tokens: [RecipeStepToken]
    /// Every stated time.
    let times: [RecipeStepTime]
    /// Every method word.
    let mentions: [RecipeStepMethodMention]
    /// Oven temperatures.
    let ovens: [RecipeStepHeatReading]
    /// Hob settings.
    let hobs: [RecipeStepHeatReading]
    /// Pressure-cooker and slow-cooker settings.
    let appliances: [RecipeStepHeatReading]
    /// Positions of "off the heat" and its kin.
    let offHeat: [Int]
    /// Positions of an "or" between two times of one sentence ("4 hours, or overnight").
    let separators: [Int]
    /// True when the step names a liquid, which makes a plain "cook" a simmer.
    let hasLiquid: Bool

    /// Scans `text`.
    init(_ text: String) {
        let tokens = RecipeStepLexer.tokens(of: text)
        let mentions = RecipeStepMethodScanner.mentions(in: tokens)
        let appliance = mentions.contains { $0.method == .pressureCook || $0.method == .slowCook }
        let times = Self.withRestatementsIgnored(RecipeStepTimeParser.times(in: tokens), tokens: tokens)
        self.tokens = tokens
        self.mentions = mentions
        self.times = times
        ovens = RecipeStepHeatScanner.ovens(in: tokens)
        hobs = RecipeStepSettingScanner.hobs(in: tokens, appliance: appliance)
        appliances = RecipeStepSettingScanner.appliances(in: tokens, appliance: appliance)
        offHeat = RecipeStepSettingScanner.offHeat(in: tokens)
        separators = Self.separators(in: tokens, times: times)
        hasLiquid = tokens.contains { RecipeStepLexicon.liquids.contains($0.text) }
    }

    /// The token range of sentences `first...last` (empty when none).
    func span(sentences first: Int, through last: Int) -> Range<Int> {
        let start = tokens.firstIndex { $0.sentence >= first } ?? tokens.count
        let end = tokens.firstIndex { $0.sentence > last } ?? tokens.count
        return start..<max(start, end)
    }

    /// The tokens of `position`'s sentence between the nearest "or" separators around it.
    func segment(containing position: Int) -> Range<Int> {
        let sentence = tokens[position].sentence
        let whole = span(sentences: sentence, through: sentence)
        let start = separators.last { whole.contains($0) && $0 < position } ?? whole.lowerBound
        let end = separators.first { whole.contains($0) && $0 > position } ?? whole.upperBound
        return start..<max(start, end)
    }

    /// The last sentence number (0 for an empty step).
    var lastSentence: Int { tokens.last?.sentence ?? 0 }

    /// A time in brackets right after another ("overnight (minimum 12 hours)") restates it: ignored.
    static func withRestatementsIgnored(_ times: [RecipeStepTime], tokens: [RecipeStepToken]) -> [RecipeStepTime] {
        var result = times
        for index in result.indices where index > 0 {
            let previous = result[index - 1]
            guard previous.sentence == result[index].sentence, !previous.ignored else { continue }
            let between = tokens[previous.end..<result[index].start]
            guard let open = between.firstIndex(where: { $0.text == "(" }), open - previous.end <= 4,
                  !between.contains(where: { $0.text == ")" }) else { continue }
            result[index].ignored = true
        }
        return result
    }

    /// Positions of each free "or"/"o" with a time before it and a time after it in its sentence, and
    /// no "until"/"then" before that later time.
    static func separators(in tokens: [RecipeStepToken], times: [RecipeStepTime]) -> [Int] {
        tokens.indices.filter { index in
            let token = tokens[index]
            guard token.kind == .word, ["or", "o"].contains(token.text), !token.isLabel,
                  !times.contains(where: { $0.start <= index && index < $0.end }) else { return false }
            let sentenceTimes = times.filter { !$0.ignored && !$0.isLabel && $0.sentence == token.sentence }
            guard sentenceTimes.contains(where: { $0.end <= index }),
                  let after = sentenceTimes.first(where: { $0.start > index }) else { return false }
            return !tokens[(index + 1)..<after.start].contains { RecipeStepLexicon.alternativeBlockers.contains($0.text) }
        }
    }
}
