// HouseholdPutInSheet.swift
// Fernlet
//
// Putting recipes in (household step 2d, spec sections 15 and 16): Put in your recipes?, once, after joining, with nothing
// ticked; and Put in more, later, from the household page. Under Also, the products and the foods made by hand that are just
// the person's go in with one switch each, both off to begin with (step 2e); one by one, on their own page. Five rows show at first, the rest behind "9 more". Nothing goes before the button, and the sheet that
// asks once is asked once a person: Not now is an answer.

import FernletDomainModel
import FernletHousehold
import FernletLook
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
    /// How many products and foods are just the person's, of each kind; nil where the household's products don't show here.
    var foods: [HouseholdFoodKind: Int]?
    /// Puts the ticked recipes in, and every product or food of the kinds switched on.
    let onPutIn: ([UUID], Set<HouseholdFoodKind>) -> Void
    @State private var kinds: Set<HouseholdFoodKind>
    @State private var ticked: Set<UUID> = []
    @State private var showsAll = false
    @Environment(\.dismiss) private var dismiss

    /// How many rows show before "9 more".
    static let firstRows = 5

    /// The sheet, with `ticked` ticked and `kinds` switched on to begin with: nothing, but in a test scene.
    init(kind: Kind, household: String, candidates: [HouseholdPutInCandidate], alreadyIn: [HouseholdPutInCandidate] = [],
         foods: [HouseholdFoodKind: Int]? = nil, ticked: Set<UUID> = [], kinds: Set<HouseholdFoodKind> = [],
         onPutIn: @escaping ([UUID], Set<HouseholdFoodKind>) -> Void) {
        self.kind = kind
        self.household = household
        self.candidates = candidates
        self.alreadyIn = alreadyIn
        self.foods = foods
        self.onPutIn = onPutIn
        _kinds = State(initialValue: kinds)
        _ticked = State(initialValue: ticked)
    }

    var body: some View {
        HouseholdJoinSheetBody(pinsFooter: true) {
            if kind != .more { HouseholdJoinBodyText(text: Text(HouseholdRecipeCopy.putInLine(household))) }
            if !candidates.isEmpty { toPutIn }
            if !offeredKinds.isEmpty { also }
            if !alreadyIn.isEmpty { inAlready }
            if kind != .more, !candidates.isEmpty { HouseholdJoinNoteText(text: Text(HouseholdRecipeCopy.putInNote)) }
        } footer: {
            footer
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(Self.heading(kind, hasRecipes: !candidates.isEmpty)), onCancel: { dismiss() })
        }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("household.putIn")
    }

    /// The sheet's title. Asked after joining, it names recipes only where there are some.
    static func heading(_ kind: Kind, hasRecipes: Bool) -> LocalizedStringResource {
        if kind == .more { return HouseholdRecipeCopy.putInMore }
        return hasRecipes ? HouseholdRecipeCopy.putInTitle : HouseholdRecipeCopy.choosePutIn
    }

    /// The line over the buttons after joining: how new ones start. Recipes start as the household shares; products and foods
    /// always start shared, so with no recipe in the sheet that is what it says.
    static func askedOnce(_ sharing: HouseholdSharing, hasRecipes: Bool) -> LocalizedStringResource {
        hasRecipes && sharing == .basics ? HouseholdRecipeCopy.putInAskedOnceBasics : HouseholdRecipeCopy.putInAskedOnce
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

    /// The kinds with something to put in.
    private var offeredKinds: [HouseholdFoodKind] { HouseholdFoodKind.allCases.filter { (foods?[$0] ?? 0) > 0 } }

    /// The heading over the two switches: Also under the recipes, and what they are where no recipe stands over them.
    static func foodsHeading(hasRecipes: Bool) -> LocalizedStringResource {
        hasRecipes ? HouseholdFoodCopy.also : HouseholdPageCopy.partProducts
    }

    /// Also: a switch for the products scanned and one for the foods made by hand.
    @ViewBuilder private var also: some View {
        FernletFramedSection(header: Text(Self.foodsHeading(hasRecipes: !candidates.isEmpty))) {
            ForEach(offeredKinds, id: \.self) { kind in
                let count = foods?[kind] ?? 0
                Toggle(isOn: Binding(get: { kinds.contains(kind) }, set: { if $0 { kinds.insert(kind) } else { kinds.remove(kind) } })) {
                    HouseholdJoinRowWords(title: Text(verbatim: Self.title(kind, count: count)), bold: false)
                }
                .accessibilityIdentifier(kind == .scanned ? "household.putIn.scanned" : "household.putIn.byHand")
            }
        }
        if kind == .more { HouseholdJoinNoteText(text: Text(HouseholdFoodCopy.putInOneByOne)) }
    }

    /// "Products you've scanned · 14", the number on one line with the word before it.
    static func title(_ kind: HouseholdFoodKind, count: Int) -> String {
        AddressedCopy.plain(kind == .scanned ? HouseholdFoodCopy.putInScanned(count) : HouseholdFoodCopy.putInByHand(count))
            .replacingOccurrences(of: " · ", with: "\u{00A0}·\u{00A0}")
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
            HouseholdJoinNoteText(text: Text(Self.askedOnce(sharing, hasRecipes: !candidates.isEmpty)))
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
        let chosen = kinds.intersection(offeredKinds)
        // With a switch on the button counts no recipes: the number would not be all that goes in.
        return HouseholdJoinWideButton(title: ticked.isEmpty || !chosen.isEmpty ? Text(HouseholdRecipeCopy.putIn) : Text(HouseholdRecipeCopy.putInButton(ticked.count)),
                                identifier: "household.putIn.go") {
            onPutIn(candidates.map(\.id).filter(ticked.contains), chosen)
            dismiss()
        }
        .disabled(ticked.isEmpty && chosen.isEmpty)
    }

    /// A recipe's dish, from its name alone.
    private static func sprite(_ recipe: HouseholdPutInCandidate) -> WorldSprite {
        DishArt.icon(forDishNamed: recipe.name, mainIngredient: nil).sprite
    }
}
