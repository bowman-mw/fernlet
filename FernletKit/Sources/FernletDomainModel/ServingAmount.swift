import Foundation

// How much of a recipe or a saved product a person had (owner-approved 2026-12-03, review page
// F7y3NznvgrXdvhHGwowksR): the amount chosen beside the meal, and the amount a logged meal remembers.

/// What an amount is counted in.
public nonisolated enum AmountUnit: Hashable, Sendable {
    /// Servings of the dish or product: always offered.
    case servings
    /// Shares of everything the recipe makes ("a third of it"): offered for a dish, never for a product.
    case wholeDish
    /// A weight or volume: offered when one serving's is known (``ServingMeasure``).
    case measure(RecipeUnit)
}

/// What one serving weighs, or its volume.
///
/// For a recipe it comes only from the "Makes" amount the person stated (``RecipeDefinition/makes``,
/// owner pick P02a), never from adding up raw ingredients: cooking changes the weight, and this is the
/// dish on the plate. For a product it comes from its own serving.
public nonisolated struct ServingMeasure: Hashable, Sendable {
    public let unit: RecipeUnit
    /// The amount of `unit` in one serving: finite and positive.
    public let perServing: Double

    /// Nil unless `perServing` is finite and positive.
    public init?(unit: RecipeUnit, perServing: Double) {
        guard perServing.isFinite, perServing > 0 else { return nil }
        self.unit = unit
        self.perServing = perServing
    }
}

/// The dish or product whose amount is being chosen: which units it offers and what they convert to.
public nonisolated struct AmountSubject: Hashable, Sendable {
    /// How many servings the whole dish is; nil for a product, which has no "whole dish".
    public let dishServings: Double?
    /// One serving's weight or volume, when known.
    public let measure: ServingMeasure?

    public init(dishServings: Double?, measure: ServingMeasure?) {
        self.dishServings = dishServings.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.measure = measure
    }

    /// A recipe's: its yield and its "Makes" amount. `cookedServings` is the yield it was cooked at
    /// ("Cook for 6"); a serving is the same size either way, so only the whole dish changes.
    public init(recipe: RecipeDefinition, cookedServings: Int? = nil) {
        let yield = Double(max(recipe.servings, 1))
        self.init(dishServings: Double(max(cookedServings ?? recipe.servings, 1)),
                  measure: recipe.makes?.validated.flatMap { makes in
                      makes.recipeUnit.flatMap { ServingMeasure(unit: $0, perServing: makes.quantity / yield) }
                  })
    }

    /// The units offered, servings first.
    public var units: [AmountUnit] {
        var units: [AmountUnit] = [.servings]
        if dishServings != nil { units.append(.wholeDish) }
        if let measure { units.append(.measure(measure.unit)) }
        return units
    }

    /// Servings in one of `unit`; nil for a unit this subject does not offer.
    public func servings(perUnit unit: AmountUnit) -> Double? {
        switch unit {
        case .servings: 1
        case .wholeDish: dishServings
        case .measure(let recipeUnit):
            measure.flatMap { $0.unit == recipeUnit ? 1 / $0.perServing : nil }
        }
    }
}

