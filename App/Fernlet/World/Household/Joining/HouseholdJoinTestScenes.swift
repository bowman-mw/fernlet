// HouseholdJoinTestScenes.swift
// Fernlet
//
// DEBUG test scenes for the joining screens (household spec section 15), so every approved state can be drawn on
// a simulator without a second phone. `FERNLET_UI_TEST_HOUSEHOLD_JOIN=<scene>` names one; ``HouseholdJoinTestSceneHost``
// shows it over a stand-in for the map, presented as the real one is (a sheet, the framed dialog, a serious
// prompt, the hangout menu's card). Nothing is asked, joined or kept: every action closes the scene or does
// nothing. Names and looks are the drawings' samples (Maple Street; Mike, Rae, Sam and Mia; Cedar House).
//
// Scenes, by the drawings' ids: `menu1`, `menu1_add`, `start`, `share`, `share_basics`, `asked`, `asked_add`,
// `ask`, `ask_one`, `joined`, `add1`, `add1_device`, `new1`, `new2`, `new3`, `e_in`, `e_full`, `e_acct`, `e_has`,
// `f_many`, `ipadadd`. (`ask_one` and `asked_add` draw the lines the drawings didn't: one person asked, a household
// that already has people, a basics household.)
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import FernletSocial
import FernletUI
import SwiftUI

