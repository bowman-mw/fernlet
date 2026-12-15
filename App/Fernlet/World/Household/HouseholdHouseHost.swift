// HouseholdHouseHost.swift
// Fernlet
//
// The household's house with its ways out (household step 4a): the page (`HouseholdHousePage`) draws a board and calls its actions;
// this host gives it the board as it was when the house opened (somebody else's change shows from the next opening, one made here at
// once) and opens what lives outside it: the shopping list (pushed) and the home gym's place (its setup sheet, at the place marked
// as the household's, or the places when none is).
//
// Two ways in, both through here: "Go in" on the map's card (`FernletSheet.householdHouse`, in a NavigationStack of its own) and the
// row "The house" on the household page (pushed into Settings' stack).

import FernletUI
import SwiftUI

/// The house, opened from the map's card or the household page.
struct HouseholdHouseHost: View {
    let store: FernletStore
    /// The board as it was when the house opened, and as the person's own changes left it since; `nil` before it opens and once
    /// there is no house here.
    @State private var board: HouseholdHouseBoard?
    @State private var showsGroceries = false
    @State private var gymSetup: HouseholdHouseGymSetup?
    /// Plants or Pets pushed from their tile (step 4b).
    @State private var showsPlants = false
    @State private var showsPets = false
    @Environment(\.dismiss) private var dismiss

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
        .sheet(item: $gymSetup) { setup in WorkoutLocationSetupView(store: store, editing: setup.place).fernletSheet() }
        .onAppear(perform: open)
        // Back from Plants or Pets: their tiles say what the person did there.
        .onChange(of: showsPlants || showsPets) { _, isOut in
            guard !isOut, board != nil, let house = store.household.house else { return }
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
            apply(from, to)
            if board?.mayWrite == true { board?.room = to }
        }
        actions.openGroceries = { showsGroceries = true }
        actions.openGym = { gymSetup = HouseholdHouseGymSetup(place: store.household.gym.place) }
        actions.openPlants = { showsPlants = true }
        actions.openPets = { showsPets = true }
        return actions
    }
}

/// The house as a sheet over the map ("Go in" on its card): the wooden plate with the household's name, and its own stack.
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
