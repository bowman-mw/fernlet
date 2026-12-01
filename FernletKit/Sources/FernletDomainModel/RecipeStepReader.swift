import Foundation

// Recipe step tags (owner 2026-11-30): "pull temp, time, and cooking method" out of every recipe step.
// Design: shared notes `cooked-alcohol-steps-design-2026-11-30.md`.
//
// How the words are read (the helpers are the `RecipeStepReader*.swift` files beside this one):
// the text is folded (lowercase, no accents, "º" → "°") and split into words, numbers and sentences;
// the short text before a colon that starts a sentence is a label ("Oven 1 hour:"), which names no
// method and whose time counts only when the words state none. Each stated time is governed by the
// nearest method word before it in its clause (else after it; mix words last; with none in the
// sentence, the step's last heated word). Alternatives ("4 hours, or overnight", "Pressure Cooker: …
// Slow Cooker: …", "Alternatively, …") keep the shortest. The step's time is its heated times added
// (with no heat at all, its other times), and its method the heated one carrying the longest time.

/// Reads a recipe step's cooking method, time and heat out of its own words, in English and Spanish,
/// in code (never a model), so the same words give the same tags on every route: a web page, pasted
/// text, a shared page, a step typed by hand, a recipe received from a friend.
///
/// The words are never changed. The reader only fills tags a step does not have; a tag the person set
/// is theirs (``reread(_:previousText:preceding:)``).
public nonisolated enum RecipeStepReader {
    /// What one step's words say: its method, its time (short end and, for a range, long end, in
    /// seconds) and its heat. All nil when the words name none.
    public struct Reading: Equatable, Sendable {
        /// The method the words name, or nil.
        public var method: RecipeStepMethod?
        /// The step's time, or the short end of a range, in seconds; nil when none is stated.
        public var durationSeconds: Int?
        /// The long end of a stated range, in seconds; nil for a single time.
        public var durationUpToSeconds: Int?
        /// The heat the words name, or nil.
        public var heat: RecipeStepHeat?

        /// A reading with the given tags.
        public init(method: RecipeStepMethod? = nil, durationSeconds: Int? = nil,
                    durationUpToSeconds: Int? = nil, heat: RecipeStepHeat? = nil) {
            self.method = method
            self.durationSeconds = durationSeconds
            self.durationUpToSeconds = durationUpToSeconds
            self.heat = heat
        }
    }

    /// What a step says about an ingredient named by `words` (lowercased whole words, e.g.
    /// ["wine","vino"]), read from the first sentence that names it to the end of the step. The
    /// cooked-alcohol rule reads it to learn how much heat a drink sees after it goes in.
    public struct Mention: Equatable, Sendable {
        /// The mentioning sentence takes the pan off the heat, or adds it to something just removed
        /// from the heat ("remove from heat and stir in", "off the heat", "fuera del fuego",
        /// "retira del fuego").
        public var offHeat: Bool
        /// The mention's sentence or a later one in the step sets it alight.
        public var flamed: Bool
        /// A pressure cooker follows the mention in this step.
        public var sealed: Bool
        /// The heated time stated from the mentioning sentence to the end of the step (short ends;
        /// alternatives the shortest; a label's time once); nil when no number is stated.
        public var heatedSeconds: Int?
        /// A heated method applies from the mention on within the step (boil, simmer, bake…).
        public var heated: Bool

        /// A mention with the given facts.
        public init(offHeat: Bool = false, flamed: Bool = false, sealed: Bool = false,
                    heatedSeconds: Int? = nil, heated: Bool = false) {
            self.offHeat = offHeat
            self.flamed = flamed
            self.sealed = sealed
            self.heatedSeconds = heatedSeconds
            self.heated = heated
        }
    }

    /// What `text` says, with `carriedOven` (the oven temperature an earlier "Preheat" step set) used
    /// when the step goes into the oven without naming a temperature.
    public static func read(_ text: String, carriedOven: RecipeStepHeat? = nil) -> Reading {
        let scan = RecipeStepScan(text)
        let conclusion = RecipeStepInterpreter.conclusion(of: scan, from: 0, carriedOven: carriedOven)
        let short = conclusion.short
        let long = conclusion.long.flatMap { long in (short ?? 0) < long ? long : nil }
        return Reading(method: conclusion.method, durationSeconds: short, durationUpToSeconds: long,
                       heat: conclusion.heat?.validated)
    }

    /// `steps` with every tag a step lacks filled from its words, in order, carrying an oven
    /// temperature forward from a "Preheat" step. A tag a step already has (the person's timer, a
    /// method they chose) is never replaced.
    public static func filled(_ steps: [RecipeStep]) -> [RecipeStep] {
        var carried: RecipeStepHeat?
        return steps.map { step in
            let reading = read(step.text, carriedOven: carried)
            carried = ovenCarried(after: step, previous: carried)
            return filling(step, from: reading)
        }
    }

    /// `step` after the person retyped its words from `previousText`: each tag that still equals what
    /// `previousText` read is replaced by what the new words read; a tag the person changed is kept.
    /// `preceding` are the steps before it (for a carried oven temperature).
    public static func reread(_ step: RecipeStep, previousText: String, preceding: [RecipeStep]) -> RecipeStep {
        let carried = preceding.reduce(nil) { ovenCarried(after: $1, previous: $0) }
        let before = read(previousText, carriedOven: carried)
        let after = read(step.text, carriedOven: carried)
        var result = step
        if step.method == before.method { result.method = after.method }
        if step.durationSeconds == before.durationSeconds, step.durationUpToSeconds == before.durationUpToSeconds {
            result.durationSeconds = after.durationSeconds
            result.durationUpToSeconds = after.durationUpToSeconds
        }
        if step.heat == before.heat { result.heat = after.heat }
        return result
    }

    /// What `text` says about the ingredient named by `words`; nil when the text never names any of
    /// them (whole words, case- and accent-insensitive; a word may be a phrase, "red wine").
    public static func mention(of words: Set<String>, in text: String) -> Mention? {
        let scan = RecipeStepScan(text)
        let phrases = words.map { RecipeStepLexer.tokens(of: $0).filter { $0.kind == .word }.map(\.text) }
            .filter { !$0.isEmpty }
        let position = scan.tokens.indices.first { index in
            phrases.contains { RecipeStepMethodScanner.matches($0, in: scan.tokens, at: index) }
        }
        guard let position else { return nil }
        return RecipeStepMentionReader.mention(at: position, in: scan)
    }

    /// `step` with its missing tags taken from `reading`; a timer it has keeps no long end added.
    static func filling(_ step: RecipeStep, from reading: Reading) -> RecipeStep {
        var result = step
        if result.method == nil { result.method = reading.method }
        if result.durationSeconds == nil, let seconds = reading.durationSeconds {
            result.durationSeconds = seconds
            if result.durationUpToSeconds == nil, let upTo = reading.durationUpToSeconds, upTo > seconds {
                result.durationUpToSeconds = upTo
            }
        }
        if result.heat == nil { result.heat = reading.heat?.validated }
        return result
    }

    /// The oven temperature carried past `step`: its own oven heat, else the one its words name,
    /// else `previous`.
    static func ovenCarried(after step: RecipeStep, previous: RecipeStepHeat?) -> RecipeStepHeat? {
        if let heat = step.heat, heat.isOven { return heat }
        return RecipeStepHeatScanner.ovens(in: RecipeStepLexer.tokens(of: step.text)).first?.heat ?? previous
    }
}

