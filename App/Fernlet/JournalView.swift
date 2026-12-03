import SwiftUI
import FernletFoundation
import FernletDomainModel
import FernletUI
import FernletLock

/// The Journal screen: the Private hub's Journal book (owner, 2026-12-02), one page per day.
///
/// Hosted inside ``PrivateHubView`` (behind the hub's lock gate) with `isInHub` hiding the nav
/// bar. The root is a ``PrivateBook`` in the journal's cover whose page number is the day's
/// distance from today (0 is today, negative is earlier): the bar's arrows and a swipe turn exactly
/// one day, forward stopping at today, and the bar's middle opens the month
/// (``JournalBookMonthSheet``), where a tap on a day turns the book there. Each page is a
/// ``JournalBookDayPage``: the week strip, the date, on today the one-tap mood row, the day's
/// entries on ruled lines, and a foot row whose "The whole day" pushes ``DayDetailView`` by dateKey.
/// Row taps open ``JournalEntryEditorSheet``; Write raises the ``FernletSheet`` `.journal` compose
/// sheet; a past day's "Edit day" opens ``DayEditSheet``.
///
/// Reads only through ``FernletStore``'s masked accessors — today's entries live from
/// `todayJournals`, a past day's through `loadDayWithDecryptedJournals`, the week's and the month's
/// fills through `journalMasked` — and keeps no more than the book draws (``JournalBookDays``). All
/// of it is dropped when the hub re-locks, which also returns the book to today's page.
struct JournalView: View {
    var store: FernletStore
    @Binding var activeSheet: FernletSheet?
    var isInHub: Bool = false
    /// The hub's tab-bar compaction flag. The book does not scroll at its root (each page scrolls
    /// inside the book), so nothing here compacts the bar; kept for the hub's call.
    @Binding var isTabBarCompact: Bool
    @Binding var tabResetToken: Int
    /// The injected capture-friction state, read here only to RE-INJECT into the sheets this
    /// view presents (``JournalEntryEditorSheet``, ``DayEditSheet``) — the explicit
    /// per-presentation-site convention, because a missing environment object in a sheet is a
    /// runtime crash, not a compile error.
    @Environment(CaptureProtectionState.self) private var captureProtection
    @Environment(FernletLockService.self) private var lockService
    /// Where the hub remembers this book open while Private is open (``PrivateBookMemory``); nil outside
    /// the hub.
    @Environment(PrivateBookMemory.self) private var bookMemory: PrivateBookMemory?
    @State private var path = NavigationPath()
    /// The token `tabReselect` bumps when nothing is pushed. The book has no root scroll to send to
    /// its top, so nothing reads it.
    @State private var scrollToTopToken = 0
    /// The page the book is open at since this view appeared: days from today (0 is today, negative
    /// is earlier). Kept here, above the book, so it survives a page turn. Nil only until the view has
    /// appeared (`openWhereRemembered()`); read and written through ``dayOffset``.
    @State private var openOffset: Int?
    /// The page the last turn left, which the book still draws under the leaf while it swings.
    @State private var leftOffset: Int?
    /// Counts the times the book was set down at a page with no turn (a re-lock, midnight): the
    /// book's identity, so no leaf swings for a page nobody turned.
    @State private var seat = 0
    /// Whether the month sheet is up over the book.
    @State private var showsMonth = false
    @State private var displayedMonth: Date = .now
    /// The days the week strips and the month sheet read their fills from, by day key: only the
    /// keys ``JournalBookDays/wantedKeys(shown:left:month:todayKey:calendar:)`` names.
    @State private var allDays: [String: FernletDay] = [:]
    /// The entries of the past day shown (and of the past day a turn is leaving), their words
    /// opened, by day key. Today's are read live from the store instead.
    @State private var dayEntries: [String: [JournalEntry]] = [:]
    @State private var editingJournal: JournalEntryEditTarget?
    /// The past day whose ``DayEditSheet`` is up, from a page's "Edit day".
    @State private var editingDay: JournalBookDayEdit?
    /// Coalesces lock hydration, store-count changes, and month navigation into one state write.
    /// Synchronous duplicates caused SwiftUI's NavigationRequestObserver to update twice per frame.
    @State private var calendarRefreshTask: Task<Void, Never>?
    #if DEBUG
    /// DEBUG-only: presents ``DayEditSheet`` directly under `FERNLET_UI_TEST_OPEN_DAY_EDIT=1` —
    /// the capture-protection UI test cannot reach it by navigation while the forced Tier-2
    /// cover blocks hits on the hub beneath it. Never set outside that hook.
    @State private var uiTestDayEditPresented = false
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            book
                .overlay { if showsMonth { monthSheet } }
                .fernletPageBackground()
                .navigationTitle("")
                .toolbar(isInHub ? .hidden : .visible, for: .navigationBar)
                .navigationDestination(for: String.self) { dateKey in
                    DayDetailView(store: store, dateKey: dateKey)
                        .onDisappear { scheduleCalendarRefresh() }
                }
        }
        // Re-tapping Private pops a pushed day back to the Journal.
        .tabReselect(token: $tabResetToken, scrollToTopToken: $scrollToTopToken, isAtRoot: { path.isEmpty }) {
            path = NavigationPath()
        }
        .onAppear {
            openWhereRemembered()
            scheduleCalendarRefresh()
        }
        .onChange(of: displayedMonth) { scheduleCalendarRefresh() }
        .onChange(of: store.todayJournals.count) { scheduleCalendarRefresh() }
        .onChange(of: store.day.meals.count) { scheduleCalendarRefresh() }
        .onChange(of: store.todayKey) { old, new in dayRolledOver(from: old, to: new) }
        .onChange(of: lockService.state) { _, state in
            if state.isUnlocked(for: .privateHub) {
                scheduleCalendarRefresh()
            } else {
                closeBookForLock()
            }
        }
        .sheet(item: $editingJournal, onDismiss: { scheduleCalendarRefresh() }) { target in
            // `.large` only: at `.medium` the feeling chips and the character counter pushed the
            // editor itself under the fold, and at accessibility sizes it was off-screen entirely.
            JournalEntryEditorSheet(store: store, dateKey: target.dateKey, entry: target.entry)
                .fernletSheet()
                .environment(captureProtection)
        }
        .sheet(item: $editingDay, onDismiss: { scheduleCalendarRefresh() }) { target in
            // What the day page's own "Edit day" presents, for the page's day.
            DayEditSheet(store: store, dateKey: target.dateKey, initialDay: target.day)
                .fernletSheet()
                .environment(captureProtection)
        }
        #if DEBUG
        .task { presentUITestJournalSheetsIfRequested() }
        .sheet(isPresented: $uiTestDayEditPresented) {
            DayEditSheet(store: store, dateKey: store.todayKey, initialDay: store.day)
                .fernletSheet()
                .environment(captureProtection)
        }
        #endif
    }

    // MARK: The book

    /// The page the book is open at: days from today (0 is today, negative is earlier). Before this
    /// view has taken a page of its own it is the day the hub remembers, so the first frame after a
    /// tab change already shows it. Every write is noted in the hub's memory by day key.
    private var dayOffset: Int {
        get { openOffset ?? rememberedOffset }
        nonmutating set {
            openOffset = newValue
            bookMemory?.journalDayKey = newValue == 0 ? nil : JournalBookDays.key(at: newValue, todayKey: store.todayKey)
        }
    }

    /// The page of the day the hub remembers for this book; today's with nothing remembered.
    private var rememberedOffset: Int {
        guard let key = bookMemory?.journalDayKey else { return 0 }
        return JournalBookDays.offset(ofKey: key, todayKey: store.todayKey) ?? 0
    }

    /// The view appeared: takes the remembered page as its own, and reads a remembered past day at once
    /// so its entries are on the page before the cover opens (a tab change inside an open hub; after a
    /// lock nothing is remembered and this is today's page).
    private func openWhereRemembered() {
        guard openOffset == nil else { return }
        openOffset = rememberedOffset
        if rememberedOffset != 0 { loadBookIfUnlocked(reusingLoaded: true) }
    }

    /// The Journal book: a page per day, the bar under it. The book takes the whole page area and
    /// pads itself, so it is neither padded nor scrolled here.
    private var book: some View {
        PrivateBook(cover: .journal, page: dayOffset, onSwipe: { swipe in
            step(swipe == .next ? 1 : -1)
        }) {
            bar
        } content: { offset in
            page(at: offset)
        }
        .id(seat)
    }

    /// The date of the page shown (noon of its day).
    private var shownDate: Date {
        JournalBookDays.date(at: dayOffset, todayKey: store.todayKey)
    }

    /// One day's page. During a turn the book asks for the page just left as well; a day whose
    /// entries are gone by then (a re-lock) simply draws without them.
    private func page(at offset: Int) -> JournalBookDayPage {
        let todayKey = store.todayKey
        let key = JournalBookDays.key(at: offset, todayKey: todayKey)
        // Today's entries stay live (a quick mood, a save); a past day's were read on the turn.
        let entries = offset == 0 ? store.todayJournals : (dayEntries[key] ?? [])
        return JournalBookDayPage(
            store: store, offset: offset, todayKey: todayKey, days: allDays, entries: entries,
            actions: JournalBookPageActions(
                turnTo: { turn(toKey: $0) },
                write: { activeSheet = .journal },
                edit: { editingJournal = JournalEntryEditTarget(entry: $0, dateKey: key) },
                wholeDay: { path.append(key) },
                editDay: { editingDay = JournalBookDayEdit(dateKey: key, day: store.loadDayWithDecryptedJournals(for: key)) }
            )
        )
    }

    /// The bar under the book: ‹ a day back, the day shown (which opens the month), › a day on,
    /// off on today. "Today · Dec 1" on today's page, "Sat, Nov 28" on another. VoiceOver reads the
    /// middle as the day ("Today, December 1"; "Saturday, November 28") with the hint "Opens the month".
    private var bar: PrivateBookBar {
        let date = shownDate
        let isToday = dayOffset == 0
        let shown = date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return PrivateBookBar(
            title: isToday ? Text(JournalBookCopy.today) : Text(verbatim: shown),
            detail: isToday ? Text(verbatim: "· \(FernletDate.shortDate(for: date))") : nil,
            previousLabel: JournalBookCopy.previousDay,
            onPrevious: dayOffset > JournalBookDays.earliestOffset ? { step(-1) } : nil,
            nextLabel: JournalBookCopy.nextDay,
            onNext: isToday ? nil : { step(1) },
            menu: PrivateBookBarMenu(
                label: isToday ? Text(JournalBookCopy.today) : Text(verbatim: FernletDate.niceDate(for: date)),
                value: isToday ? Text(verbatim: date.formatted(.dateTime.month(.wide).day())) : nil,
                hint: JournalBookCopy.opensMonth,
                inputLabels: [isToday ? JournalBookCopy.today : JournalBookCopy.shown(shown)],
                action: { openMonth() }
            )
        )
    }

    /// The month over the book: the journal's calendar card on the shown day's month. A tap on a
    /// day turns the book there and closes the sheet ("The whole day" is what pushes the day page).
    private var monthSheet: some View {
        JournalBookMonthSheet(
            displayedMonth: $displayedMonth, allDays: allDays, todayKey: store.todayKey,
            shownKey: JournalBookDays.key(at: dayOffset, todayKey: store.todayKey),
            onPick: { key in
                closeMonth()
                turn(toKey: key)
            },
            onClose: { closeMonth() }
        )
    }

    // MARK: Turning

    /// One day on (`days` 1) or back (-1). Forward stops at today.
    private func step(_ days: Int) {
        turn(to: JournalBookDays.stepped(from: dayOffset, by: days))
    }

    /// Turns to the day `key` names (a week cell, a day in the month).
    private func turn(toKey key: String) {
        guard let offset = JournalBookDays.offset(ofKey: key, todayKey: store.todayKey) else { return }
        turn(to: offset)
    }

    /// Turns the book to page `offset`. The new page's week and entries are read in this same
    /// update, so the page under the leaf is already whole; the page left stays readable while the
    /// leaf swings and is let go once the turn has settled. VoiceOver hears the new page's date. No
    /// haptic and no sound: this is a Private page.
    private func turn(to offset: Int) {
        let target = JournalBookDays.clamped(offset)
        guard target != dayOffset else { return }
        leftOffset = dayOffset
        dayOffset = target
        loadBookIfUnlocked(reusingLoaded: true)
        scheduleCalendarRefresh(after: Self.turnSettle)
        let date = JournalBookDays.date(at: target, todayKey: store.todayKey)
        FernletAnnouncer.system.announce(.status, resolved: FernletDate.niceDate(for: date))
    }

    /// Midnight (or a clock change) moved today. Page 0 is the new day; a past day's page keeps
    /// its day, which now lies that much further back.
    private func dayRolledOver(from oldTodayKey: String, to newTodayKey: String) {
        if dayOffset != 0, let moved = JournalBookDays.offset(ofKey: oldTodayKey, todayKey: newTodayKey) {
            leftOffset = nil
            dayOffset = JournalBookDays.stepped(from: dayOffset, by: moved)
            seat &+= 1
        }
        scheduleCalendarRefresh()
    }

    /// Opens the month on the shown day's month, its fills read in the same update.
    private func openMonth() {
        displayedMonth = shownDate
        showsMonth = true
        loadBookIfUnlocked(reusingLoaded: true)
    }

    /// Closes the month and lets its days go (the week strips keep theirs).
    private func closeMonth() {
        showsMonth = false
        loadBookIfUnlocked(reusingLoaded: true)
    }

    /// Private re-locked: drops everything read, returns to today's page, closes the month, pops a
    /// pushed day and closes the sheets.
    private func closeBookForLock() {
        calendarRefreshTask?.cancel()
        allDays.removeAll(keepingCapacity: false)
        dayEntries.removeAll(keepingCapacity: false)
        showsMonth = false
        leftOffset = nil
        if dayOffset != 0 {
            dayOffset = 0
            seat &+= 1
        }
        displayedMonth = .now
        if !path.isEmpty { path = NavigationPath() }
        editingJournal = nil
        editingDay = nil
    }

    // MARK: Reading

    /// How long after a turn the page left is let go: the leaf's swing and a little more.
    private static var turnSettle: Duration { .milliseconds(Int(PassportTurn.duration * 1000) + 200) }

    /// The sealing coordinator activates on the next UI turn after unlock. A short newest-wins
    /// delay lets that activation land first and collapses all same-frame refresh triggers. The
    /// refresh also lets go of the page a turn left: by then its leaf has swung away.
    private func scheduleCalendarRefresh(after delay: Duration = .milliseconds(40)) {
        calendarRefreshTask?.cancel()
        calendarRefreshTask = Task {
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            leftOffset = nil
            loadBookIfUnlocked(reusingLoaded: false)
        }
    }

    /// Reads what the book draws and nothing more: the week of the page shown (and of the page a
    /// turn is leaving), the month while its sheet is up, and the shown past day's entries. The
    /// former full-history snapshot duplicated every day in the app store and, more importantly,
    /// kept hydrated journal strings after the hub re-locked; anything no longer drawn is dropped
    /// here, and everything is dropped while the hub is locked.
    ///
    /// - Parameter reusingLoaded: Keeps what is already held for a key still wanted (a page turn,
    ///   where nothing was edited); `false` reads every key afresh (after an edit, an unlock).
    private func loadBookIfUnlocked(reusingLoaded: Bool) {
        guard lockService.isUnlocked(for: .privateHub) else {
            allDays.removeAll(keepingCapacity: false)
            dayEntries.removeAll(keepingCapacity: false)
            return
        }
        let todayKey = store.todayKey
        let wanted = JournalBookDays.wantedKeys(shown: dayOffset, left: leftOffset,
                                                month: showsMonth ? displayedMonth : nil, todayKey: todayKey)
        var days: [String: FernletDay] = [:]
        days.reserveCapacity(wanted.count)
        // At most 45 keys (two weeks and a month). Loading them directly avoids materializing and
        // then filtering the app's entire uncapped day-history dictionary.
        for key in wanted {
            if reusingLoaded, let held = allDays[key] {
                days[key] = held
                continue
            }
            // Masked: in a duress decoy the book shows the decoy's own entries, never the real ones.
            let day = store.journalMasked(store.loadDay(for: key))
            if day.hasLoggedContent { days[key] = day }
        }
        allDays = days
        var entries: [String: [JournalEntry]] = [:]
        // At most two days: the page shown and the page a turn is leaving.
        for key in JournalBookDays.entryKeys(shown: dayOffset, left: leftOffset, todayKey: todayKey) {
            if reusingLoaded, let held = dayEntries[key] {
                entries[key] = held
            } else {
                // The day page's own read: sealed words opened where the journal is open, the
                // decoy's own entries in a decoy.
                entries[key] = store.loadDayWithDecryptedJournals(for: key).journals
            }
        }
        dayEntries = entries
    }

    #if DEBUG
    /// DEBUG-only capture-protection UI-test presenters (see `UITestSupport`): auto-opens
    /// ``JournalEntryEditorSheet`` (with today's first entry, or a synthetic one so the hook
    /// never depends on seeding) or ``DayEditSheet`` for today. Both sheets are otherwise only
    /// reachable by taps the forced Tier-2 cover deliberately blocks. No-ops without the flags.
    private func presentUITestJournalSheetsIfRequested() {
        if UITestSupport.shouldOpenJournalEditor {
            let entry = store.todayJournals.first
                ?? JournalEntry(text: "Capture-protection UI-test entry", tag: .neutral)
            editingJournal = JournalEntryEditTarget(entry: entry, dateKey: store.todayKey)
        } else if UITestSupport.shouldOpenDayEditSheet {
            uiTestDayEditPresented = true
        } else if UITestSupport.opensPrivateDayPage, path.isEmpty,
                  (UITestSupport.initialPrivateHubSection ?? .journal) == .journal {
            path.append(store.todayKey)
        }
    }
    #endif
}

