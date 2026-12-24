// RecipePartsReviewScreen.swift
// Fernlet
//
// A recipe in several pictures (owner picks 2026-11-30, build spec lane 3b): the SCREENS of the parts
// flow. ``RecipePartsReviewFlow`` is used by the share review (`SharedRecipeReviewSheet`) and by the
// Import recipe paste (`recipePartsReview(_:store:onMealsLogged:onSaved:)`):
//
// - the parts screen (``RecipePartsScreen``): one card per part with its pictures (tap to see one
//   large), its name, "3 ingredients · 2 steps", the "Its own recipe" switch, each proposed link with
//   the part it uses, "Join with the part above" and "Leave this part out"; then the pictures with no
//   recipe text, offered as the recipe's photo; then Continue;
// - the editor sequence: the ordinary recipe editor once per planned recipe, each its own sheet over
//   the parts screen, titled "Recipe 1 of 3". Closing an editor is read by
//   ``RecipePartsReviewModel``, which holds every decision; this file only draws and presents.
//
// The flow cannot be swiped away: Cancel is the way out of the parts screen. An editor's Cancel asks
// one question: its own "Discard your changes?" while nothing is saved, and the flow's "Stop here?"
// (``RecipePartsStopHereAlert``) once a recipe is, drawn over the editor, which stays open under it.
//
// A share's review may be stopped partway and opened again (owner pick 2026-12-03). The share review,
// and the list of recipes for each of its recipes, hand the flow a ``SharedRecipeResume``: each recipe
// an editor saves is written into the share's note at once (after the recipe itself is on disk);
// Continue passes over the recipes the note says were saved before, so their editors never open again
// and the flow ends as saved when none is left; the opening notice does not say "Nothing is saved
// yet." while such a recipe is in the recipe book; and "Remove what's saved" takes them out of the
// note too. Text pasted inside the app has no share: its flow takes no resume and notes nothing.

import AppServices
import FernletDomainModel
import FernletLook
import FernletUI
import ImageIO
import SwiftUI

/// What the Import recipe paste presents the parts flow for: one reading of pasted text.
struct RecipePartsReviewItem: Identifiable {
    let id = UUID()
    let parts: SharedRecipePartsSeed
}

extension View {
    /// Presents the parts flow for pasted text that read as parts. `onSaved` gets the dish's name, and
    /// whether a meal was logged on the way (its toast then speaks for the save), once every recipe is
    /// saved and the sheet has closed; stopping partway or cancelling only closes it.
    func recipePartsReview(
        _ item: Binding<RecipePartsReviewItem?>, store: FernletStore, onMealsLogged: MealLogReporter,
        onSaved: @escaping (_ name: String, _ wasLogged: Bool) -> Void
    ) -> some View {
        modifier(RecipePartsReviewPresenter(item: item, store: store, onMealsLogged: onMealsLogged, onSaved: onSaved))
    }
}

/// Implements ``SwiftUICore/View/recipePartsReview(_:store:onMealsLogged:onSaved:)``. The meals its editors
/// logged and the dish's name are handed on only after the sheet has closed, so the toast shows and the
/// host's own navigation never runs under it.
private struct RecipePartsReviewPresenter: ViewModifier {
    @Binding var item: RecipePartsReviewItem?
    let store: FernletStore
    let onMealsLogged: MealLogReporter
    let onSaved: (_ name: String, _ wasLogged: Bool) -> Void
    @State private var savedDishName: String?
    @State private var heldLogs = HeldMealLogs()

    func body(content: Content) -> some View {
        content.sheet(item: $item, onDismiss: closed) { presented in
            RecipePartsReviewFlow(
                store: store, parts: presented.parts, onMealsLogged: .holding(in: $heldLogs, store: store)
            ) { finish in
                if case .saved(let dishName) = finish { savedDishName = dishName }
                item = nil
            }
            .recipeSheetFrame(anchor: "sheet.recipePartsReview")
        }
    }

    /// Hands on what the sheet came to, once it has closed: its logs first (a recipe book that is a sheet
    /// closes on them).
    private func closed() {
        let wasLogged = heldLogs.release(to: onMealsLogged)
        guard let name = savedDishName else { return }
        savedDishName = nil
        onSaved(name, wasLogged)
    }
}

