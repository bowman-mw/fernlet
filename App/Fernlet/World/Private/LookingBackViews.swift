import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI

/// Home's looking-back card (owner, 2026-12-13): the closed journal with its gold ribbon, the moment it is
/// from, and "Tap to read", which opens Private at that day. It knows a page exists and nothing about it.
///
/// One button for the whole card and the ✕ beside it. At the accessibility sizes the words move under the
/// book; one layout holds both arrangements, so a text-size change keeps each text's identity.
struct LookingBackCard<DismissMark: View>: View {
    let page: LookBackPage
    /// The tap: Private, then the journal at the page's day.
    let open: () -> Void
    /// The ✕: away until the card's week is over.
    let putAway: () -> Void
    /// The ✕ Home draws on its other cards.
    let dismissMark: DismissMark
    @Environment(\.fernletFramedLook) private var framedLook
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The ✕'s 28 pt and the gap before it, kept clear of the words while they sit beside it.
    private static var dismissRoom: CGFloat { 40 }

    var body: some View {
        let stacks = typeSize.isAccessibilitySize
        let layout = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        Button(action: open) {
            layout {
                book
                words.padding(.trailing, stacks ? 0 : Self.dismissRoom)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.lookBack")
        .accessibilityHint(Text("Opens Private, then your journal at that day."))
        .accessibilityInputLabels([Text("Tap to read"), Text(verbatim: page.window.label)])
        .overlay(alignment: .topTrailing) {
            Button(action: putAway) { dismissMark }
                .buttonStyle(.plain)
                .fernletIconButton("Not today")
                .accessibilityIdentifier("home.lookBack.dismiss")
        }
    }

    /// The pixel journal in the framed look, otherwise the symbol in a goldenrod disc like its neighbours'.
    @ViewBuilder
    private var book: some View {
        if framedLook != nil {
            WorldSpriteView(sprite: WorldSprites.diaryRibbon, scale: 3)
                .frame(width: 38)
        } else {
            Image(systemName: "book.closed")
                .font(.headline.weight(.semibold))
                .foregroundStyle(Color.goldenrodInk)
                .frame(width: 34, height: 34)
                .background(Color.goldenrod.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: page.window.label)
                .font(.fernlet(.labelSmall))
                // T1-3: text ink, not the `goldenrod` accent (2.22:1).
                .foregroundStyle(Color.goldenrodInk)
                .fernletWrappingText()
            Text("There's a page from that day in your journal.")
                .font(.fernlet(.body))
                .foregroundStyle(Color.bark)
                .fernletWrappingText()
            HStack(spacing: 6) {
                Text("Tap to read")
                    .font(.fernlet(.label))
                    .foregroundStyle(Color.mossInk)
                    .fernletWrappingText()
                if framedLook != nil { WorldInlineSprite(sprite: WorldSprites.chevR, tint: Color.mossInk, relativeTo: .subheadline) }
            }
            .padding(.top, 4)
        }
    }
}

/// The gold ribbon on the journal page the looking-back card opened, naming the moment it is from ("A year
/// ago today"). Dark ink on gold in light and dark mode alike. Spoken as plain text, before the week.
struct LookBackRibbon: View {
    let window: LookBackWindow

    var body: some View {
        Text(verbatim: window.label)
            .font(.fernlet(.label))
            .foregroundStyle(WorldPalette.rgb(0x3A2414))
            .fernletWrappingText()
            .padding(.vertical, 5)
            .padding(.leading, 10)
            .padding(.trailing, 20)
            .background(WorldPalette.rgb(0xE8B83A), in: LookBackRibbonShape())
            .accessibilityIdentifier("journal.lookBackRibbon")
    }
}

/// A ribbon's outline: square at the leading end, cut to a swallowtail at the trailing one.
nonisolated struct LookBackRibbonShape: Shape {
    /// How deep the tail's notch goes.
    private static let notch: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: max(rect.minX, rect.maxX - Self.notch), y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
