//
//  RecipePartsEditor.swift
//  Fernlet
//
//  Multipart recipes (owner decision 2026-09-24): the recipe editor's parts UI. Once a recipe is split,
//  `RecipeSheet` swaps its one ingredient list and one step list for `RecipePartsEditor`, one card per
//  part ("Lemon dressing", then "Salad"). Each card has its own name, ingredient rows and steps, and
//  every rule behind them lives in `RecipePartsDraft`. The row and step editors here are the same ones
//  the one-part editor uses (`RecipeIngredientRows`, `RecipeStepEditorCard`), so a part is never a
//  second, divergent way to edit a recipe.
//

import FernletLook
import SwiftUI
import FernletDomainModel

#if canImport(UIKit)
import FernletUI
#endif

/// The ingredient rows of one list: the row being edited (or any blank row) open in the full editor,
/// the rest collapsed to a one-line summary.
///
/// Shared by the one-part editor's ingredient list and every part's. The caller owns what "remove"
/// means (a part's last row resets to blank rather than vanishing).
struct RecipeIngredientRows: View {
    @Binding var ingredients: [ManualRecipeIngredientInput]
    @Binding var expandedId: UUID?
    let store: FernletStore
    let onRemove: (UUID) -> Void
    /// AI recipe paste-and-parse (roadmap G1): the note under each pasted row to look at, shown while
    /// the row still holds what the reader put there. Empty everywhere else.
    var pastedRowNotes: [UUID: PastedRecipeSeed.RowNote] = [:]
    /// What a row of a version says beside the original's ("Was kidney beans", "New in yours"), by row (household step 2d).
    var versionMarks: [UUID: String] = [:]
    /// Saved recipes the rows may offer as ingredients (recipes as building blocks); none by default.
    var recipeSource: RecipeIngredientRecipeSource = .none

