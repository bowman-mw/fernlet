// HouseholdScreenModel.swift
// Fernlet
//
// Everything the approved household screens show (household spec section 15; the drawings in the shared
// notes' `household-joining-2c/screens.js`), as one plain value. One pure function builds it
// (`HouseholdScreenModel+Building.swift`) from the replica, the carrier's health and what this device
// keeps for itself; no view ever waits on the household's session (an ordinary refresh is half a second
// at the bounds).
//
// Names, numbers and dates here are what a screen draws; the words around them are the screens' own copy.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Where this device stands in a household, as the household page and its dialogs say it.
nonisolated enum HouseholdStanding: Equatable, Sendable {
    /// No household on this device: "No household yet" (`nohh`, or `nouwb` on a device that can't meet people).
    case noHousehold
    /// In, reading and writing (`page`).
    case active
    /// Paused by an age ruling or a guardian's limits (`age1`, `age2`). Nothing is deleted, and Leave stays.
    case pausedByAge(HouseholdAgePause)
    /// Another Apple Account is signed in (`acct`; `acct2` when another device of this person's is in).
    case anotherAccount(hasAnotherOwnDevice: Bool)
    /// This person's own things are gone from iCloud (`gone`): Share again, or Leave.
    case ownThingsGone
    /// iCloud shows none of the others (`every`). `askingToLeave` once a day has passed: the dialog then asks.
    case nobodyFound(askingToLeave: Bool)
    /// This device is out, and how that happened (`o_out`, `o_left`, `o_dev`; nothing to say for the two
    /// that were done here).
    case out(HouseholdEnding)
    /// Fernlet was deleted and put back, and the household's keys this device kept cannot be used (`o_keys`):
    /// still in, with nothing to read until another device of the person's shows the code, or someone who
    /// lives there is met. The name is not known here.
    case needsKeys

    /// Whether this device still takes part: everything but ``noHousehold`` and ``out(_:)``.
    var isIn: Bool {
        switch self {
        case .noHousehold, .out: false
        case .active, .pausedByAge, .anotherAccount, .ownThingsGone, .nobodyFound, .needsKeys: true
        }
    }
}

/// How this device came to be out. One device out is never the person out: only the two `left` and
/// `takenOut` cases say the person is.
nonisolated enum HouseholdEnding: Equatable, Sendable {
    /// The person left, from this device.
    case leftHere
    /// The person removed this device, from this device, and stays in on another.
    case removedHere
    /// The person left on another device of theirs (`o_left`).
    case leftOnAnotherDevice
    /// Someone took the person out (`o_out`). Never says who.
    case takenOut
    /// This device was taken out elsewhere and the person is still in on another device (`o_dev`).
    case removedElsewhere
}

/// The household's name as this device shows it.
nonisolated enum HouseholdTitle: Equatable, Sendable {
    /// The name the household chose.
    case named(String)
    /// "Household": no name has arrived yet, or this device reported the name (`rp2`).
    case household
}

/// How the household shares food (`share`). It sets where new things start, for everyone there.
nonisolated enum HouseholdSharing: Equatable, Sendable {
    /// "We share most meals": family, partners, anyone who cooks for each other.
    case mostMeals
    /// "We share the basics": roommates.
    case basics
}

/// What a device is, as the screens name it ("This iPhone", "iPad").
nonisolated enum HouseholdDeviceKind: String, Equatable, Sendable {
    /// An iPhone.
    case iPhone
    /// An iPad.
    case iPad
    /// Not known yet: another device whose own row has not arrived.
    case unknown
}

/// One person who lives there (`page`, "Who lives here").
nonisolated struct HouseholdPerson: Equatable, Identifiable, Sendable {
    /// The person.
    let member: HouseholdMemberID
    /// Their name as they wrote it, or `nil` until their row has arrived.
    let name: String?
    /// Their companion's look, when this device knows it; Sprout's own look is drawn otherwise.
    let look: CompanionAppearance?
    /// Whether this is the person holding this device ("You").
    let isMe: Bool
    /// When this device last met one of their devices in person ("Last caught up today"); `nil` for never,
    /// and for oneself. It says nothing about when they use Fernlet.
    let lastCaughtUp: Date?
    /// Whether the person holding this device has blocked them (`bl2`: "Blocked").
    let isBlocked: Bool

    /// The person's id, as hex.
    var id: String { member.hex }
}

/// One of this person's own devices (`devices`, "Your devices").
nonisolated struct HouseholdDevice: Equatable, Identifiable, Sendable {
    /// The device's signing key: how the household names a device.
    let signingKey: Data
    /// What it is.
    let kind: HouseholdDeviceKind
    /// Whether it is this device ("This iPhone").
    let isThisDevice: Bool
    /// Whether it has opened the household ("Not opened yet" when `false`): its own row is on its person's
    /// shelf. Always known from the core's device rows; `nil` is kept for fixtures that leave it open.
    let hasOpened: Bool?
    /// When it was put in ("iPhone added 4 November").
    let addedAt: Date

    /// The device's id, as hex.
    var id: String { HouseholdHexText.string(signingKey) }
}

/// One part's switch for this device (`page`, "Shared on this device").
nonisolated struct HouseholdPartSwitch: Equatable, Identifiable, Sendable {
    /// The part.
    let part: HouseholdPart
    /// Whether it is on here. Off hides that part here, and sends nothing of it from here.
    let isOn: Bool

    /// The part's frozen token.
    var id: String { part.rawValue }
}

