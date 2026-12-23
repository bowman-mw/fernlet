// LiftTempoReader.swift
// FernletDomainModel
//
// Reads a tempo out of the words an imported plan puts beside an exercise ("RPE 7, 3110", "lower for 3 seconds, pause 1
// second at the bottom, lift explosively") and writes it back as "tempo 3-1-1-0".
//
// No model reads it, and nothing is guessed: a tempo is only taken when every word of it is known and both halves of the
// rep are given. Anything else stays exactly as the plan wrote it (the owner's pick G, 2026-12-22).

import Foundation

/// Finds the tempo in an imported exercise's guidance.
nonisolated struct LiftTempoReader {
    /// What the guidance says once its tempo, if it has one that can be read, is written "tempo 3-1-1-0" at its start.
    /// `style` is the lift's own, since "down" is the lifting half of a pulldown.
    static func settled(_ guidance: String, style: LiftTempoStyle) -> String {
        let clauses = Clause.clauses(of: guidance)
        guard clauses.count <= maxClauses else { return guidance }
        let bare = clauses.indices.filter { numbers(alone: clauses[$0].text) != nil }
        if let found = LiftTempo.labelled(in: guidance) {
            return bare.isEmpty ? joined(found.tempo, LiftTempo.removing(found.range, from: guidance)) : guidance
        }
        // The word is there and no tempo was read, or two were: not for guessing at.
        guard guidance.firstMatch(of: /\btempo\b\W*[\dx]\s*[\dx\-–—\/:.]/.ignoresCase()) == nil else { return guidance }
        if let at = bare.first, bare.count == 1, let tempo = numbers(alone: clauses[at].text) {
            return joined(tempo, rest(of: clauses, without: [at]))
        }
        guard bare.isEmpty, let spelled = spelledOut(clauses, style: style) else { return guidance }
        return joined(spelled.tempo, rest(of: clauses, without: spelled.clauses))
    }

    /// More pieces than any cue has (R2).
    private static let maxClauses = 60

    private static func joined(_ tempo: LiftTempo, _ rest: String) -> String {
        rest.isEmpty ? tempo.token : "\(tempo.token), \(rest)"
    }

    /// The clauses kept, each with the separator it was written with.
    private static func rest(of clauses: [Clause], without taken: Set<Int>) -> String {
        var text = ""
        for (index, clause) in clauses.enumerated() where !taken.contains(index) {
            text += text.isEmpty ? clause.text : clause.separator + clause.text
        }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " ,;"))
    }

    /// The tempo a piece of guidance is, all by itself and with no word saying so: "3-1-1-0", "3110", "31X0". A number
    /// with no lifting seconds ("1500", "2000") is some other number.
    static func numbers(alone text: String) -> LiftTempo? {
        let form = /@?\s*(?:([\dx])-(\d)-([\dx])-(\d)|([\dx])(\d)([\dx])(\d))/.ignoresCase()
        guard let match = text.wholeMatch(of: form)?.output else { return nil }
        let dashed = [match.1, match.2, match.3, match.4].compactMap(\.self)
        let plain = [match.5, match.6, match.7, match.8].compactMap(\.self)
        guard let tempo = LiftTempo(parts: dashed.count == 4 ? dashed : plain), tempo.lifting.length > 0 else { return nil }
        return tempo
    }

    // MARK: Spelled out

    /// The tempo the clauses spell out, and which of them did. Nil unless one gives the lowering half and one the
    /// lifting half, and every pause has one place it can be.
    private static func spelledOut(_ clauses: [Clause], style: LiftTempoStyle) -> (tempo: LiftTempo, clauses: Set<Int>)? {
        var lowering: LiftTempo.Part?, lifting: LiftTempo.Part?, stretched: Int?, top: Int?
        var taken = Set<Int>(), latest: LiftTempoStyle.Start?
        for (index, clause) in clauses.enumerated() {
            guard let said = clause.meaning(style: style) else { continue }
            taken.insert(index)
            switch said {
            case .half(.lowering, let part):
                guard lowering == nil else { return nil }
                (lowering, latest) = (part, .lowering)
            case .half(.lifting, let part):
                guard lifting == nil else { return nil }
                (lifting, latest) = (part, .lifting)
            case .pause(let seconds, let place):
                // With no place of its own a pause is where the half before it ended.
                let end = place ?? latest.map { $0 == .lowering ? .stretched : .top }
                if end == .stretched, stretched == nil {
                    stretched = seconds
                } else if end == .top, top == nil {
                    top = seconds
                } else {
                    return nil
                }
            case .unclear:
                return nil
            }
        }
        guard let lowering, let lifting,
              let tempo = LiftTempo(lowering: lowering, stretched: stretched ?? 0, lifting: lifting, top: top ?? 0) else { return nil }
        return (tempo, taken)
    }
}

