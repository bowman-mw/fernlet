import SwiftUI
import FernletDomainModel
import PrivateHealthStore
import PeriodContextBridge
import FernletUI
import FernletLock
import FernletLockUI
import HealthKitGateway

/// The pages of the Private hub, in display order: Journal, Cycle, Worry Box.
///
/// Raw values double as the section-picker labels. Cycle is the merged period + intimacy page and
/// is conditional on the store's derived `SensitiveSurfaceVisibility` — it exists while EITHER
/// half is visible and vanishes only when both gates hide; ``visibleSections(visibility:)`` is the
/// single filter both the UI and tests use to decide which pages exist.
enum PrivateHubSection: String, CaseIterable, Hashable, Identifiable {
    case journal = "Journal"
    /// The merged period + intimacy page (``CycleTrackerView``); each half gates itself inside.
    case cycle = "Cycle"
    // Worry box + Journal: always visible (no per-user gating), so they pick up via `allCases`.
    // Sentence case, matching the page's own title and the First aid tile — the picker was the one
    // place that title-cased it.
    case worryBox = "Worry box"
    /// "Where you've been" (World build step 5c, `b2-where-been`): the 30-day timeline and Places you
    /// return to, sealed under the hub key like the journal.
    case places = "Places"
    var id: String { rawValue }

    /// This section's book: its cover colour (``PrivateBookCover``).
    var bookCover: PrivateBookCover {
        switch self {
        case .journal: .journal
        case .cycle: .cycle
        case .worryBox: .worryBox
        case .places: .places
        }
    }

    /// The page's name on its tab and on the World plate's Back on a page pushed from it
    /// (`b2-journal-day`: "‹ Journal"), resolved from the catalog: the raw value is a token.
    ///
    /// The merged period + intimacy page is "Cycle" while the period half shows and "Intimacy" when only
    /// the intimacy half does (owner, 2026-12-12), so a person who tracks no cycle never reads the word.
    func title(visibility: SensitiveSurfaceVisibility) -> String {
        switch self {
        case .journal: String(localized: "Journal")
        case .cycle: visibility.period || !visibility.intimacy ? String(localized: "Cycle") : String(localized: "Intimacy")
        case .worryBox: String(localized: "Worry box")
        case .places: AddressedCopy.plain(WorldPlacesCopy.tab)
        }
    }

    /// The single source of truth for hub section visibility. `PrivateHubView.body` used to inline a
    /// second, near-identical copy of this filter that was the one actually running (the helper was
    /// only reached by tests) — so the tests could pass while the UI diverged. There is one filter now.
    static func visibleSections(visibility: SensitiveSurfaceVisibility) -> [PrivateHubSection] {
        allCases.filter { section in
            switch section {
            // The merged page survives while either half is visible; only both-hidden removes it.
            case .cycle: visibility.period || visibility.intimacy
            case .journal, .worryBox, .places: true
            }
        }
    }
}

