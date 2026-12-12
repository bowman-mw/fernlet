import ProximityKit
import FernletConnections
import FernletExchange
import FernletFoundation
import FernletSocial
import SwiftUI
import FernletDomainModel
import FernletUI

/// One recipe the user chose to share, packaged for the share sheet.
///
/// Built by `FernletStore.recipeShareDraft(for:)` at the tap site in `FoodView` (from a local recipe
/// or a saved web recipe) and presented via `.sheet(item:)`: `payload` is the signed wire body
/// ``ProximityRecipeShareSheet`` sends over the proximity radio, and `recipe` is what the "Share
/// outside Fernlet" card builds its Messages card and its readable text from, for the sheet's
/// current "Include notes" choice (``RecipeShareElsewhereCard``).
struct ProximityRecipeShareDraft: Identifiable, Equatable {
    let id = UUID()
    var title: String
    var recipe: RecipeDefinition
    var payload: ProximityRecipeSharePayload
}

/// A finished workout on its way to someone nearby: what ``WorkoutNearbyShareSheet`` hands the shared
/// sheet.
struct ProximityWorkoutShareDraft {
    /// The workout's name as this phone shows it.
    let title: String
    /// What is sent, built once so "Try again" sends the same share; nil when the workout is more than
    /// another phone would take.
    let payload: ProximityWorkoutSharePayload?
    /// How many exercises it has.
    let exerciseCount: Int

    /// The draft for `packet`, held to the very check the other phone runs.
    @MainActor init(title: String, packet: WorkoutPlanExchangePacket) {
        self.title = title
        exerciseCount = packet.sharedWorkout?.lines.count ?? 0
        do {
            let data = try packet.encodedData()
            payload = FernletStore.isSharedWorkoutPacket(data) ? ProximityWorkoutSharePayload(packetData: data) : nil
        } catch {
            FernletAuditLog.log("workoutShare.packet.notEncoded", context: ["error": String(describing: error)])
            payload = nil
        }
    }
}

/// The "share this with a nearby Fernlet" sheet: discovers recipients over the recipe radio and sends
/// the drafted payload to the tapped one. Since 2026-12-12 it shares a finished workout too, over the
/// workout lane's manager (``WorkoutNearbyShareSheet``): the same radio handling, rows and confirmation,
/// without the recipe's other ways to share, which a workout's own share sheet has.
///
/// Runs `ProximityRecipeShareManager` for its whole presentation (`start()` on appear, `stop()`
/// on disappear) and renders its observable state: the recipient list (with the hard 2-device cap
/// — every other row disables while one is engaged), a searching pulse that gives way to a
/// "no nearby Fernlets" hint after ~6 s, the connect/send/sent status line, and — with the
/// proximity debug tools on, never in Release — a collapsible diagnostics card. Recipients are
/// named through `PeerNameDisplay`, never by fingerprint. "Include notes" covers every way the sheet
/// shares — nearby, Messages and text: off, it strips the payload's share notes before a nearby send
/// and is passed to ``RecipeShareElsewhereCard``. "Include picture" strips the attached recipe photo
/// from the nearby send, the only route that carries a picture. Both were switches on this sheet; since
/// the World build (`b3-recipe-share` draft 2, owner 2026-10-24) they are Settings › Sharing's
/// `FernletSettings/recipeShareIncludesNotes` and `FernletSettings/recipeShareIncludesPicture`, on by
/// default as the switches were, and the sheet says so under its cards.
/// On disappear it also restarts passive listening behind the same opt-in + active-scene + lock
/// gates ContentView enforces — the go-dark-after-share fix, since `stop()` would otherwise leave
/// the device undiscoverable for inbound recipes until the next scene/tab/lock event.
///
/// **When a share ends, the sheet says so and stays.** It used to dismiss itself 1.4 s after a send,
/// which looked exactly like a cancel, and a failure line cleared itself after 2.5 s with nothing
/// saying to retry. Now the content cross-fades to a ``RecipeShareConfirmationPanel`` built from the
/// manager's `ProximityRecipeShareManager/lastShareOutcome` (latched by
/// ``RecipeShareOutcomeLatch``, so a share the user cancelled never raises one), announced to
/// VoiceOver, with a success or error haptic. It stays until Done. What the panel may claim is
/// "sent", never "delivered": see ``RecipeShareConfirmation``.
///
/// The radio's timeline after a successful send is unchanged: 1.4 s later
/// (``RecipeShareRadioHandBack/delay``, the same post-send pairing lifetime the auto-dismiss gave) a
/// hand back runs the same gated stop-and-restart the sheet's disappearance would have, so a panel
/// left open never holds the pairing (or keeps the other phone's radio closed to others). The
/// success moves custody of the radio to that hand back (``RecipeShareRadioCustody``), so a Done
/// or a swipe-down inside the window closes the sheet without stopping the radio early: a text
/// recipe's frame may still be draining.
struct ProximityRecipeShareSheet: View {
    /// What the sheet shares.
    enum Item {
        /// A recipe, over the recipe lane.
        case recipe(ProximityRecipeShareDraft)
        /// A finished workout, over the workout lane.
        case workout(ProximityWorkoutShareDraft)
    }

