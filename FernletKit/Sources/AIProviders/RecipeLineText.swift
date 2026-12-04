// RecipeLineText.swift
// AIProviders
//
// The small text work every recipe-line reader shares (2026-12-02): styled letters folded to plain ones,
// the marks creators put in front of a line taken off, and pattern matching in one place.

import Foundation
import Synchronization
import FernletDomainModel

/// Plain text helpers for recipe lines. See the file header.
nonisolated enum RecipeLineText {
    /// Where the styled letters and digits of "𝗜𝗻𝗴𝗿𝗲𝗱𝗶𝗲𝗻𝘁𝘀" live in Unicode. FROZEN.
    static let styledScalars: ClosedRange<UInt32> = 0x1D400...0x1D7FF
    /// The marks a list line opens with, beside emoji. A FROZEN matching input.
    static let bulletMarks: Set<Character> = [
        "-", "•", "*", "▢", "□", "·", "–", "—", "▪", "‣", "◦", "●", "◾", "◽", "▫", "→", "➜", "➤", "►", "▶", ">", "»",
        "✓", "✔", "☐", "☑", "○", "★", "☆", "✦", "✧", "❖", "⁃", "∙", "|", "~", "＊", "_"
    ]
    /// The scalars that dress an emoji: variation selectors, joiners, skin tones. FROZEN.
    static let emojiTrimmings: Set<UInt32> = [0xFE0E, 0xFE0F, 0x200D, 0x20E3]
    /// Most marks taken off the front of one line (R2).
    static let maxMarks = 12
    /// Units a keycap number may count ("2️⃣ cups rice"), so it is no list number. FROZEN.
    static let keycapUnit = #"^(?:cups?|c\.|tbsps?|tsps?|tablespoons?|teaspoons?|g|grams?|kg|ml|l|litres?|liters?|oz|lbs?|cloves?|cans?|tins?|pinch(?:es)?|handfuls?|slices?|sprigs?)\b"#

    /// Whether a control character is a space or a line's end.
    private static func isSpace(_ scalar: Unicode.Scalar) -> Bool { (0x09...0x0D).contains(scalar.value) || scalar.value == 0x85 }

    /// `text` with styled letters plain, odd spaces ordinary and zero-width characters gone.
    static func plain(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { $0.value >= 0x007F || ($0.value < 0x20 && !isSpace($0)) }) else { return text }
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if styledScalars.contains(scalar.value) {
                scalars.append(contentsOf: String(scalar).precomposedStringWithCompatibilityMapping.unicodeScalars)
            } else if scalar.properties.generalCategory == .spaceSeparator {
                scalars.append(" ")
            } else if scalar.properties.generalCategory == .control, !isSpace(scalar) {
                // A control character shows nothing.
                continue
            } else if scalar.value != 0x200B && scalar.value != 0xFEFF && scalar.value != 0x2060 {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    /// What a prepared line that is a note opens with: a mark no text shows, so that a note keeps its place among the
    /// lines and no reader takes it for another. FROZEN.
    static let noteMark: Character = "\u{2063}"

    /// Whether a prepared line is a note (``noteMark``).
    static func isNote(_ line: String) -> Bool { line.first == noteMark }

    /// A note's own words, or a line as it is.
    static func withoutNoteMark(_ line: String) -> String {
        isNote(line) ? line.drop { $0 == noteMark }.trimmingCharacters(in: .whitespaces) : line
    }

    /// `text` as one line: plain (``plain(_:)``), every run of spaces, tabs and odd spaces one space, trimmed. The
    /// readers' patterns see no other: a run of spaces is what makes one slow.
    static func line(_ text: String) -> String {
        plain(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Longest run of spaces and line breaks kept in a text before its lines are looked for.
    static let maxSpaces = 8

    /// `text` with every run of spaces and line breaks longer than ``maxSpaces`` closed up: to a line break when it
    /// holds one, else to two spaces, which is where a line broke. A whole text's patterns see no longer run.
    static func withoutLongGaps(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var gap = String.UnicodeScalarView()
        var length = 0
        var breaks = false
        func close() {
            if length > maxSpaces { result.append(contentsOf: (breaks ? "\n" : "  ").unicodeScalars) } else { result.append(contentsOf: gap) }
            gap = String.UnicodeScalarView()
            (length, breaks) = (0, false)
        }
        for scalar in text.unicodeScalars {
            guard scalar.properties.isWhitespace else {
                if length > 0 { close() }
                result.append(scalar)
                continue
            }
            length += 1
            breaks = breaks || Character(scalar).isNewline
            if length <= maxSpaces { gap.append(scalar) }
        }
        close()
        return String(result)
    }

    /// Most characters of a line that is asked what it is: a longer one is prose.
    static let maxLineCharacters = 400

    /// Whether a line is too long to be anything but prose.
    static func isProse(_ line: String) -> Bool { line.utf16.count > maxLineCharacters }

    /// Whether `character` is an emoji or a pictograph (never a digit, "#" or "*", which Unicode also
    /// lists, and never a fraction or a letter).
    static func isPictograph(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first else { return false }
        if first.value < 0x2000 { return false }
        if first.properties.isEmojiPresentation || first.properties.isEmoji { return true }
        return (0x2190...0x21FF).contains(first.value) || (0x2500...0x27BF).contains(first.value)
            || (0x2B00...0x2BFF).contains(first.value) || (0x1F000...0x1FBFF).contains(first.value)
    }

    /// The first of each run of circled numbers ("①", "❶", "➀", "➊", "⓵") and how many it has. FROZEN.
    static let circledRuns: [(first: UInt32, count: UInt32)] = [(0x2460, 20), (0x2776, 10), (0x2780, 10), (0x278A, 10), (0x24F5, 10)]

    /// The number a circled digit is, or nil.
    static func circledNumber(_ character: Character) -> UInt32? {
        guard character.unicodeScalars.count == 1, let value = character.unicodeScalars.first?.value else { return nil }
        return circledRuns.first { value >= $0.first && value < $0.first + $0.count }.map { value - $0.first + 1 }
    }

    /// The figure a run of keycap digits writes, and what follows it; nil for a line that opens with none.
    static func keycapFigure(_ text: Substring) -> (String, String)? {
        var figure = ""
        var rest = text
        // R2: a figure of a few digits at most.
        for _ in 0..<maxMarks {
            guard let first = rest.first else { break }
            if first == "🔟" {
                figure += "10"
            } else if isKeycap(first), let digit = first.unicodeScalars.first, digit.value >= 0x30, digit.value <= 0x39 {
                figure.append(Character(digit))
            } else if first == ".", !figure.isEmpty, rest.dropFirst().first.map(isKeycap) == true {
                figure += "."
            } else {
                break
            }
            rest = rest.dropFirst()
        }
        return figure.isEmpty ? nil : (figure, rest.trimmingCharacters(in: .whitespaces))
    }

    /// Whether `character` is a digit drawn as a keycap ("1️⃣").
    static func isKeycap(_ character: Character) -> Bool {
        character.unicodeScalars.contains { $0.value == 0x20E3 }
    }

    /// `line` trimmed, without the marks and emoji it opens with ("✅ 2 eggs", "→ 1 onion", "• salt"). A
    /// keycap number becomes a list number ("1️⃣ Melt" is "1. Melt").
    static func withoutBullet(_ line: String) -> String {
        // "[ ] 200g pasta", "[x] 2 lemons": a list's box.
        var rest = Substring(replacing(#"^#{1,6}\s+(?=\p{L})|^(?:[-•*]\s*)?(?:\[\s?[xX✓✔]?\s?\]|\(\s?\))\s+"#, in: line.trimmingCharacters(in: .whitespaces), with: "", caseless: false))
        // R2: a line opens with a few marks at most.
        for _ in 0..<maxMarks {
            guard let first = rest.first else { break }
            // "1️⃣2️⃣ mussels", "0️⃣.5️⃣ cup peas", "🔟 prawns": a number of keycaps is an amount.
            if let (figure, after) = keycapFigure(rest), figure.count >= 2 || first == "🔟" { return figure + " " + after }
            if isKeycap(first), let digit = first.unicodeScalars.first, digit.value >= 0x30, digit.value <= 0x39 {
                let text = rest.dropFirst().drop { $0 == " " || $0 == "." || $0 == ")" }
                // "2️⃣ cups rice", "2️⃣ eggs": the number of a unit, or of a food in lower case, is its amount; "1️⃣ Fry" and
                // "1️⃣ mix the flour" number steps.
                let word = LanguagePack.folded(String(text.prefix { $0.isLetter }))
                let counts = has(keycapUnit, in: String(text)) || (text.first?.isLowercase == true && !RecipeLineKind.opensStep(word))
                return String(digit) + (counts ? " " : ". ") + text
            }
            // "① Beat the eggs": a circled number is a list number.
            if let number = circledNumber(first) { return String(number) + ". " + rest.dropFirst().drop { $0 == " " } }
            guard bulletMarks.contains(first) || isPictograph(first) || isTrimming(first) else { break }
            rest = rest.dropFirst().drop { $0.isWhitespace }
        }
        return String(rest)
    }

    /// Whether `character` is only what dresses an emoji, left behind when its base was taken off.
    static func isTrimming(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { emojiTrimmings.contains($0.value) || (0x1F3FB...0x1F3FF).contains($0.value) }
    }

    /// `line` without the emoji and marks it ends with ("Slaw 👇" is "Slaw").
    static func withoutTrailingMarks(_ line: String) -> String {
        var rest = Substring(line)
        // R2: a line ends in a few marks at most.
        for _ in 0..<maxMarks {
            guard let last = rest.last, last.isWhitespace || isPictograph(last) || isTrimming(last) || bulletMarks.contains(last)
                || last == "=" || last == "#" else { break }
            rest = rest.dropLast()
        }
        return String(rest)
    }

    /// `text` without any emoji in it, spaces closed up.
    static func withoutEmoji(_ text: String) -> String {
        guard text.contains(where: { isPictograph($0) || isKeycap($0) }) else { return text }
        let kept = text.map { isPictograph($0) || isKeycap($0) || isTrimming($0) ? " " : String($0) }.joined()
        return kept.split(separator: " ").joined(separator: " ")
    }

    // MARK: - Patterns

    /// Compiled patterns kept, and unit alternations built: a line asks for dozens, the same ones each time.
    private static let compiled = Mutex<[PatternKey: NSRegularExpression]>([:])
    private static let built = Mutex<[String: String]>([:])
    /// Most of either kept (R3); past it the pattern is built each time.
    static let maxKept = 600

    /// A pattern as it is looked up: by its bytes, for a string's own hash folds the accents of a long one each time.
    private struct PatternKey: Hashable {
        let pattern: String
        let caseless: Bool

        func hash(into hasher: inout Hasher) {
            hasher.combine(caseless)
            hasher.combine(pattern.utf8.count)
            for byte in pattern.utf8.suffix(RecipeLineText.hashedBytes) { hasher.combine(byte) }
        }
    }

    /// How many bytes of a pattern's end its key is hashed by.
    private static let hashedBytes = 32

    /// `pattern` compiled, kept for the next line.
    static func regex(_ pattern: String, caseless: Bool) -> NSRegularExpression? {
        let key = PatternKey(pattern: pattern, caseless: caseless)
        if let kept = compiled.withLock({ $0[key] }) { return kept }
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseless ? .caseInsensitive : []) else { return nil }
        compiled.withLock { if $0.count < maxKept { $0[key] = regex } }
        return regex
    }

    /// The pattern `key` names, built once by `build`.
    static func kept(_ key: String, _ build: () -> String) -> String {
        if let kept = built.withLock({ $0[key] }) { return kept }
        let pattern = build()
        built.withLock { if $0.count < maxKept { $0[key] = pattern } }
        return pattern
    }

    /// How often a match may report its progress beyond twice for each place it starts at (R2). ICU reports at every
    /// start and then each ten thousand steps, so this bounds the work, and not the clock: the same text always reads
    /// the same.
    static let extraReports = 100

    /// `regex`'s matches in `text`, at most `limit` of them, in a bounded number of steps: a pattern that a hostile
    /// text sends round in circles has no further match.
    static func matches(_ regex: NSRegularExpression, in text: String, limit: Int) -> [NSTextCheckingResult] {
        var found: [NSTextCheckingResult] = []
        var reports = 0
        let mostReports = text.utf16.count * 2 + extraReports
        regex.enumerateMatches(in: text, options: [.reportProgress], range: NSRange(text.startIndex..<text.endIndex, in: text)) { match, _, stop in
            if let match { found.append(match) } else { reports += 1 }
            if found.count >= limit || reports > mostReports { stop.pointee = true }
        }
        return found
    }

    /// Where `pattern` is first found in `text`.
    static func range(of pattern: String, in text: String, caseless: Bool = false) -> Range<String.Index>? {
        regex(pattern, caseless: caseless).flatMap { matches($0, in: text, limit: 1).first }.flatMap { Range($0.range, in: text) }
    }

    /// Where group `group` of each match of `pattern` in `text` is, at most `limit` of them.
    static func ranges(of pattern: String, group: Int = 0, in text: String, caseless: Bool = false, limit: Int) -> [Range<String.Index>] {
        guard let regex = regex(pattern, caseless: caseless) else { return [] }
        return matches(regex, in: text, limit: limit).compactMap { Range($0.range(at: group), in: text) }
    }

    /// Whether `pattern` is found in `text`.
    static func has(_ pattern: String, in text: String, caseless: Bool = true) -> Bool {
        range(of: pattern, in: text, caseless: caseless) != nil
    }

    /// `text` with every match of `pattern` replaced by `template`, in which "$1" is the first group.
    static func replacing(_ pattern: String, in text: String, with template: String, caseless: Bool = true) -> String {
        guard let regex = regex(pattern, caseless: caseless) else { return text }
        let pieces = template.components(separatedBy: "$")
        var result = ""
        var cursor = text.startIndex
        for match in matches(regex, in: text, limit: maxReplaced) {
            guard let range = Range(match.range, in: text), range.lowerBound >= cursor else { continue }
            result += text[cursor..<range.lowerBound] + (pieces.first ?? "")
            for piece in pieces.dropFirst() {
                let group = piece.first?.wholeNumberValue ?? 0
                if group < match.numberOfRanges, let said = Range(match.range(at: group), in: text) { result += text[said] }
                result += piece.dropFirst()
            }
            cursor = range.upperBound
        }
        return cursor == text.startIndex && result.isEmpty ? text : result + text[cursor...]
    }

    /// Most matches replaced in one text (R2).
    static let maxReplaced = 4_000

    /// The groups of `pattern`'s first match in `text`, the whole match first; nil when it does not match.
    static func groups(_ pattern: String, in text: String, caseless: Bool = true) -> [String?]? {
        guard let regex = regex(pattern, caseless: caseless), let match = matches(regex, in: text, limit: 1).first else { return nil }
        return (0..<match.numberOfRanges).map { index in
            match.range(at: index).location == NSNotFound ? nil : Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
    }

    /// How many edits (a letter added, dropped, changed or swapped with its neighbour) part two words;
    /// nil when it is more than `limit`.
    static func distance(_ first: String, _ second: String, limit: Int) -> Int? {
        let a = Array(first), b = Array(second)
        guard abs(a.count - b.count) <= limit, a.count <= maxDistanceLength, b.count <= maxDistanceLength else { return nil }
        var rows = [Array(0...b.count)]
        // R2: both words are at most `maxDistanceLength` letters.
        for i in a.indices {
            var row = [i + 1]
            for j in b.indices {
                let cost = a[i] == b[j] ? 0 : 1
                var best = min(rows[i][j] + cost, rows[i][j + 1] + 1, row[j] + 1)
                if i > 0, j > 0, a[i] == b[j - 1], a[i - 1] == b[j] { best = min(best, rows[i - 1][j - 1] + 1) }
                row.append(best)
            }
            rows.append(row)
        }
        guard let total = rows.last?.last, total <= limit else { return nil }
        return total
    }

    /// Longest word compared by ``distance(_:_:limit:)`` (R2).
    static let maxDistanceLength = 24
}
