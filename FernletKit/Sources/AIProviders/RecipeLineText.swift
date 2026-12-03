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

    /// `text` with styled letters plain, odd spaces ordinary and zero-width characters gone.
    static func plain(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { styledScalars.contains($0.value) || $0.value >= 0x00A0 }) else { return text }
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if styledScalars.contains(scalar.value) {
                scalars.append(contentsOf: String(scalar).precomposedStringWithCompatibilityMapping.unicodeScalars)
            } else if scalar.value == 0x00A0 || scalar.value == 0x202F || scalar.value == 0x2009 {
                scalars.append(" ")
            } else if scalar.value != 0x200B && scalar.value != 0xFEFF && scalar.value != 0x2060 {
                scalars.append(scalar)
            }
        }
        return String(scalars)
    }

    /// Whether `character` is an emoji or a pictograph (never a digit, "#" or "*", which Unicode also
    /// lists, and never a fraction or a letter).
    static func isPictograph(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first else { return false }
        if first.value < 0x2000 { return false }
        if first.properties.isEmojiPresentation || first.properties.isEmoji { return true }
        return (0x2190...0x21FF).contains(first.value) || (0x2500...0x27BF).contains(first.value)
            || (0x2B00...0x2BFF).contains(first.value) || (0x1F000...0x1FBFF).contains(first.value)
    }

    /// Whether `character` is a digit drawn as a keycap ("1️⃣").
    static func isKeycap(_ character: Character) -> Bool {
        character.unicodeScalars.contains { $0.value == 0x20E3 }
    }

    /// `line` trimmed, without the marks and emoji it opens with ("✅ 2 eggs", "→ 1 onion", "• salt"). A
    /// keycap number becomes a list number ("1️⃣ Melt" is "1. Melt").
    static func withoutBullet(_ line: String) -> String {
        var rest = Substring(line.trimmingCharacters(in: .whitespaces))
        // R2: a line opens with a few marks at most.
        for _ in 0..<maxMarks {
            guard let first = rest.first else { break }
            if isKeycap(first), let digit = first.unicodeScalars.first, digit.value >= 0x30, digit.value <= 0x39 {
                let text = rest.dropFirst().drop { $0 == " " || $0 == "." || $0 == ")" }
                return String(digit) + ". " + text
            }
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
    private static let compiled = Mutex<[String: NSRegularExpression]>([:])
    private static let built = Mutex<[String: String]>([:])
    /// Most of either kept (R3); past it the pattern is built each time.
    static let maxKept = 600

    /// `pattern` compiled, kept for the next line.
    static func regex(_ pattern: String, caseless: Bool) -> NSRegularExpression? {
        let key = (caseless ? "i" : "c") + pattern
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

    /// Whether `pattern` is found in `text`.
    static func has(_ pattern: String, in text: String, caseless: Bool = true) -> Bool {
        guard let regex = regex(pattern, caseless: caseless) else { return false }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) != nil
    }

    /// `text` with every match of `pattern` replaced.
    static func replacing(_ pattern: String, in text: String, with template: String, caseless: Bool = true) -> String {
        guard let regex = regex(pattern, caseless: caseless) else { return text }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard regex.firstMatch(in: text, range: range) != nil else { return text }
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    /// The groups of `pattern`'s first match in `text`, the whole match first; nil when it does not match.
    static func groups(_ pattern: String, in text: String, caseless: Bool = true) -> [String?]? {
        guard let regex = regex(pattern, caseless: caseless),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text)) else { return nil }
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