/// Reads a ``RecipeStepReader/Mention`` at a token of a scanned step (internal).
nonisolated enum RecipeStepMentionReader {
    /// The mention whose first word is the token at `position`.
    static func mention(at position: Int, in scan: RecipeStepScan) -> RecipeStepReader.Mention {
        let sentence = scan.tokens[position].sentence
        let conclusion = RecipeStepInterpreter.conclusion(of: scan, from: sentence, carriedOven: nil)
        let kept = conclusion.selection.mentions
        return RecipeStepReader.Mention(
            offHeat: isOffHeat(at: position, in: scan),
            flamed: kept.contains { $0.method == .flambe },
            sealed: kept.contains { $0.method == .pressureCook && $0.start > position },
            heatedSeconds: conclusion.heated ? conclusion.short : nil,
            heated: conclusion.heated)
    }

    /// True when the mention's sentence is off the heat, or the sentence before it took the pan off
    /// and nothing heated it again before the mention.
    static func isOffHeat(at position: Int, in scan: RecipeStepScan) -> Bool {
        let sentence = scan.tokens[position].sentence
        if scan.offHeat.contains(where: { scan.tokens[$0].sentence == sentence }) { return true }
        guard let marker = scan.offHeat.last(where: { scan.tokens[$0].sentence == sentence - 1 }) else { return false }
        return !scan.mentions.contains { $0.isHeated && $0.start > marker && $0.start < position }
    }
}
