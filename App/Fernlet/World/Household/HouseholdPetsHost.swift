// HouseholdPetsHost.swift
// Fernlet
//
// The house's Plants and Pets, pushed from their tiles (household step 4b). As the house: the page draws the board as it was when it
// opened (somebody else's change shows from the next opening, "never while they look"), and a change made here as soon as the desk
// has written it (its work is asynchronous: ``HouseholdOwnChange``). Plants' Decorate (no plants yet)
// pushes the house's Decorate.

import FernletHousehold
import SwiftUI

/// Plants, pushed from the house's tile.
struct HouseholdPlantsHost: View {
    let store: FernletStore
    /// The board as it was when Plants opened, and as the person's own changes left it since.
    @State private var board: HouseholdPlantsBoard?
    /// What the person does here shows as soon as it is written down.
    @State private var own = HouseholdOwnChange()
    @State private var showsDecorate = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let board {
                HouseholdPlantsPage(board: board, actions: actions).equatable()
            } else {
                Color.clear
            }
        }
        .navigationDestination(isPresented: $showsDecorate) { decorate }
        .onAppear { open() }
        .onChange(of: showsDecorate) { _, isOut in
            // Back from Decorate: a plant put in the room (or taken out) shows at once, written down already or not.
            guard !isOut, board != nil else { return }
            own.made()
            store.refreshHouseholdHouseBoard()
            if store.household.plants != nil { take() }
        }
        .onChange(of: store.household.plants) { _, plants in
            guard own.isShowing() || showsDecorate, board != nil, let plants else { return }
            board = plants
        }
        .onChange(of: store.household.plants == nil) { _, isGone in
            guard isGone, board != nil else { return }
            board = nil
            dismiss()
        }
    }

    /// Reads the plants once, as they are now.
    private func open() {
        guard board == nil else { return }
        store.refreshHouseholdHouseBoard()
        take()
    }

    /// The store's board, as the person's own change left it.
    private func take() {
        board = store.household.plants
    }

    /// The store's actions, with Decorate and the person's own change shown at once.
    private var actions: HouseholdPetsActions {
        var actions = store.household.petsActions
        let water = actions.water
        actions.water = { plant in
            own.made()
            water(plant)
        }
        actions.openDecorate = { showsDecorate = true }
        return actions
    }

    /// The house's Decorate, over the room as it stands now.
    @ViewBuilder private var decorate: some View {
        if let house = store.household.house {
            HouseholdHouseDecoratePage(household: house.household, room: house.room,
                                       isEvening: HouseholdHousePage.isEvening(house, at: Date()), mayWrite: house.mayWrite,
                                       apply: { from, to in store.household.houseActions.apply(from, to) }).equatable()
        }
    }
}

/// Pets, pushed from the house's tile.
struct HouseholdPetsHost: View {
    let store: FernletStore
    /// The board as it was when Pets opened, and as the person's own changes left it since.
    @State private var board: HouseholdPetsBoard?
    /// What the person does here shows as soon as it is written down.
    @State private var own = HouseholdOwnChange()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let board {
                HouseholdPetsPage(board: board, actions: actions).equatable()
            } else {
                Color.clear
            }
        }
        .onAppear { open() }
        .onChange(of: store.household.pets) { _, pets in
            guard own.isShowing(), board != nil, let pets else { return }
            board = pets
        }
        .onChange(of: store.household.pets == nil) { _, isGone in
            guard isGone, board != nil else { return }
            board = nil
            dismiss()
        }
    }

    /// Reads the pets once, as they are now.
    private func open() {
        guard board == nil else { return }
        store.refreshHouseholdHouseBoard()
        take()
    }

    /// The store's board, as the person's own change left it.
    private func take() {
        board = store.household.pets
    }

    /// The store's actions, each followed by the board as the change left it.
    private var actions: HouseholdPetsActions {
        let stored = store.household.petsActions
        var actions = stored
        actions.add = { look in
            own.made()
            stored.add(look)
        }
        actions.change = { pet, look in
            own.made()
            stored.change(pet, look)
        }
        actions.remove = { pet in
            own.made()
            stored.remove(pet)
        }
        // This device's file is written at once.
        actions.report = { pet, reason in
            stored.report(pet, reason)
            take()
        }
        actions.setWalkLine = { isOn in
            stored.setWalkLine(isOn)
            take()
        }
        return actions
    }
}
