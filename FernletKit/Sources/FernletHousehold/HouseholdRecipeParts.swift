// HouseholdRecipeParts.swift
// FernletHousehold
//
// A recipe taken apart, each part with a short digest (household step 2d). The three-way rule (`HouseholdRecipeMerge`)
// decides part by part, so a corrected food and a new name, made on two devices, are both kept.
//
// EVERY field a row carries is in the digest of some part; what never travels (the private notes, a picture's link, when a
// label was scanned) is in none. Ids of lines and steps are left out: they are made anew at each save. Step tags are read
// from the words where a step has none, as the app's own background reading does, so that it changes no digest. A LATER BUILD MAY READ THEM
// OTHERWISE: a row carries its steps' tags as they were read when it was written, and a copy whose steps nobody tagged by hand is
// held against an older digest by its words alone (`words`).
//
// FROZEN: digests travel inside rows (`earlier`, `times`), so a changed byte makes every book look changed to every device.

import FernletCrypto
import FernletDomainModel
import Foundation

/// One part of a recipe.
public nonisolated enum HouseholdPartKey: Hashable, Sendable {
    /// The name.
    case name
    /// How many servings.
    case servings
    /// The ingredient lines: what they point at and how much.
    case lines
    /// The steps with their timers and tags.
    case steps
    /// What it makes.
    case makes
    /// The web page's part of a saved web recipe.
    case page
    /// One food of the person's own that a line points at.
    case food(UUID)
    /// One recipe that travels inside this one.
    case block(UUID)

    /// The key as a row and the ledger write it (frozen).
    var token: String {
        switch self {
        case .name: "name"
        case .servings: "servings"
        case .lines: "lines"
        case .steps: "steps"
        case .makes: "makes"
        case .page: "page"
        case .food(let id): "f/" + HouseholdItemID(uuid: id).hex
        case .block(let id): "b/" + HouseholdItemID(uuid: id).hex
        }
    }

    /// Reads a key back; `nil` for one this build does not know.
    init?(token: String) {
        switch token {
        case "name": self = .name
        case "servings": self = .servings
        case "lines": self = .lines
        case "steps": self = .steps
        case "makes": self = .makes
        case "page": self = .page
        default:
            guard let id = HouseholdHex.bytes(String(token.dropFirst(2))).flatMap({ HouseholdItemID($0) }) else { return nil }
            if token.hasPrefix("f/") { self = .food(id.uuid) } else if token.hasPrefix("b/") { self = .block(id.uuid) } else { return nil }
        }
    }

    /// The parts every recipe has, in the order they are listed.
    static let ofEveryRecipe: [HouseholdPartKey] = [.name, .servings, .lines, .steps, .makes, .page]
}

/// The digest of one part, whole, and without what an older Fernlet drops when it writes the book back
/// (`HouseholdRecipeOlderBuilds`).
public nonisolated struct HouseholdPartDigest: Hashable, Sendable {
    /// Everything in the part: 16 hex characters.
    let full: String
    /// The same without what an older Fernlet drops.
    let loose: String
    /// The same with the words of its steps and not their tags, which a later build may read otherwise.
    let words: String

    /// The digest as a row and the ledger write it (frozen): one, two or all three, where they differ.
    var token: String {
        if words != loose { return [full, loose, words].joined(separator: "~") }
        return full == loose ? full : full + "~" + loose
    }

    init(full: String, loose: String, words: String? = nil) {
        self.full = full
        self.loose = loose
        self.words = words ?? loose
    }

    /// Reads a digest back.
    init?(token: some StringProtocol) {
        let pieces = token.split(separator: "~", omittingEmptySubsequences: false)
        guard let first = pieces.first, pieces.count <= 3, pieces.allSatisfy({ HouseholdTextDigest(hex: String($0)) != nil }) else { return nil }
        full = String(first)
        loose = String(pieces.count > 1 ? pieces[1] : first)
        words = String(pieces.last ?? first)
    }
}

/// A part as it was once: what an old copy is known by.
public nonisolated struct HouseholdPartEntry: Hashable, Sendable {
    /// Which part.
    let key: HouseholdPartKey
    /// Its digest then.
    let digest: HouseholdPartDigest

    /// The entry as a row and the ledger write it (frozen).
    var token: String { key.token + ":" + digest.token }

    init(key: HouseholdPartKey, digest: HouseholdPartDigest) {
        self.key = key
        self.digest = digest
    }

    /// Reads an entry back.
    init?(token: String) {
        let pieces = token.split(separator: ":")
        guard pieces.count == 2, let key = HouseholdPartKey(token: String(pieces[0])), let digest = HouseholdPartDigest(token: pieces[1]) else { return nil }
        self.init(key: key, digest: digest)
    }
}

