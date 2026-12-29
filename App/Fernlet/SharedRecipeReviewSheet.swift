// SharedRecipeReviewSheet.swift
// Fernlet
//
// Share a recipe into Fernlet (owner picks 2026-11-30): the sheet the app opens for something shared
// from the share sheet. It reads the share (``SharedRecipeReader``) and becomes the recipe editor,
// pre-filled and unsaved, exactly as pasted recipe text opens it. A share that reads as several parts
// (several pictures, or a caption with part headings) becomes the parts flow instead
// (``RecipePartsReviewFlow``): the parts screen, then one editor per recipe, each in its own sheet
// over this one. A share whose pictures hold several separate recipes becomes the list of recipes
// (``RecipeDishesReviewFlow``, owner picks 2026-12-02): tick the ones to keep, then each is checked
// in turn; "These are parts of one dish" reads the same pictures again as one dish, on the reading
// page. When the share could not be read into a recipe it says why and offers two ways on:
// paste the caption or recipe text, or pick screenshots (up to 20, in the order picked), both read on
// the phone. A link to an Instagram or TikTok post is read while this sheet shows "Reading the
// recipe…" (``RecipePostReader``, owner picks 2026-11-30); when the site refuses, or the recipe is in
// the post's comments, the same two ways on are offered. A recipe read without a name is asked for
// one before the editor opens (owner pick 10).
//
// The person's decision ends the review (2026-12-03): Cancel on any page, the editor's Save, Cancel or
// Discard, a swipe, or a flow's end. At that moment, before the sheet's closing animation, the root
// writes what was saved to disk and removes the share and its pictures from the inbox (`onEnded`), so
// a share that was decided never comes back, even when Fernlet is closed a moment later. The parts
// flow ends the review only when it is over (the dish saved, or stopped by the person), and cannot be
// swiped away, so the share stays in the inbox until its last editor is done. The list of recipes
// does the same: it ends the review after its last ticked recipe is saved, or on Cancel.
//
// A review that was never decided (Fernlet was closed with it open) keeps its share. It does not open
// by itself again: it waits behind the Food page's "shared recipes waiting" row. Opened from there, a
// share of several recipes does not offer the ones already saved (``SharedRecipeResume``).
//
// The reading stops when the review ends: its tasks are cancelled, the readers check for that between
// pictures and after each wait, and a reading that comes back cancelled is dropped. A share whose
// reading was started twice and never came back (the app crashed, hung or was closed each time) is
// not read a third time: its review opens on the page that asks for the recipe's text or a screenshot.

import AIProviders
import AppServices
import FernletDomainModel
import FernletLook
import FernletUI
import PhotosUI
import SwiftUI

/// The readings one review has under way. Kept in the sheet's state, so it lives exactly as long as
/// the sheet: ending the review stops them (``cancelAll()``), and so does the sheet going away some
/// other way than a decision (a swipe, which the root hears through its item), when this is released.
@MainActor
final class SharedRecipeReadingTasks {
    /// The share's first reading.
    var first: Task<Void, Never>?
    /// A reading started from a page of the review; a newer one takes an older one's place.
    var again: Task<Void, Never>?

    /// Stops both readings. Their results are dropped by the review.
    func cancelAll() {
        first?.cancel()
        again?.cancel()
    }

    deinit {
        first?.cancel()
        again?.cancel()
    }
}

/// Tells the root that a share is waiting. Posted when the share extension's link opens the app; the
/// root also looks in the inbox itself on launch and each time the app comes to the front, so a share
/// is found even when that link never arrives.
nonisolated enum SharedRecipeReviewRequest {
    static let requestNotification = Notification.Name("fernlet.sharedRecipe.reviewRequest")

    /// Whether `url` is the share extension's link. Posts ``requestNotification`` when it is. The link's
    /// record id is not kept: the inbox is the one source of what is waiting.
    static func request(from url: URL) -> Bool {
        guard SharedRecipeLink.recordID(from: url) != nil else { return false }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: requestNotification, object: nil)
        }
        return true
    }
}

