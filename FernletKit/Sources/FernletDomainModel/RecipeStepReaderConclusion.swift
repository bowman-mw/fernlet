import Foundation

/// What the reader concludes from a step's words (or from one sentence of them on).
nonisolated struct RecipeStepConclusion: Sendable {
    /// The method, or nil.
    var method: RecipeStepMethod?
    /// True when anything kept heats the food (a heated time or a heated method word).
    var heated = false
    /// The token the method was chosen at, for picking the heat nearest it.
    var anchor: Int?
    /// The time, or the short end of a range, in seconds.
    var short: Int?
    /// The long end of a range, in seconds (nil for a single time).
    var long: Int?
    /// The heat, or nil.
    var heat: RecipeStepHeat?
    /// What was kept.
    var selection: RecipeStepSelection
}

/// Turns a ``RecipeStepScan`` into a ``RecipeStepConclusion`` (internal to ``RecipeStepReader``).
nonisolated enum RecipeStepInterpreter {
    /// The conclusion for `scan` from sentence `first` on, with `carriedOven` for a bake step that
    /// names no temperature.
    static func conclusion(of scan: RecipeStepScan, from first: Int, carriedOven: RecipeStepHeat?) -> RecipeStepConclusion {
        let selection = RecipeStepSelector.selection(of: scan, from: first)
        var conclusion = methodChoice(selection, scan: scan)
        let span = duration(selection, scan: scan, heated: conclusion.heated, from: first)
        conclusion.short = span.short
        conclusion.long = span.long
        conclusion.heat = heat(for: conclusion, scan: scan, carriedOven: carriedOven)
        return conclusion
    }

    /// The method: the heated method carrying the longest time; else the last heated method word;
    /// else, with no heat at all, the no-heat method carrying the longest time or named last, mix last.
    static func methodChoice(_ selection: RecipeStepSelection, scan: RecipeStepScan) -> RecipeStepConclusion {
        var result = RecipeStepConclusion(selection: selection)
        let heatedItems = selection.items.filter(\.heated)
        let heatedWords = selection.mentions.filter(\.isHeated)
        if !heatedItems.isEmpty || !heatedWords.isEmpty {
            result.heated = true
            if let best = longest(heatedItems.filter { $0.method != nil }) {
                (result.method, result.anchor) = (best.method, best.time.start)
            } else if let word = heatedWords.last(where: { $0.method != nil }) {
                (result.method, result.anchor) = (word.method, word.start)
            } else if let plain = heatedWords.last {
                (result.method, result.anchor) = (RecipeStepAttribution.resolvedGeneric(plain, in: scan), plain.start)
            } else {
                result.anchor = heatedItems.first?.time.start
            }
            return result
        }
        if let best = longest(selection.items.filter { $0.method != nil }) {
            (result.method, result.anchor) = (best.method, best.time.start)
        } else if let word = selection.mentions.last(where: { $0.method != nil && !$0.isMix })
                    ?? selection.mentions.last(where: { $0.method != nil }) {
            (result.method, result.anchor) = (word.method, word.start)
        }
        return result
    }

    /// The item with the longest time; the later one on a tie.
    static func longest(_ items: [RecipeStepAttributedTime]) -> RecipeStepAttributedTime? {
        items.reduce(nil) { best, item in
            guard let best, best.time.short > item.time.short else { return item }
            return best
        }
    }

    /// The step's time: its heated times added (or, with no heat at all, its other times added), the
    /// label's time only when the words state none, capped at ``RecipeStep/maxDurationSeconds``.
    static func duration(_ selection: RecipeStepSelection, scan: RecipeStepScan, heated: Bool,
                         from first: Int) -> (short: Int?, long: Int?) {
        var times = (heated ? selection.items.filter(\.heated) : selection.items).map(\.time)
        if selection.items.isEmpty {
            times = scan.times.filter { $0.isLabel && !$0.ignored && $0.sentence >= first }
        }
        guard !times.isEmpty else { return (nil, nil) }
        let short = min(times.reduce(0) { $0 + $1.short }, RecipeStep.maxDurationSeconds)
        let long = min(times.reduce(0) { $0 + $1.long }, RecipeStep.maxDurationSeconds)
        return (short, long > short ? long : nil)
    }

    /// The heat that fits the method: an oven temperature to bake (carried from a "Preheat" step when
    /// the words name none), an appliance setting for a cooker, a hob setting on the hob.
    static func heat(for conclusion: RecipeStepConclusion, scan: RecipeStepScan, carriedOven: RecipeStepHeat?) -> RecipeStepHeat? {
        let selection = conclusion.selection
        let ovens = scan.ovens.filter { selection.allows($0.position) }
        let hobs = scan.hobs.filter { selection.allows($0.position) }
        let appliances = scan.appliances.filter { selection.allows($0.position) }
        let anchor = conclusion.anchor
        guard let method = conclusion.method else {
            return (ovens.first ?? hobs.first ?? appliances.first)?.heat
        }
        switch method {
        case .bake:
            let carried = carriedOven.flatMap { $0.isOven ? RecipeStepHeat(fahrenheit: $0.fahrenheit, celsius: $0.celsius) : nil }
            return nearest(ovens, to: anchor) ?? carried
        case .pressureCook, .slowCook: return nearest(appliances, to: anchor)
        case .simmer, .boil, .fry, .steam, .flambe: return nearest(hobs, to: anchor)
        case .grill: return nearest(ovens, to: anchor) ?? nearest(hobs, to: anchor)
        case .microwave, .chill, .freeze, .soak, .mix: return nil
        }
    }

    /// The reading at or before `anchor`, else the first after it.
    static func nearest(_ readings: [RecipeStepHeatReading], to anchor: Int?) -> RecipeStepHeat? {
        guard let anchor else { return readings.first?.heat }
        return (readings.last { $0.position <= anchor } ?? readings.first { $0.position > anchor })?.heat
    }
}
