#if canImport(UIKit)
import FernletDomainModel
import FernletLook
import FernletUI
import FoodCatalog
import SwiftUI
import UIKit

/// "Check this meal" for a meal read from a photo (approved 2026-12-12, page "Meal photos, read by your
/// iPhone"): today's review sheet with the photo on top, a tick beside each food, the foods the reader
/// wasn't sure of unticked, and "Add an item" for what it missed.
///
/// Nothing is logged until "Log meal", and only the ticked foods count. There is no "Save as a recipe":
/// amounts guessed from a picture are too rough to keep. The same sheet whichever reader answered.
struct MealPhotoReviewSheet: View {
    let catalog: FoodCatalog
    let photo: UIImage?
    /// Persists a food made in the Add an item search, as Adjust does.
    let onSaveCustomIngredient: (ManualRecipeIngredientInput) -> FoodItem?
    let onConfirm: (Meal) -> Void
    let onDiscard: () -> Void
    @State private var draft: MealPhotoDraft
    @State private var isAddingItem = false
    /// One-shot, so a fast double tap on "Log meal" logs the meal once.
    @State private var isLogging = false

    init(
        draft: MealPhotoDraft, photo: UIImage?, catalog: FoodCatalog,
        onSaveCustomIngredient: @escaping (ManualRecipeIngredientInput) -> FoodItem?,
        onConfirm: @escaping (Meal) -> Void, onDiscard: @escaping () -> Void
    ) {
        self.photo = photo
        self.catalog = catalog
        self.onSaveCustomIngredient = onSaveCustomIngredient
        self.onConfirm = onConfirm
        self.onDiscard = onDiscard
        _draft = State(initialValue: draft)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: Text("Check this meal")) { MealReviewDiscardButton(action: onDiscard) }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    MealEstimateNote(message: "Fernlet read this from your photo, on this device, and it can be wrong. Untick what isn't there, tick what is, and set the amounts.")
                    if let photo { MealPhotoPicture(photo: photo) }
                    if !draft.unmatchedItems.isEmpty { MealUnmatchedItemsCard(items: draft.unmatchedItems) }
                    nameAndType
                    foods
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 10)
            }
            SheetSaveBar(label: "Log meal", disabled: isLogging || !draft.canLog) {
                guard !isLogging, let meal = draft.meal else { return }
                isLogging = true
                onConfirm(meal)
            }
        }
        .foodSheetBackground()
        .keyboardDoneToolbar()
    }

    /// The meal's name and slot, as on a typed meal's review.
    @ViewBuilder private var nameAndType: some View {
        FoodSheetField("Meal name") {
            TextField("Meal", text: $draft.name, prompt: .fieldPrompt("Meal"))
                .sheetTextInput()
                .accessibilityLabel("Meal name")
        }
        FernletDropdown("Meal type", selection: $draft.mealType, options: MealType.allCases) {
            Text(verbatim: $0.displayName)
        }
        .optionIcon { MealTypeIcon(type: $0) }
    }

    /// The foods, Add an item, and the total of what is ticked.
    private var foods: some View {
        FoodSheetField("In your photo") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach($draft.items) { $item in
                    if item.isTicked {
                        FoodMatchedItemCard(component: $item.component, tick: $item.isTicked) { EmptyView() }
                    } else {
                        MealPhotoUntickedCard(name: FoodNames.shown(item.component.name), isUnsure: item.isUnsure, isTicked: $item.isTicked)
                    }
                }
                addAnItem
                FoodMacroTotalRow(title: "Total", macros: draft.total)
            }
        }
    }

    /// "Add an item" opens Adjust's catalog search; a pick joins the meal ticked, at one usual serving.
    @ViewBuilder private var addAnItem: some View {
        MealPhotoAddItemButton(isOpen: $isAddingItem)
        if isAddingItem {
            MealItemSearchField(
                catalog: catalog, prompt: "sourdough toast", initialText: "", onCreate: onSaveCustomIngredient
            ) { foodItem, _ in
                guard let component = MealComponentCorrectionInput.fresh(from: foodItem) else { return }
                draft.add(component)
                isAddingItem = false
            }
        }
    }
}

/// The meal's photo at the top of the review, 112 pt tall in an ink frame.
private struct MealPhotoPicture: View {
    let photo: UIImage
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        // The picture fills an area it does not size: a tall photo would otherwise widen the sheet.
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 112)
            .overlay { Image(uiImage: photo).resizable().scaledToFill().accessibilityIgnoresInvertColors() }
            .clipShape(shape)
            .overlay(shape.strokeBorder(look?.ink ?? Color.bark.opacity(0.10), lineWidth: look == nil ? 1 : 2))
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isImage)
            .accessibilityLabel("Your photo")
    }
}

/// The link under the foods that opens the search, and closes it again.
private struct MealPhotoAddItemButton: View {
    @Binding var isOpen: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button { isOpen.toggle() } label: {
            HStack(spacing: 8) {
                FernletIcon(.plus, scale: 2)
                Text("Add an item")
                    .font(look == nil ? .fernlet(.label) : FernletFramedFont.button)
                    .foregroundStyle(look?.link ?? Color.moss)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mealReview.addItem")
    }
}

/// A food that is not counted: its empty box and name on the page itself, in a dashed frame, with the gold
/// "Not sure" when the reader was guessing. Ticking it opens its amount. The whole card is the target.
private struct MealPhotoUntickedCard: View {
    let name: String
    let isUnsure: Bool
    @Binding var isTicked: Bool
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button {
            FernletFeedback.system.play(.tick)
            isTicked = true
        } label: {
            // The tag drops under the name at the largest sizes.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                HStack(spacing: 10) {
                    MealPhotoTickBox(isOn: false)
                    Text(verbatim: name)
                        .font(FoodFont.rowName)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .multilineTextAlignment(.leading)
                        .fernletWrappingText()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isUnsure { FernletTag("Not sure", fill: MealEstimateNote.gold).fixedSize() }
            }
            .padding(14)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .overlay(shape.strokeBorder(look?.ink ?? Color.bark, style: StrokeStyle(lineWidth: FernletFramedLook.frameWidth, dash: [5, 4])))
        .accessibilityRepresentation {
            Toggle(isOn: $isTicked) { isUnsure ? Text("\(Text(verbatim: name)), \(Text("Not sure"))") : Text(verbatim: name) }
        }
    }
}

/// The tick beside a counted food's name: a 44-pt button round the box. VoiceOver hears a switch with the
/// food's name.
struct MealPhotoTick: View {
    let name: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            FernletFeedback.system.play(.tick)
            isOn.toggle()
        } label: {
            MealPhotoTickBox(isOn: isOn)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The target is wider than the box; pull the row back to the box's own edges.
        .padding(-9)
        .accessibilityRepresentation { Toggle(isOn: $isOn) { Text(verbatim: name) } }
    }
}

/// The drawn box: accent with a pixel tick, or empty.
private struct MealPhotoTickBox: View {
    let isOn: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        ZStack {
            shape.fill(isOn ? (look?.accent ?? Color.moss) : (look?.raised ?? Color.cream))
            if isOn { WorldSpriteView(sprite: WorldSprites.check, scale: 2, tint: look?.onAccent ?? Color.cream) }
        }
        .frame(width: 26, height: 26)
        .overlay(shape.strokeBorder(look?.ink ?? Color.bark, lineWidth: FernletFramedLook.frameWidth))
    }
}
#endif
