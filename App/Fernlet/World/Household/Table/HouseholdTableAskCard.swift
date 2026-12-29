// HouseholdTableAskCard.swift
// Fernlet
//
// "Mike is here. 2 dishes are on the table" (step 3b): the one card that asks, at the top of Home, Food and Move while there
// is a dish the person hasn't been asked about. It stays until one of its two buttons is tapped; a dish that arrives meanwhile
// raises the number. No sound and no notification. VoiceOver hears it once, on the page where it shows first, and its cursor
// stays where it was.
//
// An iPhone of somebody's says they are here. An iPad often stays home without its person, so with no iPhone close the card
// only says what is on the table.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

extension EnvironmentValues {
    /// Whether a sheet or a panel lies over the page, so that a card on it can't be seen yet. The app's root sets it.
    @Entry var householdAskIsCovered = false
}

/// The card where it belongs on a page; nothing at all while there is nothing to ask.
struct HouseholdTableAskSlot: View {
    let household: HouseholdState
    /// Opens the sheet for amounts.
    let see: () -> Void
    @Environment(\.householdAskIsCovered) private var isCovered

    var body: some View {
        if household.table.showsAsk, let words = HouseholdTableWording.ask(household.table.table.toAsk, here: household.table.hereNames) {
            HouseholdTableAskCard(title: words.title, detail: words.detail, notNow: household.tableActions.notNow, see: see)
                .onAppear(perform: say)
                .onChange(of: isCovered) { say() }
        }
    }

    /// Tells VoiceOver once, when the card can be seen.
    private func say() {
        let board = household.table
        guard !isCovered, !household.tableAskWasSaid, board.showsAsk, let words = HouseholdTableWording.ask(board.table.toAsk, here: board.hereNames) else { return }
        household.tableAskWasSaid = true
        FernletAnnouncer.system.announce(.status, resolved: [words.title, words.detail].joined(separator: ". "))
    }
}

/// The card: the pot, its two lines, Not now and See the table.
struct HouseholdTableAskCard: View {
    let title: String
    let detail: String
    let notNow: () -> Void
    let see: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let isLarge = dynamicTypeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveStack(spacing: isLarge ? 8 : 12, horizontalAlignment: .leading, verticalAlignment: .top) {
                HouseholdTablePotTile(size: isLarge ? 72 : 46, scale: isLarge ? 4 : 2.4)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title)
                        .font(FernletFramedFont.cardTitle)
                        .foregroundStyle(WorldPalette.bark)
                        .fernletWrappingText()
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("table.ask.title")
                    Text(verbatim: detail)
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                        .accessibilityIdentifier("table.ask.detail")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            EqualColumnsOrStackLayout(spacing: 10) {
                HouseholdJoinWideButton(title: Text("Not now"), isMain: false, identifier: "table.ask.notNow", action: notNow)
                HouseholdJoinWideButton(title: Text(HouseholdTableCopy.see), identifier: "table.ask.see", action: see)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // Its pieces keep their frames: it stands over the page by itself, and over the map.
        .background(WorldPalette.paper, in: shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 2.5))
        .background { shape.fill(WorldPalette.ink).offset(y: 4) }
        .padding(.bottom, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table.ask")
    }
}

/// The pot in its sage square.
struct HouseholdTablePotTile: View {
    var size: CGFloat = 42
    var scale: CGFloat = 2

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        WorldSpriteView(sprite: HouseholdJoinSprites.pot, scale: scale)
            .frame(width: size, height: size)
            .background(WorldPalette.sage, in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .accessibilityHidden(true)
    }
}
