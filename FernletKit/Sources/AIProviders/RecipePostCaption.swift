// RecipePostCaption.swift
// AIProviders
//
// Instagram / TikTok post reading (owner picks 2026-11-30): what is done to a post's words before the
// pasted-recipe reader sees them. Pure text work; no request is made here.
//
// 1. A run-on caption gets its lines back. Asked for under the iPhone Safari name, TikTok answers with
//    its phone page, whose caption is the whole text on ONE line: the line breaks are gone, with a
//    double space where some of them were. The line-by-line reader needs one ingredient to a line, so
//    ``lines(fromRunOn:languages:)`` breaks the text again at the usual marks: double spaces, bullets,
//    emoji in front of an amount, "Ingredients:" / "Method:" headings, numbered steps, and each new
//    amount in a stretch of ingredients. A numbered step stays whole whatever amounts it names, and
//    the run of tags a caption ends with ("… . . . . #recipe #easyrecipe") is dropped.
// 2. A caption that only points at the recipe ("full recipe at janeskitchen.com/tartare") names the
//    creator's own website: ``creatorLink(in:)`` (owner pick 10).
// 3. TikTok's spoken-words file is timed text (WEBVTT): ``spokenWords(fromWebVTT:)`` keeps the words.
// 4. A caption that lists the ingredients and leaves the method to the video (owner pick 2026-12-02):
//    ``spokenSteps(inSpokenWords:)`` keeps the stretch of that speech that is the method, sentence by
//    sentence, as spoken.

import Foundation
import FernletDomainModel

