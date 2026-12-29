import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI
import UIKit

/// Today's meals on the Food panel as a tray of slots (game-feel item 6, approved by the owner
/// 2026-12-02, review page `Rg2AnDCS4BJo8h9ULevfxu`, sections "tray", "tray-states" and "panel").
///
/// One framed card: the "Today" label, then one slot per meal type (``FoodTraySlots``), four across, or
/// two across at accessibility text sizes, so the two workout slots start a second row. A filled slot
/// shows its first meal's photo or dish icon, with a second framed square behind it and a count when
/// the slot holds more than one; an empty slot is dotted with a plus. `footer` sits under the slots
/// (today's "Nothing yet" line on a day with no meals).
///
/// The grid is one ``FoodTrayGridLayout`` over one `ForEach`, never a lazy grid or a size branch: the
/// column count is a value the layout reads, so a text-size change keeps every slot's identity (the
/// accessibility audit loses elements whose identity swaps, memory note `audit-identity-swap`).
struct FoodTrayCard<Footer: View>: View {
    let slots: FoodTraySlots
    /// Reads a meal photo's sealed bytes (`FernletStore.mealPhotoData(for:)`); nil when they are not here.
    let loadPhoto: (UUID) -> Data?
    /// A slot was tapped: an empty one logs to its type, a filled one opens its sheet.
    let onTap: (FoodTraySlots.Slot) -> Void
    @ViewBuilder var footer: () -> Footer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Today")
                FoodTrayGridLayout(columns: dynamicTypeSize.isAccessibilitySize ? 2 : 4) {
                    ForEach(slots.slots) { slot in
                        FoodTraySlotTile(slot: slot, loadPhoto: loadPhoto) { onTap(slot) }
                    }
                }
                footer()
            }
        }
    }
}

/// Places the tray's slots in rows of `columns` equal-width cells, left-aligned, each row as tall as
/// its tallest slot. A slot is proposed its cell's width and any height, so the slots keep one size and
/// a short row (the two workout slots) starts at the leading edge. Not lazy: the tray holds at most six.
struct FoodTrayGridLayout: Layout {
    var columns: Int
    /// The gap between two slots in a row (`.tray` column gap).
    var spacing: CGFloat = 8
    /// The gap between two rows.
    var rowSpacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let heights = rowHeights(subviews, cell: cellWidth(for: width))
        let gaps = rowSpacing * CGFloat(max(heights.count - 1, 0))
        return CGSize(width: width, height: heights.reduce(0, +) + gaps)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cell = cellWidth(for: bounds.width)
        let heights = rowHeights(subviews, cell: cell)
        var top = bounds.minY
        for (row, height) in heights.enumerated() {
            for column in 0..<columnCount {
                let index = row * columnCount + column
                guard index < subviews.count else { break }
                let leading = bounds.minX + CGFloat(column) * (cell + spacing)
                subviews[index].place(at: CGPoint(x: leading, y: top), anchor: .topLeading,
                                      proposal: ProposedViewSize(width: cell, height: height))
            }
            top += height + rowSpacing
        }
    }

    /// The column count, never below one.
    private var columnCount: Int { max(columns, 1) }

    /// One cell's width: the row's width less the gaps, shared equally.
    private func cellWidth(for width: CGFloat) -> CGFloat {
        let gaps = spacing * CGFloat(columnCount - 1)
        return max((width - gaps) / CGFloat(columnCount), 0)
    }

    /// Each row's height: its tallest slot at the cell's width.
    private func rowHeights(_ subviews: Subviews, cell: CGFloat) -> [CGFloat] {
        assert(columnCount >= 1, "a row holds at least one slot")
        return stride(from: 0, to: subviews.count, by: columnCount).map { start in
            let end = min(start + columnCount, subviews.count)
            return subviews[start..<end]
                .map { $0.sizeThatFits(ProposedViewSize(width: cell, height: nil)).height }
                .max() ?? 0
        }
    }
}