extension View {
    /// The root's share review: opens ``SharedRecipeReviewSheet`` for `item`, and asks the root to look
    /// in the inbox (`onRequest`) when the share extension's link arrives.
    ///
    /// - Parameter item: The share under review; nil when none is, and set back to nil as the sheet closes.
    /// - Parameter store: The app's store, which the recipes are saved to.
    /// - Parameter onMealsLogged: Told, once the sheet has closed, of the meals its editors logged.
    /// - Parameter onRequest: The share extension's link arrived: look in the inbox.
    /// - Parameter onEnded: The review of the share with this id ended at the person's decision; the
    ///   root removes the share now. May be told more than once for one share.
    /// - Parameter onDismiss: The sheet has closed (after its animation).
    func sharedRecipeReview(
        _ item: Binding<SharedRecipeInboxRecord?>, store: FernletStore, onMealsLogged: MealLogReporter,
        onRequest: @escaping () -> Void, onEnded: @escaping (UUID) -> Void, onDismiss: @escaping () -> Void
    ) -> some View {
        onReceive(NotificationCenter.default.publisher(for: SharedRecipeReviewRequest.requestNotification)) { _ in
            onRequest()
        }
        .modifier(SharedRecipeReviewPresenter(
            item: item, store: store, onMealsLogged: onMealsLogged, onEnded: onEnded, onDismiss: onDismiss))
    }
}

/// Presents ``SharedRecipeReviewSheet`` for the root, and holds the meals its editors log until the sheet
/// has closed (``HeldMealLogs``): a share of several recipes opens one editor after another.
private struct SharedRecipeReviewPresenter: ViewModifier {
    @Binding var item: SharedRecipeInboxRecord?
    let store: FernletStore
    let onMealsLogged: MealLogReporter
    let onEnded: (UUID) -> Void
    let onDismiss: () -> Void
    @State private var heldLogs = HeldMealLogs()

    func body(content: Content) -> some View {
        content.sheet(item: $item, onDismiss: closed) { record in
            SharedRecipeReviewSheet(
                store: store, record: record, inbox: store.sharedRecipeInbox,
                onMealsLogged: .holding(in: $heldLogs, store: store), onEnded: { onEnded(record.id) })
                .fernletSheetChrome(anchor: "sheet.sharedRecipeReview", detents: [.large])
        }
    }

    private func closed() {
        heldLogs.release(to: onMealsLogged)
        onDismiss()
    }
}

/// The review of one share: reading, then the pre-filled recipe editor, the parts flow for a share
/// read as several parts, the list of recipes for a share that holds several, or the page that asks
/// for the caption when there was nothing to read.
struct SharedRecipeReviewSheet: View {
    let store: FernletStore
    let record: SharedRecipeInboxRecord
    let inbox: SharedRecipeInbox
    let onMealsLogged: MealLogReporter
    /// The review ended at the person's decision: the root removes the share now, before the sheet has
    /// finished closing. Told once per decision; telling it again changes nothing.
    let onEnded: () -> Void

    /// Where the review is.
    private enum Phase {
        /// The share is being read.
        case reading
        /// A recipe was read but no name for it: the page that asks for one before the editor opens.
        case naming(PastedRecipeSeed)
        /// The editor is open on what was read.
        case editor(PastedRecipeSeed)
        /// The share read as parts: the parts screen, then one editor per recipe.
        case parts(SharedRecipePartsSeed)
        /// The share's pictures hold several separate recipes: the list of them, then each one's check.
        case dishes(SharedRecipeDishesSeed)
        /// Nothing could be read into a recipe; the source is kept for a pasted caption.
        case gap(SharedRecipeGap, SharedRecipeSource)
        /// The recipe is in another language and this iPhone can't translate it: the page that asks for
        /// the translated caption (the owner's words, 2026-12-02), or opens it as it was read.
        case untranslated(SharedRecipeReading)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.reading
    @State private var didStartReading = false
    @State private var pastedText = ""
    /// The screenshots picked on the gap page, in the order picked.
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var isReadingAgain = false
    @State private var typedName = ""
    /// How far a reading of several pictures has got; nil for every other reading.
    @State private var progress: SharedRecipeReadProgress?
    /// The readings under way, kept so the end of the review can stop them: the first one, and one
    /// started from a page of the review (pasted text, picked screenshots, "one dish"). The holder
    /// also stops them when the sheet itself goes away.
    @State private var readings = SharedRecipeReadingTasks()
    /// Whether the review has ended: nothing read after that is shown.
    @State private var hasEnded = false

