// HouseholdDishAnswers.swift
// FernletHousehold
//
// What this person said about the dishes on the table (household step 3b): `dish-answer` rows in their own drawer, which goes
// from device to device of theirs by their own iCloud and to nobody else. ONE ROW FOR EACH DISH AND DEVICE, so that what two
// devices say never takes the other's place. Kept for 7 days and then removed. Nothing of it is ever on the board that passes
// from phone to phone, or on a shelf (`HouseholdTableWallTests`).
//
// KEYS (frozen; they are inside rows):
//   dish       {"by": the cook, "item": the dish}, in hex
//   device     the signing key of the device that said it, in hex
//   answer     "later" (not now), "none" (none of it) or "had"
//   meals      for "had": [{"id": the meal, "day": its day, "servings": a number, "amount": in words}], the first had first.
//              A meal that was undone or deleted is gone from it, and the answer stays
//   asked      true where it answered the question, and not the cook's own log or the dish's page
//   saw        the devices whose own answers this one held when it first said "had", in hex
//   both       true once the person said that they did have it twice
//
// TWICE. Two devices may ask before they have heard from each other, and both be told "had". Nothing is ever removed for that:
// where neither knew of the other the person is asked once (``HouseholdTableTwice``).

import FernletCrypto
import FernletDomainModel
import Foundation

extension HouseholdItemID {
    /// The drawer's id of what the device that signs with `device` said about a dish (frozen).
    init(answerTo dish: HouseholdDishKey, device: Data) {
        self.init(unchecked: HouseholdDigest.sixteen(FernletCryptoPurpose.Hash.householdDishIDV1,
                                                     [Data([0x02]), dish.owner.bytes, dish.item.bytes, device]))
    }
}

