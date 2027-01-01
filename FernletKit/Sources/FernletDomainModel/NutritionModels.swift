// NutritionModels.swift
// Split out of Models.swift (SPM carve-up §5c). Nutrition, food, meal, recipe, and macro/micronutrient models.

import Foundation

/// The user's body profile (age, weight, height, sex, activity) that drives calorie and macro
/// targets.
///
/// A top-level field of ``FernletSettings`` in the synced blob: the numeric fields decode STRICTLY
/// (fabricated defaults would silently mis-guide targets) while the enums decode tolerantly with
/// parked tokens (``EnumDecodeCompat``). `sex` may be auto-assigned from HealthKit once per launch,
/// which deliberately clears any parked token — Health is the local authority for that field.
public nonisolated struct UserNutritionProfile: Codable, Equatable {

    /// Sane bounds for the body-profile numbers (R5).
    ///
    /// `NutritionTargetCalculator` converts these through `Int(_: Double)`, which TRAPS on a
    /// non-finite or out-of-range value, so an absurd weight typed into the editor — or arriving in
    /// a corrupt/foreign synced blob — must be clamped at the boundary, not carried into the math.
    public static let ageRange: ClosedRange<Int> = 5...120
    public static let weightPoundsRange: ClosedRange<Double> = 40...1500
    public static let heightInchesRange: ClosedRange<Double> = 24...108

    /// A weight, height or sex left nil is not given: the profile keeps a stand-in for the target math
    /// (``standInWeightPounds``, ``standInHeightInches``, and the midpoint of the two sex terms) and the
    /// editors show "Not set" instead of a value the person never entered (TestFlight review, 2026-12).
    public init(age: Int = 30, weightPounds: Double? = nil, heightInches: Double? = nil, sex: BiologicalSex? = nil,
                activityLevel: ActivityLevel = Self.startingActivityLevel) {
        self.age = min(max(age, Self.ageRange.lowerBound), Self.ageRange.upperBound)
        self.weightPounds = Self.clamped(weightPounds ?? Self.standInWeightPounds, to: Self.weightPoundsRange,
                                         default: Self.standInWeightPounds)
        self.heightInches = Self.clamped(heightInches ?? Self.standInHeightInches, to: Self.heightInchesRange,
                                         default: Self.standInHeightInches)
        self.sex = sex ?? .male
        self.activityLevel = activityLevel
        isWeightGiven = weightPounds != nil
        isHeightGiven = heightInches != nil
        isSexGiven = sex != nil
    }

    /// The activity level a new profile starts at (owner, 2026-12-12). It was Moderate, whose ×1.55 suits
    /// exercise most days, so a person who never opened the picker got a high calorie target. A saved
    /// profile keeps the level it was saved with.
    public static let startingActivityLevel: ActivityLevel = .light
    /// The starting level until 2026-12-12: still what an untouched older profile holds, and what one that
    /// cannot be read falls back to, so nobody's saved target moves.
    public static let earlierStartingActivityLevel: ActivityLevel = .moderate

    /// The weight and height the target math uses while the person has not given theirs.
    public static let standInWeightPounds: Double = 170
    public static let standInHeightInches: Double = 68

    /// Clamps a body measurement into `range`, mapping a non-finite value to `fallback`.
    private static func clamped(_ value: Double, to range: ClosedRange<Double>, default fallback: Double) -> Double {
        guard value.isFinite else { return fallback }
        return min(max(value, range.lowerBound), range.upperBound)
    }
    public var age: Int = 30
    /// The weight in pounds; a stand-in while ``isWeightGiven`` is false. Setting it marks it given.
    public var weightPounds: Double = 170 {
        didSet { isWeightGiven = true }
    }
    /// The height in inches; a stand-in while ``isHeightGiven`` is false. Setting it marks it given.
    public var heightInches: Double = 68 {
        didSet { isHeightGiven = true }
    }
    /// Whether the person (or Apple Health) gave each field. A profile saved before these existed
    /// decodes all three true: its values were shown and kept, so they count as given.
    public var isWeightGiven: Bool = true
    public var isHeightGiven: Bool = true
    public var isSexGiven: Bool = true
    // Tolerant enum decode + parked-token side channels (EnumDecodeCompat): this struct lives in
    // FernletSettings (a top-level synced-blob field), so a synthesized strict decode of a raw
    // value only a newer build knows would brick the older device into read-only recovery.
    // NOTE: the HealthKit body-profile auto-import assigns `sex` once per launch when Health has
    // it, which clears the park via `didSet` — deliberate, since Health is treated as the local
    // authority for this field on every device (known cases are overwritten the same way).
    /// The sex for the target math; ``BiologicalSex/male`` as a placeholder while ``isSexGiven`` is false
    /// (the math reads ``givenSex`` and takes the midpoint then). Setting it marks it given.
    public var sex: BiologicalSex = .male {
        didSet {
            unknownSexToken = nil
            isSexGiven = true
        }
    }

    /// The sex the person gave, or nil. Setting nil marks it not given and keeps the placeholder.
    public var givenSex: BiologicalSex? {
        get { isSexGiven ? sex : nil }
        set {
            if let newValue { sex = newValue } else { isSexGiven = false }
        }
    }
    /// The weight in pounds the person gave, or nil.
    public var givenWeightPounds: Double? { isWeightGiven ? weightPounds : nil }
    /// The height in inches the person gave, or nil.
    public var givenHeightInches: Double? { isHeightGiven ? heightInches : nil }
    public var unknownSexToken: String? = nil
    public var activityLevel: ActivityLevel = Self.startingActivityLevel {
        didSet { unknownActivityLevelToken = nil }
    }
    public var unknownActivityLevelToken: String? = nil

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Required keys (synthesized-strict pre-compat): absence is corruption, not a newer build.
        // age/weight/height feed calorie targets — fabricating defaults would silently mis-guide.
        // A PRESENT value is still clamped to its sane range (R5): the editor's "only positive,
        // plausible numbers" invariant is not a decode guarantee, and these feed trapping `Int()`
        // conversions in `NutritionTargetCalculator`.
        let decodedAge = try c.decode(Int.self, forKey: .age)
        age = min(max(decodedAge, Self.ageRange.lowerBound), Self.ageRange.upperBound)
        weightPounds = Self.clamped(try c.decode(Double.self, forKey: .weightPounds),
                                    to: Self.weightPoundsRange, default: 170)
        heightInches = Self.clamped(try c.decode(Double.self, forKey: .heightInches),
                                    to: Self.heightInchesRange, default: 68)
        let sexSplit = try c.decodeTolerantRequiredEnum(
            BiologicalSex.self, forKey: .sex, parkedTokenKey: .unknownSexToken, default: .male)
        sex = sexSplit.value
        unknownSexToken = sexSplit.parkedToken
        let activitySplit = try c.decodeTolerantRequiredEnum(
            ActivityLevel.self, forKey: .activityLevel, parkedTokenKey: .unknownActivityLevelToken,
            default: Self.earlierStartingActivityLevel)
        activityLevel = activitySplit.value
        unknownActivityLevelToken = activitySplit.parkedToken
        isWeightGiven = try c.decodeIfPresent(Bool.self, forKey: .isWeightGiven) ?? true
        isHeightGiven = try c.decodeIfPresent(Bool.self, forKey: .isHeightGiven) ?? true
        isSexGiven = try c.decodeIfPresent(Bool.self, forKey: .isSexGiven) ?? true
    }

    /// Whether the values are the fresh profile's (30 years, the stand-ins, the starting activity
    /// level of this build or of the earlier ones), whatever the given flags say: a profile saved before the flags existed decodes them true, and still at these
    /// values it is the same untouched default it always was.
    public var holdsTheDefaultValues: Bool {
        let fresh = UserNutritionProfile()
        return age == fresh.age && weightPounds == fresh.weightPounds && heightInches == fresh.heightInches
            && sex == fresh.sex
            && (activityLevel == fresh.activityLevel || activityLevel == Self.earlierStartingActivityLevel)
    }

    public var weightKilograms: Double { weightPounds / 2.20462 }
    public var heightCentimeters: Double { heightInches * 2.54 }
}

/// Eating-pattern and guidance-intensity preferences feeding the nutrition targets.
///
/// Same synced-settings tolerant-decode contract as ``UserNutritionProfile``
/// (``EnumDecodeCompat``): unknown pattern/intensity tokens freeze to the defaults and park.
public nonisolated struct UserNutritionPreferences: Codable, Equatable {

    public init(dietaryPattern: DietaryPattern = .balanced, guidanceIntensity: GuidanceIntensity = .steady) {
        self.dietaryPattern = dietaryPattern
        self.guidanceIntensity = guidanceIntensity
    }
    // Tolerant enum decode + parked-token side channels; same synced-settings contract as
    // `UserNutritionProfile` (EnumDecodeCompat).
    public var dietaryPattern: DietaryPattern = .balanced {
        didSet { unknownDietaryPatternToken = nil }
    }
    public var unknownDietaryPatternToken: String? = nil
    public var guidanceIntensity: GuidanceIntensity = .steady {
        didSet { unknownGuidanceIntensityToken = nil }
    }
    public var unknownGuidanceIntensityToken: String? = nil

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Required keys (synthesized-strict pre-compat): absence is corruption, not a newer build.
        let patternSplit = try c.decodeTolerantRequiredEnum(
            DietaryPattern.self, forKey: .dietaryPattern, parkedTokenKey: .unknownDietaryPatternToken, default: .balanced)
        dietaryPattern = patternSplit.value
        unknownDietaryPatternToken = patternSplit.parkedToken
        let intensitySplit = try c.decodeTolerantRequiredEnum(
            GuidanceIntensity.self, forKey: .guidanceIntensity, parkedTokenKey: .unknownGuidanceIntensityToken, default: .steady)
        guidanceIntensity = intensitySplit.value
        unknownGuidanceIntensityToken = intensitySplit.parkedToken
    }
}

/// Biological sex used for resting-metabolic-rate and fiber-target math.
///
/// It does not decide whether period tracking shows: that is on until the person turns it off
/// (see ``FernletSettings``' `periodTrackingVisible`).
public nonisolated enum BiologicalSex: String, Codable, CaseIterable, Identifiable, Sendable {
    case female
    case male

    public var id: String { rawValue }

    /// The localized name the onboarding and profile Sex pickers draw. Display only: `rawValue` is
    /// the persisted token, and nothing else reads this (traced 2026-10-20).
    public var label: String {
        switch self {
        case .female: String(localized: "biologicalSex.female", defaultValue: "Female", bundle: .module,
                             comment: "Body profile: biological sex, used for energy and fiber targets")
        case .male: String(localized: "biologicalSex.male", defaultValue: "Male", bundle: .module,
                           comment: "Body profile: biological sex, used for energy and fiber targets")
        }
    }
}

/// Self-reported activity level; `multiplier` scales resting metabolic rate into a calorie target.
///
/// Also feeds the workout split recommender's specificity and session-tolerance scoring.
public nonisolated enum ActivityLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case sedentary
    case light
    case moderate
    case active
    case veryActive

    public var id: String { rawValue }

    /// The localized level name, for the onboarding activity pickers. Display only: `rawValue` is
    /// what ``UserNutritionProfile`` persists, the calorie target reads ``multiplier`` and the split
    /// recommender switches on the case; nothing reads this text.
    public var label: String {
        switch self {
        case .sedentary: String(localized: "activityLevel.sedentary", defaultValue: "Sedentary",
                                bundle: .module, comment: "Daily activity level: mostly sitting, little exercise")
        case .light: String(localized: "activityLevel.light", defaultValue: "Light",
                            bundle: .module, comment: "Daily activity level: light exercise a few days a week")
        case .moderate: String(localized: "activityLevel.moderate", defaultValue: "Moderate",
                               bundle: .module, comment: "Daily activity level: moderate exercise most days")
        case .active: String(localized: "activityLevel.active", defaultValue: "Active",
                             bundle: .module, comment: "Daily activity level: hard exercise most days")
        case .veryActive: String(localized: "activityLevel.veryActive", defaultValue: "Very active",
                                 bundle: .module, comment: "Daily activity level: hard daily exercise or a physical job")
        }
    }

    /// What the level means in a person's week, shown with it in the activity pickers (owner, 2026-12-12).
    /// Display only, like ``label``.
    public var detail: String {
        switch self {
        case .sedentary: String(localized: "activityLevel.sedentary.detail", defaultValue: "Mostly sitting, little exercise",
                                bundle: .module, comment: "What the activity level Sedentary means, under its name in the picker")
        case .light: String(localized: "activityLevel.light.detail", defaultValue: "Light exercise a few days a week",
                            bundle: .module, comment: "What the activity level Light means, under its name in the picker")
        case .moderate: String(localized: "activityLevel.moderate.detail", defaultValue: "Moderate exercise most days",
                               bundle: .module, comment: "What the activity level Moderate means, under its name in the picker")
        case .active: String(localized: "activityLevel.active.detail", defaultValue: "Hard exercise most days",
                             bundle: .module, comment: "What the activity level Active means, under its name in the picker")
        case .veryActive: String(localized: "activityLevel.veryActive.detail",
                                 defaultValue: "Hard exercise every day, or a physical job",
                                 bundle: .module, comment: "What the activity level Very active means, under its name in the picker")
        }
    }

    public var multiplier: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .active: 1.725
        case .veryActive: 1.9
        }
    }
}

/// The eating pattern that biases macro splits (balanced, higher-protein, plant-forward,
/// lower-carb).
///
/// Consumed by ``NutritionTargetCalculator`` for protein grams-per-kilogram and fat percentages.
public nonisolated enum DietaryPattern: String, Codable, CaseIterable, Identifiable {
    case balanced
    case higherProtein
    case plantForward
    case lowerCarb

    public var id: String { rawValue }

    /// The localized pattern name, for the onboarding rows and the profile picker. Display only:
    /// `rawValue` is what `NutritionPreferences` persists, and the target calculator switches on
    /// the case, never on this text.
    public var label: String {
        switch self {
        case .balanced: String(localized: "dietaryPattern.balanced", defaultValue: "Balanced",
                               bundle: .module, comment: "Eating pattern: a flexible mix, no macro bias")
        case .higherProtein: String(localized: "dietaryPattern.higherProtein", defaultValue: "Higher protein",
                                    bundle: .module, comment: "Eating pattern: more protein than the balanced default")
        case .plantForward: String(localized: "dietaryPattern.plantForward", defaultValue: "Plant-forward",
                                   bundle: .module, comment: "Eating pattern: mostly plants, legumes and grains; not strictly vegetarian")
        case .lowerCarb: String(localized: "dietaryPattern.lowerCarb", defaultValue: "Lower carb",
                                bundle: .module, comment: "Eating pattern: fewer carbohydrates, without strict tracking")
        }
    }
}

/// How detailed the nutrition guidance copy should be (gentle, steady, detailed).
///
/// A tone preference only — it never changes any computed number.
public nonisolated enum GuidanceIntensity: String, Codable, CaseIterable, Identifiable {
    case gentle
    case steady
    case detailed

    public var id: String { rawValue }

    /// The localized style name, for the onboarding guidance picker. Display only: `rawValue` is
    /// what ``UserNutritionPreferences`` persists, and nothing reads this text as a token.
    public var label: String {
        switch self {
        case .gentle: String(localized: "guidanceIntensity.gentle", defaultValue: "Gentle",
                             bundle: .module, comment: "Nutrition guidance style: the lightest touch, fewest details")
        case .steady: String(localized: "guidanceIntensity.steady", defaultValue: "Steady",
                             bundle: .module, comment: "Nutrition guidance style: the everyday middle setting")
        case .detailed: String(localized: "guidanceIntensity.detailed", defaultValue: "Detailed",
                               bundle: .module, comment: "Nutrition guidance style: the most detail in guidance copy")
        }
    }
}

/// One ingredient's contribution frozen into a logged meal (name, quantity, macros, micros).
///
/// Snapshotted at log time so later edits to the catalog food never rewrite a past meal's numbers;
/// `foodItemId` is kept so the correction flow can re-bind against the catalog.
public nonisolated struct MealComponentSnapshot: Identifiable, Codable, Equatable {
    public var id = UUID()
    public var foodItemId: UUID?
    public var name: String
    public var quantity: Double
    public var unit: String
    public var macros: Macros
    public var micronutrients: Micronutrients
    /// `nil` means this snapshot predates score persistence, was added manually, or carried an
    /// invalid foreign value. It must never be treated as a confident automatic bind.
    public var bindScore: Int?
    /// The food's plain food group as a frozen English token (a ``PlainFoodGroup`` raw value),
    /// stamped when the meal is logged (2026-12-01) so the food score's variety part can count
    /// groups without a catalog lookup. `nil` on every snapshot written before the stamp existed,
    /// on a food that fits none of the six groups, and on a row with no catalog food behind it:
    /// such a food adds nothing. Stored as the token, not the enum, so a token a newer build writes
    /// survives a save by this one. Read it through ``foodGroup``.
    public var foodGroupToken: String?

    /// The food's plain food group, nil when it has none or carries a token this build does not know.
    public var foodGroup: PlainFoodGroup? { foodGroupToken.flatMap(PlainFoodGroup.init(rawValue:)) }

    public init(
        id: UUID = UUID(),
        foodItemId: UUID? = nil,
        name: String,
        quantity: Double,
        unit: String,
        macros: Macros,
        micronutrients: Micronutrients,
        bindScore: Int? = nil,
        foodGroup: PlainFoodGroup? = nil
    ) {
        self.id = id
        self.foodItemId = foodItemId
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.macros = macros
        self.micronutrients = micronutrients
        self.bindScore = Self.validBindScore(bindScore)
        self.foodGroupToken = foodGroup?.rawValue
    }

    public var hasConfidentBind: Bool {
        guard let bindScore = Self.validBindScore(bindScore) else { return false }
        return bindScore >= FoodItemSearch.confidentBindScore
    }

    /// Frozen persisted field names for the snapshot — they ride in the synced blob and the local
    /// JSON store, so a rename drops rows on decode. `bindScore` and `foodGroup` are the newest and
    /// are optional on the way in, which is what lets an older row decode without them.
    private enum CodingKeys: String, CodingKey {
        case id, foodItemId, name, quantity, unit, macros, micronutrients, bindScore
        case foodGroupToken = "foodGroup"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        foodItemId = try container.decodeIfPresent(UUID.self, forKey: .foodItemId)
        name = try container.decode(String.self, forKey: .name)
        quantity = try container.decode(Double.self, forKey: .quantity)
        unit = try container.decode(String.self, forKey: .unit)
        macros = try container.decode(Macros.self, forKey: .macros)
        micronutrients = try container.decode(Micronutrients.self, forKey: .micronutrients)
        bindScore = Self.decodedBindScore(from: container)
        // Tolerant like `bindScore`: a value of the wrong type reads as "no group", never a throw.
        foodGroupToken = (try? container.decodeIfPresent(String.self, forKey: .foodGroupToken)) ?? nil
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(foodItemId, forKey: .foodItemId)
        try container.encode(name, forKey: .name)
        try container.encode(quantity, forKey: .quantity)
        try container.encode(unit, forKey: .unit)
        try container.encode(macros, forKey: .macros)
        try container.encode(micronutrients, forKey: .micronutrients)
        try container.encodeIfPresent(Self.validBindScore(bindScore), forKey: .bindScore)
        try container.encodeIfPresent(foodGroupToken, forKey: .foodGroupToken)
    }

    private static func validBindScore(_ score: Int?) -> Int? {
        guard let score,
              score >= FoodItemSearch.minimumBindScore,
              score <= FoodItemSearch.maximumStoredBindScore else { return nil }
        return score
    }

    private static func decodedBindScore(from container: KeyedDecodingContainer<CodingKeys>) -> Int? {
        do {
            guard let score = try container.decodeIfPresent(Double.self, forKey: .bindScore),
                  score.isFinite,
                  score.rounded(.towardZero) == score,
                  score >= Double(FoodItemSearch.minimumBindScore),
                  score <= Double(FoodItemSearch.maximumStoredBindScore) else { return nil }
            return Int(score)
        } catch {
            // A newer/foreign snapshot remains readable, but its bad score is unverified.
            return nil
        }
    }
}

/// One logged meal with its macro/micronutrient snapshots and provenance.
///
/// Lives both in the blob's top-level `recentMeals` AND inside each ``FernletDay``, so every enum
/// field (`mealType`, `mealSource`, `quality`) decodes tolerantly with parked tokens
/// (``EnumDecodeCompat``). The `*Snapshot` fields freeze the numbers as logged; `isAIFallback` and
/// `confidence` record how trustworthy the resolution was, and `source` carries the free-string
/// ``MealLogSource`` provenance token. `copyForToday(mealType:)` re-logs a past meal under a fresh
/// identity.
public nonisolated struct Meal: Identifiable, Codable, Equatable {
    public var id = UUID()
    public var name: String
    // Tolerant enum decode + parked-token side channels (EnumDecodeCompat): a Meal lives in the
    // blob's top-level `recentMeals` AND inside days, so a strict decode of a raw value only a
    // newer build knows would brick the older device (or drop the day's row).
    public var mealType: MealType {
        didSet { unknownMealTypeToken = nil }
    }
    public var unknownMealTypeToken: String? = nil
    public var macros: Macros
    public var macroSnapshot: Macros
    public var calorieSnapshot: Int
    public var micronutrientSnapshot: Micronutrients
    public var componentSnapshots: [MealComponentSnapshot]
    public var mealSource: MealSource = .manual {
        didSet { unknownMealSourceToken = nil }
    }
    public var unknownMealSourceToken: String? = nil
    public var isAIFallback: Bool = true
    public var quality: MealQuality {
        didSet { unknownQualityToken = nil }
    }
    public var unknownQualityToken: String? = nil

    /// The FROZEN provenance token — how this row got its numbers.
    ///
    /// Stays a free-form `String` rather than becoming a `MealConfidence` so the on-disk schema is
    /// unchanged and a stamp from a newer build survives a round trip through this one untouched
    /// (the same posture as the parked enum tokens above, achieved here for free by never narrowing
    /// the type). Write ``MealConfidence/token``; READ ``confidenceLabel`` — this string is storage,
    /// not text, and until the Phase 1 fork it was both.
    public var confidence: String
    public var note: String
    public var source: String
    public var loggedAt = Date()
    public var photoID: UUID?
    /// How much of a recipe or product this meal was ("1½ servings", "310 g"), for the meals logged
    /// whole from one; nil for a typed meal, which has no one amount, and for every meal logged before
    /// 2026-12. Words and Adjust's starting point only: the nutrition was frozen when it was logged.
    /// A re-logged meal keeps it, because it repeats the same amount.
    public var loggedAmount: LoggedAmount?

    public var calories: Int {
        macros.calories
    }

    /// ``confidence`` resolved to a case, or nil when the stored string is one this build has no
    /// stamp for (a newer build's, or a hand-edited row).
    public var confidenceToken: MealConfidence? {
        MealConfidence(persistedToken: confidence)
    }

    /// The localized provenance text for the meal row — the ONLY thing that should be shown.
    ///
    /// Falls back to the raw stored string when the token is unrecognised. That is deliberate and
    /// matches the file's existing tolerant-decode posture: showing a stamp this build cannot name
    /// is honest, whereas blanking it or substituting a default would quietly misreport where the
    /// numbers came from.
    public var confidenceLabel: String {
        confidenceToken?.label ?? confidence
    }

    /// Re-logs this meal on today under a fresh identity.
    ///
    /// The copy is a NEW log, not a duplicate of the old row: the caller's `mealType` (the log
    /// sheet's explicit choice, or the same time-of-day classification a typed log's "Auto" rule
    /// produces) files it in the right slot instead of inheriting the source meal's — repeating a
    /// yogurt bowl at 7:35 PM filed it under Breakfast. The source `note` is dropped for the same
    /// reason: it described THAT logging ("A rough estimate from what you typed. …", a seeded demo
    /// note) and attributing it to a meal the user never wrote is a small lie. `confidence` becomes
    /// ``MealConfidence/repeated`` — this row is as trustworthy as the one it copies, and says how
    /// it got here.
    ///
    /// - Parameter mealType: The slot to file the copy under; `nil` keeps the source meal's slot.
    public func copyForToday(mealType: MealType? = nil) -> Meal {
        var copy = self
        copy.id = UUID()
        copy.loggedAt = .now
        copy.photoID = nil
        if let mealType { copy.mealType = mealType }
        copy.note = ""
        copy.confidence = MealConfidence.repeated.token
        return copy
    }

    public init(
        id: UUID = UUID(),
        name: String,
        mealType: MealType,
        macros: Macros,
        macroSnapshot: Macros? = nil,
        calorieSnapshot: Int? = nil,
        micronutrientSnapshot: Micronutrients = Micronutrients(),
        componentSnapshots: [MealComponentSnapshot] = [],
        mealSource: MealSource = .manual,
        isAIFallback: Bool = true,
        quality: MealQuality,
        confidence: String,
        note: String,
        source: String,
        loggedAt: Date = Date(),
        photoID: UUID? = nil,
        loggedAmount: LoggedAmount? = nil
    ) {
        self.id = id
        self.name = name
        self.mealType = mealType
        self.macros = macros
        self.macroSnapshot = macroSnapshot ?? macros
        self.calorieSnapshot = calorieSnapshot ?? (macroSnapshot ?? macros).calories
        self.micronutrientSnapshot = micronutrientSnapshot
        self.componentSnapshots = componentSnapshots
        self.mealSource = mealSource
        self.isAIFallback = isAIFallback
        self.quality = quality
        self.confidence = confidence
        self.note = note
        self.source = source
        self.loggedAt = loggedAt
        self.photoID = photoID
        self.loggedAmount = loggedAmount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        // Required key (was strict `decode` pre-compat): absence is corruption, not a newer build.
        let mealTypeSplit = try container.decodeTolerantRequiredEnum(
            MealType.self, forKey: .mealType, parkedTokenKey: .unknownMealTypeToken, default: .snack)
        mealType = mealTypeSplit.value
        unknownMealTypeToken = mealTypeSplit.parkedToken
        macros = try container.decode(Macros.self, forKey: .macros)
        macroSnapshot = try container.decodeIfPresent(Macros.self, forKey: .macroSnapshot) ?? macros
        calorieSnapshot = try container.decodeIfPresent(Int.self, forKey: .calorieSnapshot) ?? macroSnapshot.calories
        micronutrientSnapshot = try container.decodeIfPresent(Micronutrients.self, forKey: .micronutrientSnapshot) ?? Micronutrients()
        componentSnapshots = try container.decodeIfPresent([MealComponentSnapshot].self, forKey: .componentSnapshots) ?? []
        let mealSourceSplit = try container.decodeTolerantEnum(
            MealSource.self, forKey: .mealSource, parkedTokenKey: .unknownMealSourceToken, default: .manual)
        mealSource = mealSourceSplit.value
        unknownMealSourceToken = mealSourceSplit.parkedToken
        isAIFallback = try container.decodeIfPresent(Bool.self, forKey: .isAIFallback) ?? true
        // Required key (was strict `decode` pre-compat): absence is corruption, not a newer build.
        let qualitySplit = try container.decodeTolerantRequiredEnum(
            MealQuality.self, forKey: .quality, parkedTokenKey: .unknownQualityToken, default: .ok)
        quality = qualitySplit.value
        unknownQualityToken = qualitySplit.parkedToken
        confidence = try container.decode(String.self, forKey: .confidence)
        note = try container.decode(String.self, forKey: .note)
        source = try container.decodeIfPresent(String.self, forKey: .source) ?? MealLogSource.manual
        loggedAt = try container.decodeIfPresent(Date.self, forKey: .loggedAt) ?? Date()
        photoID = try container.decodeIfPresent(UUID.self, forKey: .photoID)
        // Tolerant: a shape only a newer build writes, or an unusable figure, reads as no amount.
        loggedAmount = ((try? container.decodeIfPresent(LoggedAmount.self, forKey: .loggedAmount)) ?? nil)?.validated
    }
}

/// The provenance stamp on a logged meal — how this row got its numbers.
///
/// `Meal.confidence` is a free-form `String` on disk and has been since the first build, and what
/// five different writers put in it was the finished English sentence fragment the meal row shows
/// ("Estimated", "Food match", "Scanned label"). One string, two jobs: the persisted provenance
/// record and the on-screen text.
///
/// This type is the fork. ``token`` is what persists — a stable, English-forever identifier — and
/// ``label`` is the only thing a person reads. Because nothing in the codebase has ever COMPARED
/// `Meal.confidence` against anything, changing the stored characters is safe exactly now; once a
/// later phase adds an `==` it stops being safe, which is why the change is made here rather than
/// deferred.
///
/// Cross-version note: a row this build writes carries the new token, and an OLDER build reading
/// the shared blob renders `confidence` verbatim — so it shows "scannedLabel" where it used to show
/// "Scanned label". Cosmetic and confined to the mixed-version window; the alternative (freezing
/// the English phrases as the tokens) would have kept an English display string as the storage
/// format forever, which is the thing this whole phase exists to stop.
public nonisolated enum MealConfidence: String, Codable, CaseIterable, Sendable {
    case estimated
    case repeated
    case reviewed
    case corrected
    case foodMatch
    case roughEstimate
    case recipe
    /// A saved recipe with no macro data behind it — the numbers are structure, not nutrition.
    /// Distinct from ``recipe`` because the honest thing to show is that the recipe carried nothing
    /// to compute from, not that the row is recipe-backed and therefore trustworthy.
    case recipeNoMacros
    case logged
    case savedProduct
    case scannedProduct
    case scannedLabel
    case suggestedFood

    /// The FROZEN persisted value. Write this into `Meal.confidence`; never write ``label``.
    public var token: String { rawValue }

    /// FROZEN legacy spellings — the exact English phrases the pre-fork writers persisted, which
    /// are sitting in every existing user's blob today. Read-only compatibility: new writes always
    /// use ``token``. Never edit or remove a line; a row that stops resolving here loses its
    /// provenance stamp and falls back to showing the raw stored characters.
    private static let legacyTokens: [String: MealConfidence] = [
        "Estimated": .estimated,
        "Repeated": .repeated,
        "Reviewed": .reviewed,
        "Corrected": .corrected,
        "Food match": .foodMatch,
        "Rough estimate": .roughEstimate,
        "Recipe": .recipe,
        "Recipe (no macros)": .recipeNoMacros,
        "Logged": .logged,
        "Saved product": .savedProduct,
        "Scanned product": .scannedProduct,
        "Scanned label": .scannedLabel,
        "Suggested food": .suggestedFood,
    ]

    /// Resolves a persisted `Meal.confidence` string — new token or legacy English phrase — to a
    /// case, or nil for anything else.
    ///
    /// nil is a real answer, not a failure: the field is free-form and a future writer (or a newer
    /// build's stamp arriving over sync) may legitimately put something here this build has no case
    /// for. ``Meal/confidenceLabel`` shows the raw string in that event rather than inventing a
    /// stamp, on the same principle as the parked-token decodes elsewhere in this file.
    public init?(persistedToken: String) {
        if let exact = MealConfidence(rawValue: persistedToken) {
            self = exact
            return
        }
        guard let legacy = Self.legacyTokens[persistedToken] else { return nil }
        self = legacy
    }

    /// The localized provenance text on the meal row. Display only — never persist this.
    public var label: String {
        switch self {
        case .estimated: String(localized: "meal.confidence.estimated", defaultValue: "Estimated",
                                bundle: .module, comment: "Meal provenance: macros were estimated, not matched")
        case .repeated: String(localized: "meal.confidence.repeated", defaultValue: "Repeated",
                               bundle: .module, comment: "Meal provenance: re-logged from an earlier meal")
        case .reviewed: String(localized: "meal.confidence.reviewed", defaultValue: "Reviewed",
                               bundle: .module, comment: "Meal provenance: the user confirmed the numbers")
        case .corrected: String(localized: "meal.confidence.corrected", defaultValue: "Corrected",
                                bundle: .module, comment: "Meal provenance: the user edited the numbers")
        case .foodMatch: String(localized: "meal.confidence.foodMatch", defaultValue: "Food match",
                                bundle: .module, comment: "Meal provenance: matched a known food in the catalog")
        case .roughEstimate: String(localized: "meal.confidence.roughEstimate", defaultValue: "Rough estimate",
                                    bundle: .module, comment: "Meal provenance: a low-confidence guess")
        case .recipe: String(localized: "meal.confidence.recipe", defaultValue: "Recipe",
                             bundle: .module, comment: "Meal provenance: logged from a saved recipe")
        case .recipeNoMacros: String(localized: "meal.confidence.recipeNoMacros", defaultValue: "Recipe (no macros)",
                                     bundle: .module, comment: "Meal provenance: a saved recipe that carried no nutrition data")
        case .logged: String(localized: "meal.confidence.logged", defaultValue: "Logged",
                             bundle: .module, comment: "Meal provenance: entered directly by the user")
        case .savedProduct: String(localized: "meal.confidence.savedProduct", defaultValue: "Saved product",
                                   bundle: .module, comment: "Meal provenance: logged from a previously saved product")
        case .scannedProduct: String(localized: "meal.confidence.scannedProduct", defaultValue: "Scanned product",
                                     bundle: .module, comment: "Meal provenance: logged from a barcode scan")
        case .scannedLabel: String(localized: "meal.confidence.scannedLabel", defaultValue: "Scanned label",
                                   bundle: .module, comment: "Meal provenance: logged from a nutrition-label scan")
        case .suggestedFood: String(localized: "meal.confidence.suggestedFood", defaultValue: "Suggested food",
                                    bundle: .module, comment: "Meal provenance: added from a nutrient nudge")
        }
    }
}

