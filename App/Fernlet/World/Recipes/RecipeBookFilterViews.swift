import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

// The recipe book's filter button, its panel, the one-line state under the search field, the wooden
// group signs and the empty shelf (game-feel item 5, review page `Rg2AnDCS4BJo8h9ULevfxu`, draft 3,
// approved by the owner 2026-12-02: "Approve with my picks", Q9 yes). The panel is one control in the
// shared `FernletMenu` (owner, 2026-12-19), so it fades, flips above its button and closes as every menu.

extension RecipeBookShow {
    /// The panel's word for it (today's three section headings, plus All).
    var title: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .yours: "Your recipes"
        case .web: "Saved from web"
        case .products: "Imported products"
        }
    }

    /// The same as drawn: in a household everyone's own recipes are "Recipes" (step 2d).
    func titleText(inHousehold: Bool) -> Text {
        self == .yours && inHousehold ? Text(HouseholdRecipeCopy.recipesSign) : Text(title)
    }
}

extension RecipeBookKind {
    /// The group's sign: today's section heading.
    var title: LocalizedStringKey {
        switch self {
        case .yours: "Your recipes"
        case .web: "Saved from web"
        case .products: "Imported products"
        }
    }

    /// The sign as drawn: in a household "Recipes" stands over everyone's (step 2d).
    func titleText(inHousehold: Bool) -> Text {
        self == .yours && inHousehold ? Text(HouseholdRecipeCopy.recipesSign) : Text(title)
    }
}

extension RecipeBookSort {
    /// The panel's word for it.
    var title: LocalizedStringKey {
        switch self {
        case .byType: "By type"
        case .alphabetical: "A\u{2013}Z"
        case .newest: "Newest first"
        }
    }
}

/// The square filter button at the right end of the search field: the pixel funnel on raised paper, or
/// filled moss with a cream funnel while a filter is on. It takes the field's height, and opens `panel` in the
/// shared menu: one control that stays up while it is used; a tap outside it closes it.
struct RecipeBookFilterButton: View {
    let isFiltered: Bool
    /// The panel, built while the menu is open.
    let panel: () -> RecipeBookFilterPanel
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 46
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletMenu {
            FernletMenuControl { _ in panel() }
        } label: {
            funnel
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Filter"))
        .accessibilityAddTraits(isFiltered ? .isSelected : [])
        .accessibilityIdentifier("recipeBook.filter")
    }

    /// The button's face.
    private var funnel: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return WorldSpriteView(sprite: WorldSprites.filter, scale: 2, tint: isFiltered ? WorldPalette.gameCream : nil)
            .frame(minWidth: side, maxHeight: .infinity)
            .frame(minHeight: 44)
            .background(isFiltered ? RecipeBookFilterLook.filledMoss : (look?.raised ?? WorldPalette.paperLight), in: shape)
            .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(look?.shadow ?? WorldPalette.ink).offset(y: 2) }
            .contentShape(Rectangle())
    }
}

/// The filter's colours that the World palette doesn't name.
enum RecipeBookFilterLook {
    /// The filled button's moss: `WorldPalette.mossInk`'s light value in both modes, as the review page
    /// draws it on light and dark phones (the token's dark value is a pale green the cream funnel would
    /// vanish on).
    static let filledMoss = WorldPalette.rgb(0x46683A)
}

/// The panel (`.fpop`): Show (All / Your recipes / Saved from web / Imported products, each with its
/// count) and Sort (By type / A–Z / Newest first; A–Z / Newest first on a single kind). A tap applies at
/// once and leaves the panel open. The menu it is in draws its paper, its frame and its scrolling; VoiceOver
/// starts on the chosen Show row.
struct RecipeBookFilterPanel: View {
    let filter: RecipeBookFilter
    let counts: [RecipeBookKind: Int]
    /// The people Added by offers, in a household (step 2d); none, and the panel is today's.
    var people: [RecipeBookAuthorChoice] = []
    /// Whether the household's recipes show: "Your recipes" then reads "Recipes".
    var inHousehold = false
    let onChange: (RecipeBookFilter) -> Void
    @Environment(\.fernletFramedLook) private var look
    @AccessibilityFocusState private var startsOn: RecipeBookShow?