/// A line at the top of the household page, shown from the moment this device first sees it until it is
/// closed with ×. Which were shown and closed is a mark on this device only (``HouseholdLineMarks``).
nonisolated enum HouseholdLine: Equatable, Identifiable, Sendable {
    /// "Rae added a new device for Sam. If that surprises you, ask them." (`news`). Shown also when one has
    /// blocked either person; the names are the ones this device showed before the device came in.
    case newDevice(id: String, adder: String?, owner: String?)
    /// "Maple Street now shares the basics. New recipes, dishes and leftovers start just yours." (`notes`).
    case sharesBasics(id: String)

    /// The line's mark id.
    var id: String {
        switch self {
        case .newDevice(let id, _, _), .sharesBasics(let id): id
        }
    }
}

/// A notice on the household page, shown one at a time (`noic`, `notes`) and nowhere else.
nonisolated enum HouseholdNotice: Equatable, Sendable {
    /// "No iCloud on this iPhone." Dishes, leftovers and walks work; the rest waits.
    case noICloud
    /// "Not shared yet: your iCloud is full."
    case iCloudFull
    /// "iCloud had no room for this." A family that shares storage can get it with space left.
    case noRoomToShare
    /// "Getting Maple Street ready." The first reading from iCloud is under way.
    case gettingReady
    /// "3 changes are waiting." Only while offline and something of one's own waits.
    case changesWaiting(Int)
    /// "Update Fernlet." Someone has a newer Fernlet; some things can't be changed here.
    case updateFernlet
    /// "iCloud sync is off on this iPhone." Shown once, closed with ×.
    case syncOff
}

/// The numbers the screens show (`leave`, `del1`, `alone`, and the bottom note of `notes`).
nonisolated struct HouseholdCounts: Equatable, Sendable {
    /// "Recipes you put in · 9": this person's recipes in the household.
    var recipesPutIn = 0
    /// "Versions and products · 17": this person's recipe versions, products and hand-made foods.
    var productsPutIn = 0
    /// The versions among them.
    var versionsPutIn = 0
    /// "A copy of every recipe here · 24": every recipe in the household.
    var recipesHere = 0
    /// Changes of this person's still to go up ("3 changes are waiting").
    var changesWaiting = 0

    /// "Copy 15 recipes to my book": the recipes others put in.
    var othersRecipes: Int { max(0, recipesHere - recipesPutIn - versionsPutIn) }
}

/// Everything the approved household screens show, for one device at one moment. Built by
/// ``build(_:)``; a decoy session never has one (``HouseholdState/forget()``).
nonisolated struct HouseholdScreenModel: Equatable, Sendable {
    /// Where this device stands.
    var standing: HouseholdStanding = .noHousehold
    /// Whether the person left here and the others have not been told yet.
    var leavingIsUnsent = false
    /// The household's name, or "Household".
    var title: HouseholdTitle = .household
    /// How the household shares food. Most meals until a setting has arrived.
    var sharing: HouseholdSharing = .mostMeals
    /// Who lives there: this person first, then the others by name.
    var people: [HouseholdPerson] = []
    /// Everyone who is in, in the order they joined: the order the house draws them in (step 4a).
    var joinedOrder: [HouseholdMemberID] = []
    /// This person's devices that are in: this one first, then by when they were added.
    var myDevices: [HouseholdDevice] = []
    /// This device's part switches, in the page's order.
    var parts: [HouseholdPartSwitch] = []
    /// Whether "Catch up in person" is on for this device (step 3a); `nil` where there is no such switch: in a build that
    /// does not catch up in person, and with no household open.
    var catchUpIsOn: Bool?
    /// The lines at the top of the page, oldest first.
    var lines: [HouseholdLine] = []
    /// Whether "Check the date and time" shows: only while held rows come from two or more shelves.
    var showsDateLine = false
    /// The notices that are true now, most pressing first; the page shows ``notice``.
    var notices: [HouseholdNotice] = []
    /// Why this person's things wait now, for the line of a recipe's own switch (step 2d); `nil` when nothing holds them.
    var recipeWait: HouseholdRecipeWait?
    /// The numbers.
    var counts = HouseholdCounts()
    /// What this device is.
    var thisDevice: HouseholdDeviceKind = .unknown
    /// Whether this device can meet someone new (ultra-wideband): `nouwb` and `ipadadd` when not.
    var canMeetPeople = true
    /// Whether Remove this device is offered: another device of this person's is in and has opened the
    /// household (spec section 18).
    var mayRemoveThisDevice = false

    /// No household on a device of this kind.
    static func notInOne(device: HouseholdDeviceKind, canMeetPeople: Bool) -> HouseholdScreenModel {
        var model = HouseholdScreenModel()
        model.thisDevice = device
        model.canMeetPeople = canMeetPeople
        return model
    }

    /// The one notice the page shows now.
    var notice: HouseholdNotice? { notices.first }

    /// Whether the others' recipes can't be copied from this device: recipes are off on it, and it holds none, since they were
    /// off when those arrived. What it does hold is copied whatever the switch says.
    var othersRecipesAreNotHere: Bool {
        parts.first { $0.part == .recipes }?.isOn == false && counts.othersRecipes == 0 && !isAlone
    }

    /// Whether this person is the only one left (`alone`).
    var isAlone: Bool { standing.isIn && people.count == 1 }

    /// What the Settings tile says: the household's name while this device is in one, `nil` for "Not in one".
    var tileTitle: HouseholdTitle? { standing.isIn ? title : nil }
}

/// Hex for ids the household names by bytes.
nonisolated enum HouseholdHexText {
    /// `bytes` as lower-case hex.
    static func string(_ bytes: Data) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
