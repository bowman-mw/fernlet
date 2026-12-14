// HouseholdJoinSheets.swift
// Fernlet
//
// The household's sheets as its two hosts show them (household step 2c): the hangout's button (Start a household,
// Add to Maple Street, While they decide) and the household page (Add someone, a new device for someone who lives
// here, How you share food, Put in your recipes? and Put in more, and the four codes). One `.sheet(item:)` holds every one of them, so going from one
// to the next ("Ask Rae" → While they decide, "Add this device to it" → the codes) is one change of item.
//
// The joining prompts for the person asking (`e_full`, `e_acct`, `f_many`, `e_has`) rise over whatever is up:
// inside the sheet while one is, from the host otherwise (a view that presents a sheet cannot present a prompt
// too). Every action goes through `HouseholdActions`; nothing here reads the session.

import FernletDomainModel
import FernletHousehold
import FernletSocial
import SwiftUI

/// A household sheet a host shows.
enum HouseholdJoinSheet: Identifiable {
    /// Start a household (`start`).
    case start
    /// Add to Maple Street (`add1`), or a new device for someone who lives here (`new1`).
    case add(HouseholdAddChoice)
    /// While they decide (`asked`): starting the household, or adding to it.
    case asked(isStarting: Bool)
    /// How does Maple Street share food? (`share`), from the household page.
    case share
    /// Putting recipes in (step 2d): asked after joining, or Put in more from the household page.
    case putIn(afterJoining: Bool)
    /// The four codes.
    case codes(HouseholdCodePresentation)

    /// The sheet's id: the codes are one run each, the others one sheet each.
    var id: String {
        switch self {
        case .start: "start"
        case .add: "add"
        case .asked: "asked"
        case .share: "share"
        case .putIn: "putIn"
        case .codes(let shown): "codes-\(shown.id.uuidString)"
        }
    }
}

/// What a Start a household waits on while the account is asked about the household it may hold (`e_has`).
private struct HouseholdPendingStart {
    let name: String
    let sharing: HouseholdSharing
    let people: [String]
}

/// Shows a host's household sheets and the joining prompts for the person asking.
struct HouseholdJoinSheets: ViewModifier {
    let store: FernletStore
    @Binding var sheet: HouseholdJoinSheet?
    /// "Open Maple Street" on the codes' last screen.
    var onOpenHousehold: () -> Void = {}
    /// "Your devices" on `f_three`.
    var onOpenDevices: () -> Void = {}
    /// Whether a prompt may rise from the host while no sheet is up (the hangout's: only while the map is in front
    /// and nothing else of the hangout's is up). One that may not waits.
    var mayPrompt = true
    @State private var problem: HouseholdJoinProblem?
    @State private var pendingStart: HouseholdPendingStart?
    /// What are the basics?, over How does Maple Street share food? (step 3c).
    @State private var showsBasics = false

    private var household: HouseholdState { store.household }
    private var actions: HouseholdActions { store.household.actions }

    func body(content: Content) -> some View {
        content
            .sheet(item: $sheet) { shown in
                // A presented sheet does not inherit the root's switch and form styles.
                sheetView(shown)
                    .householdJoinPrompt(Binding(get: { problem }, set: { problem = $0 }), onAnswer: answer)
                    .worldDesignLanguage()
            }
            .householdJoinPrompt(Binding(get: { sheet == nil && mayPrompt ? problem : nil }, set: { problem = $0 }), onAnswer: answer)
            .onChange(of: household.refusal, initial: true) { _, refusal in noteRefusal(refusal) }
    }

    // MARK: - The sheets

