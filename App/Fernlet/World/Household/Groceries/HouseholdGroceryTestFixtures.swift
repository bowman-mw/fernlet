// HouseholdGroceryTestFixtures.swift
// Fernlet
//
// The lists, dinners and basics behind the groceries screens' DEBUG test scenes (`HouseholdGroceryTestScenes`): the approved
// drawings' samples. Maple Street; Mike holds the device. And the kitchen that plays the store's part in a scene: it ticks,
// moves, clears and adds on the staged board, in memory. DEBUG only.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import Foundation

/// The drawings' groceries.
enum HouseholdGroceryFixtures {
    /// A dinner of the drawings, with the batch its lines share.
    struct Dinner {
        let name: String
        let recipe = HouseholdItemID(uuid: UUID())
        let batch = HouseholdItemID(uuid: UUID())
    }

    static let chili = Dinner(name: "Turkey chili"), soup = Dinner(name: "Lentil soup")

    /// A line for dinners: each with its share of the amount. `isNamed` off: a dinner that isn't shared, on Everyone's.
    static func line(_ name: String, _ amount: HouseholdGroceryAmount, for dinners: [(Dinner, HouseholdGroceryAmount)], on list: HouseholdGroceryList = .everyones,
                     at position: Int, isNamed: Bool = true, isTicked: Bool = false) -> HouseholdGroceryLine {
        let parts = dinners.map { dinner, share in
            HouseholdGroceryPart(item: HouseholdItemID(uuid: UUID()), dinnerName: isNamed ? dinner.name : nil, recipe: isNamed ? dinner.recipe : nil, cookFor: 4,
                                 amount: share, batch: dinner.batch)
        }
        return make(name, amount, parts, list, position, isTicked)
    }

    /// A line somebody typed.
    static func typed(_ name: String, _ amount: HouseholdGroceryAmount = .none, on list: HouseholdGroceryList = .everyones, at position: Int,
                      isTicked: Bool = false) -> HouseholdGroceryLine {
        make(name, amount, [HouseholdGroceryPart(item: HouseholdItemID(uuid: UUID()), amount: amount)], list, position, isTicked)
    }

    private static func make(_ name: String, _ amount: HouseholdGroceryAmount, _ parts: [HouseholdGroceryPart], _ list: HouseholdGroceryList, _ position: Int,
                             _ isTicked: Bool) -> HouseholdGroceryLine {
        HouseholdGroceryLine(list: list, name: name, amount: amount, isTicked: isTicked, parts: parts,
                             addedKey: HouseholdGroceryPlace(minute: 0, position: position, item: parts.first?.item ?? HouseholdItemID(uuid: UUID())))
    }

    static func count(_ number: Double) -> HouseholdGroceryAmount { .measure(number, unit: "each") }
    static func pounds(_ number: Double) -> HouseholdGroceryAmount { .measure(number, unit: "lb") }

    static let onions = line("Onions", count(3), for: [(chili, count(2)), (soup, count(1))], at: 1)
    static let turkey = line("Ground turkey", pounds(1), for: [(chili, pounds(1))], at: 2)
    static let carrots = line("Carrots", count(3), for: [(soup, count(3))], at: 3)
    static let milk = typed("Milk", count(1), at: 4)
    static let cookies = typed("Birthday cookies", .text("1 box"), on: .mine, at: 5)
    static let saffron = line("Saffron", .text("1 pinch"), for: [(soup, .text("1 pinch"))], at: 6)
    /// The list of the drawings.
    static let everyones = [onions, turkey, carrots, milk]

    /// What is in the basket already, in the drawings' order.
    static let inBasket = [
        typed("Lentils", .text("1 jar"), at: 11, isTicked: true), typed("Basil", .text("1 bunch"), at: 12, isTicked: true),
        typed("Olive oil", .measure(2, unit: "tbsp"), at: 13, isTicked: true), typed("Kidney beans", .text("1 can"), at: 14, isTicked: true)
    ]
    /// The basket of the day the shop had no saffron: eight things.
    static let fullBasket = [
        line("Ground turkey", pounds(1), for: [(chili, pounds(1))], at: 21, isTicked: true), typed("Canned tomatoes, crushed", .measure(2, unit: "cup"), at: 22, isTicked: true),
        typed("Lentils", .text("1 jar"), at: 23, isTicked: true), typed("Olive oil", .measure(2, unit: "tbsp"), at: 24, isTicked: true),
        line("Onions", count(3), for: [(chili, count(2)), (soup, count(1))], at: 25, isTicked: true), typed("Milk", count(1), at: 26, isTicked: true),
        typed("Carrots", count(3), at: 27, isTicked: true), typed("Garlic", .text("1 head"), at: 28, isTicked: true)
    ]
    /// The roommates' list: the basics on Everyone's, without a dinner's name, and the rest on Mike's own.
    static let roommates = [
        line("Olive oil", .measure(2, unit: "tbsp"), for: [(chili, .measure(2, unit: "tbsp"))], at: 1, isNamed: false), typed("Milk", count(1), at: 2),
        typed("Paper towels", count(2), at: 3),
        line("Ground turkey", pounds(1), for: [(chili, pounds(1))], on: .mine, at: 4), line("Kidney beans", .text("1 can"), for: [(chili, .text("1 can"))], on: .mine, at: 5),
        line("Crushed tomatoes", .measure(2, unit: "cup"), for: [(chili, .measure(2, unit: "cup"))], on: .mine, at: 6),
        line("Onions", count(2), for: [(chili, count(2))], on: .mine, at: 7), typed("Basil", .text("1 bunch"), on: .mine, at: 8, isTicked: true)
    ]

