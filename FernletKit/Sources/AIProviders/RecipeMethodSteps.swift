// RecipeMethodSteps.swift
// AIProviders
//
// A method written as one paragraph, as one step for each instruction (owner, 2026-12-03: "The instructions are 1
// large paragraph and it didn't break it into enough steps"), in the writer's own words. The same rule for every
// source: a caption with its lines or without, pasted text, a page's own data, a picture.
//
// - A method (of the dish, or of a part) that is a single paragraph with no number is cut when it has three sentences
//   or more. Of several paragraphs only one of five sentences or more is cut. Steps the writer numbered, or put on
//   lines of their own, stay as written.
// - A sentence ends at ".", "!" or "?", also before a word in lower case; never in a bracket, at an ellipsis, or after
//   a figure or an abbreviation ("approx.", "375°F."), unless an instruction clearly opens behind it ("Heat to 375°F.
//   Mix …").
// - A sentence that is no instruction of its own joins the one before it: a word or two ("Mix well."), a caution, a
//   reason, a remark ("Be careful not to tear it!", "It should look glossy.").
//
// Every word is a FROZEN matching input, compared folded, never display copy:
// `LocalizationBoundaryTests.frozenRecipeMethodSteps` pins them.

import Foundation
import FernletDomainModel

/// Cuts a method's paragraph into its instructions. See the file header.
nonisolated enum RecipeMethodSteps {
    /// Fewest sentences of a method that is one paragraph, and of a paragraph beside others, for it to be cut.
    static let fewestAlone = 3
    static let fewestAmongOthers = 5
    /// Most characters of a method that arrives as one text (R3).
    static let maxCharacters = 12_000
    /// Most words of a sentence that stands for no step of its own.
    static let mostJoinedWords = 2

    /// Words a full stop shortens, and does not end a sentence behind.
    static let abbreviations: Set<String> = [
        "approx", "aprox", "ca", "e.g", "eg", "i.e", "ie", "etc", "vs", "st", "dr", "mr", "mrs", "no", "nr", "incl", "opt", "temp", "deg", "min", "mins", "hr", "hrs", "sec", "secs", "h",
        "tbsp", "tbsps", "tbs", "tsp", "tsps", "oz", "ozs", "lb", "lbs", "fl", "pkg", "pkt", "pt", "qt", "med", "lg", "sm", "t", "tb", "gal", "in", "gr", "g", "kg", "ml", "l", "c", "f", "cda", "cdas", "cdta", "cdtas", "cdita", "cditas", "aprox", "ud", "uds"
    ]
    /// How a sentence that is no instruction of its own opens, as a pattern.
    static let remark = #"^(?:(?:but|and|so|just|also|again|please)[,\s]+)?(?:be\s+(?:careful|sure|gentle|patient)|careful|carefully\s+not|make\s+sure|don['’]?t|do\s+not|never|avoid|try\s+not|no\s+need|remember|note\s+that|trust\s+me|keep\s+in\s+mind|(?:it|they)(?:['’](?:s|ll|re|d)|\s+(?:should|will|may|might|can|could|must|is|are|won['’]?t|shouldn['’]?t|does|do|looks?|needs?|gets?|tastes?|helps?|makes?|turns?|takes?)\b)|(?:this|that|these|those)(?:['’](?:s|ll)|\s+(?:should|will|may|might|can|is|are|was|helps?|makes?|gives?|keeps?|allows?|prevents?|ensures?|takes?|step|way|part|adds?|brings?)\b)|(?:you|we)(?:['’](?:ll|re|d|ve)|\s+(?:want|should|will|may|might|can|could|don['’]?t|need|know|just)\b)|there\s+(?:should|will|may|might)|when\s+(?:making\s+(?:mine|this|these|it)|i)\b|the\s+[\p{L}-]+(?:\s+[\p{L}-]+)?\s+(?:should|will|may|might|won['’]?t|shouldn['’]?t)\b|i\s|i['’]|my\s|no\s+[\p{L}]+\s+(?:needed|required)|cuidado|ten\s+cuidado|aseg[uú]rate|no\s+(?:lo|la|los|las|te|se)\b|debe(?:n|r[ií]an?)?\b|quedar[aá]n?\b|recuerda\b|procura\b|as[ií]\s+)"#

    /// `steps` of one dish or part, those at `numbered` as the writer numbered them, with its paragraphs cut.
    static func split(_ steps: [String], numbered: Set<Int> = []) -> [String] {
        let isAlone = steps.count == 1
        let cut = steps.indices.flatMap { index -> [String] in
            guard !numbered.contains(index) else { return [steps[index]] }
            return paragraph(steps[index], fewest: isAlone ? fewestAlone : fewestAmongOthers)
        }
        return Array(cut.prefix(RecipeWebImporter.maxImportedSteps))
    }

    /// A method that arrives as one text (a page's own data): its lines, when the writer gave it any, else its
    /// instructions.
    static func steps(ofWhole text: String) -> [String] {
        let lines = text.prefix(maxCharacters).split(whereSeparator: \.isNewline).prefix(RecipeWebImporter.maxImportedSteps)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains(where: \.isLetter) }
        guard lines.count >= 2 else { return lines.flatMap { paragraph($0, fewest: fewestAlone) } }
        return lines.map { PastedRecipeReader.numberedStep($0) ?? $0 }
    }

    /// `text` as its instructions when it has `fewest` sentences or more, else as it is.
    ///
    /// - `isRunOn` says the text lost its line breaks, so a sentence may have lost its mark too (``unmarked(_:)``).
    static func paragraph(_ text: String, fewest: Int = fewestAlone, isRunOn: Bool = false) -> [String] {
        let said = isRunOn ? sentences(text).flatMap { unmarked($0) } : sentences(text)
        guard said.count >= fewest else { return [text] }
        var steps: [String] = []
        var lead = ""
        for (index, sentence) in said.enumerated() {
            if index == said.count - 1, !steps.isEmpty, RecipeLineNoise.isSignOff(sentence) { continue }
            if !isRemark(sentence) {
                steps.append(lead + sentence)
                lead = ""
            } else if let last = steps.indices.last {
                steps[last] += " " + sentence
            } else {
                lead += sentence + " "
            }
        }
        return steps.isEmpty ? [text] : steps
    }

    /// Whether a sentence is no instruction of its own: a word or two, a caution, a reason, a remark.
    static func isRemark(_ sentence: String) -> Bool {
        let bare = RecipeLineText.withoutBullet(sentence)
        return PastedRecipeReader.wordCount(bare) <= mostJoinedWords || RecipeLineText.has(remark, in: bare)
    }

    // MARK: - Lost marks

    /// How a sentence that opens with no verb leads to one ("At this point …", "Into the warm honey, …"). FROZEN.
    static let clause = #"^(?:at\s+this\s+(?:stage|point)\b|optionally\b|meanwhile\b|afterwards?\b|finally\b,?|once\s+(?:the|it|they|all|your)\b|when\s+(?:the|it|they|your)\b|(?:into|in|on|over|to)\s+(?:the|a|an|your|another)\s[^,.;:]{2,40},\s)"#
    /// Words no sentence ends on. FROZEN.
    static let unfinished: Set<String> = [
        "the", "a", "an", "and", "or", "to", "with", "in", "into", "of", "your", "then", "for", "on", "onto", "from", "by", "at", "as", "until", "but", "plus", "is", "are", "be", "will", "should", "it", "i", "you", "el", "la", "los", "las", "y", "con", "de", "en", "para", "un", "una"
    ]
    /// Fewest words before and from a word for a sentence to begin there.
    static let fewestUnmarked = 3

    /// A sentence cut where the next one begins with no mark between them ("… in a wide pan Into the warm honey,
    /// stir …", "… and salt Transfer the dough"): at a capital behind a word in lower case, where an instruction clearly
    /// opens. Never inside a phrase or a bracket.
    static func unmarked(_ sentence: String) -> [String] {
        let tokens = sentence.split(separator: " ").prefix(RecipePostCaption.maxTokens).map(String.init)
        guard tokens.count >= fewestUnmarked * 2, tokens.count < RecipePostCaption.maxTokens else { return [sentence] }
        var pieces: [[String]] = [[]]
        var depth = 0
        for (index, token) in tokens.enumerated() {
            if depth == 0, pieces[pieces.count - 1].count >= fewestUnmarked, tokens.count - index >= fewestUnmarked, beginsUnmarked(tokens, at: index) { pieces.append([]) }
            pieces[pieces.count - 1].append(token)
            depth = max(0, depth + token.reduce(0) { $0 + ("([".contains($1) ? 1 : (")]".contains($1) ? -1 : 0)) })
        }
        return pieces.map { $0.joined(separator: " ") }
    }

    /// Whether a sentence clearly begins at `index`.
    private static func beginsUnmarked(_ tokens: [String], at index: Int) -> Bool {
        let token = tokens[index], before = tokens[index - 1]
        guard token.first?.isUppercase ?? false, token.dropFirst().contains(where: \.isLowercase), let last = before.last, last.isLetter || last.isNumber || last == ")",
              !(before.first?.isUppercase ?? false), !unfinished.contains(LanguagePack.folded(before).trimmingCharacters(in: .punctuationCharacters)),
              tokens.indices.contains(index + 1), let next = tokens[index + 1].first, next.isLowercase || next.isNumber else { return false }
        let rest = LanguagePack.folded(tokens[index...].prefix(10).joined(separator: " "))
        if RecipeLineText.has(clause, in: rest) { return true }
        let word = LanguagePack.folded(token).trimmingCharacters(in: .punctuationCharacters)
        guard RecipeLineKind.opensStep(word) || RecipeLineKind.instructionVerbs.contains(word) else { return false }
        let follower = LanguagePack.folded(tokens[index + 1]).trimmingCharacters(in: .punctuationCharacters)
        return RecipeLineKind.instructionFollowers.contains(follower) || (RecipeLineKind.plainVerbs.contains(word) && !RecipeLineKind.eitherVerbs.contains(word))
    }

    // MARK: - Lists

    /// Most words of a line that is a food of a list.
    static let mostListWords = 10

    /// How a step ends that has not said its food yet ("toss with" over "1 cup marinara"). FROZEN.
    static let hanging = #"^\p{L}+(?:\s\p{L}+){0,3}\s(?:with|in|into|using|con)$|^(?:add|with|frost\s+with|top\s+with|anadir)$"#

    /// How a step ends that leads to the foods under it ("Meanwhile mix:", "Toss in:"), and is no heading. FROZEN.
    static let leading = #"(?:^|\s)(?:add|combine|stir\s+in|toss\s+in|fold\s+in|beat\s+in|whisk\s+in|top\s+with|toss\s+with|mix\s+in|frost\s+with|layer\s+with|(?<!blend\s)(?<!mix\s)together)\s*:$|(?:^|[.!,]\s+|\b(?:meanwhile|then|next|now|and|also|finally|to)\s+)(?<=\S\s)(?:mix|blend|whisk)\s*:$"#

    /// Whether a line is a measured food of a list, and no sentence of a method.
    static func isListLine(_ line: String, languages: InputLanguages) -> Bool {
        let text = PastedRecipeReader.strippedBullet(line)
        guard RecipeWebImporter.startsWithAmount(text), PastedRecipeReader.numberedStep(text) == nil, !RecipeLineNoise.isTime(text), !RecipeLineNoise.isHeat(text), !RecipeLineNoise.isMacros(text),
              PastedRecipeReader.wordCount(text) <= mostListWords, !text.hasSuffix("."), RecipeLineSeveral.holdsFood(text, languages: languages) else { return false }
        return !LanguagePack.folded(text).split { !$0.isLetter }.contains { ["until", "minutes", "mins", "min", "then", "more", "hours"].contains($0) }
    }

    /// What the foods of a last line are for, at its end ("… kiwi for top", "… to serve"). FROZEN.
    static let servedLast = #"\b(?:for\s+(?:the\s+)?(?:top|topping|serving|garnish|decoration|decorating)|to\s+(?:serve|top|garnish|decorate|finish)|on\s+top|para\s+(?:servir|decorar))\W*$"#
    /// Fewest commas of a line that lists its foods.
    private static let fewestCommas = 2

    /// Whether a line behind the method lists foods that go on the dish ("300 ml cream, strawberries, kiwi for top"): it opens
    /// on a measured food, says what they are for or lists several, and tells the cook nothing.
    static func isServedList(_ line: String, languages: InputLanguages) -> Bool {
        guard isListLine(line, languages: languages), line.contains(","), RecipeLineText.has(servedLast, in: line) || line.filter({ $0 == "," }).count >= fewestCommas else { return false }
        return !LanguagePack.folded(line).split { !$0.isLetter }.map(String.init).contains { RecipeLineKind.plainVerbs.contains($0) }
    }

    // MARK: - Sentences

    /// `text` as its sentences, every character of it kept but the space between them.
    static func sentences(_ text: String) -> [String] {
        let characters = Array(text.prefix(maxCharacters))
        var sentences: [String] = []
        var start = 0
        var depth = 0
        for index in characters.indices {
            if "([{".contains(characters[index]) { depth += 1 }
            if ")]}".contains(characters[index]) { depth = max(0, depth - 1) }
            guard depth == 0, ".!?".contains(characters[index]), index >= start, let end = sentenceEnd(characters, at: index, from: start) else { continue }
            sentences.append(String(characters[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines))
            start = end
        }
        if start < characters.count { sentences.append(String(characters[start...]).trimmingCharacters(in: .whitespacesAndNewlines)) }
        return sentences.filter { $0.contains { $0.isLetter || $0.isNumber } }
    }

    /// Where the sentence that the mark at `index` ends is over, behind its closing marks and emoji; nil when the mark
    /// ends none.
    private static func sentenceEnd(_ characters: [Character], at index: Int, from start: Int) -> Int? {
        let next = index + 1
        guard next < characters.count, !".!?".contains(characters[next]) else { return nil }
        // An ellipsis ends nothing.
        if characters[index] == ".", index > start, characters[index - 1] == "." || characters[index - 1] == "…" { return nil }
        var end = characters[next...].firstIndex { !"\"”’')".contains($0) && !RecipeLineText.isPictograph($0) && !RecipeLineText.isTrimming($0) } ?? characters.count
        guard end < characters.count else { return nil }
        guard characters[end].isWhitespace else {
            // "… golden.Add the rice": the space was lost.
            let isGlued = characters[index] == "." && end == next && index > start && (characters[index - 1].isLowercase || characters[index - 1] == ")")
            return isGlued && characters[end].isUppercase && end + 1 < characters.count && characters[end + 1].isLowercase ? end : nil
        }
        // "Bake it. 😍 Then …": the emoji is the sentence's it stands behind.
        let follows = characters[end...].firstIndex { !$0.isWhitespace } ?? characters.count
        if follows < characters.count, RecipeLineText.isPictograph(characters[follows]), !RecipeLineText.isKeycap(characters[follows]) {
            end = characters[follows...].firstIndex { !RecipeLineText.isPictograph($0) && !RecipeLineText.isTrimming($0) && !$0.isWhitespace } ?? characters.count
        }
        guard let opener = characters[end...].firstIndex(where: { !$0.isWhitespace }) else { return nil }
        // "Brown it. / Dóralo.": the same in another language.
        guard characters[opener] != "/" else { return nil }
        guard characters[index] == ".", isHeld(characters[start..<index]) else { return end }
        // Behind a figure or an abbreviation: only where an instruction clearly opens.
        let word = String(characters[opener...].prefix { $0.isLetter || $0 == "'" })
        return (word.first?.isUppercase ?? false) && (RecipeLineKind.opensStep(LanguagePack.folded(word)) || RecipeLineKind.instructionVerbs.contains(LanguagePack.folded(word))) && characters[start..<index].contains(where: \.isWhitespace) ? end : nil
    }

    /// Whether the word a full stop stands behind is a figure or an abbreviation.
    private static func isHeld(_ before: ArraySlice<Character>) -> Bool {
        let whole = LanguagePack.folded(String(before.reversed().prefix { !$0.isWhitespace && !"([{/".contains($0) }.reversed()))
        // "an 8x8-in. pan", "a 2-qt. dish": the unit behind a size.
        let word = whole.first?.isNumber ?? false ? whole.split(separator: "-").last.map(String.init) ?? whole : whole
        return abbreviations.contains(word) || word.last?.isNumber ?? false || word.hasSuffix("°") || RecipeLineText.has(#"^\d[\d.,/]*\s?°?\s?[cf]$"#, in: word)
    }
}
