import CryptoKit
import FernletDomainModel
import Foundation

/// Portable limits shared by Files, Shortcuts, and Messages. The Messages maximum is deliberately
/// independent from the file maxima; Phase 0's two-device measurement remains a release gate.
public nonisolated enum ExchangeLimits {
    public static let maxRecipePacketBytes = 64 * 1024
    public static let maxWorkoutPlanPacketBytes = CoachPlanLimits.maxPastedBytes
    /// The largest VERSION-1 envelope whose data URL still fits ``maxMessageURLCharacters``.
    ///
    /// Derived, not chosen: the URL is a 50-character `data:` prefix followed by the envelope in
    /// base64, which spends 4 characters on every 3 bytes, so (5,000 − 50) / 4 × 3 = 3,711.
    /// `FernletExchangeTests` pins that the bound is tight. It was 16 KiB until 2026-09-23 — over
    /// four times what Apple documents — so a large recipe passed every check here and then failed
    /// inside `MSConversation.insert` as an unexplained "couldn't insert", instead of meeting the
    /// "too large for Messages, export a file" answer this bound exists to give. Version 1 is read,
    /// never written, since 2026-09-24; ``maxMessageFrameBytes`` is the version-2 bound.
    public static let maxMessageEnvelopeBytes = 3_711
    /// The largest VERSION-2 frame whose data URL still fits ``maxMessageURLCharacters``.
    ///
    /// Derived, not chosen: the URL is the 41-character prefix
    /// `data:application/vnd.fernlet.exchange.v2,` followed by the frame in unpadded base64url —
    /// 4 characters for every 3 bytes, rounded up — so ⌊(5,000 − 41) × 3 / 4⌋ = 3,719.
    /// `ExchangeMessageEnvelopeV2Tests` pins that the bound is tight. The frame is 4 header bytes
    /// and then deflated JSON, so this is a bound on COMPRESSED bytes: what it carries depends on
    /// the content, and the capacity tests there measure it on realistic recipes.
    public static let maxMessageFrameBytes = 3_719
    /// The largest packet a Messages card may carry, in either wire version.
    ///
    /// Equal to the review inbox's per-record cap (``FernletMessagesInboxLimits/maxPacketBytes`` is
    /// defined from it), so a card that decodes can always be handed to Fernlet for review — a
    /// larger one would open in the bubble and then fail at "Review in Fernlet".
    public static let maxMessagePacketBytes = 12 * 1024
    /// The inflate-bomb bound: the most bytes a version-2 frame may declare, and so the most it may
    /// inflate to.
    ///
    /// DEFLATE reaches about 1,032:1, so without this a 3.7 KB frame could claim almost 4 MB inside
    /// a process Messages hosts. One packet at ``maxMessagePacketBytes`` plus the document's own
    /// keys (about 120 bytes; 1 KiB is the margin), and not a byte more.
    public static let maxMessageDocumentBytes = maxMessagePacketBytes + 1_024
    /// Apple's documented ceiling on `MSMessage.url`: "the URL cannot be longer than 5,000
    /// characters" (Messages framework, `MSMessage.url`, checked 2026-09-23). A longer URL fails
    /// with `MSMessageErrorCode.urlExceedsMaxSize`. Raise this only against a measurement on the
    /// current iOS release (`Docs/MessagesExtensionReleaseChecklist.md`, first item), never against
    /// the file limits above.
    public static let maxMessageURLCharacters = 5_000
    public static let maxCardTitleCharacters = 120
    public static let maxCardSenderCharacters = 80
}

