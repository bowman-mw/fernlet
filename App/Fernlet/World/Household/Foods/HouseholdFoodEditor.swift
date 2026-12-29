// HouseholdFoodEditor.swift
// Fernlet
//
// The editor of a product or food in a household (step 2e): Edit on one's own, and Your version after "The label looks
// different" or My version on somebody else's. The name, the switch Share with Maple Street, the label scanned again, the
// serving, and the grams in one serving. It opens with everything filled in and changes nothing until Save; turning the
// switch of a shared one off asks first, as on its page.

import AppServices
import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// What the editor is open for.
enum HouseholdFoodEditing: Identifiable {
    /// One of the person's own.
    case own(HouseholdFoodEntry, HouseholdFoodDraft)
    /// A version of somebody else's.
    case version(HouseholdFoodVersionDraft)

    var id: UUID {
        switch self {
        case .own(_, let draft): draft.start.id
        case .version(let version): version.draft.start.id
        }
    }

    /// The editor's contents at the start.
    var draft: HouseholdFoodDraft {
        switch self {
        case .own(_, let draft): draft
        case .version(let version): version.draft
        }
    }

    /// Whether it is the person's own food, and not a new version.
    var isOwn: Bool { if case .own = self { true } else { false } }

    /// Where its switch stands before the person moves it: a version starts shared, whatever the household's setting says.
    var startsShared: Bool {
        switch self {
        case .own(let entry, _): entry.isShared
        case .version: true
        }
    }
}

/// The sheet.
struct HouseholdFoodEditor: View {
    var store: FernletStore
    let editing: HouseholdFoodEditing
    /// Hears the food as it was saved.
    let onSaved: (FoodItem) -> Void

    @State private var draft: HouseholdFoodDraft
    /// Where the person put the switch; nil until they touch it.
    @State private var moved: Bool?
    @State private var asksToTakeOut = false
    @State private var scansLabel = false
    /// The save came back empty: the food went meanwhile.
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Whether the note scrolls with the fields: at the accessibility sizes it would take the room they need.
    private var notesScroll: Bool { dynamicTypeSize.isAccessibilitySize }

    init(store: FernletStore, editing: HouseholdFoodEditing, onSaved: @escaping (FoodItem) -> Void) {
        self.store = store
        self.editing = editing
        self.onSaved = onSaved
        _draft = State(initialValue: editing.draft)
    }

    private var board: HouseholdFoodBoard { store.household.foods }
    private var isShared: Bool { moved ?? editing.startsShared }
    private var isDirty: Bool { draft != editing.draft || isShared != editing.startsShared }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                fields
                if failed { failure }
                if !notesScroll { HouseholdJoinNoteText(text: Text(note)).padding(.horizontal, 18).padding(.top, 8) }
                SheetSaveBar(verbatim: editing.isOwn ? String(localized: "Save") : AddressedCopy.plain(HouseholdRecipeCopy.saveMyVersion), disabled: draft.food == nil, action: save)
            }
            .foodSheetBackground()
            .toolbar(.hidden, for: .navigationBar)
            .keyboardDoneToolbar()
            .fernletDraftGuard(isDirty: isDirty, title: title) { dismiss() }
            .navigationDestination(isPresented: $scansLabel) {
                NutritionLabelCameraSheet(showCalories: store.settings.showCalories, backTitle: String(localized: "Back")) { draft.take($0) }
            }
        }
        // At the sheet's root too: the guard is the first page's, and stops applying while the label camera covers it.
        .interactiveDismissDisabled(isDirty)
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("householdFood.editor")
    }

    private var title: Text { editing.isOwn ? Text("Edit") : Text(HouseholdRecipeCopy.yourVersion) }

    // MARK: - The fields

    private var fields: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if case .version(let version) = editing, let source = version.source, let from = HouseholdFoodWording.from(source) {
                    HouseholdRecipeChip(face: source.addedBy.flatMap { board.looks[$0.member] }, isMe: source.addedBy?.isMe == true, text: Text(verbatim: from))
                        .accessibilityIdentifier("householdFood.editor.from")
                }
                FoodSheetField("Name") {
                    TextField("Name", text: $draft.name, prompt: .fieldPrompt("Name"))
                        .sheetTextInput()
                        .accessibilityIdentifier("householdFood.editor.name")
                }
                shareRow
                NutritionLabelScanRow(isRescan: true) { scansLabel = true }
                FoodSheetField("Serving size") {
                    TextField("Serving size", text: $draft.serving, prompt: .fieldPrompt("Serving size"))
                        .sheetTextInput()
                        .accessibilityIdentifier("householdFood.editor.serving")
                    if draft.servingIsNoAmount {
                        HouseholdJoinNoteText(text: Text(HouseholdFoodCopy.servingHint)).accessibilityIdentifier("householdFood.editor.servingHint")
                    }
                }
                macros
                if notesScroll { HouseholdJoinNoteText(text: Text(note)) }
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
    }

    /// The switch under the name, where the household's products show here.
    @ViewBuilder private var shareRow: some View {
        if board.isOn {
            HouseholdShareRow(household: board.household, line: switchLine, isOn: Binding(get: { isShared }, set: { isOn in
                if !isOn, editing.isOwn, editing.startsShared { asksToTakeOut = true } else { moved = isOn }
            }))
            .householdFoodTakeOutPrompt($asksToTakeOut, food: draft.name.isEmpty ? editing.draft.name : draft.name, household: board.household) { moved = false }
        }
    }

    private var switchLine: LocalizedStringResource {
        guard case .own(let entry, _) = editing else { return HouseholdFoodWording.startLine(isOn: isShared, isAVersion: true) }
        // The line is of the food as it stands now, and of where the switch is here.
        return HouseholdFoodWording.switchLine(board.entry(entry.food.id) ?? entry, isOn: isShared, household: board.household, device: board.device)
    }

    private var macros: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Macros, per serving")
                HouseholdGramsRow(title: "Protein", grams: $draft.protein, id: "protein")
                HouseholdGramsRow(title: "Carbs", grams: $draft.carbs, id: "carbs")
                HouseholdGramsRow(title: "Fat", grams: $draft.fat, id: "fat")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Saving

    /// What a save does to the rest: the person's recipes follow, or the other person's stays as it is.
    private var note: LocalizedStringResource {
        guard case .version(let version) = editing, let person = version.source?.addedBy else { return HouseholdFoodCopy.editNote }
        return HouseholdFoodCopy.staysAsItIs(HouseholdRecipeBoard.name(person))
    }

    private var failure: some View {
        FernletNotice(text: Text(String(localized: "barcode.rememberFood.saveFailed", defaultValue: "Fernlet couldn't save that food — give it a name and try again.",
                                        comment: "Barcode name-it screen: remembering the scanned food failed")), tone: .warn) { EmptyView() }
            .padding(.horizontal, 18)
            .padding(.top, 8)
    }

    private func save() {
        let actions = store.household.foodActions
        // Only a switch the person moved says anything: what happened on another device meanwhile stays.
        let switched = moved == editing.startsShared ? nil : moved
        let saved: FoodItem?
        switch editing {
        case .own: saved = actions.save(draft, switched)
        case .version(var version):
            version.draft = draft
            saved = actions.saveVersion(version, switched)
        }
        guard let saved else {
            failed = true
            FernletFeedback.system.play(.failed)
            return
        }
        FernletFeedback.system.play(.done)
        onSaved(saved)
    }
}

