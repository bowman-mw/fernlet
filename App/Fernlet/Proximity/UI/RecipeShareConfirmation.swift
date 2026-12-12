import FernletConnections
import FernletSocial
import FernletUI
import ProximityKit
import SwiftUI

// MARK: - RecipeShareConfirmation

/// What the recipe share sheet says about one finished share: a pure mapping from the manager's
/// frozen `ProximityPairSendOutcome` to localized copy.
///
/// ## Honest by construction
///
/// The strongest thing the sender can truthfully know is that the recipe was **sent**: handed to the
/// transport over the private connection. Nothing comes back from the other device (its Import and
/// Decline send nothing, and it drops some shares without a word), so no sentence here says
/// delivered, received, accepted or saved, none says what the other person can now do except on the
/// condition that it reached them, and the success copy says outright that no notice will follow. Recipe sharing has no queued or held path,
/// so there is no "will be delivered later" either. `RecipeShareConfirmationTests` resolves every
/// sentence and pins both halves of that.
///
/// The failure copy keeps two facts apart that a single "didn't send" would merge:
/// `ProximityPairSendFailure/sendIncomplete` means the other person **may** have it, and every
/// other cause means nothing left this device.
///
/// Every sentence is a `LocalizedStringResource`, so the catalog sync harvests it, the view renders
/// it with `Text(_:)`, and the announcer's app overload speaks it. The switches are exhaustive, so a
/// new `ProximityPairSendFailure` case is a build error here until it has its own sentence.
struct RecipeShareConfirmation: Equatable, Identifiable {

    /// Which of the two panels this is.
    enum Tone: Equatable {
        /// The recipe was handed to the transport.
        case sent
        /// The recipe did not go out, or did not finish going out.
        case notSent
    }

    /// The outcome's publication id, so the view's haptic and transition key on each confirmation.
    let id: UUID

    /// The picker row the share was for; what "Try again" re-sends to.
    let recipientID: UUID

    /// Success or failure.
    let tone: Tone

    /// The panel's heading: who it went to, or which recipe did not go.
    let headline: LocalizedStringResource

    /// One or two plain sentences saying what happened and what the user can expect.
    let detail: LocalizedStringResource

    /// The sentence VoiceOver speaks when the panel appears.
    let announcement: LocalizedStringResource

    /// Whether the panel offers "Try again" — every failure does, a success does not.
    let offersRetry: Bool

    /// The announcement's kind: a success for `sent`, an error otherwise.
    var announcementKind: FernletAnnouncementKind {
        switch tone {
        case .sent: return .success
        case .notSent: return .error
        }
    }

    /// The confirmation for `outcome` on `lane`. Two causes name what is shared, so a workout has its own
    /// sentences for them; every other sentence reads right for both.
    init(_ outcome: ProximityPairSendOutcome, lane: ProximityShareLane = .recipe) {
        switch outcome.result {
        case .sent:
            self = Self.sent(outcome)
        case .notSent(let failure):
            self = Self.notSent(outcome, failure: failure, lane: lane)
        }
    }

    /// The memberwise form the two builders below share.
    private init(
        outcome: ProximityPairSendOutcome,
        tone: Tone,
        headline: LocalizedStringResource,
        detail: LocalizedStringResource,
        announcement: LocalizedStringResource
    ) {
        self.id = outcome.id
        self.recipientID = outcome.recipientID
        self.tone = tone
        self.headline = headline
        self.detail = detail
        self.announcement = announcement
        self.offersRetry = tone == .notSent
    }