/// Builds the portable recipe arm without importing the app's Proximity or private-media code.
///
/// Two forms, one per reader population (multipart recipes, 2026-09-24):
/// - ``payload(for:foodItems:)`` is the form EVERY build reads. It is byte-identical to earlier builds
///   for a one-part recipe; a multipart recipe comes out flattened, with section-labelled steps and no
///   `components` key — what an older reader makes of a multipart share. No shipping wire sends it
///   any more: the hash-covered ``RecipeExchangePacket`` carried it until its version 2 existed.
/// - ``componentPayload(for:foodItems:subRecipeIndex:)`` is the same payload plus the `components` partition, for the
///   wires where an unknown key is ignored (pasted share text, the mesh `.local` arm) and for the
///   exchange packet, which versions its own hash (version 2 for a recipe in parts).
///
/// An ingredient whose food carries fractional grams (`FoodItem/preciseMacros`) also carries them as
/// `SharedRecipeIngredient/preciseMacros` in ``componentPayload(for:foodItems:subRecipeIndex:)`` — another key an
/// older paste/mesh reader ignores. The old-reader form and the hash-covered packet strip it.
///
/// An ingredient with alcohol in it (wine, a spirit; `Macros/alcohol`) carries those whole grams as
/// `SharedRecipeIngredient/alcohol` in every form (2026-11-30), so the friend's copy counts the same
/// calories. The key is absent from a line with none, which leaves every recipe without alcohol
/// byte for byte as it was; ``RecipeExchangePacket`` gives a recipe that has some a version of its own.
public nonisolated enum ExchangeRecipePayloadBuilder {
    public static func payload(for recipe: RecipeDefinition, foodItems: [FoodItem]) -> SharedRecipePayload {
        componentPayload(for: recipe, foodItems: foodItems).droppingComponents().droppingPreciseMacros()
    }

    /// The payload with the multipart partition. A one-part recipe (or one whose parts resolve to fewer
    /// than two non-empty groups) takes the original path unchanged: flat ingredients in stored order,
    /// `steps` passed through verbatim. A multipart recipe resolves each part's ingredients on its own,
    /// so an ingredient dropped as unresolvable shrinks only its own part's count.
    ///
    /// The name is cut to `SharedRecipeLimits/maxNameCharacters`, at a character boundary: every build
    /// refuses a recipe whose name is longer, and the editor lets a person write one. Cut here, it opens
    /// on the builds already out there too. The saved recipe keeps its whole name.
    public static func componentPayload(
        for recipe: RecipeDefinition, foodItems: [FoodItem], subRecipeIndex: [UUID: Int] = [:]
    ) -> SharedRecipePayload {
        let name = String(recipe.name.prefix(SharedRecipeLimits.maxNameCharacters))
        let parts = recipe.resolvedComponents
        guard parts.count >= RecipeComponentLimits.minComponents else {
            return SharedRecipePayload(
                name: name,
                servings: recipe.servings,
                notes: recipe.notes,
                ingredients: sharedIngredients(for: recipe.ingredients, foodItems: foodItems, subRecipeIndex: subRecipeIndex),
                steps: recipe.steps
            )
        }
        let contents = parts.map { part in
            SharedRecipeComponentContent(name: part.name ?? "",
                                         ingredients: sharedIngredients(for: part.ingredients, foodItems: foodItems,
                                                                        subRecipeIndex: subRecipeIndex),
                                         steps: part.steps)
        }
        return SharedRecipePayload.assembled(name: name, servings: recipe.servings, notes: recipe.notes,
                                             parts: contents)
    }

    /// A recipe that uses other saved recipes, with them (recipes as building blocks, pick P09a): the
    /// recipe flattened so every reader sees its sub-recipes' steps as labelled leading parts
    /// (`RecipeDefinition/flattenedForSharing(graph:recipesByID:)`), plus `SharedRecipePayload/subRecipes`,
    /// deepest first, each line that uses one naming it. `recipes` is every recipe that may be used;
    /// `foodItems` must hold the foods of the recipe and of every sub-recipe. A recipe that uses none
    /// is exactly ``componentPayload(for:foodItems:subRecipeIndex:)``. Web-imported sub-recipes stay
    /// fixed ingredients, and at most `SharedRecipeLimits/maxSubRecipes` are sent.
    public static func nestedPayload(
        for recipe: RecipeDefinition, foodItems: [FoodItem], recipes: [RecipeDefinition]
    ) -> SharedRecipePayload {
        let graph = RecipeNestingGraph(recipes: recipes)
        let byID = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let children = graph.makingOrder(below: recipe.id).compactMap { byID[$0] }
            .filter { $0.webImport == nil && !$0.ingredients.isEmpty }
            .prefix(SharedRecipeLimits.maxSubRecipes)
        guard !children.isEmpty else { return componentPayload(for: recipe, foodItems: foodItems) }
        var index: [UUID: Int] = [:]
        var subPayloads: [SharedRecipePayload] = []
        for child in children {
            // A sub-recipe's lines may name only the sub-recipes before it (deepest first).
            subPayloads.append(componentPayload(for: child, foodItems: foodItems, subRecipeIndex: index).droppingComponents())
            index[child.id] = subPayloads.count - 1
        }
        var payload = componentPayload(for: recipe.flattenedForSharing(graph: graph, recipesByID: byID),
                                       foodItems: foodItems, subRecipeIndex: index)
        payload.subRecipes = subPayloads
        return payload
    }

    /// Each line as the wire carries it. A line whose food cannot weigh its amount is sent with no
    /// nutrition rather than left out (2026-12-02): the friend's copy keeps the ingredient, and counts
    /// it as one without nutrition (`RecipeNutritionGaps`). Left out only when its food is gone, so it
    /// has no name, or its amount is one the wire refuses (``canTravel(_:)``).
    private static func sharedIngredients(
        for ingredients: [RecipeIngredient],
        foodItems: [FoodItem],
        subRecipeIndex: [UUID: Int] = [:]
    ) -> [SharedRecipeIngredient] {
        ingredients.compactMap { ingredient in
            guard let foodItem = foodItems.first(where: { $0.id == ingredient.foodItemId }) else { return nil }
            guard let conversion = ingredient.servingConversion(using: foodItem) else {
                guard canTravel(ingredient) else { return nil }
                return SharedRecipeIngredient(name: foodItem.name, quantity: ingredient.quantity, unit: ingredient.unit,
                                              protein: 0, carbs: 0, fat: 0,
                                              subRecipeIndex: subRecipeIndex[ingredient.foodItemId])
            }
            let macros = conversion.scaledMacros(for: foodItem)
            return SharedRecipeIngredient(name: foodItem.name, quantity: ingredient.quantity, unit: ingredient.unit,
                                          protein: macros.protein, carbs: macros.carbs, fat: macros.fat,
                                          preciseMacros: wirePreciseMacros(for: foodItem, conversion: conversion),
                                          subRecipeIndex: subRecipeIndex[ingredient.foodItemId],
                                          alcohol: macros.alcohol > 0 ? macros.alcohol : nil,
                                          fiber: macros.fiber > 0 ? macros.fiber : nil)
        }
    }

    /// Whether an unweighed line's amount is one every receiver accepts.
    private static func canTravel(_ ingredient: RecipeIngredient) -> Bool {
        ingredient.quantity.isFinite && ingredient.quantity > 0
            && ingredient.quantity <= SharedRecipeLimits.maxQuantity
            && ingredient.unit.count <= SharedRecipeLimits.maxUnitCharacters
    }

    /// The grams to send for one ingredient, at tenths of a gram: only when its food carries a fraction
    /// and the scaled value still has one there, so a whole-gram ingredient's bytes are identical to
    /// earlier builds. Its rounding is the ingredient's whole-gram fields by construction (both come
    /// from ``RecipeServingConversion/scaledPreciseMacros(for:)``).
    ///
    /// The alcohol that rides the scaled value in memory is set down here: these grams never encode
    /// it (`PreciseMacros/alcohol` is not a wire key), the line states it itself
    /// (`SharedRecipeIngredient/alcohol`), and without it the payload built here equals the payload a
    /// friend decodes.
    private static func wirePreciseMacros(for foodItem: FoodItem, conversion: RecipeServingConversion) -> PreciseMacros? {
        guard foodItem.hasFractionalMacros else { return nil }
        let precise = conversion.scaledPreciseMacros(for: foodItem)
        guard precise.hasFractionalPart, precise.isValid else { return nil }
        return precise.carrying(alcohol: 0, fiber: 0)
    }
}

/// The additional recipe constraints historically enforced by the app-side share codec, plus the
/// multipart partition's shape when a payload carries one.
public nonisolated enum ExchangeRecipePayloadValidator {
    public static func validate(_ payload: SharedRecipePayload) throws {
        guard payload.format == "fernlet.recipe", payload.version == 1 else {
            throw ExchangePacketError.unsupportedFormat
        }
        guard payload.servings >= 1, payload.servings <= 24,
              payload.name.count <= 200, payload.notes.count <= 4_000,
              payload.ingredients.count <= SharedRecipeLimits.maxIngredients, (payload.steps?.count ?? 0) <= 60 else {
            throw ExchangePacketError.invalidPayload
        }
        guard ingredientsAreValid(payload.ingredients), stepsAreValid(payload.steps ?? []),
              componentsAreValid(payload) else {
            throw ExchangePacketError.invalidPayload
        }
    }

    /// A payload built in-process never passed the decoder's partition gate, so check it here too: no
    /// partition, or one that matches the flat arrays exactly.
    private static func componentsAreValid(_ payload: SharedRecipePayload) -> Bool {
        guard let components = payload.components else { return true }
        return SharedRecipeComponent.isValidPartition(
            components, ingredientCount: payload.ingredients.count, stepCount: payload.steps?.count ?? 0
        )
    }

    private static func ingredientsAreValid(_ ingredients: [SharedRecipeIngredient]) -> Bool {
        ingredients.allSatisfy { ingredient in
            ingredient.quantity.isFinite && ingredient.quantity > 0 && ingredient.quantity <= 10_000
                && ingredient.protein >= 0 && ingredient.carbs >= 0 && ingredient.fat >= 0
                && (ingredient.alcohol ?? 0) >= 0 && (ingredient.fiber ?? 0) >= 0
                && ingredient.preciseMacrosAgreeWithWholeGrams
        }
    }

    private static func stepsAreValid(_ steps: [RecipeStep]) -> Bool {
        steps.allSatisfy { step in
            step.text.count <= 2_000 && (step.durationSeconds ?? 0) <= RecipeStep.maxDurationSeconds
        }
    }
}

