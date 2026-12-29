import FernletLook
import FernletUI
import SwiftUI

/// Where a switch row's name ends, so ``SettingsMoreSwitchRow`` can stand its line right under the name at
/// every text size.
nonisolated private enum SettingsRowNameBottom: AlignmentID {
    static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.bottom] }
}

nonisolated private extension VerticalAlignment {
    static let settingsRowNameBottom = VerticalAlignment(SettingsRowNameBottom.self)
}

extension View {
    /// Puts a short line with More where this framed section's footer would be, in the footer's own place,
    /// type and ink (``FernletFramedSection`` takes only a `Text` there).
    func settingsMoreFooter(short: LocalizedStringKey, full: LocalizedStringKey) -> some View {
        settingsMoreFooter(short: Text(short), full: Text(full))
    }

    /// ``settingsMoreFooter(short:full:)`` for words that are already a built `Text`.
    func settingsMoreFooter(short: Text, full: Text) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            self
            SettingsMoreText(short: short, full: full)
                .padding(.horizontal, 6)
                .padding(.top, 10)
        }
    }
}

/// A framed switch whose second line is short with More. The line is a neighbour of the switch, never part
/// of its label, so a tap on More opens the words and leaves the switch alone; VoiceOver and Voice Control
/// find the two apart. It is one row of a ``FernletFramedSection``.
struct SettingsMoreSwitchRow: View {
    let title: Text
    /// The pixel icon before the name, on the pages whose rows have one.
    var sprite: WorldSprite?
    let short: LocalizedStringKey
    let full: LocalizedStringKey
    let isOn: Binding<Bool>
    /// The switch's test token.
    var identifier: String?

    /// The framed switch's own width and the gap before it, kept clear beside the line.
    private static let switchRoom: CGFloat = 64

    /// Where the name starts: past the icon (at least 22 pt, ``SettingsRowIcon``) and its 12-pt gap.
    private var indent: CGFloat {
        guard let sprite else { return 0 }
        return max(22, CGFloat(sprite.width) * 2) + 12
    }

    var body: some View {
        ZStack(alignment: Alignment(horizontal: .leading, vertical: .settingsRowNameBottom)) {
            Toggle(isOn: isOn) {
                label.alignmentGuide(.settingsRowNameBottom) { $0[.bottom] }
            }
            .accessibilityIdentifier(identifier ?? "")
            SettingsMoreText(short: short, full: full, font: FernletFramedFont.rowDetail)
                .alignmentGuide(.settingsRowNameBottom) { $0[.top] - 2 }
                .padding(.leading, indent)
                .padding(.trailing, Self.switchRoom)
                .padding(.bottom, 13)
        }
    }

    @ViewBuilder private var label: some View {
        if let sprite {
            SettingsIconRowLabel(sprite: sprite, title: title)
        } else {
            FernletRowLabel(title: title)
        }
    }
}

/// ``SettingsIconRowLabel`` with a short line and More under the name, for a row that only explains.
struct SettingsIconMoreRow: View {
    let sprite: WorldSprite
    let title: Text
    let short: LocalizedStringKey
    let full: LocalizedStringKey
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            SettingsRowIcon(sprite: sprite)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            VStack(alignment: .leading, spacing: 2) {
                title
                    .font(FernletFramedFont.rowTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fixedSize(horizontal: false, vertical: true)
                SettingsMoreText(short: short, full: full, font: FernletFramedFont.rowDetail)
            }
        }
    }
}