/// What one device of this person said about one dish: the JSON object as it was read, and what this build reads out of it.
nonisolated struct HouseholdDishAnswer: Equatable, Sendable {
    /// What was said.
    enum Word: String {
        case later, none, had
    }

    /// The longest body that is read.
    static let maxBytes = 16 * 1024
    /// The most meals one device notes of one dish, and the most devices it notes having seen.
    static let maxMeals = 32, maxSeen = 16

    /// The object. A key this build does not know stays in it.
    private var raw: [String: JSONValue]
    /// The dish.
    let dish: HouseholdDishKey
    /// The signing key of the device that said it.
    let device: Data

    /// The top-level keys (see the head of this file).
    private enum Key: String {
        case dish, device, answer, meals, asked, saw, both
    }

    /// The first word of a device about a dish.
    init(_ dish: HouseholdDishKey, device: Data, word: Word) {
        (self.dish, self.device) = (dish, device)
        raw = [Key.dish.rawValue: .object(["by": .string(dish.owner.hex), "item": .string(dish.item.hex)]),
               Key.device.rawValue: .string(HouseholdHex.string(device))]
        self.word = word
    }

    /// Reads a row's body; `nil` for what is none, or stands under another row's id.
    init?(decoding bytes: Data, item: HouseholdItemID) {
        guard bytes.count <= Self.maxBytes, let object = try? JSONDecoder().decode([String: JSONValue].self, from: bytes),
              case .object(let dish)? = object[Key.dish.rawValue], let owner = Self.bytes(dish["by"]).flatMap({ HouseholdMemberID($0) }),
              let which = Self.bytes(dish["item"]).flatMap({ HouseholdItemID($0) }), let device = Self.bytes(object[Key.device.rawValue]),
              device.count == HouseholdDeviceKeys.keyByteCount else { return nil }
        raw = object
        self.dish = HouseholdDishKey(owner: owner, item: which)
        self.device = device
        guard self.item == item else { return nil }
    }

    /// The row's id.
    var item: HouseholdItemID { HouseholdItemID(answerTo: dish, device: device) }

    /// The bytes of the body: sorted keys. `nil` when they are too many to be read.
    func encoded() -> Data? {
        guard let bytes = try? HouseholdRecipeCoding.encoder().encode(raw), bytes.count <= Self.maxBytes else { return nil }
        return bytes
    }

    // MARK: - What it says

    /// What was said. A word a later Fernlet added is an answer all the same: nobody is asked again.
    private(set) var word: Word {
        get { Self.text(raw[Key.answer.rawValue]).flatMap(Word.init) ?? .none }
        set { raw[Key.answer.rawValue] = .string(newValue.rawValue) }
    }

    /// The meals that are still in the person's days.
    var meals: [HouseholdTableMeal] { mealsHeld.compactMap(Self.meal) }
    /// Whether they had some, as far as is still in their days.
    var hadSome: Bool { word == .had && !meals.isEmpty }
    /// Whether it answered the question.
    var wasAsked: Bool { raw[Key.asked.rawValue] == .bool(true) }
    /// Whether the person said they had it twice.
    var keepsBoth: Bool { raw[Key.both.rawValue] == .bool(true) }

    /// Whether this device held the answer of `other` when it said "had".
    func saw(_ other: Data) -> Bool {
        guard case .array(let seen)? = raw[Key.saw.rawValue] else { return false }
        return seen.prefix(Self.maxSeen).contains(.string(HouseholdHex.string(other)))
    }

    // MARK: - Saying more

    /// Says "had" with one meal more, or the same meal with another amount. Who was seen, and whether it answered the question,
    /// is noted with the first of them: a second helping knows of the other device's answer, and the first one still didn't.
    mutating func had(_ meal: HouseholdTableMeal, wasAsked: Bool, seeing others: [Data]) {
        if !hadSome {
            word = .had
            raw[Key.asked.rawValue] = .bool(wasAsked)
            raw[Key.saw.rawValue] = .array(others.sorted { $0.lexicographicallyPrecedes($1) }.prefix(Self.maxSeen).map { .string(HouseholdHex.string($0)) })
        }
        var held = mealsHeld
        if let index = held.firstIndex(where: { Self.meal($0)?.id == meal.id }) {
            held[index] = Self.json(meal)
        } else {
            if held.count >= Self.maxMeals { held.remove(at: 1) }
            held.append(Self.json(meal))
        }
        raw[Key.meals.rawValue] = .array(held)
    }

    /// Says "none" after "later", or once every meal they had was taken back. Returns whether that changed anything: what a
    /// person had is never unsaid by it.
    mutating func sayNone() -> Bool {
        guard word == .later || (word == .had && !hadSome) else { return false }
        word = .none
        return true
    }

    /// Drops a meal. Where it was the first of several, what is left is not asked about: the first is what two devices may both
    /// have put in.
    mutating func drop(_ meal: UUID) -> Bool {
        var held = mealsHeld
        guard let index = held.firstIndex(where: { Self.meal($0)?.id == meal }) else { return false }
        held.remove(at: index)
        raw[Key.meals.rawValue] = .array(held)
        if index == 0, !held.isEmpty { keepBoth() }
        return true
    }

    /// Notes another amount of a meal that is held. Returns whether that changed anything.
    mutating func adjust(_ meal: HouseholdTableMeal) -> Bool {
        var held = mealsHeld
        guard let index = held.firstIndex(where: { Self.meal($0)?.id == meal.id }), held[index] != Self.json(meal) else { return false }
        held[index] = Self.json(meal)
        raw[Key.meals.rawValue] = .array(held)
        return true
    }

    /// The person did have it twice.
    mutating func keepBoth() { raw[Key.both.rawValue] = .bool(true) }

    // MARK: - Pieces

    private var mealsHeld: [JSONValue] {
        guard case .array(let meals)? = raw[Key.meals.rawValue] else { return [] }
        return Array(meals.prefix(Self.maxMeals))
    }

    private static func meal(_ value: JSONValue) -> HouseholdTableMeal? {
        guard case .object(let object) = value, let id = text(object["id"]).flatMap({ UUID(uuidString: $0) }) else { return nil }
        return HouseholdTableMeal(id: id, dayKey: text(object["day"]) ?? "", servings: number(object["servings"]), amount: text(object["amount"]))
    }

    private static func json(_ meal: HouseholdTableMeal) -> JSONValue {
        var object: [String: JSONValue] = ["id": .string(meal.id.uuidString), "day": .string(line(meal.dayKey))]
        if let servings = meal.servings, servings.isFinite, (0 ... HouseholdGroceryBody.maxQuantity).contains(servings) {
            let rounded = (servings * 10_000).rounded() / 10_000
            object["servings"] = rounded == rounded.rounded() ? .integer(Int64(rounded)) : .number(rounded)
        }
        object["amount"] = meal.amount.map { .string(line($0)) }
        return .object(object)
    }

    private static func line(_ text: String) -> String { HouseholdGroceryBody.line(text, SharedRecipeLimits.maxNameCharacters) }

    private static func number(_ value: JSONValue?) -> Double? {
        switch value {
        case .integer(let whole)?: return Double(whole)
        case .number(let number)?: return number
        default: return nil
        }
    }

    private static func text(_ value: JSONValue?) -> String? {
        guard case .string(let text)? = value else { return nil }
        return text
    }

    private static func bytes(_ value: JSONValue?) -> Data? { text(value).flatMap(HouseholdHex.bytes) }
}

