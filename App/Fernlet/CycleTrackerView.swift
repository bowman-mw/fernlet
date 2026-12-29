import FernletLook
import SwiftUI
import FernletFoundation
import FernletDomainModel
import FernletLock
import FernletLockUI
import PrivateHealthStore
import PeriodContextBridge
import HealthKitGateway
import FernletUI

/// App-target display fork over ``PeriodFlowLevel`` (review A4 follow-up F4).
///
/// `PeriodFlowLevel` lives in `PrivateHealthStore` — a SEALED module with, deliberately, no string
/// catalog: its job is ciphertext and HealthKit samples, and giving it one would invite copy to
/// accumulate behind the seal. Its `title` is `rawValue.capitalized`, i.e. a storage token wearing
/// paint. So the fork lands HERE, in the app target, where `Bundle.main` is the right bundle and
/// every consumer already lives.
///
/// Switching on the CASE rather than matching a label string is the point: a new case is a compiler
/// error rather than a silently English row.
extension PeriodFlowLevel {
    /// The localized flow word shown on the cycle calendar and its day detail.
    var displayName: String {
        switch self {
        case PeriodFlowLevel.none:
            String(localized: "cycle.flow.none", defaultValue: "None",
                   comment: "Menstrual flow recorded as explicitly none for that day (a sample exists and says no flow).")
        case .light:
            String(localized: "cycle.flow.light", defaultValue: "Light",
                   comment: "Menstrual flow level: light")
        case .medium:
            String(localized: "cycle.flow.medium", defaultValue: "Medium",
                   comment: "Menstrual flow level: medium")
        case .heavy:
            String(localized: "cycle.flow.heavy", defaultValue: "Heavy",
                   comment: "Menstrual flow level: heavy")
        case .unspecified:
            String(localized: "cycle.flow.unspecified", defaultValue: "Unspecified",
                   comment: "Menstrual flow recorded without a level — the sample exists but says nothing about how heavy.")
        }
    }
}

/// App-target display fork over ``CervicalMucusQuality``.
///
/// Same reasoning as ``PeriodFlowLevel/displayName`` above — and the same fork had already been
/// written a SECOND time, badly: `CycleDayDetailView` carried its own
/// `HKCategoryValueCervicalMucusQuality` switch, so the calendar detail said "Egg white" while the
/// log sheet's picker, reading the sealed module's `title` (`rawValue.capitalized`), said
/// "Egg White". One vocabulary, keyed on the CASE, now serves the picker that sets the value and
/// the detail row that reads it back, so the two cannot disagree again and neither speaks a storage
/// token aloud. Which case a raw HealthKit value is remains the sealed module's call, via
/// `CervicalMucusQuality/hkValue` — the same table `CycleDayEntry.cervicalMucusQuality` matches on.
extension CervicalMucusQuality {
    /// The localized mucus word shown in the log sheet's picker and on the calendar day detail.
    var displayName: String {
        switch self {
        case .dry:
            String(localized: "cycle.mucus.dry", defaultValue: "Dry",
                   comment: "Cervical mucus quality recorded for a cycle day: dry")
        case .sticky:
            String(localized: "cycle.mucus.sticky", defaultValue: "Sticky",
                   comment: "Cervical mucus quality recorded for a cycle day: sticky")
        case .creamy:
            String(localized: "cycle.mucus.creamy", defaultValue: "Creamy",
                   comment: "Cervical mucus quality recorded for a cycle day: creamy")
        case .watery:
            String(localized: "cycle.mucus.watery", defaultValue: "Watery",
                   comment: "Cervical mucus quality recorded for a cycle day: watery")
        case .eggWhite:
            String(localized: "cycle.mucus.eggWhite", defaultValue: "Egg white",
                   comment: "Cervical mucus quality recorded for a cycle day: egg white (stretchy and clear)")
        }
    }
}

/// App-target display fork over ``OvulationTestResult``. Token/display split exactly as in
/// ``CervicalMucusQuality/displayName``; the sealed module's `title` is `rawValue.capitalized`, so
/// the picker was setting the value in frozen English.
extension OvulationTestResult {
    /// The localized at-home-ovulation-test word for the picker and the calendar day detail.
    var displayName: String {
        switch self {
        case .negative:
            String(localized: "cycle.ovulationTest.negative", defaultValue: "Negative",
                   comment: "Result of an at-home ovulation test: negative")
        case .positive:
            String(localized: "cycle.ovulationTest.positive", defaultValue: "Positive",
                   comment: "Result of an at-home ovulation test: positive (an LH surge was detected)")
        case .indeterminate:
            String(localized: "cycle.ovulationTest.indeterminate", defaultValue: "Indeterminate",
                   comment: "Result of an at-home ovulation test: indeterminate — the test ran but says nothing either way")
        }
    }
}

/// App-target display fork over ``PeriodSymptom`` (Spanish round, 2026-10-20).
///
/// The sealed module's `title` is English literals beside the most destructive token in the app:
/// a symptom's raw value is the storage format of every sealed record's narrative block, read back
/// with a `compactMap` that silently DROPS what it cannot parse
/// (`LocalizationBoundaryTests.frozenPeriodSymptomTokens`). So the raw value is not touched, the
/// sealed `title` is left as it is, and every drawn symptom — the log sheet's toggles, the day
/// detail's chips, Recent events — reads this instead, keyed on the case like the forks above.
extension PeriodSymptom {
    /// The localized symptom name.
    var displayName: String {
        switch self {
        case .cramps: String(localized: "cycle.symptom.cramps", defaultValue: "Cramps",
                             comment: "Period symptom: menstrual cramps")
        case .headache: String(localized: "cycle.symptom.headache", defaultValue: "Headache",
                               comment: "Period symptom: headache")
        case .breastTenderness: String(localized: "cycle.symptom.breastTenderness", defaultValue: "Breast tenderness",
                                       comment: "Period symptom: sore or tender breasts")
        case .moodSwings: String(localized: "cycle.symptom.moodSwings", defaultValue: "Mood swings",
                                 comment: "Period symptom: mood swings")
        case .fatigue: String(localized: "cycle.symptom.fatigue", defaultValue: "Fatigue",
                              comment: "Period symptom: tiredness, low energy")
        case .bloating: String(localized: "cycle.symptom.bloating", defaultValue: "Bloating",
                               comment: "Period symptom: bloating")
        case .acne: String(localized: "cycle.symptom.acne", defaultValue: "Acne",
                           comment: "Period symptom: acne breakouts")
        case .backPain: String(localized: "cycle.symptom.backPain", defaultValue: "Back pain",
                               comment: "Period symptom: lower back pain")
        case .foodCravings: String(localized: "cycle.symptom.foodCravings", defaultValue: "Food cravings",
                                   comment: "Period symptom: food cravings")
        }
    }
}