/// The joining screens' DEBUG test scenes.
nonisolated enum HouseholdJoinTestScenes {
    /// The scene asked for at launch, if any (`UITestSupport.householdJoinScene`).
    @MainActor static var requested: String? { UITestSupport.householdJoinScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name.
    static let names = ["menu1", "menu1_add", "start", "share", "share_basics", "asked", "asked_add", "ask", "ask_one",
                        "joined", "add1", "add1_device", "new1", "new2", "new3", "e_in", "e_full", "e_acct", "e_has",
                        "f_many", "ipadadd"]

    /// The drawings' household.
    static let household = "Maple Street"

    /// The drawings' people, each in their own colour.
    static let mike = HouseholdJoinFace(name: "Mike")
    static let rae = HouseholdJoinFace(name: "Rae", look: look("#D98A9A"))
    static let sam = HouseholdJoinFace(name: "Sam", look: look("#E8B83A"))
    static let mia = HouseholdJoinFace(name: "Mia", look: look("#7E9CC4"))

    /// The members behind the fixtures.
    static let raeMember = member(2), samMember = member(3), mikeMember = member(1)

    /// How a scene is shown.
    enum Presentation: Equatable {
        /// The hangout menu's card over the map.
        case menu
        /// A sheet over the map.
        case sheet
        /// The framed dialog over the dimmed map.
        case dialog
        /// A serious prompt.
        case prompt(HouseholdJoinProblem)
    }

    /// How `name` is shown, or `nil` for a name no scene has.
    static func presentation(of name: String) -> Presentation? {
        if let problem = problem(name) { return .prompt(problem) }
        switch name {
        case "menu1", "menu1_add": return .menu
        case "start", "share", "share_basics", "asked", "asked_add", "add1", "add1_device", "new1", "new2": return .sheet
        case "ask", "ask_one", "joined", "new3": return .dialog
        default: return nil
        }
    }

    /// The prompt scenes.
    static func problem(_ name: String) -> HouseholdJoinProblem? {
        switch name {
        case "e_in": .inAnotherHousehold(own: "Cedar House", asker: "Mike", asked: household)
        case "e_full": .full(household: household)
        case "e_acct": .sameAccount
        case "e_has": .mayAlreadyBeInOne
        case "f_many": .cannotAddMore
        case "ipadadd": .iPadCannotMeet
        default: nil
        }
    }

    /// Rae and Sam, here with Mike (`start`).
    static let startCandidates = [HouseholdJoinCandidate(id: "rae", face: rae, relation: .friend),
                                  HouseholdJoinCandidate(id: "sam", face: sam, relation: .friend)]

    /// Mia, and Rae who lives here (`add1`).
    static let addCandidates = [HouseholdJoinCandidate(id: "mia", face: mia, relation: .friend),
                                HouseholdJoinCandidate(id: "rae", face: rae, relation: .livesHere)]

    /// The ask on Rae's device (`ask`), and to Mia alone in a basics household of two (`ask_one`).
    static func card(_ name: String) -> HouseholdAskCard {
        switch name {
        case "ask_one": HouseholdAskCard(householdName: household, host: mike, residents: [mike, rae], alsoAsked: [],
                                         sharing: .basics)
        case "new3": HouseholdAskCard(householdName: household, host: rae, residents: [mike, rae, sam], alsoAsked: [],
                                      sharing: .mostMeals, joinsAs: "Sam")
        default: HouseholdAskCard(householdName: household, host: mike, residents: [mike], alsoAsked: ["Sam"],
                                  sharing: .mostMeals)
        }
    }

    /// A look in one body colour.
    private static func look(_ hex: String) -> CompanionAppearance {
        var look = CompanionAppearance.standard
        look.bodyCustomColorHex = hex
        return look
    }

    /// A fixture person's id.
    private static func member(_ byte: UInt8) -> HouseholdMemberID {
        HouseholdMemberID(unchecked: Data(repeating: byte, count: HouseholdMemberID.byteCount))
    }
}

/// Shows one scene as the app would: over a stand-in for the map, presented as the real screen is.
struct HouseholdJoinTestSceneHost: View {
    /// The scene's name.
    let name: String
    @State private var isShown = true
    @State private var problem: HouseholdJoinProblem?

    var body: some View {
        let presentation = HouseholdJoinTestScenes.presentation(of: name)
        ZStack(alignment: .bottomLeading) {
            HouseholdJoinGrass().ignoresSafeArea()
            if presentation == .menu { HouseholdJoinTestScenes.menuCard(name).padding(14).padding(.bottom, 62) }
            if presentation == .dialog { HouseholdJoinTestScenes.dialog(name) }
        }
        .sheet(isPresented: Binding(get: { isShown && presentation == .sheet }, set: { isShown = $0 })) {
            HouseholdJoinTestScenes.sheet(name)
        }
        .householdJoinPrompt($problem)
        .onAppear {
            guard case .prompt(let shown) = presentation else { return }
            problem = shown
        }
        .accessibilityIdentifier("household.join.testScene")
    }
}

extension HouseholdJoinTestScenes {
    /// The hangout menu's card with the household row (`menu1`, `menu1_add`).
    @MainActor
    static func menuCard(_ name: String) -> some View {
        SessionMenuCard(title: Text(verbatim: "Hangout with Rae and Sam"), subtitle: Text(verbatim: "3 people connected"),
                        showsMessages: true, unreadCount: 0, onMessages: {}, onInfo: {}, onLeave: {}, onClose: {},
                        onRoadTrip: {},
                        household: HouseholdMenuRow(kind: name == "menu1_add" ? .add(household: household) : .start, action: {}))
    }

    /// A sheet scene's screen.
    @MainActor @ViewBuilder
    static func sheet(_ name: String) -> some View {
        switch name {
        case "share", "share_basics":
            HouseholdShareFoodSheet(householdName: household, sharing: name == "share" ? .mostMeals : .basics,
                                    onCancel: {}, onDone: { _ in })
        case "asked", "asked_add":
            HouseholdAskedSheet(householdName: household, isStarting: name == "asked",
                                seats: name == "asked"
                                    ? [HouseholdAskedSeat(id: "rae", face: rae, status: .joined),
                                       HouseholdAskedSeat(id: "sam", face: sam, status: .notYet)]
                                    : [HouseholdAskedSeat(id: "mia", face: mia, status: .notYet)],
                                you: mike, onDone: {})
        case "add1", "add1_device", "new1", "new2": addSheet(name)
        default:
            HouseholdStartSheet(candidates: startCandidates, name: household, onCancel: {}, onAsk: { _, _, _ in })
        }
    }

    /// The add sheet as Mike (`add1`, `add1_device`) or Rae (`new1`, `new2`) sees it.
    @MainActor @ViewBuilder
    static func addSheet(_ name: String) -> some View {
        switch name {
        case "new1":
            HouseholdAddSheet(householdName: household, yourName: "Rae",
                              candidates: [HouseholdJoinCandidate(id: "samNew", face: sam, relation: .newToThisDevice)],
                              residents: [HouseholdJoinResident(member: samMember, face: sam),
                                          HouseholdJoinResident(member: mikeMember, face: mike)],
                              choice: .newDevice(samMember), onCancel: {}, onAsk: { _ in }, onAskAsNewDevice: { _, _ in })
        case "new2":
            HouseholdNewDeviceSheet(householdName: household, person: "Sam", adder: "Rae", onCancel: {}, onAsk: {})
                .fernletSheet()
        default:
            HouseholdAddSheet(householdName: household, yourName: "Mike", candidates: addCandidates,
                              residents: [HouseholdJoinResident(member: raeMember, face: rae),
                                          HouseholdJoinResident(member: samMember, face: sam)],
                              choice: name == "add1_device" ? .newDevice(nil) : .someoneNew,
                              onCancel: {}, onAsk: { _ in }, onAskAsNewDevice: { _, _ in })
        }
    }

    /// A dialog scene's screen: the ask (`ask`, `ask_one`, `new3`) or the yes (`joined`).
    @MainActor @ViewBuilder
    static func dialog(_ name: String) -> some View {
        switch name {
        case "joined":
            HouseholdJoinedDialog(householdName: household, residents: [mike], you: rae, onOpen: {}, onLater: {})
        case "new3": HouseholdAskDialog(card: card(name), you: sam, onAnswer: { _ in })
        case "ask_one": HouseholdAskDialog(card: card(name), you: mia, onAnswer: { _ in })
        default: HouseholdAskDialog(card: card(name), you: rae, onAnswer: { _ in })
        }
    }
}
#endif
