// HouseholdWalksTestScenes.swift
// Fernlet
//
// DEBUG test scenes for walks together (household step 4c), one a drawing (`s4c.js`), so each can be drawn on a simulator without a
// second phone. `FERNLET_UI_TEST_HOUSEHOLD_WALKS=<scene>` names one; ``HouseholdWalksTestSceneHost`` draws the blue button's card, the
// walk bar or Move's row over the map's green, with nothing real read, asked or kept.
//
// Scenes, by the drawings' ids with `walks_` before them: `j1` (one switch more, off), `j2` (switched on, with the pets), `j3` (Rae
// taps her blue button), `j4` (Mike's walk when Rae joins), `j5` (Rae's walk), `j6` (Move afterwards), `k1` (two people walking),
// `k2` (a friend in the hangout), `k3` (Mike walked out of reach), `k4` (already on your own walk), `m1` (living alone, no hangout),
// `m2` (catch up in person off), `m3` (Rae has blocked Sam: only Mike's walk).
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletDomainModel
import FernletUI
import Foundation
import SwiftUI

/// The drawings' people and walks.
enum HouseholdWalksFixtures {
    /// Mike, Sam and Mia (a friend in the hangout), as the card offers their walks.
    static let mike = WorldWalkOfferRow(id: "mike", name: "Mike", look: nil)
    static let sam = WorldWalkOfferRow(id: "sam", name: "Sam", look: look(.sun))
    static let mia = WorldWalkOfferRow(id: "mia", name: "Mia", look: look(.slate))

    /// A companion of `colour`, as the drawings colour Sam's and Mia's.
    private static func look(_ colour: CompanionAssetColor) -> CompanionAppearance {
        var look = CompanionAppearance.standard
        look.bodyColor = colour
        return look
    }

    /// "Let people join" as drawn: Maple Street and the hangout.
    static func letJoin(_ isOn: Bool, catchUp: Bool = true) -> HouseholdWalksSwitch {
        HouseholdWalksSwitch(isOn: isOn, reach: catchUp ? .householdAndHangout("Maple Street") : .hangoutOnly("Maple Street"))
    }

    /// The blue button's context away from anything saved, with `walks`, walking when `walking`.
    static func context(_ walks: WorldWalksTogether?, walking: Bool = false) -> WorldQuickStartContext {
        var context = WorldQuickStartContext()
        context.canWalk = true
        context.canMeetFriends = true
        context.activity = walking ? .walking : .none
        context.walks = walks
        return context
    }

    /// The card each scene draws.
    static func card(_ name: String) -> WorldQuickStartCard? {
        switch name {
        case "walks_j1": WorldQuickStart.card(for: context(WorldWalksTogether(letJoin: letJoin(false))))
        case "walks_j2": WorldQuickStart.card(for: context(WorldWalksTogether(letJoin: letJoin(true))))
        case "walks_j3", "walks_m3": WorldQuickStart.card(for: context(WorldWalksTogether(offers: [mike], letJoin: letJoin(true))))
        case "walks_k1": WorldQuickStart.card(for: context(WorldWalksTogether(offers: [mike, sam], letJoin: letJoin(true))))
        case "walks_k2": WorldQuickStart.card(for: context(WorldWalksTogether(offers: [mia], letJoin: letJoin(true))))
        case "walks_k3": WorldQuickStart.card(for: context(WorldWalksTogether(letJoin: nil, gone: "Mike")))
        case "walks_k4": WorldQuickStart.card(for: context(WorldWalksTogether(offers: [mike]), walking: true))
        case "walks_m1": WorldQuickStart.card(for: context(WorldWalksTogether()))
        case "walks_m2": WorldQuickStart.card(for: context(WorldWalksTogether(letJoin: letJoin(true, catchUp: false))))
        default: nil
        }
    }

    /// The walk bar's board each bar scene draws.
    static func bar(_ name: String) -> HouseholdWalksBoard? {
        var board = HouseholdWalksBoard()
        switch name {
        case "walks_j4":
            board.walkedWith = ["Rae"]
            board.cameToo = HouseholdWalkCameToo(name: "Rae", at: Date())
        case "walks_j5":
            board.walkedWith = ["Mike"]
            board.joined = "Mike"
        default:
            return nil
        }
        return board
    }
}

/// The scenes.
nonisolated enum HouseholdWalksTestScenes {
    /// Every scene, by its drawing.
    static let names = ["walks_j1", "walks_j2", "walks_j3", "walks_j4", "walks_j5", "walks_j6", "walks_k1", "walks_k2", "walks_k3",
                        "walks_k4", "walks_m1", "walks_m2", "walks_m3"]

    /// The scene a launch asks for, if any.
    static var requested: String? {
        let name = ProcessInfo.processInfo.environment["FERNLET_UI_TEST_HOUSEHOLD_WALKS"] ?? ""
        return names.contains(name) ? name : nil
    }

    /// Whether a scene was asked for: walks together is on for it.
    static var isOn: Bool { requested != nil }
}

/// One scene over the map's green.
struct HouseholdWalksTestSceneHost: View {
    let name: String
    @State private var ticked: Set<String> = []

    var body: some View {
        VStack(alignment: .trailing, spacing: 12) {
            if let board = HouseholdWalksFixtures.bar(name) {
                WorldWalkBar(metres: 640, together: board) {}
            } else if name == "walks_j6" {
                HouseholdWalksMoveRowScene()
            } else if let card = HouseholdWalksFixtures.card(name) {
                WorldQuickStartCardView(card: card, onChoose: { _ in }, onClose: {},
                                        comingAlong: name == "walks_j2"
                                            ? WorldWalkPetsPick(pets: HouseholdPetsFixtures.chips, ticked: $ticked) : nil)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .background(Color(.sRGB, red: 0x8F / 255, green: 0xB8 / 255, blue: 0x6A / 255, opacity: 1).ignoresSafeArea())
        .accessibilityIdentifier("household.walks.scene")
    }
}

/// Move's walk row afterwards (j6): "Walking", its line, and "With Rae".
private struct HouseholdWalksMoveRowScene: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "Walking")
                .font(FernletFramedFont.rowTitle)
            Text(verbatim: "Cardio · 24 min · 0.8 mi · light")
                .font(FernletFramedFont.note)
            HouseholdWalkedWithCaption(names: ["Rae"])
        }
        .foregroundStyle(WorldPalette.bark)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fernletFrameRulePiece(.tile, fill: WorldPalette.paper, cornerRadius: 12)
    }
}
#endif
