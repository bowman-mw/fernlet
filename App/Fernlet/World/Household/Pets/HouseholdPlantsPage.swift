// HouseholdPlantsPage.swift
// Fernlet
//
// Plants (step 4b; the drawings' `p1`, `p2`, `p4`): the windowsill with the room's plants, a row for each with its stage and Water,
// or the drop once anyone gave it a drink today, and the note under them. With no plant in the room: "No plants yet" and
// Decorate. Plants never wilt; a drink for a plant is not a drink in the person's day. Nobody's name is on a drink.
//
// The page is a snapshot taken as it opens; a drink given here shows at once.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// Plants.
///
/// **Equatable, and whoever shows it applies `.equatable()`:** the closures are the host's and do not count.
struct HouseholdPlantsPage: View, Equatable {
    let board: HouseholdPlantsBoard
    var actions = HouseholdPetsActions.inert

    /// Equal on what it draws.
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.board == rhs.board }

    /// The plants given a drink here since the page opened: they show the drop at once.
    @State private var watered: Set<HouseholdItemID> = []

    var body: some View {
        let plants = shown
        HouseholdPageColumn {
            if let notice = board.notice {
                HouseholdHouseNotice(notice: notice, household: board.household, device: board.device)
                    .accessibilityIdentifier("household.plants.notice")
            }
            if plants.isEmpty {
                none
            } else {
                HouseholdPlantsSill(plants: plants, people: board.people)
                FernletFramedSection(header: nil) {
                    // R2: bounded by the room's 24 things.
                    ForEach(plants) { plant in
                        HouseholdPlantRow(plant: plant, mayWrite: board.mayWrite) { water(plant.id) }
                    }
                }
                HouseholdNote(text: Text(plants.contains(where: \.hadDrinkToday) ? HouseholdPlantsCopy.noteAfterDrink : HouseholdPlantsCopy.note))
                    .accessibilityIdentifier("household.plants.note")
            }
        }
        .fernletPushedPage(HouseholdPlantsCopy.title)
        .accessibilityIdentifier("household.plants.page")
    }

    /// The plants as drawn: the board's, with the drinks given here since it opened.
    var shown: [HouseholdPlantEntry] {
        board.plants.map { plant in
            var plant = plant
            if watered.contains(plant.id) { plant.hadDrinkToday = true }
            return plant
        }
    }

    /// "No plants yet" and Decorate (`p4`).
    private var none: some View {
        VStack(spacing: 10) {
            HouseholdHeading(text: Text(HouseholdPlantsCopy.noneTitle))
            Text(HouseholdPlantsCopy.noneLine)
                .font(FernletFramedFont.body)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
                .frame(maxWidth: .infinity)
            if board.mayWrite {
                Button { actions.openDecorate() } label: {
                    HStack(spacing: 8) {
                        WorldSpriteView(sprite: HouseholdTableSprites.lamp, scale: 2)
                        Text(HouseholdPlantsCopy.decorate).fernletWrappingText()
                    }
                }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .accessibilityIdentifier("household.plants.decorate")
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("household.plants.none")
    }

    private func water(_ id: HouseholdItemID) {
        guard board.mayWrite, !watered.contains(id) else { return }
        watered.insert(id)
        FernletFeedback.system.play(.tick)
        actions.water(id)
    }
}
