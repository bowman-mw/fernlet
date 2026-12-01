import Foundation

// Cooked alcohol (owner 2026-11-30): "for alcohol that's in food and is cooked, the calories need to be
// adjusted down a bit since the alcohol evaporates", read from the recipe's steps ("Yes, as designed").
// Design and sources: shared notes `cooked-alcohol-steps-design-2026-11-30.md`,
// `cooked-alcohol-findings-2026-11-30.md`.

/// How much of a recipe line's alcohol is left once the recipe is cooked, worked out from the recipe's
/// own steps and the USDA Table of Nutrient Retention Factors, Release 6 (2007), alcohol rows 5001-5010
/// (from Augustin et al., J Am Diet Assoc 1992).
///
/// Only a recipe sum calls this: a drink logged on its own is never cooked. Nothing on screen names
/// alcohol; a person changes the figure by changing a step's time or method. Every case the steps do
/// not settle leans toward more alcohol left: a drink no step names counts in full, a step heated for no
/// stated time counts as stirred into hot liquid (85 %), a sealed pressure cooker 85 %, never below 10 %.
public nonisolated enum CookedAlcohol {
    /// USDA "ALC BEV, STIRRED INTO HOT LIQ" (5002): also the share for heat with no stated time.
    public static let stirredIntoHotLiquid = 0.85
    /// USDA "ALC BEV, FLAMED" (5003).
    public static let flamed = 0.75
    /// The least that ever counts: USDA's 2-hour row (5008). The 2.5-hour row (5 %) is in only one of
    /// USDA's two files of the release and is not used.
    public static let floor = 0.10

    /// USDA's "stirred in, baked or simmered" rows (5004-5008) as (minutes, share left), led by the
    /// hot-liquid row at minute 0. Shares between two rows are read on the straight line between them.
    static let simmeredRows: [(minutes: Double, share: Double)] = [
        (0, 0.85), (15, 0.40), (30, 0.35), (60, 0.25), (90, 0.20), (120, 0.10),
    ]

    /// The most steps read for one ingredient (a recipe's steps are capped far below this on every route).
    static let maxStepsRead = 200

    /// The share of alcohol left after `seconds` of baking or simmering, between USDA's rows; the floor
    /// from two hours on.
    public static func share(afterHeatedSeconds seconds: Int) -> Double {
        let minutes = Double(max(seconds, 0)) / 60
        let rows = simmeredRows
        for index in 1..<rows.count where minutes <= rows[index].minutes {
            let (m0, s0) = rows[index - 1]
            let (m1, s1) = rows[index]
            return s0 + (s1 - s0) * (minutes - m0) / (m1 - m0)
        }
        return floor
    }

    /// The heat an ingredient sees from the step that names it to the end of the recipe.
    public struct Exposure: Equatable, Sendable {
        /// Heated at all after it goes in.
        public var heated = false
        /// Heated seconds stated (short ends), summed.
        public var seconds = 0
        /// Some heated stretch stated no time.
        public var hasUntimedHeat = false
        /// Set alight.
        public var flamed = false
        /// Cooked in a sealed pressure cooker.
        public var sealed = false

        /// No heat at all.
        public init() {}
    }

    /// The share of alcohol left for `exposure`.
    public static func share(for exposure: Exposure) -> Double {
        guard exposure.heated || exposure.flamed else { return 1 }
        if exposure.sealed { return stirredIntoHotLiquid }
        var share = exposure.seconds > 0 ? Self.share(afterHeatedSeconds: exposure.seconds) : stirredIntoHotLiquid
        if exposure.flamed { share = min(share, flamed) }
        return max(share, floor)
    }

    /// The share of alcohol left for an ingredient named by `words` in a recipe with `steps` (in making
    /// order): of the steps that name it, the one leaving the most. 1 when no step names it.
    public static func share(forWords words: Set<String>, steps: [RecipeStep]) -> Double {
        guard !words.isEmpty else { return 1 }
        var best: Double?
        for index in steps.indices.prefix(maxStepsRead) {
            guard let exposure = exposure(forWords: words, enteringAt: index, steps: steps) else { continue }
            best = max(best ?? 0, share(for: exposure))
        }
        return best ?? 1
    }

    /// The heat from step `index` (which must name the ingredient) to the end, or nil when it does not.
    static func exposure(forWords words: Set<String>, enteringAt index: Int, steps: [RecipeStep]) -> Exposure? {
        let step = steps[index]
        guard let mention = RecipeStepReader.mention(of: words, in: step.text) else { return nil }
        var exposure = entryExposure(step, mention: mention, preceding: Array(steps[..<index]))
        for later in steps[(index + 1)...].prefix(maxStepsRead) {
            add(later, to: &exposure)
        }
        return exposure
    }

    /// The entry step's own share: what the words say after the mention, unless the person set the
    /// step's method or time to something the words do not say, in which case the step's tags stand
    /// for the whole step.
    static func entryExposure(_ step: RecipeStep, mention: RecipeStepReader.Mention, preceding: [RecipeStep]) -> Exposure {
        let read = RecipeStepReader.read(step.text, carriedOven: nil)
        let personChanged = (step.method != nil && step.method != read.method)
            || (step.durationSeconds != nil && step.durationSeconds != read.durationSeconds)
        if personChanged {
            var exposure = Exposure()
            add(step, to: &exposure)
            return exposure
        }
        var exposure = Exposure()
        exposure.flamed = mention.flamed
        exposure.sealed = mention.sealed
        guard !mention.offHeat || mention.heatedSeconds != nil else {
            // Into something just taken off the heat: USDA's hot-liquid row.
            exposure.heated = true
            exposure.hasUntimedHeat = true
            return exposure
        }
        exposure.heated = mention.heated
        if let seconds = mention.heatedSeconds { exposure.seconds = seconds } else if mention.heated { exposure.hasUntimedHeat = true }
        return exposure
    }

    /// Adds a step's heat, from its tags; a tag the step lacks (never read, or cleared) is what its
    /// words say, so a recipe counts the same whether or not its steps were read before.
    static func add(_ step: RecipeStep, to exposure: inout Exposure) {
        let read = (step.method == nil || step.durationSeconds == nil)
            ? RecipeStepReader.read(step.text, carriedOven: nil) : RecipeStepReader.Reading()
        guard let method = step.method ?? read.method, method.isHeated else { return }
        exposure.heated = true
        if method == .flambe { exposure.flamed = true }
        if method == .pressureCook { exposure.sealed = true }
        if let seconds = step.durationSeconds ?? read.durationSeconds, seconds > 0 {
            exposure.seconds += min(seconds, RecipeStep.maxDurationSeconds)
        } else {
            exposure.hasUntimedHeat = true
        }
    }

    /// Words a step uses for a drink, by the word in the food's name that says what it is (English and
    /// Spanish, lowercased, accents kept off). A step names the ingredient when it says any of them.
    static let drinkWords: [(inName: String, inSteps: Set<String>)] = [
        ("wine", ["wine", "vino", "vin"]),
        ("sangria", ["sangria", "wine", "vino"]),
        ("champagne", ["champagne", "cava", "prosecco", "wine", "vino"]),
        ("sherry", ["sherry", "jerez"]),
        ("vermouth", ["vermouth", "vermut"]),
        ("marsala", ["marsala"]),
        ("port", ["port", "oporto"]),
        ("sake", ["sake"]),
        ("beer", ["beer", "ale", "lager", "stout", "porter", "cerveza"]),
        ("ale", ["ale", "beer", "cerveza"]),
        ("lager", ["lager", "beer", "cerveza"]),
        ("stout", ["stout", "beer", "cerveza"]),
        ("cider", ["cider", "sidra"]),
        ("rum", ["rum", "ron"]),
        ("brandy", ["brandy", "cognac", "coñac", "conac"]),
        ("cognac", ["cognac", "brandy", "coñac", "conac"]),
        ("whiskey", ["whiskey", "whisky", "bourbon", "scotch"]),
        ("whisky", ["whiskey", "whisky", "bourbon", "scotch"]),
        ("bourbon", ["bourbon", "whiskey", "whisky"]),
        ("vodka", ["vodka"]),
        ("gin", ["gin", "ginebra"]),
        ("tequila", ["tequila"]),
        ("mezcal", ["mezcal"]),
        ("liqueur", ["liqueur", "licor"]),
        ("kirsch", ["kirsch"]),
        ("vanilla", ["vanilla", "vainilla"]),
    ]

    /// The words a step would use for a food named `foodName` (its catalog or typed name), or empty when
    /// the name says no drink (the line then counts in full, as no step can be shown to cook it).
    public static func stepWords(forFoodNamed foodName: String) -> Set<String> {
        let folded = foodName.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let nameWords = Set(folded.split { !$0.isLetter }.map(String.init))
        var words = Set<String>()
        for entry in drinkWords where nameWords.contains(entry.inName) {
            words.formUnion(entry.inSteps.map { $0.folding(options: .diacriticInsensitive, locale: nil) })
        }
        return words
    }

    /// The share of alcohol left for a recipe line that uses `food`, in a recipe with `steps`: 1 for a
    /// food without alcohol and for a recipe food (a sub-recipe keeps the figure its own steps gave it).
    public static func share(forFood food: FoodItem, steps: [RecipeStep]?) -> Double {
        guard food.macros.alcohol > 0, !food.isRecipeFood, let steps, !steps.isEmpty else { return 1 }
        return share(forWords: stepWords(forFoodNamed: food.name), steps: steps)
    }

    /// `macros` with its alcohol cut to `share` (whole grams, rounded); the three grams untouched.
    public static func cooked(_ macros: Macros, share: Double) -> Macros {
        guard share < 1, macros.alcohol > 0, share.isFinite else { return macros }
        var cooked = macros
        cooked.alcohol = Macros.clampedInt(Double(macros.alcohol) * max(share, floor))
        return cooked
    }
}
