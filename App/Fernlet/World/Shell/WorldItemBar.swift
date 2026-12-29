import FernletLook
import FernletUI
import SwiftUI

/// The item bar over the map: today's tabs as a wooden bar, Food, Move, Log (raised, in the middle),
/// Album, Private and Settings, each with its name small under its pixel icon (design page answer 9;
/// approved Batch 1 draft 3). It shows only on the map: every panel covers it.
///
/// Sizes are the approved design's (84 pt tall, 9 pt in from the sides, 26 pt off the bottom, a 3-pt ink
/// frame, the Log disc 70 pt and raised 34 pt). At accessibility text sizes the names hide, as today's
/// tab bar does, and holding a slot shows its name in the Large Content Viewer; the sprites step up
/// from 3 to 4 points per pixel.
struct WorldItemBar: View {
    /// The panel to open.
    let onOpen: (WorldPanel) -> Void
    /// The slots this bar holds: all six, or one part of the open iPhone Duo's split bar.
    var panels: [WorldPanel] = WorldPanel.itemBar
    /// Whether the slots stand one over another, as the closed iPhone Duo's rail does.
    var isRail = false
    @Environment(\.worldTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The wood App colors chose (``WorldAppColors``), read here so a pick redraws the bar.
    @Environment(\.worldAppColors) private var appColors

    /// The bar's height, for the views that sit above it.
    nonisolated static let height: CGFloat = 84
    /// How far the bar sits off the bottom of the screen.
    nonisolated static let bottomGap: CGFloat = 26
    /// The bar's name for VoiceOver (a container: nothing taps the bar itself).
    static let barLabel = LocalizedStringResource("itemBar.a11y", defaultValue: "Item bar",
                                                  comment: "World Home: the item bar's name for VoiceOver")

    var body: some View {
        GeometryReader { proxy in
            if isRail { rail(height: proxy.size.height) } else { row(width: proxy.size.width) }
        }
        .frame(height: isRail ? nil : Self.height)
        .background { barWood }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(Self.barLabel))
        .accessibilityIdentifier("world.itemBar")
    }

    /// The slots side by side in the design's columns: 1 each, and 1.15 for Log.
    private func row(width: CGFloat) -> some View {
        let shares = panels.reduce(CGFloat(0)) { $0 + ($1 == .log ? 1.15 : 1) }
        let unit = max(0, width - 8) / max(1, shares)
        return HStack(spacing: 0) {
            ForEach(panels) { panel in
                slot(panel).frame(width: unit * (panel == .log ? 1.15 : 1))
            }
        }
        .padding(.horizontal, 4)
        .frame(maxHeight: .infinity)
    }

    /// The slots one over another (`duo-outer-home`): 1 each, and 1.3 for Log, whose disc leans left off the rail.
    private func rail(height: CGFloat) -> some View {
        let shares = panels.reduce(CGFloat(0)) { $0 + ($1 == .log ? 1.3 : 1) }
        let unit = max(0, height - 8) / max(1, shares)
        return VStack(spacing: 0) {
            ForEach(panels) { panel in
                slot(panel)
                    .frame(height: unit * (panel == .log ? 1.3 : 1))
                    .padding(.leading, panel == .log ? -30 : 5)
                    .padding(.trailing, 5)
            }
        }
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
    }

    /// One slot: its pixel icon (Log's on a raised paper disc) over its name.
    private func slot(_ panel: WorldPanel) -> some View {
        let accessibility = dynamicTypeSize.isAccessibilitySize
        let scale = theme.scale(accessibilitySize: accessibility)
        // Game feel item 10: a tick and, with Game sounds on, the wooden knock — the same for every
        // tab, Private included, so it never tells the room which one was opened.
        return Button {
            FernletFeedback.system.play(.itemBarTab)
            onOpen(panel)
        } label: {
            VStack(spacing: 4) {
                if panel == .log {
                    WorldSpriteView(sprite: theme.icon(for: panel), scale: scale)
                        .frame(width: 70, height: 70)
                        .background(WorldPalette.paper, in: Circle())
                        .overlay(alignment: .bottom) { logDiscShade }
                        .overlay(Circle().strokeBorder(WorldPalette.ink, lineWidth: 4))
                        .background { Circle().fill(Color(.sRGB, red: 40 / 255, green: 20 / 255, blue: 8 / 255, opacity: 0.35)).offset(y: 4) }
                        .padding(.top, isRail ? 0 : -34)
                } else {
                    WorldSpriteView(sprite: theme.icon(for: panel), scale: scale)
                        .frame(height: accessibility ? 48 : 36, alignment: .bottom)
                }
                if !accessibility {
                    Text(verbatim: panel.barName)
                        .font(WorldType.barLabel)
                        .foregroundStyle(appColors.wood.tones.label)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: panel.barName))
        .accessibilityInputLabels(panel.inputNames.map { Text(verbatim: $0) })
        .accessibilityIdentifier(panel.itemIdentifier)
        .accessibilityShowsLargeContentViewer {
            WorldSpriteView(sprite: theme.icon(for: panel), scale: 4)
            Text(verbatim: panel.barName)
        }
    }

    /// The paper disc's shaded lower edge.
    private var logDiscShade: some View {
        Circle()
            .trim(from: 0.1, to: 0.4)
            .stroke(WorldPalette.paperShade, lineWidth: 4)
            .padding(6)
    }

    /// The wood: its high and low edges, a 3-pt ink frame and a solid drop shadow (all in the
    /// background, so the raised Log disc paints over the frame).
    private var barWood: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(appColors.wood.tones.wood)
            .overlay(alignment: .top) { appColors.wood.tones.high.frame(height: 4).padding(.horizontal, 10).padding(.top, 3) }
            .overlay(alignment: .bottom) { appColors.wood.tones.low.frame(height: 4).padding(.horizontal, 10).padding(.bottom, 3) }
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(WorldPalette.ink, lineWidth: 3))
            .background {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(.sRGB, red: 40 / 255, green: 20 / 255, blue: 8 / 255, opacity: 0.35)).offset(y: 4)
            }
    }
}
