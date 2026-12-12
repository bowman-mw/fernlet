import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Rae's phone and iPad in a household, a third device of hers outside it, and Mike: they type, sync and refresh in an order
/// a seed decides. Whatever it is, nothing typed goes without a question, and all end the same.
@MainActor
@Suite struct HouseholdOwnDevicesOrderTests {
    @Test(arguments: 1 ... 24) func whateverTheOrder(_ seed: UInt64) async throws {
        let issues = try await HouseholdOwnDevicesPlay.play(.ofSeed(seed))
        #expect(issues.isEmpty, "seed \(seed): \(issues.joined(separator: "\n"))")
    }

    /// The same while she also takes the recipes out of the household and puts them in again, on either device.
    @Test(arguments: 1 ... 24) func whateverTheOrderWithTheSwitch(_ seed: UInt64) async throws {
        let issues = try await HouseholdOwnDevicesPlay.play(.ofSeed(seed, switching: true))
        #expect(issues.isEmpty, "seed \(seed): \(issues.joined(separator: "\n"))")
    }

    // MARK: - The shortest orders that once went wrong

    private func plays(_ steps: HouseholdOwnDevicesStep...) async throws {
        let issues = try await HouseholdOwnDevicesPlay.play(steps)
        #expect(issues.isEmpty, "\(issues.joined(separator: "\n"))")
    }

    /// Seeds 9, 18, 49 and ten more: she types twice on the phone, and the first of the two reaches the iPad's book by her own
    /// sync. Both devices write a row at once, and the iPad's stands: the phone's second text was said again, and nobody heard
    /// that the first was an old one. It was then shown on both as something typed outside.
    @Test func aTextBetweenTwoThatHerSyncTookAlong() async throws {
        try await plays(.init("rae", .type(.servings, 1)), .init("rae", .sync(to: "pad")), .init("rae", .type(.servings, 1)),
                        .init("pad", .type(.makes, 1)))
    }

    /// The same by way of the device outside, and seen only after both rows are on the shelf.
    @Test func aTextBetweenTwoByWayOfTheDeviceOutside() async throws {
        try await plays(.init("rae", .type(.amount, 1)), .init("rae", .sync(to: "out")), .init("out", .sync(to: "pad")),
                        .init("rae", .type(.amount, 1)), .init("pad", .type(.steps, 1)))
    }

    /// Seed 216: what she typed outside is in the phone's book only. A save of another recipe on the iPad takes the household's
    /// words of this one into its book: dated as an edit, they went over it at her next sync, with no question.
    @Test func theHouseholdsWordsInTheBookAreNoEdit() async throws {
        try await plays(.init("out", .type(.amount, 1)), .init("out", .sync(to: "rae")), .init("rae", .type(.makes, 1)), .init("rae", .refresh),
                        .init("pad", .refresh), .init("pad", .type(.servings, 0)))
    }

    /// Seed 230: the same where the household has newer words of the very part.
    @Test func theHouseholdsWordsOverAnotherTextTypedOutside() async throws {
        try await plays(.init("rae", .type(.steps, 1)), .init("out", .type(.amount, 1)), .init("rae", .type(.amount, 1)), .init("rae", .refresh),
                        .init("pad", .refresh), .init("out", .sync(to: "pad")), .init("pad", .type(.amount, 0)))
    }

    /// Switch seed 24: out on both, then in again on the phone. The iPad's older "out", read later, took it out once more.
    @Test func puttingItInAgainStandsAgainstAnEarlierTakingOut() async throws {
        try await plays(.init("pad", .put(1, isIn: false)), .init("rae", .put(1, isIn: false)), .init("rae", .put(1, isIn: true)))
    }

    /// Switch seed 28: the phone takes it out, the iPad edits it without knowing, the phone puts it in again. Its own "out", said again over
    /// the edit, was dated then, and went over the later "in".
    @Test func aTakingOutSaidAgainKeepsItsTime() async throws {
        try await plays(.init("rae", .put(1, isIn: false)), .init("pad", .type(.name, 1)), .init("rae", .open), .init("rae", .put(1, isIn: true)))
    }

    /// Switch seed 9: out, and in again on the phone, then out on the iPad, which has heard of neither. The last word stands.
    @Test func takingItOutOnceMoreStandsAgainstAPuttingInNobodyHeardOf() async throws {
        try await plays(.init("rae", .put(0, isIn: false)), .init("rae", .refresh), .init("pad", .open), .init("rae", .put(0, isIn: true)),
                        .init("pad", .put(0, isIn: false)))
    }