/// How much to trust a resolved meal. Drives the honest label on the meal row and whether the
/// quick-log flow pauses for a pre-log review before committing a fabricated / low-confidence result.
public nonisolated enum MealResolutionConfidence: String, Codable {
    case high
    case medium
    case low

    /// The provenance stamp a resolution at this confidence writes onto the meal.
    public var mealConfidence: MealConfidence {
        switch self {
        case .high: .foodMatch
        case .medium: .estimated
        case .low: .roughEstimate
        }
    }

    /// MISNAMED — this is a persisted TOKEN, not a label.
    ///
    /// Every caller feeds it straight into `Meal.confidence`, so it was never display text; the
    /// name is a fossil from when `Meal.confidence` held the finished English phrase. Kept as a
    /// forwarder so the fork does not have to reach outside this module, but new code should call
    /// ``mealConfidence`` and take `.token` from it, and the remaining call site should be
    /// repointed. To SHOW a stamp, read `Meal.confidenceLabel`.
    public var mealLabel: String { mealConfidence.token }

    /// Low-confidence resolutions are routed through a pre-log review sheet instead of auto-committing.
    public var needsReview: Bool { self == .low }

    public var rank: Int {
        switch self {
        case .high: 2
        case .medium: 1
        case .low: 0
        }
    }

    public static func fromRank(_ rank: Int) -> MealResolutionConfidence {
        if rank >= 2 { return .high }
        if rank == 1 { return .medium }
        return .low
    }

    /// One step less confident (high -> medium -> low), floored at `.low`.
    public var lowered: MealResolutionConfidence { Self.fromRank(rank - 1) }

    /// The more pessimistic of two confidences.
    public static func combine(_ lhs: MealResolutionConfidence, _ rhs: MealResolutionConfidence) -> MealResolutionConfidence {
        fromRank(min(lhs.rank, rhs.rank))
    }

    /// Parses the model's free-text confidence word; defaults to `.medium` when absent/unrecognised.
    public static func fromModelWord(_ word: String) -> MealResolutionConfidence {
        let normalized = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.contains("high") { return .high }
        if normalized.contains("low") { return .low }
        return .medium
    }
}

/// A meal produced by the resolver together with how much to trust it, and — for the dish-
/// decomposition tier — the multi-ingredient recipe the resolver built along the way. The recipe is
/// carried (never auto-persisted): it is OFFERED in the pre-log review sheet and minted only if the
/// user confirms, so it never silently pollutes the recipe book (F1(a); AI-Feature-Expansion §2.5).
public nonisolated struct ResolvedMeal {

    public init(meal: Meal, confidence: MealResolutionConfidence, suggestedRecipe: RecipeDefinition? = nil) {
        self.meal = meal
        self.confidence = confidence
        self.suggestedRecipe = suggestedRecipe
    }
    public var meal: Meal
    public var confidence: MealResolutionConfidence
    /// The recipe the decomposition tier built from the same catalog-bound ingredients as `meal`,
    /// scaled to a default yield — offered for review, not committed. `nil` for tiers that build no
    /// recipe (single-ingredient decompositions, the keyword fallback).
    public var suggestedRecipe: RecipeDefinition?
}

/// The full outcome of resolving a quick-log description: the meals (not yet committed), the recipes
/// the resolver built and only OFFERS for review, the recipes the person confirmed (which the commit
/// mints), overall confidence, and whether the keyword-heuristic fallback was used. `needsReview`
/// decides whether the UI pauses for a pre-log review.
///
/// **No recipe reaches the book without a confirm (2026-10-16).** The resolver fills
/// ``suggestedRecipe`` and ``offeredRecipes``, never ``createdRecipes``; the pre-log review sheet offers
/// them and hands the confirmed ones back as ``createdRecipes``, the one field a commit mints. Until
/// then the plan tiers minted a recipe for every multi-ingredient item through ``createdRecipes`` and
/// logged the meal as one serving of it, so an auto-committed log added a recipe nobody saw and the
/// meal row said "From your recipe" (bug confirmation 2026-10-15, food-ai §4).
public nonisolated struct MealResolution {

    public init(
        meals: [Meal],
        createdRecipes: [RecipeDefinition],
        confidence: MealResolutionConfidence,
        isFallback: Bool,
        suggestedRecipe: RecipeDefinition? = nil,
        unmatchedItems: [String] = [],
        offeredRecipes: [RecipeDefinition] = [],
        tiedRecipeNames: [String] = [],
        unweighedRecipeLines: [String] = []
    ) {
        self.meals = meals
        self.createdRecipes = createdRecipes
        self.confidence = confidence
        self.isFallback = isFallback
        self.suggestedRecipe = suggestedRecipe
        self.unmatchedItems = unmatchedItems
        self.offeredRecipes = offeredRecipes
        self.tiedRecipeNames = tiedRecipeNames
        self.unweighedRecipeLines = unweighedRecipeLines
    }
    public var meals: [Meal]
    /// Recipes the person confirmed in the pre-log review, which `commitResolution` mints into the
    /// recipe book. The resolver never fills it; only the review sheet's confirm does.
    public var createdRecipes: [RecipeDefinition]
    public var confidence: MealResolutionConfidence
    public var isFallback: Bool
    /// The decomposition tier's built recipe, carried out to the review sheet where the user can edit
    /// its name + yield and confirm before it is minted. NOT auto-persisted by `commitResolution` — it
    /// reaches the recipe book only through a user confirm, so a decomposition that auto-commits (high
    /// confidence, no review) never mints a recipe. `nil` for every other tier.
    public var suggestedRecipe: RecipeDefinition?
    /// Typed items the resolver could not bind to any food, verbatim ("2 eggs" out of "2 eggs and
    /// toast"). Carried up from ``FoodSelectionPlan/unmatchedItems`` so the review sheet can name
    /// what was missed. Empty means every item the splitter produced ended up in the meal.
    public var unmatchedItems: [String] = []
    /// The recipes the plan tiers built for multi-ingredient items (`MealBuilder`), offered in the
    /// pre-log review beside ``suggestedRecipe`` and never minted on their own: a resolution that
    /// auto-commits (no review) adds no recipe, and the meal is logged as the matched foods it is.
    public var offeredRecipes: [RecipeDefinition] = []
    /// The saved recipes this meal was logged from although another recipe fit the typed words
    /// equally well (`SavedRecipeMatch.Pick.isTied`): the most recently edited one was taken. Named
    /// in the pre-log review, which a tie always opens (food search review 2026-11-29, F15).
    public var tiedRecipeNames: [String] = []
    /// The lines of a saved recipe this meal was logged from that Fernlet cannot weigh, each as
    /// "Recipe: 150 g Food" (a grams line on a survey row with no gram weight, or a food no longer
    /// there). They are left out of the meal, which the review then names, instead of the recipe
    /// being dropped for the catalog's reading of its name at high confidence (F15 re-run,
    /// 2026-11-30).
    public var unweighedRecipeLines: [String] = []

    /// Whether the quick-log flow must pause on the "Check this meal" sheet instead of committing.
    ///
    /// Coverage counts as much as confidence: a plan that bound one of two typed items produces a
    /// meal that LOOKS certain (one real catalog match, `.high`) while silently dropping food, so
    /// any unmatched item forces the review — see ``unmatchedItems``.
    ///
    /// So does a tie between saved recipes (``tiedRecipeNames``): the text did not choose one. And
    /// so does a recipe line that could not be weighed (``unweighedRecipeLines``).
    public var needsReview: Bool {
        confidence.needsReview || isFallback || !unmatchedItems.isEmpty || !tiedRecipeNames.isEmpty
            || !unweighedRecipeLines.isEmpty
    }
}

/// Protein/carb/fat grams, plus the alcohol grams a drink carries and the fibre inside the
/// carbohydrate; `calories` derives via the 4/4/9 kcal-per-gram rule, with 7 kcal per gram of alcohol
/// and 2 (not 4) per gram of that fibre.
///
/// ``alcohol`` is the fourth energy-bearing number (the owner's decision, 2026-11-30): calories used to
/// count protein, carbohydrate and fat alone, so table wine showed 12 kcal per 100 g where USDA
/// publishes 83 and vodka showed 0. It is carried so ``calories`` is right, and is never shown as a
/// line of its own, has no target and is never spoken about. Only bundled catalog drinks set it today
/// (`BundledAlcohol` in FoodCatalog); a typed, scanned or imported food has none.
///
/// ``fiber`` is the fibre that ``carbs`` already includes (the owner's decision, 2026-12-04): a gram
/// of it counts 2 kcal and not the 4 of other carbohydrate, so cocoa is 364 kcal per 100 g and not 438.
/// It is there only to make ``calories`` right. The fibre a screen shows and the fibre target read
/// ``Micronutrients/fiber``, and ``carbs`` stays the whole carbohydrate. A ``FoodItem`` sets it from
/// the fibre its row states; a European label, which leaves fibre out of the carbohydrate, sets none
/// (``fiberInsideCarbs(stated:of:statedCalories:)``).
///
/// Anything that builds one `Macros` out of another must carry ``alcohol`` and ``fiber`` across: use
/// ``scaled(by:)``, ``adding(_:)``, ``dividedPerServing(by:)`` or ``replacingGrams(protein:carbs:fat:)``
/// rather than rebuilding from the three gram fields, which silently drops both.
///
/// **Storage.** ``alcohol`` and ``fiber`` are additive optional keys, written only when not zero: every
/// value without them encodes byte for byte as it did before the fields existed, and a build that
/// predates one reads the three grams it always read (re-saving there drops the key, which falls back
/// to the old 4/4/9 figure and corrupts nothing). **An absent `fiber` means "counted at 4"**: that is
/// what keeps every meal logged before the rule at the calories it was logged with, though its
/// micronutrients state fibre. Never fill it in for a stored meal.
///
/// ``goodProteinThreshold`` is the single source of truth for the per-serving protein level that
/// rates a meal `.good` rather than `.ok` (WI-Q) — referenced by MealBuilder, the correction and
/// review paths, DiaryStore, and FoodView.
public nonisolated struct Macros: Codable, Equatable, Sendable {
    public var protein: Int
    public var carbs: Int
    public var fat: Int
    /// Grams of alcohol (ethanol); 0 for everything that is not an alcoholic drink or made with one.
    public var alcohol: Int
    /// Whole grams of fibre inside ``carbs``, counted at ``kcalPerGramFiber``; 0 when none is stated.
    /// Never more than ``carbs`` once it has been through an initializer.
    public var fiber: Int

    /// Kilocalories per gram of fibre: the factor Regulation (EU) No 1169/2011, Annex XIV, gives it
    /// (2 kcal, 8 kJ), which FAO/WHO also recommends. Other carbohydrate counts 4.
    public static let kcalPerGramFiber = 2

    /// Kilocalories per gram of alcohol: the general factor (USDA and Health Canada publish 6.93 to
    /// 7.07 by drink; measured 2026-11-30, 4/4/9 plus 7 per gram lands within 1 % of the published
    /// energy at the median of the bundled drinks).
    public static let kcalPerGramAlcohol = 7

    /// Persisted keys. Frozen tokens: every build reads the first three; `alcohol` and `fiber` are read
    /// by every build that counts them.
    private enum CodingKeys: String, CodingKey {
        case protein, carbs, fat, alcohol, fiber
    }

    /// Per-serving protein (grams) at or above which a meal is rated `.good` rather than `.ok`. The
    /// single source of truth for this threshold — referenced by MealBuilder, the facade's meal
    /// correction/review paths, DiaryStore, and FoodView (WI-Q, Docs/Security-Hardening-Plan-2026-06-27.md).
    public static let goodProteinThreshold = 25

    public init(protein: Int, carbs: Int, fat: Int, alcohol: Int = 0, fiber: Int = 0) {
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.alcohol = Self.boundedAlcohol(alcohol)
        self.fiber = Self.boundedFiber(fiber, carbs: carbs)
    }

    /// Fibre grams as stored: never negative, and never more than the carbohydrate they are part of, so
    /// a row whose carbohydrate is missing (0 g beside 4 g of fibre) never takes calories off another.
    private static func boundedFiber(_ grams: Int, carbs: Int) -> Int {
        min(max(grams, 0), max(carbs, 0))
    }

    /// Alcohol grams as stored: never negative (it can never subtract calories) and never past the
    /// range every other macro conversion clamps to, so ``calories`` cannot trap on it.
    private static func boundedAlcohol(_ grams: Int) -> Int {
        min(max(grams, 0), Int(Int32.max))
    }

    /// Reads the three grams as every build has, and ``alcohol`` and ``fiber`` when there. Absent means 0,
    /// and so does a value this build cannot read as whole grams (a later build's, or foreign bytes):
    /// the meal or food still loads, at the figure it had before the field existed.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        protein = try container.decode(Int.self, forKey: .protein)
        carbs = try container.decode(Int.self, forKey: .carbs)
        fat = try container.decode(Int.self, forKey: .fat)
        let stored = (try? container.decodeIfPresent(Int.self, forKey: .alcohol)) ?? nil
        alcohol = Self.boundedAlcohol(stored ?? 0)
        let storedFiber = (try? container.decodeIfPresent(Int.self, forKey: .fiber)) ?? nil
        fiber = Self.boundedFiber(storedFiber ?? 0, carbs: carbs)
    }

    /// Writes the three grams, and ``alcohol`` and ``fiber`` only when not zero (the type's "Storage").
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(protein, forKey: .protein)
        try container.encode(carbs, forKey: .carbs)
        try container.encode(fat, forKey: .fat)
        if alcohol != 0 { try container.encode(alcohol, forKey: .alcohol) }
        if fiber != 0 { try container.encode(fiber, forKey: .fiber) }
    }

    /// Derived kilocalories, by ``kilocalories(protein:carbs:fat:alcohol:fiber:)``. `Meal.calories`,
    /// `FoodItem.calories`, `MacroTotals.calories`, and the app-target call sites all route through here.
    public var calories: Int {
        Self.clampedInt(Self.kilocalories(protein: Double(protein), carbs: Double(carbs), fat: Double(fat),
                                          alcohol: Double(alcohol), fiber: Double(fiber)))
    }

    /// THE formula for what was eaten: 4 per gram of protein and of carbohydrate, 9 per gram of fat,
    /// ``kcalPerGramAlcohol`` per gram of alcohol, and ``kcalPerGramFiber`` instead of 4 for each gram of
    /// `carbs` that is `fiber`. ``calories`` and ``PreciseMacros/calories`` are its two readers.
    ///
    /// (Targets keep their own three-term arithmetic: a target has no alcohol, and nobody knows
    /// beforehand how much of its carbohydrate will be fibre. The label check asks whether a label adds
    /// up by the rules labels follow, `NutritionPlausibility.energyTargets(for:)`.)
    public static func kilocalories(protein: Double, carbs: Double, fat: Double, alcohol: Double, fiber: Double) -> Double {
        let fiberInCarbs = min(max(fiber, 0), max(carbs, 0))
        return protein * 4 + (carbs - fiberInCarbs) * 4 + fiberInCarbs * Double(kcalPerGramFiber)
            + fat * 9 + alcohol * Double(kcalPerGramAlcohol)
    }

    /// The fibre of a record that does not say whether its carbohydrate includes it, as ``fiber``: a US
    /// panel's does, a European one's does not (Regulation (EU) No 1169/2011, Annex I). An Open Food
    /// Facts product and a web page are such records.
    ///
    /// The record's own calories tell: a European label adds 2 kcal per gram of fibre to the 4/4/9 of its
    /// grams, a US one adds nothing or takes some off. So the fibre is inside up to halfway between the
    /// two, and outside above it. Outside, or with no stated calories to tell by, it is 0: the grams count
    /// as they always have, and nothing is taken off a carbohydrate figure that never held the fibre.
    public static func fiberInsideCarbs(stated: Double?, of macros: Macros, statedCalories: Double?) -> Int {
        guard let stated, stated.isFinite, stated > 0, let statedCalories, statedCalories.isFinite else { return 0 }
        let general = kilocalories(protein: Double(macros.protein), carbs: Double(macros.carbs), fat: Double(macros.fat),
                                   alcohol: Double(macros.alcohol), fiber: 0)
        guard statedCalories <= general + stated * Double(kcalPerGramFiber) / 2 else { return 0 }
        return boundedFiber(clampedInt(stated), carbs: macros.carbs)
    }
}

/// The 23 tracked optional micronutrient amounts for a food or meal.
///
/// Every field is optional so "not measured" stays distinct from zero: `add`/`scaled(by:)`
/// preserve nil, and the coverage math (`populatedFieldCount`, `completeness`) counts only real
/// data. Consumed by the gap analyzer, the label scanner, and recipe/meal snapshotting.
public nonisolated struct Micronutrients: Codable, Equatable, Sendable {
    public var fiber: Double?
    public var sugar: Double?
    public var saturatedFat: Double?
    public var cholesterol: Double?
    public var vitaminA: Double?
    public var vitaminC: Double?
    public var vitaminD: Double?
    public var vitaminE: Double?
    public var vitaminK: Double?
    public var vitaminB6: Double?
    public var vitaminB12: Double?
    public var thiamin: Double?
    public var riboflavin: Double?
    public var niacin: Double?
    public var folate: Double?
    public var calcium: Double?
    public var iron: Double?
    public var magnesium: Double?
    public var phosphorus: Double?
    public var potassium: Double?
    public var sodium: Double?
    public var zinc: Double?
    public var omega3: Double?

    nonisolated public init(
        fiber: Double? = nil,
        sugar: Double? = nil,
        saturatedFat: Double? = nil,
        cholesterol: Double? = nil,
        vitaminA: Double? = nil,
        vitaminC: Double? = nil,
        vitaminD: Double? = nil,
        vitaminE: Double? = nil,
        vitaminK: Double? = nil,
        vitaminB6: Double? = nil,
        vitaminB12: Double? = nil,
        thiamin: Double? = nil,
        riboflavin: Double? = nil,
        niacin: Double? = nil,
        folate: Double? = nil,
        calcium: Double? = nil,
        iron: Double? = nil,
        magnesium: Double? = nil,
        phosphorus: Double? = nil,
        potassium: Double? = nil,
        sodium: Double? = nil,
        zinc: Double? = nil,
        omega3: Double? = nil
    ) {
        self.fiber = fiber
        self.sugar = sugar
        self.saturatedFat = saturatedFat
        self.cholesterol = cholesterol
        self.vitaminA = vitaminA
        self.vitaminC = vitaminC
        self.vitaminD = vitaminD
        self.vitaminE = vitaminE
        self.vitaminK = vitaminK
        self.vitaminB6 = vitaminB6
        self.vitaminB12 = vitaminB12
        self.thiamin = thiamin
        self.riboflavin = riboflavin
        self.niacin = niacin
        self.folate = folate
        self.calcium = calcium
        self.iron = iron
        self.magnesium = magnesium
        self.phosphorus = phosphorus
        self.potassium = potassium
        self.sodium = sodium
        self.zinc = zinc
        self.omega3 = omega3
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fiber = try container.decodeIfPresent(Double.self, forKey: .fiber)
        sugar = try container.decodeIfPresent(Double.self, forKey: .sugar)
        saturatedFat = try container.decodeIfPresent(Double.self, forKey: .saturatedFat)
        cholesterol = try container.decodeIfPresent(Double.self, forKey: .cholesterol)
        vitaminA = try container.decodeIfPresent(Double.self, forKey: .vitaminA)
        vitaminC = try container.decodeIfPresent(Double.self, forKey: .vitaminC)
        vitaminD = try container.decodeIfPresent(Double.self, forKey: .vitaminD)
        vitaminE = try container.decodeIfPresent(Double.self, forKey: .vitaminE)
        vitaminK = try container.decodeIfPresent(Double.self, forKey: .vitaminK)
        vitaminB6 = try container.decodeIfPresent(Double.self, forKey: .vitaminB6)
        vitaminB12 = try container.decodeIfPresent(Double.self, forKey: .vitaminB12)
        thiamin = try container.decodeIfPresent(Double.self, forKey: .thiamin)
        riboflavin = try container.decodeIfPresent(Double.self, forKey: .riboflavin)
        niacin = try container.decodeIfPresent(Double.self, forKey: .niacin)
        folate = try container.decodeIfPresent(Double.self, forKey: .folate)
        calcium = try container.decodeIfPresent(Double.self, forKey: .calcium)
        iron = try container.decodeIfPresent(Double.self, forKey: .iron)
        magnesium = try container.decodeIfPresent(Double.self, forKey: .magnesium)
        phosphorus = try container.decodeIfPresent(Double.self, forKey: .phosphorus)
        potassium = try container.decodeIfPresent(Double.self, forKey: .potassium)
        sodium = try container.decodeIfPresent(Double.self, forKey: .sodium)
        zinc = try container.decodeIfPresent(Double.self, forKey: .zinc)
        omega3 = try container.decodeIfPresent(Double.self, forKey: .omega3)
    }
}

extension Micronutrients {
    nonisolated public static var totalFieldCount: Int { 23 }

    public static func totals(for meals: [Meal]) -> Micronutrients {
        meals.reduce(into: Micronutrients()) { partial, meal in
            partial.add(meal.micronutrientSnapshot)
        }
    }

    public var populatedFieldCount: Int {
        [
            fiber, sugar, saturatedFat, cholesterol,
            vitaminA, vitaminC, vitaminD, vitaminE, vitaminK, vitaminB6, vitaminB12,
            thiamin, riboflavin, niacin, folate,
            calcium, iron, magnesium, phosphorus, potassium, sodium, zinc, omega3
        ].compactMap { $0 }.count
    }

    public var totalFieldCount: Int { Self.totalFieldCount }

    public var completeness: Double {
        guard totalFieldCount > 0 else { return 0 }
        return Double(populatedFieldCount) / Double(totalFieldCount)
    }

    public var hasAnyValue: Bool {
        fiber != nil || sugar != nil || saturatedFat != nil || cholesterol != nil ||
        vitaminA != nil || vitaminC != nil || vitaminD != nil || vitaminE != nil ||
        vitaminK != nil || vitaminB6 != nil || vitaminB12 != nil || thiamin != nil ||
        riboflavin != nil || niacin != nil || folate != nil || calcium != nil ||
        iron != nil || magnesium != nil || phosphorus != nil || potassium != nil ||
        sodium != nil || zinc != nil || omega3 != nil
    }

    public func scaled(by scale: Double) -> Micronutrients {
        let safeScale = max(scale, 0)
        return Micronutrients(
            fiber: fiber.map { $0 * safeScale },
            sugar: sugar.map { $0 * safeScale },
            saturatedFat: saturatedFat.map { $0 * safeScale },
            cholesterol: cholesterol.map { $0 * safeScale },
            vitaminA: vitaminA.map { $0 * safeScale },
            vitaminC: vitaminC.map { $0 * safeScale },
            vitaminD: vitaminD.map { $0 * safeScale },
            vitaminE: vitaminE.map { $0 * safeScale },
            vitaminK: vitaminK.map { $0 * safeScale },
            vitaminB6: vitaminB6.map { $0 * safeScale },
            vitaminB12: vitaminB12.map { $0 * safeScale },
            thiamin: thiamin.map { $0 * safeScale },
            riboflavin: riboflavin.map { $0 * safeScale },
            niacin: niacin.map { $0 * safeScale },
            folate: folate.map { $0 * safeScale },
            calcium: calcium.map { $0 * safeScale },
            iron: iron.map { $0 * safeScale },
            magnesium: magnesium.map { $0 * safeScale },
            phosphorus: phosphorus.map { $0 * safeScale },
            potassium: potassium.map { $0 * safeScale },
            sodium: sodium.map { $0 * safeScale },
            zinc: zinc.map { $0 * safeScale },
            omega3: omega3.map { $0 * safeScale }
        )
    }

    /// A copy with every implausible amount dropped to nil — the honest reading of garbage, and it
    /// preserves the nil-vs-zero invariant this type documents ("not measured" stays distinct from
    /// zero). Applied where UNTRUSTED micronutrients enter: the mesh `.saved` recipe decoder and
    /// the JSON-LD web importer's nutrition label.
    ///
    /// Drops rather than clamps deliberately: clamping a 1e300 sodium to the limit would PERSIST a
    /// fabricated number and show the user a plausible-looking wrong value, where nil renders as
    /// "not measured", which is true. R5: a non-finite or absurd `Double` here would otherwise
    /// reach a trapping `Int(_:)` in a day-detail or Home row.
    public func sanitizedForImport(limit: Double = SharedRecipeLimits.maxMicronutrientAmount) -> Micronutrients {
        Micronutrients(
            fiber: Self.plausible(fiber, limit),
            sugar: Self.plausible(sugar, limit),
            saturatedFat: Self.plausible(saturatedFat, limit),
            cholesterol: Self.plausible(cholesterol, limit),
            vitaminA: Self.plausible(vitaminA, limit),
            vitaminC: Self.plausible(vitaminC, limit),
            vitaminD: Self.plausible(vitaminD, limit),
            vitaminE: Self.plausible(vitaminE, limit),
            vitaminK: Self.plausible(vitaminK, limit),
            vitaminB6: Self.plausible(vitaminB6, limit),
            vitaminB12: Self.plausible(vitaminB12, limit),
            thiamin: Self.plausible(thiamin, limit),
            riboflavin: Self.plausible(riboflavin, limit),
            niacin: Self.plausible(niacin, limit),
            folate: Self.plausible(folate, limit),
            calcium: Self.plausible(calcium, limit),
            iron: Self.plausible(iron, limit),
            magnesium: Self.plausible(magnesium, limit),
            phosphorus: Self.plausible(phosphorus, limit),
            potassium: Self.plausible(potassium, limit),
            sodium: Self.plausible(sodium, limit),
            zinc: Self.plausible(zinc, limit),
            omega3: Self.plausible(omega3, limit)
        )
    }

    /// One field's plausibility test: finite, non-negative, and at or under `limit`.
    private static func plausible(_ value: Double?, _ limit: Double) -> Double? {
        guard let value, value.isFinite, value >= 0, value <= limit else { return nil }
        return value
    }

    public mutating func add(_ other: Micronutrients) {
        fiber = Self.sum(fiber, other.fiber)
        sugar = Self.sum(sugar, other.sugar)
        saturatedFat = Self.sum(saturatedFat, other.saturatedFat)
        cholesterol = Self.sum(cholesterol, other.cholesterol)
        vitaminA = Self.sum(vitaminA, other.vitaminA)
        vitaminC = Self.sum(vitaminC, other.vitaminC)
        vitaminD = Self.sum(vitaminD, other.vitaminD)
        vitaminE = Self.sum(vitaminE, other.vitaminE)
        vitaminK = Self.sum(vitaminK, other.vitaminK)
        vitaminB6 = Self.sum(vitaminB6, other.vitaminB6)
        vitaminB12 = Self.sum(vitaminB12, other.vitaminB12)
        thiamin = Self.sum(thiamin, other.thiamin)
        riboflavin = Self.sum(riboflavin, other.riboflavin)
        niacin = Self.sum(niacin, other.niacin)
        folate = Self.sum(folate, other.folate)
        calcium = Self.sum(calcium, other.calcium)
        iron = Self.sum(iron, other.iron)
        magnesium = Self.sum(magnesium, other.magnesium)
        phosphorus = Self.sum(phosphorus, other.phosphorus)
        potassium = Self.sum(potassium, other.potassium)
        sodium = Self.sum(sodium, other.sodium)
        zinc = Self.sum(zinc, other.zinc)
        omega3 = Self.sum(omega3, other.omega3)
    }

    private static func sum(_ first: Double?, _ second: Double?) -> Double? {
        switch (first, second) {
        case let (first?, second?):
            first + second
        case let (first?, nil):
            first
        case let (nil, second?):
            second
        case (nil, nil):
            nil
        }
    }
}

/// Whether a tracked nutrient is covered or in gap over the analysis window.
///
/// Intermediate coverage (25–50%) yields no row at all — see
/// ``MicronutrientGapAnalyzer/gaps(from:windowDays:minimumDataDayFraction:)``.
public nonisolated enum NutrientGapStatus: String, Codable, Equatable {
    case covered
    case gap
}

/// One nutrient's coverage verdict over a rolling window, for the preventive-care nudge UI.
///
/// `coverageRatio` compares intake to the recommended total for the window's days with data; `dataCoverageRatio` records how
/// many meals actually carried data — the analyzer suppresses verdicts on thin data.
public nonisolated struct NutrientGap: Identifiable, Codable, Equatable {

    public init(nutrientKey: String, nutrientName: String, unit: String, windowDays: Int, coverageRatio: Double, dataCoverageRatio: Double, status: NutrientGapStatus) {
        self.nutrientKey = nutrientKey
        self.nutrientName = nutrientName
        self.unit = unit
        self.windowDays = windowDays
        self.coverageRatio = coverageRatio
        self.dataCoverageRatio = dataCoverageRatio
        self.status = status
    }
    public var nutrientKey: String
    public var nutrientName: String
    public var unit: String
    /// The window this verdict covers (7 or 14 days). The analyzer stamps it only when the window held
    /// the minimum days with data (``MicronutrientGapAnalyzer/minimumDataDayFraction``), so a reader's
    /// `windowDays >= 7` or `>= 14` check means that much history stood behind the verdict.
    public var windowDays: Int
    /// Intake over the days with data, as a share of the daily value for that many days.
    public var coverageRatio: Double
    public var dataCoverageRatio: Double
    public var status: NutrientGapStatus

    public var id: String {
        "\(nutrientKey)-\(windowDays)-\(status.rawValue)"
    }

    /// The nutrient's name as a screen DRAWS it: localized from ``nutrientKey``, or ``nutrientName``
    /// as stored for a key this build does not track. ``nutrientName`` is stored English (it rides the
    /// persisted derived-signal record), so it is never drawn directly (Spanish round step 2,
    /// 2026-10-20). Display only.
    public var displayedName: String {
        NutrientReference.displayName(forKey: nutrientKey) ?? nutrientName
    }
}