// MARK: - Journal Sheet

/// The compose sheet for a new journal entry: a feeling chip row, a free-text editor capped at
/// 800 characters, and the daily inspiration prompt.
///
/// Saves through ``FernletStore/addJournal(text:tag:)`` (sealing happens inside the store's mutation path).
/// The inspiration chip pulls the deterministic prompt of the day from ``JournalPromptLibrary``,
/// and ``JournalContinuationDetector`` watches the text to surface a one-time-per-reason
/// ``JournalPromptNotificationView`` banner suggesting the Moments app for long reflections.
/// Chrome is the 2026-08-21 template: the draft-guard header carries Cancel and the title;
/// Save commits bottom-right.
struct JournalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// The user's term of address, which the Quiet and Tired chips agree with.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    var store: FernletStore
    @State private var text = ""
    @State private var tag: FeelingTag
    @State private var promptedReasons: Set<JournalPromptReason> = []
    @State private var journalPromptNotification: JournalPromptNotification?
    @State private var inspirationDismissed = false
    /// The World look: the prompt card's pixel ✕.
    @Environment(\.fernletFramedLook) private var look
    /// The feeling the day already carried when the sheet opened — both the starting selection and
    /// the "is this dirty?" reference point.
    private let initialTag: FeelingTag

    /// Seeds the feeling chip from today's LAST entry rather than always from `.neutral`.
    ///
    /// Scoring, the calendar tint, and the companion all read the day's last tag, so a preselected
    /// `.neutral` meant that writing a note and tapping Save silently overwrote a day already marked
    /// Bright unless the user re-tapped a chip every time.
    init(store: FernletStore) {
        self.store = store
        let seed = store.todayJournals.last?.tag ?? .neutral
        self.initialTag = seed
        _tag = State(initialValue: seed)
    }

    private var limitedText: Binding<String> {
        Binding(
            get: { text },
            set: { updateText($0) }
        )
    }

    /// Whether the sheet holds anything a swipe-down would throw away.
    private var isDirty: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || tag != initialTag
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    SheetField("Feeling") {
                        FlowLayout(spacing: 8) {
                            ForEach(FeelingTag.allCases) { option in
                                Button(option.label(addressing: termOfAddress)) { FernletFeedback.system.select(option, in: &tag) }
                                    .buttonStyle(ChipButtonStyle(selected: tag == option))
                            }
                        }
                    }

                    // Editor first, prompt under it: at the `.medium` detent the prompt card used to
                    // push the text field under the fold, so the sheet opened on everything except
                    // the thing the user came to write in.
                    SheetField("How was today?") {
                        VStack(alignment: .leading, spacing: 10) {
                            SheetTextEditor(text: limitedText, placeholder: "What happened today?", minHeight: 150)
                            inspirationChip
                        }
                    }

                    Text("\(text.count)/800")
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.dim)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(20)
                .padding(.bottom, 10)
            }

            SheetSaveBar(disabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                store.addJournal(text: text, tag: tag)
                dismiss()
                // The event only — never the entry, which is sealed and would be spoken aloud.
                Task { @MainActor in await TaskConfirmation.journalSaved.announceAfterSheetCloses() }
            }
        }
        .fernletSheetStyle()
        .overlay(alignment: .top) {
            if let journalPromptNotification {
                JournalPromptNotificationView(notification: journalPromptNotification) {
                    openJournalApp()
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: journalPromptNotification?.id)
        // A swipe-down used to throw away a typed entry with no warning. The guard also renders
        // the pinned template header (Cancel + title).
        .fernletDraftGuard(isDirty: isDirty, title: "Journal") { dismiss() }
        // Capture FRICTION (never a security control), attached at the sheet TYPE so every
        // presenter — the hub, Home's quick-log tile, the notification tap, the App Intent — is
        // covered by this one edit. A presented sheet is frontmost by construction.
        .captureProtected(surface: "journalSheet")
    }

    /// A dismissible "inspiration" chip: today's prompt from the static library (deterministic
    /// daily rotation — see `JournalPromptLibrary`; never AI, journal text is walled from models).
    /// "Start from this" inserts the prompt as a starter the user writes under; the chip hides once
    /// there's text, and dismissing it is remembered for this sheet only — never required.
    @ViewBuilder
    private var inspirationChip: some View {
        if !inspirationDismissed && text.isEmpty {
            let prompt = JournalPromptLibrary.prompt(for: store.todayKey, addressing: termOfAddress)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    // World (b3-journal-quick): the pixel star. Decorative: VoiceOver otherwise
                    // speaks the symbol before the prompt.
                    WorldSpriteView(sprite: WorldSprites.star, scale: 2)
                        .padding(.top, 3)
                        .accessibilityHidden(true)
                    Text(prompt)
                        .font(FernletFramedFont.field)
                        .foregroundStyle(WorldPalette.bark)
                        .fernletWrappingText()
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            inspirationDismissed = true
                        }
                    } label: {
                        if look != nil {
                            FernletIcon(.close, scale: 2)
                                .frame(width: 24, height: 24)
                        } else {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.slate)
                                .frame(width: 24, height: 24)
                                .background(Color.slate.opacity(0.10), in: Circle())
                        }
                    }
                    .buttonStyle(.plain)
                    .fernletTapTarget()
                    .accessibilityLabel("Dismiss the prompt")
                }
                Button("Start from this") {
                    text = prompt + "\n"
                }
                .font(FernletFramedFont.button)
                .foregroundStyle(WorldPalette.mossInk)
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                // The label alone was an 18pt-tall target.
                .fernletTapTarget()
                .accessibilityHint("Inserts the prompt so you can write under it")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            // World (b3-journal-quick): the prompt as a framed card.
            .fernletFramed(WorldTheme.framedLook, fill: WorldPalette.paper, cornerRadius: FernletFramedLook.cardRadius)
            .accessibilityIdentifier("journal.inspiration")
        }
    }

    private func updateText(_ newValue: String) {
        let cappedText = String(newValue.prefix(JournalContinuationDetector.maxCharacters))
        if cappedText != text {
            text = cappedText
        }

        if newValue.count > JournalContinuationDetector.maxCharacters {
            promptIfNeeded(.limitReached)
            return
        }

        if let reason = JournalContinuationDetector.reason(for: newValue) {
            promptIfNeeded(reason)
        }
    }

    private func promptIfNeeded(_ reason: JournalPromptReason) {
        guard promptedReasons.contains(reason) == false else { return }
        promptedReasons.insert(reason)
        showJournalPromptNotification(reason)
        reason.signalArrival()
    }

    private func showJournalPromptNotification(_ reason: JournalPromptReason) {
        let notification = JournalPromptNotification(reason: reason)
        journalPromptNotification = notification

        // The banner offers an action — it opens the long-form journaling app — so it gets the
        // stretched ACTION window, not the notice one. A prompt that has gone by the time the
        // VoiceOver cursor reaches it is the same as no prompt at all.
        let window = FernletDismissalWindow.system.window(
            standard: .seconds(6),
            assistive: FernletDismissalWindow.assistiveActionWindow)
        Task { @MainActor in
            do {
                try await Task.sleep(for: window)
            } catch {
                // Cancelled: this sheet is gone or a newer banner owns the state — touch nothing.
                return
            }
            if journalPromptNotification?.id == notification.id {
                journalPromptNotification = nil
            }
        }
    }

    private func openJournalApp() {
        journalPromptNotification = nil
        guard let url = URL(string: "moments://") else { return }
        openURL(url)
    }
}

