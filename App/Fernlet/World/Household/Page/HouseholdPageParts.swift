// HouseholdPageParts.swift
// Fernlet
//
// The pieces every household page is drawn from (the drawings' `kit.js`): a notice (`notice`), a row with its
// pixel icon or companion (`row`), a companion's face, the page's scrolling column and its buttons. Large text:
// everything wraps, a row of buttons stacks when a word would not fit, and VoiceOver hears a row as one stop.

import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

// MARK: - Notice

/// A notice at the top of a household page (`notice`): a pixel icon, a bold first line and a second, on raised
/// paper or the warning fill; an optional × that closes it, and optional buttons under it. VoiceOver hears the
/// two lines as one stop, then the ×, then each button.
struct HouseholdNoticeCard<Buttons: View>: View {
    /// The leading icon: a pixel icon, or a person's companion.
    let icon: HouseholdRowIcon
    /// The bold first line.
    let title: Text
    /// The second line, if any.
    var detail: Text?
    /// The warning fill.
    var warn = false
    /// × closes it for good on this device, when it can be closed.
    var onClose: (() -> Void)?
    /// The buttons under it. Always passed by its label (`buttons:`), never as a trailing closure, so a call
    /// can't be read as the × of a notice without buttons.
    @ViewBuilder var buttons: () -> Buttons
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Group {
                    switch icon {
                    case .sprite(let sprite): WorldPlaqueIcon(sprite: sprite, scale: 2)
                    case .face(let look, let isMe): HouseholdFace(look: look, isMe: isMe, scale: 1.6)
                    }
                }
                .padding(.top, 2)
                words
                if let onClose { closeButton(onClose) }
            }
            buttons()
        }
        .padding(12)
        .fernletFrameRulePiece(.note, fill: warn ? (look?.warn ?? WorldPalette.warn) : (look?.raised ?? WorldPalette.paperLight),
                               cornerRadius: 10)
        .accessibilityElement(children: .contain)
    }

    /// The two lines, one stop for VoiceOver.
    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            title
                .font(FernletFramedFont.bodyBold)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .fernletWrappingText()
            if let detail {
                detail
                    .font(FernletFramedFont.notice)
                    .foregroundStyle(look?.text ?? WorldPalette.bark)
                    .fernletWrappingText()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The × (`Close` to VoiceOver), 44 points square.
    private func closeButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            WorldSpriteView(sprite: WorldSprites.xx, scale: 2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, -12)
        .padding(.trailing, -10)
        .accessibilityLabel(Text("Close"))
    }
}

extension HouseholdNoticeCard {
    /// A notice with a pixel icon.
    init(sprite: WorldSprite, title: Text, detail: Text? = nil, warn: Bool = false, onClose: (() -> Void)? = nil,
         @ViewBuilder buttons: @escaping () -> Buttons) {
        self.init(icon: .sprite(sprite), title: title, detail: detail, warn: warn, onClose: onClose, buttons: buttons)
    }

    /// A notice with a person's companion (step 2d: "Rae changed the original").
    init(face: CompanionAppearance?, isMe: Bool, title: Text, detail: Text? = nil, @ViewBuilder buttons: @escaping () -> Buttons) {
        self.init(icon: .face(face, isMe: isMe), title: title, detail: detail, buttons: buttons)
    }
}

extension HouseholdNoticeCard where Buttons == EmptyView {
    /// A notice with no buttons.
    init(sprite: WorldSprite, title: Text, detail: Text? = nil, warn: Bool = false, onClose: (() -> Void)? = nil) {
        self.init(sprite: sprite, title: title, detail: detail, warn: warn, onClose: onClose, buttons: { EmptyView() })
    }
}

/// Two or more small buttons under a notice: side by side while each word fits, stacked otherwise
/// (`EqualColumnsOrStackLayout`), the same children either way.
struct HouseholdNoticeButtons<Content: View>: View {
    /// Always stacked, as the drawing of `alone` stacks its two.
    var stacks = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        if stacks {
            VStack(spacing: 8) { content() }
        } else {
            EqualColumnsOrStackLayout(spacing: 8) { content() }
        }
    }
}