/// A tracked nutrient's identity, unit, recommended daily amount, and value accessor.
///
/// The row type of ``MicronutrientGapAnalyzer/trackedNutrients``; recommended amounts come from
/// the shared ``FDADailyValues`` table. ``name`` is FROZEN English: the analyzer copies it into every
/// ``NutrientGap/nutrientName``, which is persisted with the derived signals, so a localized name would
/// store one device's language in a synced record. Screens draw ``displayName`` (or
/// ``NutrientGap/displayedName``) instead.
public nonisolated struct NutrientReference: Sendable {

    public init(key: String, name: String, unit: String, recommendedDailyAmount: Double,
                value: @escaping @Sendable (Micronutrients) -> Double?) {
        self.key = key
        self.name = name
        self.unit = unit
        self.recommendedDailyAmount = recommendedDailyAmount
        self.value = value
    }
    public var key: String
    public var name: String
    public var unit: String
    public var recommendedDailyAmount: Double
    public var value: @Sendable (Micronutrients) -> Double?

    /// ``name`` in the person's language. Display only.
    public var displayName: String { Self.displayName(forKey: key) ?? name }

    /// The localized name of the tracked nutrient `key` names, or nil for a key that is not tracked.
    public static func displayName(forKey key: String) -> String? {
        switch key {
        // The same key, value and comment as `NutrientField.fiber.displayName`: one word, one entry.
        case "fiber": String(localized: "nutrient.fiber", defaultValue: "Fiber", bundle: .module, comment: "Nutrition field name: dietary fiber")
        case "vitaminC": String(localized: "nutrient.vitaminC", defaultValue: "Vitamin C", bundle: .module, comment: "Nutrient name")
        case "vitaminD": String(localized: "nutrient.vitaminD", defaultValue: "Vitamin D", bundle: .module, comment: "Nutrient name")
        case "vitaminB12": String(localized: "nutrient.vitaminB12", defaultValue: "Vitamin B12", bundle: .module, comment: "Nutrient name")
        case "folate": String(localized: "nutrient.folate", defaultValue: "Folate", bundle: .module, comment: "Nutrient name: folate (vitamin B9)")
        case "calcium": String(localized: "nutrient.calcium", defaultValue: "Calcium", bundle: .module, comment: "Nutrient name: the mineral")
        case "iron": String(localized: "nutrient.iron", defaultValue: "Iron", bundle: .module, comment: "Nutrient name: the mineral")
        case "magnesium": String(localized: "nutrient.magnesium", defaultValue: "Magnesium", bundle: .module, comment: "Nutrient name: the mineral")
        case "potassium": String(localized: "nutrient.potassium", defaultValue: "Potassium", bundle: .module, comment: "Nutrient name: the mineral")
        case "zinc": String(localized: "nutrient.zinc", defaultValue: "Zinc", bundle: .module, comment: "Nutrient name: the mineral")
        case "omega3": String(localized: "nutrient.omega3", defaultValue: "Omega-3", bundle: .module, comment: "Nutrient name: omega-3 fatty acids")
        default: nil
        }
    }
}

/// Deterministic micronutrient gap analysis over recent days' meals.
///
/// Only speaks when the data supports it: the window must hold ``minimumDataDayFraction`` of its days
/// with usable micronutrient data (``carriesMicronutrientData(_:)``), at least half of those days'
/// meals must carry usable data, and each nutrient needs data coverage ≥ 50% — then it rates a nutrient
/// covered (≥ 50% of the FDA-DV total for the days with data) or a gap (< 25%). Intake is measured
/// against the days that carry data, never the nominal window, so an unlogged day is unknown rather
/// than zero (spec §5: "on days with micronutrient data"). Until 2026-10-16 it divided by the nominal
/// window with no minimum history, so a first day of logging read as a 1/7 or 1/14 share of the window
/// and every nutrient was a gap — a score penalty, a Home nudge naming foods and an AI prompt line from
/// day 1 (bug confirmation 2026-10-15, safety-firstrun §4). Pure ``Meal`` arithmetic kept in the
/// domain layer so scoring can depend on it, never the reverse.
public nonisolated enum MicronutrientGapAnalyzer {
    /// **OWNER-TUNABLE.** The share of a window's days that must carry micronutrient data before the
    /// analyzer says anything about that window — how much history a "lately" claim needs.
    ///
    /// `1.0`, the bug confirmation's value (2026-10-15), means the window must be full: seven days of
    /// data for the 7-day signal, fourteen for the 14-day one. A first day, a first week, or a window
    /// with an unlogged day in it therefore yields no verdict — no gap, no score penalty, no nudge, no
    /// prompt line. Lowering it lets a window with some unlogged days speak; intake is always divided by
    /// the days that carry data, so a lower value never counts an unlogged day as zero. The owner sets
    /// it; ``minimumDaysWithData(forWindow:fraction:)`` turns it into a day count.
    public static let minimumDataDayFraction = 1.0

    /// Meals read per day, the per-day bound every read here shares (R3).
    private static let mealsReadPerDay = 20

    /// Populated micronutrient fields at which a meal counts as carrying usable data.
    private static let usableDataFieldCount = 5

    // Recommended daily amounts come from the single shared `FDADailyValues` table
    // (21 CFR 101.9), which the `NutritionLabelScanner` reads too. Calcium and
    // potassium here previously carried the stale NASEM figures (1,000 / 3,400); they
    // now match the FDA DVs the label prints (1,300 / 4,700). Omega-3 keeps the NASEM
    // ALA Adequate Intake because FDA defines no omega-3 DV — see `FDADailyValues`.
    public static let trackedNutrients: [NutrientReference] = [
        NutrientReference(key: "fiber", name: "Fiber", unit: "g", recommendedDailyAmount: FDADailyValues.fiberGrams) { $0.fiber },
        NutrientReference(key: "vitaminC", name: "Vitamin C", unit: "mg", recommendedDailyAmount: FDADailyValues.vitaminCMilligrams) { $0.vitaminC },
        NutrientReference(key: "vitaminD", name: "Vitamin D", unit: "mcg", recommendedDailyAmount: FDADailyValues.vitaminDMicrograms) { $0.vitaminD },
        NutrientReference(key: "vitaminB12", name: "Vitamin B12", unit: "mcg", recommendedDailyAmount: FDADailyValues.vitaminB12Micrograms) { $0.vitaminB12 },
        NutrientReference(key: "folate", name: "Folate", unit: "mcg DFE", recommendedDailyAmount: FDADailyValues.folateMicrogramsDFE) { $0.folate },
        NutrientReference(key: "calcium", name: "Calcium", unit: "mg", recommendedDailyAmount: FDADailyValues.calciumMilligrams) { $0.calcium },
        NutrientReference(key: "iron", name: "Iron", unit: "mg", recommendedDailyAmount: FDADailyValues.ironMilligrams) { $0.iron },
        NutrientReference(key: "magnesium", name: "Magnesium", unit: "mg", recommendedDailyAmount: FDADailyValues.magnesiumMilligrams) { $0.magnesium },
        NutrientReference(key: "potassium", name: "Potassium", unit: "mg", recommendedDailyAmount: FDADailyValues.potassiumMilligrams) { $0.potassium },
        NutrientReference(key: "zinc", name: "Zinc", unit: "mg", recommendedDailyAmount: FDADailyValues.zincMilligrams) { $0.zinc },
        NutrientReference(key: "omega3", name: "Omega-3", unit: "g", recommendedDailyAmount: FDADailyValues.omega3ALAGrams) { $0.omega3 }
    ]

    /// Fraction of meals that carry usable micronutrient data (>= 5 populated fields).
    /// Pure `Meal` arithmetic; lives in the domain layer so scoring depends on the
    /// domain (not the reverse). `FernletScoring.micronutrientDataCoverageRatio`
    /// forwards here for existing app-layer callers.
    public static func micronutrientDataCoverageRatio(for meals: [Meal]) -> Double {
        guard meals.isEmpty == false else { return 0 }
        let mealsWithData = meals.filter(carriesUsableData).count
        return Double(mealsWithData) / Double(meals.count)
    }

    /// Whether one meal's snapshot carries usable micronutrient data (five or more populated fields).
    private static func carriesUsableData(_ meal: Meal) -> Bool {
        meal.micronutrientSnapshot.populatedFieldCount >= usableDataFieldCount
    }

    /// Whether a day carries micronutrient data: one of its meals does. A day with no meals, or only
    /// meals without data, says nothing about intake and is left out of the analysis, never read as zero.
    public static func carriesMicronutrientData(_ day: FernletDay) -> Bool {
        day.meals.prefix(mealsReadPerDay).contains(where: carriesUsableData)
    }

    /// The days with data a `windowDays` window needs before it may speak: `fraction` of the window
    /// (clamped to 0...1), rounded up, at least one day and at most the whole window.
    public static func minimumDaysWithData(
        forWindow windowDays: Int,
        fraction: Double = MicronutrientGapAnalyzer.minimumDataDayFraction
    ) -> Int {
        guard windowDays > 0 else { return 1 }
        let share = fraction.isFinite ? min(max(fraction, 0), 1) : 1
        return min(windowDays, max(1, Int((Double(windowDays) * share).rounded(.up))))
    }

    /// The covered and gap verdicts for one window of days, or none while the window holds fewer days
    /// with data than ``minimumDaysWithData(forWindow:fraction:)`` asks.
    ///
    /// - Parameters:
    ///   - days: Day history in chronological order; the trailing `windowDays` entries are the window.
    ///   - windowDays: The window, in stored days (7 or 14 in production).
    ///   - fraction: The share of the window that must carry data. Production callers take the default,
    ///     ``minimumDataDayFraction``; the parameter lets a test hold the owner's dial at another value.
    /// - Returns: One row per tracked nutrient rated covered or gap, stamped with `windowDays`.
    public static func gaps(
        from days: [(String, FernletDay)],
        windowDays: Int,
        minimumDataDayFraction fraction: Double = MicronutrientGapAnalyzer.minimumDataDayFraction
    ) -> [NutrientGap] {
        // R5: a public entry point taking a plain Int. `suffix(_:)` TRAPS on a negative length and a
        // zero window divides by zero into NaN ratios, and `assert` is compiled out in Release — so
        // the guard, not the assert, is what makes the parameter safe.
        assert(windowDays > 0, "window must be positive")
        guard windowDays > 0 else { return [] }
        let daysWithData = days.suffix(windowDays).filter { carriesMicronutrientData($0.1) }
        guard daysWithData.count >= minimumDaysWithData(forWindow: windowDays, fraction: fraction) else { return [] }
        let meals = daysWithData.flatMap { $0.1.meals.prefix(mealsReadPerDay) }
        guard meals.isEmpty == false else { return [] }
        guard micronutrientDataCoverageRatio(for: meals) >= 0.5 else { return [] }
        let intakeDays = Double(daysWithData.count)
        return trackedNutrients.compactMap { nutrient in
            verdict(for: nutrient, meals: meals, intakeDays: intakeDays, windowDays: windowDays)
        }
    }

    /// One nutrient's verdict over the window's meals: covered at ≥ 50% of the DV for `intakeDays`
    /// days, a gap under 25%, and no row in between or when under half the meals carry its value.
    private static func verdict(
        for nutrient: NutrientReference, meals: [Meal], intakeDays: Double, windowDays: Int
    ) -> NutrientGap? {
        let values = meals.compactMap { nutrient.value($0.micronutrientSnapshot) }
        let dataCoverageRatio = Double(values.count) / Double(meals.count)
        guard dataCoverageRatio >= 0.5 else { return nil }
        let coverageRatio = values.reduce(0, +) / (nutrient.recommendedDailyAmount * intakeDays)
        let status: NutrientGapStatus
        if coverageRatio < 0.25 {
            status = .gap
        } else if coverageRatio >= 0.5 {
            status = .covered
        } else {
            return nil
        }
        return NutrientGap(
            nutrientKey: nutrient.key,
            nutrientName: nutrient.name,
            unit: nutrient.unit,
            windowDays: windowDays,
            coverageRatio: coverageRatio,
            dataCoverageRatio: dataCoverageRatio,
            status: status
        )
    }
}

/// The USDA/product dataset a food row came from (foundation, survey, SR legacy, branded,
/// restaurant).
///
/// Sorted ABOVE relevance score in search: reference data wins for plain queries, and
/// branded/restaurant data wins for brand queries — see
/// ``FoodItemSearch/dataTypePriority(_:brandQuery:)``.
public nonisolated enum FoodDataType: String, Codable, Sendable {
    case foundation   // USDA Foundation Foods
    case survey       // USDA/FNDDS survey foods
    case srLegacy     // USDA SR Legacy reference
    case branded      // Commercial/branded product
    case restaurant   // Restaurant chain item
    /// A reference food from one of the bundled generic LAYERS beside the base catalog (FoodCatalog's
    /// `BundledFoodLayers`, 2026-11-13): FNDDS 2021-2023's survey foods the base does not ship, and the
    /// Canadian Nutrient File's foods. A tier, not a dataset — `source` and `category` say where the row
    /// came from ("Survey (FNDDS) - …" for FNDDS) — ranked below the base's own reference tiers and
    /// above branded data for a plain query, so the 5,000-odd survey dishes and the Canadian foods fill
    /// in where the base has no answer instead of displacing the SR Legacy ingredient it already gives.
    /// A build that predates the token reads it as the `.srLegacy` default (``FoodItem``'s tolerant decode).
    case supplementalReference
}

/// Who authored a food row: USDA data, an AI resolution, the user, or Open Food Facts contributors.
///
/// Ranked manual > openFoodFacts > usda = canadianNutrientFile > aiResolved in search so the user's own foods always
/// outrank lookalikes; decoded tolerantly on ``FoodItem`` (an unknown source freezes to `.manual`,
/// never falsely claiming USDA or AI provenance — which is also how a build that predates
/// ``openFoodFacts`` reads such a row, parking the token and re-emitting it on save).
///
/// **The raw values are frozen persisted tokens** — they ride the synced `foodItems` blob — so they
/// stay English forever. What a screen shows is ``FoodItem/dataSourceLabel`` and
/// ``attributionLine``, never the raw value.
public nonisolated enum FoodItemSource: String, Codable, Sendable {
    case usda
    case aiResolved
    case manual
    /// A barcode product looked up on Open Food Facts at the user's explicit request (behind the
    /// web-nutrition-lookup consent) and saved as a local user food only after they reviewed it.
    /// The values are OFF contributors' (ODbL-licensed database), not the user's own entry, so the
    /// row carries this token rather than `.manual` — and every surface that names the row's source
    /// shows ``attributionLine``.
    case openFoodFacts
    /// A bundled reference food from Health Canada's Canadian Nutrient File (the 2026 file's foods
    /// that are Canadian rather than a copy of USDA data, served from `FoodCatalogCNF.sqlite`, owner
    /// decision 2026-11-13). Its numbers are Health Canada's, under the Open Government Licence –
    /// Canada, so the row carries this token rather than `.usda`: its search rows read "Health Canada"
    /// (``FoodItem/dataSourceLabel``), and the surfaces that show its numbers — the locked-macros card,
    /// a logged meal and the export — carry ``attributionLine``, as Settings → Privacy & data →
    /// Acknowledgments does. A build that predates this case reads the token as `.manual`
    /// with the token parked (see ``FoodItem``), never as USDA.
    case canadianNutrientFile
    /// A bundled food of Spain's, its values the middle of the labels in AESAN's 2022 database of foods
    /// sold in Spain (`FoodCatalogRegional.sqlite`, owner decision 2026-12-02). AESAN's reuse notice asks
    /// for the source and its date and that the data not be distorted, so the row carries this token and
    /// ``attributionLine``. A build that predates this case reads the token as `.manual`, parked.
    case aesan
    /// A bundled regional dish Fernlet worked out from USDA foods and an ingredient list of its own
    /// (`FoodCatalogRegional.sqlite`, owner decision 2026-12-02): an estimate, so its rows say so and
    /// never read "USDA". A build that predates this case reads the token as `.manual`, parked.
    case fernletEstimate
    /// A bundled Chinese food measured by Taiwan's Food and Drug Administration, from its open food
    /// composition data set (`FoodCatalogRegional.sqlite`, owner decision 2026-12-30). Its Open Government
    /// Data License asks for the source, so the row carries this token and ``attributionLine``. A build that
    /// predates this case reads the token as `.manual`, parked.
    case taiwanFDA
    /// A saved recipe's own stand-in food (recipes as building blocks, owner decision 2026-11-15): the
    /// food another recipe's line points at to use this recipe as an ingredient. Its id is the
    /// recipe's id and its numbers are the recipe's whole batch (``RecipeFood``). Never shown among the
    /// person's foods or in the meal composer's search. A build that predates this case reads the token
    /// as `.manual` with the token parked, so it still totals the line as an ordinary saved food.
    case recipe

    /// The data-licence attribution a surface must show wherever it names this source, or `nil`
    /// for a source that carries no attribution obligation.
    public var attributionLine: String? {
        switch self {
        case .openFoodFacts: Self.openFoodFactsAttribution
        case .canadianNutrientFile: Self.canadianNutrientFileAttribution
        case .aesan: Self.aesanAttribution
        case .taiwanFDA: Self.taiwanFDAAttribution
        case .usda, .aiResolved, .manual, .recipe, .fernletEstimate: nil
        }
    }

    /// Whether rows of this source are bundled reference data — the catalog's own foods, never a
    /// person's: USDA's, the Canadian Nutrient File's and the regional foods'. Such rows are not kept among the user's
    /// foods, are read by reference naming, and declare no serving of their own.
    public var isBundledReference: Bool {
        switch self {
        case .usda, .canadianNutrientFile, .aesan, .fernletEstimate, .taiwanFDA: true
        case .aiResolved, .manual, .openFoodFacts, .recipe: false
        }
    }

    /// Whether a row of this source states a carbohydrate that includes its fibre, so the fibre it states
    /// counts 2 kcal per gram inside it (``Macros/fiber``).
    ///
    /// True for USDA's rows, the Canadian Nutrient File's and Taiwan's (carbohydrate by difference, or a US panel's
    /// total), the dishes worked out from them, and a person's own food (typed, or read off a label by a
    /// scanner that knows US wording only). An Open Food Facts product and a web page may be European
    /// labels, so their fibre is judged where the record is read
    /// (``Macros/fiberInsideCarbs(stated:of:statedCalories:)``); AESAN's foods are European labels; and a
    /// recipe's stand-in food carries the sum of its lines, each judged on its own.
    public var carbsIncludeFiber: Bool {
        switch self {
        case .usda, .canadianNutrientFile, .fernletEstimate, .taiwanFDA, .manual: true
        case .openFoodFacts, .aiResolved, .aesan, .recipe: false
        }
    }

    /// The Open Government Licence – Canada notice the Canadian Nutrient File asks for:
    /// "Contains information licensed under the Open Government Licence – Canada."
    ///
    /// Localized display copy (the licence publishes its own French wording); the frozen token is
    /// the raw value ``canadianNutrientFile``, never this string.
    public static var canadianNutrientFileAttribution: String {
        String(localized: "foodItemSource.canadianNutrientFile.attribution",
               defaultValue: "Contains information licensed under the Open Government Licence – Canada.",
               bundle: .module,
               comment: "Attribution shown wherever a food from Health Canada's Canadian Nutrient File is displayed. 'Open Government Licence – Canada' is the licence's name; use the licence's official name in the target language.")
    }

    /// The short source tag for a Canadian Nutrient File row: "Health Canada", the publisher — the
    /// counterpart of the agency name "USDA" on USDA's rows.
    public static var canadianNutrientFileLabel: String {
        String(localized: "foodItem.dataSource.canadianNutrientFile", defaultValue: "Health Canada",
               bundle: .module,
               comment: "Food search row tag: a reference food from Health Canada's Canadian Nutrient File. 'Health Canada' is the Canadian government department's name; use its official name in the target language.")
    }

    /// AESAN's credit, as its reuse notice asks: the source, its date, and that Fernlet worked the values out.
    public static var aesanAttribution: String {
        String(localized: "foodItemSource.aesan.attribution",
               defaultValue: "Source: AESAN, foods sold in Spain, 2022 labels. Fernlet took the middle value of each food's labels.",
               bundle: .module,
               comment: "Attribution shown wherever a food from AESAN's database is displayed. AESAN is Spain's food safety agency (Agencia Española de Seguridad Alimentaria y Nutrición); keep the acronym.")
    }

    /// The short source tag of a row from AESAN's database: the agency's acronym, as USDA rows say "USDA".
    public static var aesanLabel: String {
        String(localized: "foodItem.dataSource.aesan", defaultValue: "AESAN, Spain", bundle: .module,
               comment: "Food search row tag: a food whose values come from AESAN, Spain's food safety agency. Keep the acronym.")
    }

    /// The credit Taiwan's Open Government Data License asks for on a food from its table: who published it.
    public static var taiwanFDAAttribution: String {
        String(localized: "foodItemSource.taiwanFDA.attribution",
               defaultValue: "Source: Taiwan Food and Drug Administration, food composition data, 2026 (Open Government Data License).",
               bundle: .module,
               comment: "Attribution shown wherever a food measured by Taiwan's Food and Drug Administration is displayed. 'Open Government Data License' is the licence's name.")
    }

    /// The short source tag of a food measured by Taiwan's Food and Drug Administration.
    public static var taiwanFDALabel: String {
        String(localized: "foodItem.dataSource.taiwanFDA", defaultValue: "Taiwan FDA", bundle: .module,
               comment: "Food search row tag: a food whose values come from Taiwan's Food and Drug Administration.")
    }

    /// The short source tag of a regional dish Fernlet worked out itself.
    public static var fernletEstimateLabel: String {
        String(localized: "foodItem.dataSource.fernletEstimate", defaultValue: "Fernlet's estimate", bundle: .module,
               comment: "Food search row tag: a regional dish whose nutrition Fernlet worked out from an ingredient list. Fernlet is the app's name.")
    }

    /// The Open Food Facts attribution notice: "Data from Open Food Facts (ODbL)".
    ///
    /// Open Food Facts publishes its database under the Open Database License (ODbL); this line is
    /// the attribution for a product imported from it, shown on the lookup result, the saved-food
    /// confirmation, and every search row or macro summary naming such a food. Localized display
    /// copy — the frozen token is the raw value ``openFoodFacts``, never this string.
    public static var openFoodFactsAttribution: String {
        String(localized: "foodItemSource.openFoodFacts.attribution",
               defaultValue: "Data from Open Food Facts (ODbL)",
               bundle: .module,
               comment: "Attribution shown wherever a food imported from the Open Food Facts database is displayed. 'Open Food Facts' is the database's name and 'ODbL' (Open Database License) is its licence — keep both untranslated.")
    }
}

public extension Meal {
    /// The data-licence attribution lines this meal must carry wherever it is shown or exported
    /// (tracker §2.6, 2026-10-18): the ``FoodItemSource/attributionLine`` of each food its components
    /// were logged from, each distinct line once, in component order.
    ///
    /// Empty when no component names an attributed food. An Open Food Facts import carries an
    /// obligation (ODbL) and so does a Canadian Nutrient File food (Open Government Licence – Canada);
    /// the bundled USDA catalog is public domain (CC0, attribution requested
    /// rather than required), and the user's own foods and AI estimates carry none. A component
    /// whose food can no longer be resolved (deleted since) contributes nothing: the meal keeps its
    /// numbers but not their source.
    ///
    /// - Parameter sourceOfFood: The source of the food with the given id, or nil when it is unknown.
    func attributionLines(sourceOfFood: (UUID) -> FoodItemSource?) -> [String] {
        var lines: [String] = []
        for component in componentSnapshots {
            guard let foodID = component.foodItemId,
                  let line = sourceOfFood(foodID)?.attributionLine,
                  !lines.contains(line) else { continue }
            lines.append(line)
        }
        return lines
    }
}

/// The free-string provenance tokens stamped into `Meal.source` (manual, label-scan, web-import, …).
///
/// Deliberately string constants rather than an enum so a token minted by a newer build round-trips
/// through older devices unharmed.
public nonisolated enum MealLogSource {
    nonisolated public static let manual = "manual"
    nonisolated public static let labelScan = "label-scan"
    nonisolated public static let barcodeScan = "barcode-scan"
    nonisolated public static let usdaRecipe = "usda-recipe"
    nonisolated public static let webImport = "web-import"
    nonisolated public static let foundationModel = "foundation-model"
    nonisolated public static let foundationModelFoodSelection = "foundation-model-food-selection"
}

/// GTIN/UPC barcode normalization shared by the catalog read path, the database builder, and
/// user-item matching. Canonical form = digits only, left-padded to 14 (GTIN-14), so the UPC-A (12),
/// EAN-13 (13), EAN-8 (8), and GTIN-14 renderings of the same code all compare equal — a UPC-A
/// product scanned as EAN-13 (Vision reports UPC-A with a leading zero) still hits.
public nonisolated enum FoodBarcode {
    public static func normalized(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let digits = raw.filter(\.isNumber)
        guard [8, 12, 13, 14].contains(digits.count) else { return nil }
        return String(repeating: "0", count: 14 - digits.count) + digits
    }
}

/// A catalog food: serving definition, macros, micronutrients, provenance, and portion table.
///
/// The unit every meal component and recipe ingredient binds to by `id`. Part of the synced blob's
/// top-level `foodItems` (USDA rows are filtered out of that store and served read-only by the
/// bundled catalog), so `source`/`dataType` decode tolerantly with parked tokens. `portions` powers
/// unit→gram conversion (`gramsEquivalent(quantity:unit:)`), and `barcode` holds the normalized
/// GTIN for instant re-scan matches.
public nonisolated struct FoodItem: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var brandSource: String?
    public var servingSize: Double
    public var servingUnit: String
    /// The food's grams. Its ``Macros/fiber`` follows ``micronutrients`` wherever the row's carbohydrate
    /// is known to include its fibre (`countsStatedFiber`), whatever is assigned here.
    public var macros: Macros {
        didSet { macros = countingStatedFiber(macros) }
    }
    public var micronutrients: Micronutrients {
        didSet {
            // The fibre the food no longer states is no longer counted either.
            if countsStatedFiber, oldValue.fiber != nil, micronutrients.fiber == nil { macros.fiber = 0 }
            macros = countingStatedFiber(macros)
        }
    }
    public var category: String
    // Tolerant enum decode + parked-token side channels (EnumDecodeCompat): foodItems is a
    // top-level synced-blob field, and `source`/`dataType` are exactly the taxonomy a future data
    // pipeline extends. Unknown `source` freezes to `.manual` (never falsely claims USDA or AI
    // provenance); unknown `dataType` freezes to the long-standing `.srLegacy` default.
    public var source: FoodItemSource {
        didSet {
            unknownSourceToken = nil
            macros = countingStatedFiber(macros)
        }
    }
    public var unknownSourceToken: String? = nil
    public var dataType: FoodDataType = .srLegacy {
        didSet { unknownDataTypeToken = nil }
    }
    public var unknownDataTypeToken: String? = nil
    public var sourceURL: URL?
    public var servingDescription: String?
    /// How many days a looked-up value stays fresh after ``lastVerified`` (``isPastVerification(asOf:)``).
    public var verificationPolicyDays: Int = 180
    /// When this food's values were last looked up or confirmed.
    public var lastVerified: Date?
    // `isFlagged` (a stored Bool nothing ever set or read) was retired by roadmap G1 (2026-11-13). Its
    // synced-blob key "isFlagged" is no longer written; an older build reads its absence as `false`, the
    // only value it ever held. Never reuse the key for a different meaning.
    public var tags: [String]
    public var portions: [FoodPortion]
    /// Normalized GTIN (see `FoodBarcode.normalized`) when this food was created from / matched to a
    /// product barcode. Optional + `decodeIfPresent` so synced-blob snapshots stay backward compatible.
    public var barcode: String?
    /// The typed grams behind ``macros`` when they carry a fraction ("3.4 g protein"), else `nil`.
    ///
    /// An additive optional key in the synced blob (`preciseMacros`, a frozen token): absent on every
    /// whole-gram food, so those rows encode byte-identically to earlier builds, and an older build
    /// ignores it (re-saving there drops it, which degrades to whole grams and corrupts nothing).
    /// Stored at tenths of a gram (``PreciseMacros/roundedToTenths``), the precision it is typed and
    /// shown at, and kept only while it is ``PreciseMacros/isValid``, still fractional at that
    /// precision, and rounds to exactly ``macros``; read it through ``exactMacros``, which falls back
    /// to ``macros`` if the two ever disagree. Set only through the initializer or the decoder, which
    /// both apply that acceptance rule.
    public private(set) var preciseMacros: PreciseMacros?

    public var calories: Int {
        macros.calories
    }

    /// Whether the fibre in ``micronutrients`` is all inside this row's carbohydrate: by its source
    /// (``FoodItemSource/carbsIncludeFiber``), and not for a recipe fixed as a food, whose vitamins and
    /// minerals add up lines of every kind (``RecipeFoodSync/frozen(_:)``). Nor for a source only a newer
    /// build knows, whose grams count as they are stored.
    private var countsStatedFiber: Bool {
        unknownSourceToken == nil && source.carbsIncludeFiber && category != RecipeFoodSync.frozenCategory
    }

    /// `macros` with the fibre the row states as its ``Macros/fiber``: the one place a food row's fibre
    /// becomes calories. Unchanged where the row states none, or where its carbohydrate may not include it
    /// (``countsStatedFiber``): what `macros` then carries was worked out by whoever made it.
    private func countingStatedFiber(_ macros: Macros) -> Macros {
        guard countsStatedFiber, let stated = micronutrients.fiber else { return macros }
        return Macros(protein: macros.protein, carbs: macros.carbs, fat: macros.fat, alcohol: macros.alcohol,
                      fiber: Macros.clampedInt(stated))
    }

    /// Whether this food's looked-up values are older than its ``verificationPolicyDays`` at `now`, so
    /// they should be looked up again before being reused (roadmap G1: a cached web product used to be
    /// reused at any age). A food never verified (`lastVerified == nil`) counts as past, and a
    /// non-positive policy means "never fresh".
    public func isPastVerification(asOf now: Date) -> Bool {
        guard let lastVerified, verificationPolicyDays > 0 else { return true }
        let window = TimeInterval(verificationPolicyDays) * 86_400
        return now.timeIntervalSince(lastVerified) > window
    }

    /// This food's grams at full precision: ``preciseMacros`` while it still agrees with ``macros``,
    /// otherwise ``macros`` itself. The value every editor seeds from, so reopening and re-saving a
    /// 3.4 g food never rounds it to 3.
    public var exactMacros: PreciseMacros {
        agreeingPreciseMacros ?? PreciseMacros(macros)
    }

    /// True when this food carries fractional grams that ``macros`` alone would lose.
    public var hasFractionalMacros: Bool {
        agreeingPreciseMacros != nil
    }

    /// Whole grams for `scale` servings, rounded ONCE from the exact value. A food with no fraction
    /// takes the legacy ``Macros/scaled(by:)`` path unchanged, so its numbers are byte-identical; a
    /// decimal food rounds ``scaledPreciseMacros(by:)``, so the whole gram a total counts is always
    /// the rounding of the tenth its row shows.
    public func scaledMacros(by scale: Double) -> Macros {
        guard agreeingPreciseMacros != nil else { return macros.scaled(by: scale) }
        return scaledPreciseMacros(by: scale).rounded
    }

    /// The grams for `scale` servings before the whole-gram rounding, with
    /// `scaledPreciseMacros(by: s).rounded == scaledMacros(by: s)` for every `s`.
    ///
    /// A decimal food's exact grams are scaled and rounded to a tenth
    /// (``PreciseMacros/scaledToTenths(by:)``), the precision its row displays: 4.1 g at 0.6 servings
    /// is 2.5 g, which counts 3 g, never 2. A whole-gram food's grams are scaled and left unrounded;
    /// their rounding is the legacy ``Macros/scaled(by:)``.
    public func scaledPreciseMacros(by scale: Double) -> PreciseMacros {
        guard let precise = agreeingPreciseMacros else { return PreciseMacros(macros).scaled(by: scale) }
        return precise.scaledToTenths(by: scale)
    }

    /// ``preciseMacros`` when it still rounds to ``macros``' three grams; a stale value (``macros``
    /// edited on its own) is ignored rather than trusted. The returned value carries ``macros``'
    /// alcohol and fibre, which the stored side channel never holds (``PreciseMacros/alcohol``).
    private var agreeingPreciseMacros: PreciseMacros? {
        guard let preciseMacros, preciseMacros.rounded.hasSameGrams(as: macros) else { return nil }
        return preciseMacros.carrying(alcohol: Double(macros.alcohol), fiber: Double(macros.fiber))
    }

    /// The side-channel acceptance rule, shared by the initializer and the decoder so a value one
    /// stores is always a value the other keeps: valid, fractional at tenths, and in agreement with
    /// `macros`. The kept value is the tenths one.
    private static func acceptedPreciseMacros(_ candidate: PreciseMacros?, for macros: Macros) -> PreciseMacros? {
        guard let tenths = fractionalTenths(candidate), tenths.rounded.hasSameGrams(as: macros) else { return nil }
        return tenths.carrying(alcohol: 0, fiber: 0)
    }

    /// `candidate` rounded to tenths of a gram, when it is valid as given (a raw decode is checked
    /// BEFORE rounding, so a negative value never passes as 0) and still carries a fraction at tenths.
    private static func fractionalTenths(_ candidate: PreciseMacros?) -> PreciseMacros? {
        guard let candidate, candidate.isValid else { return nil }
        let tenths = candidate.roundedToTenths
        guard tenths.hasFractionalPart else { return nil }
        return tenths
    }

    /// Short, human-readable provenance shown on ingredient-search rows so the user can tell where a
    /// match came from (Item 3 ingredient-search UX). Branded/restaurant items prefer their brand
    /// name; reference USDA foods read "USDA" and Canadian Nutrient File foods "Health Canada"
    /// (whose licence line ``FoodItemSource/attributionLine`` carries where the numbers are
    /// shown); user and AI-derived foods are labelled distinctly; an Open Food Facts import reads as
    /// its ODbL attribution line, so the licence notice appears on every row that names where the
    /// numbers came from.
    ///
    /// Localized display only (Spanish round step 2, 2026-10-20). Its one non-display reader, the swap
    /// sheet's de-duplication key, is built and compared within one screen, so it never meets a value
    /// made in another language.
    public var dataSourceLabel: String {
        switch source {
        case .manual:
            return String(localized: "foodItem.dataSource.manual", defaultValue: "Your foods", bundle: .module,
                          comment: "Food search row tag: a food the person created themselves")
        case .recipe:
            return String(localized: "foodItem.dataSource.recipe", defaultValue: "Your recipes", bundle: .module,
                          comment: "Food search row tag: one of the person's own saved recipes, offered as an ingredient of another recipe")
        case .openFoodFacts:
            return FoodItemSource.openFoodFactsAttribution
        case .canadianNutrientFile:
            return FoodItemSource.canadianNutrientFileLabel
        case .aesan:
            return FoodItemSource.aesanLabel
        case .taiwanFDA:
            return FoodItemSource.taiwanFDALabel
        case .fernletEstimate:
            return FoodItemSource.fernletEstimateLabel
        case .aiResolved:
            return String(localized: "foodItem.dataSource.aiEstimate", defaultValue: "AI estimate", bundle: .module,
                          comment: "Food search row tag: a food whose nutrition the on-device AI estimated")
        case .usda:
            switch dataType {
            case .branded:
                return nonEmptyBrandSource ?? String(localized: "foodItem.dataSource.branded", defaultValue: "Branded",
                                                     bundle: .module, comment: "Food search row tag: a branded product with no brand name on record")
            case .restaurant:
                return nonEmptyBrandSource ?? String(localized: "foodItem.dataSource.restaurant", defaultValue: "Restaurant",
                                                     bundle: .module, comment: "Food search row tag: a restaurant item with no restaurant name on record")
            case .foundation, .survey, .srLegacy, .supplementalReference:
                return String(localized: "foodItem.dataSource.usda", defaultValue: "USDA", bundle: .module,
                              comment: "Food search row tag: a reference food from the US Department of Agriculture's database. 'USDA' is the agency's name.")
            }
        }
    }

    /// `brandSource` when it carries an actual brand name, `nil` when absent or blank — so the
    /// provenance label can fall back to the generic wording without a force unwrap.
    private var nonEmptyBrandSource: String? {
        brandSource.flatMap { $0.isEmpty ? nil : $0 }
    }

    nonisolated public init(
        id: UUID = UUID(),
        name: String,
        brandSource: String? = nil,
        servingSize: Double,
        servingUnit: String,
        macros: Macros,
        micronutrients: Micronutrients,
        category: String,
        source: FoodItemSource,
        dataType: FoodDataType = .srLegacy,
        sourceURL: URL? = nil,
        servingDescription: String? = nil,
        verificationPolicyDays: Int = 180,
        lastVerified: Date? = nil,
        tags: [String],
        portions: [FoodPortion] = [],
        barcode: String? = nil,
        preciseMacros: PreciseMacros? = nil
    ) {
        self.id = id
        self.name = name
        self.brandSource = brandSource
        self.servingSize = servingSize
        self.servingUnit = servingUnit
        // Fractional grams win: `macros` is derived from their tenths, so the two can never disagree.
        // A whole-gram (at tenths) or invalid `preciseMacros` is dropped and `macros` is taken as given.
        // The fractional grams speak for protein, carbohydrate and fat only; alcohol and fibre stay as given.
        let wholeGrams = Self.fractionalTenths(preciseMacros).map {
            macros.replacingGrams(protein: $0.rounded.protein, carbs: $0.rounded.carbs, fat: $0.rounded.fat)
        } ?? macros
        self.macros = wholeGrams
        self.preciseMacros = Self.acceptedPreciseMacros(preciseMacros, for: wholeGrams)
        self.micronutrients = micronutrients
        self.category = category
        self.source = source
        self.dataType = dataType
        self.sourceURL = sourceURL
        self.servingDescription = servingDescription
        self.verificationPolicyDays = verificationPolicyDays
        self.lastVerified = lastVerified
        self.tags = tags
        self.portions = portions
        self.barcode = barcode
        self.macros = countingStatedFiber(wholeGrams)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        brandSource = try container.decodeIfPresent(String.self, forKey: .brandSource)
        servingSize = try container.decode(Double.self, forKey: .servingSize)
        servingUnit = try container.decode(String.self, forKey: .servingUnit)
        macros = try container.decode(Macros.self, forKey: .macros)
        micronutrients = try container.decodeIfPresent(Micronutrients.self, forKey: .micronutrients) ?? Micronutrients()
        category = try container.decode(String.self, forKey: .category)
        // Required key (was strict `decode` pre-compat): absence is corruption, not a newer build.
        let sourceSplit = try container.decodeTolerantRequiredEnum(
            FoodItemSource.self, forKey: .source, parkedTokenKey: .unknownSourceToken, default: .manual)
        source = sourceSplit.value
        unknownSourceToken = sourceSplit.parkedToken
        let dataTypeSplit = try container.decodeTolerantEnum(
            FoodDataType.self, forKey: .dataType, parkedTokenKey: .unknownDataTypeToken, default: .srLegacy)
        dataType = dataTypeSplit.value
        unknownDataTypeToken = dataTypeSplit.parkedToken
        sourceURL = try container.decodeIfPresent(URL.self, forKey: .sourceURL)
        servingDescription = try container.decodeIfPresent(String.self, forKey: .servingDescription)
        verificationPolicyDays = try container.decodeIfPresent(Int.self, forKey: .verificationPolicyDays) ?? 180
        lastVerified = try container.decodeIfPresent(Date.self, forKey: .lastVerified)
        tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        portions = try container.decodeIfPresent([FoodPortion].self, forKey: .portions) ?? []
        barcode = try container.decodeIfPresent(String.self, forKey: .barcode)
        // Additive (decimal ingredient grams, 2026-09-29). Missing key -> nil; a value that is
        // invalid, whole at tenths, or disagrees with `macros` is dropped, never trusted.
        let decodedPrecise = try container.decodeIfPresent(PreciseMacros.self, forKey: .preciseMacros)
        preciseMacros = Self.acceptedPreciseMacros(decodedPrecise, for: macros)
        macros = countingStatedFiber(macros)
    }

    /// Writes what the synthesized encode wrote, key for key, except that ``macros`` leaves out the fibre
    /// this type works out from ``micronutrients`` when it is read. So a saved food's bytes are what they
    /// were before ``Macros/fiber`` existed: its sync row is not rewritten, and the id a household copy
    /// takes from those bytes does not move.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(brandSource, forKey: .brandSource)
        try container.encode(servingSize, forKey: .servingSize)
        try container.encode(servingUnit, forKey: .servingUnit)
        var written = macros
        if countsStatedFiber, micronutrients.fiber != nil { written.fiber = 0 }
        try container.encode(written, forKey: .macros)
        try container.encode(micronutrients, forKey: .micronutrients)
        try container.encode(category, forKey: .category)
        try container.encode(source, forKey: .source)
        try container.encodeIfPresent(unknownSourceToken, forKey: .unknownSourceToken)
        try container.encode(dataType, forKey: .dataType)
        try container.encodeIfPresent(unknownDataTypeToken, forKey: .unknownDataTypeToken)
        try container.encodeIfPresent(sourceURL, forKey: .sourceURL)
        try container.encodeIfPresent(servingDescription, forKey: .servingDescription)
        try container.encode(verificationPolicyDays, forKey: .verificationPolicyDays)
        try container.encodeIfPresent(lastVerified, forKey: .lastVerified)
        try container.encode(tags, forKey: .tags)
        try container.encode(portions, forKey: .portions)
        try container.encodeIfPresent(barcode, forKey: .barcode)
        try container.encodeIfPresent(preciseMacros, forKey: .preciseMacros)
    }

    /// Persisted keys. Frozen tokens; a new one also goes in `HouseholdRecipeKeys.food`.
    private enum CodingKeys: String, CodingKey {
        case id, name, brandSource, servingSize, servingUnit, macros, micronutrients, category
        case source, unknownSourceToken, dataType, unknownDataTypeToken, sourceURL, servingDescription
        case verificationPolicyDays, lastVerified, tags, portions, barcode, preciseMacros
    }
}

