import Foundation

/// A method word a step's words hold: what it names and where it sits.
nonisolated struct RecipeStepMethodMention: Equatable, Sendable {
    /// What a method word names.
    enum Kind: Equatable, Sendable {
        /// A named method ("simmer", "hornear").
        case method(RecipeStepMethod)
        /// A plain "cook" / "cocinar": heated, its method decided by what is around it.
        case generic
        /// A rest with no heat ("let stand", "vent"): it holds a time but names no method.
        case rest
    }

    /// What the word names.
    var kind: Kind
    /// The first token of the word or phrase.
    var start: Int
    /// One past its last token.
    var end: Int
    /// The sentence it sits in.
    var sentence: Int
    /// True when it sits in a label ("Braise:"), which names no method.
    var isLabel: Bool

    /// The named method, or nil for a plain "cook" or a rest.
    var method: RecipeStepMethod? {
        if case .method(let method) = kind { return method }
        return nil
    }

    /// True when the word heats the food.
    var isHeated: Bool {
        switch kind {
        case .method(let method): method.isHeated
        case .generic: true
        case .rest: false
        }
    }

    /// True for mix words, which name the method only when nothing else does.
    var isMix: Bool { method == .mix }
}

/// Finds ``RecipeStepMethodMention``s in a step's tokens (English and Spanish).
nonisolated enum RecipeStepMethodScanner {
    /// One phrase and what it names.
    struct Pattern: Sendable {
        /// The words; a word ending in "*" matches as a prefix.
        let words: [String]
        /// What the phrase names.
        let kind: RecipeStepMethodMention.Kind
    }

    /// Every pattern, longest phrase first so "slow cook" wins over "cook".
    static let patterns: [Pattern] = table
        .flatMap { kind, phrases in phrases.map { Pattern(words: $0.split(separator: " ").map(String.init), kind: kind) } }
        .sorted { $0.words.count > $1.words.count }

    /// The frozen method words (owner 2026-11-30).
    private static let table: [(RecipeStepMethodMention.Kind, [String])] = [
        (.method(.pressureCook), ["pressure cook*", "high pressure", "low pressure", "instant pot", "olla expres*",
                                  "olla a presion", "olla de presion", "olla rapida", "alta presion", "baja presion"]),
        (.method(.slowCook), ["slow cook*", "slowcooker", "crockpot*", "crock pot", "olla lenta", "coccion lenta"]),
        (.method(.simmer), ["simmer*", "reduce", "reduces", "reducing", "deglaz*", "poach*", "bubble", "bubbling",
                            "a fuego lento", "reducir", "reducimos", "reduzca", "reduzcan", "reducirlo", "reducirla",
                            "desglas*", "evapor*"]),
        (.method(.boil), ["boil*", "herv*", "hierv*", "ebullicion"]),
        (.method(.bake), ["bake", "bakes", "baking", "roast", "roasts", "roasting", "oven", "horne*", "horno"]),
        (.method(.fry), ["fry", "frying", "saute*", "sear", "sears", "searing", "brown", "browned", "browning",
                         "browns", "freir", "frie", "frien", "freimos", "friendo", "sofre*", "sofrie*", "dorar*",
                         "dora", "doran", "doramos", "dore", "doren", "dorando*", "doral*", "saltea*", "pochar",
                         "pochamos", "pocha"]),
        (.method(.grill), ["grill*", "broil*", "parrilla"]),
        (.method(.steam), ["steam", "steams", "steamed", "steaming", "steamer", "al vapor"]),
        (.method(.flambe), ["ignite*", "flamb*", "flamea*", "set alight", "set it alight", "set them alight",
                            "flame the", "flame it", "carefully light", "light it", "prend* fuego"]),
        (.method(.microwave), ["microwav*", "microondas"]),
        (.method(.chill), ["chill*", "refrigerat*", "refrigrat*", "refriger*", "fridge", "cool", "cools", "cooled",
                           "cooling", "nevera", "frigorifico", "enfri*"]),
        (.method(.freeze), ["freez*", "congel*"]),
        (.method(.soak), ["marinat*", "macerat*", "soak*", "marinar", "marinamos", "macer*", "remoj*", "reposar",
                          "reposa", "reposamos", "repose", "reposen"]),
        (.method(.mix), ["mix", "mixes", "mixing", "whisk*", "whip*", "shake*", "shaking", "stir", "stirs",
                         "stirring", "combine*", "mezcl*", "batir", "bate", "baten", "batimos", "batiendo",
                         "remover", "removemos", "remueve", "removiendo"]),
        (.generic, ["cook", "cooks", "cooking", "cocin*", "cocer", "coce*", "cuec*", "cuez*", "guisar", "guisamos",
                    "estofar", "estofamos"]),
        (.rest, ["stand", "stands", "rest", "rests", "resting", "sit", "sits", "vent*", "release*", "naturally",
                 "set aside"]),
    ]

    /// Every method word in `tokens`, in order, none overlapping.
    static func mentions(in tokens: [RecipeStepToken]) -> [RecipeStepMethodMention] {
        var found: [RecipeStepMethodMention] = []
        var index = 0
        while index < tokens.count {
            if let mention = mention(in: tokens, at: index) {
                found.append(mention)
                index = mention.end
            } else {
                index += 1
            }
        }
        return found
    }

    /// The method word starting at `index`, or nil (none, or one its neighbours rule out).
    static func mention(in tokens: [RecipeStepToken], at index: Int) -> RecipeStepMethodMention? {
        guard tokens[index].kind == .word else { return nil }
        guard let pattern = patterns.first(where: { matches($0.words, in: tokens, at: index) }) else { return nil }
        let end = index + pattern.words.count
        guard !RecipeStepMethodExclusions.excludes(tokens, start: index, end: end) else { return nil }
        return RecipeStepMethodMention(kind: pattern.kind, start: index, end: end,
                                       sentence: tokens[index].sentence, isLabel: tokens[index].isLabel)
    }

    /// True when `words` match the tokens from `index`, in one sentence.
    static func matches(_ words: [String], in tokens: [RecipeStepToken], at index: Int) -> Bool {
        guard index + words.count <= tokens.count else { return false }
        for (offset, word) in words.enumerated() {
            let token = tokens[index + offset]
            guard token.kind == .word, token.sentence == tokens[index].sentence else { return false }
            guard wordMatches(word, token.text) else { return false }
        }
        return true
    }

    /// True when `text` is `word`, or starts with it when `word` ends in "*".
    static func wordMatches(_ word: String, _ text: String) -> Bool {
        guard word.hasSuffix("*") else { return word == text }
        return text.hasPrefix(String(word.dropLast()))
    }
}

