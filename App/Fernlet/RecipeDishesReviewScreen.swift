// RecipeDishesReviewScreen.swift
// Fernlet
//
// Several recipes in one share (owner picks 2026-12-02): the SCREENS of the list of recipes.
// ``RecipeDishesReviewFlow`` is what the share review (`SharedRecipeReviewSheet`) shows for a share
// whose pictures hold two to five separate recipes:
//
// - one question first, only when the pictures themselves did not say (``RecipeDishesQuestion``):
//   "one dish, or separate recipes?";
// - the list (``RecipeDishesListScreen``): one row per recipe with its picture, its name, "Serves 4 ·
//   3 ingredients · 2 steps" and a tick to keep it; a note when the pictures hold more recipes than
//   the list shows; "These are parts of one dish"; then Continue;
// - each ticked recipe's own check, one at a time: the parts flow (`RecipePartsReviewFlow`) in place
//   of the list, opened with the recipe's proposed photo already chosen, or the recipe editor alone
//   in its own sheet over the list for a recipe in one part with no picture to offer.
//
// ``RecipeDishesReviewModel`` holds every decision; this file only draws and presents. The flow
// cannot be swiped away: Cancel is the way out, and every recipe saved by then stays saved.
//
// A share's review may be stopped partway and opened again (owner pick 2026-12-03). The share review
// hands the flow a ``SharedRecipeResume``: the list opens with the recipes saved before already
// marked, each recipe is written into the share's note the moment it is recorded saved or partly
// saved (after the recipe itself is on disk), and each recipe's parts flow gets the resume scoped to
// that recipe, so its own recipes are noted and passed over the same way. Text pasted inside the app
// has no share: its flow takes no resume and notes nothing.

import AIProviders
import AppServices
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// What the list of recipes presents the recipe editor alone for: one recipe's check and the seed
/// its editor opens with.
struct RecipeDishEditorItem: Identifiable {
    /// The check this editor is (which recipe, and "Recipe 2 of 3").
    let check: RecipeDishCheck
    /// What the editor opens with.
    let seed: PastedRecipeSeed

    /// The check's id: fresh for every opening.
    var id: UUID { check.id }
}

/// The list's words that share their English with another screen's and need Spanish of their own.
nonisolated enum RecipeDishesCopy {
    /// A saved recipe's tag on the list.
    static var saved: String {
        String(localized: "recipeDishes.row.saved", defaultValue: "Saved",
               comment: "The list of recipes found in one share: the tag on a recipe that is already saved (one recipe).")
    }

    /// The tag on a recipe whose check was stopped partway: some of its own recipes are saved, the
    /// dish itself is not.
    static var partlySaved: String {
        String(localized: "recipeDishes.row.partlySaved", defaultValue: "Partly saved",
               comment: "The list of recipes found in one share: the tag on a recipe (one recipe) of which only some sub-recipes were saved before the person stopped.")
    }

    /// The VoiceOver name of a recipe's tick: "Keep" and the recipe's name. ("Keep 500", a set's
    /// weight, is another screen's.)
    static func keep(_ name: String) -> String {
        String(localized: "recipeDishes.row.keep", defaultValue: "Keep \(name)",
               comment: "The list of recipes found in one share: VoiceOver name of the tick that keeps a recipe. Argument: the recipe's name.")
    }
}

/// What Import recipe presents the list for: one reading of pasted text.
struct RecipeDishesReviewItem: Identifiable {
    let id = UUID()
    /// The recipes read from the text.
    let seed: SharedRecipeDishesSeed
}

extension View {
    /// Presents the list of recipes for pasted text that held several. `onSaved` gets the last saved
    /// recipe's name once the sheet has closed, if any was saved, and whether a meal was logged on the
    /// way (its toast then speaks for the save); `onReadAsOneDish` is told, also
    /// after the sheet has closed, that the person said the text is one recipe.
    func recipeDishesReview(
        _ item: Binding<RecipeDishesReviewItem?>, store: FernletStore, onMealsLogged: MealLogReporter,
        onReadAsOneDish: @escaping () -> Void, onSaved: @escaping (_ name: String, _ wasLogged: Bool) -> Void
    ) -> some View {
        modifier(RecipeDishesReviewPresenter(
            item: item, store: store, onMealsLogged: onMealsLogged, onReadAsOneDish: onReadAsOneDish, onSaved: onSaved))
    }
}