/// The parts flow: the parts screen, then one recipe editor per planned recipe. See the file header.
struct RecipePartsReviewFlow: View {
    let store: FernletStore
    let onMealsLogged: MealLogReporter
    /// Told how the flow ended; the host closes it.
    let onFinished: (RecipePartsReviewModel.Finish) -> Void
    /// A line under the screen's title saying which recipe of a share this is ("Recipe 2 of 3");
    /// nil for a share that is one dish.
    private let note: Text?
    /// Whether the parts screen may say "Nothing is saved yet."; false when an earlier recipe of the
    /// same share is already saved.
    private let nothingSavedYet: Bool
    /// What an interrupted review of the same share already saved from this dish, and where each
    /// save is noted; nil for text pasted inside the app, which has no share to open again.
    private let resume: SharedRecipeResume?
    /// Whether a recipe an interrupted review saved from this dish is still in the recipe book: the
    /// parts screen then does not say "Nothing is saved yet." either.
    @State private var isSavedBefore: Bool
    @State private var model: RecipePartsReviewModel
    @State private var editor: RecipePartsEditorStep?

    /// - Parameter store: The app's store, which the recipes are saved to.
    /// - Parameter parts: The dish read in parts, with its pictures and where it came from.
    /// - Parameter initialPhoto: The picture the parts screen opens with already chosen as the dish's
    ///   photo (``RecipePartsReviewModel/init(parts:initialPhoto:)``); nil opens with none chosen.
    /// - Parameter note: Which recipe of a share that holds several this is, drawn under the title.
    /// - Parameter nothingSavedYet: Whether nothing of the share is saved as this flow opens, which
    ///   is so for every share that is one dish (the default). The list of recipes passes false once
    ///   an earlier recipe of the share is saved, and the parts screen's opening notice then leaves
    ///   out "Nothing is saved yet."
    /// - Parameter resume: What an interrupted review of the same share already saved from this dish,
    ///   and where each save of this one is noted: the share's own resume for a share that is one
    ///   dish, or one scoped to a recipe of its list (``SharedRecipeResume/scoped(toDish:)``). Nil,
    ///   the default, notes nothing and passes over nothing.
    /// - Parameter onMealsLogged: Told of each meal an editor opened from here logs.
    /// - Parameter onFinished: The flow ended, and how.
    init(
        store: FernletStore, parts: SharedRecipePartsSeed, initialPhoto: Int? = nil, note: Text? = nil,
        nothingSavedYet: Bool = true, resume: SharedRecipeResume? = nil, onMealsLogged: MealLogReporter,
        onFinished: @escaping (RecipePartsReviewModel.Finish) -> Void
    ) {
        self.store = store
        self.onMealsLogged = onMealsLogged
        self.onFinished = onFinished
        self.note = note
        self.nothingSavedYet = nothingSavedYet
        self.resume = resume
        _isSavedBefore = State(initialValue: Self.holdsSavedBefore(resume, in: store))
        _model = State(initialValue: RecipePartsReviewModel(parts: parts, initialPhoto: initialPhoto))
    }

    var body: some View {
        NavigationStack {
            page
                .background(WorldPalette.paper)
                .keyboardDoneToolbar()
                .fernletSheetToolbar(
                    title: Text(title), subtitle: note, onCancel: model.stage == .parts ? { cancel() } : nil)
        }
        // Never swiped away by accident: Cancel leaves the parts screen, and an editor asks first.
        .interactiveDismissDisabled()
        .accessibilityAction(.escape) { cancel() }
        .sheet(item: $editor, onDismiss: editorClosed) { step in editorSheet(step) }
        // Only when an editor closed some other way than its Cancel; the question is otherwise
        // asked over the editor (`editorSheet`).
        .modifier(stopHereAlert(overEditor: false))
    }

    private var title: LocalizedStringKey { model.isSinglePart ? "Recipe photo" : "Recipe parts" }