/// A recipe's parts, by key.
public nonisolated struct HouseholdRecipeParts: Equatable, Sendable {
    /// How much of what an older Fernlet drops a part of a book's copy still has.
    enum Bareness: Equatable {
        /// Something of it: whoever wrote the copy knows it, so what is missing was taken out.
        case kept
        /// Nothing: it may have been dropped, and only the rest is compared.
        case bare
        /// Nothing at all is left of the part: it was dropped whole.
        case dropped
        /// Its steps hold no tag but what their words read as: another build may read them otherwise, so the words alone are compared.
        case read
    }

    /// The digests.
    private(set) var digests: [HouseholdPartKey: HouseholdPartDigest] = [:]
    /// The parts with nothing in them that an older Fernlet drops. Not written down: asked only of a book's copy.
    private var bareness: [HouseholdPartKey: Bareness] = [:]

    /// No parts.
    init() {}

    /// Takes `content` apart. It has to be in one piece (``HouseholdRecipeContent/inOnePiece()``).
    init(_ content: HouseholdRecipeContent) {
        let recipe = content.recipe, isBare = HouseholdRecipeOlderBuilds.isBare(recipe)
        digests = [.name: .plain(Self.folded(recipe.name)), .servings: .plain(Self.number(Double(max(recipe.servings, 0)))),
                   .lines: Self.lines(recipe.ingredients), .steps: Self.steps(recipe.steps), .makes: Self.makes(recipe.makes),
                   .page: Self.page(recipe.webImport)]
        if isBare {
            bareness = [.lines: .bare, .page: .bare, .steps: recipe.steps?.isEmpty == false ? .bare : .dropped, .makes: .dropped]
        } else if Self.isOnlyRead(recipe.steps) {
            bareness[.steps] = .read
        }
        for food in content.foods where !food.source.isBundledReference && !food.isRecipeFood {
            digests[.food(food.id)] = Self.food(food)
            if HouseholdRecipeOlderBuilds.isBare(food) { bareness[.food(food.id)] = .bare }
        }
        for block in content.blocks {
            digests[.block(block.id)] = Self.block(block)
            if HouseholdRecipeOlderBuilds.isBare(block) { bareness[.block(block.id)] = .bare } else if Self.isOnlyRead(block.steps) { bareness[.block(block.id)] = .read }
        }
    }

    /// The digest of a part.
    subscript(_ key: HouseholdPartKey) -> HouseholdPartDigest? {
        get { digests[key] }
        set { digests[key] = newValue }
    }

    /// The entries of these parts.
    var entries: [HouseholdPartEntry] { digests.map { HouseholdPartEntry(key: $0.key, digest: $0.value) } }

    /// Whether this copy's part says what `known` did, as far as an older Fernlet leaves it to be told.
    func says(_ key: HouseholdPartKey, _ known: HouseholdPartDigest) -> Bool {
        guard let mine = digests[key] else { return false }
        switch bareness[key] ?? .kept {
        case .kept: return mine.full == known.full
        case .bare: return mine.full == known.full || mine.loose == known.loose
        case .dropped: return true
        case .read: return mine.full == known.full || mine.words == known.words
        }
    }

    /// The parts these two differ in, whole, among those both have or only this one has.
    func differing(from other: HouseholdRecipeParts) -> [HouseholdPartEntry] {
        entries.filter { other.digests[$0.key]?.full != $0.digest.full }
    }
}

extension HouseholdRecipeParts: Codable {
    /// Read from its tokens. An entry a later build wrote is passed over.
    public init(from decoder: Decoder) throws {
        let tokens = try decoder.singleValueContainer().decode([String: String].self)
        for (key, digest) in tokens {
            if let key = HouseholdPartKey(token: key), let digest = HouseholdPartDigest(token: digest) { digests[key] = digest }
        }
    }

    /// Written as tokens by token.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Dictionary(digests.map { ($0.key.token, $0.value.token) }, uniquingKeysWith: { first, _ in first }))
    }
}

// MARK: - The bytes

extension HouseholdPartDigest {
    /// A part an older Fernlet keeps whole.
    static func plain(_ bytes: Data) -> HouseholdPartDigest { HouseholdPartDigest(whole: bytes, withoutDropped: bytes) }

    init(whole: Data, withoutDropped: Data, withoutTags: Data? = nil) {
        self.init(full: Self.hex(whole), loose: Self.hex(withoutDropped), words: withoutTags.map(Self.hex))
    }

    private static func hex(_ bytes: Data) -> String {
        HouseholdHex.string(Data(HouseholdDigest.full(FernletCryptoPurpose.Hash.householdRecipeV1, [Data([0x08]), bytes]).prefix(HouseholdTextDigest.byteCount)))
    }
}

extension HouseholdRecipeParts {
    private static func block(_ recipe: RecipeDefinition) -> HouseholdPartDigest {
        let pieces = [HouseholdPartDigest.plain(folded(recipe.name)), .plain(number(Double(max(recipe.servings, 0)))), lines(recipe.ingredients),
                      steps(recipe.steps), makes(recipe.makes), page(recipe.webImport)]
        // Without the steps and what it makes: an older Fernlet drops both.
        let kept = [pieces[0], pieces[1], pieces[2], pieces[5]]
        // With the steps' words: their tags are read again where they have none.
        let words = [pieces[0].full, pieces[1].full, pieces[2].full, pieces[3].loose, pieces[4].full, pieces[5].full]
        return HouseholdPartDigest(whole: Data(pieces.map(\.full).joined().utf8), withoutDropped: Data(kept.map(\.loose).joined().utf8),
                                   withoutTags: Data(words.joined().utf8))
    }

