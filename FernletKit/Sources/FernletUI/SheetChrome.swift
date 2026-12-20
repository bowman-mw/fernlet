//
//  SheetChrome.swift
//  FernletUI
//
//  The canonical three-slot sheet chrome and the destructive token from the 2026-08-21
//  redesign (design canvas artboards 2a/2b). One rule for every sheet: Cancel top-left
//  when a draft can be lost, Done top-right to dismiss or commit in place, Save
//  bottom-right (``SheetSaveBar``) only when a draft is being committed. The
//  bottom-right moss "Done" pill is retired everywhere.
//

import SwiftUI

/// The pinned header of every Fernlet sheet: an optional Cancel/Done control row above a
/// left-aligned serif title block (2026-08-21 template, artboard 2a).
///
/// Three slots, one rule, all sheets: **Cancel top-left** when a draft can be lost, **Done
/// top-right** to dismiss or commit in place, **Save bottom-right** (``SheetSaveBar``) only when
/// a draft is being committed. A read-only sheet passes `onDone` alone — Done is the whole exit.
/// A single-control adjustment sheet (Water) passes both — Done commits, Cancel reverts. A draft
/// sheet passes `onCancel` alone and keeps its ``SheetSaveBar`` (or adopts the header through
/// `fernletDraftGuard(isDirty:title:subtitle:onDismiss:)`, which wires Cancel to the discard
/// prompt).
///
/// The title is Fraunces SemiBold 28 (``FernletTextRole/displayMedium``) with an optional
/// one-line Instrument Serif italic subtitle — never two lines, and the first thing to go at
/// accessibility text sizes (the template's AX rule). The 36pt ``ScreenHeader`` treatment belongs
/// to tab roots and pushed pages only, never to a sheet.
///
/// Place it as the first child of the sheet's outer `VStack`, above the scroll surface: content
/// scrolls, the header does not. The `accessory` slot replaces Cancel in the leading position for
/// sheets that lead with information instead (the Customize sheet's coin balance) — a balance is
/// information, not an action, so it never takes the trailing slot that dismisses the sheet.
///
/// Localization: the localizing initializers harvest title/subtitle literals into the calling
/// target's string catalog (every sheet lives in the app target). The "Cancel"/"Done" control
/// labels are package literals resolved against `Bundle.main` — the app catalog carries both keys
/// (the ``SheetCancelBar`` / `keyboardDoneToolbar()` precedent; do not prune them). The
/// `sheet.cancel` / `sheet.done` accessibility identifiers are test tokens and stay English.
public struct SheetHeader<Accessory: View>: View {
    /// Resolved at init so the body never branches on which initializer built it.
    var title: Text
    /// The title's words, for a title with a word too wide for the sheet at the largest text sizes: it draws
    /// smaller there rather than break (``SwiftUICore/View/shrinksToWholeWords(_:font:beside:alignment:)``).
    var titleWords: String?
    var subtitle: Text?
    /// One-line context label rendered *above* the title (artboard 1d's "Daily movement · day 1").
    /// Small moss label face; nil for the common eyebrow-less sheet.
    var eyebrow: Text?
    /// Reverts/dismisses without committing. Nil hides the leading Cancel slot.
    var onCancel: (() -> Void)?
    /// Dismisses a read-only sheet, or commits an in-place edit. Nil hides the trailing slot.
    var onDone: (() -> Void)?
    /// Fades and disables Done while a commit would be invalid — opacity, never a color change.
    var doneDisabled: Bool
    /// Fades and disables Cancel while a commit is in flight that closing could not stop (the
    /// recovery-code save, state-map risk `recovery-code-sheet#0`) — opacity, never a color change.
    var cancelDisabled: Bool
    /// Leading informational content shown when there is no Cancel (e.g. a coin balance).
    var accessory: Accessory
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// World build: the framed look's sheet (b1-frame-sheet): paper, ink title, a plain DM Sans subtitle.
    @Environment(\.fernletFramedLook) private var look
    /// What the companion does on this sheet's title line, when the sheet asked for it.
    @Environment(\.fernletSheetCompanion) private var companion
    /// Draws that companion (the app's pixel painter).
    @Environment(\.fernletSheetCompanionRenderer) private var companionRenderer

