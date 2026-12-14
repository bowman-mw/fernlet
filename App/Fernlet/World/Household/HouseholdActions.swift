// HouseholdActions.swift
// Fernlet
//
// What the household screens can do (household step 2c), as one value of closures the store makes
// (`FernletStore+HouseholdActions.swift`) and hands the screens through `HouseholdState.actions`, so no screen
// names the store, the session or the carrier. Every closure is safe to call at any moment: in a decoy, while
// paused, with no household or with the wrong one open, it does nothing and answers no.
//
// The four device codes run in a `HouseholdCodeCeremony` the store makes (``HouseholdActions/codes``): the
// ceremony drives the core's code types, and the code sheet draws it.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Which run of the four device codes a screen asks for (`c1a` … `c5`, `devices`, `o_keys`).
nonisolated enum HouseholdCodeRun: Equatable, Sendable {
    /// This device is the new one, from code 1: "I'm in one on another device", "Add this device to it" (`e_has`).
    case addThisDevice
    /// This device is in and adds the person's other one, from code 1: "Add another device", "Add my own device".
    case addAnotherDevice
    /// "Show the code" on Your devices: the same keys again to a device of the person's that is in and has none.
    case showAgain(signingKey: Data, kind: HouseholdDeviceKind)
    /// "Scan the code" (`o_keys`): this device is in and lost its keys; it reads them shown again.
    case scanAgain
}

/// Everything the household screens can do. Made by the store; ``inert`` does nothing (previews, tests).
struct HouseholdActions {
    // MARK: The hangout and joining

    /// Who in the hangout could be asked now.
    var peopleHereNow: @MainActor () -> [HouseholdPersonHere]
    /// Start a household (`start` → `asked`): its name, how it shares food, whom to ask (fingerprints), and
    /// whether to go on though the account holds one (`e_has`). It begins with the first yes.
    var start: @MainActor (_ name: String, _ sharing: HouseholdSharing, _ people: [String], _ goOnAnyway: Bool) async -> HouseholdAskOutcome
    /// Ask more people into the household open here (`add1`).
    var askMore: @MainActor (_ people: [String]) -> HouseholdAskOutcome
    /// Add a new device for someone who lives here (`new1`, `new2`): their other devices leave. `person` is
    /// who they are; `fingerprint` the new device.
    var addNewDevice: @MainActor (_ person: HouseholdMemberID, _ fingerprint: String) -> HouseholdAskOutcome
    /// Stop asking: everyone not in yet sees the ask end.
    var stopAsking: @MainActor () -> Void
    /// The answer to the ask shown (`ask`, `new3`): Join, or Not now; `goOnAnyway` past `e_has`.
    var answerAsk: @MainActor (_ joins: Bool, _ goOnAnyway: Bool) async -> HouseholdAnswerOutcome
    /// The host's refusal prompt (`e_full`, `e_acct`, `f_many`) was read.
    var dismissRefusal: @MainActor () -> Void
    /// "You're in Maple Street" (`joined`) was read.
    var dismissJoined: @MainActor () -> Void

    // MARK: The page

    /// Rename the household (`name`). Everyone sees the new name.
    var setName: @MainActor (String) async -> Bool
    /// How the household shares food (`share`), for everyone.
    var setSharing: @MainActor (HouseholdSharing) async -> Bool
    /// Turn one part on or off on this device only.
    var setPart: @MainActor (_ part: HouseholdPart, _ isOn: Bool) async -> Bool
    /// Turn "Catch up in person" on or off on this device only (step 3a).
    var setCatchUp: @MainActor (_ isOn: Bool) async -> Bool = { _ in false }
    /// Close a line (×), or the sync note.
    var closeLine: @MainActor (String) -> Void
    /// Mark lines seen before they ever show.
    var markLinesSeen: @MainActor ([String]) -> Void
    /// Report the household's name (`rp2`): "Household" on this device from now on; nothing is sent.
    var reportName: @MainActor (ReportReason) -> Void
    /// "Copy 15 recipes to my book" (`alone`): the others' recipes, as the person's own.
    var copyRecipes: @MainActor () -> Void
    /// The person pulled down. Returns when the refresh that answers it is over.
    var pullToRefresh: @MainActor () async -> Void
    /// A household screen opened.
    var screenOpened: @MainActor () -> Void
    /// A household screen closed.
    var screenClosed: @MainActor () -> Void

    // MARK: People

    /// Take someone out (`takeout`, `takeout2`).
    var takeOut: @MainActor (HouseholdMemberID) async -> Bool
    /// Block someone who lives here (`bl1`), on all of their devices; also someone who is not a friend.
    var block: @MainActor (HouseholdMemberID) async -> Bool
    /// Report someone who lives here (`rp1`): it blocks them, in the household too.
    var report: @MainActor (_ person: HouseholdMemberID, _ reason: ReportReason) async -> Bool

    // MARK: Leaving, and where this device stands

    /// Leave, on every device of the person's (`leave`); also while paused, and from `o_keys` (forgets here).
    var leave: @MainActor () async -> Bool
    /// Remove this device only (`rmdev`), once another device of the person's has opened the household.
    var removeThisDevice: @MainActor () async -> Bool
    /// Remove another of this person's devices that has not opened the household (`devices`), by its signing key:
    /// the person stays in on their others.
    var removeDevice: @MainActor (Data) async -> Bool
    /// Share again after one's own things went from iCloud (`gone`).
    var shareAgain: @MainActor () async -> Bool
    /// Keep waiting while nobody's things can be found (`every`).
    var keepWaiting: @MainActor () async -> Bool
    /// Carry on here on my own (`every`): the people who vanished are taken out.
    var carryOnAlone: @MainActor () async -> Bool
    /// Forget the household on this device (`acct2`): nothing is signed or sent.
    var forgetHere: @MainActor () async -> Bool

    // MARK: One's own device by code

    /// The run of the codes a screen asks for, or `nil` while codes may not run here. One at a time: a new run
    /// ends the one before.
    var codes: @MainActor (HouseholdCodeRun) -> HouseholdCodeCeremony?
}

extension HouseholdActions {
    /// Actions that do nothing and answer no.
    static var inert: HouseholdActions {
        HouseholdActions(
            peopleHereNow: { [] }, start: { _, _, _, _ in .notNow }, askMore: { _ in .notNow },
            addNewDevice: { _, _ in .notNow }, stopAsking: {}, answerAsk: { _, _ in .notSent }, dismissRefusal: {},
            dismissJoined: {}, setName: { _ in false }, setSharing: { _ in false }, setPart: { _, _ in false },
            closeLine: { _ in }, markLinesSeen: { _ in }, reportName: { _ in }, copyRecipes: {}, pullToRefresh: {},
            screenOpened: {}, screenClosed: {}, takeOut: { _ in false }, block: { _ in false },
            report: { _, _ in false }, leave: { false }, removeThisDevice: { false }, removeDevice: { _ in false },
            shareAgain: { false }, keepWaiting: { false }, carryOnAlone: { false }, forgetHere: { false },
            codes: { _ in nil })
    }
}