/// App-target display fork over ``CyclePhase`` (Spanish round, 2026-10-20).
///
/// The sealed `title` is `rawValue.capitalized` — a storage token wearing paint — and it was drawn
/// as the Cycle page's subtitle and the day detail's, and lower-cased in code into the phase-trend
/// sentences. Two display halves now, both keyed on the case: the standalone name, and the word as
/// it sits inside "during your … phase", so a translator can agree it with "phase" in their own
/// language rather than inherit an English case-fold.
extension CyclePhase {
    /// The localized phase name, standing alone (the page and day-detail subtitles).
    var displayName: String {
        switch self {
        case .menstrual: String(localized: "cycle.phase.menstrual", defaultValue: "Menstrual",
                                comment: "Menstrual-cycle phase name, shown alone: the period itself")
        case .follicular: String(localized: "cycle.phase.follicular", defaultValue: "Follicular",
                                 comment: "Menstrual-cycle phase name, shown alone: after the period, before ovulation")
        case .ovulatory: String(localized: "cycle.phase.ovulatory", defaultValue: "Ovulatory",
                                comment: "Menstrual-cycle phase name, shown alone: around ovulation")
        case .luteal: String(localized: "cycle.phase.luteal", defaultValue: "Luteal",
                             comment: "Menstrual-cycle phase name, shown alone: after ovulation, before the next period")
        case .unknown: String(localized: "cycle.phase.unknown", defaultValue: "Unknown",
                              comment: "Shown in place of a cycle phase when Fernlet cannot place the day in the cycle")
        }
    }

    /// The phase word inside the phase-trend sentences ("… during your luteal phase."), lower-case in
    /// English because it sits mid-sentence. `unknown` never reaches a trend; it has a word anyway so
    /// the switch stays total.
    var inSentenceName: String {
        switch self {
        case .menstrual: String(localized: "cycle.phase.inSentence.menstrual", defaultValue: "menstrual",
                                comment: "Cycle phase word inside 'during your %@ phase' (menstrual), lower-case mid-sentence")
        case .follicular: String(localized: "cycle.phase.inSentence.follicular", defaultValue: "follicular",
                                 comment: "Cycle phase word inside 'during your %@ phase' (follicular), lower-case mid-sentence")
        case .ovulatory: String(localized: "cycle.phase.inSentence.ovulatory", defaultValue: "ovulatory",
                                comment: "Cycle phase word inside 'during your %@ phase' (ovulatory), lower-case mid-sentence")
        case .luteal: String(localized: "cycle.phase.inSentence.luteal", defaultValue: "luteal",
                             comment: "Cycle phase word inside 'during your %@ phase' (luteal), lower-case mid-sentence")
        case .unknown: String(localized: "cycle.phase.inSentence.unknown", defaultValue: "unknown",
                              comment: "Cycle phase word inside 'during your %@ phase' when the phase is not known (not normally shown)")
        }
    }
}

extension CycleDayEntry {
    /// The localized flow word for the day.
    ///
    /// Distinguishes "no flow recorded at all" from a recorded `PeriodFlowLevel.none` — the two mean
    /// different things to someone reading their own history.
    var flowDisplayName: String {
        guard let flowLevel else {
            return String(localized: "cycle.flow.noFlow", defaultValue: "No flow",
                          comment: "Shown for a day with no menstrual-flow sample at all, as opposed to a sample recording no flow.")
        }
        return flowLevel.displayName
    }
}

/// The Private hub's Cycle book (owner, 2026-12-02): ONE page per month, each a layered month
/// calendar carrying both period flow tints and a distinct intimacy marker, with the forecast above
/// it and the trends, recent events and averages below on this month's page, and a single Log
/// control pinned at the page's foot that can log either kind of event.
///
/// The book is ``PrivateBook`` in the Cycle cover. Its page number is the month's offset from this
/// month (``CycleBookMonth``): the bar under it and a sideways swipe turn a month, forward stops at
/// this month, and the bar's middle comes back to it. A page is drawn by ``CycleBookPage`` from a
/// value worked out for its own month (``CycleBookPageContent``), because the book asks for two
/// months during a turn. Private locking returns the book to this month.
///
/// Each half renders only when its own derived gate allows (`isPeriodTrackingVisible` /
/// `isIntimacyTrackingVisible`), the book itself exists only while at least one is visible (``PrivateHubView`` owns that), and the hidden half gets NO
/// on-page mention — Settings' AgeGateNotice owns the true reason.
///
/// Data rules:
/// - Period reads go through `PeriodTrackerStore` (fail-closed `isVisible` seam), reloaded via
///   `.task(id:)` keyed on ``LoadTrigger`` — the lock state PLUS both DERIVED visibility gates,
///   so un-hiding a half mid-mount restarts the load by construction (pre-merge the hub
///   re-created each page on un-hide; the merged page survives via the other half, so the flip
///   itself must be a load trigger). After an unlock the order is fixed (period-data design
///   2026-09-30, §9.1): drain the held entries, run the legacy import, then load. There is no
///   Apple Health prompt here (owner question Q4): cycle sharing is turned on in Settings › Health.
/// - Intimacy presence max-merges the sealed `IntimacyLogStore` funnel with HealthKit per-day
///   counts (read a month at a time, as each month is turned to), and the view-level guard in
///   `loadIntimacyCalendar` both SKIPS the HealthKit read while hidden (the sealed seam never
///   covered that read) and scrubs the decrypted @State the moment the derived gate flips off.
/// Day taps push ``CycleDayDetailView`` with both halves, each gated the same way; the Log
/// control routes through ``FernletSheet`` `.logPeriod` / `.logIntimacy` so the sheets own the
/// logging writes, while the day's Delete and its two Apple Health actions run here. Earlier cycle
/// notes the legacy import could not open are named on a note of this month's page (§8.2) and
/// removed only on its Remove tap. The optional `PeriodContextBridge` is refreshed after loads and
/// deletes so cached phase trends never outlive the entries they were computed from.
struct CycleTrackerView: View {
    var store: FernletStore
    var periodStore: PeriodTrackerStore
    /// The gated funnel for intimacy sealed-note reads. Owned by `ContentView`, threaded through
    /// `PrivateHubView`. Its `isVisible` is wired to the derived gate in `ContentView`'s launch
    /// task, so the `logs()` call in `loadIntimacyCalendar` decrypts nothing while hidden.
    var intimacyStore: IntimacyLogStore
    private let healthKitService: HealthKitService
    var periodContext: PeriodContextBridge? = nil
    @Binding var activeSheet: FernletSheet?
    var isInHub: Bool = false
    /// The floating tab bar's compaction. The book is a fixed page with no root scroll view to drive
    /// it, so this is no longer written here; the hub still hands it to every section.
    @Binding var isTabBarCompact: Bool
    @Binding var tabResetToken: Int
    @Environment(FernletLockService.self) private var lockService
    @State private var selectedDay: SelectedCycleDay?
    /// `tabReselect`'s scroll-to-top token, bumped only when no day is pushed. The book's page scrolls
    /// inside the book and starts at its top on every turn, so nothing reads it.
    @State private var scrollToTopToken = 0
    /// Where the hub remembers this book open while Private is open (``PrivateBookMemory``); nil outside
    /// the hub (the unit tests that build this view directly).
    @Environment(PrivateBookMemory.self) private var bookMemory: PrivateBookMemory?
    /// The month turned to since this view appeared: months from this month (0, or negative for an earlier
    /// month). Kept here, above the book, so it survives a turn. Nil until the first turn; read and written
    /// through ``monthOffset``.
    @State private var turnedMonth: Int?
    /// Apple Health's per-day intimacy counts for each month turned to in this visit, by month
    /// offset. Kept per month because the book draws two months during a turn. Plaintext-adjacent
    /// view state: scrubbed with `intimacyLogs`, and dropped when Private locks.
    @State private var healthIntimacyByMonth: [Int: [String: Int]] = [:]
    /// Decrypted intimacy logs resident for the calendar and the day detail (every month's; the sealed
    /// store has no month read). Scrubbed the moment the derived intimacy gate flips off.
    @State private var intimacyLogs: [IntimacyLog] = []
    /// Set when a day delete failed, so the detail stays open with an honest message instead of
    /// popping as though the entry were gone.
    @State private var deleteErrorMessage: String?
    /// Set when a day action landed with something to say (Fernlet's copy is gone but Apple Health's
    /// is not), or one of the Apple Health actions failed.
    @State private var dayNoticeMessage: String?
    /// "Not now" on the earlier-notes note hides it for this visit; nothing is removed.
    @State private var earlierNotesCardDismissed = false
    /// Single-flight for the note's Remove.
    @State private var isRemovingEarlierNotes = false