    /// The full-slot initializer. Prefer the `Accessory == EmptyView` conveniences below unless
    /// the sheet genuinely leads with information.
    public init(
        title: Text,
        subtitle: Text? = nil,
        eyebrow: Text? = nil,
        onCancel: (() -> Void)? = nil,
        onDone: (() -> Void)? = nil,
        doneDisabled: Bool = false,
        cancelDisabled: Bool = false,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.subtitle = subtitle
        self.eyebrow = eyebrow
        self.onCancel = onCancel
        self.onDone = onDone
        self.doneDisabled = doneDisabled
        self.cancelDisabled = cancelDisabled
        self.accessory = accessory()
    }

    /// This header, drawing its title smaller where a word of `words` is wider than the sheet.
    /// - Parameter words: The title's text as it is drawn; nil leaves the header as it is.
    public func keepingTitleWhole(_ words: String?) -> Self {
        var header = self
        header.titleWords = words
        return header
    }

    public var body: some View {
        if let look {
            framedBody(look)
        } else {
            standardBody
        }
    }

    /// The framed look's sheet top (`b1-frame-sheet` draft 3, `.sht3`): Cancel top left and Done top
    /// right, then the title inside the sheet in Fraunces 30, on the sheet's paper. It also asks for the
    /// sheet's paper and corners and hides the system grabber (where the presenter has not asked for
    /// it); ``SwiftUI/View/fernletSheet()`` at the sheet's root adds full height, the ink top edge and
    /// the wooden grabber above this header.
    private func framedBody(_ look: FernletFramedLook) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if hasControlRow {
                controlRow
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
            }
            VStack(alignment: .leading, spacing: 4) {
                if let eyebrow { eyebrowText(eyebrow, color: look.link, font: FernletFramedFont.noteBold) }
                titleLine(look: look)
                if let subtitle, !dynamicTypeSize.isAccessibilitySize {
                    subtitleText(subtitle, color: look.dim, font: FernletFramedFont.body, italic: false)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, hasControlRow ? 4 : 14)
        }
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.paper)
        .modifier(FernletSheetPresentationChrome(fallbackIndicator: nil))
    }

    /// The eyebrow above the title, read first of the three header texts.
    private func eyebrowText(_ eyebrow: Text, color: Color, font: Font) -> some View {
        eyebrow
            .font(font)
            .foregroundStyle(color)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilitySortPriority(12)
    }

    /// The title, and at its right end the companion when the sheet asked for one and the top right corner
    /// is free (no Done there for it to touch). It stands on the title's baseline and takes no height of its
    /// own, so the header is as tall with it as without. Decoration: a sheet never shows one of its lines.
    @ViewBuilder
    private func titleLine(look: FernletFramedLook) -> some View {
        if let companion, let companionRenderer, onDone == nil {
            HStack(alignment: .lastTextBaseline, spacing: 10) {
                titleText(look: look)
                Spacer(minLength: 0)
                companionRenderer.render(companion)
                    .fixedSize()
                    .frame(height: 0, alignment: .bottom)
                    .alignmentGuide(.lastTextBaseline) { $0[.bottom] }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else {
            titleText(look: look)
        }
    }

    /// The framed title: Fraunces 30 in the look's ink, the sheet's h1.
    private func titleText(look: FernletFramedLook) -> some View {
        title
            .foregroundStyle(look.text)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
            .fixedSize(horizontal: false, vertical: true)
            .shrinksToWholeWords(titleWords, font: FernletFramedFont.sheetTitle)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHeading(.h1)
            .accessibilitySortPriority(11)
    }

    /// The one-line subtitle, last of the header texts.
    private func subtitleText(_ subtitle: Text, color: Color, font: Font, italic: Bool) -> some View {
        subtitle
            .font(font)
            .italic(italic)
            .foregroundStyle(color)
            .lineLimit(1)
            .accessibilitySortPriority(10)
    }

    private var standardBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            if hasControlRow { controlRow }
            if let eyebrow {
                eyebrow
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(Color.moss)
                    // One line, except at accessibility sizes: at AX5 the guided plan's
                    // "Daily Movement · Day 2" read "Daily Movement · D…".
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    // Above the title in the same raised band — see the title's note below.
                    .accessibilitySortPriority(12)
            }
            title
                .foregroundStyle(look?.text ?? Color.bark)
                // Two lines, lifted at accessibility sizes as ``ScreenHeader``'s are: the audit
                // reported every sheet title that carried the limit there as text that may clip.
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .shrinksToWholeWords(titleWords, font: .fernlet(.displayMedium))
                // The sheet's own title — the top of its Headings rotor, same level as
                // ``ScreenHeader``. No `.combine` above it to discard the trait, unlike
                // ``ScreenHeader``, so it applies directly to the title `Text`.
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(.h1)
                // Read ahead of the control row above it (review §4.3(a)). In layout order Cancel
                // and Done come first, so a sheet used to open with "Cancel, button" and the user
                // had to swipe past the way out before learning what they were in. Sort priority
                // orders siblings within this `VStack` (default 0, higher first), so the three
                // header texts keep their designed order — eyebrow, title, subtitle — and the
                // controls follow them. One place, all 16 ``SheetHeader`` sites.
                //
                // BE HONEST ABOUT WHAT THIS CHANGES. It is not a no-op: it relocates the effective
                // first element of every sheet in the app, and where VoiceOver puts its cursor on
                // presentation follows reading order. The direction is the reviewed one and the
                // blast radius is one component, but it is UNVERIFIED at runtime — XCUITest's
                // element enumeration reflects the view hierarchy, not VoiceOver's sorted
                // traversal, so the probe used for the rest of this batch demonstrably cannot see
                // the difference (it still lists Cancel first). This awaits a manual VoiceOver pass.
                .accessibilitySortPriority(11)
            if let subtitle, !dynamicTypeSize.isAccessibilitySize {
                subtitle
                    .font(.fernlet(.bodySmall))
                    .italic(look == nil)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .lineLimit(1)
                    // Last of the three header texts, still ahead of the controls.
                    .accessibilitySortPriority(10)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look?.paper ?? Color.parchment)
    }

    /// Whether anything occupies the control row — an empty row would just push the title down.
    private var hasControlRow: Bool {
        onCancel != nil || onDone != nil || Accessory.self != EmptyView.self
    }

    /// Cancel (or the accessory) leading, Done trailing; both controls hold a 44pt target while
    /// drawing at text size.
    private var controlRow: some View {
        HStack(alignment: .center, spacing: 12) {
            if let onCancel {
                // `FernletUICopy`, not a literal: a LocalizedStringKey written inside this package
                // resolves against Bundle.main and never sees the module's catalog (§4.0).
                Button(FernletUICopy.cancel, action: onCancel)
                    .font(look == nil ? .custom(FernletFontName.dmSansMedium, size: 16, relativeTo: .body)
                                      : FernletFramedFont.sheetControl)
                    .foregroundStyle((look?.dim ?? Color.slate).opacity(cancelDisabled ? 0.45 : 1))
                    .buttonStyle(.plain)
                    .disabled(cancelDisabled)
                    .fernletTapTarget()
                    // T2-19 (Full Keyboard Access): Escape leaves the sheet. The escape hatch is
                    // the one control a keyboard-only user must always be able to reach without
                    // tabbing through the whole form.
                    //
                    // SCOPE OF THE UNIQUENESS CLAIM, precisely: one *presented sheet* never carries
                    // two Cancels — `fernletDraftGuard(showsCancelBar:)` exists to stop that, and
                    // two `sheet.cancel` identifiers already break the UI tests. It does NOT follow
                    // that only one claimant exists in the window: a sheet that presents another
                    // sheet (MoveView presents WorkoutSuggestionSheet, which draws its own chrome)
                    // has a claimant in each. SwiftUI resolves that the way it resolves any
                    // shortcut collision — the frontmost presentation wins — which is the behaviour
                    // a user wants from Escape anyway, but it is a resolution, not an absence.
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("sheet.cancel")
            } else {
                accessory
            }
            Spacer(minLength: 0)
            if let onDone {
                Button(FernletUICopy.done, action: onDone)
                    .font(look == nil ? .custom(FernletFontName.dmSansMedium, size: 16, relativeTo: .body)
                                      : FernletFramedFont.button)
                    .foregroundStyle((look?.link ?? Color.moss).opacity(doneDisabled ? 0.45 : 1))
                    .buttonStyle(.plain)
                    .disabled(doneDisabled)
                    .fernletTapTarget()
                    .accessibilityIdentifier("sheet.done")
            }
        }
        .frame(maxWidth: .infinity)
    }
}