/// Everything this person said about dishes, on all of their devices.
nonisolated struct HouseholdDishAnswers: Sendable {
    /// How long an answer is kept after it was last written: longer than any dish stays.
    static let keptSeconds: TimeInterval = 7 * 24 * 60 * 60

    /// The answers of each dish, by the device that gave them.
    private(set) var byDish: [HouseholdDishKey: [Data: HouseholdDishAnswer]] = [:]
    /// The rows a newer Fernlet wrote in a form this one can't read: that there is an answer is all that is known.
    private var fromNewer: Set<HouseholdItemID> = []
    /// The rows that are over.
    private(set) var over: [HouseholdItemID] = []

    /// Reads them out of the person's drawer. `unwritten` are answers given here that the drawer would not take: they stand all
    /// the same for as long as Fernlet runs.
    init(_ drawer: HouseholdDrawer?, unwritten: [HouseholdItemID: Data] = [:], now: Date) {
        var bodies: [HouseholdItemID: Data] = [:]
        for row in drawer?.visible(.dishAnswer) ?? [] {
            if now.timeIntervalSince(row.stamp.date) >= Self.keptSeconds { over.append(row.item) } else { bodies[row.item] = row.body }
        }
        bodies.merge(unwritten) { _, mine in mine }
        // R2: bounded by the rows one drawer holds.
        for (item, body) in bodies {
            if let answer = HouseholdDishAnswer(decoding: body, item: item) { byDish[answer.dish, default: [:]][answer.device] = answer }
        }
        for row in drawer?.rows.values.map(\.self) ?? [] where row.state == .live && row.kind.known == .dishAnswer && row.isFromANewerFernlet {
            fromNewer.insert(row.item)
        }
    }

    /// Whether one of the person's `devices`, or one they had, has an answer.
    func isAnswered(_ dish: HouseholdDishKey, devices: [Data]) -> Bool {
        byDish[dish] != nil || (!fromNewer.isEmpty && devices.contains { fromNewer.contains(HouseholdItemID(answerTo: dish, device: $0)) })
    }

    /// What the person said, on any device: that they had some counts before none, and none before later.
    func said(of dish: HouseholdDishKey, devices: [Data]) -> HouseholdTableSaid {
        let answers = (byDish[dish] ?? [:]).values
        if answers.contains(where: \.hadSome) { return .had }
        if answers.contains(where: { $0.word != .later }) { return .none }
        if !answers.isEmpty { return .later }
        return isAnswered(dish, devices: devices) ? .none : .nothing
    }

    /// The dish a meal of this person's was a helping of, on any of their devices: what Leftovers on that meal puts away (step 4d).
    /// `nil` where it came from no dish, or was taken back. Of two, the first by key, so that every device finds the same one.
    func dish(had meal: UUID) -> HouseholdDishKey? {
        // R2: bounded by the rows one drawer holds, and the meals one answer notes (maxMeals).
        byDish.filter { $0.value.values.contains { $0.meals.contains { $0.id == meal } } }.keys.min()
    }

    /// Whether the person had added some, on any device, and took all of it back: nothing they said of the dish stands. Not where
    /// another of their devices said none of it, or not now.
    func tookItBack(_ dish: HouseholdDishKey) -> Bool {
        guard let answers = byDish[dish]?.values, !answers.isEmpty else { return false }
        return answers.allSatisfy { $0.word == .had && !$0.hadSome }
    }

    /// The two meals the person is asked about: of two devices that both answered the question with "had", neither knowing of
    /// the other. This device's first, then by the devices' keys, so that the others show the same two.
    func twice(_ dish: HouseholdDishKey, on device: Data) -> HouseholdTableTwice? {
        let answers = byDish[dish] ?? [:]
        guard !answers.values.contains(where: \.keepsBoth) else { return nil }
        let had = answers.values.filter { $0.hadSome && $0.wasAsked }.sorted {
            if $0.device == device || $1.device == device { return $1.device != device }
            return $0.device.lexicographicallyPrecedes($1.device)
        }
        // R2: bounded by the devices of one person.
        for (index, one) in had.enumerated() {
            for other in had.dropFirst(index + 1) where !one.saw(other.device) && !other.saw(one.device) {
                guard let first = one.meals.first, let second = other.meals.first, first.id != second.id else { continue }
                return HouseholdTableTwice(meals: [first, second])
            }
        }
        return nil
    }
}

