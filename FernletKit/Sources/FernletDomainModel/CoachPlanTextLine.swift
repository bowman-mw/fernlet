// CoachPlanTextLine.swift
// FernletDomainModel
//
// One line of a plan written in ordinary text, and the three things it can say: a set count and reps, a
// day, a week. `CoachPlanTextReader` puts the lines together.
//
// The words matched are FROZEN English (the localization wall): the prompt Fernlet copies is English.

import Foundation

/// One line of a written plan, with its Markdown, bullet and numbering taken off.
nonisolated struct CoachPlanTextLine: Equatable, Sendable {
    /// The line's words.
    var text: String
    /// Written as a heading: marked with `#`, wholly bold, or ending in a colon.
    var isHeading: Bool
    /// The cells of a table row (pipes, or the tabs a copied table pastes as), else nil.
    var cells: [String]?
    /// The superset mark the line opened with, read before it is taken off: "A1." / "B2)" / "C3" give the
    /// letter, "1a." / "2b)" the number. Lines with the same mark one after another are one group.
    var groupMark: String?

    /// `raw` read as one line, or nil for a blank one, a rule or a table's `|---|` row.
    init?(_ raw: String) {
        let plain = raw.replacing(/[\u{00A0}\u{2007}\u{202F}]/, with: " ").replacing(/[\u{200B}\u{FEFF}]/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard plain.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        cells = Self.cells(of: plain)
        let isMarked = plain.hasPrefix("#")
        let isBold = plain.wholeMatch(of: /\*\*[^*]+\*\*:?|__[^_]+__:?/) != nil
        let bare = Self.withoutMarks(cells?.filter { !Self.isBlank($0) }.joined(separator: ", ") ?? plain)
        guard !bare.isEmpty else { return nil }
        text = bare
        groupMark = cells == nil ? Self.groupMark(plain) : nil
        isHeading = cells == nil && (isMarked || isBold || bare.hasSuffix(":"))
    }

    /// `plain` without emphasis marks, a bullet, a list number, a superset mark (A1 to K9, 1a to 9f) or a
    /// leading symbol.
    private static func withoutMarks(_ plain: String) -> String {
        let start = markedStart(plain)
        let unnumbered = start.replacing(
            /^(?:[A-Ka-k]\d{1,2}[.):]?|\d{1,2}[a-fA-F][.):]?|[A-Da-d]?\d{1,2}[a-d]?[.)]|[A-D][.)])\s+/, with: "", maxReplacements: 1)
        return unnumbered.drop { !$0.isLetter && !$0.isNumber }.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `plain` from its first letter or digit, without emphasis marks.
    private static func markedStart(_ plain: String) -> String {
        String(plain.replacing(/\*\*|__|`/, with: "").drop { !$0.isLetter && !$0.isNumber })
    }

    /// The superset mark `plain` opens with: the letter of "A1." / "b2)" / "C3", uppercased, or the number of
    /// "1a." / "2b)". Nil for a plain list number ("1.") or no mark.
    static func groupMark(_ plain: String) -> String? {
        let start = markedStart(plain)
        if let match = start.prefixMatch(of: /([A-Ka-k])\d{1,2}[.):]?\s+/) { return String(match.output.1).uppercased() }
        guard let match = start.prefixMatch(of: /(\d{1,2})[a-fA-F][.):]?\s+/) else { return nil }
        return String(match.output.1)
    }

    /// A table row's trimmed cells. A row needs two, so a stray pipe or tab is not a table.
    private static func cells(of plain: String) -> [String]? {
        let divider: Character = plain.contains("|") ? "|" : "\t"
        guard plain.contains(divider) else { return nil }
        // One pipe off each end, never more: "| | Dip | 3 |" opens with an empty cell, and losing it would
        // move every column along.
        let inner = divider == "|" ? plain.replacing(/^\||\|$/, with: "") : plain
        let cells = inner.split(separator: divider, omittingEmptySubsequences: false)
            .map { $0.replacing(/\*\*|__|`/, with: "").trimmingCharacters(in: .whitespaces) }
        return cells.count >= 2 ? cells : nil
    }

    /// Whether a table cell says nothing: empty, or only a dash.
    static func isBlank(_ cell: String) -> Bool { !cell.contains { $0.isLetter || $0.isNumber } }

    /// Whether the words are few enough, and not a sentence, so they could name an exercise or a day.
    var couldBeAName: Bool { Self.couldBeAName(text) }

    static func couldBeAName(_ text: String) -> Bool {
        let letters = text.filter(\.isLetter).count
        // "I'd suggest starting with 3x8" is a sentence, not an exercise called "I'd suggest starting with".
        let sentence = /(?:^|\s)(?:i|i['’]\w+|you|your|you['’]\w+|we|it|this|that|these|most|keep|if|when)(?:\s|$)|\s(?:with|at|by|to|of|do|and|is|are|the)$/.ignoresCase()
        return text.firstMatch(of: sentence) == nil && letters >= 3 && text.count <= CoachPlanLimits.maxNameCharacters
            && text.split(separator: " ").count <= 8 && !text.hasSuffix(".") && !text.hasSuffix("!") && !text.hasSuffix("?")
    }
}

