// HouseholdGymTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the home gym's screens in a household (step 3d), one a drawing, so each can be drawn on a simulator without a
// second phone. `FERNLET_UI_TEST_HOUSEHOLD_GYM=<scene>` names one; ``HouseholdGymTestSceneHost`` opens the app's own screen on a
// store in memory, with the drawing's places in it and the home gym staged. Nothing real is read, asked or kept. The switch and the
// buttons act on the staged home gym (``HouseholdGymSceneRoom``).
//
// Scenes: the drawing's `h0` to `h19` (`h14` and `h19` have no household on the screen, as with the home gym switched off here and
// after the duress code), `h16b` and `h16c` (the two other notices of h16), and what isn't drawn: `h_full`, `h_ready`, `h_units` (two
// units), `h_alone` (a place from the card), `h_empty` (a place with nothing of its own), `h_several`, `h_copy`.
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// What a scene opens.
enum HouseholdGymSceneScreen: Equatable {
    case spaces, adding, suggest, plan
    case equipment(UUID)
    case ask(HouseholdGymAsk)
}

/// One scene: the screen, the saved places and the home gym behind it.
struct HouseholdGymScene {
    let screen: HouseholdGymSceneScreen
    var places = [HouseholdGymFixtures.home, HouseholdGymFixtures.fullGym]
    let board: HouseholdGymBoard
}

/// The home gym's DEBUG test scenes.
enum HouseholdGymTestScenes {
    typealias Fix = HouseholdGymFixtures

    /// The scene asked for at launch, if any (`UITestSupport.householdGymScene`).
    static var requested: String? { UITestSupport.householdGymScene.flatMap { names.contains($0) ? $0 : nil } }

    /// The drawing's scenes.
    nonisolated static let drawn = (0 ... 19).map { "h\($0)" }
    /// Every scene's name.
    nonisolated static let names = drawn + ["h16b", "h16c", "h_full", "h_ready", "h_units", "h_alone", "h_empty", "h_several", "h_copy"]

    /// The scene `name`, or nil for a name no scene has.
    static func scene(named name: String) -> HouseholdGymScene? {
        placeScene(name) ?? askScene(name) ?? listScene(name) ?? otherScene(name)
    }

    /// Choosing the place, and the place without the household's list.
    private static func placeScene(_ name: String) -> HouseholdGymScene? {
        let home = Fix.home.id
        switch name {
        case "h0", "h14": return HouseholdGymScene(screen: .equipment(home), board: HouseholdGymBoard())
        case "h1": return HouseholdGymScene(screen: .equipment(home), board: Fix.board(HouseholdGymList()))
        case "h4": return HouseholdGymScene(screen: .spaces, board: Fix.board(place: home))
        case "h5": return HouseholdGymScene(screen: .adding, places: [Fix.fullGym], board: Fix.board())
        case "h13": return HouseholdGymScene(screen: .equipment(home), board: Fix.board())
        case "h18": return HouseholdGymScene(screen: .spaces, board: Fix.left())
        case "h_copy": return HouseholdGymScene(screen: .spaces, board: Fix.left(isCopy: true))
        case "h19": return HouseholdGymScene(screen: .spaces, board: HouseholdGymBoard())
        case "h_empty": return HouseholdGymScene(screen: .equipment(Fix.garage.id), places: [Fix.fullGym, Fix.garage], board: Fix.board(HouseholdGymList()))
        default: return nil
        }
    }

    /// The questions, by themselves.
    private static func askScene(_ name: String) -> HouseholdGymScene? {
        let own = HouseholdGymList(Fix.home)
        switch name {
        case "h2": return HouseholdGymScene(screen: .ask(.putIn(own: own)), board: Fix.board(HouseholdGymList()))
        case "h3": return HouseholdGymScene(screen: .ask(.use(list: Fix.list, hasOwn: true, missing: own.missing(from: Fix.list))), board: Fix.board())
        case "h11": return HouseholdGymScene(screen: .ask(.useOwn(own: own)), board: Fix.board(place: Fix.home.id))
        case "h12": return HouseholdGymScene(screen: .ask(.keepCopy), board: Fix.board(place: Fix.home.id, hasOwn: false))
        default: return nil
        }
    }

    /// The household's list, and what stands over it.
    private static func listScene(_ name: String) -> HouseholdGymScene? {
        var board = Fix.board(place: Fix.home.id)
        switch name {
        case "h6", "h15": break
        case "h7": board.news = Fix.kettlebell
        case "h8": board.list = HouseholdGymList()
        case "h16": board.notice = .changesWaiting(1)
        case "h16b": board.notice = .noICloud
        case "h16c": board.notice = .updateFernlet
        case "h_full": board.notice = .iCloudFull
        case "h_ready":
            board.list = HouseholdGymList()
            board.hold = .gettingReady
        case "h17": board.hold = .paused
        case "h_units": board.list = Fix.twoUnits
        case "h_alone": board.placeHasOwnList = false
        default: return nil
        }
        return HouseholdGymScene(screen: .equipment(Fix.home.id), board: board)
    }

    /// The Suggest sheet and today's plan.
    private static func otherScene(_ name: String) -> HouseholdGymScene? {
        var board = Fix.board(place: Fix.home.id)
        switch name {
        case "h9": return HouseholdGymScene(screen: .suggest, board: board)
        case "h10": board.question = HouseholdGymPlanQuestion(dayKey: "", gone: [.gear(GymEquipment.weightBench.rawValue)])
        case "h_several":
            board.question = HouseholdGymPlanQuestion(dayKey: "", gone: [.gear(GymEquipment.weightBench.rawValue), .gear(GymEquipment.dumbbells.rawValue)])
        default: return nil
        }
        return HouseholdGymScene(screen: .plan, board: board)
    }
}