    /// Switch seeds 10 and 30: an edit on the iPad gives way to the phone's taking out. It was noted as what both had last said, and
    /// the recipe, put in again without it, then went over it in her book with no question.
    @Test(arguments: [HouseholdOwnDevicesStep.Field.amount, .flour])
    func anEditThatNeverWentUpIsNotAnOldText(_ field: HouseholdOwnDevicesStep.Field) async throws {
        try await plays(.init("rae", .put(1, isIn: false)), .init("pad", .type(field, 1)), .init("rae", .refresh), .init("rae", .put(1, isIn: true)))
    }

    /// Switch seeds 105 and 161, and 176: the edit was on the shelf, but the recipe came back from the phone's copy of before it. What
    /// the iPad's book and the household both once said is old only where the row lists it.
    @Test func anEditTheRowDoesNotKnowOfIsNotAnOldText() async throws {
        try await plays(.init("rae", .put(1, isIn: false)), .init("pad", .type(.servings, 1)), .init("pad", .refresh), .init("rae", .refresh),
                        .init("rae", .put(1, isIn: true)))
        try await plays(.init("pad", .type(.servings, 1)), .init("pad", .open), .init("pad", .put(1, isIn: false)), .init("pad", .refresh),
                        .init("rae", .refresh), .init("rae", .put(1, isIn: true)))
    }

    /// Switch seed 26: the same with the edit on the phone and both taking it out.
    @Test func anEditBeforeBothTookItOutIsNotAnOldText() async throws {
        try await plays(.init("rae", .type(.steps, 0)), .init("pad", .put(0, isIn: false)), .init("rae", .put(0, isIn: false)),
                        .init("pad", .put(0, isIn: true)))
    }
}

/// What happens to the two recipes of ``HouseholdOwnDevicesPlay``, one thing after the other.
struct HouseholdOwnDevicesStep {
    /// What can be typed. Both recipes use the flour.
    enum Field: CaseIterable { case name, servings, steps, makes, amount, flour }

    /// What a device does.
    enum Act {
        /// The person types something new into one field of the first or the second recipe.
        case type(Field, Int)
        /// The person's own sync takes this device's book to another of theirs.
        case sync(to: String)
        /// One opening: read, put, send.
        case refresh
        /// Read and carried out, and the app goes away before anything is sent.
        case readOnly
        /// The app starts again.
        case open
        /// The person puts the recipe in the household, or takes it out.
        case put(Int, isIn: Bool)
    }

    /// Which of Rae's: `rae`, the phone; `pad`, the iPad; `out`, the one outside the household.
    let device: String
    let act: Act
    /// How many seconds pass before it.
    var after = 60

    init(_ device: String, _ act: Act, after: Int = 60) {
        (self.device, self.act, self.after) = (device, act, after)
    }
}

extension [HouseholdOwnDevicesStep] {
    /// The order a seed plays: the same seed plays the same one (SplitMix64). `switching` takes recipes out and puts them in
    /// again, too.
    static func ofSeed(_ seed: UInt64, switching: Bool = false) -> [HouseholdOwnDevicesStep] {
        var state = seed &* 7_919
        func next(_ count: Int) -> Int {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((mixed ^ (mixed >> 31)) % UInt64(count))
        }
        let devices = HouseholdOwnDevicesPlay.devices, fields = HouseholdOwnDevicesStep.Field.allCases
        return (0 ..< 60).map { _ in
            let after = 1 + next(900), device = devices[next(3)], recipe = next(2)
            let act: HouseholdOwnDevicesStep.Act = switch next(switching ? 10 : 8) {
            case 8: .put(recipe, isIn: false)
            case 9: .put(recipe, isIn: true)
            case 0, 1, 2: .type(fields[next(fields.count)], recipe)
            case 3, 4: .sync(to: devices[next(3)])
            case 5: .refresh
            case 6: .readOnly
            default: .open
            }
            return HouseholdOwnDevicesStep(device, act, after: after)
        }
    }
}

/// Plays an order, and says what went wrong.
@MainActor
final class HouseholdOwnDevicesPlay {
    typealias Field = HouseholdOwnDevicesStep.Field

    nonisolated static let devices = ["rae", "pad", "out"]