    /// The success panel. Says "sent" and nothing stronger (see the type's discussion).
    ///
    /// The one sentence about the other person is CONDITIONAL on purpose. Their phone can drop a
    /// share without a word back (a different app version, eight shares already waiting for review,
    /// a second share inside its per-sender rate limit), so "they can look it over" would be a
    /// delivery claim in everything but the word.
    private static func sent(_ outcome: ProximityPairSendOutcome) -> RecipeShareConfirmation {
        let name = shownName(outcome)
        let title = outcome.subject
        return RecipeShareConfirmation(
            outcome: outcome,
            tone: .sent,
            headline: LocalizedStringResource(
                "Sent to \(name)",
                comment: "Recipe share confirmation heading. %@ is the name of the nearby person the recipe was sent to."),
            detail: LocalizedStringResource(
                "Fernlet sent “\(title)” to \(name) over your private connection. If it reaches them, they can choose whether to save it. You won't get a notice either way.",
                comment: "Recipe share confirmation. The first %@ is the recipe's name, the second is the person's name. The app only knows the recipe left this phone, not that it arrived: keep the sentence about the other person conditional, and never say it was received or saved."),
            announcement: LocalizedStringResource(
                "Sent “\(title)” to \(name).",
                comment: "Spoken by VoiceOver when a recipe share finishes. The first %@ is the recipe's name, the second is the person's name.")
        )
    }

    /// A failure panel: a heading naming the recipe and one sentence for the cause.
    private static func notSent(
        _ outcome: ProximityPairSendOutcome,
        failure: ProximityPairSendFailure,
        lane: ProximityShareLane
    ) -> RecipeShareConfirmation {
        let name = shownName(outcome)
        let title = outcome.subject
        guard !failure.mayHaveReachedRecipient else {
            return RecipeShareConfirmation(
                outcome: outcome,
                tone: .notSent,
                headline: LocalizedStringResource(
                    "Sending didn't finish",
                    comment: "Recipe share heading when the connection dropped partway through sending, so the other person may or may not have the recipe."),
                detail: detail(for: failure, outcome: outcome, lane: lane),
                announcement: LocalizedStringResource(
                    "Sending “\(title)” to \(name) didn't finish.",
                    comment: "Spoken by VoiceOver when a recipe share was cut off partway. The first %@ is the recipe's name, the second is the person's name.")
            )
        }
        return RecipeShareConfirmation(
            outcome: outcome,
            tone: .notSent,
            headline: LocalizedStringResource(
                "“\(title)” wasn't sent",
                comment: "Recipe share heading when nothing was sent. %@ is the recipe's name."),
            detail: detail(for: failure, outcome: outcome, lane: lane),
            announcement: LocalizedStringResource(
                "“\(title)” wasn't sent to \(name).",
                comment: "Spoken by VoiceOver when a recipe share did not go out. The first %@ is the recipe's name, the second is the person's name.")
        )
    }

    /// The one sentence that says why, per cause. Exhaustive on purpose.
    private static func detail(
        for failure: ProximityPairSendFailure,
        outcome: ProximityPairSendOutcome,
        lane: ProximityShareLane
    ) -> LocalizedStringResource {
        let name = shownName(outcome)
        switch failure {
        case .pairedWithAnother:
            return lane == .workout ? workoutPairedWithAnotherDetail(outcome) : pairedWithAnotherDetail(outcome)
        case .connectingToAnother:
            guard lane == .recipe else {
                return LocalizedStringResource(
                    "Fernlet was still connecting to another Fernlet. Sharing links two Fernlets at a time, so nothing went to \(name).",
                    comment: "Why a workout share did not go out: another connection attempt was already in progress. %@ is the person's name.")
            }
            return LocalizedStringResource(
                "Fernlet was still connecting to another Fernlet. Recipe sharing links two Fernlets at a time, so nothing went to \(name).",
                comment: "Why a recipe share did not go out: another connection attempt was already in progress. %@ is the person's name.")
        case .recipientUnavailable:
            return LocalizedStringResource(
                "\(name) isn't nearby anymore, so nothing was sent.",
                comment: "Why a recipe share did not go out: the other phone disappeared from the nearby list. %@ is the person's name.")
        case .noAnswer:
            return LocalizedStringResource(
                "\(name) didn't answer. Their Fernlet may be closed, locked, or busy sharing with someone else. Nothing was sent.",
                comment: "Why a recipe share did not go out: the other phone never answered. %@ is the person's name.")
        case .couldNotConnect:
            return LocalizedStringResource(
                "Fernlet couldn't set up a secure connection with \(name), so nothing was sent.",
                comment: "Why a recipe share did not go out: the secure connection could not be completed. %@ is the person's name.")
        case .interrupted:
            return LocalizedStringResource(
                "The share stopped before anything went out, so nothing was sent to \(name).",
                comment: "Why a recipe share did not go out: sharing was stopped (for example the app was locked or left) before sending began. %@ is the person's name.")
        case .sendIncomplete:
            return LocalizedStringResource(
                "The connection to \(name) dropped while sending, so they may not have it. You can try again.",
                comment: "Why a recipe share may not have arrived: the connection dropped partway through sending. %@ is the person's name.")
        }
    }

