import FernletUI
import SwiftUI

/// A wooden sign naming one group of Settings' first page (game feel, item 3): a small plank in the
/// plate's own wood and label ink, so it follows App colors, in the 2-pt ink frame with a solid shadow.
/// Wood stays for navigation: a sign names where the tiles under it go. VoiceOver hears a heading.
struct SettingsGroupSign: View {
    let title: LocalizedStringKey

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        Text(title)
            .font(FernletFramedFont.sectionLabel)
            .tracking(0.8)
            .textCase(.uppercase)
            .foregroundStyle(WorldPalette.onWood)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(WorldPalette.wood, in: shape)
            .overlay(alignment: .top) { WorldPalette.woodHigh.frame(height: 2).padding(.top, 2).padding(.horizontal, 2) }
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink).offset(y: 2) }
            .accessibilityAddTraits(.isHeader)
    }
}

/// One group of Settings' first page: its sign, then its tiles and rows.
struct SettingsHubGroup<Content: View>: View {
    let title: LocalizedStringKey
    let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsGroupSign(title: title)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Lays Settings' tiles out in rows of `columns`, every tile in a row as tall as the row's tallest, so no
/// name is ever cut. A `Layout` rather than a size-switched stack or grid: changing the column count keeps
/// every tile the same view, so VoiceOver focus and the accessibility audit never lose one (the trap the
/// audits hit with `ViewThatFits` and size-dependent `if`s).
struct SettingsTileLayout: Layout {
    var columns: Int
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        let heights = rowHeights(subviews, columnWidth: columnWidth(width))
        let total = heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0))
        return CGSize(width: width, height: total)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = columnWidth(bounds.width)
        var top = bounds.minY
        for (row, height) in rowHeights(subviews, columnWidth: width).enumerated() {
            for column in 0..<safeColumns {
                let index = row * safeColumns + column
                guard index < subviews.count else { break }
                let x = bounds.minX + CGFloat(column) * (width + spacing)
                subviews[index].place(at: CGPoint(x: x, y: top), proposal: ProposedViewSize(width: width, height: height))
            }
            top += height + spacing
        }
    }

    /// At least one column, whatever the caller passed.
    private var safeColumns: Int { max(columns, 1) }

    /// One column's width in `width`.
    private func columnWidth(_ width: CGFloat) -> CGFloat {
        max((width - spacing * CGFloat(safeColumns - 1)) / CGFloat(safeColumns), 0)
    }

    /// Each row's height: its tallest tile at the column's width.
    private func rowHeights(_ subviews: Subviews, columnWidth: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: safeColumns).map { start in
            subviews[start..<min(start + safeColumns, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }
                .max() ?? 0
        }
    }
}

/// A tile's face: the section's icon in a sage slot, its name, and its current value. Upright (icon over
/// the words) in two columns; sideways (icon left) when `wide`, for a group's only section and at
/// accessibility text sizes. The layout switch keeps the same views, so nothing is rebuilt.
struct SettingsTileFace: View {
    let sprite: WorldSprite
    let title: Text
    let value: Text?
    let wide: Bool
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 12))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        layout {
            slot
            VStack(alignment: .leading, spacing: 2) {
                title
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fixedSize(horizontal: false, vertical: true)
                if let value {
                    value
                        .font(FernletFramedFont.rowValue)
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The icon in its framed sage slot; it grows by half at accessibility sizes when the sprite is small. In
    /// dark mode the slot is the light plaque and the icon is drawn as on light paper (``SettingsIconPlaque``).
    private var slot: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let side: CGFloat = large ? 46 : 36
        let scale: CGFloat = large && sprite.width <= 10 ? 3 : 2
        let dark = colorScheme == .dark
        return WorldSpriteView(sprite: sprite, scale: scale, tint: dark && sprite.isMonoInk ? SettingsIconPlaque.ink : nil)
            .frame(width: side, height: side)
            .background(dark ? SettingsIconPlaque.paper : (look?.sage ?? Color.cream), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(look?.ink ?? Color.bark, lineWidth: 1.5))
    }
}

/// A Settings tile as a button or link: paper in the 2-pt ink frame on its solid shadow, filling the row
/// height ``SettingsTileLayout`` gives it. A press sinks the tile onto its shadow.
struct SettingsTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TileBody(configuration: configuration)
    }

    /// Nested so the style can read the look and `isEnabled`.
    private struct TileBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.fernletFramedLook) private var look
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10)
            let pressed = configuration.isPressed
            configuration.label
                .padding(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(pressed ? (look?.sage ?? Color.cream) : (look?.paper ?? Color.cream), in: shape)
                .overlay(shape.strokeBorder(look?.ink ?? Color.bark, lineWidth: FernletFramedLook.frameWidth))
                .offset(y: pressed ? 3 : 0)
                .background { shape.fill(look?.shadow ?? Color.bark).offset(y: 3) }
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.45)
        }
    }
}

/// A Settings row's words with the section's or setting's pixel icon at the leading edge (game feel,
/// item 3: an icon on every named row). The icon is decoration; the row's name is what VoiceOver reads.
struct SettingsIconRowLabel: View {
    let sprite: WorldSprite
    let title: Text
    var detail: Text? = nil
    var value: Text? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            SettingsRowIcon(sprite: sprite)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            FernletRowLabel(title: title, detail: detail, value: value)
        }
    }
}

/// The paper a Settings icon stands on in dark mode (owner, 2026-12-02: "fix the dark mode icons before the pr").
///
/// The pixel icons are drawn for light paper. On a dark slot a many-colour icon's dark outline all but
/// vanished: the tub read as a blue bar, the bell and the basket lost their edges. So in dark mode every
/// Settings icon stands on a light sage plaque and is drawn exactly as on light paper, a one-colour icon in the
/// design's ink (8:1 on the plaque) instead of the cream the ink token gives on dark paper.
enum SettingsIconPlaque {
    /// The plaque: the look's light sage, a step dimmer so it does not glare on dark paper.
    static let paper = WorldPalette.rgb(0xCDD6B8)
    /// The design's ink, for a one-colour icon on the plaque.
    static let ink = WorldPalette.rgb(WorldSprite.ink)
}

/// A Settings row's icon at 2 pt a pixel: bare on light paper, as the rows were approved; in dark mode on a
/// small ``SettingsIconPlaque``, so a many-colour icon keeps its outline. Decorative, like every sprite.
struct SettingsRowIcon: View {
    let sprite: WorldSprite
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        WorldSpriteView(sprite: sprite, scale: 2, tint: dark && sprite.isMonoInk ? SettingsIconPlaque.ink : nil)
            .frame(minWidth: 22, minHeight: dark ? 22 : nil)
            .background {
                // Drawn past the icon's own frame, so the row's layout is the same in both modes.
                if dark { RoundedRectangle(cornerRadius: 5).fill(SettingsIconPlaque.paper).padding(-3) }
            }
    }
}
