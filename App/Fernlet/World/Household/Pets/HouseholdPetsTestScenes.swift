// HouseholdPetsTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the household's plants and pets (step 4b), one a drawing, so each can be drawn on a simulator without a
// second phone. `FERNLET_UI_TEST_HOUSEHOLD_PETS=<scene>` names one; ``HouseholdPetsTestSceneHost`` opens the house's sheet on the
// drawing's room with Plants or Pets pushed, with nothing real read, asked or kept.
//
// Scenes, by the drawings' ids with `pets_` before them: `p1` (the windowsill), `p2` (after a drink), `p4` (no plants yet), `q1`
// (pets), `q2` (adding a pet), `q3` (Biscuit's look), `q4` (Mochi's, with its name), `q5` (Size, at the end of the look), `q6`
// (remove Biscuit), `q7` (room for 6 pets), `l1` (the switch off at first), `l2` (after a walk), `l3` (the house's tiles), `l4`
// (after midnight), `z1` (living alone), `z2` (no iCloud), and the walk's pieces `w1` (Coming along?), `w2` (With Biscuit on the
// bar), `w3` (Did someone come along?), `w4` (Move's caption), `w5` (Came along).
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The drawing's plants and pets.
enum HouseholdPetsFixtures {
    typealias House = HouseholdHouseFixtures

    static let biscuitID = House.item(60), mochiID = House.item(61)

    /// Biscuit: a sand dog with brown patches, floppy ears and a red collar (`pBiscuit`).
    static let biscuit = HouseholdPetLook(name: "Biscuit", kind: .dog, coat: .patches, main: 0, second: 0, ears: .floppy, eyes: 0, collar: 1,
                                          size: .medium)
    /// Mochi: a grey tabby with a blue collar (`pMochi`).
    static let mochi = HouseholdPetLook(name: "Mochi", kind: .cat, coat: .tabby, main: 5, second: 4, ears: .pointy, eyes: 0, collar: 2, size: .medium)

    /// Biscuit and Mochi; Biscuit had a walk today when `walked`.
    static func pets(walked: Bool = true) -> [HouseholdPetEntry] {
        [HouseholdPetEntry(id: biscuitID, look: biscuit, walkedToday: walked), HouseholdPetEntry(id: mochiID, look: mochi)]
    }

    /// Six pets: the room is full.
    static var sixPets: [HouseholdPetEntry] {
        let more: [(String, HouseholdPetKind)] = [("Pip", .rabbit), ("Kiwi", .bird), ("Juniper", .dog), ("Nori", .cat)]
        // R2: four more.
        return pets(walked: false) + more.enumerated().map { index, pair in
            var look = HouseholdPetAddSheet.sample(pair.1)
            look.name = pair.0
            if pair.1 == .dog { look.ears = .pointy; look.coat = .saddle; look.main = 4; look.second = 1 }
            return HouseholdPetEntry(id: House.item(UInt8(62 + index)), look: look)
        }
    }

    /// The room the Pets page draws (`data-f="rug,sofa,lamp"`).
    static var room: HouseholdHouseRoom {
        let wanted: [(UInt8, HouseholdHouseThing, Int, Int)] = [(4, .rug, 3, 2), (5, .sofa, 1, 1), (6, .lamp, 7, 1)]
        return HouseholdHouseRoom(arranging: wanted.compactMap { number, thing, col, row in
            HouseholdHouseSpot(col: col, row: row).map { HouseholdHousePiece(id: House.item(number), thing: thing, spot: $0) }
        })
    }

    /// The four plants of `p1`; the monstera had a drink today when `drink`.
    static func plants(drink: Bool = false) -> [HouseholdPlantEntry] {
        [HouseholdPlantEntry(id: House.item(7), thing: .basil, stage: .fullGrown, hadDrinkToday: false),
         HouseholdPlantEntry(id: House.item(3), thing: .monstera, stage: .thirdLeaf, hadDrinkToday: drink),
         HouseholdPlantEntry(id: House.item(8), thing: .cactus, stage: .happyAsItIs, hadDrinkToday: false),
         HouseholdPlantEntry(id: House.item(9), thing: .sprig, stage: .justPlanted, hadDrinkToday: false)]
    }