/// Implements ``SwiftUICore/View/recipeDishesReview(_:store:onMealsLogged:onReadAsOneDish:onSaved:)``.
/// What comes next, and the toast for the meals its editors logged, runs only after the sheet has
/// closed, so neither runs under it.
private struct RecipeDishesReviewPresenter: ViewModifier {
    @Binding var item: RecipeDishesReviewItem?
    let store: FernletStore
    let onMealsLogged: MealLogReporter
    let onReadAsOneDish: () -> Void
    let onSaved: (_ name: String, _ wasLogged: Bool) -> Void
    @State private var savedName: String?
    @State private var readsAsOne = false
    @State private var heldLogs = HeldMealLogs()

    func body(content: Content) -> some View {
        content.sheet(item: $item, onDismiss: closed) { presented in
            RecipeDishesReviewFlow(
                store: store, seed: presented.seed, onMealsLogged: .holding(in: $heldLogs, store: store),
                onReadAsOneDish: {
                    readsAsOne = true
                    item = nil
                },
                onRecipeSaved: { savedName = $0 },
                onFinished: { _ in item = nil })
            .recipeSheetFrame(anchor: "sheet.recipeDishesReview")
        }
    }

    /// Hands on what the sheet came to, once it has closed: its logs first (a recipe book that is a sheet
    /// closes on them).
    private func closed() {
        let wasLogged = heldLogs.release(to: onMealsLogged)
        let (name, again) = (savedName, readsAsOne)
        (savedName, readsAsOne) = (nil, false)
        if again {
            onReadAsOneDish()
        } else if let name {
            onSaved(name, wasLogged)
        }
    }
}

/// The review of a share that holds several recipes: the question when unsure, the list, then each
/// ticked recipe's own check. See the file header.
struct RecipeDishesReviewFlow: View {
    /// The store the recipes are saved to.
    let store: FernletStore
    /// Reports a meal logged from inside an editor to the presenter, which holds it until the sheet closes.
    let onMealsLogged: MealLogReporter
    /// Told that the person said the pictures are ONE dish; the host reads them again as one.
    let onReadAsOneDish: () -> Void
    /// Told each recipe's name as it is saved.
    let onRecipeSaved: (String) -> Void
    /// Told how the review of the recipes ended; the host closes it.
    let onFinished: (RecipeDishesReviewModel.Finish) -> Void
    /// What an interrupted review of the same share already saved, and where each save is noted; nil
    /// for text pasted inside the app, which has no share to open again.
    let resume: SharedRecipeResume?
    /// The flow's decisions.
    @State private var model: RecipeDishesReviewModel
    /// The recipe whose parts flow stands in place of the list; nil while the list shows.
    @State private var check: RecipeDishCheck?
    /// The recipe whose editor is open in its own sheet over the list; nil when none is.
    @State private var editor: RecipeDishEditorItem?

    /// - Parameter store: The app's store, which the recipes are saved to.
    /// - Parameter seed: The recipes read from the share, before anything is saved in this review.
    /// - Parameter resume: What an interrupted review of the same share already saved, and where each
    ///   save of this one is noted. The list opens with those recipes marked saved. Nil, the default,
    ///   notes nothing and opens with nothing saved.
    /// - Parameter onMealsLogged: Told of each meal an editor opened from here logs.
    /// - Parameter onReadAsOneDish: The person said the pictures are one dish; the share is read again as one.
    /// - Parameter onRecipeSaved: Told a name for each recipe saved; the default does nothing.
    /// - Parameter onFinished: The review ended, and how.
    init(
        store: FernletStore, seed: SharedRecipeDishesSeed, resume: SharedRecipeResume? = nil,
        onMealsLogged: MealLogReporter,
        onReadAsOneDish: @escaping () -> Void, onRecipeSaved: @escaping (String) -> Void = { _ in },
        onFinished: @escaping (RecipeDishesReviewModel.Finish) -> Void
    ) {
        self.store = store
        self.onMealsLogged = onMealsLogged
        self.onReadAsOneDish = onReadAsOneDish
        self.onRecipeSaved = onRecipeSaved
        self.onFinished = onFinished
        self.resume = resume
        _model = State(initialValue: RecipeDishesReviewModel(
            seed: seed, savedBefore: resume?.note() ?? SharedRecipeReviewNote()))
    }

    var body: some View {
        Group {
            if let check {
                RecipePartsReviewFlow(
                    store: store, parts: check.parts, initialPhoto: check.initialPhoto,
                    note: Self.positionNote(check), nothingSavedYet: check.nothingSavedYet,
                    resume: resume?.scoped(toDish: check.dishID), onMealsLogged: onMealsLogged
                ) { finish in partsFlowFinished(finish, of: check.dishID) }
                // One flow per opening: the next recipe starts with its own parts and photo.
                .id(check.id)
            } else {
                listStack
            }
        }
        .sheet(item: $editor, onDismiss: checkClosed) { item in editorSheet(item) }
    }

