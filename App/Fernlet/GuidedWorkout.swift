import FernletLook
import SwiftUI
import FernletDomainModel
import FernletFoundation
import FernletUI

// MARK: - Guided workout sheet

/// The in-app guided flow: shows the current exercise, "Set X of Y", reps, a segmented set strip,
/// the upcoming rest, the next exercises, and a live rest countdown between sets. On natural
/// completion the store logs the session (via `finishGuidedRunLogging`), so it still counts.
///
/// The runner's state now lives on `FernletStore.guidedRunState`, mirrored into the app-group
/// container — NOT in this sheet's `@State`. That is what lets the Lock Screen / Dynamic Island Live
/// Activity buttons ("Done set" / "Skip rest") advance the very same run this sheet renders: the sheet
/// calls `store.guidedMarkSetDone()` / `store.guidedSkipRest()`, the intents mutate the shared
/// app-group state, and this sheet re-derives from `store.guidedRunState` (reconciling on foreground).
/// The Live Activity is requested when the run starts and ended by the store on finish/abandon; it now
/// outlives the sheet, so closing the sheet no longer kills a workout in progress.
///
/// 2026-08-21 redesign (MOVE-26): the primary control lives in a FIXED bottom bar above the safe
/// area — "Done set" while working ("Finish workout" on the last set), "Skip rest" while resting —
/// with a quiet "Skip to next exercise" secondary beneath it. Everything else (set strip, rest
/// preview) scrolls and is never a control — save the rest timer's quiet "−15 s" /
/// "+15 s" chips (idea 7, the Live Activity's same adjustment). At accessibility sizes the labels
/// abbreviate ("1 of 5", "1/4") so the numerals stay large, and the Last-time pill gives
/// way (1e·AX3).
///
/// Since 2026-12-19 it can be paused (`GuidedRunPause.swift`): a pause button beside the ✕, the time
/// standing still, and "Resume" as the one main button.
///
/// Since 2026-12-13 the workout can be changed here (`GuidedRunChanges.swift`): Swap and Add exercise on
/// the exercise card, and a remove button on each Up-next row.
struct GuidedWorkoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The user's term of address (the app root sets it from the body profile), for the runner's
    /// lines that describe them: the rest-over announcement and the gentle-stretch intro.
    @Environment(\.fernletTermOfAddress) private var termOfAddress
    /// World build (`b3-runner-*`): a focused flow on the dotted page — no grabber, the framed ✕ top
    /// right (Done there once finished), framed cards, and the primary pinned at the bottom.
    @Environment(\.fernletFramedLook) private var look

    var store: FernletStore
    let session: WorkoutProgram.SessionSuggestion
    /// True when other sessions in today's plan still need doing after this one — the done copy then
    /// names what was logged instead of implying the whole day is.
    var sessionsRemain: Bool
    /// Ran (after this sheet's own dismiss) when the user declines to replace a live run — "Go back to
    /// it" promises a route to the Move-root Resume card, so a presenter that has this sheet NESTED
    /// inside another (the Suggest flow) passes its own dismiss here; otherwise closing just this sheet
    /// would strand the user on the Suggest configurator, whose Start loops back into the same dialog.
    /// The Move-root presenter leaves it nil — one dismiss already lands beside the Resume card.
    var onExitToResumeCard: (() -> Void)?
    /// Ran (after this sheet's own dismiss) when the done screen's "Done" closes a naturally finished
    /// run. The nested Suggest presenter passes its own dismiss so finishing lands the user back on
    /// the Move root with the session logged — ALWAYS, not only when the whole plan is fully logged
    /// (MOVE-01). The Move-root presenter leaves it nil — one dismiss already lands there.
    var onFinishedDone: (() -> Void)?

    /// Which iPhone Duo screen this is; the iPhone layout everywhere else.
    @Environment(\.duoLayout) private var duo
    /// The how-to figure at half speed, on the open iPhone Duo.
    @State private var isDuoFigureSlow = false

    @State private var showEndConfirm = false
    @State private var showReplaceConfirm = false
    /// The "Skip and finish" question on the last lift: the skip also logs the workout, so it asks first.
    @State private var showSkipAndFinishConfirm = false
    /// The "Last time" recall weights keyed by normalized exercise name — built ONCE per
    /// presentation from `exerciseHistoryEntries()` (one full-history rollup) rather than
    /// re-rolling per exercise.
    @State private var lastWeightByName: [String: String] = [:]
    /// The exercise whose how-to sheet is open, by frozen name; nil when none is.
    @State private var howTo: ExerciseHowToRequest?
    /// The end of the rest whose timer has run out: what turns "Skip rest" into "Start next set".
    @State private var finishedRestEnd: Date?
    /// The Ready screen's optional "Eaten in the last few hours?" (G12): nil until answered.
    @State private var fuelAnswer: Bool?
    /// The Ready screen's optional "Going outside?" (watch plan step 6): nil until answered.
    @State private var outdoorPick: GuidedOutdoorPick?
    /// The swap or add sheet opened from the exercise card; nil when none is.
    @State private var changeRequest: GuidedRunChangeRequest?

    init(
        store: FernletStore,
        session: WorkoutProgram.SessionSuggestion,
        sessionsRemain: Bool = false,
        onExitToResumeCard: (() -> Void)? = nil,
        onFinishedDone: (() -> Void)? = nil
    ) {
        self.store = store
        self.session = session
        self.sessionsRemain = sessionsRemain
        self.onExitToResumeCard = onExitToResumeCard
        self.onFinishedDone = onFinishedDone
    }

    /// The active run iff it belongs to THIS session; otherwise nil (show the ready screen).
    private var run: GuidedWorkoutRunState? {
        guard let state = store.guidedRunState, state.sessionID == session.id else { return nil }
        return state
    }

    private var isLive: Bool { run?.isWorking == true || run?.isResting == true }

    /// Names the run that would be lost, so the trade is legible before it's made rather than after.
    private var replaceConfirmMessage: String {
        guard let other = store.activeGuidedRunBlockingStart(of: session) else { return "" }
        let name = WorkoutSessionNames.drawn(other.title)
        return String(localized: "guided.replaceRun.message",
                      defaultValue: "\(name) is still going. Starting this one will let go of the sets you've already done there.",
                      comment: "Confirmation before starting a guided workout while another is in progress. The argument is the other session's name.")
    }

    var body: some View {
        HStack(spacing: 0) {
            // Before the runner, and only on the open iPhone Duo, so a fold never rebuilds the runner.
            if let foldX = duo.foldX {
                duoLeaf
                    .padding(.leading, 18)
                    // The runner's own 20-pt margin makes the rest of the fold's gap on its side.
                    .padding(.trailing, DuoLayout.panelFoldGap + 2)
                    .frame(width: foldX + 2)
            }
            runner
        }
        .fernletFullWidthOnFold()
        .background {
            if look != nil {
                FernletDottedPage().ignoresSafeArea()
            } else {
                Color.parchment.ignoresSafeArea()
            }
        }
        // Cooking's rule, for the same reason: while a run is live and this sheet is in front the
        // screen stays on, so a phone propped on a bench does not lock mid-rest — locked, the app is
        // suspended, its in-app cues cannot play and the warm-up's hands-free advance stops. Scoped to
        // this sheet; the idle timer comes back the moment the run ends or the sheet or app goes away.
        // A paused run has no cue to miss, so the phone may lock.
        .keepsScreenAwake(isLive && run?.isPaused != true)
        // While this sheet shows the live run its own VoiceOver lines say every moment, so the cue
        // director's spoken cues stay off VoiceOver until the sheet goes away (`GuidedRunCues.swift`).
        .onChange(of: isLive, initial: true) { _, live in store.guidedRunCues.runnerOnScreen = live }
        .onDisappear { store.guidedRunCues.runnerOnScreen = false }
        .interactiveDismissDisabled(isLive)
        // The store lets the how-to sheet offer "Don't suggest this" (N6). It only changes plans
        // built later: this run is its own stored copy and goes on as it is.
        .exerciseHowToSheet($howTo, sex: store.effectiveUserProfile.sex, preferences: store)
        // `b3-howto` draft 2: the how-to keeps where the run is at its foot, with the runner's primary.
        .environment(\.exerciseHowToRunFooter, howToFooter)
        .modifier(GuidedRunChangeSheet(store: store, request: $changeRequest))
        .modifier(GuidedHeartRateQuestion(store: store))
        .modifier(GuidedRunnerAlerts(
            showEndConfirm: $showEndConfirm,
            showReplaceConfirm: $showReplaceConfirm,
            replaceConfirmMessage: replaceConfirmMessage,
            onCloseForNow: closeForNow,
            onEndWithoutLogging: {
                store.abandonGuidedRun()
                dismiss()
            },
            onGoBackToActiveRun: {
                dismiss()
                // Nested presentation (the Suggest flow): also close the presenter, or the user lands on
                // the configurator whose Start re-opens this same dialog — a loop, not the promised
                // route back to the Resume card.
                onExitToResumeCard?()
            },
            onReplaceActiveRun: {
                // R7: a replace can still be refused (the plan moved on under us) — name it and get
                // out of the way rather than leaving the sheet pretending the run began.
                if !store.startGuidedRun(session, replacingActiveRun: true, unfueled: fuelAnswer == false, outdoor: outdoorPick?.activity) {
                    FernletAuditLog.log("workout.guided.startRefused", context: ["replacing": "true"])
                    dismiss()
                }
            }
        ))
        // Pick up a set/rest transition (or a finish) made from the Live Activity while the app was in
        // the background: reconcile the shared run so this sheet re-renders in step. `.onChange` doesn't
        // fire on first presentation, so `.onAppear` covers the initial sync.
        .onAppear {
            appeared()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active else { return }
            store.reconcileGuidedRunFromAppGroup()
        }
    }

    /// The runner itself: its header, the trail, the phase's page and the bar. On the open iPhone Duo, the right half.
    private var runner: some View {
        VStack(spacing: 0) {
            header
            // World build (the Move trail, section B): the trail strip, pinned; it draws nothing on Ready.
            GuidedRunTrailStrip(run: run, store: store)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    phaseContent
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }
            .modifier(GuidedStepScroll(run: run))
            // The two-finger scrub is the close button: without this, mid-run it hit the swipe block
            // below and did nothing, where the button asks "Keep going / End without logging". On the
            // content and the bar — where the cursor sits during a run — not on the whole sheet:
            // SwiftUI copies an action on a plain container onto every child, and on the header
            // that made the small progress line read as actionable to the audit (measured
            // 2026-10-18). The header's own control IS the close button.
            .accessibilityAction(.escape) { closeTapped() }
            if isLive {
                bottomBar
                    .accessibilityAction(.escape) { closeTapped() }
            } else if run == nil, look != nil {
                // `b3-runner-ready`: Start is pinned at the bottom, like the run's own bar.
                readyBar
            }
        }
    }

    /// The phase's page, in a box. A Debug build keeps a copy of the view built so far for every modifier step of a
    /// `some View` property, and the four pages together are one large value: unboxed, `runner` and `body` held it
    /// many times over and a lift's page used 940 KB of an iPhone's 1,024 KB main-thread stack (measured
    /// 2026-12-29; Settings crashed the same way that day). The box has the same page inside every time, so each
    /// page keeps its identity. Guard: `GuidedRunnerViewTypeSizeTests`.
    private var phaseContent: AnyView {
        AnyView(phasePage)
    }

    /// The phase-appropriate scroll content.
    @ViewBuilder private var phasePage: some View {
        if let run {
            switch run.phase {
            case .working: workingView(run)
            case .resting: restingView(run)
            case .done:
                // An abandon dismisses straight away — only a natural finish shows the
                // logged copy, so "End without logging" never flashes "That's logged".
                if run.completedNaturally { doneView }
            }
        } else {
            readyView
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: duo.isPhone ? .top : .center, spacing: duo.isPhone ? nil : 12) {
            // On an iPhone Duo the clock has the top right corner, so the way out takes the left one; open, the left half
            // carries it and the words both.
            if duo.isOuter { wayOut }
            if duo.foldX == nil { headerWords }
            Spacer()
            if duo.isPhone { wayOut }
        }
        .fernletTitleRowInStrip(clearsClock: true, trailingInset: 20, topInset: 0)
        .padding(.horizontal, 20)
        .padding(.top, look == nil ? 18 : (duo.isPhone ? 8 : 0))
        .padding(.bottom, 8)
    }

    /// ✕, or Done once the workout is finished.
    @ViewBuilder private var wayOut: some View {
        if look != nil, run?.isDone == true, run?.completedNaturally == true {
            // `b3-runner-done`: Done top right, by the button rule; the bottom has no button.
            Button("Done", action: finishDone)
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .accessibilityIdentifier("workout.guided.close")
        } else if isLive, run?.isPaused != true, duo.isPhone, dynamicTypeSize.isAccessibilitySize {
            // One under the other at the largest sizes, so the workout's name keeps its width.
            VStack(spacing: 8) {
                closeButton
                pauseButton
            }
        } else if isLive, run?.isPaused != true {
            HStack(spacing: 8) {
                // The ✕ keeps the corner: on an iPhone Duo the way out is on the left.
                if duo.isPhone { pauseButton }
                closeButton
                if !duo.isPhone { pauseButton }
            }
        } else {
            closeButton
        }
    }

    /// Pauses the run where it is; no cue, since nothing was done.
    private var pauseButton: some View {
        GuidedPauseButton { announcingTransition(store.guidedPause, cue: nil) }
    }

    /// The workout's name, and where the run is while it is live. One line each in an iPhone Duo's strip.
    private var headerWords: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(session.displayedName)
                .font(look == nil ? .fernlet(.headerMedium) : FernletFramedFont.flowTitle)
                .foregroundStyle(look?.text ?? Color.bark)
                .lineLimit(duo.isPhone ? nil : 1)
                .minimumScaleFactor(duo.isPhone ? 1 : 0.6)
                .fixedSize(horizontal: false, vertical: duo.isPhone)
            if let run, run.isWorking || run.isResting {
                progressLine(run)
                    .lineLimit(duo.isPhone ? nil : 1)
                    .minimumScaleFactor(duo.isPhone ? 1 : 0.6)
            }
        }
        .padding(.top, look == nil || !duo.isPhone ? 0 : 6)
        // One height beside an iPhone Duo's clock, so the words stop growing there, as a panel's title does.
        .dynamicTypeSize(...(duo.isPhone ? DynamicTypeSize.accessibility5 : .xxxLarge))
    }

    // MARK: The open iPhone Duo's left half

    /// The workout's name over what helps with the phase on the right (`duo-prop-runner`): the plan before it starts, the
    /// exercise's how-to during it, the trail once it is done.
    private var duoLeaf: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                wayOut
                headerWords
            }
                .frame(maxWidth: .infinity, alignment: .leading)
                .fernletTitleRowInStrip(clearsClock: false, trailingInset: 0, topInset: 0)
            if let run, let exercise = run.currentExercise, isLive {
                DuoRunnerHowTo(exerciseName: exercise.name, sex: store.effectiveUserProfile.sex, isSlow: $isDuoFigureSlow)
            } else {
                ScrollView {
                    Group {
                        if let run { GuidedDoneTrailCard(run: run) } else { readyList }
                    }
                    .padding(.vertical, 4)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// A planned workout lists its lines as written; the app's own sessions, their steps.
    private var readyList: some View {
        GuidedReadyList(exercises: session.exercises, writtenLines: store.plannedRunLink(for: session)?.lines ?? [:],
                        coachNames: store.plannedRunLink(for: session)?.coachNames ?? [:],
                        store: store)
    }

    /// Where the live run is, for the how-to sheet opened from it (`b3-howto` draft 2): the set and its
    /// reps with the rest that follows, or the rest that is running, and the bar's own primary. Nil when
    /// no run is live (the Ready screen's how-to has no bar).
    private var howToFooter: HowToRunFooter? {
        guard let run, isLive, let exercise = run.currentExercise else { return nil }
        if run.isPaused {
            return HowToRunFooter(now: Text("Paused"), next: nil, actionLabel: "Resume") {
                announcingTransition(store.guidedResume, cue: nil)
            }
        }
        if run.isResting {
            return HowToRunFooter(now: Text("Resting · next \(exercise.displayedName)"), next: nil, actionLabel: restLabel(run)) {
                announcingTransition(store.guidedSkipRest, cue: .skip)
            }
        }
        if run.isOnDrop, let line = GuidedSupersetWords.drop(of: run) {
            return HowToRunFooter(now: Text(line), next: nil, actionLabel: doneSetLabel(run)) {
                announcingTransition(store.guidedMarkSetDone, cue: .setDone)
            }
        }
        let set = exercise.reps.isEmpty
            ? Text("Now · Set \(run.currentSet) of \(run.totalSetsForCurrent)")
            : Text("Now · Set \(run.currentSet) of \(run.totalSetsForCurrent) · \(exercise.reps)")
        let rest = run.isBeforeLastSet && exercise.dropSet == nil ? run.restAfterCurrentSet ?? 0 : 0
        return HowToRunFooter(now: set, next: rest > 0 ? Text("Rest \(rest) s next") : nil,
                              actionLabel: doneSetLabel(run)) {
            announcingTransition(store.guidedMarkSetDone, cue: .setDone)
        }
    }

    /// The done screen's Done: clears the finished run and closes (and a nested presenter with it).
    private func finishDone() {
        store.clearGuidedRun()
        dismiss()
        // MOVE-01: a nested presenter (the Suggest flow) closes itself too, so finishing
        // lands on the Move root with the session logged — always, not only when the whole
        // plan is fully logged.
        onFinishedDone?()
    }

    /// "Exercise 1 of 5 · 38 min left" — abbreviated to "1 of 5 · 38 min left" at accessibility
    /// sizes so the numerals stay large rather than the label shrinking (1e·AX3).
    private func progressLine(_ run: GuidedWorkoutRunState) -> some View {
        let (position, total) = run.blockPosition
        let minutes = minutesLeft(run)
        let full = Self.blockProgressText(block: run.currentBlock, position: position, total: total, minutes: minutes)
        return Group {
            if dynamicTypeSize.isAccessibilitySize {
                Text("\(position) of \(total) · \(minutes) min left")
            } else {
                full
            }
        }
        .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
        .foregroundStyle(look?.dim ?? Color.slate)
        // T2-2: the shortened form drops the noun that says what "1 of 5" counts, and this line sits
        // beside a rest countdown and a set counter that are also "n of m". The drawn text keeps the
        // accessibility-size treatment; the spoken one keeps the noun.
        .accessibilityLabel(full)
    }

    /// "Warm-up 3 of 23 · 38 min left" — the position within the current block, so twenty-odd
    /// stretches never read as "Exercise 3 of 40". Lifting keeps its own wording. One whole sentence
    /// per block, so a translator can reorder each.
    static func blockProgressText(block: String, position: Int, total: Int, minutes: Int) -> Text {
        switch block {
        case GuidedWorkoutRunState.BlockToken.warmUp:
            Text("Warm-up \(position) of \(total) · \(minutes) min left")
        case GuidedWorkoutRunState.BlockToken.activation:
            Text("Activate \(position) of \(total) · \(minutes) min left")
        case GuidedWorkoutRunState.BlockToken.cardio:
            Text("Cardio · \(minutes) min left")
        case GuidedWorkoutRunState.BlockToken.coolDown:
            Text("Cool-down \(position) of \(total) · \(minutes) min left")
        case GuidedWorkoutRunState.BlockToken.mobility:
            Text("Stretch \(position) of \(total) · \(minutes) min left")
        default:
            Text("Exercise \(position) of \(total) · \(minutes) min left")
        }
    }

    /// Whole minutes remaining, floored at 1 — a live run never claims "0 min left".
    private func minutesLeft(_ run: GuidedWorkoutRunState) -> Int {
        max(1, (run.estimatedSecondsRemaining() + 59) / 60)
    }

    private var closeButton: some View {
        Button(action: closeTapped) {
            if let look {
                // The focused flow's framed ✕ (`.focus3 .ftop`), spoken as what it does here.
                FernletIcon(.close, scale: 2)
                    .frame(width: 44, height: 44)
                    .background(look.raised, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
                    .contentShape(Rectangle())
            } else {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.slate)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("End session")
        // Voice Control: the button draws only an X, which people name "Close".
        .accessibilityInputLabels([Text("End session"), Text("Close")])
        .accessibilityIdentifier("workout.guided.end")
    }

    /// First presentation: syncs the run, notes that it is on screen again, and reads last time's weights.
    private func appeared() {
        store.reconcileGuidedRunFromAppGroup()
        if run != nil { store.guidedRunnerOpened() }
        refreshLastWeights()
    }

    /// "Close for now": the run goes on and its Resume card brings it back. A presenter this sheet is
    /// nested in closes too, as for "Go back to it".
    private func closeForNow() {
        store.closeGuidedRunForNow()
        dismiss()
        onExitToResumeCard?()
    }

    /// The close button's action, shared with VoiceOver's escape: mid-run it asks before ending,
    /// otherwise it closes.
    private func closeTapped() {
        if isLive {
            showEndConfirm = true
        } else {
            if run?.isDone == true { store.clearGuidedRun() }
            dismiss()
        }
    }

    // MARK: Phases

    private var readyView: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Ready when you are")
                .font(look == nil ? .fernlet(.displayMedium) : FernletFramedFont.sheetTitle)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
            GuidedReadyIntro.text(for: session, addressing: termOfAddress)
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()

            if duo.foldX == nil { readyList }

            // G12: one optional tap before a long, high-volume session, when food logs may be used.
            if WorkoutFuelCheck.asks(session.exercises, goal: store.settings.selectedGoal,
                                     foodAware: store.settings.workoutUsesFoodLogs) {
                GuidedFuelQuestion(answer: $fuelAnswer)
            }

            if store.offersGuidedOutdoor(for: session) {
                GuidedOutdoorQuestion(pick: $outdoorPick, store: store)
            }

            if look == nil {
                primaryButton("Start", identifier: "workout.guided.start", action: startTapped)
            }
        }
    }

    /// The pinned Start under the World look (`b3-runner-ready`; the Move trail, `b1`): the blue Start
    /// with a pixel flag, the size of the run's own primary.
    private var readyBar: some View {
        Button(action: startTapped) {
            MoveStartLabel("Start").frame(minHeight: 34)
        }
        .buttonStyle(MoveStartButtonStyle())
        .accessibilityIdentifier("workout.guided.start")
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    /// Start: begins the run, or asks first when another session's run is still going.
    private func startTapped() {
        // Another session's run may still be live — after a relaunch the Suggest sheet mints a
        // fresh session, so this Start can arrive with sets already done elsewhere. Ask first.
        if store.activeGuidedRunBlockingStart(of: session) != nil {
            showReplaceConfirm = true
        } else if !store.startGuidedRun(session, unfueled: fuelAnswer == false, outdoor: outdoorPick?.activity) {
            // R7: the only refusal left is a run that became blocking between the check and
            // the start — ask before throwing it away, instead of a Start that does nothing.
            showReplaceConfirm = true
        }
    }

    /// The mid-set screen: the exercise card, the set strip, the rest preview, the next exercises,
    /// and the encouragement line. No controls — the fixed bottom bar owns those (MOVE-26).
    private func workingView(_ run: GuidedWorkoutRunState) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            if let exercise = run.currentExercise, let drop = run.drop {
                GuidedDropCard(store: store, exercise: exercise, drop: drop, tracking: run.currentTracking)
                if exercise.sets >= 1 {
                    // The drop is part of its set, so that set is still the one being done.
                    GuidedSetStrip(total: run.totalSetsForCurrent, completed: run.currentSet - 1)
                }
                GuidedUpNextList(store: store, run: run, exercises: upcomingExercises(run))
            } else if let exercise = run.currentExercise {
                GuidedLastRepCard(store: store, run: run)
                GuidedSwitchCard(run: run)
                // Boxed for the same reason as `phaseContent`: the card is the largest piece of this page.
                AnyView(exerciseCard(run, exercise))
                GuidedOutdoorDistanceCard(store: store)
                GuidedPreviousLiftFix(store: store, run: run)
                GuidedLoadPanel(store: store, exercise: exercise,
                                onPutOffStrengthCheck: { announcingTransition(store.guidedPutOffStrengthCheck, cue: .skip) })

                // A warm-up set is one set: its card says "Warm-up set 1 of 3", so no strip of one.
                if exercise.fromCatalog && exercise.sets >= 1 && !Self.isSingleHold(exercise) && !exercise.isRampSet {
                    GuidedSetStrip(total: run.totalSetsForCurrent, completed: run.setsCompletedForCurrent)
                    GuidedDropAhead(run: run)
                    if exercise.dropSet == nil { restPreview(run) }
                }

                // Drawn at every text size since each row can be taken out (2026-12-13): a control
                // may not disappear with larger text, as the read-ahead list alone once did (3a·AX3).
                GuidedUpNextList(store: store, run: run, exercises: upcomingExercises(run))

                encouragement(run)
                    .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
        }
        .task(id: run.isPaused ? nil : run.holdWindow?.upperBound) { await advanceWhenHoldEnds(run) }
        // While this view is up it moves a timed step on at its hold's end and plays that move's cue
        // itself, so the store's cue director leaves the hold's end to it (`GuidedRunCues.swift`).
        .onAppear { store.guidedRunCues.sheetDrivesHoldEnd = true }
        .onDisappear { store.guidedRunCues.sheetDrivesHoldEnd = false }
    }

    /// Moves a timed step on by itself when its hold runs out — a stretch flow you can do without
    /// looking at the phone. Only while this exact set is still the one being worked (a tap, a Lock
    /// Screen button or a skip that got there first cancels it). Keyed by the hold's end, so the
    /// next step re-arms it. The move carries the hold-end cue, unless the app slept through the
    /// hold's end — then the background notification already said it, and the move stays quiet.
    private func advanceWhenHoldEnds(_ run: GuidedWorkoutRunState) async {
        guard !run.isPaused, let end = run.holdWindow?.upperBound else { return }
        let remaining = end.timeIntervalSinceNow
        if remaining > 0 {
            do {
                try await Task.sleep(for: .seconds(remaining))
            } catch {
                return
            }
        }
        guard let now = store.guidedRunState, now.isWorking, !now.isPaused,
              now.exerciseIndex == run.exerciseIndex, now.currentSet == run.currentSet, now.drop == nil else { return }
        let onTime = GuidedRunCuePlan.isOnTime(end, now: Date())
        announcingTransition(store.guidedMarkSetDone, cue: onTime ? .holdRanOut : nil)
    }

    /// A one-set timed step — a stretch, a balance hold. Its countdown says everything, so it gets no
    /// set strip, no rest preview and no Set / Hold pills.
    static func isSingleHold(_ exercise: GuidedWorkoutRunState.Exercise) -> Bool {
        exercise.holdSeconds != nil && exercise.sets <= 1
    }

    /// The cream card naming the current exercise with its Set / Reps / Last-time pills.
    private func exerciseCard(_ run: GuidedWorkoutRunState, _ exercise: GuidedWorkoutRunState.Exercise) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            GuidedSupersetLine(run: run)
            exerciseCardHeader(run, exercise)
            if let side = GuidedSideLabel(raw: exercise.sideRaw) {
                side.text
                    .font(.fernlet(.body))
                    .foregroundStyle(Color.slate)
            }
            // A planned workout's line as written, when it says more than the card does (a coach's cue).
            if let written = exercise.writtenLine {
                Text("Your plan: \(PlannedWorkoutCoach.line(written, naming: exercise.name, as: exercise.displayedName))")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
            }
            if let tempo = exercise.tempo { LiftTempoLine(tempo) }
            // An interval's round; its pace is the countdown's caption, in words.
            if let round = exercise.segment?.round, let rounds = exercise.segment?.rounds {
                Text("Round \(round) of \(rounds)")
                    .font(.fernlet(.body))
                    .foregroundStyle(Color.slate)
            }
            if run.isPaused {
                GuidedPausedSet(secondsLeft: run.pausedSecondsLeft)
            } else if let window = run.holdWindow {
                GuidedHoldTimer(window: window, paceRaw: exercise.segment?.paceRaw)
            }
            // A cardio part's live heart rate against its target; nothing without a reading (idea 9).
            if let zone = store.guidedZones.zone(for: run), zone.isLive {
                GuidedZoneReadout(zone: zone)
            }

            if Self.isSingleHold(exercise) {
                // The countdown above says it all: no "Set 1 of 1", no "Hold 20 s" beside a 0:20.
                EmptyView()
            } else if exercise.fromCatalog && exercise.sets >= 1 {
                HStack(spacing: 10) {
                    // A warm-up set's place is its label above; "Set 1 of 1" would say nothing.
                    if !exercise.isRampSet {
                        metricPill(title: "Set", value: setCounterText(run))
                    }
                    if !exercise.reps.isEmpty {
                        metricPill(title: exercise.holdSeconds == nil ? "Reps" : "Hold", value: exercise.reps)
                    }
                    // 1e·AX3: the Last-time pill is the first thing to go at accessibility sizes.
                    // ``exerciseTitle(_:_:)`` puts it back on the rotor there (T2-2).
                    if !dynamicTypeSize.isAccessibilitySize, exercise.holdSeconds == nil,
                       let lastWeight = lastWeightText(exercise) {
                        metricPill(title: "Last time", value: lastWeight)
                    }
                }
            } else {
                Text("Take it at your own pace.")
                    .font(.fernlet(.body))
                    .foregroundStyle(look?.dim ?? Color.slate)
            }
            GuidedLastRepLine(exercise: exercise)
            GuidedChangeButtons(store: store, run: run, request: $changeRequest)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(look == nil ? 20 : 16)
        // World build (`b3-runner-set`, `b3-runner-hold`): the card is framed paper.
        .modifier(MoveInsetCardFrame(cornerRadius: look == nil ? 16 : 14))
    }

    /// The card's head: the exercise name with its how-to button (a catalog exercise only: the cues, the
    /// common mistake and an easier version, beside the name they explain), then a warm-up set's place.
    @ViewBuilder
    private func exerciseCardHeader(_ run: GuidedWorkoutRunState, _ exercise: GuidedWorkoutRunState.Exercise) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                exerciseTitle(run, exercise)
                ExerciseGearLine(gear: exercise.gearName)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !WorkoutExerciseCatalog.howToSteps(for: exercise.name).isEmpty {
                ExerciseHowToButton(exerciseName: exercise.name) {
                    howTo = ExerciseHowToRequest(name: exercise.name, plannedIn: run.plannedWorkoutID.map {
                        PlannedExerciseSource(workoutID: $0, dayKey: run.committedDayKey)
                    })
                }
            }
        }
        if let warmUp = run.warmUpPosition {
            GuidedWarmUpWords.setLabel(index: warmUp.index, count: warmUp.count)
                .font(.fernlet(.body))
                .foregroundStyle(Color.mossInk)
                .accessibilityIdentifier("workout.guided.warmUpSet")
        }
    }

    /// The exercise name — and, at accessibility text sizes only, the "Last time" pill the layout
    /// drops and what comes next, re-hung on this element as VoiceOver custom content (T2-2).
    ///
    /// **The custom-content convention.** A view that is never *drawn* never enters the accessibility
    /// tree, so an `if !dynamicTypeSize.isAccessibilitySize` that removes real content removes it from
    /// speech as well — for a user running Larger Text *and* VoiceOver, which is a common pairing.
    /// The visual decisions stay exactly as designed; the content comes back as a rotor entry on the
    /// nearest element that owns it, which for both of these is the exercise being performed. Custom
    /// content, not a longer `.accessibilityLabel`: it is there on demand and never lengthens the
    /// sentence spoken on every landing. Each entry is a `Text` so a value that is user data stays
    /// `Text(verbatim:)` while its "nothing yet" case can be a localized literal.
    @ViewBuilder
    private func exerciseTitle(_ run: GuidedWorkoutRunState, _ exercise: GuidedWorkoutRunState.Exercise) -> some View {
        // The kit's 30-pt Fraunces name (`b3-runner-set`), so a two-word lift stays on one line.
        let title = Text(verbatim: exercise.displayedName)
            .font(look == nil ? .fernlet(.displayMedium) : .custom(FernletFontName.frauncesSemiBold, size: 30, relativeTo: .largeTitle))
            .foregroundStyle(look?.text ?? Color.bark)
        if dynamicTypeSize.isAccessibilitySize {
            title
                .accessibilityCustomContent("Last time", lastWeightValue(exercise))
                .accessibilityCustomContent("Up next", upNextValue(run))
        } else {
            title
        }
    }

    /// Last time's weight for this exercise ("20 lb each" with a dumbbell in each hand), or nil.
    private func lastWeightText(_ exercise: GuidedWorkoutRunState.Exercise) -> String? {
        lastWeightByName[WorkoutExerciseCatalog.normalizedName(exercise.name)]
            .map { WorkoutActivityLoadText.each($0, perHand: exercise.perHand == true) }
    }

    /// The dropped "Last time" pill as one spoken value (`GuidedWorkout.swift` 1e·AX3 drop site).
    /// The no-history case is stated rather than omitted — a silent rotor entry would read as a bug.
    private func lastWeightValue(_ exercise: GuidedWorkoutRunState.Exercise) -> Text {
        guard let weight = lastWeightText(exercise) else {
            return Text("Not logged yet")
        }
        return Text(verbatim: weight)
    }

    /// The `GuidedUpNextList` as one spoken value, so large text need not travel down to it. `formatted(.list(type: .and))` rather than
    /// a hand-joined string: the separator and the final conjunction are locale-dependent.
    private func upNextValue(_ run: GuidedWorkoutRunState) -> Text {
        let names = upcomingExercises(run).map(GuidedSegmentWords.upNextName)
        guard !names.isEmpty else { return Text("Nothing after this one") }
        return Text(verbatim: names.formatted(.list(type: .and)))
    }

    /// "1 of 4", abbreviated to "1/4" at accessibility sizes so the numerals stay large (1e·AX3).
    private func setCounterText(_ run: GuidedWorkoutRunState) -> String {
        dynamicTypeSize.isAccessibilitySize
            ? "\(run.currentSet)/\(run.totalSetsForCurrent)"
            : String(localized: "\(run.currentSet) of \(run.totalSetsForCurrent)")
    }

    /// The rest screen's "Set 1 of 4" line ("1/4" at accessibility sizes).
    /// Before another lift, its reps too: "Set 1 of 3 · 10 reps".
    private func restingSetLine(_ run: GuidedWorkoutRunState, _ exercise: GuidedWorkoutRunState.Exercise) -> Text {
        let set = dynamicTypeSize.isAccessibilitySize
            ? Text(verbatim: "\(run.currentSet)/\(run.totalSetsForCurrent)")
            : Text("Set \(run.currentSet) of \(run.totalSetsForCurrent)")
        guard showsSetUp(run), let reps = exercise.tracking?.targetReps else { return set }
        return Text("\(set) · \(Text("\(reps) reps"))")
    }

    /// Whether the rest leads to another lift than the one just done, so its weight and gear are worth setting up now:
    /// between two lifts, and between a superset's rounds.
    private func showsSetUp(_ run: GuidedWorkoutRunState) -> Bool { run.isBetweenLifts || run.currentSuperset != nil }

    /// The rest after the current set and the words over it; nil when none follows. A lift's last set has the rest
    /// before the next lift, and in a superset only the round's last lift is followed by one.
    private func restAhead(_ run: GuidedWorkoutRunState) -> (seconds: Int, title: LocalizedStringKey)? {
        guard run.isWorking, let seconds = run.restAfterCurrentSet, seconds > 0 else { return nil }
        return (seconds, run.isBeforeLastSet ? "Rest after this set" : "Rest after this lift")
    }

    /// The rest that will follow this set — shown DURING the work phase so the rest is never a
    /// surprise (MOVE-26). Absent when no rest follows.
    @ViewBuilder private func restPreview(_ run: GuidedWorkoutRunState) -> some View {
        if let rest = restAhead(run) {
            VStack(alignment: .leading, spacing: 2) {
                if look != nil {
                    SectionLabel(dynamicTypeSize.isAccessibilitySize ? "Rest next" : rest.title)
                } else {
                    Text(dynamicTypeSize.isAccessibilitySize ? "Rest next" : rest.title)
                        .font(.fernlet(.labelSmall))
                        .tracking(0.6)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.slate)
                }
                if dynamicTypeSize.isAccessibilitySize {
                    Text("\(rest.seconds) seconds")
                        .font(.fernlet(.body))
                        .foregroundStyle(look?.text ?? Color.bark)
                } else {
                    Text("\(rest.seconds) seconds — I'll count it for you")
                        .font(.fernlet(.body))
                        .foregroundStyle(look?.text ?? Color.bark)
                        .fernletWrappingText()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .modifier(MoveInsetCardFrame())
        }
    }

    /// The next two exercises after the current one — read-ahead, never controls (MOVE-26). In a superset its other
    /// lifts come first, while they have sets left.
    private func upcomingExercises(_ run: GuidedWorkoutRunState) -> [GuidedWorkoutRunState.Exercise] {
        run.stepsAhead.prefix(2).map { run.exercises[$0] }
    }

    private func restingView(_ run: GuidedWorkoutRunState) -> some View {
        // Between two lifts the question and the next lift share the screen with the countdown, so it is smaller.
        VStack(alignment: .center, spacing: run.isBetweenLifts ? 12 : 22) {
            Text("Rest")
                .font(look == nil ? .fernlet(.headerMedium) : FernletFramedFont.cardTitle)
                .foregroundStyle(look?.link ?? Color.moss)
                .accessibilityAddTraits(.isHeader)

            if let window = run.restWindow { restClock(run, window) }
            GuidedEasingCard(run: run, store: store).keepingItsRoom(whilePaused: run.isPaused)

            // Between two lifts the question is about the one just done, so it comes before the next.
            if run.isBetweenLifts { GuidedLastRepCard(store: store, run: run) }
            nextUpCard(run)

            Text("Rest as long as you need — the timer's only a nudge.")
                .font(look == nil ? .fernlet(.bubble) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
        }
        .frame(maxWidth: .infinity)
        .padding(.top, run.isBetweenLifts ? 0 : 12)
    }

    /// The countdown with "−15 s" and "+15 s": under it, or between two lifts on either side of it, so the next lift
    /// is on screen without scrolling (owner, 2026-12-22). At the largest text sizes they stay under it.
    @ViewBuilder private func restClock(_ run: GuidedWorkoutRunState, _ window: ClosedRange<Date>) -> some View {
        // The buttons' room stays while paused, so nothing around them moves.
        if run.isBetweenLifts, !dynamicTypeSize.isAccessibilitySize {
            HStack(spacing: 12) {
                GuidedRestAdjustButton(store: store, adds: false).keepingItsRoom(whilePaused: run.isPaused)
                restRing(run, window).frame(maxWidth: .infinity)
                GuidedRestAdjustButton(store: store, adds: true).keepingItsRoom(whilePaused: run.isPaused)
            }
            .padding(.horizontal, 28)
            GuidedUsualRestLine(exercise: run.restedLift)
        } else {
            restRing(run, window)
            GuidedUsualRestLine(exercise: run.restedLift).padding(.top, -12)
            GuidedRestAdjustRow(store: store).keepingItsRoom(whilePaused: run.isPaused)
        }
    }

    /// The time left, running or paused.
    @ViewBuilder private func restRing(_ run: GuidedWorkoutRunState, _ window: ClosedRange<Date>) -> some View {
        if run.isPaused {
            GuidedPausedRest(secondsLeft: run.pausedSecondsLeft, isSmall: run.isBetweenLifts)
        } else {
            restTimer(window, isSmall: run.isBetweenLifts)
        }
    }

    /// "Next up": the exercise and set after this rest. After a lift's last set it is the next lift, with its weight
    /// and gear to set up.
    @ViewBuilder private func nextUpCard(_ run: GuidedWorkoutRunState) -> some View {
        if let exercise = run.currentExercise {
            VStack(spacing: 4) {
                if look != nil {
                    SectionLabel("Next up")
                } else {
                    Text("Next up")
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.slate)
                }
                Text(verbatim: exercise.displayedName)
                    .font(look == nil ? .fernlet(.body) : MoveFont.rowTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .multilineTextAlignment(.center)
                if showsSetUp(run), let setUp = GuidedLoadFormat.setUp(exercise) {
                    Text(verbatim: setUp)
                        .font(look == nil ? .fernlet(.label) : FernletFramedFont.bodyBold)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .fernletWrappingText()
                        .accessibilityIdentifier("workout.guided.setUp")
                } else {
                    ExerciseGearLine(gear: exercise.gearName)
                }
                if exercise.fromCatalog && exercise.sets >= 1 {
                    restingSetLine(run, exercise)
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(look?.dim ?? Color.slate)
                }
                if let next = run.switchesToAfterNext {
                    Text("Then \(next.displayedName)", comment: "Guided workout, on the rest's Next up card: the superset's exercise that follows the next set with no rest, e.g. 'Then Leg curl'.")
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(look?.dim ?? Color.slate)
                        .fernletWrappingText()
                }
                if exercise.tracking != nil, !run.isBetweenLifts {
                    GuidedEditRepsButton(store: store, exercise: exercise, label: Text("Edit reps so far"))
                        .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(look == nil ? 0 : 16)
            .modifier(RunnerCardFrame(isFramed: look != nil))
        }
    }

    /// The rest countdown over a fixed window: Text(timerInterval:) clamps to 0:00 once it expires, and
    /// the range stays valid however long the user over-rests. A live `Date()` lower bound would invert
    /// past the deadline and trap on the next body re-evaluation. World build (`b3-runner-rest`): big
    /// Fraunces in a framed ring; today, the design system's timer face (DM Sans, monospaced digits).
    @ViewBuilder private func restTimer(_ window: ClosedRange<Date>, isSmall: Bool) -> some View {
        let timer = Text(timerInterval: window, countsDown: true)
        if look != nil {
            FernletRing(diameter: GuidedPausedRest.diameter(isSmall: isSmall)) {
                FernletBigTime(timer, size: GuidedPausedRest.timeSize(isSmall: isSmall))
                    .accessibilityIdentifier("workout.guided.restTimer")
                    .task(id: window.upperBound) { await announceRestOver(at: window.upperBound) }
            }
        } else {
            timer
                .font(.fernletTimer(size: isSmall ? 46 : 68))
                .foregroundStyle(Color.bark)
                // Without it VoiceOver keeps the time it read when the cursor arrived, as the
                // Live Activity's own timer already notes (`WorkoutLiveActivity.swift`).
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier("workout.guided.restTimer")
                .task(id: window.upperBound) { await announceRestOver(at: window.upperBound) }
        }
    }

    private var doneView: some View {
        VStack(spacing: 16) {
            doneMedal
            Text("Nicely done")
                .font(look == nil ? .fernlet(.displayMedium) : .custom(FernletFontName.frauncesSemiBold, size: 34, relativeTo: .largeTitle))
                .foregroundStyle(look?.text ?? Color.bark)
                .accessibilityAddTraits(.isHeader)
            completionMessage
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
            if let run {
                GuidedFinishCards(run: run, store: store)
                // A session on the rowing machine: the monitor's meters and split, onto the logged row.
                GuidedRowingButton(run: run, store: store)
            }
            if look == nil {
                primaryButton("Done", identifier: "workout.guided.close", action: finishDone)
                    .padding(.top, 8)
            } else if let run, duo.foldX == nil {
                // The Move trail, `b7`: the trail the run walked, under the message.
                GuidedDoneTrailCard(run: run)
                    .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        // Under the look the pinned strip sits above, so the medal starts close beneath it.
        .padding(.top, look == nil ? 30 : 8)
    }

    /// The finish's leaf: World build, a pixel leaf on a sage medal in a 3-pt ink frame (`b3-runner-done`).
    @ViewBuilder private var doneMedal: some View {
        if let look {
            WorldSpriteView(sprite: WorldSprites.leaf, scale: 6)
                .frame(width: 92, height: 92)
                .background(look.sage, in: Circle())
                .overlay(Circle().strokeBorder(look.ink, lineWidth: 3))
                .background { Circle().fill(look.shadow).offset(y: 4) }
                .accessibilityHidden(true)
        } else {
            Image(systemName: "leaf.fill")
                .font(.system(size: 40))
                .foregroundStyle(Color.moss)
                .accessibilityHidden(true)
        }
    }

    private var completionMessage: Text {
        sessionsRemain
            ? Text("\(session.displayedName) is logged. The rest of today's plan is there whenever you're ready.")
            : Text("That's logged for today.")
    }

    // MARK: Bottom bar (MOVE-26)

    /// The fixed control bar above the safe area: the 56pt primary ("Done set" / "Finish workout"
    /// while working, "Skip rest" while resting, "Start next set" once its timer is over) with the quiet "Skip to next exercise" secondary
    /// beneath. The secondary keeps its slot (faded out) when there is nothing next, so the
    /// primary never moves as the run's state changes.
    @ViewBuilder private var bottomBar: some View {
        if let run {
            VStack(spacing: 6) {
                // ONE button whose words and action follow the phase — not an if/else of two.
                // SwiftUI gives each branch of an if/else its own identity, so every "Done set" and
                // every "Skip rest" destroyed the control under VoiceOver's cursor and the cursor
                // fell somewhere else on the screen, set after set (VoiceOver dry run, 2026-10-18).
                let primary = barAction(run)
                barPrimary(primary.label, identifier: primary.identifier) {
                    announcingTransition(primary.move, cue: primary.cue)
                }
                // Paused, "Resume" is the one button; the skip keeps its room so "Resume" never moves.
                barSkip(run).keepingItsRoom(whilePaused: run.isPaused)
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background { if look == nil { Color.parchment } }
            .overlay(alignment: .top) {
                if look == nil { Rectangle().fill(Color.bark.opacity(0.08)).frame(height: 1) }
            }
        }
    }

    /// What the bar's primary says and does now: "Resume" while paused, the rest's way on, or the set's.
    private func barAction(
        _ run: GuidedWorkoutRunState
    ) -> (label: LocalizedStringResource, identifier: String, move: @MainActor () -> Void, cue: GuidedRunCuePlan.Cause?) {
        if run.isPaused { return ("Resume", "workout.guided.resume", store.guidedResume, nil) }
        if run.isResting { return (restLabel(run), "workout.guided.skipRest", store.guidedSkipRest, .skip) }
        return (doneSetLabel(run), "workout.guided.doneSet", store.guidedMarkSetDone, .setDone)
    }

    /// The quiet skip under the primary: the one this moment of the run has.
    @ViewBuilder private func barSkip(_ run: GuidedWorkoutRunState) -> some View {
        if run.isOnDrop {
            skipDropButton
        } else if run.canSkipBlock {
            skipBlockButton(run)
        } else if run.canSkipWarmUpSets {
            skipWarmUpSetsButton
        } else if run.canSkipAndFinish {
            skipAndFinishButton
        } else {
            skipToNextButton(run)
        }
    }

    /// The bar's 56pt filled primary — thumb reach, unmoved as the set count changes (MOVE-26). World
    /// build: the framed primary, full width, on the dotted page. It keeps the height its words need: the
    /// scrolling page gives way, not the button.
    @ViewBuilder
    private func barPrimary(_ label: LocalizedStringResource, identifier: String, action: @escaping () -> Void) -> some View {
        if look != nil {
            Button(action: action) {
                GuidedPrimaryWords(label).frame(minHeight: 34)
            }
            .buttonStyle(ActionPillButtonStyle(.primary))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
        } else {
            Button(action: action) {
                GuidedPrimaryWords(label)
                    .foregroundStyle(Color.onMoss)
                    .frame(minHeight: 56)
                    .background(Color.mossFill, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
        }
    }

    /// The quiet secondaries' ink: the look's link colour, today's slate.
    private var quietInk: Color { look?.link ?? Color.slate }

    /// The quiet "Skip to next exercise" secondary ("Skip" at accessibility sizes). Faded out —
    /// not removed — on the last exercise, so the bar's height never jumps.
    private func skipToNextButton(_ run: GuidedWorkoutRunState) -> some View {
        Button {
            announcingTransition(store.guidedSkipToNextExercise, cue: .skip)
        } label: {
            Text(dynamicTypeSize.isAccessibilitySize ? "Skip" : "Skip to next exercise")
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                .foregroundStyle(quietInk)
        }
        .buttonStyle(.plain)
        .fernletTapTarget()
        .disabled(!run.canSkipToNextExercise)
        .opacity(run.canSkipToNextExercise ? 1 : 0)
        .accessibilityHidden(!run.canSkipToNextExercise)
        // T2-2: the accessibility-size form of the visible title is the bare word "Skip", which in a
        // runner that also skips *rests* names nothing. The shortened text is the design decision;
        // the spoken name stays the whole one at every text size.
        .accessibilityLabel("Skip to next exercise")
        // Voice Control: both drawn forms ("Skip" at accessibility sizes), plus a short one.
        .accessibilityInputLabels([Text("Skip to next exercise"), Text("Skip exercise"), Text("Skip")])
        .accessibilityIdentifier("workout.guided.skipExercise")
    }

    /// The quiet "Skip warm-up" / "Skip cardio" / "Finish early" / "Skip cool-down" secondary, in the
    /// skip-to-next slot (``GuidedBlockSkip``). Skipping the cool-down finishes the session and logs it —
    /// the lifting is done — and "Finish early" logs a cardio or stretch session's time so far.
    private func skipBlockButton(_ run: GuidedWorkoutRunState) -> some View {
        let skip = GuidedBlockSkip(run: run)
        return Button {
            announcingTransition(store.guidedSkipBlock, cue: .skip)
        } label: {
            skip.label
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                .foregroundStyle(quietInk)
                // Beside a tall primary there may be one line for "Omitir enfriamiento": smaller, not cut.
                .minimumScaleFactor(0.7)
        }
        .buttonStyle(.plain)
        .fernletTapTarget()
        .accessibilityIdentifier(skip.identifier)
    }

    /// The quiet "Skip and finish" secondary on the last lift, in the skip-to-next slot where "Skip to
    /// next exercise" has nothing next. It asks first — the skip also finishes and logs the workout —
    /// then marks the lift skipped and finishes as the last "Finish workout" set does.
    private var skipAndFinishButton: some View {
        Button {
            showSkipAndFinishConfirm = true
        } label: {
            Text("Skip and finish", comment: "Guided workout: on the last exercise, skips it and finishes (and logs) the workout. The button and the question's confirm.")
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                .foregroundStyle(quietInk)
        }
        .buttonStyle(.plain)
        .fernletTapTarget()
        // Voice Control: the drawn words, plus short forms.
        .accessibilityInputLabels([
            Text("Skip and finish", comment: "Guided workout: on the last exercise, skips it and finishes (and logs) the workout. The button and the question's confirm."),
            Text("Skip last exercise", comment: "Guided workout: a Voice Control name for the Skip and finish button on the last exercise."),
            Text("Skip exercise")
        ])
        .accessibilityIdentifier("workout.guided.skipAndFinish")
        .fernletPrompt(
            Text("Skip this exercise and finish?",
                 comment: "Guided workout: title of the question before Skip and finish on the last exercise."),
            isPresented: $showSkipAndFinishConfirm, tone: .ask
        ) {
            FernletPromptButton("Keep going", role: .cancel)
            FernletPromptButton(Text("Skip and finish",
                                     comment: "Guided workout: on the last exercise, skips it and finishes (and logs) the workout. The button and the question's confirm."),
                                role: .main,
                                identifier: "workout.guided.skipAndFinish.confirm") {
                announcingTransition(store.guidedSkipAndFinish, cue: .skip)
            }
        } message: {
            Text("This exercise is logged as skipped. What you did before it is logged too.",
                 comment: "Guided workout: the line under the Skip and finish question on the last exercise.")
        }
    }

    /// The quiet "Skip drop" secondary while a drop is done, in the skip-to-next slot: on to what follows the set,
    /// the drop left out of the log.
    private var skipDropButton: some View {
        Button {
            announcingTransition(store.guidedSkipDrop, cue: .skip)
        } label: {
            Text(dynamicTypeSize.isAccessibilitySize ? "Skip" : "Skip drop")
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                .foregroundStyle(quietInk)
        }
        .buttonStyle(.plain)
        .fernletTapTarget()
        // The bare "Skip" of the largest sizes is spoken whole, as on the skip-to-next button.
        .accessibilityLabel(Text("Skip drop", comment: "Guided workout: the quiet button that leaves out the drop straight after a set and goes on."))
        .accessibilityInputLabels([Text("Skip drop"), Text("Skip")])
        .accessibilityIdentifier("workout.guided.skipDrop")
    }

    /// The quiet "Skip warm-up sets" secondary on a lift's warm-up set, in the skip-to-next slot:
    /// straight to the lift's first working set, the skipped warm-ups left out of the log.
    private var skipWarmUpSetsButton: some View {
        Button {
            announcingTransition(store.guidedSkipWarmUpSets, cue: .skip)
        } label: {
            Text("Skip warm-up sets",
                 comment: "Guided workout: the quiet secondary on a warm-up set that skips the lift's remaining warm-up sets and goes to its first working set.")
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                .foregroundStyle(quietInk)
        }
        .buttonStyle(.plain)
        .fernletTapTarget()
        // Voice Control: the drawn words, plus a short form.
        .accessibilityInputLabels([Text("Skip warm-up sets"), Text("Skip warm-ups")])
        .accessibilityIdentifier("workout.guided.skipWarmUpSets")
    }

    /// Runs one of the bottom bar's transitions, plays its haptic or sound cue, and says what it
    /// changed.
    ///
    /// Everything a bar button changes — the set strip, the rest timer, the exercise card — is
    /// elsewhere on the screen, so without this a double-tap moved the whole workout in silence.
    /// See ``GuidedRunAnnouncement`` for the spoken line and ``GuidedRunCuePlan`` for the cue; `cue`
    /// is why the run moved, or nil for a move that should stay quiet. With spoken cues on, the
    /// VoiceOver line also carries the new lift's weight (``GuidedRunCueDirector/voiceOverAddition(from:to:)``)
    /// — one announcement, never a second voice beside it. The second tap of a double tap on "Done set" does nothing
    /// (``GuidedWorkoutRunState/isRepeatTap(at:)``).
    private func announcingTransition(_ transition: @MainActor () -> Void, cue: GuidedRunCuePlan.Cause?) {
        let before = run
        if cue == .setDone, before?.isRepeatTap(at: Date()) == true { return }
        transition()
        let after = store.guidedRunState
        if let cue {
            store.guidedRunCues.transition(from: before, to: after, cause: cue)
        }
        guard let before, let spoken = GuidedRunAnnouncement.spoken(from: before, to: after) else {
            return
        }
        let addition = store.guidedRunCues.voiceOverAddition(from: before, to: after)
        let address = store.effectiveUserProfile.sex.termOfAddress
        let line = GuidedRunSpokenCue.sentences(AddressedCopy.string(spoken.sentence, addressing: address), addition)
        FernletAnnouncer.system.announce(spoken.kind, resolved: line)
    }

    /// Says the rest's nudge is over when its timer reaches zero. The rest itself waits for the user
    /// — nothing on screen moves at 0:00 — so this is the only way a VoiceOver user not focused on
    /// the timer learns it ran out. Keyed by the rest's end, so a new rest re-arms it and a skipped
    /// one cancels it with the view.
    ///
    /// It also turns the primary into "Start next set" (owner, 2026-12-13), silently when the runner opens
    /// on a rest that is already over.
    private func announceRestOver(at end: Date) async {
        let remaining = end.timeIntervalSinceNow
        guard remaining > 0 else {
            finishedRestEnd = end
            return
        }
        do {
            try await Task.sleep(for: .seconds(remaining))
        } catch {
            return
        }
        finishedRestEnd = end
        FernletAnnouncer.system.announce(.status, resolved: GuidedRunAnnouncement.restOver(addressing: termOfAddress))
    }

    // MARK: Pieces

    /// The resting primary: "Skip rest" while the timer runs, "Start next set" once it is over.
    private func restLabel(_ run: GuidedWorkoutRunState) -> LocalizedStringResource {
        run.isRestOver(finishedEnd: finishedRestEnd) ? "Start next set" : "Skip rest"
    }

    private func doneSetLabel(_ run: GuidedWorkoutRunState) -> LocalizedStringResource {
        guard let exercise = run.currentExercise else { return "Done" }
        if run.isOnLastSet { return "Finish workout" }
        if run.isOnDrop { return "Done drop" }
        // A one-set timed step (a stretch) moves on; "Done set" would name a set it is not.
        if exercise.holdSeconds != nil && exercise.sets <= 1 { return "Next" }
        // A line walked as one step (a planned line the runner can't count) is simply done.
        if exercise.sets < 1 { return "Done" }
        return "Done set"
    }

    private func encouragement(_ run: GuidedWorkoutRunState) -> Text {
        switch run.currentBlock {
        case GuidedWorkoutRunState.BlockToken.warmUp: Text("Ease into each stretch — no bouncing.")
        case GuidedWorkoutRunState.BlockToken.activation: Text("Light and steady — just waking things up.")
        case GuidedWorkoutRunState.BlockToken.coolDown: Text("Breathe out and let it go.")
        case GuidedWorkoutRunState.BlockToken.cardio: cardioEncouragement(run)
        case GuidedWorkoutRunState.BlockToken.mobility: Text("Ease in and breathe. Stop anywhere that feels like enough.")
        default: GuidedWarmUpWords.liftingEncouragement(run)
        }
    }

    /// The line under a cardio part: the talk test for its zone when there is no live heart rate — the
    /// silent fallback, with no number and no word about a missing reading — and the pace's own gentle
    /// line beside a live reading (the card already shows where it sits).
    private func cardioEncouragement(_ run: GuidedWorkoutRunState) -> Text {
        let paceRaw = run.currentExercise?.segment?.paceRaw
        guard let zone = store.guidedZones.zone(for: run), !zone.isLive, let target = zone.target else {
            return GuidedSegmentWords.encouragement(paceRaw)
        }
        return GuidedZoneWords.talkTest(target: target)
    }

    /// Rebuilds the Last-time weight map from ONE `exerciseHistoryEntries()` pass — each per-name
    /// lookup would re-roll the whole history, so the map is built once per presentation instead.
    private func refreshLastWeights() {
        var values: [String: String] = [:]
        for entry in store.exerciseHistoryEntries() {
            guard let weight = entry.lastWeight else { continue }
            let number = weight.formatted(.number.precision(.fractionLength(0...1)))
            let unit = entry.weightUnit.map { " \($0)" } ?? ""
            values[WorkoutExerciseCatalog.normalizedName(entry.name)] = "\(number)\(unit)"
        }
        lastWeightByName = values
    }

    /// A Set / Reps / Last time pill. World build (`b3-runner-set`): a framed pill on raised paper.
    @ViewBuilder
    private func metricPill(title: LocalizedStringKey, value: String) -> some View {
        let content = VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.fernlet(.labelSmall))
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(look?.dim ?? Color.slate)
            Text(verbatim: value)
                .font(.fernlet(.stat))
                .foregroundStyle(look?.text ?? Color.bark)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        if let look {
            // The frame rule: a stat tile inside the exercise card keeps its tint, not a frame.
            content.fernletFrameRulePiece(.tile, fill: look.raised, cornerRadius: 10)
        } else {
            content
                .background(Color.parchment, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.bark.opacity(0.08), lineWidth: 1))
        }
    }

    private func primaryButton(_ label: LocalizedStringKey, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.fernlet(.label))
                .foregroundStyle(Color.onMoss)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(Color.mossFill, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

/// The runner's confirmation alerts, split out of the sheet body for the Power-of-10 line budget.
///
/// Alerts, not confirmationDialogs: on iOS 26 a confirmationDialog renders as a popover that
/// SUPPRESSES the `.cancel`-role button, so the user saw a lone red "End without logging" with
/// no visible way back — on a dialog whose whole purpose is offering the way back.
private struct GuidedRunnerAlerts: ViewModifier {
    @Binding var showEndConfirm: Bool
    @Binding var showReplaceConfirm: Bool
    let replaceConfirmMessage: String
    let onCloseForNow: () -> Void
    let onEndWithoutLogging: () -> Void
    let onGoBackToActiveRun: () -> Void
    let onReplaceActiveRun: () -> Void

    func body(content: Content) -> some View {
        content
            .fernletPrompt("End this session?", isPresented: $showEndConfirm, tone: .ask) {
                FernletPromptButton("Keep going", role: .cancel)
                FernletPromptButton("Close for now", action: onCloseForNow)
                FernletPromptButton("End without logging", role: .destructive, action: onEndWithoutLogging)
            } message: {
                Text("Close for now keeps your sets. Resume workout on Move brings them back.")
            }
            // Starting here would throw away a live run for a different session. Name what's at
            // stake, and let "Go back to it" close the sheet onto the Move-root Resume card that
            // resumes the other run.
            .fernletPrompt("You have a workout in progress", isPresented: $showReplaceConfirm, tone: .ask) {
                FernletPromptButton("Go back to it", role: .cancel, action: onGoBackToActiveRun)
                FernletPromptButton("Start this one instead", role: .destructive, action: onReplaceActiveRun)
            } message: {
                Text(verbatim: replaceConfirmMessage)
            }
    }
}

/// A runner card's frame under the World look (`b3-runner-rest`'s Next up card); none today.
private struct RunnerCardFrame: ViewModifier {
    let isFramed: Bool

    func body(content: Content) -> some View {
        if isFramed {
            content.modifier(MoveInsetCardFrame())
        } else {
            content
        }
    }
}

/// "−15 s" and "+15 s" under the rest timer — the same adjustment as the Live Activity's buttons
/// (`FernletStore.guidedAdjustRest(by:)`): never under five seconds left, never past ten minutes.
///
/// Quiet chips, not a second primary: "Skip rest" in the bottom bar stays the one big control. Each
/// tap says what it did to VoiceOver — the timer's own spoken value is re-read only when the cursor
/// lands on it — and at a limit, where nothing on screen moves, says why.
private struct GuidedRestAdjustRow: View {
    var store: FernletStore

    var body: some View {
        HStack(spacing: 12) {
            GuidedRestAdjustButton(store: store, adds: false)
            GuidedRestAdjustButton(store: store, adds: true)
        }
    }
}

/// "+15 s", or "−15 s".
private struct GuidedRestAdjustButton: View {
    var store: FernletStore
    let adds: Bool

    var body: some View {
        if adds {
            Button { adjust(by: GuidedWorkoutRunState.restAdjustStepSeconds) } label: {
                Text("+15 s")
            }
            .buttonStyle(ChipButtonStyle(selected: false))
            .fernletTapTarget()
            .accessibilityLabel("Add 15 seconds of rest")
            .accessibilityInputLabels([Text("Plus 15 seconds"), Text("Plus 15"), Text("Longer rest")])
            .accessibilityIdentifier("workout.guided.rest.longer")
        } else {
            Button { adjust(by: -GuidedWorkoutRunState.restAdjustStepSeconds) } label: {
                Text("−15 s")
            }
            .buttonStyle(ChipButtonStyle(selected: false))
            .fernletTapTarget()
            .accessibilityLabel("Take 15 seconds off the rest")
            // Voice Control: the drawn "−15 s", spoken, plus the plain verbs.
            .accessibilityInputLabels([Text("Minus 15 seconds"), Text("Minus 15"), Text("Shorter rest")])
            .accessibilityIdentifier("workout.guided.rest.shorter")
        }
    }

    /// Moves the rest's end, says what happened, and — under the thumb — ticks, or bumps at a limit
    /// (B7, `GuidedTouchCue`).
    private func adjust(by seconds: Int) {
        let moved = store.guidedAdjustRest(by: seconds)
        let spoken = GuidedRunAnnouncement.restAdjusted(adding: seconds > 0, moved: moved)
        FernletAnnouncer.system.announce(.status, spoken)
        GuidedTouchCue.play(GuidedTouchCue.restAdjust(moved: moved))
    }
}

/// The runner's segmented set strip — the "health bar" of the current exercise (MOVE-26).
///
/// Pure display: done sets fill moss, the set in progress fills a lighter moss, upcoming sets stay
/// faint. Never a control; VoiceOver reads it as one element ("Sets, 1 of 4 done").
private struct GuidedSetStrip: View {
    /// Total sets of the current exercise (≥ 1, already clamped by the run state).
    let total: Int
    /// Sets already done (0...total).
    let completed: Int
    /// World build (`b3-runner-set`): "The sets strip is framed pixel bars."
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if look != nil {
                SectionLabel("Sets")
            } else {
                Text("Sets")
                    .font(.fernlet(.labelSmall))
                    .tracking(0.6)
                    .textCase(.uppercase)
                    .foregroundStyle(Color.slate)
            }
            HStack(spacing: look == nil ? 6 : 4) {
                // Bounded: `total` is a per-exercise set count, capped by the session editor/plan.
                ForEach(0..<max(1, total), id: \.self) { index in
                    segment(index)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sets")
        .accessibilityValue("\(completed) of \(total) done")
    }

    /// One set's bar: a square-cornered framed bar under the look, a capsule today.
    @ViewBuilder private func segment(_ index: Int) -> some View {
        if let look {
            Rectangle()
                .fill(index < completed ? look.accent : (index == completed ? look.accent.opacity(0.35) : look.raised))
                .overlay(Rectangle().strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
                .frame(height: 14)
        } else {
            Capsule()
                .fill(segmentColor(index))
                .frame(height: 10)
        }
    }

    private func segmentColor(_ index: Int) -> Color {
        if index < completed { return Color.mossFill }
        if index == completed { return Color.moss.opacity(0.38) }
        return Color.bark.opacity(0.10)
    }
}

/// The read-ahead list of the next two exercises under the runner's working card (MOVE-26).
///
/// Each row is a name, its gear and its prescription, with a button that takes the exercise out of this
/// workout (owner, 2026-12-13). A lift's warm-up sets go with it, so a lift gets one button, on its first
/// row, and the current exercise's own later steps get none. Renders nothing when the current exercise is
/// the last one. At accessibility sizes the prescription and the button sit under the name.
private struct GuidedUpNextList: View {
    var store: FernletStore
    let run: GuidedWorkoutRunState
    let exercises: [GuidedWorkoutRunState.Exercise]
    /// World build (`b3-runner-hold`): a section label and framed rows with a moss marker.
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The row: side by side, or stacked when the text is large.
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
    }

    /// Whether this row carries its exercise's remove button: the exercise is still ahead, and this is the
    /// first of its rows.
    private func canRemove(_ exercise: GuidedWorkoutRunState.Exercise) -> Bool {
        guard run.canRemoveUpcoming(exercise.id) else { return false }
        return exercises.first { $0.name == exercise.name }?.id == exercise.id
    }

    var body: some View {
        if !exercises.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                if look != nil {
                    SectionLabel("Up next")
                } else {
                    Text("Up next")
                        .font(.fernlet(.labelSmall))
                        .tracking(0.6)
                        .textCase(.uppercase)
                        .foregroundStyle(Color.slate)
                }
                ForEach(exercises) { exercise in
                    rowLayout {
                        if look != nil { MoveSwatch(color: WorldPalette.moss.opacity(0.6), size: 14) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: exercise.displayedName)
                                .font(look == nil ? .fernlet(.body) : MoveFont.rowTitle)
                                .foregroundStyle(look?.text ?? Color.bark)
                            ExerciseGearLine(gear: exercise.gearName)
                            if let side = GuidedSideLabel(raw: exercise.sideRaw) {
                                side.text
                                    .font(.fernlet(.labelSmall))
                                    .foregroundStyle(Color.slate)
                            }
                            if exercise.isRampSet {
                                GuidedWarmUpWords.upNextCaption
                                    .font(.fernlet(.labelSmall))
                                    .foregroundStyle(Color.slate)
                            }
                            // A cardio segment's pace — every segment shares its line's name.
                            if let segment = exercise.segment {
                                GuidedSegmentWords.caption(segment.paceRaw)
                                    .font(.fernlet(.labelSmall))
                                    .foregroundStyle(Color.slate)
                            }
                        }
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        prescription(exercise)
                        if canRemove(exercise) { GuidedRemoveUpcomingButton(store: store, exercise: exercise) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(look == nil ? 12 : 14)
                    .modifier(RunnerCardFrame(isFramed: look != nil))
                    .background { if look == nil { RoundedRectangle(cornerRadius: 12).fill(Color.cream.opacity(0.7)) } }
                }
            }
        }
    }
}

extension GuidedUpNextList {
    /// The row's trailing prescription: "3 × 8" or a hold for a catalog step, a clock for a cardio
    /// segment ("1:00"), nothing for an untimed line.
    @ViewBuilder fileprivate func prescription(_ exercise: GuidedWorkoutRunState.Exercise) -> some View {
        if exercise.segment != nil, let seconds = exercise.holdSeconds {
            Text(verbatim: GuidedSegmentWords.clock(seconds: seconds))
                .font(.fernlet(.labelSmall))
                .foregroundStyle(Color.slate)
        } else if exercise.fromCatalog && exercise.sets >= 1 && !exercise.reps.isEmpty {
            Text(verbatim: exercise.sets > 1 ? "\(exercise.sets) × \(exercise.reps)" : exercise.reps)
                .font(.fernlet(.labelSmall))
                .foregroundStyle(Color.slate)
        }
    }
}

/// "Left side" / "Right side" for a one-sided step, from a raw side token (the run's, or a plan
/// step's `ExerciseSide` raw value) — shared by the runner and the Move plan card.
struct GuidedSideLabel {
    let text: Text

    init?(raw: String?) {
        switch raw {
        case "left": text = Text("Left side")
        case "right": text = Text("Right side")
        default: return nil
        }
    }
}

/// The hold countdown on a timed step's card: "Get into position" through the lead-in, then
/// "Hold" over a countdown of the fixed window — never a live `Date()` range, so it clamps at 0:00
/// rather than inverting (the same rule as the rest timer). A cardio segment reads "Get ready", then
/// its pace in words ("Hard", "Easy", "Steady") over the same countdown.
private struct GuidedHoldTimer: View {
    let window: ClosedRange<Date>
    /// The cardio segment's pace token, or nil for a hold.
    var paceRaw: String? = nil
    @State private var holding = false

    /// The caption over the countdown, for the lead-in or the hold.
    private var caption: Text {
        guard let paceRaw else { return holding ? Text("Hold") : Text("Get into position") }
        return holding ? GuidedSegmentWords.caption(paceRaw) : Text("Get ready")
    }

    /// World build (`b3-runner-hold`): "The countdown is big Fraunces type in a framed card."
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            caption
                .font(look == nil ? .fernlet(.labelSmall) : MoveFont.caption)
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(look?.link ?? Color.moss)
            if look != nil {
                FernletBigTime(Text(timerInterval: window, countsDown: true), size: 54, alignment: .leading)
                    .accessibilityIdentifier("workout.guided.holdTimer")
            } else {
                Text(timerInterval: window, countsDown: true)
                    .font(.fernletTimer(size: 56))
                    .foregroundStyle(Color.bark)
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityIdentifier("workout.guided.holdTimer")
            }
        }
        .task(id: window.lowerBound) { await waitForHoldStart() }
    }

    /// Flips the caption from "Get into position" to "Hold" when the lead-in ends, and says so to
    /// VoiceOver at that moment (``GuidedRunAnnouncement/holdStarted(leadInEndedAt:now:)``). A hold
    /// already running when this view appears flips silently.
    private func waitForHoldStart() async {
        let remaining = window.lowerBound.timeIntervalSinceNow
        guard remaining > 0 else {
            holding = true
            return
        }
        holding = false
        do {
            try await Task.sleep(for: .seconds(remaining))
        } catch {
            return
        }
        holding = true
        if let line = GuidedRunAnnouncement.holdStarted(leadInEndedAt: window.lowerBound, now: Date()) {
            // A segment's form of "Hold now." is "Go — hard." and the like.
            FernletAnnouncer.system.announce(.status, paceRaw.map(GuidedSegmentWords.goLine) ?? line)
        }
    }
}

/// The Ready screen's list of what the session holds, block by block: the warm-up and the cool-down
/// as one summary row each (their twenty-odd stretches are walked one at a time in the run), and
/// every activation, lifting and cardio movement on its own row.
private struct GuidedReadyList: View {
    let exercises: [PrescribedExercise]
    /// A planned workout's lines exactly as written, by step id — listed in place of the step's own line,
    /// so a coach's weights and cues read as the coach wrote them. Empty for the app's own sessions.
    var writtenLines: [UUID: String] = [:]
    /// The coach's own names for the plan's exercises, by step id.
    var coachNames: [UUID: String] = [:]
    /// Where the trail's Sprout reads its look (World build).
    var store: FernletStore?

    var body: some View {
        if look != nil {
            // The Move trail, `b1`: one framed card, the plan as the standing trail.
            GuidedReadyTrailCard(store: store) { rows }
        } else {
            VStack(spacing: 8) { rows }
        }
    }

    /// The list's rows in order, each tagged with the kind of trail stop it is.
    @ViewBuilder private var rows: some View {
        let warmUp = exercises.filter { $0.block == .warmUp }
        let coolDown = exercises.filter { $0.block == .coolDown }
        if !warmUp.isEmpty {
            stretchRow(String(localized: "Warm-up · \(warmUp.count) stretches · \(WorkoutSessionBlocks.minutes(of: warmUp)) min"), kind: .warmUp)
        }
        // A lift's warm-up sets fold into one row ("Back squat · 3 warm-up sets"); a planned workout's
        // own written line comes first, else the step's line in the user's language.
        // On the trail the warm-up sets and their lift are one stop, as on the runner's strip.
        let planRows = GuidedPlanRow.rows(exercises.filter { $0.block != .warmUp && $0.block != .coolDown })
        ForEach(MoveTrailPlanStop.stops(planRows, folded: look != nil)) { stop in
            let item = stop.row
            let tempo = item.warmUpCount > 0 ? nil : writtenLines[item.step.id].flatMap { PlannedWorkoutRun.tempoSplit($0) }
            row(item.warmUpCount > 0
                ? GuidedWarmUpWords.summary(name: item.step.displayName, count: item.warmUpCount)
                : Text(verbatim: named(tempo?.line ?? writtenLines[item.step.id] ?? item.step.displayLine, step: item.step)),
                above: stop.warmUps.map { GuidedWarmUpWords.summary(name: $0.step.displayName, count: $0.warmUpCount) },
                gear: ExerciseGear.name(forExercise: item.step.name, weighedWith: item.step.guidance?.equipment),
                tempo: tempo.map { LiftTempoLine($0.tempo, style: $0.style) }, kind: stop.kind)
        }
        if !coolDown.isEmpty {
            stretchRow(String(localized: "Cool-down · \(coolDown.count) stretches · \(WorkoutSessionBlocks.minutes(of: coolDown)) min"), kind: .coolDown)
        }
    }

    /// World build (the Move trail, `b1`): each step of the plan is a stop on the trail.
    @Environment(\.fernletFramedLook) private var look

    /// A step's `line` with the coach's name for the exercise, when they have one.
    private func named(_ line: String, step: PrescribedExercise) -> String {
        guard let name = coachNames[step.id] else { return line }
        return PlannedWorkoutCoach.line(line, naming: step.name, as: name)
    }

    /// The warm-up's or the cool-down's row; its long words ("Calentamiento") draw smaller rather than break.
    private func stretchRow(_ words: String, kind: MoveTrailStopKind) -> some View {
        row(Text(verbatim: words), words: words, kind: kind)
    }

    /// One row: `text`, under `above` when the stop also holds its lift's warm-up sets (World build only).
    @ViewBuilder private func row(_ text: Text, words: String? = nil, above: Text? = nil, gear: String? = nil,
                                  tempo: LiftTempoLine? = nil, kind: MoveTrailStopKind) -> some View {
        if look != nil {
            VStack(alignment: .leading, spacing: 0) {
                if let above { GuidedTrailRowText(text: above) }
                GuidedTrailRowText(text: text, words: words)
                ExerciseGearLine(gear: gear)
                tempo
            }
            .moveTrailStop(kind)
        } else {
            HStack(alignment: .top, spacing: 10) {
                Circle()
                    .fill(Color.moss.opacity(0.5))
                    .frame(width: 7, height: 7)
                    .padding(.top, 7)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    text
                        .font(.fernlet(.body))
                        .foregroundStyle(Color.bark)
                    ExerciseGearLine(gear: gear)
                    tempo
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .background(Color.cream, in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

// MARK: - Skip to next exercise (store seam)

extension FernletStore {
    /// Jump the active guided run past the rest of the current exercise to the first set of the
    /// next one — the runner's quiet "Skip to next exercise" secondary (MOVE-26).
    ///
    /// Drives the run through the EXISTING `guidedMarkSetDone()` / `guidedSkipRest()` transitions
    /// (which own mirroring and Live Activity sync) rather than a new state mutation, so the
    /// app-group file and the Lock Screen stay in step by construction. Guarded by
    /// `canSkipToNextExercise`, so it can never walk a run past its last exercise into a silent
    /// finish-and-log.
    ///
    /// Bounded: each iteration consumes one set or one rest of the current exercise, and per-set
    /// counts are capped, so the budget below is generous and the loop always terminates. A superset's lift is
    /// left at once: skipped, it takes no more turns.
    func guidedSkipToNextExercise() {
        guard let start = guidedRunState, start.canSkipToNextExercise else { return }
        // A run the watch carries is the watch's to skip: one request, never a walk of set-done requests.
        if askWatch(GuidedWorkoutRunState.RequestToken.skipExercise) { return }
        // A skipped lift is logged as skipped, never as "completed as prescribed".
        editGuidedRun { $0.markCurrentSkipped() }
        let startIndex = start.exerciseIndex
        var budget = 2 * max(1, start.totalSetsForCurrent) + 2
        while let state = guidedRunState,
              !state.isDone,
              state.exerciseIndex == startIndex,
              budget > 0 {
            budget -= 1
            if state.isResting { guidedSkipRest() } else { guidedMarkSetDone() }
        }
    }
}

#if DEBUG
extension GuidedWorkoutSheet {
    /// The bytes one value of each of the runner's outer views takes, read from the types without drawing anything.
    /// `GuidedRunnerViewTypeSizeTests` holds them to limits, so a page put back inline turns a test red before it
    /// overflows a phone's main-thread stack.
    static var viewTypeByteSizes: [String: Int] {
        [
            "body": byteSize { $0.body },
            "runner": byteSize { $0.runner },
            "phaseContent": byteSize { $0.phaseContent },
        ]
    }

    /// The size of the view `make` would build. `make` is never run: only its result type is read.
    private static func byteSize<Content: View>(_ make: (GuidedWorkoutSheet) -> Content) -> Int {
        MemoryLayout<Content>.size
    }
}
#endif