    /// Identity for the page's load task: any change restarts it. Folds the DERIVED
    /// `sensitiveSurfaceVisibility` in alongside the lock state, so flipping either half visible
    /// mid-mount reloads that half's data — no reliance on a page re-appearance, and every writer
    /// of the derived value is a trigger by construction (the house rule: key off the derived
    /// value, never the setter). Internal so the reload-on-flip identity is unit-testable.
    struct LoadTrigger: Equatable {
        var lockState: FernletLockState
        var visibility: SensitiveSurfaceVisibility
    }

    init(
        store: FernletStore,
        periodStore: PeriodTrackerStore,
        intimacyStore: IntimacyLogStore,
        healthKitService: HealthKitService? = nil,
        periodContext: PeriodContextBridge? = nil,
        activeSheet: Binding<FernletSheet?>,
        isInHub: Bool = false,
        isTabBarCompact: Binding<Bool>,
        tabResetToken: Binding<Int>
    ) {
        let service = healthKitService ?? HealthKitService()
        self.store = store
        self.periodStore = periodStore
        self.intimacyStore = intimacyStore
        self.healthKitService = service
        self.periodContext = periodContext
        _activeSheet = activeSheet
        self.isInHub = isInHub
        _isTabBarCompact = isTabBarCompact
        _tabResetToken = tabResetToken
    }

    var body: some View {
        NavigationStack {
            book
                .fernletPageBackground()
                .toolbar(isInHub ? .hidden : .visible, for: .navigationBar)
                .navigationDestination(item: $selectedDay) { day in
                    dayDetail(for: day)
                }
                // Keyed on the DERIVED visibility gates alongside the lock state so un-hiding a half
                // while the page stays mounted (it survives via the other half) restarts the load —
                // every writer of the derived value (Settings toggle, profile edit, a multi-device
                // settings sync) is covered by construction, never just the setter. Without this the
                // just-un-hidden period half would render affirmatively wrong empty states over
                // existing data until a re-appearance or lock cycle happened to restart the task.
                .task(id: LoadTrigger(
                    lockState: lockService.state,
                    visibility: store.sensitiveSurfaceVisibility
                )) {
                    await loadPeriodIfUnlocked()
                    await loadIntimacyCalendar()
                }
                // A page turn reads only the month-scoped Apple Health half of the intimacy merge.
                // Reloading the full 240-day period feed here caused five new HealthKit queries per
                // month, and the sealed logs already cover every month.
                .onChange(of: monthOffset) { _, offset in
                    Task { await loadHealthIntimacy(for: CycleBookMonth(offset: offset)) }
                }
                // Period entries reload on `.logPeriod` dismiss globally in ContentView (the sheet can
                // also be opened from Home); the intimacy merge is this view's own.
                .onChange(of: activeSheet?.id) { oldValue, newValue in
                    guard newValue == nil else { return }
                    if oldValue == "logPeriod" { Task { await loadPeriodIfUnlocked() } }
                    if oldValue == "logIntimacy" { Task { await loadIntimacyCalendar() } }
                }
                // Hiding must drop plaintext already on screen, not just refuse the next load — this
                // view holds decrypted logs in @State for as long as it stays in the hierarchy. Keyed
                // on the DERIVED value so every writer (Settings toggle, profile edit, age change,
                // HealthKit import) is covered by construction.
                .onChange(of: store.isIntimacyTrackingVisible) { _, visible in
                    if !visible { scrubIntimacyState() }
                }
                .onChange(of: lockService.state) { _, state in
                    if !state.isUnlocked(for: .privateHub) { returnToThisMonthForLock() }
                }
                .fernletPrompt("Couldn't delete this day",
                               isPresented: Binding(get: { deleteErrorMessage != nil },
                                                    set: { if !$0 { deleteErrorMessage = nil } }),
                               tone: .serious) {
                    FernletPromptButton("OK", role: .cancel) { deleteErrorMessage = nil }
                } message: {
                    Text(deleteErrorMessage ?? "")
                }
                .fernletPrompt("About this day",
                               isPresented: Binding(get: { dayNoticeMessage != nil },
                                                    set: { if !$0 { dayNoticeMessage = nil } }),
                               tone: .serious) {
                    FernletPromptButton("OK", role: .cancel) { dayNoticeMessage = nil }
                } message: {
                    Text(dayNoticeMessage ?? "")
                }
        }
        // Re-tapping Private pops the day detail back to the Cycle book.
        .tabReselect(token: $tabResetToken, scrollToTopToken: $scrollToTopToken, isAtRoot: { selectedDay == nil }) {
            selectedDay = nil
        }
    }

    // MARK: - The book

    /// The book's page: months from this month (0, or negative for an earlier month); each page is drawn
    /// from its own offset. Until a month is turned to here it is the month the hub remembers, so a tab
    /// change comes back to the month left. Every write is noted in the hub's memory.
    private var monthOffset: Int {
        get { turnedMonth ?? CycleBookMonth.bounded(bookMemory?.cycleMonthOffset ?? 0) }
        nonmutating set {
            turnedMonth = newValue
            bookMemory?.cycleMonthOffset = newValue
        }
    }

    /// The book under the hub's tabs: the page of the month turned to, and the bar that turns the
    /// month (R4: `body` keeps only the NavigationStack and its modifiers). A swipe turns a month too.
    private var book: some View {
        PrivateBook(cover: .cycle, page: monthOffset, onSwipe: { swipe in
            turnMonth(by: swipe == .next ? 1 : -1)
        }, leadingPage: { offset in AnyView(page(at: offset)) }, leadingFoot: AnyView(monthBar), footHoldsBar: true) {
            monthBar
        } content: { offset in
            page(at: offset)
        }
        #if DEBUG
        // World screenshots of `b2-cycle-day` (FERNLET_UI_TEST_PRIVATE_DAY): push today's day once.
        .task {
            if UITestSupport.opensPrivateDayPage, selectedDay == nil { selectedDay = SelectedCycleDay(date: .now) }
        }
        #endif
    }

    /// The bar under the book: ‹, the month and year, ›. On this month the middle is plain words and
    /// › is off. On a past month the middle is a button back to this month, with a quiet "· Today"
    /// after the month and the calendar title's own spoken names ("November 2026. Back to this
    /// month"; "Today", "This month").
    private var monthBar: PrivateBookBar {
        let month = CycleBookMonth(offset: monthOffset)
        let isPast = !month.isThisMonth
        // No ▾: the middle opens nothing, it comes back to this month.
        let back = PrivateBookBarMenu(
            label: Text(CycleBookCopy.backToThisMonth(month.title)),
            inputLabels: [CycleBookCopy.today, CycleBookCopy.thisMonth],
            showsChevron: false,
            action: { showMonth(0) }
        )
        return PrivateBookBar(
            title: Text(verbatim: month.title),
            detail: isPast ? Text(verbatim: "· \(AddressedCopy.plain(CycleBookCopy.today))") : nil,
            previousLabel: CycleBookCopy.previousMonth,
            onPrevious: monthOffset > CycleBookMonth.earliestOffset ? { turnMonth(by: -1) } : nil,
            nextLabel: CycleBookCopy.nextMonth,
            onNext: isPast ? { turnMonth(by: 1) } : nil,
            menu: isPast ? back : nil
        )
    }

