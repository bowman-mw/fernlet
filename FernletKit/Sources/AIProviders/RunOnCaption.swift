// RunOnCaption.swift
// AIProviders
//
// A caption whose line breaks were lost, broken at its marks and cut by where each piece stands
// (2026-12-02). See `RecipePostCaption+Lines.swift`.
//
// Every word is a FROZEN matching input, never display copy: `LocalizationBoundaryTests.frozenRecipeCaptionBreaks`
// pins them.

import Foundation
import FernletDomainModel

/// Breaks one run-on caption into lines. See the file header.
nonisolated struct RunOnCaption {
    private let text: String
    private let languages: InputLanguages
    private let units: Set<String>

    /// The caption, plain, without the tags it ends with.
    init(_ text: String, languages: InputLanguages) {
        self.text = text
        self.languages = languages
        units = RecipePostCaption.unitWords(languages: languages)
    }

    /// An emoji with its trimmings, as a pattern. FROZEN.
    private static let emoji = #"[\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}][\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}]*+"#
    /// What an amount opens with, as a pattern. FROZEN.
    private static let amount = #"[\d¼½¾⅓⅔⅛⅜⅝⅞]"#

    /// The marks a run-on caption is broken at, in order: an ICU pattern and what replaces it. FROZEN
    /// matching inputs, never display copy.
    static let breakRules: [(pattern: String, template: String)] = [
        // Where a line break was, the phone page often leaves two spaces.
        (#"[ \t]{2,}"#, "\n"),
        // "1️⃣ Melt" is step 1.
        (#"\s*(\d)\x{FE0F}?\x{20E3}\s*"#, "\n$1. "),
        // "~sauce~", "*Sauce*", "➕ CRUST ➕": a decorated name, on a line of its own.
        (#"(?<![\p{L}\p{N}])(~\s?\p{L}[\p{L} '’&-]{2,28}?\s?~|[*_=]{1,2}\p{L}[\p{L} '’&-]{2,28}?[*_=]{1,2}|➕\s?\p{L}[\p{L} ]{2,28}?\s?➕)(?![\p{L}\p{N}])"#, "\n$1\n"),
        // "Ingredients (serves 4):", "Method:", "Directions for the broth:", and with no colon before a mark.
        (#"(?i)(?<![\p{L}\p{N}])(ingredients|ingredientes)\s*[/|]\s*(?:ingredients|ingredientes)\s*:?\s*"#, "\n$1:\n"),
        (#"(?i)(?<![\p{L}\p{N}])(instructions|instrucciones|directions|preparaci[oó]n)\s*[/|]\s*(?:instructions|instrucciones|directions|preparaci[oó]n)\s*:?\s*"#, "\n$1:\n"),
        (#"(?i)(?<![\p{L}\p{N}])((?:ingredients|directions|instructions|method)\s+for\s+the\s+\p{L}[\p{L} ]{1,28}\s*:)\s*"#, "\n$1\n"),
        (#"(?i)(?<![\p{L}\p{N}])((?:"# + RecipePostCaption.headingWords + #")\s*(?:\([^()\n]{0,40}\)\s*)?:)(?!"# + RecipePostCaption.timeBehind + #")\s*"#, "\n$1\n"),
        (#"(?<![\p{L}\p{N}])((?:"# + RecipePostCaption.ingredientOpeners + #")(?:\s+below|\s*\([^()\n]{0,40}\)|,?\s+(?:serves|makes|feeds|for|per)\s+(?:about\s+)?\d+(?:\s+(?!for\b)\p{Ll}+){0,3})?)\s*+(?:[-–—]\s++|"# + emoji + #"\s*+)*(?=[\p{Lu}\d¼½¾⅓⅔⅛•✅*✳~-])(?![\p{Lu}][\p{L}]*\s+(?:is|are|and|you|to)\b)"#, "\n$1:\n"),
        (#"(?<![\p{L}\p{N}])((?:"# + RecipePostCaption.stepOpeners + #")(?:\s+below|\s*\([^()\n]{0,30}\))?)\s*+(?:[-–—]\s*+(?=\p{L})|"# + emoji + #"\s*+)+(?=[\p{L}\d\n-])"#, "\n$1:\n"),
        (#"(?<![\p{L}\p{N}])((?:"# + RecipePostCaption.stepOpeners + #")(?:\s*\([^()\n]{0,30}\))?)(?!\s+(?:IT|It|it|THIS|This)\b)\s+(?=\d{1,2}[.)]\s|(?!Time\b|For\b|On\b|To\b|And\b)\p{Lu})"#, "\n$1:\n"),
        // "For the Filling ✅ …", "For the Sauce 2 tbsp …": a part's name in capitals with no colon.
        (#"(?<![\p{L}\p{N}])(For the (?:\p{Lu}[\p{L}'’&-]*+\s+){0,4}?\p{Lu}[\p{L}'’&-]*+)\s*+(?=\n|"# + emoji + #"|"# + amount + #"|[•·▪✅*~-]\s)"#, "\n$1:\n"),
        // "Slaw 👇 2 cups cabbage": a hand pointing down at a list is a colon.
        (#"(?<![\p{L}\p{N}])(\p{Lu}[\p{L}'’&-]*+(?:[ ]\p{Lu}[\p{L}'’&-]*+){0,3})\s?[\x{1F447}\x{2B07}][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*+\s*+(?="# + amount + ")", "\n$1:\n"),
        // "- salt CONSOMMÉ TOPPINGS - chopped cilantro": a part's name in capitals between two lists.
        (#"(?<=[\p{Ll})])\s+(\p{Lu}{2,}(?:\s+\p{Lu}{2,}){1,3}|\p{Lu}{4,})\s+(?=[-•·▪✅]\s)"#, "\n$1:\n"),
        // "… for the weekend 🥕 RECIPE (below!) 2 cups oats".
        (#"\s+(?=(?:FULL\s+|THE\s+)?RECIPE\s*(?:\(|BELOW\b))"#, "\n"),
        // "… for the tops METHOD whisk the dry stuff."
        (#"(?<![\p{L}\p{N}])(METHOD|INSTRUCTIONS|DIRECTIONS|HOW TO MAKE IT|HOW TO MAKE)\s+(?=\p{Ll})"#, "\n$1:\n"),
        // "… scorching. Prep work: Toast the nuts …".
        (#"(?<=\S)\s+((?i:prep\s+work|mise\s+en\s+place|before\s+you\s+(?:start|begin)|(?:the\s+)?(?:night|day)\s+before)\s*:)\s*(?=\p{Lu})"#, "\n$1\n"),
        // "3 garlic cloves S&P Chop everything …".
        (#"\s+(S\s?[&+]\s?P)\s+(?=\p{Lu}\p{Ll})"#, "\n$1\n"),
        // A second copy under a language's name: "… la sal. ENGLISH 🇺🇸 INGREDIENTS:".
        (#"\s+(ENGLISH(?:\s+VERSION)?|English\s+version|IN\s+ENGLISH|ESPA[ÑN]OL|EN\s+ESPA[ÑN]OL)\b\s*(?:"# + emoji + #")?\s*:?\s*(?=\p{L})"#, "\n$1\n"),
        (#"((?i:Serves|Feeds)\s+\d{1,2}(?:\s*[-–]\s*\d{1,2})?)\s+(?=(?!People\b|Persons\b|Adults\b|Servings\b)\p{Lu}\p{Ll}+\s)"#, "$1\n"),
        // What ends a recipe: macros, notes, requests.
        (#"\s+(?=(?:"# + emoji + #"\s*)?(?:MACROS\b|Macros\s*(?:\(|:|per\b|for\b|exclude)|Nutrition\b|NUTRITION\b|Estimated (?:Calories|Macros)|Tips?\s*:|TIPS?\s*:|Notes?\s*:|NOTES?\s*:|Storage\s*:|HALF THE RECIPE|Recipe Credit|Recipe (?:by|inspired by|from) @|Save this|Save for later|Follow (?:me|for|@|along)|Comment ["“A-Z]{3}|Full [Rr]ecipe (?:is )?(?:on|in|at)|Link in bio|Tag a friend|DM me|Let me know in|Don['’]?t forget to (?:check|save|follow)|Which recipe should|Per (?:serving|portion|bowl|wrap|slice|cup)\b|Whole (?:thing|batch)\s*:))"#, "\n"),
        // "Makes 12 pancakes 🥞 Grab a bag …".
        (#"((?:Makes|Serves|Feeds|Yields)\s+(?:about\s+)?\d{1,2}(?:\s*[-–]\s*\d{1,2})?(?:\s+\p{Ll}+){0,3})\s*"# + emoji + #"\s+(?=\p{Lu})"#, "$1\n"),
        // The macros' own labels, so each figure is on its line: "450 Protein: 42g".
        (#"\s+(?=(?:Calories|Protein|Carbs|Fat)\s*:\s*\d)"#, "\n"),
        // List bullets.
        (#"\s*[•·▪‣◦●▢□☑✅✔➡👉🔸🔹▫◾◽✳➤►▶→➜★☆✦❖◆🟢🔴🟠🟡🟣⚪⚫🔘☐✓➖][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s*"#, "\n"),
        // An emoji straight in front of an amount is a bullet too ("🧄 4 cloves garlic"); asked once of a row of them.
        (#"(?<![\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}])[ \t]*"# + emoji + #"[ \t]*(?="# + amount + ")", "\n"),
        // "Step 3" / "Paso 3". (Plain "1." steps are found by `breakingBeforeNumberedSteps(_:)`.)
        (#"\s+(?=(?i:step|paso)\s+\d{1,2}\b)"#, "\n"),
        // "… together. Serves 2." / "Makes enough for 5 4 chicken legs" / "Makes about 2 1/2 cups 2 cups ketchup": the servings,
        // or the measure it makes, on a line of their own, cut from the amount that follows them.
        // "… 1 tsp salt, makes 12" at the end.
        (#",?\s+(?=(?:makes|yields)\s+(?:about\s+|around\s+)?\d{1,2}(?:\s+\p{Ll}{3,})?\s*(?:[.!]|$|\n|#))"#, "\n"),
        (#"(?<!dish)(?<!recipe)(?<!batch)\s+(?=(?i:serves|feeds|servings?\s*:)\s*:?\s*(?:about\s+|around\s+)?\d|(?:Makes|Yields|Yield|Raciones|Porciones|Rinde)\b(?:\s+(?:about|around|enough|for|roughly|approximately|para|unas|unos))*:?\s+\d)"#, "\n"),
        (#"((?i:Serves|Makes|Feeds|Servings|Yields|Yield|Raciones|Porciones|Rinde)\b(?:\s+(?:about|around|enough|for|roughly|approximately|para|unas|unos))*:?\s+\d{1,2}(?:\s*[-–]\s*\d{1,2})?(?:(?:\s+\d/\d|\s?[¼½¾⅓⅔⅛])?\s+(?:cups?|quarts?|pints?|jars?|tazas?)(?=\s+[\d¼½¾⅓⅔⅛]))?)\s*:?\s+(?=[\d¼½¾⅓⅔⅛]|[-•]\s|Ingredients)"#, "$1\n"),
        // "…(or whatever you have).Protein: …": a sentence end with no space before the next label.
        (#"(?<=[\p{Ll})])\.(?=\p{Lu}\p{Ll})"#, ".\n")
    ]

    /// The caption's lines.
    func lines() -> [String] {
        if !text.contains(where: \.isNewline), let told = RecipeToldParagraph.lines(of: text, languages: languages) { return told }
        // A star that is the list's bullet goes first: "* Salt *" is no decorated name.
        var broken = text.components(separatedBy: " * ").count - 1 >= Self.fewestBullets
            ? RecipeLineText.replacing(#"\s\*\s+(?=\S)"#, in: text, with: "\n", caseless: false) : text
        // R2: a fixed list of rules.
        for rule in Self.breakRules {
            broken = RecipeLineText.withoutLongGaps(RecipeLineText.replacing(rule.pattern, in: broken, with: rule.template, caseless: false))
        }
        broken = methodNamed(broken)
        broken = foodFirst(broken)
        broken = emojiBullets(broken)
        broken = dashBullets(broken)
        broken = RecipePostCaption.breakingBeforeNumberedSteps(broken)
        broken = dashNames(broken)
        let pieces = broken.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // Past the method's or the notes' heading a name before an amount is no part's.
        var isList = true
        return cut(pieces.prefix(RecipePostCaption.maxLines).flatMap { piece -> [String] in
            if let heading = RecipeSectionHeadings.reading(of: piece), heading.kind != .ingredients { isList = false }
            return isList ? labelled(piece) : [piece]
        })
    }

    /// "Recipe:" over the method, behind the list's own heading, as the heading it is ("… golden. Recipe: Beat the eggs").
    private func methodNamed(_ text: String) -> String {
        let label = #"(?<=\S)\s+(?:The\s+)?(?:Recipe|RECIPE|Receta|RECETA)\s*:\s+(?=\p{Lu}\p{Ll})"#
        guard let found = RecipeLineText.range(of: label, in: text, caseless: false), RecipeLineText.has(#"\b(?:ingredients?|ingredientes)\s*:"#, in: String(text[..<found.lowerBound])),
              let word = text[found.upperBound...].split(whereSeparator: { !$0.isLetter }).first.map({ LanguagePack.folded(String($0)) }), RecipeLineKind.opensStep(word) || RecipeLineKind.instructionVerbs.contains(word) else { return text }
        return text[..<found.lowerBound] + "\n" + RecipePartsReader.stepsHeadingLine + "\n" + text[found.upperBound...]
    }

    /// `text` with each stretch before the steps that is written food first as lines of its own
    /// (``RunOnFoodFirst``).
    private func foodFirst(_ text: String) -> String {
        var isHeaded = false
        var isOver = false
        let pieces = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return pieces.prefix(RecipePostCaption.maxLines).flatMap { piece -> [String] in
            if let heading = RecipeSectionHeadings.reading(of: piece) {
                isHeaded = heading.kind == .ingredients
                isOver = isOver || heading.kind == .steps
            } else if !isOver, let lines = RunOnFoodFirst(piece, units: units, languages: languages).lines(isHeaded: isHeaded) {
                return lines
            }
            return [piece]
        }.joined(separator: "\n")
    }

    /// The stretch as the items of a list, when it is nothing else.
    func items() -> [String] {
        let items = amountItems(text, place: .ingredients)
        guard let last = items.last, items.count >= 2 else { return items }
        // Behind the last one may stand the method ("2 cloves garlic Boil it all for four minutes.").
        let tail = last.hasSuffix(".") || last.hasSuffix("!") ? tailApart(last) : [last]
        return items.dropLast().flatMap { unmeasuredApart($0) } + tail
    }

    // MARK: - Bullets

    /// Fewest times an emoji or a star stands in front of an item for it to be the list's bullet.
    private static let fewestBullets = 3

    /// Breaks before every emoji that is the list's bullet: emoji stand before three amounts or more, or
    /// one emoji opens three items or more ("👩‍🍳 Marinate … 👩‍🍳 Grill").
    private func emojiBullets(_ text: String) -> String {
        let matches = RecipeLineText.ranges(of: #"(?:^|\s)("# + Self.emoji + #")\s*+(?=[\p{L}\d])"#, group: 1, in: text, limit: RecipePostCaption.maxTokens)
        var counts: [String: Int] = [:]
        for range in matches { counts[String(text[range]), default: 0] += 1 }
        let bulletted = counts.filter { $0.value >= Self.fewestBullets }.keys
        var broken = text
        for bullet in bulletted { broken = broken.replacingOccurrences(of: " " + bullet, with: "\n" + bullet) }
        // A different emoji before each item ("🧂 salt 🌶️ 1 tsp cayenne").
        let before = text.components(separatedBy: "\n").filter { $0.first.map { $0.isNumber } ?? false }.count
        guard matches.count >= Self.fewestBullets, before >= Self.fewestBullets else { return broken }
        return RecipeLineText.replacing(#"\s+(?="# + Self.emoji + #"\s*\p{Ll})"#, in: broken, with: "\n", caseless: false)
    }

    /// Breaks before each " ~ " of a list that uses it, and before each " - " of one that does.
    private func dashBullets(_ text: String) -> String {
        var broken = text
        broken = RecipeLineText.replacing(#"\s+(?=~[ \t]*"# + Self.amount + ")", in: broken, with: "\n", caseless: false)
        let listed = dashBreaks(broken).count
        return broken.split(separator: "\n", omittingEmptySubsequences: false).map { dashItems(String($0), listed: listed) }
            .joined(separator: "\n")
    }

    /// `line` broken at its dashes: every one in a list that uses them (`listed` of them in the caption), else
    /// those before an amount. Never in a list written food first ("Dal – 1 cup Onion – 1 medium").
    private func dashItems(_ line: String, listed: Int) -> String {
        let dashes = dashBreaks(line)
        guard !dashes.isEmpty, !isFoodFirst(line, dashes: dashes) else { return line }
        let isList = listed >= Self.fewestBullets || line.hasPrefix("- ")
        var result = ""
        var cursor = line.startIndex
        for dash in dashes where isList || opensAmount(line, after: dash.upperBound) {
            result += line[cursor..<dash.lowerBound] + "\n- "
            cursor = dash.upperBound
        }
        return result + line[cursor...]
    }

    /// Whether a line's dashes stand between a food and its amount: it opens with a food and ends on an amount.
    private func isFoodFirst(_ line: String, dashes: [Range<String.Index>]) -> Bool {
        guard let first = line.first, first.isLetter, let last = dashes.last, opensAmount(line, after: last.upperBound) else { return false }
        if dashes.count == 1 { return RecipeTrailingAmount.first(line, languages: languages) != nil }
        return !RecipeLineSeveral.holdsFood(String(line[last.upperBound...]), languages: languages)
    }

    /// Where " - " stands between items: outside brackets and never inside a range ("30g - 45g", "4 - 5").
    private func dashBreaks(_ text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for range in RecipeLineText.ranges(of: #"(?<=\S) ++[-–—] *+(?=\S)|(?<=\n)[-–—] ++(?=\S)"#, in: text, limit: RecipePostCaption.maxLines) {
            guard !isInBrackets(text, at: range.lowerBound) else { continue }
            let hasSpace = text[range].last == " "
            let before = text[..<range.lowerBound].suffix(Self.longestWord).split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
            let after = text[range.upperBound...].prefix { !$0.isWhitespace }
            // "-chopped" is a note; "- chopped" may be an item.
            guard hasSpace || RecipePostCaption.opensWithNumber(String(after)) else { continue }
            if isRange(before, String(after)) || isFigure(before, String(after)) || Self.noteOpeners.contains(RecipePostCaption.bare(String(after))) { continue }
            found.append(range)
        }
        return found
    }

    /// Longest word looked at before a dash.
    private static let longestWord = 40

    /// Words a note behind a dash opens with ("2/3 cup sugar - I use palm sugar", "Salt – to taste"). FROZEN.
    static let noteOpeners: Set<String> = ["to", "as", "for", "optional", "the", "i", "or", "about", "approx", "approximately", "not", "see", "you", "we", "this", "it", "plus", "if"]

    private func isRange(_ before: String, _ after: String) -> Bool {
        guard RecipePostCaption.opensWithNumber(before), RecipePostCaption.opensWithNumber(after) else { return false }
        let own = RecipePostCaption.bare(String(before.drop { RecipePostCaption.isNumberCharacter($0) }))
        let other = RecipePostCaption.bare(String(after.drop { RecipePostCaption.isNumberCharacter($0) }))
        return own.isEmpty || own == other
    }

    /// "Protein – 11g", "Calories per serve – 412 kcal": a macro's figure, no item.
    private func isFigure(_ before: String, _ after: String) -> Bool {
        let word = RecipePostCaption.bare(before)
        return RecipePostCaption.opensWithNumber(after) && (RecipeLineNoise.macroWords.contains(word) || ["serve", "serving", "recipe", "portion"].contains(word))
    }

    private func opensAmount(_ text: String, after index: String.Index) -> Bool {
        RecipePostCaption.opensWithNumber(String(text[index...].prefix(8)))
    }

    private func isInBrackets(_ text: String, at index: String.Index) -> Bool {
        var depth = 0
        for character in text[..<index].reversed().prefix(240) {
            if character == "\n" { break }
            if character == ")" { depth -= 1 }
            if character == "(" { depth += 1 }
        }
        return depth > 0
    }

    /// A part's name before its dash list, when the same name heads its steps too ("Relish - 2 cups peppers
    /// …", later "Relish - Simmer the peppers"), as a line of its own.
    private func dashNames(_ text: String) -> String {
        var lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let next = { (index: Int) -> Bool in lines.indices.contains(index + 1) && lines[index + 1].hasPrefix("- ") }
        var names: [String: Int] = [:]
        for index in lines.indices where next(index) {
            for name in endings(of: lines[index]) { names[RecipeBareHeadings.key(name), default: 0] += 1 }
        }
        for index in lines.indices where next(index) {
            guard let name = endings(of: lines[index]).first(where: { (names[RecipeBareHeadings.key($0)] ?? 0) >= 2 }), name.count < lines[index].count else { continue }
            let head = lines[index].dropLast(name.count).trimmingCharacters(in: .whitespaces)
            lines[index] = head + "\n" + name
        }
        return lines.joined(separator: "\n")
    }

    /// The capitalised phrases `line` ends with, longest first.
    private func endings(of line: String) -> [String] {
        let words = RecipeLineText.replacing(#"\s*\([^()]*\)\s*:?\s*$|\s*:\s*$"#, in: line, with: "", caseless: false).split(separator: " ").map(String.init)
        var endings: [String] = []
        for count in 1...4 where words.count >= count {
            let tail = words.suffix(count)
            guard tail.allSatisfy({ $0.first?.isUppercase == true && $0.allSatisfy { $0.isLetter || $0 == "'" || $0 == "’" } }) else { break }
            let phrase = tail.joined(separator: " ")
            guard let range = line.range(of: phrase, options: .backwards) else { continue }
            endings.append(String(line[range.lowerBound...]))
        }
        return endings.reversed()
    }

    // MARK: - Part names

    /// `line` broken around the names that head its parts: "Toppings: 1 cup …", "MARINADE 1 lb …", "The
    /// sauce - 1 cup …". A food before its amount ("Soy sauce: 3 tbsp Honey") is no name.
    private func labelled(_ line: String) -> [String] {
        // The next part's name, run on behind the last item of the one before ("Fresh rosemary Garnish:").
        var text = RecipeLineText.replacing(#"^(?!(?:For|Para|Per|F[uü]r|Pour|Ingredients|Directions|Instructions|Method|To)\s)(?=.*(?:^|\s)[\p{Ll}\d])(.*?(?:^|\s)(?:\p{Ll}[\p{L}-]*|[\p{L} ]*\)))\s+(\p{Lu}[\p{L}'’&]*(?:\s+(?:\p{Lu}[\p{L}'’&]*|and|&|of|the)){0,4}(?:\s*\([^()]{0,30}\))?\s*:)$"#, in: line, with: "$1\n$2", caseless: false)
        let patterns = [
            #"(?<![\p{L}\p{N}])((?:\p{Lu}[\p{L}'’&]*)(?:\s+(?:\p{Lu}[\p{L}'’&]*|and|&|of|the|serve|assemble|finish)){0,4}(?:\s*\([^()]{0,30}\))?\s*:)\s*(?=(?:-\s)?[\d¼½¾⅓⅔⅛.]|\p{L})"#,
            #"(?<![\p{L}\p{N}])((?:"# + Self.sectionOpeners + #")\s*(?:👇|⬇|[-–—])?[\x{FE0F}\x{1F3FB}-\x{1F3FF}]*)\s*(?="# + Self.amount + ")"
        ]
        for (index, pattern) in patterns.enumerated() {
            let names = RecipeLineText.ranges(of: pattern, group: 1, in: text, limit: RecipePostCaption.maxLines)
            let wholes = RecipeLineText.ranges(of: pattern, in: text, limit: RecipePostCaption.maxLines)
            for (range, whole) in zip(names, wholes).reversed() {
                let name = String(text[range])
                guard index == 1 ? isFreeName(text, at: range.lowerBound) : isPartLabel(name, before: String(text[whole.upperBound...]), in: text, at: range.lowerBound) else { continue }
                let heading = index == 1 ? RecipeLineText.withoutTrailingMarks(name) + ":" : name
                text.replaceSubrange(whole, with: "\n" + heading + "\n")
            }
        }
        return text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Names that head a part with no colon before an amount, as a pattern. FROZEN.
    static let sectionOpeners = #"MARINADE|SAUCE|DRESSING|TOPPINGS?|FILLING|CRUST|DOUGH|GLAZE|SLAW|GRAVY|GARNISH|BATTER|FROSTING|SALAD|Marinade|Dressing|Toppings?|Filling|Crust|Dough|Glaze|Slaw|Gravy|Garnish|Batter|Frosting|To serve|To assemble|For serving|The (?:sauce|chicken|marinade|dressing|filling|topping|beef|salad)"#

    /// Whether a name with no colon stands free: at the start, or after a word in lower case or a mark.
    private func isFreeName(_ text: String, at index: String.Index) -> Bool {
        guard let before = text[..<index].split(whereSeparator: \.isWhitespace).last else { return true }
        return before.first.map { !$0.isUppercase } ?? true
    }

    /// Whether a capitalised word before a colon names a part: a food follows its amount, or no amount does
    /// and the name is one recipes use.
    private func isPartLabel(_ label: String, before rest: String, in text: String, at index: String.Index) -> Bool {
        let name = LanguagePack.folded(label.trimmingCharacters(in: CharacterSet(charactersIn: ": ")))
        guard !RecipeLineSeveral.labels.contains(name), RecipeSectionHeadings.reading(of: label) == nil, !RecipeLineNoise.isMacroLabel(name),
              !PastedRecipeReader.servingWords.contains(name), !name.hasSuffix("time"), !name.hasSuffix("tip") else { return false }
        let tokens = rest.split(separator: " ").prefix(5).map(String.init)
        guard let first = tokens.first else { return false }
        if first == "-" { return true }
        let isKnown = RecipeBareHeadings.sectionWords.contains(name) || name.hasPrefix("for ")
        guard RecipePostCaption.opensWithNumber(first) else { return isKnown }
        let glued = !RecipePostCaption.isBareNumber(first)
        let isUnit = tokens.indices.contains(1) && units.contains(RecipePostCaption.bare(tokens[1]))
        guard !tokens.indices.contains(1) || !RecipePostCaption.notAmountFollowers.contains(RecipePostCaption.bare(tokens[1])) else { return false }
        let food = tokens.dropFirst(glued ? 1 : (isUnit ? 2 : 1)).first
        guard let food, food.first?.isLowercase == true else { return isKnown && food?.first?.isLetter == true }
        return true
    }

    // MARK: - Cutting

    /// Where a line stands.
    private enum Place { case opening, ingredients, steps, after }

    /// The pieces cut by where they stand.
    private func cut(_ pieces: [String]) -> [String] {
        let hasSteps = pieces.contains { RecipeSectionHeadings.reading(of: $0)?.kind == .steps }
            || pieces.contains { PastedRecipeReader.numberedStep($0) != nil }
        var lines: [String] = []
        var place = Place.opening
        var steps: [String] = []
        for piece in pieces {
            if let heading = RecipeSectionHeadings.reading(of: piece), heading.rest.isEmpty || heading.kind == .notes {
                (lines, steps) = (lines + method(steps), [])
                // An inline note is its own line only.
                guard heading.rest.isEmpty || heading.kind != .notes else { lines.append(piece); continue }
                place = heading.kind == .ingredients ? .ingredients : heading.kind == .steps ? .steps : .after
                lines.append(piece)
            } else if place == .after, PastedRecipeReader.numberedStep(piece) == nil {
                lines.append(piece)
            } else if RecipeSectionHeadings.isStepGroup(piece) {
                (lines, steps) = (lines + method(steps) + [piece], [])
                place = .steps
            } else if place == .steps {
                steps.append(contentsOf: RecipePostCaption.dashSteps(piece))
            } else if piece.hasSuffix(":"), !RecipeWebImporter.startsWithAmount(piece) {
                if !lines.isEmpty, place == .opening, PastedRecipeReader.wordCount(piece) <= RecipeBareHeadings.maxWords { place = .ingredients }
                lines.append(piece)
            } else {
                lines.append(contentsOf: listLines(piece, place: place, hasSteps: hasSteps))
            }
        }
        let cut = (lines + method(steps)).map { trimmed($0) }.filter { !$0.isEmpty }
        return hasSteps ? cut : RecipeToldParagraph.withTakenFoods(cut, languages: languages)
    }

    /// A run-on method as its steps: one paragraph of several sentences has lost its breaks, so each is a step.
    private func method(_ steps: [String]) -> [String] {
        let said = steps.filter { !RecipeLineNoise.isRequest($0) && !RecipeLineNoise.isMacros($0) && PastedRecipeReader.servingsCount(in: LanguagePack.folded($0)) == nil }
        guard said.count == 1, let only = said.first, PastedRecipeReader.numberedStep(only) == nil else { return steps }
        let cut = RecipeMethodSteps.paragraph(RecipeLineNoise.withoutTrailingRequest(only), isRunOn: true)
        return cut.count < 2 ? steps : steps.flatMap { $0 == only ? cut : [$0] }
    }

    /// A line before the steps, cut into its ingredients, or into an opening's lines.
    private func listLines(_ piece: String, place: Place, hasSteps: Bool) -> [String] {
        guard !RecipeLineNoise.isMacros(piece), !RecipeLineNoise.isRequest(piece), !isNumbered(piece),
              PastedRecipeReader.servingsCount(in: LanguagePack.folded(piece).trimmingCharacters(in: CharacterSet(charactersIn: ": "))) == nil else { return [piece] }
        let line = piece.hasPrefix("- ") ? String(piece.dropFirst(2)) : piece
        if place == .ingredients, let method = methodBehindList(line) { return method }
        let listed = RecipePostCaption.listedApart(line)
        guard listed.count == 1 else { return listed.flatMap { tailApart($0) } }
        if let bracketed = bracketedItems(line) { return bracketed.flatMap { tailApart($0) } }
        if !hasSteps, isTold(line) { return RecipePostCaption.sentences(line).flatMap { verbsApart($0) }.map { withListCommas($0) } }
        if place == .opening, !holdsList(line) { return openingLines(line) }
        let spoken = place == .ingredients && (RecipePostCaption.opensWithNumber(line) || SubjectiveMeasure.reading(of: line) != nil) ? RecipeLineText.replacing(Self.writersWords, in: line, with: "\n", caseless: false) : line
        let items = spoken.split(whereSeparator: \.isNewline).flatMap { amountItems(String($0), place: place) }
        // "Party Sangria (fills a big jug) 1 bottle …": what stands before a line's first amount in the opening is its title, whole.
        let isTitled = place == .opening && items.first.map { !RecipePostCaption.opensWithNumber($0) && isBareTitle($0) } ?? false
        return items.enumerated().flatMap { isTitled && $0.offset == 0 ? [$0.element] : tailApart($0.element) }.flatMap { unmeasuredApart($0) }
    }

    /// Whether a piece is a title and nothing else: no sentence's end or dash in it, and no word a step opens with
    /// ("Party Sangria (fills a big jug)", never "Tortilla española — Peel and slice").
    private func isBareTitle(_ piece: String) -> Bool {
        !piece.contains { ".!?:;—–".contains($0) } && !piece.contains(" - ")
            && !tokens(of: piece).dropFirst().contains { RecipeLineKind.opensStep(RecipePostCaption.bare($0)) && $0.first?.isUppercase == true }
    }

    /// A method run on behind a list as its sentences, a step each; nil for any other line.
    private func methodBehindList(_ line: String) -> [String]? {
        let words = tokens(of: line)
        guard words.count >= 6, RecipePostCaption.amountStarts(words).isEmpty, let first = words.first, first.first?.isUppercase == true else { return nil }
        let word = LanguagePack.folded(first).trimmingCharacters(in: .punctuationCharacters)
        let method = RecipeMethodSteps.paragraph(RecipeLineNoise.withoutTrailingRequest(line), isRunOn: true)
        return RecipeLineKind.plainVerbs.contains(word) && startsSentence(words, word: word) && method.count >= 2 ? method : nil
    }

    /// Where the writer speaks in a list ("I used extra ground cumin", "Also I usually …"). FROZEN.
    static let writersWords = #"\s+(?=Also,? I (?:added|used|wanted|usually)\b)|(?<!Also)(?<!Also,)\s+(?=I (?:added|used|usually)\b)"#

    /// A told sentence with a comma before each item of its list ("stir 1 cup yogurt (240g), 2 green peppers").
    private func withListCommas(_ sentence: String) -> String {
        let tokens = tokens(of: sentence)
        let starts = RecipePostCaption.amountStarts(tokens)
        var words: [String] = []
        for (index, token) in tokens.enumerated() {
            if starts.contains(index), let last = words.last, let end = last.last, end.isLetter || end == ")" {
                let word = LanguagePack.folded(last)
                if !RecipeNarrative.stopWords.contains(word), !RecipeNarrative.takingVerbs.contains(word), starts.contains(where: { $0 < index }) { words[words.count - 1] += "," }
            }
            words.append(token)
        }
        return words.joined(separator: " ")
    }

    private func isNumbered(_ piece: String) -> Bool {
        PastedRecipeReader.numberedStep(piece) != nil || RecipePostCaption.isStepNumber(piece.split(separator: " ").first.map(String.init) ?? "")
    }

    /// Whether a stretch is told in sentences: its first amount stands behind a verb that takes it, and so
    /// does another.
    private func isTold(_ line: String) -> Bool {
        let tokens = tokens(of: line)
        let starts = RecipePostCaption.amountStarts(tokens).sorted()
        guard let first = starts.first, first > 0 else { return false }
        let led = starts.filter { start in
            guard start > 0 else { return false }
            return tokens[max(0, start - 2)..<start].contains { word in
                let plain = LanguagePack.folded(word).trimmingCharacters(in: .punctuationCharacters)
                return RecipeNarrative.takingVerbs.contains(plain) && plain != "with" && plain != "along"
            }
        }
        return led.contains(first) && (led.count >= 2 || line.contains(". "))
    }

    /// Whether a stretch with no heading lists ingredients: two measured amounts, or a dense run of counted things.
    private func holdsList(_ line: String) -> Bool {
        let tokens = tokens(of: line)
        let starts = RecipePostCaption.amountStarts(tokens)
        let measured = starts.filter { RecipePostCaption.isMeasured(tokens, at: $0, units: units) }.count
        let isDense = starts.count >= 3 && tokens.count <= starts.count * RecipePostCaption.wordsPerListedAmount
        return measured >= 2 || isDense || (measured == 1 && starts.contains(0) && starts.count == 1)
    }

    /// An opening's lines: its title ends at the emoji after it, and a title stands apart from the sentence
    /// before it.
    private func openingLines(_ line: String) -> [String] {
        let apart = RecipeLineText.replacing(#"(?<=\S)(\s*"# + Self.emoji + #")\s+(?=[\p{Lu}\d(])"#, in: line, with: "$1\n", caseless: false)
        let titled = RecipeLineText.replacing(#"^((?:\p{Lu}[\p{L}'’&-]*|and|with|of)(?:\s+(?:\p{Lu}[\p{L}'’&-]*|and|with|of|in|the|&)){1,7})\s+(?=(?:This|These|Now|So|I|I['’]m|I['’]ve|My|We|Here|If|When|Who|You|It['’]s|That|Saw|Had|Made)\s+[\p{Ll}])"#, in: apart, with: "$1\n", caseless: false)
        let credited = RecipeLineText.replacing(#"\s+(?=(?:Recipe|Credit|Inspired) (?:by|from|to) @)"#, in: titled, with: "\n", caseless: false)
        return credited.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { piece -> [String] in
            let sentences = RecipePostCaption.sentences(piece)
            guard piece.count > RecipeNameLine.maxWholeCharacters, sentences.count >= 2, let title = sentences.last,
                  RecipeNameLine.isTitle(title), RecipeNameLine.isCapitalised(title) else { return [piece] }
            return [sentences.dropLast().joined(separator: " "), title]
        }
    }

    private func tokens(of line: String) -> [String] {
        line.split(separator: " ", omittingEmptySubsequences: true).prefix(RecipePostCaption.maxTokens).map(String.init)
    }

    // MARK: - Items

    /// `line` broken before each new amount, or after each one in a list written food first.
    private func amountItems(_ line: String, place: Place) -> [String] {
        let tokens = tokens(of: line)
        let numbers = withOwnFoods(RecipePostCaption.amountStarts(tokens).subtracting(heldStarts(tokens)), tokens)
        let starts = numbers.union(wordStarts(tokens))
        guard !starts.isEmpty else { return [line] }
        // One amount, at the end of the line: it belongs to the food before it.
        if numbers.count <= 1, !numbers.contains(0), RecipeTrailingAmount.first(line, languages: languages) != nil { return [line] }
        if let foodFirst = foodFirstItems(tokens, starts: numbers) { return foodFirst }
        var lines: [String] = []
        var current: [String] = []
        for (index, token) in tokens.enumerated() {
            if starts.contains(index), !current.isEmpty, !(numbers.contains(index) && (holds(current) || isOtherAmount(of: current, tokens, at: index))) {
                lines.append(current.joined(separator: " "))
                current = []
            }
            current.append(token)
        }
        if !current.isEmpty { lines.append(current.joined(separator: " ")) }
        return lines
    }

    /// `numbers` with an amount that closes its food moved to that food ("…, 100 g feta, salt 1 tsp."): behind a comma, a food
    /// in a few words and its measured amount, and nothing more.
    private func withOwnFoods(_ numbers: Set<Int>, _ tokens: [String]) -> Set<Int> {
        var moved = numbers
        for start in numbers where start >= 2 {
            guard RecipePostCaption.isMeasured(tokens, at: start, units: units) else { continue }
            let isGlued = tokens[start].contains(where: \.isLetter)
            let end = isGlued ? start : start + 1
            guard end == tokens.count - 1 || (tokens.indices.contains(end) && ",.;".contains(tokens[end].last ?? " ")),
                  let comma = tokens[..<start].lastIndex(where: { ",;".contains($0.last ?? " ") }) else { continue }
            let words = tokens[(comma + 1)..<start]
            let bare = words.map { RecipePostCaption.bare($0) }
            guard !words.isEmpty, words.count <= Self.mostOwnWords, !words.contains(where: { $0.contains(where: \.isNumber) }), !bare.allSatisfy({ RecipeLineFoods.preparation.contains($0) || RunOnFoodFirst.joiners.contains($0) }),
                  !RecipeLineNoise.macroWords.contains(bare[0]), !RecipeLineKind.opensStep(bare[0]), !RunOnFoodFirst.joiners.contains(bare[bare.count - 1]) else { continue }
            moved.remove(start)
            moved.insert(comma + 1)
        }
        return moved
    }

    /// Most words of a food before the amount that closes it.
    private static let mostOwnWords = 3

    /// Whether the amount at `index` is another of the food still to come: the words so far are an amount alone, and
    /// one of the two is measured ("1 lb" before "450g mince", "1 stick /" before "113 g butter").
    private func isOtherAmount(of words: [String], _ tokens: [String], at index: Int) -> Bool {
        let isMeasured = { (start: Int, all: [String]) -> Bool in
            let glued = RecipePostCaption.bare(String(all[start].drop(while: { RecipePostCaption.isNumberCharacter($0) })))
            let unit = glued.isEmpty && all.indices.contains(start + 1) ? RecipePostCaption.bare(all[start + 1]) : glued
            return RecipeUnit.englishSpellings[unit] != nil
        }
        return words.count <= Self.maxAmountWords && (isMeasured(0, words) || isMeasured(index, tokens)) && RecipeTwoAmounts.isAmountAlone(words, languages: languages)
    }

    /// Most words of an amount alone.
    private static let maxAmountWords = 8

    /// Whether the words so far hold the amount after them: "juice of", "zest of", "about".
    private func holds(_ words: [String]) -> Bool {
        let tail = words.suffix(2).map { RecipePostCaption.bare($0) }
        return tail == ["juice", "of"] || tail == ["zest", "of"] || tail == ["juice", "from"]
    }

    /// Amounts that are the size of the package before them ("1 can (15 oz)", "2 14oz cans"): no item starts there.
    private func heldStarts(_ tokens: [String]) -> Set<Int> {
        var held: Set<Int> = []
        var ended: Int?
        for index in tokens.indices.dropFirst() {
            if Self.endsSentence(tokens[index - 1]) { ended = index - 1 }
            guard RecipePostCaption.opensWithNumber(tokens[index]) else { continue }
            let before = RecipePostCaption.bare(tokens[index - 1])
            // "1 cup minus 2 tbsp", "2 latas de 400 g", "plus 1/3 cup for rolling".
            let isPart = Self.partWords.contains(before) || RecipeLineSeveral.isForPurpose(tokens[index...].prefix(Self.mostPurposeWords).joined(separator: " "))
            // "enough for 2", "bake 30 min at 200": what a caption ends on is no amount of a food.
            let isEnd = RecipePostCaption.isBareNumber(tokens[index]) && RunOnFoodFirst.notAmountOpeners.contains(before) && !tokens[(index + 1)...].contains { !$0.hasPrefix("#") && $0.contains(where: { $0.isLetter || $0.isNumber }) }
            if isEnd || isMacro(tokens, at: index, behind: before) || before == "-" || before == "each" || isPart || isSaid(tokens, at: index, behind: ended) { held.insert(index) }
        }
        return held
    }

    /// Whether a figure is a macro's ("protein 25g", "calories: 310").
    private func isMacro(_ tokens: [String], at index: Int, behind word: String) -> Bool {
        guard RecipeLineNoise.macroWords.contains(word), tokens[index - 1].last.map({ $0.isLetter || $0 == ":" }) ?? false else { return false }
        return ["kcal", "calories", "cal", "cals"].contains(word) || RecipeLineText.has(#"^\d[\d.,]*\s?(?:g|mg)\W*$"#, in: tokens[index]) || (tokens.indices.contains(index + 1) && ["g", "mg"].contains(RecipePostCaption.bare(tokens[index + 1])))
    }

    /// Words that hold the amount behind them to the food of the one before. FROZEN.
    static let partWords: Set<String> = ["minus", "less", "menos", "de", "di", "da", "del"]
    /// How many words behind an amount say what it is for.
    private static let mostPurposeWords = 8

    /// Words an amount inside a sentence stands behind ("shape into 3 oz rounds").
    static let sayingWords: Set<String> = [
        "into", "for", "at", "to", "about", "with", "in", "the", "another", "remaining", "reserved", "until", "by", "per", "extra", "than", "your", "over", "under", "from", "on", "of", "add", "use", "every", "least", "minimum", "only", "other", "last", "first", "a"
    ]

    /// Whether the amount at `index` is said inside a sentence of a method, and opens no ingredient: a sentence ended
    /// before it, and the one it stands in opens as an instruction or leads up to it.
    private func isSaid(_ tokens: [String], at index: Int, behind ended: Int?) -> Bool {
        guard let ended, ended + 1 < index, let last = tokens[..<index].last else { return false }
        let opener = LanguagePack.folded(tokens[ended + 1]).trimmingCharacters(in: .punctuationCharacters)
        let verb = LanguagePack.folded(last).trimmingCharacters(in: .punctuationCharacters)
        // "uncover 15 more": a step's verb straight before a figure of nothing measured, and no food's word.
        let isTold = !RecipePostCaption.isMeasured(tokens, at: index, units: units) && (RecipeLineKind.opensStep(verb) || RecipeLineKind.instructionVerbs.contains(verb)) && !RecipeLineKind.eitherVerbs.contains(verb)
        return isTold || RecipeLineKind.opensStep(opener) || Self.sayingWords.contains(RecipePostCaption.bare(last))
    }

    /// Whether a word ends a sentence: a mark that no unit, figure or abbreviation carries.
    private static func endsSentence(_ token: String) -> Bool {
        guard token.utf8.contains(where: { $0 == 0x2E || $0 == 0x21 || $0 == 0x3F }) else { return false }
        let bare = token.trimmingCharacters(in: CharacterSet(charactersIn: ")]}\"'”’"))
        guard let mark = bare.last, ".!?".contains(mark) else { return false }
        let word = LanguagePack.folded(String(bare.dropLast()))
        return mark != "." || !(RecipeMethodSteps.abbreviations.contains(word) || word.isEmpty || word.last?.isNumber ?? true || word.last == ".")
    }

    /// Where an item opens on a measure by eye or a seasoning: "Pinch of salt", "Dash Of Cayenne", "salt to
    /// taste", "juice of 1 lime".
    private func wordStarts(_ tokens: [String]) -> Set<Int> {
        var starts: Set<Int> = []
        var depth = 0
        for index in tokens.indices {
            defer { depth = max(0, depth + tokens[index].reduce(0) { $0 + ($1 == "(" ? 1 : ($1 == ")" ? -1 : 0)) }) }
            guard index > 0, depth == 0 else { continue }
            let word = RecipePostCaption.bare(tokens[index]), next = tokens.indices.contains(index + 1) ? RecipePostCaption.bare(tokens[index + 1]) : ""
            let before = RecipePostCaption.bare(tokens[index - 1])
            guard !["a", "an", "the", "of", "with", "and", "or", "&", "good", "generous", "small", "big", "healthy", "few", "each", "a few"].contains(before), !RecipePostCaption.isBareNumber(tokens[index - 1]) else { continue }
            // "1 thumb-sized knob of ginger", "3 leafy sprigs of tarragon": the size of what is counted.
            let isCounted = (max(0, index - Self.mostSizeWords)..<index).contains { start in
                RecipePostCaption.opensWithNumber(tokens[start]) && RecipePostCaption.isBareNumber(tokens[start]) && start + 1 < index && tokens[(start + 1)..<index].allSatisfy { !$0.hasSuffix(",") && !units.contains(RecipePostCaption.bare($0)) } && !tokens[(start + 1)..<index].contains { RecipeLineSeveral.isListed(RecipePostCaption.bare($0)) }
            }
            guard !isCounted else { continue }
            let isMeasure = SubjectiveMeasure.words[word] != nil && (next == "of" || (tokens[index].first?.isUppercase == true && SubjectiveMeasure.verbWords.contains(word) && !PastedRecipeReader.methodWords.contains(next)))
            let isFew = word == "few" && SubjectiveMeasure.words[next] != nil
            let isJuice = (word == "juice" || word == "zest") && next == "of"
            // "salt and let it rest": what is said of the salt, and no seasoning.
            let isSeasoning = ["to", "pepper"].contains(next) || (["&", "and"].contains(next) && tokens.indices.contains(index + 2) && Self.peppers.contains(RecipePostCaption.bare(tokens[index + 2])))
            let isSalt = word == "salt" && isSeasoning && !["sea", "kosher", "garlic", "celery", "tsp", "tbsp", "teaspoon"].contains(before) && !units.contains(before)
            if isMeasure || isFew || isJuice || isSalt || opensByEye(word, next: next, before: before) { starts.insert(index) }
            let third = tokens.indices.contains(index + 2) ? RecipePostCaption.bare(tokens[index + 2]) : ""
            if word == "a", SubjectiveMeasure.words[next] != nil || (next == "few" && SubjectiveMeasure.words[third] != nil) { starts.insert(index) }
        }
        return starts
    }

    /// What stands behind "salt and" in a seasoning. FROZEN.
    static let peppers: Set<String> = ["pepper", "black", "white", "freshly", "fresh", "ground", "cracked", "some", "a", "lots"]

    /// Most words between a count and the measure it counts.
    private static let mostSizeWords = 4

    /// Whether a measure by eye with no "of" opens an item behind a food ("1 tablespoon tamari handful basil").
    private func opensByEye(_ word: String, next: String, before: String) -> Bool {
        guard ["handful", "handfuls", "bunch", "pinch"].contains(word), before.count > 2, !next.isEmpty, !RecipePostCaption.opensWithNumber(next) else { return false }
        return !units.contains(before) && !RecipeLineFoods.preparation.contains(before) && !RecipeLineFoods.joins.contains(before) && SubjectiveMeasure.sizeWords.contains(before) == false
            && PastedRecipeReader.methodWords.contains(next) == false
    }

    /// Foods a list names last and with no amount, as a pattern. FROZEN.
    static let trailingFoods = #"(?:sesame seeds?|cilantro|green onions?|spring onions?|scallions?|chives|parsley|(?:thai )?basil(?: leaves)?|dill|mint(?: leaves)?|(?:lime|lemon) wedges|chill?i flakes|red pepper flakes|salt (?:and|&|\+) pepper|cooking spray)"#
    /// Words that belong to the food behind them, so no item ends there. FROZEN.
    static let bindingWords: Set<String> = [
        "white", "black", "raw", "fresh", "virgin", "extra", "light", "dark", "large", "small", "medium", "cooked", "italian", "flat", "leaf", "curly", "holy", "sweet", "thai", "ground", "hot", "good", "more", "bunch", "handful", "handfuls",
        "sprigs", "sprig", "pinch", "head", "stalks", "stalk", "of", "with", "or", "in", "and", "&", "+", "leftover", "day-old", "cold", "warm", "red", "green", "dry", "dried", "mixed", "unsalted", "salted", "few", "some", "de", "del", "con", "y"
    ]

    /// Foods that stand two or more together behind the last measured one, as a pattern. FROZEN.
    static let toppingFoods = #"(?:salsa|hot sauce|sour cream|avocado|cilantro|cheese|lettuce|tomato(?:es)?|onions?|guacamole|guac|limes?|olive oil|parsley|basil|sesame seeds|soy sauce|ketchup|mustard|mayo|pickles|jalape[nñ]os?|sriracha|green onions?|chives)"#

    /// An item with two foods or more with no amount run on behind it ("1 cup cheddar salsa hot sauce"), each on
    /// its own; nil for any other.
    private func toppingsApart(_ line: String) -> [String]? {
        guard RecipePostCaption.opensWithNumber(line) else { return nil }
        let text = RecipeLineText.withoutTrailingMarks(line)
        guard let found = RecipeLineText.groups("^(.+?\\S)((?:\\s+" + Self.toppingFoods + "){2,})$", in: text), let head = found[1], let tail = found[2] else { return nil }
        let before = RecipePostCaption.bare(head.split(separator: " ").last.map(String.init) ?? "")
        guard !Self.bindingWords.contains(before), !RecipeLineFoods.preparation.contains(before), !units.contains(before), RecipeLineSeveral.holdsFood(head, languages: languages) else { return nil }
        let foods = RecipeLineText.replacing("\\s+(" + Self.toppingFoods + ")(?=\\s|$)", in: tail, with: "\u{1E}$1").split(separator: "\u{1E}").map { $0.trimmingCharacters(in: .whitespaces) }
        return [head] + foods.filter { !$0.isEmpty }
    }

    /// An item with a food of its own run on behind it ("200g jasmine rice sesame seeds", "1 lime cooked
    /// jasmine rice, for serving"), as the two; any other as it is.
    private func unmeasuredApart(_ line: String) -> [String] {
        guard RecipePostCaption.opensWithNumber(line) || SubjectiveMeasure.reading(of: line, inList: true) != nil else { return [line] }
        if let toppings = toppingsApart(line) { return toppings }
        let patterns = [
            #"\s+(?="# + Self.trailingFoods + #"\s*(?:$|[,+&(]|and\b|to\b|for\b))"#,
            #"\s+(?=(?:cooked|toasted|steamed|crushed|crusty|warm|extra|grilled|pickled|shredded|grated|chopped|sliced|lime|lemon)\s+\p{L}[\p{L} ]{2,30},?\s+(?:to|for)\s+(?:serve|serving|garnish|garnishing|top|topping)\W*$)"#
        ]
        for pattern in patterns {
            for range in RecipeLineText.ranges(of: pattern, in: line, caseless: true, limit: 4) {
                guard !isInBrackets(line, at: range.lowerBound) else { continue }
                let head = String(line[..<range.lowerBound])
                let before = RecipePostCaption.bare(head.split(separator: " ").last.map(String.init) ?? "")
                guard !before.isEmpty, !head.hasSuffix(","), !Self.bindingWords.contains(before), !RecipeLineFoods.preparation.contains(before), !RecipeLineFoods.adverbs.contains(before),
                      !units.contains(before), RecipeLineSeveral.holdsFood(head, languages: languages) else { continue }
                return [head, String(line[range.upperBound...])]
            }
        }
        return [line]
    }

    /// A list written food first ("Garlic - 4 cloves Soy sauce: 3 tbsp Honey 2 tbsp"), each item ending with
    /// its amount; nil for any other. It opens with a food, ends on an amount, and most amounts are followed
    /// by a capital.
    private func foodFirstItems(_ tokens: [String], starts: Set<Int>) -> [String]? {
        guard starts.count >= 2, !starts.contains(0), let first = tokens.first?.first, first.isLetter else { return nil }
        var ends: [Int] = []
        for start in starts.sorted() {
            var end = start + 1
            // R2: an amount is a number, a unit and a bracket.
            for _ in 0..<3 where tokens.indices.contains(end) && (RecipePostCaption.isBareNumber(tokens[end]) || units.contains(RecipePostCaption.bare(tokens[end])) || tokens[end].hasPrefix("(")
                || ["medium", "large", "small", "cloves", "chopped", "diced"].contains(RecipePostCaption.bare(tokens[end]))) { end += 1 }
            if tokens.indices.contains(end - 1), tokens[end - 1].hasPrefix("("), !tokens[end - 1].hasSuffix(")") {
                while end < tokens.count, !tokens[end - 1].hasSuffix(")") { end += 1 }
            }
            ends.append(end)
        }
        let closed = ends.filter { $0 >= tokens.count || tokens[$0].first?.isUppercase == true }.count
        guard closed * 3 >= ends.count * 2, let last = ends.last, tokens.count - last <= 3 else { return nil }
        var items: [String] = []
        var cursor = 0
        for end in ends where end > cursor {
            items.append(tokens[cursor..<min(end, tokens.count)].joined(separator: " "))
            cursor = end
        }
        if cursor < tokens.count { items.append(tokens[cursor...].joined(separator: " ")) }
        // "Salt – to taste Water – 3 cups": a food with no amount ends at its note.
        return items.flatMap { item in
            RecipeLineText.replacing(#"(\b(?:to taste|as needed))\s+(?=\p{Lu})"#, in: item, with: "$1\n", caseless: false).split(separator: "\n").map(String.init)
        }
    }

    /// A list whose every amount stands in brackets after its food ("Flour (250g) Eggs (2 medium)"), an item
    /// to each bracket; nil for any other.
    private func bracketedItems(_ line: String) -> [String]? {
        let pattern = #"(?:^|(?<=\)))\s*\p{L}[^()\d]{1,40}\(\s*\d[^()]{0,24}\)"#
        guard RecipeLineText.range(of: "^" + #"\p{L}[^()\d]{1,40}\(\s*\d[^()]{0,24}\)"#, in: line) != nil else { return nil }
        let ends = RecipeLineText.ranges(of: pattern, in: line, limit: RecipePostCaption.maxLines).map(\.upperBound)
        guard ends.count >= 2 else { return nil }
        var items: [String] = []
        var cursor = line.startIndex
        for end in ends {
            items.append(line[cursor..<end].trimmingCharacters(in: .whitespaces))
            cursor = end
        }
        let rest = line[cursor...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? items : items + [rest]
    }

    /// Adjectives from a name or a place that stand inside a food ("low fat Greek yogurt"). FROZEN.
    static let properWords: Set<String> = [
        "greek", "italian", "mexican", "dijon", "worcestershire", "parmesan", "parmigiano", "parmigiano-reggiano", "gruyere", "cheddar", "swiss", "kashmiri", "himalayan", "english", "french", "thai", "chinese", "japanese", "korean",
        "spanish", "turkish", "granny", "yukon", "roma", "philadelphia", "cajun", "old", "monterey", "jack", "colby", "bbq", "asian", "indian", "american", "cheese", "oz", "tbsp", "tsp", "cup", "cups", "gouda", "mozzarella", "ricotta", "i", "russet", "dutch",
        "medjool", "bell", "serrano", "san", "marzano", "kewpie", "shaoxing", "tabasco", "sriracha", "nutella", "oreo", "reggiano", "pecorino", "romano"
    ]

    /// An item with more run on behind it, as the item and what follows: a sentence ("2 tsp chili flakes
    /// Marinate the pork …"), or ingredients with no amounts ("20g parsley Mashed potato Olive oil").
    private func tailApart(_ line: String) -> [String] {
        let tokens = tokens(of: line)
        guard tokens.count >= 3 else { return [line] }
        let hasAmount = RecipePostCaption.opensWithNumber(tokens[0]) || SubjectiveMeasure.reading(of: line) != nil
        guard hasAmount || RecipeTrailingAmount.first(line, languages: languages) == nil else { return [line] }
        var depth = 0
        // R2: an item is so many words at most.
        for index in tokens.indices.prefix(Self.maxItemWords) {
            defer { depth = max(0, depth + tokens[index].reduce(0) { $0 + ($1 == "(" ? 1 : ($1 == ")" ? -1 : 0)) }) }
            guard index >= (hasAmount ? 2 : 1), depth == 0, let initial = tokens[index].first, initial.isUppercase else { continue }
            // "NOBODY ASKED BUT HERE GOES": a shout goes on.
            guard hasAmount || !(RecipeBareHeadings.isShouted(tokens[index]) && RecipeBareHeadings.isShouted(tokens[index - 1])) else { continue }
            let word = LanguagePack.folded(tokens[index]).trimmingCharacters(in: .punctuationCharacters)
            let before = RecipePostCaption.bare(tokens[index - 1])
            guard !tokens[index - 1].hasSuffix(":"), !RecipePostCaption.amountJoiners.contains(before), !["of", "with", "de", "in", "for", "like", "the"].contains(before) else { continue }
            let head = Array(tokens[..<index]), tail = Array(tokens[index...])
            guard holdsFood(head, hasAmount: hasAmount), hasAmount || !RecipeNameLine.isSentence(head.joined(separator: " ")) else { continue }
            if startsSentence(tail, word: word, isWhole: !hasAmount) {
                let text = RecipeLineNoise.withoutTrailingWish(RecipeLineNoise.withoutTrailingRequest(tail.joined(separator: " ")))
                let method = RecipeMethodSteps.paragraph(text, isRunOn: true)
                return [head.joined(separator: " ")] + (method.count >= 2 ? method : verbsApart(text))
            }
            guard !hasAmount || hasLowercaseFood(head), !Self.properWords.contains(word) || capitals(tail) >= 2, isUnamountedList(tail) else { continue }
            let groups = capitalisedGroups(hasAmount ? tail : tokens)
            // With no amount anywhere, capitals alone are a title-case name ("Liquid Egg Whites").
            guard hasAmount || groups.contains(where: { $0.split(separator: " ").count >= 2 && $0.split(separator: " ").last?.first?.isLowercase == true }) else { return [line] }
            return (hasAmount ? [head.joined(separator: " ")] : []) + groups
        }
        return [line]
    }

    /// Most words of an item before what is run on behind it.
    private static let maxItemWords = 60

    /// Fewest words of a sentence behind an item.
    private static let fewestSentenceWords = 4

    private func holdsFood(_ head: [String], hasAmount: Bool) -> Bool {
        let text = head.joined(separator: " ")
        if hasAmount { return RecipeLineSeveral.holdsFood(text, languages: languages) }
        return head.contains { word in
            let plain = RecipePostCaption.bare(word)
            return plain.count > 2 && !RecipeLineFoods.preparation.contains(plain) && !RecipeLineFoods.joins.contains(plain)
        }
    }

    /// Whether the words behind an item start a sentence: an instruction's verb, or enough words with a mark. Behind a word
    /// with no amount (`isWhole`) the sentence is one by itself: "Grandma's Sunday sauce. Brown …" is the rest of a title.
    private func startsSentence(_ tail: [String], word: String, isWhole: Bool = false) -> Bool {
        let rest = tail.dropFirst()
        let follows = rest.first.map { ($0.first?.isLowercase ?? false) || RecipePostCaption.opensWithNumber($0) } ?? false
        // "Shake espresso with the sugar": the verbs of `instructionVerbs` need one of a sentence's words behind them.
        let isVerb = (RecipeLineKind.opensStep(word) || RecipeLineKind.instructionVerbs.contains(word)) && follows && rest.first.map { RecipePostCaption.bare($0) } != "of"
        if isVerb, RecipeLineKind.plainVerbs.contains(word) || rest.contains(where: { PastedRecipeReader.methodWords.contains(RecipePostCaption.bare($0)) }) { return true }
        let text = tail.joined(separator: " ")
        let isLong = tail.count >= 6 && RecipeLineText.has(#"[.!?](?:\s|$)"#, in: text) && (!isWhole || (RecipeMethodSteps.sentences(text).first.map { PastedRecipeReader.wordCount($0) } ?? 0) >= Self.fewestSentenceWords)
        return isLong && rest.prefix(3).contains { $0.first?.isLowercase ?? false }
    }

    /// Whether `tokens` read as ingredients named one after another: no sentence mark anywhere.
    private func isUnamountedList(_ tokens: [String]) -> Bool {
        guard !tokens.contains(where: { $0.contains(".") || $0.contains("!") || $0.contains("?") }) else { return false }
        return capitals(tokens) >= 2 || tokens.count <= 5
    }

    private func capitals(_ tokens: [String]) -> Int { tokens.filter { $0.first?.isUppercase ?? false }.count }

    /// Whether an item's words after its amount hold a food word written in lower case.
    private func hasLowercaseFood(_ tokens: [String]) -> Bool {
        tokens.dropFirst().contains { ($0.first?.isLowercase ?? false) && !units.contains(RecipePostCaption.bare($0)) }
    }

    /// `tokens` cut before each word that opens with a capital ("Mashed potato" / "Olive oil" / "Butter").
    /// Preparation stays with the food after it, and a name's later capitals with the name.
    private func capitalisedGroups(_ tokens: [String]) -> [String] {
        var groups: [[String]] = []
        // Whether the last group so far is only preparation, and whether its last word goes on.
        var (isBarePreparation, continues) = (true, false)
        for token in tokens {
            let isOpening = token.first?.isUppercase ?? false
            let word = RecipePostCaption.bare(token)
            if groups.isEmpty || (isOpening && !isBarePreparation && !continues && !Self.properWords.contains(word)) {
                groups.append([token])
                isBarePreparation = true
            } else {
                groups[groups.count - 1].append(token)
            }
            isBarePreparation = isBarePreparation && (RecipeLineFoods.preparation.contains(word) || RecipeLineFoods.joins.contains(word) || word == "for")
            continues = ["and", "&", "or", "of", "for", "with"].contains(word)
        }
        return groups.map { $0.joined(separator: " ") }
    }

    /// A stretch of instructions cut before each capitalised verb that lost the mark before it ("15g turmeric
    /// Let it bubble for 12 minutes").
    private func verbsApart(_ line: String) -> [String] {
        let tokens = tokens(of: line)
        var pieces: [[String]] = [[]]
        for (index, token) in tokens.enumerated() {
            let word = LanguagePack.folded(token).trimmingCharacters(in: .punctuationCharacters)
            let isCapital = token.first?.isUppercase ?? false
            let nextIsLower = tokens.indices.contains(index + 1) && (tokens[index + 1].first.map { $0.isLowercase || $0.isNumber } ?? false || RecipePostCaption.opensWithNumber(tokens[index + 1]))
            let nextWord = tokens.indices.contains(index + 1) ? RecipePostCaption.bare(tokens[index + 1]) : ""
            let isVerb = RecipeLineKind.opensStep(word) && (!RecipeLineKind.foodVerbs.contains(word) || PastedRecipeReader.methodWords.contains(nextWord) || (word == "in" && ["a", "an", "another"].contains(nextWord)))
            if index > 1, isCapital, nextIsLower, isVerb, pieces[pieces.count - 1].count >= 2,
               !(tokens[index - 1].last.map { ".!?".contains($0) } ?? false) {
                pieces.append([])
            }
            pieces[pieces.count - 1].append(token)
        }
        return pieces.map { $0.joined(separator: " ") }.filter { !$0.isEmpty }
    }

    /// A line without the mark its item ended with in a list.
    private func trimmed(_ line: String) -> String {
        let cut = line.trimmingCharacters(in: .whitespaces)
        let isItem = RecipePostCaption.opensWithNumber(cut)
        let ended = isItem ? RecipeLineText.replacing(#"[\s,;|/&+]+$"#, in: cut, with: "") : RecipeLineText.replacing(#"\s*[,;|]+$"#, in: cut, with: "")
        return RecipePostCaption.unbulleted(ended)
    }
}
