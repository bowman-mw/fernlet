// NearbyCheckView.swift
// Fernlet
//
// The Nearby check page (owner's yes, 2026-12-17): in every build, what each nearby radio is doing and
// why, so two people whose phones won't meet can read it out. It shows states, reasons, device facts
// and counts. It never shows a person: no name, key, fingerprint, session id or radio name, and no
// audit event's context (`NearbyCheckRecorder.swift` keeps none).
//
// The page changes nothing the policy reads. Settings covers Home, so the tap radio is always off
// while this page is open; its section therefore reads back the last run with Home or Friends nearby
// in front, and "Right now" is labelled as the state with Settings open.

import SwiftUI
import NearbyInteraction
import FernletDomainModel
import FernletSocial
import FernletUI
import ProximityKit

// MARK: - NearbyCheckCopy

/// The Nearby check page's words for the policy's tokens.
nonisolated enum NearbyCheckCopy {

    /// A radio's name on the page.
    static func name(of radio: ProximityRunPolicy.Radio) -> LocalizedStringResource {
        switch radio {
        case .tapRendezvous: "Rings on Home"
        case .recipeShare: "Recipe and workout shares"
        case .presence: "Presence"
        case .discovery: "Hangout search"
        case .mesh: "Hangout"
        }
    }

    /// What the policy wants of a radio.
    static func state(_ state: ProximityRunState) -> LocalizedStringResource {
        switch state {
        case .run, .foregroundOnly: "On"
        case .hold: "Kept as it is"
        case .stop: "Off"
        }
    }

    /// What this phone holds of a hangout.
    static func hangout(_ session: ProximitySessionPresence) -> LocalizedStringResource {
        switch session {
        case .absent: "No hangout"
        case .meshHeld: "Held, nobody linked"
        case .peerCommitted: "On, somebody linked"
        }
    }

    /// One reason a radio is not running, worded for that radio.
    static func reason(_ reason: ProximityRunPolicy.StopReason, for radio: ProximityRunPolicy.Radio) -> LocalizedStringResource {
        switch reason {
        case .ageRule: "An age rule on this Apple Account stops it."
        // Deliberately plain: this line must not say what kind of session is open.
        case .privateSession: "Nearby is paused on this phone right now."
        case .deleteInProgress: "Delete everything is running."
        case .appNotInFront: "Fernlet isn't in front."
        case .setupInProgress: "Setup hasn't finished."
        case .switchOff: switchOff(for: radio)
        case .lowPowerMode: "Low Power Mode is on."
        case .otherTab: otherTab(for: radio)
        case .tapPageCovered: "Something is over Home or Friends nearby: a sheet, a panel or Settings."
        case .hangoutHeld: "A hangout is still held on this phone with nobody linked. This waits until it ends."
        case .hangoutLinked: "A hangout is on. This waits until it ends."
        case .tapHandOffPending: "A tap is being handed to a hangout."
        case .searchGaveUp: "The search found nobody for five minutes and stopped."
        case .photoReviewWaiting: "Photos from an ended hangout are waiting for your choice."
        }
    }

    private static func switchOff(for radio: ProximityRunPolicy.Radio) -> LocalizedStringResource {
        switch radio {
        case .tapRendezvous: "“Connect by tapping phones” is off in Privacy & Data."
        case .recipeShare: "“Recipe and workout shares” is off in Nearby friends."
        case .presence, .discovery, .mesh: "“Presence” is off in Nearby friends."
        }
    }

    private static func otherTab(for radio: ProximityRunPolicy.Radio) -> LocalizedStringResource {
        switch radio {
        case .tapRendezvous: "The open tab isn't Home or Friends."
        case .recipeShare: "Shares arrive on Home, Food and Move, not on Friends or Private."
        case .presence, .discovery, .mesh: "The search runs on the Friends tab."
        }
    }

    /// A count's name on the page.
    static func name(of kind: NearbyCheckCounts.Kind) -> LocalizedStringResource {
        switch kind {
        case .advertised: "Listeners created, not yet confirmed on the air"
        case .advertisingWithdrawn: "Times iOS took a radio off the air"
        case .phonesSighted: "Other phones heard"
        case .friendsSighted: "Friends' presence heard"
        case .incomingConnections: "Connections in"
        case .linksOpened: "Links opened"
        case .dialsRefused: "Calls out refused"
        case .incomingRefused: "Connections in refused"
        case .searchFailures: "Search failures"
        case .radioErrors: "Radio errors"
        case .rangingFailures: "Distance measuring didn't start"
        }
    }

    /// The policy's radio a counted radio is, for its name on the page.
    static func policyRadio(_ radio: NearbyCheckCounts.Radio) -> ProximityRunPolicy.Radio {
        switch radio {
        case .tapConnect: .tapRendezvous
        case .recipeShare: .recipeShare
        }
    }

    /// A step's name on the page.
    static func name(of step: NearbyCheckCounts.Step) -> LocalizedStringResource {
        switch step {
        case .listenerCreated: "Listener created"
        case .listenerReady: "Listener ready"
        case .registered: "On the air, confirmed by iOS"
        case .listenerWaiting: "Listener waiting on the network"
        case .searchStarted: "Search for phones started"
        case .searchReady: "Search running"
        case .searchWaiting: "Search waiting on the network"
        case .phoneHeard: "Other phones heard"
        case .dialStarted: "Calls out started"
        case .linkOpened: "Links opened"
        case .incomingRefused: "Connections in refused"
        case .dialFailed: "Calls out that failed"
        case .dialTimedOut: "Calls out that timed out"
        case .dialerRefused: "Calls in this phone turned away"
        case .linkDialed: "Links this phone called"
        case .linkAccepted: "Links this phone answered"
        case .tokenReady: "This phone's measuring token ready"
        case .tokenFailed: "This phone's measuring token failed"
        case .tokenSent: "This phone's token sent"
        case .peerTokenReceived: "Other phone's token received"
        case .rangingStarted: "Distance measuring started"
        case .rangingUnsupported: "Links with no Ultra Wideband"
        case .noDistanceYet: "Other phone found, no distance yet"
        case .firstDistance: "Links where a distance was read"
        case .rangingSuspended: "Measuring paused by iOS"
        case .rangingResumed: "Measuring resumed"
        case .peerDropped: "Other phone dropped by iOS"
        case .rangingInvalidated: "Measuring ended by iOS"
        case .endedUnmeasured: "Links ended with no distance read"
        case .endedMeasuredFar: "Links ended, measured but never within reach"
        case .endedAfterClose: "Links ended after being within reach"
        }
    }
}

