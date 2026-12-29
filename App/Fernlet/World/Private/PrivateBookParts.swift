import FernletLook
import FernletUI
import SwiftUI

// The small pieces the four Private books share on their pages (owner, 2026-12-02), so a title, a framed
// note, a link at the foot and a pill at the foot look the same in the Journal, Cycle, the Worry box and
// Places. Each takes its words from the page that draws it.

/// The type the Private books add to the passport's (``PassportBookType``).
nonisolated enum PrivateBookType {
    /// A framed note's first line ("The box is empty right now.", "Period-aware care"): DM Sans bold 16.5,
    /// scaling with the body.
    static let noteTitle = Font.custom(FernletFontName.dmSansBold, size: 16.5, relativeTo: .body)
    /// A page's header row, the passport's small capitals: its 11 pt DM Sans Bold, but scaling with the caption
    /// rather than the second caption, which iOS holds at one size from the smallest text to the standard one.
    static let header = Font.custom(FernletFontName.dmSansBold, size: 11, relativeTo: .caption)
}

/// A page's big title on the paper (a day's date, the phase, "Set it down for a while.", "Places you return
/// to"): the passport's title face in the page's text colour, wrapping, and a heading for VoiceOver's rotor.
/// The screen's identifier, where a title carries it, is set by the page.
struct PrivateBookTitle: View {
    private let text: Text

    init(_ text: Text) {
        self.text = text
    }

    var body: some View {
        text
            .font(PassportBookType.title)
            .foregroundStyle(PassportBookPalette.text)
            .fernletWrappingText()
            .accessibilityAddTraits(.isHeader)
    }
}

/// The frame of a small note on a Private book's page: lighter paper in a 2 pt ink frame, with a solid 3 pt
/// shade under it in the book's edge colour. A note (a one-time tip, an empty-state note, the "Released."
/// strip) has rounded corners; a slip (a kept worry) has the tighter corners of a cut piece of paper. Only
/// small notes are framed; a section of the page never is.
struct PrivateBookNoteFrame: ViewModifier {
    /// The corners: ``noteRadius`` or ``slipRadius``.
    let radius: CGFloat

    /// A note's corners.
    static var noteRadius: CGFloat { 8 }
    /// A slip of paper's corners.
    static var slipRadius: CGFloat { 4 }
    /// How far the shade shows under the frame; the frame keeps that much room below itself.
    static var shade: CGFloat { 3 }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        content
            .background(WorldPalette.paperLight, in: shape)
            .overlay { shape.strokeBorder(WorldPalette.ink, lineWidth: 2).allowsHitTesting(false) }
            .background { shape.fill(PassportBookPalette.edge).offset(y: Self.shade).accessibilityHidden(true) }
            .padding(.bottom, Self.shade)
    }
}

extension View {
    /// Frames this as a small note on a Private book's page (``PrivateBookNoteFrame``); `slip` gives it a
    /// slip of paper's tighter corners.
    func privateBookNote(slip: Bool = false) -> some View {
        modifier(PrivateBookNoteFrame(radius: slip ? PrivateBookNoteFrame.slipRadius : PrivateBookNoteFrame.noteRadius))
    }
}

/// A quiet link in a Private page's foot row ("The whole day ›", the bin and "Delete this day"): bold words
/// and a pixel sprite in one ink, a 44 pt target, wrapping at the larger text sizes. The sprite is decoration.
struct PrivateBookFootLink: View {
    let title: LocalizedStringResource
    let sprite: WorldSprite
    /// Whether the sprite comes before the words (a bin) or after them (a chevron).
    var spriteLeads = false
    /// The words' and the sprite's colour: the page's text, or the warning ink for a delete.
    var ink: Color = PassportBookPalette.text
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 6) {
                if spriteLeads { art }
                Text(title)
                    .font(PassportBookType.rowName)
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !spriteLeads { art }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var art: some View {
        WorldSpriteView(sprite: sprite, scale: 2, tint: ink)
            .accessibilityHidden(true)
    }
}

/// The label of a small pill in a Private page's foot row ("+ Write", "+ Log", the box and "Let it go", the
/// pen and "Edit day"): a pixel sprite, then the word. As wide as its words; the button's style
/// (`ActionPillButtonStyle`, small) gives it its face. The sprite is decoration.
struct PrivateBookPillLabel: View {
    let sprite: WorldSprite
    /// Draws the sprite in the on-accent ink (a one-colour sprite on the moss primary); off keeps the
    /// sprite's own colours.
    var onAccent = false
    let title: Text
    /// The World look: the on-accent ink.
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(spacing: 6) {
            WorldPlaqueIcon(sprite: sprite, scale: 2, tint: onAccent ? (look?.onAccent ?? Color.onMoss) : nil)
                .accessibilityHidden(true)
            title
        }
    }
}