/// Pure heuristics that decide when a journal draft has outgrown Fernlet's short-note format.
///
/// Shared by ``JournalSheet``, ``JournalEntryEditorSheet``, and ``DayEditSheet``: ``maxCharacters``
/// is the hard 800-character cap those editors enforce, and ``reason(for:)`` classifies a draft as
/// `.longReflection` (word/length thresholds, or a shorter draft with an unfinished-sounding
/// ending) or `.limitReached` so the caller can suggest continuing in the Moments app. Entirely
/// deterministic and string-local — no AI, matching the S3 wall around journal text.
struct JournalContinuationDetector {
    /// The hard cap every journal text editor enforces (characters, post-truncation).
    static let maxCharacters = 800

    /// Classifies a draft, or returns nil when it is still comfortably short.
    ///
    /// - Returns: `.limitReached` at/over ``maxCharacters``; `.longReflection` for drafts of 90+
    ///   words, 680+ characters, or 520+ characters ending mid-thought; otherwise nil (drafts
    ///   under 220 trimmed characters never prompt).
    static func reason(for text: String) -> JournalPromptReason? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 220 else { return nil }

        if trimmed.count >= maxCharacters {
            return .limitReached
        }

        let wordCount = trimmed.split { $0.isWhitespace || $0.isNewline }.count
        if wordCount >= 90 || trimmed.count >= 680 || (trimmed.count >= 520 && hasUnfinishedEnding(trimmed)) {
            return .longReflection
        }

        return nil
    }

    private static func hasUnfinishedEnding(_ text: String) -> Bool {
        let lowercased = text.lowercased()
        let unfinishedSuffixes = [",", ":", ";", "-", " and", " but", " because", " so", " then", " when", " while"]
        return unfinishedSuffixes.contains { lowercased.hasSuffix($0) }
    }
}

/// Why a "keep going in Moments" banner is being shown: an organically long reflection, or the
/// hard character limit.
///
/// Produced by ``JournalContinuationDetector`` and consumed by ``JournalPromptNotificationView``,
/// which renders the per-reason title, message, and symbol. Each reason prompts at most once per
/// editing session (the editors track a `promptedReasons` set).
enum JournalPromptReason: Hashable {
    case longReflection
    case limitReached

    /// The banner's title, resolved: it is drawn and, since B14, spoken too.
    var title: String {
        switch self {
        case .longReflection:
            String(localized: "journal.prompt.longReflection.title", defaultValue: "Keep going in Moments",
                   comment: "Title of the banner over the journal editor suggesting a long entry continue in the Moments app.")
        case .limitReached:
            String(localized: "journal.prompt.limitReached.title", defaultValue: "Journal limit reached",
                   comment: "Title of the banner over the journal editor when the entry reaches its 800-character limit.")
        }
    }

    /// The banner's sentence, resolved: drawn under the title and spoken after it.
    var message: String {
        switch self {
        case .longReflection:
            String(localized: "journal.prompt.longReflection.message",
                   defaultValue: "This is getting long enough for a dedicated journal entry.",
                   comment: "Banner over the journal editor suggesting a long entry continue in the Moments app.")
        case .limitReached:
            String(localized: "journal.prompt.limitReached.message",
                   defaultValue: "Fernlet saved the short version here. Moments is better for the rest.",
                   comment: "Banner over the journal editor when the entry reaches its 800-character limit; Moments is Apple's journaling app.")
        }
    }

    var systemImage: String {
        switch self {
        case .longReflection: "book.pages"
        case .limitReached: "text.badge.plus"
        }
    }
}

extension JournalPromptReason {
    /// What the banner's arrival feels like: the 800-character cap is a small "can't go further"
    /// (`limit`, report B14) — typing just stops there — and a long reflection is a suggestion, felt
    /// as nothing.
    var feedbackEvent: FernletFeedbackEvent? {
        switch self {
        case .limitReached: .limit
        case .longReflection: nil
        }
    }

    /// Signals the banner beyond the eye, once per reason per sheet (the editors' `promptedReasons`
    /// gate calls this only on a reason's first showing): its haptic at once, and its words to
    /// VoiceOver, which nothing moved focus to. Haptics only — the journal never makes a sound.
    ///
    /// - Parameters:
    ///   - feedback: The player; tests pass a recording one. `nil` (production) is resolved
    ///     in the body, not as a default value, as ``TaskConfirmation/announce(using:)`` does.
    ///   - announcer: The announcer, resolved the same way; tests pass a recording one.
    func signalArrival(feedback: FernletFeedback? = nil, announcer: FernletAnnouncer? = nil) {
        if let feedbackEvent { (feedback ?? .system).play(feedbackEvent) }
        (announcer ?? .system).announce(.status, resolved: String(
            localized: "journal.prompt.spoken", defaultValue: "\(title). \(message)",
            comment: "Spoken when a journal banner appears: its title, then its sentence."))
    }
}

/// One instance of the Moments-suggestion banner, identified so auto-dismissal can tell whether
/// the banner it timed out is still the one on screen.
///
/// The editors hold at most one as optional state; the fresh `id` per showing lets the 6-second
/// dismiss task no-op when a newer banner has replaced the one it was timing.
struct JournalPromptNotification: Identifiable, Equatable {
    let id = UUID()
    var reason: JournalPromptReason
}

/// The floating banner card that suggests continuing a long entry in the Moments app.
///
/// Overlaid at the top of ``JournalSheet``, ``JournalEntryEditorSheet``, and ``DayEditSheet``;
/// renders the ``JournalPromptReason``'s title/message/symbol and forwards the open-app button to
/// the hosting sheet's `moments://` launcher.
struct JournalPromptNotificationView: View {
    var notification: JournalPromptNotification
    var openJournalApp: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: notification.reason.systemImage)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Color.moss)
                .frame(width: 30, height: 30)
                .background(Color.moss.opacity(0.12), in: Circle())
                // Decorative: the title beside it says what the banner is.
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(notification.reason.title)
                    .font(.fernlet(.headerMedium))
                    .foregroundStyle(Color.bark)
                Text(notification.reason.message)
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
            }

            Spacer(minLength: 8)

            Button(action: openJournalApp) {
                Image(systemName: "arrow.up.forward.app")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.bark)
                    .frame(width: 34, height: 34)
                    .background(Color.bark.opacity(0.06), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open Moments")
        }
        .padding(14)
        .background(Color.cream, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.bark.opacity(0.10), lineWidth: 1)
        )
        .shadow(color: Color.bark.opacity(0.12), radius: 18, x: 0, y: 8)
    }
}

/// Sheet-item wrapper pairing a journal entry with the dateKey of the day it belongs to.
///
/// ``JournalView`` and ``DayDetailView`` set this as their `.sheet(item:)` state to open
/// ``JournalEntryEditorSheet``; the dateKey rides along because updating or deleting an entry
/// must target the owning day, and identity follows the entry's own id.
struct JournalEntryEditTarget: Identifiable {
    var entry: JournalEntry
    var dateKey: String

    var id: UUID { entry.id }
}