    /// The panel's width in the menu (300 pt with the menu's own 6-pt padding), less where the screen is
    /// narrower and the menu's full width at the accessibility text sizes.
    private static let width: CGFloat = 288

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            heading("Show")
            ForEach(RecipeBookShow.allCases) { show in
                row(show.titleText(inHousehold: inHousehold), count: count(of: show), isOn: filter.show == show) {
                    onChange(RecipeBookFilter(show: show, sort: filter.sort, addedBy: filter.addedBy))
                }
                .accessibilityFocused($startsOn, equals: show)
            }
            if !people.isEmpty {
                heading(Text(HouseholdRecipeCopy.filterAddedBy)).padding(.top, 6)
                RecipeBookAddedByChips(choices: people, chosen: filter.addedBy) {
                    onChange(RecipeBookFilter(show: filter.show, sort: filter.sort, addedBy: $0))
                }
            }
            heading("Sort").padding(.top, 6)
            ForEach(RecipeBookSort.choices(for: filter.show)) { sort in
                row(Text(sort.title), count: nil, isOn: filter.effectiveSort == sort) {
                    onChange(RecipeBookFilter(show: filter.show, sort: sort, addedBy: filter.addedBy))
                }
            }
        }
        // With the menu's 6 pt: 8 round the rows.
        .padding(2)
        .frame(minWidth: 0, idealWidth: Self.width, maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recipeBook.filterPanel")
        .onAppear { startsOn = filter.show }
    }

    private func count(of show: RecipeBookShow) -> Int {
        guard let kind = show.kind else { return counts.values.reduce(0, +) }
        return counts[kind] ?? 0
    }

    private func heading(_ title: LocalizedStringKey) -> some View { heading(Text(title)) }

    private func heading(_ title: Text) -> some View {
        title
            .font(FoodFont.noteStrong)
            .foregroundStyle(look?.dim ?? WorldPalette.dim)
            .padding(.horizontal, 8)
            .padding(.top, 4)
            .accessibilityAddTraits(.isHeader)
    }

    /// One choice: a round mark, the words and (for Show) the count; tinted while chosen.
    private func row(_ title: Text, count: Int?, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            FernletFeedback.system.play(.tick)
            action()
        } label: {
            HStack(spacing: 9) {
                Circle()
                    .fill(isOn ? RecipeBookFilterLook.filledMoss : (look?.raised ?? WorldPalette.paperLight))
                    .overlay(Circle().strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: 1.5))
                    .frame(width: 12, height: 12)
                    .accessibilityHidden(true)
                title
                    .font(FernletFramedFont.buttonSmall)
                    .foregroundStyle(look?.text ?? WorldPalette.bark)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let count {
                    Text(count, format: .number)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? WorldPalette.dim)
                }
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .background(isOn ? (look?.sage ?? WorldPalette.sage) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The one quiet line under the search field while a filter is on ("Saved from web · Newest first"),
/// with Clear, which returns the book to All by type.
struct RecipeBookFilterLine: View {
    let filter: RecipeBookFilter
    /// The people Added by offers, for the names picked (step 2d).
    var people: [RecipeBookAuthorChoice] = []
    /// Whether "Your recipes" reads "Recipes".
    var inHousehold = false
    let onClear: () -> Void
    @Environment(\.fernletFramedLook) private var look

    /// The people picked: "You or Rae", "Just me"; nil for anyone.
    private var who: String? {
        switch filter.addedBy {
        case .anyone: nil
        case .justMe: AddressedCopy.plain(HouseholdRecipeCopy.justMe)
        case .people(let chosen): people.filter { chosen.contains($0.author) }.map(\.name).formatted(.list(type: .or))
        }
    }

    /// What is on: the kind, the people, the order.
    private var parts: [Text] {
        [filter.show.titleText(inHousehold: inHousehold)] + (who.map { [Text(verbatim: $0)] } ?? []) + [Text(filter.effectiveSort.title)]
    }

    var body: some View {
        HStack(spacing: 10) {
            // Two words stay beside each other as they were; with people's names between them they wrap.
            let layout = who == nil ? AnyLayout(HStackLayout(spacing: 5)) : AnyLayout(FlowLayout(spacing: 5))
            layout {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    if index > 0 { Text(verbatim: "\u{00B7}").accessibilityHidden(true) }
                    part
                }
            }
            .font(FernletFramedFont.note)
            .foregroundStyle(look?.dim ?? WorldPalette.dim)
            .accessibilityElement(children: .combine)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onClear) {
                Text("Clear")
                    .font(FernletFramedFont.buttonSmall)
                    .foregroundStyle(look?.link ?? WorldPalette.mossInk)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recipeBook.filterClear")
        }
    }
}

/// A group's wooden sign ("Your recipes · 42") with its fold chevron. A button that folds the group,
/// except during a search, when every group stays open and the sign is a plain heading.
struct RecipeBookGroupSign: View {
    /// What the sign says: the kind ("Your recipes"), or "From Maple Street" over a household's copies.
    let title: Text
    let count: Int
    let isFolded: Bool
    /// Folds or unfolds the group; nil while searching.
    let onToggle: (() -> Void)?

    var body: some View {
        if let onToggle {
            Button(action: onToggle) {
                HStack {
                    sign
                    Spacer(minLength: 8)
                    WorldSpriteView(sprite: isFolded ? WorldSprites.chevR : WorldSprites.chevD, scale: 2)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isFolded ? Text("Folded") : Text("Shown"))
            .accessibilityAddTraits(.isHeader)
        } else {
            sign
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
        }
    }

    /// The wood plank with the kind and its count, in the wood's own label ink.
    private var sign: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        return HStack(spacing: 5) {
            title
            Text(verbatim: "\u{00B7}").accessibilityHidden(true)
            Text(count, format: .number)
        }
        .font(FernletFramedFont.buttonSmall)
        .foregroundStyle(WorldPalette.onWood)
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(WorldPalette.wood, in: shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .background { shape.fill(WorldPalette.ink).offset(y: 2) }
    }
}

/// The empty book: a row of three dotted tiles, the first a plus labelled "Create a recipe" that does what
/// Create does, then the line saying where recipes come from. No search or filter until there is
/// something to find.
struct RecipeBookEmptyShelf: View {
    let onCreate: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RecipeTileGrid {
                Button(action: onCreate) {
                    VStack(alignment: .leading, spacing: 6) {
                        dotted.overlay { FernletIcon(.plus, scale: 3) }
                        Text("Create a recipe")
                            .font(RecipeTileType.name)
                            .foregroundStyle(look?.text ?? WorldPalette.bark)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RecipeTilePressStyle())
                .accessibilityIdentifier("recipeBook.emptyCreate")
                dotted.frame(maxHeight: .infinity, alignment: .top).accessibilityHidden(true)
                dotted.frame(maxHeight: .infinity, alignment: .top).accessibilityHidden(true)
            }
            Text("Recipes you make, save from a web page or get from a friend show up here.")
                .font(FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? WorldPalette.dim)
                .fernletWrappingText()
        }
    }

    /// A square with a dashed edge: where a tile will go.
    private var dotted: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(look?.dim ?? WorldPalette.dim, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .aspectRatio(1, contentMode: .fit)
    }
}
