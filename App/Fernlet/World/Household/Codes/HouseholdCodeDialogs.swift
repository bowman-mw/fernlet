// HouseholdCodeDialogs.swift
// Fernlet
//
// The questions and the last screen of the codes (household spec section 15: `c2q` on the device that is in, `c2b`
// and `c5` on the new device), drawn as the road trip's paper dialog, and the serious prompts when the codes don't
// work (`f_acct` `f_ic` `f_pass` `f_cam` `f_scan` `f_old` `f_mix` `f_three` `f_wait` `f_other`, and `f_many` for a
// device that has signed all it may).

import FernletDomainModel
import FernletHousehold
import FernletUI
import Foundation
import SwiftUI
import UIKit

/// `c2q`: "Add this iPad as yours?", on the device that is in, after it read code 1.
struct HouseholdAddQuestion: View {
    /// The ceremony.
    let ceremony: HouseholdCodeCeremony

    var body: some View {
        let words = HouseholdCodeWords(ceremony: ceremony)
        RoadTripDialogFrame(onCancel: { ceremony.close() }) {
            HouseholdCodeMedallion { WorldSpriteView(sprite: HouseholdCodeSprites.device(ceremony.newDeviceKind), scale: 5) }
            HouseholdCodeDialogTitle(words: HouseholdCodeCopy.addAsYours(HouseholdCodeCopy.this(ceremony.newDeviceKind)))
            HouseholdCodeDialogLine(words: HouseholdCodeCopy.joinsAsYou(words.household))
            HouseholdCodeIconLine(sprite: HouseholdCodeSprites.house, words: HouseholdCodeCopy.onlyHolding)
            HouseholdCodeIconLine(sprite: HouseholdCodeSprites.people, words: HouseholdCodeCopy.everyoneSees)
            HouseholdCodeAnswers(no: HouseholdCodeCopy.notNow, yes: HouseholdCodeCopy.yesMine, ceremony: ceremony)
        }
        .accessibilityIdentifier("household.code.addQuestion")
    }
}

/// `c2b`: "Join Maple Street on this iPad?", on the new device, after it read code 2.
struct HouseholdJoinQuestion: View {
    /// The ceremony.
    let ceremony: HouseholdCodeCeremony
    /// The companion's look.
    let look: WorldCompanionLook

    var body: some View {
        let words = HouseholdCodeWords(ceremony: ceremony)
        RoadTripDialogFrame(onCancel: { ceremony.close() }) {
            HouseholdCodeMedallion { WorldCompanionSprite(state: .thriving, look: look, pixelScale: 3) }
            HouseholdCodeDialogTitle(words: HouseholdCodeCopy.joinOnThis(words.household, words.this))
            if let person = ceremony.question?.person, !person.isEmpty {
                HouseholdCodeDialogLine(words: HouseholdCodeCopy.hereAs(person, words.other))
            }
            HouseholdCodeIconLine(sprite: WorldSprites.diary, words: HouseholdCodeCopy.arriveByThemselves)
            HouseholdCodeIconLine(sprite: WorldSprites.lock, words: HouseholdCodeCopy.logStaysYours)
            HouseholdCodeAnswers(no: HouseholdCodeCopy.notNow, yes: HouseholdCodeCopy.yes, ceremony: ceremony)
        }
        .accessibilityIdentifier("household.code.joinQuestion")
    }
}

/// `c5`: "This iPad is in", the picture of the house, what comes from iCloud next, the note when iCloud sync is off
/// here (with no button: turning it on is Settings' own), and Open Maple Street.
struct HouseholdCodeDone: View {
    /// The ceremony.
    let ceremony: HouseholdCodeCeremony
    /// The companion's look.
    let look: WorldCompanionLook
    /// Opens the household page.
    let onOpen: () -> Void