/// Text work on a post's caption and spoken words. See the file header.
public nonisolated enum RecipePostCaption {
    /// Longest caption read (R3). Instagram allows 2,200 characters and TikTok 4,000.
    public static let maxCaptionCharacters = 6_000
    /// A text whose lines average longer than this is one that lost its line breaks.
    static let runOnLineLength = 160
    /// The shortest one-line text worth breaking up: shorter than this holds no ingredient list.
    static let shortestRunOn = 40
    /// A sentence that follows an ingredient on the same line is at least this many words long, or
    /// ``shortSentenceWords`` words when it ends with a full stop.
    static let sentenceWords = 6
    static let shortSentenceWords = 3
    /// The most words an amount has behind it, on average, in a run-on list of counted things.
    static let wordsPerListedAmount = 6
    /// Most lines and words walked (R2).
    static let maxLines = 400
    static let maxTokens = 1_500
    /// Most timed lines read from a spoken-words file (R2), and most characters kept from it (R3).
    static let maxCueLines = 4_000
    public static let maxSpokenCharacters = 12_000
    /// Most links looked at in one caption (R2).
    static let maxLinks = 12
    /// Most steps kept from a video's spoken words (R2).
    public static let maxSpokenSteps = 60
    /// The fewest sentences naming a cooking action for speech to count as holding a method.
    static let fewestSpokenActions = 2
    /// A "sentence" longer than this many words is speech that arrived without its sentence marks.
    static let longestSpokenSentence = 80
    /// A sentence shorter than this that names no cooking action is an aside ("Trust me.").
    static let shortestSpokenStepWords = 3

    // MARK: - A run-on caption

    /// Whether `caption` is long enough to hold a recipe yet has no line break at all, or so few that
    /// its lines average longer than `runOnLineLength`.
    public static func isRunOn(_ caption: String) -> Bool {
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= shortestRunOn else { return false }
        let breaks = text.reduce(0) { $1.isNewline ? $0 + 1 : $0 }
        return breaks == 0 || (breaks + 1) * runOnLineLength < text.count
    }

    /// The marks a run-on caption is broken at, in order: an ICU pattern and what replaces it.
    /// FROZEN matching inputs (the words recipe captions arrive with), never display copy.
    static let breakRules: [(pattern: String, template: String)] = [
        // Where a line break was, the phone page often leaves two spaces.
        (#"[ \t]{2,}"#, "\n"),
        // "Ingredients:", "Method:", "For the sauce:" and their Spanish forms, on a line of their own.
        (#"(?i)(?<![\p{L}\p{N}])((?:ingredients?|ingredientes|method|instructions|directions|steps|preparation|modo de preparaci[oó]n|preparaci[oó]n|elaboraci[oó]n|instrucciones|pasos|for the [\p{L}][\p{L} ]{1,28}|para (?:la|el|los|las) [\p{L}][\p{L} ]{1,28})\s*:)\s*"#, "\n$1\n"),
        // "Ingredients 2 cups flour": the heading with no colon, straight before an amount.
        (#"(?i)(?<![\p{L}\p{N}])(ingredients|ingredientes)\s+(?=[\d¼½¾⅓⅔⅛])"#, "\n$1:\n"),
        // "Method 1. Heat the oven" / "Instructions Heat the oven": a capitalised steps heading.
        (#"(?<![\p{L}\p{N}])(Method|Instructions|Directions|Preparation|Steps|Instrucciones|Preparación|Elaboración|Pasos)\s+(?=\d{1,2}[.)]\s|(?!Time\b)\p{Lu})"#, "\n$1:\n"),
        // "Method👇 Heat the oil" / "Method -fry the chicken": a capitalised steps heading with an emoji or
        // a dash where its colon would be (owner pick 2026-12-02; before it, the heading was the first
        // words of step 1 and the last ingredient was glued to it).
        (#"(?<![\p{L}\p{N}])(Method|Instructions|Directions|Preparation|Steps|Instrucciones|Preparación|Elaboración|Pasos)\s*(?:\p{Extended_Pictographic}[\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}]*\s*|\s-\s*)(?=\p{L})"#, "\n$1:\n"),
        // List bullets.
        (#"\s*[•·▪‣◦●▢□☑✅✔➡👉🔸🔹▫◾◽][\x{FE0F}\x{1F3FB}-\x{1F3FF}]*\s*"#, "\n"),
        // An emoji straight in front of an amount is a bullet too ("🧄 4 cloves garlic").
        (#"\s*\p{Extended_Pictographic}[\x{FE0F}\x{200D}\x{1F3FB}-\x{1F3FF}\p{Extended_Pictographic}]*\s*(?=[\d¼½¾⅓⅔⅛])"#, "\n"),
        // "- 2 cups flour - 1 tsp salt" (never the dash of a range, "1 - 2 tbsp").
        (#"(?<![\d¼½¾⅓⅔⅛])\s+[-–—]\s*(?=[\d¼½¾⅓⅔⅛])"#, "\n"),
        // "Flour (250g) Eggs (2 medium)": an amount in brackets ends its ingredient.
        (#"(\(\d[^()]{0,30}\))\s+(?=\p{L})"#, "$1\n"),
        // "Step 3" / "Paso 3". (Plain "1." steps are found by `breakingBeforeNumberedSteps(_:)`.)
        (#"\s+(?=(?i:step|paso)\s+\d{1,2}\b)"#, "\n"),
        // "… together. Serves 2." / "Makes enough for 4 4 chicken legs": the servings on a line of
        // their own, cut from the amount that follows them.
        (#"\s+(?=(?:Serves|Makes|Feeds|Servings|Yields|Yield|Raciones|Porciones|Rinde)\b(?:\s+(?:about|around|enough|for|roughly|approximately|para|unas|unos))*:?\s+\d)"#, "\n"),
        (#"((?:Serves|Makes|Feeds|Servings|Yields|Yield|Raciones|Porciones|Rinde)\b(?:\s+(?:about|around|enough|for|roughly|approximately|para|unas|unos))*:?\s+\d{1,2})\s+(?=[\d¼½¾⅓⅔⅛])"#, "$1\n"),
        // "…(or whatever you have).Protein: …": a sentence end with no space before the next label.
        (#"(?<=[\p{Ll})])\.(?=\p{Lu}\p{Ll})"#, ".\n")
    ]

    /// The tags a caption ends with, and the row of dots creators put in front of them to push them
    /// down the screen: "… watch it closely) . . . . . #recipe #easyrecipe". Only a run at the very
    /// end; a tag inside the words ("my #1 dinner") and a sentence's own full stop are kept.
    /// A FROZEN matching input, never display copy.
    static let trailingTags = #"(?:\s*(?:\.\s*){2,})?(?:\s*#[\p{L}\p{N}_]+)+\s*$"#

    /// Most numbered steps looked for (R2).
    static let maxNumberedSteps = 60

    /// `text` with each numbered step ("1. Heat", "2) Stir") starting a line of its own.
    ///
    /// Only a run that starts at 1 and counts up by one, at least two long, is taken as steps. A lone
    /// number in a title ("…, Part 2. Chicken and rice") is not a step: breaking there would start
    /// the steps before the ingredients and hide every ingredient from the line-by-line reader. Nor
    /// is the number of a servings line ("Serves 2. Enjoy").
    static func breakingBeforeNumberedSteps(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"(?:(?<=\s)|^)(\d{1,2})[.)]\s+(?=\p{Lu})"#) else { return text }
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text))
        var breaks: [String.Index] = []
        var run: [String.Index] = []
        for match in matches.prefix(maxNumberedSteps) {
            guard let digits = Range(match.range(at: 1), in: text), let number = Int(text[digits]),
                  !followsServingsWord(text, at: digits.lowerBound) else { continue }
            if number == run.count + 1 {
                run.append(digits.lowerBound)
                continue
            }
            if run.count >= 2 { breaks.append(contentsOf: run) }
            run = number == 1 ? [digits.lowerBound] : []
        }
        if run.count >= 2 { breaks.append(contentsOf: run) }
        var broken = ""
        var cursor = text.startIndex
        for index in breaks {
            broken += text[cursor..<index]
            broken += "\n"
            cursor = index
        }
        return broken + text[cursor...]
    }

    /// Whether the word before `index` is one a servings line opens with ("Serves 2.").
    static func followsServingsWord(_ text: String, at index: String.Index) -> Bool {
        guard let word = text[..<index].split(whereSeparator: \.isWhitespace).last else { return false }
        return PastedRecipeReader.servingWords.contains(LanguagePack.folded(word.lowercased()))
    }

    /// `caption` with its line breaks put back at the usual marks. A caption that already has its
    /// lines comes through with those lines kept (the marks only ever add breaks).
    ///
    /// The result is for the recipe readers, not for display: bullets are dropped and a heading with
    /// no colon gains one.
    public static func lines(fromRunOn caption: String, languages: InputLanguages = .current) -> String {
        var text = String(caption.prefix(maxCaptionCharacters)).replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: trailingTags, with: "", options: .regularExpression)
        // R2: a fixed list of rules.
        for rule in breakRules {
            text = text.replacingOccurrences(of: rule.pattern, with: rule.template, options: .regularExpression)
        }
        text = breakingBeforeNumberedSteps(text)
        let units = unitWords(languages: languages)
        var lines: [String] = []
        var underIngredients = false
        var underSteps = false
        for raw in text.split(whereSeparator: \.isNewline).prefix(maxLines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let folded = LanguagePack.folded(line.lowercased()).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            if PastedRecipeReader.ingredientHeadings.contains(folded) {
                underIngredients = true
                underSteps = false
                lines.append(line)
            } else if PastedRecipeReader.stepHeadings.contains(folded) {
                underIngredients = false
                underSteps = true
                lines.append(line)
            } else if underSteps {
                lines.append(contentsOf: dashSteps(line))
            } else {
                lines.append(contentsOf: amountLines(line, units: units, underIngredients: underIngredients))
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Where a dash-bulleted step starts on a line of steps: a dash with a space before it and a
    /// letter straight after ("…on each side) -take the chicken out"), or at the line's start. A FROZEN
    /// matching input.
    static let dashStepStart = #"(?:^|\s+)-(?=\p{L})"#
    /// The mark a dash-bulleted line is cut at, which no caption holds.
    static let dashStepCut = "\u{1E}"

    /// A line under a steps heading, cut into its dash-bulleted steps ("-fry the chicken -take it out
    /// -add the pasta" is three), each a line of its own (owner pick 2026-12-02: the phone page runs
    /// them together, and they were read as one step of several instructions). A line with no such
    /// dash, and the dash of a range or of a hyphenated word ("low-medium", "15 - 20 minutes"), comes
    /// back whole. Only under a steps heading: among ingredients a dash sets off a note ("-chopped").
    static func dashSteps(_ line: String) -> [String] {
        let cut = line.replacingOccurrences(of: dashStepStart, with: dashStepCut, options: .regularExpression)
        let steps = cut.split(separator: Character(dashStepCut), maxSplits: maxNumberedSteps, omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return steps.count >= 2 ? steps : [line]
    }

    /// Every one-word unit spelling in `languages` ("cup", "tbsp", "g", "taza"), lowercased.
    static func unitWords(languages: InputLanguages) -> Set<String> {
        Set(RecipeUnit.spellings(languages: languages).keys.filter { !$0.contains(" ") })
    }

    /// Words that join two numbers into one amount ("1 to 2", "2 x 400g"). FROZEN matching inputs.
    static let amountJoiners: Set<String> = ["x", "×", "to", "or", "and", "&", "+", "-", "–", "a", "o", "y", "à", "bis"]
    /// Words that make the number before them a time, a heat or a count of times, not an amount.
    static let notAmountFollowers: Set<String> = [
        "minutes", "minute", "mins", "min", "hours", "hour", "hrs", "hr", "seconds", "secs", "sec", "degrees",
        "days", "day", "times", "minutos", "minuto", "horas", "hora", "segundos", "grados", "veces", "c", "f"
    ]

    /// `line` broken before each new amount, when it is a stretch of ingredients: it stands under an
    /// ingredients heading, or it holds at least two measured amounts ("2 cups", "200g"). Any other
    /// line (a sentence, a step) comes back whole, and so does a numbered step ("3. Fold 3/4 of the
    /// onions into the sauce."): the amounts a step names are part of its sentence.
    static func amountLines(_ line: String, units: Set<String>, underIngredients: Bool) -> [String] {
        let tokens = line.split(separator: " ", omittingEmptySubsequences: true).prefix(maxTokens).map(String.init)
        let starts = amountStarts(tokens)
        guard !starts.isEmpty, let first = tokens.first, !isStepNumber(first) else { return [line] }
        let measured = starts.reduce(0) { $0 + (isMeasured(tokens, at: $1, units: units) ? 1 : 0) }
        // A list of counted things ("4 chicken legs 2 shallots 4 cloves garlic") has no unit to go by:
        // three or more amounts, each with only a few words behind it, is a list too.
        let isDenseList = starts.count >= 3 && tokens.count <= starts.count * wordsPerListedAmount
        guard underIngredients || measured >= 2 || isDenseList else { return sentenceSplit(line, units: units) }
        var lines: [String] = []
        var current: [String] = []
        for (index, token) in tokens.enumerated() {
            if starts.contains(index), !current.isEmpty {
                lines.append(current.joined(separator: " "))
                current = []
            }
            current.append(token)
        }
        if !current.isEmpty { lines.append(current.joined(separator: " ")) }
        return lines.flatMap { sentenceSplit($0, units: units) }
    }

    /// An ingredient line with more run on behind it, as the ingredient and what follows.
    ///
    /// - A sentence ("1 tsp chili flakes Marinate the chicken for 20 minutes…"): it starts at the first
    ///   capitalised word, after the amount and one food word, that has enough words behind it. A
    ///   capitalised food ("2 tbsp Dijon mustard") has not, so it stays where it is.
    /// - A list of ingredients with no amounts ("20g parsley Mashed potato Olive oil Butter"): when
    ///   what follows has no sentence mark and two or more capitalised words, each of those starts an
    ///   ingredient of its own. Only when the ingredient in front is written in lower case, so a
    ///   title-case list ("2 Tbsp Dijon Mustard") is left alone.
    static func sentenceSplit(_ line: String, units: Set<String>) -> [String] {
        let tokens = line.split(separator: " ", omittingEmptySubsequences: true).prefix(maxTokens).map(String.init)
        guard let first = tokens.first, opensWithNumber(first), tokens.count > 3 else { return [line] }
        let endsSentence = line.hasSuffix(".") || line.hasSuffix("!")
        for index in tokens.indices.dropFirst(2) {
            guard let initial = tokens[index].first, initial.isUppercase else { continue }
            let head = tokens[..<index].joined(separator: " ")
            let tail = Array(tokens[index...])
            if isUnamountedList(tail), hasLowercaseFood(tokens[1..<index], units: units) {
                return [head] + capitalisedGroups(tail)
            }
            guard tail.count >= sentenceWords || (endsSentence && tail.count >= shortSentenceWords) else { continue }
            return [head, tail.joined(separator: " ")]
        }
        return [line]
    }

    /// Whether `tokens` read as ingredients named one after another: no sentence mark anywhere, and
    /// at least two words that open with a capital.
    static func isUnamountedList(_ tokens: [String]) -> Bool {
        guard !tokens.contains(where: { $0.contains(".") || $0.contains("!") || $0.contains("?") }) else { return false }
        return tokens.reduce(0) { $0 + (($1.first?.isUppercase ?? false) ? 1 : 0) } >= 2
    }

    /// Whether `tokens` (an ingredient's words after its amount) hold a food word written in lower case.
    static func hasLowercaseFood(_ tokens: ArraySlice<String>, units: Set<String>) -> Bool {
        tokens.contains { ($0.first?.isLowercase ?? false) && !units.contains(bare($0)) }
    }

    /// `tokens` cut before each word that opens with a capital ("Mashed potato" / "Olive oil" / "Butter").
    static func capitalisedGroups(_ tokens: [String]) -> [String] {
        var groups: [[String]] = []
        for token in tokens {
            if (token.first?.isUppercase ?? false) || groups.isEmpty {
                groups.append([token])
            } else {
                groups[groups.count - 1].append(token)
            }
        }
        return groups.map { $0.joined(separator: " ") }
    }

    /// Where an amount begins among `tokens`: a word that opens with a number, outside brackets, that
    /// does not continue the number before it ("1 1/2", "1 to 2") and is not a time or a heat.
    static func amountStarts(_ tokens: [String]) -> Set<Int> {
        var starts: Set<Int> = []
        var depth = 0
        var continuesAmount = false
        for (index, token) in tokens.enumerated() {
            let next = tokens.indices.contains(index + 1) ? bare(tokens[index + 1]) : ""
            // "20 minutes", "180C", "350°F", "2hrs": a time or a heat, glued on or as the next word.
            let glued = bare(String(token.drop(while: { isNumberCharacter($0) })))
            let opens = depth == 0 && opensWithNumber(token) && !token.contains("°")
                && !notAmountFollowers.contains(next) && !notAmountFollowers.contains(glued) && !isStepNumber(token)
            if opens && !continuesAmount { starts.insert(index) }
            depth = max(0, depth + token.reduce(0) { $0 + ($1 == "(" ? 1 : ($1 == ")" ? -1 : 0)) })
            continuesAmount = (opensWithNumber(token) && isBareNumber(token)) || amountJoiners.contains(token.lowercased())
        }
        return starts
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
        token.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.symbols))
    }

    static func isNumberCharacter(_ character: Character) -> Bool {
        character.isNumber || "/.,-–".contains(character) || RecipeWebImporter.vulgarFractions[character] != nil
    }

    static func opensWithNumber(_ token: String) -> Bool {
        guard let first = token.first else { return false }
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

    // MARK: - The creator's own website

    /// Sites a caption links that are never a recipe's own page: the two post sites themselves, other
    /// social networks, link lists, shorteners (where they lead is unknown) and shops. Compared against
    /// a link's host and its parent domains. Matching inputs with no scheme, never a destination.
    static let notACreatorSite: Set<String> = [
        "instagram.com", "tiktok.com", "facebook.com", "fb.com", "fb.me", "threads.net", "threads.com",
        "youtube.com", "youtu.be", "x.com", "twitter.com", "t.co", "pinterest.com", "pin.it", "snapchat.com",
        "whatsapp.com", "wa.me", "t.me", "discord.gg", "discord.com", "twitch.tv", "linkedin.com",
        "linktr.ee", "beacons.ai", "bio.site", "linkin.bio", "stan.store", "bit.ly", "tinyurl.com", "ow.ly",
        "amzn.to", "amazon.com", "a.co", "ltk.app", "liketk.it", "shopmy.us", "etsy.com",
        "spotify.com", "apple.com", "patreon.com", "paypal.com", "paypal.me", "venmo.com", "cash.app"
    ]

    /// The first link in `caption` that can be the creator's own website, as an https address, or nil.
    ///
    /// A caption writes its link with or without `https://` ("recipe at janeskitchen.com/tartare").
    /// A handle ("@jane.cooks") and a tag are not links. Sites in `notACreatorSite` are skipped.
    public static func creatorLink(in caption: String) -> URL? {
        let text = String(caption.prefix(maxCaptionCharacters))
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let matches = detector.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text))
        for match in matches.prefix(maxLinks) {
            guard let range = Range(match.range, in: text), let found = match.url,
                  let scheme = found.scheme?.lowercased(), scheme == "https" || scheme == "http",
                  !followsHandleMark(text, at: range.lowerBound),
                  let host = found.host()?.lowercased(), host.contains("."),
                  !notACreatorSite.contains(where: { host == $0 || host.hasSuffix("." + $0) }),
                  var parts = URLComponents(url: found, resolvingAgainstBaseURL: false) else { continue }
            parts.scheme = "https"
            parts.fragment = nil
            if let url = parts.url, RecipeWebImporter.isSafePublicHTTPSURL(url) { return url }
        }
        return nil
    }

    /// Whether the text at `index` is the tail of a handle or a tag ("@jane.cooks", "#easy.dinner").
    static func followsHandleMark(_ text: String, at index: String.Index) -> Bool {
        guard index > text.startIndex else { return false }
        let before = text[text.index(before: index)]
        return before == "@" || before == "#"
    }

    // MARK: - Spoken words

    /// The words in a WEBVTT captions file, one sentence to a line, without its header, cue numbers,
    /// timings and tags. Empty when `file` is not WEBVTT or holds no words.
    public static func spokenWords(fromWebVTT file: String) -> String {
        let trimmed = file.drop(while: { $0 == "\u{FEFF}" || $0.isWhitespace })
        guard trimmed.hasPrefix("WEBVTT") else { return "" }
        var words: [String] = []
        var inHeader = true
        var kept = 0
        for raw in trimmed.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(maxCueLines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if inHeader {
                // The header block ends at the first empty line.
                if line.isEmpty { inHeader = false }
                continue
            }
            guard !line.isEmpty, !line.contains("-->"), !line.allSatisfy(\.isNumber),
                  !line.hasPrefix("NOTE"), !line.hasPrefix("STYLE") else { continue }
            let text = line.replacingOccurrences(of: #"<[^>]{0,80}>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, text != words.last, kept + text.count <= maxSpokenCharacters else { continue }
            words.append(text)
            kept += text.count + 1
        }
        return words.joined(separator: " ")
            .replacingOccurrences(of: #"(?<=[.!?])\s+"#, with: "\n", options: .regularExpression)
    }

    // MARK: - Spoken steps

    /// Words that name a cooking action when spoken. FROZEN matching inputs, never display copy.
    ///
    /// Narrower than `RecipeLineKind.cookingVerbs`, which reads the first word of a written line:
    /// speech opens with "let me show you" and closes with "let me know", so everyday words (let, put,
    /// leave, place, taste) are left out. Their forms are matched by ``namesAction(_:)``.
    static let spokenActionVerbs: Set<String> = [
        "add", "bake", "beat", "blend", "boil", "broil", "brown", "chop", "combine", "cook", "dice", "drain",
        "drizzle", "fold", "fry", "garnish", "grate", "grill", "knead", "marinate", "mash", "melt", "mince",
        "mix", "peel", "pour", "preheat", "roast", "saute", "sear", "season", "shred", "simmer", "slice",
        "sprinkle", "steam", "stir", "strain", "toss", "whisk"
    ]
    /// How Spanish cooking verbs open in their spoken forms ("añadimos", "mezcla", "hornea"), folded.
    /// FROZEN matching inputs.
    static let spokenActionStems = [
        "anad", "agreg", "cocin", "cort", "derret", "derrit", "herv", "hierv", "horne", "mezcl", "sazon"
    ]
    /// The endings an English verb is spoken with. FROZEN matching inputs.
    static let spokenVerbEndings = ["ing", "ed", "es", "s"]

    /// Whether one spoken word is a form of a cooking action: the verb itself, or the verb with an
    /// ending ("melting", "added", "tosses"), with the spelling an ending brings ("stirring" doubles
    /// its last letter, "baking" drops an e, "fried" turns a y).
    static func namesAction(_ word: String) -> Bool {
        let folded = LanguagePack.folded(word).filter(\.isLetter)
        guard folded.count >= 3 else { return false }
        if spokenActionVerbs.contains(folded) || spokenActionStems.contains(where: { folded.hasPrefix($0) }) { return true }
        // R2: four endings.
        for ending in spokenVerbEndings where folded.hasSuffix(ending) {
            let base = String(folded.dropLast(ending.count))
            if spokenActionVerbs.contains(base) || spokenActionVerbs.contains(base + "e") { return true }
            if base.hasSuffix("i"), spokenActionVerbs.contains(String(base.dropLast()) + "y") { return true }
            if let last = base.last, base.dropLast().last == last, spokenActionVerbs.contains(String(base.dropLast())) {
                return true
            }
        }
        return false
    }

    /// The method in a video's spoken words (``spokenWords(fromWebVTT:)``'s text, one sentence to a
    /// line), for a caption that lists the ingredients and leaves the steps to the video.
    ///
    /// Speech is chatty, so only its middle is kept: every sentence from the first that names a cooking
    /// action to the last that does, in order and as spoken. What comes before is the greeting and what
    /// comes after is the goodbye. A sentence in between is kept even when it names no action ("a nice
    /// splash of heavy cream" is part of the method); only a one- or two-word aside is dropped.
    ///
    /// Empty when fewer than ``fewestSpokenActions`` sentences name an action (the speech is not a
    /// method, or is in a language these words do not cover), and when a kept "sentence" runs past
    /// ``longestSpokenSentence`` words: that is speech with no sentence marks, which cannot be cut into
    /// steps.
    public static func spokenSteps(inSpokenWords words: String) -> [String] {
        let sentences = words.split(whereSeparator: \.isNewline).prefix(maxLines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let acting = sentences.indices.filter { index in
            sentences[index].split(separator: " ").prefix(maxTokens).contains { namesAction(String($0)) }
        }
        guard acting.count >= fewestSpokenActions, let first = acting.first, let last = acting.last else { return [] }
        let actions = Set(acting)
        var steps: [String] = []
        // R2: at most `maxLines` sentences.
        for index in first...last {
            let count = PastedRecipeReader.wordCount(sentences[index])
            guard count <= longestSpokenSentence else { return [] }
            guard count >= shortestSpokenStepWords || actions.contains(index) else { continue }
            steps.append(String(sentences[index].prefix(RecipeWebImporter.maxImportedStepTextCharacters)))
        }
        return Array(steps.prefix(maxSpokenSteps))
    }
}
