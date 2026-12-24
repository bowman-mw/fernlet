import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// The shares waiting behind the Food page's row, and what its two buttons do.
struct SharedRecipesWaiting {
    /// How many shares wait; the row shows only above 0.
    var count: Int
    /// "Review": the root opens the newest waiting share's review.
    var onReview: () -> Void
    /// The person confirmed "Remove": the root removes every waiting share.
    var onRemove: () -> Void
    /// Nothing waits.
    static let none = SharedRecipesWaiting(count: 0, onReview: {}, onRemove: {})
}

/// The waiting-shares row's words, each a key of the app's own string catalog.
nonisolated enum SharedRecipesWaitingCopy {
    /// "2 shared recipes waiting", or "1 shared recipe waiting": the catalog carries the one and other
    /// forms of this counted key.
    static func title(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("\(count) shared recipes waiting")
    }

    /// "Left open earlier": the line under the title.
    static let detail = LocalizedStringResource("Left open earlier")
}

/// The Food page's one quiet row for shared recipes whose review was left open when the app was closed
/// (owner's pick "A: compact row", 2026-12-03). A review left open no longer opens by itself at the next
/// launch: it waits here, however many there are.
///
/// A small share sprite, "2 shared recipes waiting" over "Left open earlier", then Review and a small ✕
/// at the trailing edge. It is drawn as a notice-sized piece (paper in the 2-pt ink frame, no shadow), so
/// it stays quieter and shorter than the cooking card above it. The ✕ only asks: the page shows the
/// "Remove 2 shared recipes?" question and removes nothing until that is confirmed.
///
/// The words and the two controls are one set of children in a `WholeWordsLayout`, so the controls drop
/// to a line of their own at accessibility text sizes, and wherever a word would break beside them,
/// without the accessibility audit losing track of them.
struct SharedRecipesWaitingRow: View {
    /// How many shares wait.
    let count: Int
    /// "Review" was tapped.
    var onReview: () -> Void
    /// The ✕ was tapped. The page asks its question before anything is removed.
    var onAskToRemove: () -> Void

    /// The World's framed look; nil draws the plain row.
    @Environment(\.fernletFramedLook) private var look
    /// The person's text size: the controls take their own line at accessibility sizes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The share sprite's box.
    private static let iconSize: CGFloat = 30
    /// The gap between the sprite's box and the words.
    private static let iconGap: CGFloat = 8

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        WholeWordsLayout(spacing: 2, wordsGap: 10, stacks: stacked) {
            words
                .keepsWholeWords(measuredWords, font: titleFont, beside: Self.iconSize + Self.iconGap)
            reviewButton
            removeButton
        }
        // The frame rule: the sprite's tile sits bare inside this row's own frame.
        .environment(\.fernletInFramedSection, true)
        // The ✕ keeps a 44-pt target around a small glyph, so the trailing edge needs little of its own.
        .padding(EdgeInsets(top: stacked ? 10 : 6, leading: 12, bottom: 6, trailing: 2))
        .fernletFrameRulePiece(.note, fill: look?.paper ?? Color.cream, cornerRadius: 10)
        // The identifiers of the two buttons stay their own: the row holds them, it does not replace them.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("food.sharedWaiting.row")
    }

    /// The share sprite beside the title and its detail; the two lines read as one element.
    private var words: some View {
        HStack(spacing: Self.iconGap) {
            FernletIconTile(size: Self.iconSize) {
                WorldSpriteView(sprite: WorldSprites.share, scale: 2, tint: look?.text ?? Color.bark)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(SharedRecipesWaitingCopy.title(count))
                    .font(titleFont)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                Text(SharedRecipesWaitingCopy.detail)
                    .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.rowDetail)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// The title's font, which is also the one the layout measures the words in.
    private var titleFont: Font {
        look == nil ? .fernlet(.label) : FernletFramedFont.bodyBold
    }

    /// The title and the detail as they are drawn, for the layout to find the widest word that can't break.
    private var measuredWords: String {
        [AddressedCopy.plain(SharedRecipesWaitingCopy.title(count)), AddressedCopy.plain(SharedRecipesWaitingCopy.detail)]
            .joined(separator: " ")
    }

    /// Review: the root opens the newest waiting share's review. A small secondary pill, so the page's
    /// one primary stays "Log a meal"; it keeps a 44-pt target.
    private var reviewButton: some View {
        Button("Review", action: onReview)
            .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
            .accessibilityIdentifier("food.sharedWaiting.review")
    }

    /// The small ✕: asks to remove every waiting share. The pixel ✕ inside a 44-pt target.
    private var removeButton: some View {
        Button(action: onAskToRemove) {
            FernletIcon(.close, scale: 2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fernletIconButton("Remove waiting shared recipes")
        .accessibilityIdentifier("food.sharedWaiting.remove")
    }
}
