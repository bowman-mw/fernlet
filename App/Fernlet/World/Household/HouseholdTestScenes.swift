// HouseholdTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the household screens, so every approved state can be drawn on a simulator without a
// second phone (household spec section 15). `FERNLET_UI_TEST_HOUSEHOLD=<scene>` stages a fixture
// `HouseholdScreenModel` when Fernlet comes to the front (`FernletStore.stageHouseholdTestScene()`); nothing
// real replaces it, and no household store, session or carrier is made. Names, numbers and dates are the
// approved drawings' samples: Maple Street, Mike (you), Rae and Sam.
//
// Scenes, by the drawings' ids: `nohh`, `nouwb`, `page`, `news`, `noic`, the `notes` board one at a time
// (`full`, `noroom`, `ready`, `waiting`, `syncoff`, `basics`, `update`), `acct`, `acct2`, `gone`, `every`,
// `age1`, `age2`, `alone`, `bl2`, `rp2`, `devices`, `ipad`, `o_out`, `o_left`, `o_dev`, `o_keys`; and `table`, the shared table's
// card on Home, Food and Move (step 3b, `a1` and `a2`).
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletHousehold
import Foundation

/// The household's DEBUG test scenes.
nonisolated enum HouseholdTestScenes {
    /// The scene asked for at launch, if any (`UITestSupport.householdScene`).
    @MainActor static var requested: String? { UITestSupport.householdScene }

    /// The scene that stages nothing and turns joining on (`FERNLET_UI_TEST_HOUSEHOLD=join`), so two simulators
    /// or phones can found, join and add by code also with the build's switch off. A real household is made in it.
    static let joiningScene = "join"

    /// The same, with catching up in person on too (`FERNLET_UI_TEST_HOUSEHOLD=join-close`, step 3a), so that two phones
    /// can try the radio also with `HouseholdBuild.catchesUpInPerson` off.
    static let catchUpScene = "join-close"

    /// Whether this launch turns joining on.
    @MainActor static var joiningIsOn: Bool { requested == joiningScene || catchUpIsOn }

    /// Whether this launch turns catching up in person on.
    @MainActor static var catchUpIsOn: Bool { requested == catchUpScene }

    /// Every scene's name.
    static let names = ["table", "nohh", "nouwb", "page", "news", "noic", "full", "noroom", "ready", "waiting", "syncoff",
                        "basics", "update", "acct", "acct2", "gone", "every", "age1", "age2", "alone", "bl2", "rp2",
                        "devices", "ipad", "o_out", "o_left", "o_dev", "o_keys"]

    /// The fixtures' people.
    static let mike = member(1), rae = member(2), sam = member(3)

    /// The fixture for `name` at `now`, or `nil` for a name no scene has.
    static func fixture(named name: String, now: Date = Date()) -> HouseholdScreenModel? {
        if let none = noHousehold(name) { return none }
        var model = page(now: now)
        switch name {
        // `table` adds what Rae's phone asks when Mike is here: Home, Food and Move themselves, with the card (step 3b).
        case "page", "table": break
        case "news":
            model.lines = [.newDevice(id: "added:fixture", adder: "Rae", owner: "Sam")]
            model.showsDateLine = true
        case "noic": model.notices = [.noICloud]
        case "full": model.notices = [.iCloudFull]
        case "noroom": model.notices = [.noRoomToShare]
        case "ready": model.notices = [.gettingReady]
        case "waiting": model.notices = [.changesWaiting(3)]
        case "syncoff": model.notices = [.syncOff]
        case "basics":
            model.sharing = .basics
            model.lines = [.sharesBasics(id: "basics:fixture")]
        case "update": model.notices = [.updateFernlet]
        default:
            guard let changed = otherStanding(name, model: model) else { return nil }
            model = changed
        }
        return model
    }

    /// The two "No household yet" scenes.
    private static func noHousehold(_ name: String) -> HouseholdScreenModel? {
        switch name {
        case "nohh": HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true)
        case "nouwb": HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: false)
        default: nil
        }
    }

    /// The scenes that change where this device stands, or who is there.
    private static func otherStanding(_ name: String, model page: HouseholdScreenModel) -> HouseholdScreenModel? {
        var model = page
        switch name {
        case "acct":
            model.standing = .anotherAccount(hasAnotherOwnDevice: false)
            model.myDevices = Array(page.myDevices.prefix(1))
        case "acct2": model.standing = .anotherAccount(hasAnotherOwnDevice: true)
        case "gone": model.standing = .ownThingsGone
        case "every": model.standing = .nobodyFound(askingToLeave: true)
        case "age1": model.standing = .pausedByAge(.communicationLimits)
        case "age2": model.standing = .pausedByAge(.belowMinimumAge)
        case "alone":
            model.people = Array(page.people.prefix(1))
            model.counts.recipesHere = page.counts.recipesPutIn + 15
        case "bl2": model.people = page.people.map(blockingSam)
        case "rp2": model.title = .household
        case "devices", "ipad": return devices(name, model: model)
        case "o_out": model.standing = .out(.takenOut)
        case "o_left": model.standing = .out(.leftOnAnotherDevice)
        case "o_dev": model.standing = .out(.removedElsewhere)
        case "o_keys":
            model = HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true)
            model.standing = .needsKeys
        default: return nil
        }
        return model
    }

    /// "Your devices" with an iPad that has not opened the household, and the page as an iPad sees it.
    private static func devices(_ name: String, model page: HouseholdScreenModel) -> HouseholdScreenModel {
        var model = page
        if name == "ipad" {
            model.thisDevice = .iPad
            model.canMeetPeople = false
            model.myDevices = [device(4, kind: .iPad, this: true, opened: true, daysAgo: 0),
                               device(5, kind: .iPhone, this: false, opened: true, daysAgo: 30)]
        } else {
            model.myDevices = [device(5, kind: .iPhone, this: true, opened: true, daysAgo: 30),
                               device(4, kind: .iPad, this: false, opened: false, daysAgo: 0)]
            model.mayRemoveThisDevice = false
        }
        return model
    }

    /// Maple Street, scrolled out (`page`): three people, an iPhone and an iPad, every part on.
    static func page(now: Date) -> HouseholdScreenModel {
        var model = HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true)
        model.standing = .active
        model.title = .named("Maple Street")
        model.people = [
            HouseholdPerson(member: mike, name: "Mike", look: nil, isMe: true, lastCaughtUp: nil, isBlocked: false),
            HouseholdPerson(member: rae, name: "Rae", look: nil, isMe: false, lastCaughtUp: now.addingTimeInterval(-2 * 3_600),
                            isBlocked: false),
            HouseholdPerson(member: sam, name: "Sam", look: nil, isMe: false, lastCaughtUp: lastSunday(before: now),
                            isBlocked: false)
        ]
        model.myDevices = [device(5, kind: .iPhone, this: true, opened: true, daysAgo: 30),
                           device(4, kind: .iPad, this: false, opened: true, daysAgo: 10)]
        model.mayRemoveThisDevice = true
        model.parts = HouseholdPart.allCases.map { HouseholdPartSwitch(part: $0, isOn: true) }
        model.counts = HouseholdCounts(recipesPutIn: 9, productsPutIn: 17, recipesHere: 24, changesWaiting: 0)
        return model
    }

    /// A fixture person's id.
    private static func member(_ byte: UInt8) -> HouseholdMemberID {
        HouseholdMemberID(unchecked: Data(repeating: byte, count: HouseholdMemberID.byteCount))
    }

    /// A fixture device of Mike's.
    private static func device(_ byte: UInt8, kind: HouseholdDeviceKind, this: Bool, opened: Bool,
                               daysAgo: Double) -> HouseholdDevice {
        HouseholdDevice(signingKey: Data(repeating: byte, count: 32), kind: kind, isThisDevice: this, hasOpened: opened,
                        addedAt: Date().addingTimeInterval(-daysAgo * 86_400))
    }

    /// Sam, blocked (`bl2`).
    private static func blockingSam(_ person: HouseholdPerson) -> HouseholdPerson {
        guard person.member == sam else { return person }
        return HouseholdPerson(member: person.member, name: person.name, look: nil, isMe: false,
                               lastCaughtUp: person.lastCaughtUp, isBlocked: true)
    }

    /// The Sunday before `now` ("Last caught up Sunday").
    private static func lastSunday(before now: Date) -> Date {
        Calendar.current.nextDate(after: now.addingTimeInterval(-86_400), matching: DateComponents(weekday: 1),
                                  matchingPolicy: .nextTime, direction: .backward) ?? now.addingTimeInterval(-3 * 86_400)
    }
}
#endif