/// The neighbours that stop a method word from naming a method ("Dutch oven", "reduce the heat").
nonisolated enum RecipeStepMethodExclusions {
    /// Words after "baking" that make it a thing, not a method ("baking soda").
    static let bakingNouns: Set<String> = ["soda", "powder", "dish", "sheet", "pan", "tray", "paper", "parchment", "tin", "mat"]
    /// Words after "brown" that make it a colour ("brown sugar").
    static let brownNouns: Set<String> = [
        "sugar", "rice", "bread", "ale", "onion", "onions", "paper", "lentils", "mushrooms", "stock", "butter", "bits",
    ]
    /// Words before "brown" that make it a colour the food reaches, not the fry method: "until golden
    /// brown", "deep golden-brown", "until the top is brown".
    static let brownColourLeads: Set<String> = ["golden", "light", "dark", "deep", "pale", "is", "are", "turn", "turns"]
    /// Words before "chilled" / "cooled" that make it a description ("the cooled coffee").
    static let determiners: Set<String> = ["the", "a", "an", "your", "this", "that", "el", "la", "los", "las"]
    /// Words after "cool" that make it a description ("cool running water", "a cool place").
    static let coolNouns: Set<String> = ["water", "running", "place", "spot", "dry", "rack"]
    /// Liquids after "boiling" that make it a description ("pour over boiling water").
    static let boilingLiquids: Set<String> = ["water", "salted", "stock", "broth", "milk", "agua", "caldo", "leche"]
    /// Words after "oven" that make it a thing ("oven rack", "oven-safe").
    static let ovenNouns: Set<String> = ["proof", "safe", "rack", "racks", "mitt", "mitts", "gloves", "door", "light"]
    /// Words after "reduce" that make it about the heat ("reduce the heat", "reducir el fuego").
    static let reduceObjects: Set<String> = ["heat", "flame", "fire", "fuego", "temperature", "temperatura", "oven", "horno", "burner"]

    /// True when the method word at `start..<end` is ruled out by its neighbours.
    static func excludes(_ tokens: [RecipeStepToken], start: Int, end: Int) -> Bool {
        let head = tokens[start].text
        let next = word(tokens, end)
        switch head {
        case "reduce", "reduces", "reducing", "reducir", "reducimos", "reduzca", "reduzcan":
            return reduceIsAboutHeat(tokens, start: start, end: end)
        case "oven", "horno":
            return ovenIsAThing(tokens, start: start, next: next)
        case "baking": return bakingNouns.contains(next)
        case "fry", "frying": return next == "pan"
        case "brown": return brownNouns.contains(next) || brownIsAColour(tokens, start: start)
        case "rest", "rests": return next == "of"
        case "stand": return next == "mixer"
        case "chilled", "cooled": return determiners.contains(word(tokens, start - 1))
        case "cool", "cooling": return coolNouns.contains(next)
        case "boiling": return boilingLiquids.contains(next)
        case "hirviendo": return boilingLiquids.contains(word(tokens, start - 1))
        default: return false
        }
    }

    /// "golden brown", "golden-brown", "the top is brown": the word before "brown" (a hyphen apart)
    /// makes it a colour.
    static func brownIsAColour(_ tokens: [RecipeStepToken], start: Int) -> Bool {
        let before = word(tokens, start - 1) == "-" ? word(tokens, start - 2) : word(tokens, start - 1)
        return brownColourLeads.contains(before)
    }

    /// "reduce the heat", "reduce to low", "reduce to 350", "the pressure to reduce".
    static func reduceIsAboutHeat(_ tokens: [RecipeStepToken], start: Int, end: Int) -> Bool {
        let back = [word(tokens, start - 1), word(tokens, start - 2)]
        guard !back.contains("pressure"), !back.contains("presion") else { return true }
        var object = end
        if ["the", "el", "la"].contains(word(tokens, object)) { object += 1 }
        guard !reduceObjects.contains(word(tokens, object)) else { return true }
        guard ["to", "a"].contains(word(tokens, end)), end + 1 < tokens.count else { return false }
        let target = tokens[end + 1]
        let levels: Set<String> = ["low", "medium", "high", "bajo", "medio", "alto"]
        return (target.kind == .number && target.value >= 100) || levels.contains(target.text)
    }

    /// "Dutch oven", "oven rack", "from the oven", "preheat the oven", "del horno".
    static func ovenIsAThing(_ tokens: [RecipeStepToken], start: Int, next: String) -> Bool {
        let back = (1...3).map { word(tokens, start - $0) }
        guard back[0] != "dutch", !ovenNouns.contains(next) else { return true }
        guard !["from", "del", "of"].contains(back[0]) else { return true }
        guard !(back[0] == "the" && ["from", "of"].contains(back[1])) else { return true }
        return back.contains { $0.hasPrefix("preheat") || $0.hasPrefix("precal") || $0 == "heat" }
    }

    /// The word at `index`, or "" outside the tokens or for a number or mark.
    static func word(_ tokens: [RecipeStepToken], _ index: Int) -> String {
        guard tokens.indices.contains(index) else { return "" }
        let token = tokens[index]
        return token.kind == .mark ? token.text : (token.kind == .word ? token.text : "")
    }
}