/// The edit sheet for an existing journal entry: feeling tag, capped text, and a delete action.
///
/// The editing counterpart of ``JournalSheet``, opened via ``JournalEntryEditTarget`` from an entry on
/// a Journal book page or on ``DayDetailView``. Saves through ``FernletStore/updateJournal(_:text:tag:date:)``
/// (which re-seals the narrative when the entry is sealed) and deletes through
/// ``FernletStore/deleteJournal(_:date:)``; shares the ``JournalContinuationDetector`` long-entry banner
/// with the compose sheet. Chrome is the 2026-08-21 template: the draft-guard header carries
/// Cancel and the title; Save commits bottom-right.
struct JournalEntryEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// The user's term of address, which the Quiet and Tired chips agree with.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    var store: FernletStore
    var dateKey: String
    var entry: JournalEntry

    @State private var text: String
    @State private var tag: FeelingTag
    @State private var promptedReasons: Set<JournalPromptReason> = []
    @State private var journalPromptNotification: JournalPromptNotification?
    /// The pending delete, held until the user confirms it — a sealed entry must never go on a
    /// mis-tap while scrolling this sheet.
    @State private var pendingDelete: DestructiveConfirmation?

    init(store: FernletStore, dateKey: String, entry: JournalEntry) {
        self.store = store
        self.dateKey = dateKey
        self.entry = entry
        _text = State(initialValue: entry.text)
        _tag = State(initialValue: entry.tag)
    }

    private var limitedText: Binding<String> {
        Binding(
            get: { text },
            set: { updateText($0) }
        )
    }

    /// Whether the sheet holds edits a swipe-down would throw away.
    private var isDirty: Bool {
        text != entry.text || tag != entry.tag
    }

    /// Feeling chips, the editor, its counter, and the delete affordance — the scrolling half
    /// of the editor sheet (the title lives in the pinned draft-guard header).
    private var editorScrollContent: some View {
        VStack(alignment: .leading, spacing: 22) {
            SheetField("Feeling") {
                FlowLayout(spacing: 8) {
                    ForEach(FeelingTag.allCases) { option in
                        Button(option.label(addressing: termOfAddress)) { FernletFeedback.system.select(option, in: &tag) }
                            .buttonStyle(ChipButtonStyle(selected: tag == option))
                    }
                }
            }

            SheetField("Entry") {
                SheetTextEditor(text: limitedText, placeholder: "What happened today?", minHeight: 200)
            }

            Text("\(text.count)/800")
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.dim)
                .frame(maxWidth: .infinity, alignment: .trailing)

            deleteEntryButton
        }
        .padding(20)
        .padding(.bottom, 10)
    }

    /// Destructive delete, gated behind the shared confirmation sheet. Rendered as the one
    /// full-width destructive token, ``DestructiveCardButtonStyle`` (2026-08-21 template, 2b).
    private var deleteEntryButton: some View {
        Button(role: .destructive) {
            pendingDelete = DestructiveConfirmation(
                title: "Delete this entry?",
                message: "The words you wrote for this day are sealed on this device — deleting them can't be undone.",
                confirmLabel: "Delete",
                auditEvent: "journal.entryDeleteConfirmed",
                perform: {
                    store.deleteJournal(entry, date: dateKey)
                    dismiss()
                }
            )
        } label: {
            // World (b3-journal-editor): the framed terracotta button, full width, with a pixel bin.
            HStack(spacing: 8) {
                WorldSpriteView(sprite: WorldSprites.bin, scale: 2, tint: Color.white)
                    .accessibilityHidden(true)
                Text("Delete journal entry")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.destructive))
    }

    /// The editor hosted as the root page of a `NavigationStack` of the sheet's own, whose bar is
    /// hidden, for the keyboard "Done" (Return only adds a line). Both presenters present this sheet
    /// bare, from the Private hub, where a Done declared at the sheet's root never rendered and one
    /// on a stack page does — see ``DayEditSheet``'s body (2026-10-01).
    var body: some View {
        NavigationStack {
            editorPage
                .keyboardDoneToolbar()
                .toolbar(.hidden, for: .navigationBar)
        }
        // Also at the sheet root: the guard's swipe-dismiss block is a preference of the page.
        .interactiveDismissDisabled(isDirty)
    }

    private var editorPage: some View {
        VStack(spacing: 0) {
            ScrollView {
                editorScrollContent
            }

            SheetSaveBar(disabled: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                store.updateJournal(entry, text: text, tag: tag, date: dateKey)
                dismiss()
            }
        }
        .fernletSheetStyle()
        .overlay(alignment: .top) {
            if let journalPromptNotification {
                JournalPromptNotificationView(notification: journalPromptNotification) {
                    openJournalApp()
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: journalPromptNotification?.id)
        // A swipe-down used to throw away the edit with no warning. The guard also renders the
        // pinned template header (Cancel + title).
        .fernletDraftGuard(isDirty: isDirty, title: "Edit journal") { dismiss() }
        .destructiveConfirmation($pendingDelete)
        // Capture FRICTION (never a security control), attached at the sheet TYPE so both
        // presenters (JournalView's entry rows and DayDetailView's) are covered by one edit.
        .captureProtected(surface: "journalEditor")
    }

    private func updateText(_ newValue: String) {
        let cappedText = String(newValue.prefix(JournalContinuationDetector.maxCharacters))
        if cappedText != text {
            text = cappedText
        }

        if newValue.count > JournalContinuationDetector.maxCharacters {
            promptIfNeeded(.limitReached)
            return
        }

        if let reason = JournalContinuationDetector.reason(for: newValue) {
            promptIfNeeded(reason)
        }
    }

    private func promptIfNeeded(_ reason: JournalPromptReason) {
        guard promptedReasons.contains(reason) == false else { return }
        promptedReasons.insert(reason)
        showJournalPromptNotification(reason)
        reason.signalArrival()
    }

    private func showJournalPromptNotification(_ reason: JournalPromptReason) {
        let notification = JournalPromptNotification(reason: reason)
        journalPromptNotification = notification

        // The banner offers an action — it opens the long-form journaling app — so it gets the
        // stretched ACTION window, not the notice one. A prompt that has gone by the time the
        // VoiceOver cursor reaches it is the same as no prompt at all.
        let window = FernletDismissalWindow.system.window(
            standard: .seconds(6),
            assistive: FernletDismissalWindow.assistiveActionWindow)
        Task { @MainActor in
            do {
                try await Task.sleep(for: window)
            } catch {
                // Cancelled: this sheet is gone or a newer banner owns the state — touch nothing.
                return
            }
            if journalPromptNotification?.id == notification.id {
                journalPromptNotification = nil
            }
        }
    }

    private func openJournalApp() {
        journalPromptNotification = nil
        guard let url = URL(string: "moments://") else { return }
        openURL(url)
    }
}

// MARK: - Calendar Card

/// The journal month-grid card: feeling-tinted day cells, month paging, and a tag legend.
///
/// Builds a ``JournalMonthModel`` per render from the `allDays` cache and forwards day taps
/// (by dateKey, past/today only) up to its owner: the Journal book's month sheet
/// (``JournalBookMonthSheet``), which turns the book to that day. The card chrome and paging
/// (forward past the current month disabled) come from the shared ``MonthCalendarCard``.
struct JournalCalendarCard: View {
    @Binding var displayedMonth: Date
    /// The user's term of address, which the legend's Quiet and Tired agree with.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    var allDays: [String: FernletDay]
    var todayKey: String
    /// The day the Journal book is open at, ringed as the week strip rings it (today is already
    /// outlined); nil marks none.
    var shownKey: String? = nil
    var onDayTapped: (String) -> Void

    /// Read ONCE for the whole card and used only by ``tagLegend``; ``JournalCalendarCell`` reads
    /// it once for itself. The same deliberate arrangement as ``WorkoutCalendarCard`` — the flag is
    /// threaded down as a plain `Bool` rather than read again per swatch. See
    /// ``FeelingTag/differentiatingSymbol`` for what it changes.
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    var body: some View {
        let model = JournalMonthModel(date: displayedMonth, allDays: allDays, todayKey: todayKey)
        MonthCalendarCard(displayedMonth: $displayedMonth, todayKey: todayKey) { gridDay in
            let cell = model.cell(for: gridDay)
            JournalCalendarCell(cell: cell) {
                if let key = cell.dateKey, !cell.isFuture {
                    onDayTapped(key)
                }
            }
            .journalBookShownDay(cell.dateKey != nil && cell.dateKey == shownKey && !cell.isToday)
        } footer: {
            tagLegend
        }
    }

    /// The feeling key under the grid. Wraps onto new rows rather than shrinking: at accessibility
    /// sizes the old `lineLimit(1)` + `minimumScaleFactor(0.7)` row read "Work…"/"Ten…".
    ///
    /// Under **Differentiate Without Color** the swatch becomes the same mark the day cells draw
    /// for that feeling, in the same ink, so the legend stays a working key: otherwise the cells
    /// would show shapes the legend explained only in hue. The default swatch is untouched.
    private var tagLegend: some View {
        FlowLayout(spacing: 10) {
            ForEach(FeelingTag.allCases) { tag in
                // World (b2-journal): a framed square swatch beside each word.
                PrivateLegendSwatch(fill: tag.color, label: Text(tag.label(addressing: termOfAddress)),
                                    symbol: differentiateWithoutColor ? tag.differentiatingSymbol : nil)
            }
        }
    }
}

/// The shape vocabulary that stands in for hue when **Differentiate Without Color** is on.
///
/// The journal month grid encodes all six feelings as a wash of ``FeelingTag/color`` over the card
/// surface and nothing else, so in greyscale the six categories are not merely *hard* to tell
/// apart — they are, pairwise, the same value. Measured on the light palette (`#FBF7EE` box, the
/// 28% non-today wash): `quiet` vs `hard` separate by **1.0028:1**, `neutral` vs `tired` by
/// 1.031:1 on the dark palette, and the WORST pair anywhere — across both appearances and both wash
/// strengths — reaches only **1.4205:1** (dark, the 38% today-wash; the dark 28% wash tops out at
/// 1.3046:1). Three is the WCAG 1.4.11 floor for a graphic that carries meaning; nothing here
/// reaches half of it. These symbols do.
///
/// The six are chosen for SILHOUETTE at 9pt, which is the only channel that survives that size:
/// spiky, round, square, elongated, rotated-square, three-sided. `star`/`circle`/`square`/
/// `capsule`/`diamond`/`triangle` are the same family ``WorkoutType`` already draws from in the
/// workout calendar, so the two calendars speak one visual language. The mapping is a `switch`
/// with no `default:` — a seventh feeling is a compile error, not a silent grey blob.
private extension FeelingTag {
    /// The filled SF Symbol drawn on a day cell (and in the card legend) under Differentiate
    /// Without Color. Always filled: there is no planned/logged second axis here as there is in the
    /// workout calendar, so the mark spends its whole budget on being a legible shape.
    var differentiatingSymbol: String {
        switch self {
        case .bright: "star.fill"
        case .good: "circle.fill"
        case .neutral: "square.fill"
        case .quiet: "capsule.fill"
        case .tired: "diamond.fill"
        case .hard: "triangle.fill"
        }
    }

    /// The day review's feeling phrase ("Feeling bright"), one whole phrase per case.
    ///
    /// It was `"Feeling \(label.lowercased())"`: an English word spliced around a localized one and
    /// case-folded in code, which is wrong in every language that capitalizes nouns or agrees an
    /// adjective with its subject. Switching on the case keeps a seventh feeling a compile error.
    /// Quiet and Tired describe the user (*Te sentiste cansada*), so those two agree with `address`.
    func dayBlurbPhrase(addressing address: TermOfAddress) -> String {
        switch self {
        case .bright: String(localized: "journal.day.blurb.feeling.bright", defaultValue: "Feeling bright",
                             comment: "Day review line item: the day's journal feeling was Bright")
        case .good: String(localized: "journal.day.blurb.feeling.good", defaultValue: "Feeling good",
                           comment: "Day review line item: the day's journal feeling was Good")
        case .neutral: String(localized: "journal.day.blurb.feeling.neutral", defaultValue: "Feeling neutral",
                              comment: "Day review line item: the day's journal feeling was Neutral")
        case .quiet: AddressedCopy.string(LocalizedStringResource("journal.day.blurb.feeling.quiet", defaultValue: "Feeling quiet",
                                                                  comment: "Day review line item: the day's journal feeling was Quiet"),
                                          addressing: address)
        case .tired: AddressedCopy.string(LocalizedStringResource("journal.day.blurb.feeling.tired", defaultValue: "Feeling tired",
                                                                  comment: "Day review line item: the day's journal feeling was Tired"),
                                          addressing: address)
        case .hard: String(localized: "journal.day.blurb.feeling.hard", defaultValue: "Feeling hard",
                           comment: "Day review line item: the day's journal feeling was Hard (a hard day)")
        }
    }
}

private extension SleepQuality {
    /// The day review's sleep phrase ("good sleep"), one whole phrase per case — the same fix as
    /// ``FeelingTag/dayBlurbPhrase(addressing:)``: it was `"\(label.lowercased()) sleep"`.
    var dayBlurbPhrase: String {
        switch self {
        case .poor: String(localized: "journal.day.blurb.sleep.poor", defaultValue: "poor sleep",
                           comment: "Day review line item: the night's sleep was logged as Poor")
        case .ok: String(localized: "journal.day.blurb.sleep.ok", defaultValue: "ok sleep",
                         comment: "Day review line item: the night's sleep was logged as Ok")
        case .good: String(localized: "journal.day.blurb.sleep.good", defaultValue: "good sleep",
                           comment: "Day review line item: the night's sleep was logged as Good")
        case .great: String(localized: "journal.day.blurb.sleep.great", defaultValue: "great sleep",
                            comment: "Day review line item: the night's sleep was logged as Great")
        }
    }
}

// MARK: - Calendar Cell

/// A single tappable day cell in the journal calendar grid.
///
/// Pure presentation over one ``JournalMonthCell``: feeling-tag fill, today ring, a small dot for
/// days with non-journal data, and future-day dimming/disabling all come from the model.
struct JournalCalendarCell: View {
    var cell: JournalMonthCell
    var onTap: () -> Void
    /// Read ONCE per cell and consumed only by ``feelingMark`` — never re-read per mark. See
    /// ``FeelingTag/differentiatingSymbol``.
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    /// The user's term of address, for the spoken feeling (``JournalMonthCell/accessibilityLabel(addressing:)``).
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    /// The World look: framed cells (``PrivateCalendarCellBackground``).
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button(action: onTap) {
            ZStack {
                if let look {
                    // World (b2-journal): a framed day cell — paper wash, the feeling's tint, today
                    // outlined in ink; future days stay bare.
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
                    VStack(spacing: 1) {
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
                        if cell.hasData && cell.tag == nil {
                            Rectangle()
                                .fill(look?.mark ?? Color.slate)
                                .frame(width: look != nil ? 4 : 3, height: look != nil ? 4 : 3)
                                .clipShape(look != nil ? AnyShape(Rectangle()) : AnyShape(Circle()))
                        } else {
                            Color.clear.frame(width: 3, height: 3)
                        }
                    }
                    .padding(.bottom, 2)
                }
                feelingMark
            }
        }
        .buttonStyle(.plain)
        .aspectRatio(1, contentMode: .fit)
        .disabled(cell.day == nil || cell.isFuture)
        .accessibilityLabel(cell.accessibilityLabel(addressing: termOfAddress))
    }

    /// The feeling's shape mark, drawn ONLY under **Differentiate Without Color**.
    ///
    /// With the setting off this is an `EmptyView` and the cell renders exactly as it always has —
    /// same fill, same numeral, same has-data dot — so the default appearance carries no visual
    /// risk at all. With it on the tint is *kept* and the shape is added on top: colour is never
    /// removed, it simply stops being the only channel.
    ///
    /// Ink is ``Color/bark``, not the feeling's own tint. Drawing the mark in `tag.color` (the
    /// workout calendar's choice, where the mark sits on a plain card rather than on a wash of its
    /// own hue) measures as low as **1.497:1** against the cell it sits in — a `sun` glyph on a
    /// 28% `sun` wash is very nearly invisible. `bark` measures **≥4.93:1** against all six washes
    /// in both appearances and at both wash strengths, clearing the 3:1 non-text floor everywhere.
    ///
    /// Overlaid inside the `ZStack` on an infinite frame rather than added to the numeral's
    /// `VStack`: an extra 9pt row inside that stack would grow the cell's ideal height and could
    /// push the square out of the grid at accessibility text sizes. This way the geometry and the
    /// tap target are byte-identical to the default. `isFuture` is checked first, exactly as
    /// ``JournalMonthCell/fill`` does, so a mark can never appear on a day drawn with the
    /// future wash.
    @ViewBuilder private var feelingMark: some View {
        if differentiateWithoutColor, !cell.isFuture, let tag = cell.tag {
            Image(systemName: tag.differentiatingSymbol)
                .font(.system(size: 9, weight: .black))
                .foregroundStyle(Color.bark)
                .padding(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
    }
}

// MARK: - Calendar Models

/// One cell of the journal month grid: a day number (or blank pad), the day's last feeling tag,
/// and whether the day holds any logged data at all.
///
/// Built by ``JournalMonthModel`` and rendered by ``JournalCalendarCell``. `fill` encodes the
/// hierarchy — feeling-tag tint first, then today, then a neutral "has data" wash — so the color
/// logic stays out of the view.
struct JournalMonthCell: Identifiable {
    let id = UUID()
    var day: Int?
    var dateKey: String?
    var tag: FeelingTag?
    var isToday: Bool
    var isFuture: Bool = false
    var hasData: Bool = false
    /// The already-localized ABBREVIATED weekday NAME for this day ("Wed"), spoken but never drawn
    /// — see ``accessibilityLabel(addressing:)``. Empty for a blank pad cell, and for the (unreachable in
    /// practice) day whose `Date` the layout calendar could not resolve; `weekdaylessLabel(addressing:)` is
    /// the honest fallback for that case rather than a sentence with a hole in it.
    var weekdayName: String = ""

    var fill: Color {
        if isFuture { return Color.softTaupe.opacity(0.05) }
        if let tag { return tag.color.opacity(isToday ? 0.38 : 0.28) }
        if isToday { return Color.moss.opacity(0.18) }
        if hasData { return Color.softTaupe.opacity(0.22) }
        return Color.softTaupe.opacity(day == nil ? 0.05 : 0.16)
    }

    /// The spoken cell. The feeling tag is named here because the grid encodes it as a tint alone —
    /// without it the mood a day carries is invisible to VoiceOver and to anyone who can't
    /// distinguish the tints.
    /// `Text` rather than `String`, and built by CHOOSING a whole sentence rather than appending
    /// clauses (review T2-1): a `String` reaches `.accessibilityLabel(_:)` through the verbatim
    /// overload, and a clause appended with `+=` can never be a catalog key at all. The feeling
    /// name is no longer lower-cased on the way in — `tag.label(addressing:)` is already localized,
    /// and case-folding a translated word is wrong in every language that capitalizes nouns. It is
    /// spliced in already agreed with `address`, the user's term of address (*cansada*), so the
    /// spoken word matches the chip.
    ///
    /// Every sentence now opens with the WEEKDAY (review T2-17). The drawn weekday initials came
    /// off the cells in that same review, which left "Day 14" as the entire utterance: a month
    /// grid whose cells name only an ordinal cannot be navigated by anyone who cannot see the
    /// column the cell sits in. The name comes from ``weekdayName`` — the ABBREVIATED weekday NAME
    /// ("Wed"), deliberately NOT the narrow symbol the header row draws, which VoiceOver reads out
    /// as the single letter "W". Same idiom, and the same reason, as ``WorkoutWeekCell``'s
    /// `longWeekdayText`. Today keeps saying "Today" in that slot, which is the more useful fact.
    func accessibilityLabel(addressing address: TermOfAddress) -> Text {
        guard let day, !weekdayName.isEmpty else { return weekdaylessLabel(addressing: address) }
        let dayName = isToday ? Text("Today") : Text(verbatim: weekdayName)
        if isFuture { return Text("\(dayName), day \(day)") }
        if let tag { return Text("\(dayName), day \(day), feeling \(tag.label(addressing: address))") }
        if hasData { return Text("\(dayName), day \(day), has data") }
        return Text("\(dayName), day \(day)")
    }

    /// The sentence family for a cell with no weekday to open with: a blank pad cell, or the day
    /// whose `Date` the layout calendar could not resolve.
    ///
    /// Kept as whole sentences rather than degrading to `Text("\(Text(verbatim: "")), day 5")`,
    /// which would put a leading comma into a translated string and into speech. It unwraps the
    /// day itself, so the `guard` lives here once; `address` agrees the spoken feeling.
    private func weekdaylessLabel(addressing address: TermOfAddress) -> Text {
        guard let day else { return Text("Empty calendar cell") }
        if isFuture { return Text("Day \(day)") }
        if let tag {
            return isToday
                ? Text("Today, day \(day), feeling \(tag.label(addressing: address))")
                : Text("Day \(day), feeling \(tag.label(addressing: address))")
        }
        if hasData {
            return isToday ? Text("Today, day \(day), has data") : Text("Day \(day), has data")
        }
        return isToday ? Text("Today, day \(day)") : Text("Day \(day)")
    }
}

/// Pure month-layout model for the journal calendar: title, weekday symbols, and the padded cell
/// grid with feeling tags and has-data flags attached.
///
/// Layered over the shared ``MonthGridModel`` (which owns the calendar math and canonical day
/// keys) and computed fresh each render from the `allDays` map. Today's cell deliberately carries
/// no tag (today is highlighted by the ring instead); `hasData` counts meals, workouts, sleep,
/// journals, bottles, and hygiene. A plain struct so the layout math is testable without SwiftUI.
struct JournalMonthModel {
    let monthTitle: String
    let weekdaySymbols: [String]
    let cells: [JournalMonthCell]

    private let cellsByDay: [Int: JournalMonthCell]

    init(date: Date, allDays: [String: FernletDay], todayKey: String, calendar: Calendar = .current) {
        let grid = MonthGridModel(date: date, todayKey: todayKey, calendar: calendar)

        self.monthTitle = grid.monthTitle
        self.weekdaySymbols = grid.weekdaySymbols

        let blanks = (0..<grid.leadingBlanks).map { _ in
            JournalMonthCell(day: nil, dateKey: nil, tag: nil, isToday: false, isFuture: false, hasData: false)
        }
        let days = grid.days.map { gridDay -> JournalMonthCell in
            let dayData = allDays[gridDay.dateKey]
            let tag = gridDay.isToday ? nil : dayData?.journals.last?.tag
            let hasData: Bool = {
                guard let dayData else { return false }
                return !dayData.meals.isEmpty || !dayData.workouts.isEmpty
                    || dayData.sleep != nil || !dayData.journals.isEmpty
                    || dayData.bottleCount > 0 || !dayData.hygiene.isEmpty
            }()
            return JournalMonthCell(
                day: gridDay.day,
                dateKey: gridDay.dateKey,
                tag: tag,
                isToday: gridDay.isToday,
                isFuture: gridDay.isFuture,
                hasData: hasData,
                // Spoken, never drawn (T2-17). The ABBREVIATED NAME, not the narrow initial the
                // header row uses: VoiceOver reads a narrow symbol out as one letter. `.formatted`
                // follows the user's locale, which is what a spoken weekday should do — the
                // canonical `dateKey` above is the thing that must stay locale-independent.
                weekdayName: gridDay.date?.formatted(.dateTime.weekday(.abbreviated)) ?? ""
            )
        }
        self.cells = blanks + days
        self.cellsByDay = Dictionary(uniqueKeysWithValues: zip(grid.days.map(\.day), days))
    }

    /// Returns the cell for one shared-grid slot: the blank pad cell for `nil`, else the computed
    /// cell for that day of the month.
    func cell(for gridDay: MonthGridDay?) -> JournalMonthCell {
        guard let gridDay, let cell = cellsByDay[gridDay.day] else {
            return JournalMonthCell(day: nil, dateKey: nil, tag: nil, isToday: false, isFuture: false, hasData: false)
        }
        return cell
    }
}

// MARK: - Journal Row

/// A single journal entry row: tag dot and label, the entry text (or an honest placeholder), and
/// any emotion labels.
///
/// Drawn by ``DayDetailView``; the Journal book's pages draw the same entry on ruled lines
/// (``JournalBookEntryLines``). The empty-text branch is deliberately two-way: `isQuickMood` marks
/// a genuine tag-only check-in, while empty text without that marker means the words are sealed
/// and unavailable right now (locked, or synced ahead of the sealed narrative) — the row must
/// never claim a sealed entry was "just a check-in".
struct JournalRow: View {
    var entry: JournalEntry
    /// The user's term of address, which the Quiet and Tired labels agree with.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    /// The World look: a framed swatch and the kit's type.
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if let look {
                    // World (b2-journal): the feeling as a framed square swatch, as in the legend.
                    RoundedRectangle(cornerRadius: 2).fill(entry.tag.color).frame(width: 14, height: 14)
                        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(look.ink, lineWidth: 2))
                } else {
                    Circle().fill(entry.tag.color).frame(width: 10, height: 10)
                }
                Text(entry.tag.label(addressing: termOfAddress))
                    .font(look != nil ? FernletFramedFont.field : .fernlet(.labelSmall))
                    .foregroundStyle(look?.dim ?? Color.slate)
            }
            if entry.text.isEmpty {
                if entry.isQuickMood {
                    // Positively a tag-only mood check-in (one-tap mood): no text, just the feeling above.
                    Text("A quick mood check-in.")
                        .font(.fernlet(.bubble))
                        .foregroundStyle(Color.slate)
                } else {
                    // Empty text without the check-in marker: the words are sealed and unavailable in
                    // this state (locked, or synced from another device before the sealed narrative
                    // restored) — never claim the entry was "just a check-in".
                    Text("This entry is sealed.")
                        .font(.fernlet(.bubble))
                        .foregroundStyle(Color.slate)
                }
            } else {
                Text(entry.text)
                    .font(look != nil ? FernletFramedFont.field : .fernlet(.body))
                    .foregroundStyle(look?.text ?? Color.bark)
            }
            if !entry.emotions.isEmpty {
                Text(entry.emotions.joined(separator: ", "))
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(Color.moss)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Day Detail View

/// The full-day review screen for one dateKey: summary blurb and daily score, macros and
/// micronutrients, meals, movement, water, sleep, journal entries, and the care checklist.
///
/// Pushed from a Journal book page's "The whole day". Loads its day via
/// ``FernletStore/loadDayWithDecryptedJournals(for:)``, so sealed journal text is hydrated when a key is
/// active, and refreshes after its ``DayEditSheet`` or ``JournalEntryEditorSheet`` dismisses. The
/// score card recomputes ``FernletStore/dailyHealthScore(for:day:)`` for the day; the sugar limit row
/// knowingly applies the FDA added-sugars reference to total sugar (see the inline note).
struct DayDetailView: View {
    var store: FernletStore
    var dateKey: String
    /// The user's term of address (the app root sets it from the body profile), which the review
    /// line's feeling phrase agrees with.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    /// The injected capture-friction state, read here only to RE-INJECT into the two sheets this
    /// view presents (``DayEditSheet``, ``JournalEntryEditorSheet``) — the explicit
    /// per-presentation-site convention; a missing environment object in a sheet is a runtime
    /// crash, not a compile error.
    @Environment(CaptureProtectionState.self) private var captureProtection
    @State private var day: FernletDay
    @State private var showEditSheet = false
    @State private var editingJournal: JournalEntryEditTarget?

    init(store: FernletStore, dateKey: String) {
        self.store = store
        self.dateKey = dateKey
        _day = State(initialValue: store.loadDayWithDecryptedJournals(for: dateKey))
    }

    private func refresh() {
        day = store.loadDayWithDecryptedJournals(for: dateKey)
    }

    private var date: Date {
        FernletDate.date(fromDayKey: dateKey) ?? .now
    }

    /// The page's title on the World plate: "Today", or the day ("Oct 21"). Resolved here — the
    /// plate takes a finished string — from the catalog's "Today" and the localized date format, so
    /// it never renders English in another language.
    private var plateTitle: String {
        if dateKey == store.todayKey {
            return String(localized: "Today")
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Edit day": a framed secondary with the pixel pen (`b2-journal-day`), opening ``DayEditSheet``.
    private var editDayButton: some View {
        Button { showEditSheet = true } label: {
            HStack(spacing: 8) {
                WorldSpriteView(sprite: WorldSprites.pen, scale: 2)
                    .accessibilityHidden(true)
                Text("Edit day")
            }
            .padding(.horizontal, 22)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
    }

    /// The review card's heading. `Text` for the same reason as ``navigationTitle``; the weekday is
    /// already localized by `formatted`, so it fills the `%@` of a whole sentence a translator can
    /// reorder.
    private var reviewTitle: Text {
        if dateKey == store.todayKey { return Text("Today so far") }
        let cal = Calendar.current
        if let yesterday = cal.date(byAdding: .day, value: -1, to: .now),
           FernletDate.dayKey(for: yesterday) == dateKey { return Text("Yesterday") }
        let weekday = date.formatted(.dateTime.weekday(.wide))
        return Text("Your \(weekday)", comment: "Day review heading for a past day, e.g. 'Your Tuesday'. The argument is the weekday's name.")
    }

    /// The review card's line: the on-device day summary when one exists, else a short list of
    /// what the day holds.
    ///
    /// Each list item is a WHOLE phrase from the catalog — the feeling and sleep phrases per case,
    /// the three counts plural-ruled in the catalog — and only the " · " separator joins them, the
    /// shape the Messages recipe card's subtitle uses for independent counts. It used to splice
    /// English plurals ("meal"/"meals") and lowercase a localized word in code, which no catalog
    /// could translate.
    private var reviewBlurb: String {
        if let summary = store.visibleDaySummary(of: dailyHealthScore)?.trimmingCharacters(in: .whitespacesAndNewlines), summary.isEmpty == false {
            return summary
        }
        var parts: [String] = []
        if let tag = day.journals.last?.tag { parts.append(tag.dayBlurbPhrase(addressing: termOfAddress)) }
        if day.meals.count > 0 {
            parts.append(String(localized: "journal.day.blurb.meals", defaultValue: "\(day.meals.count) meals",
                                comment: "Day review: how many meals were logged that day, e.g. '2 meals'. Plural-ruled in the catalog."))
        }
        if day.workouts.count > 0 {
            parts.append(String(localized: "journal.day.blurb.workouts", defaultValue: "\(day.workouts.count) workouts",
                                comment: "Day review: how many workouts were logged, e.g. 'a workout', '2 workouts'. Plural-ruled in the catalog; the English one-form reads 'a workout'."))
        }
        if let sleep = day.sleep { parts.append(sleep.quality.dayBlurbPhrase) }
        if day.bottleCount > 0 { parts.append(Self.bottleCountText(day.bottleCount)) }
        if parts.isEmpty {
            return String(localized: "journal.day.blurb.empty",
                          defaultValue: "Nothing logged yet. Tap \"Edit day\" to add missed details.",
                          comment: "Day review line for a day with nothing logged. 'Edit day' is the button at the top right of the screen.")
        }
        return parts.joined(separator: " · ")
    }

    /// "3 bottles" — the water count drawn in the review line and on the Water card, plural-ruled
    /// in the catalog so English never reads "1 bottles" and a translator gets every form.
    static func bottleCountText(_ count: Int) -> String {
        String(localized: "journal.day.bottleCount", defaultValue: "\(count) bottles",
               comment: "How many bottles of water were logged that day, e.g. '3 bottles'. Plural-ruled in the catalog.")
    }

    private var dailyHealthScore: DailyHealthScore {
        store.dailyHealthScore(for: dateKey, day: day)
    }

    /// Whether anything at all was logged for this day — the domain model's own definition, shared
    /// with active-day accrual and fresh-install detection so this screen can't drift from it.
    ///
    /// A day the user simply didn't track must not be graded: the computed score for an empty day
    /// lands in the terracotta band, so an untouched Tuesday used to open on a red "DAILY SCORE 31%"
    /// bar plus a macro card and a partial-nutrition warning for meals that don't exist.
    private var hasLoggedData: Bool {
        day.hasLoggedContent
    }

    private var dayScore: Double { dailyHealthScore.score }
    private var scoreState: CompanionState { dailyHealthScore.companionState }

    private var dayMacros: MacroTotals {
        day.meals.reduce(into: MacroTotals()) { totals, meal in
            totals.add(meal.macros)
        }
    }

    private var dayMicronutrients: Micronutrients {
        Micronutrients.totals(for: day.meals)
    }

    private var micronutrientRows: [DayMicronutrientBreakdownRow] {
        let tracked = MicronutrientGapAnalyzer.trackedNutrients.compactMap { nutrient -> DayMicronutrientBreakdownRow? in
            guard let value = nutrient.value(dayMicronutrients) else { return nil }
            return DayMicronutrientBreakdownRow(
                name: nutrient.displayName,
                value: value,
                target: nutrient.recommendedDailyAmount,
                unit: nutrient.unit,
                isLimit: false
            )
        }
        let limitRows: [DayMicronutrientBreakdownRow] = [
            dayMicronutrients.sodium.map {
                DayMicronutrientBreakdownRow(
                    name: String(localized: "journal.day.micronutrient.sodium", defaultValue: "Sodium",
                                 comment: "Day review micronutrient row: sodium, shown against its daily limit"),
                    value: $0, target: Double(store.nutritionTargets.sodiumLimit), unit: "mg", isLimit: true)
            },
            dayMicronutrients.saturatedFat.map {
                DayMicronutrientBreakdownRow(
                    name: String(localized: "journal.day.micronutrient.saturatedFat", defaultValue: "Saturated fat",
                                 comment: "Day review micronutrient row: saturated fat, shown against its daily limit"),
                    value: $0, target: Double(store.nutritionTargets.saturatedFatLimit), unit: "g", isLimit: true)
            },
            dayMicronutrients.sugar.map {
                // The 50 g reference is the FDA **added-sugars** DRV
                // (`FDADailyValues.addedSugarsLimitGrams`). This row shows *total* sugar
                // (`dayMicronutrients.sugar`), so applying the added-sugars ceiling here is
                // an intentional over-strict approximation — the catalog does not separate
                // added from total sugar per food. Kept as-is (not redesigned); the label
                // stays "Sugar" because the value is total sugar, not added sugar.
                DayMicronutrientBreakdownRow(
                    name: String(localized: "journal.day.micronutrient.sugar", defaultValue: "Sugar",
                                 comment: "Day review micronutrient row: total sugar, shown against a daily limit"),
                    value: $0, target: FDADailyValues.addedSugarsLimitGrams, unit: "g", isLimit: true)
            }
        ].compactMap { $0 }
        return Array((tracked + limitRows).prefix(12))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // World (b2-journal-day): the plate carries the title and Back, so Edit day sits at
                // the top of the page as a framed secondary, right-aligned.
                editDayButton
                    .frame(maxWidth: .infinity, alignment: .trailing)
                reviewCard
                // Nutrition cards only when there is nutrition: an untracked day showed a full
                // macro card of targets (read as intake) and a micronutrient warning about meals
                // that were never logged.
                if hasLoggedData {
                    // "Macros", not "Macros today" — this screen shows a PAST day — and the fiber
                    // footer names what was actually eaten rather than reprinting the target. Both
                    // are what `MacroCard`'s `title:` / `fiberIntake:` parameters exist for.
                    MacroCard(
                        totals: dayMacros,
                        targets: store.nutritionTargets,
                        showCalories: store.settings.showCalories,
                        title: "Macros",
                        fiberIntake: dayMicronutrients.fiber
                    )
                    micronutrientBreakdown
                }
                mealsSection
                movementSection
                HStack(alignment: .top, spacing: 12) {
                    waterCard.frame(maxWidth: .infinity)
                    sleepCard.frame(maxWidth: .infinity)
                }
                journalsSection
                careCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .fernletPageBackground()
        // World: the plate's title ("Today", or "Oct 21") with Back to the Private panel; outside a
        // plate this is the inline navigation title it always was.
        .fernletPushedPage(verbatim: plateTitle)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showEditSheet, onDismiss: refresh) {
            DayEditSheet(store: store, dateKey: dateKey, initialDay: day)
                .fernletSheet()
                .environment(captureProtection)
        }
        .sheet(item: $editingJournal, onDismiss: refresh) { target in
            // `.large` only — see the note on JournalView's presentation of the same sheet.
            JournalEntryEditorSheet(store: store, dateKey: target.dateKey, entry: target.entry)
                .fernletSheet()
                .environment(captureProtection)
        }
    }

    private var micronutrientBreakdown: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel("Micronutrients")
                    Spacer()
                    Text(micronutrientRows.isEmpty ? "No snapshots" : "\(micronutrientRows.count) tracked")
                        .font(.fernlet(.stat))
                        .foregroundStyle(Color.slate)
                }
                // Only meaningful once meals exist: with none, "some meals were logged without
                // micronutrients" describes meals that were never logged at all.
                if !day.meals.isEmpty, dayMicronutrients.completeness < 0.5 {
                    Text("Partial nutrition data — some meals were logged without micronutrients.")
                        .font(.fernlet(.bodySmall))
                        .foregroundStyle(Color.slate)
                        .fernletWrappingText()
                }
                if micronutrientRows.isEmpty {
                    EmptyState(text: "Meal micronutrient snapshots will appear here.")
                } else {
                    VStack(spacing: 10) {
                        ForEach(micronutrientRows) { row in
                            DayMicronutrientRow(row: row)
                        }
                    }
                }
            }
        }
    }

    private var reviewCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                reviewTitle
                    .font(FernletFramedFont.sheetTitle)
                    .foregroundStyle(WorldPalette.bark)
                Text(reviewBlurb)
                    .font(FernletFramedFont.field)
                    .foregroundStyle(WorldPalette.dim)
                    .fixedSize(horizontal: false, vertical: true)
                FernletDottedRule()
                    .padding(.vertical, 2)
                if hasLoggedData {
                    HStack {
                        SectionLabel("Daily score")
                        Spacer()
                        Text("\(Int(dayScore * 100))%")
                            .font(FernletFramedFont.fieldBold)
                            .foregroundStyle(WorldPalette.mossInk)
                    }
                    // World (b2-journal-day): the day's score as the status plate's six hearts.
                    DayScoreHearts(score: dayScore)
                } else {
                    // A day nobody logged isn't a bad day — never grade it.
                    Text("No score — nothing was logged")
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.slate)
                        .tracking(0.5)
                        .textCase(.uppercase)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var mealsSection: some View {
        FernletScrollSection("Food eaten") {
            if day.meals.isEmpty {
                EmptyState(text: "No meals logged")
            } else {
                ForEach(Array(day.meals.enumerated()), id: \.element.id) { index, meal in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: meal.shownName)
                                .font(.fernlet(.body))
                                .foregroundStyle(Color.bark)
                            Text("P \(meal.macros.protein)g · C \(meal.macros.carbs)g · F \(meal.macros.fat)g")
                                .font(.fernlet(.stat))
                                .foregroundStyle(Color.slate)
                            // The licence notice for an attributed food source (Open Food Facts,
                            // ODbL), already localized by the domain model (tracker §2.6).
                            if let attribution = store.dataAttribution(for: meal) {
                                Text(verbatim: attribution)
                                    .font(.fernlet(.labelSmall))
                                    .foregroundStyle(Color.slate)
                                    .accessibilityIdentifier("journal.dayDetail.mealAttribution")
                            }
                        }
                        Spacer()
                        // World (b2-journal-day): the meal type as a framed tag.
                        FernletTag(text: Text(verbatim: meal.mealType.displayName), fill: WorldPalette.gameCream)
                    }
                    .padding(.vertical, 4)
                    if index < day.meals.count - 1 { FernletRowDivider() }
                }
            }
        }
    }

    private var movementSection: some View {
        FernletScrollSection("Movement") {
            if day.workouts.isEmpty {
                EmptyState(text: "No workouts logged")
            } else {
                ForEach(Array(day.workouts.enumerated()), id: \.element.id) { index, workout in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(workout.displayedName)
                            .font(.fernlet(.body))
                            .foregroundStyle(Color.bark)
                        // `displayWord`, not the frozen `rawValue`: the type beside it was already
                        // localized, so this line read half-translated.
                        Text(verbatim: "\(workout.type.displayName) · \(workout.intensity.displayWord.localizedCapitalized)")
                            .font(.fernlet(.labelSmall))
                            .foregroundStyle(Color.slate)
                    }
                    .padding(.vertical, 4)
                    if index < day.workouts.count - 1 { FernletRowDivider() }
                }
            }
        }
    }

    private var waterCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Water")
                    Spacer()
                    // Filled when logged, outlined when not: the pixel drop carries the state at
                    // full strength (World, b2-journal-day).
                    WorldSpriteView(sprite: WorldSprites.drop, scale: 3, variant: .drop(full: day.bottleCount > 0))
                        .accessibilityHidden(true)
                }
                (day.bottleCount == 0 ? Text("None logged") : Text(verbatim: Self.bottleCountText(day.bottleCount)))
                    .font(.fernlet(.stat))
                    .foregroundStyle(day.bottleCount == 0 ? Color.slate : Color.bark)
                if day.bottleCount > 0 {
                    Text("\(day.bottleCount * store.settings.bottleOz) oz total")
                        .font(.fernlet(.stat))
                        .foregroundStyle(Color.slate)
                }
            }
        }
    }

    private var sleepCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Rest")
                    Spacer()
                    // The pixel moon in the dim ink token: the sprite's own cream all but vanishes on
                    // light paper. The line below says whether the night was logged.
                    WorldSpriteView(sprite: WorldSprites.moon, scale: 3, tint: WorldPalette.dim)
                        .accessibilityHidden(true)
                }
                if let sleep = day.sleep {
                    Text(sleep.quality.label)
                        .font(.fernlet(.body))
                        .foregroundStyle(Color.bark)
                    if let hours = sleep.hours {
                        let h = hours.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(hours)) : String(hours)
                        Text("\(h)h")
                            .font(.fernlet(.stat))
                            .foregroundStyle(Color.slate)
                    }
                } else {
                    Text("Not logged")
                        .font(.fernlet(.body))
                        .italic()
                        .foregroundStyle(Color.slate)
                }
            }
        }
    }

    private var journalsSection: some View {
        FernletScrollSection("Journal entries") {
            if day.journals.isEmpty {
                EmptyState(text: "No journal entries")
            } else {
                ForEach(Array(day.journals.enumerated()), id: \.element.id) { index, entry in
                    Button { editingJournal = JournalEntryEditTarget(entry: entry, dateKey: dateKey) } label: {
                        JournalRow(entry: entry)
                    }
                    .buttonStyle(.plain)
                    if index < day.journals.count - 1 { FernletRowDivider() }
                }
            }
        }
    }

    private var careCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                let progress = store.personalCareProgress(for: day)
                HStack {
                    SectionLabel("Care checklist")
                    Spacer()
                    Text("\(progress.completed)/\(progress.total)")
                        .font(.fernlet(.stat))
                        .foregroundStyle(progress.completed == progress.total ? Color.moss : Color.slate)
                }
                HStack(spacing: 3) {
                    ForEach(store.personalCareTasks) { task in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(store.isPersonalCareTaskCompleted(task, in: day) ? Color.moss : Color.bark.opacity(0.1))
                            .frame(height: 6)
                    }
                }
                PersonalCareTaskGrid {
                    ForEach(store.personalCareTasks) { task in
                        // `displayLabel`, not the stored `label`: a built-in task's stored label is
                        // the English baked in at first launch, and only `displayLabel` resolves it
                        // in the current language (a user's own task draws its own words either way).
                        Label(task.displayLabel, systemImage: task.systemImage)
                            .font(.fernlet(.labelSmall))
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(store.isPersonalCareTaskCompleted(task, in: day) ? Color.moss : Color.slate)
                            .background(
                                store.isPersonalCareTaskCompleted(task, in: day) ? Color.moss.opacity(0.12) : Color.bark.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 10)
                            )
                    }
                }
            }
        }
    }
}

