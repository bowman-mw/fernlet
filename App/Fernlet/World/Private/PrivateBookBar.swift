import FernletLook
import SwiftUI

/// What the middle of a Private book's bar does when it is pressed (opens the month or the contents, comes
/// back to this month): what VoiceOver says of it, the names Voice Control answers to, and the action.
struct PrivateBookBarMenu {
    /// VoiceOver's label: what the middle is showing ("Today", "Saturday, November 28").
    let label: Text
    /// VoiceOver's value, read after the label ("December 1" after "Today").
    var value: Text?
    /// VoiceOver's hint: what a press does ("Opens the month").
    var hint: LocalizedStringResource?
    /// Voice Control's names, the shortest first ("Today").
    let inputLabels: [LocalizedStringResource]
    /// Whether the ▾ is drawn after the words. On for a middle that opens a list; off for one that only
    /// goes somewhere (the Cycle book's "November 2026 · Today").
    var showsChevron = true
    let action: () -> Void
}

/// The bar under a Private book (owner, 2026-12-02), built from the passport's bar pieces
/// (``PassportBarArrow``, ``PassportCreamPlate``): ‹, a middle, ›.
///
/// The middle reads `title` in bold, then an optional quiet `detail`, then an optional bold `tail` ("Today ·
/// Dec 1"; "1", "of 2", "· Set one down"). With a `menu` it is a button with the menu's own label, value and
/// hint, and the ▾ sprite unless the menu turns it off; without one it is one line of text. An arrow with no
/// action is dimmed and off, as the passport's is at its first and last page. The text size is capped where
/// the passport's bar is.
struct PrivateBookBar: View {
    let title: Text
    var detail: Text?
    var tail: Text?
    /// VoiceOver's and Voice Control's name for ‹ ("Previous day").
    let previousLabel: LocalizedStringResource
    /// What ‹ does, or nil at the first page.
    let onPrevious: (() -> Void)?
    /// VoiceOver's and Voice Control's name for › ("Next day").
    let nextLabel: LocalizedStringResource
    /// What › does, or nil at the last page.
    let onNext: (() -> Void)?
    var menu: PrivateBookBarMenu?
    /// VoiceOver's name for the bar as a group.
    var groupLabel: LocalizedStringResource = PrivateBookCopy.pages

    var body: some View {
        HStack(spacing: 2) {
            PassportBarArrow(sprite: WorldSprites.chevL, label: previousLabel, enabled: onPrevious != nil) { onPrevious?() }
            middle
            PassportBarArrow(sprite: WorldSprites.chevR, label: nextLabel, enabled: onNext != nil) { onNext?() }
        }
        .padding(2)
        .background(PassportCreamPlate(radius: 12))
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(groupLabel))
    }

    /// The middle: a button when it opens something, one line of text when it does not.
    @ViewBuilder
    private var middle: some View {
        if let menu {
            Button(action: menu.action) { words(opens: menu.showsChevron).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(menu.label)
                .accessibilityValue(menu.value ?? Text(verbatim: ""))
                .accessibilityHint(menu.hint.map { Text($0) } ?? Text(verbatim: ""))
                .accessibilityInputLabels(menu.inputLabels.map { Text($0) })
        } else {
            words(opens: false).accessibilityElement(children: .combine)
        }
    }

    /// The identifier on the middle's words, which stop growing where the passport's bar does (the text size cap
    /// on ``body``). The UI audit names these words by it.
    private static let wordsIdentifier = "privateBook.bar.words"

    /// The middle's words, with the ▾ when they open a list.
    private func words(opens: Bool) -> some View {
        HStack(spacing: 6) {
            title.font(PassportBookType.bar)
                .accessibilityIdentifier(Self.wordsIdentifier)
            if let detail {
                detail.font(PassportBookType.barQuiet).foregroundStyle(WorldPalette.dim)
                    .accessibilityIdentifier(Self.wordsIdentifier)
            }
            if let tail {
                tail.font(PassportBookType.bar)
                    .accessibilityIdentifier(Self.wordsIdentifier)
            }
            if opens {
                WorldSpriteView(sprite: WorldSprites.chevD, scale: 2, tint: WorldPalette.iconInk)
            }
        }
        .foregroundStyle(WorldPalette.bark)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 10)
        .frame(minWidth: 150, minHeight: 40)
    }
}