    /// Plants' board.
    static func plantsBoard(_ plants: [HouseholdPlantEntry]) -> HouseholdPlantsBoard {
        var board = HouseholdPlantsBoard()
        board.household = "Maple Street"
        board.device = "iPhone"
        board.plants = plants
        board.mayWrite = true
        board.people = [House.everyone[1], House.everyone[0]]
        return board
    }

    /// Pets' board.
    static func petsBoard(_ pets: [HouseholdPetEntry] = pets(), walkSwitch: HouseholdPetsWalkSwitch = .on,
                          people: [HouseholdHousePerson] = House.everyone) -> HouseholdPetsBoard {
        var board = HouseholdPetsBoard()
        board.household = "Maple Street"
        board.device = "iPhone"
        board.pets = pets
        board.walkSwitch = walkSwitch
        board.isFull = pets.count >= HouseholdBounds.maxPets
        board.mayWrite = true
        board.room = room
        board.people = people
        board.isEvening = false
        return board
    }

    /// The chips of the walk: Biscuit and Mochi.
    static let chips = [HouseholdPetChipEntry(id: "biscuit", name: "Biscuit", look: biscuit), HouseholdPetChipEntry(id: "mochi", name: "Mochi", look: mochi)]
}

/// One scene.
enum HouseholdPetsTestScene {
    /// Plants pushed over the house.
    case plants(HouseholdPlantsBoard)
    /// Pets pushed over the house, with the look or the add sheet open.
    case pets(HouseholdPetsBoard, look: HouseholdPetLookTarget?, add: Bool)
    /// The house itself (its tiles).
    case house(HouseholdHouseBoard)
    /// One of the walk's pieces.
    case walk(String)
}

/// The DEBUG test scenes.
enum HouseholdPetsTestScenes {
    typealias Fix = HouseholdPetsFixtures

    /// The scene asked for at launch, if any (`UITestSupport.householdPetsScene`).
    static var requested: String? { UITestSupport.householdPetsScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name.
    nonisolated static let names = ["pets_p1", "pets_p2", "pets_p4", "pets_q1", "pets_q2", "pets_q3", "pets_q4", "pets_q5", "pets_q6", "pets_q7",
                                    "pets_l1", "pets_l2", "pets_l3", "pets_l4", "pets_z1", "pets_z2", "pets_w1", "pets_w2", "pets_w3", "pets_w4",
                                    "pets_w5"]

    /// The scene `name`, or nil for a name no scene has.
    static func scene(named name: String) -> HouseholdPetsTestScene? {
        switch name {
        case "pets_p1": .plants(Fix.plantsBoard(Fix.plants()))
        case "pets_p2": .plants(Fix.plantsBoard(Fix.plants(drink: true)))
        case "pets_p4": .plants(Fix.plantsBoard([]))
        case "pets_l3": .house(houseWithTiles)
        case "pets_w1", "pets_w2", "pets_w3", "pets_w4", "pets_w5": .walk(name)
        default: petsScene(name)
        }
    }

    private static func petsScene(_ name: String) -> HouseholdPetsTestScene? {
        let biscuit = Fix.pets()[0]
        switch name {
        case "pets_q1": return .pets(Fix.petsBoard(), look: nil, add: false)
        case "pets_q2": return .pets(Fix.petsBoard(), look: nil, add: true)
        case "pets_q3": return .pets(Fix.petsBoard(), look: HouseholdPetLookTarget(pet: biscuit, look: biscuit.look), add: false)
        case "pets_q4":
            let mochi = Fix.pets()[1]
            return .pets(Fix.petsBoard(), look: HouseholdPetLookTarget(pet: mochi, look: mochi.look), add: false)
        case "pets_q5": return .pets(Fix.petsBoard(), look: HouseholdPetLookTarget(pet: biscuit, look: biscuit.look, tab: .size), add: false)
        case "pets_q6":
            return .pets(Fix.petsBoard(), look: HouseholdPetLookTarget(pet: biscuit, look: biscuit.look, tab: .size, asksToRemove: true), add: false)
        case "pets_q7": return .pets(Fix.petsBoard(Fix.sixPets, walkSwitch: .off), look: nil, add: false)
        case "pets_l1", "pets_l4": return .pets(Fix.petsBoard(Fix.pets(walked: false), walkSwitch: .off), look: nil, add: false)
        case "pets_l2": return .pets(Fix.petsBoard(Fix.pets(), walkSwitch: .off), look: nil, add: false)
        case "pets_z1":
            return .pets(Fix.petsBoard(Fix.pets(walked: false), walkSwitch: .hidden, people: [HouseholdHouseFixtures.everyone[1]]), look: nil, add: false)
        case "pets_z2": return .pets(Fix.petsBoard(Fix.pets(walked: false), walkSwitch: .needsICloud), look: nil, add: false)
        default: return nil
        }
    }

    /// The house with its Pets and Plants tiles (`l3`).
    private static var houseWithTiles: HouseholdHouseBoard {
        var board = HouseholdHouseFixtures.board()
        board.plants = HouseholdHouseTileEntry(detail: AddressedCopy.plain(HouseholdPlantsCopy.count(4)))
        board.pets = HouseholdHouseTileEntry(detail: AddressedCopy.plain(HouseholdPetsCopy.hadAWalkToday("Biscuit")))
        return board
    }
}

/// Opens one scene: the house's sheet frame, Plants or Pets pushed over the house.
struct HouseholdPetsTestSceneHost: View {
    /// The scene's name.
    let name: String
    @State private var scene: HouseholdPetsTestScene?

