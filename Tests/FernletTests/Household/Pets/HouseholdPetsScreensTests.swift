import FernletDomainModel
import FernletLook
import FernletUI
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// The household's plants and pets on screen (step 4b): every drawn scene draws and fits the smallest phone, the stages and the
/// lines say what the drawings say, the pets are drawn from their looks as the drawings draw them, a look's visit undoes and
/// keeps its rules, and the words are the drawings' ones.
@MainActor
@Suite struct HouseholdPetsScreensTests {
    typealias Fix = HouseholdPetsFixtures

    private func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - Scenes

    @Test func everyDrawnSceneIsThereAndNoOther() {
        let names = HouseholdPetsTestScenes.names
        #expect(Set(names).count == names.count && names.allSatisfy { $0.hasPrefix("pets_") })
        for name in names { #expect(HouseholdPetsTestScenes.scene(named: name) != nil, "\(name)") }
        #expect(HouseholdPetsTestScenes.scene(named: "pets_p3") == nil, "p3 was the choice not taken")
        #expect(Set(names).isDisjoint(with: HouseholdHouseTestScenes.names + HouseholdTestScenes.names))
    }

    /// On the smallest phone, at the default size and at AX3, every scene's screen comes up and nothing on it is wider than the screen.
    /// With `FERNLET_PETS_SHOTS` set (a folder), each is also kept as a picture there, to compare with the drawings.
    @Test(arguments: HouseholdPetsTestScenes.names) func everySceneFitsAcrossTheSmallestPhone(_ name: String) async throws {
        let phone = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for (size, dark) in [(DynamicTypeSize.large, false), (.accessibility3, false), (.large, true)] {
            let window = UIWindow(windowScene: phone)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 812)
            window.overrideUserInterfaceStyle = dark ? .dark : .light
            window.rootViewController = UIHostingController(rootView: HouseholdPetsTestSceneHost(name: name).worldDesignLanguage()
                .environment(\.dynamicTypeSize, size))
            window.isHidden = false
            defer { window.isHidden = true }
            let isUp = await HouseholdAppRig.wait { Self.pages(in: window).contains { $0.contentSize.height > 60 } }
            #expect(isUp, "\(size): the screen never came up")
            try await Task.sleep(for: .milliseconds(900))
            window.layoutIfNeeded()
            for page in Self.pages(in: window) {
                #expect(page.contentSize.width <= page.bounds.width + 1 && page.bounds.width <= 375, "\(size): \(page.contentSize.width) pt in \(page.bounds.width)")
            }
            Self.keep(window, as: "\(name)\(size == .large ? "" : "_ax3")\(dark ? "_dark" : "")")
        }
    }

    /// Every scroll view in `window`.
    private static func pages(in window: UIWindow) -> [UIScrollView] {
        var found: [UIScrollView] = [], waiting: [UIView] = [window]
        // R2: each view of the window once.
        while let view = waiting.popLast() {
            if let page = view as? UIScrollView, !(page is UITextView), page.bounds.width > 0 { found.append(page) }
            waiting += view.subviews
        }
        return found
    }

    /// Keeps a picture of `window` in `FERNLET_PETS_SHOTS`, when it is set.
    private static func keep(_ window: UIWindow, as name: String) {
        guard let folder = ProcessInfo.processInfo.environment["FERNLET_PETS_SHOTS"], !folder.isEmpty else { return }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        do { try picture.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")) } catch { Issue.record(error) }
    }

    // MARK: - Plants

    @Test func aPlantGrowsByTheDaysItHadADrinkAndACactusIsHappyAsItIs() {
        let stages = [0, 1, 4, 5, 9, 10, 13, 14, 30].map { HouseholdPlantStage.of(.basil, drinks: $0) }
        #expect(stages == [.justPlanted, .firstLeaf, .firstLeaf, .secondLeaf, .secondLeaf, .thirdLeaf, .thirdLeaf, .fullGrown, .fullGrown])
        #expect([0, 7, 14].map { HouseholdPlantStage.of(.cactus, drinks: $0) } == [.happyAsItIs, .happyAsItIs, .happyAsItIs])
        #expect(HouseholdPlantStage.allCases.map { plain(HouseholdPlantsCopy.stage($0)) }
            == ["Just planted", "First leaf", "Second leaf", "Third leaf", "Full grown", "Happy as it is"])
    }

