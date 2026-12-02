import FernletDomainModel
import FernletUI
import SwiftUI

// The card a held recipe tile raises (game-feel item 5, review page `Rg2AnDCS4BJo8h9ULevfxu`, draft 3,
// `#book-hold`, approved by the owner 2026-12-02): log or share without opening the page. Drawn in the
// World's own look (paper, ink frame, solid shadow), not the system context menu, which can't be
// restyled. A stand-in for the shared-pieces session's World menu until that lands.

/// A held tile: what the card is about.
struct RecipeTileHold: Identifiable, Equatable {
    /// What was held.
    enum Item: Equatable {
        /// A recipe, with the store half (`isSaved`: saved from web) that owns it.
        case recipe(RecipeDefinition, isSaved: Bool)
        /// A saved product (it has no page and can't be shared).
        case product(FoodItem)
    }

    /// The tile's id, so the tile knows its card is up.
    let id: String
    let model: RecipeTileModel
    let item: Item
}

/// What the person chose on the card.
nonisolated enum RecipeTileHoldChoice: Equatable, Sendable {
    /// Tapped outside, or VoiceOver's escape.
    case close
    /// A meal-type chip: log one serving (a recipe) or the product's serving as this meal.
    case log(MealType)
    /// Share (recipes only).
    case share
    /// Open recipe (recipes only).
    case open
}

/// The dimmed scrim and the card over it. It fades in (and the card rises a little unless Reduce Motion
/// is on); a tap outside, or VoiceOver's escape, closes it. Modal to VoiceOver, with the scrim read as
/// Close so Voice Control can close it too.
struct RecipeTileHoldLayer: View {
    let hold: RecipeTileHold
    let onChoose: (RecipeTileHoldChoice) -> Void
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                RecipeTileHoldCard(hold: hold, onChoose: onChoose)
                    .contentShape(Rectangle())
                    // A tap on the card's words is not a tap outside.
                    .onTapGesture {}
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .frame(maxWidth: 460)
                    .scaleEffect(isShown || reduceMotion ? 1 : 0.95)
                    .offset(y: isShown || reduceMotion ? 0 : 8)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture { onChoose(.close) }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background {
            WorldPalette.rgb(0x2A1C10).opacity(0.42)
                .ignoresSafeArea()
                .accessibilityElement()
                .accessibilityLabel(Text("Close"))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onChoose(.close) }
        }
        .opacity(isShown ? 1 : 0)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onChoose(.close) }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.25, bounce: 0.2)) { isShown = true }
        }
    }
}

/// The card itself (`.hold`): the picture, the name and "2 servings" (a recipe) or the brand, serving and
/// macro tags (a product); "Log a serving as" / "Log as" over a wrap of meal-type chips; then, for a
/// recipe, Share and Open recipe. A chip logs at once.
struct RecipeTileHoldCard: View {
    let hold: RecipeTileHold
    let onChoose: (RecipeTileHoldChoice) -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        VStack(alignment: .leading, spacing: 12) {
            header
            if case .product(let product) = hold.item {
                HStack(spacing: 6) {
                    ForEach(FoodMacroKind.allCases, id: \.self) { kind in
                        FoodMacroTag(kind: kind, grams: kind.grams(in: product.macros))
                    }
                }
            }
            mealChips
            if case .recipe = hold.item {
                recipeButtons
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look?.paper ?? WorldPalette.paper, in: shape)
        .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .background { shape.fill(look?.shadow ?? WorldPalette.ink).offset(y: 3) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recipeBook.holdCard")
    }

    /// The small picture, the name, and the second line.
    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            RecipeTilePicture(model: hold.model, loadPhoto: nil, iconScale: 3, showsMark: false)
                .frame(width: 52)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: hold.model.name)
                    .font(FoodFont.cardTitle)
                    .foregroundStyle(look?.text ?? WorldPalette.bark)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                detail
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? WorldPalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// "2 servings" for a recipe; the brand or source and the serving for a product.
    @ViewBuilder private var detail: some View {
        switch hold.item {
        case .recipe(let recipe, _):
            Text("^[\(recipe.servings) serving](inflect: true)")
        case .product(let product):
            VStack(alignment: .leading, spacing: 2) {
                if let source = product.brandSource ?? product.sourceURL?.host() {
                    Text(verbatim: source)
                } else {
                    Text("Saved web product")
                }
                if let serving = product.servingDescription, !serving.isEmpty {
                    Text("Serving: \(serving)")
                }
            }
        }
    }

    /// "Log a serving as" (a recipe) or "Log as" (a product), over one chip per meal type.
    private var mealChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if case .recipe = hold.item {
                    Text("Log a serving as")
                } else {
                    Text("Log as")
                }
            }
            .font(FoodFont.noteStrong)
            .foregroundStyle(look?.text ?? WorldPalette.bark)
            FlowLayout(spacing: 8) {
                ForEach(MealType.allCases) { mealType in
                    Button { onChoose(.log(mealType)) } label: { Text(verbatim: mealType.displayName) }
                        .buttonStyle(ChipButtonStyle(selected: false))
                }
            }
        }
    }

    /// Share and Open recipe, side by side (stacked at accessibility sizes).
    private var recipeButtons: some View {
        AdaptiveStack(spacing: 10) {
            Button { onChoose(.share) } label: {
                HStack(spacing: 7) {
                    WorldSpriteView(sprite: WorldSprites.share, scale: 2)
                    Text("Share")
                }
                .frame(maxWidth: .infinity)
            }
            .accessibilityLabel(Text("Share recipe"))
            .accessibilityInputLabels([Text("Share"), Text("Share recipe")])
            Button { onChoose(.open) } label: {
                Text("Open recipe").frame(maxWidth: .infinity)
            }
        }
        .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
    }
}
