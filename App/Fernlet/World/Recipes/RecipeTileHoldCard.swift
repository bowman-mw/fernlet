import FernletDomainModel
import FernletLook
import FernletScoring
import FernletUI
import SwiftUI

// The card a held recipe tile raises (game-feel item 5, review page `Rg2AnDCS4BJo8h9ULevfxu`, draft 3,
// `#book-hold`, approved by the owner 2026-12-02): log or share without opening the page. Drawn in the
// World's own look (paper, ink frame, solid shadow), not the system context menu, which can't be
// restyled. Since 2026-12-03 it also chooses the amount (owner, review page F7y3NznvgrXdvhHGwowksR), and a
// held Log button of a planned meal raises it too (``PlannedMealLogButton``).

/// A held tile: what the card is about.
struct RecipeTileHold: Identifiable, Equatable {
    /// What was held.
    enum Item: Equatable {
        /// A recipe, with the store half (`isSaved`: saved from web) that owns it.
        case recipe(RecipeDefinition, isSaved: Bool)
        /// A saved product (it has no page and can't be shared).
        case product(FoodItem)
        /// A planned recipe and the meal it was planned for (nil: filed as Auto would).
        case planned(RecipeDefinition, isSaved: Bool, MealType?)
    }

    /// The tile's id, so the tile knows its card is up.
    let id: String
    let model: RecipeTileModel
    let item: Item
    /// Whether a saved product has a page of its own to open: in a household whose products show here (step 2e).
    var opensAPage = false
}

/// What the person chose on the card.
nonisolated enum RecipeTileHoldChoice: Equatable, Sendable {
    /// Tapped outside, or VoiceOver's escape.
    case close
    /// A meal-type chip, a planned meal's Log, or the amount sheet's: log this much as this meal.
    case log(MealType, LoggedAmount)
    /// Share (recipes only).
    case share
    /// Open recipe, or Open product where it has a page.
    case open
}

/// The dimmed scrim and the card over it. It fades in (and the card rises a little unless Reduce Motion
/// is on); a tap outside, or VoiceOver's escape, closes it. Modal to VoiceOver, with the scrim read as
/// Close so Voice Control can close it too.
///
/// "Other…" opens the amount sheet over the card; Log there closes both.
struct RecipeTileHoldLayer: View {
    let hold: RecipeTileHold
    /// The amount sheet's questions, and where a weighed dish is kept.
    var store: FernletStore
    let onChoose: (RecipeTileHoldChoice) -> Void
    @State private var isShown = false
    @State private var otherAmount: AmountRequest?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                RecipeTileHoldCard(hold: hold, subject: store.amountSubject(of: hold.item), onChoose: onChoose,
                                   onOther: { otherAmount = request(from: $0) })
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
        .sheet(item: $otherAmount) { request in
            RecipeAmountSheet(store: store, request: request, onCancel: { otherAmount = nil }) { amount, mealType in
                otherAmount = nil
                onChoose(.log(mealType, amount))
            }
        }
    }

    /// The amount sheet's request for what the card is about, from the amount chosen on it.
    private func request(from choice: ChosenAmount) -> AmountRequest {
        switch hold.item {
        case .recipe(let recipe, _): .recipe(recipe, initial: choice)
        case .product(let product): .product(product, initial: choice)
        case .planned(let recipe, _, let mealType):
            AmountRequest(item: .recipe(recipe), initial: choice,
                          mealType: mealType ?? MealParser.classifyMealType(recipe.name))
        }
    }
}

/// The card itself (`.hold`): the picture, the name and "2 servings" (a recipe) or the brand, serving and
/// macro tags (a product); "How much?" on one serving; "Log it as" over a wrap of meal-type chips; then, for
/// a recipe, Share and Open recipe. A chip logs at once. A planned meal's card has no picture and one
/// button, "Log as dinner".
struct RecipeTileHoldCard: View {
    let hold: RecipeTileHold
    /// The dish or product whose amount the card chooses.
    let subject: AmountSubject
    let onChoose: (RecipeTileHoldChoice) -> Void
    /// Opens the amount sheet on the amount chosen so far.
    let onOther: (ChosenAmount) -> Void
    @State private var choice = ChosenAmount.oneServing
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
            amount
            if case .planned(let recipe, _, let mealType) = hold.item {
                plannedLogButton(mealType ?? MealParser.classifyMealType(recipe.name))
            } else {
                mealChips
            }
            if case .recipe = hold.item {
                recipeButtons
            }
            if case .product = hold.item, hold.opensAPage {
                Button { onChoose(.open) } label: { Text(HouseholdFoodCopy.openProduct).frame(maxWidth: .infinity) }
                    .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                    .accessibilityIdentifier("recipeBook.openProduct")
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
            if showsPicture {
                RecipeTilePicture(model: hold.model, loadPhoto: nil, iconScale: 3, showsMark: false)
                    .frame(width: 52)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: hold.model.name)
                    .font(FoodFont.cardTitle)
                    .foregroundStyle(look?.text ?? WorldPalette.bark)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let tag = hold.model.tag { RecipeTileTagView(tag: tag) }
                detail
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? WorldPalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// A planned meal's card says its name and slot alone, as its row does.
    private var showsPicture: Bool {
        if case .planned = hold.item { return false }
        return true
    }

    /// "2 servings" for a recipe; the brand or source and the serving for a product; the slot and the
    /// servings for a planned meal.
    @ViewBuilder private var detail: some View {
        switch hold.item {
        case .recipe(let recipe, _):
            Text("^[\(recipe.servings) serving](inflect: true)")
        case .planned(let recipe, _, let mealType):
            if let mealType {
                Text("\(mealType.displayName) · ^[\(recipe.servings) serving](inflect: true)")
            } else {
                Text("^[\(recipe.servings) serving](inflect: true)")
            }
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

    /// "How much?" over the amount row, on one serving.
    private var amount: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("How much?")
                .font(FoodFont.noteStrong)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
            AmountRow(choice: $choice, subject: subject) { onOther(choice) }
        }
    }

    /// The amount on the card, as a log records it.
    private var logged: LoggedAmount { LoggedAmount(choice, of: subject) }

    /// "Log it as", over one chip per meal type.
    private var mealChips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Log it as")
                .font(FoodFont.noteStrong)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
            FlowLayout(spacing: 8) {
                ForEach(MealType.allCases) { mealType in
                    Button { onChoose(.log(mealType, logged)) } label: { Text(verbatim: mealType.displayName) }
                        .buttonStyle(ChipButtonStyle(selected: false))
                }
            }
        }
    }

    /// A planned meal's one button: the plan already says which meal.
    private func plannedLogButton(_ mealType: MealType) -> some View {
        Button { onChoose(.log(mealType, logged)) } label: {
            Text("Log as \(mealType.displayName)").frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.primary))
        .accessibilityIdentifier("plannedHold.log")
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
