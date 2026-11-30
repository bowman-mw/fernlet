import Foundation

/// A heat a step's words name, and where.
nonisolated struct RecipeStepHeatReading: Equatable, Sendable {
    /// The heat (oven degrees, a hob setting or an appliance setting).
    var heat: RecipeStepHeat
    /// The token it starts at.
    var position: Int
    /// The sentence it sits in.
    var sentence: Int
}

/// Reads oven temperatures, hob settings and appliance settings out of a step's tokens.
nonisolated enum RecipeStepHeatScanner {
    /// How a temperature was written.
    enum Scale: Equatable, Sendable {
        /// °F.
        case fahrenheit
        /// °C.
        case celsius
        /// Degrees with no scale, or a bare number after "bake at": ≥ 250 is °F, 100–249 °C.
        case bare
    }

    /// Oven temperatures, a °F and °C written together ("180°C / 350°F (160°C fan)") made one.
    static func ovens(in tokens: [RecipeStepToken]) -> [RecipeStepHeatReading] {
        var grouped: [RecipeStepHeatReading] = []
        for index in tokens.indices {
            guard let reading = oven(in: tokens, at: index) else { continue }
            if var last = grouped.last, last.sentence == reading.sentence, index - last.position <= 8 {
                last.heat.fahrenheit = last.heat.fahrenheit ?? reading.heat.fahrenheit
                last.heat.celsius = last.heat.celsius ?? reading.heat.celsius
                grouped[grouped.count - 1] = last
            } else {
                grouped.append(reading)
            }
        }
        return grouped
    }

    /// The oven temperature at `index` ("350°F", "180 ºC", "350 degrees", "bake at 325", "gas mark 4").
    static func oven(in tokens: [RecipeStepToken], at index: Int) -> RecipeStepHeatReading? {
        if let gas = gasMark(in: tokens, at: index) { return gas }
        let token = tokens[index]
        guard token.kind == .number, !token.isFraction,
              let (scale, end) = scale(in: tokens, after: index) ?? bareAfterBake(in: tokens, at: index) else { return nil }
        guard !isDoneness(tokens, number: index, end: end), !isFan(tokens, number: index, end: end) else { return nil }
        let degrees = Int(token.value.rounded())
        let heat: RecipeStepHeat
        switch scale {
        case .fahrenheit: heat = RecipeStepHeat(fahrenheit: degrees)
        case .celsius: heat = RecipeStepHeat(celsius: degrees)
        case .bare:
            if (250...550).contains(degrees) { heat = RecipeStepHeat(fahrenheit: degrees) }
            else if (100...249).contains(degrees) { heat = RecipeStepHeat(celsius: degrees) }
            else { return nil }
        }
        guard let valid = heat.validated else { return nil }
        return RecipeStepHeatReading(heat: valid, position: index, sentence: token.sentence)
    }

    /// The scale written after the number at `index`, and where it ends.
    static func scale(in tokens: [RecipeStepToken], after index: Int) -> (Scale, Int)? {
        var cursor = index + 1
        guard cursor < tokens.count else { return nil }
        var saidDegrees = false
        if tokens[cursor].text == "°" || ["degrees", "degree", "deg", "grados", "grado"].contains(tokens[cursor].text) {
            saidDegrees = true
            cursor += 1
        }
        if cursor < tokens.count, tokens[cursor].text == "°" { cursor += 1 }
        let word = cursor < tokens.count ? tokens[cursor].text : ""
        if ["f", "fahrenheit"].contains(word) { return (.fahrenheit, cursor + 1) }
        if ["c", "celsius", "centigrados", "centigrade"].contains(word) { return (.celsius, cursor + 1) }
        return saidDegrees ? (.bare, cursor) : nil
    }

    /// A bare number right after "bake at" / "oven at" / "hornear a" ("Bake at 325 in oven").
    static func bareAfterBake(in tokens: [RecipeStepToken], at index: Int) -> (Scale, Int)? {
        guard index >= 2, ["at", "a"].contains(tokens[index - 1].text),
              RecipeStepTimeParser.unit(in: tokens, at: index + 1) == nil else { return nil }
        let window = tokens[max(0, index - 6)..<(index - 1)]
        let afterBake = window.contains {
            $0.text.hasPrefix("bak") || $0.text == "oven" || $0.text.hasPrefix("horn") || $0.text.hasPrefix("roast")
        }
        return afterBake ? (.bare, index + 1) : nil
    }

    /// "gas mark 4" / "gas 4" → °C from the standard table.
    static func gasMark(in tokens: [RecipeStepToken], at index: Int) -> RecipeStepHeatReading? {
        guard tokens[index].text == "gas" else { return nil }
        var cursor = index + 1
        if cursor < tokens.count, tokens[cursor].text == "mark" { cursor += 1 }
        guard cursor < tokens.count, tokens[cursor].kind == .number,
              let celsius = RecipeStepLexicon.gasMarkCelsius[Int(tokens[cursor].value)] else { return nil }
        return RecipeStepHeatReading(heat: RecipeStepHeat(celsius: celsius), position: index, sentence: tokens[index].sentence)
    }

    /// True when the temperature is the food's doneness ("165°F inside", "internal temperature reaches").
    static func isDoneness(_ tokens: [RecipeStepToken], number: Int, end: Int) -> Bool {
        for token in tokens[min(end, tokens.count)..<min(end + 3, tokens.count)] {
            if RecipeStepLexicon.donenessAfter.contains(token.text) { return true }
            guard !RecipeStepLexicon.donenessStops.contains(token.text) else { break }
        }
        let before = tokens[max(0, number - 4)..<number]
        return before.contains { RecipeStepLexicon.donenessBefore.contains($0.text) }
    }

    /// True for the fan-oven figure ("160°C fan"), which is not kept.
    static func isFan(_ tokens: [RecipeStepToken], number: Int, end: Int) -> Bool {
        let after = end < tokens.count ? tokens[end].text : ""
        let before = number > 0 ? tokens[number - 1].text : ""
        return RecipeStepLexicon.fanWords.contains(after) || RecipeStepLexicon.fanWords.contains(before)
    }
}