/// The amount chosen for one log: a number in one of the subject's units. One serving until it is changed.
public nonisolated struct ChosenAmount: Hashable, Sendable {
    public var quantity: Double
    public var unit: AmountUnit

    public init(quantity: Double, unit: AmountUnit) {
        self.quantity = quantity
        self.unit = unit
    }

    /// What every log starts on, and what a log with no amount chosen records.
    public static let oneServing = ChosenAmount(quantity: 1, unit: .servings)

    /// The fewest and most servings one log may be: a few grams of something that makes one big serving,
    /// and the scanner step's own limit.
    public static let servingsRange: ClosedRange<Double> = 0.001...99

    /// The amount in servings of `subject`: one when it cannot be (a blank, zero or unoffered amount),
    /// and never past ``servingsRange``, so scaling a whole-gram figure by it always fits.
    public func servings(of subject: AmountSubject) -> Double {
        guard let perUnit = subject.servings(perUnit: unit), quantity.isFinite, quantity > 0 else { return 1 }
        let servings = quantity * perUnit
        guard servings.isFinite, servings > 0 else { return 1 }
        return min(max(servings, Self.servingsRange.lowerBound), Self.servingsRange.upperBound)
    }

    /// Whether this is an amount a log may record: a positive number, in an offered unit, inside the range.
    public func isLoggable(for subject: AmountSubject) -> Bool {
        guard let perUnit = subject.servings(perUnit: unit), quantity.isFinite, quantity > 0 else { return false }
        return Self.servingsRange.contains(quantity * perUnit)
    }

    /// The same amount of food counted in `other`, tidied for reading; one of `other` when it cannot convert.
    ///
    /// Servings and shares land on a stop they are within a hair of, so changing the unit to look and back
    /// again is the same amount: 307 g of a 306.67 g serving is one serving, never 1.0011 of one.
    public func converted(to other: AmountUnit, of subject: AmountSubject) -> ChosenAmount {
        guard let perUnit = subject.servings(perUnit: other), perUnit > 0 else { return ChosenAmount(quantity: 1, unit: other) }
        let quantity = servings(of: subject) / perUnit
        let tidy: Double = switch other {
        case .measure(let unit): unit.tidyAmount(quantity)
        case .servings: AmountLadder.snapped(quantity, to: AmountLadder.servings + AmountLadder.quick)
        case .wholeDish: AmountLadder.snapped(quantity, to: AmountLadder.wholeDish)
        }
        return ChosenAmount(quantity: tidy, unit: other)
    }

    /// The amount one step of − or + away that a log may record; nil at either end.
    public func stepped(up: Bool, of subject: AmountSubject) -> ChosenAmount? {
        let stop = up ? AmountLadder.next(above: quantity, unit: unit) : AmountLadder.next(below: quantity, unit: unit)
        guard let stop else { return nil }
        let stepped = ChosenAmount(quantity: stop, unit: unit)
        return stepped.isLoggable(for: subject) ? stepped : nil
    }
}

/// The stops − and + walk through, and the quick fractions the amount sheet offers.
public nonisolated enum AmountLadder {
    /// Servings: quarters to one, halves to three, then whole servings to twenty (owner, 2026-12-03).
    public static let servings: [Double] = [0.25, 0.5, 0.75, 1, 1.5, 2, 2.5] + (3...20).map(Double.init)
    /// Shares of the whole dish: the quick fractions, then whole dishes.
    public static let wholeDish: [Double] = [0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75, 1, 1.5, 2, 3, 4]
    /// The sheet's quick amounts.
    public static let quick: [Double] = [0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75, 1, 1.5, 2]

    /// Two amounts this close are the same stop (a third is not exact).
    static let tolerance = 0.001

    /// The next stop above `quantity` in `unit`; nil at the top.
    public static func next(above quantity: Double, unit: AmountUnit) -> Double? {
        guard quantity.isFinite else { return nil }
        switch unit {
        case .servings: return servings.first { $0 > quantity + tolerance }
        case .wholeDish: return wholeDish.first { $0 > quantity + tolerance }
        case .measure(let recipeUnit):
            let step = step(for: recipeUnit)
            return ((quantity / step + tolerance).rounded(.down) + 1) * step
        }
    }

    /// The next stop below `quantity` in `unit`; nil at the bottom.
    public static func next(below quantity: Double, unit: AmountUnit) -> Double? {
        guard quantity.isFinite else { return nil }
        switch unit {
        case .servings: return servings.last { $0 < quantity - tolerance }
        case .wholeDish: return wholeDish.last { $0 < quantity - tolerance }
        case .measure(let recipeUnit):
            let step = step(for: recipeUnit)
            let below = ((quantity / step - tolerance).rounded(.up) - 1) * step
            return below > 0 ? below : nil
        }
    }

    /// `quantity`, or the stop within half a percent of it.
    static func snapped(_ quantity: Double, to stops: [Double]) -> Double {
        stops.first { abs($0 - quantity) <= max(tolerance, $0 * 0.005) } ?? (quantity * 10_000).rounded() / 10_000
    }

    /// Whether `quantity` is the stop `stop`.
    public static func isAt(_ stop: Double, _ quantity: Double) -> Bool { abs(stop - quantity) <= tolerance }

    /// A weight or volume's step: 10 for the small units, a quarter of anything else.
    private static func step(for unit: RecipeUnit) -> Double {
        switch unit {
        case .gram, .milliliter, .milligram: 10
        default: 0.25
        }
    }
}