/// One household-measure→gram mapping for a food (e.g. "1 cup = 240 g").
///
/// Powers `FoodItem.gramsEquivalent` and recipe-unit preference; `grams(for:)` scales the mapping
/// by an arbitrary amount.
public nonisolated struct FoodPortion: Codable, Equatable, Sendable {

    public init(amount: Double, unit: String, gramWeight: Double, description: String? = nil) {
        self.amount = amount
        self.unit = unit
        self.gramWeight = gramWeight
        self.description = description
    }
    public var amount: Double
    public var unit: String
    public var gramWeight: Double
    public var description: String?
}

/// A numbered catalog candidate offered to the AI food-selection prompt.
///
/// The model picks candidate NUMBERS only; `promptLine` is the compact one-line rendering it sees,
/// and code binds the number back to the ``FoodItem`` — the model never invents a food.
public nonisolated struct FoodSelectionCandidate: Identifiable, Equatable, Sendable {

    public init(id: Int, foodItem: FoodItem, isRemembered: Bool = false) {
        self.id = id
        self.foodItem = foodItem
        self.isRemembered = isRemembered
    }
    public var id: Int
    public var foodItem: FoodItem
    /// Whether this row is the person's own remembered answer (a correction, or a recipe pick on the
    /// recipe order) for one of the description's phrases. The plan tier binds it ahead of the row a
    /// cold search leads with, and it needs no leader's agreement to log: the person already said
    /// which food these words mean.
    public var isRemembered: Bool

    public var promptLine: String {
        let brand = foodItem.brandSource.map { " \($0)" } ?? ""
        return "\(id). \(foodItem.name)\(brand) - \(foodItem.category), serving \(String(format: "%g", foodItem.servingSize)) \(foodItem.servingUnit), P\(foodItem.macros.protein) C\(foodItem.macros.carbs) F\(foodItem.macros.fat)"
    }
}

/// The model's pick for one ingredient: a candidate id plus the quantity/unit it assigned.
///
/// Bound back to the numbered ``FoodSelectionCandidate`` by `candidateId` after the response
/// parses.
public nonisolated struct FoodSelectionIngredient: Identifiable, Equatable {
    public var id = UUID()
    public var candidateId: Int
    public var foodName: String
    public var quantity: Double
    public var unit: String
    /// The cold-search score used to bind this automated ingredient, if there was one.
    public var bindScore: Int?

    public init(id: UUID = UUID(), candidateId: Int, foodName: String, quantity: Double, unit: String, bindScore: Int? = nil) {
        self.id = id
        self.candidateId = candidateId
        self.foodName = foodName
        self.quantity = quantity
        self.unit = unit
        self.bindScore = bindScore
    }
}

/// One meal item in the AI selection plan, grouping its chosen ingredients under a name.
///
/// The intermediate grouping between the user's description and the bound ingredient list.
public nonisolated struct FoodSelectionMealItem: Identifiable, Equatable {

    public init(id: UUID = UUID(), name: String, ingredients: [FoodSelectionIngredient]) {
        self.id = id
        self.name = name
        self.ingredients = ingredients
    }
    public var id = UUID()
    public var name: String
    public var ingredients: [FoodSelectionIngredient]
}

/// The parsed output of the AI food-selection tier: meal name/type plus per-item ingredient picks.
///
/// `ingredients` flattens the items for the binder that resolves candidate ids back to catalog
/// foods.
public nonisolated struct FoodSelectionPlan: Equatable {

    public init(
        mealName: String,
        mealType: MealType,
        items: [FoodSelectionMealItem],
        unmatchedItems: [String] = []
    ) {
        self.mealName = mealName
        self.mealType = mealType
        self.items = items
        self.unmatchedItems = unmatchedItems
    }
    public var mealName: String
    public var mealType: MealType
    public var items: [FoodSelectionMealItem]
    /// The split items the tier could NOT bind to a catalog food, verbatim as the user typed them
    /// ("2 eggs" out of "2 eggs and toast").
    ///
    /// A plan that binds one of two items is not a full answer: dropping the unbound half silently
    /// logs a confident-looking meal that is missing food. Resolvers carry the dropped words here so
    /// the confidence can be lowered and the review sheet can show what was missed instead of the
    /// user discovering it by re-reading the row. Empty means full coverage.
    public var unmatchedItems: [String]

    /// True when at least one split item was dropped — the "this plan is partial" signal callers
    /// use to demote confidence and open the review sheet.
    public var hasUnmatchedItems: Bool { !unmatchedItems.isEmpty }

    public var ingredients: [FoodSelectionIngredient] {
        items.flatMap(\.ingredients)
    }
}

/// Splits a free-text meal description into separately-resolvable food items.
///
/// Normalizes separators ("&", commas, semicolons, "plus", most "with" clauses) to " and " — but
/// keeps "with" attached when it introduces a quantity modifier of the preceding food ("burger
/// with 2 patties") — then splits and trims, falling back to the whole description.
///
/// In an active ``LanguagePack``'s language its connectors split the same way (Spanish "y" like
/// "and", "con" like "with", "con doble queso" kept attached), except inside a dish whose NAME
/// carries one ("chili con carne", ``LanguagePack/joinedDishNames``).
public nonisolated enum MealItemSplitter {
    /// Stands in for a space inside a protected dish name while the connectors are split, then
    /// turns back into one. A private-use scalar: nothing a person types contains it.
    private static let protectedSpace = "\u{E000}"

    /// `description` marked to be read as ONE item, however many joiners it holds (food search review
    /// 2026-11-29, F3): the resolver marks a text that is one catalog dish ("peanut butter and jelly
    /// sandwich"), and every consumer of ``items(from:languages:)`` then keeps it whole. The mark is
    /// the same protected space the language packs' dish names use; ``unmarked(_:)`` removes it.
    public static func markedWhole(_ description: String) -> String {
        description.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace).joined(separator: protectedSpace)
    }

    /// `text` with ``markedWhole(_:)``'s marks turned back into spaces.
    public static func unmarked(_ text: String) -> String {
        text.replacingOccurrences(of: protectedSpace, with: " ")
    }

    public static func items(from description: String, languages: InputLanguages = .current) -> [String] {
        // Chinese is typed without spaces: "鸡肉和米饭" is read as "鸡肉 和 米饭" (`ChineseTextSpacing`).
        let trimmed = languages.spaced(description.trimmingCharacters(in: .whitespacesAndNewlines))
        guard trimmed.isEmpty == false else { return [] }
        let packs = languages.packs
        let normalized = splittingPackConnectors(protectingDishNames(in: trimmed, packs: packs), packs: packs)
            .replacingOccurrences(of: " & ", with: " and ")
            .replacingOccurrences(of: ",", with: " and ")
            .replacingOccurrences(of: ";", with: " and ")
            .replacingOccurrences(of: " plus ", with: " and ", options: [.caseInsensitive])
            // "with" separates foods ("burger with fries") EXCEPT when it introduces a quantity modifier
            // of the preceding food ("burger with 2 patties", "coffee with extra shots"). Then the head
            // food is unchanged and the clause just describes it, so keep it attached as one item.
            .replacingOccurrences(
                of: #"\s+with\s+(?!(?:\d|two|three|four|five|six|seven|eight|nine|ten|extra|double|triple)\b)"#,
                with: " and ",
                options: [.regularExpression, .caseInsensitive]
            )
        let shortest = packs.map(\.shortestMealItem).min() ?? 3
        let pieces = normalized
            .components(separatedBy: " and ")
            .map {
                $0.replacingOccurrences(of: protectedSpace, with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            }
            // A Chinese food is often two characters ("米饭"), where an English one of two letters is noise.
            .filter { $0.count >= shortest || ChineseTextSpacing.holdsHan($0) }
        return pieces.isEmpty ? [unmarked(trimmed)] : pieces
    }

    /// `text` with each word gap inside the packs' ``LanguagePack/joinedDishNames`` replaced by
    /// ``protectedSpace``, so no connector splits "chili con carne".
    private static func protectingDishNames(in text: String, packs: [LanguagePack]) -> String {
        var protected = text
        // R2: bounded by the packs' dish names, a handful.
        for name in packs.flatMap(\.joinedDishNames) {
            let words = name.split(separator: " ").map { accentTolerantPattern(for: String($0)) }
            let pattern = #"\b"# + words.map { "(\($0))" }.joined(separator: #"\s+"#) + #"\b"#
            let template = (1...words.count).map { "$\($0)" }.joined(separator: protectedSpace)
            protected = protected.replacingOccurrences(
                of: pattern, with: template, options: [.regularExpression, .caseInsensitive]
            )
        }
        return protected
    }

    /// A folded word as a pattern that also matches it written with its accents: "cafe" finds "café".
    private static func accentTolerantPattern(for word: String) -> String {
        let accented: [Character: String] = [
            "a": "[aá]", "e": "[eé]", "i": "[ií]", "o": "[oó]", "u": "[uúü]", "n": "[nñ]"
        ]
        return word.map { accented[$0] ?? NSRegularExpression.escapedPattern(for: String($0)) }.joined()
    }

    /// `text` with each pack's joiners ("y") and companions ("con", unless a modifier or a numeral
    /// follows) turned into " and ", the separator ``items(from:languages:)`` splits on.
    private static func splittingPackConnectors(_ text: String, packs: [LanguagePack]) -> String {
        var split = text
        // R2: bounded by the active packs.
        for pack in packs {
            let joiners = pack.asTyped(pack.mealJoiners).map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            let companions = pack.asTyped(pack.mealCompanions).map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            let modifiers = pack.asTyped(pack.companionModifiers).map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            if !joiners.isEmpty {
                split = split.replacingOccurrences(
                    of: #"\s+(?:"# + joiners + #")\s+"#, with: " and ", options: [.regularExpression, .caseInsensitive]
                )
            }
            if !companions.isEmpty {
                split = split.replacingOccurrences(
                    of: #"\s+(?:"# + companions + #")\s+(?!(?:\d"# + (modifiers.isEmpty ? "" : "|" + modifiers) + #")\b)"#,
                    with: " and ", options: [.regularExpression, .caseInsensitive]
                )
            }
        }
        return split
    }
}

/// Distinguishes an assembled/prepared DISH (a hamburger on a bun, a chicken sandwich, a taco) from a
/// raw INGREDIENT, and demotes the former when a quick-log names an ingredient. This generalizes the
/// "burger patties bound to 'double hamburger on wheat bun'" problem: the USDA FNDDS `survey` dataset is
/// full of prepared/fast-food composite entries, and because data-type is sorted ABOVE relevance score
/// in `FoodItemSearch`, those dishes outrank the raw food no matter how much better it matches. The rule
/// is intent-based (not a food-name blocklist): a query "wants a dish" only when its HEAD noun (last
/// significant word) is itself a dish/carrier word — "cheeseburger", "chicken sandwich", "burger" — so
/// "burger patties" / "grilled chicken" (head = patties / chicken) prefer the raw food.
///
/// **Two consumers, two entry points.** `FoodSelectionCandidateBuilder` / `FoodCatalog.candidates`
/// reorder a resolver POOL and call ``demotingDishes(_:forQuery:)``; `FoodItemSearch` reorders a
/// ranked SEARCH result and calls ``demotingDishes(scored:forQuery:)``, which adds a score guard so
/// the demotion can never promote a worse match (research §26 fix 1.7a). Keeping them as separate
/// entry points is deliberate: the resolver's pool has no scores to guard with, and changing its
/// ordering is not this fix's business.
public nonisolated enum PreparedDishHeuristic {
    /// Carrier / assembly tokens that mark a food as a composed dish rather than a single ingredient.
    /// The second block was added 2026-08-23 from a measured single-ingredient battery: `cheese`
    /// returned a *dip*, `beef` and `turkey` a *salad*, `onion` *rings*, `bacon` *bits*, and
    /// `piece of chicken` *nuggets* — every one an assembled/derived preparation standing in for the
    /// bare ingredient, and every one invisible to a carrier list built only from bread words.
    ///
    /// Adding a word here also adds it to ``dishHeadNouns``, which is the safety half: a query whose
    /// head noun IS the word ("caesar salad", "chicken noodle soup") stops demoting altogether, so
    /// widening the list cannot cost a query that asked for the dish by name.
    nonisolated static let carrierTokens: Set<String> = [
        "bun", "buns", "sandwich", "sandwiches", "roll", "rolls", "biscuit", "biscuits", "bagel",
        "croissant", "wrap", "wraps", "tortilla", "taco", "tacos", "burrito", "burritos", "sub",
        "hoagie", "pita", "melt", "toast", "panini", "quesadilla", "calzone", "nachos",
        "salad", "salads", "dip", "dips", "rings", "bits", "nuggets",
        // `tortillas` closes a plural gap every other carrier already had (bun/buns, roll/rolls,
        // taco/tacos …). Without it *Tortillas, ready-to-bake or -fry, corn* counted as an ingredient
        // while *Tortilla, blue corn …* counted as a dish, and the two were reordered against each
        // other for no reason a reader could defend.
        "tortillas"
    ]

    // NOT carriers, and each exclusion is measured. `soup`/`soups` were tried: USDA spells its
    // canonical broths *Soup, beef broth or bouillon canned, ready-to-serve* and *Soup, chicken
    // broth, ready-to-serve*, so making `soup` a carrier demoted the RIGHT answer for three shipped
    // dish-template components in favour of branded look-alikes. A soup is not an assembly around an
    // ingredient the way a bun or a wrap is.
    //
    // NOT carriers either, measured in the ingredient-search round (F3, 2026-09-30): the sweets words
    // the chocolate-chips battery suggested. `cookie`, `bar` and `mix` sink USDA's own graham crackers,
    // shortbread and pudding below branded look-alikes (report §8 F3). The narrow set that was meant
    // to be safe — `waffle`, `waffles`, `dough` — was built and measured, and each regressed a surface
    // this list drives: `dough` sank the SR ingredient "Phyllo dough" from #1 for "phyllo" (typed,
    // import bind and resolver pool) and the pizza-dough rows under pepperoni pizzas and doughnuts in
    // the resolver pool for the dish template string "pizza dough crust"; `waffle(s)` sank the waffle
    // mixes under "Soup, onion, dry, mix" in the pool for "waffle mix" and the "Chicken & Waffles"
    // rows under chicken curry for "chicken and waffles" — the pool's demotion has no score guard.
    // The typed gain they bought was below the fold (chips rows 7-10) once F7's alias put the plain
    // chips first. So no sweets word is a carrier.

    /// Phrases in which a carrier word names what a food is FOR rather than what it is assembled into:
    /// USDA's "Oil, olive, salad or cooking" is an oil for salads and cooking, not a salad, and reading
    /// its "salad" as a carrier sank the plain olive oil to #60 for "olive oil" (report §4.2 cluster M,
    /// §8 F3). A carrier inside one of these phrases does not count, like a carrier the name negates
    /// ("no bun"). FROZEN English matching inputs over USDA's names; never localize one.
    nonisolated static let carrierUsePhrases: [String] = ["salad or cooking"]

    /// Substrings that mark an FNDDS prepared / fast-food composite entry.
    nonisolated static let preparedMarkers: [String] = [
        "fast food", "on wheat", "on white", "with condiments", "double decker", "on bun", "on a bun"
    ]
    /// Head-noun words that mean the user WANTS the assembled dish — carriers plus the dish names whose
    /// head noun is the dish itself. When the query's head noun is one of these, dishes aren't demoted.
    nonisolated static let dishHeadNouns: Set<String> = carrierTokens.union([
        "burger", "hamburger", "cheeseburger", "pizza", "sushi", "ramen", "pho", "curry", "stew",
        "casserole", "lasagna", "enchilada", "gyro", "shawarma", "poutine"
    ])

    /// Whether a food is an assembled/prepared dish (carries an assembly token or a prepared marker).
    ///
    /// A carrier the name explicitly NEGATES does not count. FNDDS spells the un-assembled form of a
    /// dish by naming the carrier and denying it — *Chili hot dog, no bun*, *Hamburger, no bun* — so a
    /// plain substring test read the row that is LEAST assembled as the most. Measured: `hot dog`
    /// demoted every no-bun row and surfaced *Pickle relish, hot dog* as its top-1. Nor does a carrier
    /// inside a `carrierUsePhrases` phrase: USDA's "…, salad or cooking" oils are oils, and reading
    /// them as salads sank every plain vegetable oil beneath branded bottles and oil-roasted peanuts.
    public nonisolated static func isPreparedDish(_ foodItem: FoodItem) -> Bool {
        let name = FoodItemSearch.normalized(foodItem.name)
        if preparedMarkers.contains(where: name.contains) { return true }
        let tokens = Set(name.split(separator: " ").map(String.init))
        return tokens.intersection(carrierTokens).contains { !isNegated($0, in: name) && !namesAUse($0, in: name) }
    }

    /// Whether `carrier` appears in `normalizedName` inside one of `carrierUsePhrases` — "salad" in
    /// "oil olive salad or cooking". `normalizedName` must already be `FoodItemSearch.normalized`.
    private nonisolated static func namesAUse(_ carrier: String, in normalizedName: String) -> Bool {
        carrierUsePhrases.contains { $0.hasPrefix(carrier + " ") && normalizedName.contains($0) }
    }

    /// Whether `carrier` appears in `normalizedName` only to be denied ("no bun", "without bun").
    /// `normalizedName` must already be `FoodItemSearch.normalized`, which collapses punctuation to
    /// single spaces, so the two spellings below are the only ones that can occur.
    private nonisolated static func isNegated(_ carrier: String, in normalizedName: String) -> Bool {
        normalizedName.contains("no \(carrier)") || normalizedName.contains("without \(carrier)")
    }

    /// Cut / component / portion nouns. When the query's head noun is one of these it names a raw
    /// ingredient or cut, NOT the assembled dish — even under a dish modifier. This is what separates
    /// "a burger" (head = burger → the dish, with a bun) from "a burger patty" (head = patty → just the
    /// meat), and "chicken sandwich" (dish) from "chicken breast" (ingredient).
    nonisolated static let componentNouns: Set<String> = [
        "patty", "patties", "breast", "breasts", "thigh", "thighs", "drumstick", "drumsticks",
        "wing", "wings", "fillet", "fillets", "filet", "filets", "cutlet", "cutlets", "loin", "loins",
        "chop", "chops", "steak", "steaks", "strip", "strips", "tender", "tenders", "nugget", "nuggets",
        "meatball", "meatballs", "slice", "slices", "scoop", "scoops", "ground", "link", "links"
    ]

    /// Whether the query asks for an assembled dish — decided by its HEAD noun (the grammatical head of
    /// the main noun phrase), not by any token. A component head ("patty", "breast") is an ingredient;
    /// otherwise a dish/carrier head ("burger", "sandwich", "taco") is a dish. So "a burger" → dish,
    /// "a burger patty" → ingredient, "a burger with 2 patties" → dish (head = burger, before "with").
    public nonisolated static func queryWantsDish(_ query: String) -> Bool {
        guard let head = headNoun(of: query) else { return false }
        if componentNouns.contains(head) || componentNouns.contains(singular(head)) { return false }
        return dishHeadNouns.contains(head) || dishHeadNouns.contains(singular(head))
    }

    /// The head noun of the query's MAIN noun phrase: the last significant token BEFORE any trailing
    /// modifier/preposition. A post-"with"/"on" clause usually modifies the head ("burger with 2 patties",
    /// "toast on the side") rather than renaming it, so "burger with 2 patties" → "burger", not "patties".
    private nonisolated static func headNoun(of query: String) -> String? {
        var text = FoodItemSearch.normalized(query)
        for separator in [" with ", " on ", " topped ", " smothered ", " served ", " over ", " plus ", " and "] {
            if let range = text.range(of: separator) { text = String(text[..<range.lowerBound]) }
        }
        return text.split(separator: " ").map(String.init)
            .filter { $0.count >= 2 && Double($0) == nil }
            .last
    }

    /// Stable partition: raw ingredients first, prepared dishes last — but only for a bare-ingredient
    /// query, and only when it actually reorders anything (some, not all, are dishes). Order within each
    /// group is preserved, so the scorer's ranking is untouched apart from sinking the dishes.
    public nonisolated static func demotingDishes(_ foods: [FoodItem], forQuery query: String) -> [FoodItem] {
        guard !queryWantsDish(query) else { return foods }
        let ingredients = foods.filter { !isPreparedDish($0) }
        guard !ingredients.isEmpty, ingredients.count != foods.count else { return foods }
        return ingredients + foods.filter { isPreparedDish($0) }
    }

    /// The score-aware demotion the SEARCH path uses — research §26 fix 1.7 **option (a)**, applied
    /// inside `FoodItemSearch`'s ranking rather than only inside the resolver's candidate builder.
    ///
    /// Same partition as ``demotingDishes(_:forQuery:)`` with ONE added guard, and the guard is the
    /// deliverable: **a dish is only sunk beneath ingredients that match at least as well.** Without
    /// it, applying the resolver's heuristic to free-text search measurably breaks correct answers,
    /// because the head-noun test cannot know an idiom from an ingredient:
    ///
    /// * `grilled cheese` — head noun "cheese", so the query reads as an ingredient, and the correct
    ///   top-1 *Grilled cheese sandwich, NFS* carries the carrier token "sandwich". It scores **1019**
    ///   against a best ingredient row in the low hundreds, so the guard leaves it exactly where it is.
    /// * `chicken burrito bowl` is NOT a rescue by this guard, and the difference matters for anyone
    ///   reading the mechanism: every row that passes the AND gate for that query carries "burrito",
    ///   so there are no ingredient rows at all and the function returns at its `bestIngredientScore`
    ///   guard, unreordered. Verified live rather than assumed.
    /// * `peanut butter` — head noun "butter", and *Peanut butter and jelly sandwich, NFS* really is
    ///   the wrong answer: plain peanut-butter rows score at least as well, so the sandwich sinks.
    /// * `avocado` — *Sushi roll, avocado* carries "roll" and is beaten on score by the raw avocado
    ///   rows, so it sinks.
    ///
    /// Score is used only to decide WHETHER to reorder; it never reorders rows itself, so the
    /// comparator's data-type-above-score ordering (option (b), not authorized) is untouched.
    public nonisolated static func demotingDishes(
        scored: [(foodItem: FoodItem, score: Int)],
        forQuery query: String
    ) -> [(foodItem: FoodItem, score: Int)] {
        guard !queryWantsDish(query), !scored.isEmpty else { return scored }
        let dishFlags = scored.map { isPreparedDish($0.foodItem) }
        guard let bestIngredientScore = zip(scored, dishFlags).filter({ !$0.1 }).map({ $0.0.score }).max() else {
            return scored
        }
        var kept: [(foodItem: FoodItem, score: Int)] = []
        var sunk: [(foodItem: FoodItem, score: Int)] = []
        // R2: one bounded pass over `scored`.
        for (row, isDish) in zip(scored, dishFlags) {
            if isDish, row.score <= bestIngredientScore { sunk.append(row) } else { kept.append(row) }
        }
        guard !sunk.isEmpty else { return scored }
        return kept + sunk
    }

    // A TOLERANCE MARGIN WAS TRIED HERE AND REVERTED, and the measurement is worth keeping.
    // Strict `<=` leaves two bare-ingredient queries unfixed by a hair: *Beef salad* outscores
    // *Beef, stew meat* by ONE point (810 vs 809) and *Onion rings…* outscores *Onions, raw* by 55,
    // so both dishes survive. Allowing a dish to sink when it leads by less than the scorer's own
    // +60 token bonus fixed both — and cost `grilled cheese`, where the best non-dish row is a
    // BRANDED product called *Grilled Cheese Style Tomato Soup* scoring 1016 against the canonical
    // survey *Grilled cheese sandwich, NFS* at 1019. Demotion is the one step that can lift a row
    // across data-type tiers, so a 3-point margin there put a tomato soup above the sandwich.
    // Tier-aware variants were considered and each cost a different measured case (a same-or-higher
    // tier rule loses `broccoli` and `avocado`, whose correct answers sit a tier BELOW the dish).
    // Strict it is: a demotion may never promote a worse-scoring row, full stop. `beef` stays unfixed
    // and is pinned that way in `FoodSearchCorpusTests.reviewBattery`; `onion` closed without a margin,
    // by accident, once the catalog's misfiled branded rows left the generic tier (ingredient-search
    // round, F6) and the window reached a branded "Onion Rings" row that the heuristic reads as an
    // ingredient — the pin there records how.

    private nonisolated static func singular(_ token: String) -> String {
        if token.hasSuffix("ies"), token.count >= 5 { return String(token.dropLast(3)) + "y" }
        if token.hasSuffix("s"), !token.hasSuffix("ss"), token.count >= 4 { return String(token.dropLast()) }
        return token
    }
}