    /// The recipient as the panel names them: their chosen name, or "Someone nearby".
    ///
    /// The outcome carries the manager's name slot, which files the fingerprint as the name for a
    /// peer this radio never discovered. `PeerNameDisplay` is the one rule that keeps an identifier
    /// off this path (owner decision 2026-09-29), so every sentence below reads the name through it.
    private static func shownName(_ outcome: ProximityPairSendOutcome) -> String {
        PeerNameDisplay.shown(outcome.recipientName, fingerprint: nil, in: .fernlet)
    }

    /// The cap refusal's sentence for a workout.
    private static func workoutPairedWithAnotherDetail(_ outcome: ProximityPairSendOutcome) -> LocalizedStringResource {
        let name = shownName(outcome)
        guard let other = outcome.otherPeerName.flatMap({ PeerNameDisplay.personName($0, fingerprint: nil, in: .fernlet) }) else {
            return LocalizedStringResource(
                "Fernlet is still connected to another Fernlet. Sharing links two Fernlets at a time, so nothing went to \(name).",
                comment: "Why a workout share did not go out: this phone is already connected to someone else. %@ is the name of the person the user tried to share with.")
        }
        return LocalizedStringResource(
            "Fernlet is still connected to \(other). Sharing links two Fernlets at a time, so nothing went to \(name).",
            comment: "Why a workout share did not go out: this phone is already connected to someone else. The first %@ is who it is connected to, the second is who the user tried to share with.")
    }

    /// The cap refusal's sentence for a recipe, naming the Fernlet that holds the link when it is known.
    private static func pairedWithAnotherDetail(_ outcome: ProximityPairSendOutcome) -> LocalizedStringResource {
        let name = shownName(outcome)
        guard let other = outcome.otherPeerName.flatMap({ PeerNameDisplay.personName($0, fingerprint: nil, in: .fernlet) }) else {
            return LocalizedStringResource(
                "Fernlet is still connected to another Fernlet. Recipe sharing links two Fernlets at a time, so nothing went to \(name).",
                comment: "Why a recipe share did not go out: this phone is already connected to someone else. %@ is the name of the person the user tried to share with.")
        }
        return LocalizedStringResource(
            "Fernlet is still connected to \(other). Recipe sharing links two Fernlets at a time, so nothing went to \(name).",
            comment: "Why a recipe share did not go out: this phone is already connected to someone else. The first %@ is who it is connected to, the second is who the user tried to share with.")
    }
}

// MARK: - RecipeShareOutcomeLatch

/// Which share outcome the sheet is waiting for, and the confirmation it latched: the rule that
/// decides whether a published `ProximityPairSendOutcome` becomes a panel at all.
///
/// The manager publishes an outcome for EVERY share that ends, including the `interrupted` a sheet's
/// own teardown causes when it stops the radio on the way out. So the sheet must never derive its
/// confirmation from the manager's state directly. It latches an outcome only when it began that
/// share (``beganShare(to:)``, keyed by the tapped row), only once, and only for the row it began it
/// for. A cancelled share (Done, or a swipe down) resets the latch before the radio stops, so its
/// outcome is ignored and nothing pops up for it.
///
/// Pure value, no view, no clock, so every rule is a unit-test cell.
struct RecipeShareOutcomeLatch: Equatable {