    var body: some View {
        let words = HouseholdCodeWords(ceremony: ceremony)
        RoadTripDialogFrame(onCancel: { ceremony.close() }) {
            HouseholdCodeHousePicture(look: look, people: ceremony.housePeople)
            HouseholdCodeDialogTitle(words: HouseholdCodeCopy.thisIsIn(words.this))
            HouseholdCodeDialogLine(words: HouseholdCodeCopy.arriveSoon)
            if !ceremony.syncIsOn {
                HouseholdCodeSyncNote(title: HouseholdCodeCopy.syncOff(words.this), detail: HouseholdCodeCopy.syncOffDetail)
            }
            Button(action: onOpen) { Text(HouseholdCodeCopy.open(words.household)).frame(maxWidth: .infinity) }
                .buttonStyle(ActionPillButtonStyle(.primary))
                .accessibilityIdentifier("household.code.open")
        }
        .accessibilityIdentifier("household.code.joined")
    }
}

/// A question's title, a heading.
struct HouseholdCodeDialogTitle: View {
    /// The words.
    let words: LocalizedStringResource

    var body: some View {
        Text(words)
            .font(FernletFramedFont.sheetTitle)
            .foregroundStyle(WorldPalette.bark)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A question's plain line.
struct HouseholdCodeDialogLine: View {
    /// The words.
    let words: LocalizedStringResource

    var body: some View {
        Text(words)
            .font(FernletFramedFont.body)
            .foregroundStyle(WorldPalette.dim)
    }
}

/// A line with its pixel icon, one stop for VoiceOver.
struct HouseholdCodeIconLine: View {
    /// The icon.
    let sprite: WorldSprite
    /// The words.
    let words: LocalizedStringResource

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            WorldSpriteView(sprite: sprite, scale: 2)
                .frame(width: 26, alignment: .center)
                .padding(.top, 2)
            Text(words)
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A picture in a framed round tile, above a question.
struct HouseholdCodeMedallion<Picture: View>: View {
    /// The picture.
    @ViewBuilder let picture: () -> Picture

    var body: some View {
        picture()
            .padding(14)
            .background(WorldPalette.paperLight, in: Circle())
            .overlay(Circle().strokeBorder(WorldPalette.ink, lineWidth: 2))
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

/// A question's two answers, side by side while both fit, one under the other when they don't.
struct HouseholdCodeAnswers: View {
    /// The no.
    let no: LocalizedStringResource
    /// The yes.
    let yes: LocalizedStringResource
    /// The ceremony the answer goes to.
    let ceremony: HouseholdCodeCeremony

    var body: some View {
        EqualColumnsOrStackLayout(spacing: 10) {
            Button { Task { await ceremony.answer(false) } } label: { Text(no).frame(maxWidth: .infinity) }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("household.code.no")
            Button { Task { await ceremony.answer(true) } } label: { Text(yes).frame(maxWidth: .infinity) }
                .buttonStyle(ActionPillButtonStyle(.primary))
                .accessibilityIdentifier("household.code.yes")
        }
    }
}

/// The last screen's picture: the house, with Sprout in front of it on the grass. One picture for VoiceOver: "You,
/// Rae and Sam in the house", or "You in the house" while this device knows nobody else there yet.
struct HouseholdCodeHousePicture: View {
    /// The companion's look.
    let look: WorldCompanionLook
    /// The others in the house this device knows yet.
    let people: [String]

    var body: some View {
        let you = AddressedCopy.plain(HouseholdCodeCopy.you)
        let names = ([you] + people.prefix(HouseholdBounds.maxMembers)).formatted(.list(type: .and))
        HStack(alignment: .bottom, spacing: 6) {
            WorldSpriteView(sprite: HouseholdCodeSprites.house, scale: 6)
            WorldCompanionSprite(state: .thriving, look: look, pixelScale: 2)
        }
        .padding(.top, 12)
        .frame(maxWidth: .infinity, minHeight: 74)
        .background(alignment: .bottom) { WorldPalette.rgb(0x8DB56E).frame(height: 12) }
        .background(WorldPalette.rgb(0xBFD9E8))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .accessibilityElement()
        .accessibilityLabel(Text(HouseholdCodeCopy.inTheHouse(names)))
        .accessibilityAddTraits(.isImage)
    }
}

/// The note that iCloud sync is off on this device: its cloud, a bold title and a line. No button. One stop.
struct HouseholdCodeSyncNote: View {
    /// The title.
    let title: LocalizedStringResource
    /// The line.
    let detail: LocalizedStringResource

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            WorldSpriteView(sprite: HouseholdCodeSprites.cloud, scale: 2.2)
                .padding(.top, 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Font.custom(FernletFontName.dmSansBold, size: 14.5, relativeTo: .subheadline))
                    .foregroundStyle(WorldPalette.bark)
                Text(detail)
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("household.code.syncOff")
    }
}

// MARK: - When the codes don't work

/// Raises the serious prompt for the ceremony's fault, with its buttons: OK ends the codes; Open Settings goes to
/// Fernlet's settings; Show a new code and Start again start this side over; Your devices opens the list.
struct HouseholdCodeFaultPrompt: ViewModifier {
    /// The ceremony.
    let ceremony: HouseholdCodeCeremony
    /// "Your devices" on `f_three`.
    let onOpenDevices: () -> Void
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        let this = HouseholdCodeCopy.this(ceremony.thisKind)
        let fault = ceremony.fault
        content.fernletPrompt(
            Text(fault?.title(this: this) ?? HouseholdCodeCopy.cancel),
            isPresented: Binding(get: { ceremony.fault != nil }, set: { shown in if !shown { ceremony.dismissFault() } }),
            presenting: fault, tone: .serious,
            actions: { fault in buttons(for: fault) },
            message: { fault in Text(fault.message(this: this)) })
    }

    /// The prompt's buttons, the way on first.
    private func buttons(for fault: HouseholdCodeFault) -> [FernletPromptButton] {
        let close = FernletPromptButton(Text(HouseholdCodeCopy.cancel), role: .cancel, identifier: "household.code.fault.cancel") {
            ceremony.close()
        }
        switch fault {
        case .noCamera:
            return [FernletPromptButton(Text(HouseholdCodeCopy.openSettings), role: .main, identifier: "household.code.fault.settings") {
                ceremony.close()
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }, close]
        case .ranOut, .alreadyAnswered:
            return [restart(HouseholdCodeCopy.showNewCode), close]
        case .wrongCode:
            return [restart(HouseholdCodeCopy.startAgain), close]
        case .threeDevices:
            return [FernletPromptButton(Text(HouseholdCodeCopy.yourDevices), role: .main, identifier: "household.code.fault.devices") {
                ceremony.close()
                onOpenDevices()
            }, close]
        case .twoAccounts, .noICloud, .noPasscode, .cannotScan, .notReady, .alreadyInOne, .tooManyChanges:
            return [FernletPromptButton(Text(HouseholdCodeCopy.ok), role: .main, identifier: "household.code.fault.ok") {
                ceremony.close()
            }]
        }
    }

    /// A button that starts this side over.
    private func restart(_ words: LocalizedStringResource) -> FernletPromptButton {
        FernletPromptButton(Text(words), role: .main, identifier: "household.code.fault.again") {
            Task { await ceremony.restart() }
        }
    }
}

extension HouseholdCodeFault {
    /// The prompt's title. `this` is this device's word.
    func title(this: String) -> LocalizedStringResource {
        switch self {
        case .twoAccounts: HouseholdCodeCopy.twoAccountsTitle
        case .noICloud: HouseholdCodeCopy.noICloudTitle
        case .noPasscode: HouseholdCodeCopy.noPasscodeTitle
        case .noCamera: HouseholdCodeCopy.noCameraTitle
        case .cannotScan: HouseholdCodeCopy.cannotScanTitle
        case .ranOut, .alreadyAnswered: HouseholdCodeCopy.ranOutTitle
        case .wrongCode: HouseholdCodeCopy.wrongCodeTitle
        case .threeDevices: HouseholdCodeCopy.threeDevicesTitle
        case .notReady: HouseholdCodeCopy.notReadyTitle
        case .alreadyInOne(let name): HouseholdCodeCopy.alreadyInTitle(this, Self.household(name))
        case .tooManyChanges: HouseholdCodeCopy.tooManyChangesTitle
        }
    }

    /// The prompt's line.
    func message(this: String) -> LocalizedStringResource {
        switch self {
        case .twoAccounts: HouseholdCodeCopy.twoAccountsLine
        case .noICloud: HouseholdCodeCopy.noICloudLine
        case .noPasscode: HouseholdCodeCopy.noPasscodeLine(this)
        case .noCamera: HouseholdCodeCopy.noCameraLine
        case .cannotScan: HouseholdCodeCopy.cannotScanLine
        case .ranOut, .alreadyAnswered: HouseholdCodeCopy.ranOutLine
        case .wrongCode: HouseholdCodeCopy.wrongCodeLine
        case .threeDevices(let names): HouseholdCodeCopy.threeDevicesLine(names.formatted(.list(type: .or)))
        case .notReady: HouseholdCodeCopy.notReadyLine(this)
        case .alreadyInOne(let name): HouseholdCodeCopy.alreadyInLine(Self.household(name))
        case .tooManyChanges: HouseholdCodeCopy.tooManyChangesLine
        }
    }

    /// A household's name, or "Household" when it has none to show.
    private static func household(_ name: String?) -> String {
        guard let name, !name.isEmpty else { return AddressedCopy.plain(HouseholdCopy.title) }
        return name
    }
}

extension HouseholdCodeCopy {
    // MARK: - The prompts' buttons

    /// "OK".
    static let ok = LocalizedStringResource(
        "household.code.fault.ok", defaultValue: "OK", comment: "Household codes, a prompt when the codes don't work: closes it and ends the codes")
    /// "Open Settings".
    static let openSettings = LocalizedStringResource(
        "household.code.fault.openSettings", defaultValue: "Open Settings",
        comment: "Household codes, no camera access: opens Fernlet's page in the Settings app")
    /// "Show a new code".
    static let showNewCode = LocalizedStringResource(
        "household.code.fault.showNewCode", defaultValue: "Show a new code",
        comment: "Household codes, a code ran out: starts this device over with a new code")
    /// "Start again".
    static let startAgain = LocalizedStringResource(
        "household.code.fault.startAgain", defaultValue: "Start again",
        comment: "Household codes, a wrong code was read: starts this device over")
    /// "Your devices".
    static let yourDevices = LocalizedStringResource(
        "household.code.fault.yourDevices", defaultValue: "Your devices",
        comment: "Household codes, three devices in: opens the household's list of the person's devices")

    // MARK: - f_acct, f_ic, f_pass

    /// "Two iCloud accounts".
    static let twoAccountsTitle = LocalizedStringResource(
        "household.code.fault.twoAccounts.title", defaultValue: "Two iCloud accounts",
        comment: "Household codes: the two devices are signed in to different iCloud accounts")
    /// "These devices are on different iCloud accounts. Sign both in to the same one, then try again."
    static let twoAccountsLine = LocalizedStringResource(
        "household.code.fault.twoAccounts.line",
        defaultValue: "These devices are on different iCloud accounts. Sign both in to the same one, then try again.",
        comment: "Household codes: the two-accounts prompt's line")
    /// "Both need iCloud".
    static let noICloudTitle = LocalizedStringResource(
        "household.code.fault.noICloud.title", defaultValue: "Both need iCloud",
        comment: "Household codes: this device is not signed in to iCloud")
    /// "Sign in to iCloud in the Settings app on both devices, then try again."
    static let noICloudLine = LocalizedStringResource(
        "household.code.fault.noICloud.line", defaultValue: "Sign in to iCloud in the Settings app on both devices, then try again.",
        comment: "Household codes: the no-iCloud prompt's line")
    /// "Set a passcode first".
    static let noPasscodeTitle = LocalizedStringResource(
        "household.code.fault.noPasscode.title", defaultValue: "Set a passcode first",
        comment: "Household codes: this device has no passcode, so it can't hand over the household's keys")
    /// "This iPhone has no passcode, so it can't hand over the household's keys. Set one in the Settings app."
    static func noPasscodeLine(_ this: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.code.fault.noPasscode.line",
            defaultValue: "This \(this) has no passcode, so it can't hand over the household's keys. Set one in the Settings app.",
            comment: "Household codes: the no-passcode prompt's line; the word is iPhone, iPad or device")
    }

    // MARK: - f_cam, f_scan, f_old, f_mix

    /// "Fernlet can't use the camera".
    static let noCameraTitle = LocalizedStringResource(
        "household.code.fault.noCamera.title", defaultValue: "Fernlet can't use the camera",
        comment: "Household codes: camera access is off for Fernlet")
    /// "It reads the codes. Turn it on for Fernlet in the Settings app."
    static let noCameraLine = LocalizedStringResource(
        "household.code.fault.noCamera.line", defaultValue: "It reads the codes. Turn it on for Fernlet in the Settings app.",
        comment: "Household codes: the no-camera prompt's line")
    /// "This device can't read codes".
    static let cannotScanTitle = LocalizedStringResource(
        "household.code.fault.cannotScan.title", defaultValue: "This device can't read codes",
        comment: "Household codes: this device's camera can't read QR codes")
    /// "Both devices need a camera that can."
    static let cannotScanLine = LocalizedStringResource(
        "household.code.fault.cannotScan.line", defaultValue: "Both devices need a camera that can.",
        comment: "Household codes: the can't-scan prompt's line")
    /// "That code ran out".
    static let ranOutTitle = LocalizedStringResource(
        "household.code.fault.ranOut.title", defaultValue: "That code ran out",
        comment: "Household codes: a code is more than five minutes old")
    /// "Codes work for 5 minutes."
    static let ranOutLine = LocalizedStringResource(
        "household.code.fault.ranOut.line", defaultValue: "Codes work for 5 minutes.",
        comment: "Household codes: the ran-out prompt's line")
    /// "That isn't the code we're waiting for".
    static let wrongCodeTitle = LocalizedStringResource(
        "household.code.fault.wrongCode.title", defaultValue: "That isn't the code we're waiting for",
        comment: "Household codes: the camera read a code of another run, or one that isn't for this device")
    /// "Point at the other device's screen, or start again on both."
    static let wrongCodeLine = LocalizedStringResource(
        "household.code.fault.wrongCode.line", defaultValue: "Point at the other device's screen, or start again on both.",
        comment: "Household codes: the wrong-code prompt's line")

    // MARK: - f_three, f_wait, f_other, f_many

    /// "You have three devices in".
    static let threeDevicesTitle = LocalizedStringResource(
        "household.code.fault.three.title", defaultValue: "You have three devices in",
        comment: "Household codes: a person can have three devices in a household")
    /// "Remove one first: iPhone, iPad, or iPhone added 4 November."
    static func threeDevicesLine(_ devices: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.fault.three.line", defaultValue: "Remove one first: \(devices).",
                                comment: "Household codes: the person's three devices, joined with 'or', e.g. 'iPhone, iPad, or iPhone added 4 November'")
    }
    /// "Not ready yet".
    static let notReadyTitle = LocalizedStringResource(
        "household.code.fault.notReady.title", defaultValue: "Not ready yet",
        comment: "Household codes: this device hasn't read the household from iCloud yet")
    /// "This iPhone hasn't read your household from iCloud. Check the connection and try again."
    static func notReadyLine(_ this: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.code.fault.notReady.line",
            defaultValue: "This \(this) hasn't read your household from iCloud. Check the connection and try again.",
            comment: "Household codes: the not-ready prompt's line; the word is iPhone, iPad or device")
    }
    /// "This iPad is in Cedar House".
    static func alreadyInTitle(_ this: String, _ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.fault.other.title", defaultValue: "This \(this) is in \(household)",
                                comment: "Household codes: this device is in another household already; the word is iPhone, iPad or device, then the household's name")
    }
    /// "A device can be in one household. Leave Cedar House on it first."
    static func alreadyInLine(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.code.fault.other.line",
                                defaultValue: "A device can be in one household. Leave \(household) on it first.",
                                comment: "Household codes: the already-in prompt's line; the household's name")
    }
    /// "This device can't add anyone else".
    static let tooManyChangesTitle = LocalizedStringResource(
        "household.code.fault.many.title", defaultValue: "This device can't add anyone else",
        comment: "Household codes: this device has signed as many changes to who lives in the household as one device may")
    /// "It has made as many changes to who lives here as it can. Anyone else here can do it."
    static let tooManyChangesLine = LocalizedStringResource(
        "household.code.fault.many.line",
        defaultValue: "It has made as many changes to who lives here as it can. Anyone else here can do it.",
        comment: "Household codes: the too-many-changes prompt's line")
}
