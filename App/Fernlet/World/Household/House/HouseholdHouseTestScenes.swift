// HouseholdHouseTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the household's house (step 4a), one a drawing, so each can be drawn on a simulator without a second phone.
// `FERNLET_UI_TEST_HOUSEHOLD_HOUSE=<scene>` names one; ``HouseholdHouseTestSceneHost`` opens the house's own screens on the drawing's
// room, with nothing real read, asked or kept. Decorate's Done puts its room back on the scene's board, so the page shows it.
//
// Scenes, by the drawings' ids with `house_` before them: `house_a2` (inside), `house_h1` (living alone), `house_h2` (after blocking
// Sam), `house_s3` (Groceries off here), `house_x3` (the evening), `house_d1` (Decorate, the sofa picked in the list), `house_d2` (the
// sofa picked in the room), `house_d3` (moved, under Seats), `house_d5` (the room full).
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// The drawing's household and room.
enum HouseholdHouseFixtures {
    static let mike = HouseholdTestScenes.mike, rae = HouseholdTestScenes.rae, sam = HouseholdTestScenes.sam

    private static func look(_ hex: String) -> CompanionAppearance {
        var look = CompanionAppearance.standard
        look.bodyCustomColorHex = hex
        return look
    }

    /// Rae, Mike (holding the phone) and Sam, in the order they joined.
    static let everyone = [HouseholdHousePerson(member: rae, look: look("#C9808A")), HouseholdHousePerson(member: mike, look: .standard, isMe: true),
                           HouseholdHousePerson(member: sam, look: look("#EBB551"))]

    /// A fixed item for each of the drawing's things, so a scene is the same every time.
    static func item(_ number: UInt8) -> HouseholdItemID {
        HouseholdItemID(Data(repeating: number, count: 16)) ?? HouseholdItemID.random()
    }

    /// The sofa, in the drawing.
    static let sofa = item(5)

    /// The drawing's room (`frame,shelf,monstera,rug,sofa,lamp,basil`), with or without its sofa.
    static func room(sofa sofaSpot: HouseholdHouseSpot? = HouseholdHouseSpot(col: 1, row: 1)) -> HouseholdHouseRoom {
        let wanted: [(UInt8, HouseholdHouseThing, Int, Int)] = [(1, .picture, 4, 0), (2, .shelf, 3, 0), (3, .monstera, 5, 1), (4, .rug, 3, 2),
                                                                (6, .lamp, 7, 1), (7, .basil, 7, 2)]
        var pieces = wanted.compactMap { number, thing, col, row in
            HouseholdHouseSpot(col: col, row: row).map { HouseholdHousePiece(id: item(number), thing: thing, spot: $0) }
        }
        if let sofaSpot { pieces.insert(HouseholdHousePiece(id: sofa, thing: .sofa, spot: sofaSpot), at: 4) }
        return HouseholdHouseRoom(arranging: pieces)
    }

    /// A room with 24 things.
    static var fullRoom: HouseholdHouseRoom {
        let floor: [HouseholdHouseThing] = [.sofa, .basil, .lamp, .cactus, .bench, .daisy, .monstera, .sprig]
        // R2: bounded by the 32 spots.
        let spots = HouseholdHouseSpot.all.filter { !$0.isWall || HouseholdHouseSpot.wallColumns.contains($0.col) }
        let pieces = spots.prefix(24).enumerated().map { index, spot in
            HouseholdHousePiece(id: item(UInt8(40 + index)), thing: spot.isWall ? (index % 2 == 0 ? .picture : .shelf) : floor[index % floor.count], spot: spot)
        }
        return HouseholdHouseRoom(arranging: pieces)
    }

    /// The board of the drawing's `a2`.
    static func board(people: [HouseholdHousePerson] = everyone, groceries: Int? = 6, gym: Int? = 9, evening: Bool = false,
                      room: HouseholdHouseRoom = room()) -> HouseholdHouseBoard {
        var board = HouseholdHouseBoard()
        board.household = "Maple Street"
        board.people = people
        board.room = room
        board.isEvening = evening
        board.groceriesToGet = groceries
        board.gymThings = gym
        board.mayWrite = true
        board.device = "iPhone"
        return board
    }
}

/// One scene: the board, and Decorate's visit when it opens on Decorate.
struct HouseholdHouseTestScene {
    let board: HouseholdHouseBoard
    var decorating: HouseholdHouseDecorating?
}

/// The house's DEBUG test scenes.
enum HouseholdHouseTestScenes {
    typealias Fix = HouseholdHouseFixtures

    /// The scene asked for at launch, if any (`UITestSupport.householdHouseScene`).
    static var requested: String? { UITestSupport.householdHouseScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name.
    nonisolated static let names = ["house_a2", "house_h1", "house_h2", "house_s3", "house_x3", "house_d1", "house_d2", "house_d3", "house_d5"]

    /// The scene `name`, or nil for a name no scene has.
    static func scene(named name: String) -> HouseholdHouseTestScene? {
        switch name {
        case "house_a2": HouseholdHouseTestScene(board: Fix.board())
        case "house_h1": HouseholdHouseTestScene(board: Fix.board(people: [Fix.everyone[1]]))
        case "house_h2": HouseholdHouseTestScene(board: Fix.board(people: Array(Fix.everyone.prefix(2))))
        case "house_s3": HouseholdHouseTestScene(board: Fix.board(groceries: nil))
        case "house_x3": HouseholdHouseTestScene(board: Fix.board(evening: true))
        default: decorateScene(name)
        }
    }

    /// Decorate.
    private static func decorateScene(_ name: String) -> HouseholdHouseTestScene? {
        switch name {
        case "house_d1":
            var visit = HouseholdHouseDecorating(room: Fix.room(sofa: nil))
            visit.tapList(.sofa)
            return HouseholdHouseTestScene(board: Fix.board(room: visit.room), decorating: visit)
        case "house_d2":
            var visit = HouseholdHouseDecorating(room: Fix.room())
            visit.tapPiece(Fix.sofa)
            return HouseholdHouseTestScene(board: Fix.board(), decorating: visit)
        case "house_d3":
            var visit = HouseholdHouseDecorating(room: Fix.room())
            visit.tapPiece(Fix.sofa)
            if let spot = HouseholdHouseSpot(col: 5, row: 3) { visit.tapSpot(spot) { Fix.item(99) } }
            visit.chip = .seats
            return HouseholdHouseTestScene(board: Fix.board(), decorating: visit)
        case "house_d5":
            let room = Fix.fullRoom
            return HouseholdHouseTestScene(board: Fix.board(room: room), decorating: HouseholdHouseDecorating(room: room))
        default:
            return nil
        }
    }
}

/// Opens one scene: the house in its sheet's frame, Decorate pushed when the scene is one of Decorate's.
struct HouseholdHouseTestSceneHost: View {
    /// The scene's name.
    let name: String
    @State private var board: HouseholdHouseBoard?
    @State private var decorating: HouseholdHouseDecorating?

    var body: some View {
        Group {
            if let board {
                HouseholdHouseSheet(board: board, actions: actions, opensDecorate: decorating != nil, decorating: decorating) {}
            } else {
                FernletDottedPage().ignoresSafeArea()
            }
        }
        .task {
            guard board == nil, let scene = HouseholdHouseTestScenes.scene(named: name) else { return }
            decorating = scene.decorating
            board = scene.board
        }
    }

    private var actions: HouseholdHouseActions {
        var actions = HouseholdHouseActions.inert
        actions.apply = { _, to in board?.room = to }
        actions.openManage = {}
        return actions
    }
}
#endif
