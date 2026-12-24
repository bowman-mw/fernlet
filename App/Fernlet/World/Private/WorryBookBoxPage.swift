import FernletLook
import FernletUI
import PrivateMemoryStore
import SwiftUI

/// Page 2 of the Worry box book, "In the box" (owner, 2026-12-02): the explanation line, then the worries the
/// box is keeping, newest first, each a small framed slip; a framed note when there are none; and the
/// "Released." strip with "Keep it" pinned at the foot while a release can still be undone.
///
/// The page owns nothing: the list, the release in flight, the undo window and its announcement are
/// ``WorryBoxView``'s, above the book, so turning to page 1 and back changes none of them. The list is lazy:
/// the box holds up to 500 worries, and a turning leaf draws this page a second time.
struct WorryBookBoxPage: View {
    /// The kept worries to list, newest first (already without one waiting out its "Keep it" window).
    let worries: [WorryNarrative]
    /// The worry whose ember is lifting, or nil.
    let releasingID: UUID?
    /// Whether that ember has been sent on its way up.
    let emberLifted: Bool
    /// The gentle line shown when a release did not land, already in the reader's language.
    let error: String?
    /// Whether a released worry is waiting out its "Keep it" window.
    let showsKeepIt: Bool
    /// VoiceOver's focus on "Keep it", set as the strip arrives.
    let keepItFocus: AccessibilityFocusState<Bool>.Binding
    let onRelease: (WorryNarrative) -> Void
    let onKeep: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // The page lets its foot scroll away at the accessibility text sizes. The strip is the only way back
        // from a permanent delete, so there it is pinned under the page instead.
        let pinsStripHere = typeSize.isAccessibilitySize
        VStack(spacing: 0) {
            PrivateBookPage(title: Text("Worry box"), detail: Text(WorryBookCopy.inTheBox)) {
                explanation
                if let error {
                    Text(verbatim: error)
                        .font(PassportBookType.body)
                        .foregroundStyle(Color.terracottaInk)
                        .fernletWrappingText()
                }
                if worries.isEmpty {
                    WorryBookEmptyNote()
                } else {
                    slips
                }
            } foot: {
                if showsKeepIt, !pinsStripHere { keepItStrip }
            }
            if showsKeepIt, pinsStripHere {
                // The page's own side and bottom padding.
                keepItStrip.padding(EdgeInsets(top: 0, leading: 23, bottom: 12, trailing: 12))
            }
        }
    }

    /// "Worries you've set down…": what the box does and what releasing means.
    private var explanation: some View {
        Text("Worries you've set down. The box keeps them — releasing one lets it go for good.")
            .font(PassportBookType.rowSmall)
            .foregroundStyle(PassportBookPalette.dim)
            .fernletWrappingText()
            // The screen's test anchor, on words that are on this page whatever the box holds.
            .accessibilityIdentifier("screen.worryBox")
    }

    /// The slips, newest first. A released one leaves upward and the rest close the gap.
    private var slips: some View {
        LazyVStack(alignment: .leading, spacing: 9) {
            ForEach(worries) { worry in
                WorryBookSlip(worry: worry, isReleasing: releasingID == worry.id, emberLifted: emberLifted) {
                    onRelease(worry)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: 0.45), value: worries.count)
    }

    /// The "Released. Keep it" strip: the whole undo window, and the only thing standing between a tap and a
    /// permanent delete.
    private var keepItStrip: some View {
        WorryBookRowLayout {
            Text("Released.")
                .font(PassportBookType.rowName)
                .foregroundStyle(PassportBookPalette.text)
            Button(action: onKeep) {
                Text(WorryBookCopy.keepIt)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
            .modifier(WorryBookKeepItFocus(focus: keepItFocus))
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .privateBookNote()
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// One kept worry on the Worry box book's second page: a small framed slip of paper with the pixel box, the
/// worry's own words in full, when it was set down, and "Release this worry".
///
/// While its release plays, the words dim under a warm ember that rises and fades, and "letting it go…"
/// stands where the button was. The slip changes nothing itself: ``WorryBoxView`` runs the release.
struct WorryBookSlip: View {
    let worry: WorryNarrative
    /// Whether this worry's ember is lifting.
    let isReleasing: Bool
    /// Whether the ember has been sent on its way up.
    let emberLifted: Bool
    let onRelease: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// How much of the release button's 44 pt target reaches into the slip's own padding, above and below
    /// it. None at the accessibility text sizes, where its words can be taller than the target.
    private var targetTuck: CGFloat { typeSize.isAccessibilitySize ? 0 : 8 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 7) {
                WorldSpriteView(sprite: WorryBookSprites.box, scale: 2, tint: PassportBookPalette.text)
                    .padding(.top, 2)
                Text(verbatim: worry.text)
                    .font(PassportBookType.body)
                    .foregroundStyle(PassportBookPalette.text)
                    .fernletWrappingText()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .opacity(isReleasing ? 0.3 : 1)
            WorryBookRowLayout {
                Text(WorryBookCopy.setDown(worry.createdAt.formatted(.relative(presentation: .named, unitsStyle: .wide))))
                    .font(PassportBookType.rowSmall)
                    .foregroundStyle(PassportBookPalette.dim)
                if isReleasing {
                    lettingGo
                } else {
                    releaseButton
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .privateBookNote(slip: true)
        // The slip lifts away like an ember on release: a warm ember rises out of it and fades.
        .overlay {
            if isReleasing { ember }
        }
    }

    /// "Release this worry", in the page's moss with the pixel arrow. A full-height target for a permanent
    /// action; it reaches into the slip's own padding, so the slip stays a slip.
    private var releaseButton: some View {
        Button(action: onRelease) {
            HStack(spacing: 5) {
                WorldSpriteView(sprite: WorryBookSprites.up, scale: 2, tint: PassportBookPalette.moss)
                Text("Release this worry")
                    .font(PassportBookType.rowLink)
                    .foregroundStyle(PassportBookPalette.moss)
            }
        }
        .buttonStyle(.plain)
        .fernletTapTarget(minWidth: 0)
        .padding(.vertical, -targetTuck)
        .accessibilityLabel("Release this worry")
    }

    /// "letting it go…", where the button was, as tall as the button so the slip keeps its height.
    private var lettingGo: some View {
        Text("letting it go…")
            .font(PassportBookType.rowLink)
            // Text ink, not the goldenrod accent (2.22:1).
            .foregroundStyle(Color.goldenrodInk)
            .fernletWrappingText()
            .frame(minHeight: 44 - 2 * targetTuck)
    }

    /// The ember: a small warm glow that starts just under the slip's middle and rises out of it, fading.
    private var ember: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [Color.goldenrod, Color.goldenrod.opacity(0)],
                    center: .center, startRadius: 0, endRadius: 14
                )
            )
            .frame(width: 22, height: 22)
            .offset(y: emberLifted ? -66 : 6)
            .opacity(emberLifted ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The empty box's note on the Worry box book's second page: the pixel box, "The box is empty right now." and
/// a line that says it is a good thing. Also what a decoy sees until something is written.
struct WorryBookEmptyNote: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            WorldSpriteView(sprite: WorryBookSprites.box, scale: 3, tint: PassportBookPalette.text)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text("The box is empty right now.")
                    .font(PrivateBookType.noteTitle)
                    .foregroundStyle(PassportBookPalette.text)
                    .fernletWrappingText()
                Text(WorryBookCopy.emptyDetail)
                    .font(PassportBookType.rowSmall)
                    .foregroundStyle(PassportBookPalette.dim)
                    .fernletWrappingText()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .privateBookNote()
    }
}