    /// The parts screen, or, once a recipe is saved, a line saying how far the saving has got (seen
    /// between two editors and behind the question about what is saved).
    @ViewBuilder private var page: some View {
        if model.savedCount > 0 {
            VStack(spacing: 14) {
                FernletLoadingMark(size: .large)
                Text("Saved \(model.savedCount) of \(model.savingCount) recipes.")
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("recipeParts.saving")
        } else {
            RecipePartsScreen(
                model: $model, nothingSavedYet: nothingSavedYet && !isSavedBefore, onContinue: continueTapped)
        }
    }

    /// One planned recipe's editor, in its own sheet. Its rows bound to recipes saved a moment ago
    /// need those recipes' foods, and a recipe food no saved recipe uses yet is dropped whenever
    /// recipe foods are brought up to date (the editor before this one going away, a recipe made from
    /// inside this one). They are made again as this editor appears and whenever one goes missing,
    /// or the row could not be saved.
    private func editorSheet(_ step: RecipePartsEditorStep) -> some View {
        RecipeSheet(
            store: store, pasted: step.seed,
            sequenceNote: step.showsPosition ? Text("Recipe \(step.position) of \(step.count)") : nil,
            // Once a recipe is saved, Cancel asks the flow's one question, not the editor's too.
            onCancelRequested: step.asksBeforeStopping ? { model.editorCancelRequested() } : nil,
            onCreated: { recipe in editorSaved(recipe) },
            onMealsLogged: onMealsLogged)
            .onAppear { store.prepareLinkedRecipeFoods(for: step.seed) }
            .onChange(of: store.isMissingLinkedRecipeFoods(for: step.seed)) { _, isMissing in
                if isMissing { store.prepareLinkedRecipeFoods(for: step.seed) }
            }
            .recipeSheetFrame(anchor: "sheet.recipePartsEditor")
            .modifier(stopHereAlert(overEditor: true))
    }

    /// "Stop here?", for the editor's sheet (`overEditor`) or for this page. Exactly one of the two
    /// shows it: the editor's while an editor is open, this page's otherwise. Over the editor,
    /// "Back to the recipe" only puts the question away, so nothing typed is lost, and the other two
    /// answers close the editor, whose closing moves the flow on; with no editor open, each answer
    /// moves the flow on itself, and "Back to the recipe" presents the editor again.
    private func stopHereAlert(overEditor: Bool) -> RecipePartsStopHereAlert {
        let moveOn = { if overEditor { editor = nil } else { stageChanged() } }
        return RecipePartsStopHereAlert(
            isPresented: model.stage == .askingAboutSaved && (editor != nil) == overEditor,
            savedCount: model.savedCount, plannedCount: model.savingCount,
            onKeep: { model.keepSaved(); moveOn() },
            onRemove: { removeSaved(); moveOn() },
            onBack: { model.returnToEditor(); if !overEditor { stageChanged() } })
    }

    private func cancel() {
        model.cancel()
        stageChanged()
    }

    /// Continue on the parts screen. The recipes an interrupted review of the same share saved from
    /// this dish are passed over; with every planned recipe among them, the flow ends here as saved.
    private func continueTapped() {
        model.continueToEditors(savedBefore: resume?.savedParts ?? [], recipeBook: store.recipes)
        stageChanged()
    }

    /// The open editor saved its recipe: recorded, the dish keeps its photo, and the share's note
    /// says the recipe is saved, once the recipe itself is on disk
    /// (``SharedRecipeResume/noteSavedPart(_:)``).
    private func editorSaved(_ recipe: RecipeDefinition) {
        store.keepDishPhoto(model.recordSaved(recipe), for: recipe.id)
        guard let resume, let saved = model.notedPart(for: recipe) else { return }
        resume.noteSavedPart(saved)
    }

    /// "Remove what's saved": the recipes leave the book and the share's note, and the parts screen
    /// says again whether anything is saved.
    private func removeSaved() {
        model.removeSaved(from: store, resume: resume)
        isSavedBefore = Self.holdsSavedBefore(resume, in: store)
    }

    /// Whether the share's note names a recipe of this dish that is still in the recipe book.
    private static func holdsSavedBefore(_ resume: SharedRecipeResume?, in store: FernletStore) -> Bool {
        guard let noted = resume?.savedParts, !noted.isEmpty else { return false }
        let inBook = Set(store.recipes.map(\.id))
        return noted.contains { inBook.contains($0.recipeID) }
    }

    private func editorClosed() {
        model.editorClosed()
        stageChanged()
    }

    /// Acts on where the model now stands: presents the editor that is due, or ends the flow.
    private func stageChanged() {
        switch model.stage {
        case .editing: editor = model.editorStep(in: store)
        case .finished(let finish): onFinished(finish)
        case .parts, .askingAboutSaved: break
        }
    }
}

/// "Stop here?": the one question a cancelled editor asks once a recipe of the sequence is saved
/// (owner pick 4A). Keep what is saved, remove it, or go back to the recipe.
struct RecipePartsStopHereAlert: ViewModifier {
    let isPresented: Bool
    /// How many recipes are saved so far, and how many the plan makes.
    let savedCount: Int
    let plannedCount: Int
    let onKeep: () -> Void
    let onRemove: () -> Void
    let onBack: () -> Void

