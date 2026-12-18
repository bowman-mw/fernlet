// HouseholdPage.swift
// Fernlet
//
// Settings › Household (household spec section 15): the page, titled with the household's name (or Household
// while there is none), its sub-pages (one person, Your devices) whose Back reads Household, its two sheets (the
// name, Leave) and its dialogs (taken out, left, removed; the keys; things gone; nobody found; a device that
// can't meet people). Settings lists it where `HouseholdBuild.isInSettings` says so.
//
// It takes the screen model and the host's closures as values and never reaches the store. It is Equatable on
// its data so a pushed page with inline closures and its own navigation destinations never loops the stack.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// The household's sub-pages.
nonisolated enum HouseholdPageRoute: Hashable {
    /// One person's page.
    case person(HouseholdMemberID)
    /// Your devices.
    case devices
}

/// The household page's two sheets.
nonisolated enum HouseholdPageSheet: String, Identifiable {
    /// The household's name (`name`).
    case name
    /// Leave household (`leave`).
    case leave

    /// The sheet's id.
    var id: String { rawValue }
}

/// What opens with the household page: DEBUG test scenes ask for a sub-page, a sheet or a prompt.
nonisolated enum HouseholdPageOpening: Equatable {
    /// The page alone.
    case page
    /// One person's page, with a prompt open on it.
    case person(HouseholdMemberID, HouseholdPersonPrompt?)
    /// Your devices, with Remove this device asked.
    case devices(removing: Bool)
    /// The name sheet, with Report this name asked.
    case name(reporting: Bool)
    /// The Leave sheet.
    case leave
    /// "This iPad can't meet people", after Add someone.
    case cantAdd
}

/// One household page test scene (DEBUG's `HouseholdPageTestScenes`): the model drawn, what opens with the page,
/// and whether the keys are missing.
nonisolated struct HouseholdPageScene: Equatable {
    /// The model the page draws.
    var model: HouseholdScreenModel
    /// What opens with it.
    var opening = HouseholdPageOpening.page
    /// Whether this device needs the household's keys (`o_keys`).
    var needsKeys = false
}

/// Settings › Household.
struct HouseholdPage: View, Equatable {
    /// The household as the screens read it.
    let model: HouseholdScreenModel
    /// This person's companion look (the picture with no household).
    let companion: CompanionAppearance
    /// Whether this device needs the household's keys (`o_keys`): Fernlet was deleted and put back.
    var needsKeys = false
    /// Whether Put in more shows: recipes, or products and foods, are shared on this device.
    var offersPutInMore = false
    /// How many dishes are on the table (step 3b); `nil` where there is no table, or somebody is alone with nothing on it.
    var tableDishes: Int?
    /// The row "The house" (step 4a); `nil` where there is no house here.
    var house: HouseholdHousePageRow?
    /// Whether one of them is the person's own: the Leave sheet then says what becomes of it.
    var hasOwnDish = false
    /// The person's Just you list as text, for the Leave sheet; `nil` while there is nothing on it here.
    var justYouList: String?
    /// What the buttons do.
    var handlers = HouseholdPageHandlers()
    /// What opens with the page (DEBUG test scenes).
    var opening = HouseholdPageOpening.page

    @State private var route: HouseholdPageRoute?
    @State private var sheet: HouseholdPageSheet?
    @State private var cantAdd = false
    /// The standing whose dialog was answered: it shows again only once the standing changes.
    @State private var answered: HouseholdStanding?
    @State private var keysAnswered = false
    /// The household pages on screen, this one and its sub-pages: opened at the first, closed after the last.
    @State private var pagesShowing = 0
    @State private var openingApplied = false

    /// Equal on what it draws; the closures are the host's and do not count.
    static func == (lhs: HouseholdPage, rhs: HouseholdPage) -> Bool {
        lhs.model == rhs.model && lhs.companion == rhs.companion && lhs.needsKeys == rhs.needsKeys
            && lhs.offersPutInMore == rhs.offersPutInMore && lhs.justYouList == rhs.justYouList && lhs.opening == rhs.opening
            && lhs.tableDishes == rhs.tableDishes && lhs.hasOwnDish == rhs.hasOwnDish && lhs.house == rhs.house
    }

