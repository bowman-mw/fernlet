import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// What stands left of the fold while cooking on the open iPhone Duo (`duo-prop-cooking`): every ingredient with a box to
/// tick as it goes in, and all the steps with the one being cooked marked. Ticking is for the cook's own eyes: nothing
/// depends on it, and closing the recipe forgets it.
struct DuoCookingLeaf<Ingredient: View>: View {
    /// One ingredient, or one of a web recipe's own lines.
    struct Item: Identifiable {
        let id: String
        /// The part of the recipe it starts, when it is the first of one.
        var heading: String?
        /// What VoiceOver says: the name, then the amount.
        let spoken: String
        let row: Ingredient
    }

    let items: [Item]
    let steps: [RecipeStep]
    /// The step being cooked, from 0; nil before the cook starts and after it ends.
    let currentStep: Int?
    @Binding var ticked: Set<String>
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !items.isEmpty { ingredientCard }
                if !steps.isEmpty { stepCard }
            }
            .padding(.top, 2)
            .padding(.bottom, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var ingredientCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Ingredients")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(items) { item in
                        if let heading = item.heading {
                            Text(verbatim: heading)
                                .font(FernletFramedFont.noteBold)
                                .foregroundStyle(WorldPalette.mossInk)
                                .padding(.vertical, 6)
                                .accessibilityAddTraits(.isHeader)
                        }
                        tickRow(item)
                    }
                }
                Text(DuoCopy.tickOff)
                    .font(FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The box and the ingredient's own row; crossed out and dimmed once ticked. The whole row ticks it.
    private func tickRow(_ item: Item) -> some View {
        let isOn = ticked.contains(item.id)
        return Button {
            if isOn { ticked.remove(item.id) } else { ticked.insert(item.id) }
            FernletFeedback.system.play(.tick)
        } label: {
            HStack(spacing: 10) {
                ShoppingCheckbox(isOn: isOn)
                item.row
                    .opacity(isOn ? 0.55 : 1)
                    .overlay {
                        if isOn { (look?.dim ?? Color.slate).frame(height: 2).padding(.leading, 40) }
                    }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: item.spoken))
        .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
        .accessibilityIdentifier("cookingMode.tick")
    }

    private var stepCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Steps")
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    stepRow(number: index + 1, step: step, isCurrent: index == currentStep)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func stepRow(number: Int, step: RecipeStep, isCurrent: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(verbatim: number.formatted())
                .font(FernletFramedFont.tag)
                .foregroundStyle(isCurrent ? (look?.onAccent ?? Color.white) : WorldPalette.bark)
                .frame(minWidth: 26, minHeight: 26)
                .fernletFrameRulePiece(.tile, fill: isCurrent ? (look?.accent ?? Color.moss) : WorldPalette.wood, cornerRadius: 6)
            Text(step.text)
                .font(isCurrent ? FernletFramedFont.bodyBold : FernletFramedFont.body)
                .foregroundStyle(isCurrent ? (look?.link ?? Color.moss) : (look?.text ?? Color.bark))
                .fernletWrappingText()
                .padding(.top, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(number). \(RecipeStepTagText.spokenStep(step))")
        .accessibilityValue(isCurrent ? Text(DuoCopy.currentStep) : Text(verbatim: ""))
    }
}