    private let kitchen: SimKitchen
    private let flour = KitchenFixtures.food("Flour", protein: 1)
    private var ids: [UUID] = []
    /// The last value typed in the household of each field of each recipe, and every value typed outside.
    private var last: [String: Int] = [:], outside: Set<Int> = [], value = 1
    /// Where the person last left the switch of each recipe, once they touched any: what was typed while one was out went nowhere.
    private var isIn: [UUID: Bool] = [:]
    private var issues: [String] = []
    /// The person's own sync of their three books.
    private let ownSync: HouseholdOwnBooks
    /// Three books the same things are typed in and that sync at the same moments, with no household at all: what the person's
    /// own sync leaves of it is what they must find.
    private let without = HouseholdOwnBooks(Dictionary(uniqueKeysWithValues: devices.map { ($0, SimBook()) }))

    private init(_ kitchen: SimKitchen) {
        self.kitchen = kitchen
        ownSync = HouseholdOwnBooks(kitchen.books)
    }

    static func play(_ steps: [HouseholdOwnDevicesStep]) async throws -> [String] {
        let play = HouseholdOwnDevicesPlay(try await SimKitchen.make())
        await play.begin()
        for (index, step) in steps.enumerated() {
            await play.kitchen.advance(Double(step.after))
            await play.take(step, "\(index): \(step.device) \(step.act)")
            play.writeRows(step.device)
        }
        await play.settle()
        play.allEndTheSame()
        await play.sharesWhatIsAsked()
        return play.issues
    }

    /// Two recipes with the same flour, in the household and in all three books; every field says 1.
    private func begin() async {
        var bread = KitchenFixtures.recipe("1", [flour], steps: ["1"])
        (bread.servings, bread.makes, bread.ingredients[0].quantity) = (1, RecipeYield(quantity: 1, unit: "cup"), 1)
        var cake = bread
        cake.id = UUID()
        await kitchen.make("rae", bread, foods: [flour])
        await kitchen.make("rae", cake)
        await kitchen.refresh()
        for food in kitchen.book("rae").foodItems { without.books["rae"]?.write(food: food) }
        for recipe in kitchen.book("rae").recipes { without.books["rae"]?.write(recipe) }
        writeRows("rae")
        for other in ["pad", "out"] { sync("rae", other) }
        await kitchen.refresh()
        ids = [bread.id, cake.id]
    }

    private func take(_ step: HouseholdOwnDevicesStep, _ what: String) async {
        let device = step.device
        switch step.act {
        case .type(let field, let recipe): await type(field, recipe, on: device, what)
        case .sync(let other): sync(device, other)
        case .refresh: if device != "out" { await kitchen.refresh([device], rounds: 1) }
        case .readOnly:
            guard device != "out" else { return }
            kitchen.desk(device).refreshFinished()
            await kitchen.desk(device).settled()
        case .open: if device != "out" { await kitchen.open(device) }
        case .put(let recipe, let goesIn): if device != "out" { await put(ids[recipe], in: goesIn, on: device) }
        }
    }

    private func put(_ id: UUID, in goesIn: Bool, on device: String) async {
        let desk = kitchen.desk(device)
        if isIn.isEmpty { isIn = Dictionary(uniqueKeysWithValues: ids.map { ($0, true) }) }
        // The switch only moves to where it is not.
        guard desk.isShared(id) != goesIn else { return }
        isIn[id] = goesIn
        kitchen.takeWords(device)
        // Put in by her, what the recipe says here is the household's, wherever it was typed.
        if goesIn { outside.subtract(Field.allCases.map { inTheBook(device, id, $0) }) }
        if goesIn { desk.share([id]) } else { desk.stopSharing(id) }
        await desk.settled()
    }

    // MARK: - Typing

    /// What a content says of each field, as one number: every edit types one nobody typed before.
    private func says(_ field: Field, _ content: HouseholdRecipeContent) -> Int {
        switch field {
        case .name: Int(content.recipe.name) ?? -1
        case .servings: content.recipe.servings
        case .steps: Int(content.recipe.steps?.first?.text ?? "") ?? -1
        case .makes: Int(content.recipe.makes?.quantity ?? -1)
        case .amount: Int(content.recipe.ingredients.first?.quantity ?? -1)
        case .flour: content.foods.first { $0.id == flour.id }?.macros.protein ?? -1
        }
    }