    /// What the sheet shares, which the confirmation's words follow.
    var lane: ProximityShareLane = .recipe

    /// The row a share was begun for and whose outcome has not arrived yet.
    private(set) var awaitingRecipientID: UUID?

    /// The confirmation on screen, if any.
    private(set) var confirmation: RecipeShareConfirmation?

    /// The user tapped a row: wait for that share's outcome, clearing any panel.
    mutating func beganShare(to recipientID: UUID) {
        awaitingRecipientID = recipientID
        confirmation = nil
    }

    /// Latches `outcome` if it is the one being waited for, returning the new confirmation; nil
    /// (and no change) for an outcome nobody began here, for a different row, or after one latched.
    mutating func receive(_ outcome: ProximityPairSendOutcome) -> RecipeShareConfirmation? {
        guard confirmation == nil,
              let awaited = awaitingRecipientID,
              awaited == outcome.recipientID else { return nil }
        let made = RecipeShareConfirmation(outcome, lane: lane)
        awaitingRecipientID = nil
        confirmation = made
        return made
    }

    /// "Try again": clears a failure panel and returns the row to re-send to. Nil, with no change,
    /// when there is no panel or it offers no retry.
    mutating func retry() -> UUID? {
        guard let shown = confirmation, shown.offersRetry else { return nil }
        confirmation = nil
        awaitingRecipientID = nil
        return shown.recipientID
    }

    /// Forgets everything: the sheet appeared, or is going away.
    mutating func reset() {
        awaitingRecipientID = nil
        confirmation = nil
    }
}

// MARK: - RecipeShareRadioHandBack

/// The share sheet's post-send hand back of the recipe radio: when it runs, and what it does then.
///
/// ## The drain rule
///
/// A text recipe's frame is handed to QUIC when the send returns, which is not the other phone
/// reading it, and stopping the radio tears the tunnel down with anything still undrained. So after
/// a successful send the radio is kept for ``delay``, measured from the send, **whatever the sheet
/// does meanwhile**. The confirmation panel's Done appears at exactly that moment, and a Done or a
/// swipe-down inside the window closes the sheet but leaves the hand back pending
/// (``RecipeShareRadioCustody``); the hand back then runs on its own clock and does not read the
/// sheet, which may be gone.
///
/// ## What it does when the delay has passed
///
/// ``step(currentOutcomeID:)``: nothing if the manager has moved on to a newer share (or a delete-all
/// cleared it), since that share's own sheet owns the radio now; otherwise hand the radio back —
/// stop it and re-run the store's run policy, which restarts passive listening exactly when its
/// verdict wants it (the go-dark-after-share fix). Whether listening is wanted is the policy's call
/// alone: the sheet's own lock gate left the listener off for every passcode user (state map
/// `recipe-share-sheet#0`, 2026-12-01).
///
/// Pure value, no clock, no radio, so every rule is a unit-test cell.
struct RecipeShareRadioHandBack: Equatable {

    /// How long the radio is kept after a successful send before it goes back to passive listening:
    /// the post-send pairing lifetime the old auto-dismiss gave. Not shorter, for the drain rule.
    static let delay: Duration = .milliseconds(1_400)

    /// What the hand back does once ``delay`` has passed.
    enum Step: Equatable {
        /// A newer share has begun (or a delete-all cleared the outcome): its owner has the radio.
        case leaveAlone
        /// Stand the radio down and hand it back to the store's run policy, which decides whether
        /// passive listening comes back.
        case handBack
    }

    /// The outcome of the successful send this hand back follows.
    let outcomeID: UUID

