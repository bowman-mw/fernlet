import FernletLook
import FernletUI
import SwiftUI

/// The frame every World panel opens in (designs `b1-frame-root`, draft 3, `b1-frame-push` and
/// `b1-frame-keyboard`, draft 2, approved 2026-10-23): it covers the whole screen, status bar and item
/// bar included, with a wooden title plate under the iOS status bar (the panel's pixel icon, its
/// Fraunces title and a 44-pt ✕) and the page below on parchment with a faint dot grid. Closing returns
/// to the map; there's no switching panels from inside one.
///
/// **Going deeper.** A page pushed inside the panel's stack with `fernletPushedPage(_:)` keeps this
/// plate: its Back (arrow and the name of the page it returns to, Batch 2's 7-pt gap and 13-pt end) takes
/// the icon's place, its title takes the panel's, and the ✕ stays. The plate learns of pushes through
/// `FernletPlateNavigation`, which it owns and hands down. Swipe from the left edge still goes back.
///
/// **The keyboard.** The plate stays put and the page ends at the keyboard's top, so a pinned save bar
/// rides above the keyboard and nothing hides behind it.
///
/// **The seam.** Every panel goes through this one view, so a revision of the frame lands here and
/// nowhere else. A frame opened over a page of its own panel can put a Back in the icon's place
/// (`backTitle`, `b4-mem-solo-open`'s "‹ Album"). A page that edits something (Arrange Today) names itself and
/// closes with Done instead of ✕ (design `b1-today-editor`).
///
/// VoiceOver lands on the title when a panel opens and again when a page is pushed or popped, so it
/// hears the screen's name first (the approved frame's accessibility note).
///
/// **Sprout** (Game feel item 1, approved 2026-12-02) stands on the plate beside the ✕ at the map's size
/// (``WorldPlateSprout``), its feet on the plate's dark edge and its leaf rising into the wood above the row, so
/// the plate is no taller for it. Its line hangs under the plate over the page's top right corner, takes no
/// touches and moves nothing. A frame with an icon of its own (the map intro) has no Sprout.
struct WorldPanelFrame<Content: View>: View {
    let panel: WorldPanel
    /// The title on the plate, when it is not the panel's own (Arrange Today).
    var title: String? = nil
    /// The plate's icon, when it is not the panel's own (the map intro's pin, `b1-loc-intro`).
    var icon: WorldSprite? = nil
    /// Whether the plate closes with ✕ (back to the map) or Done (an editor).
    var closesWithDone = false
    /// Whether the wooden plate shows (false while the disposable camera fills the screen).
    var showsPlate = true
    /// A Back in the icon's place at the root, for a frame opened over a page of its own panel (a "Just
    /// you" set over the Album, `b4-mem-solo-open`; a wall photo, `ref-wall-photo`): the name of the page it
    /// returns to, drawn whatever the title's length (the arrow alone only at accessibility sizes).
    var backTitle: String? = nil
    /// What that Back does (close this frame); the Back shows only when both are set.
    var onBack: (() -> Void)? = nil
    let onClose: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.worldTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.fontResolutionContext) private var fontContext
    /// The plate's width, measured: what Back's word and the title share (``WorldPlateFit``).
    @State private var plateWidth: CGFloat = 0
    /// The wood App colors chose: the plate stays on screen while App colors is open, so it reads the
    /// choice from the environment to be redrawn by a pick.
    @Environment(\.worldAppColors) private var appColors
    /// Which iPhone Duo screen this is; the iPhone layout everywhere else.
    @Environment(\.duoLayout) private var duo
    @AccessibilityFocusState private var isTitleFocused: Bool
    /// The pages pushed under this plate (their titles and Backs).
    @State private var navigation = FernletPlateNavigation()
    /// The store Sprout is drawn from (the app's root hands it down); nil draws no Sprout.
    @Environment(\.worldPlateStore) private var plateStore
    /// The line in Sprout's bubble, or nil while it is quiet.
    @State private var sproutLine: WorldPlateSaying?

    /// Whether this frame's page stands beside a list on the open iPhone Duo: the panel's own plate names it, and it
    /// draws none.
    @Environment(\.duoIsDetailPane) private var isDetailPane
    /// The plate this page lies under, when it does.
    @Environment(\.fernletPlateNavigation) private var outerNavigation

    var body: some View {
        if isDetailPane {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: plateTitle, initial: true) { _, title in outerNavigation?.detailTitle = title }
        } else {
            framed
        }
    }

    /// The whole frame: the plate over the page.
    private var framed: some View {
        VStack(spacing: 0) {
            if showsPlate { plate.padding(.top, duo.isPhone ? 0 : -DuoLayout.plateHeight) }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\.fernletTabBarClearance, 0)
                // The plate names the panel, so its root page draws only its subtitle (ScreenHeader).
                .environment(\.fernletTitleOnPlate, showsPlate)
                .environment(\.fernletPlateNavigation, showsPlate ? navigation : nil)
                .overlay(alignment: .topTrailing) { sproutBubble }
        }
        .background { WorldPageBackground().ignoresSafeArea() }
        .fernletFullWidthOnFold()
        .onAppear {
            navigation.rootTitle = plateTitle
            isTitleFocused = showsPlate
        }
        .onChange(of: navigation.top?.id) { _, _ in
            isTitleFocused = showsPlate
            sproutLine = nil
        }
    }

    /// Whether this frame is a panel's own first page: no title, Back or Done of its own, and nothing pushed.
    private var isPanelRoot: Bool {
        title == nil && backTitle == nil && !closesWithDone && navigation.top == nil
    }

    /// Sprout on the plate: 60 pt wide in the 44-pt row, its shadow on the plate's dark edge 6 pt under the row.
    @ViewBuilder
    private var sprout: some View {
        if let plateStore, showsSprout {
            WorldPlateSprout(store: plateStore, panel: panel, isRootPage: isPanelRoot, saying: $sproutLine)
                .offset(y: Self.sproutDrop)
                .frame(height: 44, alignment: .bottom)
        }
    }

    /// Whether a pushed page's Back gives up its word for Sprout: above the standard text size it keeps its arrow
    /// alone, and still speaks its destination. At the standard size and below it keeps its word while the word
    /// and the title fit (``WorldPlateFit``).
    private var backYieldsToSprout: Bool {
        showsSprout && dynamicTypeSize > .large
    }

    /// Whether Sprout stands on this plate.
    private var showsSprout: Bool { plateStore != nil && icon == nil && !duo.isOuter }

    /// What Back and the title have between them: the plate's width less its margins, the gaps, Sprout and the ✕.
    private var plateRoom: CGFloat {
        let sproutWidth = showsSprout ? WorldPlateSprite.size().width + Self.rowSpacing : 0
        let margins = plateMargins.leading + plateMargins.trailing
        return plateWidth - margins - sproutWidth - 44 - 3 * Self.rowSpacing - Self.minimumGap - Self.backGap
    }

    /// What a page's plate has room for, below the accessibility text sizes.
    private func plateFit(back: String, title: String, keepsBackWord: Bool = false) -> WorldPlateFit {
        WorldPlateFit(
            room: plateRoom,
            back: FernletBackButton.width(verbatim: back, compact: false, in: fontContext),
            arrow: FernletBackButton.width(verbatim: back, compact: true, in: fontContext),
            title: WorldType.plateTitle.lineWidth(of: title, in: fontContext),
            titleWord: WorldType.plateTitle.narrowestWidth(of: title, in: fontContext),
            backWord: keepsBackWord ? .always : (backYieldsToSprout ? .never : .whereItFits)
        )
    }

    /// The gap between two things on the plate, the gap more after Back, the least gap before Sprout, and the
    /// plate's margins.
    private static var rowSpacing: CGFloat { 10 }
    private static var backGap: CGFloat { 6 }
    private static var minimumGap: CGFloat { 8 }
    /// On the iPhone Duo the row lies beside the clock, in the strip iOS keeps for it.
    private var plateMargins: EdgeInsets {
        duo.isPhone ? EdgeInsets(top: 4, leading: 16, bottom: 13, trailing: 12)
            : EdgeInsets(top: 23, leading: 16, bottom: 15, trailing: duo.clockWidth)
    }

    /// How far Sprout's layout drops below the plate's row, so its shadow rests on the dark edge.
    private static var sproutDrop: CGFloat { 6 + WorldPlateSprite.scale }

    /// Sprout's line (the map's bubble, its tail pointing up at Sprout): 14 pt under the plate, in line with the
    /// ✕'s edge. Decoration to VoiceOver, which hears the line as an announcement.
    @ViewBuilder
    private var sproutBubble: some View {
        if let sproutLine, showsPlate {
            WorldSpeechBubble(text: sproutLine.text, tailUpFromTrailing: duo.isPhone ? Self.sproutFromTrailing : WorldPlateSprite.size().width / 2)
                .padding(.top, 14)
                .padding(.trailing, plateMargins.trailing)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }

    /// Sprout's middle from the bubble's trailing edge: the ✕ (44), the row's gap (10) and half of Sprout (30).
    private static var sproutFromTrailing: CGFloat { 44 + 10 + WorldPlateSprite.size().width / 2 }

    /// The panel's own title on the plate.
    private var plateTitle: String { title ?? panel.title }

    /// The wooden title plate (`.pt`): icon and title, or Back and the pushed page's title; then ✕ (or
    /// Done). 4 pt under the status bar, 10 pt above its 4-pt dark band and 3-pt ink edge. At accessibility
    /// sizes a title with a word too long for the row ("Planificador" on a 375-pt phone) takes the whole
    /// width on a line of its own under it, the same views either way.
    private var plate: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(WholeWordsLayout(spacing: Self.rowSpacing, stackSpacing: 10)) : AnyLayout(HStackLayout(spacing: Self.rowSpacing))
        return layout {
            // On the iPhone Duo the clock has the top right corner, and a ✕ beside it stood lost in the middle of the
            // plate: there it comes first (owner, 2026-12-14).
            if !duo.isPhone { wayOut }
            plateLeading
            Spacer(minLength: Self.minimumGap)
            sprout
            if duo.isPhone { wayOut }
        }
        .padding(plateMargins)
        .frame(height: duo.isPhone ? nil : DuoLayout.plateHeight)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { plateWidth = $0 }
        .background {
            appColors.wood.tones.wood
                .overlay(alignment: .bottom) { appColors.wood.tones.low.frame(height: 4).padding(.bottom, 3) }
                .overlay(alignment: .bottom) { WorldPalette.ink.frame(height: 3) }
                .ignoresSafeArea(edges: .top)
        }
        .background(alignment: .bottom) {
            Color(.sRGB, red: 40 / 255, green: 20 / 255, blue: 8 / 255, opacity: 0.18).frame(height: 3).offset(y: 3)
        }
        .zIndex(1)
    }

    /// ✕, or Done for an editor.
    @ViewBuilder private var wayOut: some View {
        if closesWithDone {
            WorldDoneButton(action: onClose)
        } else {
            // A pushed page holding unsaved work (the Creation Studio's paint) asks first.
            // Off while a page holds the panel (Delete everything's wipe is running).
            WorldCloseButton { if navigation.allowsClose() { onClose() } }
                .disabled(navigation.isHeld)
        }
    }

    /// What the plate starts with: Back and the page's title, or the panel's icon and title. Back comes first when
    /// the row is shared out, so its word is never cut: it is drawn whole, or not at all.
    @ViewBuilder
    private var plateLeading: some View {
        if let foldX = duo.foldX, panel == .settings, title == nil, let page = navigation.top {
            duoListPlate(pageTitle: page.title, foldX: foldX)
        } else if let foldX = duo.foldX, title == nil, navigation.top == nil, let detail = navigation.detailTitle {
            duoListPlate(pageTitle: detail, foldX: foldX)
        } else if let page = navigation.top {
            let fit = plateFit(back: navigation.topBackTitle, title: page.title)
            FernletBackButton(verbatim: navigation.topBackTitle, compact: !fit.showsBackWord) {
                navigation.popTop()
            }
                .disabled(navigation.isHeld)
                .padding(.trailing, Self.backGap)
                .layoutPriority(1)
            plateText(page.title, lines: fit.titleLines)
        } else if let backTitle, let onBack {
            // Always the word: the approved "‹ Album" (`ref-wall-photo`, `b4-mem-solo-open`) names the panel
            // itself, a short word, and a long title (a hangout or a phone's name) gives way instead.
            FernletBackButton(verbatim: backTitle, action: onBack)
                .padding(.trailing, Self.backGap)
                .layoutPriority(1)
            plateText(plateTitle, lines: plateFit(back: backTitle, title: plateTitle, keepsBackWord: true).titleLines)
        } else {
            WorldSpriteView(sprite: icon ?? theme.icon(for: panel), scale: theme.scale(accessibilitySize: dynamicTypeSize.isAccessibilitySize))
            plateText(plateTitle)
        }
    }

    /// The open iPhone Duo's plate over a list and its page (`duo-settings-bar`): the panel's icon and title over the left
    /// half, the page's title over the right one, with a Back only from a page opened inside that page.
    @ViewBuilder
    private func duoListPlate(pageTitle: String, foldX: CGFloat) -> some View {
        HStack(spacing: Self.rowSpacing) {
            WorldSpriteView(sprite: icon ?? theme.icon(for: panel), scale: theme.scale(accessibilitySize: dynamicTypeSize.isAccessibilitySize))
            plateText(plateTitle)
        }
        // Less the ✕ before it, and the gaps either side.
        .frame(width: max(0, foldX + DuoLayout.panelFoldGap - plateMargins.leading - 44 - 2 * Self.rowSpacing), alignment: .leading)
        if navigation.isTopDeep {
            FernletBackButton(verbatim: navigation.topBackTitle, compact: dynamicTypeSize > .large) { navigation.popTop() }
                .disabled(navigation.isHeld)
                .padding(.trailing, Self.backGap)
        }
        plateText(pageTitle)
    }

    /// The plate's title (Fraunces 25): one line; two in the row's same 44 pt where one is too long for it
    /// (``WorldPlateFit``); or up to three at accessibility sizes, where it wraps rather than shrinks
    /// (`b1-frame-push`'s accessibility note).
    private func plateText(_ text: String, lines: Int = 1) -> some View {
        let wraps = dynamicTypeSize.isAccessibilitySize
        return Text(verbatim: text)
            .font(WorldType.plateTitle)
            .foregroundStyle(appColors.wood.tones.label)
            .lineLimit(wraps ? 3 : lines)
            .minimumScaleFactor(wraps ? 1 : (lines == 1 ? WorldPlateFit.smallestScale : WorldPlateFit.smallestTwoLineScale))
            .frame(maxHeight: wraps || lines == 1 ? nil : 44)
            .keepsWholeWords(text, font: WorldType.plateTitle)
            // The approved largest-text plate draws its title at 31 pt, not the full accessibility size,
            // and a word too long even for that moves under the row (`plate`), never broken.
            .dynamicTypeSize(...WorldType.plateTitleCap)
            // The cap is the owner's (2026-11-15: keep it, as a system bar title does); the long press
            // shows the title at full size, and the id lets the audit's one exemption name this title.
            .accessibilityShowsLargeContentViewer()
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(WorldPlateTitle.identifier)
            .accessibilityFocused($isTitleFocused)
    }
}