    func body(content: Content) -> some View {
        content.fernletPrompt("Stop here?", isPresented: Binding(get: { isPresented }, set: { _ in }), tone: .ask) {
            FernletPromptButton("Keep what's saved", action: onKeep)
            FernletPromptButton("Remove what's saved", role: .destructive, action: onRemove)
            FernletPromptButton("Back to the recipe", role: .cancel, action: onBack)
        } message: {
            Text("You saved \(savedCount) of \(plannedCount) recipes. Keep what's saved, or remove it?")
        }
    }
}

/// The parts screen: what it is for, one card per part, the photo offer, and Continue.
struct RecipePartsScreen: View {
    @Binding var model: RecipePartsReviewModel
    /// Whether the opening notice ends in "Nothing is saved yet."; false for a recipe of a share that
    /// holds several once an earlier one is saved (``RecipePartsReviewFlow``).
    var nothingSavedYet = true
    let onContinue: () -> Void
    @State private var enlarged: RecipePartPictureItem?

    var body: some View {
        let rows = model.partRows
        let names = Self.names(rows)
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FernletNotice(text: intro) { WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2) }
                        .accessibilityIdentifier("recipeParts.intro")
                    ForEach(rows) { row in
                        RecipePartCard(
                            row: row, names: names, pictures: model.pictures, isOnlyPart: model.isSinglePart,
                            model: $model, onEnlarge: enlarge)
                    }
                    if !model.photoCandidates.isEmpty { RecipePartsPhotoOffer(model: $model) }
                    if model.plannedCount > 1 { whatComesNext }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 20)
            }
            continueBar
        }
        .sheet(item: $enlarged) { RecipePartPictureSheet(item: $0).fernletSheet() }
    }

    /// What the screen is for, by whether the reading is one part or several. Each shape is one
    /// whole key, with and without "Nothing is saved yet."
    private var intro: Text {
        switch (model.isSinglePart, nothingSavedYet) {
        case (true, true):
            Text("Check the recipe's name, and pick its photo if you like. Nothing is saved yet.")
        case (true, false):
            Text("Check the recipe's name, and pick its photo if you like.")
        case (false, true):
            Text("This recipe came in parts. Check each part's name, which parts are recipes of their own, and what uses what. Nothing is saved yet.")
        case (false, false):
            Text("This recipe came in parts. Check each part's name, which parts are recipes of their own, and what uses what.")
        }
    }

    private var whatComesNext: some View {
        Text("Next you'll check \(model.plannedCount) recipes, one at a time. The ones another recipe uses come first.")
            .font(FernletFramedFont.note)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
            .accessibilityIdentifier("recipeParts.whatComesNext")
    }

    private var continueBar: some View {
        Button(action: onContinue) {
            Text("Continue").frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.primary))
        .disabled(!model.canContinue)
        .accessibilityIdentifier("recipeParts.continue")
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(WorldPalette.paper)
    }

    private func enlarge(_ index: Int) {
        guard model.pictures.indices.contains(index) else { return }
        enlarged = RecipePartPictureItem(id: index, data: model.pictures[index])
    }

    /// Each part's display name by its id: its own title, or "Part 2" for a part with none.
    static func names(_ rows: [RecipePartsReviewModel.PartRow]) -> [Int: String] {
        var names: [Int: String] = [:]
        for row in rows {
            names[row.id] = row.title ?? String(localized: "Part \(row.number)")
        }
        return names
    }
}

/// One part of the parts screen: its pictures, name and counts, the "Its own recipe" switch, its
/// proposed links, and "Join with the part above" / "Leave this part out". A part left out stays
/// listed, with "Put back".
struct RecipePartCard: View {
    let row: RecipePartsReviewModel.PartRow
    /// Every part's display name by id.
    let names: [Int: String]
    let pictures: [Data]
    /// Whether this is the reading's only part: nothing to join it with or leave it out of.
    let isOnlyPart: Bool
    @Binding var model: RecipePartsReviewModel
    let onEnlarge: (Int) -> Void
    /// The name as typed. The reading holds it trimmed, so the field keeps its own text.
    @State private var titleDraft: String

    init(
        row: RecipePartsReviewModel.PartRow, names: [Int: String], pictures: [Data], isOnlyPart: Bool,
        model: Binding<RecipePartsReviewModel>, onEnlarge: @escaping (Int) -> Void
    ) {
        self.row = row
        self.names = names
        self.pictures = pictures
        self.isOnlyPart = isOnlyPart
        _model = model
        self.onEnlarge = onEnlarge
        _titleDraft = State(initialValue: row.title ?? "")
    }

