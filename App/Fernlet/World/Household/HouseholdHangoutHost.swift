// HouseholdHangoutHost.swift
// Fernlet
//
// The household in the hangout (household spec section 15: `menu1 start share asked ask joined add1 new1 new2 new3`,
// `e_in e_full e_acct e_has f_many`), hosted by the hangout's button on Home (`WorldSessionButton`), as the road
// trip's invite is: the ask is the road trip's dialog over the dimmed map, raised only while the map is in front and
// nothing else of the hangout's is up, never in a decoy. A phone in another household is not shown the ask: its
// person reads "You're in Cedar House" instead, and nothing is sent back (the asker sees Not yet). After the yes,
// "You're in Maple Street" with Open Maple Street, which opens the household's page.
//
// The sheets (Start a household, Add to Maple Street, While they decide) and the asker's prompts are
// ``HouseholdJoinSheets``'; this adds the asked phone's side. Nothing here reads the session.

import FernletHousehold
import FernletSocial
import SwiftUI

/// An ask on screen.
private struct HouseholdShownAsk: Identifiable {
    let ask: HouseholdJoinIncomingAsk
    var id: UUID { ask.id }
}

/// "You're in Maple Street" on screen.
private struct HouseholdShownJoin: Identifiable {
    let name: String
    var id: String { name }
}

/// The hangout's household moments: its sheets, the ask, the yes, and their prompts.
struct HouseholdHangoutHost: ViewModifier {
    let store: FernletStore
    /// Whether the map is in front with nothing else of the hangout's up, and no decoy: only then is the ask raised.
    let mayShow: Bool
    @Binding var sheet: HouseholdJoinSheet?
    /// Opens the household's page (Settings, Household).
    let onOpenHousehold: () -> Void
    /// Asks this phone answered with Join: their dialog is down while the hand-over runs.
    @State private var answered: Set<UUID> = []
    /// `e_has` on the asked phone, over the ask.
    @State private var askProblem: HouseholdJoinProblem?
    /// The codes to open once the ask's dialog is down ("Add this device to it").
    @State private var codesAfterAsk: HouseholdCodeRun?

    private var household: HouseholdState { store.household }
    private var actions: HouseholdActions { store.household.actions }

    func body(content: Content) -> some View {
        content
            .householdJoinSheets(store: store, sheet: $sheet, onOpenHousehold: onOpenHousehold, mayPrompt: mayShow)
            .fullScreenCover(item: Binding(get: { askShown }, set: { _ in }), onDismiss: openCodesAfterAsk) { shown in
                HouseholdAskDialog(card: HouseholdAskCard(shown.ask.ask), you: store.householdOwnFace) { joins in
                    Task { await answer(shown.ask, joins: joins, goOnAnyway: false) }
                }
                .householdJoinPrompt($askProblem) { _, reply in answerProblem(reply, ask: shown.ask) }
                .presentationBackground(.clear)
            }
            .fullScreenCover(item: Binding(get: { joinedShown }, set: { _ in })) { joined in
                HouseholdJoinedDialog(householdName: joined.name, residents: store.householdResidentFaces(),
                                      you: store.householdOwnFace, onChoose: putInChoice, onOpen: openHousehold, onLater: { actions.dismissJoined() })
                    .presentationBackground(.clear)
            }
            .householdJoinPrompt(Binding(get: { inAnotherShown }, set: { if $0 == nil { endInAnother() } })) { _, _ in
                endInAnother()
            }
            .onChange(of: store.duressSessionActive) { _, decoy in if decoy { sheet = nil } }
    }

    // MARK: - What shows

    /// The ask to raise now, if any: one this phone may answer, not answered yet, while nothing else is up.
    private var askShown: HouseholdShownAsk? {
        guard mayShow, sheet == nil, let ask = household.incomingAsk, !ask.isInAnotherHousehold,
              !answered.contains(ask.id) else { return nil }
        return HouseholdShownAsk(ask: ask)
    }

    /// "You're in Cedar House" (`e_in`), for an ask this phone was sent while in another household.
    private var inAnotherShown: HouseholdJoinProblem? {
        guard mayShow, sheet == nil, let ask = household.incomingAsk, ask.isInAnotherHousehold else { return nil }
        return store.householdInAnotherPrompt(ask)
    }

    /// "You're in Maple Street", once the ask is over.
    private var joinedShown: HouseholdShownJoin? {
        guard mayShow, sheet == nil, household.incomingAsk == nil, let name = household.justJoined else { return nil }
        return HouseholdShownJoin(name: name)
    }

    // MARK: - Answers

    /// Join or Not now. Join asks the account first whether it holds a household already (`e_has`).
    private func answer(_ ask: HouseholdJoinIncomingAsk, joins: Bool, goOnAnyway: Bool) async {
        let outcome = await actions.answerAsk(joins, goOnAnyway)
        switch outcome {
        case .mayAlreadyBeInOne: askProblem = .mayAlreadyBeInOne
        case .sent where joins: answered.insert(ask.id)
        case .sent, .notSent: break
        }
    }

    /// `e_has` answered on the asked phone: the codes instead (the ask is declined first), or Join all the same.
    private func answerProblem(_ reply: HouseholdJoinAnswer, ask: HouseholdJoinIncomingAsk) {
        switch reply {
        case .addThisDeviceToIt:
            codesAfterAsk = .addThisDevice
            Task { await answer(ask, joins: false, goOnAnyway: false) }
        case .goOnAnyway:
            Task { await answer(ask, joins: true, goOnAnyway: true) }
        case .ok, .cancel, .addMyOwnDevice:
            break
        }
    }

    /// The ask's dialog is down: the codes it asked for, if any.
    private func openCodesAfterAsk() {
        guard let run = codesAfterAsk else { return }
        codesAfterAsk = nil
        guard let ceremony = actions.codes(run) else { return }
        sheet = .codes(HouseholdCodePresentation(ceremony: ceremony))
    }

    /// "You're in Cedar House" was read: the ask is closed here; nothing is sent.
    private func endInAnother() {
        Task { _ = await actions.answerAsk(false, false) }
    }

    /// Choose what to put in: the dialog closes and the sheet opens. Nil with nothing to put in.
    private var putInChoice: (() -> Void)? {
        guard !household.recipeActions.listing().putIn.isEmpty else { return nil }
        return {
            actions.dismissJoined()
            sheet = .putIn(afterJoining: true)
        }
    }

    /// Open Maple Street: the dialog closes and the household's page opens.
    private func openHousehold() {
        actions.dismissJoined()
        onOpenHousehold()
    }
}