/// What a page's plate has room for beside Sprout and the ✕ (owner's picks, 2026-12-03): Back keeps its word while
/// the word and the title fit, the title at 70 % or more; else Back is its arrow alone. A title too long for one
/// line even then takes two in the same row, unless one of its words would break. Nothing is cut off.
nonisolated struct WorldPlateFit: Equatable {
    /// When Back shows its word.
    enum BackWord { case always, whereItFits, never }

    /// The smallest a one-line title is drawn, and a title on two lines (at the largest text size that has
    /// two lines, where the row's height is the limit).
    static let smallestScale: CGFloat = 0.7
    static let smallestTwoLineScale: CGFloat = 0.5

    /// Whether Back shows the name of the page it returns to.
    let showsBackWord: Bool
    /// How many lines the title takes.
    let titleLines: Int

    /// - Parameters:
    ///   - room: What Back and the title have between them.
    ///   - back: Back's width with its word.
    ///   - arrow: Back's width as its arrow alone.
    ///   - title: The title's width on one line, at full size.
    ///   - titleWord: The title's widest word, at full size.
    ///   - backWord: When Back shows its word.
    init(room: CGFloat, back: CGFloat, arrow: CGFloat, title: CGFloat, titleWord: CGFloat, backWord: BackWord) {
        let smallest = title * Self.smallestScale
        showsBackWord = backWord == .always || (backWord == .whereItFits && back + smallest <= room)
        let left = room - (showsBackWord ? back : arrow)
        let staysOnOneLine = smallest <= left || titleWord == title || titleWord * Self.smallestScale > left
        titleLines = staysOnOneLine ? 1 : 2
    }
}