    @Test func aPlantIsOneStopWithItsNameItsStageAndWaterAsItsAction() {
        let monstera = Fix.plants(drink: true)[1]
        #expect(HouseholdPlantsCopy.spoken(Fix.plants()[0]) == "Basil, Full grown")
        #expect(HouseholdPlantsCopy.spoken(monstera) == "Monstera, Third leaf, Had a drink today")
        #expect(!Fix.plantsBoard(Fix.plants()).someDrinkToday && Fix.plantsBoard(Fix.plants(drink: true)).someDrinkToday)
        #expect(plain(HouseholdPlantsCopy.count(4)) == "4 plants" && plain(HouseholdPlantsCopy.count(1)) == "1 plant")
    }

    @Test func theSillDrawsTheDrawingsFourAndSharesItsWidthOtherwise() {
        #expect(HouseholdPlantsSillLayout.plantLefts(count: 4) == [8, 32, 56, 81])
        #expect(HouseholdPlantsSillLayout.plantLefts(count: 30).count == HouseholdPlantsSillLayout.maxDrawn)
        for count in 1 ... HouseholdPlantsSillLayout.maxDrawn {
            #expect(HouseholdPlantsSillLayout.plantLefts(count: count).allSatisfy { $0 >= 0 && $0 + 20 <= HouseholdPlantsSillLayout.width + 1 }, "\(count)")
        }
    }

    // MARK: - Pets

    @Test func aPetsLineIsItsWalkTodayOrItsKindAndAReportedNameIsItsKind() {
        var biscuit = Fix.pets()[0]
        #expect(plain(HouseholdPetsCopy.line(biscuit)) == "Biscuit had a walk today")
        biscuit.walkedToday = false
        #expect(plain(HouseholdPetsCopy.line(biscuit)) == "Dog")
        #expect(plain(HouseholdPetsCopy.line(Fix.pets()[1])) == "Cat · watches the window")
        biscuit.isReported = true
        biscuit.walkedToday = true
        #expect(HouseholdPetsCopy.shownName(biscuit) == "Dog" && plain(HouseholdPetsCopy.line(biscuit)) == "Dog had a walk today")
        #expect(plain(HouseholdPetsCopy.fullTitle(6)) == "Room for 6 pets")
        #expect(plain(HouseholdWalkCopy.with(["Biscuit"])) == "With Biscuit")
        #expect(plain(HouseholdWalkCopy.with(["Biscuit", "Mochi"])) == "With Biscuit and Mochi")
    }

    @Test func thePetsAreTheDrawingsPets() {
        // pBiscuit: a floppy dog, patches, sand and brown, a red collar; mirrored, sixteen wide.
        let biscuit = HouseholdPetSprites.sprite(Fix.biscuit)
        #expect(biscuit.width == 16 && biscuit.height == 18 && biscuit.rows.allSatisfy { $0.count == 16 })
        #expect(biscuit.palette["b"] == 0xE2C08E && biscuit.palette["p"] == 0x8A5A34 && biscuit.palette["c"] == 0xB4573E && biscuit.palette["E"] == 0x8A5A34)
        #expect(biscuit.rows[0] == "....kkkkkkkk....")
        let mochi = HouseholdPetSprites.sprite(Fix.mochi)
        #expect(mochi.palette["b"] == 0x9C9A92 && mochi.palette["p"] == 0x5E5A54 && mochi.palette["c"] == 0x7E9CC4 && mochi.palette["E"] == 0xE8A3A0)
        #expect(mochi.rows[0].filter { $0 == "p" }.isEmpty && mochi.rows[3].contains("p"), "tabby stripes every third row")
        // Every kind with each of its ears and coats draws a whole pet.
        for kind in HouseholdPetKind.allCases {
            for ears in [HouseholdPetEars.pointy, .floppy] {
                for coat in HouseholdPetCoat.coats(for: kind) {
                    let look = HouseholdPetLook(name: "A", kind: kind, coat: coat, main: 5, second: 5, ears: ears, eyes: 4, collar: 0, size: .large)
                    let sprite = HouseholdPetSprites.sprite(look.normalized)
                    #expect(sprite.width == 16 && sprite.height >= 13 && Set(sprite.rows.map(\.count)) == [16], "\(kind) \(ears) \(coat)")
                    #expect(sprite.rows.joined().allSatisfy { $0 == "." || sprite.palette[$0] != nil }, "\(kind) \(coat): a key with no colour")
                }
            }
        }
        #expect(HouseholdPetSprites.shape(Fix.biscuit) == "dogFloppy" && HouseholdPetSprites.shape(Fix.mochi) == "cat")
        var lop = Fix.mochi
        lop.kind = .rabbit
        lop.ears = .floppy
        #expect(HouseholdPetSprites.shape(lop) == "rabbitLop")
    }