    /// The question or the list, under the sheet's title and Cancel.
    private var listStack: some View {
        NavigationStack {
            page
                .background(WorldPalette.paper)
                .fernletSheetToolbar(title: title, onCancel: { cancel() })
        }
        // Never swiped away by accident: closing the review removes the share from the inbox.
        .interactiveDismissDisabled()
        .accessibilityAction(.escape) { cancel() }
    }

    /// "Shared recipe" over the question; over the list, how many recipes and where they came from.
    private var title: Text {
        if model.stage == .asking { return model.isFromText && !model.isFromPost ? Text("Recipes") : Text("Shared recipe") }
        let count = model.rows.count
        if model.isFromPage { return Text("\(count) recipes on this page") }
        if model.isFromPost { return Text("\(count) recipes in this post") }
        return model.isFromText ? Text("\(count) recipes in this text") : Text("\(count) recipes in these pictures")
    }

    /// The question while it is being asked, else the list.
    @ViewBuilder private var page: some View {
        if model.stage == .asking {
            RecipeDishesQuestion(
                rows: model.rows, isFromText: model.isFromText, onSeparate: { model.answerSeparate() }, onOneDish: oneDishTapped)
        } else {
            RecipeDishesListScreen(model: $model, onContinue: continueTapped, onOneDish: oneDishTapped)
        }
    }

    /// "Recipe 2 of 3" for a check, when more than one recipe is ticked.
    static func positionNote(_ check: RecipeDishCheck) -> Text? {
        check.showsPosition ? Text("Recipe \(check.position) of \(check.count)") : nil
    }

    /// One recipe's editor alone, in its own sheet over the list. Its save is recorded at once; its
    /// closing moves the flow on.
    private func editorSheet(_ item: RecipeDishEditorItem) -> some View {
        RecipeSheet(
            store: store, pasted: item.seed, sequenceNote: Self.positionNote(item.check),
            onCreated: { recipe in editorSaved(recipe, check: item.check) },
            onMealsLogged: onMealsLogged)
            .recipeSheetFrame(anchor: "sheet.recipeDishEditor")
    }

    /// The editor alone saved its recipe: recorded, noted for a review opened again, and a page's
    /// recipe keeps its own picture.
    private func editorSaved(_ recipe: RecipeDefinition, check: RecipeDishCheck) {
        model.recordSaved()
        noteSaved(check.dishID)
        onRecipeSaved(recipe.name)
        let picture = check.parts.source?.imageURL
        Task { await store.keepSharedRecipePicture(from: picture, for: recipe.id) }
    }

    /// Cancel on the question or the list.
    private func cancel() {
        model.cancel()
        stageChanged()
    }

    /// Continue on the list.
    private func continueTapped() {
        model.continueToChecks()
        stageChanged()
    }

    /// "One dish" on the question, or "These are parts of one dish" on the list.
    private func oneDishTapped() {
        model.requestOneDish()
        stageChanged()
    }

    /// The parts flow of the recipe `dishID` ended. Saved, or stopped partway with some of its own
    /// recipes kept, the recipe is noted for a review opened again before the flow moves on.
    private func partsFlowFinished(_ finish: RecipePartsReviewModel.Finish, of dishID: SharedRecipeDish.ID) {
        if case .saved(let name) = finish { onRecipeSaved(name) }
        model.checkFinished(finish)
        noteSaved(dishID)
        stageChanged()
    }

    /// Writes the recipe `dishID` into the share's note once the model holds it as saved, wholly or
    /// partly: the recipe is written to disk first, then the note says so
    /// (``SharedRecipeResume/noteSavedDish(_:)``). Nothing happens with no share to note it for, or
    /// for a recipe that is not saved (its check was cancelled).
    private func noteSaved(_ dishID: SharedRecipeDish.ID) {
        guard let resume, let saved = model.savedNote(for: dishID) else { return }
        resume.noteSavedDish(saved)
    }

    /// A recipe's own editor sheet closed, saved or not.
    private func checkClosed() {
        model.checkClosed()
        stageChanged()
    }

    /// Acts on where the model now stands: opens the check that is due, hands the pictures back to be
    /// read as one dish, or ends the review.
    private func stageChanged() {
        switch model.stage {
        case .checking:
            openCheck()
        case .readingAsOneDish:
            onReadAsOneDish()
        case .finished(let finish):
            onFinished(finish)
        case .asking, .list:
            check = nil
        }
    }

