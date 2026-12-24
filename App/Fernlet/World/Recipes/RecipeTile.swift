import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI
import UIKit

// A recipe or saved product as a square tile (game-feel item 5, review page `Rg2AnDCS4BJo8h9ULevfxu`,
// draft 3, approved by the owner 2026-12-02): the recipe book's grid and the Food panel's row of three
// draw the same tile at the same size.

/// What one tile draws: the name, the kind (for the corner mark and the spoken label), the dish icon,
/// which macro squares are lit, and the recipe whose photo may fill the picture. Display only.
nonisolated struct RecipeTileModel: Equatable, Sendable {
    var name: String
    let kind: RecipeBookKind
    let icon: DishArt.Icon
    /// The lit squares; nil when there are no macros (a web recipe whose page had none): three empty squares.
    let lead: DishMacroLead?
    /// The recipe whose sealed photo fills the picture when it has one; nil for a product.
    let photoRecipeID: UUID?
    /// Whose it is, in a household (step 2d); nil draws today's tile.
    var tag: RecipeTileTag?
    /// What makes the photo another one, or looked for again: a household's photo by its digest and the refreshes so far.
    var photoVersion: String?
    /// One a newer Fernlet saved, which this one can't read (step 2d): an info mark on cream, and no macro squares.
    var isUnreadable = false
}