    @Test func theRoomHasSixSpotsForPetsTheFirstFourWhereTheDrawingHasThem() {
        for layout in [HouseholdHouseRoomLayout(accessibilitySize: false), HouseholdHouseRoomLayout(accessibilitySize: true)] {
            #expect(layout.pets.count == HouseholdBounds.maxPets)
            #expect(Set(layout.pets.map { "\($0.x),\($0.y)" }).count == layout.pets.count)
            #expect(layout.pets.allSatisfy { $0.x - 8 >= 0 && $0.x + 8 <= HouseholdHouseRoomLayout.width && $0.y > layout.floor && $0.y <= layout.height })
        }
        #expect(HouseholdHouseRoomLayout(height: 72).pets.prefix(4).map(\.x) == [32, 92, 64, 12])
    }

    @Test func eachColourIsReadByName() {
        #expect(HouseholdPetSprites.coatMain.map { plain($0.name) } == ["Sand", "Brown", "Black", "White", "Caramel", "Gray"])
        #expect(HouseholdPetSprites.coatSecond.map { plain($0.name) } == ["Brown", "Dark brown", "Cream", "Orange", "Dark gray", "Rust"])
        #expect(HouseholdPetSprites.eyes.count == HouseholdPetLook.maxEyes + 1 && HouseholdPetSprites.collars.count == HouseholdPetLook.maxCollar)
        #expect(HouseholdPetSprites.birdMain.count == HouseholdPetLook.maxColour + 1 && HouseholdPetSprites.birdSecond.count == HouseholdPetLook.maxColour + 1)
        #expect(Set(HouseholdPetSprites.coatMain.map(\.colour)).count == 6 && Set(HouseholdPetSprites.collars.map(\.colour)).count == 5)
    }

    // MARK: - A look's visit

    @Test func aVisitUndoesOneChangeAtATimeAndKeepsTheKindsRules() {
        var visit = HouseholdPetLookEditing(look: Fix.biscuit)
        #expect(!visit.canUndo && !visit.hasChanges && visit.tab == .coat)
        visit.change { $0.coat = .saddle }
        visit.change { $0.coat = .saddle }
        #expect(visit.canUndo && visit.hasChanges)
        visit.change { $0.kind = .bird }
        #expect(visit.look.ears == nil && visit.look.coat == .plain, "a bird has no ears; a dog's coat it has not reads as its first")
        visit.tab = .ears
        visit.change { $0.kind = .bird }
        #expect(visit.tab == .ears, "a change that changes nothing is no step and moves no tab")
        visit.change { $0.main = 99 }
        #expect(visit.look.main == HouseholdPetLook.maxColour && visit.tab == .kind, "out of range is held in range; a bird's tabs have no Ears")
        visit.undo()
        visit.undo()
        visit.undo()
        #expect(visit.look == Fix.biscuit && !visit.canUndo)
        // R2: past the bound.
        for index in 0 ..< HouseholdPetLookEditing.maxUndo + 10 { visit.change { $0.name = "Biscuit \(index)" } }
        #expect(visit.history.count == HouseholdPetLookEditing.maxUndo)
        #expect(HouseholdPetLookTab.tabs(for: .bird) == [.kind, .coat, .eyes, .collar, .size])
        #expect(HouseholdPetLookTab.tabs(for: .dog).map { plain($0.words) } == ["Kind", "Coat", "Ears", "Eyes", "Collar", "Size"])
    }

    @Test func aNameKeepsWhatIsTypedUpToItsLength() {
        var visit = HouseholdPetLookEditing(look: Fix.biscuit)
        visit.change { $0.name = "Bis " }
        #expect(visit.look.name == "Bis ", "the space being typed stays")
        visit.change { $0.name = String(repeating: "a", count: 50) }
        #expect(visit.look.name.count == HouseholdBounds.maxPetNameCharacters)
        visit.change { $0.name = "  " }
        #expect(!visit.look.isNamed, "no name: Done can't add it")
    }