    var body: some View {
        Group {
            switch phase {
            case .reading:
                readingPage
            case .naming(let seed):
                namePage(seed)
            case .editor(let seed):
                // The editor's Save ends the review here, with the recipe written to disk first. Its
                // Cancel, Discard and swipe close the sheet themselves, which clears the root's item:
                // the root ends the review at that write (`ContentView.sharedRecipeReviewBinding`).
                RecipeSheet(
                    store: store, pasted: seed,
                    onCreated: { recipe in
                        keepPicture(of: recipe, from: seed.shared)
                        reviewEnded()
                    },
                    onMealsLogged: onMealsLogged)
            case .parts(let parts):
                RecipePartsReviewFlow(
                    store: store, parts: parts, nothingSavedYet: !resume.note().isAnythingSaved, resume: resume,
                    onMealsLogged: onMealsLogged
                ) { _ in end() }
            case .dishes(let dishes):
                RecipeDishesReviewFlow(
                    store: store, seed: dishes, resume: resume, onMealsLogged: onMealsLogged,
                    onReadAsOneDish: { readAsOneDish(dishes) }, onFinished: { _ in end() })
            case .gap(let gap, let source):
                gapPage(gap, source: source)
            case .untranslated(let reading):
                untranslatedPage(reading)
            }
        }
        .task { await firstReading() }
        .onChange(of: pickedPhotos) { _, items in
            guard !items.isEmpty else { return }
            readPicked(items)
        }
    }

    // MARK: - The end of the review

    /// What an earlier, interrupted review of this share already saved, and where each new save is noted.
    private var resume: SharedRecipeResume { .inbox(inbox, id: record.id, store: store) }

    /// The person decided (Cancel on a page, or a flow's end): the review ends now and the sheet closes.
    private func end() {
        reviewEnded()
        dismiss()
    }

    /// The review ended: any reading stops, and the root removes the share at once (`onEnded`), not
    /// when the sheet has finished closing.
    private func reviewEnded() {
        hasEnded = true
        readings.cancelAll()
        onEnded()
    }

    // MARK: - Reading

