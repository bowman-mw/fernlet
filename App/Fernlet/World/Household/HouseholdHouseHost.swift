// HouseholdHouseHost.swift
// Fernlet
//
// The household's house with its ways out (household step 4a): the page (`HouseholdHousePage`) draws a board and calls its actions;
// this host gives it the board as it was when the house opened (somebody else's change shows from the next opening, one made here at
// once: ``HouseholdOwnChange``) and opens what lives outside it: the shopping list (pushed), the home gym's place (its setup sheet, at
// the place marked as the household's, or the places when none is) and Manage, the household's page (pushed).
//
// Three ways in, all through here (owner, 2026-12-17): a tap on the household's home on the map, and the household's button in the
// passport (both the house as a sheet, `HouseholdHouseSheetHost`), and the row "The house" on the household page (pushed into its
// stack; there Manage is the way back, so it isn't offered).

import FernletUI
import SwiftUI

/// Whether a board that arrives now is the person's own change showing: the desks write what they do in their own time, so the boards
/// of the next few seconds are taken; after that the page stands still again, whatever somebody else does.
nonisolated struct HouseholdOwnChange: Equatable, Sendable {
    /// How long what was just done may take to be written and read back.
    static let window: TimeInterval = 8
    private var until = Date.distantPast

    /// The person did something here, or came back from where they may have.
    mutating func made(at now: Date = Date()) { until = now.addingTimeInterval(Self.window) }

    /// Whether a board that arrives at `now` is taken.
    func isShowing(at now: Date = Date()) -> Bool { now < until }
}

/// The house, opened from the map, the passport or the household page.
struct HouseholdHouseHost: View {
    let store: FernletStore
    /// Whether Manage is offered: not where the household's page is what opened the house.
    var offersManage = true
    /// The board as it was when the house opened, and as the person's own changes left it since; `nil` before it opens and once
    /// there is no house here.
    @State private var board: HouseholdHouseBoard?
    @State private var showsGroceries = false
    @State private var gymSetup: HouseholdHouseGymSetup?
    /// Plants or Pets pushed from their tile (step 4b).
    @State private var showsPlants = false
    @State private var showsPets = false
    @State private var showsManage = false
    @State private var own = HouseholdOwnChange()
    @Environment(\.dismiss) private var dismiss

    /// Whether something the house opened is up: what the person does there shows in the house when they are back.
    private var isOut: Bool { showsGroceries || showsPlants || showsPets || showsManage || gymSetup != nil }

    var body: some View {
        Group {
            if let board {
                HouseholdHousePage(board: board, actions: actions).equatable()
            } else {
                Color.clear
            }
        }
        .navigationDestination(isPresented: $showsGroceries) { HouseholdGroceryPage(store: store).equatable() }
        .navigationDestination(isPresented: $showsPlants) { HouseholdPlantsHost(store: store) }
        .navigationDestination(isPresented: $showsPets) { HouseholdPetsHost(store: store) }
        .navigationDestination(isPresented: $showsManage) { HouseholdPageHost(store: store, isInTheHouse: true) }
        .sheet(item: $gymSetup) { setup in WorkoutLocationSetupView(store: store, editing: setup.place).fernletSheet() }
        .onAppear(perform: open)
        // Back from a tile or Manage: the house says what the person did there, now and as soon as it is written down.
        .onChange(of: isOut) { _, isOut in
            guard !isOut, board != nil else { return }
            own.made()
            store.refreshHouseholdHouseBoard()
            if let house = store.household.house { board = house }
        }
        .onChange(of: store.household.house) { _, house in
            guard let house, board != nil, isOut || own.isShowing() else { return }
            board = house
        }
        .onDisappear { store.householdScreenClosed() }
        // The part switched off here, a pause, a decoy: the house goes.
        .onChange(of: store.household.house == nil) { _, isGone in
            guard isGone, board != nil else { return }
            board = nil
            dismiss()
        }
    }

    /// Reads the house once, as it is now.
    private func open() {
        guard board == nil else { return }
        store.refreshHouseholdHouseBoard()
        board = store.household.house
        store.householdScreenOpened()
    }

    /// The store's actions, with the ways out this host opens, and Decorate's change shown at once.
    private var actions: HouseholdHouseActions {
        var actions = store.household.houseActions
        let apply = actions.apply
        actions.apply = { from, to in
            own.made()
            apply(from, to)
            if board?.mayWrite == true { board?.room = to }
        }
        actions.openGroceries = { showsGroceries = true }
        actions.openGym = { gymSetup = HouseholdHouseGymSetup(place: store.household.gym.place) }
        actions.openPlants = { showsPlants = true }
        actions.openPets = { showsPets = true }
        actions.openManage = offersManage ? { showsManage = true } : nil
        return actions
    }
}

/// The house as a sheet over the map or the passport: the wooden plate with the household's name, and its own stack.
struct HouseholdHouseSheetHost: View {
    let store: FernletStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        WorldPanelFrame(panel: .friends, title: store.household.house?.household ?? "", icon: WorldPlaceSprites.house, onClose: { dismiss() }) {
            NavigationStack { HouseholdHouseHost(store: store) }
        }
    }
}

/// The home gym's setup sheet, opened from the house's Gym tile: at the place that uses the household's list here, or the places.
nonisolated struct HouseholdHouseGymSetup: Identifiable {
    /// The place marked as the household's; `nil` opens the list of places.
    let place: UUID?

    /// One sheet at a time.
    var id: String { place?.uuidString ?? "places" }
}
