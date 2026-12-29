import FernletLook
import FernletUI
import SwiftUI

/// Page 1 of the Worry box book, "Set one down" (owner, 2026-12-02): the title, then the whole rest of the
/// page as ruled lines to write a worry on, with "Let it go" pinned at the foot.
///
/// The page owns nothing: the words being written, the focus, the failed-save line and the sealing itself are
/// ``WorryBoxView``'s, above the book, so a draft outlives a page turn (each page number is rebuilt when the
/// book turns to it). A tap anywhere on the lines starts writing. The copy of this page that a turning leaf
/// draws looks the same and takes no focus.
struct WorryBookWritePage: View {
    /// The worry being written; capped at 300 characters where ``WorryBoxView`` holds it.
    @Binding var text: String
    /// The gentle line shown when the last "Let it go" could not be sealed, already in the reader's language.
    let error: String?
    /// Whether the keyboard is on the writing field.
    let focus: FocusState<Bool>.Binding
    /// Seals what is written ("Let it go").
    let onLetGo: () -> Void
    @Environment(\.passportPageIsLeafCopy) private var isLeafCopy
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        PrivateBookPage(title: Text("Worry box"), detail: Text(WorryBookCopy.setOneDown)) {
            PrivateBookTitle(Text("Set it down for a while."))
                // The screen's test anchor, on words that are on this page whatever is written.
                .accessibilityIdentifier("screen.worryBox")
            lines
        } foot: {
            foot
        }
    }

    /// The ruled lines from under the title down to the foot, with the field on the first of them. The field
    /// grows a line at a time; the lines under it are the same place to write, so a tap there starts too.
    private var lines: some View {
        let pitch = PrivateBookRuling.pitch(for: typeSize)
        return WorryBookFieldLayout(pitch: pitch) {
            // The measure the field is placed by (an empty field reports no baseline). Never drawn or read.
            Text(verbatim: "X")
                .font(PrivateBookRuling.font)
                .lineHeight(.exact(points: pitch))
                .hidden()
                .accessibilityHidden(true)
            field(pitch: pitch)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .privateBookRuled()
        .contentShape(Rectangle())
        .onTapGesture {
            guard !isLeafCopy else { return }
            focus.wrappedValue = true
        }
    }

    /// The field itself: the page's face at one rule per line, the existing prompt in the page's quiet ink,
    /// the caret in the page's moss. Return adds a line; the keyboard's Done puts the keyboard away.
    private func field(pitch: CGFloat) -> some View {
        TextField("Something circling around?", text: $text,
                  prompt: .fieldPrompt("Something circling around?", ink: PassportBookPalette.dim), axis: .vertical)
            .font(PrivateBookRuling.font)
            .lineHeight(.exact(points: pitch))
            .foregroundStyle(PassportBookPalette.text)
            .tint(PassportBookPalette.moss)
            .textInputAutocapitalization(.sentences)
            .modifier(WorryBookFieldFocus(focus: focus))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The foot: the failed-save line when there is one, then "Let it go" at the trailing edge, off while the
    /// page is blank.
    private var foot: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if let error {
                Text(verbatim: error)
                    .font(PassportBookType.body)
                    .foregroundStyle(Color.terracottaInk)
                    .fernletWrappingText()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button(action: onLetGo) {
                // "Let it go" with the pixel box (`b2-worry-box`), which is decoration.
                PrivateBookPillLabel(sprite: WorldSprites.box, title: Text("Let it go"))
            }
            .buttonStyle(ActionPillButtonStyle(.primary, size: .small))
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