/// The personal-care task grid's shared layout: one adaptive column whose minimum width grows
/// with Dynamic Type.
///
/// The same chip grid is drawn twice — read-only on ``DayDetailView``'s care card and tappable in
/// the journal sheet's personal-care field — and both stated the adaptive column's minimum as a
/// bare `108`. A bare number cannot scale, so at accessibility text sizes the cell held its 108pt
/// while the label inside it grew, and `.lineLimit(1)` turned "Brush teeth" into "Brush…"
/// (accessibility review T2-11 / wall rule A5-GRID-SCALES).
///
/// The wrapper exists so ONE ``cellMinimum`` serves both call sites: `@ScaledMetric` reads the
/// environment, so it has to live on a view — it cannot be a shared constant without becoming a
/// mutable global, which the Power-of-10 wall forbids. Callers supply only the cells.
private struct PersonalCareTaskGrid<Content: View>: View {
    /// The grid's cells, supplied by the call site.
    private let content: () -> Content
    /// The adaptive column's minimum width. `108` is the value at the default text size, so
    /// nothing moves for a user who never changed it; `relativeTo: .caption` is the style
    /// `.fernlet(.labelSmall)` — the chips' own font — resolves against, so cell and label grow
    /// together.
    @ScaledMetric(relativeTo: .caption) private var cellMinimum: CGFloat = 108