    /// Whether these steps say nothing but what their words read as here: nobody set a time, a method or a heat of their own.
    private static func isOnlyRead(_ steps: [RecipeStep]?) -> Bool {
        guard let steps, !steps.isEmpty else { return false }
        let read = RecipeStepReader.filled(steps.map { RecipeStep(id: $0.id, text: $0.text) })
        return zip(steps, read).allSatisfy { step, read in
            (step.durationSeconds == nil || (step.durationSeconds == read.durationSeconds && step.durationUpToSeconds == read.durationUpToSeconds))
                && (step.method == nil || step.method == read.method) && (step.heat == nil || step.heat == read.heat)
        }
    }

    private static func lines(_ lines: [RecipeIngredient]) -> HouseholdPartDigest {
        var loose = HouseholdByteWriter()
        for line in lines { loose.appendData(HouseholdItemID(uuid: line.foodItemId).bytes + number(line.quantity) + folded(line.unit)) }
        guard lines.contains(where: { $0.householdMeasure != nil }) else { return .plain(loose.bytes) }
        var whole = loose
        for line in lines { whole.appendData(line.householdMeasure.map { number($0.gramsPerUnit) + folded($0.label) } ?? Data()) }
        return HouseholdPartDigest(whole: whole.bytes, withoutDropped: loose.bytes)
    }

    private static func steps(_ steps: [RecipeStep]?) -> HouseholdPartDigest {
        var whole = HouseholdByteWriter(), loose = HouseholdByteWriter()
        for step in RecipeStepReader.filled(steps ?? []) {
            whole.appendData(folded(step.text))
            whole.appendData(number(Double(step.durationSeconds ?? -1)) + number(Double(step.durationUpToSeconds ?? -1)))
            whole.appendData(json(step.method))
            whole.appendData(json(step.heat))
            loose.appendData(folded(step.text))
        }
        return HouseholdPartDigest(whole: whole.bytes, withoutDropped: loose.bytes)
    }

    private static func makes(_ makes: RecipeYield?) -> HouseholdPartDigest {
        .plain(makes.map { number($0.quantity) + folded($0.unit) } ?? Data())
    }

    private static func page(_ page: RecipeWebImport?) -> HouseholdPartDigest {
        guard let page else { return .plain(Data()) }
        var loose = HouseholdByteWriter()
        loose.appendData(folded(HouseholdLinkCleaning.cleaned(page.sourceURLString)))
        for line in page.ingredientLines { loose.appendData(folded(line)) }
        loose.appendData(grams(page.macros))
        loose.appendData(json(page.micronutrients))
        var whole = loose
        for count in [page.uncountedIngredientLines, page.estimatedIngredientLines, page.macros.alcohol] {
            whole.appendData(number(Double(count ?? -1)))
        }
        return HouseholdPartDigest(whole: whole.bytes, withoutDropped: loose.bytes)
    }

    /// What one food says, in a recipe or by itself (frozen: it is in rows).
    static func food(_ food: FoodItem) -> HouseholdPartDigest {
        var loose = HouseholdByteWriter()
        loose.appendData(folded(food.name))
        loose.appendData(number(food.servingSize) + folded(food.servingUnit))
        loose.appendData(grams(food.macros))
        loose.appendData(json(food.micronutrients))
        loose.appendData(folded(food.brandSource ?? ""))
        loose.appendData(folded(food.sourceURL.map { HouseholdLinkCleaning.cleaned($0).absoluteString } ?? ""))
        var whole = loose
        whole.appendData(number(Double(food.macros.alcohol)))
        whole.appendData(json(food.preciseMacros))
        whole.appendData(folded(food.barcode ?? ""))
        whole.appendData(folded(food.servingDescription ?? ""))
        for portion in food.portions {
            whole.appendData(number(portion.amount) + number(portion.gramWeight) + folded(portion.unit))
            whole.appendData(folded(portion.description ?? ""))
        }
        return HouseholdPartDigest(whole: whole.bytes, withoutDropped: loose.bytes)
    }

    private static func grams(_ macros: Macros) -> Data {
        [macros.protein, macros.carbs, macros.fat].reduce(into: Data()) { $0 += number(Double($1)) }
    }

    /// A small value by its own keys, sorted; nothing for none.
    private static func json(_ value: (some Encodable)?) -> Data {
        guard let value, let object = try? HouseholdRecipeCoding.encoder().encode([value]) else { return Data() }
        return object
    }

    private static func number(_ value: Double) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendUInt64((value == 0 ? 0 : value).bitPattern)
        return writer.bytes
    }

    private static func folded(_ text: String) -> Data {
        Data(text.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.utf8)
    }
}