/// The amount a meal was logged with, kept on the meal beside its frozen nutrition: what the strip, the
/// meal's card and Recent say, and what Adjust scales from.
///
/// It never feeds nutrition: the meal's macros and components were worked out once, when it was logged.
/// It carries the subject's own figures (how many servings the dish was, what a serving weighs) so Adjust
/// needs no recipe, which may have been edited or deleted since.
///
/// BLOB-STRIP NOTE (deliberate, accepted): additive and optional on ``Meal``. An older paired device
/// re-encodes the meal without it; the numbers stay right and only the words go.
public nonisolated struct LoggedAmount: Codable, Hashable, Sendable {
    /// The number as it was chosen ("1.5", "310").
    public var quantity: Double
    /// Its unit: ``servingToken``, ``dishToken`` or a mass/volume ``RecipeUnit`` raw value. Frozen tokens.
    public var unit: String
    /// The same amount in servings: what Adjust scales from.
    public var servings: Double
    /// How many servings the whole dish was; nil for a product.
    public var dishServings: Double?
    /// One serving's weight or volume when the meal was logged: a ``RecipeUnit`` raw value and its amount.
    public var measureUnit: String?
    public var measurePerServing: Double?

    /// FROZEN: the servings unit. The same characters as `RecipeUnit.serving`.
    public static let servingToken = "serving"
    /// FROZEN: the whole-dish unit.
    public static let dishToken = "dish"

    /// The amount a log of `choice` records. One past the range a log may be is recorded as the servings it
    /// is held to, so the words always say what was logged; one that is no amount at all is one serving.
    public init(_ choice: ChosenAmount, of subject: AmountSubject) {
        let isLoggable = choice.isLoggable(for: subject)
        let kept = isLoggable ? choice : ChosenAmount(quantity: choice.servings(of: subject), unit: .servings)
        quantity = kept.quantity
        servings = kept.servings(of: subject)
        dishServings = subject.dishServings
        measureUnit = subject.measure?.unit.rawValue
        measurePerServing = subject.measure?.perServing
        unit = switch kept.unit {
        case .servings: Self.servingToken
        case .wholeDish: Self.dishToken
        case .measure(let recipeUnit): recipeUnit.rawValue
        }
    }

    /// The subject these figures describe.
    public var subject: AmountSubject {
        let measure = measureUnit.flatMap(RecipeUnit.init(rawValue:)).flatMap { unit in
            measurePerServing.flatMap { ServingMeasure(unit: unit, perServing: $0) }
        }
        return AmountSubject(dishServings: dishServings, measure: measure)
    }

    /// The amount as a choice. A unit token this build does not know reads as the same amount in servings.
    public var choice: ChosenAmount {
        let unit: AmountUnit? = switch self.unit {
        case Self.servingToken: .servings
        case Self.dishToken: .wholeDish
        default: RecipeUnit(rawValue: self.unit).map(AmountUnit.measure)
        }
        guard let unit, subject.servings(perUnit: unit) != nil else {
            return ChosenAmount(quantity: servings, unit: .servings)
        }
        return ChosenAmount(quantity: quantity, unit: unit)
    }

    /// `self` when its figures are usable (finite, positive, inside the range), else nil: the gate every
    /// decoded amount goes through.
    public var validated: LoggedAmount? {
        guard quantity.isFinite, quantity > 0, servings.isFinite,
              ChosenAmount.servingsRange.contains(servings) else { return nil }
        return self
    }
}

// MARK: - A saved product's serving