    /// Creates the grid around caller-supplied cells.
    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: cellMinimum), spacing: 6)], spacing: 6, content: content)
    }
}

/// Row model for one micronutrient in the day breakdown: value, target-or-limit, and derived
/// progress, display strings, and status color.
///
/// Built by ``DayDetailView`` from the day's summed `Micronutrients` (tracked nutrients get
/// targets; sodium, saturated fat, and sugar get limits) and rendered by ``DayMicronutrientRow``.
/// For limits the status flips at the ceiling; for targets it grades by progress.
struct DayMicronutrientBreakdownRow: Identifiable {
    var name: String
    var value: Double
    var target: Double
    var unit: String
    var isLimit: Bool

    var id: String { "\(name)-\(unit)" }

    var progress: Double {
        // Same reasoning as `formatted(_:)`: a persisted non-finite total must not reach the bar's
        // width (a NaN fraction paints a CoreGraphics error, not a bar).
        guard target > 0, value.isFinite else { return 0 }
        return min(max(value / target, 0), 1)
    }

    var displayValue: String {
        "\(Self.formatted(value))\(unit)"
    }

    /// "limit 2300mg" / "target 28g": one whole phrase per kind, so the word and the amount can be
    /// reordered by a translator. It used to splice an English "limit"/"target" into the string.
    var targetText: String {
        let amount = "\(Self.formatted(target))\(unit)"
        return isLimit
            ? String(localized: "journal.day.micronutrient.limit", defaultValue: "limit \(amount)",
                     comment: "Day review micronutrient row: the daily ceiling, e.g. 'limit 2300mg'. The argument is the amount with its unit.")
            : String(localized: "journal.day.micronutrient.target", defaultValue: "target \(amount)",
                     comment: "Day review micronutrient row: the daily goal, e.g. 'target 28g'. The argument is the amount with its unit.")
    }