    var body: some View {
        ForEach($ingredients) { $ingredient in
            // A row nothing matched opens expanded with its suggestions, so its "Pick a food" note
            // goes above it, where it stays in view; a "Check this match" note sits under its row.
            let note = pastedRowNotes[ingredient.id].flatMap { $0.applies(to: ingredient) ? $0 : nil }
            VStack(alignment: .leading, spacing: 4) {
                if let note, note.isUnmatched {
                    PastedRowNoteView(note: note)
                    if let makeRecipe = recipeSource.makeRecipe {
                        MakeRecipeForItButton { makeRecipe(ingredient) }
                    }
                }
                row($ingredient)
                if let note, !note.isUnmatched {
                    PastedRowNoteView(note: note)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ binding: Binding<ManualRecipeIngredientInput>) -> some View {
        let ingredient = binding.wrappedValue
        Group {
            if expandedId == ingredient.id || ingredient.trimmedName.isEmpty {
                RecipeIngredientEditor(
                    ingredient: binding,
                    catalog: store.foodCatalog,
                    onSaveCustomIngredient: { store.saveCustomIngredient($0) },
                    onCollapse: ingredient.trimmedName.isEmpty ? nil : { expandedId = nil },
                    onRemove: { onRemove(ingredient.id) },
                    rememberedPortions: { store.rememberedPortionGrams(for: $0) },
                    recipeSource: recipeSource,
                    boundFoods: { store.recipeEditorFoods(for: [$0]) }
                )
                .saysWhoAddedFoods(store.household)
                .padding(14)
                .modifier(RecipeEditorCardFrame())
            } else {
                CollapsedIngredientRow(
                    ingredient: ingredient,
                    catalog: store.foodCatalog,
                    showCalories: store.settings.showCalories,
                    onExpand: { expandedId = ingredient.id },
                    onRemove: { onRemove(ingredient.id) },
                    linkedRecipe: ingredient.selectedFoodItemId.flatMap { recipeSource.recipesByID[$0] },
                    boundFoods: { store.recipeEditorFoods(for: [$0]) },
                    versionMark: versionMarks[ingredient.id]
                )
            }
        }
    }
}

/// The label every recipe-editor action button wears ("Add ingredient", "Scan barcode", "Add step",
/// "Add another part"): a pixel icon and the word, full width. The button itself takes
/// `ActionPillButtonStyle(.secondary)`, the framed secondary of `b3-recipe-new`.
struct RecipeEditorActionLabel: View {
    let title: LocalizedStringKey
    /// The pixel icon; nil draws the framed plus.
    var sprite: WorldSprite?

    var body: some View {
        HStack(spacing: 7) {
            if let sprite {
                WorldPlaqueIcon(sprite: sprite, scale: 2)
            } else {
                FernletIcon(.plus, scale: 2)
            }
            Text(title)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The framed card an open ingredient editor, a step and a part sit in (`b3-recipe-new`: "each
/// ingredient is a framed card"): paper in a 2-pt ink frame with the look's solid shadow, or today's
/// cream card without the look. Under the look it is a section of its own; inside another section (a
/// part's card, the Share screen's `FernletCard`) it is one of that section's rows (the frame rule,
/// `ref-frames-rule`): no fill, frame or shadow, a hairline above it.
struct RecipeEditorCardFrame: ViewModifier {
    var radius: CGFloat = FernletFramedLook.cardRadius
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.fernletInFramedSection) private var inSection

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if look != nil, inSection {
            content.overlay(alignment: .top) { FernletDottedRule() }
        } else {
            content
                // The frame rule (ref-frames-rule): pieces inside this card draw flat.
                .environment(\.fernletInFramedSection, look != nil)
                .background(look?.paper ?? Color.cream, in: shape)
                .overlay(shape.strokeBorder(look?.ink ?? Color.bark.opacity(0.10), lineWidth: look == nil ? 1 : 2))
                .background { shape.fill(look?.shadow ?? Color.clear).offset(y: 3) }
        }
    }
}

/// A 34-pt pixel-glyph control on a step or part card (move earlier, later, remove), dimmed when it
/// can't act, named by `label` for VoiceOver and Voice Control.
struct RecipeEditorGlyphButton: View {
    let sprite: WorldSprite
    let enabled: Bool
    let label: Text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            WorldSpriteView(sprite: sprite, scale: 2)
                .opacity(enabled ? 1 : 0.3)
                .frame(minWidth: 34, minHeight: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

/// One step's editor card: its position, move and remove controls, the text editor, and the step's
/// tags (method, time and heat, owner 2026-11-30) behind a one-line summary that opens them. Shared by
/// the one-part editor's step list and every part's.
///
/// When the words change, the tags the person has not set are read again from the new words
/// (`RecipeStepReader.reread`); a tag they set stays theirs. Positions are within the card's own list,
/// so a part's steps count from 1.
struct RecipeStepEditorCard: View {
    @Binding var step: RecipeStep
    /// 0-based position within its list.
    let index: Int
    let count: Int
    /// Every step before this one in making order: where the reader carries a "Preheat" oven
    /// temperature forward from.
    var preceding: [RecipeStep] = []
    let accessibilityIdentifier: String
    /// Moves the step one place: −1 earlier, +1 later.
    let onMove: (Int) -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text("Step \(index + 1)")
                    .font(FernletFramedFont.rowDetailBold)
                    .foregroundStyle(WorldPalette.dim)
                Spacer()
                RecipeEditorGlyphButton(sprite: WorldSprites.chevU, enabled: index > 0,
                                        label: Text("Move step \(index + 1) up")) { onMove(-1) }
                RecipeEditorGlyphButton(sprite: WorldSprites.chevD, enabled: index < count - 1,
                                        label: Text("Move step \(index + 1) down")) { onMove(1) }
                RecipeEditorGlyphButton(sprite: WorldSprites.xx, enabled: true,
                                        label: Text("Remove step \(index + 1)")) { onRemove() }
            }
            SheetTextEditor(text: $step.text, placeholder: "what to do in this step", minHeight: 60)
            RecipeStepTagsEditor(step: $step)
        }
        .padding(14)
        .modifier(RecipeEditorCardFrame())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(accessibilityIdentifier)
        // A second write after the keystroke's, touching only the tags, so the caret stays put.
        .onChange(of: step.text) { oldText, _ in
            step = RecipeStepReader.reread(step, previousText: oldText, preceding: preceding)
        }
    }
}

/// A step's heat as the editor's heat menu offers it: none, a hob setting, the oven (its degrees are
/// typed beside the menu), or a pressure cooker's or slow cooker's setting.
nonisolated enum RecipeStepHeatChoice: Hashable {
    case none
    case hob(RecipeStepHobHeat)
    case oven
    case appliance(RecipeStepApplianceSetting)

    /// Every choice in menu order: None, Low … High, Oven, then the cookers' High and Low.
    static let all: [RecipeStepHeatChoice] = [.none] + RecipeStepHobHeat.allCases.map { .hob($0) } + [.oven]
        + [RecipeStepApplianceSetting.high, .low].map { .appliance($0) }

    /// The choice `heat` is.
    init(_ heat: RecipeStepHeat?) {
        if let heat, heat.isOven {
            self = .oven
        } else if let hob = heat?.hob {
            self = .hob(hob)
        } else if let appliance = heat?.appliance {
            self = .appliance(appliance)
        } else {
            self = .none
        }
    }

    /// The menu's name for the choice.
    var title: String {
        switch self {
        case .none: RecipeStepTagEditorCopy.none
        case .hob(let hob): RecipeStepTagText.hobName(hob)
        case .oven: String(localized: "recipeEditor.step.heat.oven", defaultValue: "Oven",
                           comment: "Recipe editor, a step's heat menu: in the oven (the degrees are typed beside it).")
        case .appliance(.high): String(localized: "recipeEditor.step.heat.applianceHigh", defaultValue: "Pressure or slow cooker: High",
                                       comment: "Recipe editor, a step's heat menu: a pressure cooker's or slow cooker's high setting.")
        case .appliance(.low): String(localized: "recipeEditor.step.heat.applianceLow", defaultValue: "Pressure or slow cooker: Low",
                                      comment: "Recipe editor, a step's heat menu: a pressure cooker's or slow cooker's low setting.")
        }
    }
}

/// The recipe editor's words for a step's tags that the tag line itself never shows.
nonisolated enum RecipeStepTagEditorCopy {
    /// The menus' "no tag" choice.
    static var none: String {
        String(localized: "recipeEditor.step.tags.none", defaultValue: "None",
               comment: "Recipe editor, a step's method or heat menu: no method / no heat set.")
    }

    /// The summary row's VoiceOver name (four words, so Voice Control can say it too).
    static var rowName: String {
        String(localized: "recipeEditor.step.tags.rowName", defaultValue: "Method, time and heat",
               comment: "Recipe editor: VoiceOver name of the row that opens a step's cooking method, time and heat.")
    }

    /// The collapsed summary row's text when the step has no tags yet.
    static var addTags: String {
        String(localized: "recipeEditor.step.tags.add", defaultValue: "Add method, time and heat",
               comment: "Recipe editor: the collapsed row under a step that opens its cooking method, time and heat, when none is set yet.")
    }
}

/// A step's tags in the recipe editor (owner 2026-11-30): a one-line summary, "Bake · 50–60 min ·
/// 350°F" (or "Add method, time and heat"), that opens the method menu, the timer (``StepTimerControl``,
/// with its range) and the heat menu with the oven's degrees.
struct RecipeStepTagsEditor: View {
    @Binding var step: RecipeStep
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            summary
            if isExpanded {
                FernletDropdown("Method", selection: $step.method, options: [nil] + RecipeStepMethod.allCases.map(Optional.some)) { method in
                    Text(verbatim: method.map(RecipeStepTagText.methodName) ?? RecipeStepTagEditorCopy.none)
                }
                .accessibilityIdentifier("recipeEditor.step.method")
                StepTimerControl(durationSeconds: $step.durationSeconds, durationUpToSeconds: $step.durationUpToSeconds)
                RecipeStepHeatEditor(heat: $step.heat)
            }
        }
    }

    /// The collapsed row: the tag line (or the invitation to add one) and a chevron; a tap opens it.
    private var summary: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
        } label: {
            HStack(spacing: 8) {
                let line = RecipeStepTagText.line(for: step)
                Text(verbatim: line ?? RecipeStepTagEditorCopy.addTags)
                    .font(FernletFramedFont.rowDetailBold)
                    .foregroundStyle(line == nil ? WorldPalette.mossInk : WorldPalette.bark)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                WorldSpriteView(sprite: isExpanded ? WorldSprites.chevU : WorldSprites.chevD, scale: 2)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: RecipeStepTagEditorCopy.rowName))
        .accessibilityValue(Text(verbatim: RecipeStepTagText.spoken(for: step) ?? RecipeStepTagEditorCopy.none))
        .accessibilityAddTraits(isExpanded ? .isSelected : [])
        .accessibilityIdentifier("recipeEditor.step.tags")
    }
}

