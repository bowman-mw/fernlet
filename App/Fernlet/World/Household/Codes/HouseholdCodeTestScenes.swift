// HouseholdCodeTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the code screens, so every approved state can be drawn on a simulator with no second
// device and no camera (household spec section 15). A scene is a ceremony staged at one screen with the drawings'
// samples (an iPhone adding an iPad to Maple Street, as Mike); nothing behind it reads, signs or keeps anything,
// and the camera never runs (a staged ceremony never found it ready, so its window is the stand-in).
//
// `FERNLET_UI_TEST_HOUSEHOLD=<scene>` names a scene, as the household's other scenes (`HouseholdTestScenes`); these
// names are the drawings' ids and none is one of theirs: `c1a`, `c1b`, `c2q`, `c2a`, `c2b`, `c3`, `c4a`, `c4b`,
// `c5`, and the prompts `f_acct`, `f_ic`, `f_pass`, `f_cam`, `f_scan`, `f_old`, `f_mix`, `f_three`, `f_wait`,
// `f_other`, `f_many`. The presenter shows ``HouseholdCodeSheet`` over ``ceremony(named:)``.
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletHousehold
import FernletLock
import Foundation

/// The code screens' DEBUG test scenes.
nonisolated enum HouseholdCodeTestScenes {
    /// The scene asked for at launch, if it is one of these (`UITestSupport.householdScene`).
    @MainActor static var requested: String? {
        guard let name = UITestSupport.householdScene, names.contains(name) else { return nil }
        return name
    }

    /// Every scene's name.
    static let names = ["c1a", "c1b", "c2q", "c2a", "c2b", "c3", "c4a", "c4b", "c5",
                        "f_acct", "f_ic", "f_pass", "f_cam", "f_scan", "f_old", "f_mix", "f_three", "f_wait", "f_other", "f_many"]

    /// The ceremony staged for `name`, or `nil` for a name no scene has.
    @MainActor
    static func ceremony(named name: String) -> HouseholdCodeCeremony? {
        if let screen = newDeviceScreens[name] {
            return staged(newDevice: true, screen)
        }
        if let screen = hostScreens[name] {
            return staged(newDevice: false, screen)
        }
        guard let fault = faults[name] else { return nil }
        let ceremony = staged(newDevice: fault.onNewDevice, fault.screen)
        ceremony.stage(fault.screen, fault: fault.fault, payloads: ceremony.shown?.payloads, otherKind: ceremony.otherKind,
                       question: ceremony.question)
        return ceremony
    }

    /// The new device's screens (an iPad).
    private static let newDeviceScreens: [String: HouseholdCodeScreen] = [
        "c1a": .showsOffer, "c2b": .asksJoin, "c3": .showsConsent, "c4b": .readsKeys, "c5": .joined
    ]

    /// The screens of the device that is in (an iPhone).
    private static let hostScreens: [String: HouseholdCodeScreen] = [
        "c1b": .readsOffer, "c2q": .asksAdd, "c2a": .showsRequest, "c4a": .showsKeys
    ]

    /// Each prompt, the device it shows on and the screen under it.
    private static let faults: [String: (fault: HouseholdCodeFault, onNewDevice: Bool, screen: HouseholdCodeScreen)] = [
        "f_acct": (.twoAccounts, false, .readsOffer),
        "f_ic": (.noICloud, true, .showsOffer),
        "f_pass": (.noPasscode, false, .checksOwner),
        "f_cam": (.noCamera, false, .readsOffer),
        "f_scan": (.cannotScan, false, .readsOffer),
        "f_old": (.ranOut, true, .showsOffer),
        "f_mix": (.wrongCode, true, .showsOffer),
        "f_three": (.threeDevices(["iPhone", "iPad", "iPhone added 4 November"]), false, .readsOffer),
        "f_wait": (.notReady, false, .readsOffer),
        "f_other": (.alreadyInOne("Cedar House"), true, .showsOffer),
        "f_many": (.tooManyChanges, false, .asksAdd)
    ]

    /// A ceremony on an iPad (the new device) or an iPhone (the device that is in), staged at `screen`.
    @MainActor
    private static func staged(newDevice: Bool, _ screen: HouseholdCodeScreen) -> HouseholdCodeCeremony {
        let shared = HouseholdCodeShared(thisKind: newDevice ? .iPad : .iPhone, account: { nil }, mayRun: { true },
                                         camera: { .cannotScan })
        let side: HouseholdCodeSide = newDevice ? .newDevice(newDeviceNeeds()) : .host(hostNeeds())
        let ceremony = HouseholdCodeCeremony(side: side, shared: shared)
        let progress = screen == .readsKeys ? HouseholdCodeProgress(received: 2, count: 3) : nil
        let question = newDevice ? HouseholdCodeQuestion(household: "Maple Street", person: "Mike") : nil
        ceremony.stage(screen, payloads: samplePayloads(for: screen), progress: progress,
                       otherKind: newDevice ? .iPhone : .iPad, question: question)
        return ceremony
    }

    /// What the new device would need: nothing is kept, iCloud sync is off (as on a new install), Rae and Sam known.
    @MainActor
    private static func newDeviceNeeds() -> HouseholdCodeNewDeviceNeeds {
        HouseholdCodeNewDeviceNeeds(identity: { nil }, current: { nil }, currentName: { "Cedar House" }, keep: { _ in false },
                                    syncIsOn: { false }, housePeople: { ["Rae", "Sam"] })
    }

    /// What the device that is in would need: no session, so nothing is signed.
    @MainActor
    private static func hostNeeds() -> HouseholdCodeHostNeeds {
        HouseholdCodeHostNeeds(session: { nil },
                               display: { HouseholdCodeDisplay(household: "Maple Street", person: "Mike", kind: .iPhone) },
                               deviceNames: { ["iPhone", "iPad", "iPhone added 4 November"] }, verifyOwner: { .failed },
                               added: {})
    }

    /// Sample QR codes for a screen that shows a code: one piece for codes 1 to 3, three for code 4. They hold
    /// nothing: bytes in a code's layout, so they draw as the real ones do.
    private static func samplePayloads(for screen: HouseholdCodeScreen) -> [String]? {
        let sizes: [HouseholdCodeScreen: (step: UInt8, bytes: Int)] = [
            .showsOffer: (1, 189), .showsRequest: (2, 420), .checksOwner: (2, 420), .showsConsent: (3, 158), .showsKeys: (4, 1_800)
        ]
        guard let size = sizes[screen] else { return nil }
        var code = Data([1, size.step])
        // R2: bounded by the sample's size, at most 1,800 bytes.
        for index in 2 ..< size.bytes {
            code.append(UInt8(truncatingIfNeeded: index &* 31 &+ 7))
        }
        return HouseholdCodeWire.payloads(for: code)
    }
}
#endif