// MARK: - Saying something

/// Something this person said of dishes, to be written into their drawer when its turn comes.
nonisolated enum HouseholdDishWord: Sendable {
    /// Not now, or none, of these.
    case answer([HouseholdDishKey], HouseholdTableAnswer)
    /// They had some of this one.
    case had(HouseholdDishKey, HouseholdTableMeal, wasAsked: Bool)
    /// This meal is in their days no more.
    case undone(UUID)
    /// This meal has another amount now.
    case adjusted(HouseholdTableMeal)
    /// They did have this one twice.
    case both(HouseholdDishKey)
}

extension HouseholdDishAnswers {
    /// The most dishes one word is about.
    static let maxDishes = 400

    /// The rows `word`, said on the device `device`, changes or adds: their ids and bodies.
    func rows(saying word: HouseholdDishWord, on device: Data) -> [(item: HouseholdItemID, body: Data)] {
        let changed: [HouseholdDishAnswer]
        switch word {
        case .answer(let dishes, let answer):
            // R2: bounded by the dishes one board holds.
            changed = Set(dishes.prefix(Self.maxDishes)).sorted().compactMap { answered($0, answer, on: device) }
        case .had(let dish, let meal, let wasAsked):
            let others = (byDish[dish] ?? [:]).keys.filter { $0 != device }
            var mine = byDish[dish]?[device] ?? HouseholdDishAnswer(dish, device: device, word: .had)
            mine.had(meal, wasAsked: wasAsked, seeing: Array(others))
            changed = [mine]
        case .undone(let meal):
            changed = byDish.values.flatMap(\.values).compactMap { held in
                var held = held
                return held.drop(meal) ? held : nil
            }
        case .adjusted(let meal):
            changed = byDish.values.flatMap(\.values).compactMap { held in
                var held = held
                return held.adjust(meal) ? held : nil
            }
        case .both(let dish):
            let answers = byDish[dish] ?? [:]
            changed = (answers[device] ?? answers.min { $0.key.lexicographicallyPrecedes($1.key) }?.value).map { held in
                var held = held
                held.keepBoth()
                return [held]
            } ?? []
        }
        return changed.compactMap { answer in answer.encoded().map { (answer.item, $0) } }
    }

    private func answered(_ dish: HouseholdDishKey, _ answer: HouseholdTableAnswer, on device: Data) -> HouseholdDishAnswer? {
        guard var held = byDish[dish]?[device] else {
            return HouseholdDishAnswer(dish, device: device, word: answer == .later ? .later : .none)
        }
        return answer == .none && held.sayNone() ? held : nil
    }
}

extension HouseholdDrawerSession {
    /// Writes what `word` changes, read and written with nothing in between, and that down here once: all of it or, when it
    /// throws, none. Returns whether anything changed.
    func say(_ word: HouseholdDishWord, on device: Data, unwritten: [HouseholdItemID: Data], now: Date) throws -> Bool {
        let rows = HouseholdDishAnswers(drawer, unwritten: unwritten, now: now).rows(saying: word, on: device)
        // With them goes what the drawer would not take before.
        let written = Dictionary(rows.map { ($0.item, $0.body) }, uniquingKeysWith: { first, _ in first })
        let all = unwritten.merging(written) { _, new in new }.map { (item: $0.key, body: $0.value) }.sorted { $0.item < $1.item }
        guard !all.isEmpty else { return false }
        try put(.dishAnswer, all: all, now: now)
        return true
    }
}
