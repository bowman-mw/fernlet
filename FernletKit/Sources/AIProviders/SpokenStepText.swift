// SpokenStepText.swift
// AIProviders
//
// Cleaner steps and names from a shared video (owner picks 2026-12-02, page JJMiBJCRJcq9zReQnQoGGo).
// A caption that leaves the method to the video gets its steps from the video's spoken words, and
// speech is chatty: "I promise you won't even taste this." was a step. This file is the text work
// that makes those sentences into steps, and it runs with or without the on-device model:
//
// 1. Which sentences are steps (``isStep(_:)``): one that names a cooking action, an amount, a time
//    or a heat. Anything else between the first and the last action is commentary and is dropped.
// 2. The talk taken off the front (``trimmed(_:)``): "Now, over at the stove, we're gonna go ahead
//    and start melting our butter." reads "Over at the stove, start melting our butter." The rest is
//    the speaker's words.
// 3. The check on a step the model wrote from ONE sentence (``refusal(of:for:context:)``): every
//    word of it was spoken, its action is the spoken one, and every number, amount, time, heat and
//    "once / until / when" part of the sentence is still there. A step that fails is thrown away and
//    the trimmed sentence stands (``SpokenStepWriter``).
// 4. The dish's name (``dishName(caption:spokenWords:)``): the creator's own tag ("#steakandeggs")
//    matched to words in the caption's first line or the first and last things said, else a short
//    first line, else a capitalised dish in a longer one. No model.
//
// Pure text work on Foundation alone, so the same file compiles into the check that runs the real
// on-device model on a Mac. Every word list here is a FROZEN matching input (the words cooking
// videos are spoken with), never display copy.

import Foundation