    /// Opens the check that is due: the recipe editor alone for a recipe in one part with no picture
    /// to offer, else the recipe's parts flow in place of the list.
    private func openCheck() {
        guard let due = model.check else {
            // No recipe to check after all: back to the list.
            model.checkClosed()
            check = nil
            return
        }
        if due.opensEditorDirectly, let seed = store.flatRecipeSeed(for: due.parts) {
            check = nil
            editor = RecipeDishEditorItem(check: due, seed: seed)
        } else {
            check = due
        }
    }
}

/// Names for the list's recipes, shared by the question and the rows.
enum RecipeDishNames {
    /// Each recipe's display name by its id: its own, or "Recipe 2" for a recipe with none.
    static func names(_ rows: [RecipeDishesReviewModel.Row]) -> [Int: String] {
        var names: [Int: String] = [:]
        for row in rows {
            names[row.id] = row.name.isEmpty ? String(localized: "Recipe \(row.number)") : row.name
        }
        return names
    }

    /// The recipes' names, each in quotation marks, joined as a list: “Lemon gnocchi” and “Trout toast”.
    static func quotedList(_ rows: [RecipeDishesReviewModel.Row]) -> String {
        let names = names(rows)
        return rows.map { "“\(names[$0.id] ?? "")”" }.formatted(.list(type: .and))
    }
}

/// The one question before the list, asked when the pictures themselves did not say whether their
/// named recipes are one dish's parts or separate recipes (owner pick 4).
struct RecipeDishesQuestion: View {
    /// The recipes found, in order.
    let rows: [RecipeDishesReviewModel.Row]
    /// Whether they were read from text and not from pictures.
    let isFromText: Bool
    /// "N separate recipes": on to the list.
    let onSeparate: () -> Void
    /// "One dish": the pictures are read again as one dish.
    let onOneDish: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                FernletNotice(text: question) { WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2) }
                    .accessibilityIdentifier("recipeDishes.question")
                AdaptiveStack(spacing: 10) {
                    Button(action: onSeparate) {
                        Text("\(rows.count) separate recipes").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ActionPillButtonStyle(.secondary))
                    .accessibilityIdentifier("recipeDishes.separate")

                    Button(action: onOneDish) {
                        oneDishLabel.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ActionPillButtonStyle(.primary))
                    .accessibilityIdentifier("recipeDishes.oneDish")
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
    }

    /// "One dish", or "One recipe" for text.
    private var oneDishLabel: Text {
        isFromText ? Text("One recipe") : Text("One dish")
    }

    /// What is asked: how many named recipes were found, their names, and the two readings.
    private var question: Text {
        if isFromText {
            return Text("I found \(rows.count) named recipes in this text: \(RecipeDishNames.quotedList(rows)). Are they one dish, or separate recipes?")
        }
        return Text("I found \(rows.count) named recipes in these pictures: \(RecipeDishNames.quotedList(rows)). Are they one dish, or separate recipes?")
    }
}

/// The list of recipes: what it is for, one row per recipe, the note about recipes left out, "These
/// are parts of one dish", and Continue.
struct RecipeDishesListScreen: View {
    /// The flow's decisions; a row's tick writes to it.
    @Binding var model: RecipeDishesReviewModel
    /// Continue: checks the ticked recipes one at a time.
    let onContinue: () -> Void
    /// "These are parts of one dish".
    let onOneDish: () -> Void

    var body: some View {
        let rows = model.rows
        let names = RecipeDishNames.names(rows)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FernletNotice(text: intro) { WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2) }
                        .accessibilityIdentifier("recipeDishes.intro")
                    SectionLabel("Recipes")
                    ForEach(rows) { row in
                        RecipeDishRow(
                            row: row, name: names[row.id] ?? "",
                            picture: row.thumbnail.map { model.pictures[$0] }
                        ) { model.setTicked($0, dish: row.id) }
                    }
                    if model.leftOutCount > 0 { leftOutNote }
                    if model.offersOneDish { oneDishButton }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 20)
            }
            continueBar
        }
    }

    /// What the list is for. "Nothing is saved yet" is said only while that is true.
    private var intro: Text {
        model.isAnythingSaved
            ? Text("Choose which to keep.")
            : Text("Choose which to keep. Nothing is saved yet.")
    }

    /// The pictures hold more recipes than the list shows: how many, and how to add them.
    private var leftOutNote: some View {
        leftOutText
            .font(FernletFramedFont.note)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
            .accessibilityIdentifier("recipeDishes.leftOut")
    }

    /// The note's words, for pictures or for text.
    private var leftOutText: Text {
        let limit = RecipeDishSplitter.maxDishes.formatted()
        if model.isFromPage {
            return Text("This page holds \(model.leftOutCount) more recipes. Fernlet lists \(limit) at a time. To add the others, copy each one and paste it into Import recipe.")
        }
        if model.isFromText {
            return Text("This text holds \(model.leftOutCount) more recipes. Fernlet lists \(limit) at a time. To add the others, paste them on their own.")
        }
        return Text("These pictures hold \(model.leftOutCount) more recipes. Fernlet lists \(limit) at a time. To add the others, share their pictures on their own.")
    }

    /// "These are parts of one dish" ("This is one recipe" for text): offered until anything is saved.
    private var oneDishButton: some View {
        Button(action: onOneDish) {
            (model.isFromText ? Text("This is one recipe") : Text("These are parts of one dish"))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .accessibilityIdentifier("recipeDishes.partsOfOneDish")
    }

    /// Continue, pinned under the list as the parts screen pins its own.
    private var continueBar: some View {
        Button(action: onContinue) {
            Text("Continue").frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.primary))
        .disabled(!model.canContinue)
        .accessibilityIdentifier("recipeDishes.continue")
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(WorldPalette.paper)
    }
}