/// The Personal tab's section-scoped container for every sensitive surface: ``JournalView``,
/// ``CycleTrackerView``, and ``WorryBoxView``, all behind one lock gate.
///
/// The whole hub sits behind `fernletLockGate` (bypassable only via the DEBUG UI-test hook), so
/// each child screen inherits the app-lock requirement instead of gating itself. With no passcode,
/// that gate is the one-button tap screen, driven by ``privateHubOpener`` (period-data design
/// 2026-09-30, §10.1): the tab still opens only by a deliberate tap. Section
/// visibility follows ``PrivateHubSection/visibleSections(visibility:)``. Only the selected child
/// exists, and `resetUnavailableSectionIfNeeded()` converges the ancestor-owned `$section` onto a
/// real page after a visibility flip from Settings, a profile import, or an Age/Gender edit.
struct PrivateHubView: View {
    var store: FernletStore
    var periodStore: PeriodTrackerStore
    var intimacyStore: IntimacyLogStore
    var healthKitService: HealthKitService
    var periodContext: PeriodContextBridge? = nil
    var worryBox: WorryBoxService
    @Binding var activeSheet: FernletSheet?
    @Binding var section: PrivateHubSection
    @Binding var isTabBarCompact: Bool
    @Binding var tabResetToken: Int
    /// Actual outer-tab selection. The outer `TabView` retains this view offscreen, so this value —
    /// not `onDisappear` — activates the lock gate and revokes the hub key on departure.
    var isActive: Bool = true
    /// Whether the Personal tab is the visible, uncovered page of the retaining root `TabView`
    /// (the parent passes `selectedTab == .personal` ANDed with "no root-presented sheet is
    /// covering the tab pages"). Gates ONLY the capture-friction screenshot pulse: page-style
    /// `TabView`s keep offscreen children alive, so without this a screenshot taken on Home —
    /// or beneath a covering root sheet — would blur, nudge, and CLAIM the once-per-session
    /// nudge for a hub nobody is looking at. The body further ANDs in the lock-gate occlusion
    /// before handing the flag to the capture modifier. Rendered from state, never
    /// `.onAppear`/`.onDisappear` (documented unreliable on page TabViews). Defaults to true.
    var isFrontmost: Bool = true
    /// The app's no-passcode open coordinator (`PrivateHubOpenCoordinator`), handed to the gate so
    /// its not-configured slot is the tap screen rather than "Set up app lock". Nil only before the
    /// launch wiring has built it, when the gate falls back to the setup call to action.
    var privateHubOpener: (any FernletPrivateHubOpening)?
    /// The environment-injected lock service, read here (not only inside the gate modifier) so
    /// the capture-friction attachment below can know whether the gate's opaque overlay is up:
    /// a screenshot of the LOCKED (or not-yet-configured) hub must never spend the
    /// once-per-session nudge on a banner drawn invisibly beneath that overlay.
    @Environment(FernletLockService.self) private var lockService
    /// The World panel's plate navigation: while a day page is pushed, the section tabs step aside.
    @Environment(\.fernletPlateNavigation) private var plateNavigation
    /// Which iPhone Duo screen this is; the iPhone layout everywhere else.
    @Environment(\.duoLayout) private var duo
    /// Counts the moments the page under the tabs lands on `section` with no book motion
    /// (``PrivateBookShelf``): the hub appearing, a section that stopped being available, the hub locking.
    @State private var bookSettles = 0
    /// Where each book lies open, so a tab change comes back to the page left (``PrivateBookMemory``). Page
    /// positions only; forgotten when the hub locks and when it goes inactive.
    @State private var bookMemory = PrivateBookMemory()