// MARK: - NearbyCheckView

/// Settings › Nearby friends › Nearby check.
struct NearbyCheckView: View {
    @Bindable var store: FernletStore
    @State private var endHangoutConfirm = false
    @Environment(\.fernletFramedLook) private var look

    private var recorder: NearbyCheckRecorder { store.nearbyCheck }

    var body: some View {
        // Once a second: the counts sit behind a lock, not in observed state.
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // The title is on the plate (`fernletPushedPage`), so the page opens on its line.
                    SettingsMoreText(
                        short: "What Fernlet's nearby radios are doing on this phone.",
                        full: "What Fernlet's nearby radios are doing on this phone, to read out when two phones won't meet.",
                        font: .fernlet(.bodySmall)
                    )
                    .accessibilityIdentifier("screen.settings.nearbyCheck")
                    if heldSession != .absent { hangoutCard(heldSession) }
                    ringsCard
                    nowCard
                    liveCard
                    phoneCard
                    linkStepsCard
                    ForEach(NearbyCheckCounts.Radio.allCases, id: \.self) { radioStepsCard($0) }
                    countsCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 30)
            }
        }
        .scrollContentBackground(.hidden)
        .fernletPageBackground()
        .fernletPushedPage("Nearby check")
        .fernletPrompt("End hangout?", isPresented: $endHangoutConfirm, tone: .ask) {
            FernletPromptButton("End hangout", role: .destructive) { endHangout() }
            FernletPromptButton("Cancel", role: .cancel)
        } message: {
            Text("You will stop sharing with everyone in this hangout.")
        }
    }

    // MARK: Hangout

    /// What the hangout manager holds this second, whether or not Home shows a hangout button for it.
    private var heldSession: ProximitySessionPresence {
        .folding(isInSession: store.meshNetworkManager.isInSession, hasCommittedPeer: store.meshNetworkManager.hasCommittedPeer)
    }

    /// A hangout is held: say so, and offer the app's own way out of it.
    private func hangoutCard(_ session: ProximitySessionPresence) -> some View {
        FernletFramedSection("Hangout on this phone") {
            row("Hangout", value: Text(NearbyCheckCopy.hangout(session)), identifier: "nearbyCheck.hangout")
            Button { endHangoutConfirm = true } label: {
                FernletRowLabel("End hangout", destructive: true)
            }
            .buttonStyle(FernletRowButtonStyle(showsChevron: false))
            .accessibilityIdentifier("nearbyCheck.endHangout")
        }
        .settingsMoreFooter(
            short: "While a hangout is held, Home shows no rings for new people.",
            full: "While a hangout is held, Home shows no rings for new people. Ending it here is the same as End hangout on Home."
        )
    }

    /// The app's leave (`MeshNetworkManager.leaveHangout()`), then the policy re-decides.
    private func endHangout() {
        endHangoutConfirm = false
        Task {
            await store.meshNetworkManager.leaveHangout()
            store.reapplyProximityRunPolicy()
        }
    }

    // MARK: Rings

    /// The tap radio, read back from the last run with Home or Friends nearby in front.
    @ViewBuilder
    private var ringsCard: some View {
        FernletFramedSection("Rings, last time Home was in front") {
            if let sample = recorder.lastOnTapPage {
                let explanation = ProximityRunPolicy.explanation(
                    of: .tapRendezvous, for: sample.input, setupInProgress: sample.setupInProgress)
                row("When", value: Text(verbatim: time(sample.at)), identifier: "nearbyCheck.rings.when")
                row("Fernlet wanted the radio", value: Text(NearbyCheckCopy.state(explanation.state)),
                    detail: reasons(explanation, radio: .tapRendezvous), identifier: "nearbyCheck.rings.wanted")
                row("Radio after that", value: listening(sample.tapListening),
                    detail: explanation.state.isRunning && !sample.tapListening
                        ? Text("Fernlet wanted it on and it did not start. See Radio errors below.") : nil,
                    identifier: "nearbyCheck.rings.radio")
                row("Still listening when you left", value: stillListening, identifier: "nearbyCheck.rings.whenLeft")
            } else {
                row("When", value: Text("Not since Fernlet opened"),
                    detail: Text("Close Settings, wait on Home for a moment, then come back."),
                    identifier: "nearbyCheck.rings.when")
            }
            row("Times the rings showed", value: Text(verbatim: recorder.ringsShown.formatted()),
                identifier: "nearbyCheck.rings.shown")
        }
        .settingsMoreFooter(
            short: "This is what Fernlet decided the last time the rings could run.",
            full: "The rings' radio only runs with Home or Friends nearby in front, so it is always off while Settings is open. This is what Fernlet decided the last time it could run."
        )
    }

    private var stillListening: Text {
        switch recorder.tapListeningWhenLeft {
        case .some(true): Text("Yes")
        case .some(false): Text("No")
        case .none: Text("Not left yet")
        }
    }

    // MARK: Now

    /// Every radio as of the policy's latest run, which Settings being open shapes.
    @ViewBuilder
    private var nowCard: some View {
        if let sample = recorder.latest {
            FernletFramedSection(
                header: Text("Right now, with Settings open · \(time(sample.at))"),
                footer: Text("Tab behind Settings: \(sample.input.selectedTab.title).")
            ) {
                ForEach(ProximityRunPolicy.Radio.allCases, id: \.self) { radio in
                    let explanation = ProximityRunPolicy.explanation(
                        of: radio, for: sample.input, setupInProgress: sample.setupInProgress)
                    row(NearbyCheckCopy.name(of: radio), value: nowValue(radio, explanation, sample),
                        detail: reasons(explanation, radio: radio), identifier: "nearbyCheck.now.\(radio)")
                }
            }
        }
    }

    /// The hangout row says what is held; every other row says what the policy wants.
    private func nowValue(
        _ radio: ProximityRunPolicy.Radio, _ explanation: ProximityRunPolicy.Explanation, _ sample: NearbyCheckRecorder.Sample
    ) -> Text {
        radio == .mesh ? Text(NearbyCheckCopy.hangout(sample.input.session)) : Text(NearbyCheckCopy.state(explanation.state))
    }

    // MARK: Live

    /// The radios' own word this second, beside what the policy wants. The share radios keep running under
    /// Settings when Home, Food or Move is the tab behind it, so two phones on this page can watch each other.
    private var liveCard: some View {
        // One radio for recipes and workouts since 2026-12-17.
        let recipe = store.recipeShareManager
        return FernletFramedSection("The radios themselves, this second") {
            row("Setup still in progress", value: yesNo(store.onboardingInProgress), identifier: "nearbyCheck.live.setup")
            row("Recipe and workout share radio", value: listening(recipe.isListening), identifier: "nearbyCheck.live.recipe")
            row("Phones it lists now", value: Text(verbatim: recipe.nearbyRecipients.count.formatted()),
                identifier: "nearbyCheck.live.recipePhones")
            row("Presence radio", value: listening(store.presenceManager.isListening), identifier: "nearbyCheck.live.presence")
            row("Rings' radio", value: listening(store.tapToConnect.isListening), identifier: "nearbyCheck.live.tap")
            row("Hangout held", value: yesNo(store.meshNetworkManager.isInSession),
                detail: store.meshNetworkManager.isInSession
                    ? Text("Yes with no hangout button on Home means one is held out of sight; End hangout shows at the top of this page.") : nil,
                identifier: "nearbyCheck.live.inSession")
            row("Somebody linked", value: yesNo(store.meshNetworkManager.hasCommittedPeer), identifier: "nearbyCheck.live.linked")
            row("Hangout search running", value: yesNo(store.meshNetworkManager.isSearching), identifier: "nearbyCheck.live.searching")
        }
        .settingsMoreFooter(
            short: "Open this page on both phones: each should list the other within a minute.",
            full: "Workout and recipe shares keep listening under Settings when Home, Food or Move is the tab behind it. Open this page on both phones: each should list the other within a minute. A radio the list above wants on that is not listening here did not start."
        )
    }

    private func yesNo(_ value: Bool) -> Text { value ? Text("Yes") : Text("No") }

    // MARK: Phone

    /// What the device itself says. iOS gives an app no answer for the two permissions, and the page says so.
    private var phoneCard: some View {
        FernletFramedSection("This phone") {
            row("Ultra Wideband", value: NISession.deviceCapabilities.supportsPreciseDistanceMeasurement ? Text("Yes") : Text("No"),
                identifier: "nearbyCheck.phone.uwb")
            row("Low Power Mode", value: ProcessInfo.processInfo.isLowPowerModeEnabled ? Text("On") : Text("Off"),
                identifier: "nearbyCheck.phone.lowPower")
            row("Local Network allowed", value: Text("Can't be read here"), identifier: "nearbyCheck.phone.localNetwork")
            row("Nearby Interaction allowed", value: Text("Can't be read here"), identifier: "nearbyCheck.phone.nearbyInteraction")
        }
        .settingsMoreFooter(
            short: "Check Local Network and Nearby Interaction in the Settings app, under Fernlet.",
            full: "iOS doesn't tell an app whether Local Network or Nearby Interaction is allowed. Check both in the Settings app, under Fernlet. Without Ultra Wideband a phone shows no rings."
        )
    }

    // MARK: Counts

    /// How many of each thing the radios reported, never who.
    private var countsCard: some View {
        let counts = recorder.currentCounts
        return FernletFramedSection(header: Text("Counted since \(time(recorder.countingSince))")) {
            ForEach(NearbyCheckCounts.Kind.allCases, id: \.self) { kind in
                row(NearbyCheckCopy.name(of: kind), value: Text(verbatim: counts.total(kind).formatted()),
                    identifier: "nearbyCheck.count.\(kind)")
            }
            if let event = counts.lastErrorEvent {
                row("Last error", value: Text(verbatim: counts.lastErrorAt.map(time) ?? ""),
                    detail: Text(verbatim: [event, counts.lastErrorText].compactMap { $0 }.joined(separator: "\n")),
                    identifier: "nearbyCheck.lastError")
            } else {
                row("Last error", value: Text("None"), identifier: "nearbyCheck.lastError")
            }
            Button { recorder.clearCounts() } label: {
                FernletRowLabel("Clear counts")
            }
            .buttonStyle(FernletRowButtonStyle(showsChevron: false))
            .accessibilityIdentifier("nearbyCheck.clearCounts")
        }
        .settingsMoreFooter(
            short: "These counts cover the rings', recipe and workout radios together and name nobody.",
            full: "To check two phones: clear the counts on both, close Settings, hold the phones together on Home for a minute, then come back and read both pages out. These counts cover the rings', recipe and workout radios together and name nobody. The lists above count each radio by itself."
        )
    }

    // MARK: Steps

    /// The rings' link, step by step: what has to happen, in order, between two phones hearing each other and
    /// a distance being read.
    private var linkStepsCard: some View {
        let counts = recorder.currentCounts
        return FernletFramedSection("Rings, step by step") {
            ForEach(NearbyCheckCounts.Step.linkSteps, id: \.self) { step in
                row(NearbyCheckCopy.name(of: step), value: Text(verbatim: counts.total(step, for: .tapConnect).formatted()),
                    detail: linkDetail(step, counts), identifier: "nearbyCheck.step.\(step.rawValue)")
            }
            row("Reasons links ended", value: Text(verbatim: (counts.reasons[.linkEnded]?.values.reduce(0, +) ?? 0).formatted()),
                detail: tokens(counts.reasonLines(for: .linkEnded)), identifier: "nearbyCheck.step.endReasons")
        }
        .settingsMoreFooter(
            short: "Read this list down on both phones. The first step that is 0 where the one above it is not is the step that's missing.",
            full: "A link has to pass every step for the rings to show: both phones make a measuring token, send it, receive the other's, start measuring, and read a distance. Read this list down on both phones. The first step that is 0 where the one above it is not is the step that's missing. The phone that calls counts a link before the other has answered, so a call the other phone turns away still counts as opened on the caller."
        )
    }

    /// What goes under a link step: the reasons calls were turned away or the other phone was dropped, or how long the last first distance took.
    private func linkDetail(_ step: NearbyCheckCounts.Step, _ counts: NearbyCheckCounts) -> Text? {
        switch step {
        case .dialerRefused: tokens(counts.reasonLines(for: .dialerRefused))
        case .peerDropped: tokens(counts.reasonLines(for: .peerDropped))
        case .firstDistance: counts.lastFirstDistanceSeconds.map { Text("Seconds from its link opening to the last first reading: \($0). A link with nothing within reach for 30 seconds is dropped and tried again.") }
        default: nil
        }
    }

    /// ProximityKit's own reason tokens with their counts, one to a line: the same in every language.
    private func tokens(_ lines: [String]) -> Text? {
        lines.isEmpty ? nil : Text(verbatim: lines.joined(separator: "\n"))
    }

    /// One radio coming up, step by step, and what it has heard and opened since.
    @ViewBuilder
    private func radioStepsCard(_ radio: NearbyCheckCounts.Radio) -> some View {
        if radio == .recipeShare {
            radioStepsRows(radio)
                .settingsMoreFooter(
                    short: "A wait usually means Wi-Fi is off or Local Network isn't allowed.",
                    full: "A listener that is created but never ready, or never confirmed on the air, can't be found by another phone. A wait usually means Wi-Fi is off or Local Network isn't allowed; the line under it is what iOS said."
                )
        } else {
            radioStepsRows(radio)
        }
    }

    /// ``radioStepsCard(_:)`` without its note, which only the share radio's card carries.
    private func radioStepsRows(_ radio: NearbyCheckCounts.Radio) -> some View {
        let counts = recorder.currentCounts
        return FernletFramedSection(
            header: Text("Coming up · \(AddressedCopy.plain(NearbyCheckCopy.name(of: NearbyCheckCopy.policyRadio(radio))))")
        ) {
            ForEach(NearbyCheckCounts.Step.radioSteps, id: \.self) { step in
                row(NearbyCheckCopy.name(of: step), value: Text(verbatim: counts.total(step, for: radio).formatted()),
                    detail: waitDetail(step, radio, counts), identifier: "nearbyCheck.radio.\(radio.rawValue).\(step.rawValue)")
            }
        }
    }

    /// What iOS last said a waiting listener or search was waiting on.
    private func waitDetail(_ step: NearbyCheckCounts.Step, _ radio: NearbyCheckCounts.Radio, _ counts: NearbyCheckCounts) -> Text? {
        guard step == .listenerWaiting || step == .searchWaiting, counts.total(step, for: radio) > 0 else { return nil }
        return counts.lastWaitText[radio]?[step].map { Text(verbatim: $0) }
    }

    // MARK: Pieces

    /// One read-out row: a name, its value, and the reasons under it. VoiceOver reads the three as one element.
    private func row(_ title: LocalizedStringResource, value: Text, detail: Text? = nil, identifier: String) -> some View {
        FernletRowLabel(title: Text(title), detail: detail, value: value)
            .padding(.vertical, 7)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
    }

    /// A radio's reasons, one to a line, or nothing when it runs.
    private func reasons(_ explanation: ProximityRunPolicy.Explanation, radio: ProximityRunPolicy.Radio) -> Text? {
        guard !explanation.reasons.isEmpty else { return nil }
        // R2: bounded by the policy's reasons (at most fourteen). Each line is localized before it is joined.
        let lines = explanation.reasons.map { AddressedCopy.plain(NearbyCheckCopy.reason($0, for: radio)) }
        return Text(verbatim: lines.joined(separator: "\n"))
    }

    private func listening(_ isListening: Bool) -> Text {
        isListening ? Text("Listening") : Text("Not listening")
    }

    /// A time with its seconds: two people compare these across phones.
    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .standard)
    }
}