/// Builds the single-day portable plan used by both the file-based Shortcut export and Messages.
/// It accepts a domain value only; repositories and collision/import policy remain in the app.
///
/// Both plans are one day, one session and lines of text, the shape every build since the first reads.
/// Since 2026-12-12 no line carries a weight (``ExchangeWorkoutLine/withoutWeights(_:)``): a weight in
/// the text became the friend's own weight in their guided run. A finished workout's weights travel
/// only when the sender includes them, beside the lines (``WorkoutPlanExchangePacket/weights``).
public nonisolated enum ExchangeWorkoutPlanBuilder {
    /// The sender label both plans carry. It names the app, never the person, and tells a friend's
    /// workout from a trainer's plan (``WorkoutPlanExchangePacket/sharedWorkout``).
    public static let senderLabel = "Fernlet"

    /// A finished workout to share, as a plan with no day. It takes only a name, a kind and the lines,
    /// so notes, effort, calories, heart rate and the date have no way in.
    ///
    /// - Parameters:
    ///   - id: The shared item's id, kept across sends of the same workout.
    ///   - name: The workout's name, cut to the length every build accepts.
    ///   - isActivity: Whether it is an activity rather than strength training.
    ///   - lines: The exercises, sets and reps. Any weight written in a line is removed.
    public static func finishedPlan(id: UUID, name: String, isActivity: Bool, lines: [String]) -> CoachPlan {
        let title = String(name.prefix(CoachPlanLimits.maxNameCharacters))
        let session = CoachSession(
            title: title,
            kind: isActivity ? SessionKind.cardio.rawValue : SessionKind.strength.rawValue,
            notes: nil,
            conditioning: lines.map { ExchangeWorkoutLine.withoutWeights($0) }.joined(separator: "\n"),
            exercises: []
        )
        return CoachPlan(planID: id, title: title, coachDisplayName: senderLabel, startPolicy: .onAccept,
                         days: [CoachPlanDay(dayIndex: 1, title: title, sessions: [session])])
    }

    /// A planned workout as a plan for its day: its lines without weights, and its notes as written. With no
    /// exercises the notes are its lines too, and only the lines lose their weights: the notes are the sender's words.
    public static func oneDayPlan(from workout: PlannedWorkout, dayKey: String) -> CoachPlan {
        let kind = workout.mode == .activity ? SessionKind.cardio.rawValue : SessionKind.strength.rawValue
        let conditioning = ExchangeWorkoutLine.withoutWeights(
            inText: workout.exercises.isEmpty ? workout.notes : workout.exercises)
        let session = CoachSession(
            title: workout.name,
            kind: kind,
            notes: workout.notes.isEmpty ? nil : workout.notes,
            conditioning: conditioning,
            exercises: []
        )
        let day = CoachPlanDay(dayIndex: 1, title: workout.name, sessions: [session])
        return CoachPlan(
            planID: workout.id,
            title: workout.name,
            coachDisplayName: senderLabel,
            startPolicy: .fixedDate(dayKey: dayKey),
            days: [day]
        )
    }
}

