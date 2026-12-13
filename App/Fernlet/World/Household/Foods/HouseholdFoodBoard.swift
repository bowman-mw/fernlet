// HouseholdFoodBoard.swift
// Fernlet
//
// What the Products and foods page, a product's page, the amount sheet and the recipe book read of a household's products and
// foods (step 2e), as one plain value kept in `HouseholdState.foods`: the listing, looked up by the ids rows and meals hold,
// and the words a sentence needs (the household's name, "iPhone"). Made again after every refresh, every act and every
// change of the person's own foods, never while a view draws. EMPTY with no household, in a decoy and with products and
// foods switched off here: every screen then draws exactly today's app, and there is no page.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Where a food's own page is found: what a row, a tile or a link opens. Not by the food's id alone: anybody can put one in
/// under the id of somebody else's, and each has a page.
nonisolated enum HouseholdFoodAddress: Hashable, Sendable {
    /// One of the person's own, shared or not, by its id: it stays the same when it goes into the household and out again.
    case mine(UUID)
    /// Somebody else's, by whose and which it is.
    case theirs(HouseholdFoodKey)
}

extension HouseholdFoodEntry {
    /// What opens its page.
    nonisolated var address: HouseholdFoodAddress {
        if !isMine, let key { return .theirs(key) }
        return .mine(food.id)
    }
}

/// The household's products and foods as the screens read them.
nonisolated struct HouseholdFoodBoard: Equatable, Sendable {
    /// Which of them the page lists: its three chips.
    enum Show: CaseIterable, Equatable, Sendable {
        /// Everybody's, and the person's own ones that are just theirs.
        case all
        /// What is in the household, the person's shared ones among it.
        case household
        /// The person's own that nobody else sees.
        case justMine
    }

    /// Everybody's foods, whose each is, where the person's own stand, and what to ask.
    var listing = HouseholdFoodListing() { didSet { index = HouseholdFoodBoardIndex(listing) } }
    /// The household's name as a sentence says it.
    var household = ""
    /// This device's word in a sentence ("iPhone").
    var device = ""
    /// Whether the household is paused on this device: what is here still scans and logs.
    var isPaused = false
    /// The companions this device knows, the person's own among them.
    var looks: [HouseholdMemberID: CompanionAppearance] = [:]

    private var index = HouseholdFoodBoardIndex()

    /// Whether there is a page, a tag or a switch at all.
    var isOn: Bool { listing.isOn }

    /// The entry of the food a scan, a search, a tile or a meal holds by `id`: the one that id means.
    func entry(_ id: UUID) -> HouseholdFoodEntry? { index.byFood[id] }

    /// The entry a page is of.
    func entry(_ address: HouseholdFoodAddress) -> HouseholdFoodEntry? {
        switch address {
        case .mine(let id): index.byFood[id].flatMap { $0.isMine ? $0 : nil }
        case .theirs(let key): index.byKey[key]
        }
    }

    /// The entry of one of the household's.
    func entry(_ key: HouseholdFoodKey) -> HouseholdFoodEntry? { index.byKey[key] }

    /// Whose tag a food carries: everyone's for what is shared, `nil` for one that is just the person's and one of Fernlet's
    /// own list.
    func tag(_ id: UUID) -> HouseholdAddedBy? { isOn ? entry(id)?.addedBy : nil }

    /// The versions people shared of one, by name.
    func versions(of entry: HouseholdFoodEntry) -> [HouseholdFoodEntry] { entry.versions.compactMap { index.byKey[$0] } }

    /// What a chip lists, by name, narrowed to the words in the search field. `kind` is its group on the page: Products, or
    /// Made by hand.
    func entries(_ show: Show, kind: HouseholdFoodKind? = nil, matching query: String = "") -> [HouseholdFoodEntry] {
        let words = FoodItemSearch.normalized(query).split(separator: " ")
        return listing.entries.filter { entry in
            guard show == .all || (show == .household) == entry.isShared, kind.map({ entry.kind == $0 }) ?? true else { return false }
            guard !words.isEmpty else { return true }
            let said = FoodItemSearch.normalized([entry.food.name, entry.food.brandSource ?? ""].joined(separator: " "))
            return words.allSatisfy(said.contains)
        }
    }

    /// The web products other people put in, by name: the recipe book lists them under Imported products beside the person's
    /// own, with their tags. The book knows a product by its id alone, so one put in under another's id is on the page of
    /// products and foods only.
    var othersImportedProducts: [HouseholdFoodEntry] {
        listing.entries.filter { !$0.isMine && $0.food.tags.contains("web-import") && entry($0.food.id)?.key == $0.key }
    }

    /// How many of each kind are just the person's: the counts beside the put-in screen's two switches.
    var countsToPutIn: [HouseholdFoodKind: Int] {
        Dictionary(uniqueKeysWithValues: HouseholdFoodKind.allCases.map { ($0, listing.justMine($0).count) })
    }

    /// The question of one of the person's own that they changed on another device, by its id.
    func question(_ id: UUID) -> HouseholdFoodQuestion? { entry(id)?.question }
}

