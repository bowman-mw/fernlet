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
        case .workoutShare: "Workout shares"
        case .recipeShare: "Recipe shares"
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
        case .hangoutHeld: "A hangout is still held on this phone with nobody linked. The rings wait until it ends."
        case .hangoutLinked: "A hangout is on. The rings wait until it ends."
        case .tapHandOffPending: "A tap is being handed to a hangout."
        case .searchGaveUp: "The search found nobody for five minutes and stopped."
        case .photoReviewWaiting: "Photos from an ended hangout are waiting for your choice."
        }
    }

    private static func switchOff(for radio: ProximityRunPolicy.Radio) -> LocalizedStringResource {
        switch radio {
        case .tapRendezvous: "“Connect by tapping phones” is off in Privacy & Data."
        case .workoutShare, .recipeShare: "“Recipe and workout shares” is off in Nearby friends."
        case .presence, .discovery, .mesh: "“Presence” is off in Nearby friends."
        }
    }

    private static func otherTab(for radio: ProximityRunPolicy.Radio) -> LocalizedStringResource {
        switch radio {
        case .tapRendezvous: "The open tab isn't Home or Friends."
        case .workoutShare, .recipeShare: "Shares arrive on Home, Food and Move, not on Friends or Private."
        case .presence, .discovery, .mesh: "The search runs on the Friends tab."
        }
    }

    /// A count's name on the page.
    static func name(of kind: NearbyCheckCounts.Kind) -> LocalizedStringResource {
        switch kind {
        case .advertised: "Times a radio went on the air"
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
                    ScreenHeader(
                        title: "Nearby check",
                        subtitle: "What Fernlet's nearby radios are doing on this phone, to read out when two phones won't meet.",
                        identifier: "screen.settings.nearbyCheck"
                    )
                    if heldSession != .absent { hangoutCard(heldSession) }
                    ringsCard
                    nowCard
                    liveCard
                    phoneCard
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
        FernletFramedSection(
            "Hangout on this phone",
            footer: "While a hangout is held, Home shows no rings for new people. Ending it here is the same as End hangout on Home."
        ) {
            row("Hangout", value: Text(NearbyCheckCopy.hangout(session)), identifier: "nearbyCheck.hangout")
            Button { endHangoutConfirm = true } label: {
                FernletRowLabel("End hangout", destructive: true)
            }
            .buttonStyle(FernletRowButtonStyle(showsChevron: false))
            .accessibilityIdentifier("nearbyCheck.endHangout")
        }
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
        FernletFramedSection(
            "Rings, last time Home was in front",
            footer: "The rings' radio only runs with Home or Friends nearby in front, so it is always off while Settings is open. This is what Fernlet decided the last time it could run."
        ) {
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
        let workout = store.workoutShareManager
        let recipe = store.recipeShareManager
        return FernletFramedSection(
            "The radios themselves, this second",
            footer: "Workout and recipe shares keep listening under Settings when Home, Food or Move is the tab behind it. Open this page on both phones: each should list the other within a minute. A radio the list above wants on that is not listening here did not start."
        ) {
            row("Setup still in progress", value: yesNo(store.onboardingInProgress), identifier: "nearbyCheck.live.setup")
            row("Workout share radio", value: listening(workout.isListening), identifier: "nearbyCheck.live.workout")
            row("Phones it lists now", value: Text(verbatim: workout.nearbyRecipients.count.formatted()),
                identifier: "nearbyCheck.live.workoutPhones")
            row("Recipe share radio", value: listening(recipe.isListening), identifier: "nearbyCheck.live.recipe")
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
    }

    private func yesNo(_ value: Bool) -> Text { value ? Text("Yes") : Text("No") }

    // MARK: Phone

    /// What the device itself says. iOS gives an app no answer for the two permissions, and the page says so.
    private var phoneCard: some View {
        FernletFramedSection(
            "This phone",
            footer: "iOS doesn't tell an app whether Local Network or Nearby Interaction is allowed. Check both in the Settings app, under Fernlet. Without Ultra Wideband a phone shows no rings."
        ) {
            row("Ultra Wideband", value: NISession.deviceCapabilities.supportsPreciseDistanceMeasurement ? Text("Yes") : Text("No"),
                identifier: "nearbyCheck.phone.uwb")
            row("Low Power Mode", value: ProcessInfo.processInfo.isLowPowerModeEnabled ? Text("On") : Text("Off"),
                identifier: "nearbyCheck.phone.lowPower")
            row("Local Network allowed", value: Text("Can't be read here"), identifier: "nearbyCheck.phone.localNetwork")
            row("Nearby Interaction allowed", value: Text("Can't be read here"), identifier: "nearbyCheck.phone.nearbyInteraction")
        }
    }

    // MARK: Counts

    /// How many of each thing the radios reported, never who.
    private var countsCard: some View {
        let counts = recorder.currentCounts
        return FernletFramedSection(
            header: Text("Counted since \(time(recorder.countingSince))"),
            footer: Text("To check two phones: clear the counts on both, close Settings, hold the phones together on Home for a minute, then come back and read both pages out. Counts cover the rings', recipe and workout radios together and name nobody. Fernlet is told when a search for phones fails, not when one starts, and not when it calls another phone.")
        ) {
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
