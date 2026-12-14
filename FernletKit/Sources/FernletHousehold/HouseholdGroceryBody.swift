// HouseholdGroceryBody.swift
// FernletHousehold
//
// The body of a grocery row (household step 3c): a joint `grocery` row on Everyone's, or a `just-you` row in the person's own
// drawer. One JSON object, kept as it was read, so that a key a later Fernlet added is carried through a tick made here. A row
// is ONE THING FOR ONE DINNER, or one typed thing: the last change to it wins whole.
//
// KEYS (frozen; they are inside rows):
//   name       the thing: a catalog food's frozen name, a line as a page wrote it, or what somebody typed
//   quantity   a number, with
//   unit       its unit: a `RecipeUnit` token, or the word a recipe's line was chosen by ("medium"), and
//   grams      what it all weighs, where the recipe page says so beside that word
//   text       the amount as somebody typed it, instead of those three
//   added      when it was added, in whole MINUTES since 1970, and nothing finer: for the order of the list only
//   position   its place among what was added to the same list in that minute: the numbers of Everyone's say nothing of Just you
//   ticked     true while it is in the basket; left out otherwise
//   batch      for a dinner: an id the things of one "add this dinner" share (hex)
//   dinner     for a dinner: {"recipe": item (hex), "name": its name, "for": servings}
//
// ON A JOINT ROW `dinner` is there only for a recipe that is in the household at that moment (the owner's pick of 2026-12-13: a
// dinner that is just yours is not named under a line everyone sees). `HouseholdGroceryWriting` is the one door to a joint row,
// and takes it off everything else.

import FernletDomainModel
import Foundation

/// The dinner a grocery row is for.
nonisolated struct HouseholdGroceryFor: Hashable, Sendable {
    /// The recipe's item in the household, or its own id for one that is not in it.
    var recipe: HouseholdItemID
    /// Its name.
    var name: String
    /// How many servings it was added for.
    var cookFor: Int?
}

