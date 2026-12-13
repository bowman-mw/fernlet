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
//    amount in a stretch of ingredients (`RecipePostCaption+Lines.swift`). A numbered step stays whole
//    whatever amounts it names, and the run of tags a caption ends with ("… . . . . #recipe
//    #easyrecipe") is dropped. A caption that has its lines keeps them (2026-12-02).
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
    /// Most scalars of them: one emoji is a dozen (R2).
    static let maxCaptionScalars = 9_000
    /// A text whose lines average longer than this is one that lost its line breaks.
    static let runOnLineLength = 160
    /// The shortest one-line text worth breaking up: shorter than this holds no ingredient list.
    static let shortestRunOn = 40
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

    /// The tags a caption ends with, and the row of dots creators put in front of them to push them
    /// down the screen: "… watch it closely) . . . . . #recipe #easyrecipe". Only a run at the very
    /// end; a tag inside the words ("my #1 dinner") and a sentence's own full stop are kept. Read from the end
    /// back, each character once: a pattern tries the run again from every space of the text.
    static func withoutTrailingTags(_ text: String) -> String {
        let scalars = text.unicodeScalars
        // Where `rest` ends without the scalars `isDropped` takes off its end.
        func end(of rest: Substring.UnicodeScalarView, without isDropped: (Unicode.Scalar) -> Bool) -> Substring.UnicodeScalarView {
            guard let last = rest.lastIndex(where: { !isDropped($0) }) else { return rest[..<rest.startIndex] }
            return rest[...last]
        }
        var rest = scalars[...]
        // R2: `text` holds so many tags at most.
        for _ in scalars.indices {
            let word = end(of: rest, without: \.properties.isWhitespace)
            let tag = end(of: word, without: isTagScalar)
            guard tag.endIndex < word.endIndex, tag.last == "#" else { break }
            rest = tag.dropLast()
        }
        guard rest.endIndex < scalars.endIndex else { return text }
        let row = end(of: rest) { $0.properties.isWhitespace || $0 == "." }
        let dots = scalars[row.endIndex..<rest.endIndex].filter { $0 == "." }.count
        return String(dots >= 2 ? row : end(of: rest, without: \.properties.isWhitespace))
    }

    /// Whether `scalar` may stand in a tag: a letter, a number or an underscore.
    private static func isTagScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber: true
        default: scalar == "_"
        }
    }

    /// Most numbered steps looked for (R2).
    static let maxNumberedSteps = 60

    /// `text` with each numbered step ("1. Heat", "2) Stir") starting a line of its own.
    ///
    /// Only a run that starts at 1 and counts up by one, at least two long, is taken as steps. A lone
    /// number in a title ("…, Part 2. Chicken and rice") is not a step: breaking there would start
    /// the steps before the ingredients and hide every ingredient from the line-by-line reader. Nor
    /// is the number of a servings line ("Serves 2. Enjoy").
    static func breakingBeforeNumberedSteps(_ text: String) -> String {
        let numbers = RecipeLineText.ranges(of: #"(?:(?<=\s)|^)(?<!\b(?i:gas|mark)\s)(\d{1,2})[.)]\s+(?=[\p{Lu}\d¼½¾⅓⅔⅛])"#, group: 1, in: text, limit: maxNumberedSteps)
        var breaks: [String.Index] = []
        var run: [String.Index] = []
        for digits in numbers {
            guard let number = Int(text[digits]), !followsServingsWord(text, at: digits.lowerBound) else { continue }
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
        let cut = RecipeLineText.replacing(dashStepStart, in: line, with: dashStepCut, caseless: false)
        let steps = cut.split(separator: Character(dashStepCut), maxSplits: maxNumberedSteps, omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return steps.count >= 2 ? steps : [line]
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
            let text = RecipeLineText.replacing(#"<[^>]{0,80}>"#, in: line, with: "", caseless: false)
                .trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, text != words.last, kept + text.count <= maxSpokenCharacters else { continue }
            words.append(text)
            kept += text.count + 1
        }
        return RecipeLineText.replacing(#"(?<=[.!?])\s+"#, in: words.joined(separator: " "), with: "\n", caseless: false)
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
