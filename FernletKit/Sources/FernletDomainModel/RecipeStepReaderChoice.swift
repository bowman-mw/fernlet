import Foundation

/// A stated time with what it heats: the method word that governs it, resolved.
nonisolated struct RecipeStepAttributedTime: Equatable, Sendable {
    /// The time.
    var time: RecipeStepTime
    /// True when a heated method governs it.
    var heated: Bool
    /// The governing method, or nil (a rest, a plain "cook" with nothing around it, no word at all).
    var method: RecipeStepMethod?
}

/// The times and method words of a step that survive its alternatives, and the token spans set aside.
nonisolated struct RecipeStepSelection: Sendable {
    /// The kept times.
    var items: [RecipeStepAttributedTime]
    /// The kept method words (labels left out).
    var mentions: [RecipeStepMethodMention]
    /// Token spans of the alternatives not chosen.
    var excluded: [Range<Int>]
    /// The first token read (a mention reads from its own sentence on).
    var firstToken: Int

    /// True when a heat or word at `position` is in the kept part of the step.
    func allows(_ position: Int) -> Bool {
        position >= firstToken && !excluded.contains { $0.contains(position) }
    }
}

/// Decides which method word governs each stated time (internal to ``RecipeStepReader``).
nonisolated enum RecipeStepAttribution {
    /// `time` with its governing method: the nearest method word before it in its clause, else after
    /// it, mix words last; with none in the sentence, the step's last heated word before it.
    static func attributed(_ time: RecipeStepTime, in scan: RecipeStepScan) -> RecipeStepAttributedTime {
        let governor = governing(time, in: scan)
        guard !time.overnight else {
            let quiet = governor?.method.flatMap { $0.isHeated ? nil : $0 }
            return RecipeStepAttributedTime(time: time, heated: false, method: quiet)
        }
        guard let governor else { return RecipeStepAttributedTime(time: time, heated: false, method: nil) }
        switch governor.kind {
        case .method(let method): return RecipeStepAttributedTime(time: time, heated: method.isHeated, method: method)
        case .generic: return RecipeStepAttributedTime(time: time, heated: true, method: resolvedGeneric(governor, in: scan))
        case .rest: return RecipeStepAttributedTime(time: time, heated: false, method: nil)
        }
    }

    /// The method word governing `time`, or nil.
    static func governing(_ time: RecipeStepTime, in scan: RecipeStepScan) -> RecipeStepMethodMention? {
        let body = scan.mentions.filter { !$0.isLabel }
        let segment = scan.segment(containing: time.start)
        if let local = nearest(body.filter { segment.contains($0.start) }, to: time) { return local }
        if let inSentence = nearest(body.filter { $0.sentence == time.sentence }, to: time) { return inSentence }
        return body.last { $0.sentence < time.sentence && $0.isHeated }
    }

    /// The nearest word before `time` (a mix word only when no other is before it), else after it.
    static func nearest(_ mentions: [RecipeStepMethodMention], to time: RecipeStepTime) -> RecipeStepMethodMention? {
        let main = mentions.filter { !$0.isMix }
        let mix = mentions.filter(\.isMix)
        return main.last { $0.end <= time.start } ?? mix.last { $0.end <= time.start }
            ?? main.first { $0.start >= time.end } ?? mix.first { $0.start >= time.end }
    }

    /// What a plain "cook" means: a named heated method in its sentence; else the heated method a
    /// label names ("Fry bacon: Add bacon and cook …"); else bake beside an oven temperature; else
    /// simmer when the step names a hob heat or a liquid; else nil.
    static func resolvedGeneric(_ mention: RecipeStepMethodMention, in scan: RecipeStepScan) -> RecipeStepMethod? {
        let named = scan.mentions.filter { !$0.isLabel && $0.sentence == mention.sentence && $0.method?.isHeated == true }
        if let near = named.last(where: { $0.end <= mention.start }) ?? named.first(where: { $0.start >= mention.end }) {
            return near.method
        }
        let labelled = scan.mentions.last { $0.isLabel && $0.start < mention.start && $0.method?.isHeated == true }
        if let labelled { return labelled.method }
        if scan.ovens.contains(where: { $0.sentence == mention.sentence }) { return .bake }
        return !scan.hobs.isEmpty || scan.hasLiquid ? .simmer : nil
    }
}