/// Builds the numbered candidate list for the AI selection prompt from a meal description.
///
/// Searches overlapping 3/2/1-word phrases against the catalog index, de-dupes, then demotes
/// prepared dishes for bare-ingredient queries via ``PreparedDishHeuristic``. `searchPhrases` is
/// shared with `FoodCatalog` so the SQLite-backed path builds the same candidate set as the
/// in-memory array path.
public nonisolated enum FoodSelectionCandidateBuilder {
    public static func candidates(for description: String, foodItems: [FoodItem], limit: Int = 18) -> [FoodSelectionCandidate] {
        let index = FoodItemSearch.Index(foodItems: foodItems)
        let phrases = searchPhrases(from: description)
        var selected: [FoodItem] = []

        for phrase in phrases {
            // `stripsStopwords: false` — a sub-phrase, not a typed query. `searchPhrases` keeps
            // quantity words on purpose: in "slices pizza" the quantity word is the discriminator.
            let matches = FoodItemSearch.results(for: phrase, in: index, limit: 4, stripsStopwords: false)
            for match in matches where selected.contains(where: { $0.id == match.id }) == false {
                selected.append(match)
                if selected.count >= limit { break }
            }
            if selected.count >= limit { break }
        }

        // Prefer raw ingredients over assembled/prepared dishes when the query is a bare ingredient
        // (its head noun isn't a dish word). FNDDS `survey` entries like "Chicken sandwich" or "Double
        // hamburger, on wheat bun" outrank raw foods because data-type sorts ABOVE relevance score, so
        // a plain "chicken" log would bind the sandwich; this demotes those unless a dish was asked for.
        let ordered = PreparedDishHeuristic.demotingDishes(selected, forQuery: description)
        return ordered.enumerated().map { offset, foodItem in
            FoodSelectionCandidate(id: offset + 1, foodItem: foodItem)
        }
    }

    /// Splits a meal description into overlapping search phrases (3-, 2-, then 1-word), longest first.
    /// Shared with `FoodCatalog.candidates(for:)` so the SQLite-backed candidate set matches the
    /// in-memory array path.
    public static func searchPhrases(from description: String) -> [String] {
        let stopWords: Set<String> = [
            "and", "with", "plus", "then", "for", "the", "a", "an", "of", "my", "meal",
            "breakfast", "lunch", "dinner", "snack", "pre", "post", "workout"
        ]
        let tokens = FoodItemSearch.normalized(description)
            .split(separator: " ")
            .map(String.init)
            .filter { token in
                token.count >= 3 && Double(token) == nil && stopWords.contains(token) == false
            }
        var phrases: [String] = []

        for size in stride(from: min(3, tokens.count), through: 1, by: -1) {
            guard tokens.count >= size else { continue }
            for start in 0...(tokens.count - size) {
                phrases.append(tokens[start..<(start + size)].joined(separator: " "))
            }
        }

        return Array(Set(phrases)).sorted { first, second in
            if first.split(separator: " ").count != second.split(separator: " ").count {
                return first.split(separator: " ").count > second.split(separator: " ").count
            }
            return first < second
        }
    }
}

/// One structured recipe line: a bound catalog food id, quantity, and unit.
///
/// Stores no nutrition of its own — macros/micros always derive from one validated
/// ``RecipeServingConversion`` against the bound ``FoodItem``.
///
/// `householdMeasure` (2026-09-30, the ingredient-search round's F4a) is DISPLAY metadata only: a
/// line chosen as a household amount ("1 each" of a banana) is saved as the grams it converts to
/// (`118 g` — the only encoding every build resolves) with "medium" beside it, so the recipe still
/// reads "1 medium". An additive optional key, decoded with `decodeIfPresent` and omitted when nil, so
/// every line without it encodes byte-identically to earlier builds; an older build ignores the key
/// and totals the grams. Nutrition never reads it.
public nonisolated struct RecipeIngredient: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var foodItemId: UUID
    public var quantity: Double
    public var unit: String
    /// The household amount this grams line was chosen as, or nil (``RecipeHouseholdMeasure``).
    public var householdMeasure: RecipeHouseholdMeasure?
    /// For a line that uses a recipe of a household the person is in (household step 2d): that recipe's name. Its
    /// food is supplied while the household is read, and never stored, so a device outside it has only this to show.
    /// Additive and omitted when nil, like ``householdMeasure``.
    public var householdRecipeName: String?

    public init(
        id: UUID = UUID(), foodItemId: UUID, quantity: Double, unit: String,
        householdMeasure: RecipeHouseholdMeasure? = nil, householdRecipeName: String? = nil
    ) {
        self.id = id
        self.foodItemId = foodItemId
        self.quantity = quantity
        self.unit = unit
        self.householdMeasure = householdMeasure
        self.householdRecipeName = householdRecipeName
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        foodItemId = try container.decode(UUID.self, forKey: .foodItemId)
        quantity = try container.decode(Double.self, forKey: .quantity)
        unit = try container.decode(String.self, forKey: .unit)
        householdMeasure = try container.decodeIfPresent(RecipeHouseholdMeasure.self, forKey: .householdMeasure)
        let name = (try? container.decodeIfPresent(String.self, forKey: .householdRecipeName)) ?? nil
        householdRecipeName = name.map { String($0.prefix(SharedRecipeLimits.maxNameCharacters)) }
    }
}

/// One ordered cooking-mode instruction (F5, decision §11.6). `text` is the instruction; the optional
/// `durationSeconds` is a PASSIVE per-step timer — when present, cooking mode shows a countdown that on
/// expiry highlights the Next button and fires a haptic, but NEVER auto-advances the step. v1 supports
/// a single per-step timer only (no concurrent named timers).
///
/// **Step tags (owner 2026-11-30, "pull temp, time, and cooking method").** A step also carries what
/// it does to the food: a ``method``, its time (``durationSeconds`` is the short end, the timer;
/// ``durationUpToSeconds`` the long end of a stated range such as "50–60 minutes") and its ``heat``.
/// They are read from the step's own words by `RecipeStepReader` and can be set by the person; the
/// words themselves are never changed. A recipe's cooked alcohol follows them.
///
/// Additive + tolerant everywhere it travels: absent on every recipe authored before F5, decoded with
/// `decodeIfPresent` on both the synced blob (`RecipeDefinition`) and the per-row `payloadData` path.
/// The three tag keys are written only when present, so a step without them encodes byte for byte as
/// before; an unknown method or an out-of-range value decodes as no tag, never as a failure. The
/// hash-covered exchange packet does not carry them under its older schemes (`RecipeStep/strippedOfTags`).
public nonisolated struct RecipeStep: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var text: String
    public var durationSeconds: Int?
    /// The long end of the step's time when the recipe states a range ("50–60 minutes"), in seconds;
    /// nil for a single time or none. Always above ``durationSeconds`` when present.
    public var durationUpToSeconds: Int?
    /// What the step does to the food, or nil when its words name no cooking.
    public var method: RecipeStepMethod?
    /// The step's oven temperature, hob setting or appliance setting, or nil.
    public var heat: RecipeStepHeat?

    /// The longest time a step may state: two days (a 24-hour marinade with room to spare).
    public static let maxDurationSeconds = 48 * 60 * 60

    public init(
        id: UUID = UUID(), text: String, durationSeconds: Int? = nil,
        durationUpToSeconds: Int? = nil, method: RecipeStepMethod? = nil, heat: RecipeStepHeat? = nil
    ) {
        self.id = id
        self.text = text
        self.durationSeconds = durationSeconds
        self.durationUpToSeconds = Self.validUpTo(durationUpToSeconds, after: durationSeconds)
        self.method = method
        self.heat = heat?.validated
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        text = try container.decode(String.self, forKey: .text)
        durationSeconds = try container.decodeIfPresent(Int.self, forKey: .durationSeconds)
        // Tolerant: a tag a newer build wrote that this one cannot read is no tag, never a failure.
        let upTo = (try? container.decodeIfPresent(Int.self, forKey: .durationUpToSeconds)) ?? nil
        durationUpToSeconds = Self.validUpTo(upTo, after: durationSeconds)
        let methodToken = (try? container.decodeIfPresent(String.self, forKey: .method)) ?? nil
        method = methodToken.flatMap(RecipeStepMethod.init(rawValue:))
        heat = ((try? container.decodeIfPresent(RecipeStepHeat.self, forKey: .heat)) ?? nil)?.validated
    }

    /// Persisted keys. `durationUpToSeconds`, `method` and `heat` are additive (2026-11-30) and
    /// written only when present (synthesized `encodeIfPresent` on optionals).
    private enum CodingKeys: String, CodingKey {
        case id, text, durationSeconds, durationUpToSeconds, method, heat
    }

    /// True when the step carries any of the three tags beyond the timer every build reads.
    public var hasTags: Bool { durationUpToSeconds != nil || method != nil || heat != nil }

    /// This step as a build before step tags sends it: text and timer only, and a timer an older
    /// receiver would refuse (over the four hours it accepts) dropped. What the hash-covered exchange
    /// packet carries under its older schemes.
    public var strippedOfTags: RecipeStep {
        let timer = (durationSeconds ?? 0) <= Self.legacyMaxTimerSeconds ? durationSeconds : nil
        return RecipeStep(id: id, text: text, durationSeconds: timer)
    }

    /// The longest timer a build before step tags accepts on a received step (4 hours).
    public static let legacyMaxTimerSeconds = 240 * 60

    /// This step with its words replaced and every tag kept: for code that rewrites a step's text
    /// (a part label, a trim) and must not drop what the step carries.
    public func withText(_ newText: String) -> RecipeStep {
        var copy = self
        copy.text = newText
        return copy
    }

    /// `upTo` when it is a positive long end above `start` and within ``maxDurationSeconds``, else nil.
    private static func validUpTo(_ upTo: Int?, after start: Int?) -> Int? {
        guard let upTo, upTo > (start ?? 0), upTo <= maxDurationSeconds else { return nil }
        return upTo
    }
}

/// What a recipe step does to the food (owner 2026-11-30). Raw values are frozen wire and storage
/// tokens. Read from the step's words by `RecipeStepReader`, settable by the person.
public nonisolated enum RecipeStepMethod: String, Codable, CaseIterable, Sendable {
    /// Simmer, reduce, deglaze, poach.
    case simmer
    /// Boil.
    case boil
    /// Bake, roast, or anything in the oven.
    case bake
    /// Fry, sauté, sear, brown.
    case fry
    /// Grill or broil.
    case grill
    /// Steam.
    case steam
    /// A pressure cooker (sealed).
    case pressureCook
    /// A slow cooker.
    case slowCook
    /// Flambé: set alight.
    case flambe
    /// Microwave.
    case microwave
    /// Chill, refrigerate, cool.
    case chill
    /// Freeze.
    case freeze
    /// Marinate, macerate, soak.
    case soak
    /// Mix, whisk, shake, stir: no heat.
    case mix

    /// True when the method heats the food.
    public var isHeated: Bool {
        switch self {
        case .simmer, .boil, .bake, .fry, .grill, .steam, .pressureCook, .slowCook, .flambe, .microwave: true
        case .chill, .freeze, .soak, .mix: false
        }
    }
}

/// A hob setting as recipes word it (owner 2026-11-30). Raw values are frozen tokens.
public nonisolated enum RecipeStepHobHeat: String, Codable, CaseIterable, Sendable {
    case low, mediumLow, medium, mediumHigh, high
}

/// A pressure cooker's or slow cooker's setting (owner 2026-11-30). Raw values are frozen tokens.
public nonisolated enum RecipeStepApplianceSetting: String, Codable, CaseIterable, Sendable {
    case low, high
}

/// A step's heat (owner 2026-11-30): an oven temperature as the recipe wrote it (in °F, °C or both),
/// a hob setting, or an appliance setting. At most one kind is meaningful; ``validated`` keeps the
/// first of oven, hob, appliance and drops degrees outside a cooking range.
public nonisolated struct RecipeStepHeat: Codable, Equatable, Sendable {
    /// Oven degrees Fahrenheit as written, or nil.
    public var fahrenheit: Int?
    /// Oven degrees Celsius as written, or nil.
    public var celsius: Int?
    /// The hob setting, or nil.
    public var hob: RecipeStepHobHeat?
    /// The pressure cooker's or slow cooker's setting, or nil.
    public var appliance: RecipeStepApplianceSetting?

    /// Oven degrees Fahrenheit a recipe can mean (a warm oven to a pizza oven).
    public static let fahrenheitRange = 150...600
    /// Oven degrees Celsius a recipe can mean.
    public static let celsiusRange = 60...320

    public init(fahrenheit: Int? = nil, celsius: Int? = nil, hob: RecipeStepHobHeat? = nil,
                appliance: RecipeStepApplianceSetting? = nil) {
        self.fahrenheit = fahrenheit
        self.celsius = celsius
        self.hob = hob
        self.appliance = appliance
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        fahrenheit = (try? container.decodeIfPresent(Int.self, forKey: .fahrenheit)) ?? nil
        celsius = (try? container.decodeIfPresent(Int.self, forKey: .celsius)) ?? nil
        hob = ((try? container.decodeIfPresent(String.self, forKey: .hob)) ?? nil).flatMap(RecipeStepHobHeat.init(rawValue:))
        appliance = ((try? container.decodeIfPresent(String.self, forKey: .appliance)) ?? nil)
            .flatMap(RecipeStepApplianceSetting.init(rawValue:))
    }

    /// Persisted keys (2026-11-30, frozen). Synthesized encoding writes each only when present.
    private enum CodingKeys: String, CodingKey {
        case fahrenheit, celsius, hob, appliance
    }

    /// True when the step is in an oven.
    public var isOven: Bool { fahrenheit != nil || celsius != nil }

    /// One kind only, degrees in range; nil when nothing is left.
    public var validated: RecipeStepHeat? {
        let f = fahrenheit.flatMap { Self.fahrenheitRange.contains($0) ? $0 : nil }
        let c = celsius.flatMap { Self.celsiusRange.contains($0) ? $0 : nil }
        if f != nil || c != nil { return RecipeStepHeat(fahrenheit: f, celsius: c) }
        if let hob { return RecipeStepHeat(hob: hob) }
        if let appliance { return RecipeStepHeat(appliance: appliance) }
        return nil
    }
}

/// Shared normalizer for a recipe's cooking steps (F5). Trims each step's text, drops blank-text steps,
/// and clamps a non-positive `durationSeconds` to `nil` (a passive timer needs a positive window).
/// Returns `nil` when nothing survives so callers store "no steps" rather than an empty `[]`. Used by
/// the manual editor path (`DiaryStore.addRecipe/updateRecipe`) and the share/mesh decode path.
public nonisolated enum RecipeStepSanitizer {
    public static func sanitized(_ steps: [RecipeStep]?) -> [RecipeStep]? {
        guard let steps else { return nil }
        let cleaned: [RecipeStep] = steps.compactMap { step in
            let trimmed = step.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let duration = (step.durationSeconds ?? 0) > 0 ? step.durationSeconds : nil
            var cleanedStep = step.withText(trimmed)
            cleanedStep.durationSeconds = duration
            return cleanedStep
        }
        return cleaned.isEmpty ? nil : cleaned
    }
}

/// The canonical recipe units, with `normalized(_:languages:)` mapping user/USDA spellings — and,
/// in an active ``LanguagePack``'s language, that language's unit words — onto them.
///
/// Un-normalizable unit strings return nil and are treated as incompatible — quantity math never
/// silently mixes units (see ``GroceryAggregation``'s merge rules).
public nonisolated enum RecipeUnit: String, CaseIterable, Identifiable, Sendable {
    case milligram = "mg"
    case gram = "g"
    case kilogram = "kg"
    case milliliter = "ml"
    case ounce = "oz"
    case pound = "lb"
    case fluidOunce = "fl oz"
    case liter = "l"
    case cup = "cup"
    case tablespoon = "tbsp"
    case teaspoon = "tsp"
    case glass = "glass"
    case slice = "slice"
    case piece = "piece"
    case each = "each"
    case serving = "serving"

    public var id: String { rawValue }

    /// The unit's name in the recipe editor's unit menu and its spoken value. Localized display only:
    /// `rawValue` is the persisted and shared token (`LocalizationBoundaryTests.frozenRecipeUnitTokens`).
    public var label: String {
        switch self {
        case .milligram: String(localized: "recipeUnit.milligram", defaultValue: "Milligrams", bundle: .module, comment: "Recipe unit menu: milligrams")
        case .gram: String(localized: "recipeUnit.gram", defaultValue: "Grams", bundle: .module, comment: "Recipe unit menu: grams")
        case .kilogram: String(localized: "recipeUnit.kilogram", defaultValue: "Kilograms", bundle: .module, comment: "Recipe unit menu: kilograms")
        case .milliliter: String(localized: "recipeUnit.milliliter", defaultValue: "Milliliters", bundle: .module, comment: "Recipe unit menu: milliliters")
        case .ounce: String(localized: "recipeUnit.ounce", defaultValue: "Ounces", bundle: .module, comment: "Recipe unit menu: ounces by weight")
        case .pound: String(localized: "recipeUnit.pound", defaultValue: "Pounds", bundle: .module, comment: "Recipe unit menu: pounds by weight")
        case .fluidOunce: String(localized: "recipeUnit.fluidOunce", defaultValue: "US Fluid Ounces", bundle: .module,
                                 comment: "Recipe unit menu: US fluid ounces (a volume)")
        case .liter: String(localized: "recipeUnit.liter", defaultValue: "Liters", bundle: .module, comment: "Recipe unit menu: liters")
        case .cup: String(localized: "recipeUnit.cup", defaultValue: "Cups", bundle: .module, comment: "Recipe unit menu: US measuring cups")
        case .tablespoon: String(localized: "recipeUnit.tablespoon", defaultValue: "Tablespoons", bundle: .module, comment: "Recipe unit menu: tablespoons")
        case .teaspoon: String(localized: "recipeUnit.teaspoon", defaultValue: "Teaspoons", bundle: .module, comment: "Recipe unit menu: teaspoons")
        case .glass: String(localized: "recipeUnit.glass", defaultValue: "Glass (12 US fl oz)", bundle: .module,
                            comment: "Recipe unit menu: a drinking glass, counted as 12 US fluid ounces")
        case .slice: String(localized: "recipeUnit.slice", defaultValue: "Slices", bundle: .module, comment: "Recipe unit menu: slices, a count")
        case .piece: String(localized: "recipeUnit.piece", defaultValue: "Pieces", bundle: .module, comment: "Recipe unit menu: pieces, a count")
        case .each: String(localized: "recipeUnit.each", defaultValue: "Each", bundle: .module, comment: "Recipe unit menu: whole items, a count ('2 each')")
        case .serving: String(localized: "recipeUnit.serving", defaultValue: "Servings", bundle: .module, comment: "Recipe unit menu: servings")
        }
    }

    /// The unit `unit` spells, or nil when no active language spells a unit that way (an
    /// un-normalizable unit is incompatible — see the type's doc).
    ///
    /// English first, through ``englishSpellings``, so every persisted and shared token round-trips in
    /// every language; then each active ``LanguagePack``'s spellings (``InputLanguages/current``:
    /// "tazas", "Cucharadita", "cda."), folded and with one trailing period dropped.
    public static func normalized(_ unit: String, languages: InputLanguages = .current) -> RecipeUnit? {
        let word = unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let english = englishSpellings[word] { return english }
        let packs = languages.packs
        guard !packs.isEmpty, !word.isEmpty else { return nil }
        let folded = LanguagePack.folded(word.hasSuffix(".") ? String(word.dropLast()) : word)
        // R2: bounded by the active packs.
        for pack in packs {
            if let unit = pack.unitSpellings[folded] { return unit }
        }
        return nil
    }

    /// Every English spelling ``normalized(_:languages:)`` reads, with the unit it means: the persisted
    /// tokens, the spellings USDA and recipe pages print, and the plural abbreviations "tbsps" / "tsps"
    /// that the recipe line reader used to fold in a table of its own. FROZEN English matching inputs
    /// (`LocalizationBoundaryTests.frozenRecipeUnitTokens`).
    ///
    /// The ONE English unit table (localization plan §5.2 consolidated the copies): the recipe line
    /// reader takes its unit words from ``spellings(languages:)``, which is this plus the active packs.
    public static let englishSpellings: [String: RecipeUnit] = [
        "mg": .milligram, "milligram": .milligram, "milligrams": .milligram,
        "g": .gram, "gram": .gram, "grams": .gram,
        "kg": .kilogram, "kilogram": .kilogram, "kilograms": .kilogram,
        "ml": .milliliter, "milliliter": .milliliter, "milliliters": .milliliter,
        "millilitre": .milliliter, "millilitres": .milliliter,
        "oz": .ounce, "ounce": .ounce, "ounces": .ounce,
        "lb": .pound, "lbs": .pound, "pound": .pound, "pounds": .pound,
        "fl oz": .fluidOunce, "floz": .fluidOunce, "fluid ounce": .fluidOunce, "fluid ounces": .fluidOunce,
        "us fluid ounce": .fluidOunce, "us fluid ounces": .fluidOunce,
        "l": .liter, "liter": .liter, "liters": .liter, "litre": .liter, "litres": .liter,
        "cup": .cup, "cups": .cup,
        "tbsp": .tablespoon, "tbsps": .tablespoon, "tablespoon": .tablespoon, "tablespoons": .tablespoon,
        "tsp": .teaspoon, "tsps": .teaspoon, "teaspoon": .teaspoon, "teaspoons": .teaspoon,
        "glass": .glass, "glasses": .glass,
        "slice": .slice, "slices": .slice,
        "piece": .piece, "pieces": .piece,
        "each": .each, "unit": .each, "units": .each, "item": .each, "items": .each,
        "serving": .serving, "servings": .serving
    ]

    /// Every spelling ``normalized(_:languages:)`` reads in `languages`: ``englishSpellings`` plus each
    /// active pack's, English winning a clash (a test pins that none exists).
    public static func spellings(languages: InputLanguages = .current) -> [String: RecipeUnit] {
        var all = englishSpellings
        // R2: bounded by the active packs and their tables.
        for pack in languages.packs {
            all.merge(pack.unitSpellings) { english, _ in english }
        }
        return all
    }
}

/// The source-backed explanation for one recipe quantity's nutrition scale.
///
/// This is intentionally transient: logged components persist their already-scaled values, while this
/// result keeps every consumer of a new conversion on one validated quantity, unit, scale, and source
/// measure. A `.glassDefault` is Fernlet's editable 12-US-fluid-ounce assumption, never a mass ounce.
public nonisolated struct RecipeServingConversion: Equatable, Sendable {
    /// Which of the four conversion routes produced the scale, most trusted first.
    ///
    /// The rawValue is a frozen token: it rides in persisted and exported rows, so it never
    /// localizes. `.glassDefault` is the only route resting on an assumption rather than source
    /// data, which is why callers surface it for review.
    public enum Provenance: String, Equatable, Sendable {
        case exactServingBasis
        case physicalUnit
        case sourcePortion
        case glassDefault
    }

    public let foodItemID: UUID
    public let componentQuantity: Double
    public let componentUnit: String
    public let servingScale: Double
    public let grams: Double?
    public let sourceServingSize: Double
    public let sourceServingUnit: String
    public let sourcePortion: FoodPortion?
    public let provenance: Provenance

    /// Whole grams for this quantity, rounded once from the food's exact grams
    /// (``FoodItem/scaledMacros(by:)``) — identical to the legacy rule for a whole-gram food.
    public func scaledMacros(for foodItem: FoodItem) -> Macros {
        foodItem.scaledMacros(by: servingScale)
    }

    /// The food's grams for this quantity before the whole-gram rounding
    /// (``FoodItem/scaledPreciseMacros(by:)``: a decimal food's at tenths of a gram, as its row shows
    /// them). Its ``PreciseMacros/rounded`` is ``scaledMacros(for:)``.
    public func scaledPreciseMacros(for foodItem: FoodItem) -> PreciseMacros {
        foodItem.scaledPreciseMacros(by: servingScale)
    }

    public func scaledMicronutrients(for foodItem: FoodItem) -> Micronutrients {
        foodItem.micronutrients.scaled(by: servingScale)
    }
}

/// Domain-level bounds shared by every recipe quantity conversion, independent of app-side meal UI.
public nonisolated enum RecipeConversionLimits {
    public static let maxGrams: Double = 3_000
    public static let maxCount: Double = 100
}

extension RecipeUnit {
    /// The measurement family a unit belongs to, used to reject incompatible conversions.
    ///
    /// `.serving` has no dimension — it is a source-relative multiplier, not a physical quantity —
    /// so `dimension` returns nil for it rather than inventing a family.
    public enum Dimension: Equatable, Sendable {
        case mass
        case volume
        case count
    }

    public var dimension: Dimension? {
        switch self {
        case .milligram, .gram, .kilogram, .ounce, .pound: .mass
        case .milliliter, .fluidOunce, .liter, .cup, .tablespoon, .teaspoon, .glass: .volume
        case .slice, .piece, .each: .count
        case .serving: nil
        }
    }

    public var isVolume: Bool { dimension == .volume }
    public var isCount: Bool { dimension == .count }

    public func baseAmount(for quantity: Double) -> Double? {
        guard quantity.isFinite, quantity > 0 else { return nil }
        let factor: Double
        switch self {
        case .milligram: factor = 0.001
        case .gram: factor = 1
        case .kilogram: factor = 1_000
        case .ounce: factor = 28.3495
        case .pound: factor = 453.592
        case .milliliter: factor = 1
        case .fluidOunce: factor = 29.5735
        case .liter: factor = 1_000
        case .cup: factor = 236.588
        case .tablespoon: factor = 14.7868
        case .teaspoon: factor = 4.92892
        case .glass: factor = 354.882
        case .slice, .piece, .each, .serving: return nil
        }
        let value = quantity * factor
        guard value.isFinite, value > 0, value <= RecipeConversionLimits.maxGrams else { return nil }
        return value
    }
}

extension RecipeServingConversion {
    fileprivate static func resolve(quantity: Double, unit: String, foodItem: FoodItem) -> RecipeServingConversion? {
        guard let requestedUnit = RecipeUnit.normalized(unit), validRequest(quantity, unit: requestedUnit),
              validServing(foodItem) else { return nil }
        // "N servings" is a multiplier on the food's own declared serving and needs no unit arithmetic,
        // so it is answered BEFORE the serving unit has to be one this converter reads: an IU, MC or
        // survey-unit serving ("1 sandwich") still means one serving (ingredient-search round, F1(a)).
        // A serving declared AS servings is divided by its count (``declaredServing(quantity:foodItem:)``).
        if requestedUnit == .serving {
            return declaredServing(quantity: quantity, foodItem: foodItem)
        }
        guard let servingUnit = RecipeUnit.normalized(foodItem.servingUnit) else { return nil }
        if requestedUnit == servingUnit {
            return exactBasis(quantity: quantity, foodItem: foodItem, unit: requestedUnit)
        }
        if requestedUnit.dimension == servingUnit.dimension,
           let requestedBase = requestedUnit.baseAmount(for: quantity),
           let servingBase = servingUnit.baseAmount(for: foodItem.servingSize) {
            return physicalBasis(quantity: quantity, unit: unit, requestedBase: requestedBase,
                                 servingBase: servingBase, foodItem: foodItem, requestedUnit: requestedUnit)
        }
        guard let requestedGrams = grams(quantity: quantity, unit: unit, foodItem: foodItem),
              let servingGrams = grams(quantity: foodItem.servingSize, unit: foodItem.servingUnit, foodItem: foodItem),
              let scale = validScale(requestedGrams / servingGrams) else { return nil }
        return RecipeServingConversion(
            foodItemID: foodItem.id, componentQuantity: quantity, componentUnit: unit,
            servingScale: scale, grams: requestedGrams, sourceServingSize: foodItem.servingSize,
            sourceServingUnit: foodItem.servingUnit, sourcePortion: sourcePortion(for: requestedUnit, foodItem: foodItem),
            provenance: requestedUnit == .glass ? .glassDefault : .sourcePortion
        )
    }

    fileprivate static func grams(quantity: Double, unit: String, foodItem: FoodItem) -> Double? {
        guard let recipeUnit = RecipeUnit.normalized(unit), validRequest(quantity, unit: recipeUnit) else { return nil }
        if recipeUnit.dimension == .mass { return recipeUnit.baseAmount(for: quantity) }
        guard let dimension = recipeUnit.dimension,
              let portion = sourcePortion(for: recipeUnit, foodItem: foodItem),
              let amount = convertedAmount(quantity, from: recipeUnit, to: portion.recipeUnit, dimension: dimension)
        else { return nil }
        return portion.grams(for: amount)
    }

    private static func exactBasis(quantity: Double, foodItem: FoodItem, unit: RecipeUnit) -> RecipeServingConversion? {
        guard let scale = validScale(quantity / foodItem.servingSize) else { return nil }
        return RecipeServingConversion(
            foodItemID: foodItem.id, componentQuantity: quantity, componentUnit: foodItem.servingUnit,
            servingScale: scale, grams: grams(quantity: quantity, unit: unit.rawValue, foodItem: foodItem),
            sourceServingSize: foodItem.servingSize, sourceServingUnit: foodItem.servingUnit,
            sourcePortion: sourcePortion(for: unit, foodItem: foodItem), provenance: .exactServingBasis
        )
    }

    /// "N servings" of the food's declared serving. A declared serving itself counted in servings holds
    /// `servingSize` of them — the shape a custom editor row and every imported `fernlet.recipe` line
    /// mint: the line's amount as the serving, the WHOLE line's grams as the food's — so N servings are
    /// N / servingSize of it ("2 servings" of a food declaring "2 servings" is that food once, not
    /// twice; 2026-10-01). Any other serving (grams, an IU, a survey "sandwich") is one serving, and
    /// every catalog row served in servings declares exactly 1, so N servings stay N of it.
    private static func declaredServing(quantity: Double, foodItem: FoodItem) -> RecipeServingConversion? {
        let servingsDeclared = RecipeUnit.normalized(foodItem.servingUnit) == .serving ? foodItem.servingSize : 1
        guard let scale = validScale(quantity / servingsDeclared) else { return nil }
        return RecipeServingConversion(
            foodItemID: foodItem.id, componentQuantity: quantity, componentUnit: RecipeUnit.serving.rawValue,
            servingScale: scale, grams: grams(quantity: foodItem.servingSize, unit: foodItem.servingUnit, foodItem: foodItem),
            sourceServingSize: foodItem.servingSize, sourceServingUnit: foodItem.servingUnit,
            sourcePortion: nil, provenance: .exactServingBasis
        )
    }

    private static func physicalBasis(
        quantity: Double, unit: String, requestedBase: Double, servingBase: Double,
        foodItem: FoodItem, requestedUnit: RecipeUnit
    ) -> RecipeServingConversion? {
        guard let scale = validScale(requestedBase / servingBase) else { return nil }
        let grams = requestedUnit.dimension == .mass ? requestedBase : nil
        return RecipeServingConversion(
            foodItemID: foodItem.id, componentQuantity: quantity, componentUnit: unit,
            servingScale: scale, grams: grams, sourceServingSize: foodItem.servingSize,
            sourceServingUnit: foodItem.servingUnit, sourcePortion: nil,
            provenance: requestedUnit == .glass ? .glassDefault : .physicalUnit
        )
    }

    private static func sourcePortion(for unit: RecipeUnit, foodItem: FoodItem) -> FoodPortion? {
        guard let dimension = unit.dimension else { return nil }
        if unit.isCount { return foodItem.countPortion(for: unit) }
        if unit.isVolume { return foodItem.volumePortion(for: unit) }
        return foodItem.uniquePortion(in: dimension)
    }

    private static func convertedAmount(
        _ quantity: Double, from source: RecipeUnit, to destination: RecipeUnit?, dimension: RecipeUnit.Dimension
    ) -> Double? {
        guard let destination, source.dimension == dimension, destination.dimension == dimension else { return nil }
        if source == destination { return quantity }
        guard let sourceBase = source.baseAmount(for: quantity),
              let destinationOne = destination.baseAmount(for: 1) else { return nil }
        let converted = sourceBase / destinationOne
        guard converted.isFinite, converted > 0, converted <= RecipeConversionLimits.maxGrams else { return nil }
        return converted
    }