    private var name: String { names[row.id] ?? "" }

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Part \(row.number)")
                if row.isLeftOut { leftOut } else { kept }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: titleDraft) { _, typed in model.rename(row.id, to: typed) }
        .onChange(of: row.title) { _, title in
            // Joining can hand this part the title of the part below it.
            if titleDraft.trimmingCharacters(in: .whitespacesAndNewlines) != (title ?? "") { titleDraft = title ?? "" }
        }
    }

    @ViewBuilder private var kept: some View {
        if !row.pictureIndexes.isEmpty { pictureRow }
        TextField("Part \(row.number) name", text: $titleDraft, prompt: .fieldPrompt("Name"))
            .submitLabel(.done)
            .sheetTextInput()
            .accessibilityIdentifier("recipeParts.name.\(row.id)")
        counts
            .font(FernletFramedFont.body)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
        if row.canBeOwnRecipe { ownRecipeSwitch }
        ForEach(row.links) { link in
            RecipePartLinkRow(link: link, names: names) { model.pointLink(line: link.id, at: $0) }
        }
        if !isOnlyPart { actions }
    }

    /// "3 ingredients · 2 steps", or the one count there is: a part with no steps says nothing of
    /// steps. Each shape is one whole key.
    private var counts: Text {
        switch row.counts {
        case .both:
            Text("^[\(row.ingredientCount) ingredient](inflect: true) · ^[\(row.stepCount) step](inflect: true)")
        case .ingredients:
            Text("^[\(row.ingredientCount) ingredient](inflect: true)")
        case .steps:
            Text("^[\(row.stepCount) step](inflect: true)")
        }
    }

    /// The part's pictures, each a button that shows it large.
    private var pictureRow: some View {
        FlowLayout(spacing: 8) {
            ForEach(row.pictureIndexes, id: \.self) { index in
                Button { onEnlarge(index) } label: {
                    RecipePartThumbnail(data: pictures[index], side: 64)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Picture \(index + 1)"))
                .accessibilityHint(Text("Shows it larger."))
                .accessibilityIdentifier("recipeParts.picture.\(index)")
            }
        }
    }

    private var ownRecipeSwitch: some View {
        Toggle(isOn: Binding(get: { row.isOwnRecipe }, set: { model.setOwnRecipe($0, part: row.id) })) {
            Text("Its own recipe")
                .font(FernletFramedFont.rowTitle)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
                // VoiceOver hears which part the switch is for; Voice Control keeps the words drawn.
                .accessibilityLabel(Text("Its own recipe, \(name)"))
        }
        .accessibilityInputLabels([Text("Its own recipe")])
        .accessibilityIdentifier("recipeParts.ownRecipe.\(row.id)")
    }

    private var actions: some View {
        AdaptiveStack(spacing: 8) {
            if row.canJoinWithPartAbove {
                Button { model.joinWithPartAbove(row.id) } label: {
                    Text("Join with the part above").frame(maxWidth: .infinity)
                }
                .accessibilityLabel(Text("Join with the part above, \(name)"))
                .accessibilityInputLabels([Text("Join with the part above")])
                .accessibilityIdentifier("recipeParts.join.\(row.id)")
            }
            Button { model.setLeftOut(true, part: row.id) } label: {
                Text("Leave this part out").frame(maxWidth: .infinity)
            }
            .accessibilityLabel(Text("Leave this part out, \(name)"))
            .accessibilityInputLabels([Text("Leave this part out")])
            .accessibilityIdentifier("recipeParts.leaveOut.\(row.id)")
        }
        .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
    }

    /// A part left out: its name, that it is left out, and the way back.
    private var leftOut: some View {
        AdaptiveStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                if let title = row.title {
                    Text(verbatim: title)
                        .font(FernletFramedFont.rowTitle)
                        .fernletWrappingText()
                }
                Text("Left out").font(FernletFramedFont.note)
            }
            .foregroundStyle(WorldPalette.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button { model.setLeftOut(false, part: row.id) } label: {
                Text("Put back")
            }
            .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
            .accessibilityLabel(Text("Put back, \(name)"))
            .accessibilityInputLabels([Text("Put back")])
            .accessibilityIdentifier("recipeParts.putBack.\(row.id)")
        }
    }
}

