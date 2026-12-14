// RecipeToldText.swift
// AIProviders
//
// A recipe told in sentences (2026-12-13), as a person writes it to a friend: "ok so for the eggs you need 4 eggs, 2 tbsp
// butter and a splash of cream. whisk the eggs …". No line of it is a list's. Read by the readers of lists, its first
// sentence became the title, its foods were lost there or cut out of the sentence, and the method lost its amounts.
//
// One question decides: do the amounts hang on verbs and links ("add 2", "you need 1", "with 3"), or do they stand at the
// start of lines and straight behind another food, as a list run together does? Told, the text is written out as every
// reader knows a recipe: its name if it says one, the foods its sentences state, and the sentences that tell the cook to do
// something, whole and in order. A sentence that only names foods is the list and no step.
//
// Every word is a FROZEN matching input: `LocalizationBoundaryTests.frozenRecipeToldText` pins them.

import Foundation
import FernletDomainModel

/// Reads a recipe told in sentences. See the file header.
nonisolated enum RecipeToldText {
    /// Most paragraphs of a text told in sentences; more lines are a list or a page.
    static let mostParagraphs = 14
    /// Fewest amounts with a food, and the share of them that must hang on a word.
    static let fewestFoods = 2
    static let hungShare = 0.6
    /// Fewest words of a paragraph that tells something, and most short ones beside the name and the farewell.
    static let fewestToldWords = 7
    static let mostShortParagraphs = 2
    /// Most foods read of one text (R2).
    static let mostFoods = 40

    /// Words an amount hangs on, beside the verbs. FROZEN.
    static let links: Set<String> = [
        "and", "with", "need", "needs", "is", "are", "just", "about", "like", "use", "used", "using", "get", "grab", "of", "in", "then", "plus", "was", "want", "take", "takes", "got", "have", "has",
        "around", "maybe", "roughly", "another", "only", "also", "or", "do", "did", "buy", "goes", "go", "put", "through", "by", "on", "over", "to", "from", "into", "the", "my", "you", "i", "say",
        "y", "con", "necesitas", "lleva", "llevan", "unos", "unas", "son", "en", "de", "echa", "echas", "pon", "pones", "anade", "anades", "uso", "usa", "cueces", "bate", "bates", "mezcla", "mezclas", "luego"
    ]
    /// Words that say a list is coming: a sentence with no other verb lists foods and tells nothing. FROZEN.
    static let listing: Set<String> = [
        "need", "needs", "use", "used", "using", "get", "grab", "want", "take", "takes", "have", "got", "buy", "uses", "is", "are", "was", "goes", "go", "necesitas", "lleva", "llevan", "uso", "dressing", "sauce", "marinade"
    ]
    /// Number words an amount is told with. FROZEN.
    static let numbers: [String: String] = [
        "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10", "twelve": "12",
        "dos": "2", "tres": "3", "cuatro": "4", "cinco": "5", "seis": "6", "ocho": "8", "diez": "10", "doce": "12"
    ]
    /// What a number word counts when it counts no food ("one of", "two minutes", "one side"). FROZEN.
    static let countsNoFood: Set<String> = [
        "of", "or", "more", "at", "by", "side", "sides", "time", "times", "thing", "things", "batch", "batches", "half", "halves", "layer", "layers", "minute", "minutes", "min", "mins", "hour", "hours",
        "day", "days", "people", "pan", "pans", "bowl", "bowls", "tin", "tins", "by", "another", "last", "pot", "bit", "parts", "part", "piece", "pieces", "go", "de", "minutos", "horas", "personas", "veces", "inch", "inches", "weeks", "direction", "quarters", "quarter", "ones", "fan", "gas", "degrees", "spoonful", "whistles", "whistle", "with", "and", "to", "is", "in", "ways", "stages", "lados", "partes", "tandas"
    ]
    /// What a food comes in, behind "a" ("a can of tomatoes", "a bunch of kale"). FROZEN.
    static let vessels = #"(?:big |large |small |good |generous |little |whole |nice |heaped |level |scant |fat )?(?:(?:can|tin|jar|bottle|head|bag|packet|pack|package|block|mug|carton|box|tub|bote|vaso|lata)(?=\s+(?:of|de)\b)|bunch|stick|knob|splash|pinch|handful|glug|drizzle|dash|clove|cup|tablespoon|teaspoon|tbsp|tsp|pound|lb|pint|litre|liter|quart|kilo|slice|sprig|squeeze|dollop|thumb|stalk|rasher|pizca|chorrito|chorro|punado|manojo|taza|cucharada|cucharadita|diente)"#
    /// "a couple of eggs", "half a lemon", "a pound and a half of". FROZEN.
    static let toldAmounts: [(pattern: String, template: String)] = [
        (#"\b(?:three|3)[\s-]quarters\s+(?:of\s+an?\s+)?(?=\p{L})"#, "3/4 "),
        (#"\b(?:an?|one)\s+(teaspoon|tablespoon|cup|pound|kilo|pint|litre|liter)\s+and\s+a\s+(?:half|quarter)\b"#, "1 1/2 $1"),
        (#"\b(?:an?|one)\s+quarter\s+(?:of\s+an?\s+)?(?=(?:cup|pound|teaspoon|tsp|onion|pint|kilo|lemon|cabbage)\b)"#, "1/4 "),
        (#"\b(?:un\s+)?cuarto\s+de\s+(?!hora)"#, "1/4 "),
        (#"\bkilo\s+y\s+medio\b"#, "1 1/2 kg"),
        // "a 4 lb pork shoulder", "a 500g pot of yogurt"; not the tin it bakes in.
        (#"\b(?:an?|one|un|una)\s+(\d+(?:\.\d+)?)[\s-]?(lb|pounds?|kg|kilo|g|ml|oz|ounces?)\s+(?:(?:pot|tub|carton|bottle)\s+of\s+)?(?!\w*\s?(?:tin|can|jar|packet|bag|block|pan|pot|dish|tray)s?\b|of\b)"#, "$1 $2 "),
        // "a 28 ounce can of", "two 400g tins of".
        (#"\b(?:an?|one|1)\s+(\d+(?:\.\d+)?)[\s-]?(g|ml|oz|ounces?)\s+(tin|can|jar|packet|bag|block)\b"#, "1 ($1 $2) $3"),
        (#"\b(?:two|2)\s+(\d+(?:\.\d+)?)[\s-]?(g|ml|oz|ounces?)\s+(tins|cans|jars|packets|bags|blocks)\b"#, "2 ($1 $2) $3"),
        (#"\b(?:a\s+)?couple\s+(?:of\s+)?(?!min|hour|day|of\s+(?:min|hour|day|time))"#, "2 "),
        (#"\b(?:a\s+)?half\s+(?:a\s+|an\s+)?dozen\b"#, "6"),
        (#"\ba\s+dozen\b"#, "12"),
        (#"\b(?:a|one)\s+(cup|pound|teaspoon|tablespoon|tsp|tbsp|litre|liter|pint|lb)\s+and\s+a\s+half\b"#, "1 1/2 $1"),
        (#"\b(\d+)\s+and\s+a\s+half\b"#, "$1 1/2"),
        (#"\b(?:a\s+)?half\s+(?:a\s+|an\s+|of\s+an?\s+)(?=\p{L})(?!hour|inch|minute)"#, "1/2 "),
        (#"\bhalf\s+(?=(?:tsp|tbsp|cup|teaspoon|tablespoon|pint|pound|lb|litre)\b)"#, "1/2 "),
        (#"\bmedi[oa]\s+(?=\p{L})(?!hora|minuto)"#, "1/2 "),
        (#"\bun\s+par\s+de\s+(?!min|hora)"#, "2 ")
    ]
    /// How a text says what it tells, its name the first group. FROZEN.
    static let sayings: [String] = [
        #"^(?:.{0,40}?\b)?(?:how\s+(?:i|you|to|we|my\s+\p{L}+)\s+(?:always\s+)?(?:make|makes|do|does|cook|cooks)|here['’]?s|this\s+is|recipe\s+(?:for|is)|making|receta\s+de(?:l)?|te\s+(?:paso|cuento|dejo)\s+(?:la\s+receta\s+de(?:l)?)?|as[ií]\s+hago)\s+(?:(?:the|my|our|that|this|a|an|some|it|la|el|las|los|mi|mis|unas|unos)\s+)*(?:recipe\s+for\s+(?:the\s+|my\s+)?)?(\p{L}[\p{L}'’& -]{2,44}?)(?=\s*(?:[,.:;!(–—-]\s|$|\s(?:recipe|i|you|we|that|which|from|so|for|like|que|para)\b))"#,
        #"^(?:(?:hey|hi|ok|okay|so|right|well|alright|hola|bueno|vale|oye|pues)[\s,!.]+)*(?:for|para)\s+(?:(?:the|my|that|a|la|el|las|los|mi)\s+)?(\p{L}[\p{L}'’& -]{2,34}?)(?=\s*,|\s+(?:you|i|we|just|it|necesitas|pones|echas|cortas|coges)\b)"#,
        #"^(?:(?:hey|hi|ok|okay|so|right|well|alright)[\s,!.]+)*(?:the|that|my)\s+(\p{L}[\p{L}'’& -]{2,34}?)\s+(?:(?:recipe\s+)?(?:i|you|we)\s|recipe\b)"#,
        #"^(?:(?:right|ok|okay|so|well|hey|hi|alright|now|bueno|pues|vale)[\s,!.]+)+(?:(?:the|my|some|our|el|la|los|las)\s+)?(\p{L}[\p{L}'’& -]{2,34}?)[.!]*$"#,
        #"^(?:(?:the|my|our)\s+)?(\p{L}[\p{L}'’& -]{3,34}?),?\s+(?:because|since|the\s+lazy|the\s+way|is\s+the|is\s+my|for\s+anyone)\b"#
    ]
    /// Words no name is made of alone. FROZEN.
    static let noNames: Set<String> = ["pov", "recipe", "one", "thing", "way", "easy", "simple", "best", "it", "that", "this", "dinner", "lunch", "breakfast", "sauce", "rest", "dough", "filling", "topping", "marinade", "dressing", "base", "first", "now", "there", "us", "me", "you", "receta", "masa", "salsa"]

    /// A name or a label straight before an amount, the mark of a list run together ("Cake: 200g", "Tuna melt — 1 can"). FROZEN.
    static let listLabel = #"\p{L}{3,}\)?\s*(?::|=|\s[–—-]|\p{Extended_Pictographic}\x{FE0F}?)\s*(?:about\s+)?[\d½¼¾⅓⅔]"#
    /// Verbs of the kitchen a person tells with, beside the readers' own. FROZEN.
    static let toldVerbs: Set<String> = [
        "mash", "soak", "sweat", "muddle", "whizz", "blitz", "chuck", "bung", "dump", "tip", "lob", "stick", "brown", "fry", "boil", "freeze", "dissolve", "rinse", "chop", "dice", "slice", "peel", "crack",
        "mince", "steep", "brew", "knead", "rub", "spread", "soften", "scatter", "spoon", "scramble", "wilt", "poach", "strain", "warm", "sift", "hervir", "pon", "pones", "echa", "echas", "echo", "anade",
        "anades", "bate", "bates", "mezcla", "mezclas", "corta", "cortas", "pica", "picas", "frie", "fries", "sofrie", "sofries", "cuece", "cueces", "tritura", "trituras", "agrega", "agregas", "incorpora", "hierve", "hierves", "pela", "pelas", "remueve", "sirve", "dora", "doras", "calienta", "calientas", "hornea", "horneas", "metes", "mete", "salpimenta", "deja", "dejas", "lava", "cubre", "vierte"
    ]
    /// What is cut off a fruit, behind its name. FROZEN.
    static let peels: Set<String> = ["peel", "zest", "rind", "skin", "skins"]
    /// What is pressed or grated off a fruit. FROZEN.
    static let pressed: Set<String> = ["juice", "zest"]
    /// A count of these is no food, whatever follows ("10 minutos a fuego lento"). FROZEN.
    static let timesAndSides: Set<String> = [
        "minute", "minutes", "min", "mins", "hour", "hours", "day", "days", "times", "people", "degrees", "fan", "whistles", "inches", "sides", "minuto", "minutos", "hora", "horas", "dias", "dedos", "veces", "personas", "lados", "grados"
    ]
    /// What a verb behind a list's last comma takes when it tells the rest ("…, mix it all in a dish"). FROZEN.
    static let methodObjects = "it|them|all|everything|together|well|until|till|til|for|w|with"
    /// Fewest amounts before it.
    static let fewestListed = 2

    /// Who a told sentence is about ("I buttered 8 slices"). FROZEN.
    static let tellers: Set<String> = ["i", "you", "we", "she", "he", "i've", "you'll", "we've"]
    /// What a sentence that only lists says beside its foods. FROZEN.
    static let fillers: Set<String> = [
        "a", "an", "the", "i", "you", "we", "my", "your", "so", "ok", "okay", "right", "well", "hey", "hi", "for", "it", "its", "it's", "this", "that", "all", "also", "ll", "you'll", "will", "first", "then", "as",
        "some", "bit", "marinade", "sauce", "dressing", "dough", "filling", "topping", "base", "rub", "para", "la", "el", "pues", "bueno", "salsa", "masa", "ingredients", "only", "basically", "eh", "um", "diced", "chopped", "sliced", "finely"
    ]
    /// Most words more than those in a sentence that only lists.
    static let mostOtherWords = 2
    /// Most words of a farewell's line.
    static let mostFarewellWords = 5
    /// Most words from a verb to the amount it takes ("pon a hervir 1 litro", "throw in another 2").
    static let mostLeadWords = 3

    // MARK: - The text

    /// `text` as its name, its foods and its sentences, under headings; nil for a text that is not told.
    /// - Parameter isLastResort: for a text no other reader finds a food in: one amount on a word is enough.
    static func lines(of text: String, languages: InputLanguages, isLastResort: Bool = false) -> [String]? {
        let raws = text.split(whereSeparator: \.isNewline).map { RecipeLineText.line(String($0)) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
        guard (1...mostParagraphs).contains(raws.count), text.count <= RecipePostCaption.maxCaptionCharacters, !raws.enumerated().contains(where: { isListLine($0.offset == 0 && raws.count > 1 && $0.element.hasSuffix(":") ? String($0.element.dropLast()) : $0.element, languages: languages) }) else { return nil }
        let (title, told) = titleApart(raws)
        guard !told.contains(where: { RecipeLineText.has(listLabel, in: $0) }) else { return nil }
        let short = told.dropLast().filter { PastedRecipeReader.wordCount($0) < fewestToldWords }.count
        guard !told.isEmpty, short <= mostShortParagraphs, short * 2 <= told.count else { return nil }
        let sentences = told.flatMap { Self.sentences($0) }.prefix(RecipeWebImporter.maxImportedSteps)
        let read = sentences.map { reading(of: $0, languages: languages) }
        let foods = read.flatMap(\.foods)
        guard foods.count >= fewestFoods, let first = foods.first, read.contains(where: \.isInstruction),
              isLastResort || (first.isHeld && foods.filter(\.isHeld).count >= fewestFoods && Double(foods.filter(\.isHung).count) >= hungShare * Double(foods.count)) else { return nil }
        // Foods of one sentence alone are a list with a word before it ("… you need 2 cans chickpeas, 1/2 cup cream …").
        guard isLastResort || read.filter({ !$0.foods.isEmpty }).count >= fewestFoods || read.contains(where: \.takesItsFoods) else { return nil }
        let name = title ?? sentences.prefix(2).lazy.compactMap { saidName($0) }.first
        var list: [String] = []
        var named: [(last: String, all: Set<String>)] = []
        for food in foods.map(\.line) + read.flatMap(\.plain) {
            let words = RecipePartLinker.contentWords(food)
            // "a pinch of salt" again is the salt; "green chillies" are no "chilli powder".
            guard list.count < mostFoods, let last = words.last, !named.contains(where: { one in RecipePartLinker.says(RecipePartLinker.forms([one.last]), last) && words.allSatisfy { RecipePartLinker.says(one.all, $0) } }) else { continue }
            named.append((last: last, all: RecipePartLinker.forms(words)))
            list.append(food)
        }
        // What stands before the first food and tells nobody to do anything is talk; a letter's farewell is too.
        let opening = read.firstIndex { !$0.foods.isEmpty || $0.isInstruction } ?? 0
        let farewell = told.count > 1 ? told.dropFirst().reversed().prefix { PastedRecipeReader.wordCount($0) <= mostFarewellWords && !reading(of: $0, languages: languages).isInstruction } : []
        let steps = zip(sentences, read).enumerated().compactMap { index, pair -> String? in
            if pair.1.isList { return nil }
            let isTalk = index < opening || farewell.contains(pair.0)
            return isTalk ? String(RecipeLineText.noteMark) + pair.0 : pair.0
        }
        guard list.count >= fewestFoods, steps.contains(where: { !RecipeLineText.isNote($0) }) else { return nil }
        return (name.map { [$0] } ?? []) + [RecipePartsReader.ingredientsHeadingLine] + list + [RecipePartsReader.stepsHeadingLine] + steps
    }

    /// Whether a line is one of a list, a page or a method already cut: a heading, a bullet, a number, a short amount, a tag.
    private static func isListLine(_ line: String, languages: InputLanguages) -> Bool {
        if RecipeLineText.isNote(line) || PastedRecipeReader.numberedStep(line) != nil || line.hasSuffix(":") || RecipeWrappedLines.bullets.contains(line.first ?? " ") { return true }
        if RecipeSectionHeadings.reading(of: line) != nil || RecipeCardLines.isServingsLine(line) || RecipeLineNoise.isMacros(line) { return true }
        return RecipeWebImporter.startsWithAmount(line)
    }

    /// A letter's opening line. FROZEN.
    static let greeting = #"^(?:hey|hi|hiya|hello|dear|morning|hola|querid[oa]s?)\b[^.:]{0,24}[,!]*$"#

    /// The title a text opens with, on its own line or before a colon, a dash or a stop, and what it tells behind it.
    private static func titleApart(_ written: [String]) -> (String?, [String]) {
        // "Hi Jan," over a letter.
        let raws = written.count > 1 && RecipeLineText.has(greeting, in: written[0]) ? Array(written.dropFirst()) : written
        guard let first = raws.first else { return (nil, raws) }
        let line = first.hasSuffix(":") ? String(first.dropLast()) : first
        if raws.count > 1, isName(line) { return (line, Array(raws.dropFirst())) }
        guard let found = RecipeLineText.groups(RecipeToldParagraph.named, in: first), let name = found[1]?.trimmingCharacters(in: .whitespaces), let told = found[2], isName(name) else { return (nil, raws) }
        return (name, [told] + raws.dropFirst())
    }

    private static func isName(_ text: String) -> Bool {
        guard RecipeNameLine.isTitle(text), !noNames.contains(LanguagePack.folded(text)), !text.contains(where: \.isNumber), !RecipeLineText.has(#"^(?:hey|hi|hiya|hello|ok|okay|so|right|well|alright|hola|bueno|vale|oye|pues|dear|morning)\b"#, in: text),
              RecipeSectionHeadings.reading(of: text) == nil, !RecipeNameLine.isSentence(text) else { return false }
        let word = LanguagePack.folded(String(text.prefix { $0.isLetter }))
        return !RecipeLineKind.instructionVerbs.contains(word) && !RecipeNarrative.clauseOpeners.contains(word) && !links.subtracting(["my", "the"]).contains(word)
    }

    /// The name a sentence says of what it tells ("how I make my nan's soda bread", "for the gumbo, you need").
    static func saidName(_ sentence: String) -> String? {
        for pattern in sayings {
            guard let name = RecipeLineText.groups(pattern, in: sentence)?[1]?.trimmingCharacters(in: .whitespaces) else { continue }
            let words = LanguagePack.folded(name).split(separator: " ").map(String.init)
            guard !words.allSatisfy({ noNames.contains($0) }), words.count <= RecipePartsReader.maxTitleWords, !words.contains(where: { RecipeLineKind.cookingVerbs.contains($0) && $0.count < 4 }) else { continue }
            return name.prefix(1).uppercased() + name.dropFirst()
        }
        return nil
    }

    /// Short forms whose stop ends no sentence. FROZEN.
    static let shortForms: Set<String> = ["tsp", "tbsp", "oz", "lb", "lbs", "min", "mins", "hr", "hrs", "approx", "st", "dr", "mr", "mrs", "vs", "e.g", "i.e", "no", "pkg", "temp", "ca", "cda", "cdta"]

    /// The sentences of a paragraph, whatever letter they open with.
    static func sentences(_ paragraph: String) -> [String] {
        var sentences: [String] = []
        var words: [String] = []
        var depth = 0
        for word in paragraph.split(separator: " ").map(String.init) {
            words.append(word)
            depth = max(0, depth + word.reduce(0) { $0 + ($1 == "(" ? 1 : ($1 == ")" ? -1 : 0)) })
            let bare = LanguagePack.folded(word).trimmingCharacters(in: .punctuationCharacters)
            guard depth == 0, let last = word.last(where: { !")\"”’'".contains($0) }), ".!?".contains(last), last != "." || !shortForms.contains(bare) else { continue }
            sentences.append(words.joined(separator: " "))
            words = []
        }
        return words.isEmpty ? sentences : sentences + [words.joined(separator: " ")]
    }

    /// A list and its method run on behind a comma ("1 cup cheddar, mix it all in a dish …, 350 for 20 min") with a stop
    /// between them, for the readers of run-on lists; any other text as it is.
    static func methodApart(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline).filter { $0.contains { !$0.isWhitespace } }
        guard lines.count == 1, text.count <= RecipePostCaption.maxCaptionCharacters, RecipeLineText.has(#",\s+\p{Ll}+\s+(?:"# + methodObjects + #")\b"#, in: text) else { return text }
        let tokens = text.split(separator: " ").map(String.init)
        let folded = tokens.map { LanguagePack.folded($0).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols)) }
        let starts = RecipePostCaption.amountStarts(tokens)
        let objects = Set(methodObjects.split(separator: "|").map(String.init))
        let units = RecipePostCaption.unitWords(languages: .englishOnly)
        for index in tokens.indices.dropFirst().dropLast() where tokens[index - 1].hasSuffix(",") && isVerb(folded[index]) && objects.contains(folded[index + 1]) {
            guard starts.filter({ $0 < index }).count >= fewestListed, !starts.contains(where: { $0 > index && RecipePostCaption.isMeasured(tokens, at: $0, units: units) }) else { continue }
            let list = tokens[..<index].joined(separator: " ").dropLast()
            let method = tokens[index...].joined(separator: " ")
            return list + ". " + method.prefix(1).uppercased() + method.dropFirst()
        }
        return text
    }

    // MARK: - A sentence

    /// A food a sentence states, and whether its amount hangs on a word.
    /// `isHeld`: on a word of its own, not only behind one that is.
    struct Food: Equatable { let line: String, isHung: Bool, isHeld: Bool }

    /// What a sentence says: its measured foods, its plain ones, and whether it tells the cook to do something.
    struct Reading: Equatable { var foods: [Food] = [], plain: [String] = [], isInstruction = false, isList = false, takesItsFoods = false }

    static func reading(of sentence: String, languages: InputLanguages) -> Reading {
        let text = counted(sentence, languages: languages)
        let tokens = text.split(separator: " ").prefix(RecipePostCaption.maxTokens).map(String.init)
        let folded = tokens.map { LanguagePack.folded($0).trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols)) }
        let starts = RecipePostCaption.amountStarts(tokens).sorted()
        var reading = Reading()
        var taken: Set<Int> = []
        var wasHung = false
        for (position, start) in starts.enumerated() {
            let end = position + 1 < starts.count ? starts[position + 1] : tokens.count
            guard let food = RecipeNarrative.phrase(Array(tokens[start..<end]), languages: languages), !isOfWhatStands(food), !countsNothing(food) else { continue }
            let before = start > 0 ? folded[start - 1] : ""
            let lead = folded[max(0, start - mostLeadWords)..<start]
            let isHeld = start > 0 && (links.contains(before) || lead.contains(where: { isVerb($0) || Self.tellers.contains($0) })) && !(tokens[start - 1].last.map { ",:".contains($0) } ?? false)
            // Behind a comma an amount hangs where the one before it did.
            let isHung = isHeld || (start > 0 && tokens[start - 1].hasSuffix(",") && wasHung)
            wasHung = isHung
            // "the juice of 2 lemons" is juice.
            let isJuice = start > 1 && before == "of" && pressed.contains(folded[start - 2])
            reading.foods.append(Food(line: isJuice ? folded[start - 2] + " of " + food : food, isHung: isHung, isHeld: isHeld))
            taken.formUnion(start..<min(end, start + food.split(separator: " ").count))
        }
        reading.plain = plainFoods(tokens, folded: folded, taken: taken)
        let verbs = folded.indices.filter { !taken.contains($0) && isVerb(folded[$0]) && !listing.contains(folded[$0]) && (($0 > 0 ? folded[$0 - 1] : "") != "the") }
        reading.isInstruction = !verbs.isEmpty
        // Nothing is lost: only a sentence with hardly a word beside its foods is the list itself.
        let others = folded.indices.filter { !taken.contains($0) && folded[$0].contains(where: \.isLetter) && !links.contains(folded[$0]) && !listing.contains(folded[$0]) && !fillers.contains(folded[$0]) && !isEveryday(folded[$0]) }
        // "you need", "rub is just": the word that says so. "Then a can of tomatoes and a bay leaf" is a step.
        let first = taken.min() ?? 0
        reading.isList = verbs.isEmpty && !reading.foods.isEmpty && others.count <= mostOtherWords && folded[..<first].contains(where: listing.contains)
        reading.takesItsFoods = reading.foods.count >= fewestFoods && folded[..<min(first, mostLeadWords + 1)].contains { isVerb($0) && !listing.contains($0) }
        return reading
    }

    private static func isVerb(_ word: String) -> Bool {
        if RecipeLineKind.cookingVerbs.contains(word) || RecipeLineKind.plainVerbs.contains(word) || RecipeLineKind.instructionVerbs.contains(word) || toldVerbs.contains(word) { return true }
        if RecipeNarrative.takingVerbs.contains(word), word != "with", word != "along" { return true }
        // "soaking", "by frying".
        guard word.hasSuffix("ing"), word.count > 5 else { return false }
        let stem = String(word.dropLast(3))
        return toldVerbs.contains(stem) || RecipeLineKind.cookingVerbs.contains(stem) || RecipeLineKind.cookingVerbs.contains(stem + "e")
    }

    /// "2 tbsp of the sugar": some of what stands already.
    private static func isOfWhatStands(_ food: String) -> Bool {
        RecipeLineText.has(#"\b(?:of\s+(?:the|it|this|that|your|them)|del|de\s+(?:la|los|las))\b"#, in: food)
    }

    /// "4 whistles", "2 sides": a count of no food.
    private static func countsNothing(_ food: String) -> Bool {
        let words = LanguagePack.folded(food).split { !$0.isLetter }.map(String.init)
        return words.first.map { timesAndSides.contains($0) } ?? true || words.allSatisfy { countsNoFood.contains($0) }
    }

    /// `sentence` with its told amounts as figures: "a couple of eggs", "two onions", "half a lemon", "a tin of tomatoes", "an onion".
    static func counted(_ sentence: String, languages: InputLanguages) -> String {
        let own = languages.languages.contains(.spanish) ? RecipeLineText.replacing(RecipeToldParagraph.foodEnds, in: sentence, with: " , $0 ") : sentence
        var text = RecipeLineText.replacing(#"\s*(?:\+|;|\s[-–—]\s)\s*(?=\p{L}|\d)"#, in: own, with: " , ")
        for rule in toldAmounts { text = RecipeLineText.replacing(rule.pattern, in: text, with: rule.template) }
        text = RecipeLineText.replacing(#"\b(?:an?|una?|one)\s+(?="# + vessels + #"\b)"#, in: text, with: "1 ")
        var tokens = text.split(separator: " ").map(String.init)
        for index in tokens.indices.dropLast() {
            let word = LanguagePack.folded(tokens[index]), next = LanguagePack.folded(tokens[index + 1]).trimmingCharacters(in: .punctuationCharacters)
            if let number = numbers[word], !countsNoFood.contains(next), !tokens[index + 1].contains(where: \.isNumber) { tokens[index] = number }
            if word == "a" || word == "an" || word == "un" || word == "una", next != "little", next != "few", next != "bit", opensFood(tokens[(index + 1)...]) { tokens[index] = "1" }
        }
        // "pinch of hing", "squeeze of lemon" behind a comma: one of it.
        return RecipeLineText.replacing(#"(?:^|(?<=,\s)|(?<=\band\s)|(?<=\by\s))(?=(?:pinch|splash|handful|knob|drizzle|squeeze|bunch|glug|dash|pizca|chorrito)\s+(?:of|de)\s)"#, in: tokens.joined(separator: " "), with: "1 ")
    }

    /// Whether the words behind an article are a food: one of the everyday ones within three words.
    private static func opensFood(_ tokens: ArraySlice<String>) -> Bool {
        for token in tokens.prefix(3) {
            let word = LanguagePack.folded(token).trimmingCharacters(in: .punctuationCharacters)
            if isEveryday(word) { return true }
            if RecipeNarrative.stopWords.contains(word) || word == "of" || token.last.map({ ",.;:!?".contains($0) }) ?? true { return false }
        }
        return false
    }

    private static func isEveryday(_ word: String) -> Bool {
        RecipeFoodSpelling.everydayFoods.contains(word) || RecipeLineFoods.herbs.contains(word) || RecipeLineReading.plainFirstFoods.contains(word)
    }

    /// The everyday foods a sentence puts in with no amount ("with salt and pepper", "some butter"); not "the onion", which
    /// stands already. Only a piece that says nothing else.
    private static func plainFoods(_ tokens: [String], folded: [String], taken: Set<Int>) -> [String] {
        var foods: [String] = []
        var piece: [Int] = []
        func close() {
            defer { piece = [] }
            let kept = piece.drop { ["some", "more", "little", "lots", "extra", "plenty"].contains(folded[$0]) }
            guard (1...3).contains(kept.count), let last = kept.last, isEveryday(folded[last]) || (kept.count > 1 && folded[last] == "juice"), folded[last] != "water", folded[last] != "ice", let first = kept.first, first > 0,
                  kept.dropLast().allSatisfy({ isEveryday(folded[$0]) || RecipeFoodWords.besideTheFood.contains(folded[$0]) }), !kept.contains(where: { isVerb(folded[$0]) && !isEveryday(folded[$0]) }) else { return }
            foods.append(kept.map { folded[$0] }.joined(separator: " "))
        }
        for index in tokens.indices {
            let opens = ["and", "with", "add", "adding", "plus", "then", "y", "con", "or", "in", "of", "like", "season", "use", "to", "for", "on", "until", ""].contains(folded[index]) || isVerb(folded[index]) && !isEveryday(folded[index])
            // "a strip of lemon peel" is no lemon.
            if peels.contains(folded[index]) { piece = [] }
            if taken.contains(index) || opens { close(); continue }
            piece.append(index)
            if tokens[index].last.map({ ",.;:!?".contains($0) }) ?? false { close() }
        }
        close()
        return foods
    }
}