    var body: some View {
        content
            .fernletPushedPage(verbatim: pageTitle, backTitle: HouseholdCopy.title)
            .navigationDestination(item: $route) { destination($0) }
            .sheet(item: $sheet) { sheetView($0) }
            .modifier(HouseholdStandingDialogs(model: model, dialog: dialog, handlers: handlers, answer: answer))
            .fernletPrompt(Text(HouseholdPageCopy.cantMeetPeopleTitle(model.thisWord)), isPresented: $cantAdd, tone: .serious) {
                FernletPromptButton("OK") { cantAdd = false }
            } message: {
                Text(HouseholdPageCopy.cantMeetPeopleLine)
            }
            .onAppear {
                pageShown()
                applyOpening()
            }
            .onDisappear(perform: pageHidden)
    }

    /// "Maple Street", or "Household" with none.
    private var pageTitle: String {
        model.standing.isIn ? model.householdWord : AddressedCopy.plain(HouseholdCopy.title)
    }

    @ViewBuilder
    private var content: some View {
        if model.standing.isIn {
            HouseholdInContent(model: model, now: Date(), offersPutInMore: offersPutInMore, tableDishes: tableDishes,
                               house: house, handlers: handlers, open: open)
        } else {
            HouseholdNoneContent(model: model, companion: companion, addThisDevice: handlers.addThisDevice,
                                 openHomes: handlers.openHomes)
        }
    }

    // MARK: - Going places

    /// A tap on the page: a sub-page, a sheet, or Add someone (on a device that can't meet people, its note).
    private func open(_ target: HouseholdPageTarget) {
        switch target {
        case .person(let member): route = .person(member)
        case .devices: route = .devices
        case .name: sheet = .name
        case .leave: sheet = .leave
        case .addSomeone:
            if model.canMeetPeople { handlers.addSomeone() } else { cantAdd = true }
        }
    }

    @ViewBuilder
    private func destination(_ route: HouseholdPageRoute) -> some View {
        switch route {
        case .person(let member):
            HouseholdPersonPage(model: model, member: member, handlers: handlers, justYouList: justYouList, hasOwnDish: hasOwnDish, prompt: personPrompt(member),
                                shown: pageShown, hidden: pageHidden)
                .equatable()
        case .devices:
            HouseholdDevicesPage(model: model, handlers: handlers, asksToRemove: opening == .devices(removing: true),
                                 shown: pageShown, hidden: pageHidden)
                .equatable()
        }
    }

    @ViewBuilder
    private func sheetView(_ sheet: HouseholdPageSheet) -> some View {
        switch sheet {
        case .name:
            HouseholdNameSheet(name: model.householdWord, asksToReport: opening == .name(reporting: true),
                               rename: handlers.rename, reportName: handlers.reportName)
        case .leave:
            HouseholdLeaveSheet(model: model, leave: handlers.leave, justYouList: justYouList, hasOwnDish: hasOwnDish)
        }
    }

    /// The prompt a test scene opens on `member`'s page.
    private func personPrompt(_ member: HouseholdMemberID) -> HouseholdPersonPrompt? {
        guard case .person(member, let prompt) = opening else { return nil }
        return prompt
    }

    // MARK: - Dialogs

    /// The dialog the standing asks for now, unless it was answered.
    private var dialog: HouseholdStandingDialog? {
        if let standing = HouseholdStandingDialog(model.standing), answered != model.standing { return standing }
        return needsKeys && model.standing.isIn && !keysAnswered ? .keys : nil
    }

    /// A dialog was answered; Leave opens the Leave sheet.
    private func answer(_ answer: HouseholdDialogAnswer) {
        if dialog == .keys { keysAnswered = true } else { answered = model.standing }
        if answer == .leave { sheet = .leave }
    }

    // MARK: - Opening and closing

    private func pageShown() {
        pagesShowing += 1
        if pagesShowing == 1 { handlers.opened() }
    }

    private func pageHidden() {
        pagesShowing = max(0, pagesShowing - 1)
        if pagesShowing == 0 { handlers.closed() }
    }

    /// Opens what a test scene asks for, once.
    private func applyOpening() {
        guard !openingApplied else { return }
        openingApplied = true
        switch opening {
        case .page: break
        case .person(let member, _): route = .person(member)
        case .devices: route = .devices
        case .name: sheet = .name
        case .leave: sheet = .leave
        case .cantAdd: cantAdd = true
        }
    }
}
