// CoachPlanGroupWords.swift
// FernletDomainModel
//
// The words of a written plan that group lifts into a superset or prescribe a drop set (supersets, step 4,
// 2026-12-21). `CoachPlanTextReader` reads the lines; this says what their superset and drop-set words mean:
//
// - a heading that opens a group: "Superset A:", "Superset 1", "Circuit:", "Giant set:", "Tri-set:";
// - a line that joins two lifts: "Bench press 3x8 superset with Barbell row 3x8";
// - Fernlet's own cue copied back in: "Leg curl - 3 x 12 (superset A)";
// - a drop set: "drop set", "+ drop set", "drop to half (weight)", "drop 20%", "drop to 60%", then "to
//   failure" or "then 10 reps". With no weight named it is half; with no reps, to failure.
//
// The words matched are FROZEN English (the localization wall): the prompt Fernlet copies is English.

import Foundation

/// Reads the superset and drop-set words of a written plan's lines.
nonisolated enum CoachPlanGroupWords {

    // MARK: - Groups

    /// What follows a heading that opens a group ("Superset A: Bench press 3x8" → "Bench press 3x8", "Circuit:"
    /// → ""), or nil when the line is no such heading. "Circuit training 30 min" is an activity, not a
    /// heading: words after the heading word need a colon or a dash before them.
    static func groupHeadingBody(_ line: CoachPlanTextLine) -> String? {
        guard line.cells == nil, let match = line.text.prefixMatch(of: headingPattern) else { return nil }
        let body = String(line.text[match.range.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard body.isEmpty || match.output.1 != nil || line.isHeading else { return nil }
        return body
    }

    /// "Superset", "Supersets", "Super set", "Circuit", "Giant set", "Tri-set", then an optional label ("A",
    /// "2"), an optional bracket ("(3 rounds)") and an optional colon or dash.
    private static var headingPattern: Regex<(Substring, Substring?)> {
        #/(?:super[- ]?sets?|circuits?|giant[- ]?sets?|tri[- ]?sets?)\b(?:\s+(?:[A-Ka-k]|\d{1,2})\b)?\s*(?:\([^)]{0,40}\))?\s*([:\-–—])?/#
            .ignoresCase()
    }

    /// The lifts of a heading's own line, split at commas, semicolons, a spaced "/", "+" or "&", or "and";
    /// empty when any part isn't a whole lift.
    static func headingParts(_ body: String) -> [CoachPlanPrescription] {
        let parts = body.split(separator: #/\s*[,;]\s*|\s+[\/+&]\s+|\s+and\s+/#.ignoresCase())
            .prefix(WorkoutSupersets.maximumMembers + 1)
        guard parts.count > 1 else { return [] }
        let read = parts.compactMap { CoachPlanPrescription(String($0)) }
        let areWhole = read.allSatisfy { !$0.name.isEmpty && CoachPlanTextLine.couldBeAName($0.name) }
        return read.count == parts.count && areWhole ? read : []
    }

    /// The lifts of "Bench press 3x8 superset with Barbell row 3x8" (also "paired with", "alternate with"),
    /// or empty when the line joins none. A lift written without sets and reps takes the first one's.
    static func joinedParts(_ text: String) -> [CoachPlanPrescription] {
        let joiner = #/\s*[,;]?\s*\b(?:super[- ]?set(?:ted)?|paired|alternat(?:e|ed|ing))\s+with\s+/#.ignoresCase()
        let parts = text.split(separator: joiner).prefix(WorkoutSupersets.maximumMembers)
        guard parts.count > 1, let first = CoachPlanPrescription(String(parts[0])), !first.name.isEmpty else { return [] }
        var read = [first]
        for part in parts.dropFirst() {
            let words = String(part).trimmingCharacters(in: .whitespaces)
            if let prescription = CoachPlanPrescription(words), !prescription.name.isEmpty {
                read.append(prescription)
            } else if CoachPlanTextLine.couldBeAName(words) {
                var same = first
                same.name = words
                same.rest = ""
                read.append(same)
            }
        }
        return read.count == parts.count ? read : []
    }

    /// The group Fernlet's own cue names in a line's words ("…, superset A" from "(superset A)"), and the
    /// words without it.
    static func supersetCue(in words: String) -> (label: String, rest: String)? {
        let clauses = clauses(of: words)
        guard let index = clauses.firstIndex(where: { $0.wholeMatch(of: cuePattern) != nil }),
              let match = clauses[index].wholeMatch(of: cuePattern) else { return nil }
        var rest = clauses
        rest.remove(at: index)
        return (String(match.output.1).uppercased(), rest.joined(separator: ", "))
    }

    private static var cuePattern: Regex<(Substring, Substring)> {
        #/super[- ]?set\s+([A-Ka-k])/#.ignoresCase()
    }

    // MARK: - Drop sets

    /// A drop set the words prescribe, the words in front of it in its own clause ("Leg extension" of
    /// "Leg extension drop set"), and the clauses it didn't use.
    struct DropReading: Equatable {
        /// The drop.
        var dropSet: WorkoutDropSet
        /// The clause's words before the drop's, without joining words ("+", "with a", "then").
        var before: String
        /// The other clauses, joined with commas.
        var rest: String
    }

    /// The drop set `words` prescribe, or nil when they name none. "To failure" alone is not a drop set.
    ///
    /// The words are read as clauses (split at commas and semicolons): the first clause naming a drop, then
    /// the clauses straight after it that only say how far or how long ("to failure", "then 10 reps",
    /// "60%").
    static func dropSet(in words: String) -> DropReading? {
        let clauses = clauses(of: words)
        guard let first = clauses.firstIndex(where: { $0.firstMatch(of: triggerPattern) != nil }),
              let trigger = clauses[first].firstMatch(of: triggerPattern) else { return nil }
        var end = first + 1
        for index in clauses.indices.dropFirst(first + 1) {
            guard clauses[index].prefixMatch(of: continuationPattern) != nil else { break }
            end = index + 1
        }
        let opening = clauses[first]
        let said = ([String(opening[trigger.range.lowerBound...])] + clauses[(first + 1)..<end]).joined(separator: ", ")
        let before = CoachPlanPrescription.tidied(String(opening[..<trigger.range.lowerBound])).replacing(fillerPattern, with: "")
        let rest = Array(clauses[..<first]) + clauses[end...]
        return DropReading(dropSet: WorkoutDropSet(weightPercent: percent(in: said), reps: reps(in: said)),
                           before: CoachPlanPrescription.tidied(String(before)), rest: rest.joined(separator: ", "))
    }

    /// Words that name a drop: "drop set", "dropset", "strip set", "drop to half", "drop (the weight) to 60%",
    /// "drop by 20%", "drop 20%", "drop half", "drop to a lighter weight". "Drop to one knee" names none.
    private static var triggerPattern: Regex<Substring> {
        #/\b(?:drop[- ]?sets?|strip[- ]?sets?|drop(?:ping)?\s+(?:the\s+)?(?:weight\s+|load\s+)?(?:to|by)\s+(?:half|\d|a\s+lighter|lighter)|drop\s+\d{1,2}\s*%|drop\s+(?:the\s+)?half)/#
            .ignoresCase()
    }

    /// A clause that goes on saying how the drop is done.
    private static var continuationPattern: Regex<Substring> {
        #/(?:and\s+|then\s+|&\s*)?(?:go\s+|keep\s+going\s+|continue\s+|do\s+|rep\s+out\s+)?(?:to\s+failure|until\s+failure|failure|amrap|max\s+reps|for\s+\d|\d{1,2}\s*(?:more\s+)?reps?\b|x\s*\d|\d{1,3}\s*%|half)/#
            .ignoresCase()
    }

    /// Joining words left at the end of the words before a drop ("+", "with a", "then", "last set").
    private static var fillerPattern: Regex<Substring> {
        #/(?:\s|[+&\/]|\b(?:then|and|plus|with|a|w|on|the|last|final|set|into)\b)*$/#.ignoresCase()
    }

    /// The drop's weight as a percentage of the set's: "half" is 50, "to 60%" is 60, "by 20%" or "drop 20%"
    /// is 80; none named is half.
    static func percent(in words: String) -> Int {
        if words.firstMatch(of: #/\bhalf\b/#.ignoresCase()) != nil { return 50 }
        let less = #/(?:\bby\s+|\bdrop(?:ping)?\s+(?:the\s+)?(?:weight\s+|load\s+)?)(\d{1,2})\s*%/#.ignoresCase()
        if let match = words.firstMatch(of: less), let cut = Int(match.output.1) { return 100 - cut }
        guard let match = words.firstMatch(of: #/(\d{1,3})\s*%/#), let percent = Int(match.output.1) else {
            return WorkoutDropSet.defaultPercent
        }
        return percent
    }

    /// The drop's reps ("then 10 reps", "for 12", "x 8"), or nil for to failure.
    static func reps(in words: String) -> Int? {
        guard words.firstMatch(of: #/failure|amrap|max\s+reps/#.ignoresCase()) == nil else { return nil }
        if let match = words.firstMatch(of: #/(\d{1,2})\s*(?:more\s+)?reps?\b/#.ignoresCase()) { return Int(match.output.1) }
        guard let match = words.firstMatch(of: #/(?:\bfor|\bx|×)\s*(\d{1,2})\b/#.ignoresCase()) else { return nil }
        return Int(match.output.1)
    }

    /// `words` split at commas and semicolons, trimmed, without empty clauses.
    private static func clauses(of words: String) -> [String] {
        words.split(whereSeparator: { $0 == "," || $0 == ";" }).prefix(CoachPlanLimits.maxTextCharacters)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: - One lift

    /// One lift as the reader keeps it: its name and guidance without the superset and drop-set words, the
    /// drop they prescribe, and the group Fernlet's own cue named.
    struct Lift: Equatable {
        /// The name, without drop-set words.
        var name: String
        /// The guidance, without the drop-set words or the superset cue.
        var guidance: String
        /// The drop the words prescribe.
        var dropSet: WorkoutDropSet?
        /// The group a "(superset A)" cue named.
        var cueLabel: String?
        /// The switch a "(switch 0 s)" cue gave.
        var switchSeconds: Int?
    }

    /// `prescription`'s lift. A drop named in the name ("Leg extension + drop set 3x12") is taken out of it,
    /// unless nothing that could be a name is left.
    static func lift(_ prescription: CoachPlanPrescription) -> Lift {
        var lift = Lift(name: prescription.name, guidance: prescription.rest)
        if let cue = supersetCue(in: lift.guidance) {
            lift.cueLabel = cue.label
            lift.guidance = cue.rest
        }
        let said = clauses(of: lift.guidance)
        if let index = said.firstIndex(where: { WorkoutPacingCue.switchSeconds(inClause: $0) != nil }) {
            lift.switchSeconds = WorkoutPacingCue.switchSeconds(inClause: said[index])
            lift.guidance = (said[..<index] + said[(index + 1)...]).joined(separator: ", ")
        }
        if prescription.name.firstMatch(of: triggerPattern) != nil,
           let read = dropSet(in: [prescription.name, lift.guidance].filter { !$0.isEmpty }.joined(separator: ", ")),
           CoachPlanTextLine.couldBeAName(read.before) {
            lift.name = read.before
            lift.dropSet = read.dropSet
            lift.guidance = read.rest
        } else if let read = dropSet(in: lift.guidance) {
            lift.dropSet = read.dropSet
            lift.guidance = [read.before, read.rest].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return lift
    }

    /// Whether `name` is only drop-set words ("Drop set" of "Drop set: 1 x 12"), so the line is the drop of
    /// the lift above it, not a lift.
    static func namesOnlyADrop(_ name: String) -> Bool {
        guard let read = dropSet(in: name) else { return false }
        return read.before.isEmpty && read.rest.isEmpty
    }
}
