// HouseholdPageCopy+Notices.swift
// Fernlet
//
// The household page's notices (household spec section 15: `noic`, `notes`, `acct`, `acct2`, `age1`, `age2`,
// `alone`), verbatim. One shows at a time, at the top of the household page and nowhere else.

import Foundation

nonisolated extension HouseholdPageCopy {
    // MARK: - iCloud and being offline (`noic`, `notes`)

    /// "No iCloud on this iPhone".
    static func noICloudTitle(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.notice.noICloud.title", defaultValue: "No iCloud on this \(device)",
                                comment: "Household page notice: this device isn't signed in to iCloud; the device's word, e.g. 'this iPhone'")
    }

    static let noICloudLine = LocalizedStringResource(
        "household.page.notice.noICloud.line",
        defaultValue: "Dishes, leftovers and walks work. Recipes and lists wait here until you sign in to iCloud in the Settings app.",
        comment: "Household page, under 'No iCloud on this iPhone'. 'the Settings app' is Apple's Settings app.")

    static let iCloudFullTitle = LocalizedStringResource(
        "household.page.notice.full.title", defaultValue: "Not shared yet: your iCloud is full",
        comment: "Household page notice: your changes can't go up because your iCloud storage is full")

    /// "Everyone else's things still arrive. Yours wait on this iPhone."
    static func iCloudFullLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.notice.full.line",
                                defaultValue: "Everyone else's things still arrive. Yours wait on this \(device).",
                                comment: "Household page, under 'Not shared yet: your iCloud is full'; the device's word, e.g. 'this iPhone'")
    }

    static let noRoomTitle = LocalizedStringResource(
        "household.page.notice.noRoom.title", defaultValue: "iCloud had no room for this",
        comment: "Household page notice: iCloud refused a change for lack of room")

    /// "It can happen in a family that shares storage, even with space left. Yours wait on this iPhone."
    static func noRoomLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.notice.noRoom.line",
            defaultValue: "It can happen in a family that shares storage, even with space left. Yours wait on this \(device).",
            comment: "Household page, under 'iCloud had no room for this'; a family that shares iCloud storage; the device's word, e.g. 'this iPhone'")
    }

    /// "Getting Maple Street ready".
    static func gettingReadyTitle(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.notice.ready.title", defaultValue: "Getting \(household) ready",
                                comment: "Household page notice: the household's first reading from iCloud is under way; the household's name")
    }

    static let gettingReadyLine = LocalizedStringResource(
        "household.page.notice.ready.line", defaultValue: "The first time, it arrives from iCloud. Keep Fernlet open for a moment.",
        comment: "Household page, under 'Getting Maple Street ready'")

    /// "3 changes are waiting".
    static func changesWaitingTitle(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.page.notice.waiting.title", defaultValue: "\(count) changes are waiting",
                                comment: "Household page notice while offline: how many of your changes wait to go up, e.g. '3 changes are waiting'. Needs plural forms.")
    }

    /// "They go when this iPhone is online."
    static func changesWaitingLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.notice.waiting.line", defaultValue: "They go when this \(device) is online.",
                                comment: "Household page, under '3 changes are waiting'; the device's word, e.g. 'this iPhone'")
    }

    /// "iCloud sync is off on this iPhone".
    static func syncOffTitle(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.notice.syncOff.title", defaultValue: "iCloud sync is off on this \(device)",
                                comment: "Household page notice, until closed: Fernlet's own iCloud sync is off; the device's word, e.g. 'this iPhone'")
    }

    /// "The household still syncs. Your Just you list, your Mine leftovers and what you've answered stay on this iPhone."
    static func syncOffLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.notice.syncOff.line",
            defaultValue: "The household still syncs. Your Just you list, your Mine leftovers and what you've answered stay on this \(device).",
            comment: "Household page, under 'iCloud sync is off on this iPhone'. 'Just you' is the private grocery list, 'Mine' the private leftovers; the device's word, e.g. 'this iPhone'")
    }

    static let updateTitle = LocalizedStringResource(
        "household.page.notice.update.title", defaultValue: "Update Fernlet",
        comment: "Household page notice: someone in the household has a newer Fernlet")

    /// "Someone here has a newer Fernlet. Some things can't be changed on this iPhone until you update."
    static func updateLine(_ device: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.notice.update.line",
            defaultValue: "Someone here has a newer Fernlet. Some things can't be changed on this \(device) until you update.",
            comment: "Household page, under 'Update Fernlet'; the device's word, e.g. 'this iPhone'")
    }

    // MARK: - Another account (`acct`, `acct2`)

    static let otherAccountTitle = LocalizedStringResource(
        "household.page.notice.account.title", defaultValue: "Paused: a different iCloud account",
        comment: "Household page notice: another Apple Account is signed in on this device, so the household is paused")

    /// "This iPhone is signed in to a different iCloud account from the one Maple Street uses. Sign back in to go on."
    static func otherAccountLine(_ device: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.notice.account.line",
            defaultValue: "This \(device) is signed in to a different iCloud account from the one \(household) uses. Sign back in to go on.",
            comment: "Household page, under 'Paused: a different iCloud account', when this is the person's only device in; the device's word, then the household's name")
    }

    /// "Maple Street is still on your iPad. Sign back in here to go on, or forget it on this iPhone and remove the
    /// iPhone on your iPad."
    static func otherAccountLineWithDevice(_ device: String, other: String, household: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "household.page.notice.account.lineWithDevice",
            defaultValue: "\(household) is still on your \(other). Sign back in here to go on, or forget it on this \(device) and remove the \(device) on your \(other).",
            comment: "Household page, under 'Paused: a different iCloud account', when another of the person's devices is in: the household's name, the other device's word, then this device's word twice, e.g. 'Maple Street is still on your iPad. Sign back in here to go on, or forget it on this iPhone and remove the iPhone on your iPad.'")
    }

    static let forgetHere = LocalizedStringResource(
        "household.page.notice.account.forget", defaultValue: "Forget here",
        comment: "Household page, another iCloud account: destructive button; this device forgets the household, which stays on the person's other device")

    // MARK: - Age (`age1`, `age2`)

    /// "Maple Street is paused".
    static func pausedTitle(_ household: String) -> LocalizedStringResource {
        LocalizedStringResource("household.page.notice.limits.title", defaultValue: "\(household) is paused",
                                comment: "Household page notice: communication limits are set for this Apple Account; the household's name")
    }

    static let limitsLine = LocalizedStringResource(
        "household.page.notice.limits.line",
        defaultValue: "Households are turned off because communication limits are set for this Apple Account. Whoever manages it can change that in Screen Time. Nothing is deleted.",
        comment: "Household page, under 'Maple Street is paused'. 'Screen Time' is Apple's feature of that name.")
    static let switchedOffLine = LocalizedStringResource(
        "household.page.notice.switchedOff.line",
        defaultValue: "Households are turned off in this version of Fernlet. Nothing is deleted, and nothing new is shared or arrives.",
        comment: "Household page, under 'Maple Street is paused': an update of Fernlet turned households off for everybody")
    static let underAgeTitle = LocalizedStringResource(
        "household.page.notice.age.title", defaultValue: "Households are available at 13 and older",
        comment: "Household page notice: Apple's age ruling for this account is below 13")
    static let underAgeLine = LocalizedStringResource(
        "household.page.notice.age.line", defaultValue: "Nothing is deleted. If Apple has your age wrong, check it again.",
        comment: "Household page, under 'Households are available at 13 and older'")
    static let checkAge = LocalizedStringResource(
        "household.page.notice.age.check", defaultValue: "Check my age with Apple",
        comment: "Household page, below 13: button; asks Apple to check the person's age again")

    // MARK: - One person left (`alone`)

    static let aloneTitle = LocalizedStringResource(
        "household.page.notice.alone.title", defaultValue: "You're the only one here",
        comment: "Household page notice: everyone else has left the household")
    static let aloneLine = LocalizedStringResource(
        "household.page.notice.alone.line",
        defaultValue: "The house, the pets and the others' recipes are still yours to use. If you lose this device they go with it, so keep a copy, or add a second device.",
        comment: "Household page, under 'You're the only one here'")

    /// "Copy 15 recipes to my book".
    static func copyRecipes(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("household.page.notice.alone.copy", defaultValue: "Copy \(count) recipes to my book",
                                comment: "Household page, the only one left: button; copies the recipes the others put in to this person's own recipe book, e.g. 'Copy 15 recipes to my book'. Needs plural forms.")
    }
}