/// The household's side of a scene: the switch, the list and the buttons act on the staged home gym, as the store does on a real one.
final class HouseholdGymSceneRoom {
    private weak var store: FernletStore?

    init(_ store: FernletStore) { self.store = store }

    /// Changes the staged home gym.
    func change(_ edit: (inout HouseholdGymBoard) -> Void) {
        guard let store else { return }
        var board = store.household.gym
        edit(&board)
        store.household.showGym(board)
    }

    /// Rae takes the weight bench off.
    func raeTakesTheBenchOff() { change { $0.list.gear.remove(GymEquipment.weightBench.rawValue) } }

    func actions() -> HouseholdGymActions {
        HouseholdGymActions(
            turnOn: { [weak self] place, hasOwnList, start in
                self?.change { board in
                    if case .adding(let own) = start { board.list = board.list.adding(own) }
                    board.place = place
                    board.placeHasOwnList = hasOwnList
                }
            },
            turnOff: { [weak self] in self?.turnOff() },
            save: { [weak self] _, to in self?.change { $0.list = to } },
            closeNews: { [weak self] in self?.change { $0.news = [] } },
            updatePlan: { [weak self] in self?.change { $0.question = nil } },
            keepPlan: { [weak self] in self?.change { $0.question = nil } },
            closeLeft: { [weak self] in self?.change { $0.left = nil } })
    }

    /// A place without a list of its own gets the copy first, as in the store.
    private func turnOff() {
        guard let store else { return }
        let board = store.household.gym
        if !board.placeHasOwnList {
            var places = store.settings.workoutLocations
            if let index = places.firstIndex(where: { $0.id == board.place }) { places[index] = board.list.applied(to: places[index], unit: HouseholdGymFixtures.unit) }
            store.setWorkoutLocations(places, activeID: store.settings.activeWorkoutLocationID)
        }
        change { $0.place = nil }
    }
}

/// A store in memory with a scene's places, and the home gym staged over it.
enum HouseholdGymSceneStore {
    static func make(_ scene: HouseholdGymScene) -> (store: FernletStore, room: HouseholdGymSceneRoom) {
        let isIn = scene.board.isOn
        let model = isIn ? HouseholdTestScenes.page(now: Date()) : HouseholdScreenModel.notInOne(device: .iPhone, canMeetPeople: true)
        let store = HouseholdRecipeSceneStore.make(HouseholdRecipeScene(screen: .book, model: model, board: HouseholdRecipeBoard(), book: [], saved: []))
        store.setWorkoutLocations(scene.places, activeID: scene.places.first?.id)
        store.household.stage(model, gym: scene.board)
        let room = HouseholdGymSceneRoom(store)
        store.household.gymActions = room.actions()
        if scene.screen == .plan {
            store.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
            store.household.showGym(scene.board)
        }
        return (store, room)
    }
}

/// Opens one scene on a store of its own.
struct HouseholdGymTestSceneHost: View {
    /// The scene's name.
    let name: String
    @State private var made: (store: FernletStore, room: HouseholdGymSceneRoom)?
    @State private var scene: HouseholdGymScene?
    @State private var showsSheet = true
    @State private var ask: HouseholdGymAsk?

    var body: some View {
        Group {
            if let made, let scene { screen(scene, made.store, made.room) } else { FernletDottedPage().ignoresSafeArea() }
        }
        .task {
            guard made == nil, let wanted = HouseholdGymTestScenes.scene(named: name) else { return }
            made = HouseholdGymSceneStore.make(wanted)
            if case .ask(let question) = wanted.screen { ask = question }
            scene = wanted
        }
    }

    @ViewBuilder
    private func screen(_ scene: HouseholdGymScene, _ store: FernletStore, _ room: HouseholdGymSceneRoom) -> some View {
        switch scene.screen {
        case .spaces: over { WorkoutLocationSetupView(store: store).fernletSheet() }
        case .adding: over { WorkoutLocationSetupView(store: store, startsAdding: true).fernletSheet() }
        case .suggest, .plan: over { WorkoutSuggestionSheet(store: store).fernletSheet() }
        case .equipment(let place):
            over {
                WorkoutLocationSetupView(store: store, editing: place).fernletSheet()
                    // Not a person's button: a UI test taps it to have somebody else change the open list.
                    .overlay(alignment: .topTrailing) { if name == "h15" { raesButton(room) } }
            }
            .overlay(alignment: .bottom) { saved(store) }
        case .ask:
            FernletDottedPage().ignoresSafeArea()
                .householdGymPrompt($ask, household: scene.board.household, place: scene.places.first?.displayedName ?? "") { _ in }
        }
    }

    private func raesButton(_ room: HouseholdGymSceneRoom) -> some View {
        Button { room.raeTakesTheBenchOff() } label: { Color.clear.frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: "Rae"))
            .accessibilityIdentifier("scene.rae")
    }

    /// What the places and the home gym have once the sheet is closed, for a UI test to read.
    private func saved(_ store: FernletStore) -> some View {
        let gym = store.household.gym, active = store.settings.workoutLocations.first
        return Text(verbatim: "own \(active?.ownedEquipment.count ?? 0) list \(gym.list.thingCount)+\(gym.list.weightCount) \(gym.place == nil ? "off" : "on") places \(store.settings.workoutLocations.count)")
            .font(.caption2)
            .accessibilityIdentifier("scene.saved")
    }

    private func over(@ViewBuilder _ content: @escaping () -> some View) -> some View {
        FernletDottedPage().ignoresSafeArea().sheet(isPresented: $showsSheet) { content().worldDesignLanguage() }
    }
}
#endif