/// The listing's entries by what the screens look them up with.
nonisolated struct HouseholdFoodBoardIndex: Equatable, Sendable {
    /// By the id a meal or a line points at, and by the person's own id.
    private(set) var byFood: [UUID: HouseholdFoodEntry] = [:]
    /// Those of the household.
    private(set) var byKey: [HouseholdFoodKey: HouseholdFoodEntry] = [:]

    /// Of no listing.
    init() {}

    /// Works it out from `listing`. An id means the person's own food before anybody else's, then that of whoever first shared
    /// it (`HouseholdFoodEntry.answersForItsID`, the rule of a scan and a search); one put in under it later is found by its
    /// key alone.
    init(_ listing: HouseholdFoodListing) {
        // R2: bounded by the rows one phone holds, and by the person's own foods.
        for entry in listing.entries {
            if let key = entry.key { byKey[key] = entry }
            guard entry.isMine || entry.answersForItsID else { continue }
            for id in Set([entry.food.id, entry.bookID].compactMap({ $0 })) where byFood[id] == nil || (entry.isMine && byFood[id]?.isMine != true) {
                byFood[id] = entry
            }
        }
    }
}

extension FernletStore {
    /// Runs one act of the person's on their foods. The board is worked out once, at its end, however many saves and notes it
    /// comes to: nothing in an act reads it.
    @discardableResult
    func asOneFoodAct<Answer>(_ act: () -> Answer) -> Answer {
        household.foodActsUnderWay += 1
        let answer = act()
        household.foodActsUnderWay -= 1
        if household.foodActsUnderWay == 0, household.foodBoardIsOwed { refreshHouseholdFoodBoard() }
        return answer
    }

    /// Works the foods' board out again, from what the household and the person's foods say now; at the end of an act under
    /// way. Nothing in a decoy, and not over a test scene.
    func refreshHouseholdFoodBoard() {
        household.foodBoardIsOwed = household.foodActsUnderWay > 0
        guard !household.isStaged, !household.foodBoardIsOwed else { return }
        guard let desk = householdFoods else {
            household.showFoods(HouseholdFoodBoard())
            return
        }
        let model = household.model
        var board = HouseholdFoodBoard()
        let names = Dictionary(model.people.compactMap { person in person.name.map { (person.member, $0) } }, uniquingKeysWith: { first, _ in first })
        board.listing = desk.listing(names: names, wait: model.recipeWait)
        board.household = model.householdWord
        board.device = model.thisWord
        board.isPaused = model.recipeWait == .paused
        for person in model.people {
            board.looks[person.member] = person.isMe ? settings.companionAppearance : person.look
        }
        household.showFoods(board)
    }
}