nonisolated extension RecipeTileModel {
    /// A recipe's tile. `perServing` is the per-serving macros the book already computes (nil: none).
    static func recipe(_ recipe: RecipeDefinition, kind: RecipeBookKind, perServing: Macros?,
                       foods: [UUID: FoodItem]) -> RecipeTileModel {
        let lit = perServing.flatMap { $0.protein > 0 || $0.carbs > 0 || $0.fat > 0 ? DishMacroLead($0) : nil }
        return RecipeTileModel(name: recipe.name, kind: kind, icon: icon(for: recipe, foods: foods), lead: lit,
                               photoRecipeID: recipe.id)
    }

    /// A saved product's tile: the icon from its name alone, the squares from its own macros. `name` is the one to draw where
    /// somebody else's is hidden; `tag` says whose it is, in a household (step 2e).
    static func product(_ product: FoodItem, named name: String? = nil, tag: RecipeTileTag? = nil) -> RecipeTileModel {
        let macros = product.macros
        let lit = macros.protein > 0 || macros.carbs > 0 || macros.fat > 0 ? DishMacroLead(macros) : nil
        return RecipeTileModel(name: name ?? product.name, kind: .products,
                               icon: DishArt.icon(forDishNamed: product.name, mainIngredient: nil), lead: lit,
                               photoRecipeID: nil, tag: tag)
    }

    /// Every food by id (a duplicate id keeps the first), for resolving recipe lines.
    static func foodIndex(_ foodItems: [FoodItem]) -> [UUID: FoodItem] {
        Dictionary(foodItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// A recipe's dish icon. A manual recipe: its name, then the line that gives the most energy. A web
    /// recipe: its name, then the first ingredient line that a rule matches.
    static func icon(for recipe: RecipeDefinition, foods: [UUID: FoodItem]) -> DishArt.Icon {
        let lines = recipe.webImport?.ingredientLines ?? []
        guard lines.isEmpty else { return icon(forWebRecipeNamed: recipe.name, lines: lines) }
        return DishArt.icon(forDishNamed: recipe.name, mainIngredient: mainIngredient(of: recipe, foods: foods))
    }

    /// A web recipe's icon: each line in order is tried as the main ingredient; the first that changes
    /// the name's own answer is the one a rule matched. None: the name's own answer.
    static func icon(forWebRecipeNamed name: String, lines: [String]) -> DishArt.Icon {
        let byName = DishArt.icon(forDishNamed: name, mainIngredient: nil)
        for line in lines.prefix(60) {
            let icon = DishArt.icon(forDishNamed: name, mainIngredient: line)
            if icon != byName { return icon }
        }
        return byName
    }

    /// The manual recipe's line that gives the most energy (its food's name), or nil when no line resolves.
    static func mainIngredient(of recipe: RecipeDefinition, foods: [UUID: FoodItem]) -> String? {
        let lines: [(name: String, macros: Macros)] = recipe.ingredients.prefix(200).compactMap { ingredient in
            guard let food = foods[ingredient.foodItemId],
                  let conversion = ingredient.servingConversion(using: food) else { return nil }
            return (food.name, conversion.scaledMacros(for: food))
        }
        return DishArt.mainIngredient(of: lines)
    }

    /// The tile's spoken label: "Overnight oats, your recipe, mostly carbs" (no "mostly…" when no
    /// square is lit).
    var spokenLabel: String {
        // A shared recipe says whose it is in place of "your recipe"; one from the web says both.
        let kindWords = tag.map { kind == .yours ? $0.spokenLine : $0.spokenLine + ", " + Self.spokenKind(kind) } ?? Self.spokenKind(kind)
        guard let lead, let leads = Self.leadPhrase(lead) else {
            return String(localized: "recipeTile.label", defaultValue: "\(name), \(kindWords)",
                          comment: "Recipe tile, spoken: the recipe's name, then what kind it is (\"your recipe\").")
        }
        return String(localized: "recipeTile.label.withLead", defaultValue: "\(name), \(kindWords), \(leads)",
                      comment: "Recipe tile, spoken: the recipe's name, what kind it is, then which macros lead (\"mostly carbs\").")
    }

    /// The kind, as the spoken label says it.
    static func spokenKind(_ kind: RecipeBookKind) -> String {
        switch kind {
        case .yours:
            String(localized: "recipeTile.kind.yours", defaultValue: "your recipe",
                   comment: "Recipe tile, spoken after the name: a recipe the person made.")
        case .web:
            String(localized: "recipeTile.kind.web", defaultValue: "saved from web",
                   comment: "Recipe tile, spoken after the name: a recipe saved from a web page.")
        case .products:
            String(localized: "recipeTile.kind.product", defaultValue: "saved product",
                   comment: "Recipe tile, spoken after the name: a food product saved from a web page.")
        }
    }

    /// Which macros lead, in the order protein, carbs, fat ("mostly carbs and fat"); nil when none do.
    static func leadPhrase(_ lead: DishMacroLead) -> String? {
        switch (lead.protein, lead.carbs, lead.fat) {
        case (false, false, false): nil
        case (true, false, false):
            String(localized: "recipeTile.lead.p", defaultValue: "mostly protein", comment: "Recipe tile, spoken: protein gives a quarter or more of the energy.")
        case (false, true, false):
            String(localized: "recipeTile.lead.c", defaultValue: "mostly carbs", comment: "Recipe tile, spoken: carbs give a quarter or more of the energy.")
        case (false, false, true):
            String(localized: "recipeTile.lead.f", defaultValue: "mostly fat", comment: "Recipe tile, spoken: fat gives a quarter or more of the energy.")
        case (true, true, false):
            String(localized: "recipeTile.lead.pc", defaultValue: "mostly protein and carbs", comment: "Recipe tile, spoken: protein and carbs each give a quarter or more of the energy.")
        case (true, false, true):
            String(localized: "recipeTile.lead.pf", defaultValue: "mostly protein and fat", comment: "Recipe tile, spoken: protein and fat each give a quarter or more of the energy.")
        case (false, true, true):
            String(localized: "recipeTile.lead.cf", defaultValue: "mostly carbs and fat", comment: "Recipe tile, spoken: carbs and fat each give a quarter or more of the energy.")
        case (true, true, true):
            String(localized: "recipeTile.lead.pcf", defaultValue: "mostly protein, carbs and fat", comment: "Recipe tile, spoken: protein, carbs and fat each give a quarter or more of the energy.")
        }
    }
}

/// One tile as a button: a tap opens (`onOpen`), a press and hold raises the hold card (`onHold`, one
/// light haptic). One accessibility element, read as ``RecipeTileModel/spokenLabel``, with "Log as …"
/// (one serving) for every meal type, "Choose amount" (the hold card) and Share (recipes) in its Actions,
/// so nobody needs the hold.
///
/// A button rather than a `NavigationLink`: a link also fires when a hold is released, so the caller
/// pushes from `onOpen`. The hold sets a flag that swallows that release.
struct RecipeTile: View {
    let model: RecipeTileModel
    /// Reads the recipe's sealed photo; nil draws the dish icon.
    var loadPhoto: (() async -> Data?)?
    /// Whether this tile's hold card is up (the release after a hold is swallowed until it closes).
    var isHeld = false
    var identifier = "recipeBook.recipe"
    let onOpen: () -> Void
    let onHold: () -> Void
    let onLog: (MealType) -> Void
    /// Opens recipe sharing; nil for a product, which can't be shared.
    var onShare: (() -> Void)?
    @State private var holdFired = false

    var body: some View {
        Button {
            guard !holdFired else {
                holdFired = false
                return
            }
            onOpen()
        } label: {
            RecipeTileFace(model: model, loadPhoto: loadPhoto)
        }
        .buttonStyle(RecipeTilePressStyle())
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            holdFired = true
            FernletFeedback.system.play(.held)
            onHold()
        })
        .onChange(of: isHeld) { _, held in
            if !held { holdFired = false }
        }
        .accessibilityLabel(model.spokenLabel)
        .accessibilityInputLabels([Text(verbatim: model.name)])
        .accessibilityActions {
            ForEach(MealType.allCases) { mealType in
                Button { onLog(mealType) } label: { Text("Log as \(mealType.displayName)") }
            }
            Button(action: onHold) { Text("Choose amount") }
            if let onShare {
                Button(action: onShare) { Text("Share") }
            }
        }
        .accessibilityIdentifier(identifier)
    }
}

