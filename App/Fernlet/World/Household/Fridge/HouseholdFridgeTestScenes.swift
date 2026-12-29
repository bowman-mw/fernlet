// HouseholdFridgeTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the fridge's screens (household step 4d), one a drawing, so each can be drawn on a simulator without a
// second phone. `FERNLET_UI_TEST_HOUSEHOLD_FRIDGE=<scene>` names one; ``HouseholdFridgeTestSceneHost`` opens the app's own
// screen on a store in memory, with the drawing's tubs staged. Nothing real is read, asked or kept. The buttons act on the
// staged boards (`HouseholdFridgeSceneKitchen`, and the table's kitchen for the table).
//
// Scenes, by the drawings' ids with `fr_` before them: `fr_u1` … `fr_u6` (putting away), `fr_f1` … `fr_f3`, `fr_f5`, `fr_f6`
// (the fridge; `f4` was not picked), `fr_e1` … `fr_e7` (Eat and Gone), `fr_y1` … `fr_y5` (alone, off, blocked, iCloud, the
// duress code), `fr_g1`, `fr_g2` (on Food; `g3` was not picked).
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// What a scene opens.
enum HouseholdFridgeSceneScreen {
    /// The table's page.
    case table
    /// The fridge's page, with what opens on it.
    case fridge(HouseholdFridgeOpening?)
    /// A tub's page.
    case tubPage(HouseholdFridgeTub)
    /// The sheet for how much of a tub.
    case eat(HouseholdFridgeTub)
    /// Log meal's list of the tubs.
    case pick
    /// A meal in the Food tray's slot sheet, with the question open or not.
    case tray(isAsking: Bool)
    /// The notice that one pot makes one tub.
    case alreadyIn
    /// The fifteen tubs.
    case kinds
    /// The two rows on Food.
    case foodRows
}

/// One scene: the screen, the boards behind it, and what happens once it is up.
struct HouseholdFridgeTestScene {
    let screen: HouseholdFridgeSceneScreen
    var table = HouseholdTableFixtures.board([])
    var fridge = HouseholdFridgeBoard()
    /// What Leftovers offers.
    var offer: HouseholdLeftoversOffer?
    /// The strip up when it opens: its words and the dish.
    var strip: (words: LocalizedStringResource, dish: String)?
    /// The meal whose logged strip is up when it opens.
    var logged: Meal?
    /// Somebody does this a moment after the screen opened.
    var after: (@MainActor (HouseholdFridgeSceneKitchen) -> Void)?
}