/// One recipe exchange file — a `.fernletrecipe`, a Shortcuts result, and the packet inside a
/// Messages card. Its wire keys and canonical hash intentionally remain unchanged from the app-target
/// implementation so existing `.fernletrecipe` files stay compatible.
///
/// **Three format versions.** A one-part recipe is version 1 (2026-09-24): byte-for-byte what every
/// earlier build wrote, hashed exactly as they hash it. A recipe made in parts — a salad and its
/// homemade dressing — is version 2: its payload carries the `components` partition. A version-1
/// reader could not keep that (it re-hashes the payload it decoded, without the unknown key, and would
/// call an honest file corrupt), so the version is the gate, and an older build refuses the file as a
/// format it does not know instead. The paste text and the mesh carry the same partition as an
/// ignorable key; they have no hash to break.
///
/// **Version 3 carries alcohol (2026-11-30).** A recipe made with wine, beer or a spirit states each
/// such line's grams of alcohol (`SharedRecipeIngredient/alcohol`) so the friend's copy counts the
/// same calories. Inside a hash that key has the partition's problem — a version-1 or version-2
/// reader would re-hash without it and call an honest file corrupt — so it has the partition's
/// answer: a recipe with any alcohol is version 3, in one part or in several (`components` is
/// optional under 3), and a build that predates it refuses the file as a format it does not know
/// ("This Fernlet item can't be opened"; the owner accepted that, 2026-11-30). Every recipe without
/// alcohol still goes out as version 1 or 2, byte for byte as before.
///
/// **The content-hash scheme is versioned with the format.** All three versions hash one way —
/// SHA-256 over `ExchangeCoder`'s canonical JSON of `RecipeHashInput` — and the pre-image carries the
/// packet's version, so a digest under one scheme can never verify a packet of another. Each version
/// may carry only its own shape: scheme 1's pre-image never holds `components` or alcohol, scheme 2's
/// always holds `components` and never alcohol, scheme 3's always holds alcohol, and ``decode(_:)``
/// refuses them crossed even when the hash verifies. So a recipe has exactly one valid version.
///
/// **No fractional grams (2026-09-29).** No version carries `SharedRecipeIngredient/preciseMacros`:
/// an older reader of scheme 1 or 2 would re-hash without that key and call an honest file corrupt,
/// and scheme 3 keeps the same rule rather than making a recipe's precision depend on whether it has
/// wine in it. The initializer strips it before hashing, and ``decode(_:)`` refuses a packet that
/// carries it. A file, Shortcut or Messages card therefore rounds a 3.4 g ingredient to 3 g; the paste
/// text and the mesh keep the fraction.
///
/// **Recipes it uses travel beside it (2026-12-12).** ``recipe`` never carries `subRecipes`, in any
/// version: an older reader would re-hash without them. They go in ``usedRecipes``, an optional key
/// outside the hashed recipe, which an older build ignores and still opens the whole flat recipe. So no
/// version was added for them, and a recipe that uses none is byte for byte what it was. When they
/// would take the packet past ``ExchangeLimits/maxRecipePacketBytes`` the packet goes without them.
///
/// **Step tags only under scheme 3 (2026-11-30).** A step's method, time range and heat are optional
/// keys an older reader's step does not know, so inside the hash they have the fractional grams'
/// problem. Under schemes 1 and 2 the initializer sends every step as a build before tags does
/// (`RecipeStep/strippedOfTags`: text and timer, a timer over four hours dropped), so those packets'
/// bytes and hash are what they were before tags, and the receiving app reads the tags again from the
/// step's words (`RecipeStepReader`); ``decode(_:)`` refuses a scheme 1 or 2 packet that carries them.
/// Scheme 3 (a recipe with alcohol) was never written by a build before tags, so it carries them,
/// timers of up to two days included, and the friend's copy cooks its alcohol off exactly as the
/// sender's does (owner 2026-11-30).
public nonisolated struct RecipeExchangePacket: Codable, Equatable, Sendable {
    public static let format = "fernlet.exchange.recipe"
    /// A one-part recipe: every packet written before 2026-09-24, and every one-part recipe since.
    public static let formatVersion = 1
    /// A recipe made in parts: the payload carries its `components` partition, hashed under scheme 2.
    public static let multipartFormatVersion = 2
    /// A recipe with alcohol in it, in one part or several: its lines carry their grams of alcohol,
    /// hashed under scheme 3. Used for no other recipe, so every packet without alcohol is unchanged.
    public static let alcoholFormatVersion = 3

    public var format: String
    public var formatVersion: Int
    public var packetID: UUID
    public var originContentID: UUID
    public var includesNotes: Bool
    public var recipe: SharedRecipePayload
    public var contentHash: String
    /// The saved recipes this one uses, for the receiver to keep as recipes of their own; nil, and no
    /// key on the wire, when it uses none or they would not fit.
    public var usedRecipes: RecipeExchangeUsedRecipes?

    /// A packet for `definition`.
    ///
    /// - Parameters:
    ///   - definition: The recipe, its used recipes' steps already in leading parts or not.
    ///   - foodItems: The foods of the recipe and of every recipe in `recipes`.
    ///   - includesNotes: False empties the notes, the used recipes' too.
    ///   - recipes: The recipe itself and every saved recipe it may use. Empty sends it alone.
    public init(recipe definition: RecipeDefinition, foodItems: [FoodItem], includesNotes: Bool,
                recipes: [RecipeDefinition] = []) throws {
        // Fractional grams are stripped BEFORE hashing: `RecipeHashInput` is frozen, and an older reader
        // re-hashes the payload it decoded — without the keys it does not know. Step tags too, except
        // under scheme 3 (a recipe with alcohol), which only builds that read tags understand: there
        // they travel so the friend's copy cooks its alcohol off exactly as the sender's does.
        // And the fibre counted at 2 kcal, which no version of the packet carries.
        let nested = ExchangeRecipePayloadBuilder.nestedPayload(for: definition, foodItems: foodItems, recipes: recipes).droppingFiber()
        var payload = nested.droppingPreciseMacros().droppingSubRecipes()
        if !payload.carriesAlcohol { payload = payload.droppingStepTags() }
        if !includesNotes { payload.notes = "" }
        format = Self.format
        formatVersion = Self.version(carrying: payload)
        packetID = definition.id
        originContentID = definition.id
        self.includesNotes = includesNotes && !payload.notes.isEmpty
        recipe = payload
        contentHash = try Self.hash(format: format, version: formatVersion, packetID: packetID,
                                    originContentID: originContentID, includesNotes: self.includesNotes, recipe: recipe)
        try ExchangeRecipePayloadValidator.validate(recipe)
        usedRecipes = try RecipeExchangeUsedRecipes.made(from: nested, includesNotes: includesNotes, packetHash: contentHash)
        if usedRecipes != nil, try ExchangeCoder.encode(self).count > ExchangeLimits.maxRecipePacketBytes { usedRecipes = nil }
    }

    public func encodedData() throws -> Data {
        let data = try ExchangeCoder.encode(self)
        guard data.count <= ExchangeLimits.maxRecipePacketBytes else { throw ExchangePacketError.tooLarge }
        return data
    }

    public static func decode(_ data: Data) throws -> RecipeExchangePacket {
        guard data.count <= ExchangeLimits.maxRecipePacketBytes else { throw ExchangePacketError.tooLarge }
        let packet = try ExchangeCoder.decode(RecipeExchangePacket.self, from: data)
        guard packet.format == format, Self.knownFormatVersions.contains(packet.formatVersion) else {
            throw ExchangePacketError.unsupportedFormat
        }
        let expected = try hash(format: packet.format, version: packet.formatVersion, packetID: packet.packetID,
                                originContentID: packet.originContentID, includesNotes: packet.includesNotes, recipe: packet.recipe)
        guard packet.contentHash == expected else { throw ExchangePacketError.invalidHash }
        guard packet.includesNotes == !packet.recipe.notes.isEmpty, packet.carriesItsVersionsShape,
              !packet.recipe.carriesPreciseMacros, !packet.recipe.carriesSubRecipes else {
            throw ExchangePacketError.invalidPayload
        }
        try ExchangeRecipePayloadValidator.validate(packet.recipe)
        try packet.usedRecipes?.validate(beside: packet)
        return packet
    }

    /// Every version ``decode(_:)`` reads; anything else is a format this build does not know.
    private static let knownFormatVersions: Set<Int> = [
        RecipeExchangePacket.formatVersion, RecipeExchangePacket.multipartFormatVersion,
        RecipeExchangePacket.alcoholFormatVersion
    ]

    /// The one version `payload` travels under: 3 when any line carries alcohol, else 2 when it is in
    /// parts, else 1. The initializer stamps it and ``decode(_:)`` holds a received packet to it.
    private static func version(carrying payload: SharedRecipePayload) -> Int {
        if payload.carriesAlcohol { return Self.alcoholFormatVersion }
        return payload.components == nil ? Self.formatVersion : Self.multipartFormatVersion
    }

    /// The packet's version is the one its recipe calls for. A version-1 packet carrying a partition,
    /// or a version-1 or version-2 packet carrying alcohol, would slip a key past an older reader's
    /// gate (it would then fail that reader's hash); a version-2 packet without parts, or a version-3
    /// packet without alcohol, is a recipe in the wrong format. None is something an honest sender
    /// writes, and refusing them leaves each recipe one valid encoding.
    private var carriesItsVersionsShape: Bool {
        formatVersion == Self.version(carrying: recipe)
            && (formatVersion == Self.alcoholFormatVersion || !recipe.carriesStepTags)
    }

    private static func hash(
        format: String, version: Int, packetID: UUID, originContentID: UUID,
        includesNotes: Bool, recipe: SharedRecipePayload
    ) throws -> String {
        let input = RecipeHashInput(format: format, version: version, packetID: packetID,
                                    originContentID: originContentID, includesNotes: includesNotes, recipe: recipe)
        return try ExchangeHasher.hexDigest(of: input)
    }
}

/// One weight the sender lifted, beside the line of the shared workout it belongs to.
public nonisolated struct ExchangeWorkoutWeight: Codable, Equatable, Sendable {
    /// The line it belongs to: its index in ``WorkoutPlanExchangePacket/SharedWorkout/lines``.
    public var line: Int
    /// The working weight, in ``unit``.
    public var weight: Double
    /// The weight's unit.
    public var unit: LoadUnit

    /// A weight for one line.
    public init(line: Int, weight: Double, unit: LoadUnit) {
        self.line = line
        self.weight = weight
        self.unit = unit
    }
}