    var statusColor: Color {
        if isLimit {
            return value <= target ? .moss : .terracotta
        }
        if progress >= 0.7 { return .moss }
        if progress >= 0.35 { return .goldenrod }
        return .slate
    }

    /// Largest amount this row will render as a number. R5: the value is a SUM of meal snapshots,
    /// which can carry peer- or page-supplied numbers persisted (and CloudKit-synced) before the
    /// import sanitisers existed, and `Int(_: Double)` TRAPS outside `Int`'s range. A wire fix
    /// cannot heal an already-poisoned row, so this renderer must be total.
    private static let maxDisplayableAmount = 1_000_000_000.0

    private static func formatted(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        let bounded = min(max(value, 0), maxDisplayableAmount)
        if bounded >= 100 || bounded.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(bounded.rounded()))"
        }
        return bounded.formatted(.number.precision(.fractionLength(1)))
    }
}

/// The rendered micronutrient row: name, value, a thin progress bar, and the target/limit caption.
///
/// Pure presentation over one ``DayMicronutrientBreakdownRow``; all color and progress decisions
/// live in the model.
struct DayMicronutrientRow: View {
    var row: DayMicronutrientBreakdownRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(row.name)
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(Color.bark)
                Spacer()
                Text(row.displayValue)
                    .font(.fernlet(.stat))
                    .foregroundStyle(row.statusColor)
            }
            HStack(spacing: 8) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color.bark.opacity(0.10))
                        RoundedRectangle(cornerRadius: 4)
                            .fill(row.statusColor.opacity(0.85))
                            .frame(width: proxy.size.width * row.progress)
                    }
                }
                .frame(height: 7)
                Text(row.targetText)
                    .font(.fernlet(.stat))
                    .foregroundStyle(Color.slate)
                    .frame(width: 82, alignment: .trailing)
            }
        }
    }
}

// MARK: - Day Edit Sheet

