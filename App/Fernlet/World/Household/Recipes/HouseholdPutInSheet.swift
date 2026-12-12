// HouseholdPutInSheet.swift
// Fernlet
//
// Putting recipes in (household step 2d, spec sections 15 and 16): Put in your recipes?, once, after joining, with nothing
// ticked; and Put in more, later, from the household page. Recipes only: the products and the foods made by hand ("Also")
// come with step 2e. Five rows show at first, the rest behind "9 more". Nothing goes before the button, and the sheet that
// asks once is asked once a person: Not now is an answer.

import FernletHousehold
import FernletUI
import SwiftUI

/// The put-in sheet, asked after joining or opened from the household page.
struct HouseholdPutInSheet: View {
    /// Which of the two it is.
    enum Kind: Equatable {
        /// After joining, once: with a line on how new recipes start.
        case afterJoining(sharing: HouseholdSharing)
        /// Put in more, from the household page.
        case more
    }

    let kind: Kind
    /// The household's name.
    let household: String
    /// The recipes that can go in, by name.
    let candidates: [HouseholdPutInCandidate]
    /// The person's recipes that are in already, by name.
    var alreadyIn: [HouseholdPutInCandidate] = []
    /// Puts the ticked recipes in.
    let onPutIn: ([UUID]) -> Void
    @State private var ticked: Set<UUID> = []
    @State private var showsAll = false
    @Environment(\.dismiss) private var dismiss

    /// How many rows show before "9 more".
    static let firstRows = 5

    /// The sheet, with `ticked` ticked to begin with: nothing, but in a test scene.
    init(kind: Kind, household: String, candidates: [HouseholdPutInCandidate], alreadyIn: [HouseholdPutInCandidate] = [],
         ticked: Set<UUID> = [], onPutIn: @escaping ([UUID]) -> Void) {
        self.kind = kind
        self.household = household
        self.candidates = candidates
        self.alreadyIn = alreadyIn
        self.onPutIn = onPutIn
        _ticked = State(initialValue: ticked)
    }

    var body: some View {
        HouseholdJoinSheetBody(pinsFooter: true) {
            if kind != .more { HouseholdJoinBodyText(text: Text(HouseholdRecipeCopy.putInLine(household))) }
            if !candidates.isEmpty { toPutIn }
            if !alreadyIn.isEmpty { inAlready }
            if kind != .more { HouseholdJoinNoteText(text: Text(HouseholdRecipeCopy.putInNote)) }
        } footer: {
            footer
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(kind == .more ? HouseholdRecipeCopy.putInMore : HouseholdRecipeCopy.putInTitle), onCancel: { dismiss() })
        }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("household.putIn")
    }

    private var toPutIn: some View {
        let rows = showsAll ? candidates : Array(candidates.prefix(Self.firstRows))
        return FernletFramedSection(header: Text(kind == .more ? HouseholdRecipeCopy.notSharedYet(candidates.count)
                                                               : HouseholdRecipeCopy.putInYours(candidates.count))) {
            if kind != .more {
                HouseholdTickRow(title: Text(HouseholdRecipeCopy.chooseAll), bold: true, isOn: ticked.count == candidates.count) {
                    ticked = ticked.count == candidates.count ? [] : Set(candidates.map(\.id))
                }
                .accessibilityIdentifier("household.putIn.all")
            }
            ForEach(rows) { recipe in
                HouseholdTickRow(title: Text(verbatim: recipe.name), sprite: Self.sprite(recipe), isOn: ticked.contains(recipe.id)) {
                    if ticked.remove(recipe.id) == nil { ticked.insert(recipe.id) }
                }
                .accessibilityIdentifier("household.putIn.recipe")
            }
            if candidates.count > rows.count {
                Button { showsAll = true } label: {
                    HStack {
                        HouseholdJoinRowWords(title: Text(HouseholdRecipeCopy.putInMoreRows(candidates.count - rows.count)), bold: false)
                        WorldSpriteView(sprite: WorldSprites.chevD, scale: 2)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("household.putIn.more")
            }
        }
    }

    private var inAlready: some View {
        FernletFramedSection(header: Text(HouseholdRecipeCopy.inHousehold(household, count: alreadyIn.count))) {
            ForEach(alreadyIn) { recipe in
                HStack(spacing: 10) {
                    HouseholdJoinIconTile(sprite: Self.sprite(recipe))
                    HouseholdJoinRowWords(title: Text(verbatim: recipe.name), bold: false)
                    Text(HouseholdRecipeCopy.shared).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim)
                    WorldSpriteView(sprite: WorldSprites.check, scale: 2).accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private var footer: some View {
        switch kind {
        case .afterJoining(let sharing):
            HouseholdJoinNoteText(text: Text(sharing == .basics ? HouseholdRecipeCopy.putInAskedOnceBasics : HouseholdRecipeCopy.putInAskedOnce))
            EqualColumnsOrStackLayout(spacing: 10) {
                HouseholdJoinWideButton(title: Text(HouseholdJoinCopy.notNow), isMain: false, identifier: "household.putIn.notNow") { dismiss() }
                putInButton
            }
        case .more:
            HouseholdJoinNoteText(text: Text(HouseholdRecipeCopy.takeOneOut))
            putInButton
        }
    }

    private var putInButton: some View {
        HouseholdJoinWideButton(title: ticked.isEmpty ? Text(HouseholdRecipeCopy.putIn) : Text(HouseholdRecipeCopy.putInButton(ticked.count)),
                                identifier: "household.putIn.go") {
            onPutIn(candidates.map(\.id).filter(ticked.contains))
            dismiss()
        }
        .disabled(ticked.isEmpty)
    }

    /// A recipe's dish, from its name alone.
    private static func sprite(_ recipe: HouseholdPutInCandidate) -> WorldSprite {
        DishArt.icon(forDishNamed: recipe.name, mainIngredient: nil).sprite
    }
}