    /// Turns the book `step` months (-1 back, 1 forward). Forward stops at this month.
    private func turnMonth(by step: Int) {
        showMonth(CycleBookMonth.offset(monthOffset, turnedBy: step))
    }

    /// Turns the book to the month at `offset` and says its name: the book reports a swipe (and
    /// VoiceOver's three-finger scroll) but leaves the saying to its page.
    private func showMonth(_ offset: Int) {
        let next = CycleBookMonth.bounded(offset)
        guard next != monthOffset else { return }
        monthOffset = next
        FernletAnnouncer.system.announce(.status, resolved: CycleBookMonth(offset: next).title)
    }

    /// Private locked: the book goes back to this month's page, and the other months' Apple Health
    /// counts are dropped. The load task, keyed on the lock state, re-reads this month as it always has.
    private func returnToThisMonthForLock() {
        monthOffset = 0
        healthIntimacyByMonth.removeAll(keepingCapacity: false)
    }

    /// One month's page. The book asks for the page left and the page reached during a turn, so
    /// everything on it comes from `offset`, never from the month on screen.
    private func page(at offset: Int) -> some View {
        CycleBookPage(content: pageContent(for: CycleBookMonth(offset: offset)), actions: pageActions) {
            logButton
        }
    }

    /// What `month`'s page draws. Every condition that showed or hid a piece before the book still
    /// decides it (``CycleBookConditions``); each list is empty while its half is hidden, the same
    /// view-seam back-stop as ``entriesByKey``.
    private func pageContent(for month: CycleBookMonth) -> CycleBookPageContent {
        let showsPeriod = store.isPeriodTrackingVisible
        let prediction = showsPeriod && showsPrediction ? periodStore.prediction : nil
        let trends = month.isThisMonth ? reportableTrends : []
        let unopenableNotes = periodStore.unopenableLegacyNarrativeIDs.count
        let monthEvents = showsPeriod && !month.isThisMonth
            ? CycleBookEvents.logged(in: month.date, entries: periodStore.entries) : []
        let conditions = CycleBookConditions(
            isThisMonth: month.isThisMonth, showsPeriod: showsPeriod,
            showsIntimacy: store.isIntimacyTrackingVisible, hidesPredictions: !showsPrediction,
            hasPrediction: prediction != nil, periodAwareScoring: store.settings.periodAwareScoringEnabled,
            primerSeen: store.settings.periodContextPrimerSeen, trendCount: trends.count,
            unopenableNotes: unopenableNotes, notesDismissed: earlierNotesCardDismissed,
            monthEventCount: monthEvents.count
        )
        return CycleBookPageContent(
            bookTitle: PrivateHubSection.cycle.title(visibility: store.sensitiveSurfaceVisibility),
            month: month, headline: headline(for: month), parts: conditions.parts,
            grid: CycleMonthModel(
                date: month.date, entriesByKey: entriesByKey, intimacyDayKeys: intimacyDayKeys,
                todayKey: FernletDate.dayKey(for: Date()), prediction: prediction
            ),
            prediction: prediction, unopenableNotes: unopenableNotes, isRemovingNotes: isRemovingEarlierNotes,
            trendLines: trends.map(phaseTrendSentence),
            recentEvents: showsPeriod && month.isThisMonth ? CycleBookEvents.recent(periodStore.entries) : [],
            monthEvents: monthEvents, privacy: privacySentence
        )
    }

    /// What the page's controls do: every tap comes back here, where the stores and the pushed day
    /// page live.
    private var pageActions: CycleBookActions {
        CycleBookActions(
            openDay: { date in selectedDay = SelectedCycleDay(date: date) },
            removeNotes: removeEarlierNotes,
            hideNotes: { earlierNotesCardDismissed = true },
            turnOnPeriodAwareCare: {
                store.setPeriodAwareScoringEnabled(true)
                store.markPeriodContextPrimerSeen()
            },
            dismissPrimer: { store.markPeriodContextPrimerSeen() }
        )
    }

    /// The pushed day detail for a tapped calendar day, with both halves gated the same way the
    /// calendar is.
    private func dayDetail(for day: SelectedCycleDay) -> some View {
        let dayEntry = entry(for: day.date)
        let dayKey = FernletDate.dayKey(for: day.date)
        return CycleDayDetailView(
            entry: dayEntry,
            showsPeriodHalf: store.isPeriodTrackingVisible,
            showsIntimacyHalf: store.isIntimacyTrackingVisible,
            intimacyLogs: store.isIntimacyTrackingVisible
                ? intimacyLogs.filter { $0.dayKey == dayKey }.sorted { $0.eventDate < $1.eventDate }
                : [],
            intimacyEventCount: store.isIntimacyTrackingVisible ? (intimacyEventsByDay[dayKey] ?? 0) : 0,
            // A day with no Fernlet record opens "Log period" for that date; one with records edits
            // its newest record in place.
            onEdit: { activeSheet = .logPeriod(targetDate: day.date, editingRecord: dayEntry.primaryRecord) },
            onDelete: { deleteDay(dayEntry, dayKey: dayKey) },
            onKeepInFernlet: { keepInFernlet(dayEntry) },
            onDeleteFromHealth: { deleteFromHealth(dayEntry) }
        )
    }

    /// Deletes a day's cycle entries (§6.3 Delete): Fernlet's first, then its Apple Health copies.
    /// A failure of Fernlet's half keeps the detail open and says so; Apple Health still holding a
    /// copy pops to the calendar — where the day now shows as a Health-only Fernlet day — and says
    /// that (§10.4).
    private func deleteDay(_ dayEntry: CycleDayEntry, dayKey: String) {
        Task {
            let outcome: PeriodDeleteOutcome
            do {
                outcome = try await periodStore.deleteDay(dayEntry)
            } catch {
                // Nothing was deleted anywhere: leave the detail open rather than popping as if the
                // day were gone.
                FernletAuditLog.log("cycle.deleteEntry.failed", context: ["dayKey": dayKey])
                deleteErrorMessage = String(localized: "cycle.delete.failed",
                                            defaultValue: "That day is still here. Try again in a moment.",
                                            comment: "Alert message when deleting a cycle day failed and nothing was removed.")
                return
            }
            selectedDay = nil
            await loadPeriodIfUnlocked()
            if case .stillInHealth = outcome.healthCopy {
                dayNoticeMessage = LogPeriodSheet.stillInHealthSentence
            }
        }
    }