/// The body of a grocery row: the JSON object as it was read, and what this build reads out of it.
nonisolated struct HouseholdGroceryBody: Equatable, Sendable {
    /// The longest body that is read: a thing to buy is a few words.
    static let maxBytes = 16 * 1024
    /// The longest name: a line of a web recipe.
    static let maxNameCharacters = SharedRecipeLimits.maxIngredientLineCharacters
    /// The longest typed amount.
    static let maxTextCharacters = SharedRecipeLimits.maxUnitCharacters
    /// The largest number an amount is read with.
    static let maxQuantity = HouseholdRecipeReceiving.maxQuantity
    /// The last position there is.
    static let maxPosition = 9_999
    /// The last minute there is (the year 2286): a larger number is no date.
    static let maxMinute: Int64 = 166_666_666

    /// The object. A key this build does not know stays in it.
    private(set) var raw: [String: JSONValue]

    /// The keys (see the head of this file).
    enum Key: String, CaseIterable {
        case name, quantity, unit, grams, text, added, position, ticked, batch, dinner
    }

    /// A new body.
    init(name: String, amount: HouseholdGroceryAmount, minute: Int64, position: Int, batch: HouseholdItemID? = nil, dinner: HouseholdGroceryFor? = nil) {
        raw = [:]
        raw[Key.added.rawValue] = .integer(min(max(minute, 0), Self.maxMinute))
        raw[Key.position.rawValue] = .integer(Int64(min(max(position, 0), Self.maxPosition)))
        if let batch { raw[Key.batch.rawValue] = .string(batch.hex) }
        self.name = name
        self.amount = amount
        self.dinner = dinner
    }

    /// Reads a body, or `nil` for what is none: too large, not an object, or without a name.
    init?(decoding bytes: Data) {
        guard bytes.count <= Self.maxBytes, let object = try? JSONDecoder().decode([String: JSONValue].self, from: bytes) else { return nil }
        raw = object
        guard !name.isEmpty else { return nil }
    }

    /// The same thing at `position` of another list, with every key it has: a row of Everyone's as it goes on Just you.
    func placed(at position: Int) -> HouseholdGroceryBody {
        var body = self
        body.raw[Key.position.rawValue] = .integer(Int64(min(max(position, 0), Self.maxPosition)))
        return body
    }

    /// The same thing as a row of Everyone's, at `position` there: what this build knows of it and nothing else. A key a later
    /// Fernlet put on a row of Just you may be private, and this build can't know.
    func forEveryones(position: Int) -> HouseholdGroceryBody {
        var body = HouseholdGroceryBody(name: name, amount: amount, minute: minute, position: position, batch: batch, dinner: dinner)
        body.isTicked = isTicked
        return body
    }

    /// The bytes of the body: sorted keys, so that the same body is the same bytes. `nil` when they are too many to be read.
    func encoded() -> Data? {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw), bytes.count <= Self.maxBytes else { return nil }
        return bytes
    }

    // MARK: - What it says

    /// The thing, on one line and bounded: anybody in the household may have written it.
    var name: String {
        get { text(.name).map { Self.line($0, Self.maxNameCharacters) } ?? "" }
        set { raw[Key.name.rawValue] = .string(Self.line(newValue, Self.maxNameCharacters)) }
    }

    /// How much.
    var amount: HouseholdGroceryAmount {
        get {
            if let quantity = number(.quantity), quantity > 0 {
                return .measure(quantity, unit: Self.line(text(.unit) ?? "", Self.maxTextCharacters), grams: number(.grams).flatMap { $0 > 0 ? $0 : nil })
            }
            let typed = Self.line(text(.text) ?? "", Self.maxTextCharacters)
            return typed.isEmpty ? .none : .text(typed)
        }
        set {
            for key in [Key.quantity, .unit, .grams, .text] { raw[key.rawValue] = nil }
            switch newValue {
            case .none: break
            case .text(let typed):
                let typed = Self.line(typed, Self.maxTextCharacters)
                if !typed.isEmpty { raw[Key.text.rawValue] = .string(typed) }
            case .measure(let quantity, let unit, let grams):
                guard quantity.isFinite, quantity > 0 else { break }
                raw[Key.quantity.rawValue] = Self.number(quantity)
                raw[Key.unit.rawValue] = .string(Self.line(unit, Self.maxTextCharacters))
                if let grams, grams.isFinite, grams > 0 { raw[Key.grams.rawValue] = Self.number(grams) }
            }
        }
    }

    /// Whether it is in the basket.
    var isTicked: Bool {
        get { raw[Key.ticked.rawValue] == .bool(true) }
        set { raw[Key.ticked.rawValue] = newValue ? .bool(true) : nil }
    }

    /// When it was added, in minutes since 1970.
    var minute: Int64 { whole(.added, upTo: Self.maxMinute) }
    /// Its place among what was added with it.
    var position: Int { Int(whole(.position, upTo: Int64(Self.maxPosition))) }
    /// What the things of one dinner share; `nil` for a typed thing.
    var batch: HouseholdItemID? { text(.batch).flatMap(Self.item) }

    /// The dinner it names.
    var dinner: HouseholdGroceryFor? {
        get {
            guard case .object(let object)? = raw[Key.dinner.rawValue], case .string(let hex)? = object["recipe"], let recipe = Self.item(hex),
                  case .string(let said)? = object["name"] else { return nil }
            let name = Self.line(said, SharedRecipeLimits.maxNameCharacters)
            guard !name.isEmpty else { return nil }
            var cookFor: Int?
            if case .integer(let servings)? = object["for"], (1 ... Int64(SharedRecipeLimits.maxServings)).contains(servings) { cookFor = Int(servings) }
            return HouseholdGroceryFor(recipe: recipe, name: name, cookFor: cookFor)
        }
        set {
            guard let newValue else {
                raw[Key.dinner.rawValue] = nil
                return
            }
            var object: [String: JSONValue] = [:]
            if case .object(let held)? = raw[Key.dinner.rawValue] { object = held }
            object["recipe"] = .string(newValue.recipe.hex)
            object["name"] = .string(Self.line(newValue.name, SharedRecipeLimits.maxNameCharacters))
            object["for"] = newValue.cookFor.map { .integer(Int64($0)) }
            raw[Key.dinner.rawValue] = .object(object)
        }
    }

    // MARK: - Pieces

    /// A number with four decimals: a third of a cup and two thirds are one cup again. A whole one is written as one, as it
    /// is read back.
    private static func number(_ value: Double) -> JSONValue {
        let rounded = (min(value, maxQuantity) * 10_000).rounded() / 10_000
        return rounded == rounded.rounded() ? .integer(Int64(rounded)) : .number(rounded)
    }

    private func number(_ key: Key) -> Double? {
        let value: Double
        switch raw[key.rawValue] {
        case .integer(let whole)?: value = Double(whole)
        case .number(let number)?: value = number
        default: return nil
        }
        return value.isFinite && value >= 0 && value <= Self.maxQuantity ? value : nil
    }

    private func whole(_ key: Key, upTo limit: Int64) -> Int64 {
        guard case .integer(let value)? = raw[key.rawValue], (0 ... limit).contains(value) else { return 0 }
        return value
    }

    private func text(_ key: Key) -> String? {
        guard case .string(let text)? = raw[key.rawValue] else { return nil }
        return text
    }

    private static func item(_ hex: String) -> HouseholdItemID? { HouseholdHex.bytes(hex).flatMap { HouseholdItemID($0) } }

    /// One line of text: no control or invisible characters, no line breaks, at most `limit` characters.
    static func line(_ text: String, _ limit: Int) -> String { ItemNameModeration.sanitizedName(text, maxLength: limit) }
}

/// The body of a `basic` row: a name, and whatever a later Fernlet adds beside it.
///
/// KEY (frozen): `name`.
nonisolated struct HouseholdBasicBody: Codable, Equatable, Sendable {
    /// The basic's name.
    let name: String

    /// Reads one, or `nil` for what is none.
    static func name(in bytes: Data) -> String? {
        guard bytes.count <= HouseholdGroceryBody.maxBytes, let body = try? JSONDecoder().decode(HouseholdBasicBody.self, from: bytes) else { return nil }
        let name = HouseholdGroceryNames.cleaned(body.name)
        return name.isEmpty ? nil : name
    }

    /// The bytes of one.
    var encoded: Data? { try? HouseholdRecipeCoding.encoder().encode(self) }
}
