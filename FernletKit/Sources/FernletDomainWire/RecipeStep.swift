// RecipeStep.swift
// FernletDomainWire
//
// One cooking step and its tags, as stored and as a shared recipe carries them. The reader that finds the
// tags in a step's words (RecipeStepReader) and the sanitizer stay in FernletDomainModel.

import Foundation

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