    /// "Keep in Fernlet" on a Health-only Fernlet day (§7.3): adopts the day's Fernlet copies as
    /// records, then reloads.
    private func keepInFernlet(_ dayEntry: CycleDayEntry) {
        guard let contentKey = lockService.contentKey(for: .privateHub) else { return }
        do {
            _ = try periodStore.keepHealthOnlyDay(dayEntry, contentKey: contentKey)
        } catch {
            FernletAuditLog.log("cycle.keepInFernlet.failed", context: ["error": "\(type(of: error))"])
            dayNoticeMessage = String(localized: "cycle.keepInFernlet.failed",
                                      defaultValue: "Fernlet couldn't keep this day just now. Nothing was changed. Try again in a moment.",
                                      comment: "Alert message when 'Keep in Fernlet' (saving Fernlet's Apple Health copy of a day as a Fernlet entry) failed.")
            return
        }
        Task { await loadPeriodIfUnlocked() }
    }

    /// "Delete from Apple Health" on a Health-only Fernlet day (§7.3), after its confirmation.
    private func deleteFromHealth(_ dayEntry: CycleDayEntry) {
        Task {
            do {
                _ = try await periodStore.deleteHealthOnlyCopies(dayEntry)
            } catch {
                FernletAuditLog.log("cycle.deleteFromHealth.failed", context: ["error": "\(type(of: error))"])
                dayNoticeMessage = String(localized: "cycle.deleteFromHealth.failed",
                                          defaultValue: "Fernlet can't remove its copy from Apple Health right now. You can delete it in the Health app.",
                                          comment: "Alert message when deleting Fernlet's own copy of a cycle day from Apple Health failed (for example, Fernlet's access was turned off in the Health app).")
                return
            }
            selectedDay = nil
            await loadPeriodIfUnlocked()
        }
    }

    /// "Remove them" on the earlier-notes note (§8.2: earlier cycle notes the legacy import could not
    /// open on this iPhone, named by count; "Not now" hides the note for this visit and removes
    /// nothing): deletes exactly the notes it named (keyless), single-flight.
    private func removeEarlierNotes() {
        guard !isRemovingEarlierNotes else { return }
        isRemovingEarlierNotes = true
        defer { isRemovingEarlierNotes = false }
        do {
            _ = try periodStore.removeUnopenableLegacyNarratives()
        } catch {
            FernletAuditLog.log("cycle.earlierNotes.removeFailed", context: ["error": "\(type(of: error))"])
            dayNoticeMessage = String(localized: "cycle.earlierNotes.removeFailed",
                                      defaultValue: "Those notes are still here. Try again in a moment.",
                                      comment: "Alert message when removing earlier cycle notes that cannot be opened failed; nothing was removed.")
        }
    }

    var showsPrediction: Bool {
        !store.settings.hidePredictions
    }

    /// A page's title. On this month it is the line the old header carried under "Cycle":
    /// phase-aware while period is visible, a neutral line otherwise (never mentions the hidden half).
    /// On a past month it is that month's name.
    ///
    /// Typed `Text` rather than `String` because the branches are not the same kind of string: two
    /// are authored copy that should translate, while the phase name is the app-target
    /// ``CyclePhase/displayName`` fork and the month's name comes from the date formatter, both
    /// already resolved. Only `Text` can carry both without feeding a runtime value into a catalog
    /// lookup that could never match it.
    private func headline(for month: CycleBookMonth) -> Text {
        guard month.isThisMonth else { return Text(verbatim: month.name) }
        guard store.isPeriodTrackingVisible else { return Text("Your private calendar.") }
        return periodStore.currentPhase == .unknown
            ? Text("Your cycle, at a glance.")
            : Text(verbatim: periodStore.currentPhase.displayName)
    }

    /// ONE Log control for the whole book, pinned at each page's foot: a menu when both halves can
    /// log, a direct button when only one is visible. The hidden half's option simply doesn't exist
    /// — no explanation.
    @ViewBuilder
    private var logButton: some View {
        if store.isPeriodTrackingVisible && store.isIntimacyTrackingVisible {
            FernletMenu {
                FernletMenuButton("Log period") {
                    activeSheet = .logPeriod(targetDate: nil, editingRecord: nil)
                } icon: {
                    WorldSpriteView(sprite: WorldSprites.drop, scale: 2)
                }
                FernletMenuButton("Log intimacy") {
                    activeSheet = .logIntimacy
                } icon: {
                    WorldSpriteView(sprite: WorldSprites.heart, scale: 2)
                }
            } label: {
                // "+ Log" as the books' small moss pill, as Journal's "+ Write" (``PrivateBookPillLabel``).
                PrivateBookPillLabel(sprite: WorldSprites.plus, onAccent: true, title: Text("Log"))
            }
            .menuStyle(.button)
            .buttonStyle(ActionPillButtonStyle(.primary, size: .small))
            .accessibilityLabel("Log")
        } else if store.isPeriodTrackingVisible {
            logPill(spoken: "Log period") { activeSheet = .logPeriod(targetDate: nil, editingRecord: nil) }
        } else if store.isIntimacyTrackingVisible {
            logPill(spoken: "Log intimacy") { activeSheet = .logIntimacy }
        }
    }

