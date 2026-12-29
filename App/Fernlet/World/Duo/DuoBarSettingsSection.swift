import FernletLook
import FernletUI
import SwiftUI

/// Settings › Appearance › "Item bar when open": Split, Left or Right (approved `duo-settings-bar`, 2026-10-24). Draws
/// nothing on an ordinary iPhone.
struct DuoBarSettingsSection: View {
    @Environment(\.duoLayout) private var duo
    @AppStorage(DuoBarPlacement.storageKey) private var placement: DuoBarPlacement = .split

    /// The section's title, and the choice's name for VoiceOver.
    static let title = LocalizedStringResource("duo.bar.title", defaultValue: "Item bar when open",
                                               comment: "Settings › Appearance on an iPhone Duo (the folding iPhone): the heading over where the item bar goes while the phone is unfolded")
    /// What each choice does.
    static let explanation = LocalizedStringResource("duo.bar.explanation", defaultValue: "Split puts Food, Move and Log under your left thumb, and Album, Private and Settings under your right. Left or Right puts the whole bar on that side, with the blue button above it.",
                                                     comment: "Settings › Appearance on an iPhone Duo: what Split, Left and Right do. Food, Move, Log, Album, Private and Settings are the item bar's own names")
    /// ``explanation`` cut short, before its More.
    static let shortExplanation = LocalizedStringResource("duo.bar.explanation.short", defaultValue: "Split puts three items under each thumb. Left or Right puts the whole bar on that side.",
                                                          comment: "Settings › Appearance on an iPhone Duo: the short line about Split, Left and Right; More shows the whole text")
    /// What the closed phone does, whatever the choice.
    static let closedNote = LocalizedStringResource("duo.bar.closed", defaultValue: "Closed, the bar is always a rail on the right.",
                                                    comment: "Settings › Appearance on an iPhone Duo: the item bar while the phone is folded shut")

    var body: some View {
        if !duo.isPhone {
            VStack(alignment: .leading, spacing: 14) {
                SectionLabel(resource: Self.title)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(DuoBarPlacement.allCases) { choice in
                            DuoBarTile(choice: choice, isSelected: choice == placement) { placement = choice }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(Text(Self.title))
                    SettingsMoreText(short: Text(Self.shortExplanation), full: Text(Self.explanation),
                                     font: FernletFramedFont.body, ink: WorldPalette.dim)
                    Text(Self.closedNote)
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                }
                .settingsCard()
            }
        }
    }
}

/// One choice: a little open phone with its fold and its bar, over the choice's name.
private struct DuoBarTile: View {
    @Environment(\.worldAppColors) private var appColors
    let choice: DuoBarPlacement
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            if !isSelected { FernletFeedback.system.play(.tick) }
            action()
        } label: {
            VStack(spacing: 6) {
                picture
                Text(choice.name)
                    .font(.custom(FernletFontName.dmSansBold, size: 14, relativeTo: .subheadline))
                    .foregroundStyle(WorldPalette.bark)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity)
            .background(isSelected ? WorldPalette.moss.opacity(0.16) : WorldPalette.paper, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.ink, lineWidth: 2))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isSelected ? WorldPalette.moss : .clear, lineWidth: 3).padding(-3))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(choice.name))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("settings.duoBar.\(choice.rawValue)")
    }

    /// The open phone: 72 × 46, a dashed fold, and its bar at the bottom.
    private var picture: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 7).fill(WorldPalette.paperShade)
            Path { path in
                path.move(to: CGPoint(x: 36, y: 2))
                path.addLine(to: CGPoint(x: 36, y: 44))
            }
            .stroke(WorldPalette.ink.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            HStack(spacing: 0) {
                if choice != .right { bar(width: choice == .split ? 18 : 30) }
                Spacer(minLength: 0)
                if choice != .left { bar(width: choice == .split ? 18 : 30) }
            }
            .padding(5)
            RoundedRectangle(cornerRadius: 7).strokeBorder(WorldPalette.ink, lineWidth: 2)
        }
        .frame(width: 72, height: 46)
        .accessibilityHidden(true)
    }

    private func bar(width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(appColors.wood.tones.wood)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(WorldPalette.ink, lineWidth: 2))
            .frame(width: width, height: 8)
    }
}

extension DuoBarPlacement {
    /// The choice's name, as Settings shows it.
    var name: LocalizedStringResource {
        switch self {
        case .split: LocalizedStringResource("duo.bar.split", defaultValue: "Split",
                                             comment: "Settings › Appearance on an iPhone Duo: the item bar in two parts, one in each bottom corner")
        case .left: LocalizedStringResource("duo.bar.left", defaultValue: "Left",
                                            comment: "Settings › Appearance on an iPhone Duo: the whole item bar in the bottom left corner")
        case .right: LocalizedStringResource("duo.bar.right", defaultValue: "Right",
                                             comment: "Settings › Appearance on an iPhone Duo: the whole item bar in the bottom right corner")
        }
    }
}