/// Text work on the sentences spoken in a cooking video. See the file header.
public nonisolated enum SpokenStepText {
    // MARK: - Limits

    /// Most sentences walked (R2); the caller has already capped them at 60.
    static let maxSentences = 120
    /// Most words read from one sentence, step or caption line (R2).
    static let maxWords = 400
    /// The longest step the model may write for one sentence, in characters.
    static let maxStepCharacters = 220
    /// How many sentences before a sentence the model is shown, and the check may take a word from.
    public static let contextSentences = 2
    /// The fewest kept sentences for the keep rule to stand; below it the sentences stay as they are.
    static let fewestKept = 2
    /// Most characters of a caption read for its name (R3), and of the name itself.
    static let maxCaptionCharacters = 6_000
    public static let maxNameCharacters = 80

    // MARK: - Word lists (FROZEN matching inputs)

    /// Words that name a cooking action when spoken, in the form a verb is listed.
    static let actionVerbs: Set<String> = [
        "add", "assemble", "bake", "baste", "beat", "blanch", "blend", "bloom", "boil", "braise", "broil",
        "brown", "build", "caramelize", "chill", "chop", "coat", "combine", "cook", "cool", "cover", "crack",
        "crisp", "crush", "cube", "cut", "deglaze", "dice", "dip", "dissolve", "drain", "drizzle", "drop",
        "dump", "fill", "finish", "flip", "fold", "freeze", "fry", "garnish", "glaze", "grate", "grease",
        "grill", "heat", "juice", "knead", "layer", "marinate", "mash", "melt", "mince", "mix", "pat",
        "peel", "place", "plate", "poach", "pour", "preheat", "press", "pull", "put", "reduce", "remove",
        "render", "rest", "rinse", "roast", "roll", "rub", "saute", "scoop", "score", "sear", "season",
        "serve", "set", "shred", "sift", "simmer", "skim", "slice", "smash", "soak", "spoon", "spray",
        "spread", "sprinkle", "squeeze", "steam", "stir", "strain", "stuff", "throw", "toast", "top",
        "toss", "transfer", "trim", "turn", "warm", "wash", "whip", "whisk", "wrap", "zest"
    ]
    /// How Spanish cooking verbs open in their spoken forms ("añadimos", "mezcla"), folded.
    static let actionStems = [
        "anad", "agreg", "cocin", "cort", "derret", "derrit", "herv", "hierv", "horne", "mezcl", "sazon"
    ]
    /// The endings an English verb is spoken with.
    static let verbEndings = ["ing", "ed", "es", "s"]
    /// The endings a word is matched across ("slowly" and "slow", "broiler" and "broil").
    static let wordEndings = ["ing", "ed", "es", "s", "ly", "er", "ers"]
    /// A verb the model may open a step with when the sentence names no action of its own
    /// ("a nice splash of heavy cream" is "Add a splash of heavy cream.").
    static let neutralVerbs: Set<String> = ["add", "put", "anade", "agrega"]

    /// Numbers as they are spoken.
    static let numberWords: Set<String> = [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
        "fifteen", "twenty", "thirty", "forty", "fifty", "sixty", "ninety", "hundred", "half", "quarter",
        "third", "couple", "few", "dozen",
        "un", "una", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve", "diez", "medio", "media"
    ]
    /// Words that state an amount, a time or a heat: a sentence that says one is a step, and a step
    /// written from it must still say it.
    static let measureWords: Set<String> = [
        "cup", "cups", "tablespoon", "tablespoons", "tbsp", "teaspoon", "teaspoons", "tsp", "ounce",
        "ounces", "oz", "pound", "pounds", "lb", "lbs", "gram", "grams", "kilo", "kilos", "ml", "liter",
        "liters", "litre", "litres", "quart", "pint", "gallon", "stick", "sticks", "slice", "slices",
        "clove", "cloves", "pinch", "dash", "splash", "spoonful", "handful", "jar", "bottle", "block",
        "blocks", "bunch", "head", "heads", "knob", "piece", "pieces",
        "second", "seconds", "minute", "minutes", "min", "mins", "hour", "hours", "overnight",
        "low", "medium", "high", "degrees", "degree", "broiler", "oven",
        "taza", "tazas", "cucharada", "cucharadas", "cucharadita", "cucharaditas", "gramos", "pizca",
        "minuto", "minutos", "hora", "horas", "segundos", "grados", "horno", "fuego"
    ]
    /// Words that open the part of a step that says when ("once the butter is foamy").
    static let cueWords: Set<String> = [
        "once", "until", "till", "when", "while", "after", "before", "hasta", "cuando", "mientras", "despues", "antes"
    ]
    /// Words a written step may hold whether or not they were spoken: they carry no fact.
    static let plainWords: Set<String> = [
        "a", "an", "the", "of", "to", "in", "into", "on", "onto", "with", "and", "or", "for", "from", "at",
        "by", "as", "it", "its", "that", "this", "those", "these", "them", "they", "your", "our", "my",
        "you", "we", "i", "is", "are", "be", "been", "will", "up", "down", "out", "off", "over", "under",
        "so", "then", "some", "any", "all", "more", "just", "about", "around", "each", "both", "also",
        "too", "if", "not", "no", "than", "there", "here", "their", "s", "t", "re", "ll",
        "el", "la", "los", "las", "de", "del", "al", "en", "con", "y", "o", "un", "una", "que", "se", "su", "lo", "le"
    ]

    // MARK: - Words

    /// `text` as folded words: lower case, no accents, cut at anything that is not a letter, a digit
    /// or one of the marks a spoken number is written with ("1/2", "1:25", "2.5").
    static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        let pieces = folded.split(maxSplits: maxWords, omittingEmptySubsequences: true) { character in
            !(character.isLetter || character.isNumber || character == "/" || character == ":" || character == ".")
        }
        return pieces.prefix(maxWords).compactMap { piece in
            let word = piece.trimmingCharacters(in: CharacterSet(charactersIn: "./:"))
            return word.isEmpty ? nil : word
        }
    }

    /// Every form `word` is matched in: itself, and itself without an ending, with the spelling an
    /// ending brings ("stirring" doubles a letter, "baking" drops an e, "fried" turns a y).
    static func forms(of word: String) -> Set<String> {
        var forms: Set<String> = [word]
        // R2: seven endings.
        for ending in wordEndings where word.hasSuffix(ending) && word.count - ending.count >= 3 {
            let base = String(word.dropLast(ending.count))
            forms.insert(base)
            forms.insert(base + "e")
            if let last = base.last, base.dropLast().last == last { forms.insert(String(base.dropLast())) }
            if base.hasSuffix("i") { forms.insert(String(base.dropLast()) + "y") }
        }
        return forms
    }

    /// Every form of every word in `text`.
    static func forms(in text: String) -> Set<String> {
        words(text).reduce(into: Set<String>()) { $0.formUnion(forms(of: $1)) }
    }

    /// The cooking action one spoken word is a form of ("melting" is "melt"), or nil.
    static func action(in word: String) -> String? {
        let letters = word.filter(\.isLetter)
        guard letters.count >= 3 else { return nil }
        if actionVerbs.contains(letters) { return letters }
        if let stem = actionStems.first(where: { letters.hasPrefix($0) }) { return stem }
        // R2: four endings.
        for ending in verbEndings where letters.hasSuffix(ending) {
            let base = String(letters.dropLast(ending.count))
            if actionVerbs.contains(base) { return base }
            if actionVerbs.contains(base + "e") { return base + "e" }
            if base.hasSuffix("i"), actionVerbs.contains(String(base.dropLast()) + "y") { return String(base.dropLast()) + "y" }
            if let last = base.last, base.dropLast().last == last, actionVerbs.contains(String(base.dropLast())) {
                return String(base.dropLast())
            }
        }
        return nil
    }

    /// The cooking actions `sentence` names.
    static func actions(in sentence: String) -> Set<String> {
        Set(words(sentence).compactMap(action(in:)))
    }

    /// The numbers, amounts, times and heats `sentence` states, as its own folded words.
    static func facts(in sentence: String) -> Set<String> {
        Set(words(sentence).filter { word in
            word.contains(where: \.isNumber) || numberWords.contains(word) || measureWords.contains(word)
        })
    }

    // MARK: - Which sentences are steps

    /// "Ready to go into the sauce": something goes in, though no cooking verb says so.
    static let goesIn = #"(?i)\bgo(?:es)?\s+(?:in|into|on|onto)\b"#

    /// Whether a spoken sentence is a step: it names a cooking action, or states an amount, a time or
    /// a heat. A number word alone ("only one per cow") does not make it one.
    public static func isStep(_ sentence: String) -> Bool {
        guard actions(in: sentence).isEmpty else { return true }
        guard facts(in: sentence).allSatisfy({ numberWords.contains($0) }) else { return true }
        return sentence.range(of: goesIn, options: .regularExpression) != nil
    }

    // MARK: - The talk taken off the front

    /// What a spoken sentence opens with before it says anything, and the same after a comma: ICU
    /// patterns, tried in order, each replaced by `template`.
    static let leadIns: [(pattern: String, template: String)] = {
        let subject = "(?:we're|we are|i'm|i am|you're|you are|we|i|you)"
        let going = subject + #"(?:'re| are|'m| am)?\s+(?:just\s+|also\s+|finally\s+|really\s+)?"#
            + #"(?:gonna|going to|wanna|want to|can|will|'ll)(?:\s+just|\s+also)?(?:\s+go ahead and)?\s+"#
        return [
            ("(?i)^" + going, ""),
            (#"(?i)^(?:all i'm gonna do is|what i'm gonna do is|what we're gonna do is|go ahead and|it's time to|you do wanna|you just wanna|you just want to)\s+"#, ""),
            ("(?i), " + going, ", "),
            (#"(?i), (?:go ahead and|it's time to)\s+"#, ", "),
            (#"(?i) and it's time to "#, " and ")
        ]
    }()
    /// The joining word a spoken sentence starts with ("And now, …", "So …").
    static let opener = #"(?i)^(?:and then|and now|and|now|so|then|next|well|okay|ok|alright|all right|also|finally|first off|first|but)\b[, ]+"#
    /// Most openers taken off one sentence ("And so now, …") (R2).
    static let maxOpeners = 3

    /// `sentence` without the talk it opens with, starting with a capital. The words that are left are
    /// the speaker's own, in their order. A sentence that would be left empty comes back as it was.
    public static func trimmed(_ sentence: String) -> String {
        var text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        // R2: at most `maxOpeners` joining words.
        for _ in 0..<maxOpeners {
            guard let range = text.range(of: opener, options: .regularExpression) else { break }
            text.removeSubrange(range)
        }
        // R2: a fixed list of patterns.
        for leadIn in leadIns {
            text = text.replacingOccurrences(of: leadIn.pattern, with: leadIn.template, options: .regularExpression)
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first, text.contains(where: \.isLetter) else { return sentence }
        return first.uppercased() + text.dropFirst()
    }

    // MARK: - The steps with no model

    /// One spoken sentence kept as a step: where it stood, how it was said, how it reads trimmed, and
    /// what was said just before it (which the model is shown, and the check may take a word from).
    public struct Kept: Equatable, Sendable {
        /// The sentence's place among the sentences handed in, from 0.
        public let index: Int
        /// The sentence as spoken.
        public let sentence: String
        /// The sentence with the talk taken off its front: the step when the model writes none.
        public let trimmed: String
        /// The sentences spoken just before it, joined by a space; empty for the first.
        public let context: String
    }

    /// The sentences of `sentences` that are steps, in order. `sentences` is the method's stretch of
    /// the speech (`RecipePostCaption.spokenSteps(inSpokenWords:)`), one sentence each.
    ///
    /// When fewer than ``fewestKept`` pass the keep rule (speech these word lists do not cover), every
    /// sentence is kept: a recipe is never left with one step because the rule knew too few words.
    public static func kept(in sentences: [String]) -> [Kept] {
        let spoken = Array(sentences.prefix(maxSentences))
        let passing = spoken.indices.filter { isStep(spoken[$0]) }
        let chosen = passing.count >= fewestKept ? passing : Array(spoken.indices)
        return chosen.map { index in
            let before = spoken[max(0, index - contextSentences)..<index].joined(separator: " ")
            return Kept(index: index, sentence: spoken[index], trimmed: trimmed(spoken[index]), context: before)
        }
    }

    // MARK: - The check on a written step

    /// Why a step the model wrote is not used.
    public enum Refusal: Equatable, Sendable {
        /// Nothing was written, or far more than one step holds.
        case emptyOrLong
        /// It is longer than the sentence it was written from: something was added.
        case longerThanSpoken
        /// Its action is not one the sentence names.
        case actionNotSpoken(String)
        /// It holds a word that was not spoken in the sentence or just before it.
        case wordNotSpoken(String)
        /// It holds a number the sentence does not say.
        case numberNotSpoken(String)
        /// It left out a number, an amount, a time or a heat the sentence states.
        case lostFact(String)
        /// It left out the part of the sentence that says when ("once", "until").
        case lostCue(String)
        /// It left out a cooking action the sentence names.
        case lostAction(String)
    }

    /// Why `step`, written by the model from `sentence`, is refused; nil when it may be used.
    ///
    /// - Parameters:
    ///   - step: What the model wrote.
    ///   - sentence: The one spoken sentence it was written from.
    ///   - context: What was said just before, which the model was shown: a step may name a food from
    ///     there ("those" is "the potatoes"), but never a number, and never its action.
    public static func refusal(of step: String, for sentence: String, context: String) -> Refusal? {
        let written = words(step)
        guard let opening = written.first, step.count <= maxStepCharacters else { return .emptyOrLong }
        let spoken = words(sentence)
        guard written.count <= spoken.count else { return .longerThanSpoken }
        let own = forms(in: sentence)
        let near = own.union(forms(in: context))
        let spokenActions = actions(in: sentence)
        let opensOnSpokenWord = !forms(of: opening).isDisjoint(with: own)
        guard opensOnSpokenWord || (neutralVerbs.contains(opening) && spokenActions.isEmpty) else {
            return .actionNotSpoken(opening)
        }
        if let stray = strayWord(in: written.dropFirst(), spoken: Set(spoken), near: near) { return stray }
        let kept = forms(in: step)
        if let fact = facts(in: sentence).sorted().first(where: { forms(of: $0).isDisjoint(with: kept) }) {
            return .lostFact(fact)
        }
        if let cue = cueWords.intersection(spoken).sorted().first(where: { !kept.contains($0) }) { return .lostCue(cue) }
        if let action = spokenActions.sorted().first(where: { forms(of: $0).isDisjoint(with: kept) }) {
            return .lostAction(action)
        }
        return nil
    }

    /// The first word of a written step (after its action) that the sentence does not account for.
    static func strayWord(in written: ArraySlice<String>, spoken: Set<String>, near: Set<String>) -> Refusal? {
        // R2: `written` is at most `maxWords` words.
        for word in written where !plainWords.contains(word) {
            if word.contains(where: \.isNumber) || numberWords.contains(word) {
                guard spoken.contains(word) else { return .numberNotSpoken(word) }
            } else {
                guard !forms(of: word).isDisjoint(with: near) else { return .wordNotSpoken(word) }
            }
        }
        return nil
    }

    /// A step the model wrote, as it is shown: no quotation marks round it, a capital first, a full
    /// stop last.
    public static func written(_ step: String) -> String {
        let bare = step.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'").union(.whitespacesAndNewlines))
        guard let first = bare.first, let last = bare.last else { return bare }
        let text = first.uppercased() + bare.dropFirst()
        return ".!?".contains(last) ? text : text + "."
    }

    // MARK: - The dish's name

    /// Words a dish's name may join its words with: kept in lower case inside a name.
    static let nameJoiners: Set<String> = ["and", "of", "with", "n", "in", "on", "the", "a", "la", "de", "con", "y", "al", "del", "en"]
    /// Words that tag or describe a post without naming its dish. A phrase made only of these
    /// ("easy recipe", "meal prep", "one pot") is not a name.
    static let notADish: Set<String> = [
        "easy", "quick", "simple", "best", "viral", "healthy", "homemade", "budget", "cheap", "family",
        "comfort", "recipe", "recipes", "meal", "meals", "dinner", "dinners", "lunch", "breakfast",
        "snack", "snacks", "food", "foods", "foodie", "idea", "ideas", "cooking", "cook", "chef",
        "kitchen", "tiktok", "foodtok", "fyp", "prep", "side", "sides", "dish", "dishes", "thanksgiving",
        "christmas", "holiday", "weeknight", "yum", "yummy", "delicious", "tasty", "pan", "pot", "one",
        "minute", "minutes", "high", "low", "protein", "carb", "calorie", "calories", "day", "night",
        "receta", "recetas", "facil", "rapida", "rapido", "comida", "cena", "saludable"
    ]
    /// Words that make a caption's first line a sentence about the dish and not its name.
    static let sentenceWords: Set<String> = [
        "i", "me", "you", "we", "this", "that", "is", "are", "was", "were", "be", "do", "does", "don't",
        "dont", "have", "has", "had", "if", "so", "just", "love", "need", "try", "make", "made", "making",
        "how", "what", "why", "when", "who", "please", "guys", "favorite", "ever", "my", "your"
    ]
    /// Words a capitalised name is not opened with ("This Creamy Chicken Pasta").
    static let nameOpeners: Set<String> = ["this", "the", "my", "our", "a", "an", "these", "some", "all", "easy", "best"]
    /// The fewest and most words in a name read from a tag, and the most in a first line that is a name.
    static let fewestNameWords = 2
    static let mostTagWords = 5
    static let mostTitleWords = 6
    /// How many of the first and of the last spoken sentences a tag is matched in.
    static let spokenEnds = 2
    /// Most tags looked at in one caption (R2).
    static let maxTags = 40

    /// The name of the dish a post makes, or nil when the caption and the speech do not show it.
    ///
    /// In order: the caption's longest tag that is two to five words found in the caption's first
    /// line or in the first or last two spoken sentences ("#steakandeggs" and "…our steak and eggs");
    /// a first line of at most six words that is not a sentence ("Creamy chicken pasta"); the longest
    /// capitalised run in a longer first line ("All my homies love Buffalo Chicken Dip").
    ///
    /// - Parameters:
    ///   - caption: The post's caption as the site gave it, tags and all.
    ///   - spokenWords: The video's spoken words, one sentence to a line; empty when there are none.
    public static func dishName(caption: String, spokenWords: String) -> String? {
        let text = String(caption.prefix(maxCaptionCharacters))
        let opening = openingLine(of: text)
        let sentences = spokenWords.split(whereSeparator: \.isNewline).map(String.init)
        let ends = Array(sentences.prefix(spokenEnds)) + Array(sentences.suffix(spokenEnds))
        let name = taggedName(tags: tags(in: text), texts: [opening] + ends) ?? shortTitle(opening) ?? capitalisedName(in: opening)
        return name.map { String($0.prefix(maxNameCharacters)) }
    }

    /// The caption's first line: up to its first line break, run of spaces or ingredients heading,
    /// without tags.
    static func openingLine(of caption: String) -> String {
        let cut = caption.replacingOccurrences(
            of: #"(?is)(?:\n|\s{2,}|\bingredients?\s*:|\bingredientes\s*:).*$"#, with: "", options: .regularExpression)
        return cut.replacingOccurrences(of: #"#[\p{L}\p{N}_]+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The caption's tags, folded, without their mark.
    static func tags(in caption: String) -> Set<String> {
        guard let regex = try? NSRegularExpression(pattern: #"#([\p{L}\p{N}_]+)"#) else { return [] }
        let matches = regex.matches(in: caption, range: NSRange(caption.startIndex..<caption.endIndex, in: caption))
        return Set(matches.prefix(maxTags).compactMap { match in
            Range(match.range(at: 1), in: caption).map { squashed(String(caption[$0])) }
        })
    }

    /// `text` folded to its letters and digits, the way a tag writes a phrase.
    static func squashed(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    /// `text` cut into words that keep their letters as written (for a name), apostrophes included.
    static func nameWords(_ text: String) -> [String] {
        text.split(maxSplits: maxWords, omittingEmptySubsequences: true) { character in
            !(character.isLetter || character.isNumber || character == "'" || character == "’")
        }.prefix(maxWords).map(String.init)
    }

    /// The longest run of two to five words in `texts` that, written together, is one of `tags`, as a
    /// name. A run made only of ``notADish`` words is passed over.
    static func taggedName(tags: Set<String>, texts: [String]) -> String? {
        guard !tags.isEmpty else { return nil }
        var best: [String] = []
        // R2: a handful of texts, each of at most `maxWords` words, and four run lengths.
        for text in texts {
            let tokens = nameWords(text)
            for start in tokens.indices {
                for length in fewestNameWords...mostTagWords where start + length <= tokens.count {
                    let run = Array(tokens[start..<start + length])
                    guard tags.contains(squashed(run.joined())), isDish(run),
                          squashed(run.joined()).count > squashed(best.joined()).count else { continue }
                    best = run
                }
            }
        }
        return best.isEmpty ? nil : titled(best)
    }

    /// Whether `words` hold at least one word that is not a ``notADish`` or joining word.
    static func isDish(_ words: [String]) -> Bool {
        words.contains { word in
            let folded = squashed(word)
            return !notADish.contains(folded) && !nameJoiners.contains(folded)
        }
    }

    /// `opening` itself when it reads as a name: two to six words, a dish among them, no sentence word.
    static func shortTitle(_ opening: String) -> String? {
        let tokens = nameWords(opening)
        guard (fewestNameWords...mostTitleWords).contains(tokens.count), isDish(tokens),
              !opening.contains(where: { "?!…".contains($0) }),
              !tokens.contains(where: { sentenceWords.contains($0.lowercased().replacingOccurrences(of: "’", with: "'")) })
        else { return nil }
        return tokens.joined(separator: " ")
    }

    /// The longest run of capitalised words in `opening` ("Buffalo Chicken Dip"), joined by lower-case
    /// joining words ("Mac and Cheese"), without the word it opens on ("This", "My"). A word in all
    /// capitals is shouting, not a name.
    static func capitalisedName(in opening: String) -> String? {
        var runs: [[String]] = []
        var current: [String] = []
        // R2: at most `maxWords` words.
        for token in nameWords(opening) {
            let isCapitalised = (token.first?.isUppercase ?? false) && token != token.uppercased()
            if isCapitalised || (!current.isEmpty && nameJoiners.contains(token.lowercased())) {
                current.append(token)
            } else {
                runs.append(current)
                current = []
            }
        }
        runs.append(current)
        let names = runs.map(nameRun).filter { run in
            run.filter { !nameJoiners.contains($0.lowercased()) }.count >= fewestNameWords && isDish(run)
        }
        return names.max(by: { $0.count < $1.count }).map(titled)
    }

    /// A capitalised run without the joining words it ends on and the opener it starts on.
    static func nameRun(_ run: [String]) -> [String] {
        var words = run
        // R2: each pass removes a word.
        for _ in 0..<run.count {
            guard let last = words.last, nameJoiners.contains(last.lowercased()) else { break }
            words.removeLast()
        }
        for _ in 0..<run.count {
            guard let first = words.first, nameOpeners.contains(first.lowercased()) else { break }
            words.removeFirst()
        }
        return words
    }

    /// `words` as a name: each with a capital, the joining words inside it in lower case.
    static func titled(_ words: [String]) -> String {
        words.enumerated().map { index, word in
            if index > 0, nameJoiners.contains(word.lowercased()) { return word.lowercased() }
            guard let first = word.first else { return word }
            return first.uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    /// Whether every word of `name` that carries meaning is a word of `source` (the caption and the
    /// speech): the test a name the model gave must pass to be kept.
    public static func isNamed(_ name: String, in source: String) -> Bool {
        let named = words(name).filter { !plainWords.contains($0) }
        guard !named.isEmpty else { return false }
        let spoken = forms(in: source)
        return named.allSatisfy { !forms(of: $0).isDisjoint(with: spoken) }
    }

    // MARK: - Steps the model gave for written text

    /// The share of a step's words that must be in the text for the step to count as read from it.
    static let groundedShare = 0.7

    /// Whether every one of `steps`, which the model gave for `text`, was read from `text` and not
    /// made up: each number in a step is in the text, and at least ``groundedShare`` of its words are.
    ///
    /// The model is told never to invent a step, and for a caption that lists only ingredients it
    /// writes a whole method all the same, with times and heats nobody stated (checked on the
    /// on-device model, 2026-12-02). `PastedRecipeReader` drops the model's steps when this is false.
    public static func areRead(_ steps: [String], from text: String) -> Bool {
        let source = forms(in: text)
        let stated = Set(words(text))
        // R2: the caller caps the steps.
        for step in steps.prefix(maxSentences) {
            let written = words(step).filter { !plainWords.contains($0) }
            guard !written.isEmpty else { continue }
            let numbers = written.filter { $0.contains(where: \.isNumber) }
            guard numbers.allSatisfy({ stated.contains($0) }) else { return false }
            let found = written.filter { !forms(of: $0).isDisjoint(with: source) }.count
            guard Double(found) >= groundedShare * Double(written.count) else { return false }
        }
        return true
    }
}