    private var readingPage: some View {
        NavigationStack {
            VStack(spacing: 14) {
                FernletLoadingMark(size: .large)
                Self.readingText(progress)
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
            .background(WorldPalette.paper)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sharedRecipe.reading")
            .fernletSheetToolbar(title: "Shared recipe", onCancel: { end() })
        }
    }

    /// Starts the share's first reading, once, in a task the end of the review can stop at the
    /// person's tap. These modifiers sit on each page of the review, so this is asked again every
    /// time a page appears; only the first ask reads.
    private func firstReading() async {
        guard readings.first == nil else { return }
        let reading = Task { await readShare() }
        readings.first = reading
        await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
    }

    /// Reads the share once and moves to the editor or the gap page.
    ///
    /// The share's note counts each reading that starts and is set back when one comes back. A share
    /// whose reading never came back twice (``SharedRecipeReviewNote/readingGaveOut``) is not read
    /// again: the review opens on the page that asks for its text or a screenshot. A reading that
    /// comes back after the review ended, or cancelled, is dropped.
    private func readShare() async {
        guard !didStartReading else { return }
        didStartReading = true
        guard !inbox.reviewNote(for: record.id).readingGaveOut else {
            phase = .gap(.readingStopped, Self.source(of: record))
            return
        }
        inbox.updateReviewNote(for: record.id) { $0.unfinishedReadings += 1 }
        let photos = inbox.photos(for: record)
        let reading = await store.sharedRecipeReader().read(record, photos: photos, progress: { progress = $0 })
        guard !Task.isCancelled, !hasEnded else {
            // Stopped, not lost: it does not count against the share (nothing is written once the
            // share has left the inbox).
            inbox.updateReviewNote(for: record.id) { $0.unfinishedReadings = max($0.unfinishedReadings - 1, 0) }
            return
        }
        inbox.updateReviewNote(for: record.id) { $0.unfinishedReadings = 0 }
        show(reading)
    }

    /// The share's own source, for a review that opens without reading it: its link without tracking
    /// parameters, and its page's picture address.
    @MainActor static func source(of record: SharedRecipeInboxRecord) -> SharedRecipeSource {
        var link: URL?
        if let shared = record.url { link = SharedRecipeSource.cleaned(shared) }
        return SharedRecipeSource(
            url: link, label: nil, imageURL: record.pageImageURLString.flatMap { URL(string: $0) })
    }

    /// What the reading page says: which picture is being read when there are several.
    static func readingText(_ progress: SharedRecipeReadProgress?) -> Text {
        guard let progress, progress.count > 1 else { return Text("Reading the recipe…") }
        switch progress.stage {
        case .recognizingText:
            return Text("Reading picture \(progress.picture) of \(progress.count)")
        case .readingRecipe:
            return Text("Finding the recipe in picture \(progress.picture) of \(progress.count)")
        }
    }

    private func show(_ reading: SharedRecipeReading) {
        if case .unavailable = reading.translation {
            phase = .untranslated(reading)
        } else {
            open(reading)
        }
    }

    /// Opens what was read, whatever language it is in.
    private func open(_ reading: SharedRecipeReading) {
        switch reading {
        case .recipe(let seed): open(seed)
        case .parts(let parts): phase = .parts(parts)
        case .dishes(let dishes):
            // An earlier, interrupted review of this share was told "one dish" and saved part of it:
            // the list would offer those recipes again, so the share is read as one dish again.
            // (From inside a reading: the one that brought these recipes is over.)
            if resume.note().savedParts.contains(where: { $0.dish == nil }) {
                readAsOneDish(dishes, fromAReading: true)
            } else {
                phase = .dishes(dishes)
            }
        case .gap(let gap, let source): phase = .gap(gap, source)
        }
    }

    /// "These are parts of one dish" (or the question's "One dish"): reads the same pictures again
    /// as ONE dish, on the reading page so its progress shows, and shows what that comes to (parts,
    /// one recipe, or the page that says why nothing was read). Nothing was saved before this.
    ///
    /// - Parameter fromAReading: Whether a reading that has just come back asks for this (a share
    ///   told "one dish" in an earlier review); that reading still counts as under way, and must not
    ///   turn this one away.
    private func readAsOneDish(_ dishes: SharedRecipeDishesSeed, fromAReading: Bool = false) {
        guard fromAReading || !isReadingAgain else { return }
        isReadingAgain = true
        progress = nil
        phase = .reading
        readings.again = Task {
            defer { isReadingAgain = false }
            let reading = await store.sharedRecipeReader().readAsOneDish(dishes, progress: { progress = $0 })
            guard !Task.isCancelled, !hasEnded else { return }
            show(reading)
        }
    }

    /// Opens the editor on `seed`, or first the page that asks for the recipe's name when the reading
    /// found none (owner pick 10, 2026-11-30).
    private func open(_ seed: PastedRecipeSeed) {
        phase = Self.needsName(seed) ? .naming(seed) : .editor(seed)
    }

    /// Whether the reading worked out no name for the recipe.
    static func needsName(_ seed: PastedRecipeSeed) -> Bool {
        seed.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// `seed` named `name` (trimmed, at the editor's own length); unchanged for an empty name.
    static func named(_ seed: PastedRecipeSeed, _ name: String) -> PastedRecipeSeed {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return seed }
        var named = seed
        named.name = String(trimmed.prefix(RecipeWebImporter.maxImportedNameCharacters))
        return named
    }

    // MARK: - A recipe with no name

    private func namePage(_ seed: PastedRecipeSeed) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FernletNotice(text: Text("I read the recipe, but I couldn't find its name. What do you call it?")) {
                        WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2)
                    }
                    .accessibilityIdentifier("sharedRecipe.nameNote")
                    SheetField("Recipe name", namesControl: true) {
                        TextField("Recipe name", text: $typedName, prompt: .fieldPrompt("e.g. Lemon pasta"))
                            .sheetTextInput()
                            .submitLabel(.continue)
                            .onSubmit { phase = .editor(Self.named(seed, typedName)) }
                            .accessibilityIdentifier("sharedRecipe.nameField")
                    }
                    AdaptiveStack(spacing: 10) {
                        Button { phase = .editor(seed) } label: {
                            Text("Name it later").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ActionPillButtonStyle(.secondary))
                        .accessibilityIdentifier("sharedRecipe.nameLater")

                        Button { phase = .editor(Self.named(seed, typedName)) } label: {
                            Text("Continue").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ActionPillButtonStyle(.primary))
                        .disabled(typedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("sharedRecipe.nameContinue")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
            .background(WorldPalette.paper)
            .keyboardDoneToolbar()
            .fernletSheetToolbar(title: "Shared recipe", onCancel: { end() })
        }
    }