/// One proposed link on a part's card: the line as written, the part it uses (changeable to another
/// part or "Not linked"), and a note when Fernlet was unsure of the match.
struct RecipePartLinkRow: View {
    let link: RecipePartsReviewModel.LinkRow
    /// Every part's display name by id.
    let names: [Int: String]
    /// Points the line at a part, or at none.
    let onPoint: (Int?) -> Void

    var body: some View {
        let options: [Int?] = link.choices.map(Optional.some) + [nil]
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: link.text)
                .font(FernletFramedFont.rowTitle)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
            FernletDropdown(
                "Uses", selection: Binding(get: { link.chosenPartID }, set: onPoint), options: options
            ) { partID in
                partID.flatMap { names[$0] }.map { Text(verbatim: $0) } ?? Text("Not linked")
            }
            .accessibilityIdentifier("recipeParts.link.\(link.id)")
            if link.needsCheck { checkNote }
        }
        .padding(.top, 2)
    }

    private var checkNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 1)
                .accessibilityHidden(true)
            Text("Check this link. I wasn't sure they're the same thing.")
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recipeParts.linkCheck.\(link.id)")
    }
}

/// The pictures with no recipe text, offered as the recipe's photo (owner pick 6A): one or none.
struct RecipePartsPhotoOffer: View {
    @Binding var model: RecipePartsReviewModel

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel("Use as the recipe's photo")
                Text("These pictures had no recipe text. Pick one, or none.")
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
                FlowLayout(spacing: 10) {
                    ForEach(model.photoCandidates, id: \.self) { index in tile(index) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// One candidate: tap to pick it, tap again to pick none. Named by the words under it.
    private func tile(_ index: Int) -> some View {
        let isChosen = model.photoIndex == index
        return Button { model.choosePhoto(index) } label: {
            VStack(spacing: 6) {
                RecipePartThumbnail(data: model.pictures[index], side: 96)
                    .overlay(alignment: .topTrailing) {
                        if isChosen { ShoppingCheckbox(isOn: true).padding(4) }
                    }
                    .accessibilityHidden(true)
                Text("Picture \(index + 1)")
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.bark)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityHint(Text("Uses it as the recipe's photo."))
        .accessibilityIdentifier("recipeParts.photo.\(index)")
    }
}

/// One of the flow's pictures shown large.
struct RecipePartPictureItem: Identifiable {
    /// Its index among the flow's pictures.
    let id: Int
    let data: Data

    /// The picture's number as the person counts them, from 1.
    var number: Int { id + 1 }
}

/// A picture of the reading as a small square, decoded off the main actor at thumbnail size.
struct RecipePartThumbnail: View {
    let data: Data
    let side: CGFloat
    @State private var image: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        ZStack {
            WorldPalette.paperShade
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .accessibilityIgnoresInvertColors()
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .contentShape(Rectangle())
        .task { image = await RecipePartPicture.image(from: data, maxPixelSize: RecipePartPicture.thumbnailPixelSize) }
    }
}

/// A picture of the reading shown large, with Done.
struct RecipePartPictureSheet: View {
    let item: RecipePartPictureItem
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .accessibilityIgnoresInvertColors()
                            .accessibilityLabel(Text("Picture \(item.number)"))
                    } else {
                        FernletLoadingMark(size: .large, label: Text(verbatim: FernletUICopy.loading)).frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding(18)
            }
            .background(WorldPalette.paper)
            .fernletSheetToolbar(title: Text("Picture \(item.number)"), onDone: { dismiss() })
        }
        .task { image = await RecipePartPicture.image(from: item.data, maxPixelSize: RecipePartPicture.largePixelSize) }
    }
}

/// Decodes one of the flow's pictures at a bounded size (ImageIO's thumbnail path, upright), so a
/// large original is never drawn whole.
nonisolated enum RecipePartPicture {
    /// The longest side a thumbnail is decoded at.
    static let thumbnailPixelSize = 320
    /// The longest side the large view is decoded at: enough to read a screenshot's text.
    static let largePixelSize = 2_048

    /// The picture no larger than `maxPixelSize` on its longest side, or nil when the bytes are not
    /// an image. Runs off the main actor.
    static func image(from data: Data, maxPixelSize: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { decode(data, maxPixelSize: maxPixelSize) }.value
    }

    /// The synchronous half of ``image(from:maxPixelSize:)``.
    static func decode(_ data: Data, maxPixelSize: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(maxPixelSize, 1)
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