/// Names shared by every panel's title plate (``WorldPanelFrame`` is generic, so they live here).
nonisolated enum WorldPlateTitle {
    /// The plate title's accessibility identifier, on every panel and pushed page.
    static let identifier = "world.panel.title"
}

/// The 44-pt paper ✕ on a title plate.
struct WorldCloseButton: View {
    let action: () -> Void

    /// Its spoken name, and the one word Voice Control can say.
    static let label = LocalizedStringResource("worldPanel.close", defaultValue: "Close",
                                               comment: "World Home: the ✕ on a panel's title plate, which returns to the map")

    var body: some View {
        Button(action: action) {
            WorldSpriteView(sprite: WorldSprites.xx, scale: 3, tint: WorldPalette.bark)
                .frame(width: 44, height: 44)
                .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 9))
                .overlay(alignment: .bottom) {
                    WorldPalette.paperShade.frame(height: 3).padding(.horizontal, 3).padding(.bottom, 3)
                }
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WorldPalette.ink, lineWidth: 3))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(Self.label))
        .accessibilityInputLabels([Text(Self.label)])
        .accessibilityIdentifier("world.panel.close")
    }
}

/// The plate's Done for an editor (Arrange Today): the word on paper in the plate's ink frame, at
/// least 44 pt tall.
struct WorldDoneButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Done")
                .font(WorldType.plateLabel)
                .foregroundStyle(WorldPalette.bark)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WorldPalette.ink, lineWidth: 3))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("world.panel.done")
    }
}

/// A World page: parchment with a faint dot grid every 14 pt (design language, "Pages"), in the World
/// palette whatever the environment says. FernletUI's `FernletDottedPage` draws it.
struct WorldPageBackground: View {
    var body: some View {
        FernletDottedPage()
            .environment(\.fernletFramedLook, WorldTheme.framedLook)
    }
}
