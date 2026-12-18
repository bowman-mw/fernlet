// HouseholdPageHost.swift
// Fernlet
//
// Settings › Household, connected (household step 2c): the page (`HouseholdPage`) draws the screen model and calls
// its handlers; this host makes every handler from `HouseholdActions` and shows what the page asks for that lives
// outside it: Homes and hotels, How you share food, Add someone and a new device for someone who lives here, the four codes ("I'm in
// one on another device", "Add another device", "Show the code", "Scan the code"), and Apple's age question
// ("Check my age with Apple"). Settings lists it where `HouseholdBuild.isInSettings` says so; in a decoy Settings never shows it.
//
// A page test scene (`FERNLET_UI_TEST_HOUSEHOLD_PAGE`) draws its fixture in place of the model; its buttons then do
// nothing real (the fixture is no household), and the codes are not offered.

import FernletDomainModel
import FernletHousehold
import SwiftUI

/// Settings › Household, with its handlers and the sheets it opens.
struct HouseholdPageHost: View {
    let store: FernletStore
    /// Whether the house's Manage opened it: then Back is the way to the house, and the row "The house" isn't there.
    var isInTheHouse = false
    @State private var sheet: HouseholdJoinSheet?
    @State private var checkingAge = false
    @State private var showsTable = false
    @State private var showsHouse = false
    @State private var showsHomes = false
    @Environment(\.mealLogReporter) private var reporter

    private var household: HouseholdState { store.household }
    private var actions: HouseholdActions { store.household.actions }

    var body: some View {
        let scene = Self.testScene
        HouseholdPage(model: scene?.model ?? household.model, companion: store.settings.companionAppearance,
                      needsKeys: scene?.needsKeys ?? (household.model.standing == .needsKeys),
                      offersPutInMore: scene.map { $0.model.standing == .active } ?? household.offersPutInMore,
                      tableDishes: scene == nil ? household.table.rowCount : nil,
                      house: scene == nil ? houseRow : nil,
                      hasOwnDish: scene == nil && household.table.hasOwnDish,
                      justYouList: scene == nil ? HouseholdGroceryWording.justYouList(household.groceries) : nil,
                      handlers: scene == nil ? handlers : HouseholdPageHandlers(), opening: scene?.opening ?? .page)
            .equatable()
            .navigationDestination(isPresented: $showsTable) { HouseholdTablePage(store: store, reporter: reporter ?? .none).equatable() }
            .navigationDestination(isPresented: $showsHouse) { HouseholdHouseHost(store: store, offersManage: false) }
            .navigationDestination(isPresented: $showsHomes) { HomesAndHotelsPage(store: store) }
            .householdJoinSheets(store: store, sheet: $sheet)
            .requestsAgeRange(when: $checkingAge, into: store.ageAssurance) { store.applyHouseholdGate(force: true) }
    }

    /// The row "The house" (step 4a): none without a house here; with no home on the map, the line that sends to Homes and hotels.
    private var houseRow: HouseholdHousePageRow? {
        guard household.house != nil, !isInTheHouse else { return nil }
        return store.householdHouseHome == .none ? .noHome(companion: store.worldCompanionName) : .opens
    }

    /// A DEBUG page test scene's fixture (`FERNLET_UI_TEST_HOUSEHOLD_PAGE`), drawn in place of the model; never in
    /// Release.
    private static var testScene: HouseholdPageScene? {
        #if DEBUG
        HouseholdPageTestScenes.requestedScene()
        #else
        nil
        #endif
    }

    /// Every button of the page and its sub-pages, through the household's actions.
    private var handlers: HouseholdPageHandlers {
        var handlers = HouseholdPageHandlers()
        handlers.opened = { actions.screenOpened() }
        handlers.closed = { actions.screenClosed() }
        handlers.closeLine = { actions.closeLine($0) }
        handlers.openSharing = { sheet = .share }
        handlers.openTable = { showsTable = true }
        handlers.openHouse = { showsHouse = true }
        handlers.openHomes = { showsHomes = true }
        handlers.putInMore = { sheet = .putIn(afterJoining: false) }
        handlers.rename = { name in run { await actions.setName(name) } }
        handlers.reportName = { actions.reportName($0) }
        handlers.setPart = { part, isOn in run { await actions.setPart(part, isOn) } }
        handlers.setCatchUp = { isOn in run { await actions.setCatchUp(isOn) } }
        handlers.addSomeone = { sheet = .add(.someoneNew) }
        handlers.addNewDevice = { member in sheet = .add(.newDevice(member)) }
        handlers.copyOthersRecipes = { actions.copyRecipes() }
        handlers.checkAge = { checkingAge = true }
        handlers.acknowledgeOut = {}
        wireCodes(&handlers)
        wirePeople(&handlers)
        wireStanding(&handlers)
        return handlers
    }

    /// The four codes, from the page, Your devices and the keys' dialog.
    private func wireCodes(_ handlers: inout HouseholdPageHandlers) {
        handlers.addThisDevice = { openCodes(.addThisDevice) }
        handlers.addDevice = { openCodes(.addAnotherDevice) }
        handlers.showCode = { device in openCodes(.showAgain(signingKey: device.signingKey, kind: device.kind)) }
        handlers.scanCode = { openCodes(.scanAgain) }
    }

    /// One person's page and Your devices: take out, block, report, remove a device.
    private func wirePeople(_ handlers: inout HouseholdPageHandlers) {
        handlers.takeOut = { member in run { await actions.takeOut(member) } }
        handlers.block = { member in run { await actions.block(member) } }
        handlers.blockAndLeave = { member in
            run {
                let blocked = await actions.block(member)
                return await actions.leave() && blocked
            }
        }
        handlers.report = { member, reason in run { await actions.report(member, reason) } }
        handlers.removeDevice = { device in run { await actions.removeDevice(device.signingKey) } }
        handlers.removeThisDevice = { run { await actions.removeThisDevice() } }
    }

    /// Leaving, and the answers where this device stands (`gone`, `every`, `acct2`).
    private func wireStanding(_ handlers: inout HouseholdPageHandlers) {
        handlers.leave = { run { await actions.leave() } }
        handlers.forgetHere = { run { await actions.forgetHere() } }
        handlers.shareAgain = { run { await actions.shareAgain() } }
        handlers.keepWaiting = { run { await actions.keepWaiting() } }
        handlers.carryOnAlone = { run { await actions.carryOnAlone() } }
    }

    /// Puts a run of the codes on screen.
    private func openCodes(_ run: HouseholdCodeRun) {
        guard let ceremony = actions.codes(run) else { return }
        sheet = .codes(HouseholdCodePresentation(ceremony: ceremony))
    }

    /// Runs an action that answers whether it went through; a refusal is already in the audit log, and the page
    /// shows the household as it stands afterwards.
    private func run(_ action: @escaping @MainActor () async -> Bool) {
        Task { _ = await action() }
    }
}
