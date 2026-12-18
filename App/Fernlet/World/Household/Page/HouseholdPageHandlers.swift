// HouseholdPageHandlers.swift
// Fernlet
//
// What the household page's buttons do, as closures the host gives (household step 2c): the page and its
// sub-pages take the screen model as a value and never reach the store. Each closure does nothing until the 2c
// session connects it to `HouseholdActions`. Also the small readings every household page shares: the
// household's name as a word, the device words, and "Last caught up".

import FernletDomainModel
import FernletHousehold
import Foundation

/// What the household page and its sub-pages do. Every action is the host's; each defaults to nothing.
struct HouseholdPageHandlers {
    /// The page came on screen (the refresher reads more often while it shows).
    var opened: () -> Void = {}
    /// The page went away.
    var closed: () -> Void = {}
    /// × on a line at the top, or on the sync note (``HouseholdLineMarks/syncOffID``).
    var closeLine: (String) -> Void = { _ in }
    /// "I'm in one on another device": this device's half of adding it by codes (`c1a`).
    var addThisDevice: () -> Void = {}
    /// "We share most meals": How does the household share food? (`share`).
    var openSharing: () -> Void = {}
    /// The table (step 3b).
    var openTable: () -> Void = {}
    /// The house (step 4a).
    var openHouse: () -> Void = {}
    /// Homes and hotels, from its own row, or from "The house" with no home on the map yet (step 4a).
    var openHomes: () -> Void = {}
    /// Put in more.
    var putInMore: () -> Void = {}
    /// Save on the name sheet, with the new name, trimmed.
    var rename: (String) -> Void = { _ in }
    /// Report this name, with the reason chosen.
    var reportName: (ReportReason) -> Void = { _ in }
    /// One part's switch on this device.
    var setPart: (HouseholdPart, Bool) -> Void = { _, _ in }
    /// "Catch up in person", on this device.
    var setCatchUp: (Bool) -> Void = { _ in }
    /// Add another device: the other device's half of the codes (`c1b`).
    var addDevice: () -> Void = {}
    /// Add someone, on a device that can meet people (`add1`).
    var addSomeone: () -> Void = {}
    /// Leave, from the Leave sheet: the person leaves on every one of their devices.
    var leave: () -> Void = {}
    /// Add Sam's new device (`new1`).
    var addNewDevice: (HouseholdMemberID) -> Void = { _ in }
    /// Take Sam out, from its prompt.
    var takeOut: (HouseholdMemberID) -> Void = { _ in }
    /// Block, from the household's block prompt.
    var block: (HouseholdMemberID) -> Void = { _ in }
    /// Block, and leave the household, from the same prompt.
    var blockAndLeave: (HouseholdMemberID) -> Void = { _ in }
    /// Report, with the reason chosen; the person is blocked with it.
    var report: (HouseholdMemberID, ReportReason) -> Void = { _, _ in }
    /// Show the code again for one of this person's devices that hasn't opened the household.
    var showCode: (HouseholdDevice) -> Void = { _ in }
    /// Remove one of this person's other devices that hasn't opened the household.
    var removeDevice: (HouseholdDevice) -> Void = { _ in }
    /// Remove this device, from its prompt.
    var removeThisDevice: () -> Void = {}
    /// OK on "You were taken out", "You left … on your iPad" or "… is on your iPhone".
    var acknowledgeOut: () -> Void = {}
    /// Scan the code, when this device needs the household's keys (`o_keys`).
    var scanCode: () -> Void = {}
    /// Forget here, under another iCloud account with another device in (`acct2`).
    var forgetHere: () -> Void = {}
    /// Share again, when this person's things are gone from iCloud (`gone`).
    var shareAgain: () -> Void = {}
    /// Keep waiting, when nobody else's things can be found (`every`).
    var keepWaiting: () -> Void = {}
    /// Carry on here on my own (`every`).
    var carryOnAlone: () -> Void = {}
    /// Check my age with Apple (`age2`).
    var checkAge: () -> Void = {}
    /// Copy the others' recipes to my book (`alone`).
    var copyOthersRecipes: () -> Void = {}
}

/// The words every household page reads from the model.
nonisolated extension HouseholdScreenModel {
    /// The household's name as a sentence says it: the chosen name, or "Household".
    var householdWord: String {
        switch title {
        case .named(let name): name
        case .household: AddressedCopy.plain(HouseholdCopy.title)
        }
    }

    /// This device's word ("iPhone").
    var thisWord: String { HouseholdPageCopy.deviceWord(thisDevice) }

    /// This person's other device a sentence names: the first that has opened the household, else the first.
    var otherDevice: HouseholdDevice? {
        let others = myDevices.filter { !$0.isThisDevice }
        return others.first { $0.hasOpened == true } ?? others.first
    }

    /// The other device's word ("iPad"), or "device" when there is none.
    var otherWord: String { HouseholdPageCopy.deviceWord(otherDevice?.kind ?? .unknown) }

    /// The people other than oneself.
    var others: [HouseholdPerson] { people.filter { !$0.isMe } }

    /// The person with `id`, if they are still here.
    func person(_ id: HouseholdMemberID) -> HouseholdPerson? {
        people.first { $0.member == id }
    }
}

/// The readings of a person and a time.
nonisolated enum HouseholdPageFormat {
    /// A person's name as written, or "Someone" until their row has arrived.
    static func name(_ person: HouseholdPerson) -> String {
        person.name ?? AddressedCopy.plain(HouseholdPageCopy.someone)
    }

    /// "Last caught up today", "… Sunday" within the week, "… 4 November" before; `nil` for never.
    static func caughtUp(_ date: Date?, now: Date, calendar: Calendar = .current) -> LocalizedStringResource? {
        guard let date else { return nil }
        if calendar.isDate(date, inSameDayAs: now) { return HouseholdPageCopy.caughtUpToday }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 7
        let when = (0..<7).contains(days)
            ? date.formatted(.dateTime.weekday(.wide))
            : date.formatted(.dateTime.day().month(.wide))
        return HouseholdPageCopy.caughtUp(when)
    }

    /// What a row under Who lives here says under the name: Blocked, Last caught up, or nothing.
    static func detail(_ person: HouseholdPerson, now: Date) -> LocalizedStringResource? {
        guard !person.isMe else { return nil }
        return person.isBlocked ? HouseholdPageCopy.blocked : caughtUp(person.lastCaughtUp, now: now)
    }

    /// The row name of another of this person's devices: its kind, and the day it was added when another of the
    /// same kind is in ("iPhone added 4 November").
    static func deviceName(_ device: HouseholdDevice, among devices: [HouseholdDevice]) -> String {
        let name = HouseholdPageCopy.deviceName(device.kind)
        let twins = devices.filter { $0.kind == device.kind }.count
        guard twins > 1 else { return name }
        return AddressedCopy.plain(HouseholdPageCopy.deviceAdded(name, on: device.addedAt.formatted(.dateTime.day().month(.wide))))
    }
}
