// GuidedEditorSupersetViews.swift
// Fernlet
//
// Supersets, step 3 (2026-12-21): the small pieces ``GuidedWorkoutEditorSheet`` draws for a superset — the
// link control between two cards, the group's header and the bracket down its leading edge. The rules live
// in ``GuidedEditorSupersets``.

import SwiftUI
import FernletDomainModel
import FernletUI

/// Where one editor row sits in its superset: the group's letter and whether the row opens or closes it.
struct GuidedEditorGroupPosition: Equatable {
    /// The group's letter ("A").
    let label: String
    /// The group's first member: it carries the header and the round's rest.
    let isFirst: Bool
    /// The group's last member: no switch after it, and the bracket ends with it.
    let isLast: Bool

    /// The position of row `index` among `groups`, or nil when the row is in none.
    static func of(_ index: Int, in groups: [WorkoutSupersets.Group]) -> GuidedEditorGroupPosition? {
        guard let group = groups.first(where: { $0.members.contains(index) }) else { return nil }
        return GuidedEditorGroupPosition(label: group.label, isFirst: group.members.first == index,
                                         isLast: group.members.last == index)
    }
}

/// The control between two neighbouring editor cards: "Superset with next" when they are apart, or a
/// "Superset" caption with "Unlink" when they are one group.
///
/// VoiceOver hears both exercises ("Superset Leg extension with Leg curl"); Voice Control answers to the
/// visible words. Linking is disabled, and faded, when the merged group would be too big.
struct GuidedEditorLinkControl: View {
    let isLinked: Bool
    let canLink: Bool
    /// The upper card's drawn name.
    let firstName: String
    /// The lower card's drawn name.
    let nextName: String
    let onLink: () -> Void
    let onUnlink: () -> Void
    /// World build (`b3-guided-editor`): the look's link ink and fonts.
    @Environment(\.fernletFramedLook) private var look

    private var ink: Color { look?.link ?? Color.mossInk }
    private var font: Font { look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl }

    var body: some View {
        HStack(spacing: 8) {
            if isLinked {
                Label { Text("Superset", comment: "Plan editor: caption between two exercises done as a superset") } icon: {
                    Image(systemName: "link").accessibilityHidden(true)
                }
                .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.note)
                .foregroundStyle(look?.dim ?? Color.slate)
                Spacer(minLength: 8)
                Button(action: onUnlink) {
                    HStack(spacing: 6) {
                        unlinkGlyph
                        Text("Unlink", comment: "Plan editor: split a superset between these two exercises")
                            .fernletWrappingText()
                    }
                    .font(font)
                    .foregroundStyle(ink)
                }
                .buttonStyle(.plain)
                .fernletTapTarget()
                .accessibilityLabel(Text("Unlink \(firstName) and \(nextName)", comment: "Spoken name of the plan editor's Unlink button; the arguments are the two exercises"))
                .accessibilityInputLabels([Text("Unlink")])
                .accessibilityIdentifier("workout.editor.unlink")
            } else {
                linkButton
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var linkButton: some View {
        Button(action: onLink) {
            HStack(spacing: 6) {
                Image(systemName: "link").accessibilityHidden(true)
                Text("Superset with next", comment: "Plan editor: do this exercise and the next one as a superset")
                    .fernletWrappingText()
            }
            .font(font)
            .foregroundStyle(ink)
            .opacity(canLink ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .disabled(!canLink)
        .fernletTapTarget()
        .accessibilityLabel(Text("Superset \(firstName) with \(nextName)", comment: "Spoken name of the plan editor's Superset with next button; the arguments are the two exercises"))
        .accessibilityInputLabels([Text("Superset with next"), Text("Superset")])
        .accessibilityIdentifier("workout.editor.link")
    }

    /// A link with a slash across it: SF Symbols has no `link.slash`.
    private var unlinkGlyph: some View {
        ZStack {
            Image(systemName: "link")
            Image(systemName: "line.diagonal")
        }
        .accessibilityHidden(true)
    }
}

/// The header over a superset's first card: "Superset A".
struct GuidedEditorGroupHeader: View {
    let label: String
    /// World build (`b3-guided-editor`): the look's section label.
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if look != nil {
            SectionLabel("Superset \(label)")
        } else {
            Text("Superset \(label)", comment: "Plan editor: header over exercises done as one superset; the argument is the group's letter, e.g. A")
                .font(.fernlet(.labelSmall)).tracking(0.6)
                .foregroundStyle(Color.mossInk)
                .textCase(.uppercase)
        }
    }
}

/// A superset member's bracket: the content inset from the leading edge, with an accent bar down it. A
/// member before the group's last stretches the bar over the gap to the next card, so the group reads as one.
struct GuidedEditorGroupBracket: ViewModifier {
    let position: GuidedEditorGroupPosition?
    /// The gap between editor rows the bar bridges.
    let gap: CGFloat
    /// World build (`b3-guided-editor`): the look's accent.
    @Environment(\.fernletFramedLook) private var look

    func body(content: Content) -> some View {
        if let position {
            content
                .padding(.leading, 12)
                .overlay(alignment: .topLeading) {
                    // Only the group's two ends are rounded: a member's bar meets the next member's square
                    // on, or the two round caps leave a notch in the line.
                    UnevenRoundedRectangle(topLeadingRadius: position.isFirst ? 2 : 0,
                                           bottomLeadingRadius: position.isLast ? 2 : 0,
                                           bottomTrailingRadius: position.isLast ? 2 : 0,
                                           topTrailingRadius: position.isFirst ? 2 : 0)
                        .fill(look?.accent ?? Color.moss)
                        .frame(width: 4)
                        .padding(.bottom, position.isLast ? 0 : -gap)
                        .accessibilityHidden(true)
                }
        } else {
            content
        }
    }
}
