// SharedRecipeReviewSheet.swift
// Fernlet
//
// Share a recipe into Fernlet (owner picks 2026-11-30): the sheet the app opens for something shared
// from the share sheet. It reads the share (``SharedRecipeReader``) and becomes the recipe editor,
// pre-filled and unsaved, exactly as pasted recipe text opens it. When the share could not be read
// into a recipe it says why and offers two ways on: paste the caption or recipe text, or pick a
// screenshot, both read on the phone.
//
// Closing the sheet ends the review: the root removes the share from the inbox whether the recipe was
// saved or the editor was cancelled, so a share is never asked about twice.

import AIProviders
import AppServices
import FernletDomainModel
import FernletUI
import PhotosUI
import SwiftUI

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
    func sharedRecipeReview(
        _ item: Binding<SharedRecipeInboxRecord?>, store: FernletStore, onMealsLogged: MealLogReporter,
        onRequest: @escaping () -> Void, onDismiss: @escaping () -> Void
    ) -> some View {
        onReceive(NotificationCenter.default.publisher(for: SharedRecipeReviewRequest.requestNotification)) { _ in
            onRequest()
        }
        .sheet(item: item, onDismiss: onDismiss) { record in
            SharedRecipeReviewSheet(
                store: store, record: record, inbox: store.sharedRecipeInbox, onMealsLogged: onMealsLogged)
                .fernletSheetChrome(anchor: "sheet.sharedRecipeReview", detents: [.large])
        }
    }
}

/// The review of one share: reading, then the pre-filled recipe editor, or the page that asks for the
/// caption when there was nothing to read.
struct SharedRecipeReviewSheet: View {
    let store: FernletStore
    let record: SharedRecipeInboxRecord
    let inbox: SharedRecipeInbox
    let onMealsLogged: MealLogReporter

    /// Where the review is.
    private enum Phase {
        /// The share is being read.
        case reading
        /// The editor is open on what was read.
        case editor(PastedRecipeSeed)
        /// Nothing could be read into a recipe; the source is kept for a pasted caption.
        case gap(SharedRecipeGap, SharedRecipeSource)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.reading
    @State private var didStartReading = false
    @State private var pastedText = ""
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var isReadingAgain = false

    var body: some View {
        Group {
            switch phase {
            case .reading:
                readingPage
            case .editor(let seed):
                RecipeSheet(
                    store: store, pasted: seed,
                    onCreated: { recipe in keepPicture(of: recipe, from: seed.shared) },
                    onMealsLogged: onMealsLogged)
            case .gap(let gap, let source):
                gapPage(gap, source: source)
            }
        }
        .task { await readShare() }
        .onChange(of: pickedPhoto) { _, item in
            guard let item else { return }
            readPicked(item)
        }
    }

    // MARK: - Reading

    private var readingPage: some View {
        NavigationStack {
            VStack(spacing: 14) {
                ProgressView()
                Text("Reading the recipe…")
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(24)
            .background(WorldPalette.paper)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sharedRecipe.reading")
            .fernletSheetToolbar(title: "Shared recipe", onCancel: { dismiss() })
        }
    }

    /// Reads the share once and moves to the editor or the gap page.
    private func readShare() async {
        guard !didStartReading else { return }
        didStartReading = true
        let photos = inbox.photos(for: record)
        show(await store.sharedRecipeReader().read(record, photos: photos))
    }

    private func show(_ reading: SharedRecipeReading) {
        switch reading {
        case .recipe(let seed): phase = .editor(seed)
        case .parts(let parts):
            // INTERIM (build spec lane 3a, 2026-11-30): a recipe read as several parts opens the one
            // editor on every part merged into a single flat recipe, nothing linked and no picture
            // offered as its photo. Lane 3b replaces this case with the parts screen and one editor
            // per linked recipe (`LinkedRecipeSave`, `FernletStore.recipeSeed(for:in:)`).
            if let seed = store.flatRecipeSeed(for: parts) {
                phase = .editor(seed)
            } else {
                phase = .gap(.noIngredients, parts.source ?? SharedRecipeSource())
            }
        case .gap(let gap, let source): phase = .gap(gap, source)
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
                        WorldSpriteView(sprite: WorldSprites.pen, scale: 2)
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
            .fernletSheetToolbar(title: "Shared recipe", onCancel: { dismiss() })
        }
    }

    private func gapButtons(source: SharedRecipeSource) -> some View {
        AdaptiveStack(spacing: 10) {
            PhotosPicker(selection: $pickedPhoto, matching: .images) {
                Text("Pick a screenshot").frame(maxWidth: .infinity)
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
        if case .gap(_, let source) = phase { return source }
        return SharedRecipeSource()
    }

    private func readPasted(source: SharedRecipeSource) {
        guard !isReadingAgain else { return }
        isReadingAgain = true
        let text = pastedText
        Task {
            show(await store.sharedRecipeReader().read(text: text, source: source))
            isReadingAgain = false
        }
    }

    private func readPicked(_ item: PhotosPickerItem) {
        guard !isReadingAgain else { return }
        isReadingAgain = true
        let source = gapSource
        Task {
            defer {
                isReadingAgain = false
                pickedPhoto = nil
            }
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                phase = .gap(.noTextInPhoto, source)
                return
            }
            show(await store.sharedRecipeReader().read(photos: [data], source: source))
        }
    }

    /// What the gap page says, by why the share could not be read.
    static func message(for gap: SharedRecipeGap) -> Text {
        switch gap {
        case .videoLink:
            Text("This share had only a link, and Fernlet doesn't open TikTok or Instagram pages itself. Paste the video's caption here, or pick a screenshot of it, and I'll read the recipe from that.")
        case .pageUnreadable:
            Text("I couldn't open that page. Paste the recipe's text here, or pick a screenshot of it.")
        case .noRecipeOnPage:
            Text("I couldn't find a recipe's ingredients on that page. Paste the recipe's text here, or pick a screenshot of it.")
        case .noTextInPhoto:
            Text("I couldn't read any text in that photo. Try a sharper one, or paste the recipe's text here.")
        case .noIngredients:
            Text("I couldn't find any ingredients in that. Put each ingredient on its own line, starting with its amount, like “2 cups flour”.")
        }
    }
}
