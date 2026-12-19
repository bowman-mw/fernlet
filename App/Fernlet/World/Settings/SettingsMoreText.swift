import FernletUI
import SwiftUI

/// A Settings explanation cut to a short line with "More" after it (game feel, item 3, approved
/// 2026-12-02). A tap anywhere on it shows the whole original text in place, with "Less" to fold it
/// again; nothing is saved, so the page opens short next time.
///
/// The whole text is never lost: VoiceOver always hears it (the label is `full`, so a VoiceOver user
/// never needs More), and Voice Control's "Tap More" opens it. Never for a warning, a consequence, an
/// error or an Off notice: those stay whole (the rule on the review page).
struct SettingsMoreText: View {
    let short: Text
    let full: Text
    /// The note's font: the page's note size by default, the row's detail size inside a row.
    var font: Font = FernletFramedFont.note
    /// The words' ink, for a page whose notes wear another than the look's dim.
    var ink: Color?
    @State private var isExpanded = false
    @Environment(\.fernletFramedLook) private var look

    /// Both halves from the catalog.
    init(short: LocalizedStringKey, full: LocalizedStringKey, font: Font = FernletFramedFont.note, ink: Color? = nil) {
        self.init(short: Text(short), full: Text(full), font: font, ink: ink)
    }

    /// Either half as a built `Text`: a line addressed to the person (``AddressedText``'s words) or runtime data.
    init(short: Text, full: Text, font: Font = FernletFramedFont.note, ink: Color? = nil) {
        self.short = short
        self.full = full
        self.font = font
        self.ink = ink
    }

    var body: some View {
        let toggle = isExpanded ? Text("Less") : Text("More")
        Text("\(isExpanded ? full : short) \(toggle.bold().foregroundStyle(look?.link ?? Color.moss))")
            .font(font)
            .foregroundStyle(ink ?? look?.dim ?? Color.slate)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Self.reach)
            .contentShape(Rectangle())
            .onTapGesture { isExpanded.toggle() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(full)
            .accessibilityAddTraits(.isButton)
            .accessibilityInputLabels([toggle])
            .accessibilityAction { isExpanded.toggle() }
            .padding(Self.reach.negated)
    }

    /// How far a tap reaches past the words, so a one-line note is 44 pt tall to a finger and to assistive
    /// technologies. It takes no room on the page, and reaches down more than up, where a switch's name is.
    private static let reach = EdgeInsets(top: 10, leading: 0, bottom: 18, trailing: 0)
}

private extension EdgeInsets {
    /// The insets that give back the room these take.
    var negated: EdgeInsets { EdgeInsets(top: -top, leading: -leading, bottom: -bottom, trailing: -trailing) }
}