// MARK: - Its pieces

/// Grams of one macro in a serving: the name, the number to type, and − +; the number and its buttons under the name where
/// the three don't fit in a row.
struct HouseholdGramsRow: View {
    let title: LocalizedStringKey
    @Binding var grams: Double
    let id: String
    /// What is in the field while it is being typed; nil shows the grams as they are written.
    @State private var typed: String?
    @FocusState private var isTyping: Bool
    @ScaledMetric(relativeTo: .body) private var fieldWidth: CGFloat = 62
    @Environment(\.fernletFramedLook) private var look

    /// The most a serving holds, in grams: a slip of the decimal, not a food.
    static let most = 999.0

    var body: some View {
        SpreadOrStackLayout(spacing: 6, minimumGap: 8) {
            Text(title)
                .font(FernletFramedFont.rowTitleBold)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .fernletWrappingText()
                .accessibilityHidden(true)
            HStack(spacing: 8) {
                TextField(title, text: field, prompt: .fieldPrompt(verbatim: "0"))
                    .keyboardType(.decimalPad)
                    .textContentType(.none)
                    .multilineTextAlignment(.trailing)
                    .focused($isTyping)
                    .sheetTextInput()
                    .frame(width: fieldWidth)
                    .accessibilityIdentifier("householdFood.editor.\(id)")
                Text(verbatim: AmountText.symbol(of: .gram))
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(look?.text ?? WorldPalette.bark)
                    .accessibilityHidden(true)
                FernletStepper(title, canDecrement: grams > 0, canIncrement: grams < Self.most,
                               onDecrement: { step(-1) }, onIncrement: { step(1) })
                    .accessibilityValue(Text(verbatim: AmountText.measure(grams, unit: .gram)))
                    .accessibilityIdentifier("householdFood.editor.\(id).stepper")
            }
        }
        .onChange(of: isTyping) { _, typing in if !typing { typed = nil } }
    }

    /// The field's text: the grams, or what is being typed. What is no number is none.
    private var field: Binding<String> {
        Binding { typed ?? MacroGramEntry.display(grams) } set: { text in
            typed = text
            grams = Self.kept(AmountNumber.parse(text) ?? 0)
        }
    }

    private func step(_ by: Double) {
        typed = nil
        grams = Self.kept(grams + by)
    }

    /// `grams` to a tenth, inside what a serving can hold.
    static func kept(_ grams: Double) -> Double { min(max(MacroGramEntry.quantized(grams), 0), most) }
}

/// "Rescan the nutrition label", a dashed framed row that opens the label camera: on Remember product, and in the editor.
struct NutritionLabelScanRow: View {
    /// Whether numbers are there already.
    let isRescan: Bool
    let scan: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button(action: scan) {
            HStack(spacing: 14) {
                FernletIconTile(size: 44) { WorldSpriteView(sprite: FoodSprites.doc, scale: 3) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(isRescan ? "Rescan the nutrition label" : "Scan the nutrition label")
                        .font(FoodFont.rowName)
                        .foregroundStyle(look?.text ?? Color.bark)
                    Text("optional — we'll read the macros for you")
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                FernletIcon(.chevron, scale: 2)
            }
            .padding(14)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(look?.ink ?? Color.moss.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
