import FernletDomainModel
import FernletUI
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Fernlet
@testable import FernletHousehold

/// The household's house on screen (step 4a): every drawn scene draws and fits the smallest phone, the tiles follow the parts that
/// are on here, the room draws the people it is given and no more than eight, VoiceOver hears the room and its things as designed,
/// and the words are the approved ones.
@MainActor
@Suite struct HouseholdHouseScreensTests {
    typealias Fix = HouseholdHouseFixtures

    private func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - Scenes

    @Test func everyDrawnSceneIsThereAndNoOther() throws {
        let names = HouseholdHouseTestScenes.names
        #expect(Set(names).count == names.count && names.allSatisfy { $0.hasPrefix("house_") })
        for name in names { #expect(HouseholdHouseTestScenes.scene(named: name) != nil, "\(name)") }
        #expect(HouseholdHouseTestScenes.scene(named: "house_d4") == nil, "d4 was the choice not taken")
        #expect(Set(names).isDisjoint(with: HouseholdTestScenes.names + HouseholdGymTestScenes.names + HouseholdTableTestScenes.names))
    }

    /// On the smallest phone, at the default size and at AX3, every scene's screen comes up and nothing on it is wider than the screen.
    /// With `FERNLET_HOUSE_SHOTS` set (a folder), each is also kept as a picture there, to compare with the drawings.
    @Test(arguments: HouseholdHouseTestScenes.names) func everySceneFitsAcrossTheSmallestPhone(_ name: String) async throws {
        let phone = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        for size in [DynamicTypeSize.large, .accessibility3] {
            let window = UIWindow(windowScene: phone)
            window.frame = CGRect(x: 0, y: 0, width: 375, height: 812)
            window.rootViewController = UIHostingController(rootView: HouseholdHouseTestSceneHost(name: name).worldDesignLanguage().environment(\.dynamicTypeSize, size))
            window.isHidden = false
            defer { window.isHidden = true }
            let isUp = await HouseholdAppRig.wait { Self.pages(in: window).contains { $0.contentSize.height > 200 } }
            #expect(isUp, "\(size): the screen never came up")
            try? await Task.sleep(for: .milliseconds(600))
            window.layoutIfNeeded()
            for page in Self.pages(in: window) {
                #expect(page.contentSize.width <= page.bounds.width + 1 && page.bounds.width <= 375, "\(size): \(page.contentSize.width) pt in \(page.bounds.width)")
            }
            Self.keep(window, as: "\(name)\(size == .large ? "" : "_ax3")")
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

    /// Keeps a picture of `window` in `FERNLET_HOUSE_SHOTS`, when it is set.
    private static func keep(_ window: UIWindow, as name: String) {
        guard let folder = ProcessInfo.processInfo.environment["FERNLET_HOUSE_SHOTS"], !folder.isEmpty else { return }
        let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        do { try picture.pngData()?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")) } catch { Issue.record(error) }
    }

    // MARK: - Tiles

    private func tiles(_ board: HouseholdHouseBoard) -> [String] { HouseholdHousePage(board: board).tiles.map(\.id) }

    @Test func theTilesFollowThePartsThatAreOnHere() {
        #expect(tiles(Fix.board()) == ["groceries", "gym", "decorate"])
        #expect(tiles(Fix.board(groceries: nil)) == ["gym", "decorate"])
        #expect(tiles(Fix.board(gym: nil)) == ["groceries", "decorate"])
        var paused = Fix.board()
        paused.mayWrite = false
        #expect(tiles(paused) == ["groceries", "gym"], "no Decorate where the room can't be changed")
        var later = Fix.board()
        later.plants = HouseholdHouseTileEntry(detail: "4 plants")
        later.pets = HouseholdHouseTileEntry(detail: "Biscuit and Mochi")
        #expect(tiles(later) == ["groceries", "plants", "pets", "gym", "decorate"], "4b's rooms, in the drawing's order")
    }

    @Test func eachTileSaysWhatIsInIt() {
        let tiles = HouseholdHousePage(board: Fix.board()).tiles
        #expect(tiles.map { plain($0.name) } == ["Groceries", "Gym", "Decorate"])
        #expect(plain(HouseholdHouseCopy.toGet(6)) == "6 to get" && plain(HouseholdHouseCopy.toGet(1)) == "1 to get")
        #expect(plain(HouseholdHouseCopy.things(9)) == "9 things" && plain(HouseholdHouseCopy.things(1)) == "1 thing")
        #expect(tiles.last?.detail == nil)
    }

    @Test func theInertActionsDoNothingAndThePageIsEqualOnWhatItDraws() {
        var other = HouseholdHouseActions.inert
        other.openGym = { Issue.record("not this one") }
        #expect(HouseholdHousePage(board: Fix.board(), actions: other) == HouseholdHousePage(board: Fix.board()))
        #expect(HouseholdHousePage(board: Fix.board()) != HouseholdHousePage(board: Fix.board(groceries: 2)))
    }

    // MARK: - The room

    @Test func everyoneHasASpotOfTheirOwnInTheRoomAndEightAtMost() {
        for layout in [HouseholdHouseRoomLayout(accessibilitySize: false), HouseholdHouseRoomLayout(accessibilitySize: true)] {
            let spots = layout.people
            #expect(spots.count == HouseholdBounds.maxMembers)
            #expect(Set(spots.map { "\($0.x),\($0.y)" }).count == spots.count)
            #expect(spots.allSatisfy { $0.x > 0 && $0.x < HouseholdHouseRoomLayout.width && $0.y > layout.floor && $0.y <= layout.height })
        }
        // The drawing's first three, where it puts Rae, the person holding the phone and Sam.
        let first = HouseholdHouseRoomLayout(height: 72).people.prefix(3).map(\.x)
        #expect(first == [16, 50, 73])
        #expect(HouseholdHouseRoomLayout(height: 72).people(count: 1).map(\.x) == [50], "somebody alone stands in the middle (h1)")
        #expect(HouseholdHouseRoomLayout(height: 72).people(count: 12).count == HouseholdBounds.maxMembers)
    }

    @Test func theSpotsTileTheRoomAndEachIsATapTargetOfAtLeast44Points() {
        let layout = HouseholdHouseRoomLayout(accessibilitySize: false)
        let cell: CGFloat = 343 / HouseholdHouseRoomLayout.width
        for spot in HouseholdHouseSpot.all {
            let area = layout.rect(spot)
            #expect(area.minX >= 0 && area.maxX <= HouseholdHouseRoomLayout.width && area.minY >= 0 && area.maxY <= layout.height)
            // The rows are deep enough on a 343-point room; the columns, 43 points there, get a 44-point target over their middle.
            #expect(area.height * cell >= 44, "\(spot)")
            for other in HouseholdHouseSpot.all where other != spot { #expect(area.intersection(layout.rect(other)).isEmpty, "\(spot) \(other)") }
        }
        // A floor thing stands on its spot; a wall thing hangs on the wall.
        let sofa = layout.frame(of: .sofa, on: HouseholdHouseSpot(col: 1, row: 3) ?? HouseholdHouseSpot.all[0])
        #expect(sofa.maxY == layout.height - 1)
        let picture = layout.frame(of: .picture, on: HouseholdHouseSpot(col: 4, row: 0) ?? HouseholdHouseSpot.all[0])
        #expect(picture.maxY < layout.floor)
        // On the wall, between the windows, and never over one another (the owner's rule: no overlapping).
        let wall = HouseholdHouseSpot.all.filter { $0.isWall && $0.takes(.picture) }
        let hung = wall.flatMap { spot in [HouseholdHouseThing.picture, .shelf].map { layout.frame(of: $0, on: spot) } }
        #expect(wall.count == 2 && hung.allSatisfy { HouseholdHouseRoomLayout.between.contains($0.minX) && HouseholdHouseRoomLayout.between.contains($0.maxX) })
        #expect(layout.frame(of: .shelf, on: wall[0]).maxX <= layout.frame(of: .picture, on: wall[1]).minX)
        // Nothing sticks out of the room at its sides.
        for spot in HouseholdHouseSpot.all {
            for thing in HouseholdHouseThing.allCases where spot.takes(thing) {
                let frame = layout.frame(of: thing, on: spot)
                #expect(frame.minX >= 0 && frame.maxX <= HouseholdHouseRoomLayout.width, "\(thing) \(spot)")
            }
        }
    }

    @Test func theEveningLightsTheRoomByTheClockUnlessTheBoardSays() throws {
        var board = Fix.board()
        board.isEvening = nil
        let calendar = Calendar.current
        let noon = try #require(calendar.date(bySettingHour: 12, minute: 0, second: 0, of: Date()))
        let seven = try #require(calendar.date(bySettingHour: 19, minute: 0, second: 0, of: Date()))
        let midnight = try #require(calendar.date(bySettingHour: 0, minute: 30, second: 0, of: Date()))
        #expect(!HouseholdHousePage.isEvening(board, at: noon))
        #expect(HouseholdHousePage.isEvening(board, at: seven) && HouseholdHousePage.isEvening(board, at: midnight))
        board.isEvening = false
        #expect(!HouseholdHousePage.isEvening(board, at: midnight))
    }

    // MARK: - VoiceOver

    @Test func voiceOverHearsTheRoomAndItsThingsAsDesigned() throws {
        #expect(plain(HouseholdHouseCopy.picture) == "The house, with everyone who lives here")
        let sofa = HouseholdHousePiece(id: Fix.sofa, thing: .sofa, spot: try #require(HouseholdHouseSpot(col: 1, row: 3)))
        #expect(plain(HouseholdHouseCopy.piece(sofa)) == "Sofa, left, front")
        let picture = HouseholdHousePiece(id: Fix.item(1), thing: .picture, spot: try #require(HouseholdHouseSpot(col: 4, row: 0)))
        #expect(plain(HouseholdHouseCopy.piece(picture)) == "Picture, right, on the wall")
        let middle = try #require(HouseholdHouseSpot(col: 3, row: 2)), back = try #require(HouseholdHouseSpot(col: 5, row: 1))
        #expect(plain(HouseholdHouseCopy.spot(middle)) == "middle, middle")
        #expect(plain(HouseholdHouseCopy.spot(back)) == "right, back")
        #expect([HouseholdHouseStep.left, .right, .back, .front].map { plain(HouseholdHouseRoomTargets.word($0)) }
            == ["Move left", "Move right", "Move back", "Move to the front"])
    }

    @Test func aThingOnTheWallOnlyMovesLeftOrRight() throws {
        let visit = HouseholdHouseDecorating(room: Fix.room())
        let picture = try #require(visit.room.pieces.first { $0.thing == .picture })
        #expect(visit.steps(for: picture).isEmpty, "the shelf has the wall's other spot, and a picture never goes on the floor")
        let alone = HouseholdHouseDecorating(room: Fix.room().removing(Fix.item(2)))
        #expect(alone.steps(for: picture) == [.left], "the wall's two spots: left is free, right is the edge of the wall")
        let sofa = try #require(visit.room.piece(Fix.sofa))
        #expect(Set(visit.steps(for: sofa)) == [.left, .right, .front], "the sofa is at the back: there is no further back")
    }

    // MARK: - Words

    private static func catalog() throws -> [String: Any] {
        let data = try Data(contentsOf: RepoRoot.url.appendingPathComponent("App/Fernlet/Localizable.xcstrings"))
        let file = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(file["strings"] as? [String: Any])
    }

    /// Every string unit of one language of one entry, its plural forms too.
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

    /// The owner approved these on 2026-12-14 (`words_4a.txt`).
    @Test func theWordsAreTheApprovedOnes() throws {
        let catalog = try Self.catalog()
        let approved: [(key: String, en: String, es: String, mx: String?)] = [
            ("note", "Everyone is always drawn here, wherever they are.", "Aquí siempre salen todos, estén donde estén.", nil),
            ("tile.plants", "Plants", "Plantas", nil), ("tile.pets", "Pets", "Mascotas", nil), ("decorate", "Decorate", "Decorar", nil),
            ("decorate.note", "Tap a thing, then the room. Anyone can move it.", "Toca una cosa y luego la sala. Cualquiera puede moverla.",
             "Toca una cosa y luego el cuarto. Cualquiera puede moverla."),
            ("chip.seats", "Seats", "Asientos", nil), ("chip.lights", "Lights", "Luces", nil), ("chip.walls", "Walls", "Paredes", nil),
            ("thing.sofa", "Sofa", "Sofá", "Sillón"), ("thing.lamp", "Lamp", "Lámpara", nil), ("thing.rug", "Rug", "Alfombra", "Tapete"),
            ("thing.picture", "Picture", "Cuadro", nil), ("thing.shelf", "Shelf", "Estantería", "Repisa"), ("thing.monstera", "Monstera", "Monstera", nil),
            ("thing.cactus", "Cactus", "Cactus", nil), ("thing.daisy", "Daisy", "Margarita", nil), ("thing.sprig", "Sprig", "Brote", nil),
            ("picked.hint", "Tap a spot in the room to move it.", "Toca un sitio de la sala para moverlo.", "Toca un lugar del cuarto para moverlo."),
            ("picked.takeOut", "Take it out", "Quitarlo", nil),
            ("full.title", "The room is full", "La sala está llena", "El cuarto está lleno"),
            ("full.line", "Take something out to make space. 24 things fit.", "Quita algo para hacer sitio. Caben 24 cosas.", "Quita algo para hacer espacio. Caben 24 cosas."),
            ("which", "Which home is %@?", "¿Qué casa es %@?", nil),
            ("which.line", "%@'s house there opens the household. The other stays as it is.", "La casa de %@ allí abre el hogar. La otra se queda como está.", nil),
            ("noHome", "Make a place home on the map, and %@'s house there opens it too.",
             "Marca un lugar como casa en el mapa y la casa de %@ allí también lo abrirá.", nil)
        ]
        for line in approved {
            let entry = catalog["household.house." + line.key]
            #expect(Self.units(entry, "en").map(\.value) == [line.en] && Self.units(entry, "es").map(\.value) == [line.es], "\(line.key)")
            #expect(Self.units(entry, "es-MX").map(\.value) == [line.mx ?? line.es], "\(line.key)")
        }
        #expect(plain(HouseholdHouseCopy.whichHome("Maple Street")) == "Which home is Maple Street?")
        #expect(plain(HouseholdHouseCopy.whichHomeLine("Sprout")) == "Sprout's house there opens the household. The other stays as it is.")
        #expect(plain(HouseholdHouseCopy.manageHint("Maple Street")) == "Opens Maple Street's settings")
        // Every Spanish line of the house waits for the Spanish review but the one the owner approved on 2026-12-18; es-419 the
        // same as es-MX.
        let reviewed: Set<String> = ["household.house.manage.hint"]
        let keys = catalog.keys.filter { $0.hasPrefix("household.house.") }
        #expect(keys.count >= 40 && reviewed.isSubset(of: keys))
        for key in keys {
            for language in ["es", "es-MX", "es-419"] {
                let units = Self.units(catalog[key], language)
                #expect(!units.isEmpty && units.allSatisfy { $0.state == (reviewed.contains(key) ? "translated" : "needs_review") }, "\(key) \(language)")
            }
            #expect(Self.units(catalog[key], "es-419").map(\.value) == Self.units(catalog[key], "es-MX").map(\.value), "\(key)")
        }
    }
}