    /// The grams `quantity` `unit` weighs under the STRICT reading every build before the
    /// ingredient-search round's F1(b) and F4a used: a count through the one portion stated exactly
    /// in that unit, a volume through the food's one exactly stated volume portion. Nil where that
    /// reading refuses — a line an older build cannot convert. Mass amounts are physical on every
    /// build and are not asked here.
    fileprivate static func strictGrams(quantity: Double, unit: RecipeUnit, foodItem: FoodItem) -> Double? {
        guard validRequest(quantity, unit: unit), validServing(foodItem),
              let dimension = unit.dimension, dimension != .mass else { return nil }
        let portion = unit.isCount ? foodItem.exactPortion(matching: unit) : foodItem.uniquePortion(in: dimension)
        guard let portion,
              let amount = convertedAmount(quantity, from: unit, to: portion.exactRecipeUnit, dimension: dimension)
        else { return nil }
        return portion.grams(for: amount)
    }

    private static func validRequest(_ quantity: Double, unit: RecipeUnit) -> Bool {
        let limit = unit.isCount || unit == .serving
            ? RecipeConversionLimits.maxCount : RecipeConversionLimits.maxGrams
        return quantity.isFinite && quantity > 0 && quantity <= limit
    }

    private static func validServing(_ foodItem: FoodItem) -> Bool {
        foodItem.servingSize.isFinite && foodItem.servingSize > 0 &&
            foodItem.servingSize <= RecipeConversionLimits.maxGrams
    }

    private static func validScale(_ value: Double) -> Double? {
        guard value.isFinite, value > 0, value <= RecipeConversionLimits.maxGrams else { return nil }
        return value
    }
}

extension RecipeIngredient {
    /// Resolves one quantity once for its component display, provenance, macros, and micronutrients.
    /// Incompatible, ambiguous, non-finite, or implausibly large conversions return `nil`; callers must
    /// review or fall through rather than treating a raw quantity as a count of servings.
    public func servingConversion(using foodItem: FoodItem) -> RecipeServingConversion? {
        RecipeServingConversion.resolve(quantity: quantity, unit: unit, foodItem: foodItem)
    }

    /// The grams this count or volume line weighs as a build from BEFORE the ingredient-search round's
    /// F1(b)/F4a reads it — one portion stated exactly in the unit (a count) or the one exactly stated
    /// volume portion (a volume) — or nil where that build cannot convert it. What
    /// ``savingHouseholdAsGrams(using:)`` asks before it rewrites a line.
    func strictlyReadGrams(using foodItem: FoodItem) -> Double? {
        guard let requested = RecipeUnit.normalized(unit) else { return nil }
        return RecipeServingConversion.strictGrams(quantity: quantity, unit: requested, foodItem: foodItem)
    }
}

/// Extra fields a recipe carries only when it was imported from a web URL (e.g. via the share
/// extension or pasteboard). User-built recipes leave this nil and derive nutrition from their
/// structured `ingredients`; web-imported recipes keep their free-text ingredient lines and the
/// precomputed nutrition extracted at import time, because those ingredients can't be resolved to
/// `foodItemId`s without ambiguity. Bundling them here keeps `RecipeDefinition` the single recipe
/// model while preserving the original imported data losslessly.
public nonisolated struct RecipeWebImport: Codable, Equatable, Sendable {
    public var sourceURLString: String
    public var ingredientLines: [String]
    public var macros: Macros
    public var micronutrients: Micronutrients
    /// The page's main food-picture URL, extracted at import time (owner decision 2026-08-09,
    /// reversing the 2026-07-16 "no external image fetch" tester decision). Additive and
    /// tolerant-decoded: absent on every recipe imported before this field existed. The bytes are
    /// downloaded only by user-present paths (foreground import, first open of the detail) — never
    /// by the background queue drain — and a recipe received over the proximity mesh carries `nil`
    /// here so it can never web-fetch. `nil` or empty = no known page image.
    public var imageURLString: String?
    /// The user's synced intent that NO web-derived picture may ever be auto-fetched for this
    /// recipe, on any device. Set `true` when the user deletes the recipe's photo (the page image
    /// must never resurrect against that intent), when a fetch finds the user already picked their
    /// own photo (their photo always wins), and on every mesh-received recipe (a received recipe
    /// must never turn its receiver into a web fetcher). Deliberately SPLIT from the per-device
    /// attempt bookkeeping (`RecipeWebImageAttemptMemory`, app target): this intent field rides the
    /// synced row, while "this device already spent its one automatic attempt" stays device-local —
    /// one attempt per device, suppression syncs. Additive and tolerant-decoded; `nil` (legacy
    /// blobs) means "no suppression".
    public var webImageSuppressed: Bool?
    /// True when `sourceURLString` came from a PEER over the proximity mesh rather than from a URL
    /// this user pasted or shared in. The distinction is the consent boundary for automatic network
    /// contact: a URL the user chose justifies the source-link connection pre-warm
    /// (Docs/No-Tracking-Wall.md §4b), a stranger's does not — a unique per-recipient hostname would
    /// otherwise turn every open of that recipe into a DNS+TLS beacon to the sender. Additive and
    /// tolerant-decoded; `nil` (legacy blobs) means "not known to be peer-supplied".
    public var sourceIsPeerSupplied: Bool?
    /// How many of `ingredientLines` the USDA estimate in `macros` LEFT OUT (ingredient-search round,
    /// F11): lines with an amount the importer could not match to a food or convert. The recipe shows
    /// it beside the estimate, so a partial estimate never reads as a whole one. `nil` when the site's
    /// own nutrition label supplied `macros`, when every amount counted, and on every recipe imported
    /// before this field existed or received from a peer (the share wire does not carry it). Additive
    /// and tolerant-decoded; an un-updated paired device re-encoding the synced blob strips it, which
    /// loses only the note, never the macros.
    public var uncountedIngredientLines: Int?
    /// How many of `ingredientLines` the USDA estimate in `macros` weighed by a curated USDA TYPICAL
    /// SIZE because the matched food's own data could not (ingredient-search round F4b, fix round 1:
    /// "3 cloves garlic" on a garlic row that states no clove is 3 × USDA's typical 3 g clove). The
    /// recipe shows it beside the estimate, so a total leaning on typical sizes never reads as one built
    /// on the foods' own data. `nil` in every case `uncountedIngredientLines` is, and when no line needed
    /// a typical size. Additive and tolerant-decoded, with the same blob-strip landmine: an un-updated
    /// paired device re-encoding the synced blob strips it, which loses only the note.
    public var estimatedIngredientLines: Int?

    /// The parsed source link, or `nil` when there's no usable one. An absent or unparseable
    /// `sourceURLString` (e.g. the decode default of `""`) returns `nil` rather than fabricating a
    /// `file:///` URL — a "no source" recipe should render no link at all, and a fabricated file URL
    /// would crash `SFSafariViewController` if it ever reached an in-app Safari sheet. Scheme
    /// filtering (only http/https is safe to open) stays a presentation-layer concern.
    public var sourceURL: URL? {
        guard !sourceURLString.isEmpty else { return nil }
        return URL(string: sourceURLString)
    }

    public init(
        sourceURLString: String,
        ingredientLines: [String],
        macros: Macros = Macros(protein: 0, carbs: 0, fat: 0),
        micronutrients: Micronutrients = Micronutrients(),
        imageURLString: String? = nil,
        webImageSuppressed: Bool? = nil,
        sourceIsPeerSupplied: Bool? = nil,
        uncountedIngredientLines: Int? = nil,
        estimatedIngredientLines: Int? = nil
    ) {
        self.sourceURLString = sourceURLString
        self.ingredientLines = ingredientLines
        self.macros = macros
        self.micronutrients = micronutrients
        self.imageURLString = imageURLString
        self.webImageSuppressed = webImageSuppressed
        self.sourceIsPeerSupplied = sourceIsPeerSupplied
        self.uncountedIngredientLines = uncountedIngredientLines
        self.estimatedIngredientLines = estimatedIngredientLines
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sourceURLString = try container.decodeIfPresent(String.self, forKey: .sourceURLString) ?? ""
        ingredientLines = try container.decodeIfPresent([String].self, forKey: .ingredientLines) ?? []
        macros = try container.decodeIfPresent(Macros.self, forKey: .macros) ?? Macros(protein: 0, carbs: 0, fat: 0)
        micronutrients = try container.decodeIfPresent(Micronutrients.self, forKey: .micronutrients) ?? Micronutrients()
        // Additive + tolerant (2026-08-09): absent on every payload blob written before the web-image
        // fields existed. Missing key -> nil, never a decode failure.
        imageURLString = try container.decodeIfPresent(String.self, forKey: .imageURLString)
        webImageSuppressed = try container.decodeIfPresent(Bool.self, forKey: .webImageSuppressed)
        // Same additive + tolerant rule: absent on every blob written before the provenance flag
        // existed, and an absent flag must degrade to "pre-warm as before", never to a decode error.
        sourceIsPeerSupplied = try container.decodeIfPresent(Bool.self, forKey: .sourceIsPeerSupplied)
        // Same additive + tolerant rule (ingredient-search round, F11): absent on every older blob.
        uncountedIngredientLines = try container.decodeIfPresent(Int.self, forKey: .uncountedIngredientLines)
        // Same additive + tolerant rule (F4b fix round 1): absent on every older blob.
        estimatedIngredientLines = try container.decodeIfPresent(Int.self, forKey: .estimatedIngredientLines)
    }
}

/// A recipe: servings, structured ingredients (or a web import), notes, cooking steps, fork
/// provenance, and optional named parts.
///
/// The single recipe model for every path — manual, peer-shared, and web-imported (a non-nil
/// `webImport` switches it to free-text ingredient lines with precomputed nutrition).
/// `parentRecipeID` (F4 fork provenance), `steps` (F5 cooking mode) and `components` (multipart
/// recipes) are additive tolerant-decoded fields with documented blob-strip landmines: an un-updated
/// paired device re-encoding the synced blob strips them, so correctness must never depend on any of
/// them surviving a round-trip (see the field docs below).
public nonisolated struct RecipeDefinition: Identifiable, Codable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var servings: Int
    public var ingredients: [RecipeIngredient]
    public var notes: String
    public var source: String
    public var createdAt: Date
    public var updatedAt: Date
    /// Non-nil only for recipes imported from a web URL. See `RecipeWebImport`.
    public var webImport: RecipeWebImport?
    /// Provenance for a recipe FORKED by ingredient substitution (F4, decision §11.4): the id of the
    /// recipe this one was derived from. `nil` for every originally-authored/imported recipe.
    ///
    /// BLOB-STRIP LANDMINE (deliberate, accepted): this field is additive and tolerant-decoded, but it
    /// is NON-LOAD-BEARING. An un-updated paired device that has no `parentRecipeID` in its
    /// `RecipeDefinition` will decode a synced recipe (ignoring this key), then re-encode the shared
    /// blob WITHOUT it — silently stripping the provenance link. That is acceptable: the fork is a
    /// fully-independent recipe (its own id, its own ingredients); losing `parentRecipeID` loses only
    /// the "derived from" annotation, never any recipe DATA. Likewise the proximity wire
    /// (`SharedRecipePayload`) does not carry it, so a fork shared to a peer arrives as a standalone
    /// recipe. Never make anything depend on this value being present.
    public var parentRecipeID: UUID?

    /// Ordered cooking-mode steps (F5, decision §11.6). `nil`/empty on every recipe authored before F5.
    ///
    /// BLOB-STRIP LANDMINE (deliberate, doc-accepted — §6.2 chose both persistence paths knowingly):
    /// this field is additive and tolerant-decoded, but on the SYNCED BLOB path (manual/peer recipes in
    /// `FernletSnapshot.recipes`) it is NON-LOAD-BEARING against an un-updated paired device. That older
    /// device has no `steps` in its `RecipeDefinition`, so it decodes a synced recipe (ignoring this
    /// key), then re-encodes the shared blob WITHOUT it — silently stripping the steps. Unlike
    /// `parentRecipeID` (a mere annotation), for a MANUAL recipe this is REAL data loss of user-authored
    /// steps. This is the documented tradeoff of the blob path; the per-row `SavedRecipeRecord.payloadData`
    /// path (web/saved recipes) is safe because it round-trips the whole `RecipeDefinition` per row and an
    /// un-updated device that lacks a `payloadData` writer never re-encodes another device's blob. Never
    /// make correctness depend on `steps` surviving a round-trip through an older peer's synced blob.
    public var steps: [RecipeStep]?

    /// The recipe's named parts (multipart recipes, 2026-09-24): a dressing made first, then the salad.
    /// `nil` on every one-part recipe, which is every recipe authored before parts existed, so a one-part
    /// recipe encodes byte-identically to earlier builds (the key is omitted).
    ///
    /// A PARTITION over `ingredients` and `steps` by id, never a copy (see ``RecipeComponent``): the
    /// flat arrays keep holding the whole recipe, so nutrition, scaling, grocery aggregation and logging
    /// are unchanged and count every row once. Read it through ``resolvedComponents``.
    ///
    /// BLOB-STRIP LANDMINE (deliberate, accepted, the same trade as `steps`): an un-updated paired device
    /// decodes a synced recipe ignoring this key and re-encodes the blob WITHOUT it. The recipe then
    /// degrades to a correct one-part recipe (every ingredient and step intact, nutrition identical) and
    /// loses only its grouping. Never make correctness depend on this surviving an older peer's write.
    public var components: [RecipeComponent]?

    /// How much the whole recipe makes, as the person stated it ("Makes 2 cups"), or nil (recipes as
    /// building blocks, owner pick P02a). Entry and display only for lines that use this recipe in
    /// another (``RecipeYield``); nutrition never reads it. Read it through ``RecipeYield/validated``.
    ///
    /// BLOB-STRIP LANDMINE (deliberate, accepted, the same trade as `steps`): additive, tolerant-decoded
    /// and omitted when nil, so every recipe without it encodes byte-identically to earlier builds. An
    /// un-updated paired device re-encodes the synced blob without it; lines that use the recipe keep
    /// their servings and totals, and only the "Makes" field reads empty until it is entered again.
    public var makes: RecipeYield?

    /// True when this recipe was imported from the web (and therefore stores free-text ingredient
    /// lines + precomputed nutrition rather than structured `ingredients`).
    public var isWebImport: Bool { webImport != nil }

    public init(
        id: UUID = UUID(),
        name: String,
        servings: Int,
        ingredients: [RecipeIngredient],
        notes: String = "",
        source: String,
        createdAt: Date,
        updatedAt: Date,
        webImport: RecipeWebImport? = nil,
        parentRecipeID: UUID? = nil,
        steps: [RecipeStep]? = nil,
        components: [RecipeComponent]? = nil,
        makes: RecipeYield? = nil
    ) {
        self.id = id
        self.name = name
        self.servings = servings
        self.ingredients = ingredients
        self.notes = notes
        self.source = source
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.webImport = webImport
        self.parentRecipeID = parentRecipeID
        self.steps = steps
        self.components = components
        self.makes = makes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        servings = try container.decode(Int.self, forKey: .servings)
        ingredients = try container.decode([RecipeIngredient].self, forKey: .ingredients)
        notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        source = try container.decode(String.self, forKey: .source)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        webImport = try container.decodeIfPresent(RecipeWebImport.self, forKey: .webImport)
        // Tolerant + additive: absent on every recipe written before F4 and on rows re-encoded by an
        // un-updated peer. Missing key -> nil (no provenance), never a decode failure.
        parentRecipeID = try container.decodeIfPresent(UUID.self, forKey: .parentRecipeID)
        // Tolerant + additive (F5). Missing key -> nil, never a decode failure. See the blob-strip note.
        steps = try container.decodeIfPresent([RecipeStep].self, forKey: .steps)
        // Tolerant + additive (multipart, 2026-09-24). Missing key -> nil = a one-part recipe.
        components = try container.decodeIfPresent([RecipeComponent].self, forKey: .components)
        // Tolerant + additive (recipes as building blocks). A missing or unreadable amount is no amount.
        makes = (try? container.decodeIfPresent(RecipeYield.self, forKey: .makes))?.validated
    }
}

/// The wire form of a recipe share (`fernlet.recipe`, version 1).
///
/// Decoded from untrusted peer text/envelopes, hence `Sendable` and flat snapshot fields. `steps`
/// is an optional key ON version 1 by design: an older peer ignores it and decodes minus steps, so
/// bumping `version` for steps would wrongly make every steps-carrying share unreadable — see the
/// field note. `components` (multipart recipes) follows the same rule; the flattening that keeps an
/// older reader whole is documented in `RecipeComponentWire.swift`.
public nonisolated struct SharedRecipePayload: Codable, Equatable, Sendable {
    public var format = "fernlet.recipe"
    public var version = 1
    public var name: String
    public var servings: Int
    public var notes: String
    public var ingredients: [SharedRecipeIngredient]
    /// Ordered cooking steps (F5). WIRE-COMPAT (§6.3): `version` STAYS 1 and this is an OPTIONAL key.
    /// An older peer's `SharedRecipePayload` has no `steps` property, so its synthesized `Codable`
    /// silently ignores this extra key and still sees `version == 1` — decoding minus steps, exactly the
    /// required graceful degrade (proven by `RecipeShareStepsWireCompatTests`). A newer peer decodes it
    /// (synthesized `Codable` treats a missing optional as nil), so a peer that authored no steps sends
    /// none and one that did sends them. Do NOT bump `version` for this — `RecipeShareCodec.decodePayload`
    /// rejects any version != 1, so a bump would make every steps-carrying recipe unreadable by old peers.
    public var steps: [RecipeStep]?
    /// The multipart partition (2026-09-24): which leading run of `ingredients` and `steps` belongs to
    /// each named part, in making order. WIRE-COMPAT: an OPTIONAL key on version 1, exactly like
    /// `steps`. An older peer ignores it and reads the flat arrays, which already hold the whole recipe
    /// with section-labelled steps. `nil`, and therefore absent from the encoding, on every one-part
    /// recipe, which keeps those bytes identical to earlier builds. Validated at decode by
    /// ``SharedRecipeComponent/validatedPartition(_:ingredientCount:stepCount:)``.
    public var components: [SharedRecipeComponent]?
    /// The saved recipes this one uses as ingredients, sent along so the receiver gets them as recipes
    /// of their own (recipes as building blocks, owner pick P09a): deepest first, each a flat payload
    /// with no `subRecipes` of its own. A line that uses one names it by
    /// ``SharedRecipeIngredient/subRecipeIndex``; a sub-recipe's own lines may name only sub-recipes
    /// before it, so the list is in making order and can never loop.
    ///
    /// WIRE-COMPAT: an OPTIONAL key on version 1, like `steps` and `components`. An older reader ignores
    /// it and reads the line as an ordinary ingredient with its macros, so its totals are right, and
    /// reads the sub-recipes' steps as the labelled leading parts the sender also writes. Absent from
    /// every recipe that uses no other recipe. The hash-covered exchange packet carries them beside its
    /// recipe instead (``droppingSubRecipes()``). At most ``SharedRecipeLimits/maxSubRecipes``.
    public var subRecipes: [SharedRecipePayload]?

    public init(format: String = "fernlet.recipe", version: Int = 1, name: String, servings: Int, notes: String, ingredients: [SharedRecipeIngredient], steps: [RecipeStep]? = nil, components: [SharedRecipeComponent]? = nil, subRecipes: [SharedRecipePayload]? = nil) {
        self.format = format
        self.version = version
        self.name = name
        self.servings = servings
        self.notes = notes
        self.ingredients = ingredients
        self.steps = steps
        self.components = components
        self.subRecipes = subRecipes
    }

    /// Bounded decode (R3/R5). This type is built from UNTRUSTED bytes — pasted share text and mesh
    /// recipe envelopes — and import mints one catalog `FoodItem` per ingredient into the synced
    /// blob, so an unbounded payload is permanent bloat. Every collection and string is capped here,
    /// where the bytes enter, and a non-finite or absurd quantity is rejected rather than carried
    /// into the macro arithmetic.
    public init(from decoder: Decoder) throws {
        // Every key except `steps` and `components` stays REQUIRED, as the synthesized decode had it — this
        // initializer adds bounds, it does not relax the wire contract.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(String.self, forKey: .format)
        version = try c.decode(Int.self, forKey: .version)
        name = try Self.bounded(c.decode(String.self, forKey: .name),
                                limit: SharedRecipeLimits.maxNameCharacters)
        notes = try Self.bounded(c.decode(String.self, forKey: .notes),
                                 limit: SharedRecipeLimits.maxNotesCharacters)
        servings = min(max(try c.decode(Int.self, forKey: .servings), 1), SharedRecipeLimits.maxServings)
        let decodedIngredients = try c.decode([SharedRecipeIngredient].self, forKey: .ingredients)
        guard decodedIngredients.count <= SharedRecipeLimits.maxIngredients else {
            throw RecipeImportError.invalidPayload
        }
        // R5: a peer controls every number and string here. The macro ceilings keep a hostile Int
        // out of the trapping `+` that sums them (the review sheet renders this payload BEFORE the
        // store ever sees it), and the name/unit caps keep an unbounded string out of the synced
        // catalog row each ingredient mints. Reject rather than truncate — see `bounded(_:limit:)`.
        for ingredient in decodedIngredients {
            guard ingredient.quantity.isFinite,
                  ingredient.quantity >= 0,
                  ingredient.quantity <= SharedRecipeLimits.maxQuantity,
                  ingredient.protein >= 0, ingredient.protein <= SharedRecipeLimits.maxMacroGrams,
                  ingredient.carbs >= 0, ingredient.carbs <= SharedRecipeLimits.maxMacroGrams,
                  ingredient.fat >= 0, ingredient.fat <= SharedRecipeLimits.maxMacroGrams,
                  (ingredient.alcohol ?? 0) >= 0, (ingredient.alcohol ?? 0) <= SharedRecipeLimits.maxMacroGrams,
                  (ingredient.fiber ?? 0) >= 0, (ingredient.fiber ?? 0) <= SharedRecipeLimits.maxMacroGrams,
                  ingredient.preciseMacrosAgreeWithWholeGrams,
                  ingredient.name.count <= SharedRecipeLimits.maxIngredientNameCharacters,
                  ingredient.unit.count <= SharedRecipeLimits.maxUnitCharacters else {
                throw RecipeImportError.invalidPayload
            }
        }
        ingredients = decodedIngredients
        let decodedSteps = try c.decodeIfPresent([RecipeStep].self, forKey: .steps)
        if let decodedSteps, decodedSteps.count > SharedRecipeLimits.maxSteps {
            throw RecipeImportError.invalidPayload
        }
        steps = decodedSteps
        // Optional like `steps`; a present partition must match the flat arrays exactly.
        components = try SharedRecipeComponent.validatedPartition(
            c.decodeIfPresent([SharedRecipeComponent].self, forKey: .components),
            ingredientCount: decodedIngredients.count, stepCount: decodedSteps?.count ?? 0
        )
        // A sub-recipe never carries sub-recipes of its own: the key is not even read below the first
        // level, so a hostile payload cannot nest the decode deeper than one.
        let isSubRecipe = decoder.codingPath.contains { $0.stringValue == CodingKeys.subRecipes.stringValue }
        let decodedSubRecipes = isSubRecipe ? nil : try c.decodeIfPresent([SharedRecipePayload].self, forKey: .subRecipes)
        subRecipes = decodedSubRecipes
        guard Self.subRecipeReferencesAreValid(ingredients: decodedIngredients, subRecipes: decodedSubRecipes,
                                               isSubRecipe: isSubRecipe) else {
            throw RecipeImportError.invalidPayload
        }
    }

    /// Whether the payload keeps the sub-recipe rules its decode enforces, for a payload put together in
    /// memory (the exchange packet carries its sub-recipes beside the recipe).
    public var subRecipeReferencesAreValid: Bool {
        Self.subRecipeReferencesAreValid(ingredients: ingredients, subRecipes: subRecipes, isSubRecipe: false)
    }

    /// The sub-recipe rules (``subRecipes``): at most ``SharedRecipeLimits/maxSubRecipes``, none
    /// empty, the top recipe's lines naming only listed ones, and each one's lines naming only those
    /// before it. A sub-recipe's own references are checked by the top-level decode, which knows its
    /// position.
    private static func subRecipeReferencesAreValid(
        ingredients: [SharedRecipeIngredient], subRecipes: [SharedRecipePayload]?, isSubRecipe: Bool
    ) -> Bool {
        if isSubRecipe { return ingredients.allSatisfy { ($0.subRecipeIndex ?? 0) >= 0 } }
        let subs = subRecipes ?? []
        guard subs.count <= SharedRecipeLimits.maxSubRecipes,
              ingredients.allSatisfy({ line in line.subRecipeIndex.map { (0..<subs.count).contains($0) } ?? true })
        else { return false }
        for (position, sub) in subs.enumerated() {
            guard !sub.ingredients.isEmpty, !sub.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  sub.ingredients.allSatisfy({ line in line.subRecipeIndex.map { (0..<position).contains($0) } ?? true })
            else { return false }
        }
        return true
    }

    /// Rejects an over-long free-text field rather than silently truncating it — a truncated recipe
    /// name or note is a quiet corruption of the sender's content.
    private static func bounded(_ value: String, limit: Int) throws -> String {
        guard value.count <= limit else { throw RecipeImportError.invalidPayload }
        return value
    }

    /// Wire JSON keys for a shared recipe payload.
    private enum CodingKeys: String, CodingKey {
        case format, version, name, servings, notes, ingredients, steps, components, subRecipes
    }
}

/// Hard bounds on a decoded ``SharedRecipePayload``.
///
/// The payload arrives as untrusted pasted text or a mesh envelope and every ingredient becomes a
/// synced catalog food on import, so these are the caps that keep an import bounded (R3).
public nonisolated enum SharedRecipeLimits {
    public static let maxIngredients = 100
    public static let maxSteps = 60
    public static let maxNameCharacters = 120
    public static let maxNotesCharacters = 2000
    public static let maxServings = 99
    /// Most sub-recipes one share carries (``SharedRecipePayload/subRecipes``): as many as a recipe can
    /// have parts, and each costs at most one more recipe's ingredients on import.
    public static let maxSubRecipes = RecipeComponentLimits.maxComponents
    public static let maxQuantity = 5000.0
    /// Largest per-ingredient macro, in grams. No real ingredient approaches this; the cap exists
    /// so peer-supplied `Int`s can never overflow a macro SUM in a view body (`Macros.calories`
    /// and the review sheet both add them with a trapping `+`).
    public static let maxMacroGrams = 10_000
    /// Longest per-ingredient name accepted from a wire payload.
    public static let maxIngredientNameCharacters = 200
    /// Longest per-ingredient unit string accepted from a wire payload.
    public static let maxUnitCharacters = 40
    /// Longest free-text ingredient LINE accepted on the saved (web-import) arm, which ships whole
    /// lines rather than structured ingredients.
    public static let maxIngredientLineCharacters = 300
    /// Longest saved-recipe summary accepted from a wire payload.
    public static let maxSummaryCharacters = 4_000
    /// Longest source URL accepted from a wire payload (the conventional practical URL ceiling).
    public static let maxSourceURLCharacters = 2_048
    /// Longest cooking-step text accepted from a wire payload; mirrors `RecipeLimits.maxStepTextLength`.
    public static let maxStepTextCharacters = 2_000
    /// Step cap for the SAVED (web-imported) arm. Deliberately 200, not ``maxSteps`` (60): the web
    /// importer keeps up to `RecipeWebImporter.maxImportedSteps` = 200 steps, so a 60-step cap here
    /// would REJECT a recipe this very app legitimately imported and then shared.
    public static let maxSavedSteps = 200
    /// Largest plausible micronutrient amount for one food or meal, in the field's own unit (mg for
    /// minerals, g for macronutrient-adjacent fields, mcg for vitamins). Generous by two orders of
    /// magnitude for every field; the cap exists so a peer- or page-supplied `Double` can never
    /// reach a trapping `Int(_:)` in a view body.
    public static let maxMicronutrientAmount = 100_000.0
}

/// One wire recipe ingredient: name, quantity/unit, and flat macro grams.
///
/// Carries snapshot macros (not a food id) because the receiver has no matching catalog row —
/// import re-binds or creates foods locally.
///
/// `preciseMacros` (2026-09-29) carries an ingredient's fractional grams ("3.4 g protein") as an
/// OPTIONAL key on version 1, the same additive rule as `steps` and `components`: sent only when the
/// source food carries a fraction, so every whole-gram ingredient's bytes are unchanged, and an older
/// reader ignores it and reads the whole-gram `protein`/`carbs`/`fat`, which always equal its
/// rounding at tenths of a gram (``preciseMacrosAgreeWithWholeGrams`` is enforced at decode). A
/// sender writes it already at tenths (``FoodItem/scaledPreciseMacros(by:)``). The hash-covered
/// exchange packet cannot carry it (an older reader would re-hash without it and call the file
/// corrupt), so that packet strips it — see ``SharedRecipePayload/droppingPreciseMacros()``.
///
/// `alcohol` (2026-11-30) carries the line's whole grams of alcohol as one more OPTIONAL key on
/// version 1, so the friend's copy of a recipe made with wine counts the calories the sender's does
/// (``Macros/alcohol``, 7 kcal per gram). It is sent only when the line has some, so every line
/// without alcohol encodes byte for byte as before; an older reader ignores it and counts the three
/// grams it always did. The hash-covered exchange packet carries it under a version of its own
/// (`RecipeExchangePacket.alcoholFormatVersion`), never under the two older ones. It is a number
/// for the calorie sum only: no screen shows it.
///
/// `fiber` (2026-12-19) carries the line's whole grams of fibre counted at 2 kcal (``Macros/fiber``) under
/// the same additive rule, so the friend's copy shows the sender's calories. The hash-covered exchange
/// packet strips it (``SharedRecipePayload/droppingFiber()``): an older reader would re-hash without it,
/// and a version of its own would turn nearly every recipe away from those readers.
public nonisolated struct SharedRecipeIngredient: Codable, Equatable, Sendable {
    public var name: String
    public var quantity: Double
    public var unit: String
    public var protein: Int
    public var carbs: Int
    public var fat: Int
    /// The exact grams behind the three whole-gram fields, when they carry a fraction; else `nil`.
    public var preciseMacros: PreciseMacros?
    /// For a line that uses another saved recipe: that recipe's position in the payload's
    /// ``SharedRecipePayload/subRecipes``, else `nil`. The line's own `quantity` is then servings of it,
    /// and its macros are what those servings hold, so an older reader (which ignores this optional
    /// key) totals it as an ordinary ingredient (recipes as building blocks, pick P09a).
    public var subRecipeIndex: Int?
    /// Whole grams of alcohol in this line's amount, or `nil` when it has none. Never 0 from the
    /// initializer or from decoded bytes: "no alcohol" has one spelling, an absent key, which is what
    /// keeps a recipe without alcohol byte-identical to earlier builds and gives the hash-covered
    /// packet one valid encoding per recipe.
    public var alcohol: Int?
    /// Whole grams of fibre inside this line's ``carbs``, or `nil` when none is known. Never 0, as ``alcohol``.
    public var fiber: Int?

    /// `alcohol` and `fiber` are kept only above zero; anything else is stored as `nil` (no key).
    public init(name: String, quantity: Double, unit: String, protein: Int, carbs: Int, fat: Int,
                preciseMacros: PreciseMacros? = nil, subRecipeIndex: Int? = nil, alcohol: Int? = nil, fiber: Int? = nil) {
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.preciseMacros = preciseMacros
        self.subRecipeIndex = subRecipeIndex
        self.alcohol = (alcohol ?? 0) > 0 ? alcohol : nil
        self.fiber = (fiber ?? 0) > 0 ? fiber : nil
    }

    /// Reads exactly what the synthesized decode read (six required keys, `preciseMacros` and
    /// `subRecipeIndex` when present), plus `alcohol` and `fiber` when present. A stated 0 becomes `nil`, so a
    /// line without alcohol is the same value however a sender spelled it. A negative or absurd
    /// figure is kept as read: ``SharedRecipePayload``'s decode and the exchange validator refuse it
    /// with the other grams, rather than this type quietly repairing a hostile payload.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        quantity = try container.decode(Double.self, forKey: .quantity)
        unit = try container.decode(String.self, forKey: .unit)
        protein = try container.decode(Int.self, forKey: .protein)
        carbs = try container.decode(Int.self, forKey: .carbs)
        fat = try container.decode(Int.self, forKey: .fat)
        preciseMacros = try container.decodeIfPresent(PreciseMacros.self, forKey: .preciseMacros)
        subRecipeIndex = try container.decodeIfPresent(Int.self, forKey: .subRecipeIndex)
        let statedAlcohol = try container.decodeIfPresent(Int.self, forKey: .alcohol)
        alcohol = statedAlcohol == 0 ? nil : statedAlcohol
        let statedFiber = try container.decodeIfPresent(Int.self, forKey: .fiber)
        fiber = statedFiber == 0 ? nil : statedFiber
    }

    /// True when `preciseMacros` is absent, or valid and — at the tenths of a gram an importing
    /// ``FoodItem`` stores it at — rounding to exactly the whole-gram fields, so an older reader
    /// (which sees only the whole grams) and a newer one count the same recipe.
    public var preciseMacrosAgreeWithWholeGrams: Bool {
        guard let preciseMacros else { return true }
        return preciseMacros.isValid
            && preciseMacros.roundedToTenths.rounded.hasSameGrams(as: Macros(protein: protein, carbs: carbs, fat: fat))
    }

    /// Wire JSON keys. Frozen tokens: every build reads the first six, `preciseMacros` is read by
    /// every build that understands decimal grams, and `alcohol` and `fiber` by every build that counts them.
    private enum CodingKeys: String, CodingKey {
        case name, quantity, unit, protein, carbs, fat, preciseMacros, subRecipeIndex, alcohol, fiber
    }
}