    var item: Item
    var manager: ProximityRecipeShareManager
    var store: FernletStore

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasFinishedInitialSearch = false
    @State private var searchDelayTask: Task<Void, Never>?
    /// Which share's outcome this sheet is waiting for, and the confirmation on screen.
    @State private var latch: RecipeShareOutcomeLatch
    /// Who stops the recipe radio when the sheet is done: the sheet from appear until a successful
    /// send, then the post-send hand back (see `startRadioHandBack(after:)`).
    @State private var custody = RecipeShareRadioCustody.sheet

    /// The recipe sheet.
    init(draft: ProximityRecipeShareDraft, manager: ProximityRecipeShareManager, store: FernletStore) {
        item = .recipe(draft)
        self.manager = manager
        self.store = store
        _latch = State(initialValue: RecipeShareOutcomeLatch())
    }

    /// The workout sheet, over the store's workout manager.
    init(workout draft: ProximityWorkoutShareDraft, store: FernletStore) {
        item = .workout(draft)
        manager = store.workoutShareManager
        self.store = store
        _latch = State(initialValue: RecipeShareOutcomeLatch(lane: .workout))
    }

    var body: some View {
        NavigationStack {
            // An always-present container, so the lifecycle hooks below stay on ONE view: on a bare
            // `if`/`else` they would re-fire as the content switches, and `onDisappear` stops the radio.
            ZStack {
                if let confirmation = latch.confirmation {
                    RecipeShareConfirmationPanel(
                        confirmation: confirmation,
                        onDone: { dismiss() },
                        onRetry: retryShare
                    )
                    .transition(reduceMotion ? .identity : .opacity)
                } else {
                    pickerContent
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
            .background(WorldPalette.paper)
            .onAppear { handleAppear() }
            .onDisappear { handleDisappear() }
            .onChange(of: manager.lastShareOutcome) { _, outcome in receive(outcome) }
            .onChange(of: manager.nearbyRecipients) { _, recipients in
                if recipients.isEmpty {
                    scheduleNoNearbyState()
                } else {
                    searchDelayTask?.cancel()
                    hasFinishedInitialSearch = false
                }
            }
            // `done` means "handed to the transport", which the panel's copy says honestly; a
            // refusal is `failed`.
            .fernletFeedback(trigger: latch.confirmation) { _, shown in
                shown.map { $0.tone == .sent ? .done : .failed }
            }
        }
    }

    /// The picker: the recipe, the "Include notes" switch, the nearby card, the status line,
    /// diagnostics and the "Share outside Fernlet" card (Messages and text). Carries the toolbar Done,
    /// so there is only one Done while the panel shows.
    /// World build (`b3-recipe-share` draft 2, approved 2026-10-24): the sheet frame with Done top
    /// right and the recipe's name inside, the nearby card, the "Share outside Fernlet" card, and a
    /// line saying notes and the picture follow Settings › Sharing (the owner's note moved both
    /// switches there; ``FernletSettings/recipeShareIncludesNotes``).
    private var pickerContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let steps = stepOverflow {
                    RecipeShareStepLimitNotice(steps: steps)
                } else if isWorkoutTooLong {
                    FernletNotice(text: Text("This workout is too long to send to a nearby Fernlet. Share it as text or a file instead.")) {
                        WorldSpriteView(sprite: WorldSprites.pen, scale: 2)
                    }
                    .accessibilityIdentifier("workoutShare.nearby.tooLong")
                } else {
                    recipientCard
                }

                if let statusText {
                    statusText
                        .font(FernletFramedFont.note)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                }

                // Developer detail (2026-09-29): its lines name peers by fingerprint and quote
                // transport errors, so it is not part of sharing a recipe.
                if store.proximityDebugToolsEnabled, !manager.diagnosticEvents.isEmpty {
                    diagnosticDetailsCard
                }

                if case .recipe(let draft) = item {
                    RecipeShareElsewhereCard(recipe: draft.recipe, includesNotes: includeNotes, store: store)

                    Text("Notes and the picture go along as set in Settings › Sharing.")
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        // The user's own name for it — `Text(verbatim:)` so it is never treated as a catalog key.
        .fernletSheetToolbar(title: Text(verbatim: title), subtitle: Text("Share with a nearby Fernlet."),
                             onDone: { dismiss() })
    }

    /// The name in the sheet's header.
    private var title: String {
        switch item {
        case .recipe(let draft): return draft.title
        case .workout(let draft): return draft.title
        }
    }

    /// Whether this is a workout another phone would refuse for its size.
    private var isWorkoutTooLong: Bool {
        guard case .workout(let draft) = item else { return false }
        return draft.payload == nil
    }

    /// Whether the sender's notes (and, for a recipe they made, their steps) ride every route the
    /// sheet shares by: Settings › Sharing's choice, on by default.
    private var includeNotes: Bool { store.settings.recipeShareIncludesNotes }

    /// The steps this recipe would send when they are more than a share can carry: with steps included
    /// (notes on), it and its sub-recipes' steps together. Nil when it fits, or when notes are off and
    /// no steps are sent. While set, the nearby card gives way to ``RecipeShareStepLimitNotice``.
    private var stepOverflow: Int? {
        guard case .recipe(let draft) = item, includeNotes else { return nil }
        return store.shareStepOverflow(for: draft.recipe)
    }

    /// Whether the nearby send carries the recipe's picture: Settings › Sharing's choice. The picture
    /// can be the sender's own kitchen shot, so it has its own switch beside the notes'.
    private var includePhoto: Bool { store.settings.recipeShareIncludesPicture }

    /// The nearby card (`b3-recipe-share`): the pixel waves and "Fernlet nearby", then the recipients
    /// (or the searching / no-nearby state).
    private var recipientCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    WorldSpriteView(sprite: WorldSprites.waves, scale: 2)
                    Text("Fernlet nearby")
                        .font(FernletFramedFont.rowTitleBold)
                        .foregroundStyle(WorldPalette.bark)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)

                recipientList
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The nearby recipients, or the searching / nothing-found state while there are none.
    @ViewBuilder
    private var recipientList: some View {
        if manager.nearbyRecipients.isEmpty {
            if hasFinishedInitialSearch {
                noNearbyView
            } else {
                searchingView
            }
        } else {
            VStack(spacing: 0) {
                ForEach(Array(manager.nearbyRecipients.enumerated()), id: \.element.id) { index, recipient in
                    // Hard 2-device cap UX: while connecting to / paired
                    // with one recipient, every OTHER row is disabled —
                    // a tap there would only hit the manager's visible
                    // outbound-cap refusal anyway.
                    let isLockedOut = manager.engagedRecipientID != nil
                        && manager.engagedRecipientID != recipient.id
                    FernletDottedRule()
                    recipientRow(recipient, isLockedOut: isLockedOut)
                }
            }
        }
    }

    /// One tappable recipient row; tapping sends the payload to that device.
    private func recipientRow(_ recipient: ProximityPairPeer, isLockedOut: Bool) -> some View {
        Button {
            send(to: recipient)
        } label: {
            HStack(spacing: 12) {
                // T1-8: both pixel sprites are decorative next to text that already names the
                // recipient/action (WorldSpriteView hides itself from VoiceOver).
                WorldSpriteView(sprite: WorldSprites.face, scale: 2)
                // The name only (2026-09-29): the hex subtitle was an identifier, and its
                // pre-handshake "Verifying…" claimed work nobody had started. First names only in
                // the World build ("Friends nearby: first name only, never a distance").
                Text(verbatim: PeerNameDisplay.shown(recipient.displayName, fingerprint: recipient.fingerprint, in: .fernlet))
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(WorldPalette.bark)
                    .lineLimit(1)
                Spacer()
                RecipeSpriteTile(sprite: WorldSprites.plane, size: 36)
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isLockedOut)
        .opacity(isLockedOut ? 0.4 : 1)
    }

    /// Starts the recipe radio and arms the "nothing nearby" timeout.
    private func handleAppear() {
        latch.reset()
        custody = .sheet
        manager.start()
        scheduleNoNearbyState()
    }

    /// Tears the sheet's work down and — the go-dark-after-share fix — hands the radio back to the
    /// store's run policy, unless a post-send hand back has the radio.
    ///
    /// The latch is reset FIRST: `stop()` publishes `interrupted` for a share still in flight, and a
    /// share the user cancelled by closing the sheet must raise nothing (not even an announcement
    /// from a sheet on its way out). A pending hand back is deliberately NOT cancelled: closing the
    /// panel inside its window must not stop the radio before the sent frame has had time to drain.
    private func handleDisappear() {
        searchDelayTask?.cancel()
        latch.reset()
        guard custody.sheetStopsRadioOnDisappear else { return }
        Self.handRadioBack(manager, to: store)
    }

    /// Stops the sheet's radio and hands it back to the store's run policy, which restarts passive
    /// listening exactly when its verdict wants the listener up.
    ///
    /// Go-dark-after-share fix (mesh redesign Phase 3b): stop() tears the recipe radio down, and
    /// historically nothing restarted passive listening until the next tab/scene/lock event — after
    /// one share the device silently stopped being discoverable for inbound recipes. The restart is
    /// the policy's, never this view's (state map `recipe-share-sheet#0`, 2026-12-01): the sheet
    /// used to restart behind its own opt-in + scene + app-lock gates, and the app-lock leg — which
    /// P9-3-A retired from every radio, because a configured passcode rests at `.locked` whenever the
    /// Private tab is closed — left the listener off for everyone with a passcode. Re-running the
    /// policy reconciles the stopped listener against an unchanged verdict
    /// (`ProximityRunTransition.listenerNeedsReconciling`): `foregroundOnly` on Home, Food or Move
    /// with the opt-in on restarts it, and a backgrounded scene, the opt-out, or the Friends and
    /// Private tabs leave it down — so a dismissal racing a backgrounding still never broadcasts.
    ///
    /// Static, taking the manager and the store, so the hand back can run it after the sheet has gone.
    private static func handRadioBack(_ manager: ProximityRecipeShareManager, to store: FernletStore) {
        manager.stop()
        store.reapplyProximityRunPolicy()
    }

    /// Begins a share to `recipient`, telling the latch first so its outcome becomes a panel.
    private func send(to recipient: ProximityPairPeer) {
        latch.beganShare(to: recipient.id)
        switch item {
        case .recipe(let draft):
            manager.sendRecipeShare(outgoingPayload(of: draft), to: recipient)
        case .workout(let draft):
            // The rows are hidden while there is no payload, so a tap always has one.
            guard let payload = draft.payload else { return }
            manager.sendWorkoutShare(payload, title: draft.title, exerciseCount: draft.exerciseCount, to: recipient)
        }
    }

    /// A share ended: latch it (only if this sheet began it), cross-fade to the panel, speak it,
    /// and, after a success, schedule the radio hand back.
    private func receive(_ outcome: ProximityPairSendOutcome?) {
        guard let outcome else { return }
        var next = latch
        guard let confirmation = next.receive(outcome) else { return }
        withAnimation(reduceMotion ? nil : FernletMotion.ui) {
            latch = next
        }
        // The announcement is the one spoken signal; focus is deliberately not moved as well,
        // which would speak the panel twice.
        FernletAnnouncer.system.announce(confirmation.announcementKind, confirmation.announcement)
        if confirmation.tone == .sent {
            startRadioHandBack(after: confirmation.id)
        }
    }

    /// "Try again": re-send to the same row with the current toggles if it is still listed and not
    /// locked out; otherwise go back to the picker, whose searching / "Search again" states are the
    /// retry surface.
    private func retryShare() {
        var next = latch
        guard let recipientID = next.retry() else { return }
        withAnimation(reduceMotion ? nil : FernletMotion.ui) {
            latch = next
        }
        guard let row = manager.nearbyRecipients.first(where: { $0.id == recipientID }),
              manager.engagedRecipientID == nil || manager.engagedRecipientID == row.id else { return }
        send(to: row)
    }

    /// After a successful send, takes custody of the radio away from the sheet and gives it back to
    /// passive listening once ``RecipeShareRadioHandBack/delay`` has passed, whether the panel is
    /// still open or was closed inside the window (the drain rule).
    ///
    /// The task outlives the sheet when the user closes the panel early, so it reads nothing through
    /// the view: the manager and store are captured here, while the sheet is on screen, and whether
    /// the listener comes back is the store's run policy's call (the authority that starts the
    /// listener on every scene and tab edge), never this view's environment, which is a snapshot and
    /// is gone with the sheet. Its handle is not kept: nothing may cancel it, and
    /// it ends on its own after one bounded sleep.
    private func startRadioHandBack(after outcomeID: UUID) {
        guard let handBack = custody.handOff(afterSendOf: outcomeID) else { return }
        let manager = manager
        let store = store
        Task { @MainActor in
            do {
                try await Task.sleep(for: RecipeShareRadioHandBack.delay)
            } catch {
                return
            }
            switch handBack.step(currentOutcomeID: manager.lastShareOutcome?.id) {
            case .leaveAlone:
                return
            case .handBack:
                Self.handRadioBack(manager, to: store)
            }
        }
    }

    private var searchingView: some View {
        VStack(alignment: .leading, spacing: 8) {
            SearchingPulse(tint: Color.moss, size: 56, systemImage: "dot.radiowaves.left.and.right")
            Text("Looking for nearby people...")
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
            Text("Open Fernlet on the other device and keep it nearby.")
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
        }
        .padding(.vertical, 4)
    }

    private var noNearbyView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No nearby Fernlets found")
                .font(FernletFramedFont.rowTitleBold)
                .foregroundStyle(WorldPalette.bark)
            Text("Ask the other person to open Fernlet on Home, Food, or Move while unlocked.")
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
            if case .workout = item {
                Text("An older Fernlet can't take a workout, so it isn't listed here.")
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
            Button {
                hasFinishedInitialSearch = false
                manager.refreshDiscovery()
                manager.start()
                scheduleNoNearbyState()
            } label: {
                HStack(spacing: 7) {
                    FernletIcon(.search, scale: 2)
                    Text("Search again")
                }
            }
            .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
        }
        .padding(.vertical, 4)
    }

    private var diagnosticDetailsCard: some View {
        FernletCard {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(manager.diagnosticEvents.suffix(8).reversed())) { event in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(event.timestamp.formatted(date: .omitted, time: .standard))
                                .font(.fernlet(.labelSmall))
                                .foregroundStyle(Color.slate)
                                .frame(width: 74, alignment: .leading)
                            Text(event.message)
                                .font(.fernlet(.bodySmall))
                                .foregroundStyle(Color.bark)
                                .fernletWrappingText()
                        }
                    }
                }
                .padding(.top, 10)
            } label: {
                Label("Connection details", systemImage: "list.bullet.rectangle")
                    .font(.fernlet(.label))
                    .foregroundStyle(Color.bark)
            }
            .tint(Color.moss)
        }
    }

    private func scheduleNoNearbyState() {
        searchDelayTask?.cancel()
        guard manager.nearbyRecipients.isEmpty else { return }
        hasFinishedInitialSearch = false
        searchDelayTask = Task { @MainActor in
            // The sleep result IS the cancellation check (R7): `Task.sleep` throws exactly when the
            // task is cancelled, so a cancelled timeout simply returns.
            do {
                try await Task.sleep(for: .seconds(6))
            } catch {
                return
            }
            guard manager.nearbyRecipients.isEmpty else { return }
            hasFinishedInitialSearch = true
        }
    }

    private func outgoingPayload(of draft: ProximityRecipeShareDraft) -> ProximityRecipeSharePayload {
        var payload = includeNotes ? draft.payload : draft.payload.omittingShareNotes()
        if !includePhoto { payload = payload.omittingImage() }
        return payload
    }

    /// The progress line under the nearby card while a share is under way.
    ///
    /// `sent` shows nothing: the confirmation panel owns that moment. `failed` renders the manager's
    /// message VERBATIM, and it is English — a pre-existing residual, since ProximityKit composes it.
    /// With the panel carrying every share failure, the line now shows it only for the search
    /// refusal ("Search again" while paired), and for the moments after "Try again" returns to the
    /// list, before the 2.5 s auto-clear. Names pass through `PeerNameDisplay` with no fingerprint to
    /// hand: the recipient row files the fingerprint as the name for a peer this radio never
    /// discovered, and the helper's fingerprint-shape rule catches exactly that.
    private var statusText: Text? {
        switch manager.sendState {
        case .idle, .sent:
            nil
        case .connecting(let recipientName):
            Text("Connecting to \(PeerNameDisplay.shown(recipientName, fingerprint: nil, in: .fernlet))…")
        case .sending(let recipientName):
            Text("Sending to \(PeerNameDisplay.shown(recipientName, fingerprint: nil, in: .fernlet))…")
        case .failed(let message):
            Text(verbatim: message)
        }
    }
}

/// What the Share screen shows in place of the nearby card when a recipe and the recipes it uses have
/// more steps than a share can carry (release review 2026-11-18, F3): the count, the limit, and what
/// still works. Nothing is sent that the other phone would refuse.
struct RecipeShareStepLimitNotice: View {
    let steps: Int

    var body: some View {
        FernletNotice(text: Text("This recipe and the recipes it uses have \(steps) steps. A share can carry at most \(SharedRecipeLimits.maxSteps), so it can't go to a nearby Fernlet or in Messages. Share it as text, or turn off notes in Settings › Sharing to send it without steps.")) {
            WorldSpriteView(sprite: WorldSprites.pen, scale: 2)
        }
        .accessibilityIdentifier("recipeShare.stepLimit")
    }
}