/// The fridge's DEBUG test scenes.
enum HouseholdFridgeTestScenes {
    /// The scene asked for at launch, if any (`UITestSupport.householdFridgeScene`).
    static var requested: String? { UITestSupport.householdFridgeScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name.
    nonisolated static let names = [
        "fr_u1", "fr_u2", "fr_u3", "fr_u4", "fr_u5", "fr_u6", "fr_f1", "fr_f2", "fr_f3", "fr_f5", "fr_f6", "fr_e1", "fr_e2", "fr_e3", "fr_e4", "fr_e5", "fr_e6", "fr_e7",
        "fr_y1", "fr_y2", "fr_y3", "fr_y4", "fr_y5", "fr_g1", "fr_g2"
    ]

    typealias Fix = HouseholdFridgeFixtures
    typealias Table = HouseholdTableFixtures

    /// The scene `name`, or nil for a name no scene has.
    static func scene(named name: String) -> HouseholdFridgeTestScene? {
        guard names.contains(name) else { return nil }
        return putScene(name) ?? fridgeScene(name) ?? eatScene(name) ?? safetyScene(name) ?? foodScene(name)
    }

    /// Putting away, from the table and from the tray.
    private static func putScene(_ name: String) -> HouseholdFridgeTestScene? {
        let mine = Table.dish(Table.chili, by: Table.mike, at: Table.tenPastSix), fridge = Fix.board([])
        switch name {
        case "fr_u1": return HouseholdFridgeTestScene(screen: .table, table: Table.board([mine]), fridge: fridge)
        case "fr_u2": return HouseholdFridgeTestScene(screen: .table, table: Table.board([Table.samsBread]), fridge: Fix.board([Fix.chili]),
                                                      strip: (HouseholdFridgeCopy.inTheFridge, "Turkey chili"))
        case "fr_u3": return HouseholdFridgeTestScene(screen: .tray(isAsking: false), fridge: fridge, offer: Fix.offer())
        case "fr_u4": return HouseholdFridgeTestScene(screen: .tray(isAsking: true), fridge: fridge, offer: Fix.offer())
        case "fr_u5": return HouseholdFridgeTestScene(screen: .tray(isAsking: true), fridge: fridge, offer: Fix.offer(mineFirst: true))
        case "fr_u6": return HouseholdFridgeTestScene(screen: .alreadyIn, table: Table.board([mine]), fridge: Fix.board([Fix.chili]))
        default: return nil
        }
    }

    /// The fridge.
    private static func fridgeScene(_ name: String) -> HouseholdFridgeTestScene? {
        let myChili = Fix.tub(Table.chili, by: Fix.you, daysAgo: 0, hour: 11, minute: 30), milder = Fix.tub(Fix.milder, by: Fix.rae, daysAgo: 2)
        switch name {
        case "fr_f1": return HouseholdFridgeTestScene(screen: .fridge(nil), fridge: Fix.board(Fix.four))
        case "fr_f2": return HouseholdFridgeTestScene(screen: .fridge(nil), fridge: Fix.board([Fix.myRice, Fix.chili]))
        case "fr_f3": return HouseholdFridgeTestScene(screen: .fridge(nil), fridge: Fix.board([myChili, milder]))
        case "fr_f5": return HouseholdFridgeTestScene(screen: .kinds, fridge: Fix.board([]))
        case "fr_f6": return HouseholdFridgeTestScene(screen: .fridge(nil), fridge: Fix.board([]))
        default: return nil
        }
    }

    /// Eat and Gone.
    private static func eatScene(_ name: String) -> HouseholdFridgeTestScene? {
        var had = Fix.chili
        had.hadSome = true
        switch name {
        case "fr_e1": return HouseholdFridgeTestScene(screen: .eat(Fix.chili), fridge: Fix.board(Fix.four))
        case "fr_e2": return HouseholdFridgeTestScene(screen: .fridge(nil), fridge: Fix.board([had, Fix.pesto]), logged: Fix.meal(Table.chili, type: .lunch))
        case "fr_e3": return HouseholdFridgeTestScene(screen: .fridge(nil), fridge: Fix.board([Fix.pesto]), strip: (HouseholdFridgeCopy.gone, "Turkey chili"))
        case "fr_e4": return HouseholdFridgeTestScene(screen: .eat(Fix.raesStirFry), fridge: Fix.board([Fix.raesStirFry]))
        case "fr_e5": return HouseholdFridgeTestScene(screen: .eat(Fix.pesto), fridge: Fix.board([Fix.chili, Fix.pesto])) { $0.take(Fix.pesto.key) }
        case "fr_e6": return HouseholdFridgeTestScene(screen: .tubPage(Fix.myRice), fridge: Fix.board([Fix.myRice, Fix.chili]))
        case "fr_e7": return HouseholdFridgeTestScene(screen: .pick, fridge: Fix.board([Fix.chili, Fix.pesto]))
        default: return nil
        }
    }

    /// Alone, switched off, blocked, iCloud sync off, the duress code.
    private static func safetyScene(_ name: String) -> HouseholdFridgeTestScene? {
        switch name {
        case "fr_y1": HouseholdFridgeTestScene(screen: .fridge(nil), fridge: Fix.board([Fix.chili]), offer: Fix.offer(asks: false),
                                               strip: (HouseholdFridgeCopy.inTheFridge, "Turkey chili"))
        case "fr_y2": HouseholdFridgeTestScene(screen: .fridge(nil), fridge: Fix.board([Fix.chili], catchUpIsOff: true))
        case "fr_y3": HouseholdFridgeTestScene(screen: .fridge(nil), fridge: Fix.board([Fix.chili, Fix.pesto]))
        case "fr_y4": HouseholdFridgeTestScene(screen: .tray(isAsking: true), fridge: Fix.board([]), offer: Fix.offer(mineStaysOn: "iPhone"))
        case "fr_y5": HouseholdFridgeTestScene(screen: .tray(isAsking: false), table: HouseholdTableBoard())
        default: nil
        }
    }

    /// On Food.
    private static func foodScene(_ name: String) -> HouseholdFridgeTestScene? {
        switch name {
        case "fr_g1": HouseholdFridgeTestScene(screen: .foodRows, table: Table.board([Table.myChili, Table.samsBread]), fridge: Fix.board(Fix.four))
        case "fr_g2": HouseholdFridgeTestScene(screen: .foodRows, fridge: Fix.board([]))
        default: nil
        }
    }
}

/// Opens one scene on a store of its own.
struct HouseholdFridgeTestSceneHost: View {
    /// The scene's name.
    let name: String
    @State private var made: (store: FernletStore, scene: HouseholdFridgeTestScene)?
    @State private var toasts = FernletToastPresenter()
    @State private var showsSheet = true
    /// What was done last, for a UI test to read.
    @State private var said = ""

    var body: some View {
        Group {
            if let made { screen(made.scene, store: made.store) } else { FernletDottedPage().ignoresSafeArea() }
        }
        .overlay(alignment: .bottom) { FernletToastHost(toasts).padding(.horizontal, 16).padding(.bottom, 8) }
        .environment(\.fernletToastPresenter, toasts)
        .overlay(alignment: .topLeading) {
            if !said.isEmpty { Text(verbatim: said).font(.system(size: 4)).opacity(0.1).accessibilityIdentifier("scene.said") }
        }
        .task { await make() }
    }

