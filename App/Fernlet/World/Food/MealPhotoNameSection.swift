#if canImport(UIKit)
import FernletUI
import SwiftUI

/// Log meal's top with a photo on it, on an iPhone whose own AI can read pictures (approved 2026-12-12):
/// the photo, then the sheet's one text field asking "What do you call it?", then "Identify from photo".
///
/// It is the field that asks "What did you eat?" without a photo, moved up and renamed, so there is never a
/// question which of two fields counts. Naming the meal is optional; the name is given to the reader and
/// becomes the meal's name.
struct MealPhotoNameSection<Photo: View, Field: View, Matches: View>: View {
    /// The photo is being read: the button says so and waits.
    let isReading: Bool
    /// The sheet can't take a read yet (another day's meal still needs its slot).
    let isWaiting: Bool
    /// "Fernlet couldn't quite tell…", right under the button that asked; nil when there is nothing to say.
    let notice: String?
    let onIdentify: () -> Void
    @ViewBuilder let photo: () -> Photo
    /// The text field with its camera.
    @ViewBuilder let field: () -> Field
    /// The catalog rows for what is typed, as without a photo.
    @ViewBuilder let matches: () -> Matches
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        photo()
        FoodSheetField("What do you call it?") {
            VStack(alignment: .leading, spacing: 8) {
                field()
                Text("Optional. A name helps Fernlet read the photo.")
                    .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
        }
        Button(action: onIdentify) {
            Text(isReading ? "Identifying..." : "Identify from photo")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .disabled(isReading || isWaiting)
        if let notice {
            FernletNotice(text: Text(verbatim: notice)) { EmptyView() }
                .accessibilityIdentifier("mealComposer.photoNotice")
        }
        matches()
    }
}
#endif
