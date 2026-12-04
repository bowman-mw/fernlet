// HouseholdPageTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the household page's screens (household spec section 15), one a screen state, so each can
// be drawn on a simulator without a second phone. `FERNLET_UI_TEST_HOUSEHOLD_PAGE=<scene>` opens Settings on
// Household (with `FERNLET_UI_TEST_OPEN_SHEET=settings`) and draws the scene's fixture in place of the household's
// model, with the sub-page, sheet or prompt it names already open. Nothing real changes, and every button does
// nothing. The fixtures are the foundation's (`HouseholdTestScenes`): Maple Street, Mike (you), Rae and Sam.
//
// Scenes, by the drawings' ids: `nohh`, `nouwb`, `page`, `news`, `person`, `name`, `devices`, `rmdev`, `leave`,
// `takeout`, `takeout2`, `o_out`, `o_left`, `o_dev`, `o_keys`, `noic`, the `notes` one at a time (`notes-full`,
// `notes-noroom`, `notes-ready`, `notes-waiting`, `notes-syncoff`, `notes-basics`, `notes-update`), `acct`,
// `acct2`, `gone`, `every`, `bl1`, `bl2`, `rp1`, `rp2`, `rp3` (Report Sam?, then any reason), `age1`, `age2`,
// `alone`, `ipadadd`. Delete everything's card (`del1`) is drawn by that sheet once its host passes it.
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletHousehold
import Foundation

/// One household page test scene: the model drawn, what opens with the page, and whether the keys are missing.
nonisolated struct HouseholdPageScene: Equatable {
    /// The model the page draws.
    var model: HouseholdScreenModel
    /// What opens with it.
    var opening = HouseholdPageOpening.page
    /// Whether this device needs the household's keys (`o_keys`).
    var needsKeys = false
}

/// The household page's DEBUG test scenes.
nonisolated enum HouseholdPageTestScenes {
    /// The scene asked for at launch, if any.
    static var requested: String? { ProcessInfo.processInfo.environment["FERNLET_UI_TEST_HOUSEHOLD_PAGE"] }

    /// Every scene's name.
    static let names = ["nohh", "nouwb", "page", "news", "person", "name", "devices", "rmdev", "leave", "takeout", "takeout2",
                        "o_out", "o_left", "o_dev", "o_keys", "noic", "notes-full", "notes-noroom", "notes-ready",
                        "notes-waiting", "notes-syncoff", "notes-basics", "notes-update", "acct", "acct2", "gone", "every",
                        "bl1", "bl2", "rp1", "rp2", "rp3", "age1", "age2", "alone", "ipadadd"]

    /// The foundation's fixture each `notes-…` scene draws.
    private static let notes = ["notes-full": "full", "notes-noroom": "noroom", "notes-ready": "ready",
                                "notes-waiting": "waiting", "notes-syncoff": "syncoff", "notes-basics": "basics",
                                "notes-update": "update"]

    /// The scene asked for at launch, built now.
    static func requestedScene() -> HouseholdPageScene? {
        requested.flatMap { scene(named: $0) }
    }

    /// The scene `name` at `now`, or `nil` for a name no scene has.
    static func scene(named name: String, now: Date = Date()) -> HouseholdPageScene? {
        if let fixture = notes[name] { return HouseholdTestScenes.fixture(named: fixture, now: now).map { HouseholdPageScene(model: $0) } }
        if let opened = openedScene(name, now: now) { return opened }
        let foundation = ["nohh", "nouwb", "page", "news", "noic", "acct", "acct2", "gone", "every", "age1", "age2", "alone",
                          "bl2", "devices", "o_out", "o_left"]
        guard foundation.contains(name), let model = HouseholdTestScenes.fixture(named: name, now: now) else { return nil }
        return HouseholdPageScene(model: model, opening: name == "devices" ? .devices(removing: false) : .page)
    }

    /// The scenes that open a sub-page, a sheet or a prompt.
    private static func openedScene(_ name: String, now: Date) -> HouseholdPageScene? {
        let page = HouseholdTestScenes.page(now: now)
        let sam = HouseholdTestScenes.sam
        switch name {
        case "person": return HouseholdPageScene(model: page, opening: .person(sam, nil))
        case "takeout": return HouseholdPageScene(model: page, opening: .person(sam, .takeOut))
        case "takeout2": return HouseholdPageScene(model: homeOfTwo(page), opening: .person(sam, .takeOut))
        case "bl1": return HouseholdPageScene(model: page, opening: .person(sam, .block))
        case "rp1", "rp3": return HouseholdPageScene(model: page, opening: .person(sam, .report))
        case "name": return HouseholdPageScene(model: page, opening: .name(reporting: false))
        case "rp2": return HouseholdPageScene(model: page, opening: .name(reporting: true))
        case "leave": return HouseholdPageScene(model: page, opening: .leave)
        case "o_keys": return HouseholdPageScene(model: page, needsKeys: true)
        case "rmdev": return HouseholdPageScene(model: onIPad(page), opening: .devices(removing: true))
        case "ipadadd": return HouseholdPageScene(model: onIPad(page), opening: .cantAdd)
        case "o_dev":
            var model = onIPad(page)
            model.standing = .out(.removedElsewhere)
            return HouseholdPageScene(model: model)
        default: return nil
        }
    }

    /// Maple Street on Mike's iPad, his iPhone in and opened: it can't meet people, and may be removed.
    private static func onIPad(_ page: HouseholdScreenModel) -> HouseholdScreenModel {
        var model = page
        model.thisDevice = .iPad
        model.canMeetPeople = false
        model.myDevices = [HouseholdDevice(signingKey: Data(repeating: 4, count: 32), kind: .iPad, isThisDevice: true,
                                           hasOpened: true, addedAt: Date().addingTimeInterval(-86_400)),
                           HouseholdDevice(signingKey: Data(repeating: 5, count: 32), kind: .iPhone, isThisDevice: false,
                                           hasOpened: true, addedAt: Date().addingTimeInterval(-30 * 86_400))]
        model.mayRemoveThisDevice = true
        return model
    }

    /// Mike and Sam alone in Maple Street (`takeout2`).
    private static func homeOfTwo(_ page: HouseholdScreenModel) -> HouseholdScreenModel {
        var model = page
        model.people = page.people.filter { $0.isMe || $0.member == HouseholdTestScenes.sam }
        return model
    }
}
#endif