/// One recipe on the list: its picture, its name and "Serves 4 · 3 ingredients · 2 steps", and a
/// tick to keep it. The whole row is the tick's control. A saved recipe says "Saved" where the tick
/// was, one stopped partway says "Partly saved", and neither is a control.
struct RecipeDishRow: View {
    /// The recipe's facts and tick.
    let row: RecipeDishesReviewModel.Row
    /// Its display name: its own, or "Recipe 2".
    let name: String
    /// The picture drawn beside it; nil draws none.
    let picture: Data?
    /// Ticks or unticks the recipe.
    let onTick: (Bool) -> Void

    var body: some View {
        FernletCard {
            if row.isLocked { locked } else { tick }
        }
    }

    /// The row as a tick box. VoiceOver hears a switch named "Keep" and the recipe's name, then its
    /// facts, with "on" or "off"; Voice Control takes the recipe's name.
    private var tick: some View {
        let isOn = Binding(get: { row.isTicked }, set: onTick)
        return Toggle(isOn: isOn) { label }
            .toggleStyle(RecipeDishTickStyle())
            .accessibilityRepresentation {
                Toggle(isOn: isOn) {
                    Text(verbatim: RecipeDishesCopy.keep(name))
                    facts
                }
                .toggleStyle(.switch)
                .accessibilityInputLabels([Text(verbatim: name)])
                .accessibilityIdentifier("recipeDishes.keep.\(row.id)")
            }
    }

    /// The row once its recipe is saved, wholly or partly: one element whose VoiceOver value is the
    /// tag's word ("Saved", or "Partly saved"). The tag itself is hidden, so the word is said once.
    private var locked: some View {
        let status = row.isSaved ? RecipeDishesCopy.saved : RecipeDishesCopy.partlySaved
        return HStack(spacing: 12) {
            label
            Spacer(minLength: 8)
            FernletTag(text: Text(verbatim: status))
                .accessibilityHidden(true)
        }
        .frame(minHeight: RecipeDishTickStyle.rowHeight)
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(verbatim: status))
        .accessibilityIdentifier("recipeDishes.locked.\(row.id)")
    }

    /// The picture (decoration: the name beside it says which recipe this is), the name and the facts.
    private var label: some View {
        HStack(spacing: 12) {
            if let picture {
                RecipePartThumbnail(data: picture, side: 64)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: name)
                    .font(FernletFramedFont.rowTitle)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
                facts
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "Serves 4 · 3 ingredients · 2 steps"; a recipe with no steps says nothing of steps. Each shape
    /// is one whole key.
    private var facts: Text {
        row.showsSteps
            ? Text("Serves \(row.servings) · ^[\(row.ingredientCount) ingredient](inflect: true) · ^[\(row.stepCount) step](inflect: true)")
            : Text("Serves \(row.servings) · ^[\(row.ingredientCount) ingredient](inflect: true)")
    }
}

/// The list's tick rows: the row's picture, name and facts on the left and the tick box on the
/// trailing edge. The whole row is the control and is at least 44 pt tall, so the 24-pt box is never
/// the touch target, at any text size. The row that uses it gives VoiceOver a system switch in its
/// place (``RecipeDishRow``).
struct RecipeDishTickStyle: ToggleStyle {
    /// A row's least height: the touch target.
    static let rowHeight: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 8)
                ShoppingCheckbox(isOn: configuration.isOn)
            }
            .frame(minHeight: Self.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