    private func set(_ field: Field, _ value: Int, in recipe: inout RecipeDefinition) {
        switch field {
        case .name: recipe.name = "\(value)"
        case .servings: recipe.servings = value
        case .steps: recipe.steps = [RecipeStep(text: "\(value)")]
        case .makes: recipe.makes = RecipeYield(quantity: Double(value), unit: "cup")
        case .amount: recipe.ingredients[0].quantity = Double(value)
        case .flour: break
        }
    }

    private func inTheBook(_ device: String, _ id: UUID, _ field: Field) -> Int {
        kitchen.book(device).content(of: id, sharedRecipes: []).map { says(field, $0) } ?? -1
    }

    private func type(_ field: Field, _ recipe: Int, on device: String, _ what: String) async {
        value += 1
        let touched = field == .flour ? ids : [ids[recipe]]
        let before = ids.map { id in Field.allCases.map { inTheBook(device, id, $0) } }
        await save(device, ids[recipe], field)
        if let book = without.books[device] { change(field, of: ids[recipe], in: book) }
        if device == "out" { outside.insert(value) } else { for id in touched { last["\(id) \(field)"] = value } }
        // What was typed outside is never taken off a book by a save of something else.
        for (index, id) in ids.enumerated() {
            for (place, other) in Field.allCases.enumerated() where outside.contains(before[index][place]) && !(other == field && touched.contains(id)) {
                guard inTheBook(device, id, other) != before[index][place] else { continue }
                issues.append("\(what): \(other) \(before[index][place]) of recipe \(index), typed outside, went with this save")
            }
        }
    }

    /// One edit of one field on one device; outside the household nothing of it is known there.
    private func save(_ device: String, _ id: UUID, _ field: Field) async {
        let book = kitchen.book(device)
        if device == "out" {
            change(field, of: id, in: book)
        } else if field == .flour {
            await kitchen.correct(device, corrected(in: book))
        } else {
            await kitchen.save(device, id) { set(field, value, in: &$0) }
        }
    }

    /// The same in a book that knows of no household.
    private func change(_ field: Field, of id: UUID, in book: SimBook) {
        guard field != .flour else { return book.write(food: corrected(in: book)) }
        guard var recipe = book.ownRecipe(id) else { return }
        set(field, value, in: &recipe)
        recipe.updatedAt = kitchen.now
        book.write(recipe)
    }

    private func corrected(in book: SimBook) -> FoodItem {
        var food = book.foods([flour.id])[flour.id] ?? flour
        food.macros.protein = value
        food.lastVerified = kitchen.now
        return food
    }

    private func writeRows(_ device: String) {
        ownSync.writeRows(device, now: kitchen.now)
        without.writeRows(device, now: kitchen.now)
    }

    private func sync(_ from: String, _ to: String) {
        ownSync.sync(from, to, now: kitchen.now)
        without.sync(from, to, now: kitchen.now)
    }

    // MARK: - The end

    /// Everything syncs and refreshes, and two days go by.
    private func settle() async {
        for _ in 0 ..< 3 {
            await kitchen.advance(60)
            await kitchen.refresh()
            for from in Self.devices { for to in Self.devices where from != to { sync(from, to) } }
        }
        await kitchen.refresh()
        await kitchen.advance(2 * 86_400)
        await kitchen.refresh()
    }

    private func allEndTheSame() {
        for (index, id) in ids.enumerated() {
            let devices = ["rae", "pad"]
            for device in devices where kitchen.desk(device).isShared(id) != isIn[id] ?? true { issues.append("recipe \(index): \(device) has it \(isIn[id] ?? true ? "out" : "in")") }
            guard let theirs = kitchen.row(id)?.content else {
                if isIn[id] ?? true { issues.append("recipe \(index) is not in the household") }
                continue
            }
            if isIn[id] == false { issues.append("recipe \(index) is still in the household") }
            for field in Field.allCases {
                let what = "\(field) of recipe \(index)", row = says(field, theirs), typed = last["\(id) \(field)"] ?? 1
                if row != typed, isIn.isEmpty { issues.append("\(what): the household has \(row), and \(typed) was typed there last") }
                let shown = ["rae", "pad"].map { device in kitchen.desk(device).resolver?.recipe(id).map { says(field, $0.content) } ?? -1 }
                if shown[0] != shown[1] { issues.append("\(what): her phone shows \(shown[0]), her iPad \(shown[1])") }
                for (device, shown) in zip(["rae", "pad"], shown) {
                    let isAsked = kitchen.desk(device).questions.contains { $0.bookID == id }, held = inTheBook(device, id, field)
                    if shown != row, !(outside.contains(shown) || !isIn.isEmpty) || !isAsked { issues.append("\(what): \(device) shows \(shown), the household \(row), and she is \(isAsked ? "" : "not ")asked") }
                    let expected = without.books[device]?.content(of: id, sharedRecipes: []).map { says(field, $0) } ?? -1
                    if outside.contains(expected), held != expected { issues.append("\(what): \(expected), typed outside, is gone from the book of \(device), which says \(held)") }
                    if outside.contains(held), shown != held { issues.append("\(what): \(held), typed outside, is in the book of \(device) and \(shown) is shown") }
                }
            }
        }
        for device in ["rae", "pad"] where !kitchen.desk(device).ledger.waiting.isEmpty || !kitchen.desk(device).ledger.carried.isEmpty {
            issues.append("something still waits on \(device)")
        }
    }