/// A step's heat in the recipe editor: the heat menu, and for the oven its degrees and °F / °C.
///
/// Degrees are typed into a local draft and written only while they are an oven temperature a recipe
/// can mean (`RecipeStepHeat/fahrenheitRange` / `RecipeStepHeat/celsiusRange`), so "35" on the way
/// to "350" never lands in the recipe. Choosing the oven starts at 350°F or 180°C by the person's units.
struct RecipeStepHeatEditor: View {
    @Binding var heat: RecipeStepHeat?
    @State private var degreesDraft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FernletDropdown("Heat", selection: choice, options: RecipeStepHeatChoice.all) { Text(verbatim: $0.title) }
                .accessibilityIdentifier("recipeEditor.step.heat")
            if heat?.isOven == true { ovenRow }
        }
        .onAppear { degreesDraft = shownDegrees.map(String.init) ?? "" }
        .onChange(of: heat) { _, _ in syncDraft() }
    }

    /// The degrees field and the °F / °C menu.
    private var ovenRow: some View {
        HStack(spacing: 10) {
            TextField("Degrees", text: $degreesDraft, prompt: .fieldPrompt("Degrees"))
                .keyboardType(.numberPad)
                .textContentType(.none)
                .sheetTextInput()
                .frame(maxWidth: 110)
                .accessibilityIdentifier("recipeEditor.step.ovenDegrees")
                .onChange(of: degreesDraft) { _, typed in writeDegrees(typed) }
            FernletDropdown("Oven units", selection: celsiusChoice, options: [false, true], showsLabel: false) { celsius in
                Text(verbatim: celsius ? "°C" : "°F")
            }
            .accessibilityIdentifier("recipeEditor.step.ovenUnits")
            Spacer(minLength: 0)
        }
    }

    /// True when the oven's degrees are held in °C (the shown ones, ``RecipeStepTagText/ovenDegrees(_:usesFahrenheit:)``).
    private var showsCelsius: Bool {
        guard let heat else { return !prefersFahrenheit }
        return RecipeStepTagText.ovenDegrees(heat, usesFahrenheit: prefersFahrenheit)?.isFahrenheit == false
    }

    /// The oven degrees shown, in ``showsCelsius``'s unit.
    private var shownDegrees: Int? {
        guard let heat else { return nil }
        return RecipeStepTagText.ovenDegrees(heat, usesFahrenheit: prefersFahrenheit)?.value
    }

    /// The person's units.
    private var prefersFahrenheit: Bool {
        RecipeStepTagText.usesFahrenheit(Locale.current.measurementSystem)
    }

    /// The heat menu's selection over ``heat``.
    private var choice: Binding<RecipeStepHeatChoice> {
        Binding(get: { RecipeStepHeatChoice(heat) }, set: { select($0) })
    }

    /// The °F / °C menu's selection: changing it converts the degrees.
    private var celsiusChoice: Binding<Bool> {
        Binding(get: { showsCelsius }, set: { setUnit(celsius: $0) })
    }

    /// Applies a heat menu choice; the oven keeps its degrees when it already was the oven.
    private func select(_ newChoice: RecipeStepHeatChoice) {
        guard newChoice != RecipeStepHeatChoice(heat) else { return }
        switch newChoice {
        case .none: heat = nil
        case .hob(let hob): heat = RecipeStepHeat(hob: hob)
        case .appliance(let setting): heat = RecipeStepHeat(appliance: setting)
        case .oven: heat = prefersFahrenheit ? RecipeStepHeat(fahrenheit: 350) : RecipeStepHeat(celsius: 180)
        }
        degreesDraft = shownDegrees.map(String.init) ?? ""
    }

    /// Writes typed degrees in the shown unit when they are an oven temperature, dropping the other unit.
    private func writeDegrees(_ typed: String) {
        guard heat?.isOven == true, let value = Int(typed.trimmingCharacters(in: .whitespaces)) else { return }
        let celsius = showsCelsius
        let range = celsius ? RecipeStepHeat.celsiusRange : RecipeStepHeat.fahrenheitRange
        guard range.contains(value), value != shownDegrees else { return }
        heat = celsius ? RecipeStepHeat(celsius: value) : RecipeStepHeat(fahrenheit: value)
    }

    /// Switches the oven to °C or °F: the recipe's own figure in that unit when it wrote both, else
    /// the degrees converted to the nearest 5 (as ovens are marked) and kept inside the unit's range.
    private func setUnit(celsius: Bool) {
        guard celsius != showsCelsius, let degrees = shownDegrees else { return }
        let range = celsius ? RecipeStepHeat.celsiusRange : RecipeStepHeat.fahrenheitRange
        let written = celsius ? heat?.celsius : heat?.fahrenheit
        let converted = celsius ? Double(degrees - 32) * 5 / 9 : Double(degrees) * 9 / 5 + 32
        let value = written ?? min(max(Int((converted / 5).rounded()) * 5, range.lowerBound), range.upperBound)
        heat = celsius ? RecipeStepHeat(celsius: value) : RecipeStepHeat(fahrenheit: value)
        degreesDraft = String(value)
    }

    /// Follows a heat the reader changed under the field (the step's words were retyped).
    private func syncDraft() {
        guard let shown = shownDegrees, Int(degreesDraft) != shown else { return }
        degreesDraft = String(shown)
    }
}

