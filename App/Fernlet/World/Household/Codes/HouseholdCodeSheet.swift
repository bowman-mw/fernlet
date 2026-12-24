// HouseholdCodeSheet.swift
// Fernlet
//
// The code screens on both devices (household spec section 15, approved 2026-12-03: `c1a` `c1b` `c2q` `c2a` `c2b`
// `c3` `c4a` `c4b` `c5` and the prompts `f_*`). One sheet runs one ceremony (`HouseholdCodeCeremony`): its screen
// changes by itself as each device reads what it needs. One sentence a screen names which device to point where.
// The screen stays awake, the brightness is up while a code shows, the sheet is hidden from screen capture, and it
// closes when Fernlet leaves the front. Nothing here is shown in a decoy: the ceremony ends itself there.
//
// It takes values and closures only; the presenter (step 2c's integration) makes the ceremony with the session,
// the account and the identity, and presents this sheet.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import Foundation
import SwiftUI

/// The words of the screen a ceremony is on, filled in with what each device is.
@MainActor
struct HouseholdCodeWords {
    /// The ceremony.
    let ceremony: HouseholdCodeCeremony

    /// This device's word ("iPad" in "Add this iPad").
    var this: String { HouseholdCodeCopy.this(ceremony.thisKind) }
    /// The other device's word ("iPhone" in "Show this code to your iPhone").
    var other: String { HouseholdCodeCopy.other(ceremony.side.isNewDevice ? ceremony.hostKind : ceremony.newDeviceKind) }
    /// The household's name, or "Household" when there is none to show.
    var household: String {
        let name = ceremony.householdName
        return name.isEmpty ? AddressedCopy.plain(HouseholdCopy.title) : name
    }

    /// The sheet's title.
    var title: LocalizedStringResource {
        ceremony.side.isNewDevice ? HouseholdCodeCopy.addThis(this) : HouseholdCodeCopy.addAnother
    }

    /// The one sentence naming which device to point where.
    var turn: LocalizedStringResource? {
        switch ceremony.screen {
        case .starting where ceremony.side.isNewDevice, .showsOffer, .showsConsent: HouseholdCodeCopy.showToYour(other)
        case .starting, .readsOffer, .readsKeys: HouseholdCodeCopy.point(this, at: other)
        case .showsRequest, .checksOwner: HouseholdCodeCopy.nowShow(other)
        case .showsKeys: HouseholdCodeCopy.holdUp(other)
        case .asksJoin, .joined, .asksAdd, .closed: nil
        }
    }

    /// The line under the code or the camera.
    var note: LocalizedStringResource? {
        switch ceremony.screen {
        case .starting where ceremony.side.isNewDevice, .showsOffer: HouseholdCodeCopy.onYourOther(other)
        case .starting, .readsOffer: HouseholdCodeCopy.bothInFront
        case .showsConsent: HouseholdCodeCopy.faceIDNext(other)
        case .readsKeys: ceremony.progress.map { HouseholdCodeCopy.piecesHoldStill($0.received, of: $0.count) }
        case .showsRequest, .checksOwner: HouseholdCodeCopy.keepInView(other)
        case .showsKeys: HouseholdCodeCopy.codeMoves(other)
        case .asksJoin, .joined, .asksAdd, .closed: nil
        }
    }

    /// What VoiceOver says when the screen changes: the step and its sentence, or a question's title.
    var spoken: String? {
        switch ceremony.screen {
        case .asksAdd:
            return AddressedCopy.plain(HouseholdCodeCopy.addAsYours(HouseholdCodeCopy.this(ceremony.newDeviceKind)))
        case .asksJoin:
            return AddressedCopy.plain(HouseholdCodeCopy.joinOnThis(AddressedCopy.argument(household), this))
        case .joined:
            return AddressedCopy.plain(HouseholdCodeCopy.thisIsIn(this))
        case .starting, .checksOwner, .closed:
            return nil
        case .showsOffer, .showsConsent, .readsKeys, .readsOffer, .showsRequest, .showsKeys:
            guard let turn else { return nil }
            return AddressedCopy.plain(HouseholdCodeCopy.step(ceremony.screen.stone)) + ". " + AddressedCopy.plain(turn)
        }
    }
}

/// The code ceremony's sheet, on either device.
struct HouseholdCodeSheet: View {
    /// The run of the codes on this device.
    let ceremony: HouseholdCodeCeremony
    /// The companion's look, for the stepping stones and the questions.
    var look = WorldCompanionLook(appearance: .standard, state: .thriving, asleep: false)
    /// The codes ended: the presenter takes the sheet away.
    let onClose: () -> Void
    /// "Open Maple Street" on the last screen.
    var onOpenHousehold: () -> Void = {}
    /// "Your devices" on `f_three`.
    var onOpenDevices: () -> Void = {}

    var body: some View {
        ZStack {
            if ceremony.cameraRuns, !ceremony.cameraIsShown {
                camera(isShown: false)
            }
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(WorldPalette.paper)
        }
        .fernletSheet()
        .modifier(HouseholdCodeSheetRules(ceremony: ceremony, onClose: onClose))
        .modifier(HouseholdCodeFaultPrompt(ceremony: ceremony, onOpenDevices: onOpenDevices))
        .accessibilityIdentifier("household.code.sheet")
    }

    /// The screen the ceremony is on.
    @ViewBuilder private var screen: some View {
        switch ceremony.screen {
        case .asksAdd:
            HouseholdAddQuestion(ceremony: ceremony)
        case .asksJoin:
            HouseholdJoinQuestion(ceremony: ceremony, look: look)
        case .joined:
            HouseholdCodeDone(ceremony: ceremony, look: look, onOpen: openHousehold)
        case .starting, .showsOffer, .showsConsent, .readsKeys, .readsOffer, .showsRequest, .checksOwner, .showsKeys, .closed:
            HouseholdCodeStepScreen(ceremony: ceremony, look: look) {
                camera(isShown: true)
            }
        }
    }

