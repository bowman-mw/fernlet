import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

// The closet's repeated pieces (game feel item 4, review page "Sprout's Closet", approved 2026-12-02):
// paper in a 2-pt ink frame with a solid shadow, wood only for the group signs that fold, pixel icons.

/// The five tabs with their counts, one framed strip; the chosen tab is moss with a cream label.
struct ClosetTabBar: View {
    @Binding var tab: ClosetTab
    let counts: [ClosetTab: Int]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var width: CGFloat = 0

    var body: some View {
        // One scroll view at every size, so the tabs keep their identity (the accessibility audit loses
        // elements across an if-on-size swap); it only scrolls once accessibility sizes outgrow the width.
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(ClosetTab.allCases) { item in cell(item) }
            }
            .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WorldPalette.ink, lineWidth: 2))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private func cell(_ item: ClosetTab) -> some View {
        let isOn = item == tab
        return Button {
            guard !isOn else { return }
            FernletFeedback.system.play(.tick)
            tab = item
        } label: {
            VStack(spacing: 1) {
                WorldSpriteView(sprite: Self.icon(item), scale: 2, tint: isOn ? WorldPalette.paperLight : nil)
                Text(ClosetCopy.tab(item)).font(.fernlet(.labelSmall)).lineLimit(1)
                Text(verbatim: "\(counts[item] ?? 0)").font(.fernlet(.labelSmall)).monospacedDigit()
            }
            .foregroundStyle(isOn ? WorldPalette.paperLight : WorldPalette.bark)
            .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 10 : 0)
            .frame(minWidth: dynamicTypeSize.isAccessibilitySize ? nil : width / CGFloat(ClosetTab.allCases.count), minHeight: 44)
            .padding(.vertical, 3)
            .background(isOn ? WorldPalette.mossInk : .clear)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(ClosetCopy.tab(item)))
        .accessibilityValue(Text(verbatim: "\(counts[item] ?? 0)"))
        .accessibilityAddTraits(isOn ? [.isSelected, .isHeader] : [])
        .accessibilityIdentifier("closet.tab.\(item.rawValue)")
    }

    static func icon(_ tab: ClosetTab) -> WorldSprite {
        tab.slot.map(ClosetSprites.icon(for:)) ?? WorldSprites.box
    }
}

