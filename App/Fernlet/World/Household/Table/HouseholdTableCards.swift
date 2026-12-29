// HouseholdTableCards.swift
// Fernlet
//
// One dish of the shared table as a card (step 3b): its icon, name, when it was cooked and by whom, whether this person had
// some, and when it leaves; under that the buttons it has, or the question about having had it twice. And the card on Food
// that opens the table.
//
// A dish is one stop for VoiceOver, its buttons come after it. It says nothing about who else had some.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// What the buttons of a dish do.
struct HouseholdTableDishHandlers {
    /// Opens the sheet for how much: Have some, Have some more, Add what you had.
    var have: (HouseholdTableDish) -> Void
    /// Take off.
    var takeOff: (HouseholdTableDish) -> Void
    /// All eaten.
    var allEaten: (HouseholdTableDish) -> Void
    /// Yes, keep both.
    var keepBoth: (HouseholdTableDish) -> Void
    /// Takes one of two meals out.
    var removeMeal: (HouseholdTableMeal) -> Void
    /// Put away: it becomes a tub in the fridge (step 4d). `nil` where there is no fridge: the buttons are 3b's.
    var putAway: ((HouseholdTableDish) -> Void)?
}

/// A dish's picture on its colour, 50 points, 72 at accessibility sizes.
struct HouseholdTableDishPicture: View {
    let icon: DishArt.Icon
    var size: CGFloat?
    var scale: CGFloat?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let shape = RoundedRectangle(cornerRadius: 9)
        WorldSpriteView(sprite: icon.sprite, scale: scale ?? (isLarge ? 4.4 : 3))
            .frame(width: size ?? (isLarge ? 72 : 50), height: size ?? (isLarge ? 72 : 50))
            .background(WorldPalette.rgb(colorScheme == .dark ? icon.tint.dark : icon.tint.light), in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .accessibilityHidden(true)
    }
}

/// A dish's words beside its picture: the name, when, who, and the tags. At accessibility sizes the picture stands over them.
struct HouseholdTableDishRow: View {
    let dish: HouseholdTableDish
    let board: HouseholdTableBoard
    let now: Date
    /// Whether it ends in a chevron: it opens the dish's page.
    var opens = false
    /// Whether it says that the person had some, and when it leaves: on the table's page, not where the amount is asked.
    var showsTags = true
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        picture
                        if opens { chevron }
                    }
                    words
                }
            } else {
                HStack(alignment: .top, spacing: 12) {
                    picture
                    words
                    if opens { chevron.frame(maxHeight: .infinity) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var picture: some View { HouseholdTableDishPicture(icon: HouseholdTableWording.icon(dish)) }
    private var chevron: some View { FernletIcon(.chevron, scale: 2).accessibilityHidden(true) }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: dish.name)
                .font(FernletFramedFont.rowTitleBold)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
            Text(verbatim: HouseholdTableWording.cooked(dish.cookedAt, now: now))
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
            HStack(spacing: 5) {
                let cook = board.cook(dish)
                HouseholdFace(look: cook?.look, isMe: cook?.isMe == true, scale: dynamicTypeSize.isAccessibilitySize ? 1.8 : 1.15)
                Text(verbatim: HouseholdTableWording.cook(dish, in: board))
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
            let tags = showsTags ? HouseholdTableWording.tags(dish, now: now) : []
            if !tags.isEmpty {
                FlowLayout(spacing: 6) {
                    // R2: two tags at most.
                    ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in HouseholdTableTag(text: Text(tag)) }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small sage tag: "You had some", "Leaves today".
struct HouseholdTableTag: View {
    let text: Text

    var body: some View {
        text
            .font(FernletFramedFont.tag)
            .foregroundStyle(WorldPalette.bark)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(WorldPalette.sage, in: RoundedRectangle(cornerRadius: 6))
            .fernletWrappingText()
    }
}

/// One dish on the table's page.
struct HouseholdTableDishCard: View {
    let dish: HouseholdTableDish
    let board: HouseholdTableBoard
    let now: Date
    /// Whether it is all eaten, and waits only for what this person had.
    var isCleared = false
    let handlers: HouseholdTableDishHandlers
    /// Opens the dish's page.
    let open: () -> Void

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: open) {
                    HouseholdTableDishRow(dish: dish, board: board, now: now, opens: true).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: HouseholdTableWording.spoken(dish, in: board, now: now)))
                .accessibilityInputLabels([Text(verbatim: dish.name)])
                .accessibilityIdentifier("table.dish")
                HouseholdTableDishButtons(dish: dish, isCleared: isCleared, isOnPage: false, handlers: handlers)
            }
        }
    }
}