public extension SheetHeader where Accessory == EmptyView {
    /// The localizing initializer — the common case where both halves are authored copy.
    init(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey? = nil,
        onCancel: (() -> Void)? = nil,
        onDone: (() -> Void)? = nil,
        doneDisabled: Bool = false,
        cancelDisabled: Bool = false
    ) {
        self.init(
            title: Text(title),
            subtitle: subtitle.map { Text($0) },
            onCancel: onCancel,
            onDone: onDone,
            doneDisabled: doneDisabled,
            cancelDisabled: cancelDisabled
        ) { EmptyView() }
    }

    /// The `Text`-taking initializer, for a title or subtitle that is runtime data (a recipe
    /// name) or package-resolved copy. `Text` is not expressible by a string literal, so this
    /// overload can never steal a call site that meant to localize.
    init(
        title: Text,
        subtitle: Text? = nil,
        eyebrow: Text? = nil,
        onCancel: (() -> Void)? = nil,
        onDone: (() -> Void)? = nil,
        doneDisabled: Bool = false,
        cancelDisabled: Bool = false
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            eyebrow: eyebrow,
            onCancel: onCancel,
            onDone: onDone,
            doneDisabled: doneDisabled,
            cancelDisabled: cancelDisabled
        ) { EmptyView() }
    }
}