    /// Once the recipe is saved: its page's picture becomes its photo. Runs past the sheet's close.
    private func keepPicture(of recipe: RecipeDefinition, from source: SharedRecipeSource?) {
        let store = store
        Task { await store.keepSharedRecipePicture(from: source?.imageURL, for: recipe.id) }
    }

    // MARK: - Nothing to read yet

    private func gapPage(_ gap: SharedRecipeGap, source: SharedRecipeSource) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FernletNotice(text: Self.message(for: gap)) {
                        WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2)
                    }
                    .accessibilityIdentifier("sharedRecipe.gapNote")
                    if let host = source.displayHost {
                        Text("From \(host).")
                            .font(FernletFramedFont.note)
                            .foregroundStyle(WorldPalette.dim)
                    }
                    SectionLabel("Recipe text")
                    SheetTextEditor(text: $pastedText, placeholder: "Paste the caption or the recipe's text here", minHeight: 150)
                    gapButtons(source: source)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
            .background(WorldPalette.paper)
            .keyboardDoneToolbar()
            .fernletSheetToolbar(title: "Shared recipe", onCancel: { end() })
        }
    }

    private func gapButtons(source: SharedRecipeSource) -> some View {
        AdaptiveStack(spacing: 10) {
            PhotosPicker(
                selection: $pickedPhotos, maxSelectionCount: SharedRecipeReader.maxPictures,
                selectionBehavior: .ordered, matching: .images
            ) {
                Text("Pick screenshots").frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .disabled(isReadingAgain)
            .accessibilityIdentifier("sharedRecipe.pickScreenshot")

            Button { readPasted(source: source) } label: {
                Group {
                    if isReadingAgain { Text("Reading recipe") } else { Text("Read this text") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.primary))
            .disabled(isReadingAgain || pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("sharedRecipe.readText")
        }
    }

    /// The source a second reading keeps: the gap's own (its link), or none once the editor is open.
    private var gapSource: SharedRecipeSource {
        switch phase {
        case .gap(_, let source): source
        case .untranslated(let reading): reading.source
        default: SharedRecipeSource()
        }
    }

    // MARK: - A recipe this iPhone can't translate

    private func untranslatedPage(_ reading: SharedRecipeReading) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    FernletNotice(text: Self.untranslatedMessage(reading)) {
                        WorldPlaqueIcon(sprite: WorldSprites.pen, scale: 2)
                    }
                    .accessibilityIdentifier("sharedRecipe.untranslatedNote")
                    SectionLabel("Recipe text")
                    SheetTextEditor(text: $pastedText, placeholder: "Paste the translated caption here", minHeight: 150)
                    AdaptiveStack(spacing: 10) {
                        Button { open(reading) } label: {
                            Text("Read it as it is").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ActionPillButtonStyle(.secondary))
                        .disabled(isReadingAgain)
                        .accessibilityIdentifier("sharedRecipe.readAsIs")

                        Button { readPasted(source: reading.source) } label: {
                            Group {
                                if isReadingAgain { Text("Reading recipe") } else { Text("Read this text") }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ActionPillButtonStyle(.primary))
                        .disabled(isReadingAgain || pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("sharedRecipe.readTranslated")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
            .background(WorldPalette.paper)
            .keyboardDoneToolbar()
            .fernletSheetToolbar(title: "Shared recipe", onCancel: { end() })
        }
    }

    /// Asks for the translated caption, saying which language the recipe is in and, when Fernlet's AI
    /// is off, that this is why.
    static func untranslatedMessage(_ reading: SharedRecipeReading) -> Text {
        guard case .unavailable(let plan, let reason) = reading.translation else { return Text(verbatim: "") }
        let language = RecipeLanguageName.name(of: plan.source)
        let isPost = reading.source.url.flatMap(RecipePostLink.init) != nil
        switch (reason, isPost) {
        case (.off, true):
            return Text("This recipe is in \(language), and I don't translate while the quiet helper is off. In the post, tap See translation, copy the translated caption and paste it here.")
        case (.off, false):
            return Text("This recipe is in \(language), and I don't translate while the quiet helper is off. Copy a translated version of it and paste it here.")
        case (_, true):
            return Text("This recipe is in \(language), and I can't translate it on this iPhone. In the post, tap See translation, copy the translated caption and paste it here.")
        case (_, false):
            return Text("This recipe is in \(language), and I can't translate it on this iPhone. Copy a translated version of it and paste it here.")
        }
    }

    private func readPasted(source: SharedRecipeSource) {
        guard !isReadingAgain else { return }
        isReadingAgain = true
        let text = pastedText
        readings.again = Task {
            defer { isReadingAgain = false }
            let reading = await store.sharedRecipeReader().read(text: text, source: source)
            guard !Task.isCancelled, !hasEnded else { return }
            show(reading)
        }
    }

    /// Reads the picked screenshots in the order picked, each loaded and reduced one at a time, on
    /// the reading page so "Reading picture 3 of 9" shows. One that cannot be loaded is passed over.
    private func readPicked(_ items: [PhotosPickerItem]) {
        guard !isReadingAgain else { return }
        isReadingAgain = true
        let source = gapSource
        progress = nil
        phase = .reading
        readings.again = Task {
            defer {
                isReadingAgain = false
                pickedPhotos = []
            }
            var pictures: [Data] = []
            for item in items.prefix(SharedRecipeReader.maxPictures) {
                guard !Task.isCancelled else { return }
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let reduced = await SharedRecipePickedPicture.reduced(data) else { continue }
                pictures.append(reduced)
            }
            guard !Task.isCancelled, !hasEnded else { return }
            guard !pictures.isEmpty else {
                phase = .gap(.noTextInPhoto, source)
                return
            }
            let reading = await store.sharedRecipeReader().read(
                photos: pictures, source: source, progress: { progress = $0 })
            guard !Task.isCancelled, !hasEnded else { return }
            show(reading)
        }
    }

    /// What the gap page says, by why the share could not be read.
    static func message(for gap: SharedRecipeGap) -> Text {
        switch gap {
        case .postRefused(let site):
            Text("\(site.displayName) didn't let me read that post. Paste its caption here, or pick a screenshot of it, and I'll read the recipe from that.")
        case .postResting(let site):
            Text("\(site.displayName) turned me away a little while ago, so I'm leaving it alone for an hour. Paste the post's caption here, or pick a screenshot of it, and I'll read the recipe from that.")
        case .postLimit(let site):
            Text("I've read as many \(site.displayName) posts as I ask for in one day. Paste the post's caption here, or pick a screenshot of it, and I'll read the recipe from that.")
        case .postNoRecipe:
            Text("I read that post and couldn't find a recipe in it. If the recipe is in a comment, I can't see it: copy the comment and paste it here, or pick a screenshot of it.")
        case .pageUnreadable:
            Text("I couldn't open that page. Paste the recipe's text here, or pick a screenshot of it.")
        case .noRecipeOnPage:
            Text("I couldn't find a recipe's ingredients on that page. Paste the recipe's text here, or pick a screenshot of it.")
        case .noTextInPhoto:
            Text("I couldn't read any text in that photo. Try a sharper one, or paste the recipe's text here.")
        case .noIngredients:
            Text("I couldn't find any ingredients in that. Put each ingredient on its own line, starting with its amount, like “2 cups flour”.")
        case .readingStopped:
            Text("I tried to read this twice and couldn't finish, so I've stopped trying. Paste the recipe's text here, or pick a screenshot of it.")
        }
    }
}