/// One portable coach-plan exchange file. Its schema and canonical hash match the first file-based
/// Shortcut release exactly, enabling the shared core to read all already-exported plan files.
///
/// **Three format versions.** A plan without ``weights`` is version 1, byte for byte what
/// every earlier build wrote and reads. A finished workout whose sender included their weights is
/// version 2: an older reader would re-hash it without the key it doesn't know and call an honest file
/// corrupt, so the version turns it away as a format it doesn't know instead. Each version carries only
/// its own shape, and ``decode(_:)`` refuses them crossed even when the hash verifies, as
/// ``RecipeExchangePacket`` does.
///
/// **Version 3 carries structured exercises (2026-12-24).** A plan with a superset, a drop set, a switch, a
/// block, a backup, a coach's video, a description or a coach's weight (`CoachExercise/isStructured`), or with the id of the
/// coach who wrote it (`CoachPlan/coachID`), writes keys a version 1
/// or 2 reader would re-hash without, so it has a version of its own, and its plan's `schemaVersion` is 2.
/// It never carries ``weights``, what a sender lifted: those belong to a shared workout, whose exercises are
/// text. The weight a coach prescribes is the exercise's own key (`CoachExercise/weight`). The initializer
/// stamps the plan with the lowest `schemaVersion` that carries it, so a plan without structured exercises
/// still goes out as version 1, byte for byte as before.
public nonisolated struct WorkoutPlanExchangePacket: Codable, Equatable, Sendable {
    public static let format = "fernlet.exchange.workout-plan"
    /// A plan without weights: every packet written before 2026-12-12, and every one without since.
    public static let formatVersion = 1
    /// A shared workout that carries the sender's weights, hashed with them.
    public static let weightsFormatVersion = 2
    /// A plan with structured exercises or its coach's id (2026-12-24).
    public static let structuredFormatVersion = 3

    public var format: String
    public var formatVersion: Int
    public var packetID: UUID
    public var originContentID: UUID
    public var plan: CoachPlan
    /// What the sender lifted, when they chose to include it; nil, and no key, otherwise.
    public var weights: [ExchangeWorkoutWeight]?
    public var contentHash: String

    /// A workout one person shared with another: one session of plain lines, as
    /// ``ExchangeWorkoutPlanBuilder`` writes it.
    public struct SharedWorkout: Equatable, Sendable {
        /// The workout's name.
        public var name: String
        /// The session's kind.
        public var kind: SessionKind
        /// Its lines, trimmed, without weights: one an older build left in the text is removed here.
        public var lines: [String]
        /// A planned workout's notes; empty for a finished one.
        public var notes: String
    }

    /// The shared workout inside, or nil for a trainer's plan (several days or sessions, structured
    /// exercises, changes to planned workouts), which keeps the plan review.
    public var sharedWorkout: SharedWorkout? {
        // The label is the app's, not a person's; a plan that says which coach wrote it is never a friend's.
        guard plan.coachDisplayName == ExchangeWorkoutPlanBuilder.senderLabel, plan.coachID == nil, plan.edits.isEmpty,
              plan.newExercises.isEmpty, plan.days.count == 1, let day = plan.days.first, !day.isRestDay,
              day.sessions.count == 1, let session = day.sessions.first, session.exercises.isEmpty else { return nil }
        let lines = ExchangeWorkoutLine.lines(in: session.conditioning ?? "")
        guard !lines.isEmpty, lines.count <= WorkoutPlanRun.maximumLines else { return nil }
        let notes = session.notes ?? ""
        // Someone else's text, kept on the calendar and synced: past a plan's own limits it isn't a
        // workout this reads, and the plan review says what is too long.
        guard session.title.count <= CoachPlanLimits.maxNameCharacters,
              notes.count <= CoachPlanLimits.maxTextCharacters else { return nil }
        return SharedWorkout(name: session.title, kind: session.resolvedKind,
                             lines: lines.map { ExchangeWorkoutLine.withoutWeights($0) }, notes: notes)
    }

    /// ``plan``, with the weights an older build left in a shared workout's lines taken out, so an import
    /// that skips the review (a Shortcut) doesn't hand the sender's weights over either. A trainer's
    /// plan is unchanged.
    public var planWithoutLineWeights: CoachPlan {
        guard let shared = sharedWorkout else { return plan }
        var cleaned = plan
        cleaned.days[0].sessions[0].conditioning = shared.lines.filter { !$0.isEmpty }.joined(separator: "\n")
        return cleaned
    }

    /// Whether the sender's weights travel with it. The card and the composer say so.
    public var includesWeights: Bool { weights != nil }

    /// Whether the plan carries free-text session notes: the sender's own words, which ride inside the
    /// packet and are imported by the recipient (`ExchangeWorkoutPlanBuilder` copies a planned
    /// workout's notes into its session, and into `conditioning` when it lists no exercises).
    ///
    /// The Messages composer says "Notes included" on the workout's row and preview when this is true,
    /// so the sender knows before sending (tracker §2.6, 2026-10-18; the owner's pick "2a"); the card
    /// face shows the date and the session count only, never the notes. Derived from ``plan``, so it is
    /// neither encoded nor hashed: the wire is unchanged.
    public var includesNotes: Bool {
        plan.days.contains { day in day.sessions.contains { !($0.notes ?? "").isEmpty } }
    }

    /// A packet for `plan`. `weights` is nil, or empty, for a plan that carries none.
    public init(plan: CoachPlan, weights: [ExchangeWorkoutWeight]? = nil) throws {
        let carried = weights?.isEmpty == false ? weights : nil
        let plan = plan.atLowestSchemaVersion
        format = Self.format
        formatVersion = plan.needsStructuredVersion ? Self.structuredFormatVersion
            : carried == nil ? Self.formatVersion : Self.weightsFormatVersion
        packetID = plan.planID
        originContentID = plan.planID
        self.plan = plan
        self.weights = carried
        contentHash = try Self.hash(format: format, version: formatVersion, packetID: packetID,
                                    originContentID: originContentID, plan: plan, weights: carried)
        guard carriesItsVersionsShape else { throw ExchangePacketError.invalidPayload }
    }

    public func encodedData() throws -> Data {
        let data = try ExchangeCoder.encode(self)
        guard data.count <= ExchangeLimits.maxWorkoutPlanPacketBytes else { throw ExchangePacketError.tooLarge }
        return data
    }

    public static func decode(_ data: Data) throws -> WorkoutPlanExchangePacket {
        guard data.count <= ExchangeLimits.maxWorkoutPlanPacketBytes else { throw ExchangePacketError.tooLarge }
        let packet = try ExchangeCoder.decode(WorkoutPlanExchangePacket.self, from: data)
        guard packet.format == format,
              (formatVersion...structuredFormatVersion).contains(packet.formatVersion) else {
            throw ExchangePacketError.unsupportedFormat
        }
        let expected = try hash(format: packet.format, version: packet.formatVersion, packetID: packet.packetID,
                                originContentID: packet.originContentID, plan: packet.plan, weights: packet.weights)
        guard packet.contentHash == expected else { throw ExchangePacketError.invalidHash }
        guard packet.carriesItsVersionsShape else { throw ExchangePacketError.invalidPayload }
        return packet
    }

    /// Version 1 carries no weights; version 2 carries at least one, each on its own line of a shared
    /// workout, in line order, and a weight a person could have logged. Version 3 carries at least one
    /// structured exercise, or the coach's id, and no weights, and is the only one that may carry any.
    private var carriesItsVersionsShape: Bool {
        let isStructured = plan.needsStructuredVersion
        guard isStructured == (formatVersion == Self.structuredFormatVersion) else { return false }
        if isStructured { return weights == nil && plan.schemaVersion >= CoachPlan.structuredSchemaVersion }
        guard let weights else { return formatVersion == Self.formatVersion }
        guard formatVersion == Self.weightsFormatVersion, !weights.isEmpty,
              let lineCount = sharedWorkout?.lines.count, weights.count <= lineCount else { return false }
        var previous = -1
        for entry in weights {
            guard entry.line > previous, entry.line < lineCount, entry.weight.isFinite,
                  entry.weight > 0, entry.weight <= ExerciseResult.maxWeight else { return false }
            previous = entry.line
        }
        return true
    }

    private static func hash(
        format: String, version: Int, packetID: UUID, originContentID: UUID, plan: CoachPlan,
        weights: [ExchangeWorkoutWeight]?
    ) throws -> String {
        try ExchangeHasher.hexDigest(of: WorkoutPlanHashInput(format: format, version: version, packetID: packetID,
                                                               originContentID: originContentID, plan: plan,
                                                               weights: weights))
    }
}