    /// "+ Log" when only one half can log: a direct button. VoiceOver hears the fuller name ("Log period");
    /// Voice Control answers to the drawn word first.
    private func logPill(spoken: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            PrivateBookPillLabel(sprite: WorldSprites.plus, onAccent: true, title: Text("Log"))
        }
        .buttonStyle(ActionPillButtonStyle(.primary, size: .small))
        .accessibilityLabel(Text(spoken))
        .accessibilityInputLabels([Text("Log"), Text(spoken)])
    }

    /// The per-phase wellbeing trends worth a line under "How your phases tend to go": medium or
    /// high confidence, at most four, the surest first. The page shows them only when the user opted
    /// into period-aware care and isn't hiding predictions (``CycleBookConditions``). Abstract
    /// phrasing only (no numbers): "Sleep tends to dip during your luteal phase."
    private var reportableTrends: [PeriodHealthTrend] {
        (periodContext?.currentTrends ?? [])
            .filter { $0.direction != .neutral && $0.confidence >= .medium && $0.phase != .unknown }
            .sorted { $0.confidence > $1.confidence }
            .prefix(4)
            .map { $0 }
    }

    /// One whole sentence per metric and direction, the phase word (``CyclePhase/inSentenceName``)
    /// its only placeholder. It used to glue an English clause to " during your \(phase) phase." and
    /// lower-case the phase's storage token in code — no catalog could hold that, and a translator
    /// needs the verb and the phase in their own order.
    private func phaseTrendSentence(_ trend: PeriodHealthTrend) -> String {
        let phase = trend.phase.inSentenceName
        let worse = trend.direction == .worse
        switch trend.metric {
        case .sleep:
            return worse
                ? String(localized: "cycle.trend.sleep.worse", defaultValue: "Sleep tends to dip during your \(phase) phase.",
                         comment: "Cycle page trend: sleep is usually worse in this phase. The argument is the phase word, e.g. 'luteal'.")
                : String(localized: "cycle.trend.sleep.better", defaultValue: "Sleep tends to be steadier during your \(phase) phase.",
                         comment: "Cycle page trend: sleep is usually better in this phase. The argument is the phase word, e.g. 'luteal'.")
        case .mood:
            return worse
                ? String(localized: "cycle.trend.mood.worse", defaultValue: "Mood tends to be tender during your \(phase) phase.",
                         comment: "Cycle page trend: mood is usually lower in this phase. The argument is the phase word, e.g. 'luteal'.")
                : String(localized: "cycle.trend.mood.better", defaultValue: "Mood tends to lift during your \(phase) phase.",
                         comment: "Cycle page trend: mood is usually brighter in this phase. The argument is the phase word, e.g. 'follicular'.")
        case .exercise:
            return worse
                ? String(localized: "cycle.trend.exercise.worse", defaultValue: "Movement tends to ease off during your \(phase) phase.",
                         comment: "Cycle page trend: the user usually moves less in this phase. The argument is the phase word, e.g. 'menstrual'.")
                : String(localized: "cycle.trend.exercise.better", defaultValue: "Movement tends to pick up during your \(phase) phase.",
                         comment: "Cycle page trend: the user usually moves more in this phase. The argument is the phase word, e.g. 'follicular'.")
        case .nutrition:
            return worse
                ? String(localized: "cycle.trend.nutrition.worse", defaultValue: "Eating tends to get lighter during your \(phase) phase.",
                         comment: "Cycle page trend: the user usually eats less in this phase. The argument is the phase word, e.g. 'menstrual'.")
                : String(localized: "cycle.trend.nutrition.better", defaultValue: "Eating tends to feel steadier during your \(phase) phase.",
                         comment: "Cycle page trend: the user usually eats more steadily in this phase. The argument is the phase word, e.g. 'follicular'.")
        case .symptomLoad:
            return worse
                ? String(localized: "cycle.trend.symptoms.worse", defaultValue: "Symptoms tend to gather during your \(phase) phase.",
                         comment: "Cycle page trend: more symptoms are usually logged in this phase. The argument is the phase word, e.g. 'luteal'.")
                : String(localized: "cycle.trend.symptoms.better", defaultValue: "Symptoms tend to settle during your \(phase) phase.",
                         comment: "Cycle page trend: fewer symptoms are usually logged in this phase. The argument is the phase word, e.g. 'follicular'.")
        }
    }

    /// Names only the visible halves — mentioning the hidden one here would leak its existence.
    ///
    /// Three whole sentences. It used to interpolate an English subject ("Your period data stays")
    /// into one key, so the catalog held "%@ on this device, behind your app lock." and the subject
    /// could never be translated — nor agree with its verb in another language.
    private var privacySentence: Text {
        if store.isPeriodTrackingVisible && store.isIntimacyTrackingVisible {
            return Text("Your period and intimacy data stay on this device, behind your app lock.")
        }
        if store.isIntimacyTrackingVisible {
            return Text("Your intimacy data stays on this device, behind your app lock.")
        }
        return Text("Your period data stays on this device, behind your app lock.")
    }

    /// Flow-tint inputs for the month grid, keyed by day key. Empty while the period half is
    /// hidden — a view-seam BACK-STOP mirroring the intimacy half's gated inputs in the day-detail
    /// push. The authoritative enforcement stays `PeriodTrackerStore`'s fail-closed `isVisible`
    /// seam plus ContentView's value-keyed scrub, but a non-setter writer can flip the derived
    /// gate off with the store's entries still resident in the same update; this by-construction
    /// empty map keeps flow tints from rendering in that window. Internal so the gate is testable.
    var entriesByKey: [String: CycleDayEntry] {
        guard store.isPeriodTrackingVisible else { return [:] }
        // R5: `entries` is another module's `public var`, so a duplicate dateKey would TRAP here
        // with `uniqueKeysWithValues`. Keeping the first entry degrades to a stale cell, not a crash.
        return Dictionary(periodStore.entries.map { ($0.dateKey, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Days with at least one intimacy event, from the merged sealed + HealthKit counts. Empty
    /// while intimacy is hidden (the state is scrubbed), so the calendar layer simply vanishes.
    private var intimacyDayKeys: Set<String> {
        Set(intimacyEventsByDay.filter { $0.value > 0 }.keys)
    }

    /// Per-day intimacy event counts: the sealed logs max-merged with Apple Health's counts for every
    /// month turned to in this visit. Day keys never repeat across months, so one map serves the page
    /// left, the page reached and the day detail. Empty once the state is scrubbed.
    private var intimacyEventsByDay: [String: Int] {
        // The draw-time back-stop the period half has too: the scrub runs on the change, after this body.
        guard store.isIntimacyTrackingVisible else { return [:] }
        var counts = Dictionary(grouping: intimacyLogs, by: \.dayKey).mapValues(\.count)
        for monthCounts in healthIntimacyByMonth.values {
            counts.merge(monthCounts) { max($0, $1) }
        }
        return counts
    }

    /// The period half's load after an unlock, in the fixed order of §9.1: drain the entries held
    /// while Private was closed, run the legacy import, then load. Never prompts for Apple Health.
    private func loadPeriodIfUnlocked() async {
        periodStore.attachLockService(lockService)
        // The store's own `isVisible` seam already refuses hidden loads (fail-closed); this skips the
        // whole sequence while the period surface is hidden.
        guard store.isPeriodTrackingVisible else { return }
        guard let contentKey = lockService.contentKey(for: .privateHub) else { return }
        do {
            try await periodStore.drainPendingBuffer(contentKey: contentKey)
        } catch {
            FernletAuditLog.log("periodNarratives.pendingDrainFailed", context: [
                "error": String(describing: type(of: error))
            ])
        }
        await periodStore.runLegacyImportIfNeeded(contentKey: contentKey)
        await periodStore.loadEntries(unlockedContentKey: contentKey)
        refreshContext()
    }

    /// Drops the intimacy plaintext held in view state. Safe to call when already empty.
    private func scrubIntimacyState() {
        intimacyLogs.removeAll(keepingCapacity: false)
        healthIntimacyByMonth.removeAll(keepingCapacity: false)
    }

    private func loadIntimacyCalendar() async {
        // Back-stop to the authoritative gate. The sealed-note decrypt is gated at the seam by
        // `intimacyStore` (fail-closed), so this view-level check no longer guards the plaintext — but
        // it still does real extra work: it scrubs the logs already resident in @State (hiding
        // mid-session must drop them, not leave them readable until process death) and skips the
        // HealthKit read below, which the sealed store never covered.
        guard store.isIntimacyTrackingVisible else {
            scrubIntimacyState()
            return
        }
        let contentKey = lockService.contentKey(for: .privateHub)
        do {
            intimacyLogs = try intimacyStore.logs(contentKey: contentKey)
        } catch {
            // Fail closed (no plaintext fallback), but audited: without this line a failed decrypt
            // renders as "no intimacy events this month", which is affirmatively wrong.
            FernletAuditLog.log("intimacy.read.failed", context: [:])
            intimacyLogs = []
        }
        await loadHealthIntimacy(for: CycleBookMonth(offset: monthOffset))
    }

    /// The month-scoped Apple Health half of the intimacy merge, for `month`'s page: per-day counts,
    /// kept under the month's offset. Skipped while intimacy is hidden. With the capability off, or
    /// when the read fails, the page shows the sealed logs alone, as it always has.
    private func loadHealthIntimacy(for month: CycleBookMonth) async {
        guard store.isIntimacyTrackingVisible else { return }
        guard healthKitService.isCapabilityRequestedAndEnabled(.intimateLogging) else {
            healthIntimacyByMonth.removeAll(keepingCapacity: false)
            return
        }
        do {
            let counts = try await healthKitService.loadIntimacyEventsByDay(for: month.date)
            // Hidden while the read was in flight: the scrub already ran and must not be undone. And a
            // month turned away from before Private locked stays dropped.
            guard store.isIntimacyTrackingVisible else { return }
            guard month.offset == monthOffset || lockService.isUnlocked(for: .privateHub) else { return }
            healthIntimacyByMonth[month.offset] = counts
        } catch {
            healthIntimacyByMonth[month.offset] = nil
        }
    }

    private func refreshContext() {
        let unlocked = lockService.isUnlocked(for: .privateHub)
        periodContext?.refresh(unlocked: unlocked, wellbeingByDay: store.periodWellbeingByDay)
    }

    /// The day-detail entry for a tapped date. While the period half is hidden this returns the
    /// blank placeholder even if `periodStore.entries` still holds a real entry mid-flip — the
    /// same view-seam back-stop as `entriesByKey`, so a stale render can never carry period
    /// plaintext into the detail push. Internal so the gate is testable.
    func entry(for date: Date) -> CycleDayEntry {
        let key = FernletDate.dayKey(for: date)
        let placeholder = CycleDayEntry(date: date, dateKey: key)
        guard store.isPeriodTrackingVisible else { return placeholder }
        return periodStore.entries.first { $0.dateKey == key } ?? placeholder
    }
}

// MARK: - Calendar Cell

/// A single tappable day cell in the layered cycle calendar grid.
///
/// Pure presentation over one ``CycleMonthCell``: the model supplies the fill, today ring, future
/// dimming, intimacy flag, and accessibility label; the cell just draws them — the intimacy
/// marker is a tiny terracotta heart pinned to the cell's bottom edge, deliberately NOT the
/// dusty-rose flow tint so the two layers can never be confused — and disables itself for blanks
/// and future days. Laid out seven to a row by ``CycleBookMonthGrid`` on the Cycle book's page.
struct CycleCalendarCell: View {
    var cell: CycleMonthCell
    var onTap: () -> Void
    /// The intimacy heart's point size, scaled with Dynamic Type (review T2-11).
    ///
    /// `.font(.system(size: 6))` is a fixed size that never grew: the day numeral beside it scales
    /// with Larger Text while the marker stayed a 6pt speck, so the one mark that distinguishes an
    /// intimacy day from a plain one got *relatively smaller* exactly for the users who enlarged
    /// the text. `relativeTo: .subheadline` is the text style `.fernlet(.stat)` — the numeral in
    /// this very cell — resolves against, so glyph and numeral now move together.
    @ScaledMetric(relativeTo: .subheadline) private var intimacyMarkerSize: CGFloat = 6
    /// The World look (`b2-cycle`): framed cells, flow in three rose tones, a pixel heart for intimacy.
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button(action: onTap) {
            ZStack {
                if let look {
                    PrivateCalendarCellBackground(fill: cell.framedFill(look: look), isToday: cell.isToday)
                } else {
                    RoundedRectangle(cornerRadius: 5)
                        .fill(cell.fill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5)
                                .stroke(cell.isToday ? Color.moss : Color.clear, lineWidth: 1.5)
                        )
                }
                if let day = cell.day {
                    Text("\(day)")
                        // Today's numeral gets real weight via the heavier bundled Fraunces face
                        // — `.fontWeight(.bold)` is a silent no-op on the single-weight DM Sans
                        // Medium that `.stat` resolves to.
                        .font(PrivateCalendarCellBackground.numeralFont(isToday: cell.isToday, framed: look != nil))
                        .foregroundStyle(
                            cell.isFuture ? Color.bark.opacity(0.28)
                                : look != nil ? (look?.text ?? Color.bark)
                                : cell.isToday ? Color.moss
                                : Color.bark.opacity(0.68)
                        )
                        .padding(.bottom, 2)
                }
            }
            .overlay(alignment: .bottom) {
                if cell.hasIntimacyEvent {
                    intimacyMarker
                        .padding(.bottom, look != nil ? 3 : 1.5)
                }
            }
        }
        .buttonStyle(.plain)
        .aspectRatio(1, contentMode: .fit)
        .disabled(cell.day == nil || cell.isFuture)
        .accessibilityLabel(cell.accessibilityLabel)
    }

    /// The intimacy mark under the numeral: the small pixel heart in the World look, today's SF heart
    /// otherwise. Decorative; the cell's label names the event.
    @ViewBuilder private var intimacyMarker: some View {
        if look != nil {
            WorldSpriteView(sprite: WorldSprites.heartSm, scale: 1)
        } else {
            Image(systemName: "heart.fill")
                .font(.system(size: intimacyMarkerSize))
                .foregroundStyle(Color.terracotta)
        }
    }
}

// MARK: - Month Models

/// One cell of the layered cycle month grid: a day number (or blank leading pad), its logged
/// period entry if any, a projected flow level for predicted future days, and whether the day has
/// an intimacy event.
///
/// Built by ``CycleMonthModel`` and rendered by `CycleCalendarCell`. `fill` maps observed flow
/// levels to graduated dusty-rose tints and predicted days to a flat projection tint, so the flow
/// encoding lives in one place; the intimacy layer is the separate `hasIntimacyEvent` flag drawn
/// as a distinct marker, never a fill.
struct CycleMonthCell: Identifiable {
    let id = UUID()
    var day: Int?
    var date: Date?
    /// This day's weekday name, ABBREVIATED ("Wed") — spoken only, never drawn.
    ///
    /// The same value and the same production rule as `WorkoutWeekCell.longWeekdayText`
    /// (`date.formatted(.dateTime.weekday(.abbreviated))`), and deliberately NOT the narrow symbol
    /// the grid's header draws: VoiceOver reads "W" as the letter W. `nil` only for a pad cell, or
    /// for a day the layout calendar could not resolve to a `Date` at all.
    var longWeekdayText: String? = nil
    var dateKey: String?
    var entry: CycleDayEntry?
    var projectedLevel: PredictedFlowLevel?
    /// Whether at least one intimacy event (sealed log or HealthKit sample) exists on this day.
    /// Always false while the intimacy surface is hidden — the model receives an empty key set.
    var hasIntimacyEvent: Bool
    var isToday: Bool
    var isFuture: Bool

    var fill: Color {
        guard day != nil else { return Color.softTaupe.opacity(0.05) }
        switch entry?.flowLevel {
        case .some(.heavy): return Color.dustyRose.opacity(0.60)
        case .some(.medium): return Color.dustyRose.opacity(0.40)
        case .some(.light): return Color.dustyRose.opacity(0.22)
        case .some(PeriodFlowLevel.none): return Color.bark.opacity(0.10)
        case .some(.unspecified): return Color.bark.opacity(0.14)
        case nil:
            if isFuture, let projectedLevel {
                return projectedFill(for: projectedLevel)
            }
            if isFuture { return Color.softTaupe.opacity(0.05) }
            return isToday ? Color.moss.opacity(0.18) : Color.softTaupe.opacity(0.16)
        }
    }

    private func projectedFill(for level: PredictedFlowLevel) -> Color {
        switch level {
        case .heavy: return Color.dustyRose.opacity(0.35)
        case .medium: return Color.dustyRose.opacity(0.35)
        case .light, .spotting: return Color.dustyRose.opacity(0.35)
        case .none: return Color.bark.opacity(0.35)
        }
    }

    /// `Text` rather than `String` (review T2-1) — see `JournalMonthCell/accessibilityLabel` for
    /// why appending clauses cannot localize, and why whole sentences are chosen instead.
    ///
    /// Every sentence opens with `dayPrefix(day:)`, which carries the WEEKDAY. Forecast days
    /// branch out first (review T2-17): see `predictedLabel(prefix:)`.
    var accessibilityLabel: Text {
        guard let day else { return Text("Empty calendar cell") }
        let prefix = dayPrefix(day: day)
        if let predicted = predictedLabel(prefix: prefix) { return predicted }
        let flow = (!isFuture && entry?.hasObservedEvent == true) ? entry?.flowDisplayName : nil
        switch (flow, hasIntimacyEvent) {
        case let (flow?, true):
            return Text("\(prefix), \(flow), intimacy logged")
        case let (flow?, false):
            return Text("\(prefix), \(flow)")
        case (nil, true):
            return Text("\(prefix), intimacy logged")
        case (nil, false):
            return prefix
        }
    }

    /// The opening clause of every sentence above: which day this cell is.
    ///
    /// The grid's weekday-initial header is deliberately hidden from VoiceOver (see
    /// ``CycleBookMonthGrid``, as in `MonthCalendarCard`), on the contract that each cell names its own weekday —
    /// otherwise a swipe through the month is 30 cells of "Day 1", "Day 2" with no way to tell
    /// which column, i.e. which weekday, any of them is. The weekday comes from
    /// ``longWeekdayText`` ("Wed"), never the narrow symbol the header draws, which is read out as
    /// a single letter; today keeps saying "Today", which is the more useful anchor and is how
    /// `WorkoutWeekCell.accessibilityLabel` states the same thing.
    private func dayPrefix(day: Int) -> Text {
        if isToday { return Text("Today, day \(day)") }
        // A day the layout calendar could not resolve to a `Date` has no weekday to state; the
        // ordinal is still true, so the cell degrades to what it always said rather than to "".
        guard let longWeekdayText else { return Text("Day \(day)") }
        return Text("\(Text(verbatim: longWeekdayText)), day \(day)")
    }

    /// The spoken label for a *forecast* day — one the grid tints from ``projectedLevel`` rather
    /// than from anything the user logged (review T2-17). `nil` for every other day, so the
    /// caller's remaining cases stay exactly the logged/empty ones they were written for.
    ///
    /// Naming the forecast is the whole point. A predicted bleed day is drawn in a flat, paler
    /// dusty rose than a logged one and a predicted dry day in a bark wash, so a sighted user can
    /// tell a guess from a record at a glance — while VoiceOver said "Day 14" for both, i.e. read
    /// a projection as history on the one screen where that distinction is the product.
    ///
    /// The predicted *intensity* is deliberately not spoken: ``projectedFill(for:)`` maps every
    /// bleed level to the same 0.35 tint, so the grid does not distinguish light from heavy
    /// either, and announcing a level the screen never draws would overstate the forecast. A
    /// `.none` projection is a different claim — no bleed expected, drawn as a bark wash instead
    /// of rose — and does get its own sentence, spelled `PredictedFlowLevel.none` so the enum case
    /// can never be read as `Optional.none`.
    ///
    /// ``hasIntimacyEvent`` is stated on BOTH forecast arms. The `.none` arm used to drop it while
    /// the cell went on drawing the heart, so a future day with an intimacy event on it was marked
    /// on screen and silent to VoiceOver — the drawn heart is not conditioned on the projection, so
    /// no spoken branch may be either.
    private func predictedLabel(prefix: Text) -> Text? {
        guard isFuture, let projectedLevel else { return nil }
        switch projectedLevel {
        case PredictedFlowLevel.none:
            return hasIntimacyEvent
                ? Text("\(prefix), predicted, no period expected, intimacy logged")
                : Text("\(prefix), predicted, no period expected")
        default:
            return hasIntimacyEvent
                ? Text("\(prefix), predicted period day, intimacy logged")
                : Text("\(prefix), predicted period day")
        }
    }
}

/// Pure month-layout model for the layered cycle calendar: title, weekday symbols, and the padded
/// cell grid with period entries, projected flow, and intimacy presence attached.
///
/// Layered over the shared ``MonthGridModel`` (which owns the calendar math and canonical day
/// keys) and computed fresh each render from the entries-by-dayKey map, the intimacy day-key set,
/// and an optional `CyclePrediction`; projected levels are only attached to days without a real
/// entry, inside the prediction's likely start range (defaulting to `.medium` when the prediction
/// has no per-day level). Extracted as a plain struct so the layout math is testable without
/// SwiftUI.
struct CycleMonthModel {
    let monthTitle: String
    let weekdaySymbols: [String]
    let cells: [CycleMonthCell]

    init(
        date: Date,
        entriesByKey: [String: CycleDayEntry],
        intimacyDayKeys: Set<String> = [],
        todayKey: String,
        prediction: CyclePrediction?,
        calendar: Calendar = .current
    ) {
        let grid = MonthGridModel(date: date, todayKey: todayKey, calendar: calendar)

        self.monthTitle = grid.monthTitle
        self.weekdaySymbols = grid.weekdaySymbols

        let projectedLevelsByDay = Self.projectedLevelsByDay(for: prediction, calendar: calendar)
        let blanks = (0..<grid.leadingBlanks).map { _ in
            CycleMonthCell(day: nil, date: nil, dateKey: nil, entry: nil, projectedLevel: nil, hasIntimacyEvent: false, isToday: false, isFuture: false)
        }
        let days = grid.days.map { gridDay -> CycleMonthCell in
            let entry = entriesByKey[gridDay.dateKey]
            return CycleMonthCell(
                day: gridDay.day,
                date: gridDay.date,
                // Resolved once per cell here rather than inside the label, so the spoken weekday
                // is produced by the same rule for every day of the month.
                longWeekdayText: gridDay.date?.formatted(.dateTime.weekday(.abbreviated)),
                dateKey: gridDay.dateKey,
                entry: entry,
                projectedLevel: entry == nil ? projectedLevelsByDay[gridDay.dateKey] : nil,
                hasIntimacyEvent: intimacyDayKeys.contains(gridDay.dateKey),
                isToday: gridDay.isToday,
                isFuture: gridDay.isFuture
            )
        }
        self.cells = blanks + days
    }

    private static func projectedLevelsByDay(for prediction: CyclePrediction?, calendar: Calendar) -> [String: PredictedFlowLevel] {
        guard let prediction else { return [:] }
        // R5: two predicted flow days could map to one day key (the uniqueness invariant lives in
        // CyclePredictionEngine, another module) — keep the first rather than trapping.
        let flowByDay = Dictionary(prediction.predictedFlow.map { day in
            (FernletDate.dayKey(for: day.date), day.level)
        }, uniquingKeysWith: { first, _ in first })
        var result: [String: PredictedFlowLevel] = [:]
        let range = DateInterval(start: prediction.likelyStartRange.lowerBound, end: prediction.likelyStartRange.upperBound)
        for key in FernletDate.dayKeys(in: range, calendar: calendar) {
            result[key] = flowByDay[key] ?? .medium
        }
        return result
    }
}

// MARK: - Supporting Types

/// Identifiable wrapper around a tapped calendar date, used as the navigation-destination item.
///
/// Exists so `navigationDestination(item:)` has a `Hashable`/`Identifiable` value to drive the
/// push into ``CycleDayDetailView``; identity is the date's time interval.
private struct SelectedCycleDay: Identifiable, Hashable {
    var date: Date
    var id: TimeInterval { date.timeIntervalSinceReferenceDate }
}
