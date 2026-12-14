import FernletDomainModel
import FernletUI
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// The home gym's screens in a household (step 3d): every drawn state has a scene that draws, the words are the approved ones in all
/// three languages with their plurals, and the rules of the equipment page that need no screen. With no household, with the home gym
/// switched off here and in a decoy, the board is empty and everything is today's.
@MainActor
@Suite struct HouseholdGymScreensTests {
    typealias Fix = HouseholdGymFixtures

    private func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }
    private func weight(_ value: Double, _ unit: LoadUnit = .lb) throws -> HouseholdGymWeight { try #require(HouseholdGymWeight(value, unit: unit)) }
    private let bench = HouseholdGymThing.gear(GymEquipment.weightBench.rawValue)

    // MARK: - Scenes

    @Test(arguments: HouseholdGymTestScenes.names) func everySceneIsAFixtureWithNothingRealBehindIt(_ name: String) throws {
        let scene = try #require(HouseholdGymTestScenes.scene(named: name))
        let made = HouseholdGymSceneStore.make(scene)
        #expect(made.store.household.gym == scene.board && made.store.householdRuntime == nil)
        #expect(made.store.settings.workoutLocations.map(\.id) == scene.places.map(\.id))
        if case .equipment(let place) = scene.screen { #expect(scene.places.contains { $0.id == place }) }
        if scene.screen == .plan { #expect(made.store.currentGuidedWorkoutPlan != nil) }
    }

    @Test func theDrawingsTwentyScenesAreThereAndNoOther() {
        let names = HouseholdGymTestScenes.names
        #expect(HouseholdGymTestScenes.drawn == (0 ... 19).map { "h\($0)" } && Set(names).count == names.count)
        #expect(HouseholdGymTestScenes.scene(named: "no such scene") == nil)
        #expect(Set(names).isDisjoint(with: HouseholdTestScenes.names + HouseholdJoinTestScenes.names + HouseholdRecipeTestScenes.names + HouseholdFoodTestScenes.names))
    }

    /// On the smallest phone, at the default size and at AX3, every scene's screen comes up and nothing on it is wider than the screen.
    @Test(arguments: HouseholdGymTestScenes.names) func everySceneFitsAcrossTheSmallestPhone(_ name: String) async throws {
        let phone = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for size in [DynamicTypeSize.large, .accessibility3] {
            let window = UIWindow(windowScene: phone)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
            window.rootViewController = UIHostingController(rootView: HouseholdGymTestSceneHost(name: name).environment(\.dynamicTypeSize, size))
            window.isHidden = false
            defer { window.isHidden = true }
            let isUp = await HouseholdAppRig.wait { Self.pages(in: window).contains { $0.contentSize.height > 60 } }
            #expect(isUp, "\(size): the screen never came up")
            window.layoutIfNeeded()
            for page in Self.pages(in: window) {
                #expect(page.contentSize.width <= page.bounds.width + 1 && page.bounds.width <= 375, "\(size): \(page.contentSize.width) pt in \(page.bounds.width)")
            }
            window.rootViewController?.dismiss(animated: false)
        }
    }

    /// Every scroll view in `window`, those of a sheet over it included.
    private static func pages(in window: UIWindow) -> [UIScrollView] {
        var found: [UIScrollView] = [], waiting: [UIView] = [window]
        // R2: each view of the window once.
        while let view = waiting.popLast() {
            if let page = view as? UIScrollView, !(page is UITextView), page.bounds.width > 0 { found.append(page) }
            waiting += view.subviews
        }
        return found
    }

    // MARK: - Words

    private static func catalog() throws -> [String: Any] {
        let data = try Data(contentsOf: RepoRoot.url.appendingPathComponent("App/Fernlet/Localizable.xcstrings"))
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(file["strings"] as? [String: Any])
    }

    /// Every string unit of one language of one entry, its plural forms and substitutions too.
    private static func units(_ entry: Any?, _ language: String) -> [(value: String, state: String)] {
        let all = (entry as? [String: Any])?["localizations"] as? [String: Any]
        var found: [(String, String)] = [], waiting: [Any] = all?[language].map { [$0] } ?? []
        // R2: each node of one catalog entry once.
        while let node = waiting.popLast() as? [String: Any] {
            if let value = node["value"] as? String, let state = node["state"] as? String { found.append((value, state)) }
            waiting += node.values.filter { $0 is [String: Any] }
        }
        return found
    }

    /// The owner approved these on 2026-12-13 (`words_3d.txt`).
    @Test func theWordsAreTheApprovedOnes() throws {
        let catalog = try Self.catalog()
        let approved: [(key: String, en: String, es: String, mx: String?)] = [
            ("switch", "This place is the household's", "Este lugar es del hogar", nil),
            ("list.everyone", "Anyone here can change this list, and it changes for everyone.", "Cualquiera de aquí puede cambiar esta lista, y cambia para todos.", nil),
            ("list.weights", "Weights we have", "Pesas que tenemos", nil),
            ("list.private", "Your plan, workouts and weights lifted stay yours. Only what's in the room is shared.",
             "Tu plan, tus entrenos y los pesos que levantas siguen siendo solo tuyos. Solo se comparte lo que hay en la sala.",
             "Tu plan, tus entrenamientos y los pesos que levantas siguen siendo solo tuyos. Solo se comparte lo que hay en el cuarto."),
            ("putIn", "Put your list in?", "¿Compartir tu lista?", nil),
            ("use.yours", "Your own list for this place stays saved on your devices, and nothing on it changes.",
             "Tu lista de este lugar sigue guardada en tus dispositivos, y nada cambia en ella.", nil),
            ("empty.line", "Tick what's in the room. Until then, suggestions here use only your body weight.",
             "Marca lo que hay en la sala. Hasta entonces, las sugerencias de aquí usan solo tu peso corporal.",
             "Marca lo que hay en el cuarto. Hasta entonces, las sugerencias de aquí usan solo tu peso corporal."),
            ("gone.weightBench", "The weight bench isn't in the home gym now", "El banco de pesas ya no está en el gimnasio en casa", nil),
            ("gone.line.it", "Today's plan uses it.", "El plan de hoy lo usa.", nil),
            ("new.line.it.feminine", "Your next plan can use it.", "Tu próximo plan puede usarla.", nil),
            ("paused.line", "Suggestions still use this list, but you can't change it.", "Las sugerencias siguen usando esta lista, pero no puedes cambiarla.", nil),
            ("noICloud.line", "Your changes to the home gym wait here until you sign in to iCloud in the Settings app.",
             "Tus cambios en el gimnasio en casa esperan aquí hasta que inicies sesión en iCloud en la app Ajustes.",
             "Tus cambios en el gimnasio en casa esperan aquí hasta que inicies sesión en iCloud en la app Configuración."),
            ("stop.yes", "Keep a copy", "Quedarme una copia", "Quedarme con una copia")
        ]
        for line in approved {
            let entry = catalog["household.gym." + line.key]
            #expect(Self.units(entry, "en").map(\.value) == [line.en] && Self.units(entry, "es").map(\.value) == [line.es], "\(line.key)")
            #expect(Self.units(entry, "es-MX").map(\.value) == [line.mx ?? line.es], "\(line.key)")
        }
        // Every Spanish line of the step waits for the Spanish review.
        let keys = catalog.keys.filter { $0.hasPrefix("household.gym.") }
        #expect(keys.count > 100)
        for key in keys {
            for language in ["es", "es-MX", "es-419"] {
                let units = Self.units(catalog[key], language)
                #expect(!units.isEmpty && units.allSatisfy { $0.state == "needs_review" }, "\(key) \(language)")
            }
        }
    }

    /// A list of `things` pieces of equipment and `weights` pairs of dumbbells.
    private func list(_ things: Int, _ weights: Int) throws -> HouseholdGymList {
        var list = HouseholdGymList()
        list.gear = Set(GymEquipment.allCases.prefix(things).map(\.rawValue))
        list.dumbbells = Set(try (0 ..< weights).map { try weight(Double(5 + $0 * 5)) })
        return list
    }

    @Test func theNumbersAgreeAndNothingIsMentionedThatIsntThere() throws {
        #expect(try HouseholdGymWording.amount(list(5, 4)) == "5 things and 4 weights")
        #expect(try HouseholdGymWording.amount(list(1, 1)) == "1 thing and 1 weight")
        #expect(try HouseholdGymWording.amount(list(1, 0)) == "1 thing" && HouseholdGymWording.amount(list(0, 2)) == "2 weights")
        #expect(plain(HouseholdGymCopy.putInLine("Maple Street", amount: "5 things and 4 weights"))
            == "Maple Street's home gym is empty. Put in what you ticked here: 5 things and 4 weights. Anyone here can change it after that.")
        #expect(try HouseholdGymWording.useLine(list(9, 7), hasOwn: true)
            == "It has 9 things and 7 weights. Your own list for this place stays saved on your devices, and nothing on it changes.")
        #expect(try HouseholdGymWording.useLine(list(9, 0), hasOwn: false) == "It has 9 things.")
        func own(_ things: Int, _ weights: Int) throws -> String { HouseholdGymWording.ownLine(try list(things, weights), place: "Home setup", household: "Maple Street") }
        #expect(try own(5, 4) == "Home setup goes back to the 5 things and 4 weights you had. Maple Street's list stays as it is for the others.")
        #expect(try own(1, 0) == "Home setup goes back to the 1 thing you had. Maple Street's list stays as it is for the others.")
        #expect(try own(0, 1) == "Home setup goes back to the 1 weight you had. Maple Street's list stays as it is for the others.")
        #expect(plain(HouseholdGymCopy.addMissing(1)) == "Add 1 thing you have that it doesn't" && plain(HouseholdGymCopy.addMissing(3)) == "Add 3 things you have that it doesn't")
        #expect(plain(HouseholdGymCopy.cardLine(1)) == "1 item, shared here" && plain(HouseholdGymCopy.cardLine(9)) == "9 items, shared here")
        #expect(plain(HouseholdGymCopy.leftThings(1)) == "It has the 1 thing you had before.")
    }

    @Test func aWeightKeepsItsUnitAndItsArticle() throws {
        func name(_ thing: HouseholdGymThing, bar: HouseholdGymWeight? = nil) -> String? { HouseholdGymWording.name(thing, bar: bar) }
        #expect(try name(.kettlebell(weight(53))) == "a 53 lb kettlebell" && name(.kettlebell(weight(16, .kg))) == "a 16 kg kettlebell")
        #expect(try name(.kettlebell(weight(8, .kg))) == "an 8 kg kettlebell" && name(.kettlebell(weight(18))) == "an 18 lb kettlebell")
        #expect(try name(.kettlebell(weight(11.5))) == "an 11.5 lb kettlebell" && name(.kettlebell(weight(180))) == "a 180 lb kettlebell")
        #expect(try name(.dumbbells(weight(7.5, .kg))) == "7.5 kg dumbbells" && name(.plates(weight(45))) == "45 lb plates")
        #expect(try name(.bar, bar: weight(45)) == "a 45 lb bar" && name(.bar) == "Barbell")
        #expect(name(bench) == "Weight bench" && name(.gear("holodeck")) == nil)
    }

    @Test func newHereNamesUpToThreeAndLeavesOutWhatANewerFernletKnows() throws {
        let bell = HouseholdGymThing.kettlebell(try weight(53)), mat = HouseholdGymThing.gear("yogaMat"), sled = HouseholdGymThing.gear("sled")
        #expect(HouseholdGymWording.news([bell], bar: nil) == HouseholdGymLines(title: "New here: a 53 lb kettlebell", detail: "Your next plan can use it."))
        #expect(HouseholdGymWording.news([bench], bar: nil)?.title == "New here: Weight bench")
        #expect(try HouseholdGymWording.news([.dumbbells(weight(15))], bar: nil) == HouseholdGymLines(title: "New here: 15 lb dumbbells", detail: "Your next plan can use them."))
        #expect(HouseholdGymWording.news([bench, bell], bar: nil) == HouseholdGymLines(title: "New here: Weight bench and a 53 lb kettlebell", detail: "Your next plan can use them."))
        #expect(HouseholdGymWording.news([bench, mat, sled, bell, .gear("holodeck")], bar: nil)?.title == "New here: Weight bench, Yoga mat, Sled and 1 more")
        #expect(HouseholdGymWording.news([.gear("holodeck")], bar: nil) == nil)
    }

    @Test func theQuestionNamesOneThingAndCountsNone() throws {
        #expect(HouseholdGymWording.question([bench]) == HouseholdGymLines(title: "The weight bench isn't in the home gym now", detail: "Today's plan uses it."))
        #expect(HouseholdGymWording.question([.gear("dumbbells")]) == HouseholdGymLines(title: "The dumbbells aren't in the home gym now", detail: "Today's plan uses them."))
        #expect(try HouseholdGymWording.question([.kettlebell(weight(53))]).title == "The home gym doesn't have a 53 lb kettlebell now")
        #expect(HouseholdGymWording.question([bench, .bar]) == HouseholdGymLines(title: "Some things aren't in the home gym now", detail: "Today's plan uses them."))
        // Every piece has a sentence of its own, and it says "are" exactly where the second line says "them".
        let sentences = GymEquipment.allCases.map { item in (item, HouseholdGymWording.question([.gear(item.rawValue)])) }
        #expect(Set(sentences.map(\.1.title)).count == GymEquipment.allCases.count)
        for (item, lines) in sentences {
            #expect(lines.title.hasSuffix(" in the home gym now") && lines.title.contains("aren't") == (lines.detail == "Today's plan uses them."), "\(item)")
            #expect(HouseholdGymCopy.gone(item).key == "household.gym.gone.\(item.rawValue)")
        }
    }

    @Test func afterLeavingTheNoteSaysWhatThePlaceHas() {
        var note = HouseholdGymLeftNote(household: "Maple Street", place: Fix.home.id, things: 5, isCopy: false, leftByChoice: true)
        func lines() -> HouseholdGymLines { HouseholdGymWording.left(note, place: "Home setup") }
        #expect(lines() == HouseholdGymLines(title: "Home setup uses your own list again", detail: "You left Maple Street. It has the 5 things you had before."))
        note.leftByChoice = false
        #expect(lines().detail == "You're not in Maple Street any more. It has the 5 things you had before.")
        note.household = nil
        #expect(lines().detail == "It has the 5 things you had before.")
        note.things = 0
        #expect(lines().detail == nil)
        note.isCopy = true
        #expect(lines() == HouseholdGymLines(title: "Home setup has a list of its own now", detail: "It keeps a copy of the household's list, yours to change."))
    }

    // MARK: - The switch

    @Test func theSwitchAsksWhatThereIsToAsk() {
        let own = HouseholdGymList(Fix.home), none = HouseholdGymList()
        #expect(HouseholdGymAsk.turningOn(own: own, board: Fix.board(none)) == .putIn(own: own))
        #expect(HouseholdGymAsk.turningOn(own: none, board: Fix.board(none)) == nil, "both are empty: on at once")
        guard case .use(let list, true, let missing)? = HouseholdGymAsk.turningOn(own: own, board: Fix.board()) else {
            Issue.record("a household with a list offers it")
            return
        }
        #expect(list == Fix.list && missing.things == [.gear(GymEquipment.pullUpBar.rawValue)])
        #expect(HouseholdGymAsk.turningOn(own: none, board: Fix.board()) == .use(list: Fix.list, hasOwn: false, missing: none))
        var paused = Fix.board()
        paused.hold = .paused
        #expect(HouseholdGymAsk.turningOn(own: own, board: paused) == .use(list: Fix.list, hasOwn: true, missing: none), "nothing can be put in now")
        #expect(paused.mayTurnOn)
        paused.list = none
        #expect(!paused.mayTurnOn, "there is no list to use, and whether it is empty isn't known")
        #expect(HouseholdGymAsk.turningOff(own: own, hasOwn: true) == .useOwn(own: own) && HouseholdGymAsk.turningOff(own: none, hasOwn: false) == .keepCopy)
    }

    @Test func theLineUnderTheSwitchSaysWhoseListItIs() {
        func line(_ isOn: Bool, _ hasOwn: Bool) -> String { plain(HouseholdGymWording.switchLine(isOn: isOn, hasOwn: hasOwn, household: "Maple Street")) }
        #expect(line(false, true) == "Use Maple Street's list here. Yours is kept." && line(true, true) == "Maple Street's list. Yours is kept for later.")
        #expect(line(true, false) == "Maple Street's list.")
    }

    @Test func aPlaceFromTheCardNeverHasTheHouseholdsName() {
        func name(_ taken: String...) -> String { HouseholdGymNewPlace.name(notIn: taken) }
        #expect(name() == "Home setup" && name("Home setup") == "Home" && name("Home", "Home setup") == "Home setup 2")
        #expect(name("Home", "Home setup", "Home setup 2", "Home setup 3") == "Home setup 4")
        let place = HouseholdGymNewPlace.make(notIn: [Fix.fullGym])
        #expect(place.name == "Home setup" && place.ownedEquipment.isEmpty && place.weights.isEmpty)
    }

    // MARK: - Notices

    @Test func oneNoticeAtATimeInTheirOrder() {
        var change = HouseholdGymListChange()
        var board = Fix.board(HouseholdGymList(), place: Fix.home.id)
        #expect(HouseholdGymNotice.shown(board, changed: change) == .empty)
        board.list = Fix.list
        #expect(HouseholdGymNotice.shown(board, changed: change) == .everyone)
        board.news = [.gear("holodeck")]
        #expect(HouseholdGymNotice.shown(board, changed: change) == .everyone, "nothing this build can name")
        board.news = [bench]
        #expect(HouseholdGymNotice.shown(board, changed: change) == .news([bench]))
        var draft = HouseholdGymDraft(Fix.list, unit: .lb)
        var without = Fix.list
        without.gear.remove(GymEquipment.weightBench.rawValue)
        change.take(draft.rebase(onto: without), bar: nil)
        #expect(HouseholdGymNotice.shown(board, changed: change) == .changed(change))
        board.notice = .changesWaiting(1)
        #expect(HouseholdGymNotice.shown(board, changed: change) == .household(.changesWaiting(1)))
        board.hold = .paused
        #expect(HouseholdGymNotice.shown(board, changed: change) == .paused)
        board.hold = .gettingReady
        #expect(HouseholdGymNotice.shown(board, changed: change) == .gettingReady)
    }

    /// Two changes one after the other, before the notice is closed, are told together; one that is undone isn't told at all.
    @Test func whatChangedIsGatheredUntilItIsClosed() throws {
        let unit = LoadUnit.lb
        var draft = HouseholdGymDraft(Fix.list, unit: unit), change = HouseholdGymListChange(), now = Fix.list
        func next(_ edit: (inout HouseholdGymList) -> Void) {
            edit(&now)
            change.take(draft.rebase(onto: now), bar: now.bar)
        }
        next { $0.gear.remove("weightBench") }
        #expect(HouseholdGymWording.changed(change, keepsMine: true) == "Weight bench was taken off. What you've changed is still here.")
        #expect(HouseholdGymWording.changed(change, keepsMine: false) == "Weight bench was taken off.")
        next { $0.gear.insert("weightBench") }
        #expect(change.isEmpty, "put back: nothing to tell")
        let eighteen = try weight(18)
        next { $0.kettlebells.insert(eighteen) }
        #expect(HouseholdGymWording.changed(change, keepsMine: false) == "An 18 lb kettlebell was added.")
        next { $0.gear.remove("dumbbells") }
        #expect(HouseholdGymWording.changed(change, keepsMine: false) == "A few things are different now.")
        next { $0.kettlebells.remove(eighteen) }
        #expect(HouseholdGymWording.changed(change, keepsMine: false) == "Dumbbells were taken off.")
        change = HouseholdGymListChange()
        next { $0.gear.insert("holodeck") }
        #expect(change.isEmpty, "nothing this build can name")
        let plate = try weight(45), bar = try weight(45)
        next { $0.bar = bar; $0.plates[plate] = 2 }
        change = HouseholdGymListChange()
        next { $0.plates[plate] = 3 }
        #expect(HouseholdGymWording.changed(change, keepsMine: false) == "A few things are different now.")
    }

    // MARK: - Weights in the other unit

    @Test func weightsInTheOtherUnitStandAsideInTheirOwn() throws {
        let draft = HouseholdGymDraft(Fix.twoUnits, unit: Fix.unit)
        let others = HouseholdGymOtherWeights(draft) { _ in }
        #expect(others.chips(.dumbbells).map(\.text) == ["8 kg"] && others.chips(.kettlebells).map(\.text) == ["16 kg", "28 kg"])
        #expect(others.chips(.plates).map(\.text) == ["2 × 10 kg plates"])
        #expect(draft.weights.unit == .lb && draft.weights.kettlebells == [20, 35, 53])
    }

    // MARK: - Without a household

    /// No household, the home gym off here, and the duress code all hand the screens the same empty board.
    @Test func withoutAHouseholdEverythingIsTodays() {
        let none = HouseholdGymBoard(), id = Fix.home.id
        #expect(!none.offersSwitch(for: id) && !none.offersCard && !none.isHouseholds(id) && none.householdName(of: id) == nil)
        #expect(none.shown(Fix.home, unit: .lb) == Fix.home)
        let board = Fix.board(place: id)
        #expect(board.shown(Fix.home, unit: .lb).ownedEquipment.count == 9 && board.shown(Fix.home, unit: .lb).name == "Home setup")
        #expect(board.shown(Fix.fullGym, unit: .lb) == Fix.fullGym && !board.offersSwitch(for: Fix.fullGym.id) && !board.offersCard)
        #expect(board.householdName(of: id) == "Maple Street" && board.householdName(of: Fix.fullGym.id) == nil)
        #expect(Fix.board().offersCard && !Fix.board(HouseholdGymList()).offersCard, "only once its list has something in it")
        #expect(!HouseholdBuild.isSwitchedOn, "and an ordinary build has no household")
    }
}