/// One piece of an exercise's guidance, between two commas or joining words.
private nonisolated struct Clause {
    /// What a clause says about the tempo.
    enum Meaning {
        case half(LiftTempoStyle.Start, LiftTempo.Part)
        case pause(Int, LiftTempoStyle.End?)
        /// About the tempo, and not clear enough to read.
        case unclear
    }

    let text: String
    /// What stood before it.
    let separator: String

    /// `guidance` cut at its commas, semicolons, sentence ends and joining words.
    static func clauses(of guidance: String) -> [Clause] {
        let cut = /\s*[,;]\s*(?:and\s+then\s+|and\s+|then\s+)?|\.\s+(?:then\s+)?|\s+(?:and\s+then|and|then)\s+/.ignoresCase()
        var clauses: [Clause] = [], start = guidance.startIndex, separator = ""
        for match in guidance.matches(of: cut) {
            clauses.append(Clause(text: String(guidance[start..<match.range.lowerBound]), separator: separator))
            separator = String(match.output)
            start = match.range.upperBound
        }
        clauses.append(Clause(text: String(guidance[start...]), separator: separator))
        return clauses
    }

    // The words a tempo is spelled with. A clause with any other word in it is a cue of its own, and is left alone.
    private static let lowers: Set<String> = ["lower", "lowering", "lowered", "eccentric", "negative", "descent", "descend", "descending"]
    private static let lifts: Set<String> = ["lift", "lifting", "concentric", "raise", "raising", "ascent", "ascend", "ascending"]
    private static let pauses: Set<String> = ["pause", "paused", "hold", "holding", "squeeze"]
    private static let quick: Set<String> = ["explosive", "explosively", "explode", "fast", "quick", "quickly"]
    private static let none: Set<String> = ["no", "without", "zero"]
    private static let seconds: Set<String> = ["s", "sec", "secs", "second", "seconds", "count", "counts"]
    private static let filler: Set<String> = [
        "a", "an", "the", "for", "on", "in", "over", "at", "of", "to", "with", "as", "you", "can", "possible", "take",
        "way", "phase", "part", "portion", "slow", "slowly", "controlled", "control", "under", "tempo", "position", "it",
        "weight", "bar", "each", "every", "rep",
    ]
    private static let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]

    /// What the clause says, or nil when it isn't about the tempo.
    func meaning(style: LiftTempoStyle) -> Meaning? {
        let words = text.lowercased().matches(of: /[a-z]+|\d+(?:\.\d+)?/).map { String($0.output) }
        guard !words.isEmpty, words.count <= 16 else { return nil }
        var halves: Set<LiftTempoStyle.Start> = [], ends: Set<LiftTempoStyle.End> = [], lengths: [Int] = []
        var pausing = false, isQuick = false, isNone = false, isSwapped = false, isTimed = false, others: [String] = []
        for word in words {
            if Self.lowers.contains(word) {
                halves.insert(.lowering)
                isSwapped = isSwapped || word.hasPrefix("lower")
            } else if Self.lifts.contains(word) {
                halves.insert(.lifting)
                isSwapped = isSwapped || word.hasPrefix("lift") || word.hasPrefix("rais")
            } else if let half = style.half(ofDirection: word) {
                halves.insert(half)
            } else if let count = Int(word) ?? Self.numbers[word] {
                lengths.append(count)
            } else if Self.pauses.contains(word) {
                pausing = true
            } else if Self.quick.contains(word) {
                isQuick = true
            } else if Self.none.contains(word) {
                isNone = true
            } else if let end = style.end(ofPlace: word) {
                ends.insert(end)
            } else if Self.seconds.contains(word) {
                isTimed = true
            } else if !Self.filler.contains(word) {
                others.append(word)
            }
        }
        guard others.isEmpty else {
            // "Pause briefly at the bottom" and "2.5 seconds down" are about the tempo, and leaving them out would make
            // a different one. "Brace hard" and "rest 90 seconds" are not.
            let isAboutTempo = isTimed || words.contains("pause") || (pausing && !(ends.isEmpty && lengths.isEmpty))
            return isAboutTempo && !others.contains("rest") ? .unclear : nil
        }
        // "Lower the bar" on a pulldown could be either half.
        if isSwapped, style.words == .upDown { return .unclear }
        if pausing { return pause(halves: halves, ends: ends, lengths: isNone ? lengths + [0] : lengths) }
        guard let half = halves.first else { return nil }
        guard halves.count == 1, ends.isEmpty, !isNone, lengths.count + (isQuick ? 1 : 0) == 1 else { return .unclear }
        return .half(half, lengths.first.map(LiftTempo.Part.seconds) ?? .fast)
    }

    private func pause(halves: Set<LiftTempoStyle.Start>, ends: Set<LiftTempoStyle.End>, lengths: [Int]) -> Meaning {
        guard halves.isEmpty, ends.count <= 1, lengths.count == 1, let length = lengths.first else { return .unclear }
        return .pause(length, ends.first)
    }
}