/// The buttons of a dish: what its cook may do, what anyone may, or the question about having had it twice.
struct HouseholdTableDishButtons: View {
    let dish: HouseholdTableDish
    let isCleared: Bool
    /// Whether it is the dish's own page: having some is the main button there, and having some more of one's own dish is there.
    let isOnPage: Bool
    let handlers: HouseholdTableDishHandlers

    var body: some View {
        if let twice = dish.twice, twice.meals.count > 1 {
            question(twice)
        } else if isCleared {
            button(HouseholdTableCopy.addWhatYouHad, "have", isMain: isOnPage) { handlers.have(dish) }
        } else if let putAway = handlers.putAway {
            withPutAway(putAway)
        } else {
            VStack(spacing: 10) {
                // One's own dish has three: having some stands over the two that clear it.
                if showsHave, dish.isMine { have }
                EqualColumnsOrStackLayout(spacing: 10) {
                    if dish.isMine { button(HouseholdTableCopy.takeOff, "takeOff") { handlers.takeOff(dish) } } else { have }
                    button(HouseholdTableCopy.allEaten, "allEaten") { handlers.allEaten(dish) }
                }
            }
        }
    }

    /// With a fridge (step 4d): Put away beside All eaten, as drawn, and what stood beside All eaten over the two.
    private func withPutAway(_ putAway: @escaping (HouseholdTableDish) -> Void) -> some View {
        VStack(spacing: 10) {
            EqualColumnsOrStackLayout(spacing: 10) {
                if showsHave || !dish.isMine { have }
                if dish.isMine { button(HouseholdTableCopy.takeOff, "takeOff") { handlers.takeOff(dish) } }
            }
            EqualColumnsOrStackLayout(spacing: 10) {
                HouseholdPutAwayButton(isOnPage: isOnPage) { putAway(dish) }
                button(HouseholdTableCopy.allEaten, "allEaten") { handlers.allEaten(dish) }
            }
        }
    }

    private var have: some View {
        button(dish.said == .had ? HouseholdTableCopy.haveSomeMore : HouseholdTableCopy.haveSome, "have", isMain: isOnPage) { handlers.have(dish) }
    }

    /// One's own dish that one had some of says so, and has more on its page only.
    private var showsHave: Bool { isOnPage || dish.said != .had }

    private func question(_ twice: HouseholdTableTwice) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !isOnPage { FernletDottedRule() }
            Text(HouseholdTableCopy.twice)
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
            button(HouseholdTableCopy.keepBoth, "keepBoth") { handlers.keepBoth(dish) }
            // R2: two meals, or one where both are the same amount.
            ForEach(HouseholdTableWording.removable(twice), id: \.meal.id) { one in
                button(HouseholdTableCopy.remove(one.words), "remove") { handlers.removeMeal(one.meal) }
            }
        }
    }

    private func button(_ title: LocalizedStringResource, _ identifier: String, isMain: Bool = false, action: @escaping () -> Void) -> some View {
        Group {
            if isOnPage {
                HouseholdPageButton(title: Text(title), kind: isMain ? .primary : .secondary, action: action)
            } else {
                HouseholdSmallButton(title: Text(title), action: action)
            }
        }
        .accessibilityIdentifier("table.dish." + identifier)
    }
}

extension HouseholdTableWording {
    /// The two meals of a dish that is in the person's day twice, each with its amount; one of them where they are the same.
    static func removable(_ twice: HouseholdTableTwice) -> [(meal: HouseholdTableMeal, words: String)] {
        var seen: Set<String> = []
        return twice.meals.map { ($0, amount($0)) }.filter { seen.insert($0.1).inserted }
    }

    /// "1 serving", "200 g".
    static func amount(_ meal: HouseholdTableMeal) -> String {
        meal.amount ?? AmountText.servings(meal.servings ?? 1)
    }
}

// MARK: - On Food

/// "On the table", on Food while there is a dish: the dishes' names, and the way to the table.
struct HouseholdTableFoodCard: View {
    let board: HouseholdTableBoard
    let open: () -> Void

    var body: some View {
        FernletFramedSection {
            Button(action: open) {
                HouseholdRowLabel(icon: .sprite(HouseholdJoinSprites.pot),
                                  title: Text(HouseholdTableCopy.onTheTable).font(FernletFramedFont.rowTitleBold),
                                  detail: Text(verbatim: HouseholdTableWording.names(board.table.dishes.map(\.name))))
            }
            .buttonStyle(FernletRowButtonStyle(showsChevron: true))
            .accessibilityIdentifier("food.table")
        }
    }
}
