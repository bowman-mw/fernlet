import FernletLook
import FernletUI
import SwiftUI

/// A link that opened nothing: a big mark, what happened, and what to do about it.
///
/// The page for links that are switched off, in a shipping build or a decoy, says only that this Fernlet
/// can't open the link. It promises nothing and names nobody.
struct CoachLinkRefusalView: View {
    let refusal: CoachLinkRefusal
    let onClose: () -> Void
    @Environment(\.openURL) private var openURL

    /// The App Store app. Fernlet has no page of its own there yet, so this opens the store itself and not a
    /// made-up address; its page's address goes here once it has one.
    static let appStore = URL(string: "itms-apps://apps.apple.com")

    var body: some View {
        CoachLinkSheetPage(title: nil) {
            VStack(spacing: 14) {
                CoachLinkHexagon(height: 140) { mark }
                    .padding(.top, 44)
                    .padding(.bottom, 6)
                Text(verbatim: words.title)
                    .shrinksToWholeWords(words.title, font: .custom(FernletFontName.frauncesSemiBold, size: 28, relativeTo: .title), alignment: .center)
                    .foregroundStyle(WorldPalette.bark)
                    .multilineTextAlignment(.center)
                    .fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
                CoachLinkText(words.sentence)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                if let note = words.note {
                    CoachLinkNote(note).padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity)
        } footer: {
            footer
        }
        .accessibilityIdentifier("coachLink.refusal")
    }

    @ViewBuilder private var mark: some View {
        if case .needsUpdate = refusal {
            WorldSpriteView(sprite: HouseholdPageSprites.phone, scale: 5)
        } else {
            CoachLinkMark(text: "!", size: 58)
        }
    }

    @ViewBuilder private var footer: some View {
        if case .needsUpdate = refusal {
            CoachLinkButton(title: String(localized: "coachLink.update.openStore", defaultValue: "Open the App Store",
                                          comment: "Button on the page for a link a newer Fernlet made"),
                            identifier: "coachLink.appStore") {
                if let store = Self.appStore { openURL(store) }
            }
            CoachLinkButton(title: String(localized: "Not now"), kind: .secondary, identifier: "coachLink.close", action: onClose)
        } else {
            CoachLinkButton(title: String(localized: "OK"), identifier: "coachLink.close", action: onClose)
        }
    }

    /// The page's title, its sentence, and the note under them.
    private var words: (title: String, sentence: String, note: String?) {
        switch refusal {
        case .off:
            (String(localized: "coachLink.off.title", defaultValue: "Fernlet can’t open this link",
                    comment: "Title of the page for a link this build of Fernlet doesn't open. Say nothing of why."),
             String(localized: "coachLink.off.sentence", defaultValue: "Nothing was saved or changed.",
                    comment: "Under 'Fernlet can’t open this link'"), nil)
        case .broken:
            (String(localized: "coachLink.broken.title", defaultValue: "This link is incomplete",
                    comment: "Title of the page for a coach's link that lost a part"),
             String(localized: "coachLink.broken.sentence",
                    defaultValue: "Part of it got lost on the way, so Fernlet can’t open it. Nothing was saved or changed.",
                    comment: "A coach's link that lost a part"),
             String(localized: "coachLink.broken.note",
                    defaultValue: "Ask your coach to send it again. If it was copied by hand, make sure the whole link came along.",
                    comment: "What to do about a coach's link that lost a part"))
        case .needsUpdate(let isRecipe): updateWords(isRecipe: isRecipe)
        case .expired:
            (String(localized: "coachLink.expired.title", defaultValue: "This link is too old",
                    comment: "Title of the page for a coach's link that has run out"),
             CoachLinkCopy.tooOld(),
             String(localized: "coachLink.expired.note", defaultValue: "Ask your coach to send a new one.",
                    comment: "What to do about a coach's link that has run out"))
        case .notSaved:
            (String(localized: "coachLink.notSaved.title", defaultValue: "Fernlet couldn’t open this",
                    comment: "Title of the page when Fernlet could not read or write its own files on the phone"),
             String(localized: "coachLink.notSaved.sentence",
                    defaultValue: "Something went wrong with saving on this iPhone. Nothing was changed.",
                    comment: "Fernlet could not read or write its own files on the phone while it opened a coach's link"),
             String(localized: "coachLink.notSaved.note", defaultValue: "Tap the link again in a moment. It will still work.",
                    comment: "What to do when a coach's link could not be saved"))
        }
    }

    private func updateWords(isRecipe: Bool) -> (title: String, sentence: String, note: String?) {
        (String(localized: "coachLink.update.title", defaultValue: "Update Fernlet to open this",
                comment: "Title of the page for a link a newer Fernlet made"),
         isRecipe
            ? String(localized: "coachLink.update.recipe", defaultValue: "This recipe was made with a newer version. Nothing was saved or changed.",
                     comment: "A coach's recipe link a newer Fernlet made")
            : String(localized: "coachLink.update.plan", defaultValue: "This plan was made with a newer version. Nothing was saved or changed.",
                     comment: "A coach's plan link a newer Fernlet made"),
         String(localized: "coachLink.update.note",
                defaultValue: "After the update, go back to the message and tap the link again. It will still work.",
                comment: "What to do about a link a newer Fernlet made"))
    }
}
