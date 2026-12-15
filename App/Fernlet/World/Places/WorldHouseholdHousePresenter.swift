// WorldHouseholdHousePresenter.swift
// Fernlet
//
// What the household's house on Home's map opens besides its card (household step 4a, `h3`): with two homes saved and none picked
// yet, "Which home is Maple Street?" with a button per home (its name, as the person wrote it) and Cancel; and Homes and hotels,
// from the card's Manage. The answer is a mark on this device only (``FernletStore/pickHouseholdHome(_:)``); Cancel picks nothing,
// so the next tap asks again.

import FernletUI
import SwiftUI
import WorldMapStore

/// The question of which home is the household's, and Homes and hotels, over Home's map.
struct WorldHouseholdHousePresenter: ViewModifier {
    var store: FernletStore
    @Binding var asks: Bool
    @Binding var managesHomes: Bool
    /// After a home was picked: the house's card opens.
    let onPicked: () -> Void

    func body(content: Content) -> some View {
        content
            .alert(Text(HouseholdHouseCopy.whichHome(store.household.house?.household ?? "")), isPresented: $asks) {
                ForEach(askedHomes) { home in
                    Button(home.label.isEmpty ? WorldHomeCopy.defaultHomeName : home.label) {
                        store.pickHouseholdHome(home.id)
                        onPicked()
                    }
                }
                Button(role: .cancel) {} label: { Text("Cancel") }
            } message: {
                Text(HouseholdHouseCopy.whichHomeLine(store.worldCompanionName))
            }
            .sheet(isPresented: $managesHomes) {
                WorldHomesManageSheet(store: store) { managesHomes = false }
            }
    }

    /// The homes asked about, in their order; none once the question has nothing to ask.
    private var askedHomes: [HomePlace] {
        guard case .asks(let ids) = store.householdHouseHome else { return [] }
        return store.worldHomes.homes.filter { ids.contains($0.id) }
    }
}