/// The tile's drawing: the square picture, the name (three lines, then "…", owner 2026-12-02; whole at every
/// text size above the standard one) and the three macro squares.
struct RecipeTileFace: View {
    let model: RecipeTileModel
    var loadPhoto: (() async -> Data?)?
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RecipeTilePicture(model: model, loadPhoto: loadPhoto)
            Text(verbatim: model.name)
                .font(RecipeTileType.name)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .multilineTextAlignment(.leading)
                .lineLimit(dynamicTypeSize > .large ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
            if let tag = model.tag { RecipeTileTagView(tag: tag) }
            if !model.isUnreadable { RecipeTileMacroSquares(lead: model.lead) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
    }
}

/// The tile's type sizes.
nonisolated enum RecipeTileType {
    /// The name under the picture: Fraunces 15.
    static let name = Font.custom(FernletFontName.frauncesSemiBold, size: 15, relativeTo: .subheadline)
}

/// The square picture: the recipe's photo filling the frame when it has one, else the dish icon on its
/// tint; a 2-pt ink frame with a solid shadow, and a corner mark for a web recipe (globe) or a saved
/// product (barcode). Decorative: the tile carries the words.
struct RecipeTilePicture: View {
    let model: RecipeTileModel
    var loadPhoto: (() async -> Data?)?
    /// Points per sprite pixel for the dish icon.
    var iconScale: CGFloat = 4
    /// Whether to draw the corner mark (the hold card's small picture leaves it off).
    var showsMark = true
    @State private var image: UIImage?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { picture }
            .clipShape(shape)
            .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(look?.shadow ?? WorldPalette.ink).offset(y: 2) }
            .overlay(alignment: .topLeading) { if showsMark { mark } }
            .accessibilityHidden(true)
            .task(id: [model.photoRecipeID?.uuidString, model.photoVersion]) { await loadImage() }
    }

    @ViewBuilder private var picture: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .accessibilityIgnoresInvertColors()
        } else {
            let tint = model.isUnreadable ? DishArt.Tint.cream : model.icon.tint
            WorldPalette.rgb(colorScheme == .dark ? tint.dark : tint.light)
                .overlay { WorldSpriteView(sprite: model.isUnreadable ? FoodSprites.info : model.icon.sprite, scale: iconScale) }
        }
    }

    /// The small framed mark in the top-left corner: where the item came from.
    @ViewBuilder private var mark: some View {
        let sprite: WorldSprite? = switch model.kind {
        case .yours: nil
        case .web: WorldSprites.globe
        case .products: FoodSprites.barcode
        }
        if let sprite {
            let shape = RoundedRectangle(cornerRadius: 4)
            WorldSpriteView(sprite: sprite, scale: 2)
                .padding(3)
                .background(look?.raised ?? WorldPalette.paperLight, in: shape)
                .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: 1.5))
                .padding(5)
        }
    }

    /// Loads the recipe's photo once as a thumbnail, never the full image, so a long book stays light.
    private func loadImage() async {
        guard let loadPhoto, model.photoRecipeID != nil, let data = await loadPhoto() else {
            image = nil
            return
        }
        image = await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 360, height: 360))
    }
}

/// Protein, carbs and fat as three small squares: filled in the macro's colour when it gives a quarter or
/// more of the energy (``DishMacroLead``), else an outline only. Decorative: the tile's label says it.
struct RecipeTileMacroSquares: View {
    let lead: DishMacroLead?

