// WorkoutAdjustmentRequest+Pairing.swift
// FernletDomainModel
//
// What an "Adjust with AI" request says about supersets, read in code like the equipment it rules out
// (WorkoutAdjustmentRequest.swift): asking for a shorter workout or for supersets lets the finishing pass
// pair any good match (the owner, 2026-12-22), and asking for no supersets stops it pairing at all. The
// model never decides a pair.
//
// The matching words are FROZEN, in the languages a request can be typed in (``FernletLanguage``: English
// and Spanish), compared without case or accents. They are matching input, never drawn: do not localize them.

import Foundation

extension WorkoutAdjustmentRequest {

    /// Which lifts an adjusted session may newly pair as supersets.
    public enum Pairing: Equatable, Sendable {
        /// A good match with at least one lift the adjustment brought in: the rule for any request.
        case newLifts
        /// Any good match, two lifts already in the session included: the request asks for a shorter
        /// workout or for supersets.
        case anyMatch
        /// Nothing: the request asks for no supersets. Pairs already in the session stay.
        case none
    }

    /// What `text` asks of supersets, clause by clause; a refusal in any clause wins.
    static func pairing(in text: String) -> Pairing {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        var asks = false
        for clause in folded.split(whereSeparator: { ",.;!?\n".contains($0) }).prefix(maxClauses) {
            let words = InjuryNoteMatcher.tokens(String(clause))
            for index in words.indices where namesSuperset(at: index, in: words) {
                if isRefused(at: index, in: words) { return .none }
                asks = true
            }
            asks = asks || asksForShorter(words)
        }
        return asks ? .anyMatch : .newLifts
    }

    // MARK: Supersets

    /// Whether the words at `index` name a superset: "superset(s)", "superserie(s)", "super set(s)".
    static func namesSuperset(at index: Int, in words: [String]) -> Bool {
        let word = words[index]
        if word.hasPrefix("superset") || word.hasPrefix("superserie") { return true }
        return word == "super" && ["set", "sets", "serie", "series"].contains(InjuryNoteMatcher.word(after: index, in: words))
    }

    /// Words that refuse what follows them.
    static let refusals: Set<String> = [
        "no", "not", "without", "skip", "avoid", "minus", "don", "dont", "never", "remove", "undo", "unlink", "stop",
        "sin", "evita", "evitar", "quita", "quitar", "nada", "tampoco",
    ]
    /// Words that show a refusal just before was about time, not about what follows ("not much time, superset it").
    static let timeNouns: Set<String> = ["time", "long", "tiempo", "min", "mins", "minutes", "minutos", "hour", "hora"]

    /// Whether a refusal among the ``span`` words before `index` is about the word there: no equipment and
    /// no word of time stands between them ("no barbell and superset the rest" refuses the barbell only) —
    /// though "no time for supersets" does refuse them.
    static func isRefused(at index: Int, in words: [String]) -> Bool {
        for at in stride(from: index - 1, through: max(0, index - span), by: -1) {
            let isTime = timeNouns.contains(words[at]) && !["for", "para"].contains(InjuryNoteMatcher.word(after: at, in: words))
            if isTime || equipmentWords[words[at]] != nil { return false }
            if refusals.contains(words[at]) { return true }
        }
        return false
    }

    // MARK: A shorter workout

    /// Phrases that ask for a shorter workout, beside ``WorkoutDayNote/shortPhrases``.
    static let shorterPhrases: [[String]] = [
        ["less", "time"], ["no", "time"], ["not", "enough", "time"], ["out", "of", "time"],
        ["don", "t", "have", "time"], ["don", "t", "have", "much", "time"], ["dont", "have", "much", "time"],
        ["poco", "tiempo"], ["menos", "tiempo"], ["sin", "tiempo"], ["no", "tengo", "tiempo"],
        ["no", "tengo", "mucho", "tiempo"], ["tengo", "prisa"], ["con", "prisa"], ["de", "prisa"],
    ]
    /// Words that ask for a shorter workout on their own, unless refused or said of a detail.
    static let shorterWords: Set<String> = [
        "shorter", "shorten", "faster", "quicker", "corto", "corta", "acorta", "acortar", "acortalo", "acortala",
        "rapido", "rapida",
    ]
    /// Details of a lift: "shorter rests" and "descanso más corto" ask nothing about the workout's length.
    static let details: Set<String> = [
        "rest", "rests", "resting", "break", "breaks", "rep", "reps", "tempo", "range", "sets",
        "descanso", "descansos", "pausa", "pausas", "repeticiones",
    ]

    /// Whether one clause asks for a shorter workout: a phrase, a word, or a time limit.
    static func asksForShorter(_ words: [String]) -> Bool {
        words.indices.contains { index in
            if (WorkoutDayNote.shortPhrases + shorterPhrases).contains(where: { WorkoutDayNote.starts($0, at: index, in: words) }) {
                return !saysDetail(near: index, in: words)
            }
            if shorterWords.contains(words[index]) {
                return !saysDetail(near: index, in: words) && !isRefused(at: index, in: words)
            }
            return statesLimit(at: index, in: words)
        }
    }

    /// Whether the word after `index`, or one of the two before it, is a detail of a lift.
    static func saysDetail(near index: Int, in words: [String]) -> Bool {
        [index - 2, index - 1, index + 1].contains { words.indices.contains($0) && details.contains(words[$0]) }
    }

    /// The shortest time that reads as the workout's: "rest only 2 minutes" is not one.
    static let shortestLimit = 10
    /// Words that make the time after them a limit, beside ``WorkoutDayNote/minuteCues``.
    static let limitCues: Set<String> = [
        "in", "within", "to", "it", "than", "less", "limit",
        "solo", "solamente", "tengo", "en", "maximo", "menos", "mas", "dure", "unos",
    ]
    /// Words that ask for a longer workout.
    static let longerWords: Set<String> = [
        "longer", "extra", "add", "extend", "more", "mas", "agrega", "anade", "alarga", "largo", "larga",
    ]

    /// Whether the words at `index` state a time limit ("only 30 minutes", "tengo media hora"): ten minutes
    /// or more, after a cue or opening the clause, in a clause that does not ask for a longer workout.
    static func statesLimit(at index: Int, in words: [String]) -> Bool {
        guard let minutes = minutes(at: index, in: words), minutes >= shortestLimit else { return false }
        let longer = words.indices.contains { at in
            guard longerWords.contains(words[at]) else { return false }
            // "no more than 30 minutes", "no más de 30 minutos".
            return !["than", "de"].contains(InjuryNoteMatcher.word(after: at, in: words))
        }
        guard !longer else { return false }
        let before = [index - 1, index - 2].filter(words.indices.contains).map { words[$0] }
        return index == 0 || before.contains { WorkoutDayNote.minuteCues.contains($0) || limitCues.contains($0) }
    }

    /// The minutes the words at `index` spell: "30 minutes", "30min", "half an hour", "an hour", "30 minutos",
    /// "media hora", "una hora"; nil for anything else.
    static func minutes(at index: Int, in words: [String]) -> Int? {
        if let english = WorkoutDayNote.minuteValue(at: index, in: words) { return english }
        let next = InjuryNoteMatcher.word(after: index, in: words)
        if words[index] == "media", next == "hora" { return 30 }
        if ["an", "one", "1", "una"].contains(words[index]), ["hour", "hora"].contains(next) {
            // The "an hour" of "half an hour" is that half hour's.
            return InjuryNoteMatcher.word(before: index, in: words) == "half" ? nil : 60
        }
        return ["minuto", "minutos"].contains(next) ? Int(words[index]) : nil
    }
}