// MARK: - Destructive token (artboard 2b)

/// The one full-width destructive control style: terracotta ink and glyph on a terracotta-tinted
/// card (XCUT-21).
///
/// One style replaces five ad-hoc treatments. Terracotta, not system red, so it survives dark
/// mode; ``SwiftUICore/Color/terracottaInk`` on a 12% terracotta fill measures 6.0:1 in light mode. The
/// disabled state drops the fill to 6% and the ink to taupe — **opacity, never a red error**.
///
/// ```swift
/// Button { confirmDelete = true } label: {
///     Label("Delete recipe", systemImage: "trash")
/// }
/// .buttonStyle(DestructiveCardButtonStyle())
/// ```
///
/// Division of labor across the destructive vocabulary: chips that destroy (Block, End activity)
/// take ``ChipButtonStyle`` with `destructive: true`; full-width actions take this style; **solid
/// terracotta is reserved for the confirm button inside a confirmation alert** — the one place a
/// destructive action should be the loudest thing on screen, and the one place the keep-it button
/// is guaranteed to render beside it. Never present a solid-terracotta button outside an alert.
///
/// At accessibility sizes the glyph holds its size while the label grows and wraps, so a
/// destructive control is still identifiable when the text is too big to scan (2b·AX3).
public struct DestructiveCardButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        Card(configuration: configuration)
    }

    /// Nested so the style can read `isEnabled` — a `ButtonStyle` itself has no environment.
    private struct Card: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            return configuration.label
                .labelStyle(FixedGlyphLabelStyle())
                .multilineTextAlignment(.center)
                .foregroundStyle(isEnabled ? Color.terracottaInk : Color.softTaupe)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Color.terracotta.opacity(isEnabled ? 0.12 : 0.06), in: shape)
                .contentShape(shape)
                .opacity(configuration.isPressed ? 0.78 : 1.0)
        }
    }
}

/// Keeps a destructive control's glyph at a fixed size while its title scales with Dynamic Type
/// (2b·AX3: "the glyph holds while the label grows").
///
/// Private to the token: ordinary labels should scale whole. The fixed 17pt semibold glyph
/// renders in a ~26pt box beside the design-system label face.
private struct FixedGlyphLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon
                .font(.system(size: 17, weight: .semibold))
            configuration.title
                .font(.fernlet(.label))
        }
    }
}
