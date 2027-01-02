// SharedRecipePayload.swift
// FernletDomainWire
//
// The `fernlet.recipe` wire form: the payload, its ingredients, its multipart partition, their limits and the
// error its bounded decode throws. Moved here byte for byte (2027-01-01) so the Messages extension reads a
// recipe card without linking the domain model. Building a payload from a saved recipe, the part labels
// (`RecipeComponentWire`) and the importer stay in FernletDomainModel.

import Foundation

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

/// One part of a multipart recipe on the `fernlet.recipe` wire: its name and how many of the payload's
/// flat ingredients and steps belong to it, counted from the front in order.
///
/// Decoded from untrusted bytes (pasted text, a mesh envelope, an exchange file), so the decode is
/// STRICT: a missing key, a blank, multi-line or over-long name, or an out-of-range count throws
/// ``RecipeImportError/invalidPayload``. The whole-partition rules (two to
/// ``RecipeComponentLimits/maxComponents`` parts, none empty, counts summing to the flat arrays) are
/// ``isValidPartition(_:ingredientCount:stepCount:)``, which ``SharedRecipePayload``'s decode enforces.
public nonisolated struct SharedRecipeComponent: Codable, Equatable, Sendable {
    public var name: String
    public var ingredientCount: Int
    public var stepCount: Int

    public init(name: String, ingredientCount: Int, stepCount: Int) {
        self.name = name
        self.ingredientCount = ingredientCount
        self.stepCount = stepCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        ingredientCount = try container.decode(Int.self, forKey: .ingredientCount)
        stepCount = try container.decode(Int.self, forKey: .stepCount)
        guard isValid else { throw RecipeImportError.invalidPayload }
    }

    /// True when the name is one non-blank line of at most ``RecipeComponentLimits/maxNameCharacters``
    /// characters and both counts are within the whole-recipe caps.
    public var isValid: Bool {
        (1...RecipeComponentLimits.maxNameCharacters).contains(name.count)
            && !name.trimmingCharacters(in: .whitespaces).isEmpty
            && !name.unicodeScalars.contains { $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0) }
            && (0...SharedRecipeLimits.maxIngredients).contains(ingredientCount)
            && (0...SharedRecipeLimits.maxSteps).contains(stepCount)
    }

    /// Whether `components` is a well-formed partition of a payload holding `ingredientCount`
    /// ingredients and `stepCount` steps: 2...``RecipeComponentLimits/maxComponents`` valid parts,
    /// none empty, whose counts add up to exactly the flat arrays' lengths.
    public static func isValidPartition(_ components: [SharedRecipeComponent], ingredientCount: Int, stepCount: Int) -> Bool {
        let partCount = RecipeComponentLimits.minComponents...RecipeComponentLimits.maxComponents
        guard partCount.contains(components.count) else { return false }
        var ingredients = 0
        var steps = 0
        for component in components {
            // `isValid` first: it bounds both counts, so the sums below can never overflow.
            guard component.isValid, component.ingredientCount + component.stepCount > 0 else { return false }
            ingredients += component.ingredientCount
            steps += component.stepCount
        }
        return ingredients == ingredientCount && steps == stepCount
    }

    /// Wire JSON keys. Frozen tokens: they are read by every build that understands parts.
    private enum CodingKeys: String, CodingKey {
        case name, ingredientCount, stepCount
    }
}

extension SharedRecipeComponent {
    /// The decode-time gate for ``SharedRecipePayload/components``. `nil` stays `nil` (a one-part
    /// payload). A partition that is not well-formed throws ``RecipeImportError/invalidPayload``,
    /// because an honest sender never produces one.
    public static func validatedPartition(
        _ components: [SharedRecipeComponent]?, ingredientCount: Int, stepCount: Int
    ) throws -> [SharedRecipeComponent]? {
        guard let components else { return nil }
        guard isValidPartition(components, ingredientCount: ingredientCount, stepCount: stepCount) else {
            throw RecipeImportError.invalidPayload
        }
        return components
    }
}

/// The named bounds on a multipart recipe, shared by the editor, the wire decoder and the importer.
///
/// The ingredient and step caps stay the WHOLE-recipe caps (``SharedRecipeLimits``), counted across
/// every part. These bound only the parts themselves.
public nonisolated enum RecipeComponentLimits {
    /// Fewest non-empty parts that make a recipe multipart. One named part is just a recipe.
    public static let minComponents = 2
    /// Most parts one recipe may have. Generous: a layered cake is five (sponge, syrup, filling,
    /// ganache, decoration), and each part costs only a name and two counts on the wire.
    public static let maxComponents = 12
    /// Longest part name, in characters. Short on purpose: the name also prefixes each of the part's
    /// steps as its label for an older reader (see ``RecipeComponentWire``).
    public static let maxNameCharacters = 40
}

/// Why pasted/shared recipe text failed to import.
///
/// The sentence a person reads for each case (`message`) is in FernletDomainModel, beside its string catalog.
/// Since 2026-09-30 the text Fernlet shares ("Share as text") carries no recipe data, so `missingPayload` is
/// what a person meets when they paste one.
public nonisolated enum RecipeImportError: Error, Equatable {
    case missingPayload
    case invalidPayload
    case unsupportedFormat
    case emptyRecipe
}
