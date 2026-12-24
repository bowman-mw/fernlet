import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The app's side of the shared pieces (Game feel item 2, approved 2026-12-02): what stands beside an
/// everyday prompt's words. Sprout asks a question, in whatever it is wearing; a note that something
/// didn't work gets the pixel bandage; a fact gets the pixel "i". A serious prompt is never asked for art.
enum WorldPromptArt {
    /// The art for `tone`, drawn from `store`'s companion.
    @MainActor
    static func view(for tone: FernletPromptTone, store: FernletStore) -> AnyView? {
        switch tone {
        case .ask:
            // Awake and still: a prompt is a pause, and an awake picture reads no feeling.
            AnyView(WorldCompanionSprite(now: WorldCompanionLook.current(store: store, at: Date(), night: .awake),
                                         isActive: false, pixelScale: 2))
        case .problem:
            AnyView(WorldSpriteView(sprite: WorldSprites.bandage, scale: 4))
        case .fact:
            AnyView(WorldSpriteView(sprite: FoodSprites.info, scale: 4))
        case .serious:
            nil
        }
    }

    /// The renderer the root hands to every prompt below it.
    @MainActor
    static func renderer(store: FernletStore) -> FernletPromptArt {
        FernletPromptArt { tone in view(for: tone, store: store) }
    }
}

extension View {
    /// Hands the root's logged-strip presenter, Sprout's prompt art, and the store the panel plates and the
    /// logging sheets draw Sprout from (game feel item 1) to everything below, sheets included.
    func worldSharedPieces(toasts: FernletToastPresenter, store: FernletStore) -> some View {
        environment(\.fernletToastPresenter, toasts)
            .environment(\.fernletPromptArt, WorldPromptArt.renderer(store: store))
            .environment(\.worldPlateStore, store)
    }
}

/// The pixel icon for each meal type, shared by the Log menus, the Meal type dropdown and the logged
/// strip, so a meal type wears one icon everywhere (owner-approved list, 2026-12-02).
nonisolated enum MealTypeSprite {
    /// The sun on the horizon: Breakfast. New art.
    static let sunrise = WorldSprite(rows: ["....y....", ".y.....y.", "...yyy...", "..yyyyy..", "kkkkkkkkk"],
                                     palette: ["y": 0xD9962A, "k": WorldSprite.ink])
    /// The moon in ink (the shared one is cream, for the night sky, and all but vanishes on paper): Dinner.
    /// Drawn with the one ink key, so it takes the ink token in dark mode (`WorldSprite.isMonoInk`).
    static let moon = inked(WorldSprites.moon, from: "m")
    /// The dumbbell in ink (the shared one is white, for the blue button): Post-workout.
    static let dumbbell = inked(WorldSprites.dumbbell, from: "w")

    /// `sprite` redrawn in the one ink: its `key` pixels become the ink key, which is what makes a
    /// sprite a one-colour ink icon that follows light and dark.
    private static func inked(_ sprite: WorldSprite, from key: String) -> WorldSprite {
        WorldSprite(rows: sprite.rows.map { $0.replacingOccurrences(of: key, with: "k") }, palette: ["k": WorldSprite.ink])
    }

    /// The meal type's icon.
    static func sprite(for type: MealType) -> WorldSprite {
        switch type {
        case .breakfast: sunrise
        case .lunch: WorldSprites.sun
        case .dinner: moon
        case .snack: WorldSprites.cookie
        case .preWorkout: WorldSprites.shoe
        case .postWorkout: dumbbell
        }
    }
}

/// A meal type's icon as a view, at a menu row's size by default.
struct MealTypeIcon: View {
    let type: MealType
    var scale: CGFloat = 2

    var body: some View {
        WorldSpriteView(sprite: MealTypeSprite.sprite(for: type), scale: scale)
    }
}

extension MealLogNotification {
    /// The logged strip for these meals: the meal type and "logged", with the amount after it for a recipe
    /// or product, the meal's name (after the day, when it is not today), and what was added as three chips. Several meals show their count and
    /// the total. Protein, carbs and fat only, as the toast always showed.
    ///
    /// - Parameters:
    ///   - onUndo: Removes the logged meals.
    ///   - onAdjust: Opens the correction sheet; offered only for one meal logged to today.
    ///   - tableLine: The line about the household's shared table under it, if any (step 3b).
    @MainActor
    func strip(onUndo: @escaping () -> Void, onAdjust: @escaping () -> Void, tableLine: (@MainActor @Sendable () -> FernletToastLine?)? = nil) -> FernletToastItem {
        let macros = self.macros
        let chips = [
            FernletToastChip(Text("+\(macros.protein) P"), fill: Self.fill(.protein)),
            FernletToastChip(Text("+\(macros.carbs) C"), fill: Self.fill(.carbs)),
            FernletToastChip(Text("+\(macros.fat) F"), fill: Self.fill(.fat)),
        ]
        let logged = singleMeal.map { Text("\($0.mealType.displayName) logged") } ?? Text("\(meals.count) meals logged")
        let title = singleMeal.flatMap(AmountText.text(for:)).map { amount in
            Text("\(logged) \(Text("· \(amount)").font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim))")
        } ?? logged
        var item = FernletToastItem(
            title: title, detail: stripDetail, chips: chips, identifier: "mealToast", landing: nil, onUndo: onUndo,
            tapLabel: adjustableMeal == nil ? nil : Text("Adjust"), tapIdentifier: "mealToast.adjust", onTap: onAdjust
        ) {
            if let meal = singleMeal {
                MealTypeIcon(type: meal.mealType, scale: 3)
            } else {
                WorldSpriteView(sprite: WorldSprites.onigiri, scale: 2)
            }
        }
        if let tableLine { item.line = { tableLine() } }
        return item
    }

    /// The strip's second line: the meal's name, led by the day when the log went to another day.
    private var stripDetail: Text? {
        let day = otherLoggedDay?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        switch (day, singleMeal) {
        case let (day?, meal?): return Text(verbatim: "\(day) · \(meal.shownName)")
        case let (day?, nil): return Text(verbatim: day)
        case let (nil, meal?): return Text(verbatim: meal.shownName)
        case (nil, nil): return nil
        }
    }

    /// A macro chip's fill: the Food panel's tag colour at the same strength.
    private static func fill(_ kind: FoodMacroKind) -> Color {
        kind.colour.opacity(kind.tagFillOpacity)
    }
}
