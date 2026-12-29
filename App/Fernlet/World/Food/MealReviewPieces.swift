import FernletLook
import FernletUI
import SwiftUI

/// The estimate line of "Check this meal" (`b3-meal-review` draft 2): the gold "Rough estimate" tag and
/// "Check the items before logging.", with a pixel ⓘ that shows `message` in full. A typed meal's sheet
/// and a photo's draw the same line and differ only in the message.
struct MealEstimateNote: View {
    /// The full sentence behind the ⓘ.
    let message: LocalizedStringKey
    /// Whether the full sentence shows.
    @State private var showsMessage = false
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The kit's gold tag fill (`.ptag.gold`); its word stays dark ink in both modes.
    static let gold = WorldPalette.rgb(0xF2D58A)

    var body: some View {
        // The tag stacks above the line at the largest sizes, so neither breaks mid-word.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 8) {
            layout {
                FernletTag("Rough estimate", fill: Self.gold)
                    .fixedSize()
                HStack(alignment: .center, spacing: 8) {
                    Text("Check the items before logging.")
                        .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.note)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fixedSize(horizontal: false, vertical: true)
                        // One line while it fits: the line takes its width before the spacer.
                        .layoutPriority(1)
                    infoButton
                    Spacer(minLength: 0)
                }
            }
            if showsMessage { MealReviewMessage(message: message) }
        }
    }

    /// The pixel ⓘ: shows or hides the full sentence under the line.
    private var infoButton: some View {
        Button { withAnimation(FernletMotion.ui) { showsMessage.toggle() } } label: {
            WorldSpriteView(sprite: FoodSprites.info, scale: 2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("About this estimate")
        .accessibilityValue(showsMessage ? Text(message) : Text(verbatim: ""))
    }
}

/// The review sheet's sentence, set as its note.
struct MealReviewMessage: View {
    let message: LocalizedStringKey
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Text(message)
            .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.body)
            .foregroundStyle(look?.dim ?? Color.slate)
            .fernletWrappingText()
    }
}

/// The "Couldn't find" card of "Check this meal": the words no food was found for, as chips. Nothing is
/// guessed on the person's behalf; the meal logs without them unless they add the food or its numbers.
struct MealUnmatchedItemsCard: View {
    let items: [String]
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Couldn't find")
            FlowLayout(spacing: 8) {
                ForEach(items, id: \.self) { item in
                    FernletTag(text: Text(verbatim: item), fill: MealEstimateNote.gold)
                }
            }
            Text("These words weren't matched to a food, so they aren't counted below. Check the matched items or adjust the numbers before logging.")
                .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.note)
                .foregroundStyle(look?.text ?? Color.slate)
                .fernletWrappingText()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        // The "Couldn't find" card (kept from today): the warning notice's paper in an ink frame.
        .background(look?.warn ?? Color.goldenrod.opacity(0.10), in: shape)
        .overlay { if let look { shape.strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth) } }
        .accessibilityIdentifier("mealReview.unmatchedItems")
    }
}

/// Discard, in the review sheet's leading slot (Cancel's place): leaves Log meal open as it was, so the
/// person can adjust and retry. Escape presses it too.
struct MealReviewDiscardButton: View {
    let action: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button("Discard", action: action)
            .buttonStyle(.plain)
            .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
            .foregroundStyle(look?.dim ?? Color.slate)
            .fernletTapTarget()
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("mealReview.discard")
    }
}
