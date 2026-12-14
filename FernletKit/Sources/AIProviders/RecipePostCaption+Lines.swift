// RecipePostCaption+Lines.swift
// AIProviders
//
// A caption's lines (2026-12-02). A caption that has its line breaks keeps them: only what cannot hurt is
// done to it (a heading with the list behind it, several amounts on one line apart, the tags at its end).
// Before, the marks of a run-on caption cut its good lines too: "1 (15 oz) can black beans", "1 cup (240ml)
// milk", "Flour - 2 cups".
//
// A run-on caption (TikTok's phone page gives the whole text on one line) is broken at its marks, in
// order: double spaces, headings, bullets of every kind, part names, numbered steps, servings; then each
// line is cut by where it stands: before each amount among the ingredients, at sentences in a method.
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeCaptionBreaks` pins them.

import Foundation
import FernletDomainModel

nonisolated extension RecipePostCaption {
    // MARK: - Lines

    /// `caption` with its line breaks put back at the usual marks. A caption that already has its lines
    /// comes through with those lines kept.
    ///
    /// The result is for the recipe readers, not for display: bullets are dropped and a heading with no
    /// colon gains one.
    public static func lines(fromRunOn caption: String, languages: InputLanguages = .current) -> String {
        let spaced = withoutTrailingTags(RecipeLineForms.read(text: RecipeLineText.withoutLongGaps(RecipeLineForms.fields(text: RecipeLineText.plain(String(caption.prefix(maxCaptionCharacters).unicodeScalars.prefix(maxCaptionScalars)))))))
        let text = RecipeWrappedLines.joined(spaced.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)).joined(separator: "\n")
        if let told = RecipeToldText.lines(of: text, languages: languages) { return told.joined(separator: "\n") }
        let isOneLine = !text.trimmingCharacters(in: .whitespacesAndNewlines).contains(where: \.isNewline)
        guard isOneLine || isRunOn(text) else { return linedCaption(text, languages: languages) }
        return RunOnCaption(RecipeToldText.methodApart(text), languages: languages).lines().joined(separator: "\n")
    }

    /// Longest line asked whether it heads the list or the method.
    private static let maxHeadingLine = 60

    /// A caption with its lines: each kept, its own heading and list apart.
    private static func linedCaption(_ text: String, languages: InputLanguages) -> String {
        var lines: [String] = []
        let raws = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(maxLines).map(String.init)
        // Where a list may be: "Sauce: 3 tbsp mayo" is one there, and what a step or a note says anywhere else.
        var isList = true
        var sawAmount = false
        let isStyle = RecipeLineSeveral.labelsAreStyle(raws.map { RecipeLineText.line($0) }, languages: languages)
        for raw in RecipeBareHeadings.paragraphsMarked(raws, languages: languages) {
            let line = RecipeLineText.line(raw)
            // A blank line says what stands apart, here as in pasted text.
            guard !line.isEmpty else {
                if !(lines.last ?? "").isEmpty { lines.append("") }
                continue
            }
            // Over the list's or the method's own heading it says nothing the heading does not.
            if lines.last?.isEmpty ?? false, line.count <= maxHeadingLine, let heading = RecipeSectionHeadings.reading(of: line), heading.kind == .ingredients || heading.kind == .steps { lines.removeLast() }
            if let heading = RecipeSectionHeadings.reading(of: line) { isList = heading.kind == .ingredients } else if PastedRecipeReader.numberedStep(line) != nil || (sawAmount && RecipeLineKind.isInstruction(line) && RecipeLineSeveral.labelApart(line, languages: languages, isStyle: isStyle) == nil) { isList = false }
            sawAmount = sawAmount || RecipeWebImporter.startsWithAmount(RecipeLineText.withoutBullet(line))
            var broken = line
            // R2: a fixed list of rules.
            if !RecipeCardLines.isFactsLine(line), !RecipeLineText.has(RecipeCardLines.methodTag, in: line) { for rule in linedRules { broken = RecipeLineText.replacing(rule.pattern, in: broken, with: rule.template, caseless: false) } }
            for part in broken.split(whereSeparator: \.isNewline).map(String.init) {
                let piece = part.trimmingCharacters(in: .whitespaces)
                lines.append(contentsOf: (isList && !RecipeCardLines.isServingsLine(piece) ? RecipeLineSeveral.labelApart(RecipeLineText.withoutBullet(piece), languages: languages, isStyle: isStyle) ?? [piece] : [piece]).flatMap { listedApart($0) })
            }
        }
        while lines.last?.isEmpty ?? false { lines.removeLast() }
        return lines.map { unbulleted($0) }.joined(separator: "\n")
    }

    /// A line without a bullet a caption's list uses; a decorated name and a list's plain dash are kept for
    /// the readers.
    static func unbulleted(_ line: String) -> String {
        RecipeLineText.replacing(#"^(?:[•·▪‣◦●▢□☑✅✔➡👉🔸🔹▫◾◽✳➜➤→][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s*)+"#, in: line, with: "", caseless: false)
            .trimmingCharacters(in: .whitespaces)
    }

    /// A length of time behind a colon, which makes the word before it a card's and no heading. FROZEN.
    static let timeBehind = #"\s*\d[\d.,/]*(?:\s*(?:-|–|to|a)\s*\d+)?\s*(?:mins?\b|minut|hours?\b|hrs?\b|hr\b|horas?\b|h\b)"#

    /// What a caption with its lines is still broken at: "Ingredients: 2 cups …", "Pasta: 200g", and a
    /// sentence end with no space before the next label. FROZEN.
    static let linedRules: [(pattern: String, template: String)] = [
        (#"(?i)(?<![\p{L}\p{N}])((?:"# + headingWords + #")\s*:)(?!"# + timeBehind + #")\s*(?=\S)"#, "\n$1\n"),
        (#"(?<=[\p{Ll})])\.(?=\p{Lu}\p{Ll})"#, ".\n"),
        (#"\s+(?=(?:[🍏-🫕][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s*){1}[\d¼½¾⅓⅔⅛]+[^.]{2,40}[🍏-🫕]\s*[\d¼½¾⅓⅔⅛])"#, "\n")
    ]

    /// Marks that part the items of a list on one line. FROZEN.
    static let listMarks = [" / ", " | ", " · ", " • "]

    /// One line that lists several ingredients between marks, each on its own; any other line as it is.
    static func listedApart(_ line: String) -> [String] {
        if RecipeCardLines.isTagline(line) { return [line] }
        for mark in listMarks {
            let pieces = line.components(separatedBy: mark).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            // "200°C / 180°C fan / 400°F": an oven's heat in three ways.
            let amounts = pieces.filter { RecipeWebImporter.startsWithAmount($0) && !RecipeLineNoise.isHeat($0) }
            // "2 cups rice / 2 tazas de arroz 1 onion / …" is two languages, not a list.
            let crowded = pieces.filter { amountStarts($0.split(separator: " ").map(String.init)).count > 1 }.count
            // "1 cup / 240 ml / 8 oz milk" is one food's amounts.
            let alone = pieces.filter { RecipeTwoAmounts.isAmountAlone([$0], languages: .current) }.count
            guard pieces.count >= 3, pieces.count <= maxLines, amounts.count >= 2, alone < 2, crowded * 2 < pieces.count, !RecipeLineNoise.isMacros(line), !RecipeLineNoise.isMacros(pieces[0]) else { continue }
            return pieces
        }
        return [line]
    }

    // MARK: - Headings

    /// The headings a caption is broken at before a colon, as a pattern. FROZEN.
    static let headingWords = #"ingredients?(?:\s+(?:list|needed|below))?|ingrediants|ingredents|ingridients|directons|instuctions|intructions|ingredientes|ingredienti|zutaten|what\s+you(?:['’]ll|\s+will)?\s+need|you(?:['’]ll|\s+will)?\s+need|shopping\s+list|method|instructions|directions|steps|preparation|how\s+to(?:\s+(?:make|cook|prepare)(?:\s+it|\s+this)?)?|here['’]?s\s+how(?:\s+to\s+make\s+it)?|what\s+to\s+do|modo\s+de\s+preparaci[oó]n|preparaci[oó]n|elaboraci[oó]n|instrucciones|pasos|procedimento|preparazione|zubereitung|for\s+the\s+(?!entire\b|whole\b|full\b)[\p{L}][\p{L} '’&-]{1,40}|para\s+(?:la|el|los|las)\s+[\p{L}][\p{L} ]{1,28}|per\s+(?:il|la|lo|l['’])\s*[\p{L}][\p{L} ]{1,28}|f[uü]r\s+(?:die|den|das)\s+[\p{L}][\p{L} -]{1,28}"#
    /// The ingredients headings written with a capital, for one with no colon behind it. FROZEN.
    static let ingredientOpeners = #"Ingredients|INGREDIENTS|Ingredientes|INGREDIENTES|Ingredienti|INGREDIENTI|Zutaten|ZUTATEN|What you['’]ll need|WHAT YOU['’]LL NEED|What You['’]ll Need|What you need|WHAT YOU NEED|What You Need|You will need|YOU WILL NEED|You['’]ll need|YOU['’]LL NEED|Here['’]s what you need|Shopping list|Shopping List|SHOPPING LIST|Ingrediants"#
    /// The steps headings written with a capital. FROZEN.
    static let stepOpeners = #"The method|The Method|THE METHOD|Method|METHOD|Instructions|INSTRUCTIONS|Directions|DIRECTIONS|Directons|Preparation|PREPARATION|Steps|STEPS|How to make it|HOW TO MAKE IT|How To Make It|How to make|HOW TO MAKE|How to cook|HOW TO COOK|What to do|WHAT TO DO|What To Do|Here['’]s how to make it|Let['’]s cook|LET['’]S COOK|Instrucciones|INSTRUCCIONES|Preparación|PREPARACIÓN|Elaboración|ELABORACIÓN|Pasos|PASOS|Procedimento|PROCEDIMENTO|Preparazione|PREPARAZIONE|Zubereitung|ZUBEREITUNG"#

    // MARK: - Steps

    /// A long line as its sentences, a very short one joined to the one before it.
    static func sentences(_ line: String) -> [String] {
        let cut = RecipeLineText.replacing(#"(?<=[^\d\s][.!?])(?:\s*[\p{Extended_Pictographic}\x{1F1E6}-\x{1F1FF}][\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\x{1F1E6}-\x{1F1FF}]*)?\s+(?=[\p{Lu}¿¡])|(?<=\d[.!?])\s+(?=\p{Lu}\p{Ll})"#, in: line, with: "\n", caseless: false)
        var sentences: [String] = []
        for piece in cut.split(whereSeparator: \.isNewline).prefix(maxLines).map({ $0.trimmingCharacters(in: .whitespaces) }) where !piece.isEmpty {
            if let last = sentences.indices.last, PastedRecipeReader.wordCount(piece) < shortestSentence {
                sentences[last] += " " + piece
            } else {
                sentences.append(piece)
            }
        }
        return sentences
    }

    /// Fewest words in a sentence that stands as a step of its own.
    static let shortestSentence = 3

    // MARK: - Words

    /// Every one-word unit spelling in `languages` ("cup", "tbsp", "g", "taza"), lowercased.
    static func unitWords(languages: InputLanguages) -> Set<String> {
        Set(RecipeUnit.spellings(languages: languages).keys.filter { !$0.contains(" ") })
            .union(RecipeLineAmounts.spellings.keys).union(RecipeCountNoun.words.keys).union(["cloves", "clove", "cans", "bottle", "dozen"])
    }

    /// Words that join two numbers into one amount ("1 to 2", "2 x 400g"). FROZEN matching inputs.
    static let amountJoiners: Set<String> = ["x", "×", "to", "or", "and", "&", "+", "-", "–", "a", "o", "y", "à", "bis", "/", "plus", "about", "approx", "approximately", "~", "=", "≈", "|", "aka", "equals"]
    /// Words that make the number before them a time, a heat or a count of times, not an amount.
    static let notAmountFollowers: Set<String> = [
        "minutes", "minute", "mins", "min", "minuten", "hours", "hour", "hrs", "hr", "seconds", "secs", "sec", "degrees",
        "second", "sec", "days", "day", "times", "minutos", "minuto", "minuti", "horas", "hora", "ore", "segundos", "grados", "veces", "c", "f", "weeks", "week", "months", "month", "years", "year", "of",
        "inch", "inches", "cm", "mm", "kcal", "calories", "cals", "cal", "ingredient", "ingredients", "people", "persone", "personen", "personas", "servings", "serving", "ways", "way", "stunden", "sekunden", "total"
    ]

    /// Where an amount begins among `tokens`: a word that opens with a number, outside brackets, that does
    /// not continue the number before it ("1 1/2", "1 to 2") and is not a time, a heat or a number inside a
    /// food ("2% milk", "93/7 beef").
    static func amountStarts(_ tokens: [String]) -> Set<Int> {
        var starts: Set<Int> = []
        var depth = 0
        var continuesAmount = false
        for (index, token) in tokens.enumerated() {
            let next = tokens.indices.contains(index + 1) ? bare(tokens[index + 1]) : ""
            // "20 minutes", "180C", "350°F", "2hrs": a time or a heat, glued on or as the next word.
            let glued = bare(String(token.drop(while: { isNumberCharacter($0) })))
            let opens = depth == 0 && opensWithNumber(token) && !token.contains(where: { degreeMarks.contains($0) }) && !token.contains("%") && !isLeanRatio(token)
                && !isNotAmount(next, after: token) && !(notAmountFollowers.contains(glued) && !["c", "x"].contains(glued)) && !isHeat(token, glued: glued) && !isStepNumber(token) && !isPanSize(token, next: next)
            if opens && !continuesAmount { starts.insert(index) }
            depth = max(0, depth + token.reduce(0) { $0 + ($1 == "(" ? 1 : ($1 == ")" ? -1 : 0)) })
            let isMultiple = RecipeLineText.range(of: #"^\d+[x×]$"#, in: token, caseless: false) != nil
            continuesAmount = (opensWithNumber(token) && (isBareNumber(token) || isMultiple)) || joins(token, after: index > 0 ? tokens[index - 1] : "")
        }
        return starts
    }

    /// What a heat's figure carries, the ordinal and the ring typed for it too ("185º F").
    static let degreeMarks = "°º˚"

    /// Of those, the ones that join only straight behind a number or a unit. FROZEN matching inputs.
    static let joinsAmounts: Set<String> = ["and", "&", "+", "plus", "y", "-", "–", "about", "approx", "approximately", "~", "=", "≈", "|", "aka", "equals"]

    /// Whether a word joins the number after it to the amount before it. "and" and its kin do so only
    /// straight after a number or a unit ("1 and 1/2", "1 cup + 2 tbsp"): "carrots and 1 tsp salt" is two.
    private static func joins(_ token: String, after before: String) -> Bool {
        let word = token.lowercased() == "approx." ? "approx" : token.lowercased()
        guard amountJoiners.contains(word) else { return false }
        guard joinsAmounts.contains(word) else { return true }
        return opensWithNumber(before) || RecipeUnit.englishSpellings[bare(before)] != nil
    }

    /// Whether the word after a number makes it no amount: a time, a measure of length, "30 of my series".
    private static func isNotAmount(_ next: String, after token: String) -> Bool {
        guard notAmountFollowers.contains(next), isBareNumber(token) else { return false }
        // "2 c flour" is cups; "180 C" a heat.
        return next != "c" || (Int(token) ?? 0) >= 50
    }

    private static func isHeat(_ token: String, glued: String) -> Bool {
        guard glued == "c" || glued == "f" else { return false }
        // "12c water" is cups; an oven's heat has three figures, or the sixty or more of a low one.
        return (Int(token.prefix { $0.isNumber }) ?? 0) >= 60
    }

    /// "an oiled 9x13 pan": a pan's two sides, where no unit follows ("2x14 oz cans" is an amount).
    private static func isPanSize(_ token: String, next: String) -> Bool {
        let sides = bare(token).split(whereSeparator: { "x×".contains($0) }).compactMap { Int($0) }
        return sides.count == 2 && sides.allSatisfy { (5...18).contains($0) } && RecipeUnit.englishSpellings[next] == nil
    }

    /// "93/7", "80/20": how lean a meat is.
    private static func isLeanRatio(_ token: String) -> Bool {
        let halves = token.split(separator: "/").compactMap { Int($0.trimmingCharacters(in: .punctuationCharacters)) }
        return halves.count == 2 && halves[0] + halves[1] == 100 && halves[0] >= 50
    }

    /// Whether the amount starting at `index` has a unit: glued on ("200g") or as the next word.
    static func isMeasured(_ tokens: [String], at index: Int, units: Set<String>) -> Bool {
        guard tokens.indices.contains(index) else { return false }
        let glued = bare(String(tokens[index].drop(while: { isNumberCharacter($0) })))
        if !glued.isEmpty { return units.contains(glued) }
        // "1 1/2 cups": the unit follows the last number word.
        var cursor = index + 1
        for _ in 0..<3 where tokens.indices.contains(cursor) && isBareNumber(tokens[cursor]) { cursor += 1 }
        return tokens.indices.contains(cursor) && units.contains(bare(tokens[cursor]))
    }

    /// `token` lowercased, without the punctuation around it.
    static func bare(_ token: String) -> String {
        token.lowercased().trimmingCharacters(in: marks)
    }

    /// Punctuation and symbols, made once: a token's marks are trimmed for every number of a caption.
    static let marks = CharacterSet.punctuationCharacters.union(.symbols)

    static func isNumberCharacter(_ character: Character) -> Bool {
        character.isNumber || "/.,-–".contains(character) || RecipeWebImporter.vulgarFractions[character] != nil
    }

    static func opensWithNumber(_ token: String) -> Bool {
        guard let first = token.first, !RecipeLineText.isKeycap(first) else { return false }
        if first == "." || first == "~" { return token.dropFirst().first?.isNumber ?? false }
        return first.isNumber || RecipeWebImporter.vulgarFractions[first] != nil
    }

    /// A number and nothing else ("1", "1/2", "2-3", "½"): the next number word continues it.
    static func isBareNumber(_ token: String) -> Bool {
        !token.isEmpty && token.allSatisfy(isNumberCharacter)
    }

    /// "1." or "2)": a step's number, which the numbered-step rule has already put first on its line.
    static func isStepNumber(_ token: String) -> Bool {
        guard let last = token.last, last == "." || last == ")" else { return false }
        return token.dropLast().allSatisfy(\.isNumber) && token.count <= 3
    }
}