/// Packet failures intentionally contain no persistence or UI policy, so both host processes can
/// reject invalid bytes before they consider opening a repository or showing a card.
public nonisolated enum ExchangePacketError: Error, Equatable {
    case tooLarge
    case unsupportedFormat
    case invalidHash
    case invalidPayload
    case invalidMessageURL
    case invalidCardMetadata
}

/// The packet kind bound into a versioned Messages envelope.
public nonisolated enum ExchangePacketKind: String, Codable, Equatable, Sendable {
    case recipe
    case workoutPlan
}

/// Bounded visual metadata for a rich message card. It is never used as import data; consumers
/// independently validate `packetData` and derive their canonical import preview from that packet.
public nonisolated struct ExchangeCardMetadata: Codable, Equatable, Sendable {
    public var kind: ExchangePacketKind
    public var title: String
    public var senderLabel: String?
    public var servings: Int?
    public var ingredientCount: Int?
    public var stepCount: Int?
    public var workoutCount: Int?
    public var durationMinutes: Int?
    /// The sender's suggested first day for a workout plan. It stays display-only until the
    /// recipient explicitly approves it in Fernlet's import review.
    public var scheduledStartDayKey: String?

    public static func recipe(from packet: RecipeExchangePacket) throws -> ExchangeCardMetadata {
        try ExchangeCardMetadata(kind: .recipe, title: packet.recipe.name, servings: packet.recipe.servings,
                                 ingredientCount: packet.recipe.ingredients.count,
                                 stepCount: packet.recipe.steps?.count)
    }

    public static func workoutPlan(
        from packet: WorkoutPlanExchangePacket,
        scheduledStartDayKey: String? = nil
    ) throws -> ExchangeCardMetadata {
        let sender = packet.plan.coachDisplayName.isEmpty ? nil : packet.plan.coachDisplayName
        return try ExchangeCardMetadata(kind: .workoutPlan, title: packet.plan.title, senderLabel: sender,
                                        workoutCount: packet.plan.sessionCount,
                                        scheduledStartDayKey: scheduledStartDayKey)
    }

    public init(
        kind: ExchangePacketKind, title: String, senderLabel: String? = nil, servings: Int? = nil,
        ingredientCount: Int? = nil, stepCount: Int? = nil,
        workoutCount: Int? = nil, durationMinutes: Int? = nil, scheduledStartDayKey: String? = nil
    ) throws {
        self.kind = kind
        self.title = title
        self.senderLabel = senderLabel
        self.servings = servings
        self.ingredientCount = ingredientCount
        self.stepCount = stepCount
        self.workoutCount = workoutCount
        self.durationMinutes = durationMinutes
        self.scheduledStartDayKey = scheduledStartDayKey
        try validate()
    }

    public func validate() throws {
        guard title.count <= ExchangeLimits.maxCardTitleCharacters,
              senderLabel?.count ?? 0 <= ExchangeLimits.maxCardSenderCharacters,
              countIsValid(servings), countIsValid(ingredientCount), countIsValid(stepCount),
              countIsValid(workoutCount), countIsValid(durationMinutes),
              scheduledStartDayKey.map(Self.isWellFormedDayKey) ?? true else {
            throw ExchangePacketError.invalidCardMetadata
        }
    }

    private func countIsValid(_ value: Int?) -> Bool {
        guard let value else { return true }
        return value >= 0 && value <= 10_000
    }

    private static func isWellFormedDayKey(_ value: String) -> Bool {
        guard value.utf8.count == 10 else { return false }
        let scalars = Array(value.unicodeScalars)
        guard scalars.count == 10, scalars[4] == "-", scalars[7] == "-" else { return false }
        for index in [0, 1, 2, 3, 5, 6, 8, 9] {
            guard CharacterSet.decimalDigits.contains(scalars[index]) else { return false }
        }
        return true
    }
}