extension SharedRecipePayload {
    /// True when any ingredient carries fractional grams.
    public var carriesPreciseMacros: Bool {
        ingredients.contains { $0.preciseMacros != nil }
    }

    /// True when any line, here or in a sub-recipe sent along, carries grams of alcohol. The
    /// hash-covered exchange packet picks its version by this: a recipe with alcohol travels under a
    /// version of its own, and every other recipe exactly as it always has.
    public var carriesAlcohol: Bool {
        ingredients.contains { ($0.alcohol ?? 0) > 0 } || (subRecipes ?? []).contains { $0.carriesAlcohol }
    }

    /// This payload with every line's alcohol removed, in its sub-recipes too: the recipe as a build
    /// that predates the key reads it, three grams a line. Nothing sends this form; it is what a test
    /// (or a future route that must stay readable under an older hash) compares against. For a
    /// recipe without alcohol it is the identity.
    public func droppingAlcohol() -> SharedRecipePayload {
        var copy = self
        copy.ingredients = ingredients.map { line in
            var plain = line
            plain.alcohol = nil
            return plain
        }
        copy.subRecipes = subRecipes?.map { $0.droppingAlcohol() }
        return copy
    }

    /// This payload with every line's fibre removed, in its sub-recipes too: the form the hash-covered
    /// exchange packet carries, whose readers re-hash exactly the keys they know. The friend's copy then
    /// counts all its carbohydrate at 4 kcal, as it did before ``Macros/fiber``.
    public func droppingFiber() -> SharedRecipePayload {
        var copy = self
        copy.ingredients = ingredients.map { line in
            var plain = line
            plain.fiber = nil
            return plain
        }
        copy.subRecipes = subRecipes?.map { $0.droppingFiber() }
        return copy
    }

    /// True when the payload carries sub-recipes or a line naming one.
    public var carriesSubRecipes: Bool {
        subRecipes != nil || ingredients.contains { $0.subRecipeIndex != nil }
    }

    /// This payload with its sub-recipes and every line's reference to one removed: the form the
    /// hash-covered exchange packet carries (its older readers re-hash exactly the keys they know). Each
    /// such line stays an ordinary ingredient with its macros, and the sub-recipes' steps stay in the
    /// labelled leading parts, so the recipe is whole on its own, with its sub-recipes as fixed ingredients.
    public func droppingSubRecipes() -> SharedRecipePayload {
        var copy = self
        copy.subRecipes = nil
        copy.ingredients = ingredients.map { line in
            var plain = line
            plain.subRecipeIndex = nil
            return plain
        }
        return copy
    }

    /// This payload with every ingredient's `preciseMacros` removed: the form the hash-covered
    /// exchange packet carries, whose older readers re-hash exactly the keys they know. The
    /// whole-gram fields already hold the rounding, so the recipe is otherwise unchanged.
    public func droppingPreciseMacros() -> SharedRecipePayload {
        var copy = self
        copy.ingredients = ingredients.map { ingredient in
            var wholeGrams = ingredient
            wholeGrams.preciseMacros = nil
            return wholeGrams
        }
        return copy
    }
}

/// Why pasted/shared recipe text failed to import, with user-facing copy.
///
/// `message` is the friendly sentence surfaced directly in the import sheet, resolved against this
/// module's catalog (it was bare English until 2026-09-30). Since that date the text Fernlet shares
/// ("Share as text") carries no recipe data, so `missingPayload` is what a person meets when they
/// paste one; its copy says that text is for reading and names the routes that do import.
public nonisolated enum RecipeImportError: Error, Equatable {
    case missingPayload
    case invalidPayload
    case unsupportedFormat
    case emptyRecipe

    public var message: String {
        switch self {
        case .missingPayload:
            String(localized: "recipeImport.error.missingPayload",
                   defaultValue: "I could not find Fernlet recipe data in that text. Recipes shared as text are for reading. To save one, have it sent with Send in Messages or shared nearby, or copy its Source link and tap Paste URL.",
                   bundle: .module,
                   comment: "Shown on the Import recipe screen when the pasted text holds no Fernlet recipe data, which is always the case for a recipe another Fernlet shared as readable text. 'Send in Messages' and 'Paste URL' are the exact labels of Fernlet buttons; 'Source' is the label of the web link line in shared recipe text. 'Fernlet' is the product name and must not be translated.")
        case .invalidPayload:
            String(localized: "recipeImport.error.invalidPayload",
                   defaultValue: "That recipe data is a little tangled. Paste the full shared recipe and try again.",
                   bundle: .module, comment: "Import recipe screen: the pasted Fernlet recipe data is damaged or cut off.")
        case .unsupportedFormat:
            String(localized: "recipeImport.error.unsupportedFormat",
                   defaultValue: "That recipe came from a format this Fernlet does not know yet.",
                   bundle: .module, comment: "Import recipe screen: the recipe data came from a newer Fernlet format. 'Fernlet' is the product name.")
        case .emptyRecipe:
            String(localized: "recipeImport.error.emptyRecipe",
                   defaultValue: "That recipe needs a name and at least one ingredient.",
                   bundle: .module, comment: "Import recipe screen: the pasted recipe has no name or no ingredients.")
        }
    }
}

/// The recipe editor's working form state for one ingredient row.
///
/// Either binds an existing catalog food (`selectedFoodItemId`) or describes a new custom one
/// (name + macros + optional scanned micros/barcode) that ``CustomIngredientUpsert`` resolves on
/// save. Never persisted — the saved artifacts are the ``FoodItem`` and ``RecipeIngredient``.
///
/// The typed grams are `Double` so a person can enter "3.4 g" (``MacroGramEntry`` parses them).
/// ``preciseMacros`` is that value at tenths of a gram (the precision it is typed, stored and shown
/// at); ``macros`` is its whole-gram rounding, the form every total and every stored meal uses. The
/// saved ``FoodItem`` keeps the fraction in ``FoodItem/preciseMacros``.
///
/// A bound row's amount is either `quantity` `unit`, or — when ``portion`` holds a named choice from
/// the per-food picker (ingredient-search round, F4b: "medium (118 g)", "cup, sliced (150 g)", a USDA
/// typical size) or an imported line's agreed weight ("head (36 g)") — `quantity` of that portion, which ``recipeLine(for:)`` turns into its grams.
public nonisolated struct ManualRecipeIngredientInput: Identifiable, Equatable {

    public init(id: UUID = UUID(), name: String = "", selectedFoodItemId: UUID? = nil, quantity: Double = 1, unit: String = "serving", protein: Double = 0, carbs: Double = 0, fat: Double = 0, scannedMicronutrients: Micronutrients? = nil, barcode: String? = nil, portion: RecipePortionOption? = nil, alcohol: Double = 0, fiber: Double = 0, servingDescription: String? = nil) {
        self.id = id
        self.name = name
        self.selectedFoodItemId = selectedFoodItemId
        self.quantity = quantity
        self.unit = unit
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.alcohol = alcohol
        self.fiber = fiber
        self.scannedMicronutrients = scannedMicronutrients
        self.barcode = barcode
        self.portion = portion
        self.servingDescription = servingDescription
    }
    public var id = UUID()
    public var name: String = ""
    public var selectedFoodItemId: UUID?
    public var quantity: Double = 1
    public var unit: String = "serving"
    public var protein: Double = 0
    public var carbs: Double = 0
    public var fat: Double = 0
    /// Grams of alcohol in the row's amount, beside the three typed grams, so a drink keeps its
    /// calories once its line is no longer bound to the catalog food.
    ///
    /// The grams are never shown and never typed (alcohol is not a line of its own anywhere,
    /// ``Macros/alcohol``). Three things give a row any: the "Manual" escape on a catalog drink
    /// (``seedManualGrams(_:)``), a saved custom food reopening with the alcohol it was saved with,
    /// and the strength the person types as a percent (`AlcoholStrength`, owner 2026-11-30). It
    /// rides into ``preciseMacros`` and ``macros``, which is how ``CustomIngredientUpsert`` stores it
    /// on the food the row mints. Without it 750 g of red wine turned to "Manual" fell from 673 kcal
    /// to the 92 its carbohydrate alone counts, and every re-save of the recipe lost it again.
    ///
    /// Read only while the row is unbound: a row bound to a catalog food counts that food's own
    /// alcohol and carries 0 here. A row that carries any says so ("Alcohol counted", with a way to
    /// remove it), so it stays with the row when the row is renamed.
    public var alcohol: Double = 0
    /// Grams of fibre inside the row's typed carbohydrate (``Macros/fiber``), for the calories alone: a
    /// catalog food turned to "Manual", or a saved custom food reopened, keeps the calories it showed.
    /// Like ``alcohol`` it is never shown and is read only while the row is unbound. A scanned label's own
    /// fibre (``scannedMicronutrients``) goes before it.
    public var fiber: Double = 0
    public var scannedMicronutrients: Micronutrients?
    /// Product barcode to remember on the created/updated user food item (barcode-scan flow), so
    /// the next scan of the same code resolves instantly. Normalized at upsert time.
    public var barcode: String?
    /// The scanned label's own serving line ("1 bar (40 g)"), kept on the food the scan saves so its
    /// amount can be chosen in grams later (owner, 2026-12-03). Until then it was shown and dropped.
    public var servingDescription: String?
    /// The named portion the amount is counted in (F4b) — one of the bound food's USDA portions, a
    /// USDA typical size, an agreed weight (``RecipeAgreedSize``) or the person's own grams for one — or nil when `unit` is
    /// the amount's unit.
    /// Read only while the row is bound to a catalog food; never persisted itself (the saved line is
    /// its grams, ``recipeLine(for:)``).
    public var portion: RecipePortionOption?
    /// The normalized search this row's food was picked for, when that pick should teach search
    /// (ingredient-search round, F9b): the person typed the words out and chose the food from below
    /// the top of the list. The app's recipe save remembers it with ``selectedFoodItemId`` as a recipe
    /// pick, so the next recipe search for the same words puts that food first; a row the person
    /// cancels out of, unbinds or removes teaches nothing. A frozen token (the memory's key, matched
    /// against English typed text), never shown and never saved on the recipe; nil for a row bound any
    /// other way — the list's first row, a barcode, a loaded, pasted or imported recipe, a custom food.
    /// Not an init parameter: only the editor's pick sets it.
    public var pickedForSearch: String?

    /// The default amount the last food pick put in the row, or nil when the amount is the recipe's or the
    /// person's: the next pick replaces an untouched default and keeps a written amount
    /// (``pick(_:recipe:)``, the only one that sets it). Never saved.
    public internal(set) var pickedDefault: DefaultAmount?

    /// The saved line this row stands for, when nothing on this device answers to what it points at: a recipe of a household
    /// the device is not in, or a food that has not arrived (household step 2d). It has no numbers to show and none to change.
    public var keptLine: RecipeIngredient?

    /// ``keptLine`` as a save writes it, with the row's amount: as long as the person put nothing else in the row. Picking a
    /// food, typing numbers or another name makes it an ordinary row.
    public var keptLineToSave: RecipeIngredient? {
        guard var line = keptLine, selectedFoodItemId == nil, trimmedName == (line.householdRecipeName ?? ""),
              protein == 0, carbs == 0, fat == 0, alcohol == 0, scannedMicronutrients == nil, barcode == nil else { return nil }
        line.quantity = max(quantity, 0.01)
        if !unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { line.unit = unit }
        return line
    }

    /// The typed grams, whole-gram rounded (``PreciseMacros/rounded``).
    public var macros: Macros {
        preciseMacros.rounded
    }

    /// The typed grams at the tenths of a gram they are entered and stored at (sanitized: never
    /// negative or non-finite), carrying the row's hidden ``alcohol`` and its fibre: the scanned label's,
    /// else the hidden ``fiber``, as the food the row saves will count it.
    public var preciseMacros: PreciseMacros {
        PreciseMacros(protein: protein, carbs: carbs, fat: fat, alcohol: alcohol,
                      fiber: scannedMicronutrients?.fiber ?? fiber).roundedToTenths
    }

    /// Seeds the row's editable grams with `grams` as given (a food's EXACT grams, or the amount a
    /// bound line showed, at tenths), so a 3.4 g custom food never becomes 3 on its way back into an
    /// editable row — and takes the alcohol and fibre riding with them as the row's hidden ``alcohol`` and
    /// ``fiber``, so a food turned to "Manual" keeps its calories. Seeding zeros (an amount the food could
    /// not weigh) seeds neither.
    public mutating func seedManualGrams(_ grams: PreciseMacros) {
        protein = grams.protein
        carbs = grams.carbs
        fat = grams.fat
        alcohol = grams.alcohol
        fiber = grams.fiber
    }

    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Returns entered manual macros, or catalog macros only when the selected food has one
    /// source-backed conversion. `nil` is an explicit unavailable state, never zero nutrition.
    public func resolvedMacros(foodItems: [FoodItem]) -> Macros? {
        guard selectedFoodItemId != nil else { return macros }
        guard let selectedFoodItem = selectedFoodItem(in: foodItems) else { return nil }
        let ingredient = recipeLine(for: selectedFoodItem)
        return ingredient.servingConversion(using: selectedFoodItem)?.scaledMacros(for: selectedFoodItem)
    }

    /// The recipe line this row stands for on `foodItem`, before the save rule
    /// (``RecipeIngredient/savingHouseholdAsGrams(using:)``): `quantity` of a named ``portion`` is its
    /// grams, with the portion beside them as the line's ``RecipeIngredient/householdMeasure``
    /// ("2 × medium (118 g)" is `236 g`, "medium"); anything else is `quantity` `unit`. The portion is
    /// read only when this row is bound to `foodItem` — an unbound (custom) row's amount is its own
    /// serving.
    public func recipeLine(for foodItem: FoodItem) -> RecipeIngredient {
        let typed = RecipeIngredient(foodItemId: foodItem.id, quantity: quantity, unit: unit)
        guard selectedFoodItemId == foodItem.id, let measure = portion?.householdMeasure,
              quantity.isFinite, quantity > 0 else { return typed }
        let grams = quantity * measure.gramsPerUnit
        guard grams.isFinite, grams > 0 else { return typed }
        return RecipeIngredient(foodItemId: foodItem.id, quantity: grams, unit: RecipeUnit.gram.rawValue,
                                householdMeasure: measure)
    }

    /// The row with its named ``portion`` folded into its amount: `quantity` of a portion that states
    /// its grams becomes those grams, in "g" — for every path that stops reading the portion (the
    /// Manual escape, unbinding, a save whose bound food is gone). Fix round 1 (finding s2-C-F4B-C2):
    /// those paths cleared the portion and left its COUNT under the unit "g", so "2 fruit (272 g)" of an
    /// avocado became "2 g" — and a custom food minted from it a 2 g serving carrying 100 g of
    /// nutrition. A row without a portion (or whose portion states no grams) keeps its amount.
    public func droppingPortion() -> ManualRecipeIngredientInput {
        var row = self
        row.portion = nil
        guard let measure = portion?.householdMeasure, quantity.isFinite, quantity > 0 else { return row }
        let grams = quantity * measure.gramsPerUnit
        guard grams.isFinite, grams > 0 else { return row }
        row.quantity = grams
        row.unit = RecipeUnit.gram.rawValue
        return row
    }

    /// ``resolvedMacros(foodItems:)`` before rounding, for the editor's ingredient-level displays.
    ///
    /// Decimals appear only where they were entered: an unbound row returns its typed grams, a food
    /// carrying ``FoodItem/preciseMacros`` returns its scaled grams at tenths of a gram
    /// (``FoodItem/scaledPreciseMacros(by:)``, what the row displays), and any other catalog food
    /// returns its whole-gram scaled macros, so its display is unchanged. The ``PreciseMacros/rounded``
    /// value always equals ``resolvedMacros(foodItems:)``.
    public func resolvedPreciseMacros(foodItems: [FoodItem]) -> PreciseMacros? {
        guard selectedFoodItemId != nil else { return preciseMacros }
        guard let selectedFoodItem = selectedFoodItem(in: foodItems) else { return nil }
        let ingredient = recipeLine(for: selectedFoodItem)
        guard let conversion = ingredient.servingConversion(using: selectedFoodItem) else { return nil }
        guard selectedFoodItem.hasFractionalMacros else {
            return PreciseMacros(conversion.scaledMacros(for: selectedFoodItem))
        }
        return conversion.scaledPreciseMacros(for: selectedFoodItem)
    }

    /// A hand-authored row is always valid; a catalog-bound row must retain a safe conversion.
    public func hasResolvedMacros(foodItems: [FoodItem]) -> Bool {
        resolvedMacros(foodItems: foodItems) != nil
    }

    public func selectedFoodItem(in foodItems: [FoodItem]) -> FoodItem? {
        guard let selectedFoodItemId else { return nil }
        return foodItems.first { $0.id == selectedFoodItemId }
    }
}

extension Macros {
    public func scaled(by scale: Double) -> Macros {
        // R5: `scale` is user-driven (a typed recipe/meal quantity divided by a serving size), and
        // `Int(_: Double)` TRAPS on a non-finite or out-of-range value — `max(NaN, 0)` is NaN, so
        // the old floor did not exclude it. Reject a nonsense scale and clamp every product.
        guard scale.isFinite else { return self }
        let safeScale = max(scale, 0)
        return Macros(
            protein: Macros.clampedInt(Double(protein) * safeScale),
            carbs: Macros.clampedInt(Double(carbs) * safeScale),
            fat: Macros.clampedInt(Double(fat) * safeScale),
            alcohol: Macros.clampedInt(Double(alcohol) * safeScale),
            fiber: Macros.clampedInt(Double(fiber) * safeScale)
        )
    }

    /// No grams of anything.
    public static let zero = Macros(protein: 0, carbs: 0, fat: 0)

    /// The field-by-field sum of these grams and `other`'s, ``alcohol`` and ``fiber`` included, clamped like
    /// ``scaled(by:)`` so a sum of stored values can never trap.
    public func adding(_ other: Macros) -> Macros {
        Macros(
            protein: Macros.clampedInt(Double(protein) + Double(other.protein)),
            carbs: Macros.clampedInt(Double(carbs) + Double(other.carbs)),
            fat: Macros.clampedInt(Double(fat) + Double(other.fat)),
            alcohol: Macros.clampedInt(Double(alcohol) + Double(other.alcohol)),
            fiber: Macros.clampedInt(Double(fiber) + Double(other.fiber))
        )
    }

    /// One serving's share of a whole batch: every field, ``alcohol`` and ``fiber`` included, divided by `servings`
    /// and rounded to the whole gram. Fewer than one serving counts as one.
    public func dividedPerServing(by servings: Double) -> Macros {
        guard servings.isFinite else { return self }
        let divisor = max(servings, 1)
        // A true division, as every per-serving figure has always been computed (multiplying by a
        // reciprocal can land the other side of a half).
        return Macros(
            protein: Macros.clampedInt(Double(protein) / divisor),
            carbs: Macros.clampedInt(Double(carbs) / divisor),
            fat: Macros.clampedInt(Double(fat) / divisor),
            alcohol: Macros.clampedInt(Double(alcohol) / divisor),
            fiber: Macros.clampedInt(Double(fiber) / divisor)
        )
    }

    /// These macros with the three gram fields replaced and ``alcohol`` and ``fiber`` kept: what an editor
    /// that shows protein, carbohydrate and fat writes back, so retyping a wine's carbs never drops the
    /// calories its alcohol carries. Carbohydrate typed below the fibre holds that much fibre at most.
    public func replacingGrams(protein: Int, carbs: Int, fat: Int) -> Macros {
        Macros(protein: protein, carbs: carbs, fat: fat, alcohol: alcohol, fiber: fiber)
    }

    /// True when the three gram fields equal `other`'s, whatever either carries as ``alcohol`` or ``fiber``: the
    /// comparison an editor that shows only those three makes to tell whether its fields were changed.
    public func hasSameGrams(as other: Macros) -> Bool {
        protein == other.protein && carbs == other.carbs && fat == other.fat
    }

    /// A total-conversion from `Double` to `Int`: non-finite becomes 0 and the magnitude is clamped
    /// well inside `Int`'s range, so no macro arithmetic can trap.
    public static func clampedInt(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(min(max(value, 0), Double(Int32.max)).rounded())
    }
}

extension FoodItem {
    /// The unit a tap in the recipe editor (and a bare-count quick log) binds, with
    /// ``defaultRecipeQuantity(for:)`` of it.
    ///
    /// INVARIANT (ingredient-search round, F1(c)): the answer's default amount CONVERTS. The unit the
    /// food's data suggests (`preferredRecipeUnitCandidate`) is returned only when
    /// ``tapDefaultConverts(_:)`` holds for it; otherwise grams, and — for a serving the converter
    /// cannot weigh (IU, a survey "sandwich") — "1 serving". A tap used to land on an amount the editor
    /// then refused with Save disabled: 1,030 "oil" rows served by mass with no portions defaulted
    /// to "1 cup", which nothing can convert. Only a row where nothing converts at all (a serving past
    /// the conversion bound) falls through to `.gram` unconverted.
    public var preferredRecipeUnit: RecipeUnit {
        let candidates: [RecipeUnit] = [preferredRecipeUnitCandidate, .gram, .serving]
        return candidates.first(where: tapDefaultConverts) ?? .gram
    }

    /// Whether ``defaultRecipeQuantity(for:)`` of `unit` resolves to nutrition for this food — the
    /// test every tap default must pass (F1(c)).
    public func tapDefaultConverts(_ unit: RecipeUnit) -> Bool {
        let amount = defaultRecipeQuantity(for: unit)
        guard amount.isFinite, amount > 0 else { return false }
        return RecipeIngredient(foodItemId: id, quantity: amount, unit: unit.rawValue).servingConversion(using: self) != nil
    }

    /// Most grams one item a meal log GUESSED may weigh and still commit without review
    /// (``guessedUnitIsOneServing(_:)``): a banana (118 g), an onion (110 g), a cucumber (301 g) or a
    /// Florida avocado (304 g) is one serving; a pineapple's "fruit" (905 g), a coconut's "medium"
    /// (397 g) or a casaba melon (1,640 g) is not.
    public static let guessedItemMaxGrams: Double = 350

    /// How energy-dense a food must be before a guessed amount of it is a spoonful, not a cup or 100 g:
    /// butter is 717 kcal per 100 g, peanut butter 590, cream cheese 350, honey 304; cooked dishes,
    /// meats, breads and fruit sit under it.
    public static let denseCaloriesPer100Grams = 300.0

    /// Most calories one guessed item may carry and still commit without review — a stick of butter
    /// (113 g, 828 kcal) is not one serving.
    public static let guessedItemMaxCalories = 500

    /// Whether a meal log that GUESSED `unit` for this food — its text named the food and no measure
    /// ("banana", "honey", "3 bananas") — may commit ``defaultRecipeQuantity(for:)`` of it per count
    /// without review (fix round 1 of the ingredient-search round, findings u2-C-U2-1 and u2-L-M3).
    ///
    /// The round taught the CONVERTER what a cup of honey weighs (F1(b)) and what one banana is (F4a);
    /// it did not teach the quick log how much honey someone ate. Before it, a guessed "1 cup" of a
    /// food stating a cup and a spoon failed to convert, so the log paused for review; after it the
    /// same guess converted and auto-committed — a cup of salt, a cup of honey (1,112 kcal), a whole
    /// pineapple. A guessed amount is one serving only when it is:
    /// - a VOLUME through a source portion, on a food stating exactly one volume measure (cooked
    ///   rice's cup) — the reading every earlier build committed on. A cup and a spoon (honey, oil,
    ///   salt, sugar, vinegar) say the food is measured both ways, and which one was eaten is not in
    ///   the data;
    /// - `each` read from a named count (F4a): one item within ``guessedItemMaxGrams`` and
    ///   ``guessedItemMaxCalories``. A portion stated exactly `each` (a sandwich, a label serving) is
    ///   the food's own one and always is;
    /// - a guessed WEIGHT (the 100 g a food with no stated measure falls back to) of a food under
    ///   ``denseCaloriesPer100Grams``. Nobody eats 100 g of coconut oil (895 kcal), pecans, sugar or
    ///   black pepper by default, and each auto-committed once its plain row could (food search
    ///   review 2026-11-29, F8);
    /// - anything else — a serving, a physical conversion: the food's own serving, as before.
    /// A unit that does not convert is not this question's (the meal builder refuses it): true.
    public func guessedUnitIsOneServing(_ unit: RecipeUnit) -> Bool {
        let one = RecipeIngredient(foodItemId: id, quantity: defaultRecipeQuantity(for: unit), unit: unit.rawValue)
        if unit.dimension == .mass, let weighed = one.servingConversion(using: self), let grams = weighed.grams, grams > 0,
           Double(weighed.scaledMacros(for: self).calories) / grams * 100 >= Self.denseCaloriesPer100Grams {
            return false
        }
        guard let conversion = one.servingConversion(using: self), conversion.provenance == .sourcePortion,
              let portion = conversion.sourcePortion else { return true }
        // A guessed cup or spoon is one serving only within the calorie cap a guessed item has (food
        // search review 2026-11-29, F8): a cup of chocolate chips is 1,224 kcal and a cup of butter
        // 1,628, and each auto-committed because its row states a single volume measure.
        if unit.isVolume {
            return uniquePortion(in: .volume) != nil
                && conversion.scaledMacros(for: self).calories <= Self.guessedItemMaxCalories
        }
        // One drink is weighed by its calories alone: a can of beer is 360 g, mostly water.
        if unit == .each, portion == oneDrinkPortion {
            return conversion.scaledMacros(for: self).calories <= Self.guessedItemMaxCalories
        }
        guard unit == .each, portion.exactRecipeUnit != .each else { return true }
        return (conversion.grams ?? .infinity) <= Self.guessedItemMaxGrams
            && conversion.scaledMacros(for: self).calories <= Self.guessedItemMaxCalories
    }

    /// The unit the food's data suggests for a tap, before the F1(c) conversion check: grams for a
    /// flour; "each" when the food's portions say what one is (F4a — a banana taps to one medium
    /// banana, garlic to one clove, an egg to one egg, ahead of any cup); a cup when the food states
    /// exactly one portion spelled exactly "cup" (a qualified "cup, chopped" does not move a tap
    /// default); a spoon or cup for an oil with no portions; else the serving's own unit. "Oil"
    /// matches as a WORD ("oil" or "oils"), not a substring — "Chicken, boiled" is not an oil.
    private var preferredRecipeUnitCandidate: RecipeUnit {
        let nameText = FoodItemSearch.normalized(name)
        if nameText.contains("flour") {
            return .gram
        }
        // A drink's one-drink portion does not make "each" the tap default: wine and beer in a
        // recipe are still measured, so the editor keeps the default it had.
        if countPortion(for: .each, readingADrink: false) != nil {
            return .each
        }
        if exactPortion(matching: .cup) != nil {
            return .cup
        }
        let nameWords = nameText.split(separator: " ")
        if (nameWords.contains("oil") || nameWords.contains("oils")) && portions.isEmpty {
            return RecipeUnit.normalized(servingUnit) == .milliliter ? .tablespoon : .cup
        }
        if servingUnit.caseInsensitiveCompare(RecipeUnit.gram.rawValue) == .orderedSame {
            return .gram
        }
        if RecipeUnit.normalized(servingUnit) == .milliliter {
            return .milliliter
        }
        return RecipeUnit.normalized(servingUnit) ?? .serving
    }

    /// The amount a tap (or a bare-count quick log) binds in `unit`: the serving itself when `unit` IS
    /// the serving's unit, otherwise one of `unit`. A volume unit used to take the serving's size in
    /// whatever volume unit the serving had, so an oil served as 15 ml tapped to "15 tbsp" (221 ml) —
    /// and to "100 tbsp" once the ingredient-search round's F2 put branded rows on a 100 ml basis.
    public func defaultRecipeQuantity(for unit: RecipeUnit) -> Double {
        switch unit {
        case .milligram, .gram, .kilogram:
            servingUnit.caseInsensitiveCompare(RecipeUnit.gram.rawValue) == .orderedSame ? servingSize : 1
        case .milliliter, .fluidOunce, .liter, .cup, .tablespoon, .teaspoon, .glass:
            RecipeUnit.normalized(servingUnit) == unit ? servingSize : 1
        case .ounce, .pound, .slice, .piece, .each, .serving:
            1
        }
    }

    /// Returns grams only when a mass conversion is physical or a unique source portion supplies
    /// gram evidence. In particular, milliliters/cups/spoons never silently become grams.
    public func gramsEquivalent(quantity: Double, unit: String) -> Double? {
        RecipeServingConversion.grams(quantity: quantity, unit: unit, foodItem: self)
    }

    /// Exactly one portion the tolerant reader reads as `unit` (``FoodPortion/recipeUnit``), or nil.
    ///
    /// Among several, the one USDA states as "not further specified" is its own default and answers
    /// (food search review 2026-11-29, F2): pizza states "piece, NFS" (119 g) beside "piece, small
    /// pizza", "piece, medium pizza" and two more, and a piece of pizza refused as ambiguous.
    fileprivate func uniquePortion(matching unit: RecipeUnit) -> FoodPortion? {
        let matches = portions.filter { $0.recipeUnit == unit && $0.hasValidGramMeasure }
        if matches.count == 1 { return matches[0] }
        let unspecified = matches.filter(\.isStatedUnspecified)
        return unspecified.count == 1 ? unspecified[0] : nil
    }

    /// Exactly one portion stating `unit` exactly (``FoodPortion/exactRecipeUnit``), or nil.
    fileprivate func exactPortion(matching unit: RecipeUnit) -> FoodPortion? {
        let matches = portions.filter { $0.exactRecipeUnit == unit && $0.hasValidGramMeasure }
        return matches.count == 1 ? matches[0] : nil
    }

    /// The one portion in `dimension` stated exactly — the MASS provenance a conversion reports (a
    /// mass amount itself is physical and never needs it), read exactly so it stays what it was.
    fileprivate func uniquePortion(in dimension: RecipeUnit.Dimension) -> FoodPortion? {
        let matches = portions.filter {
            guard let unit = $0.exactRecipeUnit else { return false }
            return unit.dimension == dimension && $0.hasValidGramMeasure
        }
        return matches.count == 1 ? matches[0] : nil
    }

