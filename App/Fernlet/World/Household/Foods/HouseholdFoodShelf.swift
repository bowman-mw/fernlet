// HouseholdFoodShelf.swift
// Fernlet
//
// Products and foods, in one place (household step 2e): everybody's scanned products and foods made by hand, behind a row in
// the recipe book. Three chips (All, the household, Just you), a search field, a button that scans, and two groups. A tap
// opens the food's own page; a scan opens the product if anyone here has it, and otherwise saves a new one. Nothing is logged
// by looking. Ingredients that came in with a recipe are not here: they belong to it.
//
// The page is there only while the household's products show on this device: switched off, left, or after the duress code, it
// closes and the recipe book under it is today's.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import FoodCatalog
import SwiftUI

/// The row in the recipe book that opens the page: "Products and foods · 38".
struct HouseholdFoodShelfRow: View {
    let board: HouseholdFoodBoard
    let open: () -> Void

    var body: some View {
        FernletFramedSection {
            HouseholdButtonRow(label: HouseholdRowLabel(icon: .sprite(WorldSprites.barcode), title: Text(HouseholdFoodCopy.bookRow(board.entries(.all).count)),
                                                        detail: Text(HouseholdFoodCopy.bookRowLine)), action: open)
                .accessibilityIdentifier("recipeBook.foods")
        }
    }
}