    /// A dinner that needs a recipe that isn't on this device.
    static let unfound = "Friday pasta"

    static let basics = ["Milk", "Olive oil", "Paper towels"].map { HouseholdGroceryBasic(id: HouseholdGroceryNames.basicID($0), name: $0) }

    /// Maple Street's board over these lines.
    static func board(_ lines: [HouseholdGroceryLine], basics: [HouseholdGroceryBasic] = [], sharing: HouseholdSharing = .mostMeals) -> HouseholdGroceryBoard {
        var board = HouseholdGroceryBoard()
        board.shelf = HouseholdGroceryShelf(lines: lines, basics: basics)
        board.sharing = sharing
        board.household = "Maple Street"
        board.device = "iPhone"
        board.otherDevice = "iPad"
        return board
    }

    // MARK: - The plan

    /// A day of the week of 14 December 2026, a Monday.
    private static func day(_ offset: Int) -> Date? {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 14 + offset, hour: 12))
    }

    static func dinner(_ name: String, day offset: Int?, meal: MealType = .dinner, things: Int, cookFor: Int? = 4, isOn: Bool = false) -> HouseholdGroceryChoice {
        HouseholdGroceryChoice(id: name, recipe: UUID(), name: name, day: offset.flatMap { day($0) }, meal: offset == nil ? nil : meal, things: things, cookFor: cookFor,
                               alreadyOn: isOn ? HouseholdGroceryDinner(recipe: chili.recipe, times: 1, cookFor: 4) : nil)
    }

    static let week = HouseholdGroceryWeek(dinners: [dinner("Turkey chili", day: 0, things: 5), dinner("Lentil soup", day: 2, things: 5), dinner("Pesto pasta", day: 4, things: 4)])
    static let weekWithOneOn = HouseholdGroceryWeek(dinners: [
        dinner("Turkey chili", day: 0, things: 5, isOn: true), dinner("Pesto pasta", day: 4, things: 4),
        dinner("Overnight oats", day: 3, meal: .breakfast, things: 3, cookFor: nil)
    ], missing: 1)
    static let roommatesWeek = HouseholdGroceryWeek(dinners: [dinner("Turkey chili", day: 0, things: 5), dinner("Pesto pasta", day: 4, things: 4)])
    static let book = [dinner("Banana bread", day: nil, things: 2), dinner("Chicken rice bowl", day: nil, things: 2), dinner("Matcha latte", day: nil, things: 1, cookFor: nil),
                       dinner(unfound, day: nil, things: 3)]
}

/// Plays the store's part in a scene: every act changes the staged board, as the household's desk would.
@MainActor
final class HouseholdGrocerySceneKitchen {
    private unowned let store: FernletStore
    private let week: HouseholdGroceryWeek
    private var board: HouseholdGroceryBoard
    /// What was done last, for a UI test to read.
    var said: (String) -> Void = { _ in }
    /// Whether Just you takes nothing more.
    var mineIsFull = false
    /// How many times dinners were added.
    private var addings = 0

    init(_ store: FernletStore, board: HouseholdGroceryBoard, week: HouseholdGroceryWeek) {
        self.store = store
        self.board = board
        self.week = week
    }

    private var lines: [HouseholdGroceryLine] {
        HouseholdGroceryList.allCases.flatMap { board.shelf.open($0) + board.shelf.basket($0) }
    }

    /// Puts changed lines on the screen; a list that is all ticked is carried in, as the desk does when it sees one.
    private func show(_ lines: [HouseholdGroceryLine], basics: [HouseholdGroceryBasic]? = nil) {
        board.shelf = HouseholdGroceryShelf(lines: lines, basics: basics ?? board.shelf.basics, mayWrite: board.shelf.mayWrite)
        // R2: the two lists.
        for list in HouseholdGroceryList.allCases where board.shelf.open(list).isEmpty && !board.shelf.basket(list).isEmpty {
            carry(list, board.shelf.basket(list), isAll: true)
        }
        store.household.showGroceries(board)
    }

    private func carry(_ list: HouseholdGroceryList, _ gone: [HouseholdGroceryLine], isAll: Bool) {
        let ids = Set(gone.map(\.id))
        board.carried[list] = HouseholdGroceryCarried(lines: gone, wasEverything: isAll)
        board.lastCarried = list
        board.shelf = HouseholdGroceryShelf(lines: lines.filter { !ids.contains($0.id) }, basics: board.shelf.basics, mayWrite: board.shelf.mayWrite)
    }