    /// The portion a COUNT amount converts through (ingredient-search round, F4a). A portion stated
    /// exactly in the unit answers first and strictly — exactly one, so two identical "slice"
    /// portions stay ambiguous. With none, "each" is what the food's own named counts say one is
    /// (``FoodPortionReader/eachPortion(in:)``: one medium banana, one clove of garlic, one egg), else
    /// the single portion read as an item ("item 7.6 oz"), and "slice" or "piece" takes the single
    /// portion the tolerant reader reads as it ("slice, thin").
    ///
    /// Last, "each" of an alcoholic drink is one drink as its source states it (``oneDrinkPortion``),
    /// so "2 beers" is two cans. `readingADrink` is false only for the recipe editor's tap default.
    fileprivate func countPortion(for unit: RecipeUnit, readingADrink: Bool = true) -> FoodPortion? {
        guard unit.isCount else { return nil }
        let stated = portions.filter { $0.exactRecipeUnit == unit && $0.hasValidGramMeasure }
        guard stated.isEmpty else { return stated.count == 1 ? stated[0] : nil }
        // "each" with no named count falls back to the one portion read as an item: McDonald's Big Mac
        // states "item 7.6 oz" (219 g), which is one of it (food search review 2026-11-29, F8; a guessed
        // Big Mac was 100 g).
        guard unit == .each else { return uniquePortion(matching: unit) }
        return FoodPortionReader.eachPortion(in: portions) ?? uniquePortion(matching: unit)
            ?? (readingADrink ? oneDrinkPortion : nil)
    }

    /// The grams ONE whole item of this food weighs, for a generic row stored on its 100 g basis, or nil
    /// (TestFlight review, 2026-12: a picked burrito logged "1 serving", which was 100 g of it). Read from
    /// what its source states, in order:
    /// 1. the portion "each" means (`countPortion(for:readingADrink:)`: a banana's medium, an "item");
    /// 2. FNDDS's "small/regular" size beside its "large", the size it calls regular (a burrito's 220 g);
    /// 3. the one portion led by a word of the food's own name ("burrito", "burrito cooked").
    /// Nil for any other serving (a label's own serving already is one), for a drink (its one-drink
    /// portion answers), for an energy-dense food (butter's "stick" is 113 g, nobody's default), and for
    /// a portion outside ``oneItemGramsRange``.
    public var oneItemGrams: Double? {
        guard macros.alcohol == 0, RecipeUnit.normalized(servingUnit) == .gram, servingSize == 100,
              Double(macros.calories) < Self.denseCaloriesPer100Grams else { return nil }
        let candidate = countPortion(for: .each, readingADrink: false)
            ?? Self.single(portions.prefix(FoodPortionReader.maxPortionsRead).filter {
                $0.hasValidGramMeasure && FoodPortionReader.measureWords($0).head.contains(Self.regularSizeWord)
            })
            ?? namedItemPortion
        guard let portion = candidate, portion.amount > 0 else { return nil }
        let grams = portion.gramWeight / portion.amount
        return Self.oneItemGramsRange.contains(grams) ? grams : nil
    }

    /// FNDDS's word for its everyday size ("small/regular"). A frozen matching token.
    static let regularSizeWord = "regular"

    /// What one whole item may weigh and still be read as one: a cookie to a large burrito or a plated
    /// dish. A portion outside it is a pack, a pan or a crumb.
    public static let oneItemGramsRange: ClosedRange<Double> = 10...700

    /// The one portion whose measure leads with a word of the food's name ("burrito" for "Burrito,
    /// beef and bean, frozen"), or nil when none or several do.
    private var namedItemPortion: FoodPortion? {
        let nameWords = Set(FoodItemSearch.normalized(name).split(separator: " ").map(String.init))
        return Self.single(portions.prefix(FoodPortionReader.maxPortionsRead).filter { portion in
            guard portion.hasValidGramMeasure, let first = FoodPortionReader.measureWords(portion).head.first else { return false }
            return nameWords.contains(first) || nameWords.contains(first + "s")
        })
    }

    /// The one element of `values`, or nil when there are none or several.
    private static func single<T>(_ values: [T]) -> T? {
        values.count == 1 ? values.first : nil
    }

    /// One drink of this food, as "1 each" of it: the 12 fl oz can a beer states, a spirit's 1.5 fl oz
    /// shot, a wine's glass, a mixed drink's "drink" (``FoodPortionReader/oneDrinkPortion(in:)``), for
    /// a food that carries alcohol. Nil for every other food, and for a drink whose source states no
    /// such portion: no size is invented. The owner's decision of 2026-11-30: a bare "beer" or "vodka"
    /// logged 100 g, which is neither a can nor a shot.
    ///
    /// Stated here as one `each`, weighing what the source portion weighs, so the converter reads it
    /// like any counted portion; `description` keeps the source's own words ("can or bottle (12 fl oz)").
    public var oneDrinkPortion: FoodPortion? {
        guard macros.alcohol > 0, let stated = FoodPortionReader.oneDrinkPortion(in: portions) else { return nil }
        return FoodPortion(
            amount: 1, unit: RecipeUnit.each.rawValue, gramWeight: stated.gramWeight,
            description: stated.description ?? stated.unit
        )
    }

    /// The portion a VOLUME amount converts through (ingredient-search round, F1(b)): the one portion
    /// stated in the requested unit when there is exactly one, else the volume portions' agreed
    /// density — ``FoodPortion/densityAgreement(among:)``.
    ///
    /// A single volume portion of another unit was always enough (1 tsp of a food that states only a
    /// cup); what used to refuse is a food stating SEVERAL, which is most of the ones cooks measure:
    /// butter (cup 227 g, tbsp 14.2 g), olive oil (tbsp, cup, tsp — all 0.913 g/ml), sugar, milk and
    /// honey refused "1 cup" as ambiguous although their portions describe one density. Portions that
    /// disagree — a banana's "cup, sliced" (150 g) against its "cup, mashed" (225 g) — still refuse:
    /// no single density is source-backed. Counts never take this path; a count stays strict
    /// (``countPortion(for:)``), so two identical "slice" portions remain ambiguous.
    ///
    /// Read in layers so the tolerant reader (F4a) only ever ADDS conversions: a portion stated
    /// exactly in the unit, then one read tolerantly as it ("cup, sliced"), then the exactly stated
    /// volume portions' agreement (one of them is enough — the rule every earlier build had), and
    /// only then the agreement of every volume portion the tolerant reader finds.
    ///
    /// A GLASS is a vessel, not a measure (2026-11-30): the source sizes it by its own weight (FNDDS's
    /// "Wine, red" pours 180 g, six fluid ounces; a dessert wine 103 g), while this converter reads the
    /// unit as twelve. Pooled with the row's fluid ounce it stated half that ounce's density, the
    /// agreement failed, and a cup, a spoon, a millilitre and a litre of wine all refused — on the 12
    /// FNDDS drinks stating both, and on the 33 SR Legacy table wines once
    /// `BundledRowCorrection.pouringTableWineByTheGlass` gave them a glass. So a glass answers "1 glass"
    /// (the stated layer above) and stays out of the density every OTHER volume unit converts through
    /// whenever the row states another volume measure. A row stating only a glass still converts
    /// through it, as before, and an amount asked in glasses is read exactly as before. R2: passes
    /// over the food's own portions.
    fileprivate func volumePortion(for unit: RecipeUnit) -> FoodPortion? {
        guard unit.isVolume else { return nil }
        if let stated = exactPortion(matching: unit) ?? uniquePortion(matching: unit) { return stated }
        let exactVolumes = portions.filter { $0.exactRecipeUnit?.isVolume == true && $0.hasValidGramMeasure }
        let volumes = portions.filter { $0.recipeUnit?.isVolume == true && $0.hasValidGramMeasure }
        let measures = volumes.filter { $0.recipeUnit != .glass }
        if unit != .glass, !measures.isEmpty {
            let exactMeasures = exactVolumes.filter { $0.exactRecipeUnit != .glass }
            return FoodPortion.densityAgreement(among: exactMeasures) ?? FoodPortion.densityAgreement(among: measures)
        }
        if let agreed = FoodPortion.densityAgreement(among: exactVolumes) { return agreed }
        return FoodPortion.densityAgreement(among: volumes)
    }
}

extension FoodPortion {
    /// The recipe unit this portion states EXACTLY: its whole unit string is one of the
    /// ``RecipeUnit/normalized(_:languages:)`` spellings, or — for an empty or "undetermined" unit — its
    /// description reads "<amount> <count unit>" ("1 slice"). The reading every build before the
    /// ingredient-search round's F4a used; the strict first answer beneath the tolerant
    /// ``recipeUnit`` (FoodPortionReader.swift), so a portion stated exactly never loses to a
    /// qualified one.
    public var exactRecipeUnit: RecipeUnit? {
        let normalizedUnit = FoodItemSearch.normalized(unit)
        let normalizedDescription = FoodItemSearch.normalized(description ?? "")
        if let direct = RecipeUnit.normalized(normalizedUnit), direct != .serving {
            return direct
        }
        guard normalizedUnit.isEmpty || normalizedUnit == "undetermined" else { return nil }
        let words = normalizedDescription.split(separator: " ").map(String.init)
        guard words.count >= 2,
              let amount = LocaleTolerantNumber.double(from: words[0]), amount.isFinite, amount > 0,
              let derived = RecipeUnit.normalized(words[1]), derived.isCount else { return nil }
        return derived
    }

    /// Whether this is USDA's default size of its unit: two words, the second "NFS" ("piece, NFS").
    var isStatedUnspecified: Bool {
        let words = FoodItemSearch.normalized(description ?? unit).split(separator: " ")
        return words.count == 2 && words[1] == "nfs"
    }

    public var hasValidGramMeasure: Bool {
        amount.isFinite && amount > 0 && amount <= RecipeConversionLimits.maxGrams &&
            gramWeight.isFinite && gramWeight > 0 && gramWeight <= RecipeConversionLimits.maxGrams
    }

    /// How far (as a fraction of their median) volume portions' implied densities may spread and
    /// still count as one source-backed density (F1(b)). 15% admits USDA's own rounding across a
    /// cup, a tablespoon and a teaspoon of one food (butter 0.9595 vs 0.9603 g/ml) and refuses two
    /// preparations of it (a banana's sliced 0.634 vs mashed 0.951 g/ml).
    public static let densityAgreementTolerance = 0.15

    /// Grams per milliliter this portion states, or nil when it is not a valid volume measure.
    public var impliedDensity: Double? {
        guard let unit = recipeUnit, unit.isVolume, hasValidGramMeasure,
              let milliliters = unit.baseAmount(for: amount) else { return nil }
        let density = gramWeight / milliliters
        return density.isFinite && density > 0 ? density : nil
    }

    /// The portion a volume amount converts through when a food states several (F1(b)): with one
    /// portion, that portion; with two or more, the MEDIAN-density portion, but only when every
    /// portion's implied g/ml lies within ``densityAgreementTolerance`` of that median — otherwise nil,
    /// because no single density is source-backed. With an even count the lower of the two middle
    /// portions is taken, so the answer is always one of the food's own USDA portions (ties keep
    /// their stored order). Bounded by the food's portion list.
    public static func densityAgreement(among volumes: [FoodPortion]) -> FoodPortion? {
        guard !volumes.isEmpty else { return nil }
        guard volumes.count > 1 else { return volumes[0] }
        let measured = volumes.enumerated().compactMap { index, portion in
            portion.impliedDensity.map { (index: index, density: $0) }
        }
        guard measured.count == volumes.count else { return nil }
        let ordered = measured.sorted { ($0.density, $0.index) < ($1.density, $1.index) }
        let median = ordered[(ordered.count - 1) / 2]
        let spread = densityAgreementTolerance * median.density
        guard ordered.allSatisfy({ abs($0.density - median.density) <= spread }) else { return nil }
        return volumes[median.index]
    }

    public func grams(for quantity: Double) -> Double? {
        guard hasValidGramMeasure,
              quantity.isFinite, quantity > 0,
              quantity <= RecipeConversionLimits.maxGrams else { return nil }
        let gramsPerUnit = gramWeight / amount
        let grams = gramsPerUnit * quantity
        guard gramsPerUnit.isFinite, gramsPerUnit > 0,
              grams.isFinite, grams > 0,
              grams <= RecipeConversionLimits.maxGrams else { return nil }
        return grams
    }
}

/// How a meal row was assembled: from a meal definition, a recipe, or manually.
///
/// Decoded tolerantly on ``Meal`` with a parked token; distinct from the free-string
/// ``MealLogSource`` provenance token.
public nonisolated enum MealSource: String, Codable {
    case mealDefinition
    case recipe
    case manual
}

/// A running protein/carb/fat accumulator, with the alcohol grams that ride beside them, and
/// calories derived as ``Macros/calories`` derives them.
///
/// The transient sum type for day and recipe totals — unlike ``Macros`` it is not `Codable` and is
/// never persisted. Sum with ``add(_:)`` and convert with ``init(_:)`` / ``macros`` so ``alcohol``
/// and ``fiber`` are carried; a total rebuilt from the three gram fields alone loses them.
public nonisolated struct MacroTotals: Equatable {
    public var protein = 0
    public var carbs = 0
    public var fat = 0
    /// Grams of alcohol in the total (``Macros/alcohol``). Counted in ``calories``, never shown.
    public var alcohol = 0
    /// Grams of the total's carbohydrate that are fibre counted at 2 kcal (``Macros/fiber``). Never shown:
    /// the fibre a screen shows is ``Micronutrients/fiber``, which also holds what was counted at 4.
    public var fiber = 0

    public init(protein: Int = 0, carbs: Int = 0, fat: Int = 0, alcohol: Int = 0, fiber: Int = 0) {
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.alcohol = max(alcohol, 0)
        self.fiber = max(fiber, 0)
    }

    /// The total holding exactly `macros`.
    public init(_ macros: Macros) {
        self.init(protein: macros.protein, carbs: macros.carbs, fat: macros.fat, alcohol: macros.alcohol, fiber: macros.fiber)
    }

    /// This total as ``Macros``.
    public var macros: Macros { Macros(protein: protein, carbs: carbs, fat: fat, alcohol: alcohol, fiber: fiber) }

    /// Adds `macros` field by field, ``alcohol`` and ``fiber`` included.
    public mutating func add(_ macros: Macros) {
        self = MacroTotals(self.macros.adding(macros))
    }

    /// One serving's share of this total (``Macros/dividedPerServing(by:)``).
    public func dividedPerServing(by servings: Double) -> MacroTotals {
        MacroTotals(macros.dividedPerServing(by: servings))
    }

    public var calories: Int { macros.calories }
}

/// The day's computed nutrition plan: calorie/macro/fiber targets plus sodium and saturated-fat
/// ceilings.
///
/// Produced by ``NutritionTargetCalculator/targets(for:)``; the `*Limit` fields are ceilings, not
/// goals, and render as such.
public nonisolated struct NutritionTargets: Equatable {

    public init(calories: Int, protein: Int, carbs: Int, fat: Int, fiber: Int, sodiumLimit: Int, saturatedFatLimit: Int) {
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
        self.fiber = fiber
        self.sodiumLimit = sodiumLimit
        self.saturatedFatLimit = saturatedFatLimit
    }
    public var calories: Int
    public var protein: Int
    public var carbs: Int
    public var fat: Int
    public var fiber: Int
    public var sodiumLimit: Int
    public var saturatedFatLimit: Int

    public var macroTotals: MacroTotals {
        MacroTotals(protein: protein, carbs: carbs, fat: fat)
    }
}

/// Derives ``NutritionTargets`` from settings: Mifflin-St Jeor RMR × activity, goal-adjusted.
///
/// User overrides pin calories/protein/fat individually and the plan re-solves around them — carbs
/// is always the residual, floored so pinning protein+fat high pushes the totals slightly above
/// the stated calories rather than going negative (see the inline note in `targets(for:)`).
///
/// The Weight Management goal is the only one that cuts calories meaningfully, and it is fenced:
/// the user's chosen deficit (``weightManagementDeficitPercent(for:)`` — 10% by default, 0–20% in 5%
/// steps) below maintenance, never under ``deficitFloorKilocalories(for:)``, and never above
/// maintenance (so a body whose maintenance is already under the floor gets no deficit at all). The
/// floors bind whatever the user chooses. It also has the highest protein of any goal
/// (`weightManagementProteinGramsPerKilogram`), and its automatic fat gives way so the four macros
/// still fit the calorie target. Every goal's protein is worked out from the same height-aware weight,
/// `proteinReferenceKilograms(for:)`. See `Docs/Calorie-Deficit-Research-2026-09-23.md`.
public nonisolated enum NutritionTargetCalculator {
    /// The Weight Management goal's default deficit, in whole percent below estimated maintenance.
    ///
    /// Owner decision, 2026-09-24: "do 10% as a baseline, users can change this as afterwards" (the
    /// sign-off the research note asked for). Every user starts here; a later choice is
    /// ``FernletSettings/weightManagementDeficitPercent``, read through
    /// ``weightManagementDeficitPercent(for:)``. It was 12% (× 0.88, no floor) until 2026-09-23, which
    /// the owner found "a tad bit aggressive" and which put small, older, sedentary profiles under the
    /// unsupervised 1,200/1,500 kcal floor. A percentage rather than a fixed kcal cut, because a fixed
    /// cut is proportionally harshest exactly where bodies are smallest. `GoalType.nutritionSummary`
    /// interpolates the percentage in effect, so the goal card cannot drift from the math.
    public static let defaultWeightManagementDeficitPercent = 10

    /// The deficits a user may choose, in whole percent: none (maintenance) up to 20%.
    ///
    /// 0% is the research note's option F, maintenance plus protein. 20% comes to about 500 kcal/day
    /// for the app's default profile: the classic "about 1 lb a week" dose, the bottom of NHLBI's
    /// 500–1,000 kcal clinical range. Anything larger belongs to professionally supported programs
    /// (AHA/ACC/TOS 2013 lists a 30% deficit there), which a self-directed app does not offer. The
    /// 1,200/1,500 kcal and resting-rate floors apply at every value.
    public static let weightManagementDeficitPercentRange: ClosedRange<Int> = 0...20

    /// The step between choosable deficits: 0, 5, 10, 15, 20. Finer steps would be false precision,
    /// because the maintenance estimate itself misses by more than 10% for a sizeable minority
    /// (Frankenfield 2005).
    public static let weightManagementDeficitPercentStep = 5

    /// Every choosable deficit, in order: 0, 5, 10, 15, 20.
    public static var weightManagementDeficitPercentOptions: [Int] {
        Array(stride(from: weightManagementDeficitPercentRange.lowerBound,
                     through: weightManagementDeficitPercentRange.upperBound,
                     by: weightManagementDeficitPercentStep))
    }

    /// `percent` forced into ``weightManagementDeficitPercentRange`` and down onto a
    /// ``weightManagementDeficitPercentStep`` boundary: the one enforcement seam for every stored,
    /// synced or typed value.
    ///
    /// Rounds DOWN, toward the gentler cut, so a value between two steps (only a corrupt or foreign
    /// blob can carry one) never cuts more than it asked for.
    public static func normalizedWeightManagementDeficitPercent(_ percent: Int) -> Int {
        let range = weightManagementDeficitPercentRange
        let clamped = min(max(percent, range.lowerBound), range.upperBound)
        return clamped - (clamped - range.lowerBound) % weightManagementDeficitPercentStep
    }

    /// The deficit in effect for `settings`, in whole percent: the user's choice, normalized, or
    /// ``defaultWeightManagementDeficitPercent`` when they never made one.
    public static func weightManagementDeficitPercent(for settings: FernletSettings) -> Int {
        normalizedWeightManagementDeficitPercent(
            settings.weightManagementDeficitPercent ?? defaultWeightManagementDeficitPercent)
    }

    /// The unsupervised intake floor for a female profile (kcal/day) — the commonly cited
    /// "not below 1,200 a day in women … except under the supervision of a health professional".
    static let femaleDeficitFloorKilocalories: Double = 1_200

    /// The unsupervised intake floor for a male profile (kcal/day) — "… or 1,500 a day in men".
    static let maleDeficitFloorKilocalories: Double = 1_500

    /// The lowest daily target a deficit may produce for `profile`: the sex floor
    /// (`femaleDeficitFloorKilocalories` / `maleDeficitFloorKilocalories`), and never below the
    /// profile's estimated resting metabolic rate.
    ///
    /// The RMR half cannot bind at the 10% default or at 15% (the lowest activity multiplier, 1.2,
    /// keeps those cuts at ≥ 1.08 × and ≥ 1.02 × RMR). It does bind for a sedentary profile at the
    /// 20% maximum (0.8 × 1.2 = 0.96 × RMR), which is exactly what it is for.
    public static func deficitFloorKilocalories(for profile: UserNutritionProfile) -> Double {
        let sexFloor: Double = switch profile.givenSex {
        case .male: maleDeficitFloorKilocalories
        case .female: femaleDeficitFloorKilocalories
        case nil: (maleDeficitFloorKilocalories + femaleDeficitFloorKilocalories) / 2
        }
        return max(sexFloor, restingMetabolicRate(for: profile))
    }

    /// The Weight Management goal's unrounded daily target for a body whose estimated maintenance is
    /// `maintenance`: `deficitPercent` below it (normalized first, so nothing outside the choosable
    /// range can reach the math), but never under the deficit floor, and never ABOVE maintenance, so
    /// a maintenance already under the floor means no deficit rather than a surplus.
    static func weightManagementTarget(maintenance: Double, profile: UserNutritionProfile, deficitPercent: Int) -> Double {
        guard maintenance.isFinite, maintenance > 0 else { return maintenance }
        let percent = normalizedWeightManagementDeficitPercent(deficitPercent)
        assert(weightManagementDeficitPercentRange.contains(percent), "a deficit outside the range reached the calorie math")
        let fraction = Double(percent) / 100
        let reduced = maintenance * (1 - fraction)
        return max(reduced, min(maintenance, deficitFloorKilocalories(for: profile)))
    }

    public static func targets(for settings: FernletSettings) -> NutritionTargets {
        let profile = settings.userProfile
        // A non-nil override pins the target; nil falls through to the derived value. `fat` derives from
        // the (possibly overridden) `calories`, and `carbs` below is the residual of all three, so
        // pinning any of these re-solves the rest. The four macros agree with the calorie total in the
        // normal case; when a user pins protein and fat high enough that they alone exceed ~70% of the
        // calorie target, the carbs floor below holds instead of going negative, so the totals sum a
        // little ABOVE the stated calories. Overrides only ever reach here as a positive integer (the
        // editor maps 0/blank → nil).
        let calories = settings.calorieTargetOverride ?? adjustedCalories(for: settings)
        let protein = settings.proteinTargetOverride ?? proteinTarget(for: settings, calories: calories)
        let fat = settings.fatTargetOverride ?? derivedFatTarget(for: settings, calories: calories, protein: protein)
        let proteinCalories = protein * 4
        let fatCalories = fat * 9
        let remainingCalories = max(calories - proteinCalories - fatCalories, Int(Double(calories) * carbFloorShare))
        let carbs = max(Int((Double(remainingCalories) / 4).rounded()), 50)
        let fiber = max(Int((Double(calories) / 1_000 * 14).rounded()), fiberFloor(for: profile))
        let saturatedFatLimit = Int((Double(calories) * 0.10 / 9).rounded())

        return NutritionTargets(
            calories: calories,
            protein: protein,
            carbs: carbs,
            fat: fat,
            fiber: fiber,
            sodiumLimit: Int(FDADailyValues.sodiumLimitMilligrams),
            saturatedFatLimit: saturatedFatLimit
        )
    }

    /// The estimated maintenance energy for `settings`' body profile, in kcal a day, rounded to 25
    /// like every target: resting metabolic rate × the activity level, before any goal adjustment.
    ///
    /// Read by the food score's "enough" part under the Weight Management goal (owner's answer
    /// 2026-12-01: "the mark is 70% of maintenance, not of the reduced target, so the score never
    /// rewards eating further under"). Never drawn.
    public static func maintenanceCalories(for settings: FernletSettings) -> Int {
        let profile = settings.userProfile
        let base = restingMetabolicRate(for: profile) * profile.activityLevel.multiplier
        guard base.isFinite, base > 0 else { return 0 }
        return Int((base / 25).rounded() * 25)
    }

    private static func adjustedCalories(for settings: FernletSettings) -> Int {
        let profile = settings.userProfile
        let base = restingMetabolicRate(for: profile) * profile.activityLevel.multiplier
        let adjusted: Double
        switch settings.selectedGoal {
        case .weightManagement:
            adjusted = weightManagementTarget(maintenance: base, profile: profile,
                                              deficitPercent: weightManagementDeficitPercent(for: settings))
        case .strength:
            adjusted = base * 1.08
        case .sportsPrep:
            adjusted = base * 1.05
        case .bodybuilding:
            // A small surplus, never more than Strength's (`bb-goal`: "A small surplus · high protein").
            adjusted = base * 1.05
        case .recovery:
            adjusted = base * 0.98
        case .wellness, .mentalHealth, .exploring:
            adjusted = base
        }
        return Int((adjusted / 25).rounded() * 25)
    }

    /// The fiber target's floor in grams: 25 for a female profile, 30 for a male one, and 28 (the
    /// midpoint, rounded up) when sex is not given.
    static func fiberFloor(for profile: UserNutritionProfile) -> Int {
        switch profile.givenSex {
        case .female: 25
        case .male: 30
        case nil: 28
        }
    }

    /// Mifflin-St Jeor. With sex not given, the sex term is the midpoint of the two (−78).
    private static func restingMetabolicRate(for profile: UserNutritionProfile) -> Double {
        let sexAdjustment: Double = switch profile.givenSex {
        case .male: 5
        case .female: -161
        case nil: -78
        }
        return (10 * profile.weightKilograms) + (6.25 * profile.heightCentimeters) - (5 * Double(profile.age)) + sexAdjustment
    }

    /// The Weight Management goal's protein, in grams per kilogram of
    /// ``proteinReferenceKilograms(for:)``.
    ///
    /// Owner decision, 2026-12-22: "raise the protein to the same 2.2-3.3g/kg range … For cutting,
    /// protein needs to be higher". The automatic target is the bottom of that range; a user who wants
    /// more types it in the Protein field. It was 1.5 until then, less than Strength's 1.7.
    static let weightManagementProteinGramsPerKilogram: Double = 2.2

    /// The body mass index above whose weight protein counts only half of the extra: the top of the healthy adult range.
    static let proteinReferenceBodyMassIndex: Double = 25

    /// The body weight every goal's automatic protein is worked out from: the profile's own up to the
    /// weight ``proteinReferenceBodyMassIndex`` gives for its height, and above that the average of the two.
    ///
    /// Owner decision, 2026-12-22: "a soft cap", the average of the two numbers, so protein still
    /// rises above the height weight, at half the rate; "Apply to all" goals the same day. Protein need follows lean mass, which the app does
    /// not know; grams per kilogram of total weight overshoot for heavier people. This is a
    /// practical stand-in for lean mass, not a published formula. A height the user never gave
    /// (the profile then carries a stand-in) caps nothing.
    static func proteinReferenceKilograms(for profile: UserNutritionProfile) -> Double {
        let meters = profile.heightCentimeters / 100
        guard profile.isHeightGiven, meters.isFinite, meters > 0 else { return profile.weightKilograms }
        let heightWeight = proteinReferenceBodyMassIndex * meters * meters
        guard profile.weightKilograms > heightWeight else { return profile.weightKilograms }
        return (profile.weightKilograms + heightWeight) / 2
    }

    /// The most of the calorie target the Weight Management goal's automatic protein may fill: a
    /// backstop for a very low calorie target the user typed. Half leaves the carb floor and 20% for fat.
    static let weightManagementProteinCalorieShareCap: Double = 0.50

    /// The everyday protein, in grams per kilogram of ``proteinReferenceKilograms(for:)``, for the goals with no protein
    /// rule of their own.
    ///
    /// Owner decision, 2026-12-22: "bump up everday protien closer to the 1.6g/kg number". The 2025–2030
    /// US guidelines give adults 1.2–1.6. It was 1.2, and 0.9 for a sedentary profile, until then; the
    /// guideline makes no such split. The Plant-forward (1.4, was 1.1) and Higher protein (1.6, was
    /// 1.4) patterns moved with it, so they still sit either side.
    static let everydayProteinGramsPerKilogram: Double = 1.5

    /// The least of the calorie target carbs are given, however much protein and fat take.
    static let carbFloorShare: Double = 0.30

    /// The Weight Management goal's protein in grams: ``weightManagementProteinGramsPerKilogram``,
    /// never more than ``weightManagementProteinCalorieShareCap`` of `calories`.
    private static func weightManagementProteinTarget(kilograms: Double, calories: Int) -> Int {
        let wanted = (kilograms * weightManagementProteinGramsPerKilogram).rounded()
        let cap = (Double(calories) * weightManagementProteinCalorieShareCap / 4).rounded(.down)
        return Int(min(wanted, cap))
    }

    /// The automatic fat target. Under Weight Management, whose protein is high, fat gives way so that
    /// protein, fat and the carb floor fit inside `calories`: otherwise meeting every ring would eat
    /// part of the deficit back. A protein target the user typed leaves fat where the eating pattern
    /// puts it, as under every other goal, and the targets card explains the overshoot.
    private static func derivedFatTarget(for settings: FernletSettings, calories: Int, protein: Int) -> Int {
        let preferred = fatTarget(calories: calories, preferences: settings.nutritionPreferences)
        guard settings.selectedGoal == .weightManagement, settings.proteinTargetOverride == nil else { return preferred }
        let room = (Double(calories) * (1 - carbFloorShare) - Double(protein * 4)) / 9
        return min(preferred, max(Int(room.rounded(.down)), 0))
    }

    private static func proteinTarget(for settings: FernletSettings, calories: Int) -> Int {
        let kilograms = proteinReferenceKilograms(for: settings.userProfile)
        let gramsPerKilogram: Double
        switch (settings.selectedGoal, settings.nutritionPreferences.dietaryPattern) {
        case (.bodybuilding, _):
            // At least Strength's: muscle gain is this goal's whole point.
            gramsPerKilogram = 1.8
        case (.strength, _):
            gramsPerKilogram = 1.7
        case (.sportsPrep, _):
            gramsPerKilogram = 1.6
        case (.weightManagement, _):
            return weightManagementProteinTarget(kilograms: kilograms, calories: calories)
        case (_, .higherProtein):
            gramsPerKilogram = 1.6
        case (_, .plantForward):
            gramsPerKilogram = 1.4
        default:
            gramsPerKilogram = everydayProteinGramsPerKilogram
        }
        return Int((kilograms * gramsPerKilogram).rounded())
    }

    private static func fatTarget(calories: Int, preferences: UserNutritionPreferences) -> Int {
        let percent: Double
        switch preferences.dietaryPattern {
        case .lowerCarb:
            percent = 0.35
        case .higherProtein:
            percent = 0.27
        case .balanced, .plantForward:
            percent = 0.30
        }
        return Int((Double(calories) * percent / 9).rounded())
    }
}

/// When a meal was eaten (breakfast … post-workout).
///
/// Raw values are display strings AND persisted tokens; unknown values from newer builds park via
/// ``Meal``'s tolerant decode.
public nonisolated enum MealType: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast = "Breakfast"
    case lunch = "Lunch"
    case dinner = "Dinner"
    case snack = "Snack"
    case preWorkout = "Pre-workout"
    case postWorkout = "Post-workout"

    public var id: String { rawValue }

    /// The localized slot name.
    ///
    /// This enum had no display property: `rawValue` WAS the picker text, so one string was the
    /// screen label, the persisted `Meal.mealType` (with a parked-token side channel that assumes
    /// these exact spellings), the vocabulary the meal-parsing prompt hands the model, and part of
    /// the trainer export. `rawValue` is FROZEN; this is the reader-facing half.
    public var displayName: String {
        switch self {
        case .breakfast: String(localized: "mealType.breakfast", defaultValue: "Breakfast",
                                bundle: .module, comment: "Meal slot")
        case .lunch: String(localized: "mealType.lunch", defaultValue: "Lunch",
                            bundle: .module, comment: "Meal slot")
        case .dinner: String(localized: "mealType.dinner", defaultValue: "Dinner",
                             bundle: .module, comment: "Meal slot")
        case .snack: String(localized: "mealType.snack", defaultValue: "Snack",
                            bundle: .module, comment: "Meal slot")
        case .preWorkout: String(localized: "mealType.preWorkout", defaultValue: "Pre-workout",
                                 bundle: .module, comment: "Meal slot: eaten before training")
        case .postWorkout: String(localized: "mealType.postWorkout", defaultValue: "Post-workout",
                                  bundle: .module, comment: "Meal slot: eaten after training")
        }
    }
}

/// The four-step meal quality rating (great/good/ok/low) shown on the meal row.
///
/// Assigned by the resolver (protein-driven via ``Macros/goodProteinThreshold``) or edited by the
/// user; decodes tolerantly on ``Meal``.
public nonisolated enum MealQuality: String, Codable, CaseIterable {
    case great, good, ok, low
}