/// Everything a part's card can ask the multipart draft to do, already bound to that part.
///
/// The card never edits the draft's structure itself: every structural change goes through
/// ``RecipePartsDraft``, where the caps and collapse rules live.
struct RecipePartEditorActions {
    let move: (Int) -> Void
    let remove: () -> Void
    let addIngredient: () -> Void
    let removeIngredient: (UUID) -> Void
    let scanBarcode: () -> Void
    let addStep: () -> Void
    let removeStep: (UUID) -> Void
    let moveStep: (UUID, Int) -> Void
}

/// One part's card in the multipart editor: its heading (position, name, move and remove controls),
/// its ingredient rows and their actions, and its steps.
struct RecipePartEditorCard: View {
    @Binding var part: RecipeComponentInput
    /// 0-based position in making order.
    let index: Int
    let count: Int
    let store: FernletStore
    @Binding var expandedId: UUID?
    let canAddIngredient: Bool
    let canAddStep: Bool
    /// Every step of the parts made before this one: where a later part's oven step reads an earlier
    /// part's "Preheat" from.
    var earlierPartSteps: [RecipeStep] = []
    let actions: RecipePartEditorActions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            subheading("Ingredients")
            RecipeIngredientRows(ingredients: $part.ingredients, expandedId: $expandedId, store: store,
                                 onRemove: actions.removeIngredient)
            AdaptiveStack(spacing: 8) {
                Button(action: actions.addIngredient) {
                    RecipeEditorActionLabel(title: "Add ingredient")
                }
                .disabled(!canAddIngredient)
                #if canImport(UIKit)
                Button(action: actions.scanBarcode) {
                    RecipeEditorActionLabel(title: "Scan barcode", sprite: WorldSprites.barcode)
                }
                .disabled(!canAddIngredient)
                #endif
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            subheading("Steps (optional)")
            steps
        }
        // The frame rule (ref-frames-rule): pieces inside this card draw flat.
        .environment(\.fernletInFramedSection, true)
        .padding(14)
        .background(WorldPalette.sage.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(WorldPalette.moss, lineWidth: 2))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recipeEditor.part.\(index)")
    }

    /// "PART 1 OF 2", the name field, and the move/remove controls.
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                SectionLabel(Text("Part \(index + 1) of \(count)"))
                Spacer()
                RecipeEditorGlyphButton(sprite: WorldSprites.chevU, enabled: index > 0,
                                        label: Text("Make part \(index + 1) earlier")) { actions.move(-1) }
                RecipeEditorGlyphButton(sprite: WorldSprites.chevD, enabled: index < count - 1,
                                        label: Text("Make part \(index + 1) later")) { actions.move(1) }
                RecipeEditorGlyphButton(sprite: WorldSprites.trash, enabled: true,
                                        label: Text("Remove part \(index + 1)"), action: actions.remove)
            }
            TextField("Name this part, like Dressing", text: nameBinding, prompt: .fieldPrompt("Name this part, like Dressing"))
                .submitLabel(.done)
                .sheetTextInput()
                .accessibilityLabel(Text("Name of part \(index + 1)"))
                .accessibilityIdentifier("recipeEditor.part.\(index).name")
        }
    }

    /// The part's name, capped where it is typed at ``RecipeComponentLimits/maxNameCharacters``.
    private var nameBinding: Binding<String> {
        Binding(
            get: { part.name },
            set: { part.name = String($0.prefix(RecipeComponentLimits.maxNameCharacters)) }
        )
    }

    /// This part's steps, then its "Add step" button.
    private var steps: some View {
        VStack(spacing: 8) {
            ForEach($part.steps) { $step in
                let position = part.steps.firstIndex(where: { $0.id == step.id }) ?? 0
                RecipeStepEditorCard(
                    step: $step, index: position, count: part.steps.count,
                    preceding: earlierPartSteps + part.steps.prefix(position),
                    accessibilityIdentifier: "recipeEditor.part.\(index).step.\(position)",
                    onMove: { actions.moveStep(step.id, $0) },
                    onRemove: { actions.removeStep(step.id) }
                )
            }
            Button(action: actions.addStep) {
                RecipeEditorActionLabel(title: "Add step")
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .disabled(!canAddStep)
            .accessibilityIdentifier("recipeEditor.part.\(index).addStep")
        }
    }

    private func subheading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(FernletFramedFont.rowDetailBold)
            .foregroundStyle(WorldPalette.dim)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The multipart editor: one ``RecipePartEditorCard`` per part in making order, then "Add another part".
///
/// Binds the whole ``RecipePartsDraft``, so every card's actions run the draft's rules. Removing a part
/// goes through `onRemovePart`, because only the host sheet can ask before throwing away typed rows,
/// and only it can take the rows back when one part is left.
struct RecipePartsEditor: View {
    @Binding var draft: RecipePartsDraft
    let store: FernletStore
    @Binding var expandedId: UUID?
    /// The Scan button in a part was tapped; the host opens the scanner aimed at that part.
    let onScanBarcode: (UUID) -> Void
    /// A part's remove control was tapped; the host confirms (when it holds typed rows) and removes.
    let onRemovePart: (UUID) -> Void

    var body: some View {
        VStack(spacing: 14) {
            ForEach($draft.parts) { $part in
                let position = draft.parts.firstIndex(where: { $0.id == part.id }) ?? 0
                RecipePartEditorCard(
                    part: $part, index: position, count: draft.parts.count, store: store,
                    expandedId: $expandedId, canAddIngredient: draft.canAddIngredient,
                    canAddStep: draft.canAddStep,
                    earlierPartSteps: draft.parts.prefix(position).flatMap(\.steps), actions: actions(for: part.id)
                )
            }
            Button {
                if draft.addPart() != nil { expandedId = nil }
            } label: {
                RecipeEditorActionLabel(title: "Add another part")
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .disabled(!draft.canAddPart)
            .accessibilityIdentifier("recipeEditor.addPart")
        }
    }

    /// The draft operations for one part, as closures its card can call.
    private func actions(for partID: UUID) -> RecipePartEditorActions {
        RecipePartEditorActions(
            move: { draft.movePart(partID, by: $0) },
            remove: { onRemovePart(partID) },
            addIngredient: {
                if let rowID = draft.addIngredient(to: partID) { expandedId = rowID }
            },
            removeIngredient: { rowID in
                draft.removeIngredient(rowID, from: partID)
                if expandedId == rowID { expandedId = nil }
            },
            scanBarcode: { onScanBarcode(partID) },
            addStep: { draft.addStep(to: partID) },
            removeStep: { draft.removeStep($0, from: partID) },
            moveStep: { draft.moveStep($0, in: partID, by: $1) }
        )
    }
}