/// Reads hob and appliance settings out of a step's tokens.
nonisolated enum RecipeStepSettingScanner {
    /// Hob settings: "over medium-high heat", "reduce the heat to low", "a fuego lento".
    /// `appliance` is true when the step names a pressure cooker or slow cooker, where "on low" is the
    /// appliance's setting, not the hob's.
    static func hobs(in tokens: [RecipeStepToken], appliance: Bool) -> [RecipeStepHeatReading] {
        var found: [RecipeStepHeatReading] = []
        var index = 0
        while index < tokens.count {
            if let (hob, end) = spanishHob(tokens, at: index) ?? englishHob(tokens, at: index, appliance: appliance) {
                found.append(RecipeStepHeatReading(heat: RecipeStepHeat(hob: hob), position: index, sentence: tokens[index].sentence))
                index = max(end, index + 1)
            } else {
                index += 1
            }
        }
        return found
    }

    /// "fuego medio-alto", "a fuego lento", "llama baja".
    static func spanishHob(_ tokens: [RecipeStepToken], at index: Int) -> (RecipeStepHobHeat, Int)? {
        guard RecipeStepHobLexicon.spanishNouns.contains(tokens[index].text) else { return nil }
        let level = index + 1 < tokens.count && tokens[index + 1].text == "a" ? index + 2 : index + 1
        for (words, hob) in RecipeStepHobLexicon.spanish where RecipeStepMethodScanner.matches(words, in: tokens, at: level) {
            return (hob, level + words.count)
        }
        return nil
    }

    /// "medium-high heat", "over medium", "reduce the heat to low"; never "medium speed".
    static func englishHob(_ tokens: [RecipeStepToken], at index: Int, appliance: Bool) -> (RecipeStepHobHeat, Int)? {
        guard let (words, hob) = RecipeStepHobLexicon.english.first(where: {
            RecipeStepMethodScanner.matches($0.0, in: tokens, at: index)
        }) else { return nil }
        let end = index + words.count
        let next = end < tokens.count ? tokens[end].text : ""
        let previous = index > 0 ? tokens[index - 1].text : ""
        guard !RecipeStepHobLexicon.notHob.contains(next) else { return nil }
        if RecipeStepHobLexicon.hobNouns.contains(next) || previous == "over" { return (hob, end) }
        guard ["to", "on", "at"].contains(previous), !(appliance && previous == "on") else { return nil }
        let window = tokens[max(0, index - 6)..<index]
        let afterHeat = window.contains { RecipeStepHobLexicon.hobNouns.contains($0.text) || $0.text == "stove" }
        return afterHeat ? (hob, end) : nil
    }

    /// Appliance settings: "high pressure", and with a cooker named, "on low", "a baja temperatura".
    static func appliances(in tokens: [RecipeStepToken], appliance: Bool) -> [RecipeStepHeatReading] {
        let phrases = RecipeStepHobLexicon.appliancePhrases + (appliance ? RecipeStepHobLexicon.applianceContextPhrases : [])
        var found: [RecipeStepHeatReading] = []
        for index in tokens.indices {
            guard let (_, setting) = phrases.first(where: { RecipeStepMethodScanner.matches($0.0, in: tokens, at: index) })
            else { continue }
            found.append(RecipeStepHeatReading(heat: RecipeStepHeat(appliance: setting), position: index,
                                               sentence: tokens[index].sentence))
        }
        return found
    }

    /// Positions of "off the heat", "remove from heat", "fuera del fuego", "apagamos el fuego".
    static func offHeat(in tokens: [RecipeStepToken]) -> [Int] {
        tokens.indices.filter { index in
            guard RecipeStepLexicon.heatNouns.contains(tokens[index].text) else { return false }
            let before = tokens[max(0, index - 3)..<index].map(\.text)
            let after = index + 1 < tokens.count ? tokens[index + 1].text : ""
            return before.contains { RecipeStepLexicon.offHeatWords.contains($0) } || after == "off"
        }
    }
}
