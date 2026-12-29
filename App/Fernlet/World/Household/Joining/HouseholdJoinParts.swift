// HouseholdJoinParts.swift
// Fernlet
//
// The pieces the joining screens are built from, each as the drawings' kit draws it (`household-joining-2c/kit.js`):
// a row's words (`.rt`, `.rd`), a ticked person (`row({ bx, face })`), a choice card (`opt`), an icon and its
// sentence (`ln`), a sheet's scrolling body with its footer at the bottom (`.ft`), and a pair of buttons that
// stack at accessibility sizes (`.two`). At accessibility sizes a row's icon or companion stands above its words
// and every sentence wraps whole words (the AX3 drawings); the switch is one layout over one set of children,
// so nothing is rebuilt. Each row is one stop for VoiceOver.

import FernletLook
import FernletUI
import SwiftUI

/// A row's words: its name, bold or regular, and an optional second line in the dim ink.
struct HouseholdJoinRowWords: View {
    /// The name.
    let title: Text
    /// The second line, if any.
    var detail: Text?
    /// Whether the name is bold (a row with a second line is, as the kit's `.rt.bold`).
    var bold = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            title
                .font(bold ? FernletFramedFont.rowTitleBold : FernletFramedFont.rowTitle)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
            if let detail {
                detail
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The tick box (`.bx`): raised paper, the accent with a check when ticked.
struct HouseholdJoinTickBox: View {
    /// Whether it is ticked.
    let isOn: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        ZStack {
            if isOn { WorldSpriteView(sprite: WorldSprites.check, scale: 2, tint: WorldPalette.onAccent) }
        }
        .frame(width: 26, height: 26)
        .background(isOn ? WorldPalette.accent : WorldPalette.paperLight, in: shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .accessibilityHidden(true)
    }
}

/// The round choice dot (`.dt`): raised paper, the accent inside a ring of paper when picked.
struct HouseholdJoinChoiceDot: View {
    /// Whether it is picked.
    let isOn: Bool

    var body: some View {
        Circle()
            .fill(isOn ? WorldPalette.accent : WorldPalette.paperLight)
            .overlay { if isOn { Circle().strokeBorder(WorldPalette.paperLight, lineWidth: 3).padding(2) } }
            .overlay(Circle().strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .frame(width: 22, height: 22)
            .accessibilityHidden(true)
    }
}

/// A person here with you now (`row({ bx, face, t, d })`): the tick box when they can be asked, their companion,
/// their name and how they stand to you. A button that ticks them; "Rae, Friend, selected" to VoiceOver. Someone
/// who lives here already has no box and is not a button.
struct HouseholdJoinPersonRow: View {
    /// The person.
    let candidate: HouseholdJoinCandidate
    /// Whether they are ticked.
    let isTicked: Bool
    /// Ticks or unticks them.
    let toggle: () -> Void

    var body: some View {
        if candidate.canBeAsked {
            Button(action: toggle) { content }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isTicked ? .isSelected : [])
                .accessibilityIdentifier("household.join.person")
        } else {
            content.accessibilityElement(children: .combine)
        }
    }

    private var content: some View {
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
            HStack(spacing: 12) {
                if candidate.canBeAsked { HouseholdJoinTickBox(isOn: isTicked) }
                HouseholdJoinFaceTile(face: candidate.face)
            }
            HouseholdJoinRowWords(title: Text(verbatim: candidate.face.name), detail: candidate.relation.line)
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

extension HouseholdJoinRelation {
    /// The line under a person's name, or `nil` for none.
    var line: Text? {
        switch self {
        case .friend: Text(HouseholdJoinCopy.friend)
        case .newToThisDevice: Text(HouseholdJoinCopy.newToThisDevice)
        case .livesHere: Text(HouseholdJoinCopy.livesHere)
        case .linked: nil
        }
    }
}

/// A choice card (`opt`): the dot, a bold name and its line, on sage when picked. A button that picks it;
/// "We share most meals, Family, partners, anyone who cooks for each other, selected" to VoiceOver.
struct HouseholdJoinChoiceCard: View {
    /// The choice's name.
    let title: Text
    /// Its line.
    let detail: Text
    /// Whether it is the one picked.
    let isOn: Bool
    /// Picks it.
    let pick: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: pick) {
            AdaptiveStack(spacing: 10, horizontalAlignment: .leading, verticalAlignment: .top) {
                HouseholdJoinChoiceDot(isOn: isOn).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    title.font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                    detail.font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isOn ? WorldPalette.sage : WorldPalette.paperLight, in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A row that says something (`row({ ic, t, d })`): its icon in the sage square, a bold name and its line. One
/// element to VoiceOver ("Kept in sync, Recipes, products, groceries, home gym, the house").
struct HouseholdJoinFactRow: View {
    /// The icon.
    let sprite: WorldSprite
    /// The name.
    let title: Text
    /// Its line.
    let detail: Text

    var body: some View {
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
            HouseholdJoinIconTile(sprite: sprite)
            HouseholdJoinRowWords(title: title, detail: detail)
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// What stands before a line's sentence: a pixel icon, or a person's companion.
enum HouseholdJoinLineIcon {
    /// A pixel icon.
    case sprite(WorldSprite)
    /// A person's companion ("Everyone there sees your name and companion.").
    case face(HouseholdJoinFace)
}

/// An icon and its sentence (`ln`): the icon in a 24-pt column beside the words, above them and a step larger at
/// accessibility sizes (the AX3 drawings). One element to VoiceOver: the sentence.
struct HouseholdJoinLine: View {
    /// The sentence.
    let text: Text
    /// The icon.
    let icon: HouseholdJoinLineIcon
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        AdaptiveStack(spacing: large ? 4 : 11, horizontalAlignment: .leading, verticalAlignment: .top) {
            Group {
                switch icon {
                case .sprite(let sprite): WorldPlaqueIcon(sprite: sprite, scale: large ? 3 : 2)
                case .face(let face): HouseholdJoinCompanion(face: face, scale: large ? 1.8 : 1.2)
                }
            }
            .frame(minWidth: 24, minHeight: 22)
            .accessibilityHidden(true)
            text
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A sheet's body (`.sheet`): the content scrolling under the sheet's header, and the footer at the bottom of the
/// sheet while everything fits, after the content once it does not (the AX3 drawings), never over it.
///
/// With `pinsFooter`, for a list that may be long, the buttons stay at the bottom while the list scrolls; at the
/// accessibility sizes they scroll with it, so they never take the screen.
struct HouseholdJoinSheetBody<Content: View, Footer: View>: View {
    var pinsFooter = false
    @ViewBuilder let content: () -> Content
    @ViewBuilder let footer: () -> Footer
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isPinned: Bool { pinsFooter && !dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    content()
                    if !isPinned {
                        Spacer(minLength: 8)
                        VStack(alignment: .leading, spacing: 12) { footer() }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 20)
                .frame(minHeight: isPinned ? nil : proxy.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isPinned {
                    VStack(alignment: .leading, spacing: 12) { footer() }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(WorldPalette.paper)
                }
            }
        }
    }
}

/// Body copy on paper (`.b`): DM Sans 15 in the ink, whole words.
struct HouseholdJoinBodyText: View {
    /// The words.
    let text: Text

    var body: some View {
        text.font(FernletFramedFont.body).foregroundStyle(WorldPalette.bark).fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A small note (`.nt`): DM Sans 13.5 in the dim ink, whole words.
struct HouseholdJoinNoteText: View {
    /// The words.
    let text: Text

    var body: some View {
        text.font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A title on paper below a picture (`.ht`): Fraunces 30, a heading.
struct HouseholdJoinSheetTitle: View {
    /// The words.
    let text: Text
    /// Centred, as the joined dialog draws it (`mc(ht(…))`).
    var centred = false

    var body: some View {
        text
            .font(FernletFramedFont.sheetTitle)
            .foregroundStyle(WorldPalette.bark)
            .multilineTextAlignment(centred ? .center : .leading)
            .fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A full-width framed button (`btn(…, "go")` for the main answer, `btn(…)` for the other).
struct HouseholdJoinWideButton: View {
    /// The words.
    let title: Text
    /// Whether it is the main answer (the accent).
    var isMain = true
    /// The automation identifier.
    let identifier: String
    /// What it does.
    let action: () -> Void

    var body: some View {
        Button(action: action) { title.frame(maxWidth: .infinity) }
            .buttonStyle(ActionPillButtonStyle(isMain ? .primary : .secondary))
            .accessibilityIdentifier(identifier)
    }
}

/// Two answers side by side (`two(…)`), the way out first, stacked at accessibility sizes or when either word
/// would not fit its half.
struct HouseholdJoinButtonPair: View {
    /// The way out ("Not now", "Cancel").
    let wayOut: Text
    /// The main answer ("Join", "Ask Sam").
    let main: Text
    /// The identifier prefix: `<prefix>.no` and `<prefix>.yes`.
    let identifier: String
    /// The way out's action.
    let onWayOut: () -> Void
    /// The main answer's action.
    let onMain: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(EqualColumnsOrStackLayout(spacing: 10))
        layout {
            HouseholdJoinWideButton(title: wayOut, isMain: false, identifier: identifier + ".no", action: onWayOut)
                .keyboardShortcut(.cancelAction)
            HouseholdJoinWideButton(title: main, identifier: identifier + ".yes", action: onMain)
        }
    }
}

/// The road trip's paper dialog over a dim (``RoadTripDialogFrame``'s look, `b3-leave`), for the ask and the yes:
/// a short dialog keeps its own height, a long one (accessibility sizes) stops at the screen and scrolls inside,
/// where a fixed-size one would run off both edges. One layout either way, so nothing is rebuilt.
struct HouseholdJoinDialogFrame<Content: View>: View {
    /// VoiceOver's escape.
    let onCancel: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            HouseholdJoinCappedHeight {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) { content() }
                        .fernletWrappingText()
                        .padding(22)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .frame(maxWidth: 400)
            .background(WorldPalette.paper, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 3))
            .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 4) }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
        .accessibilityAction(.escape, onCancel)
    }
}

/// Fits its one child between its ideal height and what is offered: a short dialog keeps its height, a long one
/// takes what there is and scrolls inside.
struct HouseholdJoinCappedHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let ideal = child.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, proposal.height ?? .infinity))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let child = subviews.first else { return }
        child.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