    var body: some View {
        let visibleSections = PrivateHubSection.visibleSections(visibility: store.sensitiveSurfaceVisibility)
        // Whether the lock gate attached below is painting its opaque overlay (unlock screen or
        // setup CTA) over the hub. The capture modifier is deliberately INNER to the gate, so
        // without this a screenshot of the locked hub would still react — and spend the
        // session's one nudge — beneath an overlay nobody can see through. Uses the same
        // `active` flag as the gate attachment so the UI-test bypass stays consistent.
        let lockGateIsActive = isActive && !UITestSupport.bypassPrivateLockGate
        let lockOverlayUp = FernletLockGateOcclusion.overlayIsUp(
            active: lockGateIsActive,
            state: lockService.state,
            scope: .privateHub
        )

        // The picker is STACKED above the page, not a top `safeAreaInset`: the inset never reached
        // the scroll view inside Journal's and Cycle's own `NavigationStack`, so their headers laid
        // out as if the picker were not there and slid under it (the "Journal" title half-hidden,
        // iOS 26.5). Stacked, the page simply starts below the picker; the picker is opaque, so
        // content that used to scroll beneath it looked exactly like content clipped at its edge.
        // The open iPhone Duo's book keeps a row of its own for its arrows; the tabs lie on that row's left.
        let layout = duo.foldX == nil ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(ZStackLayout(alignment: .topLeading))
        layout {
            // World (b2-journal-day, b2-cycle-day): a day page pushed under the plate covers the
            // tabs, as the design draws it; Back on the plate returns to them.
            if plateNavigation?.top == nil {
                HubSectionPicker(
                    sections: Array(visibleSections),
                    selection: $section
                ) { $0.title(visibility: store.sensitiveSurfaceVisibility) }
                // Over the list, left of the open iPhone Duo's fold (`duo-prop-list`).
                .frame(maxWidth: duo.foldX.map { $0 - DuoLayout.foldMargin })
                .zIndex(1)
            }
            Group {
                if isActive {
                    // The tabs change `section` at once, and the old section's page goes with it; the shelf
                    // plays the books' tab change (the old book's cover shuts on blank paper, it slides
                    // off, the next slides in and opens on its page).
                    PrivateBookShelf(section: section, settles: bookSettles) { shown in
                        sectionPage(showing: shown, visibleSections: visibleSections)
                    } closing: { left in
                        // The page left is gone with its data; only its empty book finishes the change.
                        PrivateBookShell(cover: left.bookCover)
                    }
                    .environment(bookMemory)
                } else {
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // World (b2-journal, b2-cycle, b2-worry-box): the panel's dotted page shows through, as on
        // every panel; without the framed look it is today's parchment.
        .fernletPageBackground()
        // Capture FRICTION (never a security control) over the whole hub — the three pages and
        // their pushed details share this one presentation host, so one attachment covers them
        // all; the five sensitive sheets present in their own contexts and attach at their own
        // bodies. Deliberately INNER to `.fernletLockGate` so the capture cover can never occlude
        // the passcode field or the Face-ID chrome during the documented inactive→active bounce.
        // Stays active under the lock-gate bypass flag: neither trigger fires under automation,
        // and the FERNLET_UI_TEST_FORCE_CAPTURE tests need the cover WITH the gate bypassed.
        // `!lockOverlayUp`: being inner to the gate also means the modifier stays alive while
        // the gate's opaque overlay covers it, so the pulse must be additionally gated on the
        // hub content actually being visible.
        .captureProtected(surface: "privateHub", isFrontmost: isFrontmost && !lockOverlayUp)
        // UX appearance tests can bypass the gate overlay to review the Journal/Cycle screens
        // without configuring a passcode. Release builds: always gated.
        // `.privateHub` is the scope that owns the sealed content key — unlocking the progress-photo
        // strip or App-lock settings does NOT open this tab (and vice versa).
        .fernletLockGate(scope: .privateHub, active: lockGateIsActive, privateHubOpener: privateHubOpener)
        // R8: the App Review demo build's passcode, over the passcode screen (`ReviewDemo`).
        #if FERNLET_DEMO
        .overlay(alignment: .top) { ReviewDemoPasscodeHint(isLocked: lockOverlayUp) }
        #endif
        .onAppear {
            #if DEBUG
            if let requested = UITestSupport.initialPrivateHubSection { section = requested }
            #endif
            resetUnavailableSectionIfNeeded()
            // The section this appearance starts on is simply there: no book motion.
            bookSettles &+= 1
        }
        .onChange(of: store.sensitiveSurfaceVisibility) { _, _ in
            resetUnavailableSectionIfNeeded()
            bookSettles &+= 1
        }
        // World: a day page's Back names the tab it came from ("‹ Journal", "‹ Cycle"), not the panel.
        .task(id: section.title(visibility: store.sensitiveSurfaceVisibility)) {
            plateNavigation?.rootTitle = section.title(visibility: store.sensitiveSurfaceVisibility)
        }
        // Locked, the book under the gate lies open and still on the section picked, and every book is
        // back on its opening page: the pages remembered are forgotten.
        .onChange(of: lockOverlayUp) { _, isUp in
            guard isUp else { return }
            bookSettles &+= 1
            bookMemory.forget()
        }
        // Leaving the tab locks at once and takes the pages away with no gate up to say so.
        .onChange(of: isActive) { _, active in
            if !active { bookMemory.forget() }
        }
    }

    /// Only the selected private page exists. The former nested page `TabView` retained Journal,
    /// Cycle, and Worry Box simultaneously, along with all three decrypted caches and navigation
    /// stacks. The picker is the section navigation, so offscreen private pages own nothing.
    /// `shown` is the section the shelf is drawing: `section`, or during a tab change the one being left.
    @ViewBuilder
    private func sectionPage(showing shown: PrivateHubSection, visibleSections: [PrivateHubSection]) -> some View {
        let activeSection = visibleSections.contains(shown) ? shown : .journal
        switch activeSection {
        case .journal:
            JournalView(
                store: store, activeSheet: $activeSheet, isInHub: true,
                isTabBarCompact: $isTabBarCompact, tabResetToken: $tabResetToken
            )
        case .cycle:
            CycleTrackerView(
                store: store, periodStore: periodStore, intimacyStore: intimacyStore,
                healthKitService: healthKitService, periodContext: periodContext,
                activeSheet: $activeSheet, isInHub: true,
                isTabBarCompact: $isTabBarCompact, tabResetToken: $tabResetToken
            )
        case .worryBox:
            WorryBoxView(worryBox: worryBox)
        case .places:
            WorldPlacesPage(store: store)
        }
    }

    /// Persists the corrected selection so `$section` (owned by an ancestor and read elsewhere)
    /// converges on a real page for the picker and any observer.
    private func resetUnavailableSectionIfNeeded() {
        guard !PrivateHubSection.visibleSections(visibility: store.sensitiveSurfaceVisibility).contains(section) else { return }
        section = .journal
    }
}