/// The thin row under the tabs: the sort (the paper menu, a row per sort with the pixel tick on the one in
/// use) and the search icon, or the search field with Cancel while searching.
struct ClosetSortRow: View {
    let tab: ClosetTab
    @Binding var sort: ClosetSort
    @Binding var query: String
    @Binding var isSearching: Bool
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if isSearching { field } else { sortMenu; Spacer(minLength: 8); searchButton }
        }
        .frame(minHeight: 44)
    }

    private var sortMenu: some View {
        FernletMenu {
            for choice in ClosetSort.choices(for: tab) {
                FernletMenuButton(Text(ClosetCopy.sort(choice)), isSelected: choice == sort.effective(on: tab)) { sort = choice }
            }
        } label: {
            HStack(spacing: 5) {
                WorldSpriteView(sprite: ClosetSprites.sort, scale: 2)
                Text(ClosetCopy.sort(sort.effective(on: tab))).font(.fernlet(.label))
                FernletIcon(.chevronDown, scale: 2)
            }
            .foregroundStyle(WorldPalette.bark)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(WorldPalette.ink, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(ClosetCopy.sortTitle))
        .accessibilityValue(Text(ClosetCopy.sort(sort.effective(on: tab))))
        .accessibilityIdentifier("closet.sort")
    }

    private var searchButton: some View {
        Button {
            isSearching = true
            isFieldFocused = true
        } label: {
            FernletIcon(.search, scale: 2)
                .frame(width: 40, height: 40)
                .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(WorldPalette.ink, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(ClosetCopy.search))
        .accessibilityIdentifier("closet.search")
    }

    private var field: some View {
        HStack(spacing: 8) {
            FernletIcon(.search, scale: 2)
            TextField(text: $query, prompt: .fieldPrompt(verbatim: AddressedCopy.plain(ClosetCopy.searchPrompt(tab)))) {
                Text(ClosetCopy.searchPrompt(tab))
            }
                .font(.fernlet(.body))
                .focused($isFieldFocused)
                .submitLabel(.search)
                .accessibilityIdentifier("closet.search.field")
            Button {
                query = ""
                isSearching = false
            } label: {
                Text(ClosetCopy.cancel)
            }
            .font(.fernlet(.label))
            .foregroundStyle(WorldPalette.mossInk)
            .accessibilityIdentifier("closet.search.cancel")
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .onAppear { isFieldFocused = true }
    }
}

/// A type's wooden sign on All · By type, with its count; tapping it folds or opens the group.
struct ClosetSign: View {
    let slot: ItemSlot
    let count: Int
    let isFolded: Bool
    let toggle: () -> Void
    @Environment(\.worldAppColors) private var appColors

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text(verbatim: "\(AddressedCopy.plain(ClosetCopy.tab(ClosetTab(slot: slot)))) · \(count)")
                    .font(.fernlet(.labelSmall)).textCase(.uppercase)
                    .foregroundStyle(appColors.wood.tones.label)
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(appColors.wood.tones.wood, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(appColors.wood.tones.low, lineWidth: 2))
                Spacer(minLength: 8)
                FernletIcon(isFolded ? .chevron : .chevronDown, scale: 2)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(Text(isFolded ? ClosetCopy.folded : ClosetCopy.open))
        .accessibilityIdentifier("closet.sign.\(slot.rawValue)")
    }
}

/// The art inside a tile: an item's own drawing, or a starter piece's pixel art.
struct ClosetPieceArt: View {
    let piece: ClosetPiece
    let texture: ItemGridTexture?
    var size: CGFloat = 40
    @State private var image: CGImage?

    var body: some View {
        // A stack, not a `Group`: a designed item has nothing to draw until its picture is made below, and
        // modifiers on a `Group` with nothing in it apply to nothing. The frame and the `onChange` that
        // makes the picture were never installed, so the tile stayed empty and had no size.
        ZStack {
            if case .starter(let starter) = piece.id {
                WorldSpriteView(sprite: ClosetSprites.art(for: starter), scale: 3)
            } else if let image {
                Image(decorative: image, scale: 1).interpolation(.medium).resizable().scaledToFit()
            }
        }
        .frame(width: size, height: size)
        .onChange(of: texture, initial: true) { _, newValue in
            image = newValue.flatMap { ItemTextureRenderer.image(for: $0) }
        }
    }
}

/// One closet tile: framed paper, green with a tick while worn, a coin pip while in the shop and a leaf pip
/// for a starter piece. Tapping wears it or takes it off; the long press holds the rest.
struct ClosetTile: View {
    let piece: ClosetPiece
    let texture: ItemGridTexture?
    let provenance: String
    var side: CGFloat = 56
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            ClosetPieceArt(piece: piece, texture: texture, size: side - 16)
                .frame(width: side, height: side)
                .background(piece.isWorn ? WorldPalette.sage : WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WorldPalette.ink, lineWidth: 2))
                .overlay { if piece.isWorn { RoundedRectangle(cornerRadius: 6).strokeBorder(WorldPalette.moss, lineWidth: 2).padding(3) } }
                .overlay(alignment: .topTrailing) { if piece.isWorn { pip(FernletIcon(.check, scale: 1, tint: WorldPalette.paperLight), WorldPalette.mossInk) } }
                .overlay(alignment: .bottomTrailing) { if piece.isListed { pip(WorldSpriteView(sprite: WorldSprites.coin, scale: 1), WorldPalette.paperLight) } }
                .overlay(alignment: .bottomLeading) { if case .starter = piece.id { pip(WorldSpriteView(sprite: WorldSprites.leaf, scale: 1), WorldPalette.sage) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(piece.name), \(provenance)"))
        .accessibilityValue(Text(verbatim: stateWords))
        .accessibilityInputLabels([Text(verbatim: piece.name)])
        .accessibilityIdentifier("closet.tile.\(piece.wornKey)")
    }

    private var stateWords: String {
        [piece.isWorn ? AddressedCopy.plain(ClosetCopy.worn) : nil, piece.isListed ? AddressedCopy.plain(ClosetCopy.inShop) : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private func pip(_ icon: some View, _ fill: Color) -> some View {
        icon
            .frame(width: 15, height: 15)
            .background(fill, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(WorldPalette.ink, lineWidth: 1.5))
            .padding(-5)
            .accessibilityHidden(true)
    }
}

/// The dashed plus that opens the Creation Studio, on one type or (nil) any.
struct ClosetPlusTile: View {
    let slot: ItemSlot?
    var side: CGFloat = 56
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            FernletIcon(.plus, scale: 3)
                .frame(width: side, height: side)
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(WorldPalette.dim, style: StrokeStyle(lineWidth: 2, dash: [4, 3])))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(ClosetCopy.designNew(slot)))
        .accessibilityIdentifier("closet.design.\(slot?.rawValue ?? "any")")
    }
}
