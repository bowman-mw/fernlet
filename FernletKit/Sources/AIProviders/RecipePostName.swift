// RecipePostName.swift
// AIProviders
//
// The name a post's recipe is given, settled between its candidates (2026-12-03): the title the line reader
// took, the name the caption's front or the creator's tag gives (`SpokenStepText.dishName`), and the dish a
// hook names ("POV: you found the best chili recipe"). A name that says more of the recipe wins: "Vegan
// Thai" is the front of "Vegan Thai green curry", and "#under15" is no dish.
//
// Every word is a FROZEN matching input (English), compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipePostNames` pins them.

import Foundation
import FernletDomainModel

/// Settles a post's name. See the file header.
nonisolated enum RecipePostName {
    // MARK: - A title without what is said around it

    /// Where a title ends inside its line: a spaced dash, a bar, "??", a bracket, a clause about the dish. A
    /// ICU pattern each, its match and all behind it taken off. FROZEN.
    static let endings: [String] = [
        #"\s*[,.!:;]?\s+(?:ready\s+|done\s+|made\s+)?(?:in|under|at|with|over|for)\s+(?:only\s+|just\s+|about\s+|under\s+|over\s+|less\s+than\s+)*\d{1,3}\s*(?:(?:-|–|to)\s*\d{1,3}\s*)?(?:mins?|minutes?|hours?|hrs?|kcal|cals?|calories|g\s+(?:of\s+)?(?:p|protein|carbs?))\b.*$"#,
        #"\s+[—–-]\s+.*$"#, #"\s*(?:\?\?+|\?!|!\?|\|\||//).*$"#, #"\s+[|/•·]\s+.*$"#, #"\s*[(\[][^()\[\]]*[)\]]?\s*$"#,
        #"\s*[,.!:;]*\s+(?:serves|feeds|makes|serving)\s+\d.*$"#, #"\s*[,.!:;]?\s+\d{1,3}\s*(?:-|–)?\s*(?:mins?|minutes?|hours?|hrs?|kcal|cals?|calories)\b.*$"#,
        #"\s*[,.!:;]?\s+\d{1,3}\s*g\s+(?:of\s+)?(?:p|protein|carbs?)\b.*$"#, #"\s+(?:in|under)\s+(?:only\s+|just\s+|about\s+)?\d{1,3}\s*(?:mins?|minutes?|calories|cals?)\b.*$"#,
        #"\s*,?\s+no\s+[\p{L}-]+\s+(?:needed|required|necessary)\b.*$"#,
        #"\s*,\s+(?:the|a)\s+(?:only|best|perfect|ultimate|\p{L}+est)\b.*$"#, #"\s+for\s+(?:my|all|you|your|rainy|busy|cold|lazy|chilly|cozy|fall|winter|summer|sick|hungry|date|game|weeknights?|meal\s+prep)\b.*$"#, #"\s+@.*$"#, #"\s*[,:]?\s+(?:part|pt\.?|ep\.?|episode|day|vol\.?)\s*\d+.*$"#, #"\s+at\s+home$"#, #"\s+recipe$"#
    ]
    /// A heading of several dishes, or of a post, that names none ("MEAL PREP FOR THE WEEK", "Easy dinners"). FROZEN.
    static let menu = #"\b(?:meal\s+prep|dinners|lunches|breakfasts|recipes|ideas|sides|desserts|for\s+the\s+week|what\s+i\s+eat)\b"#
    /// A word no name ends on. FROZEN.
    static let hanging = #"(?<!\bmade)\s+(?:in|under|at|with|for|only|just|about|and|or|of|by|on|from|ready|the|a|an)$"#
    static let mostHanging = 3
    /// A clause about the dish behind its name ("Sheet pan fajitas that cost under $10"). FROZEN.
    static let clause = #"\s+(?:that|which|made\s+with|like\s+(?:my|mom|mum|grandma|nonna)|you\s+(?:need|have|will|can)|i\s+(?:make|made|can|could|eat))\b.*$"#
    /// How a hook opens, and no name ("The creamiest ramen you will ever make"). FROZEN.
    static let hookOpening = #"^(?:the\s+(?:best|\p{L}+est)|run\s+don|stop\s+scrolling|pov|wait\s+(?:for|till|until))\b"#
    /// Fewest words a cut leaves.
    static let fewestWords = 2
    /// Most words in a dish a hook names.
    static let mostHookWords = 5

    /// `line` as a title alone: plain letters, up to its first emoji, without what is said behind it.
    static func title(of line: String) -> String {
        let cut = withoutTails(line)
        guard !RecipeLineText.has(hookOpening, in: cut) else { return cut }
        return withoutLead(withoutHanging(withoutClause(cut)))
    }

    /// `title` without a word a cut left hanging ("Noodles in").
    static func withoutHanging(_ title: String) -> String {
        var text = title
        for _ in 0..<mostHanging {
            let cut = RecipeLineText.replacing(hanging, in: text, with: "")
            guard cut != text, cut.contains(where: \.isLetter) else { break }
            text = cut
        }
        return text
    }

    /// `title` without a clause about the dish behind its name.
    static func withoutClause(_ title: String) -> String {
        let name = RecipeLineText.replacing(clause, in: title, with: "").trimmingCharacters(in: .whitespaces)
        return PastedRecipeReader.wordCount(name) >= fewestWords ? name : title
    }

    /// `title` without the praise it opens on ("My go-to green smoothie").
    private static func withoutLead(_ title: String) -> String {
        let name = RecipeLineText.replacing(#"^(?:my|our)\s+(?:go[\s-]?to|favou?rite|famous|signature|viral|weekly|daily)\s+"#, in: title, with: "")
        guard name != title, PastedRecipeReader.wordCount(name) >= fewestWords else { return title }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// `line` in plain letters, up to its first emoji, without the servings, times and notes behind its title.
    static func withoutTails(_ line: String) -> String {
        // A title is short: what stands further on is none of it.
        let plain = RecipeLineText.line(String(line.prefix(RecipeLineText.maxLineCharacters)))
        let untagged = RecipeLineText.line(RecipeLineText.replacing(#"(?:^|\s)#[\p{L}\p{N}_]+"#, in: plain, with: " "))
        let opened = String(untagged.drop { !$0.isLetter && !$0.isNumber })
        let beforeEmoji = opened.prefix { !RecipeLineText.isPictograph($0) }.trimmingCharacters(in: .whitespaces)
        var text = PastedRecipeReader.wordCount(beforeEmoji) >= fewestWords ? beforeEmoji : RecipeLineText.withoutEmoji(opened)
        if let dish = behindMeal(text) { text = dish }
        // R2: a fixed list.
        for ending in endings {
            let cut = RecipeLineText.replacing(ending, in: text, with: "").trimmingCharacters(in: .whitespaces)
            if PastedRecipeReader.wordCount(cut) >= fewestWords || (PastedRecipeReader.wordCount(cut) == 1 && ending.contains("recipe$")) { text = cut }
        }
        if let range = text.range(of: ":"), PastedRecipeReader.wordCount(String(text[..<range.lowerBound])) >= fewestWords { text = String(text[..<range.lowerBound]) }
        return undoubled(RecipeLineText.withoutTrailingMarks(text).trimmingCharacters(in: CharacterSet(charactersIn: ".!:, ").union(.whitespaces)))
    }

    /// When a dish is eaten, said before a colon ("dinner tonight: lazy lasagna soup"). FROZEN.
    static let meal = #"^(?:(?:tonight['’]?s|today['’]?s|sunday|weeknight|friday\s+night|easy|quick)\s+)?(?:breakfast|brunch|lunch|dinner|supper|dessert|snack|cena|comida|desayuno)(?:\s+(?:tonight|today|idea|time|is|was|for\s+\p{L}+))?\s*:\s*(\p{L}.+)$"#

    /// A post's number in its series before its dish ("Broke girl dinners pt 7: egg fried rice"). FROZEN.
    static let series = #"^.{0,60}\b(?:part|pt\.?|ep\.?|episode|day|vol\.?|no\.?)\s*\d{1,3}\s*:\s*(\p{L}.+)$"#

    /// The dish behind such words, or nil.
    private static func behindMeal(_ text: String) -> String? {
        (RecipeLineText.groups(meal, in: text)?[1] ?? RecipeLineText.groups(series, in: text)?[1]).flatMap { PastedRecipeReader.wordCount($0) >= fewestWords ? $0 : nil }
    }

    /// `name` without a last word said twice ("Peanut Salad Salad"; "dan dan noodles" is said so).
    static func undoubled(_ name: String) -> String {
        let words = name.split(separator: " ").map(String.init)
        guard words.count >= 3, LanguagePack.folded(words[words.count - 1]) == LanguagePack.folded(words[words.count - 2]) else { return name }
        return words.dropLast().joined(separator: " ")
    }

    // MARK: - The dish a hook names

    /// How a hook names its dish, the dish the pattern's first group. FROZEN.
    static let hooks: [String] = [
        #"\bthe\s+(?:best|easiest|creamiest|fluffiest|crispiest|juiciest|quickest|simplest|viral|famous|perfect|ultimate|\p{L}+iest)\s+((?:[\p{L}'’&-]+\s+){0,4}?[\p{L}'’&-]+?)\s+(?:recipes?|ever|you['’]?ll|you['’]?ve|you\s+will|you\s+can|i['’]?ve|on\s+the|in\s+the|out\s+there|of\s+your)\b"#,
        #"^(?:who|anyone|anybody)\s+(?:else\s+)?(?:wants?|needs?|loves?|is\s+craving|craving)\s+(.+?)\W*$"#,
        #"^(?:let['’]?s|we['’]?re|i['’]?m|today\s+(?:we['’]?re|i['’]?m))\s+(?:make|making|cook|cooking)\s+(.+?)(?:\s+(?:at\s+home|together|tonight|today|with\s+me).*)?\W*$"#,
        #"^(?:ok(?:ay)?|omg|so|wow|guys|y['’]?all)?,?\s*(?:this|these)\s+((?:[\p{L}'’&-]+\s+){0,4}?[\p{L}'’&-]+)\s+(?:is|are|was|were|will|has|have|had|lives?|changed|saved|broke|hits?|tastes?|deserves?|came|went|got|just|might)\b"#,
        #"\b(?:try|need|needs|make|love|crave|craving)\s+(?:this|these|my|our)\s+((?:[\p{L}'’&-]+\s+){0,4}?[\p{L}'’&-]+)(?:\s+(?:in\s+your|on\s+repeat|right\s+now|asap|tonight|this\s+week|every|all|so|it['’]?s|before|and|for)\b.*|\W*)$"#
    ]
    /// Words before a hook's dish that are none of it. FROZEN.
    static let hookWords = #"^(?:(?:a|an|the|my|our|some|more|big|huge|full|whole|giant|another|easy|best|easiest|simple|viral|famous|homemade|plate|bowl|batch|pan|tray|pot|slice|of|new|favou?rite|absolute)\s+)+"#

    /// The dish `hook` names, when one of its words is said again in `body` or in the rest of the caption; nil
    /// for any other sentence. `lines` are the recipe's ingredients.
    static func dish(inHook hook: String, saidIn body: [String], lines: [String], caption: String) -> String? {
        let whole = RecipeLineText.withoutEmoji(RecipeLineText.plain(hook)).trimmingCharacters(in: .whitespaces)
        // "Who wants Irish stew? 🇮🇪 Ingredients …": on one line, the hook is what stands before the emoji.
        let first = hook.prefix { !RecipeLineText.isPictograph($0) }
        for text in [whole, RecipeLineText.plain(String(first)).trimmingCharacters(in: .whitespaces)] {
            if let name = dish(inSentence: text, saidIn: body, lines: lines, caption: caption) { return name }
        }
        return nil
    }

    /// The dish one sentence of a hook names.
    private static func dish(inSentence text: String, saidIn body: [String], lines: [String], caption: String) -> String? {
        for pattern in hooks {
            guard let found = RecipeLineText.groups(pattern, in: text)?[1] else { continue }
            let name = undoubled(RecipeLineText.replacing(hookWords, in: found.trimmingCharacters(in: .whitespaces), with: ""))
            let words = PastedRecipeReader.wordCount(name)
            guard words >= 1, words <= mostHookWords, said(name, in: body) >= 1 || SpokenStepText.isEchoed(SpokenStepText.nameWords(name), in: caption) else { continue }
            // One word that is an ingredient's own ("ramen") says no dish, unless it is called a recipe.
            let isCalledRecipe = LanguagePack.folded(text).contains(LanguagePack.folded(found) + " recipe")
            guard words >= 2 || isCalledRecipe || said(name, in: lines) == 0 else { continue }
            return SpokenStepText.titled(name.split(separator: " ").map(String.init))
        }
        return nil
    }

    /// What a dish is named behind in a sentence about it: "this", "the creamiest", "I made". FROZEN.
    static let namedBehind = #"(?:this|these|the|an?|my|our|your|some|best|easiest|favou?rite|famous|viral|perfect|ultimate|\p{L}{3,}iest|make|makes|making|made|try|tried|love|loves|craving|about)"#
    /// What ends a dish's name in a sentence about it. FROZEN.
    static let namedUpTo = #"(?:is|are|was|were|has|have|had|will|would|can|could|you|your|i|we|they|he|she|it|its|it's|my|our|this|these|that|which|who|when|while|where|because|since|until|if|but|so|for|with|from|into|onto|in|on|at|by|to|every|all|ever|yet|again|tonight|today|here|there|now|then|than|out|back|up|down|off|too|just|really|not|bc|cuz|get|gets|got|go|goes|be|been|do|does|did|and\s+(?:i|it|my|we|you|this|they|the|a|so)|recipes?)"#
    /// How much of a food, said in words that are no unit: no dish is named so. FROZEN.
    static let amountWords: Set<String> = [
        "handful", "handfuls", "pinch", "pinches", "dash", "splash", "drizzle", "bunch", "bit", "bits", "half", "couple", "few", "lot", "lots", "glug", "knob", "sprinkle", "squeeze", "dollop", "bag", "jar", "packet", "pack", "rest"
    ]
    /// Most words in a dish's name taken from a sentence.
    static let mostToldWords = 6
    /// Most places of a sentence a dish's name is looked for at (R2).
    static let maxToldStarts = 24

    /// The dish a long sentence about it names ("This is the creamiest mac and cheese you will ever make and my family …" is
    /// "Mac and cheese"; 2026-12-19), or nil when it names none: two to six words behind one of ``namedBehind`` or at the front,
    /// up to one of ``namedUpTo`` or a mark, a word of them in an ingredient of `lines` and not all of them in one.
    static func told(in sentence: String, lines: [String]) -> String? {
        let first = RecipePostCaption.sentences(String(sentence.prefix(RecipeLineText.maxLineCharacters))).first ?? sentence
        let text = RecipeLineText.withoutEmoji(RecipeLineText.plain(first)).replacingOccurrences(of: "’", with: "'")
        var rest = Substring(text.trimmingCharacters(in: .whitespaces))
        var best: (name: String, words: Int)?
        // R2: each pass starts at a later word.
        for pass in 0..<maxToldStarts {
            if pass > 0 {
                guard let lead = rest.range(of: #"(?:^|\s)"# + namedBehind + #"\s+"#, options: [.regularExpression, .caseInsensitive]) else { break }
                rest = rest[lead.upperBound...]
            }
            guard let found = RecipeLineText.groups(#"^((?:[\p{L}'&-]+\s+){1,"# + "\(mostToldWords - 1)" + #"}?[\p{L}'&-]+)(?=\s+"# + namedUpTo + #"(?![\p{L}'])|\s*[,.!?:;(]|\s+[–—-]|$)"#, in: String(rest))?[1],
                  let name = toldName(found), let words = toldWords(name, lines: lines), words > best?.words ?? 0 else { continue }
            best = (name, words)
        }
        return best?.name
    }

    /// `found` as a name, or nil when its words are a sentence's or name no dish.
    private static func toldName(_ found: String) -> String? {
        let cut = RecipeLineText.replacing(hookWords, in: found, with: "")
        let name = withoutHanging(RecipeLineText.replacing("^" + namedBehind + #"\s+"#, in: cut, with: ""))
        let words = SpokenStepText.nameWords(name)
        // "Teaspoon of chili flakes": an amount is no dish.
        guard !words.contains(where: { RecipeUnit.normalized($0.lowercased()) != nil || amountWords.contains($0.lowercased()) }), words.count >= fewestWords, let last = words.last, !notNames.contains(SpokenStepText.squashed(last)), !SpokenStepText.notADish.contains(SpokenStepText.squashed(last)),
              !RecipeNameLine.isSentence(name), !RecipeLineText.has("(?:^|\\s)" + "(?:" + namedUpTo + "|" + namedBehind + ")" + #"(?![\p{L}'])"#, in: name), !RecipeLineText.has(menu, in: name), !RecipeLineKind.isInstruction(name) else { return nil }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// How many of a name's words the ingredients say; nil for none, and for an ingredient's own name.
    private static func toldWords(_ name: String, lines: [String]) -> Int? {
        let count = said(name, in: lines)
        let own = RecipePartLinker.contentWords(name).count
        return count >= 1 && own >= fewestWords && !lines.contains { said(name, in: [$0]) == own } ? count : nil
    }

    /// `name`, or the dish it names when it is a sentence about one, longer than a title: the title in it, the dish a hook
    /// names, else ``told(in:lines:)``.
    static func shortened(_ name: String, lines: [String]) -> String {
        guard PastedRecipeReader.wordCount(name) > SpokenStepText.mostTitleWords, !SpokenStepText.isTitleLong(name) else { return name }
        return RecipeNameLine.dishTitle(name, saidIn: lines) ?? dish(inHook: name, saidIn: lines, lines: lines, caption: name) ?? told(in: name, lines: lines) ?? name
    }

    /// How many of a name's own words are said in `body`.
    static func said(_ name: String, in body: [String]) -> Int {
        let forms = RecipePartLinker.forms(body.flatMap { RecipePartLinker.contentWords($0) })
        return RecipePartLinker.contentWords(name).filter { RecipePartLinker.says(forms, $0) }.count
    }

    // MARK: - Settling

    /// The candidates a post's name is settled between.
    struct Candidates {
        /// The name the reader of the post's lines took.
        var read: String
        /// What the caption's front, its tags or the helper give.
        var found: String?
        /// The recipe's ingredients, and those with its steps.
        var lines: [String]
        var body: [String]
        /// The caption.
        var caption: String
    }

    /// The name, or nil when no candidate is one, or only a greeting is ("Hey! Here's").
    static func settled(_ candidates: Candidates) -> String? {
        chosen(candidates).flatMap { RecipeNameLine.isGreeting($0) ? nil : $0 }
    }

    private static func chosen(_ candidates: Candidates) -> String? {
        let opening = RecipeLineText.plain(SpokenStepText.openingLine(of: candidates.caption))
        // A name already cut from the opening sentence is no title of its own: the owner's order is asked of the whole sentence.
        var candidates = candidates
        if candidates.read == shortened(opening, lines: candidates.lines) { candidates.read = opening }
        let title = RecipeNameLine.dishTitle(candidates.read, saidIn: candidates.body) ?? RecipeNameLine.dishTitle(opening, saidIn: candidates.body)
        let found = candidates.found.map { undoubled(withoutClause($0)) }.flatMap { isDishsName($0, candidates) ? $0 : nil }
        // A hook says its dish in a word the recipe or the rest of the caption says again.
        let hooked = [opening, candidates.read].lazy.compactMap { dish(inHook: $0, saidIn: candidates.body, lines: candidates.lines, caption: candidates.caption) }.first
        guard let title else {
            // "YOU WERE RIGHT ABOUT THESE!" over "Meet my Harvest bars, they travel well." and "#harvestbars".
            if found.map({ isHook($0, candidates) }) ?? RecipeNameLine.isSentence(opening), let told = toldAndTagged(candidates) { return told }
            // "#marrymechicken" under "… to make this Marry Me Chicken Orzo".
            if let found, let hooked, SpokenStepText.squashed(hooked).contains(SpokenStepText.squashed(found)) { return hooked }
            // "#cookiedough" under "Protein cookie dough for one", of which the recipe says no word.
            let front = self.title(of: opening)
            let isName = RecipeNameLine.isTitle(front) && !RecipeNameLine.isSentence(front) && !RecipeLineText.has(hookOpening, in: front)
            let letters = SpokenStepText.squashed(front)
            if let found, isName, letters.contains(SpokenStepText.squashed(found)), letters != SpokenStepText.squashed(found) { return front }
            // "Overnight oats that taste like carot cake": a name and a clause about it, misspelt or not.
            let isCut = letters != SpokenStepText.squashed(withoutTails(opening)) && PastedRecipeReader.wordCount(front) >= fewestWords
            return found ?? hooked ?? (isName && isCut && SpokenStepText.isDish(SpokenStepText.nameWords(front)) ? front : nil) ?? shortName(candidates) ?? toldOrTagged(candidates, opening: opening)
        }
        guard let found, SpokenStepText.squashed(found) != SpokenStepText.squashed(title) else {
            guard let found else { return title }
            // The title keeps its own marks and its own capitals.
            return title.contains(where: { "&-'’".contains($0) }) || RecipeNameLine.isShout(found) ? title : found
        }
        guard SpokenStepText.opens(candidates.caption, with: candidates.read) else { return title }
        // The caption opens with the name: the owner's order stands, unless the title is more of the dish.
        let holds = SpokenStepText.squashed(title).contains(SpokenStepText.squashed(found))
        return holds || said(title, in: candidates.body) > said(found, in: candidates.body) ? title : found
    }

    /// Dishes a tag names by itself, as tags write them. FROZEN.
    static let dishTags: Set<String> = [
        "brownies", "brownie", "blondies", "cookies", "cookie", "cake", "cupcakes", "cheesecake", "muffins", "pancakes", "waffles", "crepes", "scones", "biscuits", "donuts", "doughnuts", "cinnamonrolls", "pie", "tart", "galette", "cobbler", "crumble", "tiramisu", "flan",
        "bread", "sourdough", "focaccia", "bagels", "naan", "pizza", "calzone", "lasagna", "lasagne", "pasta", "gnocchi", "carbonara", "risotto", "paella", "ramen", "pho", "noodles", "dumplings", "gyoza", "sushi", "curry", "dal", "soup", "stew", "chili", "chilli", "chowder",
        "tacos", "burritos", "enchiladas", "quesadillas", "nachos", "fajitas", "birria", "chilaquiles", "salad", "sandwich", "burger", "burgers", "meatballs", "meatloaf", "stirfry", "friedrice", "shakshuka", "omelette", "frittata", "quiche", "hummus", "guacamole", "salsa", "granola",
        "smoothie", "lemonade", "margarita", "icecream", "sorbet", "fudge", "macarons", "churros", "empanadas", "croquetas", "tortilla", "gazpacho", "galletas", "bizcocho", "tarta", "pastel", "sopa", "ensalada"
    ]

    /// The one dish the caption's tags name, when nothing else of it does ("#baking #brownies #dessert"); nil for none or for
    /// two.
    private static func taggedDish(_ caption: String) -> String? {
        let named = SpokenStepText.tags(in: RecipeLineText.plain(String(caption.prefix(SpokenStepText.maxCaptionCharacters)))).intersection(dishTags)
        guard named.count == 1, let only = named.first else { return nil }
        return SpokenStepText.titled([only])
    }

    /// The dish the caption's first sentence names, after the one its tags do, unless it says more of that.
    private static func toldOrTagged(_ candidates: Candidates, opening: String) -> String? {
        let told = told(in: opening, lines: candidates.lines)
        guard let tagged = taggedDish(candidates.caption) else { return told }
        return told.flatMap { SpokenStepText.squashed($0).contains(SpokenStepText.squashed(tagged)) ? $0 : nil } ?? tagged
    }

    /// Whether a candidate is only the post's hook: a sentence, of which the recipe says no word.
    private static func isHook(_ name: String, _ candidates: Candidates) -> Bool {
        RecipeNameLine.isSentence(name) && said(name, in: candidates.body) == 0
    }

    /// Most sentences of a caption looked through for a tag's dish (R2).
    static let maxTold = 40

    /// The dish that a sentence of the caption names and a tag says too; nil when none does.
    private static func toldAndTagged(_ candidates: Candidates) -> String? {
        let caption = RecipeLineText.plain(String(candidates.caption.prefix(SpokenStepText.maxCaptionCharacters)))
        let told = caption.split(whereSeparator: \.isNewline).prefix(maxTold).map { RecipeLineText.replacing(#"#[\p{L}\p{N}_]+"#, in: String($0), with: "") }
        return SpokenStepText.taggedName(tags: SpokenStepText.tags(in: caption), texts: Array(told.flatMap { RecipeMethodSteps.sentences($0) }.prefix(maxTold)))
    }

    /// A short line the reader took, which is kept as the name whatever it says, without its emoji and notes.
    private static func shortName(_ candidates: Candidates) -> String? {
        let read = candidates.read
        let name = withoutHanging(withoutTails(read))
        guard PastedRecipeReader.wordCount(read) <= SpokenStepText.mostTitleWords, PastedRecipeReader.wordCount(name) >= fewestWords, name != read,
              RecipeNameLine.isTitle(name), !RecipeNameLine.isSentence(name), isDishsName(name, candidates), !RecipeLineText.withoutEmoji(read).contains("?") else { return nil }
        return name
    }

    /// Words no dish is named by alone, beside `SpokenStepText.notADish`. FROZEN.
    static let notNames: Set<String> = [
        "under", "over", "less", "than", "budget", "dollars", "bucks", "vegan", "vegetarian", "keto", "gluten", "free", "dairy", "friendly", "mom", "dad", "kids", "kid", "toddler", "life", "girl", "boy", "game", "season", "summer", "winter", "fall",
        "autumn", "spring", "at", "home", "style", "college", "student", "air", "fryer", "slow", "cooker", "instant", "sheet", "eats", "bites", "lover", "lovers", "about", "story", "time", "recreating", "copycat", "for", "two"
    ]

    /// Whether a candidate names a dish: a word of it is no tag's or number's, or the recipe says one.
    private static func isDishsName(_ name: String, _ candidates: Candidates) -> Bool {
        let words = SpokenStepText.nameWords(name).map(SpokenStepText.squashed)
        let own = words.filter { word in
            word.contains(where: \.isLetter) && !notNames.contains(word) && !SpokenStepText.notADish.contains(word) && !SpokenStepText.nameJoiners.contains(word)
        }
        return !own.isEmpty && (!words.contains { $0.allSatisfy(\.isNumber) } || said(name, in: candidates.body) >= 1)
    }
}

public nonisolated extension SpokenStepText {
    /// The name a post's recipe is given, or nil when neither the reader of its lines, the caption's front,
    /// the creator's tag nor a hook shows it.
    ///
    /// - Parameters:
    ///   - name: The name the reader of the post's lines took; empty when it took none.
    ///   - isHelper: Whether that reader was the on-device model, whose name is one of the candidates.
    ///   - lines: The recipe's ingredients.
    ///   - steps: Its steps.
    ///   - caption: The post's caption.
    ///   - spokenWords: The video's words.
    static func postName(read name: String, isHelper: Bool, lines: [String], steps: [String], caption: String, spokenWords: String) -> String? {
        let found = dishName(caption: caption, spokenWords: spokenWords, helperName: isHelper ? name : nil)
        let candidates = RecipePostName.Candidates(read: isHelper ? openingLine(of: caption) : name, found: found, lines: lines, body: lines + steps, caption: caption)
        let name = RecipePostName.settled(candidates).map { RecipeNameLine.isShout($0) ? titled($0.lowercased().split(separator: " ").map(String.init)) : $0 }
        return name.map { String($0.prefix(maxNameCharacters)) }
    }
}