    private func make() async {
        guard made == nil, let scene = HouseholdFridgeTestScenes.scene(named: name) else { return }
        let store = HouseholdTableSceneStore.make(HouseholdTableTestScene(screen: .food, board: scene.table))
        store.household.showFridge(scene.fridge)
        let tables = HouseholdTableSceneKitchen(store.household, board: scene.table)
        store.household.tableActions = tables.actions()
        let kitchen = HouseholdFridgeSceneKitchen(store.household, board: scene.fridge)
        (kitchen.offer, kitchen.alreadyBy) = (scene.offer, nil)
        kitchen.said = { said = $0 }
        store.household.fridgeActions = kitchen.actions()
        made = (store, scene)
        if let strip = scene.strip { toasts.show(store.household.fridgeStrip(strip.words, dish: strip.dish, undo: .gone(HouseholdFridgeFixtures.chili.key))) }
        guard let after = scene.after else { return }
        do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
        after(kitchen)
    }

    @ViewBuilder
    private func screen(_ scene: HouseholdFridgeTestScene, store: FernletStore) -> some View {
        let fixedNow = HouseholdFridgeFixtures.now
        switch scene.screen {
        case .table: pushed { HouseholdTablePage(store: store, openRecipeBook: {}, fixedNow: HouseholdTableFixtures.now).equatable() }
        case .fridge(let opening):
            pushed { HouseholdFridgePage(store: store, opening: opening, fixedNow: fixedNow).equatable() }
                .overlay(alignment: .bottom) { logged(scene.logged, store: store) }
        case .tubPage(let tub): pushed { HouseholdFridgeTubPage(store: store, tub: tub, fixedNow: fixedNow).equatable() }
        case .eat(let tub): over { HouseholdFridgeEatSheet(household: store.household, tub: tub, now: fixedNow) }
        case .pick: over { HouseholdFridgePickSheet(household: store.household, fixedNow: fixedNow) }
        case .tray(let isAsking): over { HouseholdFridgeTrayStandIn(store: store, offer: isAsking ? scene.offer : nil) }
        case .alreadyIn: board { HouseholdFridgeAlreadyInCard(notice: HouseholdFridgeAlreadyIn(by: "Rae", dish: "Turkey chili")) {} }
        case .kinds: board { HouseholdTubKindsGrid() }
        case .foodRows: board { HouseholdFoodRows(household: store.household, openTable: {}, openFridge: {}) }
        }
    }

    /// The logged strip of a meal, at the bottom.
    @ViewBuilder
    private func logged(_ meal: Meal?, store: FernletStore) -> some View {
        if let meal {
            let today = store.todayKey
            MealLogNotificationView(notification: MealLogNotification(meals: [meal], dayKey: today, todayKey: today), isUnderCursor: .constant(false),
                                    onUndo: { said = "undone" }, onAdjust: { said = "adjust" }, tableLine: { nil })
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
        }
    }

    private func board(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        ScrollView { VStack(spacing: 14) { content() }.padding(18) }.fernletPageBackground()
    }

    private func pushed(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        NavigationStack(path: .constant([0])) {
            FernletDottedPage().ignoresSafeArea().navigationDestination(for: Int.self) { _ in content() }
        }
    }

    private func over(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        FernletDottedPage().ignoresSafeArea().sheet(isPresented: $showsSheet) { content().worldDesignLanguage() }
    }
}

/// The Food tray's slot sheet with one dinner, as `FoodTraySlotSheet` draws it, and Edit and Leftovers under the meal where the
/// store offers Leftovers. The app's own sheet gets the same buttons from the store's side.
private struct HouseholdFridgeTrayStandIn: View {
    let store: FernletStore
    /// The question, open.
    let offer: HouseholdLeftoversOffer?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: Text(verbatim: MealType.dinner.displayName), onDone: { dismiss() }) { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let meal = HouseholdTableFixtures.meal() {
                        TodayMealCard(store: store, meal: meal, onDelete: {}, onCorrect: {})
                        HouseholdLeftoversButtons(household: store.household, meal: meal, onEdit: {}, asking: offer, fixedNow: HouseholdTableFixtures.now)
                    }
                    Button {} label: {
                        HStack(spacing: 10) {
                            FernletIcon(.plus, scale: 2)
                            FoodTrayCopy.addLabel(for: .dinner)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ActionPillButtonStyle(.secondary))
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .foodSheetBackground()
    }
}

/// The fifteen tubs with their names (the drawing `f5`).
private struct HouseholdTubKindsGrid: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let columns = dynamicTypeSize.isAccessibilitySize ? 2 : 3
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            // R2: five rows of three, or eight of two.
            ForEach(Array(stride(from: 0, to: TubArt.Kind.allCases.count, by: columns)), id: \.self) { first in
                GridRow {
                    ForEach(Array(TubArt.Kind.allCases.dropFirst(first).prefix(columns)), id: \.self) { kind in
                        VStack(spacing: 4) {
                            WorldSpriteView(sprite: TubArt.sprite(kind), scale: 2)
                            Text(verbatim: kind.rawValue).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(8)
                        .background(WorldPalette.paper, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
    }
}
#endif