/// Sets aside the alternatives a step offers, keeping the shortest (internal to ``RecipeStepReader``).
nonisolated enum RecipeStepSelector {
    /// The kept times and method words of `scan` from sentence `first` on.
    static func selection(of scan: RecipeStepScan, from first: Int) -> RecipeStepSelection {
        let items = scan.times.filter { !$0.ignored && !$0.isLabel && $0.sentence >= first }
            .map { RecipeStepAttribution.attributed($0, in: scan) }
        let firstToken = scan.span(sentences: first, through: scan.lastSentence).lowerBound
        var selection = RecipeStepSelection(items: items, mentions: [], excluded: [], firstToken: firstToken)
        selection.excluded = clauseExclusions(scan, items: items, from: first)
        let remaining = items.filter { selection.allows($0.time.start) }
        selection.excluded += branchExclusions(scan, items: remaining, from: first)
        selection.items = items.filter { selection.allows($0.time.start) }
        selection.mentions = scan.mentions.filter { !$0.isLabel && selection.allows($0.start) }
        return selection
    }

    /// Within one sentence, "… 4 hours, or overnight": every option but the shortest.
    static func clauseExclusions(_ scan: RecipeStepScan, items: [RecipeStepAttributedTime], from first: Int) -> [Range<Int>] {
        let sentences = Set(scan.separators.map { scan.tokens[$0].sentence }).filter { $0 >= first }
        var excluded: [Range<Int>] = []
        for sentence in sentences.sorted() {
            let whole = scan.span(sentences: sentence, through: sentence)
            let bounds = [whole.lowerBound] + scan.separators.filter { whole.contains($0) } + [whole.upperBound]
            let segments = bounds.indices.dropLast().map { bounds[$0]..<bounds[$0 + 1] }
            excluded += unchosen(segments, items: items)
        }
        return excluded
    }

    /// Across sentences, "Pressure cooker: … Slow cooker: … Stovetop: …": every option but the shortest.
    static func branchExclusions(_ scan: RecipeStepScan, items: [RecipeStepAttributedTime], from first: Int) -> [Range<Int>] {
        let groups = RecipeStepBranches.groups(in: scan, from: first)
        guard groups.count >= 2 else { return [] }
        let spans = groups.map { scan.span(sentences: $0.lowerBound, through: $0.upperBound) }
        guard let best = shortest(spans, items: items) else { return [] }
        return spans.filter { $0 != best }
    }

    /// The options among `spans` that hold a time, all but the shortest (empty with fewer than two).
    static func unchosen(_ spans: [Range<Int>], items: [RecipeStepAttributedTime]) -> [Range<Int>] {
        guard let best = shortest(spans, items: items) else { return [] }
        return spans.filter { span in span != best && items.contains { span.contains($0.time.start) } }
    }

    /// The shortest of the options among `spans` that hold a time; nil with fewer than two such options.
    static func shortest(_ spans: [Range<Int>], items: [RecipeStepAttributedTime]) -> Range<Int>? {
        let options = spans.filter { span in items.contains { span.contains($0.time.start) } }
        guard options.count >= 2 else { return nil }
        return options.min { value(of: items, in: $0) < value(of: items, in: $1) }
    }

    /// An option's time: its heated times added, or its other times when none is heated.
    static func value(of items: [RecipeStepAttributedTime], in span: Range<Int>) -> Int {
        let inside = items.filter { span.contains($0.time.start) }
        let heated = inside.filter(\.heated)
        return (heated.isEmpty ? inside : heated).reduce(0) { $0 + $1.time.short }
    }
}

/// Finds a step's alternative ways to cook, sentence by sentence (internal to ``RecipeStepReader``).
nonisolated enum RecipeStepBranches {
    /// A sentence that starts an alternative.
    struct Starter: Equatable, Sendable {
        /// The sentence.
        var sentence: Int
        /// True for "Alternatively, …", which is an alternative to what came before it.
        var followsFirstOption: Bool
    }

    /// The sentence ranges of the step's alternatives from `first` on, or empty when it offers none.
    /// Labelled ways to cook ("Slow Cooker: …", "Option 2 …", "En olla exprés …") need two or more;
    /// text before the first is shared. "Alternatively" makes what came before it the first option.
    static func groups(in scan: RecipeStepScan, from first: Int) -> [ClosedRange<Int>] {
        let starters = starters(in: scan, from: first)
        let labelled = starters.filter { !$0.followsFirstOption }.count
        guard let opening = starters.first, labelled >= 2 || starters.count > labelled else { return [] }
        var groups: [ClosedRange<Int>] = []
        if opening.followsFirstOption, opening.sentence > first { groups.append(first...(opening.sentence - 1)) }
        for (index, starter) in starters.enumerated() {
            let last = index + 1 < starters.count ? starters[index + 1].sentence - 1 : scan.lastSentence
            groups.append(starter.sentence...max(starter.sentence, last))
        }
        return groups
    }

    /// The sentences from `first` on that open an alternative.
    static func starters(in scan: RecipeStepScan, from first: Int) -> [Starter] {
        guard first <= scan.lastSentence else { return [] }
        return (first...scan.lastSentence).compactMap { sentence in
            let tokens = scan.tokens[scan.span(sentences: sentence, through: sentence)]
            let words = tokens.filter { $0.kind == .word }.map(\.text)
            if ["alternatively", "alternativamente"].contains(words.first ?? "") || words.starts(with: ["o", "bien"]) {
                return Starter(sentence: sentence, followsFirstOption: true)
            }
            let label = tokens.filter(\.isLabel)
            let namesWay = !label.contains { $0.kind == .number }
                && label.contains { RecipeStepLexicon.branchLabelWords.contains($0.text) }
            let afterColon = tokens.firstIndex { $0.text == ":" }.map { colon in
                tokens[(colon + 1)...].filter { $0.kind == .word }.map(\.text)
            } ?? []
            guard namesWay || opensWay(words) || opensWay(afterColon) else { return nil }
            return Starter(sentence: sentence, followsFirstOption: false)
        }
    }

    /// True when `words` open with a way to cook: "Option 2", "En olla exprés", "en cazuela",
    /// "In a slow cooker", "If using".
    static func opensWay(_ words: [String]) -> Bool {
        if words.starts(with: ["option"]) || words.starts(with: ["opcion"]) || words.starts(with: ["if", "using"])
            || words.starts(with: ["si", "usas"]) || words.starts(with: ["si", "utilizas"]) { return true }
        let lead = words.prefix(4)
        if lead.first == "en", lead.contains(where: { ["olla", "cazuela", "crockpot"].contains($0) }) { return true }
        guard lead.first == "in" else { return false }
        let phrase = lead.joined(separator: " ")
        return ["slow cooker", "pressure cooker", "instant pot", "crockpot", "crock pot"].contains { phrase.contains($0) }
    }
}