    /// The step for the manager's current outcome.
    ///
    /// - Parameter currentOutcomeID: `ProximityRecipeShareManager.lastShareOutcome?.id` now.
    /// - Returns: ``Step/handBack`` for this hand back's own share, else ``Step/leaveAlone``.
    func step(currentOutcomeID: UUID?) -> Step {
        currentOutcomeID == outcomeID ? .handBack : .leaveAlone
    }
}

// MARK: - RecipeShareRadioCustody

/// Who gives the recipe radio back when the share sheet is done with it: the sheet itself, or the
/// post-send ``RecipeShareRadioHandBack``.
///
/// The sheet starts the radio on appear and, while it holds custody, stops it (and hands it back to
/// the run policy, which restarts passive listening when its verdict wants it) on disappear. A successful send moves custody to a hand back, once, and from then on
/// the sheet's disappearance leaves the radio alone: that is what keeps a Done tapped the moment
/// the confirmation appears from cutting an undrained frame.
enum RecipeShareRadioCustody: Equatable {
    /// The sheet: its disappearance stops the radio and hands it back to the run policy.
    case sheet
    /// The hand back after a successful send; the sheet's disappearance does not touch the radio.
    case handBack(RecipeShareRadioHandBack)

    /// Whether the sheet's disappearance stops the radio.
    var sheetStopsRadioOnDisappear: Bool { self == .sheet }

    /// A send succeeded: moves custody to a hand back for `outcomeID` and returns it to be run, or
    /// nil (and no change) when a hand back already has the radio.
    mutating func handOff(afterSendOf outcomeID: UUID) -> RecipeShareRadioHandBack? {
        guard self == .sheet else { return nil }
        let handBack = RecipeShareRadioHandBack(outcomeID: outcomeID)
        self = .handBack(handBack)
        return handBack
    }
}

// MARK: - RecipeShareConfirmationPanel

/// The panel the share sheet cross-fades to when a share ends: a decorative glyph, the heading,
/// what happened, and the actions (Done; "Try again" first on a failure).
///
/// Everything wraps and scrolls, so the panel reads at every Dynamic Type size up to AX5; the pills
/// are `ActionPillButtonStyle`'s 44pt-tall targets. The glyph is hidden from VoiceOver (the heading
/// already says it) and the heading carries the header trait. The container keeps its children
/// (`.contain` BEFORE the identifier, since a container identifier otherwise overrides theirs).
struct RecipeShareConfirmationPanel: View {
    let confirmation: RecipeShareConfirmation
    let onDone: () -> Void
    let onRetry: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                FernletCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Image(systemName: confirmation.tone == .sent
                              ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.largeTitle.weight(.semibold))
                            .foregroundStyle(confirmation.tone == .sent ? Color.moss : Color.terracottaInk)
                            .accessibilityHidden(true)
                        Text(confirmation.headline)
                            .font(.fernlet(.header))
                            .foregroundStyle(Color.bark)
                            .fernletWrappingText()
                            .accessibilityAddTraits(.isHeader)
                        Text(confirmation.detail)
                            .font(.fernlet(.body))
                            .foregroundStyle(Color.bark)
                            .fernletWrappingText()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                actions
            }
            .padding(20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recipeShare.outcome")
    }

    /// Done alone after a success; "Try again" then Done after a failure. Full width and stacked,
    /// so each label wraps rather than truncating at large text sizes.
    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            if confirmation.offersRetry {
                Button(action: onRetry) {
                    Text("Try again").frame(maxWidth: .infinity)
                }
                .buttonStyle(ActionPillButtonStyle(.primary))
                .accessibilityIdentifier("recipeShare.outcome.retry")
            }
            Button(action: onDone) {
                Text("Done").frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(confirmation.offersRetry ? .secondary : .primary))
            .accessibilityIdentifier("recipeShare.outcome.done")
        }
    }
}
