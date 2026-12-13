// RecipeLineAmounts.swift
// AIProviders
//
// How recipe lines word an amount the line parser's one pattern does not know (2026-12-02): number words
// ("half an onion", "a dozen eggs"), hedges ("about 2 cups", "4ish cloves"), multiples ("2x", "x2"),
// measures that are read past ("1 heaping cup"), other spellings of a unit ("2 T", "200 gr", "1 pint")
// and slips in one ("2 tablspoons", "2 cpus"). Each is rewritten as the plain amount the parser reads.
// Before, the word stayed in the food's name, so "2 T butter" was 200 g of peanut butter.
//
// Recipe lines only: the typed food search never reads this. Every word is a FROZEN matching input,
// compared folded, never display copy: `LocalizationBoundaryTests.frozenRecipeLineAmounts` pins them.

import Foundation
import FernletDomainModel

/// Rewrites a line's leading amount as a plain number and a unit the parser reads. See the file header.
nonisolated enum RecipeLineAmounts {
    /// One amount in digits, fractions folded.
    static let number = #"(?:\d+\s+\d+/\d+|\d+/\d+|\d+(?:\.\d+)?)"#

    // MARK: - The whole rewrite

    /// `line` (fractions folded, trimmed) with its leading amount in plain form; unchanged when it opens
    /// with none.
    static func normalized(_ line: String, languages: InputLanguages) -> String {
        // "1,500 ml", "1.000 g": a figure of thousands, for nobody weighs a thousandth of a gram.
        let whole = RecipeLineText.replacing(thousands, in: RecipeCardLines.withoutPrice(line), with: "$1$2 ")
        var text = withoutLead(spoonsSpelled(whole, languages: languages))
        text = wordsAsDigits(withoutHedge(text), languages: languages)
        text = withoutHedge(text)
        guard text.first?.isNumber == true else { return text }
        text = RecipeTwoAmounts.canonical(RecipeLineText.replacing(glovesOfGarlic, in: joined(text), with: "$1 cloves "), languages: languages)
        text = withoutReadPast(text, languages: languages)
        text = unitRespelled(text, languages: languages)
        text = RecipeLineText.replacing(bracketedPiece, in: text, with: "$1 piece ")
        text = dozens(RecipeLineText.replacing(sizedPiece, in: centimetresAsInches(text), with: "$1 piece "))
        text = withoutReadPast(text, languages: languages)
        text = RecipeLineText.replacing(sizedCount, in: text, with: "$1 ")
        text = RecipeLineText.replacing(imperialPint, in: text, with: "$1")
        text = sameUnitRange(text, languages: languages)
        return summed(text, languages: languages)
    }

    /// `line` with a figure's lost nought (",5 l milk" is half a litre), and "3 cl garlic" as the cloves it means.
    static func withLostFigures(_ line: String) -> String {
        let pointed = RecipeLineText.replacing(#"^\s*,(?=\d)"#, in: line, with: "0,")
        return RecipeLineText.replacing(#"^(\d{1,2})\s*cl\.?\s+(?=(?:of\s+)?(?:fresh\s+|minced\s+|chopped\s+)?garl)"#, in: pointed, with: "$1 cloves ")
    }

    /// A figure with its thousands apart, before grams or millilitres. FROZEN.
    static let thousands = #"^([1-9]\d{0,2})[.,](\d{3})\s?(?=(?:g|gr|grs|grams?|gramos?|ml|millilit(?:er|re)s?|mililitros?)\b)"#

    /// "1 cs de harina", "1 c/c sal": a Spanish spoon by its letters, which are no cup: said before "de", or in a Spanish text. FROZEN.
    static let spoonLetters = #"^((?:\d+\s+)?\d+/\d+|\d+(?:[.,]\d+)?|[¼½¾⅓⅔⅛])\s*c(?:[./]\s?|)([sc])\.?\s+(de\s+)?(?=\p{L})"#

    /// `line` with a Spanish spoon written out. See ``spoonLetters``.
    private static func spoonsSpelled(_ line: String, languages: InputLanguages) -> String {
        guard line.first.map({ $0.isNumber }) ?? false, let found = RecipeLineText.groups(spoonLetters, in: line), let whole = found[0], let amount = found[1], let letter = found[2]?.lowercased() else { return line }
        // "5 cc vanilla" in English is millilitres, as a syringe has them.
        guard found[3] != nil || languages.languages.contains(.spanish) else { return letter == "c" ? amount + " ml " + line.dropFirst(whole.count) : line }
        return amount + (letter == "s" ? " tbsp " : " tsp ") + line.dropFirst(whole.count)
    }

    /// "2 gloves garlic": the slip a spelling check cannot see, right only beside garlic. FROZEN.
    static let glovesOfGarlic = #"^("# + number + #")\s+(?:large\s+|small\s+|fat\s+)?gloves?\s+(?:of\s+)?(?=(?:fresh\s+|minced\s+|chopped\s+)?garl)"#

    /// "1 inch piece of ginger", "2-inch ginger": so much of a root, counted as a piece. FROZEN.
    static let sizedPiece = #"^("# + number + #")\s*-?\s*(?:inch(?:es)?|in\.?|cm|["”″]|thumbs?(?:[\s-]*sized?)?)(?:\s*[/(]\s*\d[\d.]*\s*(?:cm|inch(?:es)?|in)\b\)?)?\s*-?\s*(?:(?:pieces?|chunks?|slices?|lengths?|knobs?)\s+)?(?:of\s+)?(?=(?:fresh\s+|peeled\s+|grated\s+|root\s+)*(?:ginger|galangal|turmeric|horseradish|cinnamon)\b)"#

    /// "5cm piece of ginger" is two inches of it, each a piece; "1 x 5cm piece" so many of that.
    private static func centimetresAsInches(_ line: String) -> String {
        guard let found = RecipeLineText.groups("^(?:(\\d+)\\s*[x×]\\s*)?(" + number + #")\s*-?\s*cm\s*-?\s*(?:(?:pieces?|chunks?|slices?|lengths?|knobs?)\s+)(?:of\s+)?(?=(?:fresh\s+|peeled\s+|grated\s+|root\s+)*(?:ginger|galangal|turmeric|horseradish|cinnamon)\b)"#, in: line), let whole = found[0],
              let size = found[2].flatMap(value) else { return line }
        return text(of: ((found[1].flatMap(value) ?? 1) * size / centimetresInAPiece * 10).rounded() / 10) + " piece " + line.dropFirst(whole.count)
    }

    /// A piece of a root is an inch of it.
    private static let centimetresInAPiece = 2.5

    /// "1 (2-inch) piece of ginger". FROZEN.
    static let bracketedPiece = #"^("# + number + #")\s*\(\s*[\d./\s-]+\s*-?\s*(?:inch(?:es)?|in|cm)\b[^()]*\)\s*(?:pieces?|knobs?|chunks?|thumbs?)\s+(?:of\s+)?(?=\p{L})"#
    /// "3 large cloves garlic": the size of a thing counted by a word of its own, read past. FROZEN.
    static let sizedCount = #"^("# + number + #")\s+(?:large|small|medium|fat|big|plump|thick|thin)\s+(?=(?:cloves?|slices?)\s)"#
    /// "1 litre/1¾ pint vegetable stock": a second amount in pints, no unit of the catalog's. FROZEN.
    static let imperialPint = #"^("# + number + #"\s*(?:ml|l|litres?|liters?))\s*/\s*[\d./\s]+(?:fl\.?\s*oz|pints?|pt)\b"#

    /// What a line may say before its amount. FROZEN.
    static let leadPattern = #"^(?:the\s+)?(?:meat|flesh|leaves|seeds)\s+(?:from|of)\s+(?:about\s+)?(?=\d)|^(?:\*?\s*optional\s*[:\-–]?\s*|\+\s*|&\s*|plus\s+|and\s+(?=\d)|extra:\s*)(?=\S)"#

    /// `line` without "optional:", "+" or "plus" before its amount.
    static func withoutLead(_ line: String) -> String {
        let cut = RecipeLineText.replacing(leadPattern, in: line, with: "")
        guard cut != line, let first = cut.first else { return line }
        return first.isNumber || cut.count + 3 < line.count ? cut : line
    }

    /// "a 2-inch piece of ginger", "a 14 oz can tomatoes": the article before an amount. FROZEN.
    static let articleBeforeAmount = #"^an?\s+(?=\d)"#

    /// Hedges before an amount. FROZEN.
    static let hedge = #"^(?:about|approx(?:imately|\.)?|around|roughly|nearly|almost|up\s+to|at\s+least|just\s+(?:over|under)|a\s+little\s+(?:over|under)|maybe|~|≈|\+/-)\s*(?=\d|\.\d|an?\b|one\b|two\b|three\b|half\b)"#

    /// `line` without a hedge before its amount, and with a leading-dot decimal made whole (".5 oz").
    static func withoutHedge(_ line: String) -> String {
        let text = RecipeLineText.replacing(articleBeforeAmount, in: RecipeLineText.replacing(hedge, in: line, with: ""), with: "")
        return RecipeLineText.replacing(#"^\.(?=\d)"#, in: text, with: "0.")
    }

    // MARK: - Number words

    /// The counts a word states. FROZEN.
    static let numberWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12
    ]
    /// Words that make the number word before them no amount ("five spice", "one pot", "half and half"). FROZEN.
    static let notCounted: Set<String> = [
        "spice", "pot", "pan", "skillet", "bowl", "tray", "sheet-pan", "ingredient", "ingredients", "minute", "minutes", "min", "hour", "hours", "day", "days",
        "step", "steps", "of", "and", "&", "n", "more", "thing", "things", "time", "times", "way", "ways", "pounder", "week", "weeks", "year", "years", "percent"
    ]
    /// Parts of one, as they open a line, each with the fraction it is. FROZEN.
    static let fractionOpeners: [(pattern: String, fraction: String)] = [
        (#"^(?:a\s+)?(?:half|½)\s+(?:of\s+)?a\s+dozen\b\s*"#, "6 "),
        (#"^three[\s-]+quarters?(?:\s+of)?(?:\s+an?)?\s+"#, "3/4 "),
        (#"^two[\s-]+thirds?(?:\s+of)?(?:\s+an?)?\s+"#, "2/3 "),
        (#"^(?:an?|one)[\s-]+third(?:\s+of)?(?:\s+an?)?\s+"#, "1/3 "),
        (#"^(?:an?|one)[\s-]+eighth(?:\s+of)?(?:\s+an?)?\s+"#, "1/8 "),
        (#"^(?:(?:an?|one)[\s-]+)?quarter(?:\s+of)?(?:\s+an?|\s+one)?\s+(?!pounder)"#, "1/4 "),
        (#"^(?:(?:an?|one)[\s-]+)?half(?:\s+of)?(?:\s+an?|\s+the|\s+one)?\s+(?!and\b|&|n\b|-)"#, "1/2 "),
        (#"^(?:an?\s+)?couple(?:\s+of)?\s+"#, "2 "),
        (#"^(?:an?\s+)?few(?:\s+of)?\s+(?!of\b)"#, "3 "),
        (#"^several\s+"#, "4 "),
        (#"^(?:an?|one)\s+dozen\s+(?:of\s+)?"#, "12 ")
    ]
    /// Words after "a" or "an" that make it no count ("a little salt", "a good oil"). FROZEN.
    static let notOne: Set<String> = [
        "little", "bit", "lot", "touch", "few", "couple", "good", "great", "nice", "generous", "quick", "simple", "recipe", "must", "perfect", "healthy", "hint", "whole"
    ]
    /// Most words in a line whose "a" is one of a counted food ("a lemon, juiced").
    static let maxArticleWords = 4

    /// `line` with a number word it opens with as digits. A measure by eye keeps its words ("a pinch of
    /// salt"): `SubjectiveMeasure` reads those.
    static func wordsAsDigits(_ line: String, languages: InputLanguages) -> String {
        guard let first = line.first, first.isLetter, SubjectiveMeasure.reading(of: line) == nil else { return line }
        for opener in fractionOpeners {
            guard let range = RecipeLineText.range(of: opener.pattern, in: line, caseless: true) else { continue }
            let rest = line[range.upperBound...]
            guard rest.first?.isLetter == true, !notCounted.contains(firstWord(rest)) else { return line }
            return opener.fraction + rest
        }
        if RecipeLineText.has(uncountedNoun, in: line) { return "1 " + line }
        let words = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard words.count >= 2 else { return line }
        let next = LanguagePack.folded(String(words[1])).trimmingCharacters(in: .punctuationCharacters)
        if let compound = hundreds(line) { return compound }
        if let count = numberWords[words[0].lowercased()], !notCounted.contains(next) {
            return spokenRange(String(count) + line.dropFirst(words[0].count))
        }
        guard words[0].lowercased() == "a" || words[0].lowercased() == "an", countsOne(line, next: next, languages: languages) else { return line }
        return "1" + line.dropFirst(words[0].count)
    }

    /// Tens behind a number of hundreds in words. FROZEN.
    static let tens: [String: Int] = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]

    /// "three hundred ml water", "two hundred and fifty grams": a number of hundreds or thousands in words.
    private static func hundreds(_ line: String) -> String? {
        guard let found = RecipeLineText.groups(#"^(\p{L}+)\s+(hundred|thousand)\b"#, in: line), let first = found[1], let scale = found[2], let whole = found[0],
              let count = numberWords[first.lowercased()] else { return nil }
        let value = count * (scale.lowercased() == "hundred" ? 100 : 1000)
        let rest = line.dropFirst(whole.count)
        // "… and fifty", "… fifty": the tens behind.
        if let behind = RecipeLineText.groups(#"^\s+(?:and\s+)?(\p{L}+)\b"#, in: String(rest)), let word = behind[1], let more = numberWords[word.lowercased()] ?? tens[word.lowercased()], more < 100, let said = behind[0] {
            return String(value + more) + rest.dropFirst(said.count)
        }
        return String(value) + rest
    }

    /// Whether an article is an amount: a unit, a size or a count noun follows, or the line is a short one
    /// naming a food ("an onion, diced").
    private static func countsOne(_ line: String, next: String, languages: InputLanguages) -> Bool {
        guard !notOne.contains(next) else { return false }
        if RecipeUnit.spellings(languages: languages)[next] != nil || RecipeWebImporter.countWords.contains(next) || RecipeCountNoun.word(next) != nil
            || RecipeWebImporter.bottleWords.contains(next) || next.hasPrefix("thumb") { return true }
        let segment = line.split(separator: ",").first.map(String.init) ?? line
        return PastedRecipeReader.wordCount(segment) <= maxArticleWords && !line.hasSuffix(".") && !line.hasSuffix("!")
    }

    /// "1 to two cups": the second number of a range in words.
    private static func spokenRange(_ line: String) -> String {
        guard let found = RecipeLineText.groups(#"^(\d+\s*(?:to|or|-|–)\s*)([a-z]+)\b"#, in: line), let lead = found[1], let word = found[2],
              let count = numberWords[word.lowercased()] else { return line }
        return lead + String(count) + line.dropFirst(lead.count + word.count)
    }

    /// "can of black beans", "head of garlic": one of a counted thing. FROZEN.
    static let uncountedNoun = #"^(?:thumb(?:[\s-]*sized?)?(?:\s+piece)?|can|tin|jar|packet|packets|bag|box|head|bulb|block|tub|scoop|ball|stalk|clove|bottle|cup|tablespoon|teaspoon|tbsp|tsp)\s+of\s+(?=\p{L})"#

    private static func firstWord(_ text: Substring) -> String {
        LanguagePack.folded(String(text.prefix { !$0.isWhitespace })).trimmingCharacters(in: .punctuationCharacters)
    }

    // MARK: - Digits

    /// `line` with its leading digits joined: "1-1/2", "1 and a half", "2x", "4ish".
    static func joined(_ line: String) -> String {
        var text = RecipeLineText.replacing(#"^(\d+)\s*-\s*(\d+/\d+)(?![\d/])"#, in: line, with: "$1 $2")
        text = RecipeLineText.replacing(#"^(\d+)\s+(?:and|&|y)\s+(?:an?\s+|one\s+)?half\b(?:\s+an?\b)?"#, in: text, with: "$1 1/2")
        text = RecipeLineText.replacing(#"^(\d+)\s+(?:and|&)\s+(?:an?\s+|one\s+)?quarter\b"#, in: text, with: "$1 1/4")
        text = RecipeLineText.replacing(#"^(\d+)\s+(?:and|&|y)\s+(\d+/\d+)"#, in: text, with: "$1 $2")
        text = RecipeLineText.replacing("^(" + number + #")\s*[-–]?\s*ish\b"#, in: text, with: "$1")
        text = RecipeLineText.replacing(#"^(\d+)\s*[x×]\s+(?=\p{L})"#, in: text, with: "$1 ")
        text = RecipeLineText.replacing("^(" + number + #")\+(?=\s)"#, in: text, with: "$1")
        // "1/2 an onion", "1/2 of a lemon".
        return RecipeLineText.replacing("^(" + number + #")\s+(?:of\s+)?an?\s+(?=\p{L})"#, in: text, with: "$1 ")
    }

    /// "x2 eggs", "X 3 limes": the multiple first.
    static func leadingMultiple(_ line: String) -> String {
        RecipeLineText.replacing(#"^[x×]\s?(?=\d)"#, in: line, with: "")
    }

    /// "2 dozen eggs" is 24.
    private static func dozens(_ line: String) -> String {
        guard let found = RecipeLineText.groups("^(" + number + #")\s+dozen\s+(?:of\s+)?(?=\p{L})"#, in: line),
              let whole = found[0], let count = found[1].flatMap(value) else { return line }
        return text(of: count * 12) + " " + line.dropFirst(whole.count)
    }

    // MARK: - Words read past

    /// How a measure is filled, between the amount and the unit. Read past, never scaled. FROZEN.
    static let readPast = #"(?:heaping|heaped|scant|level|leveled|levelled|rounded|generous|packed|loosely(?:[\s-]+packed)?|firmly(?:[\s-]+packed)?|lightly(?:[\s-]+packed)?|tightly(?:[\s-]+packed)?|full|good|healthy|big|overflowing|approx\.?|about)"#

    /// `line` without the words that say how its measure is filled ("1 heaping cup" is "1 cup"), and
    /// without "about" between a number and its unit.
    static func withoutReadPast(_ line: String, languages: InputLanguages) -> String {
        let pattern = "^(" + number + #")\s*(?:"# + readPast + #"\s+)+(?=([\p{L}#]+))"#
        guard let found = RecipeLineText.groups(pattern, in: line), let whole = found[0], let amount = found[1], let next = found[2] else { return line }
        let rest = line.dropFirst(whole.count)
        guard isUnit(next, languages: languages) else { return line }
        return amount + " " + rest
    }

    /// Whether `word` is a unit or a measure in any spelling this reader knows.
    static func isUnit(_ word: String, languages: InputLanguages) -> Bool {
        let folded = LanguagePack.folded(word)
        return RecipeUnit.spellings(languages: languages)[folded] != nil || spellings[folded] != nil || caseSpellings[word] != nil
            || RecipeCountNoun.word(folded) != nil || SubjectiveMeasure.words[folded] != nil || RecipeWebImporter.countWords.contains(folded)
            || misspelled(folded) != nil
    }

    // MARK: - Unit spellings

    /// Unit spellings beside `RecipeUnit.englishSpellings`, read in recipe lines only (never in the typed
    /// search): the amount is multiplied by `factor` and takes `unit`. FROZEN.
    static let spellings: [String: (unit: String, factor: Double)] = [
        "tbs": ("tbsp", 1), "tbl": ("tbsp", 1), "tbls": ("tbsp", 1), "tblsp": ("tbsp", 1), "tblsps": ("tbsp", 1), "tb": ("tbsp", 1), "tbspn": ("tbsp", 1),
        "tbsb": ("tbsp", 1), "tbps": ("tbsp", 1), "tbp": ("tbsp", 1), "tpsb": ("tbsp", 1), "tbslp": ("tbsp", 1), "thsp": ("tbsp", 1), "tosp": ("tbsp", 1),
        "tspn": ("tsp", 1), "tps": ("tsp", 1), "tspoon": ("tsp", 1), "tsb": ("tsp", 1), "tbspoon": ("tbsp", 1), "tbspoons": ("tbsp", 1),
        "c": ("cup", 1), "cpus": ("cup", 1), "cus": ("cup", 1), "cupss": ("cup", 1), "cps": ("cup", 1), "coups": ("cup", 1),
        "gr": ("g", 1), "grs": ("g", 1), "grm": ("g", 1), "grms": ("g", 1), "gm": ("g", 1), "gms": ("g", 1), "gramme": ("g", 1), "grammes": ("g", 1),
        "garms": ("g", 1), "kilo": ("kg", 1), "kilos": ("kg", 1), "kgs": ("kg", 1), "mls": ("ml", 1), "ltr": ("l", 1), "ltrs": ("l", 1),
        "ozs": ("oz", 1), "ouce": ("oz", 1), "ouces": ("oz", 1), "ounes": ("oz", 1), "onces": ("oz", 1), "fl.oz": ("fl oz", 1), "#": ("lb", 1), "#s": ("lb", 1),
        "puond": ("lb", 1), "puonds": ("lb", 1), "poud": ("lb", 1), "pouds": ("lb", 1), "lbd": ("lb", 1),
        "pt": ("cup", 2), "pts": ("cup", 2), "pint": ("cup", 2), "pints": ("cup", 2), "qt": ("cup", 4), "qts": ("cup", 4), "quart": ("cup", 4), "quarts": ("cup", 4),
        "gal": ("cup", 16), "gallon": ("cup", 16), "gallons": ("cup", 16),
        // 10 ml (owner, 2026-12-04: Ingredient picks page 4).
        "dessertspoon": ("tsp", 2), "dessertspoons": ("tsp", 2), "dessertspoonful": ("tsp", 2), "dessertspoonfuls": ("tsp", 2), "dsp": ("tsp", 2),
        // A glass of wine (owner, 2026-12-13).
        "wineglass": ("glass", 1), "wineglasses": ("glass", 1), "wineglassful": ("glass", 1), "wineglassfuls": ("glass", 1),
        "lg": ("large", 1), "lrg": ("large", 1), "med": ("medium", 1), "md": ("medium", 1), "sm": ("small", 1), "xl": ("extra large", 1),
        "clvoes": ("cloves", 1), "cloevs": ("cloves", 1), "colves": ("cloves", 1), "cloes": ("cloves", 1), "silces": ("slices", 1), "slcies": ("slices", 1)
    ]
    /// The two spellings whose case says which spoon they are. FROZEN.
    static let caseSpellings: [String: String] = ["T": "tbsp", "Tb": "tbsp", "t": "tsp"]
    /// The units a longer word may be a slip of, and how many edits it may hold. FROZEN.
    static let slips: [(word: String, unit: String)] = [
        ("tablespoon", "tbsp"), ("tablespoons", "tbsp"), ("teaspoon", "tsp"), ("teaspoons", "tsp"), ("milliliter", "ml"), ("milliliters", "ml"),
        ("kilogram", "kg"), ("kilograms", "kg")
    ]
    /// Shortest word read as a slip, and most edits in one.
    static let minSlipLetters = 6
    static let maxSlipEdits = 2

    /// The unit `word` is a slip of, or nil: never a word that is a unit as it stands.
    static func misspelled(_ word: String) -> String? {
        guard word.count >= minSlipLetters, RecipeUnit.englishSpellings[word] == nil else { return nil }
        return slips.first { RecipeLineText.distance(word, $0.word, limit: maxSlipEdits) != nil }?.unit
    }

    /// `line` with the unit after its amount in a spelling the parser reads.
    static func unitRespelled(_ line: String, languages: InputLanguages) -> String {
        // "8 fl. oz." and "2 fluid oz" first: two words.
        let text = RecipeLineText.replacing("^(" + number + #")\s*(?:fl\.?|fluid)\s*(?:oz|ozs|ounces?)\b\.?"#, in: line, with: "$1 fl oz")
        // "1 wine glass red wine": two words for one.
        if let glass = RecipeLineText.groups("^(" + number + #"|an?|one)\s+wine[\s-]glass(?:es|fuls?)?\s+(?:of\s+)?(\p{L}.*)$"#, in: text), let count = glass[1], let rest = glass[2] { return count + " glass " + rest }
        guard let found = RecipeLineText.groups("^(" + number + #")(\s*)([\p{L}]+|#)\.?(?=[\s,/(+)-]|$)"#, in: text, caseless: false),
              let whole = found[0], let amount = found[1], let word = found[3] else { return text }
        var rest = String(text.dropFirst(whole.count))
        // A hyphen after the word makes it part of a name ("1 T-bone steak").
        guard !rest.hasPrefix("-") else { return text }
        let folded = LanguagePack.folded(word)
        let respelled: (unit: String, factor: Double)? = caseSpellings[word].map { ($0, 1) } ?? spellings[folded] ?? misspelled(folded).map { ($0, 1) }
        guard let respelled, RecipeUnit.spellings(languages: languages)[folded] == nil, let count = value(amount) else { return text }
        // "1 C de harina": a spoon or a cup, and no telling which.
        guard rest.contains(where: \.isLetter), !(folded == "c" && rest.hasPrefix("/")), !(["c", "t"].contains(folded) && rest.hasPrefix(" de ")) else { return text }
        if rest.first?.isLetter == true || rest.first?.isNumber == true { rest = " " + rest }
        let scaled = respelled.factor == 1 ? amount : self.text(of: count * respelled.factor)
        return scaled + " " + respelled.unit + rest
    }

    // MARK: - Ranges and sums

    /// "200g to 250g flour" and "1 tbsp - 2 tbsp oil": both ends state the unit, and the low one is read.
    static func sameUnitRange(_ line: String, languages: InputLanguages) -> String {
        let units = unitPattern(languages: languages)
        let pattern = "^(" + number + #"\s*("# + units + #"))\.?\s*(?:-|–|—|to|or|a)\s*"# + number + #"\s*("# + units + #")\.?(?=[\s,]|$)"#
        guard let found = RecipeLineText.groups(pattern, in: line), let whole = found[0], let low = found[1],
              let one = found[2], let other = found[3],
              RecipeUnit.normalized(one.lowercased(), languages: languages) == RecipeUnit.normalized(other.lowercased(), languages: languages)
        else { return line }
        return low + line.dropFirst(whole.count)
    }

    /// Teaspoons in one of each volume, and grams in one of each mass, for a sum of two. FROZEN.
    static let teaspoons: [RecipeUnit: Double] = [
        .teaspoon: 1, .tablespoon: 3, .fluidOunce: 6, .cup: 48, .milliliter: 1 / 4.92892, .liter: 1_000 / 4.92892
    ]
    static let grams: [RecipeUnit: Double] = [.milligram: 0.001, .gram: 1, .kilogram: 1_000, .ounce: 28.349523, .pound: 453.59237]

    /// "1 cup + 2 tbsp flour" is 1.125 cups and "1 lb 4 oz pork" 1.25 lb: two volumes or two masses with no food between them.
    static func summed(_ line: String, languages: InputLanguages) -> String {
        let units = unitPattern(languages: languages)
        // "¾ cup olive oil + 2 tablespoons": the second amount stands behind the food.
        let behind = "^(" + number + #"\s*"# + units + #"\.?)\s+(\p{L}[^\d+]*?)\s*(?:\+|\bplus)\s*("# + number + #"\s*"# + units + #")\.?$"#
        let moved = RecipeLineText.replacing(behind, in: line, with: "$1 + $3 $2")
        // Only amounts that add: "75 g sugar, plus 2 tbsp" stays as it is.
        if moved != line, let sum = sum(moved, units: units, languages: languages) { return sum }
        return lessened(line, units: units, languages: languages) ?? sum(line, units: units, languages: languages) ?? line
    }

    /// `line`, which opens on two amounts, with them as one; nil when they do not add.
    private static func sum(_ line: String, units: String, languages: InputLanguages) -> String? {
        let pattern = "^(" + number + #")\s*("# + units + #")\.?\s*(\+|plus|and|&)?\s*("# + number + #")\s*("# + units + #")\.?(?=[\s,])"#
        guard let found = RecipeLineText.groups(pattern, in: line), let whole = found[0],
              let first = found[1].flatMap(value), let second = found[4].flatMap(value),
              let one = found[2].flatMap({ RecipeUnit.normalized($0.lowercased(), languages: languages) }),
              let other = found[5].flatMap({ RecipeUnit.normalized($0.lowercased(), languages: languages) }),
              let total = total(first, one, second, other) else { return nil }
        let rest = String(line.dropFirst(whole.count))
        // "8 cups 2 l stock", with nothing between: the same amount in the other system, or said twice.
        let isSameAgain = isMetric(one) != isMetric(other) || (total - first) * 1.5 > first
        if found[3] == nil, isSameAgain {
            return "\(text(of: first)) \(one.rawValue) (\(text(of: second)) \(other.rawValue))" + rest
        }
        return "\(text(of: total)) \(one.rawValue)" + rest
    }

    /// "1 cup minus 2 tbsp flour", "1/2 cup, less 1 tbsp, sugar": what is left of the first amount; nil for any other.
    private static func lessened(_ line: String, units: String, languages: InputLanguages) -> String? {
        let pattern = "^(" + number + #")\s*("# + units + #")\.?\s*,?\s*\(?(?:minus|less|menos)\s+("# + number + #")\s*("# + units + #")\.?\s*\)?\s*,?(?=\s)"#
        guard let found = RecipeLineText.groups(pattern, in: line), let whole = found[0], let first = found[1].flatMap(value), let second = found[3].flatMap(value),
              let one = found[2].flatMap({ RecipeUnit.normalized($0.lowercased(), languages: languages) }), let other = found[4].flatMap({ RecipeUnit.normalized($0.lowercased(), languages: languages) }),
              let total = total(first, one, second, other), 2 * first - total > 0 else { return nil }
        return text(of: 2 * first - total) + " " + one.rawValue + line.dropFirst(whole.count)
    }

    /// Whether a unit is of the metric system.
    private static func isMetric(_ unit: RecipeUnit) -> Bool { [RecipeUnit.gram, .kilogram, .milligram, .milliliter, .liter].contains(unit) }

    /// Two amounts of one kind in the first one's unit; nil when they are not both volumes or both masses.
    private static func total(_ first: Double, _ one: RecipeUnit, _ second: Double, _ other: RecipeUnit) -> Double? {
        for table in [teaspoons, grams] {
            guard let a = table[one], let b = table[other], a > 0 else { continue }
            return first + second * b / a
        }
        return nil
    }

    /// The stated units as one alternation, longest first.
    static func unitPattern(languages: InputLanguages) -> String {
        RecipeLineText.kept("units " + languages.languages.map(\.rawValue).joined(separator: " ")) {
            "(?:" + RecipeUnit.spellings(languages: languages).filter { $0.value.dimension == .mass || $0.value.dimension == .volume }.keys
                .sorted { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
                .map { NSRegularExpression.escapedPattern(for: $0).replacingOccurrences(of: " ", with: #"\s+"#) }.joined(separator: "|") + ")"
        }
    }

    // MARK: - Numbers

    /// The value of digits as a line writes them ("1 1/2", "3/4", "2.5").
    static func value(_ text: String) -> Double? {
        let parts = text.split(separator: " ").map { part -> Double? in
            let halves = part.split(separator: "/").map { Double($0) }
            guard let first = halves.first ?? nil else { return nil }
            guard halves.count == 2 else { return halves.count == 1 ? first : nil }
            guard let bottom = halves[1], bottom > 0 else { return nil }
            return first / bottom
        }
        guard !parts.isEmpty, parts.count <= 2, parts.allSatisfy({ $0 != nil }) else { return nil }
        let total = parts.compactMap { $0 }.reduce(0, +)
        return total.isFinite && total > 0 ? total : nil
    }

    /// A number as the parser reads it back, to four places.
    static func text(of value: Double) -> String {
        let rounded = (value * 10_000).rounded() / 10_000
        guard rounded.isFinite, abs(rounded) < 1e9 else { return "0" }
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }
}