    /// The camera, through its window or behind the code shown. It reads only while the ceremony waits for a code.
    private func camera(isShown: Bool) -> some View {
        HouseholdCodeCameraView(
            isShown: isShown,
            onPayload: { payload in Task { await ceremony.scanned(payload) } },
            onInView: { inView in ceremony.noteCodeInView(inView) },
            onUnavailable: { Task { await ceremony.cameraWentAway() } })
    }

    /// "Open Maple Street": the household page, and the codes end.
    private func openHousehold() {
        ceremony.close()
        onOpenHousehold()
    }
}

/// A step's screen: Cancel and the title, the stepping stones, the sentence, the code or the camera, the meter, the
/// line, and on the last step the button the person taps once the new device is in.
struct HouseholdCodeStepScreen<Camera: View>: View {
    /// The ceremony.
    let ceremony: HouseholdCodeCeremony
    /// The companion's look.
    let look: WorldCompanionLook
    /// The camera's window.
    @ViewBuilder let camera: () -> Camera

    var body: some View {
        let words = HouseholdCodeWords(ceremony: ceremony)
        VStack(spacing: 0) {
            SheetHeader(title: Text(words.title), onCancel: { ceremony.close() })
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HouseholdStepStones(step: ceremony.screen.stone, hostKind: ceremony.hostKind,
                                        newKind: ceremony.newDeviceKind, look: look)
                    if let turn = words.turn {
                        HouseholdCodeTurnLine(words: turn, kind: ceremony.thisKind)
                    }
                    middle
                    if let note = words.note {
                        HouseholdCodeNote(words: note)
                    }
                    if ceremony.screen == .showsKeys {
                        Button { ceremony.close() } label: {
                            Text(HouseholdCodeCopy.saysDone(words.other)).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ActionPillButtonStyle(.primary))
                        .accessibilityIdentifier("household.code.done")
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// The code shown, or the camera reading one (and the meter while a moving code comes in).
    @ViewBuilder private var middle: some View {
        if showsCamera {
            if ceremony.cameraRuns {
                camera()
            } else {
                HouseholdCodeCameraStandIn()
            }
            if let progress = ceremony.progress {
                HouseholdCodeMeter(progress: progress)
            }
        } else {
            HouseholdMovingCodeView(payloads: ceremony.shown?.payloads ?? [])
        }
    }

    /// Whether this screen looks through the camera: reading, or about to read, on the device that is in.
    private var showsCamera: Bool {
        ceremony.cameraIsShown || (ceremony.screen == .starting && !ceremony.side.isNewDevice)
    }
}

/// What every code sheet keeps to: it begins the ceremony and ticks its clock, stays awake, is bright while a code
/// shows, is hidden from screen capture, closes when Fernlet leaves the front, says each step to VoiceOver, and
/// marks each code read with today's feedback.
private struct HouseholdCodeSheetRules: ViewModifier {
    let ceremony: HouseholdCodeCeremony
    let onClose: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        felt(spoken(running(content)))
    }

    /// Begins and ticks, stays awake and bright, hidden from capture, closed when Fernlet leaves the front.
    private func running(_ content: Content) -> some View {
        content
            .interactiveDismissDisabled()
            .keepsScreenAwake(ceremony.screen != .closed)
            .brightensScreen(ceremony.shown != nil)
            .captureProtected(surface: "householdCode")
            .task { await ceremony.start() }
            .task { await tickEverySecond() }
            .onChange(of: scenePhase) { _, phase in
                // `.background`, not `.inactive`: Face ID, the camera question and Control Center are inactive.
                if phase == .background { ceremony.close() }
            }
    }

    /// Each step said to VoiceOver as it comes, and the sentences beside the steps.
    private func spoken(_ view: some View) -> some View {
        view
            .onChange(of: ceremony.screen) { _, screen in screenChanged(to: screen) }
            .onChange(of: ceremony.spokenNow) { _, said in say(said) }
    }

    /// A new screen: said to VoiceOver, or, once the codes are over, the sheet goes.
    private func screenChanged(to screen: HouseholdCodeScreen) {
        guard screen != .closed else { return onClose() }
        guard let line = HouseholdCodeWords(ceremony: ceremony).spoken else { return }
        FernletAnnouncer.system.announce(.status, resolved: line)
    }

    /// A sentence beside the steps, said to VoiceOver.
    private func say(_ said: HouseholdCodeSpoken?) {
        guard let said else { return }
        let line: String = AddressedCopy.plain(said.words)
        FernletAnnouncer.system.announce(.status, resolved: line)
    }

    /// Today's cues: a code caught, the new device in, a prompt that the codes didn't work.
    private func felt(_ view: some View) -> some View {
        view
            .fernletFeedback(.captured, trigger: ceremony.codesRead) { (old: Int, new: Int) in new > old }
            .fernletFeedback(.done, trigger: ceremony.screen) { (_: HouseholdCodeScreen, screen: HouseholdCodeScreen) in
                screen == .joined
            }
            .fernletFeedback(.failed, trigger: ceremony.fault) { (_: HouseholdCodeFault?, fault: HouseholdCodeFault?) in
                fault != nil
            }
    }

    /// The ceremony's clock: once a second while the sheet is up.
    private func tickEverySecond() async {
        // R2: bounded by an hour of seconds; a code lives five minutes.
        for _ in 0 ..< 3_600 {
            do {
                try await Task.sleep(for: .seconds(1))
            } catch {
                return
            }
            ceremony.tick()
        }
    }
}
