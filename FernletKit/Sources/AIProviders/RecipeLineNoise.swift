// RecipeLineNoise.swift
// AIProviders
//
// What a post says around its recipe (2026-12-02): the macros of a serving, a time or an oven heat on a
// line of its own, a request to follow or save, a credit, tags. None of it is an ingredient, a step or a
// part. Before, "48g Protein" was an ingredient and "MACROS FOR THE FULL TRAY:" a part of the dish.
//
// Conservative on purpose: "30g protein powder", "200g fat free yogurt" and "2 carb balance tortillas"
// are foods, because a line is only macros when every word of it is a macro's.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeLineNoise` pins them.

import Foundation
import FernletDomainModel

/// Tells what is not part of a recipe. See the file header.
nonisolated enum RecipeLineNoise {
    // MARK: - Macros

    /// Words that name a macro or an energy.
    static let macroWords: Set<String> = [
        "protein", "proteins", "protien", "carb", "carbs", "carbohydrate", "carbohydrates", "fat", "fats", "fibre", "fiber", "kcal", "kcals",
        "cal", "cals", "calorie", "calories", "kj", "proteinas", "proteina", "carbohidratos", "grasa", "grasas", "calorias"
    ]
    /// Words a macros line holds besides.
    static let macroCompanions: Set<String> = [
        "p", "c", "f", "g", "macro", "macros", "nutrition", "nutritional", "info", "information", "facts", "value", "values",
        "energy", "sodium", "sugar", "sugars", "net", "sat", "saturated", "total", "per", "serve", "serving", "servings", "each", "approx",
        "approximately", "about", "around", "only", "just", "estimated", "whole", "entire", "recipe", "dish", "batch", "portion",
        "portions", "the", "for", "in", "of", "and", "a", "with", "meal", "breakfast", "lunch", "dinner", "prep", "makes", "serves", "bowl", "wrap", "bar", "slice", "cookie",
        "bagel", "piece", "muffin", "pancake", "plate", "half", "thing", "if", "you", "make", "split", "roughly", "is", "high", "low", "x", "kcal/serving"
    ]
    /// A number with a macro's mark glued on ("84gC", "45P", "12gF", "114g", "460kcal", "20%").
    static let gluedMacro = #"^\d[\d.,]*(?:g|mg|kcal|kcals|cals?|kj|%)?(?:p|c|f|protein|carbs?|fats?|fib(?:re|er))?$"#
    /// The same, when the glued mark itself names a macro.
    static let namedGluedMacro = #"^\d[\d.,]*(?:(?:g|mg)?(?:p|c|f|protein|carbs?|fats?)|kcals?|cals?|kj)$"#
    /// Most words in a macros line (R2).
    static let maxMacroWords = 40

    /// The words of `line` the macros test reads, folded, marks and emoji gone.
    private static func macroTokens(_ line: String) -> [String] {
        LanguagePack.folded(RecipeLineText.withoutEmoji(line))
            .split { " |/,•·:;()[]+&~=*–—-".contains($0) }.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".!")) }
            .filter { !$0.isEmpty }.prefix(maxMacroWords).map { String($0) }
    }

    /// Whether `line` states nutrition and nothing else: "48g Protein", "540 Calories", "61gC | 14gF | 48gP",
    /// "Calories per bowl – 412 kcal", "450 calories per serving".
    static func isMacros(_ line: String) -> Bool {
        let tokens = macroTokens(line)
        guard tokens.count >= 2 || tokens.first.map({ RecipeLineText.has(namedGluedMacro, in: $0) }) == true,
              tokens.contains(where: { $0.first?.isNumber == true }) else { return false }
        let named = tokens.filter { macroWords.contains($0) || RecipeLineText.has(namedGluedMacro, in: $0) }.count
        let hasMarks = tokens.contains("p") && tokens.contains("c") && tokens.contains("f")
        guard named > 0 || hasMarks else { return false }
        // A lone "45c" or "180f" is a heat, and "1 c" a cup: one glued mark alone is not enough.
        let lone = tokens.count == 1 && !RecipeLineText.has(#"^\d[\d.,]*(?:g|kcal|cal|cals)"#, in: tokens[0])
        guard !lone else { return false }
        // "1 protein bar" is a food: a figure has its unit, or another beside it.
        guard named >= 2 || hasMarks || tokens.contains(where: { RecipeLineText.has(#"^\d[\d.,]*(?:g|mg|kcal|cals?|kj|%)"#, in: $0) })
            || tokens.contains(where: { $0.hasPrefix("cal") || $0.hasPrefix("kcal") || $0 == "g" }) else { return false }
        // "1 wrap (70 cal, 12g net carbs)" is a wrap and its macros.
        guard !RecipeLineText.has(countedFood, in: LanguagePack.folded(line)) else { return false }
        let isUnknown = { (token: String) -> Bool in
            !macroWords.contains(token) && !macroCompanions.contains(token) && !RecipeLineText.has(gluedMacro, in: token)
        }
        // What a figure is per ("450 calories per enchilada") is the one unknown a macros line may hold.
        let per = tokens.firstIndex { $0 == "per" || $0 == "each" } ?? tokens.count
        return !tokens.prefix(per).contains(where: isUnknown) && tokens.dropFirst(per).filter(isUnknown).count <= 2
            && !tokens.contains { foodOfMacros.contains($0) }
    }

    /// A counted food with its macros in a bracket behind it. FROZEN.
    static let countedFood = #"^\W*\d+\s+(?:[\p{L}-]+\s+){0,2}(?:wraps?|bagels?|bars?|muffins?|cookies?|pancakes?|tortillas?|slices?|scoops?)\s*\("#
    /// Words that make a macro's word a food's ("2 scoops protein powder (30g each)"). FROZEN.
    static let foodOfMacros: Set<String> = ["powder", "scoop", "scoops", "shake", "isolate"]

    /// A figure of a macro or an energy ("26g protein", "12g net carbs", "120 kcal", "P: 26g"). FROZEN.
    static let macroFigure = #"(?:(?<!\d)\d[\d.,]*+\s*(?:g|mg)?\s*(?:of\s+)?(?:net\s+)?(?:prot(?:ei|ie)n|carb(?:ohydrate)?s?|fats?|fib(?:er|re)|sugars?|k?cals?|calories?|kj|p|c|f)\b|\b(?:prot(?:ei|ie)n|carb(?:ohydrate)?s?|fats?|fib(?:er|re)|k?cals?|calories?|p|c|f)\s*[:=–-]?\s*\d[\d.,]*\s*(?:g|mg)?\b)"#
    /// Most pieces in a bracket that states macros (R2).
    static let maxNotePieces = 8

    /// `line` without what its brackets state of macros ("4 oz chicken breast (26g protein)"): never an
    /// amount of the food. What else a bracket holds stays ("(250g, 40g protein)" is "(250g)").
    static func withoutMacroNotes(_ line: String) -> String {
        guard line.contains("("), let found = RecipeLineText.groups(#"^(.*?)\(([^()]*)\)(.*)$"#, in: line),
              let before = found[1], let inside = found[2], let after = found[3] else { return line }
        let pieces = inside.split(whereSeparator: { ",;|/•·".contains($0) }).prefix(maxNotePieces).map { $0.trimmingCharacters(in: .whitespaces) }
        let kept = pieces.filter { !isMacroNote($0) }
        guard kept.count < pieces.count else { return line }
        guard !kept.isEmpty else { return (before.trimmingCharacters(in: .whitespaces) + " " + after.trimmingCharacters(in: .whitespaces)).trimmingCharacters(in: .whitespaces) }
        return before + "(" + kept.joined(separator: ", ") + ")" + after
    }

    /// Whether a piece of a bracket states a macro: a figure of one, and no share of the food ("5% fat").
    private static func isMacroNote(_ piece: String) -> Bool {
        !piece.contains("%") && RecipeLineText.has(macroFigure, in: piece) && !RecipeLineText.has(#"\b(?:tbsps?|tsps?|tablespoons?|teaspoons?|cups?|powder|bars?)\b"#, in: piece)
    }

    /// Headings of what is no part of the recipe: what they head is left out. Each opens its line.
    static let nutritionHeadings: [String] = [
        "macros", "macro", "nutrition", "nutritional", "estimated calories", "estimated macros", "estimated nutrition", "calories and macros",
        "calories & macros", "calories per", "approx macros", "approximate macros", "valores nutricionales", "informacion nutricional"
    ]
    /// Headings that are the macros' only when macros follow ("HALF THE RECIPE:").
    static let nutritionScopes: Set<String> = [
        "for the entire recipe", "entire recipe", "half the recipe", "whole recipe", "the whole recipe", "full recipe", "per serving",
        "per portion", "per serve", "per person", "total", "totals", "each", "1 serving", "for one", "for the whole recipe", "for half the recipe",
        "entire dish", "whole dish", "per bowl", "per plate"
    ]
    /// Most words in a nutrition heading.
    static let maxNutritionHeadingWords = 8

    /// Whether `line` opens the nutrition of the recipe ("MACROS FOR THE FULL TRAY:", "Nutrition
    /// (whole tray serves 5)", "Macros without bread …").
    static func isNutritionHeading(_ line: String) -> Bool {
        let folded = bare(line).trimmingCharacters(in: CharacterSet(charactersIn: "()"))
        guard let opener = nutritionHeadings.first(where: { folded == $0 || folded.hasPrefix($0 + " ") || folded.hasPrefix($0 + ":") || folded.hasPrefix($0 + " (") })
        else { return false }
        guard opener.hasPrefix("macro") || opener.hasPrefix("nutrition") else { return PastedRecipeReader.wordCount(folded) <= maxNutritionHeadingWords }
        // "Nutritional yeast", "Macro friendly bowl": the word only opens a food or a title.
        let rest = folded.dropFirst(opener.count).trimmingCharacters(in: CharacterSet(charactersIn: " :-–—(|").union(.whitespaces))
        let next = String(rest.prefix { $0.isLetter || $0 == "'" })
        return rest.isEmpty || next.isEmpty || nutritionFollowers.contains(next) || macroWords.contains(next)
    }

    /// Whether `line` is a sentence about the nutrition and no heading of it ("Nutrition information is an estimate only.").
    static func isNutritionSentence(_ line: String) -> Bool {
        let folded = bare(line)
        return nutritionHeadings.contains { folded.hasPrefix($0) } && RecipeLineText.has(#"\b(?:is|are|was|were|will|may|should|has|have|calculated|based|estimated)\b"#, in: folded)
            && PastedRecipeReader.wordCount(folded) >= minNutritionSentence && !folded.contains { $0.isNumber }
    }

    /// Fewest words of one.
    static let minNutritionSentence = 5

    /// Words behind "macros" or "nutrition" in a heading of them. FROZEN.
    static let nutritionFollowers: Set<String> = [
        "info", "information", "facts", "fact", "value", "values", "per", "for", "breakdown", "estimate", "estimates", "estimated", "approx", "approximate", "approximately", "about", "exclude", "excludes", "excluding", "include", "includes", "including",
        "based", "are", "is", "of", "total", "totals", "whole", "entire", "each", "one", "a", "the", "without", "with", "calculated", "using", "data", "serving", "servings", "por", "porcion", "label", "and", "in"
    ]

    /// Whether `line` says whose macros follow it.
    static func isNutritionScope(_ line: String) -> Bool { nutritionScopes.contains(bare(line)) }

    /// Whether `line` is a macro's name on its own ("Protein", "Calories:"), whose figure is on the next line.
    static func isMacroLabel(_ line: String) -> Bool { macroWords.contains(bare(line)) }

    /// `line` folded, without emoji and the marks around it.
    static func bare(_ line: String) -> String {
        LanguagePack.folded(RecipeLineText.withoutTrailingMarks(RecipeLineText.withoutBullet(RecipeLineText.withoutEmoji(RecipeLineText.plain(line)))))
            .trimmingCharacters(in: CharacterSet(charactersIn: ":.!… ").union(.whitespaces))
    }

    // MARK: - Times and heats

    /// A line that is only a time ("⏱ 20 mins", "Prep time: 10 mins", "3 hr + overnight chilling"); "2 day old
    /// bread" and "2 minute steaks" are foods.
    static let timePattern = #"^\W*+(?:(?:prep|cook|cooking|total|rest|resting|ready|baking|active|chill|marinat\w+|inactive)\s*+)?(?:time\s*+)?(?:(?:[:\-–]|in|is)\s*+)?(?:about\s+|under\s+)?\d[\d./½¼¾\s]*(?:(?:-|–|to)\s*\d+\s*)?-?(?:mins?|minutes?|minutos?|hours?|horas?|hrs?|hr|h|secs?|seconds?|days?)\b(?:\s*$|\s*[^\p{L}\s]|\s+(?:total|prep|cook\w*|time|max|each|per|plus|to|until|or|and|at|on|in|for|of|overnight|chill\w*|rest\w*|ris\w+|cur\w+|marinat\w+|side|only|ready|active|inactive|bak\w+|left)\b)"#
    /// A line that opens with an oven's heat ("160C for 35 mins", "400F for 12 min, flip halfway").
    /// A pan's size alone on its line ("9x13", "8x8 pan"). FROZEN.
    static let panSize = #"^\W*\d{1,2}\s?[x×]\s?\d{1,2}(?:\s*(?:inch(?:es)?|in|cm|"|”))?(?:\s+(?:baking\s+)?(?:pan|dish|tin))?\W*$"#
    /// "425 for 15 min, then 350 for 40-50 min.", "350 1 hr": an oven's heat and its time, with no unit. FROZEN.
    static let ovenLine = #"^\W*[2-5]\d{2}\s*(?:\*|°|º|degrees?|deg)?\s*(?:f|c)?\s*,?\s*(?:for\s+)?\d{1,3}(?:\s*(?:-|–|to)\s*\d{1,3})?\s*(?:mins?|minutes?|hrs?|hours?|h)\b|^\W*[1-5]\d{2}\s*(?:°|º|degrees?|deg\.?)\s*[fc]?\s+(?:til|till|until|to|for|abt|about|\d{1,3})\b"#
    static let heatPattern = #"^\W*(?:oven\s+|bake\s+(?:at\s+)?|air\s?fry(?:er)?\s+(?:at\s+)?)?(?:\d{2,3}\s*(?:°\s*[cf]?|degrees|º\s*[cf]?)|[1-9]\d{2}\s*[cf])(?![\p{L}\d])|^\W*+(?:oven|bake|preheat|air\s?fry(?:er)?|roast)\s+(?:to\s+|at\s+)?\d{2,3}\s*[cf](?![\p{L}\d])"#
    /// Most words in a time that stands alone.
    static let maxTimeWords = 7

    /// Whether `line` is a cooking time or an oven heat and no ingredient.
    static func isTime(_ line: String) -> Bool {
        let text = RecipeLineText.withoutEmoji(line)
        guard !RecipeLineText.isProse(text), PastedRecipeReader.wordCount(text) <= maxTimeWords, !text.hasSuffix(".") else { return false }
        return RecipeLineText.has(timePattern, in: text)
    }

    /// Whether `line` opens with an oven's heat: an instruction.
    static func isHeat(_ line: String) -> Bool {
        !RecipeLineText.isProse(line) && (RecipeLineText.has(heatPattern, in: RecipeLineText.withoutEmoji(line)) || RecipeLineText.has(ovenLine, in: line) || RecipeLineText.has(panSize, in: line))
    }

    // MARK: - What a post asks for

    /// How a request, a credit or a sign-off opens. Whole phrases, so "save the pasta water" and "follow the
    /// packet instructions" stay steps.
    static let requestOpeners: [String] = [
        "save this", "save for later", "save it for later", "save and share", "save & share", "save the recipe", "save the post", "don't forget to save",
        "dont forget to save", "follow for", "follow me", "follow @", "follow along", "follow us", "follow my", "comment ", "link in bio", "link in my bio",
        "recipe link in", "full recipe is", "full recipe on", "full recipe in", "full recipe at", "full written recipe", "recipe on my",
        "recipe is on", "recipe in my", "recipe at ", "printable recipe", "tag a friend", "tag a ", "tag an ", "calling all", "tag someone", "tag your", "tag me", "send this", "send to a", "share this", "share with",
        "share it with", "like and", "like & ", "like, ", "dm me", "dm for", "subscribe", "turn on notifications", "turn on post", "check out my", "don't forget to", "dont forget to",
        "use code", "use my code", "ad ", "#ad", "anzeige", "recipe credit", "credit:", "credits:", "credit to", "inspired by", "recipe inspired by",
        "recipe by", "recipe from @", "recipe adapted from", "let me know", "which recipe", "which one would", "would you try", "would you eat",
        "that's it", "thats it", "you're welcome", "youre welcome", "shop my", "get my", "grab my", "my cookbook", "my ebook", "available now", "pre-order",
        "preorder", "swipe ", "watch the video", "watch the full", "full video", "see you", "more recipes", "for more recipes", "for more easy", "save & follow", "thank you for", "thanks for",
        "guarda esta", "guarda la receta", "sigueme", "sigue para", "comenta ", "comparte", "etiqueta a", "dale like", "link en", "enlace en", "seguimi",
        "riposta", "stay tuned", "new video", "new recipe", "next video", "what should i"
    ]
    /// A sign-off that is a line of its own.
    static let signOffs: Set<String> = [
        "enjoy", "cheers", "bon appetit", "buen provecho", "happy cooking", "yum", "so good", "you're welcome", "recipe", "full recipe", "the recipe",
        "recipe below", "full recipe below", "recipe down below", "here's the recipe", "heres the recipe", "here is the recipe", "that's it", "thats it", "save", "follow",
        "share", "save it", "make it", "best with", "best served with", "best", "with", "goes with", "great with", "pairs with", "enjoy enjoy", "provecho", "que aproveche", "guten appetit", "delicious", "xo", "xx"
    ]
    /// A question put to the readers ("Which one are you making first??"), and where to buy a product. FROZEN.
    static let askedOfReaders = #"^(?:so\s+)?(?:which|what|who|would|will|have|are|did|do|how)\b.*?\b(?:you|your|you're|y'all)\b"#
    static let shopTalk = #"\b(?:grab|buy|find|get|available|pick\s+up|sold|now)\b.*?\b(?:at|in|from)\s+(?:your|the|any|all)\s+(?:local\s+|nearest\s+)?(?:stores?|shops?|supermarkets?|grocery\s+stores?|grocers?)\b"#
    /// "RECIPE (below, and on my page tomorrow!)": a heading of the whole post, with talk. FROZEN.
    static let recipeTalk = #"^(?:the\s+|full\s+)?recipe\s*(?:\(.*\)|[-–—:]?\s*(?:is\s+)?(?:below|down\s+below)\b.*)$"#
    /// Most words a request may have: longer ones are prose.
    static let maxRequestWords = 40
    /// What a comment's or a message's word looks like: "Comment RECIPE", "DM me \"DOUGH\"".
    static let commentWord = #"^comment\s+(?:the word\s+)?["“”'‘’]?[A-Z]{3,}|^comment\s+(?:below|for|if|your|with|and)\b|^comment\s+["“]"#

    /// Whether `line` is a request, a credit, a sign-off, tags, or marks with no word in them.
    static func isRequest(_ line: String) -> Bool {
        let text = RecipeLineText.withoutBullet(RecipeLineText.plain(line))
        let folded = RecipeSectionHeadings.apostrophes(bare(line))
        guard folded.contains(where: \.isLetter) || folded.contains(where: \.isNumber) else { return true }
        guard !isOnlyTags(text), !isSearchPhrases(text) else { return true }
        guard !signOffs.contains(folded.replacingOccurrences(of: "!", with: "")) else { return true }
        guard PastedRecipeReader.wordCount(folded) <= maxRequestWords, RecipeLineText.ranges(of: measured, in: folded, limit: 2).count < 2 else { return false }
        if isSignOff(text) || RecipeLineText.has(recipeTalk, in: folded) { return true }
        if folded.hasSuffix("?"), RecipeLineText.has(askedOfReaders, in: folded) { return true }
        if RecipeLineText.has(shopTalk, in: folded), !namesCooking(RecipeLineText.replacing(shopTalk, in: folded, with: "")) { return true }
        guard let opener = requestOpeners.first(where: { folded.hasPrefix($0.trimmingCharacters(in: .whitespaces)) && boundary(folded, after: $0) })
        else { return false }
        if opener == "comment " { return RecipeLineText.has(commentWord, in: text) }
        // "Save this liquid, you need it later.": a step.
        if opener == "save this" { return RecipeLineText.has(saveThis, in: folded) }
        return true
    }

    /// An amount of a food: a line that holds two is a list, whatever it opens on ("Save this one! Dip: 1 cup yogurt, 2 tbsp dill"). FROZEN.
    static let measured = #"\d\s?(?:cups?|tbsps?|tsps?|tablespoons?|teaspoons?|oz|ounces?|lbs?|pounds?|kg|ml|tazas?|cucharad(?:it)?as?|g(?=\s+(?!protein|carb|fat|fib|net|of|sugar)\p{L}))\b"#

    /// How a credit opens: whose recipe it is or what inspired it, which a person keeps. FROZEN.
    static let creditOpeners = #"^\W*(?:recipe\s+)?(?:credits?\s*(?:to\b|:)|inspired\s+by|adapted\s+from|recipe\s+(?:by|from))"#

    /// Whether a line credits whose recipe it is ("recipe inspired by @maria", "Adapted from Nonna's book").
    static func isCredit(_ line: String) -> Bool { RecipeLineText.has(creditOpeners, in: RecipeLineText.withoutBullet(line)) }

    /// "Save this" of a post and of no food. FROZEN.
    static let saveThis = #"^save\s+this(?:\s+(?:one|post|recipe|reel|video|for|so|now|if|and|to|before|immediately|asap)\b|\W*$)"#

    /// Whether the opener `opener` ends at a word's end in `folded`.
    private static func boundary(_ folded: String, after opener: String) -> Bool {
        let trimmed = opener.trimmingCharacters(in: .whitespaces)
        guard let next = folded.dropFirst(trimmed.count).first else { return true }
        return !next.isLetter || !(trimmed.last?.isLetter ?? false)
    }

    /// Whether `line` is a row of search phrases ("Lemon orzo, summer recipes, quick orzo, garlic sauce").
    static func isSearchPhrases(_ line: String) -> Bool {
        let pieces = line.split(separator: ",")
        guard pieces.count >= 3, pieces.allSatisfy({ PastedRecipeReader.wordCount(String($0)) <= 5 }), !line.contains(where: { $0.isNumber || ".!?:".contains($0) }) else { return false }
        return pieces.filter { RecipeLineText.has(#"\b(?:recipes?|recetas?|ideas|meals|dinners)\b"#, in: String($0)) }.count >= 1
            && pieces.allSatisfy { $0.trimmingCharacters(in: .whitespaces).contains(" ") }
    }

    /// Whether `text` is nothing but tags and handles ("#pasta #dinner", "@made.up.cook").
    static func isOnlyTags(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        return words.allSatisfy { word in
            word.first == "#" || word.first == "@" || !word.contains { $0.isLetter || $0.isNumber }
        }
    }

    /// Where a request starts inside a line of steps or a name ("… and serve. Save this for later"): a
    /// FROZEN matching input, at a sentence's start.
    static let trailingRequest = #"(?<=[.!?)\p{Extended_Pictographic}\x{FE0F}])\s+(?=(?:save this(?=\s+(?:one|post|recipe|reel|video|for|so|now|if|and|to|before|immediately|asap)\b|\W*$|\s*[.!])|save for later|follow (?:me|for|@|along|us)|comment ["“A-Z]{4,}|link in (?:my )?bio|tag (?:a friend|someone)|share this|dm me|let me know|(?:which|what|who|would|have|are|did|do)\b[^.!?]*\b(?:you|your|you're)\b[^.!?]*\?|full recipe (?:is )?(?:on|in|at)|would you (?:try|eat)|don['’]?t forget to (?:save|follow|check|like)|thanks for watching)\b).*$"#

    /// `line` without the request it runs on into, and without the tags and handles it ends with.
    static func withoutTrailingRequest(_ line: String) -> String {
        var text = line
        // Only what the text ends on: a request with a step behind it is cut out of nothing.
        if let range = RecipeLineText.range(of: trailingRequest, in: text, caseless: true), endsOnRequest(String(text[range.lowerBound...])) {
            text = String(text[text.startIndex..<range.lowerBound])
        }
        text = RecipeLineText.replacing(#"(?:\s+#[\p{L}\p{N}_]+|(?<=[.!?])\s+@[\p{L}\p{N}_.]+)+\s*$"#, in: text, with: "")
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Whether a text that opens on a request says nothing else: no sentence of it is an instruction.
    private static func endsOnRequest(_ tail: String) -> Bool {
        !RecipeMethodSteps.sentences(tail).dropFirst().contains { RecipeLineKind.isInstruction($0) || PastedRecipeReader.readsAsMethod($0) || $0.contains(where: \.isNumber) }
    }

    // MARK: - Talk

    /// First-person words ("I", "I'm").
    static let firstPerson = #"(?<![\p{L}'’])(?:I|I['’](?:m|ve|ll|d))(?![\p{L}'’])"#
    /// How a sentence of talk opens. A FROZEN matching input.
    static let talkOpener = #"^(?:anyway|anyways|sorry|btw|by the way|p\.?s\.?|hope you|happy \p{L}+ing|cheers|and that['’]?s it|that['’]?s all|enjoy|bon app)\b"#
    /// Fewest words in a sentence of talk.
    static let minTalkWords = 8

    /// How a line of good wishes opens ("HAPPY BAKING", "Bon appétit"), and what may not follow: how a dish is eaten. FROZEN.
    static let wishes = #"^(?:(?:and\s+)?happy\s+\p{L}+ing|(?:and\s+)?enjoy(?!\s+(?:with|over|on|in|warm|hot|cold|chilled|immediately|fresh|straight|right|as|while|for|at|within|or)\b)|bon\s+app[eé]tit|buen\s+provecho|provecho|que\s+aproveche|cheers|xoxo|happy\s+(?:holidays|thanksgiving|easter|christmas|weekend)|merry\s+christmas|love\s+you|lots\s+of\s+love|you['’]re\s+welcome|happy\s+eating)\b"#
    /// Most words of one.
    static let maxWishWords = 7

    /// Whether `line` only wishes the reader well: no amount, and nothing to do.
    static func isSignOff(_ line: String) -> Bool {
        let folded = bare(line).trimmingCharacters(in: CharacterSet(charactersIn: "¡¿ "))
        return PastedRecipeReader.wordCount(folded) <= maxWishWords && !folded.contains(where: \.isNumber) && RecipeLineText.has(wishes, in: folded)
            && !RecipeLineText.has(#"\b(?:and|then|until|with|let|leave|store|top)\b.*\b\p{L}+"#, in: RecipeLineText.replacing(#"^and\s+"#, in: folded, with: ""))
    }

    /// `text` without the wish its last sentence is ("… golden. HAPPY BAKING!").
    static func withoutTrailingWish(_ text: String) -> String {
        let said = RecipeMethodSteps.sentences(text)
        guard said.count >= 2, let last = said.last, isSignOff(last), let range = text.range(of: last, options: .backwards) else { return text }
        return text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
    }

    /// Whether `line` is the writer talking rather than a step: it speaks of themselves and names no
    /// cooking action ("Anyway, sorry I was away! I filmed the next few …").
    static func isTalk(_ line: String) -> Bool {
        if RecipeLineText.has(#"\b(?:tag|follow)\s+me\b"#, in: line), !RecipeWebImporter.startsWithAmount(line) { return true }
        // A step's words that open with an amount are never talk: nothing of a method is lost.
        let first = LanguagePack.folded(line).split { !$0.isLetter }.first.map(String.init) ?? ""
        guard !namesCooking(line), !RecipeWebImporter.startsWithAmount(line), !RecipeLineKind.opensStep(first) || RecipeLineText.has(talkOpener, in: line) else { return false }
        if RecipeLineText.has(talkOpener, in: line) { return true }
        return PastedRecipeReader.wordCount(line) >= minTalkWords && RecipeLineText.has(firstPerson, in: line, caseless: false)
    }

    /// Whether some word of `line` names a cooking action.
    private static func namesCooking(_ line: String) -> Bool {
        line.split { !$0.isLetter }.prefix(RecipePostCaption.maxTokens).contains { word in
            RecipePostCaption.namesAction(String(word)) || RecipeLineKind.cookingVerbs.contains(LanguagePack.folded(String(word)))
        }
    }

    /// Whether `line`, among the ingredients, is the writer speaking of themselves ("And I usually put
    /// capers in, but ran out").
    static func isAside(_ line: String) -> Bool {
        RecipeLineText.has(#"^(?:also,?\s+|and\s+|ps:?\s+|p\.s\.?\s+)?I\s+(?:wanted|would|usually|always|forgot|love|like|think|also|never|don)\b"#, in: line)
            && PastedRecipeReader.wordCount(line) >= minTalkWords
            || RecipeLineText.has(#"^I\s+\p{L}+\s+(?:mine|it|them|this|these|my|ours)\b"#, in: line)
    }
}
