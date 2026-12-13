// RecipeLineSeveral.swift
// AIProviders
//
// One written line that names several foods (2026-12-02): "1 tsp salt, 1/4 tsp celery seed", "2 tbsp
// butter + 1 tbsp oil", "1 tsp each salt, pepper and paprika", "Salt & pepper", "Herbs: dill and
// tarragon". Each food becomes an ingredient of its own, with the part of the line that is its own.
// Before, all but the first were lost or left in the first one's name.
//
// A list with no amounts is cut only when every piece is a food lists like that name (a seasoning, a herb,
// a topping), so preparation after a comma ("chicken, boneless and skinless") and real compounds ("mac and
// cheese", "half and half", "salt and vinegar chips") stay whole.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeLineSeveral` pins them.

import Foundation
import FernletDomainModel

/// Cuts a line that names several foods into each food's own share. See the file header.
nonisolated enum RecipeLineSeveral {
    /// Names that hold "and" or "or" and are one food.
    static let compounds: [String] = [
        "mac and cheese", "mac & cheese", "mac n cheese", "macaroni and cheese", "half and half", "half & half", "half-and-half", "salt and vinegar", "salt & vinegar", "sweet and sour",
        "sweet & sour", "oil and vinegar dressing", "black and white", "peanut butter and jelly", "cookies and cream", "cookies & cream", "pork and beans", "ham and cheese",
        "sour cream and onion", "sour cream & onion", "cheese and onion", "fish and chips", "beans and rice", "rice and beans", "surf and turf", "bread and butter pickles",
        "salt and pepper squid", "salt and pepper chips", "cream and sugar", "chicken and rice soup", "hot and sour", "lemon and pepper", "lemon & pepper", "garlic and herb", "garlic & herb",
        "tomato and basil", "cookie and cream", "red and white", "salt and pepper seasoning"
    ]
    /// The last word of a food that lists name with no amount.
    static let listHeads: Set<String> = [
        "salt", "pepper", "powder", "paprika", "cumin", "oregano", "basil", "thyme", "rosemary", "parsley", "cilantro", "coriander", "flakes", "cayenne", "seasoning", "herbs", "herb", "spices",
        "cinnamon", "nutmeg", "turmeric", "ginger", "garlic", "leaf", "leaves", "sage", "dill", "mint", "chives", "sugar", "oil", "butter", "juice", "lemon", "lime", "vinegar", "onion", "onions", "scallions",
        "scallion", "shallot", "shallots", "tomato", "tomatoes", "lettuce", "cucumber", "cucumbers", "avocado", "cotija", "parmesan", "feta", "mozzarella", "cream", "yogurt", "yoghurt", "rice", "pasta", "bread", "tortillas", "ketchup", "mayo",
        "mayonnaise", "mustard", "honey", "egg", "eggs", "milk", "flour", "spinach", "arugula", "rocket", "kale", "carrot", "carrots", "celery", "potato", "potatoes", "mushrooms", "peppers", "corn", "beans", "peas", "broccoli",
        "olives", "pickles", "capers", "jalapeno", "jalapenos", "bacon", "ham", "shrimp", "tofu", "nuts", "almonds", "walnuts", "seeds", "berries", "strawberries", "blueberries", "banana", "water", "stock",
        "broth", "chips", "croutons", "salsa", "sriracha", "hummus", "tahini", "wedges", "sprouts", "cabbage", "radish", "radishes", "zucchini", "cardamom", "cloves", "allspice", "masala", "marjoram", "tarragon", "zest", "chilli", "chili", "cheese",
        "sal", "pimienta", "ajo", "aceite", "oregano seco", "perejil", "comino"
    ]
    /// Seasonings a single amount may be stated for together ("1 tsp salt and pepper").
    static let pairedSeasonings: Set<String> = [
        "salt", "pepper", "sea salt", "kosher salt", "black pepper", "white pepper", "ground black pepper", "ground pepper", "garlic powder", "onion powder", "paprika", "cayenne", "oregano", "cumin", "chili powder"
    ]
    /// Cheeses one amount may be stated for together, half of each ("1/2 cup mozzarella and parmesan").
    static let pairedCheeses: Set<String> = [
        "mozzarella", "parmesan", "cheddar", "sharp cheddar", "gruyere", "gouda", "monterey jack", "colby", "provolone", "pecorino", "romano", "fontina", "pepper jack", "swiss", "asiago"
    ]
    /// Labels a line opens with before the foods they name. Any other label is a part's name.
    static let labels: Set<String> = [
        "herbs", "herb", "spices", "spice", "seasoning", "seasonings", "seasoned with", "optional", "aromatics", "veggies", "vegetables", "veg", "other", "also", "plus", "condiments", "hierbas", "especias"
    ]
    /// Those that name no part even beside others that do. FROZEN.
    static let neverParts: Set<String> = ["seasoned with", "optional", "other", "also", "plus"]
    /// Labels that are also parts' names: before amounts they head a part, before foods with none they only
    /// say what the foods are for.
    static let listLabels: Set<String> = [
        "topping", "toppings", "optional toppings", "topping ideas", "garnish", "garnishes", "to serve", "serve with", "for serving", "to garnish", "for garnish", "to top", "for topping", "to finish", "to decorate", "to build", "to assemble", "to plate", "add ins", "mix ins", "extras"
    ]
    /// "S&P": salt and pepper.
    static let saltAndPepper = #"^(?:s\s*[&+]\s*p|s\s*and\s*p|s/p|salt\s*/\s*pepper)\b\W*(?:to taste)?\W*$"#
    /// What stands between two foods with no amounts.
    static let listSeparator = #"\s*(?:,\s*(?:and\s+|&\s*)?|;|\s&\s?|\s\+\s?|\s+and\s+|\s+y\s+|\s+plus\s+)\s*"#
    /// What stands before the next amount on a line.
    static let amountSeparator = #"\s*(?:[,;|·•]|\s\+|\s&|\s/(?=\s)|\band\b|\bplus\b|\by\b)\s*(?:and\s+|&\s*)?(?=(?:about\s+|approx\.?\s+|~\s*)?(?:\d|\.\d|[¼½¾⅓⅔⅛⅜⅝⅞]|half\s+an?\b|an?\s+(?:cup|tbsp|tsp|tablespoon|teaspoon|pinch|dash|handful|drizzle|splash|clove|can|bunch)\b|(?:pinch|dash|handful|squeeze|drizzle|splash|juice|zest)\s+of\b))"#
    /// Words a piece cannot open with: it is a note on the food before it.
    static let noteOpeners: Set<String> = [
        "for", "to", "of", "divided", "more", "in", "at", "if", "or", "from", "per", "each", "total", "and", "with", "plus", "thick", "wide", "long", "inch", "inches", "cm", "mm", "%", "minutes", "mins", "hours", "x"
    ]
    /// Most pieces one line is cut into (R2).
    static let maxPieces = 80
    /// Most words in one piece of a list with no amounts.
    static let maxPieceWords = 4

    /// Each food's share of `line`, in order: `[line]` for a line that names one.
    static func shares(of line: String, languages: InputLanguages) -> [String] {
        // "/2 cup oil", ",5 l milk": a figure with a digit lost, or its comma, and no mark of a list.
        if RecipeLineText.has(#"^\s*[/,]\d"#, in: line) { return [line] }
        let text = line.trimmingCharacters(in: CharacterSet(charactersIn: ",;|/ ").union(.whitespaces))
        guard !text.isEmpty else { return [line] }
        if RecipeLineText.has(saltAndPepper, in: text) { return ["Salt", "Pepper"] }
        let folded = LanguagePack.folded(text)
        guard !compounds.contains(where: { folded.contains($0) }) else { return [text] }
        let body = withoutLabel(text)
        if body != text, let labelled = labelledFoods(body) { return labelled }
        if let citrus = juiceAndZest(body) { return citrus }
        if let served = RecipeServedFoods.shares(of: body) { return served }
        if let fried = friedShares(body) { return fried }
        if let each = eachShares(body, languages: languages) { return each }
        let pieces = amountPieces(body, languages: languages)
        return pieces.flatMap { piece in
            juiceAndZest(piece) ?? pairShares(piece, languages: languages) ?? tailShares(piece, languages: languages) ?? plainShares(piece) ?? [piece]
        }
    }

    /// A food and the fat it is fried in ("1 onion, fried in 3 tbsp butter", "2 onions, fried in butter"). FROZEN.
    static let friedIn = #"^(\S.*?[\p{L})]),?\s+\(?((?:(?:gently|lightly|slowly|deep|pan|shallow)[\s-]+)?(?:fried|saut[eé]ed|browned|softened|carameli[sz]ed))\s+in\s+(?:(?:a\s+(?:little|bit\s+of)|some|plenty\s+of)\s+)?((?:[\d½¼¾⅓⅔][^,()]*?\s|an?\s+(?:knob|splash|drizzle|glug)\s+of\s+)?(?:(?:extra|virgin|olive|vegetable|sunflower|rapeseed|canola|coconut|sesame|peanut|neutral|avocado|salted|unsalted|hot|melted)\s+){0,3}(?:butter|oil|ghee|lard|margarine|dripping))\)?(?:,?\s+(?:until|till)\b.*)?\W*$"#

    /// The food and its frying fat, each a food of its own (owner, 2026-12-13): the fat with the amount the line gives it, or
    /// none, to be filled in. Nil for any other line.
    private static func friedShares(_ line: String) -> [String]? {
        guard RecipeWebImporter.startsWithAmount(line), let found = RecipeLineText.groups(friedIn, in: line), let food = found[1], let how = found[2], let fat = found[3] else { return nil }
        return [food + ", " + how, fat + ", for frying"]
    }

    // MARK: - Labels

    /// The days a line's foods are for ("mon/tues: blueberries"). FROZEN.
    static let dayLabel = #"^(?:(?:mon|tues?|wed|thur?s?|fri|sat|sun)(?:day|nesday|rsday|urday)?|day\s*\d{1,2})(?:\s*(?:/|-|–|&|,|\+|and)\s*(?:(?:mon|tues?|wed|thur?s?|fri|sat|sun)(?:day|nesday|rsday|urday)?|\d{1,2}))*\s*:\s+(?=\S)"#

    /// `line` without a label before its foods ("Herbs: dill and tarragon").
    static func withoutLabel(_ written: String) -> String {
        let line = RecipeLineText.replacing(dayLabel, in: written, with: "")
        guard let found = RecipeLineText.groups(#"^([\p{L} ]{2,24}?)(?:\s*:|\s[-–—](?=\s))\s*(\S.*)$"#, in: line), let label = found[1], let rest = found[2],
              labels.contains(LanguagePack.folded(label)) || (listLabels.contains(LanguagePack.folded(label)) && !RecipeWebImporter.startsWithAmount(rest)) else { return line }
        return rest
    }

    /// The foods behind a label, however they are worded ("Toppings: sour cream, cheddar, fritos"): a label
    /// says that each piece is one. Nil when they state amounts or are a sentence.
    private static func labelledFoods(_ body: String) -> [String]? {
        let bare = RecipeLineText.replacing(#"\s*\([^()]*\)"#, in: body, with: "")
        guard !bare.contains(where: { $0.isNumber || "!?:".contains($0) }), !RecipeLineText.has(#"\.\s+\p{L}"#, in: bare) else { return nil }
        let pieces = list(RecipeLineText.withoutTrailingMarks(bare))
        guard pieces.count >= 2, pieces.count <= maxPieces, pieces.allSatisfy({ PastedRecipeReader.wordCount($0) <= maxPieceWords }) else { return nil }
        return pieces
    }

    /// A label that says what foods with an amount are for ("To assemble: 4 buns"). FROZEN.
    static let servedLabel = #"^to\s+(?:serve|assemble|garnish|finish|top|decorate|fill|coat|glaze|frost|ice)$"#

    /// A part's name and the first of its list on one line ("Sauce: 3 tbsp mayo"), as two lines; nil for any
    /// other. A food before its amount ("Soy sauce: 3 tbsp") names no part. A label in lower case, or with a dash behind it
    /// ("sauce: 1/2 cup mayo, 2 tbsp ketchup", "The fish — 1 lb sea bass"), is one by a word parts are named by, by two
    /// foods or more behind it, or beside another such line (`isStyle`).
    static func labelApart(_ line: String, languages: InputLanguages, isStyle: Bool = false) -> [String]? {
        // "toppings: berries, maple syrup" beside "dry: 2 cups flour, …": a part of foods with no amount.
        if isStyle, let found = RecipeLineText.groups(partLabel, in: line, caseless: false), let label = found[1], let rest = found[3],
           listLabels.contains(LanguagePack.folded(label)), !rest.contains(where: \.isNumber) { return [label + ":"] + (labelledFoods(rest) ?? [rest]) }
        guard let found = RecipeLineText.groups(partLabel, in: line, caseless: false), let label = found[1], let mark = found[2], let rest = found[3],
              RecipeWebImporter.startsWithAmount(rest) || RecipeLineText.has(juiceFirst, in: rest) || (isStyle && RecipeLineText.has(byEye, in: rest)), !labels.contains(LanguagePack.folded(label)) || (isStyle && !neverParts.contains(LanguagePack.folded(label))),
              PastedRecipeReader.servingsCount(in: LanguagePack.folded(line)) == nil, !RecipeLineText.has(score, in: rest), !isPlanTitle(label, rest: rest),
              holdsFood(rest, languages: languages), !isAmountAlone(rest, languages: languages) else { return nil }
        let named = LanguagePack.folded(label).trimmingCharacters(in: .whitespaces)
        guard !PastedRecipeReader.servingWords.contains(named), !RecipeTimesCard.isLabel(named), !RecipeLineNoise.isMacros(line), !RecipeLineKind.isInstruction(named), !named.hasPrefix("to ") || RecipeLineText.has(servedLabel, in: named), named != "optional", !RecipeLineText.has(otherAmounts, in: named), !(named.hasPrefix("to ") && tellsCook(rest)) else { return nil }
        let words = rest.split(separator: " ").prefix(2).map(String.init)
        // "2 c cabbage": cups, where "180 C" is a heat.
        let isCups = words.last.map { RecipePostCaption.bare($0) == "c" } ?? false && RecipeLineAmounts.value(RecipeWebImporter.foldingVulgarFractions(words[0])).map { $0 <= mostCups } ?? false
        guard let second = words.last, isCups || RecipeLineText.has(juiceFirst, in: rest) || !RecipePostCaption.notAmountFollowers.contains(RecipePostCaption.bare(second)) else { return nil }
        if mark == ":", label.first?.isUppercase ?? false { return [label + mark, rest] }
        guard isStyle || RecipeBareHeadings.isPartName(label) || named.hasPrefix("the ") || lists(rest, languages: languages),
              !RecipeLineKind.opensStep(String(named.prefix { $0.isLetter })), RecipeSectionHeadings.reading(of: label + ":") == nil else { return nil }
        return [label + ":", rest]
    }

    /// Most cups of one food.
    private static let mostCups = 20.0

    /// What a sentence does with its first food, behind an amount ("2 tbsp of sauce in each bowl"). FROZEN.
    static let placed = #"\s(?:in|into|on|onto|over)\s+(?:each|every|the|a|your)\s"#

    /// Whether what stands behind "To finish:" is told to the cook and lists nothing: its first sentence says where its food
    /// goes, or goes on with a step's verb ("2 tbsp of the sauce in each bowl, ladle in the broth …").
    private static func tellsCook(_ rest: String) -> Bool {
        let sentence = RecipeMethodSteps.sentences(rest).first ?? rest
        guard PastedRecipeReader.wordCount(sentence) >= fewestToldWords else { return false }
        if RecipeLineText.has(placed, in: sentence) { return true }
        let words = LanguagePack.folded(sentence).replacingOccurrences(of: ",", with: " , ").split(separator: " ").prefix(RecipePostCaption.maxTokens).map(String.init)
        return zip(words, words.dropFirst()).contains { [",", "and", "then"].contains($0) && RecipeLineKind.opensStep($1) && !RecipeLineKind.foodVerbs.contains($1) }
    }
    /// Fewest words of a sentence told behind a label.
    private static let fewestToldWords = 6

    /// A label over the same foods in another amount ("per jar: 1/2 c oats"), which is no part. FROZEN.
    static let otherAmounts = #"^(?:per|each|for\s+(?:one|1|two|2)|half|double|single|(?:smaller|bigger|small|big|large)\s+batch|total|por)\b"#
    /// A score out of five, ten or a hundred ("7/10. Great for two"), which is no amount. FROZEN.
    static let score = #"^\d{1,3}(?:[.,]\d)?\s?/\s?(?:5|10|100)\b(?!\s*(?:cups?|c\b|tbsps?|tsps?|tablespoons?|teaspoons?|oz|lbs?|g|kg|ml|l)\b)"#
    /// What a plan of meals is headed by, and what it counts ("Sunday meal prep: 5 dinners for the week"). FROZEN.
    static let planWords = #"\b(?:prep|plan|planning|menu|week|weekly|weekday)\b"#
    static let mealCounts = #"^\d+\s+(?:dinners?|lunch(?:es)?|breakfasts?|meals?|suppers?|boxes|containers|portions|days|nights|weeks|recipes|ideas|dishes|plates)\b"#

    /// Whether a label and what it lists are a plan of meals, which is no part: what it counts are meals, or a plan
    /// names no measured food.
    private static func isPlanTitle(_ label: String, rest: String) -> Bool {
        RecipeLineText.has(mealCounts, in: rest) || (RecipeLineText.has(planWords, in: label) && !RecipeLineText.has(RecipeLineNoise.measured, in: rest))
    }

    /// An amount and the comma behind it ("2 lbs, sliced thin"). FROZEN.
    static let amountAlone = #"^[\d½¼¾⅓⅔⅛][\d½¼¾⅓⅔⅛./ –-]*(?:(\p{L}+)\.?)?\s*,"#

    /// Whether what stands behind a label is an amount of the label itself ("Chicken: 2 lbs, sliced thin").
    private static func isAmountAlone(_ rest: String, languages: InputLanguages) -> Bool {
        guard let found = RecipeLineText.groups(amountAlone, in: rest) else { return false }
        return found[1].map { RecipeLineAmounts.isUnit($0, languages: languages) } ?? true
    }

    /// The juice or zest of a counted fruit behind a label ("Drizzle: juice of 1 lemon and 85 g sugar"). FROZEN.
    static let juiceFirst = #"^(?:the\s+)?(?:juice|zest)\s+(?:of\s+)?[\d½¼¾]"#
    /// An amount by eye behind a label ("a handful of cilantro"). FROZEN.
    static let byEye = #"^an?\s+(?:(?:big|small|good|large|generous)\s+)?(?:handful|fistful|pinch|bunch|splash|drizzle|squeeze|knob|glug)\s+of\b"#
    /// A part's name, its mark and its list on one line. FROZEN.
    static let partLabel = #"^(\p{L}[\p{L} '’&]{1,30}?)\s*(:|\s[-–—~=])\s*(\S.*)$"#

    /// Whether what stands behind a label is two measured foods or more.
    private static func lists(_ rest: String, languages: InputLanguages) -> Bool {
        amountPieces(String(rest.prefix(RecipeLineText.maxLineCharacters)), languages: languages).filter { holdsFood($0, languages: languages) }.count >= 2
    }

    /// Fewest labelled lines of one food each that are a text's style.
    static let fewestLabels = 3

    /// Whether two lines or more of a text open on a label and an amount of a food, whatever its case or its mark, and one
    /// of them lists several; or three of one food each ("Grain - 2 cups rice") and none an amount alone ("Flour - 2 cups").
    static func labelsAreStyle(_ lines: [String], languages: InputLanguages) -> Bool {
        var labelled = 0
        var isList = false
        var alone = 0
        for line in lines where !RecipeLineText.isNote(line) && line.contains(where: { ":-–—~=".contains($0) }) && line.contains(where: \.isNumber) {
            let bare = RecipeLineText.withoutBullet(line)
            guard let apart = labelApart(bare, languages: languages, isStyle: true), !labels.contains(LanguagePack.folded(apart[0]).filter { $0 != ":" }) else {
                // One is enough, and each costs a reading of the line.
                if alone == 0, let rest = RecipeLineText.groups(partLabel, in: bare, caseless: false)?[3], RecipeWebImporter.startsWithAmount(rest),
                   isAmountAlone(rest, languages: languages) || !holdsFood(rest, languages: languages) { alone += 1 }
                continue
            }
            labelled += 1
            isList = isList || lists(apart[1], languages: languages)
            if labelled >= 2, isList { return true }
        }
        return labelled >= fewestLabels && alone == 0
    }

    // MARK: - Amounts

    /// `line` cut before each amount that has a food of its own behind it, when what stands before it has
    /// one too. Never inside brackets, and never at a note ("3 eggs, 2 beaten").
    static func amountPieces(_ line: String, languages: InputLanguages) -> [String] {
        let marks = RecipeLineText.ranges(of: amountSeparator, in: line, caseless: true, limit: maxPieces)
        var pieces: [String] = []
        var start = line.startIndex
        for (index, range) in marks.enumerated() {
            guard range.lowerBound > start, !isInBrackets(line, at: range.lowerBound) else { continue }
            let left = String(line[start..<range.lowerBound])
            // A mark inside a bracket cuts nothing ("220g (1 cup + 1 tbsp) sugar").
            let nextCut = marks.dropFirst(index + 1).first { !isInBrackets(line, at: $0.lowerBound) }?.lowerBound ?? line.endIndex
            // "plus 1/3 cup for rolling", "2 eggs / 2 huevos" aside: what is behind the mark must be a food of its own.
            let right = String(line[range.upperBound..<nextCut])
            guard !RecipeTwoAmounts.isWeightBehind(right, mark: line[range]), !isPeel(right), !RecipeLineText.has(onlyColours, in: right), !isForPurpose(String(line[range.lowerBound...].prefix(mostPurposeCharacters))), !isTheSame(left, right, mark: line[range]), !RecipeLineText.has(#"\b(?:minus|less|menos|de|di|da|per|every)\W*$"#, in: left), !RecipeLineText.has(cutSize, in: right), holdsFood(left, languages: languages), holdsFood(right, languages: languages) else { continue }
            pieces.append(sharingHead(left, with: String(line[range.upperBound..<nextCut]), languages: languages))
            start = range.upperBound
        }
        let last = String(line[start...])
        pieces.append(namingEgg(last, after: pieces.last))
        return pieces.map { $0.trimmingCharacters(in: pieceMarks) }.filter { !$0.isEmpty }
    }

    /// What a piece is trimmed of, made once.
    static let pieceMarks = CharacterSet(charactersIn: ",;|/+& ").union(.whitespaces)
    static let listMarks = CharacterSet(charactersIn: ",;.&+–- ").union(.whitespaces)

    /// A size food is cut to, behind its food ("1\" dice", "1/2 inch pieces", "2 cm cubes"), which is no amount. FROZEN.
    static let cutSize = #"^\s*(?:about\s+)?[\d./½¼¾-]+\s?(?:"|”|''|in\.?|inch(?:es)?|cm|mm)(?=[\s,).]|$)"#

    /// Words before the purpose of an amount, and the ones that open it ("plus 1 tbsp more for brushing", "+ a pinch to
    /// finish"). FROZEN.
    static let purposeLeads: Set<String> = ["and", "plus", "y", "mas", "more", "extra", "additional", "another", "a", "an", "about", "un", "una"]
    static let purposeWords: Set<String> = ["for", "to", "para"]
    /// Most characters of a line looked at for one.
    private static let mostPurposeCharacters = 80

    /// Whether an amount in a line is more of the food before it, named after what it is for: an amount and no food before
    /// "for" or "to".
    static func isForPurpose(_ behind: String) -> Bool {
        var sawAmount = false
        // R2: a few words at most.
        for token in behind.prefix(mostPurposeCharacters).split(whereSeparator: \.isWhitespace).prefix(8) {
            let word = LanguagePack.folded(String(token)).trimmingCharacters(in: RecipePostCaption.marks)
            if word.isEmpty || purposeLeads.contains(word) { continue }
            if word.first?.isNumber ?? false { sawAmount = true; continue }
            if purposeWords.contains(word) { return sawAmount }
            guard RecipeUnit.englishSpellings[word] != nil || SubjectiveMeasure.words[word] != nil || RecipeLineAmounts.spellings[word] != nil else { return false }
            sawAmount = true
        }
        return false
    }

    /// Whether an amount is of the fruit before it ("1 orange, 2 strips of peel").
    private static func isPeel(_ right: String) -> Bool {
        RecipeLineText.has(#"^\s*(?:\d[\d\s./½¼¾]*|[½¼¾])\s*(?:(?:wide|long|thin|large)\s+)?(?:strips?|pieces?|tsps?|tbsps?|teaspoons?|tablespoons?)\s+(?:of\s+)?(?:its\s+|the\s+)?(?:grated\s+)?(?:peel|zest|rind|skin)\W*$"#, in: right)
    }

    /// Whether two amounts with a stroke between them are of one food, by its own words ("500 g flour / 4 cups flour").
    private static func isTheSame(_ left: String, _ right: String, mark: Substring) -> Bool {
        guard mark.contains("/") else { return false }
        let words = [left, right].map { RecipePartLinker.contentWords($0).filter { !$0.contains(where: \.isNumber) && RecipeUnit.englishSpellings[$0] == nil } }
        return !words[0].isEmpty && words[0].last == words[1].last
    }

    /// Whether `piece` states an amount and then a food that is more than a note.
    static func holdsFood(_ piece: String, languages: InputLanguages) -> Bool {
        let text = piece.trimmingCharacters(in: .whitespaces)
        let parsed = RecipeWebImporter.parseIngredientLine(text, languages: languages)
            ?? SubjectiveMeasure.reading(of: text).flatMap { RecipeWebImporter.byEyeLine($0, languages: languages) }
        guard let name = parsed?.name, !RecipeLineNoise.isTime(text), !RecipeLineNoise.isMacros(text) else { return false }
        let words = LanguagePack.folded(name).split { !$0.isLetter && $0 != "%" }.map(String.init)
        guard let first = words.first, !noteOpeners.contains(first), !(words.count == 1 && RecipeTwoAmounts.namesNoFood(first)) else { return false }
        // "1/2 tsp cloves", "4 whole cloves": the spice, where no garlic is meant.
        let isSpice = parsed?.unitReading == .stated || words.contains("whole") || text.lowercased().contains("whole clove")
        return words.contains { !RecipeLineFoods.preparation.contains($0) && !RecipeLineFoods.joins.contains($0) && $0.count > 1 && !isUnitWord($0, languages: languages) && (!countsGarlic.contains($0) || isSpice) }
    }

    /// "Garlic: 4 cloves": what the food before it is counted by.
    static let countsGarlic: Set<String> = ["clove", "cloves"]

    /// Whether a word of a name is only a unit: "1 cup" names no food. A clove is also a spice, and a head or a
    /// bar what many foods are called.
    static func isUnitWord(_ word: String, languages: InputLanguages) -> Bool {
        RecipeUnit.spellings(languages: languages)[word] != nil || RecipeLineAmounts.spellings[word] != nil
    }

    private static func isInBrackets(_ line: String, at index: String.Index) -> Bool {
        var depth = 0
        for character in line[line.startIndex..<index] {
            if character == "(" || character == "[" { depth += 1 }
            if character == ")" || character == "]" { depth = max(0, depth - 1) }
        }
        return depth > 0
    }

    /// A count of the food before by its colours ("2 bell peppers, 1 red 1 green"). FROZEN.
    static let onlyColours = #"^\s*\d{1,2}\s+(?:red|green|yellow|orange|white|brown)(?:\W+(?:and\s+)?\d{1,2}\s+(?:red|green|yellow|orange|white|brown))+(?:\W+\p{L}+){0,2}\W*$"#
    /// Colours a food is named by beside another's ("1 red and 1 green bell pepper").
    static let colours: Set<String> = ["red", "green", "yellow", "orange", "white", "brown", "black", "purple"]

    /// `left` with the noun `right` ends with, when `left` names only a colour.
    private static func sharingHead(_ left: String, with right: String, languages: InputLanguages) -> String {
        guard let own = RecipeWebImporter.parseIngredientLine(left, languages: languages)?.name, colours.contains(LanguagePack.folded(own)),
              let other = RecipeWebImporter.parseIngredientLine(right, languages: languages)?.name,
              // "1 red and 1 green bell pepper": the other names a colour too. "1 orange, 1 lemon" is two fruits.
              let hue = other.split(separator: " ").first, colours.contains(LanguagePack.folded(String(hue))) else { return left }
        let shared = other.split(separator: " ").drop { colours.contains(LanguagePack.folded(String($0))) }.joined(separator: " ")
        return shared.isEmpty ? left : left.trimmingCharacters(in: .whitespaces) + " " + shared
    }

    /// "1 yolk" after an egg is an egg's yolk.
    private static func namingEgg(_ piece: String, after previous: String?) -> String {
        guard let previous, RecipeLineText.has(#"\begg"#, in: previous) else { return piece }
        return RecipeLineText.replacing(#"^(\s*\S+\s+(?:large\s+)?)(yolks?|whites?)\s*$"#, in: piece, with: "$1egg $2")
    }

    // MARK: - One amount for several

    /// An amount at the start of a line: digits and a unit, or a measure by eye.
    static let leadingAmount = #"^((?:(?:\d+\s+)?\d+/\d+|\d+(?:\.\d+)?|[\d\s]*[¼½¾⅓⅔⅛]|an?|one|two|half\s+an?)\s*(?:\p{L}+\.?)?)"#

    /// "1 tsp each salt, pepper and paprika", "1 tbsp each of soy sauce & honey", "salt and pepper, 1 tsp each".
    static func eachShares(_ line: String, languages: InputLanguages) -> [String]? {
        if let found = RecipeLineText.groups(leadingAmount + #"\s+each(?:\s+of)?\s*:?\s+(.+)$"#, in: line), let amount = found[1], let rest = found[2] {
            let foods = list(rest)
            guard foods.count >= 2, foods.allSatisfy({ PastedRecipeReader.wordCount($0) <= maxPieceWords + 1 }) else { return nil }
            // "1 tsp each chili powder, cumin, 1/2 tsp salt": the last has its own.
            return foods.map { RecipeWebImporter.startsWithAmount($0) ? $0 : amount + " " + $0 }
        }
        guard let found = RecipeLineText.groups(#"^(\D{3,80}?)\s*[,:–-]?\s+((?:\d+/\d+|\d+(?:\.\d+)?|[¼½¾⅓⅔⅛])\s*\p{L}+)\s+each\W*$"#, in: line),
              let rest = found[1], let amount = found[2] else { return nil }
        let foods = list(rest)
        guard foods.count >= 2, foods.allSatisfy(isListed) else { return nil }
        return foods.map { amount + " " + $0 }
    }

    /// "1 tsp salt and pepper", "a pinch of salt & pepper": the same amount of each. Two cheeses share one
    /// amount, half each.
    static func pairShares(_ line: String, languages: InputLanguages) -> [String]? {
        if let found = RecipeLineText.groups(leadingAmount + #"(\s+of)?\s+(\p{L}[\p{L} ,&-]*)$"#, in: line), let amount = found[1], let rest = found[3] {
            let foods = list(rest)
            let cleaned = foods.map { LanguagePack.folded(RecipeLineFoods.reading($0, languages: languages).name) }
            // "1 tsp paprika, black pepper to taste": the second has no amount.
            if foods.count == 2, cleaned.allSatisfy({ pairedSeasonings.contains($0) }), RecipeLineText.has(tail, in: foods[1]) { return [amount + (found[2] ?? "") + " " + foods[0], foods[1]] }
            if foods.count == 2, cleaned.allSatisfy({ pairedSeasonings.contains($0) }) || (cleaned.allSatisfy { RecipeLineFoods.herbs.contains($0) } && countsHerbs(amount)) { return foods.map { amount + (found[2] ?? "") + " " + $0 } }
            guard foods.count == 2, cleaned.allSatisfy({ pairedCheeses.contains($0) || pairedCheeses.contains($0.replacingOccurrences(of: " cheese", with: "")) }),
                  let parsed = RecipeWebImporter.parseIngredientLine(line, languages: languages), parsed.unitReading == .stated else { return nil }
            return foods.map { RecipeLineAmounts.text(of: parsed.quantity / 2) + " " + parsed.unit + " " + $0 }
        }
        guard let byEye = SubjectiveMeasure.reading(of: line, inList: true) else { return nil }
        let foods = list(byEye.food)
        guard foods.count == 2, foods.allSatisfy({ pairedSeasonings.contains(LanguagePack.folded(RecipeLineFoods.reading($0, languages: languages).name)) }),
              let range = line.range(of: byEye.food) else { return nil }
        return foods.map { String(line[line.startIndex..<range.lowerBound]) + $0 }
    }

    /// Whether an amount counts sprigs, leaves or bunches ("3 sprigs sage and tarragon").
    private static func countsHerbs(_ amount: String) -> Bool {
        RecipeLineText.has(#"\b(?:sprigs?|bunch(?:es)?|handfuls?|leaves|stalks?)$"#, in: amount)
    }

    /// "zest and juice of 1 lemon", "1 lemon, zested and juiced": both, of the same fruit.
    static func juiceAndZest(_ line: String) -> [String]? {
        if let found = RecipeLineText.groups(#"^(?:juice|zest)\s+(?:and|&|\+)\s+(?:juice|zest)\s+(?:(?:of|from)\s+|(?=[\d½¼¾]))(.+)$"#, in: line), let rest = found[1] {
            return ["zest of " + rest, "juice of " + rest]
        }
        guard let found = RecipeLineText.groups("^(.+?" + RecipeLineMeasures.citrus + #")\s*[,(]\s*(?:zested|juiced|zest|juice)\s+(?:and|&|\+)\s+(?:zested|juiced|zest|juice)\)?\W*$"#, in: line),
              let fruit = found[1] else { return nil }
        return [fruit + ", zested", fruit + ", juiced"]
    }

    // MARK: - Lists with no amounts

    /// "4 cups veggie broth, salt, pepper, lemon juice": the unamounted seasonings behind an ingredient.
    static func tailShares(_ line: String, languages: InputLanguages) -> [String]? {
        guard RecipeWebImporter.startsWithAmount(line), let comma = commaOutsideBrackets(line) else { return nil }
        let first = String(line[line.startIndex..<comma])
        if let served = servedShares(first, rest: String(line[line.index(after: comma)...]), languages: languages) { return served }
        if let last = purposeShare(first, rest: String(line[line.index(after: comma)...]), languages: languages) { return last }
        let rest = list(String(line[line.index(after: comma)...]))
        guard rest.count >= 2 || (rest.count == 1 && RecipeLineText.has(#"^\s*(?:salt|pepper)\W*$"#, in: rest[0])), rest.allSatisfy(isListed),
              RecipeWebImporter.parseIngredientLine(first, languages: languages) != nil,
              !RecipeWebImporter.holdsOnlyDescriptors(first) else { return nil }
        return [first] + rest
    }

    /// What a last food with no amount is for ("…, icing sugar for dusting"). FROZEN.
    static let lastPurpose = #"^\s*\p{L}[\p{L} '’-]{2,30}\s+(?:for\s+(?:dusting|sprinkling|greasing|garnish|decorating|brushing|rolling)|to\s+(?:dust|sprinkle|garnish|decorate))\W*$"#
    /// Words that piece opens with when it is more of the food before it. FROZEN.
    static let moreWords: Set<String> = ["more", "extra", "plus", "some", "additional", "another", "divided", "cut", "torn", "toasted", "warmed", "melted"]

    /// "4 tbsp jam, icing sugar for dusting": the measured food, and the one that goes over it.
    private static func purposeShare(_ first: String, rest: String, languages: InputLanguages) -> [String]? {
        guard !rest.contains(","), RecipeLineText.has(lastPurpose, in: rest), holdsFood(first, languages: languages) else { return nil }
        let words = LanguagePack.folded(rest).split { !$0.isLetter }.map(String.init)
        guard let lead = words.first, !noteOpeners.contains(lead), !moreWords.contains(lead),
              !RecipeLineKind.cookingVerbs.contains(lead), !RecipeLineFoods.preparation.contains(lead), !RecipeLineFoods.adverbs.contains(lead) else { return nil }
        return [first, rest.trimmingCharacters(in: .whitespaces)]
    }

    /// "300 ml cream, peaches, mint for top": foods that go on the dish, each with no amount but the first; nil where a piece
    /// says what is done with the food before it ("2 buns, split, to serve").
    private static func servedShares(_ first: String, rest: String, languages: InputLanguages) -> [String]? {
        guard let tail = RecipeLineText.range(of: #"\s+(?:"# + RecipeMethodSteps.servedLast + ")", in: rest) else { return nil }
        let pieces = list(String(rest[..<tail.lowerBound]))
        guard pieces.count >= 2, rest[..<tail.lowerBound].last != ",", holdsFood(first, languages: languages), pieces.allSatisfy(isPlainName) else { return nil }
        return [first] + pieces
    }

    /// Whether a piece is a name in a word or three: no figure or mark, no preparation, and nothing a note opens with.
    private static func isPlainName(_ piece: String) -> Bool {
        let words = LanguagePack.folded(piece).split(separator: " ").map(String.init)
        guard let lead = words.first, words.count < maxPieceWords, piece.allSatisfy({ $0.isLetter || " -'’".contains($0) }), !noteOpeners.contains(lead), !RecipeLineKind.cookingVerbs.contains(lead) else { return false }
        return !words.contains { RecipeLineFoods.preparation.contains($0) || RecipeLineFoods.adverbs.contains($0) }
    }

    private static func commaOutsideBrackets(_ line: String) -> String.Index? {
        line.indices.first { line[$0] == "," && !isInBrackets(line, at: $0) }
    }

    /// What says a food is used as one likes. FROZEN.
    static let tail = #"(?:\s?,)?\s(?:to taste|for serving|to serve|for garnish|to garnish|as needed|al gusto)\W*+$"#

    /// "Salt, pepper, dried Greek herbs", "garlic powder + onion powder": every piece a food lists name.
    /// An aside in brackets stays with the last piece.
    static func plainShares(_ line: String) -> [String]? {
        guard !RecipeLineText.isProse(line), !RecipeWebImporter.startsWithAmount(line), SubjectiveMeasure.reading(of: line) == nil, !line.hasSuffix(":") else { return nil }
        let aside = RecipeLineText.range(of: #"\s*\([^()]*\)\s*$"#, in: line, caseless: false)
        let body = aside.map { String(line[line.startIndex..<$0.lowerBound]) } ?? line
        let tailless = RecipeLineText.replacing(tail, in: body, with: "")
        var pieces = list(RecipeLineText.replacing(#"\bs\s?[&+]\s?p\b"#, in: tailless, with: "salt, pepper"))
        guard pieces.count >= 2, pieces.count <= maxPieces, isList(pieces), !isPair(body, pieces) else { return nil }
        // "Cheese, parmesan" is one food by its class.
        let first = LanguagePack.folded(pieces[0])
        guard !(pieces.count == 2 && ["cheese", "oil", "peppers", "beans", "pasta", "rice", "bread", "nuts", "onion"].contains(first) && line.contains(",")) else { return nil }
        if let aside { pieces[pieces.count - 1] += " " + line[aside].trimmingCharacters(in: .whitespaces) }
        return pieces
    }

    /// Whether a line pairs two foods with a plus ("Banana + peanut butter"), which is one way to have it and no list: not two
    /// seasonings.
    private static func isPair(_ line: String, _ pieces: [String]) -> Bool {
        pieces.count == 2 && line.contains(" + ") && !line.contains(",") && !RecipeLineText.has(#"\s(?:(?:to|for)\s\p{L}+|as needed|al gusto)\W*$"#, in: line) && !pieces.allSatisfy { piece in
            let name = LanguagePack.folded(piece)
            return pairedSeasonings.contains(name) || ["salt", "pepper", "powder", "cumin", "paprika", "oregano", "cinnamon", "herbs", "spices", "flakes", "seasoning"].contains(name.split(separator: " ").last.map(String.init) ?? "")
        }
    }

    /// `text` cut at its list marks, brackets kept whole.
    static func list(_ text: String) -> [String] {
        let marked = RecipeLineText.replacing(listSeparator, in: text, with: "\u{1E}")
        return marked.split(separator: "\u{1E}").map { $0.trimmingCharacters(in: listMarks) }
            .filter { !$0.isEmpty }
    }

    /// Whether `piece` is a short food of the kind lists name with no amount.
    /// Fewest listed pieces beside which one of a word or two is listed too ("Lettuce, mint, perilla, Thai basil and coriander").
    static let fewestBesideOne = 3
    /// Fewest beside a plain name.
    static let fewestBesideName = 2
    /// Words that say how the food before is bought or left ("skin on", "bone in"). FROZEN.
    static let stateWords = #"\b(?:on|off|in|out|free|only|less|optional|any|all|fresh|frozen|dry|ripe|raw|warm|cold|hot$|soft|large|small|medium|thin|thick|fine|whole|kind|type|brand)\b"#

    /// Whether pieces are a list of foods: every one listed, or all but one short one among three or more.
    private static func isList(_ pieces: [String]) -> Bool {
        let unlisted = pieces.filter { !isListed($0) }
        guard let other = unlisted.first else { return true }
        // "salt, pepper, hot sauce", "mint, perilla, coriander": beside two, only a plain name.
        let isBesideEnough = pieces.count - 1 >= fewestBesideOne || (pieces.count - 1 == fewestBesideName && isPlainName(other) && !RecipeLineText.has(stateWords, in: other))
        return unlisted.count == 1 && isBesideEnough && PastedRecipeReader.wordCount(other) <= 2 && !other.contains(where: { $0.isNumber || ":.!?()".contains($0) })
            && !RecipeLineKind.opensStep(LanguagePack.folded(String(other.prefix { $0.isLetter }))) && !RecipeLineNoise.isRequest(other)
    }

    static func isListed(_ piece: String) -> Bool {
        guard PastedRecipeReader.wordCount(piece) <= maxPieceWords, !piece.contains(where: { $0.isNumber || ":.!?()".contains($0) }) else { return false }
        let name = RecipeLineFoods.reading(piece, languages: .englishOnly).name
        guard let last = LanguagePack.folded(name).split(separator: " ").last.map(String.init), !RecipeLineFoods.preparation.contains(last) else { return false }
        let lead = LanguagePack.folded(piece).split(separator: " ").first.map(String.init) ?? ""
        return listHeads.contains(last) && !noteOpeners.contains(lead) && !RecipeLineKind.cookingVerbs.contains(lead)
    }
}