/// A small pill button of a notice: full width of its column.
struct HouseholdSmallButton: View {
    /// What it says.
    let title: Text
    /// Primary, secondary or destructive.
    var kind: FernletActionPillKind = .secondary
    /// What it does.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            title.frame(maxWidth: .infinity).fernletWrappingText().multilineTextAlignment(.center)
        }
        .buttonStyle(ActionPillButtonStyle(kind, size: .small))
    }
}

/// A full-width pill button at the end of a page (`col(btn(…))`), with an optional pixel icon before the words.
struct HouseholdPageButton: View {
    /// What it says.
    let title: Text
    /// Primary, secondary or destructive.
    var kind: FernletActionPillKind = .secondary
    /// The icon before the words, if any.
    var sprite: WorldSprite?
    /// What it does.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let sprite { WorldPlaqueIcon(sprite: sprite, scale: 2) }
                title.fernletWrappingText().multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(kind))
    }
}

// MARK: - Rows

/// What leads a household row.
enum HouseholdRowIcon {
    /// A pixel icon.
    case sprite(WorldSprite)
    /// A person's companion; `nil` while their look is not known (Sprout's own look is drawn). `isMe` for the person holding
    /// this device, whose own is drawn as on the map.
    case face(CompanionAppearance?, isMe: Bool = false)
}

/// A row's words with its pixel icon or a companion's face (`row`), as Settings draws its rows.
struct HouseholdRowLabel: View {
    /// The icon or face, when the row has one.
    var icon: HouseholdRowIcon?
    /// The name.
    let title: Text
    /// The second line.
    var detail: Text?
    /// The value before the chevron.
    var value: Text?
    /// Inks the name terracotta.
    var destructive = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            switch icon {
            case .sprite(let sprite): SettingsRowIcon(sprite: sprite)
            case .face(let look, let isMe): HouseholdFace(look: look, isMe: isMe, scale: 2)
            case nil: EmptyView()
            }
            FernletRowLabel(title: title, detail: detail, value: value, destructive: destructive)
        }
    }
}

/// A row that only says something (You, This iPhone, Start or join one): one stop for VoiceOver.
struct HouseholdStillRow: View {
    let label: HouseholdRowLabel

    var body: some View {
        label
            .padding(.vertical, 13)
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
    }
}

/// A row that is a button: the row's words, with the pixel chevron when it opens something.
struct HouseholdButtonRow: View {
    let label: HouseholdRowLabel
    /// Whether it ends in a chevron.
    var opens = true
    let action: () -> Void

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(FernletRowButtonStyle(showsChevron: opens))
    }
}

/// A companion's face: its pixel sprite, still; one's own as on the map (``HouseholdCompanionSprite``). Sprout's own look while
/// the person's look is not known.
struct HouseholdFace: View {
    /// The person's companion look; `nil` draws Sprout's.
    let look: CompanionAppearance?
    /// Whether it is the person holding this device.
    var isMe = false
    /// Points per pixel.
    var scale: CGFloat = 2

    var body: some View {
        HouseholdCompanionSprite(look: look, isMe: isMe, isActive: false, scale: scale)
    }
}

// MARK: - The page

/// A household page's column: scrolling, 16 points in from the edges, the sections 16 apart, on the dotted page.
struct HouseholdPageColumn<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: FernletFrameRule.sectionSpacing) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
        }
        .scrollBounceBehavior(.basedOnSize)
        .fernletPageBackground()
    }
}

/// A dim note under a section (`nt`).
struct HouseholdNote: View {
    let text: Text
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        text
            .font(FernletFramedFont.note)
            .foregroundStyle(look?.dim ?? WorldPalette.dim)
            .fernletWrappingText()
            .padding(.horizontal, 6)
    }
}

/// A heading in the column (`ct`): Fraunces, centred, a header to VoiceOver.
struct HouseholdHeading: View {
    let text: Text
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        text
            .font(FernletFramedFont.cardTitle)
            .foregroundStyle(look?.text ?? WorldPalette.bark)
            .multilineTextAlignment(.center)
            .fernletWrappingText()
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A paragraph in the column (`b`).
struct HouseholdBody: View {
    let text: Text
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        text
            .font(FernletFramedFont.body)
            .foregroundStyle(look?.dim ?? WorldPalette.dim)
            .fernletWrappingText()
    }
}