/// The catch-up editor for a whole (usually past) day: add a journal entry, meals and workouts,
/// and set water, sleep, and personal-care completion in one pass.
///
/// Opened from ``DayDetailView``'s "Edit day" button and from a past day's page of the Journal book
/// (its own "Edit day"). Meals and workouts go through the full Log meal
/// and Log workout sheets (``MealSheet``, ``WorkoutSheet``) opened for this day (owner, 2026-11-30):
/// Check this meal, barcode, exercises set by set and the rest, each logged on that sheet's own Save
/// and listed here with a Remove (a workout for a past day is stamped noon there, as Log workout does).
/// Water and care are always written on this sheet's Save; sleep only when it existed or the user
/// actually entered something; a journal entry only when non-empty — all through the corresponding
/// ``FernletStore`` dated mutation methods, so a past day's journal text still flows through the
/// sealing path. Shares the ``JournalContinuationDetector`` long-entry banner. Chrome is the
/// 2026-08-21 template: the draft-guard header carries Cancel and the dated title; Save commits
/// bottom-right.
struct DayEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    /// The user's term of address, which the Quiet and Tired chips agree with.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    /// Stacks the slot buttons in one column at accessibility sizes.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var store: FernletStore
    var dateKey: String
    let initialDay: FernletDay

    @State private var journalText = ""
    /// Nil until the user taps a chip: a preselected "Neutral" made a day with no journal look
    /// pre-filled, and saving one then wrote a feeling the user never chose.
    @State private var journalTag: FeelingTag?
    @State private var promptedReasons: Set<JournalPromptReason> = []
    @State private var journalPromptNotification: JournalPromptNotification?
    /// The day's meals as they stand now, reloaded when a sheet over this one closes.
    @State private var dayMeals: [Meal]
    /// The day's workouts as they stand now, reloaded when a sheet over this one closes or a row
    /// edits or removes its workout.
    @State private var dayWorkouts: [Workout]
    /// The sheet open over this one (Log meal for a slot, Adjust meal, Log workout), if any.
    @State private var openFlow: DayEditFlow?
    /// The meal ✕'s confirmation, as on Food.
    @State private var pendingMealRemoval: DestructiveConfirmation?
    /// A remove whose past-day write failed (R7): the meal is still there, and an alert says so.
    @State private var removeFailed = false
    @State private var bottleCount: Int
    /// Nil when the day has no sleep entry and the user hasn't chosen one — an unselected row means
    /// "no change", never "Ok".
    @State private var sleepQuality: SleepQuality?
    @State private var sleepHoursText: String
    @State private var sleepNote: String
    @State private var completedPersonalCareTaskIDs: Set<String>

    private var limitedJournalText: Binding<String> {
        Binding(
            get: { journalText },
            set: { updateJournalText($0) }
        )
    }

    /// R3: the optional sleep note is bounded where the text enters, so an unbounded paste never
    /// reaches the day snapshot.
    private static let maxSleepNoteLength = 200

    private var limitedSleepNote: Binding<String> {
        Binding(
            get: { sleepNote },
            set: { sleepNote = String($0.prefix(Self.maxSleepNoteLength)) }
        )
    }

    init(store: FernletStore, dateKey: String, initialDay: FernletDay) {
        self.store = store
        self.dateKey = dateKey
        self.initialDay = initialDay
        _dayMeals = State(initialValue: initialDay.meals)
        _dayWorkouts = State(initialValue: initialDay.workouts)
        _bottleCount = State(initialValue: initialDay.bottleCount)
        _sleepQuality = State(initialValue: initialDay.sleep?.quality)
        _sleepHoursText = State(initialValue: Self.hoursText(initialDay.sleep?.hours))
        _sleepNote = State(initialValue: initialDay.sleep?.note ?? "")
        _completedPersonalCareTaskIDs = State(initialValue: initialDay.completedPersonalCareTaskIDs)
    }

    /// The editable text for a stored sleep duration. Shared by the initial value and the
    /// dirty-check, so "unchanged" can never drift from "what was seeded".
    private static func hoursText(_ hours: Double?) -> String {
        guard let hours else { return "" }
        return hours.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(hours)) : String(hours)
    }

    /// Whether this catch-up sheet holds anything a swipe-down would throw away (a chosen feeling
    /// counts, words or not).
    private var isDirty: Bool {
        journalTag != nil || savesSomething
    }

    /// Whether Save writes anything to the day: ``isDirty`` less a feeling with no words, which the
    /// journal keeps no entry for. Save confirms only this.
    private var savesSomething: Bool {
        !journalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || bottleCount != initialDay.bottleCount
            || sleepQuality != initialDay.sleep?.quality
            || sleepHoursText != Self.hoursText(initialDay.sleep?.hours)
            || sleepNote != (initialDay.sleep?.note ?? "")
            || completedPersonalCareTaskIDs != initialDay.completedPersonalCareTaskIDs
    }

    private var formattedDate: String {
        guard let d = FernletDate.date(fromDayKey: dateKey) else { return dateKey }
        return d.formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    /// The editor hosted as the root page of a `NavigationStack` of the sheet's own, whose bar is
    /// hidden, for the one thing the stack is there for: the keyboard "Done" over the sleep hours'
    /// decimal pad (no return key) and the journal note. Both presenters present this sheet bare,
    /// from the Private hub, and there a Done declared at the sheet's root never rendered — on any
    /// modifier position, with the presentation delayed or not — while one on a stack page does
    /// (iPhone 17 simulator, iOS 26.5, 2026-10-01).
    var body: some View {
        NavigationStack {
            editorPage
                .keyboardDoneToolbar()
                .toolbar(.hidden, for: .navigationBar)
        }
        // Also at the sheet root, as `RecipeSheet` does: the guard's swipe-dismiss block is a
        // preference of the page inside the stack.
        .interactiveDismissDisabled(isDirty)
        .sheet(item: $openFlow, onDismiss: reloadLogged) { flow in
            flowSheet(flow)
        }
        .destructiveConfirmation($pendingMealRemoval)
        .fernletPrompt("Couldn't remove this", isPresented: $removeFailed, tone: .problem) {
            FernletPromptButton("OK", role: .cancel) {}
        } message: {
            Text("It's still on this day. Try again in a moment.")
        }
    }

    private var editorPage: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    journalField
                    mealsField
                    workoutsField
                    waterField
                    sleepField
                    personalCareField
                }
                .padding(20)
                .padding(.bottom, 10)
            }

            SheetSaveBar(label: "Save") { saveTapped() }
        }
        .fernletSheetStyle()
        .overlay(alignment: .top) {
            if let journalPromptNotification {
                JournalPromptNotificationView(notification: journalPromptNotification) {
                    openJournalApp()
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: journalPromptNotification?.id)
        // A swipe-down used to throw away a whole day's catch-up with no warning. The guard also
        // renders the pinned template header (Cancel + title; "Edit %@" localizes around the
        // runtime date).
        .fernletDraftGuard(isDirty: isDirty, title: "Edit \(formattedDate)") { dismiss() }
        // Capture FRICTION (never a security control): a past day's edit sheet can hold that
        // day's journal text, so it is one of the six in-scope surfaces.
        .captureProtected(surface: "dayEdit")
    }

    /// Feeling chips + the 800-character journal editor for the edited day.
    private var journalField: some View {
        SheetField("Journal entry") {
            VStack(alignment: .leading, spacing: 10) {
                FlowLayout(spacing: 8) {
                    ForEach(FeelingTag.allCases) { option in
                        Button(option.label(addressing: termOfAddress)) { FernletFeedback.system.select(option, in: &journalTag) }
                            .buttonStyle(ChipButtonStyle(selected: journalTag == option))
                    }
                }
                SheetTextEditor(text: limitedJournalText, placeholder: "Add a note about this day…", minHeight: 100)
                // A feeling alone saved nothing, silently (the journal keeps no entry without words, as
                // the Journal sheet's disabled Save says). Now it says so where the words go.
                if journalTag != nil, journalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Add a few words to save this feeling.")
                        .font(FernletFramedFont.field)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                        .accessibilityIdentifier("dayEdit.feelingNeedsWords")
                }
                Text("\(journalText.count)/800")
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.dim)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    /// The sheet a flow opens over this one, for this day.
    @ViewBuilder private func flowSheet(_ flow: DayEditFlow) -> some View {
        switch flow {
        case .logMeal(let slot):
            MealSheet(store: store, onLogged: mealReporter,
                      seed: MealSheetSeed(description: "", mealType: slot), dateKey: dateKey)
                .fernletSheetChrome(anchor: "sheet.meal", detents: [.large])
        case .adjustMeal(let meal):
            MealCorrectionSheet(store: store, meal: meal, dateKey: dateKey)
                .fernletSheetChrome(anchor: "sheet.mealCorrection", detents: [.large])
        case .logWorkout:
            // Log workout announces itself as it closes ("Workout logged.").
            WorkoutSheet(store: store, dateKey: dateKey)
                .fernletSheetChrome(anchor: "sheet.workout", detents: [.large])
        }
    }

    /// The day's meals as Food draws them (``DayEditMealCard``: tap to Adjust, ✕ to remove), then one
    /// button per slot, each opening Log meal for this day with that slot picked (owner, 2026-11-30:
    /// a day's meals logged one quick log each, never all filed under one slot).
    private var mealsField: some View {
        SheetField("Meals") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(dayMeals.prefix(Self.maxListedRows)) { meal in
                    DayEditMealCard(store: store, meal: meal,
                                    onDelete: { confirmRemoveMeal(meal) },
                                    onCorrect: { openFlow = .adjustMeal(meal) })
                }
                Text("Add a meal")
                    .font(FernletFramedFont.field)
                    .foregroundStyle(WorldPalette.dim)
                    .padding(.top, dayMeals.isEmpty ? 0 : 6)
                LazyVGrid(columns: Self.slotColumns(for: dynamicTypeSize), spacing: 8) {
                    ForEach(Self.slotButtons, id: \.self) { slot in
                        Button { openFlow = .logMeal(slot) } label: {
                            Text(verbatim: slot.displayName).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ActionPillButtonStyle(.secondary))
                        .accessibilityLabel(Text("Add \(slot.displayName)"))
                        .accessibilityInputLabels([Text(verbatim: slot.displayName), Text("Add \(slot.displayName)")])
                        .accessibilityIdentifier("dayEdit.addMeal.\(slot.rawValue)")
                    }
                }
            }
        }
    }

    /// The four slot buttons; Pre- and Post-workout stay on Log meal's own meal type menu.
    private static let slotButtons: [MealType] = [.breakfast, .lunch, .dinner, .snack]

    /// Two columns, or one at accessibility sizes so "Breakfast" never truncates.
    private static func slotColumns(for size: DynamicTypeSize) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: size.isAccessibilitySize ? 1 : 2)
    }

    /// Bounds the listed rows (Power of 10 rule 2); a day holds far fewer meals or workouts.
    private static let maxListedRows = 40

    /// Log meal's reporter here: the meals it logged land with the toast's one haptic (`caveat` when
    /// the photo couldn't be kept) and are spoken. The app's toast overlays the tab pages, under this
    /// sheet, so its Undo would never be seen; the new meal's ✕ is right here instead.
    private var mealReporter: MealLogReporter {
        MealLogReporter { meals, _, landedWithCaveat in
            FernletFeedback.system.play(landedWithCaveat ? .caveat : .done)
            Task { @MainActor in
                await TaskConfirmation.mealAddedToDay(count: meals.count).announceAfterSheetCloses()
            }
        }
    }

    /// Re-reads the day's meals and workouts.
    private func reloadLogged() {
        let day = store.loadDay(for: dateKey)
        dayMeals = day.meals
        dayWorkouts = day.workouts
    }

    /// The meal ✕: the same confirmation Food asks, then the removal from this day.
    private func confirmRemoveMeal(_ meal: Meal) {
        pendingMealRemoval = DestructiveConfirmation(
            title: "Remove this meal?",
            message: "\u{201C}\(meal.shownName)\u{201D} and any photo attached to it are removed from this device. Fernlet can't undo this.",
            confirmLabel: "Remove",
            auditEvent: "meal.deleteConfirmed",
            tone: .ask,
            perform: { removeMeal(meal) }
        )
    }

    /// Removes a meal from this day (Food's ✕ for today, the toast Undo's day-aware path otherwise).
    private func removeMeal(_ meal: Meal) {
        guard store.deleteMeal(meal, loggedTo: dateKey) else {
            removeFailed = true
            return
        }
        reloadLogged()
        TaskConfirmation.mealUndone(count: 1).announce()
    }

    /// The day's workouts as Move's day page draws them (``WorkoutRow``: Edit, and Remove with its
    /// confirmation), then "Add a workout", which opens Log workout for this day.
    private var workoutsField: some View {
        SheetField("Workouts") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(dayWorkouts.prefix(Self.maxListedRows)) { workout in
                    WorkoutRow(store: store, workout: workout, date: dateKey, onChanged: reloadLogged)
                }
                Button { openFlow = .logWorkout } label: {
                    Text("Add a workout").frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .accessibilityIdentifier("dayEdit.addWorkout")
            }
        }
    }

    /// The water-bottle stepper (0…30). World (b3-day-edit): "Water" in a framed card, the bottles on
    /// the framed stepper.
    private var waterField: some View {
        FernletCard {
            HStack {
                Text("Water")
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(WorldPalette.bark)
                Spacer(minLength: 8)
                FernletStepper("Bottles: \(bottleCount)", value: steppedBottleCount, in: 0...WaterSheet.maximumBottles, step: 1,
                               display: Text("Bottles: \(bottleCount)"))
            }
        }
    }

    /// The bottle count, felt as the Water sheet's steps are: a `tick` per bottle, `limit` at 0 or the cap.
    private var steppedBottleCount: Binding<Int> {
        Binding(
            get: { bottleCount },
            set: { newCount in
                bottleCount = newCount
                FernletFeedback.system.play(WaterSheet.stepEvent(after: newCount))
            }
        )
    }

    /// Sleep quality chips, the hours field, and the optional sleep note.
    private var sleepField: some View {
        SheetField("Sleep") {
            VStack(spacing: 10) {
                FlowLayout(spacing: 8) {
                    ForEach(SleepQuality.allCases) { option in
                        Button(option.label) { FernletFeedback.system.select(option, in: &sleepQuality) }
                            .buttonStyle(ChipButtonStyle(selected: sleepQuality == option))
                    }
                }
                // The chosen quality's line, as the Sleep sheet shows it (none until one is chosen).
                if let sleepQuality {
                    Text(sleepQuality.description)
                        .font(FernletFramedFont.field)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 12) {
                    TextField("Hours (e.g. 7.5)", text: $sleepHoursText, prompt: .fieldPrompt("Hours (e.g. 7.5)"))
                        .keyboardType(.decimalPad)
                        .sheetTextInput(font: .fernlet(.label))
                    TextField("Note (optional)", text: limitedSleepNote, prompt: .fieldPrompt("Note (optional)"))
                        .submitLabel(.done)
                        .sheetTextInput()
                }
            }
        }
    }

    /// The personal-care task grid for the edited day.
    private var personalCareField: some View {
        SheetField("Personal care") {
            PersonalCareTaskGrid {
                ForEach(store.personalCareTasks) { task in
                    Button { togglePersonalCareTask(task) } label: {
                        // `displayLabel`: see the same chip on ``DayDetailView``'s care card. World
                        // (b3-day-edit): a framed chip with the task's pixel icon.
                        HStack(spacing: 6) {
                            WorldSpriteView(sprite: PersonalCareSprites.sprite(forSymbol: task.systemImage), scale: 2,
                                    tint: PersonalCareSprites.tint(forSymbol: task.systemImage))
                                .accessibilityHidden(true)
                            Text(task.displayLabel)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(ChipButtonStyle(selected: completedPersonalCareTaskIDs.contains(task.id)))
                }
            }
        }
    }

    /// Checks a care task off or back on, felt as the Home care card's are (B11): `logged` for a
    /// check-off, `tick` for taking one back.
    private func togglePersonalCareTask(_ task: PersonalCareTask) {
        if completedPersonalCareTaskIDs.contains(task.id) {
            completedPersonalCareTaskIDs.remove(task.id)
            FernletFeedback.system.play(.tick)
        } else {
            completedPersonalCareTaskIDs.insert(task.id)
            FernletFeedback.system.play(.logged)
        }
    }

    private func updateJournalText(_ newValue: String) {
        let cappedText = String(newValue.prefix(JournalContinuationDetector.maxCharacters))
        if cappedText != journalText {
            journalText = cappedText
        }

        if newValue.count > JournalContinuationDetector.maxCharacters {
            promptIfNeeded(.limitReached)
            return
        }

        if let reason = JournalContinuationDetector.reason(for: newValue) {
            promptIfNeeded(reason)
        }
    }

    private func promptIfNeeded(_ reason: JournalPromptReason) {
        guard promptedReasons.contains(reason) == false else { return }
        promptedReasons.insert(reason)
        showJournalPromptNotification(reason)
        reason.signalArrival()
    }

    private func showJournalPromptNotification(_ reason: JournalPromptReason) {
        let notification = JournalPromptNotification(reason: reason)
        journalPromptNotification = notification

        // The banner offers an action — it opens the long-form journaling app — so it gets the
        // stretched ACTION window, not the notice one. A prompt that has gone by the time the
        // VoiceOver cursor reaches it is the same as no prompt at all.
        let window = FernletDismissalWindow.system.window(
            standard: .seconds(6),
            assistive: FernletDismissalWindow.assistiveActionWindow)
        Task { @MainActor in
            do {
                try await Task.sleep(for: window)
            } catch {
                // Cancelled: this sheet is gone or a newer banner owns the state — touch nothing.
                return
            }
            if journalPromptNotification?.id == notification.id {
                journalPromptNotification = nil
            }
        }
    }

    private func openJournalApp() {
        journalPromptNotification = nil
        guard let url = URL(string: "moments://") else { return }
        openURL(url)
    }

    /// The typed sleep hours, or nil when they are unusable.
    ///
    /// R5: the value is stored verbatim in the day snapshot, and `JSONEncoder`'s default
    /// non-conforming-float strategy throws on a non-finite double, so `Double("nan")`,
    /// `Double("1e400")` and negatives (all reachable by paste or a hardware keyboard) are rejected
    /// here instead of corrupting the day.
    private func validatedSleepHours() -> Double? {
        guard let parsed = LocaleTolerantNumber.double(from: sleepHoursText) else { return nil }
        guard parsed.isFinite, (0...24).contains(parsed) else { return nil }
        return parsed
    }

    /// Save: writes the day, closes, and confirms it (owner, 2026-11-30). The Save used to close in
    /// silence. Only a save that changed something is felt (`done`) and spoken ("Day saved."); the meals
    /// and workouts logged from here confirmed themselves as they landed.
    private func saveTapped() {
        let changed = savesSomething
        saveAll()
        dismiss()
        guard changed else { return }
        FernletFeedback.system.play(.done)
        Task { @MainActor in await TaskConfirmation.daySaved.announceAfterSheetCloses() }
    }

    private func saveAll() {
        store.setBottleCount(bottleCount, date: dateKey)
        store.setPersonalCareTaskIDs(completedPersonalCareTaskIDs, date: dateKey)

        let hasSleepEntry = initialDay.sleep != nil
        let hoursEntered = !sleepHoursText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let sleepNoteEntered = !sleepNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // An untouched sleep row (no existing entry, no chip tapped, nothing typed) is "no change",
        // not a silent "Ok".
        if hasSleepEntry || hoursEntered || sleepNoteEntered || sleepQuality != nil {
            store.setSleep(hours: validatedSleepHours(), quality: sleepQuality ?? .ok, note: sleepNote, date: dateKey)
        }

        let journalTrimmed = journalText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !journalTrimmed.isEmpty {
            store.addJournal(text: journalTrimmed, tag: journalTag ?? .neutral, date: dateKey)
        }
    }
}

/// The sheet ``DayEditSheet`` opens over itself for its day.
private enum DayEditFlow: Identifiable {
    /// Log meal (``MealSheet``) with this slot already picked.
    case logMeal(MealType)
    /// Adjust meal (``MealCorrectionSheet``) for one of the day's meals.
    case adjustMeal(Meal)
    /// Log workout (``WorkoutSheet``).
    case logWorkout

    var id: String {
        switch self {
        case .logMeal(let slot): "logMeal.\(slot.rawValue)"
        case .adjustMeal(let meal): "adjustMeal.\(meal.id.uuidString)"
        case .logWorkout: "logWorkout"
        }
    }
}