    @ViewBuilder
    private func sheetView(_ shown: HouseholdJoinSheet) -> some View {
        let model = household.model
        switch shown {
        case .start:
            HouseholdStartSheet(candidates: store.householdJoinCandidates(), onCancel: close) { name, sharing, people in
                Task { await start(HouseholdPendingStart(name: name, sharing: sharing, people: people), goOnAnyway: false) }
            }
        case .add(let choice):
            HouseholdAddSheet(householdName: model.title.sentenceName, yourName: store.householdMyself.name,
                              candidates: store.householdJoinCandidates(), residents: store.householdResidents(), choice: choice,
                              onCancel: close, onAsk: { asked(actions.askMore($0)) },
                              onAskAsNewDevice: { fingerprint, member in asked(actions.addNewDevice(member, fingerprint)) })
        case .asked(let isStarting):
            HouseholdAskedSheet(householdName: household.flows.plan?.name ?? model.title.sentenceName, isStarting: isStarting,
                                seats: store.householdAskedSeats(), you: store.householdOwnFace, onDone: close)
        case .share:
            HouseholdShareFoodSheet(householdName: model.householdWord, sharing: model.sharing,
                                    basics: household.groceries.isOn ? (household.groceries.shelf.basics, { showsBasics = true }) : nil,
                                    onCancel: close) { sharing in
                close()
                Task { _ = await actions.setSharing(sharing) }
            }
            .sheet(isPresented: $showsBasics) { HouseholdGroceryBasicsSheet(store: store).worldDesignLanguage() }
        case .putIn(let afterJoining):
            let listing = household.recipeActions.listing(), foods = household.foods
            HouseholdPutInSheet(kind: afterJoining ? .afterJoining(sharing: model.sharing) : .more, household: model.householdWord,
                                candidates: listing.putIn, alreadyIn: afterJoining ? [] : listing.sharedOnes,
                                foods: foods.isOn ? foods.countsToPutIn : nil,
                                onPutIn: { recipes, kinds in
                                    if !recipes.isEmpty { household.recipeActions.putIn(recipes) }
                                    if !kinds.isEmpty { household.foodActions.putInAll(kinds) }
                                })
        case .codes(let run):
            HouseholdCodeSheet(ceremony: run.ceremony, look: companionLook, onClose: close,
                               onOpenHousehold: onOpenHousehold, onOpenDevices: onOpenDevices)
        }
    }

    /// The person's companion, for the codes' stepping stones.
    private var companionLook: WorldCompanionLook {
        WorldCompanionLook(appearance: store.settings.companionAppearance, state: .thriving, asleep: false)
    }

    private func close() {
        sheet = nil
    }

    // MARK: - Asking

    /// Starts the household with the people picked; the account is asked first unless `goOnAnyway` (`e_has`).
    private func start(_ start: HouseholdPendingStart, goOnAnyway: Bool) async {
        let outcome = await actions.start(start.name, start.sharing, start.people, goOnAnyway)
        if outcome == .mayAlreadyBeInOne {
            pendingStart = start
            problem = .mayAlreadyBeInOne
            return
        }
        pendingStart = nil
        if outcome == .asked { sheet = .asked(isStarting: true) }
    }

    /// The ask went out: While they decide.
    private func asked(_ outcome: HouseholdAskOutcome) {
        if outcome == .asked { sheet = .asked(isStarting: false) }
    }

    /// The asking phone could not add someone who said yes: its prompt, said once.
    private func noteRefusal(_ refusal: HouseholdJoinRefusal?) {
        guard let refusal else { return }
        actions.dismissRefusal()
        let name = household.flows.plan?.name ?? household.model.title.sentenceName
        if let shown = HouseholdJoinProblem.asker(refusal, household: name) { problem = shown }
    }

    // MARK: - Answers

    /// A prompt's answer: the codes for one's own device, or Start a household all the same.
    private func answer(_ shown: HouseholdJoinProblem, _ answer: HouseholdJoinAnswer) {
        switch answer {
        case .addMyOwnDevice: openCodes(.addAnotherDevice)
        case .addThisDeviceToIt: openCodes(.addThisDevice)
        case .goOnAnyway:
            guard let pending = pendingStart else { return }
            Task { await start(pending, goOnAnyway: true) }
        case .ok, .cancel:
            pendingStart = nil
        }
    }

    /// Puts a run of the codes on screen, in place of the sheet up now.
    private func openCodes(_ run: HouseholdCodeRun) {
        pendingStart = nil
        guard let ceremony = actions.codes(run) else { return }
        sheet = .codes(HouseholdCodePresentation(ceremony: ceremony))
    }
}

extension View {
    /// A host's household sheets (``HouseholdJoinSheets``).
    func householdJoinSheets(store: FernletStore, sheet: Binding<HouseholdJoinSheet?>, onOpenHousehold: @escaping () -> Void = {},
                             onOpenDevices: @escaping () -> Void = {}, mayPrompt: Bool = true) -> some View {
        modifier(HouseholdJoinSheets(store: store, sheet: sheet, onOpenHousehold: onOpenHousehold, onOpenDevices: onOpenDevices,
                                     mayPrompt: mayPrompt))
    }
}