// MARK: - Sets and reps

/// A set count and reps read from a line, with the name in front of them and the words after.
nonisolated struct CoachPlanPrescription: Equatable, Sendable {
    /// The exercise's name as written; empty when the line gives only sets and reps.
    var name: String
    var sets: Int
    var reps: String
    /// Everything else the line says, kept as the exercise's guidance ("@ 185 lb, rest 2 min").
    var rest: String

    /// Reads the first sets-and-reps in `text`: "Bench press 3x8-10", "4 sets of 6–8 reps", "Sets: 3, Reps:
    /// 10", "10 reps x 3 sets". Nil when there is none.
    init?(_ text: String) {
        guard let core = Self.core(in: text) else { return nil }
        var tail = String(text[core.range.upperBound...])
        var unit = ""
        if let match = tail.prefixMatch(of: /\s*(seconds|second|secs|sec|s|minutes|minute|mins|min|meters|metres|m|yards|yd|km|miles|mi)\b/.ignoresCase()) {
            unit = Self.unit(String(match.output.1).lowercased())
            tail = String(tail[match.range.upperBound...])
        }
        tail = tail.replacing(/^\s*(?:reps|rep|repetitions)\b/.ignoresCase(), with: "", maxReplacements: 1)
        let before = Self.tidied(String(text[..<core.range.lowerBound]))
        let named = before.isEmpty ? Self.nameAfter(tail) : (before, tail)
        // "Bench press 185 lb 3x5": the weight belongs with the guidance, not in the name.
        let weight = named.0.firstMatch(of: /\s+@?\s*(\d{1,4}(?:\.\d{1,2})?\s*(?:lbs?|kgs?|%))$/.ignoresCase())
        let load = weight.map { String($0.output.1) }
        name = weight.map { Self.tidied(String(named.0[..<$0.range.lowerBound])) } ?? named.0
        sets = core.sets
        reps = core.reps + unit
        rest = [core.setsWords, load, Self.guidance(named.1)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The matched numbers, where they sit, and the set range's own words ("3-4 sets") when it was one.
    private struct Core {
        var range: Range<String.Index>
        var sets: Int
        var reps: String
        var setsWords: String?
    }

    private static func core(in text: String) -> Core? {
        let labelled = /sets?\s*[:=]\s*(\d{1,2})(?:\s*(?:-|–|—|to)\s*(\d{1,2}))?[^\d\n]{0,12}?reps?\s*[:=]\s*(amrap|max|failure|\d{1,4}(?:\s*(?:-|–|—|to|\/)\s*\d{1,4}){0,9}\+?)/.ignoresCase()
        if let match = text.firstMatch(of: labelled) {
            return core(match.range, sets: match.output.1, upTo: match.output.2, reps: match.output.3)
        }
        let repsFirst = /(\d{1,4}(?:\s*(?:-|–|—|to)\s*\d{1,4})?)\s*reps?\s*(?:x|×|for|,)?\s*(\d{1,2})\s*sets?\b/.ignoresCase()
        if let match = text.firstMatch(of: repsFirst) {
            return core(match.range, sets: match.output.2, upTo: nil, reps: match.output.1)
        }
        let usual = /(?:^|[^\d.,\/])(\d{1,2})(?:\s*(?:-|–|—|to)\s*(\d{1,2}))?\s*(?:(?:sets?|rounds?)\s*(?:of|x|×|,|:|-|–)?|[x×*])\s*(?:to\s+)?(amrap|max|failure|\d{1,4}(?:\s*(?:-|–|—|to|\/)\s*\d{1,4}){0,9}\+?)/.ignoresCase()
        guard let match = text.firstMatch(of: usual) else { return nil }
        return core(match.output.1.startIndex..<match.range.upperBound, sets: match.output.1, upTo: match.output.2,
                    reps: match.output.3)
    }

    private static func core(_ range: Range<String.Index>, sets: Substring, upTo: Substring?, reps: Substring) -> Core? {
        guard let count = Int(sets), count > 0 else { return nil }
        let plain = reps.replacing(/\s*(?:–|—|to)\s*/.ignoresCase(), with: "-").replacing(/\s*([\-\/])\s*/) { "\($0.output.1)" }
        let text = Int(plain.prefix(1)) == nil ? (plain.lowercased() == "amrap" ? "AMRAP" : plain.lowercased()) : String(plain)
        return Core(range: range, sets: count, reps: text, setsWords: upTo.map { "\(sets)-\($0) sets" })
    }

    /// Reps counted in time or distance, spaced the way the planner writes a hold ("30 s").
    private static func unit(_ word: String) -> String {
        switch word {
        case "s", "sec", "secs", "second", "seconds": " s"
        case "min", "mins", "minute", "minutes": " min"
        case "m", "meters", "metres": " m"
        default: " \(word)"
        }
    }

    /// `text` without the punctuation and joining words around a name.
    static func tidied(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " \t-–—:,;|([@=•"))
            .replacing(/\s+(?:for|do|x)$/.ignoresCase(), with: "", maxReplacements: 1)
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t-–—:,;|"))
    }

    /// A name written after the numbers ("3 x 10 push-ups, slow"), and what follows it.
    private static func nameAfter(_ tail: String) -> (String, String) {
        let words = tail.trimmingCharacters(in: CharacterSet(charactersIn: " \t-–—:")).replacing(/^of\s+/.ignoresCase(), with: "")
        // A bracket, an @ or a comma right after the numbers opens a note, not a name.
        guard words.first?.isLetter == true, tail.first != ",", tail.first != ";" else { return ("", tail) }
        let end = words.firstMatch(of: /\s*(?:[,;@(–—]|\s-\s)/)?.range.lowerBound ?? words.endIndex
        let name = tidied(String(words[..<end]))
        return isSuffixOfReps(name) ? ("", tail) : (name, String(words[end...]))
    }

    /// Whether the words only say how the reps are done ("each side", "per leg"), so they name nothing.
    private static func isSuffixOfReps(_ words: String) -> Bool {
        words.prefixMatch(of: /(?:each|per|every|a|rest|at|with|then|tempo|rpe|rir|between|total|hold)\b/.ignoresCase()) != nil
    }

    /// The line's remaining words as guidance. Brackets are dropped: the saved line puts its own around it.
    static func guidance(_ tail: String) -> String {
        tail.replacing(/^\s*\/\s*/, with: "per ", maxReplacements: 1)
            .replacing(/\s*[(\[]/, with: ", ").replacing(/[)\]]/, with: "")
            .replacing(/\s+/, with: " ").replacing(/(?:\s*,)+/, with: ",")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;-–—:|."))
    }

    /// The rest the guidance asks for ("rest 2 min", "90s rest"), or nil. A bare small number after
    /// "rest" is minutes.
    static func restSeconds(in guidance: String) -> Int? {
        let after = guidance.firstMatch(of: /rest[^\d\n]{0,12}(\d[^,;]{0,24})/.ignoresCase()).map { String($0.output.1) }
        let before = guidance.firstMatch(of: /(\d[\d\s:.\-–]{0,8}(?:seconds|secs|sec|s|minutes|mins|min))\s+rest/.ignoresCase())
            .map { String($0.output.1) }
        guard let words = after ?? before, let seconds = CoachPlanLooseValues.seconds(in: words) else { return nil }
        let isBare = !words.contains(where: \.isLetter) && !words.contains(":")
        return isBare && seconds <= 10 ? seconds * 60 : seconds
    }
}

// MARK: - Day and week headings

/// A line that opens one or more days: "Day 1 – Push", "Monday & Thursday: Upper", "Days 3-4: Rest".
nonisolated struct CoachPlanDayHeading: Equatable, Sendable {
    /// The days' own numbers, or empty when the line names weekdays.
    var numbers: [Int] = []
    /// The weekdays named, 1 for Sunday to 7 for Saturday as `Calendar` counts them.
    var weekdays: [Int] = []
    /// What the day is called ("Push"); may be empty.
    var title: String
    /// Exercises written on the same line ("Monday: Bench press 3x5, Row 3x8"); may be empty.
    var body: String

    init?(_ text: String) {
        guard let found = Self.numbered(text) ?? Self.named(text) else { return nil }
        numbers = found.numbers
        weekdays = found.weekdays
        (title, body) = Self.titleAndBody(String(found.rest))
    }

    private typealias Opening = (numbers: [Int], weekdays: [Int], rest: Substring)

    private static func numbered(_ text: String) -> Opening? {
        guard let match = text.prefixMatch(of: /days?\s*(\d{1,2})(?:\s*(?:-|–|—|to)\s*(\d{1,2})(?=\s*(?:[:\-–—(|]|$)))?((?:\s*(?:,|&|\/|and)\s*(?:day\s*)?\d{1,2}\b){0,6})/.ignoresCase()),
              let first = Int(match.output.1) else { return nil }
        var numbers = [first]
        if let last = match.output.2.flatMap({ Int($0) }), last > first, last - first < CoachPlanLimits.maxDays {
            numbers = Array(first...last)
        }
        numbers += match.output.3.matches(of: /\d{1,2}/).compactMap { Int($0.output) }
        return (numbers, [], text[match.range.upperBound...])
    }

    private static func named(_ text: String) -> Opening? {
        var found: [Int] = []
        var rest = text[...]
        // A week has seven days, so the list of them ends by then.
        for _ in 0..<7 {
            guard let match = rest.prefixMatch(of: /(monday|mon|tuesday|tues|tue|wednesday|wed|thursday|thurs|thur|thu|friday|fri|saturday|sat|sunday|sun)\b\s*(\/|&|,|and\b|\+)?\s*/.ignoresCase()),
                  let weekday = weekdayNumber(match.output.1) else { break }
            let isShort = !match.output.1.lowercased().hasSuffix("day")
            let after = rest[match.output.1.endIndex...]
            // "Sun salutation" is an exercise: a short name opens a day only with punctuation after it.
            if isShort, after.prefixMatch(of: /\s*(?:[:\-–—(|\/&,+]|and\b|$)/.ignoresCase()) == nil { return nil }
            found.append(weekday)
            rest = rest[match.range.upperBound...]
            if match.output.2 == nil { break }
        }
        return found.isEmpty ? nil : ([], found, rest)
    }

    private static func weekdayNumber(_ name: Substring) -> Int? {
        ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
    }

    /// The day's name, and any exercises on the same line. "Push: Bench press 3x5" is both.
    private static func titleAndBody(_ rest: String) -> (String, String) {
        let words = rest.replacing(/^[\s:.\-–—|,)]*(?:\((?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\))?[\s:.\-–—|,)]*/.ignoresCase(), with: "", maxReplacements: 1)
        guard let prescription = CoachPlanPrescription(words) else { return (tidiedTitle(words), "") }
        guard !prescription.name.isEmpty, let colon = words.firstIndex(of: ":"),
              CoachPlanPrescription(String(words[..<colon])) == nil else { return ("", words) }
        return (tidiedTitle(String(words[..<colon])), String(words[words.index(after: colon)...]))
    }

    private static func tidiedTitle(_ words: String) -> String {
        let plain = CoachPlanPrescription.tidied(words)
        let unwrapped = words.hasPrefix("(") && plain.hasSuffix(")") ? String(plain.dropLast()) : plain
        return String(unwrapped.prefix(CoachPlanLimits.maxNameCharacters))
    }
}

/// A line that opens a week: "Week 2", "Weeks 1-4", "Week 1 – Day 1: Push".
nonisolated struct CoachPlanWeekHeading: Equatable, Sendable {
    var week: Int
    /// The heading covers more than one week, of which only the first is read.
    var isRange: Bool
    /// What follows the week on the same line.
    var rest: String

    init?(_ text: String) {
        guard let match = text.prefixMatch(of: /weeks?\s*(\d{1,2})(?:\s*(?:-|–|—|to|&|and)\s*(\d{1,2}))?\b[\s:.\-–—|,)]*/.ignoresCase()),
              let number = Int(match.output.1), number > 0 else { return nil }
        week = number
        isRange = match.output.2 != nil
        rest = String(text[match.range.upperBound...])
    }
}