    /// The person shares what they are asked about, on one device: everyone has it then, and nothing is asked any more.
    private func sharesWhatIsAsked() async {
        let shown = ids.map { id in kitchen.desk("pad").resolver?.recipe(id).map { HouseholdRecipeParts($0.content) } }
        for question in kitchen.desk("pad").questions { kitchen.desk("pad").shareChange(question) }
        await kitchen.desk("pad").settled()
        await kitchen.refresh()
        await kitchen.advance(2 * 86_400)
        await kitchen.refresh()
        for (index, id) in ids.enumerated() where isIn[id] ?? true {
            for device in ["rae", "pad"] {
                if !kitchen.desk(device).questions.isEmpty { issues.append("recipe \(index): \(device) asks again after it was shared") }
                if kitchen.desk(device).resolver?.recipe(id).map({ HouseholdRecipeParts($0.content) }) != shown[index] { issues.append("recipe \(index): \(device) shows something else once it was shared") }
            }
            if kitchen.row(id).map({ HouseholdRecipeParts($0.content) }) != shown[index] { issues.append("recipe \(index): what was shared is not in the household") }
        }
    }
}

/// A person's own books and the sync between them, as the app's is: a row for each recipe and each food, with its date. What
/// loses there is their own sync's to lose, not the household's.
@MainActor
final class HouseholdOwnBooks {
    let books: [String: SimBook]
    private var rows: [String: Rows] = [:]

    /// One device's rows.
    private struct Rows {
        var recipes: [UUID: (recipe: RecipeDefinition, at: Date)] = [:], foods: [UUID: (food: FoodItem, at: Date)] = [:]
    }

    init(_ books: [String: SimBook]) { self.books = books }

    /// Writes down what changed in a book, as `CoreDataFernletRepository.writeBookItems` does at each save: dated now, or, where
    /// nobody typed it (a recipe whose own date did not move, words of the household's the book took), just after the row
    /// before, so that it goes over no edit of another device.
    func writeRows(_ device: String, now: Date) {
        guard let book = books[device] else { return }
        var mine = rows[device] ?? Rows()
        for recipe in book.recipes where mine.recipes[recipe.id]?.recipe != recipe {
            let before = mine.recipes[recipe.id]
            mine.recipes[recipe.id] = (recipe, before.map { $0.recipe.updatedAt >= recipe.updatedAt ? $0.at + 0.001 : max(now, $0.at + 0.001) } ?? now)
        }
        for food in book.foodItems where mine.foods[food.id]?.food != food {
            let before = mine.foods[food.id], isTyped = before.map { $0.food.lastVerified != food.lastVerified } ?? true
            mine.foods[food.id] = (food, before.map { isTyped ? max(now, $0.at + 0.001) : $0.at + 0.001 } ?? now)
        }
        rows[device] = mine
    }

    /// The later row of each recipe and each food goes from one book to the other; on one date the greater device's.
    func sync(_ from: String, _ to: String, now: Date) {
        writeRows(from, now: now)
        writeRows(to, now: now)
        guard let theirs = rows[from], var mine = rows[to], let book = books[to] else { return }
        for (id, row) in theirs.recipes where mine.recipes[id].map({ ($0.at, to) < (row.at, from) }) ?? true {
            mine.recipes[id] = row
            book.write(row.recipe)
        }
        for (id, row) in theirs.foods where mine.foods[id].map({ ($0.at, to) < (row.at, from) }) ?? true {
            mine.foods[id] = row
            book.write(food: row.food)
        }
        rows[to] = mine
    }
}