/// Reads the grams a label's serving line states ("1 bar (40 g)", "2 cookies (30g)", "40 grams").
public nonisolated enum ServingLineGrams {
    /// The first weight in grams the line states; nil when it states none ("1 bar", "1 can (355 ml)").
    public static func read(_ line: String) -> Double? {
        let pattern = #"(?i)(?<![\p{L}\d.,])(\d[\d.,]*|[.,]\d+)\s*(?:g|gr|grams?|gramos?)(?![\p{L}\d])"#
        guard let range = line.range(of: pattern, options: .regularExpression) else { return nil }
        let digits = String(line[range].prefix { $0.isNumber || $0 == "." || $0 == "," })
        // "1,000 g" and "1.000 g" are a thousand grams in either punctuation; every other separator is a
        // decimal point ("40,5 g", ".8 g", "0.125 g").
        let isGrouped = digits.range(of: #"^[1-9]\d{0,2}([.,]\d{3})+$"#, options: .regularExpression) != nil
        let number = isGrouped ? digits.filter(\.isNumber) : digits.replacingOccurrences(of: ",", with: ".")
        guard let grams = Double(number), grams.isFinite, grams > 0 else { return nil }
        return grams
    }
}

public nonisolated extension FoodItem {
    /// What one logged serving of this product weighs, when its own serving says so in grams: a food
    /// declared in grams, or a one-serving product whose label line states them. Nil otherwise, and for
    /// a recipe's stand-in food (the recipe's own "Makes" answers for it).
    var servingMeasure: ServingMeasure? {
        guard !isRecipeFood else { return nil }
        let unit = RecipeUnit.normalized(servingUnit)
        if unit == .gram { return ServingMeasure(unit: .gram, perServing: servingSize) }
        // One of something counted ("1 serving", "1 bar"): its line may say what it weighs. A serving in
        // another weight or a volume says its own.
        let isCounted = unit.map { $0.dimension != .mass && $0.dimension != .volume } ?? true
        guard isCounted, servingSize == 1, let line = servingDescription,
              let grams = ServingLineGrams.read(line) else { return nil }
        return ServingMeasure(unit: .gram, perServing: grams)
    }

    /// This product as a thing whose amount can be chosen: servings, and grams where they are known.
    var amountSubject: AmountSubject { AmountSubject(dishServings: nil, measure: servingMeasure) }

    /// The amount a pick of this food from search starts on: one whole item in grams for a generic
    /// row on its 100 g basis that states one (``oneItemGrams``: a burrito's 220 g), else one serving.
    var pickedAmount: ChosenAmount {
        guard let grams = oneItemGrams, servingMeasure?.unit == .gram else { return .oneServing }
        let one = ChosenAmount(quantity: RecipeUnit.gram.tidyAmount(grams), unit: .measure(.gram))
        return one.isLoggable(for: amountSubject) ? one : .oneServing
    }
}

// MARK: - Writing and reading an amount's number

/// An amount's number as a person writes it: "¼", "1½", "310", and anything else to two decimals.
public nonisolated enum AmountNumber {
    /// The fractions drawn as one character, smallest first.
    static let fractions: [(value: Double, glyph: String)] = [
        (0.25, "\u{00BC}"), (1.0 / 3, "\u{2153}"), (0.5, "\u{00BD}"), (2.0 / 3, "\u{2154}"), (0.75, "\u{00BE}")
    ]
    /// How near a figure is to a fraction to be drawn as it: two decimals of a third is 0.33.
    static let tolerance = 0.005
    /// The longest text ``parse(_:)`` reads.
    static let maxCharacters = 12

    /// `quantity` for the screen: a whole number, a drawn fraction after it, or up to two decimals.
    public static func display(_ quantity: Double, locale: Locale = .current) -> String {
        guard quantity.isFinite, quantity >= 0 else { return "0" }
        let style = FloatingPointFormatStyle<Double>.number.locale(locale)
        let whole = quantity.rounded(.down)
        let part = quantity - whole
        if part < tolerance { return whole.formatted(style.precision(.fractionLength(0))) }
        if part > 1 - tolerance { return (whole + 1).formatted(style.precision(.fractionLength(0))) }
        if let match = fractions.first(where: { abs($0.value - part) < tolerance }) {
            return whole == 0 ? match.glyph : whole.formatted(style.precision(.fractionLength(0))) + match.glyph
        }
        return quantity.formatted(style.precision(.fractionLength(0...2)))
    }

    /// What a person typed as a number: "1.5", "1,5", "½", "1½", "1/2", "1 1/2", and "1,240" by the
    /// locale's own punctuation (``LocaleTolerantNumber``). Nil for anything else.
    public static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, typed.count <= maxCharacters else { return nil }
        if let match = fractions.first(where: { typed.hasSuffix($0.glyph) }) {
            let whole = typed.dropLast().trimmingCharacters(in: .whitespaces)
            if whole.isEmpty { return match.value }
            return Double(whole).flatMap { $0 >= 0 && $0.rounded() == $0 ? $0 + match.value : nil }
        }
        let words = typed.split(separator: " ")
        if let slashed = words.last, slashed.contains("/") {
            let parts = slashed.split(separator: "/")
            guard words.count <= 2, parts.count == 2, let top = Double(parts[0]), let bottom = Double(parts[1]),
                  bottom > 0, top >= 0 else { return nil }
            let whole = words.count == 2 ? Double(words[0]) : 0
            return whole.map { $0 + top / bottom }
        }
        guard words.count == 1, let value = LocaleTolerantNumber.double(from: typed, locale: locale),
              value >= 0 else { return nil }
        return value
    }
}
