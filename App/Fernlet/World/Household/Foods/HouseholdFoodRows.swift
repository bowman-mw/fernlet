// HouseholdFoodRows.swift
// Fernlet
//
// The pieces of the Products and foods page in a household (step 2e): the search field with the scan button, the three
// chips, and a food's row with whose it is. At the accessibility sizes a row's icon stands above its words and the chips one
// under another; nothing is cut off.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The search field with the square scan button at its right end, as tall as the field.
struct HouseholdFoodSearchRow: View {
    @Binding var text: String
    let scan: () -> Void
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 46
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 9) {
                FernletIcon(.search, scale: 2)
                TextField(AddressedCopy.plain(HouseholdFoodCopy.search), text: $text, prompt: .fieldPrompt(verbatim: AddressedCopy.plain(HouseholdFoodCopy.search)))
                    .submitLabel(.search)
                    .accessibilityIdentifier("householdFoods.search")
            }
            .sheetTextInput()
            scanButton
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var scanButton: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return Button(action: scan) {
            WorldSpriteView(sprite: WorldSprites.barcode, scale: 2)
                // It grows with the text, but leaves the field its width at the accessibility sizes.
                .frame(minWidth: min(side, 60), maxHeight: .infinity)
                .frame(minHeight: 44)
                .background(look?.raised ?? WorldPalette.paperLight, in: shape)
                .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
                .background { shape.fill(look?.shadow ?? WorldPalette.ink).offset(y: 2) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Scan barcode"))
        .accessibilityIdentifier("householdFoods.scan")
    }
}

/// All, Maple Street, Just you, each with how many: one of them is on.
struct HouseholdFoodChips: View {
    let board: HouseholdFoodBoard
    @Binding var show: HouseholdFoodBoard.Show
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(FlowLayout(spacing: 8))
        layout {
            ForEach(HouseholdFoodBoard.Show.allCases, id: \.self) { choice in
                Button {
                    FernletFeedback.system.play(.tick)
                    show = choice
                } label: {
                    Text(Self.title(choice, count: board.entries(choice).count, household: board.household))
                        .frame(maxWidth: stacked ? .infinity : nil)
                }
                .buttonStyle(ChipButtonStyle(selected: show == choice))
                .accessibilityAddTraits(show == choice ? .isSelected : [])
                .accessibilityIdentifier("householdFoods.chip.\(Self.name(choice))")
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// "All · 38", "Maple Street · 31", "Just you · 7".
    static func title(_ show: HouseholdFoodBoard.Show, count: Int, household: String) -> LocalizedStringResource {
        switch show {
        case .all: HouseholdFoodCopy.all(count)
        case .household: HouseholdFoodCopy.inHousehold(household, count: count)
        case .justMine: HouseholdFoodCopy.justYou(count)
        }
    }

    private static func name(_ show: HouseholdFoodBoard.Show) -> String {
        switch show {
        case .all: "all"
        case .household: "household"
        case .justMine: "justYou"
        }
    }
}

/// One food of the page (`food`): its icon, the name over the serving, whose it is, and the chevron. One stop to VoiceOver:
/// the name, whose, then the serving.
struct HouseholdFoodRow: View {
    let entry: HouseholdFoodEntry
    /// The companions known here.
    let looks: [HouseholdMemberID: CompanionAppearance]
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HouseholdFoodRowFace(icon: HouseholdFoodWording.icon(entry).sprite, name: HouseholdFoodWording.name(entry), detail: serving,
                                 person: entry.addedBy, look: entry.addedBy.flatMap { looks[$0.member] })
        }
        .buttonStyle(FernletRowButtonStyle())
        .accessibilityLabel(Text(verbatim: Self.spoken(entry)))
        .accessibilityInputLabels([Text(verbatim: HouseholdFoodWording.name(entry))])
        .accessibilityIdentifier("householdFoods.row")
    }

    private var serving: String? { HouseholdFoodWording.serving(entry.food).map { String(localized: "Serving: \($0)") } }

    /// "Oat crunch cereal, added by Rae, Serving: 40 g".
    static func spoken(_ entry: HouseholdFoodEntry) -> String {
        [HouseholdFoodWording.name(entry), entry.addedBy.map { AddressedCopy.plain(HouseholdFoodWording.spoken($0)) },
         HouseholdFoodWording.serving(entry.food).map { String(localized: "Serving: \($0)") }].compactMap { $0 }.joined(separator: ", ")
    }
}

/// "Update Fernlet to see this": a food a newer Fernlet saved. Nothing to open.
struct HouseholdUnreadableFoodRow: View {
    let person: HouseholdAddedBy
    let look: CompanionAppearance?

    var body: some View {
        HouseholdFoodRowFace(icon: FoodSprites.info, name: AddressedCopy.plain(HouseholdRecipeCopy.updateToSee), detail: nil, person: person, look: look)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: [HouseholdRecipeCopy.updateToSee, HouseholdFoodWording.spoken(person)].map { AddressedCopy.plain($0) }.joined(separator: ", ")))
            .accessibilityIdentifier("householdFoods.unreadable")
    }
}

/// A row's drawing: the icon beside the words at the ordinary sizes and above them at the accessibility ones, and the
/// companion with the name at the end of the row, or under the words where one of those would break for it.
private struct HouseholdFoodRowFace: View {
    let icon: WorldSprite
    let name: String
    let detail: String?
    let person: HouseholdAddedBy?
    let look: CompanionAppearance?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
            HouseholdJoinIconTile(sprite: icon)
            WholeWordsStack(alignment: .center, spacing: 8, stackSpacing: 4, stacks: dynamicTypeSize.isAccessibilitySize) {
                words.frame(maxWidth: .infinity, alignment: .leading)
                    .keepsWholeWords([(name, FernletFramedFont.rowTitleBold), (detail ?? "", FernletFramedFont.rowDetail)])
                // Whole beside the words; where a word would break for it, it goes under them.
                if let person { HouseholdFoodRowTag(person: person, look: look).layoutPriority(1) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: name).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
            if let detail { Text(verbatim: detail).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText() }
        }
    }
}

/// The companion and the name at the end of a food's row (`wh`).
private struct HouseholdFoodRowTag: View {
    let person: HouseholdAddedBy
    let look: CompanionAppearance?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 4) {
            HouseholdFace(look: look, isMe: person.isMe, scale: dynamicTypeSize.isAccessibilitySize ? 1.8 : 1.15)
            Text(verbatim: person.isMe ? AddressedCopy.plain(HouseholdRecipeCopy.you) : HouseholdRecipeBoard.name(person))
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
        }
    }
}