/// The standalone, serverless `MSMessage.url` payload: one packet plus the bounded card that
/// describes it. It has a far smaller size budget than a file packet, so an item too large for a
/// card falls back to the `.fernletrecipe` / `.fernletplan` file workflow.
///
/// **Two wire versions, both read.** Version 2, written since 2026-09-24, nests the packet as raw
/// JSON in a small document that `ExchangeMessageWireV2` deflates and base64url-encodes once, and
/// carries no card — the receiver derives it. Version 1, written by the 2026-09-23 build, is this
/// type's own JSON (the packet base64'd into `packetData`, the card alongside) base64'd again into
/// the URL; a card already sitting in a conversation must keep opening, so it is still read. The
/// URL prefix picks the reader, and each reader accepts only its own encoding.
///
/// The stored properties are the decoded, validated value either way. `formatVersion` records the
/// wire an envelope came from or will be written to, and an envelope whose `formatVersion` is 1
/// still encodes exactly as the 2026-09-23 build did — the tests mint legacy bubbles that way; no
/// production path does. The `Codable` conformance IS the version-1 wire and must not change.
public nonisolated struct ExchangeMessageEnvelope: Codable, Equatable, Sendable {
    public static let format = "fernlet.exchange.message"
    /// The wire version this build writes.
    public static let formatVersion = 2
    /// The 2026-09-23 wire. Read, never written.
    public static let legacyFormatVersion = 1
    private static let legacyDataURLPrefix = "data:application/vnd.fernlet.exchange+json;base64,"

    public var format: String
    public var formatVersion: Int
    public var kind: ExchangePacketKind
    public var packetData: Data
    public var card: ExchangeCardMetadata
    /// A sender-supplied date suggestion, bound into the envelope but revalidated against the
    /// recipient's calendar immediately before any import.
    public var scheduledStartDayKey: String?

    public init(recipe packet: RecipeExchangePacket) throws {
        format = Self.format
        formatVersion = Self.formatVersion
        kind = .recipe
        packetData = try packet.encodedData()
        card = try ExchangeCardMetadata.recipe(from: packet)
        scheduledStartDayKey = nil
        try validate()
    }

    public init(
        workoutPlan packet: WorkoutPlanExchangePacket,
        scheduledStartDayKey: String? = nil
    ) throws {
        format = Self.format
        formatVersion = Self.formatVersion
        kind = .workoutPlan
        packetData = try packet.encodedData()
        card = try ExchangeCardMetadata.workoutPlan(from: packet, scheduledStartDayKey: scheduledStartDayKey)
        self.scheduledStartDayKey = scheduledStartDayKey
        try validate()
    }

    /// The wire bytes for this envelope's own version: a version-2 frame (at most
    /// ``ExchangeLimits/maxMessageFrameBytes``) or the version-1 JSON (at most
    /// ``ExchangeLimits/maxMessageEnvelopeBytes``). ``ExchangePacketError/tooLarge`` means the item
    /// needs a file instead of a card.
    public func encodedData() throws -> Data {
        try validate()
        guard formatVersion == Self.legacyFormatVersion else {
            return try ExchangeMessageWireV2.frame(document: ExchangeCoder.encode(currentDocument()))
        }
        let data = try ExchangeCoder.encode(self)
        guard data.count <= ExchangeLimits.maxMessageEnvelopeBytes else { throw ExchangePacketError.tooLarge }
        return data
    }

    public func messageURL() throws -> URL {
        let data = try encodedData()
        let urlText = formatVersion == Self.legacyFormatVersion
            ? Self.legacyDataURLPrefix + data.base64EncodedString()
            : ExchangeMessageWireV2.dataURLPrefix + ExchangeMessageWireV2.base64URLEncoded(data)
        guard urlText.utf8.count <= ExchangeLimits.maxMessageURLCharacters,
              let url = URL(string: urlText) else { throw ExchangePacketError.invalidMessageURL }
        return url
    }

    /// Reads either version's wire bytes. Version-1 JSON always opens with `{`; anything else must
    /// be a version-2 frame, whose own header check rejects it otherwise.
    public static func decode(_ data: Data) throws -> ExchangeMessageEnvelope {
        guard !data.isEmpty else { throw ExchangePacketError.invalidPayload }
        guard data.first == UInt8(ascii: "{") else { return try decodeCurrent(frame: data) }
        return try decodeLegacy(data)
    }

    /// Reads a card's URL. The prefix picks the version, and each version's reader accepts only its
    /// own encoding — version-2 base64url behind the version-2 prefix, version-1 JSON in standard
    /// base64 behind the version-1 prefix — so no URL has two readings.
    public static func decode(messageURL: URL) throws -> ExchangeMessageEnvelope {
        let text = messageURL.absoluteString
        guard text.utf8.count <= ExchangeLimits.maxMessageURLCharacters else { throw ExchangePacketError.invalidMessageURL }
        if text.hasPrefix(ExchangeMessageWireV2.dataURLPrefix) {
            let body = String(text.dropFirst(ExchangeMessageWireV2.dataURLPrefix.count))
            return try decodeCurrent(frame: ExchangeMessageWireV2.base64URLDecoded(body))
        }
        guard text.hasPrefix(legacyDataURLPrefix) else { throw ExchangePacketError.invalidMessageURL }
        let encoded = String(text.dropFirst(legacyDataURLPrefix.count))
        guard let data = Data(base64Encoded: encoded) else { throw ExchangePacketError.invalidMessageURL }
        return try decodeLegacy(data)
    }

    private static func decodeLegacy(_ data: Data) throws -> ExchangeMessageEnvelope {
        guard data.count <= ExchangeLimits.maxMessageEnvelopeBytes else { throw ExchangePacketError.tooLarge }
        let envelope = try ExchangeCoder.decode(ExchangeMessageEnvelope.self, from: data)
        guard envelope.formatVersion == legacyFormatVersion else { throw ExchangePacketError.invalidPayload }
        try envelope.validate()
        return envelope
    }

    /// Bounded inflate first (``ExchangeMessageWireV2``), then the document, then the ordinary
    /// initializer — which re-validates the nested packet through its own `decode`, hash included,
    /// and derives the card from it.
    private static func decodeCurrent(frame: Data) throws -> ExchangeMessageEnvelope {
        let bytes = try ExchangeMessageWireV2.document(fromFrame: frame)
        let document = try ExchangeCoder.decode(ExchangeMessageDocument.self, from: bytes)
        guard document.format == format, document.formatVersion == formatVersion else {
            throw ExchangePacketError.unsupportedFormat
        }
        switch (document.recipe, document.workoutPlan) {
        case (let recipe?, nil):
            guard document.scheduledStartDayKey == nil else { throw ExchangePacketError.invalidPayload }
            return try ExchangeMessageEnvelope(recipe: recipe)
        case (nil, let plan?):
            return try ExchangeMessageEnvelope(workoutPlan: plan, scheduledStartDayKey: document.scheduledStartDayKey)
        default:
            throw ExchangePacketError.invalidPayload
        }
    }

    /// The version-2 document for this envelope's already-validated packet.
    private func currentDocument() throws -> ExchangeMessageDocument {
        switch try validatedPayload() {
        case .recipe(let packet):
            return ExchangeMessageDocument(format: Self.format, formatVersion: Self.formatVersion,
                                           recipe: packet, workoutPlan: nil, scheduledStartDayKey: nil)
        case .workoutPlan(let packet):
            return ExchangeMessageDocument(format: Self.format, formatVersion: Self.formatVersion, recipe: nil,
                                           workoutPlan: packet, scheduledStartDayKey: scheduledStartDayKey)
        }
    }

    public func validatedPayload() throws -> ExchangeMessagePayload {
        switch kind {
        case .recipe: return .recipe(try RecipeExchangePacket.decode(packetData))
        case .workoutPlan: return .workoutPlan(try WorkoutPlanExchangePacket.decode(packetData))
        }
    }

    public func canonicalCardMetadata() throws -> ExchangeCardMetadata {
        switch try validatedPayload() {
        case .recipe(let packet): return try .recipe(from: packet)
        case .workoutPlan(let packet):
            return try .workoutPlan(from: packet, scheduledStartDayKey: scheduledStartDayKey)
        }
    }

    private func validate() throws {
        guard format == Self.format,
              formatVersion == Self.formatVersion || formatVersion == Self.legacyFormatVersion,
              !packetData.isEmpty, card.kind == kind else { throw ExchangePacketError.invalidPayload }
        guard packetData.count <= packetByteLimit else { throw ExchangePacketError.tooLarge }
        try card.validate()
        let canonicalCard = try canonicalCardMetadata()
        guard card == canonicalCard,
              kind == .workoutPlan || scheduledStartDayKey == nil else {
            throw ExchangePacketError.invalidPayload
        }
    }

    /// Version 1 packed the packet into a URL-sized envelope; version 2 carries any packet the
    /// review inbox accepts, and the frame bound then decides whether it compresses small enough.
    private var packetByteLimit: Int {
        formatVersion == Self.legacyFormatVersion
            ? ExchangeLimits.maxMessageEnvelopeBytes
            : ExchangeLimits.maxMessagePacketBytes
    }
}