    var body: some View {
        HStack(spacing: 4) {
            square(.protein, isLit: lead?.protein == true)
            square(.carbs, isLit: lead?.carbs == true)
            square(.fat, isLit: lead?.fat == true)
        }
        .accessibilityHidden(true)
    }

    private func square(_ kind: FoodMacroKind, isLit: Bool) -> some View {
        Rectangle()
            .fill(isLit ? kind.colour : Color.clear)
            .frame(width: 10, height: 10)
            .overlay(Rectangle().strokeBorder(WorldPalette.iconInk, lineWidth: 1.5))
    }
}

/// The tiles' grid: three across, two at accessibility text sizes. One child set in an
/// `EqualColumnGrid` (not a lazy grid, which loses elements during the accessibility audit's text-size
/// pass), so changing the column count keeps every tile's identity.
struct RecipeTileGrid<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        EqualColumnGrid(columns: dynamicTypeSize.isAccessibilitySize ? 2 : 3, horizontalSpacing: 12, verticalSpacing: 16) {
            content()
        }
    }
}

/// A tile's press: it dips a little while held down, or only dims under Reduce Motion.
struct RecipeTilePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        RecipeTilePressBody(configuration: configuration)
    }

    /// Reads Reduce Motion, which a `ButtonStyle` itself cannot.
    private struct RecipeTilePressBody: View {
        let configuration: Configuration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
                .opacity(configuration.isPressed ? 0.85 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// The Food panel's row of recipe tiles (game-feel item 5, owner pick Q7 A): the newest recipes as the
/// book's own tiles. A tap pushes the recipe page; a hold raises the hold card over the whole screen.
/// Each choice made on the card runs once the card has gone, so the toast, the share sheet or the push
/// is never hidden behind it.
struct FoodRecipeTileRow: View {
    /// One recipe on the row.
    struct Item: Identifiable {
        let recipe: RecipeDefinition
        let isSaved: Bool
        let model: RecipeTileModel

        var id: String { "\(isSaved ? "saved" : "local")-\(recipe.id.uuidString)" }
    }

    let items: [Item]
    let loadPhoto: (UUID) async -> Data?
    let onOpen: (RecipeDefinition, Bool) -> Void
    /// The amount sheet's questions, and where a weighed dish is kept.
    var store: FernletStore
    /// Logs a recipe; a nil amount is one serving.
    let onLog: (RecipeDefinition, Bool, MealType, LoggedAmount?) -> Void
    let onShare: (RecipeDefinition) -> Void
    @State private var held: RecipeTileHold?
    /// The choice made on the card, run once the card has gone.
    @State private var pending: (choice: RecipeTileHoldChoice, item: RecipeTileHold.Item)?

    var body: some View {
        RecipeTileGrid {
            ForEach(items) { item in
                RecipeTile(model: item.model, loadPhoto: { await loadPhoto(item.recipe.id) }, isHeld: held?.id == item.id,
                           identifier: "food.recipeTile",
                           onOpen: { onOpen(item.recipe, item.isSaved) },
                           onHold: { present(RecipeTileHold(id: item.id, model: item.model,
                                                            item: .recipe(item.recipe, isSaved: item.isSaved))) },
                           onLog: { onLog(item.recipe, item.isSaved, $0, nil) },
                           onShare: { onShare(item.recipe) })
            }
        }
        .fullScreenCover(item: $held, onDismiss: runPendingChoice) { hold in
            RecipeTileHoldLayer(hold: hold, store: store) { choice in
                pending = (choice, hold.item)
                setHeld(nil)
            }
            .presentationBackground(.clear)
        }
    }

    /// Raises the card with no slide: the layer fades itself in.
    private func present(_ hold: RecipeTileHold) {
        setHeld(hold)
    }

    /// Sets the held tile with the cover's slide turned off (the layer draws its own fade).
    private func setHeld(_ hold: RecipeTileHold?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { held = hold }
    }

    /// Runs what was chosen on the card, now that it has gone.
    private func runPendingChoice() {
        guard let pending, case .recipe(let recipe, let isSaved) = pending.item else { return }
        self.pending = nil
        switch pending.choice {
        case .close: break
        case .log(let mealType, let amount): onLog(recipe, isSaved, mealType, amount)
        case .share: onShare(recipe)
        case .open: onOpen(recipe, isSaved)
        }
    }
}