/// The Products and foods page.
///
/// **Equatable, and the book applies `.equatable()`.** The stack rebuilds a pushed page from its destination closure on each
/// of its updates, with new closures; this page has a destination of its own, so without the comparison the two sent each
/// other round for ever (see `RecipeCreationOptionsView`). The closures keep their meaning for as long as the page is open.
struct HouseholdFoodShelf: View, Equatable {
    var store: FernletStore
    /// The recipe book's toast route for what is logged from a food's page.
    var onMealsLogged: MealLogReporter = .none
    /// Closes the page: there is nothing to show any more.
    var close: () -> Void = {}

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.store === rhs.store }

    /// What the page pushes: the scanner, or one food.
    private enum Stop: Hashable {
        case scan
        case food(HouseholdFoodAddress)
    }

    @State private var show = HouseholdFoodBoard.Show.all
    @State private var query = ""
    @State private var folded: Set<HouseholdFoodKind> = []
    /// How many rows of a group are drawn; more come with "12 more".
    @State private var drawn: [HouseholdFoodKind: Int] = [:]
    @State private var stop: Stop?

    /// How many rows a group starts with, and how many each "more" adds: a long shelf stays quick to open.
    static let rowsAtOnce = 60

    private var board: HouseholdFoodBoard { store.household.foods }
    private var asked: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if board.isPaused {
                    HouseholdNoticeCard(sprite: WorldSprites.lock, title: Text(HouseholdPageCopy.pausedTitle(board.household)), detail: Text(HouseholdFoodCopy.pausedLine))
                        .accessibilityIdentifier("householdFoods.paused")
                }
                HouseholdFoodSearchRow(text: $query) { stop = .scan }
                shelf
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .fernletPageBackground()
        // A food's page goes "Back", as its drawing has it: the page's own title is too long for the button.
        .fernletPushedPage(verbatim: AddressedCopy.plain(HouseholdPageCopy.partProducts), backTitle: "Back")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneToolbar()
        .navigationDestination(item: $stop) { destination($0) }
        .onChange(of: board.isOn, initial: true) { _, isOn in if !isOn { close() } }
    }

    // MARK: - The groups

    @ViewBuilder private var shelf: some View {
        if board.listing.entries.isEmpty, board.listing.unreadable.isEmpty {
            HouseholdJoinBodyText(text: Text(HouseholdFoodCopy.empty)).accessibilityIdentifier("householdFoods.empty")
        } else {
            HouseholdFoodChips(board: board, show: $show)
            let groups = HouseholdFoodKind.allCases.map { (kind: $0, entries: board.entries(show, kind: $0, matching: query)) }
            if groups.allSatisfy(\.entries.isEmpty), unreadable.isEmpty {
                HouseholdJoinBodyText(text: Text(asked.isEmpty ? HouseholdFoodCopy.empty : HouseholdFoodCopy.noMatch(asked)))
                    .accessibilityIdentifier("householdFoods.nothing")
            }
            ForEach(groups, id: \.kind) { group in
                section(group.kind, entries: group.entries, unreadable: group.kind == .scanned ? unreadable : [])
            }
        }
    }

    /// One group under its wooden sign, which folds it. As drawn, Just you starts without a sign: its first group is the
    /// scanned products.
    @ViewBuilder
    private func section(_ kind: HouseholdFoodKind, entries: [HouseholdFoodEntry], unreadable: [HouseholdAddedBy]) -> some View {
        if !entries.isEmpty || !unreadable.isEmpty {
            let hasSign = show != .justMine || kind == .byHand
            let isFolded = hasSign && asked.isEmpty && folded.contains(kind)
            if hasSign {
                RecipeBookGroupSign(title: Text(kind == .scanned ? HouseholdFoodCopy.products : HouseholdFoodCopy.madeByHand), count: entries.count,
                                    isFolded: isFolded, onToggle: asked.isEmpty ? { fold(kind) } : nil)
            }
            if !isFolded { rows(kind, entries: entries, unreadable: unreadable) }
        }
    }

    private func rows(_ kind: HouseholdFoodKind, entries: [HouseholdFoodEntry], unreadable: [HouseholdAddedBy]) -> some View {
        let count = drawn[kind] ?? Self.rowsAtOnce
        return FernletFramedSection {
            // R2: bounded by the rows asked for so far.
            ForEach(entries.prefix(count)) { entry in
                HouseholdFoodRow(entry: entry, looks: board.looks) { stop = .food(entry.address) }
            }
            if entries.count > count {
                Button { drawn[kind] = count + Self.rowsAtOnce } label: {
                    HouseholdJoinRowWords(title: Text(HouseholdRecipeCopy.putInMoreRows(entries.count - count)), bold: false)
                }
                .buttonStyle(FernletRowButtonStyle(showsChevron: false))
                .accessibilityIdentifier("householdFoods.more")
            }
            ForEach(Array(unreadable.enumerated()), id: \.offset) { _, person in
                HouseholdUnreadableFoodRow(person: person, look: board.looks[person.member])
            }
        }
    }

    /// Who saved the foods "Update Fernlet to see this" stands for, once each: not under Just you, and never in a search, which
    /// they have no words for.
    private var unreadable: [HouseholdAddedBy] {
        guard show != .justMine, asked.isEmpty else { return [] }
        return board.listing.unreadable.flatMap { Array(repeating: $0.addedBy, count: min($0.count, Self.rowsAtOnce)) }
    }

    private func fold(_ kind: HouseholdFoodKind) {
        if folded.remove(kind) == nil { folded.insert(kind) }
    }

    // MARK: - What it opens

    @ViewBuilder private func destination(_ stop: Stop) -> some View {
        switch stop {
        case .scan:
            HouseholdFoodScanPage(store: store) { food in self.stop = .food(food) }.equatable()
        case .food(let food):
            HouseholdFoodPage(store: store, food: food, onMealsLogged: onMealsLogged, open: { self.stop = .food($0) }, close: { self.stop = nil })
                .id(food)
        }
    }
}

/// The page's own scanner: a product anyone here has saved opens its page; another one gets a name first. Nothing is logged.
///
/// The naming screen takes the scanner's place instead of going on top of it: the food's page then takes the place of both,
/// which a page pushed above this one would not give up. Back from either is the shelf.
struct HouseholdFoodScanPage: View, Equatable {
    var store: FernletStore
    /// Opens the food found, or just saved.
    let open: (HouseholdFoodAddress) -> Void
    @State private var notFound: ScannedBarcode?

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.store === rhs.store }

    var body: some View {
        ZStack {
            if let notFound {
                BarcodeNotFoundView(store: store, barcode: notFound.code, onCreated: { open(.mine($0.id)) })
            } else {
                BarcodeScanView { code in
                    if let food = store.householdFood(scanned: code) { open(food) } else { notFound = ScannedBarcode(code: code) }
                }
            }
        }
    }
}

extension FernletStore {
    /// The food of the Products and foods page a barcode finds: the person's own, else somebody else's here. One of Fernlet's
    /// own list is on no page, so it is none.
    func householdFood(scanned code: String) -> HouseholdFoodAddress? {
        guard let scan = foodCatalog.scan(code), scan.place != .catalog else { return nil }
        return household.foods.entry(scan.food.id)?.address
    }
}