/// The JSON document a version-2 Messages frame deflates.
///
/// The packet travels as raw JSON under the key named for its kind — exactly one of `recipe` and
/// `workoutPlan` — rather than as base64 bytes inside a string, which is what version 1 paid a
/// second base64 pass for. There is deliberately no card: the receiver derives it from the packet
/// (version 1 carried one only to reject it when it disagreed). `scheduledStartDayKey` is the
/// envelope's one field of its own, and only a workout plan may carry it.
///
/// Decoded only after ``ExchangeMessageWireV2`` has bounded the inflate, and a nested packet decoded
/// here is not yet trusted: ``ExchangeMessageEnvelope`` re-encodes it canonically and runs it
/// through the packet type's own `decode` — bounds, format version and content hash — before the
/// envelope exists. The field set is part of the version-2 wire; changing it needs a version 3.
private nonisolated struct ExchangeMessageDocument: Codable {
    var format: String
    var formatVersion: Int
    var recipe: RecipeExchangePacket?
    var workoutPlan: WorkoutPlanExchangePacket?
    var scheduledStartDayKey: String?
}

/// The decoded, fully validated contents of an ``ExchangeMessageEnvelope``.
///
/// Produced only by ``ExchangeMessageEnvelope/validatedPayload()``, which re-decodes the inner
/// `packetData` through the packet type's own `decode` — so holding a value of this type means the
/// nested packet already passed its size, format-version, and content-hash checks. The case set
/// mirrors ``ExchangePacketKind`` one-for-one; adding a kind means adding a case here.
public nonisolated enum ExchangeMessagePayload: Equatable, Sendable {
    case recipe(RecipeExchangePacket)
    case workoutPlan(WorkoutPlanExchangePacket)
}

/// The single JSON encode/decode seam for every exchange packet and envelope in this file.
///
/// Pins the *canonical* encoding the wire format depends on: `.sortedKeys` makes key order a
/// function of the key names alone, and `.withoutEscapingSlashes` keeps text byte-identical across
/// encodes. Both flags are load-bearing rather than cosmetic — `ExchangeHasher` digests the bytes
/// this produces, so a re-encode of the same value must reproduce them exactly or every previously
/// issued `contentHash` stops verifying. Dates are deliberately absent from these types, which is
/// why no date strategy is set here (the Messages inbox/catalog coders, which do carry dates, pin
/// `.iso8601` themselves).
nonisolated enum ExchangeCoder {
    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}

/// Computes the lowercase-hex SHA-256 `contentHash` both packet types carry.
///
/// Integrity, not authentication: an unkeyed digest detects a truncated or edited file, but proves
/// nothing about who produced it (signing/trust lives in the `Proximity` subtree). The digest is
/// taken over `ExchangeCoder`'s canonical bytes, so its stability is exactly that encoder's
/// stability, and the lowercase `%02x` formatting is itself part of the wire value — `contentHash`
/// is compared as a string on decode.
nonisolated enum ExchangeHasher {
    static func hexDigest<T: Encodable>(of value: T) throws -> String {
        let data = try ExchangeCoder.encode(value)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// The frozen pre-image of ``RecipeExchangePacket/contentHash``, under all three content-hash schemes.
///
/// A separate type from the packet purely so the hash covers every field *except* the hash itself.
/// Its field set, names, and types are **frozen**: they are encoded by `ExchangeCoder` and
/// digested by `ExchangeHasher`, so adding, removing, renaming, or retyping a property here
/// changes the digest of already-exported `.fernletrecipe` files, which then fail
/// ``ExchangePacketError/invalidHash`` on decode. Note `version` maps to the packet's
/// `formatVersion` — that name difference is likewise part of the frozen encoding.
///
/// **Scheme 1** (`version: 1`, a one-part recipe) is exactly what every earlier build computes: the
/// `recipe` then has no `components`, so it encodes byte-for-byte as it always has — pinned by
/// literal pre-images in `ExchangeMessageEnvelopeV2Tests`. **Scheme 2** (`version: 2`, 2026-09-24) is
/// the same construction with the recipe's `components` partition inside it. **Scheme 3**
/// (`version: 3`, 2026-11-30) is the same construction again for a recipe with alcohol: each such
/// line's `alcohol` is inside it, and `components` when the recipe is in parts. The version in the
/// pre-image is what keeps any scheme from verifying another's packets. Nothing was added to this
/// type for scheme 3: the key lives on `SharedRecipeIngredient`, absent from every line without
/// alcohol, so schemes 1 and 2 encode exactly the bytes they always did.
private nonisolated struct RecipeHashInput: Codable {
    var format: String
    var version: Int
    var packetID: UUID
    var originContentID: UUID
    var includesNotes: Bool
    var recipe: SharedRecipePayload
}

/// The frozen pre-image of ``WorkoutPlanExchangePacket/contentHash``.
///
/// Same contract as `RecipeHashInput`: everything the packet carries except `contentHash`, with a
/// field set frozen because it *is* the hashed encoding. It transitively freezes `CoachPlan`'s own
/// coding keys too, since the whole plan is nested inside the digest — plan files exported by the
/// first Shortcut release must keep verifying.
private nonisolated struct WorkoutPlanHashInput: Codable {
    var format: String
    var version: Int
    var packetID: UUID
    var originContentID: UUID
    var plan: CoachPlan
    /// Version 2 only. Nil writes no key, so a version-1 digest is what it was before weights. Version 3
    /// adds nothing here: its keys live on `CoachPlan` and `CoachExercise`, absent from every plan without them.
    var weights: [ExchangeWorkoutWeight]?
}