/// One slot on the tray: the picture (a meal, a stack, or the dotted plus), the type's name in bold
/// and, when filled, the first meal's name ("Chicken rice bowl and 1 more" for a stack).
///
/// The whole slot is one button. VoiceOver reads "Lunch, 2 meals: Chicken rice bowl, Leftover lentil
/// soup", "Breakfast: Greek yogurt with berries" or "Dinner, empty" with the hint "Logs dinner"; Voice
/// Control takes the type's name. Names take two lines at the standard text size and below, and wrap in
/// full at every larger one, where two lines of a quarter-width cell would cut an ordinary name short.
struct FoodTraySlotTile: View {
    let slot: FoodTraySlots.Slot
    let loadPhoto: (UUID) -> Data?
    let action: () -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button(action: action) {
            VStack(spacing: 7) {
                picture
                    // Room for the stacked square drawn 4 pt up and right, on every slot so all keep one size.
                    .padding(.top, 4)
                    .padding(.trailing, 4)
                Text(verbatim: slot.type.displayName)
                    .font(look == nil ? .fernlet(.label) : FernletFramedFont.rowDetailBold)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                caption
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(accessibilityHint)
        .accessibilityInputLabels([Text(verbatim: slot.type.displayName)])
        .accessibilityIdentifier(slot.accessibilityIdentifier)
    }

    /// The slot's square: the first meal (with the stack behind it), or the dotted plus.
    @ViewBuilder private var picture: some View {
        if let first = slot.meals.first {
            FoodTrayStack(meal: first, count: slot.meals.count, loadPhoto: loadPhoto)
        } else {
            FoodTrayEmptySquare()
        }
    }

    /// The first meal's name, or "<name> and N more" for a stack; nothing under an empty slot.
    @ViewBuilder private var caption: some View {
        if let first = slot.meals.first {
            Group {
                if slot.meals.count > 1 {
                    // Plural-safe: one key with the count as its argument ("%@ and %lld more").
                    Text("\(first.shownName) and \(slot.meals.count - 1) more")
                } else {
                    Text(verbatim: first.shownName)
                }
            }
            .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
            .foregroundStyle(look?.dim ?? Color.slate)
            .lineLimit(dynamicTypeSize > .large ? nil : 2)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// "Lunch, 2 meals: A, B" / "Breakfast: A" / "Dinner, empty".
    private var accessibilityLabel: Text {
        let type = slot.type.displayName
        switch slot.meals.count {
        case 0:
            return Text("\(type), empty")
        case 1:
            return Text("\(type): \(slot.meals[0].shownName)")
        default:
            let names = slot.meals.map(\.shownName).formatted(.list(type: .and, width: .narrow))
            return Text("\(type), \(slot.meals.count) meals: \(names)")
        }
    }

    /// What a tap does: an empty slot logs to its type, a filled one shows its meals.
    private var accessibilityHint: Text {
        slot.isEmpty
            ? FoodTrayCopy.logHint(for: slot.type)
            : Text("Shows these meals to adjust or remove")
    }
}

/// A filled slot's picture: the first meal's framed square and, for two or more meals, a second framed
/// square 4 pt up and right behind it with the count at the bottom right (`.stk`, `.cnt`).
struct FoodTrayStack: View {
    let meal: Meal
    let count: Int
    let loadPhoto: (UUID) -> Data?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if count > 1 {
                Color.clear
                    .modifier(FoodTraySquareFrame(fill: look?.paper ?? Color.cream))
                    .offset(x: 4, y: -4)
            }
            FoodTrayMealPicture(meal: meal, loadPhoto: loadPhoto)
                .modifier(FoodTraySquareFrame(fill: look?.paper ?? Color.cream))
            if count > 1 {
                Text(count, format: .number)
                    .font(look == nil ? .fernlet(.labelSmall).bold() : FernletFramedFont.tag)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .padding(.horizontal, 5)
                    .background(look?.raised ?? Color.cream, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(look?.ink ?? Color.bark, lineWidth: 1.5))
                    .offset(x: 5, y: 5)
                    // The slot's button reads the count in its label.
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A square in the tray's frame: filled, clipped to 8-pt corners, a 2-pt ink frame and a solid ink
/// shadow 2 pt down (`.pic`).
struct FoodTraySquareFrame: ViewModifier {
    let fill: Color
    @Environment(\.fernletFramedLook) private var look

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let ink = look?.ink ?? Color.bark
        return Color.clear
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay { content }
            .background(fill)
            .clipShape(shape)
            .overlay(shape.strokeBorder(ink, lineWidth: 2))
            .background { shape.fill(ink).offset(y: 2) }
    }
}

/// An empty slot's square: a dashed outline with the plus (`.pic.dot`).
struct FoodTrayEmptySquare: View {
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(look?.dim ?? Color.slate, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            }
            .overlay { FernletIcon(.plus, scale: 2, tint: look?.dim ?? Color.slate) }
    }
}

/// A meal's picture on the tray: its photo when the sealed bytes are here and open, else its dish icon
/// (``DishArt``) on the icon's tint. A photo on another device, or one that will not open, shows the
/// dish icon: the meal's own card in the slot sheet still says which (`MealPhotoThumb`).
struct FoodTrayMealPicture: View {
    let meal: Meal
    let loadPhoto: (UUID) -> Data?
    @State private var photo: UIImage?

    var body: some View {
        FoodTrayDishArt(icon: icon)
            .overlay {
                if let photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFill()
                        .accessibilityIgnoresInvertColors()
                }
            }
            .task(id: meal.photoID) {
                photo = meal.photoID.flatMap(loadPhoto).flatMap(UIImage.init(data:))
            }
    }

    /// The dish icon: a word in the meal's name, then its main ingredient, then the plain dish.
    private var icon: DishArt.Icon {
        let lines = meal.componentSnapshots.map { (name: $0.name, macros: $0.macros) }
        return DishArt.icon(forDishNamed: meal.name, mainIngredient: DishArt.mainIngredient(of: lines))
    }
}

/// A dish icon centred on its tint (light or dark paper by the colour scheme), the sprite at the whole
/// scale that fills a little under half the square.
struct FoodTrayDishArt: View {
    let icon: DishArt.Icon

    var body: some View {
        WorldPalette.adaptive(light: icon.tint.light, dark: icon.tint.dark)
            .overlay {
                GeometryReader { proxy in
                    WorldSpriteView(sprite: icon.sprite, scale: Self.scale(side: proxy.size.width, sprite: icon.sprite))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
    }

    /// Points per sprite pixel: the largest whole number that keeps the art within 45 % of the side.
    static func scale(side: CGFloat, sprite: WorldSprite) -> CGFloat {
        let pixels = CGFloat(max(sprite.width, sprite.height, 1))
        return max(floor(side * 0.45 / pixels), 1)
    }
}

/// The tray's copy that names a meal type mid-sentence: one whole key per type, never a display name
/// lowercased into an English sentence (which no translator could fix, `LocalizationBoundaryTests`).
enum FoodTrayCopy {
    /// An empty slot's VoiceOver hint: "Logs dinner".
    static func logHint(for type: MealType) -> Text {
        switch type {
        case .breakfast: Text("Logs breakfast")
        case .lunch: Text("Logs lunch")
        case .dinner: Text("Logs dinner")
        case .snack: Text("Logs a snack")
        case .preWorkout: Text("Logs a pre-workout meal")
        case .postWorkout: Text("Logs a post-workout meal")
        }
    }

    /// The slot sheet's button: "Add to lunch".
    static func addLabel(for type: MealType) -> Text {
        switch type {
        case .breakfast: Text("Add to breakfast")
        case .lunch: Text("Add to lunch")
        case .dinner: Text("Add to dinner")
        case .snack: Text("Add to snacks")
        case .preWorkout: Text("Add to pre-workout")
        case .postWorkout: Text("Add to post-workout")
        }
    }
}