    /// `line` with other contents, in its place.
    private func made(_ line: HouseholdGroceryLine, name: String? = nil, amounts: [HouseholdItemID: HouseholdGroceryAmount] = [:], list: HouseholdGroceryList? = nil,
                      isTicked: Bool = false) -> HouseholdGroceryLine {
        let parts = line.parts.map { part in
            HouseholdGroceryPart(item: part.item, dinnerName: part.dinnerName, recipe: part.recipe, cookFor: part.cookFor, amount: amounts[part.item] ?? part.amount,
                                 batch: part.isForADinner ? part.item : nil)
        }
        let isChanged = parts.map(\.amount) != line.parts.map(\.amount)
        return HouseholdGroceryLine(list: list ?? line.list, name: name ?? line.name, amount: isChanged ? Self.sum(parts) : line.amount, isTicked: isTicked, parts: parts,
                                    addedKey: line.addedKey)
    }

    /// The sum of counts in one unit, else the first one's amount.
    private static func sum(_ parts: [HouseholdGroceryPart]) -> HouseholdGroceryAmount {
        var total = 0.0, unit = ""
        for part in parts {
            guard case .measure(let quantity, let its, _) = part.amount, unit.isEmpty || unit == its else { return parts.first?.amount ?? .none }
            (total, unit) = (total + quantity, its)
        }
        return .measure(total, unit: unit)
    }

    private func replace(_ line: HouseholdGroceryLine, with new: HouseholdGroceryLine?) { show(lines.filter { $0.id != line.id } + [new].compactMap { $0 }) }

    /// Somebody else ticks a line while it is looked at here.
    func tick(_ line: HouseholdGroceryLine) { replace(line, with: made(line, isTicked: true)) }
    /// Somebody else takes a line off.
    func remove(_ line: HouseholdGroceryLine) { replace(line, with: nil) }

    private func putBack(_ line: HouseholdGroceryLine) {
        // R2: the two lists.
        for (list, carried) in board.carried {
            board.carried[list] = HouseholdGroceryCarried(lines: carried.lines.filter { $0.id != line.id }, wasEverything: false)
        }
        replace(line, with: made(line))
    }

    private func save(_ line: HouseholdGroceryLine, _ edit: HouseholdGroceryEdit) -> HouseholdGroceryChange {
        switch board.standing(of: line) {
        case .inBasket: return .tickedMeanwhile
        case .gone: return .goneMeanwhile
        case .open where mineIsFull && edit.list == .mine && line.list == .everyones: return .refused
        case .open:
            replace(line, with: made(line, name: edit.name, amounts: edit.amounts, list: edit.list))
            said("saved \(edit.name)")
            return .done
        }
    }

    /// The scene's actions.
    func actions() -> HouseholdGroceryActions {
        var actions = HouseholdGroceryActions.inert
        let week = week
        actions.week = { _ in week }
        actions.recipes = { HouseholdGroceryFixtures.book }
        actions.isBasic = { [weak self] names in HouseholdGroceryNames.matches(names, basics: self?.board.shelf.basics.map(\.name) ?? []) }
        actions.tick = { [weak self] in self?.tick($0) }
        actions.remove = { [weak self] in self?.remove($0) }
        actions.putBack = { [weak self] in self?.putBack($0) }
        actions.move = { [weak self] line in
            guard let self, !(mineIsFull && line.list == .everyones) else { return .refused }
            replace(line, with: made(line, list: line.list.other))
            return .done
        }
        actions.save = { [weak self] line, edit in self?.save(line, edit) ?? .done }
        actions.putBackWithChange = { [weak self] line, edit in
            self?.replace(line, with: self?.made(line, name: edit.name, amounts: edit.amounts, list: edit.list))
            return .done
        }
        actions.readSyncNote = { [weak self] in
            guard let self else { return }
            board.syncNoteWasRead = true
            show(lines)
        }
        actions.carryIn = { [weak self] list, gone in
            guard let self else { return }
            carry(list, gone, isAll: false)
            store.household.showGroceries(board)
        }
        wireAdding(&actions)
        return actions
    }

    private func wireAdding(_ actions: inout HouseholdGroceryActions) {
        actions.add = { [weak self] picks in
            guard let self, !(mineIsFull && board.sharing == .basics) else { return .refused }
            addings += 1
            said("added \(addings)x " + picks.map { pick in pick.cookFor.map { "\($0)" } ?? "page" }.joined(separator: " "))
            return .done
        }
        actions.isWhole = { id in HouseholdGroceryFixtures.book.first { $0.recipe == id }?.name != HouseholdGroceryFixtures.unfound }
        actions.addTyped = { [weak self] thing, list in
            guard let self, !(mineIsFull && list == .mine) else { return .refused }
            show(lines + [HouseholdGroceryFixtures.typed(thing.name, thing.amount, on: list, at: 100 + lines.count)])
            return .done
        }
        actions.addBasic = { [weak self] name in
            guard let self else { return }
            show(lines, basics: board.shelf.basics + [HouseholdGroceryBasic(id: HouseholdGroceryNames.basicID(name), name: name)])
        }
        actions.removeBasic = { [weak self] basic in
            guard let self else { return }
            show(lines, basics: board.shelf.basics.filter { $0.id != basic.id })
        }
    }
}
#endif