    var body: some View {
        Group {
            switch scene {
            case .house(let board):
                HouseholdHouseSheet(board: board) {}
            case .walk(let piece):
                HouseholdPetsWalkPieceScene(piece: piece)
            case .plants, .pets:
                WorldPanelFrame(panel: .friends, title: "Maple Street", icon: WorldPlaceSprites.house, onClose: {}) {
                    NavigationStack { HouseholdPetsTestPush(scene: scene) }
                }
            case nil:
                FernletDottedPage().ignoresSafeArea()
            }
        }
        .task {
            guard scene == nil else { return }
            scene = HouseholdPetsTestScenes.scene(named: name)
        }
    }
}

/// The house page with Plants or Pets pushed over it at once, so the plate reads "‹ Maple Street".
private struct HouseholdPetsTestPush: View {
    let scene: HouseholdPetsTestScene?
    @State private var isPushed = false
    @State private var plants: HouseholdPlantsBoard?

    var body: some View {
        HouseholdHousePage(board: HouseholdHouseFixtures.board()).equatable()
            .navigationDestination(isPresented: $isPushed) { pushed }
            .onAppear { isPushed = true }
    }

    @ViewBuilder private var pushed: some View {
        switch scene {
        case .plants(let board):
            HouseholdPlantsPage(board: board).equatable()
        case .pets(let board, let look, let add):
            HouseholdPetsPage(board: board, opensLook: look, opensAdd: add).equatable()
        default:
            EmptyView()
        }
    }
}

/// The walk's pieces, each on a card as the drawings show them.
private struct HouseholdPetsWalkPieceScene: View {
    let piece: String
    @State private var ticked: Set<String> = []
    @State private var hasOpened = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                switch piece {
                case "pets_w1": HouseholdPetChips(title: .comingAlong, pets: HouseholdPetsFixtures.chips, ticked: $ticked)
                case "pets_w2": HouseholdWalkWithLine(names: ["Biscuit"])
                case "pets_w3": HouseholdPetChips(title: .didSomeoneComeAlong, pets: HouseholdPetsFixtures.chips, ticked: $ticked)
                case "pets_w4": HouseholdWalkWithCaption(names: ["Biscuit"])
                default:
                    HouseholdPetChips(title: .cameAlong, pets: HouseholdPetsFixtures.chips, ticked: $ticked)
                    HouseholdNote(text: Text(HouseholdWalkCopy.cameAlongNote))
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fernletFrameRulePiece(.tile, fill: WorldPalette.paper, cornerRadius: 12)
            .padding(16)
        }
        .fernletPageBackground()
        .onAppear {
            guard !hasOpened else { return }
            hasOpened = true
            if piece == "pets_w1" || piece == "pets_w5" { ticked = ["biscuit"] }
        }
        .accessibilityIdentifier("household.pets.walkScene")
    }
}
#endif