    @Test func thePagesAreEqualOnWhatTheyDraw() {
        var other = HouseholdPetsActions.inert
        other.water = { _ in Issue.record("not this one") }
        #expect(HouseholdPlantsPage(board: Fix.plantsBoard(Fix.plants()), actions: other) == HouseholdPlantsPage(board: Fix.plantsBoard(Fix.plants())))
        #expect(HouseholdPlantsPage(board: Fix.plantsBoard(Fix.plants())) != HouseholdPlantsPage(board: Fix.plantsBoard(Fix.plants(drink: true))))
        #expect(HouseholdPetsPage(board: Fix.petsBoard(), actions: other) == HouseholdPetsPage(board: Fix.petsBoard()))
        #expect(HouseholdPetsPage(board: Fix.petsBoard()) != HouseholdPetsPage(board: Fix.petsBoard(walkSwitch: .off)))
    }

    // MARK: - Words

    /// The drawings' words (`words_4b.txt`), and the NEW ones the build gives the owner to check.
    @Test func aReportedPetsLookHasNoNameField() {
        let look = HouseholdPetLook.fresh(.dog, name: "Biscuit")
        let id = HouseholdPetsSample.item(7)
        #expect(HouseholdPetLookPage.showsName(of: nil), "a new pet is named")
        #expect(HouseholdPetLookPage.showsName(of: HouseholdPetEntry(id: id, look: look)))
        #expect(!HouseholdPetLookPage.showsName(of: HouseholdPetEntry(id: id, look: look, isReported: true)),
                "the reported name never shows on this device")
    }

    // MARK: - The walk's note

    @Test func eachTickHoldsTheWalksNoteAgain() {
        let walk = UUID(), start = ContinuousClock.now
        var hold = WorldWalkNoteHold(walkID: walk, since: start)
        #expect(hold.left(of: .seconds(4), for: walk, now: start + .seconds(3)) == .seconds(1))
        hold.ticked(at: start + .seconds(3))
        #expect(hold.left(of: .seconds(4), for: walk, now: start + .seconds(5)) == .seconds(2), "the window starts again")
        #expect(hold.left(of: .seconds(4), for: walk, now: start + .seconds(9)) == .zero)
        #expect(hold.left(of: .seconds(4), for: UUID(), now: start) == .zero, "another walk's note is not held")
    }

    @Test func onlyUndoKeepsTheWalkLineDown() {
        let walk = UUID()
        var hold = WorldWalkNoteHold(walkID: walk, since: .now)
        #expect(hold.writesLine(for: walk), "the window ending, a new walk or the map leaving write it")
        hold.undo()
        #expect(!hold.writesLine(for: walk) && hold.writesLine(for: UUID()))
    }

    @Test func theWordsAreTheDrawingsOnes() throws {
        let data = try Data(contentsOf: RepoRoot.url.appendingPathComponent("App/Fernlet/Localizable.xcstrings"))
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let catalog = try #require(file["strings"] as? [String: Any])
        let words: [(key: String, es: String, mx: String?)] = [
            ("household.plants.water", "Regar", nil), ("household.plants.hadDrink", "Ya la han regado hoy", "Ya la regaron hoy"),
            ("household.plants.stage.fullGrown", "Ya crecida", nil), ("household.pets.add", "Añadir una mascota", "Agregar una mascota"),
            ("household.pets.walked", "%@ ha salido de paseo hoy", "%@ salió a caminar hoy"), ("household.pets.kind.dog", "Perro", nil),
            ("household.walk.comingAlong", "¿Viene alguien?", nil), ("household.walk.with", "Con %@", nil),
            ("household.pets.size.small", "Pequeño", "Chico"), ("household.pets.coat.patches", "Manchas grandes", nil),
        ]
        for word in words {
            let entry = try #require(catalog[word.key] as? [String: Any], "\(word.key)")
            let all = try #require(entry["localizations"] as? [String: Any])
            func value(_ language: String) -> String? { ((all[language] as? [String: Any])?["stringUnit"] as? [String: Any])?["value"] as? String }
            #expect(value("es") == word.es, "\(word.key)")
            #expect(value("es-MX") == (word.mx ?? word.es) && value("es-419") == value("es-MX"), "\(word.key)")
        }
        #expect(plain(HouseholdPetLookCopy.removeLine("Biscuit", household: "Maple Street"))
            == "Biscuit leaves the house for everyone at Maple Street. Walks Biscuit came on stay in your log.")
        #expect(plain(HouseholdPetsCopy.waitNote("iPhone")) == "Pets and plants you change wait on this iPhone until you sign in.")
    }
}
